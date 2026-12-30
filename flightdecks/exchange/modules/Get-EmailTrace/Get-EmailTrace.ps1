#Requires -Version 7.6
<#
.SYNOPSIS
  Trace Email Delivery
.DESCRIPTION
  Traces whether an email was delivered, filtered or failed
  Flight Deck starts this script, signs in and provides the paths.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Tenant,
    [string]$LogPath,
    [string]$ReportPath,
    [string]$SenderAddress,
    [string]$RecipientAddress,
    [string]$Subject,
    [string]$Days = '2'
)

$ErrorActionPreference = 'Stop'
if (!$Tenant -or !$LogPath -or !$ReportPath -or !(Get-Command Write-FlightDeckLog -ErrorAction Ignore)) { throw 'This script was not started by Flight Deck. Run launch-FlightDeck.ps1, then open this module.' }

. (Join-Path $PSScriptRoot 'functions/Get-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/Test-ModuleItem.ps1')
. (Join-Path $PSScriptRoot 'functions/ConvertTo-UtcDate.ps1')
. (Join-Path $PSScriptRoot 'functions/Get-StatusText.ps1')

# A trace without an address would list the mail of the whole tenant.
if (!$SenderAddress -and !$RecipientAddress) { throw 'No sender and no recipient was typed. Type at least one of the two addresses, then run the report again.' }

# The most that Exchange Online gives for one request.
$limit = 5000
Write-FlightDeckLog -LogPath $LogPath -Message 'Reading the message trace'
$items = @(Get-ModuleItem -SenderAddress $SenderAddress -RecipientAddress $RecipientAddress -Subject $Subject -Days ([int]$Days) -Limit $limit)
Write-FlightDeckLog -LogPath $LogPath -Message "Found $($items.Count) items"
$isLimited = $items.Count -ge $limit
if ($isLimited) { Write-FlightDeckLog -LogPath $LogPath -Level Warning -Message "The limit of $limit messages was reached. There can be more." }

$checked = 0
$failed = 0
$rows = @(foreach ($item in $items) {
        try {
            # $null means that the data cannot answer the question. It must never look Compliant.
            $isCompliant = Test-ModuleItem -Item $item
            $received = ConvertTo-UtcDate $item.Received
            [pscustomobject]@{
                'Time (UTC)' = $received ? $received.ToString('yyyy-MM-dd HH:mm:ss') : 'Not available'
                'Sender'     = $item.SenderAddress
                'Recipient'  = $item.RecipientAddress
                'Subject'    = $item.Subject
                'Status'     = Get-StatusText $item.Status
                'Message ID' = $item.MessageId
                'Result'     = $null -eq $isCompliant ? 'Not checked' : ($isCompliant ? 'Compliant' : 'Not compliant')
                # Used for the sort order only. This is not a column.
                SortDate     = $received ?? [datetime]::MinValue
            }
        }
        catch {
            # One item must not end the run for all the others.
            $failed++
            Add-FlightDeckFailedItem -LogPath $LogPath -Item "Message to $($item.RecipientAddress)" -Reason $_.Exception.Message
        }
        $checked++
        if ($checked % 250 -eq 0 -or $checked -eq $items.Count) { Write-FlightDeckLog -LogPath $LogPath -Message "Checked $checked of $($items.Count) items" }
    })
if ($failed -and $failed -eq $items.Count) { throw 'Could not check any item. Read the log for the reason, then run the script again.' }
$rows = @($rows | Sort-Object SortDate -Descending -Stable)

# Results come from the rows, so that the report agrees with its own table. Not checked also counts the failed items, so the numbers add up to every item found.
$delivered = @($rows | Where-Object Result -EQ 'Compliant').Count
$notDelivered = @($rows | Where-Object Result -EQ 'Not compliant').Count
$tested = $delivered + $notDelivered
$notChecked = $items.Count - $tested
$statuses = @($items | Group-Object { Get-StatusText $_.Status } | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name | ForEach-Object { [pscustomobject]@{ 'Status' = $_.Name; 'Messages' = $_.Count } })
$quarantined = @($items | Where-Object Status -EQ 'Quarantined').Count
$period = $Days -eq '1' ? 'the last day' : "the last $Days days"

$finding = $items.Count ? "$notDelivered of $tested messages with a final status were not delivered" : "No messages were found in $period"
if ($isLimited) { $finding = "This list is not complete. $finding" }

$report = @{
    ReportPath = $ReportPath
    ModulePath = $PSScriptRoot
    Tenant     = $Tenant
    Finding    = $finding
    Total      = [ordered]@{
        'Messages found' = $items.Count
        'Delivered'      = $tested ? "$delivered ($(Format-Percentage -Part $delivered -Whole $tested))" : 0
        'Not delivered'  = $notDelivered
        'Not checked'    = $notChecked
    }
    Summary    = @(
        "Period: $period. Sender: $($SenderAddress ? $SenderAddress : 'any'). Recipient: $($RecipientAddress ? $RecipientAddress : 'any'). Part of the subject: $($Subject ? $Subject : 'any')."
        if ($isLimited) { "Exchange Online gives $limit messages at most, and that limit was reached. There can be more messages." }
        if ($notChecked) { "$notChecked of $($items.Count) messages have no final result. They are not counted as delivered." }
        if ($notDelivered) { 'This data does not say why a message was not delivered.' }
    )
    Action     = @(
        if ($isLimited) { 'Use fewer days, or type both addresses, then run the report again.' }
        if ($notDelivered) { 'Open the message trace in the Exchange admin center to see why a message was not delivered. Search for its message ID.' }
        if ($quarantined) { 'Check that a quarantined message is safe before you release it.' }
        if ($notChecked) { 'Wait 10 minutes, then run the report again for a message that is pending or getting status.' }
        if (!$items.Count) { 'Check the spelling of each address. Then ask the sender for the exact time and address.' }
    )
    Section    = @(if ($statuses) { @{ Title = 'Messages for each status'; Column = 'Status', 'Messages'; Row = $statuses } })
    TableTitle = 'All messages'
    Column     = 'Time (UTC)', 'Sender', 'Recipient', 'Subject', 'Status', 'Message ID', 'Result'
    Row        = $rows
    Note       = @(
        'Each row is one message to one recipient. A message to three people is three rows.'
        'Delivered can also mean the Junk Email folder. This data does not say which folder.'
        'Expanded means that Microsoft replaced a group with its members. Each member has another row, but not when you search for the address of the group.'
        'A new message or a new status can take 10 minutes to show.'
        'All times are in UTC.'
    )
    Source     = 'Exchange Online: Get-MessageTraceV2'
}
New-FlightDeckReport @report
Write-FlightDeckLog -LogPath $LogPath -Message 'Report saved'
