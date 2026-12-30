function Update-ModuleItem {
    # Sets the automatic reply of one mailbox. The script calls this only after the tech approves.
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Wanted)
    if (!$Item.id) { throw 'The mailbox ID is missing, so nothing was changed.' }
    # The message goes in as HTML, with each special character encoded, so that it arrives exactly as it was typed.
    $page = { param($Text) "<html><body>$([Net.WebUtility]::HtmlEncode($Text))</body></html>" }
    $setting = @{
        Identity         = $Item.id
        AutoReplyState   = $Wanted.state
        StartTime        = $Wanted.start
        EndTime          = $Wanted.end
        InternalMessage  = & $page $Wanted.internalMessage
        ExternalAudience = $Wanted.audience
    }
    if ($Wanted.audience -ne 'None') { $setting.ExternalMessage = & $page $Wanted.externalMessage }
    if ($PSCmdlet.ShouldProcess($Item.displayName, 'Set the automatic reply')) {
        Set-MailboxAutoReplyConfiguration @setting -Confirm:$false -ErrorAction Stop | Out-Null
    }
}
