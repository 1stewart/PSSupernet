function ConvertTo-Supernet {
    <#
    .SYNOPSIS
        Convert subnets to supernet(s)
    .DESCRIPTION
        Convert subnets to supernet(s). Overlapping and adjacent subnets are always combined in to the
          fewest CIDR blocks that cover exactly the same addresses. If a Tolerance or MaxEntries is given,
          blocks are then merged in to bigger supernets, exposing extra addresses.
    .PARAMETER IPAddress
        An array of IP addresses (including CIDRs) to calculate supernets for. An address without a CIDR
          is treated as a /32, with a warning
    .PARAMETER Tolerance
        An optional integer for how many extra IP addresses a single supernet may expose. Defaults to 0,
          which only combines subnets where no extra addresses are exposed. Without MaxEntries, the output
          is the fewest entries possible within it.
    .PARAMETER MaxEntries
        An optional integer for how many entries you need the output to fit in to (e.g. 200 for AKS
          authorized IP ranges). The output is the one that exposes the fewest extra addresses in total
          within that many entries, then the fewest entries for that (so exact merges, like two sibling
          /25s in to a /24, still happen even when there's room for both). If Tolerance isn't also given,
          there is no limit on how many extra addresses a supernet may expose. If MaxEntries can't be
          reached within Tolerance, the fewest entries within Tolerance are output, with a warning.
    .PARAMETER MergedOnly
        Only output supernets that are bigger than every subnet in them. Subnets that weren't combined with
          any other (including duplicates and subnets nested inside another input) are left out. Without
          this, the output is a full replacement for the input.
    .PARAMETER Format
        Output format, one of Human, JSON or None. JSON is always an array, even for a single supernet
    .INPUTS
        Supports pipeline input
    .OUTPUTS
        System.Object. A custom object per supernet, with the subnets it covers and the differential
          (number of addresses in the supernet that weren't in any of the subnets)
    .EXAMPLE
        ConvertTo-Supernet -IPAddress @('192.168.0.0/24','192.168.1.0/24', '192.168.2.0/24')
    .EXAMPLE
        ConvertTo-Supernet -IPAddress @('192.168.0.0/24','192.168.1.0/24', '192.168.3.0/24') -Tolerance 256
    .EXAMPLE
        $ServiceTagSubnets | ConvertTo-Supernet -MaxEntries 200
    .LINK
        https://github.com/1stewart/pssupernet

    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory,ValueFromPipeline)]
        [ValidatePattern('^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(\/(3[0-2]|[12]?[0-9]))?$')]
        [string[]]$IPAddress,
        [ValidateScript({$_ -ge 0})]
        [int64]$Tolerance = 0,
        [ValidateScript({$_ -ge 1})]
        [int]$MaxEntries,
        [switch]$MergedOnly,
        [AllowEmptyString()]
        [ValidateSet('Human','none','JSON')]
        [string]$Format = 'none'
    )

    BEGIN {
        $AllAddresses = [System.Collections.Generic.List[string]]::new()
    }

    PROCESS {
        foreach ($IP in $IPAddress) {
            if (-not $IP.Contains('/')) {
                Write-Warning ("[{0}] has no CIDR, treating it as [{0}/32]" -f $IP)
            }
            $AllAddresses.Add($IP)
        }
    }

    END {
        [array]$Ranges = Convert-IPAddressToRange -IPAddress ($AllAddresses | Select-Object -Unique)

        # exact supernets: join overlapping or adjacent ranges, then split each back in to the fewest CIDR blocks
        [array]$Blocks = foreach ($Collection in (Split-SequentialIPRange -IPRange $Ranges)) {
            foreach ($Block in (ConvertFrom-IPRange -StartAddress $Collection.StartAddress -EndAddress $Collection.EndAddress)) {
                # aligned CIDRs either nest or don't touch, so every subnet sits wholly inside one block
                [string[]]$Subnets = @($Collection.Ranges | Where-Object {$_.StartAddress -ge $Block.StartAddress -and $_.EndAddress -le $Block.EndAddress}).Network
                [PSCustomObject]@{
                    Network = $Block.Network
                    StartAddress = $Block.StartAddress
                    EndAddress = $Block.EndAddress
                    Differential = [int64]0
                    Subnets = $Subnets
                }
            }
        }

        # inexact supernets: only when we're allowed to expose extra addresses
        if ($Tolerance -gt 0 -or $PSBoundParameters.ContainsKey('MaxEntries')) {
            [int64]$MergeTolerance = $Tolerance
            if ($PSBoundParameters.ContainsKey('MaxEntries') -and -not $PSBoundParameters.ContainsKey('Tolerance')) {
                $MergeTolerance = -1
            }
            [array]$Blocks = Merge-NearestRange -IPRange $Blocks -Tolerance $MergeTolerance -MaxEntries $MaxEntries
        }

        # input network -> its range, to tell real merges apart from blocks that are just one input (plus any
        # duplicates or subnets nested inside it)
        $RangeLookup = @{}
        foreach ($Range in $Ranges) {
            $RangeLookup[$Range.Network] = $Range
        }

        $BaseObject = foreach ($Block in $Blocks) {
            $IsMerged = -not @($Block.Subnets | Where-Object {
                $RangeLookup[$_].StartAddress -eq $Block.StartAddress -and $RangeLookup[$_].EndAddress -eq $Block.EndAddress
            }).Count
            if (-not $MergedOnly -or $IsMerged) {
                [PSCustomObject]@{
                    Subnets = $Block.Subnets
                    Supernet = $Block.Network
                    Differential = $Block.Differential
                }
            }
        }

        if ($Format -eq 'Human') {
            # user can control output, but default format-table will be illegible on most screens
            $BaseObject | Format-Table -Property @{Expression = {$_.Subnets -join ','}; Label = 'Subnets'; Width = 100}, Supernet, Differential
        } elseif ($Format -eq 'JSON') {
            # -InputObject with @() keeps it an array for 0 or 1 results (-AsArray doesn't exist in PS 5.1)
            ConvertTo-Json -InputObject @($BaseObject)
        } else {
            $BaseObject
        }
    }

}
