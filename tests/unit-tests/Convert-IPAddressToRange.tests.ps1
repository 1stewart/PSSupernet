BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

}

Describe "Convert-IPAddressToRange tests" {

    $BadParameterCases = @(
        @{Value = [string]'abcde' } # just text
        @{Value = [int]123 } # number
        @{Value = [string]'2555.255.255.255/24' } # invalid IP
        @{Value = [string]'256.0.0.0/24' } # octet too large
        @{Value = [string]'10.0.0.0/33' } # CIDR too large
    )

    $ValidValueCases = @(
        @{Value = '192.168.1.0/24'; Start = 3232235776; End = 3232236031 }
        @{Value = '2.26.95.132/19'; Start = 35274752; End = 35282943 } # host bits set, 2.26.64.0 - 2.26.95.255
        @{Value = '10.0.0.1/32'; Start = 167772161; End = 167772161 }
        @{Value = '0.0.0.0/0'; Start = 0; End = 4294967295 }
        @{Value = '10.0.0.1'; Start = 167772161; End = 167772161 } # no CIDR, a single host
    )

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value
        )
        { Convert-IPAddressToRange -IPAddress $Value } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given a valid parameter value, it returns an object with all three properties" -TestCases $ValidValueCases {
        param (
            $Value
        )
        $((Convert-IPAddressToRange -IPAddress $Value) | Get-Member -MemberType NoteProperty).Name | Sort-Object | Should -Be @('EndAddress', 'Network', 'StartAddress')
    }

    It "Given <Value>, it returns the expected start and end addresses" -TestCases $ValidValueCases {
        param (
            $Value,
            $Start,
            $End
        )
        $Range = Convert-IPAddressToRange -IPAddress $Value
        $Range.Network | Should -Be $Value
        $Range.StartAddress | Should -Be $Start
        $Range.EndAddress | Should -Be $End
    }

    It "Given multiple values, it returns one object per value" {
        (Convert-IPAddressToRange -IPAddress @('192.168.1.0/24', '192.168.2.0/24')).Count | Should -Be 2
    }

}
