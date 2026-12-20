function Convert-IPAddressToRange {
    <#
    .SYNOPSIS
        Converts an IPv4 address or CIDR network into a range object.

    .DESCRIPTION
        Works out the first and last addresses of the network that the input
        belongs to and returns them as integers, together with the original
        input. A bare address (no /prefix) is treated as /32, a single host.
        The output has the shape that Confirm-RangeObject checks for.

    .PARAMETER IPAddress
        One or more IPv4 addresses, each optionally followed by a CIDR prefix
        from /0 to /32 (e.g. 192.168.1.0/24). Octets must be 0-255 with no
        leading zeros. Accepts pipeline input.

    .EXAMPLE
        Convert-IPAddressToRange -IPAddress 192.168.1.0/24

        Network        StartAddress EndAddress
        -------        ------------ ----------
        192.168.1.0/24   3232235776 3232236031

    .EXAMPLE
        '10.0.0.0/8', '172.16.5.4' | Convert-IPAddressToRange
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory,ValueFromPipeline)]
        # The same octet pattern as Convert-IPAddressToInteger, plus an
        # optional prefix: 3[0-2] -> 30-32, [12]?[0-9] -> 0-29 (no leading zero).
        [ValidatePattern('^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])(\/(3[0-2]|[12]?[0-9]))?$')]
        [string[]]$IPAddress
    )

    PROCESS {
        foreach ($Range in $IPAddress) {
            # Convert the address part (everything before any '/') to an integer.
            [int64]$Address = Convert-IPAddressToInteger -IPAddress ($Range.Split('/'))[0]

            # An address without a CIDR is a single host.
            [int]$CIDR = 32
            if ($Range.Contains('/')) {
                # Assigning to an [int] variable converts the string '24' to 24.
                $CIDR = ($Range.Split('/'))[1]
            }

            # A /n holds 2^(32-n) addresses, and always starts on a multiple of that size.
            # 1 -shl k is 2^k, e.g. /24 -> 1 -shl 8 = 256 addresses.
            # The [int64] cast matters for /0, where 2^32 is too big for [int].
            [int64]$AddressCount = [int64]1 -shl (32 - $CIDR)

            # Round the address down to the start of its block by subtracting
            # the remainder. E.g. 192.168.1.77/24: 77 past a multiple of 256,
            # so the start is 192.168.1.0.
            [int64]$StartAddress = $Address - ($Address % $AddressCount)

            [PSCustomObject]@{
                Network      = $Range                                  # the input as given
                StartAddress = $StartAddress                           # first address in the block
                EndAddress   = $StartAddress + $AddressCount - 1       # last address in the block
            }
        }
    }
}