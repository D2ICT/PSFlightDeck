#Requires -Version 7.6
<#
.SYNOPSIS
  Review Guest Users
.DESCRIPTION
  Lists guest users, when they last signed in, and which ones to review or remove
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
. (Join-Path $PSScriptRoot 'functions/Test-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-GuestWarning.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-GuestGap.ps1')
. (Join-Path $PSScriptRoot 'functions/ConvertTo-UtcDate.ps1')

$usesSampleData = $false
if ($usesSampleData) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message 'This run uses sample data. Nothing was read from the tenant.' }

Write-FlightDeckLog -LogPath $LogPath -Message 'Reading guest users'
$signInAvailable = $true
$items = @(Get-ModuleItem -SignInAvailable ([ref]$signInAvailable))
Write-FlightDeckLog -LogPath $LogPath -Message "Found $($items.Count) items"
if (!$signInAvailable) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message 'Microsoft Graph refused the sign-in dates. Inactivity was not checked.' }

$now = [datetime]::UtcNow
$checked = 0
$failed = 0
$results = @(foreach ($item in $items) {
        try {
            $warnings = @(Get-GuestWarning -Item $item -SignInAvailable $signInAvailable -Now $now)
            $added = ConvertTo-UtcDate $item.createdDateTime
            $lastSignIn = $signInAvailable ? (ConvertTo-UtcDate $item.signInActivity.lastSuccessfulSignInDateTime) : $null
            $reasons = @($warnings) + @(Get-GuestGap -Item $item -SignInAvailable $signInAvailable)
            $result = Test-ModuleItem -Item $item -SignInAvailable $signInAvailable -Now $now
            $reason = if ($reasons) { $reasons -join '; ' }
            elseif ($item.accountEnabled -eq $false) { 'Disabled, no warnings' }
            else { 'None' }
            [pscustomobject]@{
                'Name'                    = $item.displayName
                'Email'                   = $item.mail ? $item.mail : 'None'
                'Invitation'              = switch ($item.externalUserState) { 'Accepted' { 'Accepted' } 'PendingAcceptance' { 'Pending' } default { 'Not available' } }
                'Added'                   = $added ? $added.ToString('yyyy-MM-dd') : 'Not available'
                'Last successful sign-in' = !$signInAvailable ? 'Not available' : ($lastSignIn ? $lastSignIn.ToString('yyyy-MM-dd') : 'None recorded')
                'Enabled'                 = $null -eq $item.accountEnabled ? 'Not available' : ($item.accountEnabled ? 'Yes' : 'No')
                'Reason'                  = $reason
                'Result'                  = $result
                # Used for the sort order only. These are not columns.
                SortResult                = @('Not compliant', 'Not checked', 'Compliant').IndexOf($result)
                SortDate                  = $signInAvailable ? ($lastSignIn ?? [datetime]::MinValue) : ($added ?? [datetime]::MaxValue)
                Inactive                  = [bool]($warnings -like 'No sign-in*')
                LatePending               = [bool]($warnings -like 'Invitation pending*')
            }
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

# Warnings first, then Not checked. In each group, the oldest sign-in first, with no sign-in on record at the top.
$rows = @($results | Sort-Object SortResult, SortDate, Name)

# Guest, enabled and invitation totals count every guest that was read. Warning figures come from the rows.
$enabled = @($items | Where-Object { $_.accountEnabled -eq $true }).Count
$pending = @($items | Where-Object { $_.externalUserState -eq 'PendingAcceptance' }).Count
$notCompliant = @($rows | Where-Object Result -EQ 'Not compliant').Count
$inactive = @($rows | Where-Object Inactive).Count
$latePending = @($rows | Where-Object LatePending).Count
$notChecked = @($rows | Where-Object Result -EQ 'Not checked').Count

$finding = "$notCompliant of $($rows.Count) guests have a warning. Guests not checked: $notChecked."
if (!$signInAvailable) { $finding = "Inactivity was not checked, so Compliant does not mean active. $finding" }

$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = $finding
    Total      = [ordered]@{
        'Guests'                   = $items.Count
        'Enabled guests'           = $enabled
        'Inactive guests'          = $signInAvailable ? $inactive : 'Not available'
        'Invitations not accepted' = $pending
    }
    Summary    = @(
        if (!$signInAvailable) { 'Microsoft Graph refused the sign-in dates. This usually means that there is no Entra ID P1 or P2 license.' }
        "Guests with the result Not checked: $notChecked. The Reason column says why."
        'Invitations not accepted counts every pending invitation. It includes new guests and disabled guests.'
        "An invitation warning applies only to an enabled guest who was added more than 30 days ago. Guests with this warning: $latePending."
        if ($failed) { "Guests that failed with an error: $failed. They are not in the table." }
    )
    Action     = @(
        if ($inactive) { 'Ask if each inactive guest still needs access. Remove a guest who does not.' }
        if ($latePending) { 'Send each late invitation again, or remove the guest.' }
    )
    TableTitle = 'All guests'
    Column     = 'Name', 'Email', 'Invitation', 'Added', 'Last successful sign-in', 'Enabled', 'Reason', 'Result'
    Row        = $rows
    Note       = @(
        'Disabled guests get no warnings.'
        'The data does not say why a guest has not signed in.'
        'None recorded means that Microsoft has no successful sign-in date. Dates before December 2023 are not recorded.'
        'A new sign-in can take some hours to show.'
        'All dates are in UTC.'
    )
    Source     = 'Microsoft Graph: users'
    SampleData = $usesSampleData
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
