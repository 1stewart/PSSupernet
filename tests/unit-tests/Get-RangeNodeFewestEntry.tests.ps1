# variables set in BeforeAll are used in the It blocks, which PSScriptAnalyzer cannot follow
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

    [array]$Block = foreach ($Range in (Convert-IPAddressToRange -IPAddress @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24'))) {
        [PSCustomObject]@{
            Network = $Range.Network
            StartAddress = $Range.StartAddress
            EndAddress = $Range.EndAddress
            Differential = [int64]0
            Subnets = [string[]]@($Range.Network)
        }
    }

}

Describe "Get-RangeNodeFewestEntry tests" {

    $ToleranceCases = @(
        @{Tolerance = 0; Result = @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24') } # nothing within tolerance
        @{Tolerance = 1000; Result = @('10.0.0.0/22', '10.0.8.0/24') } # the /22 fits, the /20 doesn't
        @{Tolerance = -1; Result = @('10.0.0.0/20') } # no limit
    )

    It "Given a Tolerance of <Tolerance>, it returns the fewest entries within it" -TestCases $ToleranceCases {
        $Root = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance $Tolerance
        [array]$Entry = Get-RangeNodeFewestEntry -Node $Root -Block $Block
        [string[]]$Entry.Network | Should -Be $Result
        $Entry.Count | Should -Be $Root.FewestEntries
        ($Entry | Measure-Object -Property Differential -Sum).Sum | Should -Be $Root.FewestExposed
    }

    It "Given a leaf, it returns the input block unchanged" {
        $Leaf = Get-RangeNode -Block $Block -First 1 -Last 1
        Get-RangeNodeFewestEntry -Node $Leaf -Block $Block | Should -Be $Block[1]
    }

}
