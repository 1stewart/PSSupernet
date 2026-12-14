@{

    # Script module or binary module file associated with this manifest.
    RootModule        = 'PSSupernet.psm1'

    # Version number of this module.
    ModuleVersion     = '2.0.0'

    # ID used to uniquely identify this module
    GUID              = '4049ea80-04ac-412f-ac33-7b39d4d7d8ea'

    # Author of this module
    Author            = 'Stewart L'

    # Copyright statement for this module
    Copyright         = '(c) 2021 Stewart L. All rights reserved.'

    # Description of the functionality provided by this module
    Description       = 'PowerShell module for calculating supernets from subnets'

    # Minimum version of the Windows PowerShell engine required by this module
    PowerShellVersion = '5.0'

    # Functions to export from this module
    FunctionsToExport = @('ConvertTo-Supernet')

    # Cmdlets to export from this module
    CmdletsToExport   = ''

    # Aliases to export from this module
    AliasesToExport   = ''

    # Private data to pass to the module specified in RootModule/ModuleToProcess. This may also contain a PSData hashtable with additional module metadata used by PowerShell.
    PrivateData       = @{

        PSData = @{

            # Tags applied to this module. These help with module discovery in online galleries.
            Tags         = @('Networking', 'Network', 'Supernet', 'IP', 'Subnet')

            # A URL to the license for this module.
            LicenseUri   = 'https://github.com/1stewart/pssupernet/blob/master/LICENSE'

            # A URL to the main website for this project.
            ProjectUri   = 'https://github.com/1stewart/pssupernet'

            # ReleaseNotes of this module
            ReleaseNotes = @'
2.0.0
- Breaking: -Tolerance now defaults to 0 (exact merges only) instead of -1 (always supernet). Use -MaxEntries to merge without a tolerance limit.
- Breaking: output is one object per supernet with Subnets, Supernet and Differential properties.
- Breaking: only ConvertTo-Supernet is exported; helper functions are private.
- Breaking: -KeepInvalid is replaced by the -MergedOnly switch. -KeepInvalid $false becomes -MergedOnly. Duplicate or nested subnets no longer count as merged.
- Breaking: -Format JSON always outputs an array, even for a single supernet.
- The module now fails to import if any of its files fail to load, instead of loading partially.
- Added -MaxEntries to fit the output in to a given size, exposing the fewest extra addresses possible.
- Overlapping and adjacent subnets are always combined in to the fewest exact CIDR blocks.
'@

        } # End of PSData hashtable

    } # End of PrivateData hashtable
}