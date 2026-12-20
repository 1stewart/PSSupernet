# Installs the modules used by CI (.github/workflows/validate-*.yml).
$ErrorActionPreference = 'Stop'

Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

Install-Module -Name Pester -RequiredVersion 6.3.0 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module -Name PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser -Force

Get-Module -ListAvailable Pester, PSScriptAnalyzer | Select-Object Name, Version

# Install the git hooks defined in .pre-commit-config.yaml (PSScriptAnalyzer + Pester).
pre-commit install --install-hooks
if ($LASTEXITCODE -ne 0) { throw "pre-commit install failed with exit code $LASTEXITCODE" }
