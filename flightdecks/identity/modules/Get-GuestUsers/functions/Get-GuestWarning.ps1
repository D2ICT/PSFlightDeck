function Get-GuestWarning {
    # The warnings for one guest, as short texts. No output means no warning.
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][bool]$SignInAvailable,
        [Parameter(Mandatory)][datetime]$Now
    )
    # Disabled guests get no warnings.
    if ($Item.accountEnabled -ne $true) { return }

    $added = ConvertTo-UtcDate $Item.createdDateTime
    # Without a date added, the age of the guest is not known.
    if (!$added) { return }
    $age = ($Now - $added).TotalDays

    if ($SignInAvailable -and $age -gt 90) {
        $lastSignIn = ConvertTo-UtcDate $Item.signInActivity.lastSuccessfulSignInDateTime
        if (!$lastSignIn) { 'No sign-in on record' }
        elseif (($Now - $lastSignIn).TotalDays -gt 90) { 'No sign-in in 90 days' }
    }
    if ($Item.externalUserState -eq 'PendingAcceptance' -and $age -gt 30) { 'Invitation pending over 30 days' }
}
