# Review Guest Users

Lists guest users, when they last signed in, and which ones to review or remove

## What it does

The report lists every guest user with name, email, invitation status, date added, last successful sign-in and whether the account is enabled.

It shows these totals: guests, enabled guests, inactive guests and invitations not accepted. Warnings are first. Then the oldest sign-in is first, with no sign-in on record at the top.

Report only. It does not change or remove any guest.

## Before you run it

This module is in the identity deck. Start Flight Deck, open the module and click Run report. Do not run the script directly.

**Read permissions**

- User.Read.All ([List users](https://learn.microsoft.com/graph/api/user-list?view=graph-rest-1.0))
- AuditLog.Read.All ([Inactive user accounts](https://learn.microsoft.com/entra/identity/monitoring-health/howto-manage-inactive-user-accounts))

**Role**

Use an account with the Global Reader role.

**License**

Sign-in dates need Entra ID P1 or P2.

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

## Compliant, Not compliant and Not checked

A guest is **Not compliant** when the account is enabled and one of these is true:

- The guest was added more than 90 days ago, and has no successful sign-in in the last 90 days or none on record.
- The guest has no date added, and the last successful sign-in is more than 90 days ago.
- The invitation is still pending, and the guest was added more than 30 days ago.

An enabled guest with no warning is **Not checked** when one of these is true:

- Microsoft Graph refused the sign-in dates.
- The guest has no date added and no sign-in on record.
- The invitation is pending, and the guest has no date added.

All other guests are **Compliant**. Disabled guests are always Compliant.

**Invitations not accepted** counts every pending invitation, including new and disabled guests. It can be higher than the number of invitation warnings.

## Limits

- Microsoft Graph can refuse the sign-in dates. This usually means that there is no Entra ID P1 or P2 license. Inactivity is then not checked. The heading of the report says so.
- Microsoft has no successful sign-in dates from before December 2023.
- A new sign-in can take some hours to show.
- The data does not say why a guest has not signed in.

## If something looks wrong

Microsoft Graph can sometimes refuse the sign-in dates for a tenant that has a license. See [this Microsoft page](https://learn.microsoft.com/troubleshoot/entra/entra-id/users-groups-entra-apis/b2c-or-tenant-premium-license-sign-in-activities). Run the report again. If the result is the same, contact the module author.

## About

Script: `Get-GuestUsers.ps1`. Category: M365. Author: D2ICT. License: MIT.
