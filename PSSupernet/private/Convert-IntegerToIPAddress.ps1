function Convert-IntegerToIPAddress {
    <#
    .SYNOPSIS
        Converts a 32-bit unsigned integer into a dotted-decimal IPv4 address.

    .DESCRIPTION
        An IPv4 address is a 32-bit number split into four 8-bit octets.
        This function pulls each octet out by shifting the bits right and
        masking off everything except the lowest 8 bits, then joins the
        four values with dots.

    .PARAMETER Integer
        One or more integers between 0 and 4294967295 (the full 32-bit range).
        Accepts pipeline input.

    .EXAMPLE
        Convert-IntegerToIPAddress -Integer 3232235777
        192.168.1.1

    .EXAMPLE
        3232235777, 167772161 | Convert-IntegerToIPAddress
        192.168.1.1
        10.0.0.1
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory,ValueFromPipeline)]
        # Only allow values that fit in 32 unsigned bits (0.0.0.0 to 255.255.255.255).
        [ValidateScript({$_ -ge 0 -and $_ -le 4294967295})]
        # int64 is used because [int] (int32) tops out at 2147483647,
        # which is too small for addresses at 128.0.0.0 and above.
        [int64[]]$Integer
    )

    PROCESS {
        foreach ($Value in $Integer) {
            # Example: 3232235777 = 0xC0A80101 = 11000000 10101000 00000001 00000001
            #
            # -shr N   : shift the bits right by N places, moving the wanted octet
            #            into the lowest 8 bits.
            # -band 255: bitwise AND with 255 (0xFF / 11111111) keeps only those
            #            lowest 8 bits and clears everything above them.
            # -f       : drops the four results into the '{0}.{1}.{2}.{3}' template.
            '{0}.{1}.{2}.{3}' -f
                (($Value -shr 24) -band 255),  # 1st octet: bits 31-24 -> 192
                (($Value -shr 16) -band 255),  # 2nd octet: bits 23-16 -> 168
                (($Value -shr 8)  -band 255),  # 3rd octet: bits 15-8  -> 1
                ($Value -band 255)             # 4th octet: bits 7-0   -> 1 (no shift needed)
        }
    }
}