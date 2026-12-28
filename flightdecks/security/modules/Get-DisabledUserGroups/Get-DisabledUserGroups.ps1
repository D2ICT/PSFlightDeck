#Requires -Version 7.6
<#
.SYNOPSIS
  Finds groups that still contain blocked accounts.
.DESCRIPTION
  Reads every account that is blocked from signing in, then the groups each one belongs to or owns.
  It only reads from the tenant. Flight Deck signs in and provides the paths.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Tenant,
    [string]$LogPath,
    [string]$ReportPath,
    [switch]$IncludeGuests
)

$ErrorActionPreference = 'Stop'
if (!$Tenant -or !$LogPath -or !$ReportPath -or !(Get-Command Write-FlightDeckLog -ErrorAction Ignore)) { throw 'This script was not started by Flight Deck. Run launch-FlightDeck.ps1, then open this module.' }
. (Join-Path $PSScriptRoot 'functions/Get-DisabledUser.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-DisabledUserGroup.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-DisabledUser.ps1')

Write-FlightDeckLog -LogPath $LogPath -Message 'Reading blocked accounts'
$users = @(Get-DisabledUser -IncludeGuests:$IncludeGuests)
Write-FlightDeckLog -LogPath $LogPath -Message "Found $($users.Count) blocked accounts"

$checked = 0
$failed = 0
$compliant = 0
$rows = @(foreach ($user in $users) {
        try {
            $memberships = @(Get-DisabledUserGroup -User $user)
            $isCompliant = Test-DisabledUser -Membership $memberships
            if ($isCompliant) { $compliant++ }
            $memberships | Select-Object *, @{ Name = 'Result'; Expression = { $isCompliant ? 'Compliant' : 'Not compliant' } }
        }
        catch {
            # One account must not end the report for all the others.
            $failed++
            Add-FlightDeckFailedItem -LogPath $LogPath -Item $user.userPrincipalName -Reason $_.Exception.Message
        }
        $checked++
        if ($checked % 25 -eq 0 -or $checked -eq $users.Count) { Write-FlightDeckLog -LogPath $LogPath -Message "Checked groups for $checked of $($users.Count) accounts" }
    }) | Sort-Object 'Group', 'Disabled user'
$rows = @($rows)
if ($failed -and $failed -eq $users.Count) { throw 'Could not read the groups of any blocked account. Check the log for the reason, then run the report again.' }

$people = @($rows.UserId | Select-Object -Unique).Count
$groupCount = @($rows.GroupId | Select-Object -Unique).Count
$ownerships = @($rows | Where-Object 'Role in group' -Match 'Owner').Count
$tested = $users.Count - $failed
$finding = $rows.Count ? "$people blocked account$($people -eq 1 ? ' is' : 's are') still in $groupCount group$($groupCount -eq 1 ? '' : 's')" : 'No blocked accounts are in a group'

# Totals for each group type, from the same rows as the main table.
$types = @($rows | Group-Object Type | Sort-Object Count -Descending | ForEach-Object {
        [pscustomobject]@{ 'Group type' = $_.Name; Groups = @($_.Group.GroupId | Select-Object -Unique).Count; Memberships = $_.Count; Share = Format-Percentage -Part $_.Count -Whole $rows.Count }
    })
if ($types) { $types += [pscustomobject]@{ 'Group type' = 'Total'; Groups = $groupCount; Memberships = $rows.Count; Share = '100.0%' } }
$total = [ordered]@{ 'Blocked accounts found' = $users.Count; 'Accounts checked' = $tested; 'Compliant accounts' = $compliant; 'Not compliant accounts' = $people }
if ($tested) { $total['Compliant accounts'] = "$compliant ($(Format-Percentage -Part $compliant -Whole $tested))" }

$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = $finding
    Total      = $total
    Summary    = @(
        if ($rows) {
            "$people of $tested checked accounts are not compliant. They hold $($rows.Count) group membership$($rows.Count -eq 1 ? '' : 's')."
            "$ownerships of these memberships $($ownerships -eq 1 ? 'has' : 'have') the Owner role."
            'The data does not say why these accounts are still in the groups.'
        }
    )
    Action     = @(
        if ($rows) { 'Ask each group owner if the blocked account must stay in the group.' }
        if ($ownerships) { 'Assign a new owner to a group before you remove its blocked owner.' }
    )
    Section    = @(if ($types) { @{ Title = 'Memberships by group type'; Column = 'Group type', 'Groups', 'Memberships', 'Share'; Row = $types } })
    TableTitle = 'All memberships'
    Column     = 'Group', 'Type', 'Disabled user', 'Role in group', 'Result'
    Row        = $rows
    Note       = @(
        'Shared mailboxes and meeting rooms can also have blocked accounts. Some results can be correct.'
        'The report shows direct memberships only.'
        'Microsoft Graph does not give the owners of distribution groups or of groups synced from an on-premises server.'
        if (!$IncludeGuests) { 'Guest accounts were not included.' }
    )
    Source     = 'Microsoft Graph: users, memberOf, ownedObjects'
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
