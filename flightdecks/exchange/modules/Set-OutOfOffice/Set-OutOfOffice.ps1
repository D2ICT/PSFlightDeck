#Requires -Version 7.6
<#
.SYNOPSIS
  Set Out of Office Reply
.DESCRIPTION
  Sets an automatic reply for a user who is away
  Flight Deck starts this script, signs in and provides the paths.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Tenant,
    [string]$LogPath,
    [string]$ReportPath,
    [string]$UserSignInName,
    [string]$InternalMessage,
    [string]$ExternalMessage,
    [string]$StartTime,
    [string]$EndTime
)

$ErrorActionPreference = 'Stop'
if (!$Tenant -or !$LogPath -or !$ReportPath -or !(Get-Command Write-FlightDeckLog -ErrorAction Ignore)) { throw 'This script was not started by Flight Deck. Run launch-FlightDeck.ps1, then open this module.' }

. (Join-Path $PSScriptRoot 'functions/ConvertFrom-LocalTime.ps1')
. (Join-Path $PSScriptRoot 'functions/ConvertTo-PlainText.ps1')
. (Join-Path $PSScriptRoot 'functions/ConvertTo-UtcDate.ps1')
. (Join-Path $PSScriptRoot 'functions/Format-LocalTime.ps1')
. (Join-Path $PSScriptRoot 'functions/Format-Reply.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-TargetMailbox.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Update-ModuleItem.ps1')

# These checks come before anything is read. They apply to all three runs.
if ([string]::IsNullOrWhiteSpace($UserSignInName)) { throw 'No sign-in name was typed. Type the sign-in name of one user, then run the report again.' }
if ([string]::IsNullOrWhiteSpace($InternalMessage)) { throw 'The message for people inside the organisation is empty. Type a message, then run the report again.' }
$start = ConvertFrom-LocalTime -Text $StartTime -Name 'Start'
$end = ConvertFrom-LocalTime -Text $EndTime -Name 'End'
if ($end -le $start) { throw 'The end is not after the start. Type a later end, then run the report again.' }
if ($end -le [datetime]::UtcNow) { throw 'The end is in the past, so no reply would be sent. Type a later end, then run the report again.' }

# Everything that the reply must be. An empty external message means that external senders get no reply.
$wanted = [pscustomobject]@{
    state           = 'Scheduled'
    start           = $start
    end             = $end
    internalMessage = ($InternalMessage -replace '\s+', ' ').Trim()
    audience        = [string]::IsNullOrWhiteSpace($ExternalMessage) ? 'None' : 'All'
    externalMessage = ($ExternalMessage -replace '\s+', ' ').Trim()
}

# Step 1, preview: find what must change, and log the current value before anything is touched.
Write-FlightDeckLog -LogPath $LogPath -Message 'Reading the mailbox and its automatic reply'
$mailbox = Get-TargetMailbox -UserSignInName $UserSignInName
$item = Get-ModuleItem -Mailbox $mailbox
# Without a reply to external senders, the script leaves the old external message as it is.
if ($wanted.audience -eq 'None') { $wanted.externalMessage = $item.externalMessage }
$isCompliant = Test-ModuleItem -Item $item -Wanted $wanted
# $null means that the data cannot answer the question. Such a mailbox must never be changed.
if ($null -eq $isCompliant) { throw 'The current automatic reply could not be read completely. Nothing was changed. Run the report again. If it stops again, check the automatic reply in the Exchange admin center.' }

$old = Format-Reply $item
$new = Format-Reply $wanted
$oldText = @($old.Keys | ForEach-Object { "$($_): $($old[$_])" }) -join '; '
$newText = @($new.Keys | ForEach-Object { "$($_): $($new[$_])" }) -join '; '
$result = 'No change needed'
if ($isCompliant) { Write-FlightDeckLog -LogPath $LogPath -Message "No change needed: $($item.displayName). Current value: $oldText" }
else {
    # This logs the current value. Once the tech approved a preview, it also says if this change was in it.
    $result = Add-FlightDeckChange -LogPath $LogPath -Id $item.id -Item $item.displayName -OldValue $oldText -NewValue $newText
}
# An approved change that is not needed any more, because someone else changed the reply after the preview.
if (Get-FlightDeckMissingChange -LogPath $LogPath) { $result = 'Skipped: changed after the preview' }
if ($WhatIfPreference) { Write-FlightDeckLog -LogPath $LogPath -Message "Preview finished. Mailboxes to change: $($isCompliant ? 0 : 1)" }

# Only a change that the tech approved can be made. -WhatIf also makes ShouldProcess return $false.
if ($result -eq 'Approved' -and $PSCmdlet.ShouldProcess($item.displayName, 'Set the automatic reply')) {
    try {
        # Step 2, change: only after the tech approves.
        $result = 'Not changed'
        Update-ModuleItem -Item $item -Wanted $wanted -WhatIf:$WhatIfPreference
        $result = 'Not confirmed'
        Write-FlightDeckLog -LogPath $LogPath -Message "Changed: $($item.displayName)"

        # Step 3, confirm: read the settings again and run the same test. This waits up to 30 seconds for the change to show.
        $after = Wait-FlightDeckChange -Read { Get-ModuleItem -Mailbox $mailbox } -Test { param($Item) Test-ModuleItem -Item $Item -Wanted $wanted }
        $result = 'Changed and confirmed'
        $afterText = Format-Reply $after
        Write-FlightDeckLog -LogPath $LogPath -Message "Confirmed: $($item.displayName). Current value: $(@($afterText.Keys | ForEach-Object { "$($_): $($afterText[$_])" }) -join '; ')"
    }
    catch { Add-FlightDeckFailedItem -LogPath $LogPath -Item $item.displayName -Reason $_.Exception.Message }
}

$different = @($new.Keys | Where-Object { $old[$_] -cne $new[$_] }).Count
$rows = @($new.Keys | ForEach-Object { [pscustomobject]@{ 'Setting' = $_; 'Old value' = $old[$_]; 'New value' = $new[$_]; 'Result' = $old[$_] -ceq $new[$_] ? 'No change needed' : $result } })
$name = $item.displayName
# The report is saved before the script can stop, so that a completed change is never lost.
$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = switch ($result) {
        'No change needed' { "The automatic reply of $name is already set this way" }
        'Would change' { "The automatic reply of $name would be set" }
        'Changed and confirmed' { "The automatic reply of $name is set and confirmed" }
        'Not confirmed' { "The automatic reply of $name was sent to Exchange Online, but it is not confirmed" }
        'Not changed' { "The change to the automatic reply of $name failed" }
        default { "The automatic reply of $name was not changed" }
    }
    Total      = [ordered]@{ 'Settings that differ' = $different; 'Start' = $new['Start']; 'End' = $new['End']; 'External senders' = $new['External senders'] }
    Summary    = @(
        "The run checked one mailbox: $name. Mailbox type: $($mailbox.RecipientTypeDetails ? $mailbox.RecipientTypeDetails : 'Not available')."
        "All times are in the time zone of this PC, $([TimeZoneInfo]::Local.Id)."
        if ($start -le [datetime]::UtcNow) { 'The start is in the past, so the reply starts as soon as it is set.' }
        if ($item.state -ne 'Disabled' -and !$isCompliant) { 'This mailbox already had an automatic reply. The new one replaces it.' }
        if ($wanted.audience -eq 'None') { 'No external message was typed, so external senders get no reply.' }
    )
    Action     = @(
        if ($result -eq 'Would change') { 'Check the mailbox, both times and each message before you apply the change.' }
        if ($result -in 'Not changed', 'Not confirmed') { 'Open the automatic reply of this mailbox in the Exchange admin center. Check the times and the messages, and correct them there if they are wrong.' }
        if ($result -like 'Skipped:*') { 'Run the report again, because the change did not match the preview.' }
        if ($result -in 'Changed and confirmed', 'No change needed') { 'To stop the reply before the end time, open the Exchange admin center. Select the mailbox, then Others, then Manage automatic replies.' }
    )
    TableTitle = $WhatIfPreference ? 'Planned change' : 'Change'
    Column     = 'Setting', 'Old value', 'New value', 'Result'
    Row        = $rows
    Note       = @(
        'Old messages are shown as plain text. Their layout, links and pictures are not shown.'
        'The run does not check mail rules or the settings for remote domains. They can also stop or send automatic replies.'
        'The calendar and the meetings of the user are not changed.'
    )
    Source     = 'Exchange Online: Get-Mailbox and Get-MailboxAutoReplyConfiguration'
    Applied    = !$WhatIfPreference
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
if ($result -eq 'Not changed') { throw 'The change to the automatic reply failed. Read the report for the reason, and check the reply in the Exchange admin center.' }
if ($result -eq 'Not confirmed') { throw 'The automatic reply was sent to Exchange Online, but it is not confirmed. Check it in the Exchange admin center before you run the script again.' }
