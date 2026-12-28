# List Tenant License Usage

Display all our licenses and display in user free license count

## What it does

The report lists all license types in the tenant and all users that have a license.

- **Licenses by type:** users, owned, in grace period, assigned and free licenses. The most used type is first.
- **Users and their licenses:** each licensed user, the account status and the license names.
- **Warning:** a separate table lists disabled users that have a license.

Free is the number of unused licenses: owned minus assigned, and never less than 0.

Report only. It never changes anything.

## Before you run it

This module is in the reports deck. Start Flight Deck, open the module and click Run report. Do not run the script directly.

**Read permissions**

- User.Read.All
- LicenseAssignment.Read.All

The account that signs in also needs a role that can read licenses, for example Global Reader or Directory Readers.

**Update permissions**

None.

**PowerShell modules**

- Microsoft.Graph.Authentication 2.41.1 or later

## Options

None.

## Understand the result

| Result | Meaning |
|---|---|
| Pass | The script finished. It does not mean that no problems were found |
| Pass with warnings | The script finished, but some items failed. The report lists them |
| Fail | The script stopped. The run page says what happened and what to do |

| User | Meaning |
|---|---|
| Compliant | The user has a license and the account is enabled |
| Not compliant | The user has a license and the account is disabled |

## About

Script: `Get-LicenseReport.ps1`. Category: M365. Author: D2ICT. License: MIT.
