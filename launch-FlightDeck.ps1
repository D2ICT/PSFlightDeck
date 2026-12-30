#Requires -Version 7.6
<#
.SYNOPSIS
  Starts PowerShell Flight Deck and opens it in your browser.
.DESCRIPTION
  Finds the decks in the flightdecks folder and shows them on a local web page. Only this PC can open the page.
  Press Ctrl+C to stop. That also signs out of any connected tenant.
.EXAMPLE
  ./launch-FlightDeck.ps1
.EXAMPLE
  ./launch-FlightDeck.ps1 -Port 8081
#>
[CmdletBinding()]
param([ValidateRange(1024, 65535)][int]$Port = 8080, [switch]$NoBrowser)

$ErrorActionPreference = 'Stop'
$core = Join-Path $PSScriptRoot 'core'

function Get-MixedCopyNotice {
    # Says which files of core and the module builder belong to another version, or nothing. A sync or a copy that did
    # not finish leaves such a mix, and the version number alone does not show it.
    # It is in this file, and it runs before core is loaded, because core can be the part that is mixed.
    param([Parameter(Mandatory)][string]$Path)
    try {
        $rows = Import-Csv (Join-Path $Path 'FILEHASHES.txt') -Header File, Version, Hash
        $old = foreach ($part in 'core', 'moduleBuilder') {
            $version = "$((Import-PowerShellDataFile (Join-Path $Path "$part/config.psd1")).Version)"
            $listed = @($rows | Where-Object { $_.File -like "$part/*" -or ($part -eq 'core' -and $_.File -eq 'launch-FlightDeck.ps1') })
            # While someone works on a new version, it is not in the list yet. Then there is nothing to compare with.
            foreach ($row in $listed | Where-Object Version -EQ $version) {
                $file = Join-Path $Path $row.File
                if (!(Test-Path $file)) { "$($row.File) (missing)"; continue }
                $hash = (Get-FileHash $file).Hash
                if ($hash -eq $row.Hash) { continue }
                # A file that matches no version at all was edited. The file check reports that.
                $other = $listed | Where-Object { $_.File -eq $row.File -and $_.Hash -eq $hash } | Select-Object -Last 1
                if ($other) { "$($row.File) ($($other.Version))" }
            }
        }
    }
    catch { return }
    if ($old) { "This copy of Flight Deck has a mix of old and new files, so pages or modules can be wrong or missing. If OneDrive syncs this folder, let it finish. If not, get a clean copy. Then start Flight Deck again. Files: $($old -join ', ')." }
}

$mixedNotice = Get-MixedCopyNotice -Path $PSScriptRoot
if ($mixedNotice) { Write-Warning $mixedNotice }
Import-Module (Join-Path $core 'FlightDeck.psm1') -Force
Import-Module (Join-Path $core 'FlightDeck.Session.psm1') -Force
Import-Module (Join-Path $core 'FlightDeck.Updates.psm1') -Force

$config = Get-FlightDeckConfig
$missing = @($config.RequiredModules | Where-Object { $needed = $_; !(Get-Module -ListAvailable $needed.Name | Where-Object Version -EQ $needed.Version) })
if ($missing) {
    Write-Host 'Install these PowerShell modules first. The steps are in core/README.md.' -ForegroundColor Yellow
    # Pode.Web 1.0.0 is a release candidate, which needs its full version name.
    $missing | ForEach-Object { Write-Host "  Install-PSResource -Name $($_.Name) -Version $($_.Name -eq 'Pode.Web' ? '1.0.0-rc1 -Prerelease' : $_.Version)" }
    return
}
Import-Module Pode -RequiredVersion 2.14.2
Import-Module Pode.Web -RequiredVersion 1.0.0
Import-Module (Join-Path $core 'web/FlightDeck.Web.psm1') -Force

# A new random key each launch. Without it, other websites and other programs cannot use this address.
$key = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
$session = New-TenantSession

# If an update was cut off, put the old version of that module back first.
$updateNotice = "$(Restore-InterruptedUpdate)"
if ($updateNotice) { Write-Warning $updateNotice }
# Home shows both in the same bar.
$updateNotice = "$updateNotice $mixedNotice".Trim()

# Compare core, this file and the module builder with the published list before the pages start. A difference is only a warning, and Home shows it too.
$published = Get-PublishedHash -Url $config.HashFileUrl
$coreCheck = Get-CoreHashStatus -PublishedHash $published
if ($coreCheck.Status -eq 'Changed') {
    Write-Warning "Flight Deck's core files differ from the published version: $($coreCheck.Files -join ', '). Continue only if you know who changed them and why."
}
$builderCheck = Get-ModuleBuilderHashStatus -PublishedHash $published
if ($builderCheck.Status -eq 'Changed') {
    Write-Warning "The module builder's files differ from the published version: $($builderCheck.Files -join ', '). Do not create modules with it unless you know who changed them and why."
}
Write-Host "Flight Deck: http://localhost:$Port/?key=$key"
Write-Host 'Press Ctrl+C to stop.'
try { & (Join-Path $core 'web/Start-WebServer.ps1') -Port $Port -Key $key -Session $session -Config $config -PublishedHash $published -CoreCheck $coreCheck -BuilderCheck $builderCheck -UpdateNotice $updateNotice -NoBrowser:$NoBrowser }
finally { Close-TenantSession -Session $session }
