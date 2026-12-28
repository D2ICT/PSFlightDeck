#Requires -Version 7.6
<#
.SYNOPSIS
  Tests this module only. It connects to nothing and needs no sign-in.
.DESCRIPTION
  You can run this script directly. Run it after every change, then increase Version in config.psd1.
.EXAMPLE
  ./Invoke-Tests.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
if (!(Get-Module -ListAvailable Pester | Where-Object Version -GE '5.5.0')) { throw 'Pester 5.5 or later is not installed. In PowerShell, run: Install-PSResource -Name Pester' }
Import-Module Pester -MinimumVersion 5.5.0

$config = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'config.psd1')
$name = Split-Path $PSScriptRoot -Leaf
$result = Invoke-Pester -Path (Join-Path $PSScriptRoot 'tests') -Output Detailed -PassThru
if ($result.Result -ne 'Passed') {
    Write-Host "$name $($config.Version): the tests did not pass. Fix the errors above, then run this script again." -ForegroundColor Red
    exit 1
}
Write-Host "$name $($config.Version): all $($result.PassedCount) tests passed. If you changed any file, increase Version in config.psd1." -ForegroundColor Green
