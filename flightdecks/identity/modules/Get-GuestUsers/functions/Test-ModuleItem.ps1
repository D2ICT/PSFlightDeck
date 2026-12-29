function Test-ModuleItem {
    # Compliance test for one guest: $true when the guest has no warning.
    # This function only looks at the item. It never changes anything.
    param(
        [Parameter(Mandatory)]$Item,
        [Parameter(Mandatory)][bool]$SignInAvailable,
        [Parameter(Mandatory)][datetime]$Now
    )
    @(Get-GuestWarning -Item $Item -SignInAvailable $SignInAvailable -Now $Now).Count -eq 0
}
