function Get-RangeNodeFewestEntry {
    <#
    .SYNOPSIS
        (Fewest-entries mode) Walks back down a Get-RangeNode tree and outputs the entries of the fewest-entries
        answer: every node marked FewestSingle is merged, otherwise both halves are walked.

    .PARAMETER Node
        A node from Get-RangeNode.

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

    if ($Node.Leaves -eq 1) {
        # A leaf is output unchanged.
        $Block[$Node.First]
    } elseif ($Node.FewestSingle) {
        Get-RangeNodeSupernet -Node $Node -Block $Block
    } else {
        Get-RangeNodeFewestEntry -Node $Node.Left -Block $Block
        Get-RangeNodeFewestEntry -Node $Node.Right -Block $Block
    }
}
