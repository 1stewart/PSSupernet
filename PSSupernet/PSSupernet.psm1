# Define load order + only import explicitly imported functions
[array]$Modules = @(
    'private/Confirm-RangeObject.ps1'
    'private/Convert-IntegerToIPAddress.ps1'
    'private/Convert-IPAddressToInteger.ps1'
    'private/Convert-IPAddressToRange.ps1'
    'private/ConvertFrom-IPRange.ps1'
    'private/Get-RangeNode.ps1'
    'private/Get-RangeNodeFewestEntry.ps1'
    'private/Get-RangeNodeLimitedEntry.ps1'
    'private/Get-RangeNodeSupernet.ps1'
    'private/Merge-NearestRange.ps1'
    'private/Split-SequentialIPRange.ps1'
    'public/ConvertTo-Supernet.ps1'
)

# Dot source the files. A file that fails to load stops the import, rather than leaving a half-loaded module
ForEach ($Module in $Modules) {
    $Path = Join-Path -Path $PSScriptRoot -ChildPath $Module
    Try {
        . $Path
    } Catch {
        throw "Failed to import function [$($Path)]: $_"
    }
}
