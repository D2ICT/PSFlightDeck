function Format-Reply {
    # The settings of an automatic reply in plain words. The report shows them one below the other. The approval and the log show them as one text.
    param([Parameter(Mandatory)]$Reply)
    $states = @{ Disabled = 'Off'; Enabled = 'On, with no end date'; Scheduled = 'On between two dates' }
    $audiences = @{ None = 'No reply'; Known = 'Only contacts of the user'; All = 'All external senders' }
    $external = $Reply.externalMessage ? $Reply.externalMessage : 'None'
    # A text can be in the mailbox while nobody receives it.
    if ($Reply.audience -eq 'None') { $external = $Reply.externalMessage ? "Not sent. Saved text: $external" : 'Not sent' }
    [ordered]@{
        'Automatic reply'  = $states[$Reply.state] ?? "Unknown ($($Reply.state))"
        'Start'            = Format-LocalTime $Reply.start
        'End'              = Format-LocalTime $Reply.end
        'Internal message' = $Reply.internalMessage ? $Reply.internalMessage : 'None'
        'External senders' = $audiences[$Reply.audience] ?? "Unknown ($($Reply.audience))"
        'External message' = $external
    }
}
