#Requires -Version 7.6
<#
.SYNOPSIS
  List Tenant License Usage
.DESCRIPTION
  Display all our licenses and display in user free license count
  Flight Deck starts this script, signs in and provides the paths.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Tenant,
    [string]$LogPath,
    [string]$ReportPath
)

$ErrorActionPreference = 'Stop'
if (!$Tenant -or !$LogPath -or !$ReportPath -or !(Get-Command Write-FlightDeckLog -ErrorAction Ignore)) { throw 'This script was not started by Flight Deck. Run launch-FlightDeck.ps1, then open this module.' }

. (Join-Path $PSScriptRoot 'functions/Get-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-License.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-ModuleItem.ps1')

$usesSampleData = $false

Write-FlightDeckLog -LogPath $LogPath -Message 'Reading licenses'
$licenses = @(Get-License)
$licenseName = @{}
foreach ($license in $licenses) { $licenseName[[string]$license.skuId] = $license.skuPartNumber }

Write-FlightDeckLog -LogPath $LogPath -Message 'Reading users'
$items = @(Get-ModuleItem)
Write-FlightDeckLog -LogPath $LogPath -Message "Found $($items.Count) users with a license"

$checked = 0
$failed = 0
# One entry for each license of each checked user.
$assigned = [System.Collections.Generic.List[string]]::new()
$rows = @(foreach ($item in $items) {
        try {
            $skuIds = @($item.assignedLicenses | ForEach-Object { [string]$_.skuId } | Select-Object -Unique)
            $names = @($skuIds | ForEach-Object { $licenseName[$_] ?? "Unknown license $_" } | Sort-Object)
            $enabled = Test-ModuleItem -Item $item
            [pscustomobject]@{
                'User'         = $item.displayName
                'Sign-in name' = $item.userPrincipalName ?? 'Not available'
                'Account'      = $enabled ? 'Enabled' : 'Disabled'
                'Licenses'     = $names -join ', '
                'Result'       = $enabled ? 'Compliant' : 'Not compliant'
            }
            $assigned.AddRange([string[]]$skuIds)
        }
        catch {
            # One item must not end the run for all the others.
            $failed++
            Add-FlightDeckFailedItem -LogPath $LogPath -Item $item.displayName -Reason $_.Exception.Message
        }
        $checked++
        if ($checked % 25 -eq 0 -or $checked -eq $items.Count) { Write-FlightDeckLog -LogPath $LogPath -Message "Checked $checked of $($items.Count) items" }
    })
if ($failed -and $failed -eq $items.Count) { throw 'Could not check any item. Read the log for the reason, then run the script again.' }
$rows = @($rows | Sort-Object 'Licenses', 'User')

# One row for each license type: the types that the tenant has, then any other type that a user has.
$userCount = @{}
foreach ($skuId in $assigned) { $userCount[$skuId]++ }
$licenseRows = @(
    foreach ($license in $licenses) {
        $owned = [int]$license.prepaidUnits.enabled
        $used = [int]$license.consumedUnits
        [pscustomobject]@{
            'License'         = $license.skuPartNumber
            'Status'          = $license.capabilityStatus ?? 'Not available'
            'Users'           = [int]$userCount[[string]$license.skuId]
            'Owned'           = $owned
            'In grace period' = [int]$license.prepaidUnits.warning
            'Assigned'        = $used
            'Free'            = [Math]::Max(0, $owned - $used)
        }
    }
    foreach ($skuId in $userCount.Keys | Where-Object { !$licenseName.ContainsKey($_) }) {
        [pscustomobject]@{
            'License'         = "Unknown license $skuId"
            'Status'          = 'Not available'
            'Users'           = $userCount[$skuId]
            'Owned'           = 'Not available'
            'In grace period' = 'Not available'
            'Assigned'        = 'Not available'
            'Free'            = 'Not available'
        }
    }
)
# Most used license type first. Types with the same number of users are in name order.
$licenseRows = @($licenseRows | Sort-Object @{ Expression = 'Users'; Descending = $true }, @{ Expression = 'License' })

# Every figure comes from the rows, so that the report always agrees with its own table.
$disabled = @($rows | Where-Object Result -EQ 'Not compliant')
$notCompliant = $disabled.Count
$noneFree = @($licenseRows | Where-Object { $_.Free -is [int] -and $_.Free -eq 0 }).Count
$overAssigned = @($licenseRows | Where-Object { $_.Assigned -is [int] -and $_.Assigned -gt $_.Owned })
if ($notCompliant) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message "$notCompliant disabled users have a license" }

$sections = @(
    if ($notCompliant) { @{ Title = 'Warning: disabled users with a license'; Column = 'User', 'Sign-in name', 'Licenses'; Row = $disabled } }
    @{ Title = 'Licenses by type'; Column = 'License', 'Status', 'Users', 'Owned', 'In grace period', 'Assigned', 'Free'; Row = $licenseRows }
)

$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = "$notCompliant of $($rows.Count) licensed users are disabled"
    Total      = [ordered]@{
        'Users with a license'           = $rows.Count
        'Disabled users with a license'  = $notCompliant
        'License types'                  = $licenseRows.Count
        'License types with none free'   = $noneFree
    }
    Summary    = @(
        if ($notCompliant) {
            "Warning: disabled users with a license: $notCompliant."
            'The data does not say why these users are disabled.'
        }
        if ($overAssigned) { "More licenses are assigned than owned for: $($overAssigned.License -join ', ')." }
    )
    Action     = @(
        if ($notCompliant) {
            'Check each disabled user in the warning table.'
            'Remove the license if the user does not need it.'
            'If a group gives the license, change the group membership.'
        }
        if ($overAssigned) { 'Check the subscriptions for the license types that have more assigned than owned.' }
    )
    Section    = $sections
    TableTitle = 'Users and their licenses'
    Column     = 'User', 'Sign-in name', 'Account', 'Licenses', 'Result'
    Row        = $rows
    Note       = @(
        'License names are the Microsoft part numbers.'
        'Free is Owned minus Assigned. It is never less than 0. Owned does not include units in the grace period.'
        'Users counts the users in this report. Assigned is the count from Microsoft. The two can differ.'
        'The report does not show if a license comes from a group or is assigned directly.'
        'Guest accounts are included. Users without a license are not listed.'
    )
    Source     = 'Microsoft Graph: users and subscribedSkus'
    SampleData = $usesSampleData
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
