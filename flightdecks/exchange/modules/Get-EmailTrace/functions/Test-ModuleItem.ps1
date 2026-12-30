function Test-ModuleItem {
    # Compliance test for one message to one recipient: $true when Microsoft delivered it, $false when it did not.
    # Every other status, such as Pending or Expanded, does not say if a person got the message, so it is $null.
    param([Parameter(Mandatory)]$Item)
    switch ("$($Item.Status)") {
        'Delivered' { return $true }
        { $_ -in 'Failed', 'Quarantined', 'FilteredAsSpam' } { return $false }
        default { return $null }
    }
}
