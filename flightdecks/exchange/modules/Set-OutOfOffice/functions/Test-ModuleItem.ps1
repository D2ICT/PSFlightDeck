function Test-ModuleItem {
    # Compliance test for one mailbox: $true when its automatic reply is exactly what the tech typed, $false when it is not,
    # $null when Exchange Online did not give the settings that the answer needs.
    # This function only looks at the item. It never changes anything.
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Wanted)
    if ($Item.state -notin 'Disabled', 'Enabled', 'Scheduled' -or $Item.audience -notin 'None', 'Known', 'All') { return $null }
    if ($Item.state -eq 'Scheduled' -and (!$Item.start -or !$Item.end)) { return $null }
    if ($Item.state -ne $Wanted.state -or $Item.audience -ne $Wanted.audience) { return $false }
    # The tech types minutes, so a difference in seconds means nothing.
    if ([math]::Abs(($Item.start - $Wanted.start).TotalSeconds) -ge 60 -or [math]::Abs(($Item.end - $Wanted.end).TotalSeconds) -ge 60) { return $false }
    if ($Item.internalMessage -cne $Wanted.internalMessage) { return $false }
    # Without a reply to external senders, an old external message can stay in the mailbox. Nobody receives it.
    $Wanted.audience -eq 'None' -or $Item.externalMessage -ceq $Wanted.externalMessage
}
