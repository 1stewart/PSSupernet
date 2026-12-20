# variables set in BeforeAll are used in the It blocks, which PSScriptAnalyzer cannot follow
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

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
        # -Throw matches with wildcards, so escape the [ ] in the message
        { Confirm-RangeObject -RangeObject $Value } | Should -Throw ([WildcardPattern]::Escape($Message))
    }

    It "Given an object with an empty <Property> property, it'll throw" -TestCases $NullParameterCases {
        { Confirm-RangeObject -RangeObject $MockObject } | Should -Throw -ExceptionType ([System.Management.Automation.RuntimeException])
    }

    It "Given an object with an invalid <Property> property, it'll throw" -TestCases $ThrowCases {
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

    It "Given a valid hashtable, it'll return true" {
        Confirm-RangeObject -RangeObject @{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = 3232236031 } | Should -Be $true
    }

    It "Given a hashtable with an unexpected key, it'll throw" {
        { Confirm-RangeObject -RangeObject @{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = 3232236031; BadKey = 1 } } | Should -Throw ([WildcardPattern]::Escape('Invalid properties in object: unexpected [BadKey]'))
    }

    It "Given valid Differential and Subnets properties, it'll return true" {
        $MockObject = [PSCustomObject]@{Network = '192.168.0.0/23'; StartAddress = 3232235520; EndAddress = 3232236031; Differential = [int64]256; Subnets = [string[]]@('192.168.0.0/24') }
        Confirm-RangeObject -RangeObject $MockObject | Should -Be $true
    }

    $DifferentialCases = @(
        @{Case = 'negative'; Value = [int64]-1 }
        @{Case = 'larger than the range'; Value = [int64]257 }
        @{Case = 'not an integer'; Value = [double]1.5 }
        @{Case = 'a string'; Value = '1' }
        @{Case = 'null'; Value = $null }
    )

    It "Given a Differential that's <Case>, it'll throw" -TestCases $DifferentialCases {
        $MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = 3232236031; Differential = $Value }
        { Confirm-RangeObject -RangeObject $MockObject } | Should -Throw ([WildcardPattern]::Escape('Property [Differential] is not an integer between 0 and the range size [256]') + '*')
    }

    $SubnetCases = @(
        @{Case = 'a single invalid network'; Value = '192.168.1' }
        @{Case = 'an invalid network in a list'; Value = [string[]]@('192.168.1.0/24', '192.168.1.0/33') }
    )

    It "Given Subnets holding <Case>, it'll throw" -TestCases $SubnetCases {
        $MockObject = [PSCustomObject]@{Network = '192.168.1.0/24'; StartAddress = 3232235776; EndAddress = 3232236031; Subnets = $Value }
        { Confirm-RangeObject -RangeObject $MockObject } | Should -Throw ([WildcardPattern]::Escape('Property [Subnets] contains an invalid network') + '*')
    }
}
