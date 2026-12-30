function Get-ModuleItem {
    # The automatic reply of one mailbox. The script also uses this to read the settings again after a change.
    param([Parameter(Mandatory)]$Mailbox)
    $found = @(Get-MailboxAutoReplyConfiguration -Identity "$($Mailbox.Guid)" -ErrorAction Stop)
    if ($found.Count -ne 1) { throw "Exchange Online gave $($found.Count) results for one mailbox. Nothing was changed. Run the report again." }
    $reply = $found[0]
    $state = "$($reply.AutoReplyState)"
    [pscustomobject]@{
        id              = "$($Mailbox.Guid)"
        displayName     = "$($Mailbox.DisplayName) ($($Mailbox.UserPrincipalName))"
        state           = $state
        # Exchange Online also gives dates when there is no schedule. They mean nothing then, and they change by themselves.
        start           = $state -eq 'Scheduled' ? (ConvertTo-UtcDate $reply.StartTime) : $null
        end             = $state -eq 'Scheduled' ? (ConvertTo-UtcDate $reply.EndTime) : $null
        internalMessage = ConvertTo-PlainText "$($reply.InternalMessage)"
        audience        = "$($reply.ExternalAudience)"
        externalMessage = ConvertTo-PlainText "$($reply.ExternalMessage)"
    }
}
