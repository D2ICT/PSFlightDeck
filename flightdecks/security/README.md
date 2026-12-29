# Security

Finds risky access in Microsoft 365. Modules marked Can make changes can also fix what they find, after you confirm.

## Modules

| Module | What it does |
|---|---|
| Get-DisabledUserGroups | Finds groups that still contain blocked accounts |
| Remove-DisabledUserGroups | Finds the groups that one disabled user is a direct member of, and removes the user from them |
