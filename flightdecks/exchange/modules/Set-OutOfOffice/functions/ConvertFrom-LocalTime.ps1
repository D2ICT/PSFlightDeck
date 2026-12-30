function ConvertFrom-LocalTime {
    # Turns the text that the tech typed, in the time zone of this PC, into UTC. Name is Start or End, for the message.
    param([Parameter(Mandatory)][string]$Text, [Parameter(Mandatory)][string]$Name, [TimeZoneInfo]$TimeZone = [TimeZoneInfo]::Local)
    $time = [datetime]::MinValue
    if (![datetime]::TryParseExact($Text, 'yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture, 'None', [ref]$time)) { throw "$Name '$Text' is not a real date and time. Type it like 2027-01-15 17:00, then run the report again." }
    # When the clocks go forward, one hour does not exist. When they go back, one hour happens twice.
    if ($TimeZone.IsInvalidTime($time) -or $TimeZone.IsAmbiguousTime($time)) { throw "$Name '$Text' is in the hour when the clocks change, so it is not clear. Type a time at least one hour earlier or later, then run the report again." }
    [TimeZoneInfo]::ConvertTimeToUtc($time, $TimeZone)
}
