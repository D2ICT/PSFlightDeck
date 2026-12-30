function ConvertTo-UtcDate {
    # A date from Exchange Online as UTC, or $null when there is no date. It stops with an error if the value is not a date.
    param($Value)
    if (!$Value) { return $null }
    # Microsoft gives these times in UTC, but a date does not always say so. Without this, it would be read as local time.
    if ($Value -is [datetime]) { return $Value.Kind -eq 'Unspecified' ? [datetime]::SpecifyKind($Value, 'Utc') : $Value.ToUniversalTime() }
    if ($Value -is [DateTimeOffset]) { return $Value.UtcDateTime }
    [DateTimeOffset]::Parse($Value, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
}
