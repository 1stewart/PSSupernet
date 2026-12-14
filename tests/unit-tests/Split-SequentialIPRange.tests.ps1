BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

}

Describe "Split-SequentialIPRange tests" {

    $BadParameterCases = @(
        @{Value = [string]'abcde' } # just text
        @{Value = [int]123 } # number
        @{Value = [PSCustomObject]@{Network = '192.168.1.0/24'; EndAddress = 3232236031}} # missing property
        @{Value = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = '192.168.1.255'}} # invalid address in property
    )

    $ValidValueCases = @(
        @{Name = 'sequential /24s and a gap'; Value = @('192.168.1.0/24', '192.168.2.0/24', '192.168.3.0/24', '192.168.10.0/24');
            Result = @(@('192.168.1.0/24', '192.168.2.0/24', '192.168.3.0/24'), @('192.168.10.0/24')) }
        @{Name = 'sequential /28s'; Value = @('10.0.1.90/28', '10.0.1.96/28', '10.0.1.112/28');
            Result = @(, @('10.0.1.90/28', '10.0.1.96/28', '10.0.1.112/28')) }
        @{Name = 'halves of a /24'; Value = @('10.0.0.0/25', '10.0.0.128/25');
            Result = @(, @('10.0.0.0/25', '10.0.0.128/25')) }
        @{Name = 'same third octet, different networks'; Value = @('10.0.0.0/24', '99.0.1.0/24');
            Result = @(@('10.0.0.0/24'), @('99.0.1.0/24')) }
        @{Name = 'overlapping'; Value = @('10.0.1.0/24', '10.0.0.0/16');
            Result = @(, @('10.0.0.0/16', '10.0.1.0/24')) }
        @{Name = 'out of order'; Value = @('10.0.2.0/24', '10.0.0.0/24', '10.0.1.0/24');
            Result = @(, @('10.0.0.0/24', '10.0.1.0/24', '10.0.2.0/24')) }
    )

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value
        )
        { Split-SequentialIPRange -IPRange $Value } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given <Name>, it groups the ranges as expected" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result
        )
        [array]$Collections = Split-SequentialIPRange -IPRange (Convert-IPAddressToRange -IPAddress $Value)
        $Collections.Count | Should -Be $Result.Count
        for ($i = 0; $i -lt $Result.Count; $i++) {
            [string[]]$Collections[$i].Ranges.Network | Should -Be $Result[$i]
        }
    }

    It "Given overlapping ranges, the collection spans the outermost addresses" {
        $Collection = Split-SequentialIPRange -IPRange (Convert-IPAddressToRange -IPAddress @('10.0.0.0/16', '10.0.1.0/24', '10.1.0.0/24'))
        $Collection.StartAddress | Should -Be 167772160 # 10.0.0.0
        $Collection.EndAddress | Should -Be 167837951 # 10.1.0.255
    }

    It "Accepts pipeline input" {
        (Convert-IPAddressToRange -IPAddress @('10.0.0.0/24', '10.0.1.0/24') | Split-SequentialIPRange).Ranges.Count | Should -Be 2
    }

}
