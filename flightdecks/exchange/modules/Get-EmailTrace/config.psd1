@{
    Title                = 'Trace Email Delivery'
    Description          = 'Traces whether an email was delivered, filtered or failed'
    Details              = 'Finds messages to or from one address in the last 1 to 10 days. Type a sender, a recipient or both. You can also type a part of the subject.
Lists the time, sender, recipient, subject, status and message ID of each message, with the newest first.
Each row is one message to one recipient. It is Not compliant when it failed, was quarantined or was filtered as spam. It is Not checked when Microsoft has no final status yet.
Counts the messages for each status, and says if the limit of 5000 messages was reached.
It changes nothing.'
    Category             = 'M365'
    Author               = 'D2ICT'
    License              = 'MIT'
    # Shows a Draft label. Set it to $false when the module is finished.
    Draft                = $false
    # What is still open. Remove each line when it is done. Draft must stay $true until the list is empty.
    ToDo                 = @()
    Version              = '1.0.1'
    Script               = 'Get-EmailTrace.ps1'
    Mode                 = 'ReadOnly'
    # Everything comes from Exchange Online, so the module needs no permission in Microsoft Graph.
    ReadPermissions      = @()
    UpdatePermissions    = @()
    ExchangeReadCommands = @('Get-MessageTraceV2')
    RequiredModules      = @()
    MinimumCoreVersion   = '0.6.0'
    # Without one of them, the report would list the mail of the whole tenant. Core 0.6.1 or later says so before the run starts.
    AtLeastOne           = @('SenderAddress', 'RecipientAddress')
    Parameters           = @(
        @{ Name = 'SenderAddress'; Label = 'Sender address'; Type = 'Text'; Default = ''; Pattern = '([\w''.!#^~=+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+)?'; Hint = 'Type a full email address, such as alex@contoso.com. Or leave it empty and type a recipient.' }
        @{ Name = 'RecipientAddress'; Label = 'Recipient address'; Type = 'Text'; Default = ''; Pattern = '([\w''.!#^~=+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+)?'; Hint = 'Type a full email address, such as alex@contoso.com. Or leave it empty and type a sender.' }
        @{ Name = 'Subject'; Label = 'Part of the subject (optional)'; Type = 'Text'; Default = ''; Pattern = '[\p{L}\p{M}\p{N} .,:;!?''&()/\[\]#%+_-]{0,120}'; Hint = 'Type up to 120 letters, numbers, spaces and common punctuation. If the subject has another character, type a part without it.' }
        @{ Name = 'Days'; Label = 'Days to look back (1 to 10)'; Type = 'Text'; Default = '2'; Pattern = '[1-9]|10'; Hint = 'Type a number of days from 1 to 10.' }
    )
}
