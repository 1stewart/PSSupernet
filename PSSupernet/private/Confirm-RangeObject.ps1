function Confirm-RangeObject {
    <#
    .SYNOPSIS
        Validates that an object describes an IP range correctly.

    .DESCRIPTION
        Checks that the object has the three required properties (Network,
        StartAddress, EndAddress), plus optionally Differential and Subnets
        (added by Merge-NearestRange), and nothing else. Each must have a
        sensible value:
          - Network is a valid IPv4 address (octets 0-255, no leading
            zeros), optionally with a CIDR prefix of /0 to /32.
          - StartAddress and EndAddress are whole numbers from 0 to 4294967295.
          - StartAddress is not greater than EndAddress.
          - Differential, if present, is a whole number from 0 to the size
            of the range.
          - Subnets, if present, holds only valid networks in the same
            format as Network.
        Accepts a [pscustomobject], a class instance or a hashtable.
        Returns $true when every check passes and throws on the first failure.

    .PARAMETER RangeObject
        The object to validate.

    .EXAMPLE
        $Range = [pscustomobject]@{
            Network      = '192.168.1.0/24'
            StartAddress = 3232235777   # 192.168.1.1
            EndAddress   = 3232236030   # 192.168.1.254
        }
        Confirm-RangeObject -RangeObject $Range
        True
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [object]$RangeObject
    )

    # The properties a valid range object must have.
    [array]$RequiredProperties = @('Network','StartAddress','EndAddress')

    # Properties Merge-NearestRange adds. They're allowed but not required.
    [array]$OptionalProperties = @('Differential','Subnets')

    # Types that hold whole numbers. Doubles, decimals, bools and strings are
    # deliberately left out.
    $IntegerTypes = @([byte],[sbyte],[int16],[uint16],[int32],[uint32],[int64],[uint64])

    # Same octet pattern as Convert-IPAddressToInteger, so both functions
    # agree on what a valid address is (0-255, no leading zeros). The
    # optional prefix at the end allows /0 to /32:
    #   [0-9]      -> 0-9
    #   [12][0-9]  -> 10-29
    #   3[0-2]     -> 30-32
    $NetworkPattern = '^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(/([0-9]|[12][0-9]|3[0-2]))?$'

    # Get property names in a way that works for any input.
    # Hashtables keep their "properties" as keys, while pscustomobjects and
    # class instances expose them through PSObject.Properties. @() makes sure
    # we always get an array, even when it is empty. ForEach-Object is used
    # rather than .Name because member access on an empty collection returns
    # $null, which @() would turn in to a one-item array.
    if ($RangeObject -is [System.Collections.IDictionary]) {
        $PropertyNames = @($RangeObject.Keys)
    } else {
        $PropertyNames = @($RangeObject.PSObject.Properties | ForEach-Object { $_.Name })
    }

    # Report missing and extra properties separately, by name.
    # -notin is case-insensitive, like PowerShell property names.
    $Missing = @($RequiredProperties | Where-Object { $_ -notin $PropertyNames })
    $Extra   = @($PropertyNames      | Where-Object { $_ -notin $RequiredProperties -and $_ -notin $OptionalProperties })

    if ($Missing.Count -gt 0 -or $Extra.Count -gt 0) {
        $Problems = @()
        if ($Missing.Count -gt 0) { $Problems += 'missing [{0}]' -f ($Missing -join ', ') }
        if ($Extra.Count   -gt 0) { $Problems += 'unexpected [{0}]' -f ($Extra -join ', ') }
        throw "Invalid properties in object: {0}" -f ($Problems -join '; ')
    }

    foreach ($Property in $RequiredProperties) {
        # Read the property whose name is in $Property, e.g. $RangeObject.Network.
        # Member access works on hashtables too, where it reads the key.
        $Value = $RangeObject.$Property

        if ($null -eq $Value) {
            # Each property must have a value.
            throw "Property [{0}] is null" -f $Property

        } elseif ($Property -eq 'Network') {
            if ([string]$Value -notmatch $NetworkPattern) {
                throw "Property [{0}] is not a valid IPv4 address or CIDR network (e.g. 192.168.1.0/24) [{1}]" -f $Property, $Value
            }

        } elseif ($Property -in @('StartAddress','EndAddress')) {
            # Accept only whole-number types in the 32-bit range.
            # This matches what Convert-IntegerToIPAddress accepts.
            if (-not ($Value.GetType() -in $IntegerTypes -and $Value -ge 0 -and $Value -le 4294967295)) {
                throw "Property [{0}] is not an integer IP address between 0 and 4294967295 [{1}]" -f $Property, $Value
            }
        }
    }

    # A range can't end before it starts.
    if ($RangeObject.StartAddress -gt $RangeObject.EndAddress) {
        throw "StartAddress [{0}] is after EndAddress [{1}]" -f $RangeObject.StartAddress, $RangeObject.EndAddress
    }

    # Differential counts extra addresses inside the range, so it can't be
    # negative or bigger than the range itself.
    if ('Differential' -in $PropertyNames) {
        $Value = $RangeObject.Differential
        [int64]$RangeSize = $RangeObject.EndAddress - $RangeObject.StartAddress + 1
        if ($null -eq $Value -or -not ($Value.GetType() -in $IntegerTypes -and $Value -ge 0 -and $Value -le $RangeSize)) {
            throw "Property [Differential] is not an integer between 0 and the range size [{0}] [{1}]" -f $RangeSize, $Value
        }
    }

    # Every entry in Subnets must be a network in the same format as Network.
    # @() handles a single string as well as an array. An empty list passes.
    if ('Subnets' -in $PropertyNames) {
        foreach ($Subnet in @($RangeObject.Subnets)) {
            if ([string]$Subnet -notmatch $NetworkPattern) {
                throw "Property [Subnets] contains an invalid network [{0}]" -f $Subnet
            }
        }
    }

    # Every check passed.
    return $true
}