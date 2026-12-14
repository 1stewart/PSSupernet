function Get-RangeNode {
    <#
    .SYNOPSIS
        Builds the tree Merge-NearestRange searches, for the run of blocks Block[First..Last].

    .DESCRIPTION
        Every entry in the answer is the smallest CIDR block holding a run of the input blocks (a bigger block holding
        the same inputs only exposes more), so build a tree of those: each node is split in to the inputs in its two
        halves. Then, bottom up, work out the fewest extra addresses each node can expose using exactly 1, 2 ...
        MaxEntries entries. Merging greedily can't undo an early merge that turns out to be wrong, this always finds
        the least exposure.

        Each node is a hashtable:
          First, Last    : index range of the input blocks it holds
          Leaves         : how many input blocks that is
          Covered        : addresses in those inputs that are really wanted
                           (block size minus any Differential it already had)
          Left, Right    : child nodes (internal nodes only)
          Network, Size  : start address and size of the smallest CIDR block
                           holding the run (internal nodes only)
          SingleExposed  : extra addresses if the whole node is one entry
                           (internal nodes only)
          FewestSingle   : $true if the "fewest entries" answer for this node
                           is the node itself as one entry
          FewestEntries  : entry count of the "fewest entries" answer
          FewestExposed  : extra addresses in the "fewest entries" answer
          Exposed[k]     : (MaxEntries mode) least extra addresses using exactly
                           k entries, +infinity if k entries is impossible.
                           Index 0 is unused.
          Choice[k]      : (MaxEntries mode, internal nodes only) how many of
                           those k entries come from the left child in that
                           best answer

    .PARAMETER Block
        The input blocks, sorted by StartAddress, CIDR-aligned and not overlapping, each with Network, StartAddress,
        EndAddress, Differential and Subnets. Merge-NearestRange checks and normalises them first.

    .PARAMETER First
        Index of the first block in the run.

    .PARAMETER Last
        Index of the last block in the run.

    .PARAMETER Tolerance
        The most extra addresses one merged block may expose, -1 for no limit.

    .PARAMETER MaxEntries
        If above 0, also fill in the Exposed and Choice tables up to this many entries.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [object[]]$Block,
        [Parameter(Mandatory)]
        [int]$First,
        [Parameter(Mandatory)]
        [int]$Last,
        [int64]$Tolerance = 0,
        [int]$MaxEntries = 0
    )

    if ($First -eq $Last) {
        # Leaf: one input block, kept as it is. It may already be a merged
        # block from an earlier run, so carry its existing Differential.
        [int64]$LeafExposed = $Block[$First].Differential
        $Node = @{First = $First; Last = $Last; Leaves = 1; Covered = $Block[$First].EndAddress - $Block[$First].StartAddress + 1 - $LeafExposed
            FewestSingle = $true; FewestEntries = 1; FewestExposed = $LeafExposed}
        if ($MaxEntries -gt 0) {
            # A leaf can only be exactly 1 entry: 0 entries is impossible.
            $Node.Exposed = [double[]]@([double]::PositiveInfinity, $LeafExposed)
        }
        return $Node
    }

    # The smallest block holding the run is the first power of 2 above the
    # differing bits. XOR of the first address and the last address leaves a
    # 1 in every bit position where they differ, so double Size until all
    # those bits fall inside it.
    # E.g. 10.0.0.0 xor 10.0.2.255 = 0x2FF -> Size 0x400 (1024, a /22).
    [int64]$DifferentBits = $Block[$First].StartAddress -bxor $Block[$Last].EndAddress
    [int64]$Size = 1
    while ($Size -le $DifferentBits) {
        $Size = $Size -shl 1
    }
    # Round the first address down to a multiple of Size for the block's
    # start, then find the address where its upper half begins.
    [int64]$Network = $Block[$First].StartAddress - ($Block[$First].StartAddress % $Size)
    [int64]$Middle = $Network + ($Size -shr 1)

    # Walk forward to the last input that starts in the lower half.
    # The first input is always in the lower half and the last always in
    # the upper half (that's why Size had to be this big), so both
    # children are guaranteed to be non-empty.
    [int]$Split = $First
    while ($Block[$Split + 1].StartAddress -lt $Middle) {
        $Split++
    }
    $Left = Get-RangeNode -Block $Block -First $First -Last $Split -Tolerance $Tolerance -MaxEntries $MaxEntries
    $Right = Get-RangeNode -Block $Block -First ($Split + 1) -Last $Last -Tolerance $Tolerance -MaxEntries $MaxEntries

    # Taking the whole block as one entry exposes every address in it
    # that the inputs don't really need.
    [int64]$Covered = $Left.Covered + $Right.Covered
    [int64]$SingleExposed = $Size - $Covered
    [bool]$SingleAllowed = $Tolerance -eq -1 -or $SingleExposed -le $Tolerance
    $Node = @{First = $First; Last = $Last; Leaves = $Left.Leaves + $Right.Leaves; Covered = $Covered
        Left = $Left; Right = $Right; Network = $Network; Size = $Size; SingleExposed = $SingleExposed}

    # Fewest entries within tolerance (then fewest exposed), used without
    # MaxEntries or when it can't be reached. One entry is always the fewest
    # possible, so take it whenever the tolerance allows. Otherwise the best
    # is each half's best combined.
    if ($SingleAllowed) {
        $Node.FewestSingle = $true
        $Node.FewestEntries = 1
        $Node.FewestExposed = $SingleExposed
    } else {
        $Node.FewestSingle = $false
        $Node.FewestEntries = $Left.FewestEntries + $Right.FewestEntries
        $Node.FewestExposed = $Left.FewestExposed + $Right.FewestExposed
    }

    # Least exposed for each entry count: this whole block as 1 entry, or the
    # entries split between the halves. For every way to split k entries as
    # a (left) + b (right), add up the children's best exposures and keep the
    # lowest for each k. Choice[k] records the winning a so the answer can be
    # rebuilt later. Counts above MaxEntries are never needed, and a node
    # can't use more entries than it has leaves, so the table stops at
    # whichever is smaller.
    if ($MaxEntries -gt 0) {
        [int]$Cap = [Math]::Min($Node.Leaves, $MaxEntries)
        $Exposed = [double[]]::new($Cap + 1)
        $Choice = [int[]]::new($Cap + 1)
        for ([int]$k = 0; $k -le $Cap; $k++) {
            $Exposed[$k] = [double]::PositiveInfinity
        }
        # k = 1 can only be the whole block as a single entry.
        if ($SingleAllowed) {
            $Exposed[1] = $SingleExposed
        }
        for ([int]$a = 1; $a -lt $Left.Exposed.Count; $a++) {
            # Skip entry counts the left half can't manage.
            if ([double]::IsInfinity($Left.Exposed[$a])) {
                continue
            }
            for ([int]$b = 1; $b -lt $Right.Exposed.Count -and $a + $b -le $Cap; $b++) {
                # Infinity + anything stays infinity, so impossible right
                # counts never win the comparison below.
                [double]$Total = $Left.Exposed[$a] + $Right.Exposed[$b]
                if ($Total -lt $Exposed[$a + $b]) {
                    $Exposed[$a + $b] = $Total
                    $Choice[$a + $b] = $a
                }
            }
        }
        $Node.Exposed = $Exposed
        $Node.Choice = $Choice
    }

    $Node
}
