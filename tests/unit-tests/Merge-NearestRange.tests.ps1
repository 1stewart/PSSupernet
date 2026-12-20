BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

    # build the exact blocks Merge-NearestRange expects as input
    function Get-TestBlock ([string[]]$Network) {
        foreach ($Range in (Convert-IPAddressToRange -IPAddress $Network)) {
            [PSCustomObject]@{
                Network = $Range.Network
                StartAddress = $Range.StartAddress
                EndAddress = $Range.EndAddress
                Differential = [int64]0
                Subnets = [string[]]@($Range.Network)
            }
        }
    }

    # random non-overlapping /25 - /28 blocks inside 10.0.0.0/20, seeded so failures can be reproduced
    function Get-RandomBlock ([int]$Seed, [int]$Count) {
        $null = Get-Random -SetSeed $Seed
        $Taken = [System.Collections.Generic.List[object]]::new()
        while ($Taken.Count -lt $Count) {
            [int]$CIDR = Get-Random -Minimum 25 -Maximum 29
            [int64]$Size = [int64]1 -shl (32 - $CIDR)
            [int64]$Start = 167772160 + (Get-Random -Maximum ([int](4096 / $Size))) * $Size
            if (-not ($Taken | Where-Object {$Start -le $_.End -and $Start + $Size - 1 -ge $_.Start})) {
                $Taken.Add(@{Start = $Start; End = $Start + $Size - 1; Network = ('{0}/{1}' -f (Convert-IntegerToIPAddress -Integer $Start), $CIDR)})
            }
        }
        Get-TestBlock ([string[]]$Taken.Network)
    }

    # least exposed (then fewest entries) by trying every way to cut the sorted blocks in to runs, each covered by
    # the smallest CIDR block holding it. Cuts where a run's block would swallow a neighbouring run aren't allowed
    function Get-BruteForceBest ([object[]]$Block, [int]$MaxEntries, [int64]$Tolerance = -1) {
        [array]$Sorted = $Block | Sort-Object -Property StartAddress
        $Best = $null
        for ([int]$Mask = 0; $Mask -lt [Math]::Pow(2, $Sorted.Count - 1); $Mask++) {
            $Runs = [System.Collections.Generic.List[object]]::new()
            [int]$RunStart = 0
            for ([int]$i = 0; $i -lt $Sorted.Count; $i++) {
                if ($i -eq $Sorted.Count - 1 -or ($Mask -band (1 -shl $i))) {
                    [int64]$DifferentBits = $Sorted[$RunStart].StartAddress -bxor $Sorted[$i].EndAddress
                    [int64]$Size = 1
                    while ($Size -le $DifferentBits) { $Size = $Size -shl 1 }
                    [int64]$Network = $Sorted[$RunStart].StartAddress - ($Sorted[$RunStart].StartAddress % $Size)
                    [int64]$Covered = 0
                    for ([int]$j = $RunStart; $j -le $i; $j++) { $Covered += $Sorted[$j].EndAddress - $Sorted[$j].StartAddress + 1 }
                    # [PSCustomObject], not a hashtable: Windows PowerShell 5.1's Measure-Object can't read hashtable keys
                    $Runs.Add([PSCustomObject]@{Start = $Network; End = $Network + $Size - 1; Exposed = $Size - $Covered})
                    $RunStart = $i + 1
                }
            }
            if ($Runs.Count -gt $MaxEntries) { continue }
            [bool]$Valid = $true
            for ([int]$i = 1; $i -lt $Runs.Count; $i++) {
                if ($Runs[$i].Start -le $Runs[$i - 1].End) { $Valid = $false }
            }
            if ($Tolerance -ne -1 -and ($Runs | Where-Object {$_.Exposed -gt $Tolerance})) { $Valid = $false }
            if (-not $Valid) { continue }
            [int64]$Exposed = ($Runs | Measure-Object -Property Exposed -Sum).Sum
            if ($null -eq $Best -or $Exposed -lt $Best.Exposed -or ($Exposed -eq $Best.Exposed -and $Runs.Count -lt $Best.Count)) {
                $Best = @{Exposed = $Exposed; Count = $Runs.Count}
            }
        }
        $Best
    }

    # rules every answer has to follow, whatever the merging
    function Assert-ValidMerge ([object[]]$Block, [object[]]$Result) {
        # every subnet is kept, once
        ($Result.Subnets | Sort-Object) | Should -Be ($Block.Subnets | Sort-Object)
        [array]$Sorted = $Result | Sort-Object -Property StartAddress
        for ([int]$i = 0; $i -lt $Sorted.Count; $i++) {
            $Entry = $Sorted[$i]
            [int64]$Size = $Entry.EndAddress - $Entry.StartAddress + 1
            # a real CIDR block: power of 2 sized, aligned to its size, and named to match
            ($Size -band ($Size - 1)) | Should -Be 0
            ($Entry.StartAddress % $Size) | Should -Be 0
            (Convert-IPAddressToRange -IPAddress $Entry.Network).StartAddress | Should -Be $Entry.StartAddress
            (Convert-IPAddressToRange -IPAddress $Entry.Network).EndAddress | Should -Be $Entry.EndAddress
            # entries don't overlap
            if ($i -gt 0) {
                $Entry.StartAddress | Should -BeGreaterThan $Sorted[$i - 1].EndAddress
            }
            # holds each of its subnets, and the differential is what's left over
            [array]$Inside = $Block | Where-Object {$Entry.Subnets -contains $_.Network}
            foreach ($Subnet in $Inside) {
                $Subnet.StartAddress | Should -BeGreaterOrEqual $Entry.StartAddress
                $Subnet.EndAddress | Should -BeLessOrEqual $Entry.EndAddress
            }
            [int64]$Covered = ($Inside | ForEach-Object {$_.EndAddress - $_.StartAddress + 1} | Measure-Object -Sum).Sum
            $Entry.Differential | Should -Be ($Size - $Covered)
        }
    }

}

Describe "Merge-NearestRange tests" {

    It "Given a tolerance of 0, it doesn't merge anything" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.1.0/24', '10.0.2.0/24')) -Tolerance 0
        [string[]]$Result.Network | Should -Be @('10.0.1.0/24', '10.0.2.0/24')
    }

    It "Given a tolerance just below the extra addresses, it doesn't merge" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.1.0/24', '10.0.2.0/24')) -Tolerance 511
        $Result.Count | Should -Be 2
    }

    It "Given a tolerance equal to the extra addresses, it merges" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.1.0/24', '10.0.2.0/24')) -Tolerance 512
        $Result.Network | Should -Be '10.0.0.0/22'
        $Result.Differential | Should -Be 512
        [string[]]$Result.Subnets | Should -Be @('10.0.1.0/24', '10.0.2.0/24')
    }

    It "Given a supernet that covers more than the pair, it absorbs every block inside it" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('192.168.0.0/23', '192.168.3.0/24')) -Tolerance 256
        $Result.Network | Should -Be '192.168.0.0/22'
        $Result.Differential | Should -Be 256
    }

    It "Given a MaxEntries, it stops once it's reached" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24', '10.0.200.0/24')) -Tolerance -1 -MaxEntries 3
        $Result.Count | Should -Be 3
        # the cheapest merge is the two closest blocks
        $Result[0].Network | Should -Be '10.0.0.0/22'
    }

    It "Given a MaxEntries, it doesn't overshoot it with a bigger merge" {
        # 10.0.0.0/29 swallows 4 blocks for 4 extra addresses, cheaper per entry than any pair, but only 1 entry needs removing
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/32', '10.0.0.2/32', '10.0.0.4/32', '10.0.0.6/32', '10.1.0.0/32', '10.1.0.2/32')) -Tolerance -1 -MaxEntries 5
        $Result.Count | Should -Be 5
        ($Result | Measure-Object -Property Differential -Sum).Sum | Should -Be 2
    }

    It "Given a MaxEntries that's reached, it still merges supernets that expose no new addresses" {
        # 10.0.0.0/22 + 10.0.4.0/24 + 10.0.6.0/25 reaches 2 entries as 10.0.0.0/21, whose sibling 10.0.8.0/21 merges for free
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/22', '10.0.4.0/24', '10.0.6.0/25', '10.0.8.0/21')) -Tolerance -1 -MaxEntries 2
        $Result.Count | Should -Be 1
        $Result[0].Network | Should -Be '10.0.0.0/20'
        $Result[0].Differential | Should -Be 640
        $Result[0].Subnets.Count | Should -Be 4
    }

    It "Given a MaxEntries it can't reach within tolerance, it warns" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24')) -Tolerance 10 -MaxEntries 1 -WarningVariable Warnings -WarningAction SilentlyContinue
        $Result.Count | Should -Be 3
        $Warnings | Should -Not -BeNullOrEmpty
    }

    It "Given blocks out of order, it still merges neighbours" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.2.0/24', '10.0.1.0/24')) -Tolerance 512
        $Result.Network | Should -Be '10.0.0.0/22'
    }

    It "Keeps every subnet when merging" {
        [string[]]$Subnets = @('13.65.25.19/32', '13.66.60.119/32', '13.66.143.220/30', '13.66.202.14/32', '13.67.10.124/30', '13.69.109.132/30')
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock $Subnets) -Tolerance -1 -MaxEntries 2
        $Result.Count | Should -Be 2
        ($Result.Subnets | Sort-Object) | Should -Be ($Subnets | Sort-Object)
    }

    It "Given a greedy trap, it doesn't merge more than it needs to" {
        # merging the closest pair each time ends with 172.20.0.0/20 and 172.20.16.0/22 (3 entries, 3072 extra),
        # but keeping .17 and .19 separate uses all 4 entries for only 2560 extra
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('172.20.0.0/24', '172.20.4.0/24', '172.20.8.0/23', '172.20.11.0/24', '172.20.13.0/24', '172.20.17.0/24', '172.20.19.0/24', '172.20.64.0/24')) -Tolerance -1 -MaxEntries 4
        [string[]]($Result.Network | Sort-Object) | Should -Be @('172.20.0.0/20', '172.20.17.0/24', '172.20.19.0/24', '172.20.64.0/24')
        ($Result | Measure-Object -Property Differential -Sum).Sum | Should -Be 2560
    }

    It "Given a MaxEntries bigger than the input, it doesn't merge anything" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24')) -Tolerance -1 -MaxEntries 10
        $Result.Count | Should -Be 3
        ($Result | Measure-Object -Property Differential -Sum).Sum | Should -Be 0
    }

    It "Given a single block, it returns it unchanged" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24')) -Tolerance -1 -MaxEntries 1
        $Result.Network | Should -Be '10.0.0.0/24'
        $Result.Differential | Should -Be 0
    }

    It "Given only a Tolerance, it finds the fewest entries within it" {
        # .0 + .2 + .4 fit a /21 for 1280 extra, but .8 would need a /20 for 3328 extra, so 2 entries
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24', '10.0.2.0/24', '10.0.4.0/24', '10.0.8.0/24')) -Tolerance 1280
        [string[]]$Result.Network | Should -Be @('10.0.0.0/21', '10.0.8.0/24')
        $Result[0].Differential | Should -Be 1280
    }

    It "Given only a Tolerance, no supernet exposes more than it" {
        [array]$Block = Get-RandomBlock -Seed 1 -Count 12
        [array]$Result = Merge-NearestRange -IPRange $Block -Tolerance 300
        $Result | ForEach-Object { $_.Differential | Should -BeLessOrEqual 300 }
        Assert-ValidMerge $Block $Result
    }

    It "Given whole address space blocks, it can merge up to 0.0.0.0/0" {
        [array]$Result = Merge-NearestRange -IPRange (Get-TestBlock @('0.0.0.0/32', '255.255.255.255/32')) -Tolerance -1 -MaxEntries 1
        $Result.Network | Should -Be '0.0.0.0/0'
        $Result.Differential | Should -Be 4294967294
    }

    It "Given blocks without Differential or Subnets, it fills them in" {
        [array]$Result = Merge-NearestRange -IPRange (Convert-IPAddressToRange -IPAddress @('10.0.1.0/24', '10.0.4.0/24')) -Tolerance 0
        $Result.Count | Should -Be 2
        $Result[0].Differential | Should -Be 0
        $Result[0].Differential | Should -BeOfType [int64]
        , $Result[0].Subnets | Should -BeOfType [string[]]
        [string[]]$Result[0].Subnets | Should -Be @('10.0.1.0/24')
    }

    It "Given a block that isn't CIDR-aligned, it'll throw" {
        # 10.0.0.1 - 10.0.0.2 is a power of 2 in size but doesn't start on a multiple of it
        $Block = [PSCustomObject]@{Network = '10.0.0.1'; StartAddress = 167772161; EndAddress = 167772162 }
        { Merge-NearestRange -IPRange @($Block) } | Should -Throw ([WildcardPattern]::Escape('Block [10.0.0.1] is not a CIDR-aligned block'))
    }

    It "Given a block that isn't a power of 2 in size, it'll throw" {
        $Block = [PSCustomObject]@{Network = '10.0.0.0'; StartAddress = 167772160; EndAddress = 167772162 }
        { Merge-NearestRange -IPRange @($Block) } | Should -Throw ([WildcardPattern]::Escape('Block [10.0.0.0] is not a CIDR-aligned block'))
    }

    It "Given nested blocks, it'll throw" {
        { Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/23', '10.0.1.0/24')) } | Should -Throw ([WildcardPattern]::Escape('Block [10.0.1.0/24] overlaps block [10.0.0.0/23]'))
    }

    It "Given duplicate blocks, it'll throw" {
        { Merge-NearestRange -IPRange (Get-TestBlock @('10.0.0.0/24', '10.0.0.0/24')) } | Should -Throw ([WildcardPattern]::Escape('Block [10.0.0.0/24] overlaps block [10.0.0.0/24]'))
    }

    Context "Compared with a brute force search" {

        # 8 - 11 blocks is enough for merging the closest pair to go wrong on about 1 in 3 seeds
        $RandomCases = foreach ($Seed in 1..40) {
            @{Seed = $Seed; Count = 8 + ($Seed % 4)}
        }

        It "Given random blocks (seed <Seed>), every MaxEntries matches the least extra addresses possible" -TestCases $RandomCases {
            [array]$Block = Get-RandomBlock -Seed $Seed -Count $Count
            for ([int]$MaxEntries = 1; $MaxEntries -le $Count; $MaxEntries++) {
                $Expected = Get-BruteForceBest -Block $Block -MaxEntries $MaxEntries
                [array]$Result = Merge-NearestRange -IPRange $Block -Tolerance -1 -MaxEntries $MaxEntries
                ($Result | Measure-Object -Property Differential -Sum).Sum | Should -Be $Expected.Exposed -Because "MaxEntries $MaxEntries"
                $Result.Count | Should -Be $Expected.Count -Because "MaxEntries $MaxEntries"
                Assert-ValidMerge $Block $Result
            }
        }

        It "Given random blocks (seed <Seed>) and a Tolerance, it matches the least extra addresses possible" -TestCases $RandomCases {
            [array]$Block = Get-RandomBlock -Seed $Seed -Count $Count
            $Expected = Get-BruteForceBest -Block $Block -MaxEntries ($Count - 1) -Tolerance 512
            [array]$Result = Merge-NearestRange -IPRange $Block -Tolerance 512 -MaxEntries ($Count - 1) -WarningAction SilentlyContinue
            if ($null -ne $Expected) {
                ($Result | Measure-Object -Property Differential -Sum).Sum | Should -Be $Expected.Exposed
                $Result.Count | Should -Be $Expected.Count
            }
            $Result | ForEach-Object { $_.Differential | Should -BeLessOrEqual 512 }
            Assert-ValidMerge $Block $Result
        }

    }

}
