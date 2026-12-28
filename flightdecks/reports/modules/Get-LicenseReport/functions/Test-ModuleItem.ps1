function Test-ModuleItem {
    # Compliance test for one licensed user: $true when the account is enabled, $false when it is disabled.
    # This function only looks at the item. It never changes anything.
    param([Parameter(Mandatory)]$Item)
    if ($null -eq $Item.accountEnabled) { throw 'Microsoft Graph did not give the account status.' }
    [bool]$Item.accountEnabled
}
