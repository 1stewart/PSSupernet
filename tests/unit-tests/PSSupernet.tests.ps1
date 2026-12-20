BeforeAll {

    Import-Module $PSScriptRoot\..\..\PSSupernet\PSSupernet.psd1 -Force

}

Describe "PSSupernet tests" {

    It "Imports successfully" {
        Get-Module PSSupernet | Should -Not -BeNullOrEmpty
    }

    It "Imports with the expected name" {
        (Get-Module PSSupernet).Name | Should -Be 'PSSupernet'
    }

    It "Imports with the expected version" {
        (Get-Module PSSupernet).Version | Should -Be '2.0.0'
    }

    It "Imports with the expected description" {
        (Get-Module PSSupernet).Description | Should -Be 'PowerShell module for calculating supernets from subnets'
    }

    It "Imports with the expected GUID" {
        (Get-Module PSSupernet).Guid | Should -Be '4049ea80-04ac-412f-ac33-7b39d4d7d8ea'
    }

    It "Imports with the expected tags" {
        (Get-Module PSSupernet).Tags | Select-Object -Unique | Should -Be @('Networking','Network','Supernet','IP','Subnet')
    }

    It "Imports with the expected project URI" {
        (Get-Module PSSupernet).ProjectUri | Should -Be 'https://github.com/1stewart/pssupernet'
    }

    It "Imports with the expected license URI" {
        (Get-Module PSSupernet).LicenseUri | Should -Be 'https://github.com/1stewart/pssupernet/blob/master/LICENSE'
    }

    It "Fails to import if a function file can't be loaded" {
        $TempModule = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ([guid]::NewGuid())
        Copy-Item -Path "$PSScriptRoot/../../PSSupernet" -Destination $TempModule -Recurse
        try {
            Set-Content -Path (Join-Path $TempModule 'private/Merge-NearestRange.ps1') -Value 'throw "broken"'
            { Import-Module (Join-Path $TempModule 'PSSupernet.psd1') -Force -ErrorAction Stop } | Should -Throw '*Merge-NearestRange*'
        } finally {
            Remove-Module PSSupernet -ErrorAction SilentlyContinue
            Remove-Item -Path $TempModule -Recurse -Force
            Import-Module $PSScriptRoot/../../PSSupernet/PSSupernet.psd1 -Force
        }
    }

    It "Exports only ConvertTo-Supernet" {
        @((Get-Module PSSupernet).ExportedCommands.Keys) | Should -Be @('ConvertTo-Supernet')
    }

}