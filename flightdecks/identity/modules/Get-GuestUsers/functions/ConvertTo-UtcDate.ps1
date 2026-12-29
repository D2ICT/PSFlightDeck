function ConvertTo-UtcDate {
    # A date from Graph as UTC, or $null when there is no date. It stops with an error if the value is not a date.
    param($Value)
    if (!$Value) { return $null }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime() }
    if ($Value -is [DateTimeOffset]) { return $Value.UtcDateTime }
    [DateTimeOffset]::Parse($Value, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
}
