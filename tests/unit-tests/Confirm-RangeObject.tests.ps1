BeforeAll {

    [object]$BadObject = [PSCustomObject]@{
        Network      = '192.168.1.0/24'
        StartAddress = 3232235776
        EndAddress   = 3232236031
        BadProperty  = $true
    }

    [object]$ValidObject = [PSCustomObject]@{
        Network      = '192.168.1.0/24'
        StartAddress = 3232235776
        EndAddress   = 3232236031
    }

    # helpers aren't exported, so load them directly
    Get-ChildItem $PSScriptRoot\..\..\PSSupernet\private\*.ps1 | ForEach-Object { . $_.FullName }

}

Describe "Confirm-RangeObject tests" {

    $BadParameterCases = @(
        @{Parameter = 'string'; Value = [string]"I'm a bad parameter"; Message = 'Invalid properties in object: missing [Network, StartAddress, EndAddress]; unexpected [Length]' }
        @{Parameter = 'int'; Value = [int]666; Message = 'Invalid properties in object: missing [Network, StartAddress, EndAddress]' } # no properties at all
    )

    $ThrowCases = @(
        @{Property = 'Network'; MockObject = [PSCustomObject]@{Network = '192.168.1'; StartAddress = 3232235776; EndAddress = 3232236031 } }
        @{Property = 'StartAddress'; MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = '192.168.1.0'; EndAddress = 3232236031 } }
        @{Property = 'EndAddress'; MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = 4294967296 } }
        @{Property = 'StartAddress after EndAddress'; MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232236031; EndAddress = 3232235776 } }
    )

    $NullParameterCases = @(
        @{Property = 'Network'; MockObject = [PSCustomObject]@{Network = $null; StartAddress = 3232235776; EndAddress = 3232236031 } }
        @{Property = 'StartAddress'; MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = $null; EndAddress = 3232236031 } }
        @{Property = 'EndAddress'; MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = $null } }
    )

    It "Given <Parameter> instead of an object, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value,
            $Message
        )
        # -Throw matches with wildcards, so escape the [ ] in the message
        { Confirm-RangeObject -RangeObject $Value } | Should -Throw ([WildcardPattern]::Escape($Message))
    }

    It "Given an object with an empty <Property> property, it'll throw" -TestCases $NullParameterCases {
        param (
            $MockObject
        )
        { Confirm-RangeObject -RangeObject $MockObject } | Should -Throw -ExceptionType ([System.Management.Automation.RuntimeException])
    }

    It "Given an object with an invalid <Property> property, it'll throw" -TestCases $ThrowCases {
        param(
            $MockObject
        )
        { Confirm-RangeObject -RangeObject $MockObject } | Should -Throw -ExceptionType ([System.Management.Automation.RuntimeException])
    }

    It "Given an object with an unexpected property, it'll throw" {
        { Confirm-RangeObject -RangeObject $BadObject } | Should -Throw ([WildcardPattern]::Escape('Invalid properties in object: unexpected [BadProperty]'))
    }

    It "Given an object with valid parameters, it'll return true" {
        Confirm-RangeObject -RangeObject $ValidObject | Should -Be $true
    }

    It "Given the output of Convert-IPAddressToRange, it'll return true" {
        Confirm-RangeObject -RangeObject (Convert-IPAddressToRange -IPAddress '10.0.0.0/8') | Should -Be $true
    }
}
