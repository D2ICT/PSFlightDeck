# Module builder

Creates a new Flight Deck module with the correct folders, files and settings.

1. Open PowerShell 7.6 in the Flight Deck folder and run:

   ```powershell
   ./moduleBuilder/New-BuildModule.ps1
   ```

2. Answer the questions and check the summary. Nothing is created until you confirm.
3. Let an AI agent build the module. See [Prompt your AI agent](#prompt-your-ai-agent).
4. Refresh the deck page to see it. The count in the menu updates when you restart Flight Deck.

## Get a newer module builder

When it starts, the module builder reads the list of published versions on GitHub. If a newer one is available, it shows how to get it: `git pull` for a Git clone, or the ZIP file for a copy without Git. It never replaces its own files, and you can continue with the version you have.

It also says if its own files differ from the published version. Without internet access, it skips both checks and still works.

## Prompt your AI agent

**1. Connect one folder only:** the new module's own folder, such as `flightdecks/reports/modules/Get-LicenseReport`. The builder shows the full path at the end.

Do not give the agent access to these:

| Folder | Why not |
|---|---|
| The main Flight Deck folder | It includes everything below |
| `core/` | A change there affects every module |
| `outputs/` | It holds tenant data |
| Other modules | Each module is built and changed on its own |

**2. Copy this prompt,** and change the module name:

```text
Read SKILL.md in the Get-YourModule folder and follow every step to build the module. Work only in that folder. Show me your plan before you write any code.
```

**3. Check the plan.** The agent shows what it will build, its assumptions and the permissions. Correct what is wrong before you agree. It changes no files until then.

**4. Run the tests when the agent asks.** Open PowerShell 7.6 in the module's folder, run this, and paste all the output into the chat:

```powershell
./Invoke-Tests.ps1
```

**5. Run the finished module.** Close the tenant session in Flight Deck, sign in again and run the report. Compare a few rows with the Microsoft admin center. If the module makes changes, use a test tenant first, and follow the three steps on its page: Report, Preview, Apply changes.

**If the agent asks for another folder,** say no and paste this:

```text
No. SKILL.md has everything you need. Work only in the module's folder. If you cannot run the tests, ask me to run Invoke-Tests.ps1 and I will paste the output.
```

**If the agent says that it needs a change in `core/`,** stop. Do not let it make the change. A change in `core/` is separate work, because it affects every module.

**To change a finished module later,** connect the same folder and use this prompt:

```text
Read SKILL.md in the Get-YourModule folder. Follow "When you change the module later". Work only in that folder. The change I want is: ...
```

## Publish a finished module

This is for people who can push to the GitHub repository. First run the module in a real tenant and check the report. `Draft` must be `$false`, and a changed module needs a new version.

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

## Permissions and PowerShell modules

You do not need to know the exact permissions. Choose a number:

| Choice | Read permissions | Update permissions |
|---|---|---|
| ReadOnly Graph access | `User.Read.All`, `GroupMember.Read.All` | None |
| ReadWrite Graph access | `User.Read.All`, `GroupMember.Read.All` | `User.ReadWrite.All`, `GroupMember.ReadWrite.All` |
| I will add later | None yet | None yet |

ReadWrite is offered only when the module makes changes. These are starting points, and `SKILL.md` tells the agent to find the exact ones in Microsoft's documentation. For PowerShell modules, choose Microsoft.Graph.Authentication or add them later.

What is still open is in the `ToDo` list in the module's `config.psd1`, and on its page in Flight Deck. The module cannot lose its Draft label until the list is empty.

## What you get

A new module works from the start. It has a Draft label, runs in Flight Deck with sample data, and passes its own tests: run `Invoke-Tests.ps1` in its folder. The tests need Pester. To install it, run `Install-PSResource -Name Pester` and answer `Y` when PowerShell asks about the PSGallery repository. The builder never replaces an existing module.

| File | What it does |
|---|---|
| `New-BuildModule.ps1` | Asks the questions |
| `config.psd1` | The version of the module builder, and the lowest core version it works with |
| `ModuleBuilder.psm1` | Checks the answers, looks for a newer version and creates the files |
| `SKILL.md` | The template for the agent guide in every new module. Do not follow it here |
| `templates/` | The other files that go into every new module |

The builder checks the name and settings you type. The rules for changing a module, and every field in its config, are in the `SKILL.md` that it creates.
