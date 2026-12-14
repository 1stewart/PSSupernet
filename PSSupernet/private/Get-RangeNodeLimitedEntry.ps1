function Get-RangeNodeLimitedEntry {
    <#
    .SYNOPSIS
        (MaxEntries mode) Walks back down a Get-RangeNode tree, following the choice made at each node, and outputs
        the entries of the least-exposed answer using exactly Count entries.

    .PARAMETER Node
        A node from Get-RangeNode built with MaxEntries above 0.

    .PARAMETER Block
        The same blocks the node was built from.

    .PARAMETER Count
        How many entries this node must produce. Node.Exposed[Count] must not be infinity.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory)]
        [hashtable]$Node,
        [Parameter(Mandatory)]
        [object[]]$Block,
        [Parameter(Mandatory)]
        [ValidateScript({$_ -ge 1})]
        [int]$Count
    )

    if ($Node.Leaves -eq 1) {
        # A leaf is output unchanged.
        $Block[$Node.First]
    } elseif ($Count -eq 1) {
        # The whole node is one merged entry.
        Get-RangeNodeSupernet -Node $Node -Block $Block
    } else {
        # Split the count the way the table said was best.
        Get-RangeNodeLimitedEntry -Node $Node.Left -Block $Block -Count $Node.Choice[$Count]
        Get-RangeNodeLimitedEntry -Node $Node.Right -Block $Block -Count ($Count - $Node.Choice[$Count])
    }
}
