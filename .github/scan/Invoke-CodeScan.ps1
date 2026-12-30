#Requires -Version 7.6
<#
.SYNOPSIS
  Scans every PowerShell file with PSScriptAnalyzer and Injection Hunter.
.DESCRIPTION
  GitHub runs this for every push and pull request. You can run it on your own PC too. It changes nothing.
  It stops with an error if PSScriptAnalyzer finds an error, if a file uses a command that the rules forbid, or if
  Injection Hunter finds something that is not in accepted.psd1. Other PSScriptAnalyzer notices do not stop it.
.EXAMPLE
  ./.github/scan/Invoke-CodeScan.ps1
#>
[CmdletBinding()]
param([string]$Path = (Split-Path (Split-Path $PSScriptRoot)))

$ErrorActionPreference = 'Stop'
$missing = @('PSScriptAnalyzer', 'InjectionHunter' | Where-Object { !(Get-Module -ListAvailable $_) })
if ($missing) { throw "Install these first: $($missing -join ', '). Run: $(($missing | ForEach-Object { "Install-PSResource -Name $_" }) -join '; ')" }
Import-Module PSScriptAnalyzer
$hunter = (Get-Module -ListAvailable InjectionHunter | Sort-Object Version | Select-Object -Last 1).Path -replace '\.psd1$', '.psm1'
$accepted = @((Import-PowerShellDataFile (Join-Path $PSScriptRoot 'accepted.psd1')).Accepted)
# PSScriptAnalyzer calls these warnings. Here they stop the scan.
$forbidden = 'PSAvoidUsingInvokeExpression', 'PSAvoidUsingAllowUnencryptedAuthentication', 'PSAvoidUsingBrokenHashAlgorithms'

$root = (Resolve-Path $Path).Path
# The private folders, run files and downloaded updates are not published, so they are left out.
$files = @(Get-ChildItem $root -File -Recurse -Force -Include '*.ps1', '*.psm1', '*.psd1', '*.ps1.txt' | ForEach-Object {
        $name = [IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/')
        if ($name -notmatch '^(\.git|\.updates|agents|outputs|website)/') { [pscustomobject]@{ Name = $name; Path = $_.FullName } }
    })
if (!$files) { throw "No PowerShell files were found in $root." }

$problems = @()
$used = @()
foreach ($file in $files) {
    $code = [IO.File]::ReadAllText($file.Path)
    # The templates of the module builder have places to fill in, such as {{Name}}. Without them, the code can be read.
    if ($file.Name.EndsWith('.txt')) { $code = $code -replace '\{\{\w+\}\}' }
    $found = @(Invoke-ScriptAnalyzer -ScriptDefinition $code | Where-Object { $_.Severity -in 'Error', 'ParseError' -or $_.RuleName -in $forbidden })
    foreach ($risk in Invoke-ScriptAnalyzer -ScriptDefinition $code -CustomRulePath $hunter) {
        $match = @($accepted | Where-Object { $_.File -eq $file.Name -and $_.Rule -eq $risk.RuleName -and $_.Text -ceq $risk.Extent.Text })
        if ($match) { $used += $match } else { $found += $risk }
    }
    foreach ($problem in $found) { $problems += "$($file.Name), line $($problem.Line): $($problem.RuleName). $($problem.Message)`n    $($problem.Extent.Text)" }
}

foreach ($entry in $accepted | Where-Object { $_ -notin $used }) { Write-Warning "accepted.psd1 lists $($entry.Text) in $($entry.File), but it was not found. Remove that entry." }
if ($problems) {
    $problems | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    throw "The scan found $($problems.Count) problem$($problems.Count -eq 1 ? '' : 's') in $($files.Count) files. Correct the code. Only a maintainer adds a finding to accepted.psd1, after a review."
}
Write-Host "Scanned $($files.Count) files. No problems were found. Findings that were reviewed before: $($used.Count)."
