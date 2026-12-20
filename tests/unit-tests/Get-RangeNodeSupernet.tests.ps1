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
    $Root = Get-RangeNode -Block $Block -First 0 -Last 2 -Tolerance -1

}

Describe "Get-RangeNodeSupernet tests" {

    It "Given an internal node, it returns the merged entry" {
        $Entry = Get-RangeNodeSupernet -Node $Root.Left -Block $Block
        $Entry.Network | Should -Be '10.0.0.0/22'
        $Entry.StartAddress | Should -Be 167772160
        $Entry.EndAddress | Should -Be 167773183
        $Entry.Differential | Should -Be 512
        [string[]]$Entry.Subnets | Should -Be @('10.0.0.0/24', '10.0.2.0/24')
    }

    It "Given the root node, it covers every subnet" {
        $Entry = Get-RangeNodeSupernet -Node $Root -Block $Block
        $Entry.Network | Should -Be '10.0.0.0/20'
        $Entry.Differential | Should -Be 3328
        [string[]]$Entry.Subnets | Should -Be @('10.0.0.0/24', '10.0.2.0/24', '10.0.8.0/24')
    }

    It "Returns the same properties as the input blocks" {
        $Entry = Get-RangeNodeSupernet -Node $Root -Block $Block
        ($Entry | Get-Member -MemberType NoteProperty).Name | Sort-Object | Should -Be @('Differential', 'EndAddress', 'Network', 'StartAddress', 'Subnets')
    }

}
