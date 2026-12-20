function Merge-NearestRange {
    <#
    .SYNOPSIS
        Merges a list of CIDR blocks into fewer, larger supernets while
        keeping the number of extra (unrequested) addresses as low as possible.

    .DESCRIPTION
        Replacing several CIDR blocks with one bigger block that contains
        them all shortens the list, but the bigger block usually also covers
        addresses that weren't in any input block. Those extra addresses are
        called "exposed" here (the Differential property).

        The function works in one of two modes:

          - Without -MaxEntries (the default, 0): it finds the fewest entries
            where no single merged block exposes more than -Tolerance extra
            addresses. If there's a tie, it picks the option that exposes the
            fewest addresses in total.

          - With -MaxEntries N: it finds the answer with N entries or fewer
            that exposes the fewest addresses in total. Each merged block must
            still be within -Tolerance. If there's a tie, it picks the option
            with fewer entries. If N entries can't be reached within the
            tolerance, it falls back to the first mode and writes a warning.

        How it works:
          1. Sort the blocks and build a binary tree. Each node is the
             smallest CIDR block holding a run of neighbouring input blocks.
             The node's children are the inputs in its lower and upper halves.
             (Inside a CIDR block, the inputs always fall into its two
             halves, so every merge worth considering is one of these nodes.)
          2. Working from the leaves up, record the best each node can do:
             keep the whole node as one entry, or combine the best answers
             from its two halves.
          3. Walk back down from the root, following the choice made at each
             node, and output the entries.
        Because every option is scored before anything is chosen, an early
        merge never locks in a worse answer, as a greedy approach could.

    .PARAMETER IPRange
        The CIDR blocks to merge, e.g. the output of ConvertFrom-IPRange or
        an earlier run of this function. Each must pass Confirm-RangeObject,
        be CIDR-aligned and not overlap any other block.
        Differential and Subnets are optional: a missing Differential is
        treated as 0, and a missing Subnets as the block's own Network.

    .PARAMETER Tolerance
        The most extra addresses one merged block may expose. 0 (the default)
        allows only merges that add no extra addresses, e.g. two sibling /25s
        into a /24. -1 means no limit.

    .PARAMETER MaxEntries
        If above 0, fit the result into this many entries or fewer, exposing
        as few extra addresses as possible. 0 (the default) means use the
        fewest entries allowed by Tolerance.

    .OUTPUTS
        One [pscustomobject] per entry, each with Network, StartAddress,
        EndAddress, Differential and Subnets. A single entry isn't wrapped in
        an array, so wrap the call in @() if you always want one.

    .EXAMPLE
        Merge-NearestRange -IPRange $Blocks
        # Only lossless merges, e.g. 10.0.0.0/25 + 10.0.0.128/25 -> 10.0.0.0/24.

    .EXAMPLE
        Merge-NearestRange -IPRange $Blocks -Tolerance 256
        # Fewest entries, where no merged block adds more than 256 extra addresses.

    .EXAMPLE
        Merge-NearestRange -IPRange $Blocks -Tolerance -1 -MaxEntries 10
        # At most 10 entries, exposing as few extra addresses as possible.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        # CIDR blocks with Network, StartAddress, EndAddress and optionally Differential and Subnets properties
        [Parameter(Mandatory)]
        [object[]]$IPRange,
        # most extra addresses a single supernet may expose, -1 for no limit
        [ValidateScript({$_ -ge -1})]
        [int64]$Tolerance = 0,
        # fit in to this many entries or fewer, exposing the fewest extra addresses. 0 for the fewest entries within tolerance
        [ValidateScript({$_ -ge 0})]
        [int]$MaxEntries = 0
    )

    # Check each input has valid properties and values before building
    # anything. Confirm-RangeObject throws on the first problem it finds.
    foreach ($Block in $IPRange) {
        $null = Confirm-RangeObject -RangeObject $Block
    }

    # Give every block the same five properties, so blocks that pass
    # through unmerged look the same as merged ones in the output.
    # A block that hasn't been merged yet exposes nothing extra and stands
    # for just its own network.
    [array]$Blocks = foreach ($Block in $IPRange) {
        [PSCustomObject]@{
            Network      = $Block.Network
            StartAddress = [int64]$Block.StartAddress
            EndAddress   = [int64]$Block.EndAddress
            Differential = if ($null -ne $Block.Differential) { [int64]$Block.Differential } else { [int64]0 }
            # the leading comma stops PowerShell unrolling a one-item array to a plain string
            Subnets      = if ($null -ne $Block.Subnets) { ,[string[]]$Block.Subnets } else { ,[string[]]@($Block.Network) }
        }
    }

    # Sort by start address so neighbouring blocks sit next to each other in
    # the array. Every node in the tree is then a run $Blocks[First..Last].
    [array]$Blocks = $Blocks | Sort-Object -Property StartAddress

    # The tree assumes CIDR-aligned blocks that don't overlap. Nested
    # blocks gave wrong answers (negative exposure) and duplicates made the
    # split loop run forever, so reject them here.
    for ([int]$i = 0; $i -lt $Blocks.Count; $i++) {
        # A CIDR block's size is a power of two and it starts on a multiple
        # of that size. A power of two has a single 1 bit, so
        # size -band (size - 1) is 0 only for powers of two.
        [int64]$BlockSize = $Blocks[$i].EndAddress - $Blocks[$i].StartAddress + 1
        if (($BlockSize -band ($BlockSize - 1)) -ne 0 -or $Blocks[$i].StartAddress % $BlockSize -ne 0) {
            throw "Block [{0}] is not a CIDR-aligned block" -f $Blocks[$i].Network
        }
        # Once sorted, a block overlaps if it starts at or before the
        # previous block's end. This catches duplicates and nested blocks.
        if ($i -gt 0 -and $Blocks[$i].StartAddress -le $Blocks[$i - 1].EndAddress) {
            throw "Block [{0}] overlaps block [{1}]" -f $Blocks[$i].Network, $Blocks[$i - 1].Network
        }
    }

    # Build the tree of every merge worth considering, scored bottom up (see Get-RangeNode for how), then walk back
    # down it to output the best answer.
    $Root = Get-RangeNode -Block $Blocks -First 0 -Last ($Blocks.Count - 1) -Tolerance $Tolerance -MaxEntries $MaxEntries

    # Least exposed within MaxEntries, then the fewest entries for that (so free merges like two sibling /21s still
    # happen). Scan k upwards and only replace on a strictly lower exposure, so ties keep the smaller k. BestCount
    # stays 0 if no k up to MaxEntries is possible within the tolerance.
    [int]$BestCount = 0
    if ($MaxEntries -gt 0) {
        for ([int]$k = 1; $k -lt $Root.Exposed.Count; $k++) {
            if (-not [double]::IsInfinity($Root.Exposed[$k]) -and ($BestCount -eq 0 -or $Root.Exposed[$k] -lt $Root.Exposed[$BestCount])) {
                $BestCount = $k
            }
        }
    }

    if ($BestCount -gt 0) {
        Get-RangeNodeLimitedEntry -Node $Root -Block $Blocks -Count $BestCount
    } else {
        # No MaxEntries, or it can't be met within the tolerance: give the
        # fewest entries the tolerance allows.
        Get-RangeNodeFewestEntry -Node $Root -Block $Blocks
        if ($MaxEntries -gt 0) {
            Write-Warning ("Could only reduce to [{0}] entries within a tolerance of [{1}] addresses" -f $Root.FewestEntries, $Tolerance)
        }
    }
}