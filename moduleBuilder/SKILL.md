---
name: {{SkillName}}
description: {{SkillDescription}}
license: MIT
---

<!-- template
This is the template for the SKILL.md in every new module. The module builder copies it, fills in the names in double braces, and keeps only the report or the update blocks.
Do not follow it here. Follow the SKILL.md in the new module's folder.
-->
# Build {{Name}}

The user asked for this module, so you have permission to build it. This file has everything you need. If it does not answer a question, ask the user.

1. Read this whole file before you change anything.
2. Follow steps 1 to 10 in order. Do not skip a step.
3. Stop and wait for the user at the three places marked **STOP**. Do not stop anywhere else, unless something is wrong.

If you continue work that someone started, look at `CHANGELOG.md`, the `ToDo` list in `config.psd1` and the `# EDIT` comments first. They show what is still open.

## The job

**What the module must do**

{{Details}}

**Short description:** {{Description}}

**Mode:** {{ModeText}}

**Options the tech can set**

{{Options}}

**What Flight Deck cannot do yet for this module**

{{Limits}}

**Still open:** the `ToDo` list in `config.psd1`.

## Before you start

**You need one folder only: this module's folder.** Everything that you must know is in this file.

- Do not ask for access to any other folder. You do not need `core/`, `agents/`, `outputs/`, other modules or the Flight Deck folder itself.
- Do not change any file outside this folder.
- `core/` belongs to Flight Deck. Your script uses its functions, but you never open or edit them. They are described in "Flight Deck functions".
- `outputs/` holds tenant data. Never open it.
- If the module cannot work without a change outside this folder, stop and tell the user what is missing.

**Who runs the tests?** The tests load `core/`, so they run only in the real Flight Deck folder, with PowerShell 7.6 or later.

- If you can run them there, run them yourself.
- If you cannot, ask the user to run them at each **STOP**. Do not ask for more access.

This is the command. Run it in the module's folder:

```powershell
./Invoke-Tests.ps1
```

The last line must say that all tests passed. The tests need no sign-in, and never connect to a tenant.
Never say that the tests passed unless you or the user saw the output.

## Where you work

Module folder: `flightdecks/{{Deck}}/modules/{{Name}}/`. Every path below starts there.

| File | What you do |
|---|---|
| `config.psd1` | Set permissions, options, `ToDo`, `Version` and `Draft` |
| `functions/Get-ModuleItem.ps1` | Read the real data |
| `functions/Test-ModuleItem.ps1` | Check one item |
<!-- update -->
| `functions/Update-ModuleItem.ps1` | Change one item |
<!-- /update -->
| `{{Name}}.ps1` | Set the columns and the report text |
| `tests/{{Name}}.Tests.ps1` | Add invented data and tests |
| `README.md` | Explain the module to the tech |
| `CHANGELOG.md` | Write what changed in each version |

- You can add more files to `functions/`. Do not add other folders.
- Do not change `Invoke-Tests.ps1`.
- Do not run `{{Name}}.ps1` directly. Flight Deck starts it, signs in, and gives it `$Tenant`, `$LogPath` and `$ReportPath`.
- Each comment that starts with `# EDIT` marks a place to change. Remove the comment when that place is done.

The module already runs, with invented sample data. You replace the sample one part at a time. Some tests can fail between steps 4 and 7, because the test data still belongs to the sample. All must pass at the end of step 7.

The examples below build a different module: it finds users without a usage location. Copy the pattern, not the subject.

## Step 1: Check that the new module works

Run `Invoke-Tests.ps1`. If a test fails, stop and tell the user what failed.
If you cannot run it, go on to step 2. You ask the user at the end of step 3.

## Step 2: Make a plan

Do not write any code yet. Answer these questions in a few lines:

1. What is one item? Example: one user.
2. When is an item Compliant? Example: when it has a usage location.
3. Which columns does the report need? Example: User, Usage location, Result.
4. Which second table does it need, if any? Example: users for each country.
<!-- update -->
5. Which one property or link does the module change, and what is the new value? Example: `usageLocation` becomes `NZ`.
<!-- /update -->

Then list your assumptions: everything that "The job" does not say, and what you will do about it. Check these:

- **Sort order:** which table, by which column, and highest or lowest first?
- **Each count:** what exactly does it count? What if a value is missing, expired or higher than the total?
- **Warnings:** what needs a warning? Show it as Not compliant in `Result`, and as a sentence in `Summary` and `Action`. If the user needs a list of only those items, add a second table.
- **Who is included:** guests, disabled accounts, shared mailboxes?

Keep the plan. You send it at the end of step 3.

## Step 3: Find the permissions

The user may not know which permissions the module needs. This is your task. In this step, change only `config.psd1`.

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
<!-- update -->
   For `UpdatePermissions`, open the page of the request that makes the change, such as "Update user". Read the notes under the table too. Some properties need their own permission, and the first permission in the table can be for one property only.
<!-- /update -->
4. Write the result in `config.psd1`. Remove the starter permissions that you do not use:

   ```powershell
   ReadPermissions   = @('User.Read.All')
   ```

5. `RequiredModules` needs `Microsoft.Graph.Authentication` for every request to Graph:

   ```powershell
   RequiredModules   = @(
       @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
   )
   ```

6. Look on the same page for the roles that the signed-in account needs. A permission is not enough on its own: the account also needs a role that can read the data. Global Reader is normal for Flight Deck. Write the role in `README.md`, and tell the user if Global Reader is not in the list.
7. Read what each field means on the Microsoft page, above all for counts and statuses. Do not guess from the name.
8. Remove each line of `ToDo` that is done. When all are done, write `ToDo = @()`.
9. Keep the link to the Microsoft page of each permission. You can also put links to learn.microsoft.com in `README.md`. The tests allow them.

If you cannot open the Microsoft pages, leave the line in `ToDo` and tell the user. Do not guess a permission.

**STOP 1.** Send the user one message with these parts, then wait:

```text
Plan for {{Name}}
One item: ...
Compliant when: ...
Not compliant when: ...
Tables and columns: ...
Sort order: ...
My assumptions: ...
Permissions, with a link for each: ...
Is this correct?
If I could not run the tests: Please run ./Invoke-Tests.ps1 in the module's folder and paste the output.
```

Go to step 4 when the user agrees with the plan and the tests passed. If the user already told you that all tests passed, do not ask for them again.

## Step 4: Read the real data

Replace everything in `functions/Get-ModuleItem.ps1`. Keep the function name.

<!-- report -->
```powershell
function Get-ModuleItem {
    # Every user, with only the fields that the report uses.
    Get-FlightDeckGraphData -Uri 'v1.0/users?$select=id,displayName,usageLocation&$top=999'
}
```
<!-- /report -->
<!-- update -->
```powershell
function Get-ModuleItem {
    # Every user, with only the fields that the module uses. With -Id, it reads one user again, to confirm a change.
    param([string]$Id)
    $fields = '$select=id,displayName,usageLocation'
    if ($Id) { return Get-FlightDeckGraphData -Uri "v1.0/users/$($Id)?$fields" }
    Get-FlightDeckGraphData -Uri "v1.0/users?$fields&`$top=999"
}
```

Keep `-Id`. The script uses it to confirm each change.
<!-- /update -->

- `Get-FlightDeckGraphData` reads every page of a list. Do not write your own loop.
- List each field you need in `$select`. Graph leaves out many fields if you do not ask for them, such as `accountEnabled` and `assignedLicenses`.
- Keep `id` and `displayName`. The script uses them.
- Not every request accepts `$top` or `$filter`. Read the page of the request.
- Put text that contains `$select` in single quotes. In double quotes, write a backtick first.
- Do not sign in or out, and do not use `Connect-MgGraph`.

**If you need a second list,** add one file for it, such as `functions/Get-License.ps1`, and load it at the top of `{{Name}}.ps1` next to the others:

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
<!-- update -->

Then replace the example change in `functions/Update-ModuleItem.ps1`. Make one change to one item, inside the `ShouldProcess` check:

```powershell
function Update-ModuleItem {
    # Sets the usage location of one user. The script calls this only after the tech approves.
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)]$Value)
    if ($PSCmdlet.ShouldProcess($Item.displayName, "Set the usage location to '$Value'")) {
        Invoke-MgGraphRequest -Method PATCH -Uri "v1.0/users/$($Item.id)" -Body @{ usageLocation = $Value } -ErrorAction Stop | Out-Null
    }
}
```

Never put a request that changes something anywhere else.
<!-- /update -->

## Step 6: Edit the module script

Open `{{Name}}.ps1` and change the places marked `# EDIT`. You can add lines for a second list, a second table or an option. Keep all other lines: they write the log, count the items and handle failures. "Flight Deck functions" below describes the functions and every part of `$report`.

<!-- report -->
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
<!-- /report -->
<!-- update -->
**EDIT 1.** Set `$usesSampleData = $false`.

**EDIT 2.** Set the new value: `$newValue = 'NZ'`. If the tech must choose it, make it an option. See below.

**EDIT 3.** In the `$plan.Add` line and the log line below it, use your own property in place of `$item.value`:

```powershell
            $plan.Add([pscustomobject]@{ 'Item' = $item.displayName; 'Old value' = $item.usageLocation ?? 'None'; 'New value' = $newValue; 'Result' = 'Would change'; Source = $item })
            Write-FlightDeckLog -LogPath $LogPath -Message "Preview: $($item.displayName). Current value: $($item.usageLocation ?? 'None'). New value: $newValue"
```

**EDIT 4.** Use the same property in the Confirmed line:

```powershell
        Write-FlightDeckLog -LogPath $LogPath -Message "Confirmed: $($row.Item). Current value: $($after.usageLocation)"
```

**EDIT 5.** Write the report. Change the text, and keep the calculations:

```powershell
    Finding    = $WhatIfPreference ? "$($plan.Count) of $($items.Count) users would get a usage location" : "$confirmed of $($plan.Count) changes are confirmed"
    Note       = @('Guest accounts are included.')
    Source     = 'Microsoft Graph: users'
```

**Every change has three steps. Do not remove one or change their order:**

1. **Preview:** find what must change, and log the current value of each item. Nothing is touched.
2. **Change:** only after the tech approves, one item at a time, inside `ShouldProcess`. Pass `-WhatIf` on to the function.
3. **Confirm:** read the item again, run the same test, and log the result.

Flight Deck cannot apply changes yet. Every run uses `-WhatIf` and stops after the preview. Build all three steps anyway, and test them in step 7.
<!-- /update -->

**To add an option,** add it in two places with the same name. In `config.psd1`, use the type `Switch` for a tick box or `Text` for text:

```powershell
    Parameters        = @(
        @{ Name = 'IncludeGuests'; Label = 'Include guest accounts'; Type = 'Switch'; Default = $false }
    )
```

In `param(...)` in `{{Name}}.ps1`, add `[switch]$IncludeGuests` or `[string]$Location`. Put a comma after the line before it. Every option in the config must be used in the script.

**Errors**

- If the script cannot continue: `throw 'What happened. What to do.'` The tech sees both sentences in a red box. Example: `throw 'No users were found. Check that the account can read users, then run the report again.'`
- If one item fails, the `catch` block already calls `Add-FlightDeckFailedItem` and the run carries on. Keep it.

## Step 7: Write the tests

In `tests/{{Name}}.Tests.ps1`, replace the `Mock Get-FlightDeckGraphData` line with invented data. Use the same fields as your `$select`. Include one compliant and one not compliant item:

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

Then add tests at the end of the last `Describe` block. Test the finding and at least one row of each table.

Write each cell as `<td[^>]*>` in a test. A column with only numbers gets `<td class="number">`, so a plain `<td>` does not match it.

<!-- report -->
```powershell
    It 'reports the users without a usage location' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 2 users have no usage location'
        $html | Should -Match '<td[^>]*>Sam</td><td[^>]*>None</td><td[^>]*><span class="tag bad">Not compliant</span></td>'
        $html | Should -Match '<td[^>]*>Alex</td><td[^>]*>NZ</td><td[^>]*><span class="tag good">Compliant</span></td>'
    }
```
<!-- /report -->
<!-- update -->
```powershell
    It 'lists the users that would change' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 2 users would get a usage location'
        $html | Should -Match '<td[^>]*>Sam</td><td[^>]*>None</td><td[^>]*>NZ</td><td[^>]*>Would change</td>'
    }
```

Replace the test `previews, changes, then confirms each item`. The invented user changes in memory only, because both commands are mocked:

```powershell
    It 'previews, changes, then confirms each item' {
        $fake = @{ Location = $null }
        Mock Get-FlightDeckGraphData { [pscustomobject]@{ id = '2'; displayName = 'Sam'; usageLocation = $fake.Location } }
        Mock Invoke-MgGraphRequest { $fake.Location = $Body.usageLocation }
        Remove-Item $paths.LogPath -ErrorAction Ignore
        & $script -Tenant 'contoso.com' @paths -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'PATCH' }
        Get-Content $paths.LogPath -Raw | Should -Match '(?s)Preview: Sam\. Current value: None.*Changed: Sam.*Confirmed: Sam\. Current value: NZ'
        Get-Content $paths.ReportPath -Raw | Should -Match '1 of 1 changes are confirmed'
    }
    It 'reports a change that did not work' {
        Mock Get-FlightDeckGraphData { [pscustomobject]@{ id = '2'; displayName = 'Sam'; usageLocation = $null } }
        try { & $script -Tenant 'contoso.com' @paths -Confirm:$false } catch { $_.Exception.Message | Should -Match 'Every item failed' }
        @(Get-FlightDeckFailedItem).Name | Should -Be 'Sam'
    }
```

Mock every command that changes something. A test must never reach a real tenant.
<!-- /update -->

- Test each option once: `& $script -Tenant 'contoso.com' @paths -IncludeGuests -WhatIf`.
- Use invented names only. For an email address, use `contoso.com`.
- Do not delete or weaken a test to make it pass. Fix the module.

**STOP 2.** Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output, and wait. Fix every error and run it again until all tests pass. Then go to step 8.

## Step 8: Update the README

`README.md` is for the tech, not for you. Make sure that it has:

- What the module reports now, in a few short sentences.
- Every permission from `config.psd1`. Remove the ones that are not used.
- The role that the account needs, such as Global Reader.
- Each option, and what it does.
- What Compliant and Not compliant mean in this module.

## Step 9: Finish the module

1. In `config.psd1`, set `ToDo = @()`, `Draft = $false` and `Version = '1.0.0'`.
2. Add the new version at the top of the module's own `CHANGELOG.md`, below the title:

   ```markdown
   ## 1.0.0

   - Reads the real data. The first finished version.
   - Needs the permission User.Read.All.
   ```

3. Go through "Done when" below and fix what is missing.
4. If you can run PowerShell, run these too, in the module's folder. Neither must report an error. If one is not installed, skip it and say so in step 10:

   ```powershell
   Invoke-ScriptAnalyzer . -Recurse -Severity Error
   gitleaks dir .
   ```

**STOP 3.** Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output, and wait. It now also fails if sample data, an `# EDIT` comment or an open `ToDo` is left, or if `README.md` or `CHANGELOG.md` is not complete. Fix every error and run it again.

## Step 10: Hand over to the user

You cannot do this step yourself. Tell the user:

1. Close all tenant sessions and use ReadOnly Login again. Flight Deck asks for the new permissions only at sign-in. An admin may have to approve them once for each tenant.
2. Open the module in Flight Deck, click Run report, and read the report.
3. Compare a few rows with the Microsoft admin centre.

Also tell the user which permissions the module needs, what the report does not show, and anything that you did not finish.

## Done when

Check each line. Do not say that the module is finished until all are true.

- [ ] `Invoke-Tests.ps1` passes with `Draft = $false`, and you or the user saw the output.
- [ ] The user agreed with the plan at STOP 1.
- [ ] `ToDo` is empty, and each permission comes from a Microsoft page.
- [ ] No sample data and no `# EDIT` comment is left.
- [ ] There are tests for a compliant item, a not compliant item, no items, and each option.
<!-- update -->
- [ ] A test covers preview, change and confirm, and nothing changes under `-WhatIf`.
<!-- /update -->
- [ ] `README.md` and the module's `CHANGELOG.md` are updated.
- [ ] No file outside this module's folder changed.
- [ ] The user knows what to do in step 10.

## If something goes wrong

| What you see | What to do |
|---|---|
| `This module cannot run` or `The ToDo list ... still has` | Finish the list, or set `Draft` back to `$true` |
| `is not a read permission` | Move it out of `ReadPermissions`. Find the read permission in step 3 |
| `was not started by Flight Deck` | You ran the module script directly. Run `Invoke-Tests.ps1` |
| `Forbidden`, `403` or `Insufficient privileges` in a real run | The permission or the role is missing. Check step 3, and check that the account has a role such as Global Reader. A draft's permissions are not requested, so `Draft` must be `$false`. Then sign in again |
| A column is empty in a real run | Add the field to `$select` |
| `$Id?` or `$select` disappears from a request | PowerShell read it as a variable. Write `$($Id)?` and `` `$select `` |
| `contains no email address or domain` fails | Use `contoso.com` or remove the address. Links to Microsoft are allowed |
| `Checked files: Not checked` in the log, or `hashVerified` is `false` in `run.json` | This is normal for a new module. Flight Deck compares files with a published list, and the module is not in it yet. Do not try to fix it |
| `Checked files: Changed, risk accepted` in the log | The published module differs from this folder. This is normal while you work on a new version. If you changed nothing, tell the user |
| `This account can make changes` in the log | The user signed in with an admin account. Recommend a Global Reader account. The module is not the cause |
| `Pester 5.5 or later is not installed` | Run `Install-PSResource -Name Pester`, and answer `Y` when it asks about PSGallery |
| You cannot run PowerShell, or the tests cannot find `core/` | Ask the user to run the tests at each STOP. Do not ask for `core/` |
| The same test still fails after three tries | Stop. Tell the user what you tried and show the error |

## Never do this

- Never put a tenant name, ID, domain, person, customer, password, key or licence key in any file, not even in a comment.
- Never write a fixed path. Use `$PSScriptRoot`, `$LogPath` and `$ReportPath`.
<!-- report -->
- Never change anything in the tenant. This module only reads. If it must change something, ask the user to create a new module with the correct prefix.
<!-- /report -->
<!-- update -->
- Never change anything outside `ShouldProcess`, and never undo a change automatically.
<!-- /update -->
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
<!-- update -->
| `Applied` | `$true` or `$false` | Says that changes were made. Leave it as it is |
<!-- /update -->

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
| `MinimumCoreVersion` | Optional. The lowest core version that the module works with, such as `0.2.0`. Add it only if the user tells you that the module needs a newer core |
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

1. Tell the user what you will change, and wait for the answer.
2. Change files in this folder only. Add or change a test for each change.
3. Increase `Version` in `config.psd1`: the last number for a fix, the middle number for a new feature, the first number if an option or a result changes its meaning.
4. Add the version to the module's `CHANGELOG.md`, and update `README.md` if the tech sees a difference.
5. Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output.
