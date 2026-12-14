function Convert-IPAddressToInteger {
    <#
    .SYNOPSIS
        Converts a dotted-decimal IPv4 address into a 32-bit unsigned integer.

    .DESCRIPTION
        This is the reverse of Convert-IntegerToIPAddress. An IPv4 address is
        four 8-bit octets, so the function goes through them from left to
        right. For each octet it shifts the running total 8 bits left to make
        room, then drops the new octet into the empty low 8 bits.

    .PARAMETER IPAddress
        One or more IPv4 addresses in dotted-decimal form (e.g. 192.168.1.1).
        Each octet must be 0-255 with no leading zeros. Accepts pipeline input.

    .EXAMPLE
        Convert-IPAddressToInteger -IPAddress 192.168.1.1
        3232235777

    .EXAMPLE
        '192.168.1.1', '10.0.0.1' | Convert-IPAddressToInteger
        3232235777
        167772161
    #>
    [CmdletBinding()]
    [OutputType([int64])]
    param (
        [Parameter(Mandatory,ValueFromPipeline)]
        # Each octet must match one of these alternatives:
        #   25[0-5]       -> 250-255
        #   2[0-4][0-9]   -> 200-249
        #   1[0-9]{2}     -> 100-199
        #   [1-9]?[0-9]   -> 0-99 (no leading zero)
        # The first group, followed by a dot, appears three times ({3}),
        # then a final octet with no dot. ^ and $ anchor the whole string.
        [ValidatePattern('^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])$')]
        # int64 is the output type because addresses at 128.0.0.0 and above
        # are too big for [int] (int32).
        [string[]]$IPAddress
    )

    PROCESS {
        foreach ($IP in $IPAddress) {
            # This mirrors Convert-IntegerToIPAddress, which takes octets out
            # with -shr and -band. Here they go in with -shl and -bor:
            #   -shl 8 : shift the running total 8 bits left, leaving the
            #            low 8 bits as zeros.
            #   -bor   : bitwise OR the new octet into those empty low bits.
            # Example for 192.168.1.1:
            #   (0        -shl 8) -bor 192 = 192
            #   (192      -shl 8) -bor 168 = 49320
            #   (49320    -shl 8) -bor 1   = 12625921
            #   (12625921 -shl 8) -bor 1   = 3232235777
            [int64]$Integer = 0
            foreach ($Octet in $IP.Split('.')) {
                $Integer = ($Integer -shl 8) -bor [int64]$Octet
            }

            # Send the result to the pipeline.
            $Integer
        }
    }
}