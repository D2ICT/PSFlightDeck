# Core: install and first run

`core` holds the Flight Deck framework. Its web pages, CSS and logo are in `core/web`.

## What you need

- Windows with PowerShell 7.6 or later. Run `$PSVersionTable.PSVersion` to check. Windows PowerShell 5.1 does not work.
- Internet access, to install the modules and to reach Microsoft 365.
- No administrator rights on the PC. The modules install for your account only.
- A Global Reader account in the tenant. An admin must approve its read permissions once. See [Need admin approval](#fix-need-admin-approval).

## Install

1. Open PowerShell 7 and install the three modules. Use these exact versions:

   ```powershell
   Install-PSResource -Name Pode -Version 2.14.2
   Install-PSResource -Name Pode.Web -Version 1.0.0-rc1 -Prerelease
   Install-PSResource -Name Microsoft.Graph.Authentication -Version 2.41.1
   ```

   If it asks whether to trust PSGallery, check the module name, then answer `Y`.

   Some modules read from Exchange Online. They need one more PowerShell module. You can also install it later, because Flight Deck starts without it:

   ```powershell
   Install-PSResource -Name ExchangeOnlineManagement -Version 3.10.1
   ```

2. Go to the Flight Deck folder and start it:

   ```powershell
   ./launch-FlightDeck.ps1
   ```

Your browser opens by itself. Press Ctrl+C in PowerShell to stop. That also signs out.

## Run a report

1. Open a module and click Run report.
2. Choose how to sign in. Both buttons sign in read-only, so use a Global Reader account. The Microsoft window can open behind your browser.
   - **Tenant Login** opens the tenant that your account belongs to.
   - **Delegated Access** is for a partner or guest account. Choose the customer, or type its domain.
3. If this PC has not used the tenant before, check the name and click Yes, continue. Nothing runs before that.
4. The script starts by itself. When it finishes, click Open report.

You can also sign in first, with the buttons at the top of any page. Every module then uses that sign-in until you close the session. It closes by itself after 60 minutes idle.

## Modules that use Exchange Online

The page of the module shows its Exchange Online commands. These modules need a second sign-in, because Exchange Online does not use the sign-in of Microsoft Graph.

- **A second Microsoft window opens at the first run in a session.** Use the same account. Microsoft can ask for your password or approval again. The page of the run says Waiting for sign-in until you finish. The window can be behind your browser, and the sign-in can take half a minute. After that, every module in the session uses it.
- **Flight Deck checks the tenant and the account again.** If they are not the same as in the first window, it closes the session and runs nothing.
- **It loads only the commands that your modules list,** not everything that Exchange Online has.
- **Use a Global Reader account for reports.** Exchange Online has no read-only sign-in, so the role of the account sets the limit. Flight Deck shows a warning if the account has roles that can make changes.
- **A partner or guest account does not work yet** with these modules. Flight Deck says so and starts nothing. Other modules still work with Delegated Access.
- **No admin approval is needed** for Exchange Online. The account needs the role that the README of the module names.

While you are signed in, Microsoft's module keeps the commands in a temporary folder on this PC. They hold no sign-in and no tenant data. Flight Deck deletes the folder when the session closes.

## Make changes

Some modules can make changes. Their page shows three steps. Use a test tenant first.

1. **Report.** Run the report with your Global Reader account and read it. It changes nothing.
2. **Preview.** On the page of the report, click Sign in to make changes and use an admin account. Check the tenant, then click Yes, run the preview. The script reads everything again and lists each change. It still changes nothing.
3. **Apply changes.** Read the preview, click Apply changes, check the list, and type the tenant's domain to approve it. Flight Deck changes only what is on the list, and reads each item again to confirm it.

- **The admin sign-in is for one module and one tenant.** The bar at the top is orange while it is open. It closes when the changes are finished, or after 15 minutes idle.
- **You approve the whole list.** You cannot pick single items.
- **An item that changed after the preview is skipped.** The report lists it. Run the report again to include it.
- **Nothing is undone automatically.** The preview and the last report keep the old values.
- **Flight Deck does not make changes** with a draft, or with a script that differs from the version on GitHub. With your own script it shows a notice first.
- An admin may have to approve the extra permissions. See [Need admin approval](#fix-need-admin-approval).

## Update modules

The Updates page lists the modules that have a newer version on GitHub, and new modules that you do not have yet. You need no administrator rights, but your account must be able to change the Flight Deck folder.

1. Open Updates. The number beside it in the menu shows how many modules have an update.
2. Click What's new to read what changed. This opens the changelog of the version on GitHub.
3. Click Update, or Update all when there is more than one. For a new module, click Install.

Flight Deck checks for updates when it starts, and when you click Check again. It never installs anything by itself. GitHub can show an old list for up to 5 minutes after a new version is published.

- **Every file is checked against `FILEHASHES.txt` before anything is replaced.** If a file does not match, or something else fails, your installed version stays.
- **If you edited a module, Flight Deck asks first.** It keeps your version in `.updates/edited`, and Open saved copy opens that folder. Delete it when you do not need it any more.
- **If a new version reads more from Exchange Online,** the page names the commands.
- **If a new version needs more permissions,** the page names them. Sign in again after the update. An admin may have to approve them. See [Need admin approval](#fix-need-admin-approval).
- **Only the module's own folder changes.** Your runs in `outputs`, your own modules and `core` stay as they are.
- **If you cloned Flight Deck with Git,** the updated module is staged in Git, so that your next `git pull` works. Flight Deck never commits, pulls or pushes.

## Get a newer core

Flight Deck does not replace its own core. The Updates page says when a newer version is available. Close Flight Deck first.

**If you cloned it with Git,** run `git pull` in the Flight Deck folder. If Git refuses because of local changes in a module, start Flight Deck, update that module, then try again.

**If you have a copy without Git:**

1. Download the ZIP file from [GitHub](https://github.com/D2ICT/PSFlightDeck) and extract it to a new folder.
2. In your Flight Deck folder, rename `core` to `core-old`.
3. Copy `core`, `moduleBuilder`, `launch-FlightDeck.ps1` and `README.md` from the new folder to your Flight Deck folder. Do not copy `outputs` or `flightdecks`.
4. Start Flight Deck. If it says that a file "is not digitally signed", see [the fix](#fix-is-not-digitally-signed).
5. When it works, delete `core-old`.

## What is in this folder

| File | What it does |
|---|---|
| `config.psd1` | Core version, idle times, required modules, and the address of the published file hashes |
| `FlightDeck.psm1` | Finds decks and modules, checks files, records runs, and writes logs and reports |
| `FlightDeck.Session.psm1` | Starts and controls the tenant session |
| `FlightDeck.Updates.psm1` | Finds newer versions of modules on GitHub, checks them and installs them |
| `Update-HashFile.ps1` | For maintainers. Adds core, the module builder and the published modules to `FILEHASHES.txt` |
| `Start-TenantSession.ps1` | The separate process that signs in and runs modules |
| `report-template.html` | The layout of every report. The tenant's logo comes from its Microsoft sign-in branding |
| `web/` | The pages |

## Fix: "Need admin approval"

Microsoft shows this the first time a Global Reader signs in to a tenant, because that role cannot approve permissions. The app is called Microsoft Graph Command Line Tools. A Global Administrator approves it once for each tenant, and again if a new module needs more permissions.

Flight Deck needs `User.Read`, `RoleManagement.Read.Directory` and the `ReadPermissions` in each module's `config.psd1`. The lists below cover the published reports. Modules that use only Exchange Online need none of these. If you add a module that needs more, add its permissions to `$scopes` and repeat the approval.

If an admin account can sign in but the Global Reader cannot, the admin's approval probably covers only that admin.

**For one account only (recommended)**

1. Click "Return to the application without granting consent".
2. Open a new PowerShell 7 window. Change `$user`, and add any other module permissions to `$scopes`. Then run this and sign in as the Global Administrator. If Microsoft asks for approval, leave "Consent on behalf of your organization" unticked.

   ```powershell
   $user   = 'globalreader@contoso.com'
   $scopes = 'openid', 'profile', 'offline_access', 'User.Read', 'User.Read.All', 'AuditLog.Read.All', 'GroupMember.Read.All', 'LicenseAssignment.Read.All', 'RoleManagement.Read.Directory'

   Connect-MgGraph -Scopes 'User.Read.All', 'Application.Read.All', 'DelegatedPermissionGrant.ReadWrite.All' -ContextScope Process -NoWelcome

   $api   = 'https://graph.microsoft.com/v1.0'
   $app   = Invoke-MgGraphRequest -Uri "$api/servicePrincipals(appId='$((Get-MgContext).ClientId)')"
   $graph = Invoke-MgGraphRequest -Uri "$api/servicePrincipals(appId='00000003-0000-0000-c000-000000000000')"
   $id    = (Invoke-MgGraphRequest -Uri "$api/users/$user").id
   $old   = (Invoke-MgGraphRequest -Uri "$api/users/$id/oauth2PermissionGrants").value | Where-Object { $_.clientId -eq $app.id -and $_.resourceId -eq $graph.id }

   if ($old) {
       $all = @($old.scope -split ' ') + $scopes | Where-Object { $_ } | Sort-Object -Unique
       Invoke-MgGraphRequest -Method PATCH -Uri "$api/oauth2PermissionGrants/$($old.id)" -Body @{ scope = $all -join ' ' }
   } else {
       Invoke-MgGraphRequest -Method POST -Uri "$api/oauth2PermissionGrants" -Body @{ clientId = $app.id; consentType = 'Principal'; principalId = $id; resourceId = $graph.id; scope = $scopes -join ' ' } | Out-Null
   }
   (Invoke-MgGraphRequest -Uri "$api/users/$id/oauth2PermissionGrants").value | Where-Object clientId -EQ $app.id | ForEach-Object { $_.scope }
   Disconnect-MgGraph | Out-Null
   ```

3. Check that the last line lists every permission in `$scopes`. Wait a minute, then sign in again.

This follows [Microsoft's steps for one user](https://learn.microsoft.com/entra/identity/enterprise-apps/grant-consent-single-user).

**For everyone in the tenant**

In a customer's tenant, ask the customer first. This approval covers every account there, although people still see only what their own role allows. [Microsoft warns](https://learn.microsoft.com/entra/identity/enterprise-apps/grant-admin-consent) that it can also remove approvals that this app already has for the whole tenant.

1. Click "Return to the application without granting consent".
2. Change `$tenant`, then run this in PowerShell 7. It opens Microsoft's approval page:

   ```powershell
   $tenant = 'contoso.com'
   $scopes = 'openid profile offline_access User.Read User.Read.All AuditLog.Read.All GroupMember.Read.All LicenseAssignment.Read.All RoleManagement.Read.Directory'

   Start-Process ("https://login.microsoftonline.com/$tenant/v2.0/adminconsent?client_id=14d82eec-204b-4c2f-b7e8-296a70dab67e&redirect_uri=http://localhost&state=1&scope=" + [uri]::EscapeDataString($scopes))
   ```

3. Sign in as the Global Administrator. Check that the app is Microsoft Graph Command Line Tools and that every permission only reads, then click Accept.
4. The browser then opens a `localhost` page that does not load. The approval worked if its address contains `admin_consent=True` and no `error`.
5. Wait a minute, then sign in to Flight Deck with the Global Reader account.

If the page shows an error, use Microsoft's sign-in window instead. Click "Have an admin account? Sign in with that account", sign in as the Global Administrator, tick "Consent on behalf of your organization" and accept. Flight Deck may then be signed in as the admin. Click Close session, then sign in with the Global Reader account.

## Fix: modules are still listed as missing

Flight Deck lists modules to install, but you installed them already.

1. **Use the same Windows account.** The modules install for one account only. Each person who uses Flight Deck on the PC installs them once, in PowerShell 7. This does not need administrator rights.
2. **If the installer says "already installed", install them again.** The installer can have a record of a module whose files are missing or incomplete. This can happen when OneDrive syncs your Documents folder between PCs. Run:

   ```powershell
   Install-PSResource -Name Pode -Version 2.14.2 -Reinstall
   Install-PSResource -Name Pode.Web -Version 1.0.0-rc1 -Prerelease -Reinstall
   Install-PSResource -Name Microsoft.Graph.Authentication -Version 2.41.1 -Reinstall
   ```

   Then start Flight Deck again.

3. **If the problem comes back and OneDrive syncs your Documents folder, keep the modules on this PC.** In File Explorer, open Documents, then `PowerShell`. Right-click the `Modules` folder and click "Always keep on this device". Wait until OneDrive finishes syncing, then do step 2 again.

## Fix: "is not digitally signed"

```
launch-FlightDeck.ps1 cannot be loaded. The file ... is not digitally signed.
You cannot run this script on the current system.
```

Windows marks files that were downloaded from the internet, and PowerShell will not run marked scripts unless they are signed. Try these in order.

1. **Unblock the files.** Do this only for files you trust. Run it in the Flight Deck folder:

   ```powershell
   Get-ChildItem -Recurse | Unblock-File
   ```

2. **If it is still blocked, allow scripts in this window only.** This ends when you close the window:

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ./launch-FlightDeck.ps1
   ```

3. **If that is refused, your organisation controls the setting.** Run this to see where it is set:

   ```powershell
   Get-ExecutionPolicy -List
   ```

   A value beside `MachinePolicy` or `UserPolicy` comes from company policy, and overrides step 2. Ask your administrator. Do not try to get around it.

Do not set `Bypass` for `CurrentUser` or `LocalMachine`. That turns the protection off for every script.

## Other problems

| Problem | Fix |
|---|---|
| A module does not update, because its folder is in use | Close editors and PowerShell windows that use the folder. If OneDrive is syncing, wait until it finishes. Then click Update again |
| It lists modules to install | Do step 1 of Install in PowerShell 7. If they are still listed, see [modules are still listed as missing](#fix-modules-are-still-listed-as-missing) |
| The address is already in use | Another copy is probably running. Stop it with Ctrl+C, or use another port: `./launch-FlightDeck.ps1 -Port 8081` |
| The browser shows 403 | Use the full address printed in PowerShell, including `?key=`. The key changes at every start |
| Flight Deck says that this copy has a mix of old and new files | A sync or a copy did not finish. If OneDrive syncs the folder, wait until it finishes. If not, get a clean copy. Then start Flight Deck again. Do not commit from this copy |
| A red bar on Home says that Flight Deck's core files have been changed | Get a clean copy, unless you know who changed the files and why |
| A red bar on Home says that the module builder's files have been changed | Get a clean copy before you create a module, unless you know who changed the files and why. Your reports are not affected |
| A run says that the sign-in to Exchange Online did not work | Run the module again. Look for the Microsoft window behind your browser. If it fails each time, check that the account can sign in to Exchange Online PowerShell |
| A run says that the account cannot use a command in Exchange Online | Sign in with an account that has the role in the README of the module |
| The session was closed, because Exchange Online opened a different tenant or account | Sign in again. In the second window, choose the same account as in the first one |
| A yellow bar says the account can make changes | Close the session and sign in with a Global Reader account |
