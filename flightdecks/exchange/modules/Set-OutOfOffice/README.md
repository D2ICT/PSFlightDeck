# Set Out of Office Reply

Sets an automatic reply for a user who is away

## What it does

The module sets the automatic reply of one mailbox between a start and an end time. The reply stops by itself at the end time.

The report shows the current reply, dates and messages next to the new ones. The new messages replace the old ones.

It changes only the automatic reply. It does not change the calendar or decline meetings.

## Before you run it

This module is in the exchange deck. Start Flight Deck, open the module, fill in the options and click Run report. Do not run the script directly.

Flight Deck guides you through three steps:

1. **Report:** sign in with a Global Reader account and run the report. It changes nothing.
2. **Preview:** click Sign in to make changes and use an admin account. It reads everything again and shows the change.
3. **Apply changes:** check the mailbox, the times and the messages, then type the tenant's domain to approve them. The module sets the reply and reads it again to confirm it.

It works in Exchange Online, so a second Microsoft window opens at the first run after each sign-in. Use the same account in both windows.

**Role**

- **Report:** Global Reader.
- **Changes:** Exchange Administrator.

**Exchange Online commands**

| Command | Use |
|---|---|
| [Get-Mailbox](https://learn.microsoft.com/powershell/module/exchangepowershell/get-mailbox?view=exchange-ps) | Find the mailbox |
| [Get-MailboxAutoReplyConfiguration](https://learn.microsoft.com/powershell/module/exchangepowershell/get-mailboxautoreplyconfiguration?view=exchange-ps) | Read the automatic reply |
| [Set-MailboxAutoReplyConfiguration](https://learn.microsoft.com/powershell/module/exchangepowershell/set-mailboxautoreplyconfiguration?view=exchange-ps) | Set the automatic reply |

**Permissions in Microsoft Graph**

None, except those that Flight Deck needs to sign in.

**PowerShell modules**

- ExchangeOnlineManagement 3.10.1 or later. Flight Deck checks it before the sign-in.

## Options

| Option | What you can type |
|---|---|
| Sign-in name | Required. The full sign-in name of one user, such as `alex@contoso.com` |
| Internal message | Required. The reply to people inside the organisation. One line of up to 1000 letters, numbers, spaces and common punctuation |
| External message (optional) | The reply to external senders, with the same rule. If you leave it empty, external senders get no reply |
| Start and End (PC time) | Required. A date and time as year-month-day hour:minute, such as `2027-01-15 08:00` |

**Times are in the time zone of the PC that runs Flight Deck.** If the user is in another time zone, convert the times first. The report shows each time with its difference from UTC, such as `2027-01-15 08:00 (UTC+13:00)`.

A start in the past is allowed. The reply then starts as soon as it is set.

## Turn the reply off

The reply stops at the end time. To stop it earlier:

1. Open the Exchange admin center, then Recipients and Mailboxes.
2. Select the mailbox, then Others.
3. Under Automatic replies, select Manage automatic replies.
4. Turn the automatic replies off and save.

The user can also turn it off in Outlook. Microsoft describes [each way](https://learn.microsoft.com/troubleshoot/exchange/user-and-shared-mailboxes/set-automatic-replies).

Nothing is undone automatically. The report and the log keep the words of the old messages, but not their layout, links or pictures.

## Understand the result

| Item | Meaning |
|---|---|
| Would change | The setting is different from what you typed |
| No change needed | The setting is already what you typed |
| Changed and confirmed | The module set the reply and read it again |
| Not confirmed | The change was sent, but the settings that came back are different. Check the reply in the Exchange admin center |
| Skipped | Someone changed the reply after the preview, so the module did not touch it |

| Run result | Meaning |
|---|---|
| Pass | The script finished. It does not mean that no problems were found |
| Pass with warnings | The script finished, but the change was skipped. The report says why |
| Fail | The script stopped. The run page says what happened and what to do |

## Limits

- A message is one paragraph without layout or links, because an option in Flight Deck is one line.
- An external message goes to all external senders. The module cannot limit it to the contacts of the user.
- Without a new external message, the old one stays in the mailbox, but nobody receives it.
- The module does not check mail rules or the settings for remote domains. They can also stop or send automatic replies.

## About

Script: `Set-OutOfOffice.ps1`. Category: M365. Author: D2ICT. License: MIT.
