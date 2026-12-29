#Requires -Version 7.6
<#
.SYNOPSIS
  Adds the hashes of core, the launcher, the module builder and every published module to FILEHASHES.txt.
.DESCRIPTION
  For maintainers. Run it after a change is reviewed. It never replaces a version that is already listed, so a changed
  file needs a new version first. Drafts are left out. If anything is wrong, nothing is written.
.EXAMPLE
  ./core/Update-HashFile.ps1 -WhatIf
.EXAMPLE
  ./core/Update-HashFile.ps1
#>
[CmdletBinding(SupportsShouldProcess)]
param()

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'FlightDeck.psm1')
$root = Split-Path $PSScriptRoot
$hashFile = Join-Path $root 'FILEHASHES.txt'

$text = (Test-Path $hashFile) ? (Read-SharedFile $hashFile) : ''
$listed = @(ConvertFrom-HashFile $text)
$lineCount = @($text -split '\r?\n' | Where-Object { $_.Trim() }).Count
if ($listed.Count -ne $lineCount) { throw 'FILEHASHES.txt has a line that cannot be read. Restore the file from Git.' }

$items = @([pscustomobject]@{ Name = 'core'; Path = $PSScriptRoot; Prefix = 'core/'; Version = (Get-FlightDeckConfig).Version })
$problems = @()
$builderVersion = Get-ModuleBuilderVersion
if ($builderVersion) { $items += [pscustomobject]@{ Name = 'moduleBuilder'; Path = (Join-Path $root 'moduleBuilder'); Prefix = 'moduleBuilder/'; Version = $builderVersion } }
else { $problems += 'moduleBuilder: config.psd1 has no version that can be read.' }
foreach ($module in Get-FlightDeckModule) {
    if ($module.Draft) { Write-Host "Left out $($module.Name), because it is a draft."; continue }
    if ($module.Problem) { $problems += "$($module.Name): $($module.Problem)"; continue }
    $items += [pscustomobject]@{ Name = $module.Name; Path = $module.Path; Prefix = "flightdecks/$($module.Deck)/modules/$($module.Name)/"; Version = $module.Version }
}

$newRows = @()
foreach ($item in $items) {
    $hashes = @{}
    (Get-FolderHash -Path $item.Path).GetEnumerator() | ForEach-Object { $hashes["$($item.Prefix)$($_.Key)"] = $_.Value }
    # The launcher is outside core, but it has the same version.
    if ($item.Name -eq 'core') { $hashes['launch-FlightDeck.ps1'] = (Get-FileHash (Join-Path $root 'launch-FlightDeck.ps1') -Algorithm SHA256).Hash }
    $files = @($hashes.Keys | Sort-Object)
    foreach ($file in $files) {
        if ($file.Contains(',')) { $problems += "$($item.Name): $file has a comma in its name. Rename the file." }
        # Git publishes text files with LF line endings, so the hash of a CRLF file would never match.
        # A file with a zero byte is binary, such as a PNG, and Git leaves it as it is.
        $content = [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes((Join-Path $root $file)))
        if ($content.Contains("`r`n") -and !$content.Contains([char]0)) { $problems += "$($item.Name): change the line endings to LF in $file." }
    }

    $check = $item.Name -eq 'core' ? (Get-CoreHashStatus $listed) : (Get-FolderHashStatus -Path $item.Path -Prefix $item.Prefix -Version $item.Version -PublishedHash $listed)
    if ($check.Status -eq 'Verified') { continue }
    $sameVersion = $listed | Where-Object { $_.Version -eq $item.Version -and $_.Path.StartsWith($item.Prefix, 'OrdinalIgnoreCase') }
    if ($sameVersion) {
        $problems += "$($item.Name): version $($item.Version) is already listed, but these files changed: $($check.Files -join ', '). Increase the version."
        continue
    }
    foreach ($file in $files) { $newRows += "$file,$($item.Version),$($hashes[$file])" }
}

if ($problems) { throw "FILEHASHES.txt was not changed.`n$($problems -join "`n")" }
if (!$newRows) { Write-Host 'FILEHASHES.txt is up to date.'; return }
if ($PSCmdlet.ShouldProcess($hashFile, "Add $($newRows.Count) rows")) {
    $start = $text -and !$text.EndsWith("`n") ? "$text`n" : $text
    Write-SharedFile -Path $hashFile -Text "$start$($newRows -join "`n")`n"
    Write-Host "Added $($newRows.Count) rows to FILEHASHES.txt."
}
