BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

}

Describe "Convert-IntegerToIPAddress tests" {

    $BadParameterCases = @(
        @{Value = 'abcde' } # just text
        @{Value = -1 } # below range
        @{Value = 4294967296 } # above range
    )

    $ValidValueCases = @(
        @{Value = 0; Result = '0.0.0.0' }
        @{Value = 256; Result = '0.0.1.0' }
        @{Value = 3232235777; Result = '192.168.1.1' }
        @{Value = 4294967295; Result = '255.255.255.255' }
    )

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value
        )
        { Convert-IntegerToIPAddress -Integer $Value } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given <Value>, it returns <Result>" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result
        )
        Convert-IntegerToIPAddress -Integer $Value | Should -Be $Result
    }

    It "Round trips with Convert-IPAddressToInteger" {
        Convert-IntegerToIPAddress -Integer (Convert-IPAddressToInteger -IPAddress '13.106.57.196') | Should -Be '13.106.57.196'
    }

}
