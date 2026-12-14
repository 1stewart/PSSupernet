function Get-RangeNodeSupernet {
    <#
    .SYNOPSIS
        Builds the output object for a Get-RangeNode internal node used as one merged entry.

    .PARAMETER Node
        An internal node from Get-RangeNode.

    .PARAMETER Block
        The same blocks the node was built from.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory)]
        [hashtable]$Node,
        [Parameter(Mandatory)]
        [object[]]$Block
    )

    # Gather the Subnets lists of every input merged into this block, so
    # the result still records which original networks it stands for.
    [string[]]$Subnets = for ([int]$j = $Node.First; $j -le $Node.Last; $j++) {
        $Block[$j].Subnets
    }
    # Size is 2^k, so the prefix is /(32-k): count the doublings.
    [int]$CIDR = 32
    for ([int64]$Size = 1; $Size -lt $Node.Size; $Size = $Size -shl 1) {
        $CIDR--
    }
    [PSCustomObject]@{
        Network = '{0}/{1}' -f (Convert-IntegerToIPAddress -Integer $Node.Network), $CIDR
        StartAddress = $Node.Network
        EndAddress = $Node.Network + $Node.Size - 1
        Differential = $Node.SingleExposed
        Subnets = $Subnets
    }
}
