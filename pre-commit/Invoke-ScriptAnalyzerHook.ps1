# pre-commit hook: runs PSScriptAnalyzer against the staged files passed in by pre-commit.
param(
    [Parameter(ValueFromRemainingArguments)]
    [string[]]$Path
)

$ErrorActionPreference = 'Stop'
Import-Module PSScriptAnalyzer

$results = foreach ($file in $Path) {
    Invoke-ScriptAnalyzer -Path $file
}

if ($results) {
    $results | Format-Table -AutoSize -Property Severity, RuleName, ScriptName, Line, Message | Out-String -Width 200 | Write-Output
    exit 1
}
