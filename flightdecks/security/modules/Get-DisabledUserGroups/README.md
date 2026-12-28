# Track groups with disabled users

Finds groups that still contain blocked accounts.

## What it does

Blocked accounts often stay in groups after someone leaves. This report lists each one, so you can check who still has a link to group email and files.

It reads every account that is blocked from signing in, then the groups each one belongs to or owns. It changes nothing.

## Before you run it

Start Flight Deck, open the Security deck and click Run report. Sign in with a Global Reader account. Do not run the script directly.

**Read permissions:** `GroupMember.Read.All` and `User.Read.All`.

## Options

- Include guest accounts. This is off at the start.

## Understand the report

| Column | Meaning |
|---|---|
| Group, Type | The group and what kind it is |
| Disabled user | The blocked account |
| Role in group | Member, Owner, or both |
| Result | Not compliant: the blocked account is still in a group |

- Shared mailboxes and meeting rooms usually have blocked accounts too, so some results may be expected.
- Only direct memberships are listed.
- Microsoft Graph does not give the owners of distribution groups, or of groups synced from an on-premises server.
- If one account cannot be read, the report lists it at the top and the run shows Pass with warnings.

## About

Script: `Get-DisabledUserGroups.ps1`. Category: M365. Author: PSFlightDeck. License: MIT.
