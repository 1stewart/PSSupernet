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
    $Root = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1 -MaxEntries 3

}

Describe "Get-RangeNodeLimitedEntry tests" {

    $CountCases = @(
        @{Count = 1; Result = @('10.0.0.0/20') }
        @{Count = 2; Result = @('10.0.0.0/22', '10.0.8.0/24') }
        @{Count = 3; Result = @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24') }
    )

    It "Given a Count of <Count>, it returns the best <Count> entries" -TestCases $CountCases {
        [array]$Entry = Get-RangeNodeLimitedEntry -Node $Root -Block $Block -Count $Count
        [string[]]$Entry.Network | Should -Be $Result
    }

    It "Given a leaf, it returns the input block unchanged" {
        [array]$Entry = Get-RangeNodeLimitedEntry -Node $Root.Right -Block $Block -Count 1
        $Entry.Count | Should -Be 1
        $Entry[0] | Should -Be $Block[2]
    }

    It "Given a Count below 1, it'll throw" {
        { Get-RangeNodeLimitedEntry -Node $Root -Block $Block -Count 0 } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

}
