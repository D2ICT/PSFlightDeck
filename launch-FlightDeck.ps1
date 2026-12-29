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
