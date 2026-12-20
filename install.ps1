# WinOptimize - installation et mise à jour depuis le dépôt GitHub (privé).
# Installe dans %LOCALAPPDATA%\WinOptimize, garde le dossier backups\ lors d'une mise à jour,
# crée un raccourci sur le Bureau et lance le menu. Aucun droit administrateur requis
# (sauf l'installation de GitHub CLI si elle manque, faite par winget).
#
# Première installation : voir README.md (commande en une ligne).
# Mise à jour : double-clic sur Update.cmd dans le dossier d'installation, ou relancer ce script.

[CmdletBinding()]
param(
    [string]$Owner = 'JaimesLesAbricot',
    [string]$Repo = 'WinOptimize',
    [string]$Branch = 'main',
    [string]$Dest = (Join-Path $env:LOCALAPPDATA 'WinOptimize'),
    [switch]$NoShortcut,
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Write-Step([string]$Text) { Write-Host "  > $Text" -ForegroundColor Cyan }
function Stop-Install([string]$Text) {
    Write-Host ''
    Write-Host "  Échec : $Text" -ForegroundColor Red
    Write-Host ''
    if ($Host.Name -eq 'ConsoleHost') { Write-Host '  Appuie sur une touche pour fermer.'; $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') }
    exit 1
}

Write-Host ''
Write-Host '  WinOptimize - installation' -ForegroundColor Magenta
Write-Host ''

# ---------------------------------------------------------------- GitHub CLI

function Find-Gh {
    $c = Get-Command gh.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    foreach ($p in @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

$gh = Find-Gh
if (-not $gh) {
    Write-Step 'GitHub CLI absent : installation avec winget (Windows peut demander l''accord administrateur)'
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { Stop-Install 'winget est introuvable. Installe « App Installer » depuis le Microsoft Store, puis relance.' }
    & winget.exe install --id GitHub.cli -e --source winget --accept-source-agreements --accept-package-agreements
    $gh = Find-Gh
    if (-not $gh) { Stop-Install 'GitHub CLI ne s''est pas installé.' }
}

# Sous PowerShell 5.1, rediriger la sortie d'erreur d'un exécutable avec $ErrorActionPreference = Stop
# lève une erreur : on passe par cmd pour tester la connexion sans rien afficher.
$null = & cmd.exe /c "`"$gh`" auth status --hostname github.com >nul 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Step 'Connexion à GitHub : un code s''affiche, le navigateur s''ouvre, colle le code et valide'
    & $gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) { Stop-Install 'connexion à GitHub annulée ou refusée.' }
}
$token = (& $gh auth token --hostname github.com | Out-String).Trim()
if (-not $token) { Stop-Install 'impossible de lire le jeton GitHub (gh auth token).' }
$headers = @{ Authorization = "Bearer $token"; 'User-Agent' = 'WinOptimize-install'; Accept = 'application/vnd.github+json' }

# ---------------------------------------------------------------- Téléchargement

$work = Join-Path $env:TEMP ('WinOptimize-install-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $work
try {
    Write-Step "Téléchargement de $Owner/$Repo ($Branch)"
    $zip = Join-Path $work 'repo.zip'
    try { Invoke-WebRequest -UseBasicParsing -Uri "https://api.github.com/repos/$Owner/$Repo/zipball/$Branch" -Headers $headers -OutFile $zip }
    catch { Stop-Install "téléchargement impossible ($($_.Exception.Message)). Vérifie que ce compte GitHub a accès au dépôt $Owner/$Repo." }

    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $work 'x') -Force
    $src = @(Get-ChildItem -LiteralPath (Join-Path $work 'x') -Directory)
    if ($src.Count -ne 1 -or -not (Test-Path -LiteralPath (Join-Path $src[0].FullName 'Start.ps1'))) { Stop-Install 'archive inattendue (Start.ps1 introuvable).' }
    $src = $src[0].FullName
    $commit = ($src -split '-')[-1]
    if ($commit.Length -gt 7) { $commit = $commit.Substring(0, 7) }

    # ------------------------------------------------------------ Copie (backups\ conservé)

    $Dest = [IO.Path]::GetFullPath($Dest.TrimEnd('\', '.') )
    if ((Split-Path $Dest -Leaf) -ne 'WinOptimize') { Stop-Install "le dossier d'installation doit s'appeler WinOptimize ($Dest)." }
    if (Test-Path -LiteralPath (Join-Path $Dest '.git')) { Stop-Install "$Dest est un dépôt git (copie de développement) : mets-le à jour avec git pull, pas avec l'installateur." }
    $update = Test-Path -LiteralPath (Join-Path $Dest 'Start.ps1')
    Write-Step $(if ($update) { "Mise à jour de $Dest (sauvegardes conservées)" } else { "Installation dans $Dest" })
    if (Test-Path -LiteralPath $Dest) {
        Get-ChildItem -LiteralPath $Dest -Force | Where-Object { $_.Name -ne 'backups' } | Remove-Item -Recurse -Force
    }
    else { $null = New-Item -ItemType Directory -Path $Dest }
    Get-ChildItem -LiteralPath $src -Force | Copy-Item -Destination $Dest -Recurse -Force
    Get-ChildItem -LiteralPath $Dest -Recurse -File | Unblock-File
    Set-Content -LiteralPath (Join-Path $Dest 'version.txt') -Value ("$Owner/$Repo $Branch $commit " + (Get-Date -Format 'yyyy-MM-dd HH:mm')) -Encoding ASCII
}
finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------- Raccourci et lancement

if (-not $NoShortcut) {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'WinOptimize.lnk'
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = Join-Path $Dest 'WinOptimize.cmd'
    $s.WorkingDirectory = $Dest
    $s.IconLocation = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe,0"
    $s.Description = 'WinOptimize : optimisation de Windows 11'
    $s.Save()
    Write-Step "Raccourci créé : $lnk"
}

Write-Host ''
Write-Host "  WinOptimize est prêt (version $commit)." -ForegroundColor Green
Write-Host '  Mise à jour plus tard : Update.cmd dans le dossier d''installation.' -ForegroundColor DarkGray
Write-Host ''

if (-not $NoLaunch) { Start-Process -FilePath (Join-Path $Dest 'WinOptimize.cmd') -WorkingDirectory $Dest }
