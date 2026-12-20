# variables set in BeforeAll are used in the It blocks, which PSScriptAnalyzer cannot follow
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

    # sorted blocks in the shape Merge-NearestRange passes in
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

    # 10.0.0.0/20 splits in to 10.0.0.0/22 (.0 and .2, 512 extra) and 10.0.8.0/24
    [array]$Block = Get-TestBlock @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24')

}

Describe "Get-RangeNode tests" {

    It "Given a single block, it returns a leaf" {
        $Node = Get-RangeNode -Block $Block -First 2 -Last 2 -MaxEntries 3
        $Node.Leaves | Should -Be 1
        $Node.Covered | Should -Be 256
        $Node.FewestEntries | Should -Be 1
        $Node.FewestExposed | Should -Be 0
        $Node.Exposed | Should -Be @([double]::PositiveInfinity, 0)
        $Node.ContainsKey('Left') | Should -Be $false
    }

    It "Given a leaf with an existing Differential, it carries it" {
        [array]$Merged = Get-TestBlock @('10.0.0.0/22')
        $Merged[0].Differential = [int64]512
        $Node = Get-RangeNode -Block $Merged -First 0 -Last 0
        $Node.Covered | Should -Be 512
        $Node.FewestExposed | Should -Be 512
    }

    It "Given a run of blocks, it uses the smallest CIDR block holding them" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1
        $Node.Network | Should -Be 167772160 # 10.0.0.0
        $Node.Size | Should -Be 4096 # /20
        $Node.Covered | Should -Be 768
        $Node.SingleExposed | Should -Be 3328
    }

    It "Given a run of blocks, it splits them between the two halves" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1
        $Node.Leaves | Should -Be 3
        $Node.Left.First | Should -Be 0
        $Node.Left.Last | Should -Be 1
        $Node.Left.Size | Should -Be 1024 # 10.0.0.0/22
        $Node.Left.SingleExposed | Should -Be 512
        $Node.Right.First | Should -Be 2
        $Node.Right.Leaves | Should -Be 1
    }

    It "Given a MaxEntries, it records the least exposed for each entry count" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1 -MaxEntries 3
        # 1: the whole /20, 2: the /22 and the /24, 3: nothing merged
        $Node.Exposed | Should -Be @([double]::PositiveInfinity, 3328, 512, 0)
        # entries taken from the left half for 2 and 3
        $Node.Choice[2] | Should -Be 1
        $Node.Choice[3] | Should -Be 2
    }

    It "Given a MaxEntries below the number of blocks, the table stops at it" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1 -MaxEntries 2
        $Node.Exposed.Count | Should -Be 3
    }

    It "Given no MaxEntries, it doesn't build the table" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1
        $Node.ContainsKey('Exposed') | Should -Be $false
        $Node.ContainsKey('Choice') | Should -Be $false
    }

    It "Given a Tolerance the whole block is over, 1 entry is impossible" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance 1000 -MaxEntries 3
        [double]::IsInfinity($Node.Exposed[1]) | Should -Be $true
        $Node.Exposed[2] | Should -Be 512
    }

    It "Given a Tolerance, it records the fewest entries within it" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance 1000
        $Node.FewestSingle | Should -Be $false
        $Node.Left.FewestSingle | Should -Be $true
        $Node.FewestEntries | Should -Be 2
        $Node.FewestExposed | Should -Be 512
    }

    It "Given a Tolerance of 0, it doesn't merge anything" {
        $Node = Get-RangeNode -Block $Block -First 0 -Last 2
        $Node.FewestEntries | Should -Be 3
        $Node.FewestExposed | Should -Be 0
    }

}
