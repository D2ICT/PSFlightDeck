# Remove a disabled user from groups

Find the groups that one disabled user is a direct member of, and remove the user from them.

## What it reports

- The groups that the user would be removed from, or was removed from.
- The skipped groups, with the reason.
- The groups that could not be checked.

The report and the log show the user, the group and the group ID. Use them to add a membership back by hand. Nothing is undone automatically. The module does not delete any user or group.

## Before you run it

This module is in the security deck. Start Flight Deck, open the module, enter the sign-in name and click Run report. Do not run the script directly.

1. **Report:** sign in with a Global Reader account and run the report. It changes nothing.
2. **Preview:** click Sign in to make changes and use an admin account. It reads everything again and lists each change.
3. **Apply changes:** check the list, then type the tenant's domain to approve it. Only the listed changes are made, and each one is checked again.

Use the same sign-in name in the preview and the apply step. With a different name, nothing is changed.

## Option

**Sign-in name of the disabled user (required)** (`UserName`): the full sign-in name of one user. Upper and lower case do not matter. Flight Deck accepts only a full sign-in name, such as `alex@contoso.com`. For any other text, or an empty one, it shows a message and does not start the run. The run stops and changes nothing if no user has the name, or if the user is not disabled.

## Check these before you apply

- Shared, room and equipment mailbox accounts are usually disabled. Make sure that the name is the account that you expect.
- Guest accounts are included.
- A removal from a Microsoft 365 group also removes access to what the group gives, such as a team in Teams. The module does not change group owners.

## Skipped groups

The module never changes these groups:

- Dynamic groups
- Groups synced from on-premises
- Mail-enabled security groups
- Distribution lists
- Role-assignable groups
- Groups that give licenses
- Groups in a restricted management administrative unit

Before you remove a user from a group that gives licenses, check what data depends on the license. For example, mailbox data can be deleted after the license is removed. See [remove licenses](https://learn.microsoft.com/microsoft-365/admin/manage/assign-licenses-to-users).

## Understand the result

| Item | Meaning |
|---|---|
| Compliant | The user is no longer a direct member of the group. The module confirms this after a removal |
| Not compliant | The disabled user is a direct member of a group that the module can change |
| Not checked | The group could not be read, or data that the skip rules need is missing. The module never changes it |
| Skipped | A rule above applies to the group |

| Run result | Meaning |
|---|---|
| Pass | The script finished. It does not mean that no problems were found |
| Pass with warnings | The script finished, but some items failed or were not checked. The report lists them |
| Fail | The script stopped. The run page says what happened and what to do. This also happens when every item failed |

## Limits

The module does not check indirect memberships, directory roles or administrative units. A group with hidden membership can be missing from the report.

## Permissions, role and license

| Permission | Use |
|---|---|
| User.Read.All | Read the user and the list of memberships |
| GroupMember.Read.All | Read the group details |
| GroupMember.ReadWrite.All | Remove a membership |

- **Report:** Global Reader.
- **Changes:** Groups Administrator.
- **License:** no extra license is needed to read this data.

**PowerShell module:** Microsoft.Graph.Authentication 2.41.1 or later.

## About

Script: `Remove-DisabledUserGroups.ps1`. Category: M365. Author: D2ICT. License: MIT.
