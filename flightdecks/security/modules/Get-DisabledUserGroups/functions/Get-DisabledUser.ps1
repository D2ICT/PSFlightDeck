function Get-DisabledUser {
    # Accounts that are blocked from signing in. Guests are left out unless asked for.
    param([switch]$IncludeGuests)
    $users = Get-FlightDeckGraphData -Uri 'v1.0/users?$filter=accountEnabled eq false&$select=id,displayName,userPrincipalName,userType&$top=999'
    $users | Where-Object { $IncludeGuests -or $_.userType -ne 'Guest' }
}
