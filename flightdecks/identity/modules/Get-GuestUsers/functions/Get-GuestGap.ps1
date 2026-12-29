function Get-GuestGap {
    # The checks that were not possible for one guest, as short texts. No output means that nothing is missing.
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][bool]$SignInAvailable
    )
    # Disabled guests are not checked for warnings, so nothing is missing for them.
    if ($Item.accountEnabled -ne $true) { return }

    $added = ConvertTo-UtcDate $Item.createdDateTime
    if (!$SignInAvailable) { 'Inactivity not checked' }
    elseif (!$added -and !(ConvertTo-UtcDate $Item.signInActivity.lastSuccessfulSignInDateTime)) { 'No date added and no sign-in on record' }
    if (!$added -and $Item.externalUserState -eq 'PendingAcceptance') { 'Pending invitation has no date added' }
}
