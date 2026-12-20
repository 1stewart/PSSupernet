function Split-SequentialIPRange {
    <#
    .SYNOPSIS
        Groups IP ranges into runs of addresses with no gaps between them.

    .DESCRIPTION
        Collects all input ranges, sorts them by start address, then walks
        through them in order. A range that overlaps the current group, or
        starts on the very next address after it, joins that group and
        extends it if needed. A range that leaves a gap starts a new group.

        Each group is output with the first and last address of the whole
        run, plus the list of input ranges it was built from. Ranges that
        sit entirely inside a group (duplicates or nested blocks) are still
        listed in that group's Ranges, but don't change its start or end.

    .PARAMETER IPRange
        The ranges to group. Each must pass Confirm-RangeObject.
        Accepts pipeline input.

    .OUTPUTS
        One [pscustomobject] per run, with:
          StartAddress : first address of the run (integer)
          EndAddress   : last address of the run (integer)
          Ranges       : the input ranges in the run, in sorted order

    .EXAMPLE
        '10.0.0.0/25', '10.0.0.128/25', '10.0.2.0/24' |
            Convert-IPAddressToRange | Split-SequentialIPRange
        # Two runs: 10.0.0.0-10.0.0.255 (the two /25s, back to back)
        # and 10.0.2.0-10.0.2.255 (separated by the gap at 10.0.1.x).

    .EXAMPLE
        $Ranges | Split-SequentialIPRange | ConvertFrom-IPRange
        # Turns each run back into the fewest CIDR blocks that cover it
        # exactly. ConvertFrom-IPRange binds StartAddress and EndAddress by
        # property name, so the runs can be piped straight into it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory,ValueFromPipeline)]
        # Confirm-RangeObject returns $true or throws its own error, so a bad
        # range is rejected with a message that says what's wrong with it.
        [ValidateScript({Confirm-RangeObject $_})]
        [object[]]$IPRange
    )

    BEGIN {
        # Ranges can arrive one at a time on the pipeline, and grouping needs
        # all of them sorted together, so gather them here and do the work
        # in END. A List grows cheaply, unlike += on an array, which copies
        # the whole array every time.
        $AllRanges = [System.Collections.Generic.List[object]]::new()
    }

    PROCESS {
        # Runs once per pipeline item, or once in total if the ranges were
        # passed with -IPRange. The foreach covers both cases.
        foreach ($Range in $IPRange) {
            $AllRanges.Add($Range)
        }
    }

    END {
        # sort by start, and for equal starts put the biggest range first so it absorbs the smaller ones
        # The [int64] casts make the sort numeric whatever type the values
        # arrived as. (The grouping below would still be correct in the
        # other order, because it only ever moves EndAddress further out;
        # this order just makes each group's growth easier to follow.)
        [array]$SortedRanges = $AllRanges | Sort-Object -Property @{Expression = {[int64]$_.StartAddress}}, @{Expression = {[int64]$_.EndAddress}; Descending = $true}

        # $Collection is the group being built. $null means none started yet.
        $Collection = $null
        foreach ($Range in $SortedRanges) {
            # Because the ranges are sorted, this one can't start before the
            # current group. It belongs to the group if it starts no later
            # than one address past the group's end:
            #   start <= end     -> it overlaps the group
            #   start =  end + 1 -> it carries straight on from the group
            if ($null -ne $Collection -and [int64]$Range.StartAddress -le $Collection.EndAddress + 1) {
                # overlaps or directly follows the current collection, so extend it
                # Only move the end outwards: a range that sits inside the
                # group must not shrink it.
                if ([int64]$Range.EndAddress -gt $Collection.EndAddress) {
                    $Collection.EndAddress = [int64]$Range.EndAddress
                }
                $Collection.Ranges.Add($Range)
            } else {
                # gap between this range and the last, so start a new collection
                # The previous group can't grow any more (every later range
                # starts even further on), so output it now.
                if ($null -ne $Collection) {
                    $Collection
                }
                $Collection = [PSCustomObject]@{
                    StartAddress = [int64]$Range.StartAddress
                    EndAddress = [int64]$Range.EndAddress
                    # Casting a one-item array to a List gives a List that
                    # already holds this range and can still be added to.
                    Ranges = [System.Collections.Generic.List[object]]@($Range)
                }
            }
        }

        # The loop only outputs a group when the next one starts, so the
        # last group is still waiting here.
        if ($null -ne $Collection) {
            $Collection
        }
    }
}