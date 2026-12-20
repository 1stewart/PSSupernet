# pre-commit hook: runs the Pester unit tests in tests/unit-tests with code coverage.
$ErrorActionPreference = 'Stop'
Import-Module Pester -MinimumVersion 6.0.0

# pre-commit runs hooks from the repository root, so relative paths resolve from there.
$PesterConfigurationOptions = @{
    Run = @{
        Exit = $true
        Path = './tests/unit-tests/'
    }
    Output = @{
        Verbosity = 'Detailed'
    }
    CodeCoverage = @{
        Enabled = $true
        Path    = @('PSSupernet/private', 'PSSupernet/public')
    }
}

$PesterConfiguration = New-PesterConfiguration -Hashtable $PesterConfigurationOptions
Invoke-Pester -Configuration $PesterConfiguration
