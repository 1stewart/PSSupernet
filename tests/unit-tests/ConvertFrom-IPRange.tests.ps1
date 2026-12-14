BeforeAll {

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

    function Get-TestRange ([string]$Start, [string]$End) {
        @{StartAddress = Convert-IPAddressToInteger -IPAddress $Start; EndAddress = Convert-IPAddressToInteger -IPAddress $End}
    }

}

Describe "ConvertFrom-IPRange tests" {

    $BadParameterCases = @(
        @{Start = -1; End = 10 } # below range
        @{Start = 0; End = 4294967296 } # above range
        @{Start = 'abc'; End = 10 } # not a number
    )

    $ValidValueCases = @(
        @{Start = '10.0.0.0'; End = '10.0.3.255'; Result = @('10.0.0.0/22') }
        @{Start = '10.0.1.0'; End = '10.0.2.255'; Result = @('10.0.1.0/24', '10.0.2.0/24') }
        @{Start = '10.0.1.0'; End = '10.0.4.255'; Result = @('10.0.1.0/24', '10.0.2.0/23', '10.0.4.0/24') }
        @{Start = '192.168.98.0'; End = '192.168.105.255'; Result = @('192.168.98.0/23', '192.168.100.0/22', '192.168.104.0/23') }
        @{Start = '10.0.0.5'; End = '10.0.0.5'; Result = @('10.0.0.5/32') }
        @{Start = '0.0.0.0'; End = '255.255.255.255'; Result = @('0.0.0.0/0') }
    )

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Start,
            $End
        )
        { ConvertFrom-IPRange -StartAddress $Start -EndAddress $End } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given a start after the end, it'll throw" {
        { ConvertFrom-IPRange -StartAddress 10 -EndAddress 5 } | Should -Throw -ExceptionType ([System.Management.Automation.RuntimeException])
    }

    It "Given <Start> - <End>, it returns <Result>" -TestCases $ValidValueCases {
        param (
            $Start,
            $End,
            $Result
        )
        $Range = Get-TestRange $Start $End
        [string[]](ConvertFrom-IPRange @Range).Network | Should -Be $Result
    }

    It "Given <Start> - <End>, the blocks cover exactly the range with no gaps" -TestCases $ValidValueCases {
        param (
            $Start,
            $End
        )
        $Range = Get-TestRange $Start $End
        [array]$Blocks = ConvertFrom-IPRange @Range
        $Blocks[0].StartAddress | Should -Be $Range.StartAddress
        $Blocks[-1].EndAddress | Should -Be $Range.EndAddress
        for ($i = 1; $i -lt $Blocks.Count; $i++) {
            $Blocks[$i].StartAddress | Should -Be ($Blocks[$i - 1].EndAddress + 1)
        }
    }

    It "Accepts pipeline input by property name" {
        [string[]]([PSCustomObject](Get-TestRange '10.0.0.0' '10.0.1.255') | ConvertFrom-IPRange).Network | Should -Be @('10.0.0.0/23')
    }

}
