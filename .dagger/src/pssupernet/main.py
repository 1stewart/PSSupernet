"""CI/CD pipeline for the PSSupernet PowerShell module.

Reads the module version from the manifest, runs the pre-commit hooks
(PSScriptAnalyzer + Pester), checks whether that version is already published
to GitHub (as a vX.Y.Z tag) or the PowerShell Gallery, and publishes to both
only if it is in neither.

Only the PSSupernet/ module folder is published; everything else in the
repository (tests, hooks, CI) stays in the repository.

Every step runs in a rebuild of the devcontainer (same pinned image, user,
mise, tools and PowerShell modules), so a run on a laptop and a run in GitHub
Actions use the same environment.
"""

import asyncio
import json
import re
import time
from typing import Annotated

import dagger
from dagger import DefaultPath, Doc, Ignore, dag, function, object_type

from . import _net

MODULE_NAME = "PSSupernet"
MANIFEST = f"{MODULE_NAME}/{MODULE_NAME}.psd1"
DEVCONTAINER_JSON = ".devcontainer/devcontainer.json"
MISE_FEATURE = "ghcr.io/devcontainers-extra/features/mise:1"
# The image the mise binary is copied from, pinned by digest so a re-pushed tag
# cannot change it. Its version must match the mise feature's version in
# devcontainer.json; base() refuses to run if they differ. To upgrade, change
# both, and take the digest from `docker buildx imagetools inspect jdxcode/mise:<version>`.
MISE_IMAGE = (
    "jdxcode/mise:2026.12.14"
    "@sha256:68ceb7211167d149314203a33d18f004085412d61b0187b2923b564b43586ea7"
)
USER = "vscode"  # the devcontainer's remote user
HOME = f"/home/{USER}"
WORKDIR = f"{HOME}/src"
GALLERY_API = "https://www.powershellgallery.com/api/v2"
GITHUB_API = "https://api.github.com"

# Tools from .devcontainer/mise.toml needed to run the hooks (dagger is not).
MISE_TOOLS = ["powershell-core", "python", "pre-commit"]


# Publish-PSResource output that means the version is already there.
GALLERY_DUPLICATE = re.compile(r"\b409\b|conflict|already exists", re.IGNORECASE)
# Output that means retrying cannot help (bad or missing API key).
GALLERY_DENIED = re.compile(r"\b40[13]\b|unauthori[sz]ed|forbidden", re.IGNORECASE)


# Installs the built package from a local repository, as a user would from the
# Gallery, then checks the installed copy. $env:VERSION is the expected version.
VALIDATE_PACKAGE = r"""
$ErrorActionPreference = 'Stop'
$PSStyle.OutputRendering = 'PlainText'
$name = 'PSSupernet'

New-Item -ItemType Directory -Path /tmp/feed -Force | Out-Null
Copy-Item -Path /tmp/package.nupkg -Destination "/tmp/feed/$name.$env:VERSION.nupkg"
Register-PSResourceRepository -Name LocalFeed -Uri /tmp/feed -Trusted
Install-PSResource -Name $name -Version $env:VERSION -Repository LocalFeed -Scope CurrentUser -TrustRepository -Quiet

$available = @(Get-Module -ListAvailable -Name $name)
if ($available.Count -ne 1) { throw "Expected one installed $name, found $($available.Count)" }
$manifest = Test-ModuleManifest -Path $available[0].Path
"manifest: Test-ModuleManifest passed for $($manifest.Name) $($manifest.Version)"
if ("$($manifest.Version)" -ne $env:VERSION) { throw "Installed version $($manifest.Version), expected $env:VERSION" }
foreach ($field in 'Author', 'Description') {
    if ([string]::IsNullOrWhiteSpace($manifest.$field)) { throw "The Gallery requires $field in the manifest" }
}
"metadata: Author and Description present"

Import-Module -Name $name -RequiredVersion $env:VERSION -Force
$module = Get-Module -Name $name
if ($module.ModuleBase -like '/home/vscode/src*') { throw "Imported the repository copy, not the installed package" }
$expected = @((Import-PowerShellDataFile $available[0].Path).FunctionsToExport | Sort-Object)
$exported = @($module.ExportedCommands.Keys | Sort-Object)
if (Compare-Object $expected $exported) { throw "Exports $($exported -join ', '); manifest lists $($expected -join ', ')" }
"import: loaded from $($module.ModuleBase), exports $($exported -join ', ')"

$result = ConvertTo-Supernet -IPAddress '10.0.0.0/24', '10.0.1.0/24'
if ($result.Supernet -ne '10.0.0.0/23') { throw "Smoke test: expected 10.0.0.0/23, got $($result.Supernet)" }
"smoke test: 10.0.0.0/24 + 10.0.1.0/24 -> $($result.Supernet)"
"""


@object_type
class Pssupernet:
    source: Annotated[
        dagger.Directory,
        Doc("Repository root"),
        DefaultPath("/"),
        Ignore([".git", ".dagger", "dagger.json", "coverage.xml"]),
    ]
    repository: Annotated[str, Doc("GitHub repository (owner/name)")] = (
        "1stewart/PSSupernet"
    )

    # ----------------------------------------------------------------- build

    async def _devcontainer(self) -> tuple[str, str]:
        """The pinned image and mise version from .devcontainer/devcontainer.json."""
        config = json.loads(await self.source.file(DEVCONTAINER_JSON).contents())
        image = config["image"]
        mise = config.get("features", {}).get(MISE_FEATURE, {}).get("version", "latest")
        if "@sha256:" not in image or mise == "latest":
            raise ValueError(
                f"{DEVCONTAINER_JSON} must pin the image by digest and the mise feature's "
                f"version, so CI and the devcontainer match (image={image!r}, mise={mise!r})"
            )
        return image, mise

    @function
    async def base(self) -> dagger.Container:
        """The devcontainer, rebuilt: same image, user, mise, tools and PowerShell modules.

        The image and mise version come from .devcontainer/devcontainer.json, the
        tools from .devcontainer/mise.toml and the modules from
        .devcontainer/post-create.ps1, so CI cannot drift from the devcontainer.
        """
        image, mise_version = await self._devcontainer()
        devcontainer = self.source.directory(".devcontainer")
        pinned = MISE_IMAGE.split("@")[0].split(":")[1]
        if mise_version != pinned:
            raise ValueError(
                f"{DEVCONTAINER_JSON} uses mise {mise_version} but MISE_IMAGE in "
                f".dagger/src/pssupernet/main.py is {pinned}: update MISE_IMAGE to match"
            )
        mise = dag.container().from_(MISE_IMAGE).file("/usr/local/bin/mise")
        return (
            dag.container()
            .from_(image)
            .with_file("/usr/local/bin/mise", mise)
            .with_user(USER)
            .with_env_variable("HOME", HOME)
            # As devcontainer.json's remoteEnv sets them.
            .with_env_variable("MISE_GLOBAL_CONFIG_FILE", f"{WORKDIR}/.devcontainer/mise.toml")
            .with_env_variable("PATH", f"{HOME}/.local/share/mise/shims:${{PATH}}", expand=True)
            .with_env_variable("MISE_YES", "1")
            # Install only tools in .devcontainer/mise.lock, at its checksums.
            .with_env_variable("MISE_LOCKED", "1")
            .with_directory(WORKDIR, dag.directory(), owner=USER)
            .with_directory(f"{WORKDIR}/.devcontainer", devcontainer, owner=USER)
            .with_workdir(WORKDIR)
            .with_exec(["mise", "trust", ".devcontainer/mise.toml"])
            .with_exec(["mise", "install", *MISE_TOOLS])
            # post-create.ps1 ends with `pre-commit install`, which needs a git
            # repository holding the hook config: give it one with only the
            # files it needs, so this layer is not rebuilt on every source change.
            .with_file(
                f"{WORKDIR}/.pre-commit-config.yaml",
                self.source.file(".pre-commit-config.yaml"),
                owner=USER,
            )
            .with_exec(["git", "init", "-q"])
            .with_exec(["pwsh", "-NoProfile", "-File", ".devcontainer/post-create.ps1"])
        )

    @function
    async def workspace(self) -> dagger.Container:
        """The base container with the repository staged in git, as a clean checkout."""
        return (
            (await self.base())
            .with_directory(WORKDIR, self.source, owner=USER)
            # pre-commit only sees files git knows about. Stage everything, then
            # drop git-ignored files (local scratch tests, coverage output) so the
            # run matches a fresh clone.
            .with_exec(["git", "add", "-A"])
            .with_exec(["git", "clean", "-fdXq"])
        )

    # ----------------------------------------------------------------- steps

    async def _manifest(self, expression: str) -> str:
        """Evaluate a PowerShell expression against the manifest, bound to $m."""
        return (
            await (await self.workspace())
            .with_exec(
                ["pwsh", "-NoProfile", "-Command",
                 f"$m = Import-PowerShellDataFile ./{MANIFEST}; {expression}"]
            )
            .stdout()
        ).strip()

    @function
    async def version(self) -> str:
        """The ModuleVersion from the module manifest."""
        return await self._manifest("$m.ModuleVersion")

    @function
    async def release_notes(self) -> str:
        """The ReleaseNotes from the module manifest, used as the GitHub release body."""
        return await self._manifest("$m.PrivateData.PSData.ReleaseNotes")

    @function
    async def test(self) -> str:
        """Run every pre-commit hook (PSScriptAnalyzer + Pester) against all files."""
        return await (
            (await self.workspace())
            .with_exec(["pre-commit", "run", "--all-files", "--show-diff-on-failure", "--color=never"])
            .stdout()
        )

    @function
    async def on_github(
        self,
        version: Annotated[str, Doc("Version to look for, without the leading v")],
        github_token: Annotated[dagger.Secret | None, Doc("Token, to avoid rate limits")] = None,
    ) -> bool:
        """Whether the tag v<version> exists in the GitHub repository."""
        token = await github_token.plaintext() if github_token else None
        url = f"{GITHUB_API}/repos/{self.repository}/git/ref/tags/v{version}"
        return await asyncio.to_thread(_net.exists, url, token)

    @function
    async def on_gallery(
        self,
        version: Annotated[str, Doc("Version to look for")],
    ) -> bool:
        """Whether this version of the module is on the PowerShell Gallery."""
        url = f"{GALLERY_API}/Packages(Id='{MODULE_NAME}',Version='{version}')"
        return await asyncio.to_thread(_net.exists, url)

    @function
    async def module(self) -> dagger.Directory:
        """The PSSupernet module folder as it will be published.

        Taken from the clean workspace, so files git ignores inside the folder
        (such as a local public/tests.ps1) are never shipped.
        """
        return (await self.workspace()).directory(f"{WORKDIR}/{MODULE_NAME}")

    @function
    async def package(self) -> dagger.File:
        """The .nupkg built from the module folder: exactly what goes to the Gallery."""
        version = await self.version()
        return (
            (await self.base())
            .with_directory(f"/tmp/build/{MODULE_NAME}", await self.module(), owner=USER)
            .with_exec(
                ["pwsh", "-NoProfile", "-NonInteractive", "-Command",
                 "$ErrorActionPreference = 'Stop'; "
                 f"Compress-PSResource -Path /tmp/build/{MODULE_NAME} -DestinationPath /tmp"]
            )
            .file(f"/tmp/{MODULE_NAME}.{version}.nupkg")
        )

    @function
    async def validate(self) -> str:
        """Install the built package as a user would, then check and import it.

        Runs Test-ModuleManifest on the installed copy, checks the metadata the
        Gallery requires, compares the exported commands with the manifest and
        runs a smoke test, so a broken package fails before it is published.
        """
        return await (
            (await self.base())
            .with_file("/tmp/package.nupkg", await self.package(), owner=USER)
            .with_env_variable("VERSION", await self.version())
            .with_new_file("/tmp/validate.ps1", VALIDATE_PACKAGE, owner=USER)
            .with_exec(["pwsh", "-NoProfile", "-NonInteractive", "-File", "/tmp/validate.ps1"])
            .stdout()
        )

    @function
    async def publish_gallery(
        self,
        api_key: Annotated[dagger.Secret, Doc("PowerShell Gallery API key")],
    ) -> str:
        """Publish the module package to the PowerShell Gallery.

        Retried with backoff, except when the key is refused. A retry that finds
        the version already there (HTTP 409, or listed on the Gallery) counts as
        success, since an earlier attempt must have got through.
        """
        version = await self.version()
        publisher = (
            (await self.base())
            .with_file(f"/tmp/{MODULE_NAME}.nupkg", await self.package(), owner=USER)
            .with_secret_variable("PSGALLERY_API_KEY", api_key)
        )
        for attempt, delay in enumerate((*_net.BACKOFF, None), start=1):
            run = await (
                publisher
                # A publish is a side effect: never let Dagger serve it from cache.
                .with_env_variable("PUBLISH_ATTEMPT", str(time.time_ns()))
                .with_exec(
                    ["pwsh", "-NoProfile", "-NonInteractive", "-Command",
                     "$PSStyle.OutputRendering = 'PlainText'; $ErrorActionPreference = 'Stop'; "
                     f"Publish-PSResource -NupkgPath /tmp/{MODULE_NAME}.nupkg -Repository PSGallery "
                     "-ApiKey $env:PSGALLERY_API_KEY -Verbose"],
                    expect=dagger.ReturnType.ANY,
                )
                .sync()
            )
            output = await run.stdout() + await run.stderr()
            if await run.exit_code() == 0:
                return output
            if GALLERY_DUPLICATE.search(output):
                if attempt > 1:
                    return f"{version} already on the Gallery: an earlier attempt got through\n"
                raise RuntimeError(f"{version} is already on the Gallery (published elsewhere?):\n{output}")
            if GALLERY_DENIED.search(output) or delay is None:
                raise RuntimeError(f"Gallery publish failed (attempt {attempt}):\n{output}")
            print(f"Gallery publish failed (attempt {attempt}); retrying in {delay}s:\n{output}", flush=True)
            await asyncio.sleep(delay)
            if await self.on_gallery(version):
                return f"{version} already on the Gallery: an earlier attempt got through\n"
        raise AssertionError("unreachable")

    @function
    async def publish_github(
        self,
        version: Annotated[str, Doc("Version to release, without the leading v")],
        commit: Annotated[str, Doc("Commit SHA to tag")],
        github_token: Annotated[dagger.Secret, Doc("Token with contents:write")],
    ) -> str:
        """Create the GitHub release v<version>, tagging the given commit.

        Transient failures are retried; a retry that finds the release already
        made (by an attempt whose response was lost) returns that release.
        """
        notes = await self.release_notes()
        token = await github_token.plaintext()
        return await asyncio.to_thread(
            _net.create_release,
            GITHUB_API, self.repository, token, f"v{version}", commit, notes,
        )

    # -------------------------------------------------------------- pipeline

    @function
    async def check(
        self,
        github_token: Annotated[dagger.Secret | None, Doc("Token, to avoid rate limits")] = None,
    ) -> str:
        """Report the module version and whether it is already published."""
        version = await self.version()
        github, gallery = await asyncio.gather(
            self.on_github(version, github_token), self.on_gallery(version)
        )
        return (
            f"version: {version}\n"
            f"github (v{version}): {'published' if github else 'new'}\n"
            f"psgallery: {'published' if gallery else 'new'}\n"
        )

    @function
    async def release(
        self,
        commit: Annotated[str, Doc("Commit SHA to tag on GitHub")],
        github_token: Annotated[
            dagger.Secret | None, Doc("Token with contents:write (optional for a dry run)")
        ] = None,
        psgallery_api_key: Annotated[
            dagger.Secret | None, Doc("PowerShell Gallery API key (optional for a dry run)")
        ] = None,
        dry_run: Annotated[bool, Doc("Test and check, but publish nothing")] = False,
    ) -> str:
        """Test, then publish the manifest's version to both targets, or to neither.

        If the version is already on GitHub or the Gallery, nothing is
        published. When it is on both, that is the normal state between
        releases and the run succeeds. When it is on only one, the run fails,
        so the mismatch gets fixed by hand rather than papered over.

        The package is built before anything is published, and the Gallery
        goes first: a Gallery version cannot be replaced, a GitHub release can.
        """
        if not dry_run and (github_token is None or psgallery_api_key is None):
            raise ValueError("--github-token and --psgallery-api-key are required unless --dry-run")

        version = await self.version()
        await self.test()  # raises, and stops the release, if any hook fails
        log = [f"version {version}: pre-commit hooks passed"]

        github, gallery = await asyncio.gather(
            self.on_github(version, github_token), self.on_gallery(version)
        )
        if github and gallery:
            log.append("already on GitHub and the PowerShell Gallery: nothing to publish")
            return "\n".join(log) + "\n"
        if github or gallery:
            where, missing = ("GitHub", "the PowerShell Gallery") if github else (
                "the PowerShell Gallery", "GitHub")
            raise RuntimeError(
                f"{version} is on {where} but not {missing}: publishing to neither. "
                f"Bump ModuleVersion, or publish {version} to {missing} by hand."
            )

        # Build and check the package before publishing anywhere.
        package = await self.package()
        log.append(f"package: {await package.name()} built from {MODULE_NAME}/")
        log.extend(f"  {line}" for line in (await self.validate()).strip().splitlines())

        if dry_run:
            log.append("psgallery: would publish (dry run)")
            log.append(f"github: would create release v{version} at {commit} (dry run)")
            return "\n".join(log) + "\n"

        await self.publish_gallery(psgallery_api_key)
        log.append(f"psgallery: published https://www.powershellgallery.com/packages/{MODULE_NAME}/{version}")
        url = await self.publish_github(version, commit, github_token)
        log.append(f"github: released {url}")
        return "\n".join(log) + "\n"
