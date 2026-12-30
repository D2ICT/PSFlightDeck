@{
    Title                  = 'Set Out of Office Reply'
    Description            = 'Sets an automatic reply for a user who is away'
    Details                = 'Sets the automatic reply of one mailbox between a start and an end time. The reply stops by itself at the end time.
Type the sign-in name, the message for people inside the organisation, and both times. The message for external senders is optional. If you leave it empty, external senders get no reply.
All times are in the time zone of this PC. The report shows each time with its difference from UTC.
The report shows the current reply, dates and messages next to the new ones. The new messages replace the old ones.
It stops if the end is not after the start, if the end is in the past, or if no mailbox has the sign-in name.
It changes only the automatic reply. It does not change the calendar or decline meetings.'
    Category               = 'M365'
    Author                 = 'D2ICT'
    License                = 'MIT'
    # Shows a Draft label. Set it to $false when the module is finished.
    Draft                  = $false
    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.
    ToDo                   = @()
    Version                = '1.0.0'
    Script                 = 'Set-OutOfOffice.ps1'
    Mode                   = 'Update'
    # Everything is in Exchange Online, so the module needs no permission in Microsoft Graph.
    ReadPermissions        = @()
    UpdatePermissions      = @()
    ExchangeReadCommands   = @('Get-Mailbox', 'Get-MailboxAutoReplyConfiguration')
    ExchangeUpdateCommands = @('Set-MailboxAutoReplyConfiguration')
    RequiredModules        = @()
    MinimumCoreVersion     = '0.6.0'
    Parameters             = @(
        @{ Name = 'UserSignInName'; Label = 'Sign-in name'; Type = 'Text'; Default = ''; Pattern = '[\w''.!#^~+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+'; Hint = 'Type the full sign-in name of one user, such as alex@contoso.com.' }
        @{ Name = 'InternalMessage'; Label = 'Internal message'; Type = 'Text'; Default = ''; Pattern = '(?=.*[\p{L}\p{N}])[\p{L}\p{M}\p{N} .,:;!?''"\u2018\u2019\u201C\u201D&()/@#%+=*_\u2013\u2014-]{1,1000}'; Hint = 'Type a message of up to 1000 letters, numbers, spaces and common punctuation. Do not use < > $ or other special characters.' }
        @{ Name = 'ExternalMessage'; Label = 'External message (optional)'; Type = 'Text'; Default = ''; Pattern = '((?=.*[\p{L}\p{N}])[\p{L}\p{M}\p{N} .,:;!?''"\u2018\u2019\u201C\u201D&()/@#%+=*_\u2013\u2014-]{1,1000})?'; Hint = 'Type a message of up to 1000 letters, numbers, spaces and common punctuation. Do not use < > $ or other special characters. Or leave it empty to send no reply to external senders.' }
        @{ Name = 'StartTime'; Label = 'Start (PC time)'; Type = 'Text'; Default = ''; Pattern = '20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01]) ([01][0-9]|2[0-3]):[0-5][0-9]'; Hint = 'Type the date and time as year-month-day hour:minute, such as 2027-01-15 08:00.' }
        @{ Name = 'EndTime'; Label = 'End (PC time)'; Type = 'Text'; Default = ''; Pattern = '20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01]) ([01][0-9]|2[0-3]):[0-5][0-9]'; Hint = 'Type the date and time as year-month-day hour:minute, such as 2027-01-22 17:00.' }
    )
}
