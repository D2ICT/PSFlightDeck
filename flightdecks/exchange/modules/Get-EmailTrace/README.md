# Trace Email Delivery

Traces whether an email was delivered, filtered or failed

## What it does

The report lists the messages to or from an address in the last 1 to 10 days, with the newest first. Each row has the time, sender, recipient, subject, status and message ID.

It also counts the messages for each status, and says if the limit of 5000 messages was reached.

Report only. It must never change anything.

## Before you run it

This module is in the exchange deck. Start Flight Deck, open the module and click Run report. Do not run the script directly.

It reads from Exchange Online, so a second Microsoft window opens at the first run in a session. Use the same account in both windows.

**Exchange Online commands**

- Get-MessageTraceV2 ([Microsoft's page](https://learn.microsoft.com/powershell/module/exchangepowershell/get-messagetracev2?view=exchange-ps))

**Role**

Use an account with the Global Reader role.

**Read permissions**

None in Microsoft Graph, except those that Flight Deck needs to sign in.

**Update permissions**

None.

**PowerShell modules**

- ExchangeOnlineManagement 3.10.1 or later. Flight Deck checks it before the sign-in.

## Options

Type a sender, a recipient or both. Without one of them, nothing is read, because the report would list the mail of the whole tenant.

| Option | What you can type |
|---|---|
| Sender address | One full email address, such as `alex@contoso.com` |
| Recipient address | One full email address |
| Part of the subject (optional) | Up to 120 letters, numbers, spaces and common punctuation. If the subject has another character, type a part without it |
| Days to look back (1 to 10) | A number from 1 to 10. It starts at 2 |

## Understand the result

| Result | Meaning |
|---|---|
| Pass | The script finished. It does not mean that no problems were found |
| Pass with warnings | The script finished, but some items failed. The report lists them |
| Fail | The script stopped. The run page says what happened and what to do |

## Compliant, Not compliant and Not checked

One item is one message to one recipient.

| Result | Status from Microsoft |
|---|---|
| Compliant | Delivered |
| Not compliant | Failed, Quarantined or Filtered as spam |
| Not checked | Pending, Getting status, Expanded, and every other status |

## Limits

- Exchange Online gives 5000 messages at most. If the report says that the list is not complete, use fewer days or type both addresses.
- Delivered can also mean the Junk Email folder. The data does not say which folder.
- The data does not say why a message was not delivered. The message trace in the Exchange admin center shows more details.
- Expanded means that Microsoft replaced a group with its members. Each member has another row, but not when you search for the address of the group.
- A new message or a new status can take 10 minutes to show.
- All times are in UTC.

## About

Script: `Get-EmailTrace.ps1`. Category: M365. Author: D2ICT. License: MIT.
