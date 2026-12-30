# Module builder

Creates new Flight Deck modules with the correct folders, files and settings. Answer its questions for one module, or [use a CSV file](#create-several-modules-from-a-csv-file) for several.

1. [Plan the module](#before-you-start) and write your answers down.
2. [Run the builder](#run-the-builder) and paste your answers.
3. [Let an AI agent build the module](#prompt-your-ai-agent).
4. [Run it in a development tenant first](#run-it-for-the-first-time).
5. [Share it](#share-a-finished-module), if others can use it.

## Before you start

**The builder's questions are the most important step.** Your answers go into the module's `SKILL.md`, and your AI agent builds from them. If an answer is vague, the agent has to guess, and you get a report that you did not want. Take time to define what the module does and how its report looks before you run the builder.

You need:

- Flight Deck, installed with the steps in [core/README.md](../core/README.md#install).
- Pester 5.5 or later, for the tests. Run `Install-PSResource -Name Pester`, and answer `Y` when PowerShell asks about the PSGallery repository.
- An AI agent that can read and change files in one folder.

### Define the module

Answer these first. They become your Details answer.

| Decide | Ask yourself |
|---|---|
| Purpose | Which problem does it solve? What will the tech do with the result? |
| One item | What is one row in the report: a user, a group, a license? |
| Included | Are guests, disabled accounts, new accounts or shared mailboxes included? |
| Good or bad | When is an item Compliant, and when is it Not compliant? |
| Time limits | After how many days, and from which date? |
| Missing data | What must the report say when a date or value is empty? |
| Changes | If it changes something: what exactly, on which items, and what must it never touch? |

### Design the report

Flight Deck sets the layout, colours and logo. You decide what is in it:

| Part | Decide |
|---|---|
| Finding | The one sentence that the tech must see first |
| Key figures | Up to four numbers, and exactly what each one counts |
| Main table | The columns, in order, and how to sort the rows |
| Smaller table | A summary, such as a count for each department. Optional |
| What to do | The advice to show when something is wrong |

### Name and describe it

- **Name:** say what it finds or changes, such as `InactiveUsers`. The builder adds the prefix, such as `Get-`. The name must be unique across all decks. Choose it well, because it is also the name of the folder, the script and the run folders.
- **Title:** the name that people see in Flight Deck. Up to 50 characters.
- **Description:** one sentence that tells a colleague if this is the right module. Up to 200 characters.

### Write the details

Too vague. The agent must guess what inactive means, who is included and what to show:

```text
Report on inactive users.
```

Clear:

```text
List every enabled member account that has not signed in for 90 days or more.
Leave out guests and disabled accounts.
Count the days from the last successful sign-in. If there is none, count from the date the account was created, and show None recorded.
An account is Not compliant from 90 days. If both dates are missing, show Not checked.
Key figures: accounts checked, inactive accounts, accounts with no recorded sign-in, accounts not checked.
Main table: user, department, last sign-in, days inactive, result. Most days first.
Smaller table: inactive accounts for each department, highest number first.
What to do: ask the manager before you disable an account.
```

Do not use tenant names, real email addresses or customer details in any answer. The builder refuses email addresses and most domains except `contoso.com`, but it cannot recognise a customer's name.

## Prepare your answers

Copy this sheet to a text file and fill it in. The questions are in the same order as in the builder.

```text
 1. What will the script do?  Get / Set / Add / New / Remove
 2. Name, without the prefix:
 3. Title:
 4. Description:
 5. Details, one sentence on each line, with no empty lines:

 6. Flight deck:
 7. Category:                 M365 / AD / Azure / Tool
 8. Author:
 9. Graph permissions:        ReadOnly / ReadWrite / add later
10. PowerShell modules:       Microsoft.Graph.Authentication / add later
11. Options on the module page. For each one: name, label, tick box or text, value at the start.
    For text, also: what can the tech type, and can it be empty?
```

| Question                          | How to answer                                                                                                                                                                                                                    |
| --------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. What it does                   | `Get` only reports. `Set` changes something that exists, `Add` adds to it, `New` creates something, and `Remove` deletes something or takes it away. If it does several, choose the most serious. `Remove` is the most serious.  |
| 2. Name                           | Up to 30 letters, numbers, `_` and `-`                                                                                                                                                                                           |
| 6. Flight deck                    | The builder lists the folders in `flightdecks`                                                                                                                                                                                   |
| 7. Category                       | `M365` includes Entra and Exchange. `AD` is on-premises Active Directory. `Tool` does not need a Microsoft service                                                                                                               |
| 8. Author                         | A name or a company, not an email address. It is public if you publish the module                                                                                                                                                |
| 9 and 10. Permissions and modules | Not sure? Choose 1 for both. See [Permissions and PowerShell modules](#permissions-and-powershell-modules)                                                                                                                       |
| 11. Options                       | What the tech can choose before a run, such as `IncludeGuests`. Leave it empty if there are none. Say which ones the tech must fill in. For a text, see [Say what the tech can type](#say-what-the-tech-can-type) |

### Say what the tech can type

A text option can go into a request to Microsoft, so Flight Deck checks it before the script starts. If the text is not allowed, the tech sees what to type and nothing runs. The builder asks what each text option accepts:

| Choice | Example |
|---|---|
| Not sure | The agent suggests a rule in its plan, and you approve it. The module stays a draft until the rule is there |
| One of a list of texts | `All, Enabled, Disabled` |
| A sign-in name or email address | `alex@contoso.com` |
| A whole number | `90` |

Allow only what the module needs. A tick box is safer than a text when there are only two answers. For another rule, such as a country code, choose Not sure and write the rule in Details.

### Let your AI agent help with the answers

Give your agent this README and paste this prompt. It needs no access to Flight Deck for this.

```text
Read this README. Help me prepare my answers for the Flight Deck module builder.
My idea: ...
Ask me the questions in "Define the module" and "Design the report", a few at a time. Do not guess: ask when something is unclear.
Then fill in the sheet in "Prepare your answers". Keep the limits for each answer. Use no tenant names, email addresses or customer details.
Do not write any code.
```

Read the answers before you use them. You decide what the module does, not the agent.

## Run the builder

1. Open PowerShell 7.6 in the Flight Deck folder and run:

   ```powershell
   ./moduleBuilder/New-BuildModule.ps1
   ```

2. Choose `1` to answer the questions. Copy your answers from the sheet, one at a time. Where the builder shows a list, type the number.
3. For Details, paste all the lines together, then press Enter until the next question shows. An empty line ends the answer, so the text must not have one in the middle.
4. Check the summary. Nothing is created until you confirm. If something is wrong, type `n` and start again.
5. Refresh the deck page to see the new module. It has a Draft label and shows sample data. The count in the menu updates when you restart Flight Deck.

## Create several modules from a CSV file

Plan your modules in Excel, with one module in each row. The builder checks the whole file first. Then it shows one module at a time, and creates it when you type `y`.

1. Make a sheet with these column names in the first row. The order does not matter, and other columns are ignored. [modules-example.csv](modules-example.csv) shows two modules.

   | Column | Needed | What to write |
   |---|---|---|
   | Script name | Yes | The prefix and name, such as `Get-InactiveUsers`. `.ps1` at the end is allowed |
   | Description | Yes | One sentence, up to 200 characters |
   | FlightDeck | Yes | The deck, such as `Admin` |
   | Details | Yes | What the module does, as in [Write the details](#write-the-details). In Excel, press Alt+Enter for a new line. Describe the options here too |
   | Mode | No | `Report` or `Change`. It must match the prefix |
   | Needs | No | A license or service, such as `Entra ID P1`. It is added to Details. `Any` means nothing special |
   | Title | No | Up to 50 characters. If it is empty, the builder makes one from the name |
   | Category | No | `M365`, `AD`, `Azure` or `Tool`. If it is empty, `M365` |
   | Author | No | If it is empty, the builder asks once for all rows |

2. In Excel, choose **Save As**, then **CSV UTF-8 (Comma delimited)**.
3. Run the builder in the Flight Deck folder, and change the path:

   ```powershell
   ./moduleBuilder/New-BuildModule.ps1 -CsvPath 'C:\Temp\my-modules.csv'
   ```

   Or run it without a path, choose `2` and paste the path.
4. The builder checks every row before it creates anything: the required columns, the length of each text, the names, the decks and the modes. If a row fails, it lists every problem with the row number in Excel, and stops. Correct the file and start again.
5. If a row has no author, type one. It is used for every row without one.
6. Check the summary of each module. Type `y` to create it, `n` to go on to the next row, or `q` to stop. If the module already exists, the builder says so and goes on to the next row.

You can use the same file again. Modules that exist already are never replaced. Start with a few, because your agent builds the modules one at a time.

Every module starts with ReadOnly Graph access and Microsoft.Graph.Authentication. The options are not on the module page yet. The `ToDo` list tells your agent to add them from Details, and to check the permissions.

An agent can help you fill in the file. Give it this README and paste this prompt. It needs no access to Flight Deck for this.

```text
Read this README. Help me prepare a CSV file for the Flight Deck module builder, with the columns in "Create several modules from a CSV file".
My ideas for modules: ...
For each module, ask me the questions in "Define the module" and "Design the report". Do not guess: ask when something is unclear.
Keep the limits for each column. Use no tenant names, email addresses or customer details.
Do not write any code.
```

## Permissions and PowerShell modules

You do not need to know the exact permissions. Choose a number:

| Choice | Read permissions | Update permissions |
|---|---|---|
| ReadOnly Graph access | `User.Read.All`, `GroupMember.Read.All` | None |
| ReadWrite Graph access | `User.Read.All`, `GroupMember.Read.All` | `User.ReadWrite.All`, `GroupMember.ReadWrite.All` |
| I will add later | None yet | None yet |

ReadWrite is offered only when the module makes changes. These are starting points, and `SKILL.md` tells the agent to find the exact ones in Microsoft's documentation. For PowerShell modules, choose Microsoft.Graph.Authentication or add them later.

### The ToDo list and the Draft label

A new module is a draft: it runs, but it is not finished. The builder writes the work that is left in a `ToDo` list, such as "Check the starter read permissions". You see the list on the module's page in Flight Deck, and in the module's `config.psd1`.

Your agent does each task and removes it from the list. When the list is empty, the agent changes `Draft` to `$false` and the Draft label goes away. If someone does that too early, Flight Deck shows a problem and does not run the module.

## Prompt your AI agent

These steps are the same for every agent. How you give an agent access to a folder is in the agent's own help.

**1. Connect one folder only:** the new module's own folder, such as `flightdecks/reports/modules/Get-LicenseReport`. The builder shows the full path at the end.

Do not give the agent access to these:

| Folder | Why not |
|---|---|
| The main Flight Deck folder | It includes everything below |
| `core/` | A change there affects every module |
| `outputs/` | It holds tenant data |
| Other modules | Each module is built and changed on its own |

**If Flight Deck warns that its core files changed, stop.** It checks them each time it starts, and shows the warning in PowerShell and on Home, with the names of the files. Do not sign in to a tenant. First find out if your agent edited them. If it did, or if you are not sure, use a fresh copy:

1. Close Flight Deck and rename its folder, so that you keep the old copy.
2. Download a fresh copy from [GitHub](https://github.com/D2ICT/PSFlightDeck).
3. Copy back only your own modules, from `flightdecks/<deck>/modules/`. Copy `outputs` too if you want to keep your old logs and reports. Do not copy `core` or `launch-FlightDeck.ps1`.
4. Start Flight Deck and check that the warning is gone.

Do the same if the warning names the module builder's files.

**2. Copy this prompt,** and change the module name:

```text
Read SKILL.md in the Get-YourModule folder and follow every step to build the module. Work only in that folder. Show me your plan before you write any code.
```

**3. Check the plan.** The agent shows what it will build, its assumptions and the permissions. Correct what is wrong before you agree. It changes no files until then.

**4. Run the tests when the agent asks.** Open PowerShell 7.6 in the module's folder, run this, and paste all the output into the chat:

```powershell
./Invoke-Tests.ps1
```

**5. Run the finished module.** Follow [Run it for the first time](#run-it-for-the-first-time).

**If the agent asks for another folder,** say no and paste this:

```text
No. SKILL.md has everything you need. Work only in the module's folder. If you cannot run the tests, ask me to run Invoke-Tests.ps1 and I will paste the output.
```

**If the agent says that it needs a change in `core/`,** stop. Do not let it make the change. A change in `core/` is separate work, because it affects every module.

**To change a finished module later,** connect the same folder and use this prompt:

```text
Read SKILL.md in the Get-YourModule folder. Follow "When you change the module later". Work only in that folder. The change I want is: ...
```

## Run it for the first time

**Always use a development tenant first,** never a customer's tenant. Do the steps in this order:

1. **Sign in again.** Close the tenant session in Flight Deck, then sign in to the development tenant with a Global Reader account. If Microsoft shows "Need admin approval", follow [these steps](../core/README.md#fix-need-admin-approval).
2. **Report (read-only).** Run the report. It changes nothing. Compare a few rows with the Microsoft admin center.
3. **Preview (`-WhatIf`).** Only for a module that makes changes. Sign in to make changes with an admin account, and read the list of what would change. It still changes nothing.
4. **Apply changes.** Approve the list only if every line is correct.
5. **Verify.** Read the last report, and check the changed items in the Microsoft admin center.

If something is wrong, stop and correct the module. Then start again at step 1. Use it in production only when every step is correct, and follow the same order there.

### Keep a record in your ticket

When you use a module in production, make it a habit to attach the log and the report to your ticket. You then have a permanent record of what changed, when, and who approved it.

- The files are `log.txt` and `report.html`, in `outputs/<module>/<tenant>/<date and time>/`. The Files tab on the page of each run shows where.
- The preview and the changes are separate runs, each with its own folder. Attach both. They hold the old values, and Flight Deck does not undo a change for you.
- They contain customer data. Attach them only to that customer's ticket.

## Share a finished module

First do every step in [Run it for the first time](#run-it-for-the-first-time). You can use it on your own PC without sharing it. Flight Deck then shows it as Unlisted, because it is not in the published list.

**Contribute it to Flight Deck (recommended).** [Open a feature request](https://github.com/D2ICT/PSFlightDeck/issues/new) with the purpose of the module, if it only reports or makes changes, and the permissions it needs. Remove all customer data, also from screenshots. A maintainer reads every line before it is published. After that:

- Everyone in your team can install it from the Updates page.
- The Unlisted notice goes away, because Flight Deck can check the files.

**Or keep it in your own repository.** Fork [the project](https://github.com/D2ICT/PSFlightDeck), push the module to your fork, and let your team clone the fork. A fork of a public repository is public too. The module stays Unlisted, and it is not on the Updates page, because Flight Deck checks the list of the main project.

## Get a newer module builder

When it starts, the module builder reads the list of published versions on GitHub. If a newer one is available, it shows how to get it: `git pull` for a Git clone, or the ZIP file for a copy without Git. It never replaces its own files, and you can continue with the version you have.

It also says if its own files differ from the published version. Without internet access, it skips both checks and still works.

## What you get

A new module works from the start. It has a Draft label, runs in Flight Deck with sample data, and passes its own tests: run `Invoke-Tests.ps1` in its folder. The builder never replaces an existing module.

| File | What it does |
|---|---|
| `New-BuildModule.ps1` | Asks the questions, or reads a CSV file |
| `modules-example.csv` | An example of a CSV file with two modules |
| `config.psd1` | The version of the module builder, and the lowest core version it works with |
| `ModuleBuilder.psm1` | Checks the answers, looks for a newer version and creates the files |
| `SKILL.md` | The template for the agent guide in every new module. Do not follow it here |
| `templates/` | The other files that go into every new module |

The builder checks the name and settings you type. The rules for changing a module, and every field in its config, are in the `SKILL.md` that it creates.

## For maintainers: publish a module

This is for people who can push to the main GitHub repository. `Draft` must be `$false`, and a changed module needs a new version.

1. In the Flight Deck folder, add the module to the list of published files:

   ```powershell
   ./core/Update-HashFile.ps1
   ```

   It leaves out drafts, and adds every other module with a new version, not only yours. It stops and changes nothing if a file has CRLF line endings, or if a file changed but its version is already listed.

2. Check what changed. You must see only the module, the README of its deck and `FILEHASHES.txt`:

   ```powershell
   git status
   ```

3. Commit and push. Change the deck and the message:

   ```powershell
   git add flightdecks/reports FILEHASHES.txt
   git commit -m "Add Get-YourModule 1.0.0"
   git pull --rebase
   git push
   ```

GitHub can show the old list for up to 5 minutes. After that, a run shows `Checked files: Verified` in its log.
