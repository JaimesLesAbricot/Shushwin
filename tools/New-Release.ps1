<#
.SYNOPSIS
    Shushwin - publie une Release GitHub : tests, zip portable, étiquette vX.Y.Z, fichiers joints.

.DESCRIPTION
    1. Refuse si des changements ne sont pas commités ou poussés, ou si l'étiquette existe déjà.
    2. Lance Test.ps1 (arrêt au moindre échec).
    3. Construit dist\Shushwin.zip avec git archive (dossier Shushwin\ ; tools\ et fichiers git exclus).
    4. Crée la Release v<VERSION> avec Shushwin.zip, install.ps1 et get.ps1.
    Monter la version dans le fichier VERSION et commiter avant de relancer pour une nouvelle Release.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tools\New-Release.ps1 -Notes "Correctifs"
#>
[CmdletBinding()]
param([string]$Notes = '', [switch]$DryRun)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$gh = (Get-Command gh.exe -ErrorAction SilentlyContinue).Source
if (-not $gh) { $gh = "$env:ProgramFiles\GitHub CLI\gh.exe" }
if (-not (Test-Path -LiteralPath $gh)) { throw 'GitHub CLI (gh) introuvable.' }

Push-Location $root
try {
    $version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION invalide : « $version »" }
    $tag = "v$version"

    if (@(& git.exe status --porcelain).Count) { throw 'des changements ne sont pas commités.' }
    $null = & cmd.exe /c "git fetch -q origin >nul 2>&1"
    if ((& git.exe rev-parse HEAD) -ne (& git.exe rev-parse origin/main)) { throw 'main n''est pas à jour sur GitHub : pousse d''abord (git push).' }
    if (@(& git.exe tag --list $tag).Count) { throw "l'étiquette $tag existe déjà : monte la version dans VERSION." }

    Write-Host "  > Tests" -ForegroundColor Cyan
    & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Test.ps1') | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$LASTEXITCODE test(s) en échec : Release annulée." }

    $dist = Join-Path $root 'dist'
    $null = New-Item -ItemType Directory -Path $dist -Force
    $zip = Join-Path $dist 'Shushwin.zip'
    Remove-Item -LiteralPath $zip -ErrorAction SilentlyContinue
    Write-Host "  > Construction de $zip" -ForegroundColor Cyan
    & git.exe archive --format=zip --prefix=Shushwin/ -o $zip HEAD
    if ($LASTEXITCODE -ne 0) { throw 'git archive a échoué.' }
    Write-Host ("    {0} Ko" -f [Math]::Round((Get-Item $zip).Length / 1KB))

    if ($DryRun) { Write-Host "  Simulation : la Release $tag n'est pas créée." -ForegroundColor Yellow; return }

    if (-not $Notes) { $Notes = "Shushwin $version" }
    $body = @"
$Notes

**Installer ou mettre à jour** (dépôt public) :
``````powershell
irm https://github.com/JaimesLesAbricot/Shushwin/releases/latest/download/get.ps1 | iex
``````
**Portable** : télécharger ``Shushwin.zip``, l'extraire, double-clic sur ``Shushwin.cmd``.
"@
    $notesFile = Join-Path $dist 'notes.md'
    [IO.File]::WriteAllText($notesFile, $body, (New-Object Text.UTF8Encoding $false))
    Write-Host "  > Release $tag" -ForegroundColor Cyan
    $ErrorActionPreference = 'Continue'
    & $gh release create $tag $zip (Join-Path $root 'install.ps1') (Join-Path $root 'get.ps1') --repo JaimesLesAbricot/Shushwin --title "Shushwin $version" --notes-file $notesFile --target main
    if ($LASTEXITCODE -ne 0) { throw 'gh release create a échoué.' }
    $null = & cmd.exe /c "git fetch -q --tags origin >nul 2>&1"
}
finally { Pop-Location }
