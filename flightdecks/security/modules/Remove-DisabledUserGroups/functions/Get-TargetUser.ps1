function Get-TargetUser {
    # Reads the one user that the tech named. It stops the run unless that user exists and is disabled.
    # It asks Graph for this sign-in name only, so no other user is read.
    param([Parameter(Mandatory)][string]$UserName)
    $value = [uri]::EscapeDataString($UserName.Replace("'", "''"))
    $uri = "v1.0/users?`$filter=userPrincipalName eq '$value'&`$select=id,displayName,userPrincipalName,accountEnabled"
    $found = @(Get-FlightDeckGraphData -Uri $uri | Where-Object { $_.userPrincipalName -eq $UserName })
    if ($found.Count -ne 1) { throw "No user has the sign-in name '$UserName'. Nothing was changed. Enter the full sign-in name, then run the report again." }
    if ($null -eq $found[0].accountEnabled) { throw "The account status of '$UserName' could not be read. Nothing was changed. Check that your account can read users." }
    if ($found[0].accountEnabled) { throw "The user '$UserName' is not disabled. Nothing was changed. Enter the sign-in name of one disabled user." }
    $found[0]
}
