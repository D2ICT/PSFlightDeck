function Test-ModuleItem {
    # Result for one guest: 'Not compliant' with a warning, 'Not checked' when a check was not possible, or 'Compliant'.
    # This function only looks at the item. It never changes anything.
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][bool]$SignInAvailable,
        [Parameter(Mandatory)][datetime]$Now
    )
    if (@(Get-GuestWarning -Item $Item -SignInAvailable $SignInAvailable -Now $Now).Count) { return 'Not compliant' }
    if (@(Get-GuestGap -Item $Item -SignInAvailable $SignInAvailable).Count) { return 'Not checked' }
    'Compliant'
}
