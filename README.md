<div align="center">

# ⚡ Shushwin

**Profile-based Windows 11 optimization: simulated, backed up, reversible.**
For a gaming PC (FACEIT, Vanguard: nothing the anti-cheat requires is ever touched) or a work PC.

🇬🇧 English · 🇫🇷 [Français](README.fr.md)

![Windows 11](https://img.shields.io/badge/Windows-11-0078D4?style=for-the-badge&logo=windows11&logoColor=white)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![FACEIT compatible](https://img.shields.io/badge/FACEIT-compatible-FF5500?style=for-the-badge&logo=faceit&logoColor=white)
![Version 1.2.1](https://img.shields.io/badge/version-1.2.1-C792EA?style=for-the-badge)
![License MIT](https://img.shields.io/badge/license-MIT-2EA44F?style=for-the-badge)

[Install](#installation) · [The menu](#menu) · [What gets optimized](#settings) · [Safety](#safety) · [Tests](#tests) · [Command line](#cli)

</div>

---

## ✨ At a glance

|  |  |
|---|---|
| 🔍 **Scan first** | Every screen reads the PC's real state and only applies what is left to do. |
| 🧪 **Simulation** | See each change before applying it, without changing anything. |
| 💾 **Backup and undo** | Original state saved, `.reg` export, restore point, one `Rollback.ps1` per application. |
| 🎮 **Gaming or office** | The usage chosen at first launch sets the profiles: gaming settings only apply in Gaming mode. |
| 🛡️ **Guard rails** | TPM 2.0, Secure Boot, VBS, HVCI and IOMMU are protected in both usages, even if a catalog file is edited. |
| ✅ **On-demand check** | Spots the settings Windows undid after an update. No scheduled task. |
| 🌐 **English or French** | Follows the Windows language; key `L` or `-Lang` to switch. |
| 🔄 **One-click update** | `Update.cmd` fetches the latest version and keeps your backups. |
| 🧪 **Automatic tests** | `Test.ps1` checks files, catalog, profiles, guard rails, translations and privacy, without installing anything. |

---

<a id="installation"></a>

## 📦 Install

In a **PowerShell** console (no admin needed):

```powershell
irm https://github.com/JaimesLesAbricot/Shushwin/releases/latest/download/get.ps1 | iex
```

It downloads the latest version to `%LOCALAPPDATA%\Shushwin`, creates the **Shushwin** desktop shortcut (with its icon) and opens the menu.

> [!NOTE]
> While the repository is **private**, this command does not work yet: use the one below.

<details>
<summary>🔒 Private repository: install with GitHub CLI</summary>

```powershell
winget install --id GitHub.cli -e --source winget --accept-source-agreements --accept-package-agreements; $env:Path += ";$env:ProgramFiles\GitHub CLI"; gh auth status *>$null; if ($LASTEXITCODE -ne 0) { gh auth login --hostname github.com --git-protocol https --web }; gh release download --repo JaimesLesAbricot/Shushwin --pattern install.ps1 --dir $env:TEMP --clobber; powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\install.ps1"
```

| Step | What happens |
|:---:|---|
| 1 | Installs GitHub CLI if missing (Windows may ask for administrator consent). |
| 2 | If you are not signed in: an `XXXX-XXXX` code appears in the console, the browser opens, paste the code and confirm. |
| 3 | Downloads the latest Release to `%LOCALAPPDATA%\Shushwin`, creates the shortcut and opens the menu. |

</details>

### 🎒 Portable version

Download **`Shushwin.zip`** from the [Releases](https://github.com/JaimesLesAbricot/Shushwin/releases/latest) page, extract it anywhere (USB drive included) and double-click **`Shushwin.cmd`**. Nothing is installed; backups go to the `backups\` folder next to it.

### 🔄 Update

Double-click **`Update.cmd`** in `%LOCALAPPDATA%\Shushwin` (or run the install command again): it fetches the latest Release. The `backups\` folder is kept, so your rollbacks stay possible.

> [!TIP]
> On a development copy (folder cloned with git), the installer refuses to overwrite it: use `git pull`.

---

## 🚀 Run

Double-click the desktop shortcut or **`Shushwin.cmd`**: it bypasses the Windows execution policy for this launch only.

The menu runs **without administrator rights**: scan, summary, simulation and report all work there.
To apply or undo, Windows asks for administrator consent and the operation opens in a separate window. Under PowerShell 7, the script relaunches itself under 5.1.

---

<a id="menu"></a>

## 🎛️ The menu

At first launch, the menu asks how the PC is used: **Gaming** or **Office**. The home screen sums up the PC and your rights, the guard rails ("Anti-cheat" in Gaming, "Security" in Office), the last application and the last check (with possible cleanups). In every screen, `R` or Esc goes back.

| Key | Action | Details |
|:---:|---|---|
| `1` | **Safe profile** | Green settings only, no known side effect. |
| `2` | **Full profile** | Green and reviewed orange settings. |
| `U` | **Usage** | Gaming or Office: changes profiles `1` and `2` and the check. |
| `3` | **Custom choice** | All settings by module. Tick `1,3` or `2-5`, `T` for everything left. |
| `V` | **Check** | In place, **undone** by Windows, not applied yet, admin read needed. Cleanups are offered separately with the space to gain (`N`). `D` reapplies what was undone; after an application, the check runs again. |
| `4` | **Report** | Guard rails, security, drivers, BIOS, 30-day stability, SSDs and large folders, startup, network, CS2 tips. `H` opens it as HTML. |
| `5` | **Apps** | Install software with winget. |
| `6` | **Undo** | Revert a previous application, with its date and settings. |
| `7` | **Backups** | Inventory by type, purge of old logs, open the folder. |
| `W` | **Widgets (gpedit)** | Step-by-step guide for the only manual step (shown until it is done). |
| `A` | **Switch to admin** | Reopens the menu as administrator: everything is readable, no prompt at each application. |
| `L` | **Français** | Switches the menu to French (and back); the choice is kept. |

The four profiles:

| | Safe (green) | Full (green + orange) |
|---|:---:|:---:|
| 🎮 **Gaming**: High performance, Game Mode, mouse, USB, CS2, FACEIT and Vanguard check | 81 | 134 |
| 💼 **Office**: privacy, AI, interface, cleanup, security, no gaming settings | 75 | 122 |

In a profile, the summary shows what is in place and what is left: `A` applies, `S` simulates. One key is enough everywhere.

---

<a id="settings"></a>

## 🧩 What gets optimized

137 settings in 13 modules. 🟢 **green**: no known risk · 🟠 **orange**: a trade-off to know about, explained in the summary.

| Module | Content | 🟢 | 🟠 |
|---|---|:---:|:---:|
| `PRIV` | Privacy and telemetry (clipboard, search, lock screen, app access…) | 21 | 4 |
| `IA` | AI, ads and suggestions (Copilot, Recall, Widgets, Notepad…) | 12 | 1 |
| `APP` | Preinstalled apps, Xbox, Edge and OneDrive (Gaming Services and Minecraft kept) | 4 | 3 |
| `SVC` | Services and scheduled tasks | 10 | 1 |
| `WU` | Windows Update (active hours, warn before restart…) | 6 | 2 |
| `PERF` | Performance and gaming | 16 | 2 |
| `UI` | Interface and File Explorer (full right-click menu, accessibility shortcuts…) | 17 | – |
| `NET` | Network (power saving, encrypted DNS, WPAD) | 4 | 1 |
| `CLEAN` | Disk cleanup (memory dumps, logs, old drivers, reserved storage; Windows.old always kept) | 7 | 3 |
| `DRV` | Drivers and BIOS (reports) | 4 | – |
| `TIER` | Third-party software and startup report | 4 | – |
| `TEL` | Firefox, Office and VS Code telemetry | 3 | – |
| `SEC` | Security (SMBv1, LLMNR, NetBIOS, AutoRun, Remote Desktop, Office macros…) | 10 | 2 |

> [!IMPORTANT]
> **Never touched**: VBS, HVCI, hypervisor, Secure Boot, TPM, DEP, the FACEIT service, Windows Update, BITS, Microsoft Store and Defender (no exclusions).

---

<a id="safety"></a>

## 🛡️ Safety

- 📝 Before each change, the real state is saved in `backups\<date>-application\state.json`.
- ↩️ `Rollback.ps1` in that folder puts everything back as it was (removed apps are re-registered when possible, otherwise the Store link is given).
- 🧷 System restore point and `.reg` export of the touched keys before each application.
- 🧹 The purge (key `7` or `-Purge`) only deletes simulation, report and check logs, keeping the 3 most recent of each type. Application folders are **never** deleted.
- 🚫 The guard rails in `core\Common.ps1` refuse to touch protected services, packages and keys, even if a catalog JSON is edited.

---

<a id="tests"></a>

## 🧪 Tests

```powershell
powershell -ExecutionPolicy Bypass -File .\Test.ps1         # quick tests, on throwaway items deleted afterwards (as admin: everything is tested)
powershell -ExecutionPolicy Bypass -File .\Test.ps1 -Full   # + full simulation of the Full profile
```

| Group | What is checked |
|---|---|
| Files | `.ps1` BOM, PowerShell syntax, `.cmd` CRLF, valid JSON |
| Catalog | Unique, well-prefixed ids, risks, actions, existing scripts, known conditions |
| Profiles | Four profiles (usage × level), Safe included in Full and **100 % green**, Office without gaming settings |
| Languages | Every text translated in `lang\en.json`, same `{0}` fields, no orphan translation or leftover French |
| Guard rails | No action targets a protected item; VBS, Secure Boot, FACEIT, Defender are refused |
| Check | Cleanups and reports outside the baseline, CLEAN-10 checked, unreadable setting neither "to do" nor undone |
| Purge | Correct plan, application folders never touched, nothing outside `backups\` |
| Apply then undo | Real engine on a throwaway `HKCU` key: apply, second pass, rollback identical to the original |
| Services and tasks | Throwaway task disabled then re-enabled; fake service (as admin) changed then restored |
| Cleanup and HTML | Age-based cleanup in a throwaway folder; full, escaped HTML report |
| Privacy | No personal email address in the files or in the git history |

The exit code is the number of failed tests: run it before each commit.

---

<a id="cli"></a>

## 💻 Command line

```powershell
.\Start.ps1 -Profil Full -DryRun               # simulation, nothing is changed
.\Start.ps1 -Usage Office -Profil Safe         # office profile (Gaming by default, or as set in the menu)
.\Start.ps1 -Profil Full -Module PRIV          # applies a single module
.\Start.ps1 -Id PERF-11 -DryRun                # setting outside profiles (MPO)
.\Start.ps1 -Report                            # guard rails, drivers, BIOS, stability, SSD, network
.\Start.ps1 -Apps -AppCategory Jeu             # winget apps of one category
.\Start.ps1 -Rollback .\backups\<folder>       # undoes a run
.\Start.ps1 -Check                             # console check (like V in the menu)
.\Start.ps1 -Purge -Keep 5                     # purge, keeping the 5 most recent per type
.\Start.ps1 -Lang en                           # force English (fr for French)
```

<details>
<summary>Other options</summary>

| Option | Effect |
|---|---|
| `-Yes` | No questions. |
| `-NoRestorePoint` | No restore point. |
| `-NoDefaultUser` | Does not touch the profile used for new accounts. |

</details>

---

## 🗂️ Structure

<details>
<summary>Show the tree</summary>

```text
Shushwin/
├── Start.ps1            parameters, admin relaunch, runs
├── Shushwin.cmd         launcher (double-click)
├── get.ps1              one-command install bootstrap (irm | iex)
├── install.ps1          install and update from the latest Release
├── VERSION              version number (Release vX.Y.Z)
├── Update.cmd           one-click update
├── Test.ps1             automatic tests (no dependency)
├── core/                menu, screens, engine, detection, scripted settings, reports
├── catalog/             one JSON file per module, one object per setting (written in French)
├── profiles/            gaming-safe, gaming-full, office-safe, office-full
├── lang/en.json         English translations (the French text is the key)
├── apps/winget.json     proposed apps
├── assets/shushwin.ico  shortcut icon
├── tools/               New-Icon.ps1 (icon), New-Release.ps1 (publishing); not in the zip
└── backups/             logs, states, rollbacks (specific to each PC, not in the repo)
```

</details>

> [!WARNING]
> `.ps1` files must stay **UTF-8 with BOM**, otherwise accents break under PowerShell 5.1. `.gitattributes` makes git keep every file byte for byte.

---

<div align="center">

License [MIT](LICENSE)

</div>
