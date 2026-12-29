#Requires -Version 7.6
<#
.SYNOPSIS
  Remove a disabled user from groups
.DESCRIPTION
  Find the groups that one disabled user is a direct member of, and remove the user from them.
  Flight Deck starts this script, signs in and provides the paths.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Tenant,
    [string]$LogPath,
    [string]$ReportPath,
    [string]$UserName
)

$ErrorActionPreference = 'Stop'
if (!$Tenant -or !$LogPath -or !$ReportPath -or !(Get-Command Write-FlightDeckLog -ErrorAction Ignore)) { throw 'This script was not started by Flight Deck. Run launch-FlightDeck.ps1, then open this module.' }
# This check comes before anything is read. It applies to all three runs.
if ([string]::IsNullOrWhiteSpace($UserName)) { throw 'Enter the sign-in name of one disabled user' }

. (Join-Path $PSScriptRoot 'functions/Get-TargetUser.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-SkipReason.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Update-ModuleItem.ps1')

$usesSampleData = $false
$newValue = 'Not a member'

Write-FlightDeckLog -LogPath $LogPath -Message 'Reading the user and the groups of the user'
$user = Get-TargetUser -UserName $UserName
$items = @(Get-ModuleItem -User $user | Sort-Object groupName, groupId)
Write-FlightDeckLog -LogPath $LogPath -Message "Found $($items.Count) items"

# Step 1, preview: find what must change, and log the current value of each item before anything is touched.
$checked = 0
$failed = 0
$plan = [Collections.Generic.List[object]]::new()
$skipped = [Collections.Generic.List[object]]::new()
foreach ($item in $items) {
    try {
        if ($item.readError) { throw $item.readError }
        $reason = Get-SkipReason -Item $item
        if ($reason) {
            $skipped.Add([pscustomobject]@{ 'User' = $item.userDisplayName; 'Sign-in name' = $item.userPrincipalName; 'Group' = $item.groupName; 'Group ID' = $item.groupId; 'Reason' = $reason })
            Write-FlightDeckLog -LogPath $LogPath -Message "Skipped: $($item.displayName). Reason: $reason"
        }
        else {
            $isCompliant = Test-ModuleItem -Item $item
            # $null means that the data cannot answer the question. Such an item must never be changed.
            if ($null -eq $isCompliant) { throw 'This item could not be checked, so it will not be changed.' }
            if (!$isCompliant) {
                $change = @{ Id = $item.id; Item = $item.displayName; OldValue = 'Member'; NewValue = $newValue }
                # This logs the current value. Once the tech approved a preview, it also says if this change was in it.
                $result = Add-FlightDeckChange -LogPath $LogPath @change
                $plan.Add([pscustomobject]@{ 'User' = $item.userDisplayName; 'Sign-in name' = $item.userPrincipalName; 'Group' = $item.groupName; 'Group ID' = $item.groupId; 'Result' = $result; Item = $change.Item; Source = $item })
            }
        }
    }
    catch {
        # One item must not end the run for all the others.
        $failed++
        Add-FlightDeckFailedItem -LogPath $LogPath -Item $item.displayName -Reason $_.Exception.Message
    }
    $checked++
    if ($checked % 25 -eq 0 -or $checked -eq $items.Count) { Write-FlightDeckLog -LogPath $LogPath -Message "Checked $checked of $($items.Count) items" }
}
$notChecked = $failed
$toRemove = $plan.Count
# Approved changes that are not needed any more, or that belong to another user than the one in this run.
foreach ($missing in Get-FlightDeckMissingChange -LogPath $LogPath) {
    $plan.Add([pscustomobject]@{ 'User' = 'Not available'; 'Sign-in name' = 'Not available'; 'Group' = $missing.Item; 'Group ID' = 'Not available'; 'Result' = 'Skipped: changed after the preview'; Item = $missing.Item; Source = $null })
}
if ($WhatIfPreference) { Write-FlightDeckLog -LogPath $LogPath -Message "Preview finished. Items to change: $($plan.Count)" }

foreach ($row in $plan) {
    # Only a change that the tech approved can be made. -WhatIf also makes ShouldProcess return $false.
    if ($row.Result -ne 'Approved') { continue }
    if (!$PSCmdlet.ShouldProcess($row.Item, "Change 'Member' to '$newValue'")) { continue }
    try {
        # Step 2, change: only after the tech approves, one item at a time.
        $row.Result = 'Not changed'
        Update-ModuleItem -Item $row.Source -Value $newValue -WhatIf:$WhatIfPreference
        $row.Result = 'Not confirmed'
        Write-FlightDeckLog -LogPath $LogPath -Message "Changed: $($row.Item)"

        # Step 3, confirm: read the item again and run the same test. This waits up to 30 seconds for the change to show.
        $null = Wait-FlightDeckChange -Read { Get-ModuleItem -Id $row.Source.id } -Test { param($Item) $Item -and (Test-ModuleItem -Item $Item) }
        $row.Result = 'Changed and confirmed'
        Write-FlightDeckLog -LogPath $LogPath -Message "Confirmed: $($row.Item). Current value: $newValue"
    }
    catch {
        $failed++
        Add-FlightDeckFailedItem -LogPath $LogPath -Item $row.Item -Reason $_.Exception.Message
    }
}

$confirmed = @($plan | Where-Object Result -EQ 'Changed and confirmed').Count
$approved = @($plan | Where-Object Result -NE 'Skipped: not in the preview').Count
# The report is saved before the script can stop, so that completed changes are never lost.
$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = if (!$WhatIfPreference) { "$confirmed of $approved approved changes are confirmed" }
    elseif (!$items.Count) { "$($user.userPrincipalName) is not a direct member of any group" }
    else { "$($plan.Count) of $($items.Count) group memberships would be removed" }
    Total      = [ordered]@{ 'Direct group memberships' = $items.Count; 'Memberships to remove' = $toRemove; 'Memberships skipped' = $skipped.Count; 'Failed or not checked' = @(Get-FlightDeckFailedItem).Count }
    Summary    = @(
        "The run checked one disabled account: $($user.userPrincipalName)."
        "Direct group memberships: $($items.Count). To remove: $toRemove. Skipped: $($skipped.Count). Not checked: $notChecked."
    )
    Action     = @(
        if ($WhatIfPreference -and $plan.Count) { 'Check each planned change before you apply it.' }
        if (!$WhatIfPreference -and @($plan | Where-Object Result -Like 'Skipped:*').Count) { 'Some memberships were skipped because they did not match the preview. Check that the sign-in name is the same as in the preview. Then run the report again.' }
        if ($skipped.Count) { 'Check the skipped groups. Remove the user by hand only when it is safe.' }
    )
    Section    = @(
        if ($skipped.Count) { @{ Title = 'Skipped groups'; Column = 'User', 'Sign-in name', 'Group', 'Group ID', 'Reason'; Row = $skipped } }
    )
    TableTitle = $WhatIfPreference ? 'Planned changes' : 'Changes'
    Column     = 'User', 'Sign-in name', 'Group', 'Group ID', 'Result'
    Row        = $plan
    Note       = @(
        'The run does not check indirect memberships, directory roles or administrative units.'
        'A group with hidden membership can be missing from this report.'
        'Guest accounts are included. Shared, room and equipment mailbox accounts are included too, because they are usually disabled. Check that the account is the one that you expect.'
        'The module does not change group owners.'
    )
    Source     = 'Microsoft Graph: users, memberships and groups'
    SampleData = $usesSampleData
    Applied    = !$WhatIfPreference
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
if ($failed -and $failed -eq $items.Count) { throw 'Every item failed. Read the report for what was changed, then run the script again.' }
