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

If this says None but **What the module must do** describes options, the module comes from a CSV file. Put each option in your plan, with a rule for each text. After the user agrees, add them with "To add an option" in step 6.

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
| `config.psd1` | Set permissions, options, `ToDo`, `Version` and `Draft`. Change it only after the user agrees with the plan |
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
- Save every file with LF line endings, not CRLF. A test checks this. If it fails, run this in the module's folder:

  ```powershell
  Get-ChildItem . -File -Recurse | ForEach-Object { [IO.File]::WriteAllText($_.FullName, [IO.File]::ReadAllText($_.FullName).Replace("`r`n", "`n")) }
  ```

- Each comment that starts with `# EDIT` marks a place to change. Remove the comment when that place is done.

The module already runs, with invented sample data. You replace the sample one part at a time. Some tests can fail between steps 4 and 7, because the test data still belongs to the sample. All must pass at the end of step 7.

The examples below build a different module: it finds users without a usage location. Copy the pattern, not the subject.

## Step 1: Check that the new module works

Run `Invoke-Tests.ps1`. If a test fails, stop and tell the user what failed.
If you cannot run it, go on to step 2. You ask the user at the end of step 3.

## Step 2: Make a plan

Do not change any file in steps 2 and 3, not even `config.psd1`. Answer these questions in a few lines:

1. What is one item? Example: one user.
2. When is an item Compliant, and when can it not be checked? Example: Compliant when it has a usage location.
3. Which columns does the report need? Example: User, Usage location, Result.
4. Which second table does it need, if any? Example: users for each country.
<!-- update -->
5. Which one property or link does the module change, and what is the new value? Example: `usageLocation` becomes `NZ`.
<!-- /update -->

Then list your assumptions: everything that "The job" does not say, and what you will do about it. Check these:

- **Sort order:** which table, by which column, and highest or lowest first?
- **Each count:** it must count everything that its name says, so that it matches the Microsoft admin center. Does it include new, disabled or expired items? What if a value is missing or higher than the total? A count of warnings is a different number. Give it its own name.
- **Each time limit:** from which date does it count? Example: "after 30 days" can mean 30 days after the account was added.
- **Missing data:** which fields can be empty, and what does an empty field prove? Show an item as `Not checked` when the data cannot answer the question. Never show it as Compliant.
- **Warnings:** what needs a warning? Show it as Not compliant in `Result`, and as a sentence in `Summary` and `Action`. If the user needs a list of only those items, add a second table.
- **Who is included:** guests, disabled accounts, shared mailboxes?
- **Each text option:** what can the tech type? Suggest a list of texts, or a pattern with a message in plain words. See "To add an option" in step 6. Allow only what the job needs. Say if the tech can leave it empty.

Keep the plan. You send it at the end of step 3.

## Step 3: Find the permissions

The user may not know which permissions the module needs. This is your task. In this step, only make a list for the plan. You save it in step 4, after the user agrees.

1. Find the request that reads your data. This table has common ones. For others, search https://learn.microsoft.com/graph/api/overview for "list" and the item.

   | Data | Request | Read permission |
   |---|---|---|
   | Users and their assigned licences | `v1.0/users` | `User.Read.All` |
   | Last sign-in of users (`signInActivity`, needs Entra ID P1 or P2) | `v1.0/users` | `User.Read.All` and `AuditLog.Read.All` |
   | Groups and their members | `v1.0/groups`, `v1.0/groups/{id}/members` | `GroupMember.Read.All` |
   | Licences the tenant owns, and how many are used | `v1.0/subscribedSkus` | `LicenseAssignment.Read.All` |
   | Sign-in methods registered by users | `v1.0/reports/authenticationMethods/userRegistrationDetails` | `AuditLog.Read.All` |
   | Entra devices | `v1.0/devices` | `Device.Read.All` |
   | Intune devices | `v1.0/deviceManagement/managedDevices` | `DeviceManagementManagedDevices.Read.All` |
   | Conditional Access policies | `v1.0/identity/conditionalAccess/policies` | `Policy.Read.All` |

2. Open the Microsoft page of each request. Find the **Permissions** table and read the row **Delegated (work or school account)**. Do not use the row Application.
3. Search the rest of the page for each field you need, also in the notes and examples. A field can need one more permission or a license that the table does not name. Example: `signInActivity` needs `AuditLog.Read.All`, and only a note under an example says so.
4. For `ReadPermissions`, use the first permission in that row that has `.Read.` in its name and gives all the fields you need. Never put a `ReadWrite` permission there, even if the table lists it first.
   Some pages also name a broad permission, such as `Directory.Read.All`, to prevent a problem. Do not add it yourself. Tell the user in the plan what the page says and that the permission can read almost the whole directory. The user decides.
<!-- update -->
   For `UpdatePermissions`, open the page of the request that makes the change, such as "Update user". Read the notes under the table too. Some properties need their own permission, and the first permission in the table can be for one property only.
<!-- /update -->
5. Look on the same page for the roles that the signed-in account needs. A permission is not enough on its own: the account also needs a role that can read the data. Global Reader is normal for Flight Deck. Tell the user if Global Reader is not in the list.
6. Read what each field means on the Microsoft page, above all for counts, dates and statuses, and when it can be empty. Do not guess from the name.
   For the last sign-in, use `lastSuccessfulSignInDateTime`. `lastSignInDateTime` also counts failed attempts. Microsoft records successful sign-ins only since December 2023, so an empty date does not prove that a user never signed in. Write `None recorded`, and explain it in `Note`.
7. Keep the link to the Microsoft page of each permission. You can also put links to learn.microsoft.com in `README.md`. The tests allow them.

If you cannot open the Microsoft pages, tell the user, and leave the line in `ToDo` in step 4. Do not guess a permission.

**STOP 1.** Send the user one message with these parts, then wait:

```text
Plan for {{Name}}
One item: ...
Compliant when: ...
Not compliant when: ...
Not checked when: ...
Tables and columns: ...
Sort order: ...
My assumptions: ...
Permissions, with a link for each: ...
License and role needed: ...
Is this correct?
If I could not run the tests: Please run ./Invoke-Tests.ps1 in the module's folder and paste the output.
```

Go to step 4 when the user agrees with the plan and the tests passed. If the user already told you that all tests passed, do not ask for them again.

## Step 4: Read the real data

First save what the user agreed to in `config.psd1`:

- Write the permissions, and remove the starter permissions that you do not use:

  ```powershell
  ReadPermissions   = @('User.Read.All')
  ```

- Every request to Graph needs this PowerShell module:

  ```powershell
  RequiredModules   = @(
      @{ Name = 'Microsoft.Graph.Authentication'; Version = '2.41.1' }
  )
  ```

- Remove each line of `ToDo` that is done. When all are done, write `ToDo = @()`.

Then replace everything in `functions/Get-ModuleItem.ps1`. Keep the function name.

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
- Not every request accepts `$top` or `$filter`. Read the page of the request for the highest `$top`. For users it is 999, but only 500 when you select `signInActivity`.
- Put text that contains `$select` in single quotes. In double quotes, write a backtick first.
- Do not sign in or out, and do not use `Connect-MgGraph`.

**If a field needs a license,** some tenants do not have it. Graph then refuses the whole request, and the module must still work:

- `$_.Exception.Message` has only the status, such as `Forbidden`. The reason and Microsoft's error code are in `$_.ErrorDetails.Message`.
- Find the error code on a Microsoft page. Catch only that code, and read the data again without the field. Every other error, such as a missing permission, must stop the run.
- Mark the items, so that step 5 can return `$null` for them. A missing field is not enough to tell, because it can also be empty in a tenant with the license.
- Say at the top of the report what was not checked. Do not say that the tenant has no license. Say that Graph refused the data, and which license it usually needs. The same error can appear in a tenant with the license.
<!-- report -->

```powershell
# Every user with the last sign-in, or without it when Graph refuses that field.
function Get-ModuleItem {
    $uri = 'v1.0/users?$select=id,displayName'
    try { return @(Get-FlightDeckGraphData -Uri "$uri,signInActivity&`$top=500") }
    catch {
        # Only the license error. Every other error must stop the run.
        if ("$($_.ErrorDetails.Message)" -notmatch 'RequestFromNonPremiumTenantOrB2CTenant') { throw }
        Get-FlightDeckGraphData -Uri "$uri&`$top=999" | Add-Member -NotePropertyName signInRefused -NotePropertyValue $true -PassThru
    }
}
```
<!-- /report -->

**If you need a second list,** add one file for it, such as `functions/Get-License.ps1`, and load it at the top of `{{Name}}.ps1` next to the others:

```powershell
. (Join-Path $PSScriptRoot 'functions/Get-License.ps1')
```

Read a second list once, before the loop. Do not read it again for every item.

## Step 5: Check one item

Replace the last line of the function in `functions/Test-ModuleItem.ps1`. It must return `$true` for Compliant, `$false` for Not compliant, and `$null` when the data cannot answer the question.

```powershell
function Test-ModuleItem {
    # Compliance test for one user: $true when the user has a usage location.
    param([Parameter(Mandatory)]$Item)
    [bool]$Item.usageLocation
}
```

Here an empty field is the answer. In other checks it is not: without a date, you cannot say how old an item is. Before the check, return `$null` if a missing field could change the answer. Two examples in one line:

```powershell
    if ($Item.signInRefused -or !$Item.createdDateTime) { return $null }
```

<!-- report -->
The script shows `$null` as `Not checked`, and counts it apart from Compliant and Not compliant.
<!-- /report -->
<!-- update -->
The script records an item with `$null` as a failed item, and never changes it.
<!-- /update -->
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

**EDIT 2.** Change the columns. Keep the `Result` line as it is:

```powershell
            [pscustomobject]@{
                'User'           = $item.displayName
                'Usage location' = $item.usageLocation ?? 'None'
                'Result'         = $null -eq $isCompliant ? 'Not checked' : ($isCompliant ? 'Compliant' : 'Not compliant')
            }
```

**EDIT 3.** Write the report. `$items` is everything that was read. `$tested` is Compliant and Not compliant together. `$notChecked` is all the rest, with the failed items. `Column` must have the same names as the rows:

```powershell
    Finding    = "$notCompliant of $tested checked users have no usage location"
    Total      = [ordered]@{
        'Users found'   = $items.Count
        'With location' = $tested ? "$compliant ($(Format-Percentage -Part $compliant -Whole $tested))" : 0
        'No location'   = $notCompliant
        'Not checked'   = $notChecked
    }
    Summary    = @(
        if ($notChecked) { "$notChecked of $($items.Count) users could not be checked. They are not counted as Compliant." }
        if ($notCompliant) { 'The data does not say why these users have no usage location.' }
    )
    Action     = @(if ($notCompliant) { 'Set a usage location for each user before you assign a licence.' })
    TableTitle = 'All users'
    Column     = 'User', 'Usage location', 'Result'
    Row        = $rows
    Note       = @('Guest accounts are included.')
    Source     = 'Microsoft Graph: users'
    SampleData = $usesSampleData
```

If a whole check was not possible, such as every sign-in date, start `Finding` with that.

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

**EDIT 3.** In the `$change` line, use your own property in place of `$item.value`:

```powershell
            $change = @{ Id = $item.id; Item = $item.displayName; OldValue = $item.usageLocation ?? 'None'; NewValue = $newValue }
```

`Id` must be different for each change. If one item can have two changes, such as one user in two groups, use both IDs: `"$($user.id)/$($group.id)"`. `Item` must then name both. The tech approves the change from `Item`, `OldValue` and `NewValue` only, so they must say exactly what happens.

**EDIT 4.** Use the same property in the Confirmed line:

```powershell
        Write-FlightDeckLog -LogPath $LogPath -Message "Confirmed: $($row.Item). Current value: $($after.usageLocation)"
```

**EDIT 5.** Write the report. Change the text, and keep the calculations:

```powershell
    Finding    = $WhatIfPreference ? "$($plan.Count) of $($items.Count) users would get a usage location" : "$confirmed of $approved approved changes are confirmed"
    Note       = @('Guest accounts are included.')
    Source     = 'Microsoft Graph: users'
```

**Every change has three steps. Do not remove one or change their order:**

1. **Preview:** find what must change, and log the current value of each item with `Add-FlightDeckChange`. Nothing is touched.
2. **Change:** only a row with the result `Approved`, one item at a time, inside `ShouldProcess`. Pass `-WhatIf` on to the function.
3. **Confirm:** read the item again with `Wait-FlightDeckChange`, run the same test, and log the result.

**Flight Deck runs the same script three times:**

| Run | Account | What your script does |
|---|---|---|
| Report | Read-only | `-WhatIf`. Lists what would change |
| Preview | Admin | `-WhatIf`. Reads everything again and lists what would change. The tech approves this list |
| Apply changes | Admin | No `-WhatIf`. Reads everything again and changes only what is on the approved list |

If an item changed after the preview, or was not in it, `Add-FlightDeckChange` returns `Skipped: ...` in place of `Approved`. The report shows it, and the script must not change it. Do not write your own check for this.
<!-- /update -->

**To add an option,** add it in two places with the same name. In `config.psd1`, use the type `Switch` for a tick box or `Text` for text:

```powershell
    Parameters        = @(
        @{ Name = 'IncludeGuests'; Label = 'Include guest accounts'; Type = 'Switch'; Default = $false }
    )
```

In `param(...)` in `{{Name}}.ps1`, add `[switch]$IncludeGuests` or `[string]$Location`. Put a comma after the line before it. Every option in the config must be used in the script.

**Every text option needs a rule for what the tech can type.** Flight Deck checks it before your script starts. If the text is not allowed, the tech sees the message and nothing runs. Use one of these:

```powershell
        @{ Name = 'State'; Label = 'State of the account'; Type = 'Text'; Default = 'All'; Choices = @('All', 'Enabled', 'Disabled') }
        @{ Name = 'Location'; Label = 'Country code'; Type = 'Text'; Default = ''; Pattern = '[A-Z]{2}'; Hint = 'Type a country code of two capital letters, such as NZ.' }
```

- Use `Choices` when you can list every text. The tech must type one of them, in the same letter case.
- If not, use `Pattern`, a regular expression that the whole text must match. You do not need `^` and `$`. `Hint` is the message that the tech sees. Write what to type, with an example.
- Set `MinimumCoreVersion = '0.5.0'` in `config.psd1`. An older Flight Deck does not have this check.
- An empty text is checked too. To let the tech leave it empty, use a pattern such as `([A-Z]{2})?`, or add `''` to `Choices`. Then the script must work without it.
- `Default` must follow the rule, or be empty. With an empty `Default` that the rule refuses, the tech must fill it in.
- Never use a pattern that allows everything, such as `.*`. A test refuses it.

**Say which options the tech must fill in.** If a run without them makes no sense, Flight Deck must say so before it starts, not after a sign-in or a long search. Decide this for each text option, and put it in the plan at STOP 1:

- **One option is needed:** its `Pattern` does not allow an empty text, and its `Default` is empty.
- **At least one of several is needed, but any of them will do,** such as a sender or a recipient: let each one be empty, and list their names in `AtLeastOne`, next to `Parameters`. It needs two or more text options:

```powershell
    AtLeastOne        = @('SenderAddress', 'RecipientAddress')
```

- **None is needed:** let each one be empty, and do not add `AtLeastOne`.

Keep the same check at the start of the script, and stop with a clear message. A Flight Deck with core before 0.6.1 ignores `AtLeastOne`. Add a test that runs the script without these options and expects that message.

| The tech types | Pattern |
|---|---|
| A sign-in name | `[\w''.!#^~+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+` |
| A number of days | `[0-9]{1,3}` |
| An ID from Entra | `[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}` |
| A display name | `[\p{L}\p{M}\p{N} .,''&()_-]{1,120}` |

The two single quotes in a pattern are one `'` in `config.psd1`.

**The rule does not make the text safe in a request.** A name such as `O'Brien` is correct and still breaks a filter. Encode the text each time you put it in an address:

```powershell
$value = [uri]::EscapeDataString($UserName.Replace("'", "''"))
$uri = "v1.0/users?`$filter=userPrincipalName eq '$value'&`$select=id,displayName"
```

Never put the text in a command, a script block or a path.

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

Then add tests at the end of the last `Describe` block. Test the finding, each total and at least one row of each table.

Write each cell as `<td[^>]*>` in a test. A column with only numbers gets `<td class="number">`, so a plain `<td>` does not match it.

<!-- report -->
```powershell
    It 'reports the users without a usage location' {
        & $script -Tenant 'contoso.com' @paths -WhatIf
        $html = Get-Content $paths.ReportPath -Raw
        $html | Should -Match '1 of 2 checked users have no usage location'
        $html | Should -Match '<td[^>]*>Sam</td><td[^>]*>None</td><td[^>]*><span class="tag bad">Not compliant</span></td>'
        $html | Should -Match '<td[^>]*>Alex</td><td[^>]*>NZ</td><td[^>]*><span class="tag good">Compliant</span></td>'
    }
```

To test the totals, replace the report function and check what the script gives it. If an item can fail, or cannot be checked, add one to the invented data. It must still be in the total:

```powershell
    It 'counts every user' {
        Mock New-FlightDeckReport { }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke New-FlightDeckReport -Times 1 -Exactly -ParameterFilter {
            $Total['Users found'] -eq 2 -and $Total['No location'] -eq 1 -and $Total['Not checked'] -eq 0
        }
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
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Should -Invoke Invoke-MgGraphRequest -Times 0 -Exactly
        Approve-FlightDeckChange
        & $script -Tenant 'contoso.com' @paths -Confirm:$false
        Should -Invoke Invoke-MgGraphRequest -Times 1 -Exactly -ParameterFilter { $Method -eq 'PATCH' }
        Get-Content $paths.LogPath -Raw | Should -Match '(?s)Preview: Sam\. Current value: None.*Changed: Sam.*Confirmed: Sam\. Current value: NZ'
        Get-Content $paths.ReportPath -Raw | Should -Match '1 of 1 approved changes are confirmed'
    }
    It 'reports a change that did not work' {
        Mock Get-FlightDeckGraphData { [pscustomobject]@{ id = '2'; displayName = 'Sam'; usageLocation = $null } }
        & $script -Tenant 'contoso.com' @paths -WhatIf
        Approve-FlightDeckChange
        try { & $script -Tenant 'contoso.com' @paths -Confirm:$false } catch { $_.Exception.Message | Should -Match 'Every item failed' }
        @(Get-FlightDeckFailedItem).Name | Should -Be 'Sam'
    }
```

`Approve-FlightDeckChange` stands for the tech who approves the preview. Without it, the script changes nothing. Call it only in tests, never in the module. If you run two previews in one test, call `Clear-FlightDeckChange` between them.

Mock every command that changes something. A test must never reach a real tenant.
<!-- /update -->

- If you catch an error from Graph, test it with the real form. Put this in the mock. Also test that another error code stops the run:

  ```powershell
  $refusal = [Management.Automation.ErrorRecord]::new([Exception]::new('Forbidden'), 'Refused', 'InvalidOperation', $null)
  $refusal.ErrorDetails = '{"error":{"code":"Authentication_RequestFromNonPremiumTenantOrB2CTenant"}}'
  if ($Uri -like '*signInActivity*') { throw $refusal }
  ```

- Test each option once: `& $script -Tenant 'contoso.com' @paths -IncludeGuests -WhatIf`.
- Test the rule of each text option with a text that is allowed and one that is not. Change the name and the texts:

  ```powershell
      It 'accepts only a country code' {
          $option = (Import-PowerShellDataFile (Join-Path $modulePath 'config.psd1')).Parameters | Where-Object Name -EQ 'Location'
          Test-OptionValue -Option $option -Value 'NZ' | Should -BeNullOrEmpty
          foreach ($text in 'New Zealand', "NZ' or 1 eq 1") { Test-OptionValue -Option $option -Value $text | Should -Be $option.Hint }
      }
  ```

- If a text option goes into a request, also test a text with a `'`, such as `O'Brien`, if the rule allows it.
- Use invented names only. For an email address, use `contoso.com`.
- Do not delete or weaken a test to make it pass. Fix the module.

**STOP 2.** Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output, and wait. Fix every error and run it again until all tests pass. Then go to step 8.

## Step 8: Update the README

`README.md` is for the tech, not for you. Make sure that it has:

- What the module reports now, in a few short sentences.
- Every permission from `config.psd1`. Remove the ones that are not used.
- The role that the account needs, such as Global Reader.
- Each option, what it does, and what the tech can type.
- What Compliant, Not compliant and Not checked mean in this module.
- The license that the data needs, if any.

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

1. Close the session, then use Tenant Login or Delegated Access again. Flight Deck asks for the new permissions only at sign-in. An admin may have to approve them once for each tenant.
2. Open the module in Flight Deck, click Run report, and read the report.
3. Compare a few rows with the Microsoft admin centre.
<!-- update -->
4. Use a test tenant for the first change. Click Sign in to make changes on the page of the report, and use an admin account.
5. Read the preview, click Apply changes, and type the tenant's domain to approve.
6. Read the last report, and check the changed items in the Microsoft admin centre.
<!-- /update -->

Also tell the user which permissions the module needs, what the report does not show, and anything that you did not finish.

## Done when

Check each line. Do not say that the module is finished until all are true.

- [ ] `Invoke-Tests.ps1` passes with `Draft = $false`, and you or the user saw the output.
- [ ] The user agreed with the plan at STOP 1.
- [ ] `ToDo` is empty, and each permission comes from a Microsoft page that you read to the end.
- [ ] No sample data and no `# EDIT` comment is left.
- [ ] No item is Compliant because its data is missing or was refused.
- [ ] There are tests for a compliant item, a not compliant item, an item that cannot be checked if there can be one, each total, no items, and each option.
- [ ] Each text option has `Choices`, or a `Pattern` and a `Hint`, that the user agreed with. A test covers a text that is refused.
- [ ] Each option that the tech must fill in refuses an empty text, or is in `AtLeastOne`. The script checks it too, and a test covers it.
- [ ] Each text from the tech is encoded before it goes into a request.
<!-- update -->
- [ ] A test covers preview, approval, change and confirm, and nothing changes under `-WhatIf` or without approval.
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
| `Forbidden`, `403` or `Insufficient privileges` in a real run | The permission or the role is missing. Check step 3, and check that the account has a role such as Global Reader. A draft's permissions are not requested, so `Draft` must be `$false`. Then sign in again. If it is only one field, it can be a license. See step 4 |
| `needs both a Pattern and a Hint`, or `MinimumCoreVersion must be 0.5.0` | Follow "To add an option" in step 6 |
| Flight Deck refuses a text that must be allowed | Correct the `Pattern` or `Choices`, and add that text to the test. Do not remove the rule |
| A column is empty in a real run | Add the field to `$select` |
| `$Id?` or `$select` disappears from a request | PowerShell read it as a variable. Write `$($Id)?` and `` `$select `` |
| `contains no email address or domain` fails | Use `contoso.com` or remove the address. Links to Microsoft are allowed |
| `Checked files: Not listed` or `Not checked` in the log, or `hashVerified` is `false` in `run.json` | This is normal for a new module. Flight Deck compares files with a published list. `Not listed` means that the module is not in it yet, and `Not checked` that the list could not be read. Do not try to fix it |
| `Checked files: Changed, risk accepted` in the log | The published module differs from this folder. This is normal while you work on a new version. If you changed nothing, tell the user |
| `This account can make changes` in the log | The user signed in with an admin account. Recommend a Global Reader account. The module is not the cause |
| `Pester 5.5 or later is not installed` | Run `Install-PSResource -Name Pester`, and answer `Y` when it asks about PSGallery |
| `uses LF line endings` fails | Run the command in "Where you work" |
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
- Never change an item whose result is not `Approved`, and never call `Approve-FlightDeckChange` or `Clear-FlightDeckChange` in the module.
<!-- /update -->
- Never remove or widen the rule of a text option to make a run or a test pass. Ask the user.
- Never use `Invoke-Expression`, download code, or call another module in `flightdecks/`.
- Never use `Out-File` or `Set-Content` for the log or the report. They write nothing under `-WhatIf`.

## Flight Deck functions

Flight Deck loads these before it starts your script. Do not load, copy or change them.

| Function | Parameters | What it does |
|---|---|---|
| `Get-FlightDeckGraphData` | `-Uri` | Reads from Microsoft Graph. A list comes back with every page, one item as one object. It stops with an error if Graph refuses. The reason is in `$_.ErrorDetails.Message` |
| `Write-FlightDeckLog` | `-LogPath`, `-Message`, `-Level` | Adds a line to the log. Level is `Info` (the default), `Warning` or `Error` |
| `Add-FlightDeckFailedItem` | `-LogPath`, `-Item`, `-Reason` | Records one item that failed, and logs it. The report lists it, and the run shows Pass with warnings |
<!-- update -->
| `Add-FlightDeckChange` | `-LogPath`, `-Id`, `-Item`, `-OldValue`, `-NewValue` | Records one planned change and logs its current value. Returns the text for the Result column |
| `Get-FlightDeckMissingChange` | `-LogPath` | Gives the approved changes that are not needed any more, and records each as a failed item |
| `Wait-FlightDeckChange` | `-Read`, `-Test` | Reads an item again until the test is `$true`, for up to 30 seconds. It stops with an error if the change does not show |
<!-- /update -->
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

An empty list hides its heading. The values `Compliant` and `Not compliant` get their colours automatically. `Not checked` has no colour.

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
| `MinimumCoreVersion` | Optional. The lowest core version that the module works with, such as `0.2.0`. Add it only if the user tells you that the module needs a newer core. A module that makes changes always has `0.4.0` or later, and a module with a text option `0.5.0` or later |
| `Parameters` | The options, with `Name`, `Label`, `Type` and `Default`. A `Text` option also has `Choices`, or `Pattern` and `Hint` |
| `AtLeastOne` | Optional. The names of two or more `Text` options. The tech must fill in at least one of them |

## Logs and reports

- Each run has its own folder: `outputs/<module>/<tenant>/<yyyyMMddHHmm>/`. It holds `log.txt`, `report.html` and `run.json`. The time is local time. Flight Deck creates it.
- Write to the log with `Write-FlightDeckLog -LogPath $LogPath -Message 'Reading users'`. It adds the time and the level.
- `Checked 25 of 200 items` in the log moves the progress bar. Keep that wording.
- `New-FlightDeckReport` sets the layout, the standard colours and the tenant's logo. Do not add your own HTML or colours.

## How to write the report

- Use ASD-STE100 Simplified Technical English: short sentences, active voice, one instruction in each sentence, and one word for one meaning.
- Start with the finding. Then give what was not checked, the totals and the tables.
- Check the data first: missing fields, dates that conflict and units that do not match. Show each gap, such as `None` or `Not available`. Do not guess.
- Calculate every figure in the script, and never type one. Count a total from everything that was read. Count results from the rows. Items that failed are not in the rows, so say how many there are. Keep figures exact: `4.6%`, not "about 5%".
- Name the source of the data in `Source`.
- If the data does not give a cause, write "The data does not say why".
- Match the length to the evidence. Do not pad a short finding.

## When you change the module later

1. Tell the user what you will change, and wait for the answer.
2. Change files in this folder only. Add or change a test for each change.
3. Increase `Version` in `config.psd1`: the last number for a fix, the middle number for a new feature, the first number if an option or a result changes its meaning.
4. Add the version to the module's `CHANGELOG.md`, and update `README.md` if the tech sees a difference.
5. Run `Invoke-Tests.ps1`, or ask the user to run it and paste the output.

## If the user wants several new modules

Do not create them yourself, and do not copy this folder. The module builder creates them from a CSV file, and the user runs it.

1. Help the user to write the file, with one module in each row. If you cannot save it in a folder that the user chose, show the text in the chat. Do not put it in this folder.
2. Use these column names in the first row:

   | Column | Needed | What to write |
   |---|---|---|
   | `Script name` | Yes | `Get-`, `Set-`, `Add-`, `New-` or `Remove-`, then up to 30 letters, numbers, `_` and `-` |
   | `Description` | Yes | One sentence, up to 200 characters |
   | `FlightDeck` | Yes | The name of a deck that exists. Ask the user |
   | `Details` | Yes | What the module does, one sentence on each line. Describe its options here too |
   | `Mode` | No | `Report` for `Get-`, `Change` for the others |
   | `Needs` | No | A license or service, such as `Entra ID P1` |
   | `Title` | No | Up to 50 characters |
   | `Category` | No | `M365`, `AD`, `Azure` or `Tool` |
   | `Author` | No | A name or a company |

3. Put a text with a comma, a quote or more than one line between double quotes. Write a double quote inside it twice.
4. Ask the user to run this in the Flight Deck folder:

   ```text
   ./moduleBuilder/New-BuildModule.ps1 -CsvPath 'C:\Temp\my-modules.csv'
   ```

The builder checks the whole file first. If a row is wrong, it lists every problem and creates nothing. Then it shows one module at a time, and the user types `y` to create it. A module that exists already is left out.
