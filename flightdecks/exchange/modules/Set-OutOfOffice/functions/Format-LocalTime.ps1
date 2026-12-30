function Format-LocalTime {
    # A UTC time as text in the time zone of this PC. It always shows the difference from UTC, so that the time is clear.
    param([AllowNull()][Nullable[datetime]]$Time, [TimeZoneInfo]$TimeZone = [TimeZoneInfo]::Local)
    if ($null -eq $Time) { return 'Not used' }
    [TimeZoneInfo]::ConvertTime([DateTimeOffset]::new($Time), $TimeZone).ToString("yyyy-MM-dd HH:mm '(UTC'zzz')'", [cultureinfo]::InvariantCulture)
}
