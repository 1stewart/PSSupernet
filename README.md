# PSSupernet

[![Tests (PowerShell 7)](https://github.com/1stewart/PSSupernet/actions/workflows/tests-pwsh.yml/badge.svg?branch=master)](https://github.com/1stewart/PSSupernet/actions/workflows/tests-pwsh.yml)
[![Tests (Windows PowerShell 5.1)](https://github.com/1stewart/PSSupernet/actions/workflows/tests-windows-powershell.yml/badge.svg?branch=master)](https://github.com/1stewart/PSSupernet/actions/workflows/tests-windows-powershell.yml)
[![Release](https://github.com/1stewart/PSSupernet/actions/workflows/release.yml/badge.svg?branch=master)](https://github.com/1stewart/PSSupernet/actions/workflows/release.yml)

### Description
A PowerShell module for converting subnets in to supernets. Supernetting concepts are explained at https://www.cuyamaca.edu/student-support/tutoring-center/files/student-resources/How%20to%20Supernet-Cisco.pdf. Our original use case was to reduce the Microsoft published Azure service tag subnets to fit within entry limits, such as the 200 AKS authorized IP ranges or Azure Firewall rules.

### Features
* Convert large lists of subnets, including out of order, e.g. whole service tag blocks
* Combine overlapping and adjacent subnets in to the fewest CIDR blocks without exposing any extra addresses
* Optionally merge nearby subnets in to bigger supernets, within a tolerance of extra addresses or until a maximum entry count (e.g. 200 AKS authorized IP ranges)
* `-MaxEntries` finds the best possible answer (fewest extra addresses exposed), not just the result of merging the closest subnets first
* Output is a full replacement for the input by default, or only the merged supernets with `-MergedOnly`
* Output as objects, JSON, or a human readable table

### Usage
1. Download the latest release from: https://github.com/1stewart/PSSupernet/releases
2. Import the module, either:
   * place it in a `PSModulePath` folder (`$env:PSModulePath`) and run `Import-Module PSSupernet`, or
   * extract it to a folder and import the psd1 file directly: `Import-Module ./PSSupernet/PSSupernet.psd1 -Force`
3. Run `ConvertTo-Supernet` (e.g. `ConvertTo-Supernet -IPAddress @('192.168.1.0/24','192.168.2.0/24')`)

### Examples

Combine subnets exactly. Nothing extra is exposed, so `192.168.3.0/24` stays on its own:
```powershell
ConvertTo-Supernet -IPAddress @('192.168.0.0/24','192.168.1.0/24','192.168.3.0/24')

Subnets                          Supernet       Differential
-------                          --------       ------------
{192.168.0.0/24, 192.168.1.0/24} 192.168.0.0/23            0
{192.168.3.0/24}                 192.168.3.0/24            0
```

Allow each supernet to expose up to 256 extra addresses:
```powershell
ConvertTo-Supernet -IPAddress @('192.168.0.0/24','192.168.1.0/24','192.168.3.0/24') -Tolerance 256

Subnets                                          Supernet       Differential
-------                                          --------       ------------
{192.168.0.0/24, 192.168.1.0/24, 192.168.3.0/24} 192.168.0.0/22          256
```

Fit the output in to 2 entries, exposing as few extra addresses as possible:
```powershell
ConvertTo-Supernet -IPAddress @('10.0.1.0/24','10.0.2.0/24','10.0.8.0/24') -MaxEntries 2

Subnets                    Supernet    Differential
-------                    --------    ------------
{10.0.1.0/24, 10.0.2.0/24} 10.0.0.0/22          512
{10.0.8.0/24}              10.0.8.0/24            0
```

Fit an Azure service tag in to 200 entries, from the [downloadable service tags file](https://www.microsoft.com/en-us/download/details.aspx?id=56519). Only IPv4 is supported, so filter out the IPv6 prefixes first:
```powershell
$ServiceTags = Get-Content ./ServiceTags_Public.json -Raw | ConvertFrom-Json
$Prefixes = ($ServiceTags.values | Where-Object Name -eq 'AzureCloud.uksouth').properties.addressPrefixes
$Prefixes | Where-Object { $_ -notlike '*:*' } | ConvertTo-Supernet -MaxEntries 200
```

### Output
One object per supernet, with:

|Property|Description|
|-|-|
|`Subnets`|The input subnets the supernet covers, as given (always an array)|
|`Supernet`|The supernet in CIDR format. For a subnet that wasn't combined with any other, this is the same as the subnet|
|`Differential`|How many addresses in the supernet weren't in any of its subnets, i.e. the extra addresses it exposes|

With `-Format JSON` the output is always a JSON array, even with one supernet (or `[]` with none).

### Parameters

`-IPAddress`

Array of IPv4 addresses to try to supernet, in CIDR format (e.g. `192.168.1.0/24`). An address without a CIDR is treated as a `/32`, with a warning. Duplicate and overlapping subnets are allowed.
|||
|-|-|
|Type:|string[]|
|Position:|1|
|Default Value:|None|
|Accept pipeline input:|True|
|Accept wildcard characters:|False|

`-Tolerance`

Most extra addresses a single supernet may expose that weren't in any of the subnets (e.g. merging `10.0.1.0/24` and `10.0.2.0/24` in to `10.0.0.0/22` exposes 512). `0` only combines subnets exactly. Without `-MaxEntries`, the output is the fewest entries possible within the tolerance.
|||
|-|-|
|Type:|int64|
|Position:|Named|
|Default Value:|0|
|Accept pipeline input:|False|
|Accept wildcard characters:|False|

`-MaxEntries`

Fit the output in to this many entries or fewer, exposing the fewest extra addresses in total, then using the fewest entries for that (e.g. two sibling `/21`s still become a `/20`). This is the best possible answer, not just merging the closest subnets first, which can merge more than it needs to. If `-Tolerance` isn't also given there's no limit on extra addresses per supernet. If it is given and the entry count can't be reached within it, the output is the fewest entries within the tolerance, with a warning.
|||
|-|-|
|Type:|int|
|Position:|Named|
|Default Value:|None|
|Accept pipeline input:|False|
|Accept wildcard characters:|False|

`-MergedOnly`

Only output supernets that are bigger than every subnet in them, leaving out subnets that weren't combined with any other (including duplicates and subnets nested inside another input). Without it, the output is a full replacement for the input.
|||
|-|-|
|Type:|switch|
|Position:|Named|
|Default Value:|False|
|Accept pipeline input:|False|
|Accept wildcard characters:|False|

`-Format`

Output format, one of `JSON`,`Human`,`None`. `Human` will scale to be readable in console, `None` will be a raw PS object. `JSON` is always an array, even for a single supernet.
|||
|-|-|
|Type:|string|
|Position:|Named|
|Default Value:|'none'|
|Accept pipeline input:|False|
|Accept wildcard characters:|False|

### Upgrading from 1.x
Version 2.0.0 has breaking changes:
* `-Tolerance` defaults to `0` (exact merges only) instead of `-1` (always supernet). Use `-MaxEntries` to merge without a tolerance limit.
* The output is one object per supernet, with `Subnets`, `Supernet` and `Differential` properties.
* `-KeepInvalid` is replaced by the `-MergedOnly` switch: `-KeepInvalid $false` becomes `-MergedOnly`. Duplicate or nested subnets no longer count as merged.
* `-Format JSON` always outputs an array.
* Only `ConvertTo-Supernet` is exported. The helper functions are private.

### How it works
`ConvertTo-Supernet` runs in three stages. The first two always run and never expose extra addresses. The third only runs when `-Tolerance` is above `0` or `-MaxEntries` is given.

#### 1. Convert addresses to numbers
An IPv4 address is a 32-bit number, so each input is turned in to a start and end integer (`Convert-IPAddressToInteger`, `Convert-IPAddressToRange`). A `/n` network holds 2<sup>32-n</sup> addresses and always starts on a multiple of that size, so an input with host bits set (e.g. `192.168.1.77/24`) is rounded down to the start of its network. All the remaining work is integer arithmetic, and addresses are only turned back in to dotted strings for the output (`Convert-IntegerToIPAddress`).

#### 2. Exact merge
* **Group in to runs** (`Split-SequentialIPRange`): the ranges are sorted by start address, then walked in order. A range that overlaps the current run, or starts on the very next address after it, joins the run. Anything else starts a new run. This handles duplicates, nested subnets and subnets that sit back to back.
* **Split each run in to CIDR blocks** (`ConvertFrom-IPRange`): a run doesn't always line up with a single CIDR block (e.g. `10.0.1.0` to `10.0.2.255` can't be one block), so it's covered with as few blocks as possible. Starting at the beginning of the run, it repeatedly takes the biggest block that both starts on a multiple of its own size and doesn't go past the end of the run. For example, two `/25`s become a `/24`, but `10.0.1.0/24` and `10.0.2.0/24` stay as two blocks.

The output of this stage covers exactly the same addresses as the input, using the fewest CIDR blocks possible.

#### 3. Inexact merge (`Merge-NearestRange`)
Merging blocks in to a bigger supernet shortens the list, but exposes addresses that weren't in any input. The obvious approach of repeatedly merging the two closest blocks doesn't work well, because addresses that are close together don't always fit in a small supernet. For example, with `10.0.3.0/24`, `10.0.4.0/24` and `10.0.6.0/24` and a limit of 2 entries:
* `10.0.3.0/24` and `10.0.4.0/24` are right next to each other, but the smallest CIDR block holding both is `10.0.0.0/21`, which swallows all three and exposes 1280 extra addresses
* `10.0.4.0/24` and `10.0.6.0/24` have a gap between them, but fit in `10.0.4.0/22`, which exposes only 512

Once a greedy approach has made a bad early merge it can't undo it. Instead, every useful merge is scored before anything is chosen:

* **Build a tree of candidate supernets** (`Get-RangeNode`). Any supernet worth using is the smallest CIDR block holding some run of neighbouring blocks, because a bigger block holding the same inputs only exposes more. These candidates form a binary tree:
  * The root is the smallest CIDR block holding every input.
  * Each node is split in to its lower and upper half, and each child is the smallest CIDR block holding the inputs in that half.
  * The leaves are the blocks from stage 2.

  The smallest block is found from the bits where the first and last addresses differ (their XOR). The tree is at most 32 levels deep.
* **Score each node from the leaves up.** For each node, either the whole node is one entry, or it uses the best answers from its two halves:
  * *Without `-MaxEntries`*: a node becomes one entry if its exposed addresses are within `-Tolerance`. Otherwise its entries are the two halves' entries put together. This gives the fewest entries within the tolerance.
  * *With `-MaxEntries`*: each node keeps a table of the fewest addresses it can expose using exactly 1, 2, 3 ... entries, up to `-MaxEntries`. Using 1 entry is the node itself. For *k* entries, it tries every way of splitting *k* between the two halves and keeps the lowest total, recording which split won. The tables are capped at `-MaxEntries`, and at the number of leaves under each node, so they stay small.
* **Pick the answer at the root.** Without `-MaxEntries`, this is the fewest-entries answer. With it, this is the entry count up to `-MaxEntries` that exposes the fewest addresses, and on a tie, the fewest entries. If no count fits within `-Tolerance`, it falls back to the fewest entries the tolerance allows and writes a warning.
* **Walk back down the tree** (`Get-RangeNodeFewestEntry`, `Get-RangeNodeLimitedEntry`), following the choice recorded at each node, and output a supernet for every node used as a single entry (`Get-RangeNodeSupernet`).

Because every option is scored, the result is the best possible answer, not an approximation. Each supernet's `Differential` is its size minus the addresses its inputs really need.

### Requirements
* PowerShell 7 or Windows PowerShell 5.1

### Running tests
The tests run on every pull request and push to `master`. To run them yourself, the easiest way is the same checks CI uses (see [Contributing](#contributing)):

* `pre-commit run --all-files` inside the devcontainer, or
* `dagger call test` anywhere with Docker and the Dagger CLI

Without either, install the Pester version from `.devcontainer/post-create.ps1` and run the tests directly:
```powershell
Install-Module Pester -RequiredVersion 6.3.0 -Force -SkipPublisherCheck  # -SkipPublisherCheck is only needed on Windows
Invoke-Pester -Path ./tests/unit-tests/ -Output Detailed
```

### Contributing
Contributions are welcome. The repository comes with a devcontainer, pre-commit hooks and a [Dagger](https://dagger.io) pipeline, so the checks you run locally are the same ones CI runs.

#### Development environment (devcontainer)
Open the repository in VS Code and choose **Reopen in Container** (or open it in GitHub Codespaces). The container is defined in `.devcontainer/`:

* `devcontainer.json`: the base image (pinned by digest), [mise](https://mise.jdx.dev) and Docker-in-Docker (so Dagger can run inside the container)
* `mise.toml`: pinned versions of PowerShell, Python, pre-commit and the Dagger CLI
* `mise.lock`: the download URL and SHA-256 checksum of each of those tools, for Linux x64 and arm64. A download that doesn't match is refused, and `MISE_LOCKED=1` refuses any tool that isn't in the lockfile
* `post-create.ps1`: installs pinned versions of Pester and PSScriptAnalyzer, then installs the pre-commit hooks

The Dagger pipeline builds its containers from these same files, so a tool's version is changed in one place: edit `.devcontainer/`, then rebuild the devcontainer (**Dev Containers: Rebuild Container**) and CI follows automatically. The pipeline refuses to run if `devcontainer.json` stops pinning the image digest or the mise version.

To change a tool's version, edit `mise.toml`, then refresh the lockfile from inside the devcontainer:
```sh
mise lock -g --platform linux-x64,linux-arm64
```
To change mise itself, update the mise feature's `version` in `devcontainer.json` and `MISE_IMAGE` (version and digest) in `.dagger/src/pssupernet/main.py` together; the pipeline refuses to run if they differ.

#### Pre-commit hooks
Inside the devcontainer, every `git commit` runs:

* **PSScriptAnalyzer** on the staged module files
* **Pester** unit tests from `tests/unit-tests/`, with code coverage

To run them against every file without committing:
```sh
pre-commit run --all-files
```

#### Local checks with Dagger
The pipeline (in `.dagger/`) runs the same hooks inside a rebuild of the devcontainer, so a result on your machine matches the result in GitHub Actions. Run these from the repository root:

| Command | What it does |
|---|---|
| `dagger call test` | Runs every pre-commit hook against all files |
| `dagger call version` | Prints the `ModuleVersion` from the manifest |
| `dagger call check` | Shows whether that version is already on GitHub and the PowerShell Gallery |
| `dagger call release --commit $(git rev-parse HEAD) --dry-run` | Does everything a release does (tests, checks, builds and validates the package) except publish |
| `dagger call package export --path ./PSSupernet.nupkg` | Builds the package that would go to the Gallery, to inspect it |
| `dagger call validate` | Installs the built package as a user would, then checks the manifest, imports it and runs a smoke test |

Dagger needs Docker. It is already set up in the devcontainer; outside it, install Docker and the Dagger CLI version listed in `.devcontainer/mise.toml`. Local runs test your working tree, uncommitted changes included; files ignored by git are left out, as in a fresh clone.

#### CI and releases
Three workflows run on every pull request and push to `master`, each with its badge at the top of this page (the badges show `master`):

* **Tests (PowerShell 7)** (`tests-pwsh.yml`): the pre-commit hooks (PSScriptAnalyzer and Pester) through Dagger, in a rebuild of the devcontainer
* **Tests (Windows PowerShell 5.1)** (`tests-windows-powershell.yml`): the Pester tests under `powershell.exe` on a GitHub Windows runner. Windows PowerShell only exists on Windows, so this runs outside Dagger, using the Pester version pinned in `.devcontainer/post-create.ps1`
* **Release** (`release.yml`): runs both test workflows, and once they pass:
  * on a pull request, a dry run that shows what merging would publish, after checking the version and building and validating the package
  * on a push to `master`, publishes `ModuleVersion` to the PowerShell Gallery and GitHub (a `vX.Y.Z` tag and release) if the version is in **neither** place. If it is in both, nothing happens. If it is in only one, the run fails so the mismatch can be fixed by hand.

To release a new version, in your pull request:

1. Bump `ModuleVersion` in `PSSupernet/PSSupernet.psd1`
2. Add the changes to `ReleaseNotes` in the same file (they become the GitHub release notes)
3. Update the expected version in `tests/unit-tests/PSSupernet.tests.ps1`

Only the `PSSupernet/` folder is published to the Gallery; tests, hooks and CI files stay in the repository. Publishing needs a `PSGALLERY_API_KEY` secret in the repository's `release` environment.
