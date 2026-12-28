---
name: get-licensereport
description: "Build or change the Flight Deck module Get-LicenseReport. Display all our licenses and display in user free license count"
license: MIT
---

# Build Get-LicenseReport

Follow steps 1 to 10 in order. Do not skip a step. The user asked for this module, so you have permission to build it.
This file has everything you need. If it does not answer a question, ask the user.

## The job

**What the module must do**

Grab a list of all our licenses, and sort by license type and number of users Give a report of which users have which license assigned If a user is disabled and has a license, show warning

**Short description:** Display all our licenses and display in user free license count

**Mode:** Report only. It must never change anything.

**Options the tech can set**

None.

**What Flight Deck cannot do yet for this module**

None.

**Still open:** the `ToDo` list in `config.psd1`.

## Before you start

**You need one folder only: this module's folder.** Everything that you must know is in this file.

- Do not ask for access to any other folder. You do not need `core/`, `agents/`, `outputs/`, other modules or the Flight Deck folder itself.
- Do not change any file outside this folder.
- `core/` belongs to Flight Deck. Your script uses its functions, but you never open or edit them. They are described in "Flight Deck functions".
- `outputs/` holds tenant data. Never open it.
- If the module cannot work without a change outside this folder, stop and tell the user what is missing.

**Who runs the tests?** The tests load `core/`, so they run only in the real Flight Deck folder, with PowerShell 7.6 or later. If you cannot run them there, do not stop, and do not ask for more access. The user runs them for you:

| Step | What you do |
|---|---|
| 1 | Ask the user to run the tests and paste the output. If the user already said that all tests passed, use that. Do steps 2 and 3 while you wait |
| 7 | When the code and the tests are written, ask the user to run the tests again. Fix what fails, and ask again |
| 9 | Ask the user to run the tests one last time, after you set `Draft = $false` |

Give the user this command, to run in the module's folder:

```
./Invoke-Tests.ps1
```

Never say that the tests passed unless you or the user saw the output.

## Where you work

Module folder: `flightdecks/reports/modules/Get-LicenseReport/`. Every path below starts there.

| File | What you do |
|---|---|
| `config.psd1` | Set permissions, options, `ToDo`, `Version` and `Draft` |
| `functions/Get-ModuleItem.ps1` | Read the real data |
| `functions/Test-ModuleItem.ps1` | Check one item |
| `Get-LicenseReport.ps1` | Set the columns and the report text |
| `tests/Get-LicenseReport.Tests.ps1` | Add invented data and tests |
| `README.md` | Explain the module to the tech |
| `CHANGELOG.md` | Write what changed in each version |

- You can add more files to `functions/`. Do not add other folders.
- Do not change `Invoke-Tests.ps1`.
- Do not run `Get-LicenseReport.ps1` directly. Flight Deck starts it, signs in, and gives it `$Tenant`, `$LogPath` and `$ReportPath`.
- Each comment that starts with `# EDIT` marks a place to change. Remove the comment when that place is done.

The module already runs, with invented sample data. You replace the sample one part at a time. Some tests can fail between steps 4 and 7, because the test data still belongs to the sample. All must pass at the end of step 7.

The examples below build a different module: it finds users without a usage location. Copy the pattern, not the subject.

## Step 1: Run the tests

In PowerShell 7.6 or later, in the module's folder. If you cannot run it, see "Before you start".

```powershell
./Invoke-Tests.ps1
```

The last line must say that all tests passed. If a test fails, stop and tell the user what failed.
You need no sign-in for the tests. They never connect to a tenant.

## Step 2: Write down what you will build

Answer these questions for the user, in a few lines:

1. What is one item? Example: one user.
2. When is an item Compliant? Example: when it has a usage location.
3. Which columns does the report need? Example: User, Usage location, Result.
4. Which second table does it need, if any? Example: users for each country.

Use only the text in "The job". If it does not answer a question, ask the user. Do not guess what counts as Compliant.

## Step 3: Find the permissions

The user may not know which permissions the module needs. This is your task.

1. Find the request that reads your data. This table has common ones. For others, search https://learn.microsoft.com/graph/api/overview for "list" and the item.

   | Data | Request | Read permission |
   |---|---|---|
   | Users and their assigned licences | `v1.0/users` | `User.Read.All` |
   | Last sign-in of users (`signInActivity`, needs Entra ID P1) | `v1.0/users` | `User.Read.All` and `AuditLog.Read.All` |
   | Groups and their members | `v1.0/groups`, `v1.0/groups/{id}/members` | `GroupMember.Read.All` |
   | Licences the tenant owns, and how many are used | `v1.0/subscribedSkus` | `LicenseAssignment.Read.All` |
   | Sign-in methods registered by users | `v1.0/reports/authenticationMethods/userRegistrationDetails` | `AuditLog.Read.All` |
   | Entra devices | `v1.0/devices` | `Device.Read.All` |
   | Intune devices | `v1.0/deviceManagement/managedDevices` | `DeviceManagementManagedDevices.Read.All` |
   | Conditional Access policies | `v1.0/identity/conditionalAccess/policies` | `Policy.Read.All` |

2. Open the Microsoft page of each request. Find the **Permissions** table and read the row **Delegated (work or school account)**. Do not use the row Application.
3. For `ReadPermissions`, use the first permission in that row that has `.Read.` in its name and gives all the fields you need. Never put a `ReadWrite` permission there, even if the table lists it first.
5. Write the result in `config.psd1`. Remove the starter permissions that you do not use:

   ```powershell
   ReadPermissions   = @('User.Read.All')
   ```

6. `RequiredModules` needs `Microsoft.Graph.Authentication` for every request to Graph:

   ```powershell
   RequiredModules   = @(
       @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
   )
   ```

7. Remove each line of `ToDo` that is done. When all are done, write `ToDo = @()`.
8. Tell the user which permissions you chose, and link the Microsoft page for each one.

If you cannot open the Microsoft pages, leave the line in `ToDo` and tell the user. Do not guess a permission.

## Step 4: Read the real data

Replace everything in `functions/Get-ModuleItem.ps1`. Keep the function name.

```powershell
function Get-ModuleItem {
    # Every user, with only the fields that the report uses.
    Get-FlightDeckGraphData -Uri 'v1.0/users?$select=id,displayName,usageLocation&$top=999'
}
```

- `Get-FlightDeckGraphData` reads every page of a list. Do not write your own loop.
- List each field you need in `$select`. Graph leaves out many fields if you do not ask for them, such as `accountEnabled` and `assignedLicenses`.
- Keep `id` and `displayName`. The script uses them.
- Not every request accepts `$top` or `$filter`. Read the page of the request.
- Put text that contains `$select` in single quotes. In double quotes, write a backtick first.
- Do not sign in or out, and do not use `Connect-MgGraph`.

**If you need a second list,** add one file for it, such as `functions/Get-License.ps1`, and load it at the top of `Get-LicenseReport.ps1` next to the others:

```powershell
. (Join-Path $PSScriptRoot 'functions/Get-License.ps1')
```

Read a second list once, before the loop. Do not read it again for every item.

## Step 5: Check one item

Replace the last line of the function in `functions/Test-ModuleItem.ps1`. It must return `$true` for Compliant and `$false` for Not compliant.

```powershell
function Test-ModuleItem {
    # Compliance test for one user: $true when the user has a usage location.
    param([Parameter(Mandatory)]$Item)
    [bool]$Item.usageLocation
}
```

## Step 6: Edit the module script

Open `Get-LicenseReport.ps1` and change only the places marked `# EDIT`. Keep the lines around them: they write the log, count the items and handle failures.

**EDIT 1.** Set `$usesSampleData = $false`.

**EDIT 2.** Change the columns. Keep `Result`:

```powershell
            [pscustomobject]@{
                'User'           = $item.displayName
                'Usage location' = $item.usageLocation ?? 'None'
                'Result'         = (Test-ModuleItem -Item $item) ? 'Compliant' : 'Not compliant'
            }
```

**EDIT 3.** Write the report. `Column` must have the same names as the rows:

```powershell
    Finding    = "$notCompliant of $($rows.Count) users have no usage location"
    Total      = [ordered]@{
        'Users found'   = $items.Count
        'Users checked' = $rows.Count
        'With location' = $rows.Count ? "$compliant ($(Format-Percentage -Part $compliant -Whole $rows.Count))" : 0
        'No location'   = $notCompliant
    }
    Summary    = @(if ($notCompliant) { 'The data does not say why these users have no usage location.' })
    Action     = @(if ($notCompliant) { 'Set a usage location for each user before you assign a licence.' })
    TableTitle = 'All users'
    Column     = 'User', 'Usage location', 'Result'
    Row        = $rows
    Note       = @('Guest accounts are included.')
    Source     = 'Microsoft Graph: users'
    SampleData = $usesSampleData
```

**For a second table,** calculate it above `$report` and add a `Section`. It appears before the main table:

```powershell
$countries = @($rows | Group-Object 'Usage location' | Sort-Object Count -Descending | ForEach-Object { [pscustomobject]@{ 'Usage location' = $_.Name; 'Users' = $_.Count } })
```

```powershell
    Section    = @(@{ Title = 'Users for each location'; Column = 'Usage location', 'Users'; Row = $countries })
```

**To add an option,** add it in two places with the same name. In `config.psd1`, use the type `Switch` for a tick box or `Text` for text:

```powershell
    Parameters        = @(
        @{ Name = 'IncludeGuests'; Label = 'Include guest accounts'; Type = 'Switch'; Default = $false }
    )
```

In `param(...)` in `Get-LicenseReport.ps1`, add `[switch]$IncludeGuests` or `[string]$Location`. Put a comma after the line before it. Every option in the config must be used in the script.

**Errors**

- If the script cannot continue: `throw 'What happened. What to do.'` The tech sees both sentences in a red box. Example: `throw 'No users were found. Check that the account can read users, then run the report again.'`
- If one item fails, the `catch` block already calls `Add-FlightDeckFailedItem` and the run carries on. Keep it.

## Step 7: Write the tests

In `tests/Get-LicenseReport.Tests.ps1`, replace the `Mock Get-FlightDeckGraphData` line with invented data. Use the same fields as your `$select`. Include one compliant and one not compliant item:

```powershell
    Mock Get-FlightDeckGraphData {
        [pscustomobject]@{ id = '1'; displayName = 'Alex'; usageLocation = 'NZ' }
        [pscustomobject]@{ id = '2'; displayName = 'Sam'; usageLocation = $null }
    }
```

If you read more than one list, give each its own data:

```powershell
    Mock Get-FlightDeckGraphData {
        switch -Wildcard ($Uri) {
            '*users*' { [pscustomobject]@{ id = '1'; displayName = 'Alex'; usageLocation = 'NZ' } }
            '*subscribedSkus*' { [pscustomobject]@{ skuId = 's1'; skuPartNumber = 'EXAMPLE'; consumedUnits = 1; prepaidUnits = [pscustomobject]@{ enabled = 5 } } }
        }
    }
```

Then add tests at the end of the last `Describe` block. Test the finding and at least one row of each table:

```powershell
    It 'reports the users without a usage location' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 2 users have no usage location'
        $html | Should -Match '<td>Sam</td><td>None</td><td><span class="tag bad">Not compliant</span></td>'
        $html | Should -Match '<td>Alex</td><td>NZ</td><td><span class="tag good">Compliant</span></td>'
    }
```

- Test each option once: `& $script -Tenant 'contoso.com' @paths -IncludeGuests -WhatIf`.
- Use invented names only. For an email address, use `contoso.com`.
- Do not delete or weaken a test to make it pass. Fix the module.

Run `Invoke-Tests.ps1` again. Fix every error before you go on.

## Step 8: Update the README

`README.md` is for the tech, not for you. Check that it says what the module does now. List every permission from `config.psd1`, each option, and what Compliant and Not compliant mean.

## Step 9: Finish the module

1. In `config.psd1`, set `ToDo = @()`, `Draft = $false` and `Version = '1.0.0'`.
2. Run `Invoke-Tests.ps1`. It now also fails if sample data, an `# EDIT` comment or an open `ToDo` is left.
3. If they are installed, run these in the module's folder. Neither must report an error:

   ```powershell
   Invoke-ScriptAnalyzer . -Recurse -Severity Error
   gitleaks dir .
   ```

4. Add the new version at the top of the module's own `CHANGELOG.md`, below the title:

   ```markdown
   ## 1.0.0

   - Reads the real data. The first finished version.
   - Needs the permission User.Read.All.
   ```

## Step 10: Hand over to the user

You cannot do this step yourself. Tell the user:

1. Close all tenant sessions and use ReadOnly Login again. Flight Deck asks for the new permissions only at sign-in. An admin may have to approve them once for each tenant.
2. Open the module in Flight Deck, click Run report, and read the report.
3. Compare a few rows with the Microsoft admin centre.

Also tell the user which permissions the module needs, what the report does not show, and anything that you did not finish.

## Done when

Check each line. Do not say that the module is finished until all are true.

- [ ] `Invoke-Tests.ps1` passes with `Draft = $false`, and you or the user saw the output.
- [ ] `ToDo` is empty, and each permission comes from a Microsoft page.
- [ ] No sample data and no `# EDIT` comment is left.
- [ ] There are tests for a compliant item, a not compliant item, no items, and each option.
- [ ] `README.md` and the module's `CHANGELOG.md` are updated.
- [ ] No file outside this module's folder changed.
- [ ] The user knows what to do in step 10.

## If something goes wrong

| What you see | What to do |
|---|---|
| `This module cannot run` or `The ToDo list ... still has` | Finish the list, or set `Draft` back to `$true` |
| `is not a read permission` | Move it out of `ReadPermissions`. Find the read permission in step 3 |
| `was not started by Flight Deck` | You ran the module script directly. Run `Invoke-Tests.ps1` |
| `Forbidden`, `403` or `Insufficient privileges` in a real run | The permission is missing. Check step 3. A draft's permissions are not requested, so `Draft` must be `$false`. Then sign in again |
| A column is empty in a real run | Add the field to `$select` |
| `$Id?` or `$select` disappears from a request | PowerShell read it as a variable. Write `$($Id)?` and `` `$select `` |
| `contains no email address or domain` fails | Use `contoso.com` or remove the address |
| `Pester 5.5 or later is not installed` | Run `Install-PSResource -Name Pester`, and answer `Y` when it asks about PSGallery |
| You cannot run PowerShell, or the tests cannot find `core/` | Ask the user to run the tests. See "Before you start" |
| The same test still fails after three tries | Stop. Tell the user what you tried and show the error |

## Never do this

- Never put a tenant name, ID, domain, person, customer, password, key or licence key in any file, not even in a comment.
- Never write a fixed path. Use `$PSScriptRoot`, `$LogPath` and `$ReportPath`.
- Never change anything in the tenant. This module only reads. If it must change something, ask the user to create a new module with the correct prefix.
- Never use `Invoke-Expression`, download code, or call another module in `flightdecks/`.
- Never use `Out-File` or `Set-Content` for the log or the report. They write nothing under `-WhatIf`.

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
| `SampleData` | `$true` or `$false` | The Sample data banner. Leave it as `$usesSampleData` |

An empty list hides its heading. The values `Compliant` and `Not compliant` get their colours automatically.

**Fields in `config.psd1`**

| Field | Rule |
|---|---|
| `Title` | Up to 50 characters |
| `Description` | Up to 200 characters |
| `Details` | What the module does. Shown on its page |
| `Category`, `Author`, `License`, `Script`, `Mode` | Do not change |
| `Draft` | `$true` until the module is finished |
| `ToDo` | What is still open. Must be empty before `Draft` is `$false` |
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

## When you change the module later

1. Change files in this folder only.
2. Run `Invoke-Tests.ps1`.
3. Increase `Version`: the last number for a fix, the middle number for a new feature, the first number if an option or a result changes its meaning.
4. Add the version to the module's `CHANGELOG.md`.
