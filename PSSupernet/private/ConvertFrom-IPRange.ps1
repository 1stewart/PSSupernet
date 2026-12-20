function ConvertFrom-IPRange {
    <#
    .SYNOPSIS
        Splits an integer IP range into the smallest set of CIDR blocks that
        covers it exactly.

    .DESCRIPTION
        A start and end address don't always line up with a single CIDR
        network, so the range is covered with as few aligned blocks as
        possible. Starting at StartAddress, the function repeatedly takes
        the biggest block that both:
          - is aligned at the current address (a /n block must start on a
            multiple of its size), and
          - doesn't go past EndAddress.
        It outputs that block and moves on to the next address after it.
        Each block is output in the same shape as Convert-IPAddressToRange.

    .PARAMETER StartAddress
        First address of the range, as an integer (0 to 4294967295).
        Can be bound by property name from pipeline objects.

    .PARAMETER EndAddress
        Last address of the range, as an integer (0 to 4294967295).
        Can be bound by property name from pipeline objects.

    .EXAMPLE
        ConvertFrom-IPRange -StartAddress 3232235786 -EndAddress 3232235796
        # 192.168.1.10 to 192.168.1.20 becomes:

        Network          StartAddress EndAddress
        -------          ------------ ----------
        192.168.1.10/31    3232235786 3232235787
        192.168.1.12/30    3232235788 3232235791
        192.168.1.16/30    3232235792 3232235795
        192.168.1.20/32    3232235796 3232235796

    .EXAMPLE
        '192.168.1.0/24' | Convert-IPAddressToRange | ConvertFrom-IPRange
        # Round trip: an aligned network comes back as the same single block.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory,ValueFromPipelineByPropertyName)]
        [ValidateScript({$_ -ge 0 -and $_ -le 4294967295})]
        [int64]$StartAddress,
        [Parameter(Mandatory,ValueFromPipelineByPropertyName)]
        [ValidateScript({$_ -ge 0 -and $_ -le 4294967295})]
        [int64]$EndAddress
    )

    PROCESS {
        # A range can't end before it starts.
        if ($StartAddress -gt $EndAddress) {
            throw "StartAddress [{0}] is after EndAddress [{1}]" -f $StartAddress, $EndAddress
        }

        [int64]$Current = $StartAddress
        while ($Current -le $EndAddress) {
            # The biggest block that can start here is set by the lowest 1 bit (0 is aligned to everything).
            # In two's complement, -$Current flips every bit above the lowest
            # 1 bit, so ANDing the two leaves only that bit. E.g. 12 (1100)
            # gives 4, so a block of up to 4 addresses can start at 12.
            # 0 has no 1 bits, so it gets the largest block there is: 2^32 (/0).
            if ($Current -eq 0) {
                [int64]$BlockSize = [int64]1 -shl 32
            } else {
                [int64]$BlockSize = $Current -band -$Current
            }

            # Halve it until it fits in what's left of the range.
            # Halving keeps it a power of two, so it stays aligned.
            while ($BlockSize -gt ($EndAddress - $Current + 1)) {
                $BlockSize = $BlockSize -shr 1
            }

            # Convert the block size to a prefix length: a block of 2^k
            # addresses is a /(32-k). Count the doublings from 1 up to
            # BlockSize, starting at /32 and taking one off for each.
            # E.g. 256 = 2^8 -> 8 doublings -> /24.
            [int]$CIDR = 32
            for ([int64]$Size = 1; $Size -lt $BlockSize; $Size = $Size -shl 1) {
                $CIDR--
            }

            [PSCustomObject]@{
                Network      = '{0}/{1}' -f (Convert-IntegerToIPAddress -Integer $Current), $CIDR
                StartAddress = $Current
                EndAddress   = $Current + $BlockSize - 1
            }

            # Move on to the first address after this block.
            # For a range ending at 255.255.255.255 this reaches 4294967296,
            # which is why $Current is [int64] and not [uint32].
            $Current += $BlockSize
        }
    }
}