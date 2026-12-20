# Shushwin - installation et mise à jour depuis la dernière Release GitHub (Shushwin.zip).
# Installe dans %LOCALAPPDATA%\Shushwin, garde le dossier backups\ lors d'une mise à jour,
# crée un raccourci sur le Bureau et lance le menu. Aucun droit administrateur requis.
#
# Dépôt public : téléchargement direct, sans compte. Dépôt privé : passe par GitHub CLI (gh),
# installé par winget si besoin, avec connexion au compte qui a accès au dépôt.
# Installation hors ligne : -Zip <chemin de Shushwin.zip>.
# Première installation : voir README.md. Mise à jour : Update.cmd dans le dossier d'installation.

[CmdletBinding()]
param(
    [string]$Owner = 'JaimesLesAbricot',
    [string]$Repo = 'Shushwin',
    [string]$Dest = (Join-Path $env:LOCALAPPDATA 'Shushwin'),
    [string]$Zip,
    [switch]$NoShortcut,
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
try { $Host.UI.RawUI.WindowTitle = 'Shushwin - installation' } catch { }

# Messages en français si Windows est en français, en anglais sinon (Shushwin suit ensuite la même règle).
$script:Fr = (Get-UICulture).TwoLetterISOLanguageName -eq 'fr'
function L([string]$Fr, [string]$En) { if ($script:Fr) { return $Fr } return $En }

function Write-Step([string]$Text) { Write-Host "  > $Text" -ForegroundColor Cyan }
function Stop-Install([string]$Text) {
    Write-Host ''
    Write-Host ((L '  Échec : ' '  Failed: ') + $Text) -ForegroundColor Red
    Write-Host ''
    if ($Host.Name -eq 'ConsoleHost') { Write-Host (L '  Appuie sur une touche pour fermer.' '  Press a key to close.'); try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch { } }
    exit 1
}

Write-Host ''
Write-Host '  Shushwin - installation' -ForegroundColor Magenta
Write-Host ''

# ---------------------------------------------------------------- Accès privé (GitHub CLI)

function Find-Gh {
    $c = Get-Command gh.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    foreach ($p in @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Get-GhToken {
    $gh = Find-Gh
    if (-not $gh) {
        Write-Step (L 'Dépôt privé : installation de GitHub CLI avec winget (Windows peut demander l''accord administrateur)' 'Private repository: installing GitHub CLI with winget (Windows may ask for administrator consent)')
        if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { Stop-Install (L 'winget est introuvable. Installe « App Installer » depuis le Microsoft Store, puis relance.' 'winget not found. Install "App Installer" from the Microsoft Store, then run again.') }
        & winget.exe install --id GitHub.cli -e --source winget --accept-source-agreements --accept-package-agreements
        $gh = Find-Gh
        if (-not $gh) { Stop-Install (L 'GitHub CLI ne s''est pas installé.' 'GitHub CLI did not install.') }
    }
    # Sous PowerShell 5.1, rediriger la sortie d'erreur d'un exécutable avec $ErrorActionPreference = Stop
    # lève une erreur : on passe par cmd pour tester la connexion sans rien afficher.
    $null = & cmd.exe /c "`"$gh`" auth status --hostname github.com >nul 2>&1"
    if ($LASTEXITCODE -ne 0) {
        Write-Step (L 'Connexion à GitHub : un code s''affiche, le navigateur s''ouvre, colle le code et valide' 'Signing in to GitHub: a code appears, the browser opens, paste the code and confirm')
        & $gh auth login --hostname github.com --git-protocol https --web
        if ($LASTEXITCODE -ne 0) { Stop-Install (L 'connexion à GitHub annulée ou refusée.' 'GitHub sign-in cancelled or refused.') }
    }
    $t = (& $gh auth token --hostname github.com | Out-String).Trim()
    if (-not $t) { Stop-Install (L 'impossible de lire le jeton GitHub (gh auth token).' 'cannot read the GitHub token (gh auth token).') }
    return $t
}

# ---------------------------------------------------------------- Téléchargement de la Release

$work = Join-Path $env:TEMP ('Shushwin-install-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $work
try {
    $archive = Join-Path $work 'Shushwin.zip'
    if ($Zip) {
        if (-not (Test-Path -LiteralPath $Zip)) { Stop-Install ((L 'archive introuvable : {0}' 'archive not found: {0}') -f $Zip) }
        Write-Step ((L 'Installation depuis {0}' 'Installing from {0}') -f $Zip)
        Copy-Item -LiteralPath $Zip -Destination $archive
    }
    else {
        Write-Step ((L 'Téléchargement de la dernière version ({0}/{1})' 'Downloading the latest version ({0}/{1})') -f $Owner, $Repo)
        $public = $true
        try { Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/$Owner/$Repo/releases/latest/download/Shushwin.zip" -OutFile $archive -Headers @{ 'User-Agent' = 'Shushwin-install' } }
        catch { $public = $false }
        if (-not $public) {
            $token = Get-GhToken
            $h = @{ Authorization = "Bearer $token"; 'User-Agent' = 'Shushwin-install'; Accept = 'application/vnd.github+json' }
            try { $rel = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$Owner/$Repo/releases/latest" -Headers $h }
            catch { Stop-Install ((L 'aucune Release trouvée ({0}). Vérifie que ce compte GitHub a accès au dépôt {1}/{2}.' 'no Release found ({0}). Check that this GitHub account has access to the {1}/{2} repository.') -f $_.Exception.Message, $Owner, $Repo) }
            $asset = @($rel.assets | Where-Object { $_.name -eq 'Shushwin.zip' }) | Select-Object -First 1
            if (-not $asset) { Stop-Install ((L 'la Release {0} ne contient pas Shushwin.zip.' 'Release {0} does not contain Shushwin.zip.') -f $rel.tag_name) }
            $h.Accept = 'application/octet-stream'
            Invoke-WebRequest -UseBasicParsing -Uri $asset.url -Headers $h -OutFile $archive
        }
    }

    Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $work 'x') -Force
    $start = @(Get-ChildItem -LiteralPath (Join-Path $work 'x') -Filter 'Start.ps1' -Recurse -File | Sort-Object { $_.FullName.Length }) | Select-Object -First 1
    if (-not $start) { Stop-Install (L 'archive inattendue (Start.ps1 introuvable).' 'unexpected archive (Start.ps1 not found).') }
    $src = $start.DirectoryName
    $versionFile = Join-Path $src 'VERSION'
    $version = if (Test-Path -LiteralPath $versionFile) { (Get-Content -LiteralPath $versionFile -TotalCount 1).Trim() } else { '?' }

    # ------------------------------------------------------------ Copie (backups\ conservé)

    $Dest = [IO.Path]::GetFullPath($Dest.TrimEnd('\', '.'))
    if ((Split-Path $Dest -Leaf) -ne 'Shushwin') { Stop-Install ((L 'le dossier d''installation doit s''appeler Shushwin ({0}).' 'the install folder must be named Shushwin ({0}).') -f $Dest) }
    if (Test-Path -LiteralPath (Join-Path $Dest '.git')) { Stop-Install ((L '{0} est un dépôt git (copie de développement) : mets-le à jour avec git pull, pas avec l''installateur.' '{0} is a git repository (development copy): update it with git pull, not with the installer.') -f $Dest) }
    $update = Test-Path -LiteralPath (Join-Path $Dest 'Start.ps1')
    Write-Step $(if ($update) { (L 'Mise à jour de {0} en {1} (sauvegardes conservées)' 'Updating {0} to {1} (backups kept)') -f $Dest, $version } else { (L 'Installation de la version {1} dans {0}' 'Installing version {1} in {0}') -f $Dest, $version })
    if (Test-Path -LiteralPath $Dest) {
        Get-ChildItem -LiteralPath $Dest -Force | Where-Object { $_.Name -ne 'backups' } | Remove-Item -Recurse -Force
    }
    else { $null = New-Item -ItemType Directory -Path $Dest }
    Get-ChildItem -LiteralPath $src -Force | Copy-Item -Destination $Dest -Recurse -Force
    Get-ChildItem -LiteralPath $Dest -Recurse -File | Unblock-File
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------- Raccourci et lancement

if (-not $NoShortcut) {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Shushwin.lnk'
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = Join-Path $Dest 'Shushwin.cmd'
    $s.WorkingDirectory = $Dest
    $ico = Join-Path $Dest 'assets\shushwin.ico'
    $s.IconLocation = if (Test-Path -LiteralPath $ico) { "$ico,0" } else { "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe,0" }
    $s.Description = L 'Shushwin : Windows 11 silencieux et optimisé' 'Shushwin: Windows 11, quiet and optimized'
    $s.Save()
    Write-Step ((L 'Raccourci créé : {0}' 'Shortcut created: {0}') -f $lnk)
}

Write-Host ''
Write-Host ((L '  Shushwin {0} est prêt.' '  Shushwin {0} is ready.') -f $version) -ForegroundColor Green
Write-Host (L '  Mise à jour plus tard : Update.cmd dans le dossier d''installation.' '  To update later: Update.cmd in the install folder.') -ForegroundColor DarkGray
Write-Host ''

if (-not $NoLaunch) { Start-Process -FilePath (Join-Path $Dest 'Shushwin.cmd') -WorkingDirectory $Dest }
