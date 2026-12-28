function Test-DisabledUser {
    # Compliance test for one blocked account: $true when it is in no group, $false when it still is.
    param([AllowEmptyCollection()][object[]]$Membership = @())
    $Membership.Count -eq 0
}
