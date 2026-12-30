function Get-TargetMailbox {
    # Reads the one mailbox that the tech named. It stops the run unless exactly one mailbox has that sign-in name.
    # Exchange Online also finds a mailbox by its alias or display name, so the sign-in name is compared again here.
    param([Parameter(Mandatory)][string]$UserSignInName)
    try { $found = @(Get-Mailbox -Identity $UserSignInName -ErrorAction Stop | Where-Object { $_.UserPrincipalName -eq $UserSignInName }) }
    catch {
        # Only the error for a mailbox that does not exist. Every other error must stop the run as it is.
        if ("$($_.FullyQualifiedErrorId) $($_.Exception.Message)" -notmatch 'ManagementObjectNotFound|couldn.t be found') { throw }
        $found = @()
    }
    # Without an ID, Exchange Online would give the settings of every mailbox.
    if ($found.Count -ne 1 -or !"$($found[0].Guid)") { throw "No mailbox has the sign-in name '$UserSignInName'. Nothing was changed. Check the spelling, and check that the user has a mailbox in Exchange Online." }
    $found[0]
}
