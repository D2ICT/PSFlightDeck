function Get-ModuleItem {
    # Every guest user, with only the fields that the report uses.
    # SignInAvailable is set to $false when the tenant has no license for sign-in dates.
    param([Parameter(Mandatory)][ref]$SignInAvailable)

    $uri = "v1.0/users?`$filter=userType eq 'Guest'&`$select=id,displayName,mail,externalUserState,createdDateTime,accountEnabled"
    $SignInAvailable.Value = $true
    try {
        # Graph gives 500 users in a page at most when signInActivity is selected.
        $guests = @(Get-FlightDeckGraphData -Uri "$uri,signInActivity&`$top=500")
    }
    catch {
        # Only the license error has a fallback. A missing permission or role must stop the run.
        if ("$($_.Exception.Message) $($_.ErrorDetails.Message)" -notmatch 'RequestFromNonPremiumTenantOrB2CTenant|have premium license') { throw }
        $SignInAvailable.Value = $false
        $guests = @(Get-FlightDeckGraphData -Uri "$uri&`$top=999")
    }
    $guests
}
