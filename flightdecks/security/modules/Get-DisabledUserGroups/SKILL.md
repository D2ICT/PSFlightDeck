---
name: get-disabledusergroups
description: "Change the Flight Deck module Get-DisabledUserGroups. Finds groups that still contain blocked accounts"
license: MIT
---

# Change Get-DisabledUserGroups

This module is finished. Use this guide to change it. It has everything you need. If it does not answer a question, ask the user.

## What the module does

It lists each blocked account that is still in a group, or owns one.

**Mode:** Report only. It must never change anything.

**One item:** one blocked account. It is Compliant when it is in no group and owns no group.

**Read permissions:** `GroupMember.Read.All` and `User.Read.All`.

**Options:** Include guest accounts (`IncludeGuests`).

## Before you start

**You need one folder only: this module's folder.** Everything that you must know is in this file.

- Do not ask for access to any other folder, and do not change any file outside this one.
- `core/` belongs to Flight Deck. Your script uses its functions, but you never open or edit them. They are described in "Flight Deck functions".
- `outputs/` holds tenant data. Never open it.
- If the module cannot work without a change outside this folder, stop and tell the user what is missing.

**Who runs the tests?** The tests load `core/`, so they run only in the real Flight Deck folder, with PowerShell 7.6 or later. If you can run them there, run them yourself. If you cannot, ask the user to run this in the module's folder and paste the output:

```powershell
./Invoke-Tests.ps1
```

The last line must say that all tests passed. The tests need no sign-in, and never connect to a tenant. Never say that the tests passed unless you or the user saw the output.

## Files

| File | What it does |
|---|---|
| `config.psd1` | Permissions, options and version |
| `functions/Get-DisabledUser.ps1` | Reads the blocked accounts |
| `functions/Get-DisabledUserGroup.ps1` | Reads the groups of one account |
| `functions/Test-DisabledUser.ps1` | Returns `$true` (Compliant) or `$false` (Not compliant) for one account |
| `Get-DisabledUserGroups.ps1` | Runs the report and sets its columns and finding |
| `tests/Get-DisabledUserGroups.Tests.ps1` | Tests with invented data |
| `README.md` | The overview for the tech |
| `CHANGELOG.md` | What changed in each version |
| `Invoke-Tests.ps1` | Tests this module only. Do not change it |

- You can add more files to `functions/`. Load each one at the top of `Get-DisabledUserGroups.ps1`. Do not add other folders.
- Do not run `Get-DisabledUserGroups.ps1` directly. Flight Deck starts it, signs in, and gives it `$Tenant`, `$LogPath` and `$ReportPath`.

## When you change the module later

1. Tell the user what you will change, and wait for the answer.
2. Change files in this folder only. Add or change a test for each change.
3. Increase `Version` in `config.psd1`: the last number for a fix, the middle number for a new feature, the first number if an option or a result changes its meaning.
4. Add the version to the module's `CHANGELOG.md`, and update `README.md` if the tech sees a difference.
5. Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output.

**If you need new data,** find the request on https://learn.microsoft.com/graph/api/overview. Open its **Permissions** table and read the row **Delegated (work or school account)**. Use the first permission that has `.Read.` in its name and gives all the fields you need. Add it to `ReadPermissions` and to `README.md`, and give the user the link. Do not guess a permission.

**If you add an option,** add it to `Parameters` in `config.psd1` and to `param(...)` in the script, with the same name. Test it once.

**If the script cannot continue,** use `throw 'What happened. What to do.'` The tech sees both sentences in a red box. If one item fails, the `catch` block calls `Add-FlightDeckFailedItem` and the run carries on. Keep it.

## Never do this

- Never put a tenant name, ID, domain, person, customer, password, key or licence key in any file, not even in a comment. Use `contoso.com` in examples.
- Never write a fixed path. Use `$PSScriptRoot`, `$LogPath` and `$ReportPath`.
- Never sign in or out. Do not use `Connect-MgGraph`.
- Never change anything in the tenant. This module only reads. If it must change something, ask the user to create a new module with the correct prefix.
- Never use `Invoke-Expression`, download code, or call another module in `flightdecks/`.
- Never use `Out-File` or `Set-Content` for the log or the report. They write nothing under `-WhatIf`.
- Never delete or weaken a test to make it pass.

## Flight Deck functions

Flight Deck loads these before it starts your script. Do not load, copy or change them.

| Function | Parameters | What it does |
|---|---|---|
| `Get-FlightDeckGraphData` | `-Uri` | Reads from Microsoft Graph. A list comes back with every page, one item as one object. It stops with an error if Graph refuses |
| `Write-FlightDeckLog` | `-LogPath`, `-Message`, `-Level` | Adds a line to the log. Level is `Info` (the default), `Warning` or `Error` |
| `Add-FlightDeckFailedItem` | `-LogPath`, `-Item`, `-Reason` | Records one item that failed, and logs it. The report lists it, and the run shows Pass with warnings |
| `Format-Percentage` | `-Part`, `-Whole` | Gives a text such as `90.5%`, or `Not available` when Whole is 0 |
| `New-FlightDeckReport` | See below | Writes the report. It encodes every value, so tenant data is safe in it |

`New-FlightDeckReport` takes these. The script already passes them through `$report`:

| Name | Type | What it shows |
|---|---|---|
| `ReportPath`, `ModulePath`, `Tenant` | Text | Leave as they are |
| `Finding` | Text | The heading: the main result in one sentence |
| `Total` | `[ordered]@{ 'Label' = value }` | Key figures below the heading. Use up to four |
| `Summary` | List of sentences | "What the report found" |
| `Action` | List of sentences | "What to do" |
| `Section` | List of `@{ Title; Column; Row }` | Smaller tables before the main table |
| `TableTitle` | Text | Title of the main table |
| `Column` | List of names | Columns of the main table, in order |
| `Row` | List of objects | One property for each column |
| `Note` | List of sentences | "Limits of this data" |
| `Source` | Text | Where the data comes from |

An empty list hides its heading. The values `Compliant` and `Not compliant` get their colours automatically.

**Fields in `config.psd1`**

| Field | Rule |
|---|---|
| `Title` | Up to 50 characters |
| `Description` | Up to 200 characters |
| `Details` | What the module does. Shown on its page |
| `Category`, `Author`, `License`, `Script`, `Mode` | Do not change |
| `Version` | Three numbers, such as `1.0.0` |
| `ReadPermissions` | Only permissions with `Read` or `ReadBasic` as a part of the name |
| `UpdatePermissions` | Empty for a report-only module |
| `RequiredModules` | Name and version of each PowerShell module |
| `Parameters` | The options, with `Name`, `Label`, `Type` and `Default` |

## Logs and reports

- Each run has its own folder: `outputs/<module>/<tenant>/<yyyyMMddHHmm>/`. It holds `log.txt`, `report.html` and `run.json`. The time is local time. Flight Deck creates it.
- Write to the log with `Write-FlightDeckLog -LogPath $LogPath -Message 'Reading users'`. It adds the time and the level.
- `Checked 25 of 200 items` in the log moves the progress bar. Keep that wording.
- `New-FlightDeckReport` sets the layout, the standard colours and the tenant's logo. Do not add your own HTML or colours.

## How to write the report

- Use ASD-STE100 Simplified Technical English: short sentences, active voice, one instruction in each sentence, and one word for one meaning.
- Start with the finding. Then give what was not checked, the totals and the tables.
- Check the data first: missing fields, dates that conflict and units that do not match. Show each gap, such as `None` or `Not available`. Do not guess.
- Calculate every figure in the script, from the rows in the report. Keep figures exact: `4.6%`, not "about 5%".
- Name the source of the data in `Source`.
- If the data does not give a cause, write "The data does not say why".
- Match the length to the evidence. Do not pad a short finding.

## Done when

Check each line. Do not say that the change is finished until all are true.

- [ ] `Invoke-Tests.ps1` passes, and you or the user saw the output.
- [ ] There is a test for each change.
- [ ] `Version` is increased, and `CHANGELOG.md` has an entry for it.
- [ ] `README.md` matches what the script does.
- [ ] No file outside this module's folder changed.
- [ ] If the permissions changed, the user knows that they must close all tenant sessions and sign in again.
