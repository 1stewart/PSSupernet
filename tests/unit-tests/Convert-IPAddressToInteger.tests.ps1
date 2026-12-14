BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

}

Describe "Convert-IPAddressToInteger tests" {

    $BadParameterCases = @(
        @{Value = [string]'abcde' } # just text
        @{Value = [string]'256.0.0.0' } # octet too large
        @{Value = [string]'10.0.0' } # too few octets
        @{Value = [string]'10.0.0.0/24' } # includes CIDR
    )

    $ValidValueCases = @(
        @{Value = '0.0.0.0'; Result = 0 }
        @{Value = '0.0.1.0'; Result = 256 }
        @{Value = '192.168.1.1'; Result = 3232235777 }
        @{Value = '255.255.255.255'; Result = 4294967295 }
    )

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value
        )
        { Convert-IPAddressToInteger -IPAddress $Value } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given <Value>, it returns <Result>" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result
        )
        Convert-IPAddressToInteger -IPAddress $Value | Should -Be $Result
    }

    It "Given multiple values from the pipeline, it returns one integer per value" {
        @('10.0.0.0', '10.0.0.1') | Convert-IPAddressToInteger | Should -Be @(167772160, 167772161)
    }

}
