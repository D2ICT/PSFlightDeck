function Get-StatusText {
    # The delivery status in plain words, the same as in the Exchange admin center.
    param([AllowNull()][AllowEmptyString()][string]$Status)
    switch ($Status) {
        '' { 'Not available' }
        'FilteredAsSpam' { 'Filtered as spam' }
        'GettingStatus' { 'Getting status' }
        default { $Status }
    }
}
