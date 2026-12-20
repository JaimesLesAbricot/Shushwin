<#
.SYNOPSIS
    Shushwin : optimisation de Windows 11 par profils, avec simulation, sauvegarde et annulation.

.DESCRIPTION
    Sans paramètre : menu interactif.
    Exemples :
      .\Start.ps1 -Profil Complet -DryRun                 Simulation du profil Complet (usage enregistré, Jeu par défaut)
      .\Start.ps1 -Profil Prudent -Usage Bureau           Profil Prudent sans les réglages de jeu
      .\Start.ps1 -Profil Complet -Module PRIV,IA          Application des modules PRIV et IA du profil Complet
      .\Start.ps1 -Id PERF-01,UI-07 -DryRun                Simulation de deux réglages précis
      .\Start.ps1 -Report                                  Rapport système et garde-fous
      .\Start.ps1 -Apps -AppCategory Jeu -DryRun           Applis winget de la catégorie Jeu
      .\Start.ps1 -Rollback .\backups\20261219-153000      Annulation d'une exécution
      .\Start.ps1 -Check                                   État des optimisations : en place, défaites, jamais appliquées
      .\Start.ps1 -Purge -Keep 3 -DryRun                   Vieux journaux qui seraient supprimés (sans -DryRun : suppression)
#>
[CmdletBinding()]
param(
    [ValidateSet('Prudent', 'Complet', 'Safe', 'Full')]
    [string]$Profil,
    [ValidateSet('Jeu', 'Bureau', 'Gaming', 'Office')]
    [string]$Usage,
    [ValidateSet('fr', 'en')]
    [string]$Lang,
    [string[]]$Module,
    [string[]]$Id,
    [switch]$DryRun,
    [switch]$Report,
    [switch]$Apps,
    [string[]]$AppCategory,
    [string]$Rollback,
    [switch]$Yes,
    [switch]$NoDefaultUser,
    [switch]$NoRestorePoint,
    [switch]$FromMenu,
    [switch]$Check,
    [switch]$Purge,
    [ValidateRange(0, 1000)]
    [int]$Keep = 3,
    [switch]$Elevated
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$script:WOStartPath = $PSCommandPath
$script:BoundParams = @{} + $PSBoundParameters

# Les listes passées par « powershell -File » arrivent en une seule chaîne : on les redécoupe.
function Split-WOList([string[]]$List) { return @($List | ForEach-Object { $_ -split '[,; ]' } | Where-Object { $_ } | ForEach-Object { $_.Trim().ToUpper() }) }
$Module = Split-WOList $Module
$Id = Split-WOList $Id
$AppCategory = @($AppCategory | ForEach-Object { $_ -split ',' } | Where-Object { $_ } | ForEach-Object { $_.Trim() })

# ---------------------------------------------------------------- Relance (Windows PowerShell 5.1, administrateur)
# Le menu tourne sans droits dans la fenêtre courante ; seules les opérations qui modifient le PC
# (application, annulation, installation en ligne de commande) demandent l'accord administrateur.

function Get-WORelaunchArgs {
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    foreach ($kv in $script:BoundParams.GetEnumerator()) {
        if ($kv.Key -eq 'Elevated') { continue }
        $v = $kv.Value
        if ($v -is [switch]) { if ($v.IsPresent) { $list += "-$($kv.Key)" } }
        elseif ($v -is [array]) { if ($v.Count) { $list += "-$($kv.Key)"; $list += ('"' + ($v -join ',') + '"') } }
        else { $list += "-$($kv.Key)"; $list += "`"$v`"" }
    }
    $list += '-Elevated'
    return $list
}

$winPs = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$menuMode = -not ($Profil -or $Module.Count -or $Id.Count -or $Report -or $Apps -or $Rollback -or $Check -or $Purge)
$readOnly = $menuMode -or $DryRun -or $Report -or $Check -or $Purge

if ($PSVersionTable.PSEdition -ne 'Desktop') {
    Write-Host 'Shushwin doit tourner sous Windows PowerShell 5.1 : relance...' -ForegroundColor Yellow
    $verb = if ($isAdmin -or $readOnly) { 'Open' } else { 'RunAs' }
    Start-Process -FilePath $winPs -ArgumentList (Get-WORelaunchArgs) -Verb $verb
    exit
}
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host "Mode de langage restreint ($($ExecutionContext.SessionState.LanguageMode)) : Shushwin ne peut pas fonctionner ici." -ForegroundColor Red
    exit 1
}
if (-not $isAdmin -and -not $readOnly) {
    Write-Host 'Droits administrateur nécessaires : relance en administrateur...' -ForegroundColor Yellow
    try { Start-Process -FilePath $winPs -ArgumentList (Get-WORelaunchArgs) -Verb RunAs }
    catch { Write-Host 'Élévation refusée.' -ForegroundColor Red }
    exit
}

# ---------------------------------------------------------------- Chargement

# Ordre de chargement (Test.ps1 garde la même liste ; un test vérifie qu'aucun fichier de core\ n'est oublié).
# Common d'abord, puis la langue : certains textes des autres fichiers sont lus dès leur chargement.
. (Join-Path $root 'core\Common.ps1')
$script:WO.Root = $root
Import-WOLanguage $(if ($Lang) { $Lang } elseif ((Get-WOSettings).lang) { (Get-WOSettings).lang } else { Get-WODefaultLang })
foreach ($c in 'Style', 'Detect', 'Engine', 'Custom', 'Reports', 'Maintenance', 'Layout', 'Menu', 'Screens') {
    . (Join-Path $root "core\$c.ps1")
}

$script:WO.Yes = [bool]$Yes
$script:WO.NoDefaultUser = [bool]$NoDefaultUser
$script:WO.Interactive = [Environment]::UserInteractive -and -not $Yes

$null = Enable-WOVirtualTerminal
$script:WOVersion = try { (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim() } catch { '?' }
try { $Host.UI.RawUI.WindowTitle = "Shushwin $script:WOVersion" + $(if ($isAdmin) { (T ' (administrateur)') } else { '' }) } catch { }
$script:WOSys = Get-WOSystemInfo
# Usage : -Usage, sinon celui enregistré par le menu, sinon Jeu (comportement des versions précédentes).
$script:WOUsage = if ($Usage) { ConvertTo-WOUsage $Usage } elseif ((Get-WOSettings).usage) { ConvertTo-WOUsage (Get-WOSettings).usage } else { 'gaming' }

function Get-WOCatalog {
    $all = @()
    foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $root 'catalog') -Filter '*.json' | Sort-Object Name)) {
        $m = Read-WOJson $f.FullName
        foreach ($t in $m.tweaks) {
            $t | Add-Member -NotePropertyName module -NotePropertyValue $m.module -Force
            $t | Add-Member -NotePropertyName moduleTitle -NotePropertyValue (T $m.title) -Force
            # Le catalogue est écrit en français ; T traduit titre, note et libellés (clés dans lang\en.json).
            if ($script:WOLang -ne 'fr') {
                $t.title = T $t.title
                if ($t.note) { $t.note = T $t.note }
                foreach ($a in @($t.actions)) { if ($a.label) { $a.label = T $a.label } }
            }
            $all += $t
        }
    }
    return $all
}

function Select-WOTweaks {
    param($Catalog, [string]$ProfileName, [string[]]$Modules, [string[]]$Ids)
    $sel = $Catalog
    if ($Ids.Count) {
        $unknown = @($Ids | Where-Object { @($Catalog.id) -notcontains $_ })
        if ($unknown.Count) { Write-WOLog (T 'Réglages inconnus ignorés : {0}' $($unknown -join ', ')) WARN }
        return @($Catalog | Where-Object { $Ids -contains $_.id })
    }
    if (-not $ProfileName -and $Modules.Count) { $ProfileName = 'full' }
    if ($ProfileName) {
        $ids = Get-WOProfileIds $ProfileName
        $sel = @($sel | Where-Object { $ids -contains $_.id })
    }
    if ($Modules.Count) { $sel = @($sel | Where-Object { $Modules -contains $_.module }) }
    return @($sel)
}

function New-WOSession {
    param([string]$Kind)
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dir = Join-Path $root "backups\$stamp-$Kind"
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'registry') -Force
    $script:WO.BackupDir = $dir
    $script:WO.LogFile = Join-Path $dir 'journal.log'
    foreach ($k in @($script:WO.Stats.Keys)) { $script:WO.Stats[$k] = 0 }
    $script:WOFreed = [int64]0
    $script:WO.RebootNeeded = $false
}

function Show-WOStats {
    $s = $script:WO.Stats
    if ($script:WO.DryRun) {
        Write-WOLog ((T 'Bilan simulation : {0} changement(s) prévu(s), {1} déjà en place ou ignoré(s), {2} erreur(s), {3} refusé(s)') -f $s.Simulated, $s.Skipped, $s.Failed, $s.Refused) TITLE
    }
    else {
        Write-WOLog ((T 'Bilan : {0} appliqué(s), {1} déjà en place ou ignoré(s), {2} échec(s), {3} refusé(s)') -f $s.Applied, $s.Skipped, $s.Failed, $s.Refused) TITLE
        if ($script:WOFreed -gt 0) { Write-WOLog (T 'Place libérée par les nettoyages : {0}' $(Format-WOSize $script:WOFreed)) OK }
    }
    Write-WOLog (T 'Journal : {0}' $($script:WO.LogFile)) INFO
}

function Test-WOBlockingChecks {
    param($Checks)
    $blocking = @($Checks | Where-Object { $_.Status -eq 'KO' -and $_.Id -in 'ps51', 'langmode' })
    return ($blocking.Count -eq 0)
}

function Start-WORun {
    # -FromMenu : l'écran de bilan a déjà servi de confirmation et montré la machine ; affichage réduit.
    param([object[]]$Tweaks, [bool]$Simulate, [switch]$FromMenu)
    if ($Tweaks.Count -eq 0) { Write-Host (T '  Aucun réglage sélectionné.') -ForegroundColor Yellow; return }
    $script:WO.DryRun = $Simulate
    # Que des nettoyages : rien à annuler, donc ni point de restauration, ni sauvegarde, ni Rollback.ps1,
    # et un dossier « nettoyage » (journal seul) qui n'encombre pas l'écran d'annulation.
    $cleanOnly = -not @($Tweaks | Where-Object { -not (Test-WOCleanupTweak $_) }).Count
    New-WOSession $(if ($Simulate) { 'simulation' } elseif ($cleanOnly) { 'nettoyage' } else { 'application' })
    Write-WOLog (T 'Shushwin - {0}' $(Get-Date -Format 'yyyy-MM-dd HH:mm')) TITLE -FileOnly:$FromMenu
    Show-WOSystemSummary -FileOnly:$FromMenu
    Write-WOLog (T 'Garde-fous :') TITLE -FileOnly:$FromMenu
    $checks = Get-WOGuardChecks
    Show-WOGuardChecks $checks -Compact:$FromMenu
    if (-not (Test-WOBlockingChecks $checks)) { Write-WOLog (T 'Vérification bloquante en échec : arrêt.') ERR; return }

    if (-not $Simulate) {
        if (-not $script:WOSys.IsAdmin) { Write-WOLog (T 'Application impossible sans droits administrateur.') ERR; return }
        if (-not $FromMenu -and -not (Confirm-WO (T 'Appliquer {0} réglage(s) sur ce PC' $($Tweaks.Count)))) { Write-WOLog (T 'Annulé par l''utilisateur.') WARN; return }
    }
    if (-not $Simulate -and -not $cleanOnly) {
        if (-not $NoRestorePoint) {
            if (-not (New-WORestorePoint)) {
                if (-not (Confirm-WO (T 'Continuer sans point de restauration (la sauvegarde fine reste active)'))) { Write-WOLog (T 'Arrêt : pas de point de restauration.') WARN; return }
            }
        }
        Export-WORegistryBackup $Tweaks
        New-WORollbackScript
    }

    try { Invoke-WOTweaks $Tweaks }
    finally { Dismount-WODefaultHive }

    Show-WOStats
    if (-not $Simulate -and $cleanOnly) {
        if ($script:WO.Stats.Applied -gt 0) { Write-WOLog (T 'Nettoyage terminé : rien à annuler ni à redémarrer.') INFO }
    }
    elseif (-not $Simulate) {
        if ($script:WO.Stats.Applied -gt 0) {
            Write-WOLog (T 'Pour tout annuler : {0}' $(Join-Path $script:WO.BackupDir 'Rollback.ps1')) INFO
            Write-WOLog (T 'Déconnecte-toi ou redémarre pour que tous les réglages prennent effet.') WARN
        }
        else { Remove-Item -LiteralPath (Join-Path $script:WO.BackupDir 'Rollback.ps1') -ErrorAction SilentlyContinue }
        if ($script:WO.RebootNeeded) { Write-WOLog (T 'Un redémarrage est nécessaire.') WARN }
    }
}

function Invoke-WOElevated {
    # Lance Start.ps1 en administrateur dans une fenêtre à part et attend la fin. $true si elle a pu démarrer.
    param([string[]]$Arguments)
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script:WOStartPath`"") + $Arguments + @('-Usage', $script:WOUsage, '-Lang', $script:WOLang, '-Elevated')
    Write-Host ''
    Write-Host (T '  Windows va demander l''accord administrateur ; l''opération s''ouvre dans une fenêtre à part.') -ForegroundColor Yellow
    try {
        $null = Start-Process -FilePath $winPs -ArgumentList $list -Verb RunAs -Wait -PassThru
        return $true
    }
    catch {
        Write-Host (T '  Accord administrateur refusé : rien n''a été modifié.') -ForegroundColor Red
        return $false
    }
}

function Start-WOReport {
    # Collecte chaque rapport sous forme de lignes, puis les met en page par section, avec un bilan à la fin.
    # -Screen : appelé depuis le menu (l'en-tête est déjà affiché).
    param([switch]$Screen)
    $script:WO.DryRun = $true
    New-WOSession 'rapport'
    if (-not $Screen) { Write-WOLog (T 'Shushwin - rapport du {0}' $(Get-Date -Format 'yyyy-MM-dd HH:mm')) TITLE }
    else { Write-WOLog (T 'Shushwin - rapport du {0}' $(Get-Date -Format 'yyyy-MM-dd HH:mm')) TITLE -FileOnly }
    $plan = @(
        @{ Title = (T 'Machine'); Reports = @('ReportMachine') },
        @{ Title = $(if (Test-WOGaming) { (T 'Anti-triche et garde-fous') } else { (T 'Garde-fous') }); Reports = @('__guard') },
        @{ Title = (T 'Sécurité'); Reports = @('ReportSecurity') },
        @{ Title = (T 'Pilotes et BIOS'); Reports = @('ReportDrivers', 'ReportNvidiaLeftovers', 'ReportBios', 'ReportHags') },
        @{ Title = (T 'Stabilité · 30 derniers jours'); Reports = @('ReportStability') },
        @{ Title = (T 'Stockage'); Reports = @('ReportSsd', 'ReportLargeFolders') },
        @{ Title = (T 'Démarrage'); Reports = @('ReportStartup') },
        @{ Title = (T 'Réseau'); Reports = @('ReportNetwork', 'ReportVirtualAdapters') },
        @{ Title = (T 'Jeu'); Reports = @('ReportCs2Advice') }
    )
    if (-not (Test-WOGaming)) { $plan = @($plan | Where-Object { $_.Reports -notcontains 'ReportCs2Advice' }) }
    $guardLevel = @{ OK = 'OK'; WARN = 'WARN'; KO = 'ERR'; '?' = 'SKIP'; INFO = 'INFO' }
    $sections = @()
    Write-Host ''
    try {
        for ($i = 0; $i -lt $plan.Count; $i++) {
            Show-WOScanProgress $i $plan.Count ([pscustomobject]@{ id = (T 'Rapport'); title = $plan[$i].Title })
            $script:WOReportRows = New-Object System.Collections.ArrayList
            if ($script:WO.LogFile) { Add-Content -LiteralPath $script:WO.LogFile -Value ('{0} [TITLE] {1}' -f (Get-Date -Format 'HH:mm:ss'), $plan[$i].Title) -Encoding UTF8 }
            foreach ($n in $plan[$i].Reports) {
                if ($n -eq '__guard') {
                    foreach ($c in @(Get-WOGuardChecks)) {
                        $lvl = $guardLevel[[string]$c.Status]
                        if ($c.Id -eq 'admin') { $lvl = if ($script:WOSys.IsAdmin) { 'OK' } else { 'SKIP' } }
                        $detail = if ($c.Status -eq '?') { (T 'lisible seulement en admin') } else { $c.Detail }
                        Write-WOItem $c.Name $detail $lvl
                    }
                    continue
                }
                try { & $script:WOCustom[$n].Report $null }
                catch { Write-WOItem $n (T 'erreur : {0}' $($_.Exception.Message)) WARN }
            }
            $sections += [pscustomobject]@{ Title = $plan[$i].Title; Rows = @($script:WOReportRows) }
        }
    }
    finally {
        $script:WOReportRows = $null
        Show-WOScanProgress -Done
    }

    $labelW = [Math]::Min(32, (@($sections | ForEach-Object { $_.Rows } | Where-Object { -not $_.Sub } | ForEach-Object { $_.Label.Length }) | Measure-Object -Maximum).Maximum)
    foreach ($sec in $sections) { Write-WOReportSection $sec.Title $sec.Rows $labelW }

    # Bilan : tous les points à surveiller regroupés, visibles sans remonter.
    $alerts = @(foreach ($sec in $sections) { foreach ($r in $sec.Rows) { if ($r.Level -in 'WARN', 'ERR') { [pscustomobject]@{ Section = $sec.Title; Row = $r } } } })
    Write-WOSection (T 'Bilan')
    Write-Host ''
    if ($alerts.Count) {
        Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ((T '{0} point(s) à surveiller') -f $alerts.Count) 'warn!'))
        Write-Host ''
        $w = Get-WOWidth
        foreach ($al in $alerts) {
            $txt = '{0} · {1}' -f $al.Row.Label, $al.Row.Value
            Write-Host ('     ' + (Ink '• ' 'warn') + (Ink (Format-WOFit $txt ($w - 40)) 'text') + (Ink ('  ' + $al.Section) 'faint'))
        }
    }
    else { Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink (T 'Rien à signaler : tout est en ordre.') 'ok')) }
    Write-Host ''
    Write-Host ('  ' + (Ink (T 'Journal  ') 'faint') + (Ink $script:WO.LogFile 'dim'))
    # Copie HTML du rapport, à ouvrir dans le navigateur ou à garder (fichier local, rien n'est envoyé).
    $html = Join-Path (Split-Path $script:WO.LogFile -Parent) 'rapport.html'
    try {
        Export-WOReportHtml $sections $alerts $html
        Write-Host ('  ' + (Ink (T 'HTML     ') 'faint') + (Ink $html 'dim'))
        $script:WOLastReportHtml = $html
    }
    catch { Write-WOLog (T 'Rapport HTML impossible : {0}' $($_.Exception.Message)) WARN }
}

function Start-WOCheck {
    # Vérification en ligne de commande (lecture seule) ; le menu a son propre écran (touche V).
    $script:WO.DryRun = $true
    New-WOSession 'verification'
    Write-WOLog (T 'Shushwin - vérification du {0}' $(Get-Date -Format 'yyyy-MM-dd HH:mm')) TITLE
    $catalog = @(Get-WOCatalog)
    $watched = @(Get-WOWatchedIds)
    $statuses = @(Get-WOStatusScan (Get-WOCheckTweaks $catalog $watched))
    $cleanups = @(Get-WOStatusScan (Get-WOCleanupTweaks $catalog $watched))
    $r = Save-WOCheckResult $statuses $cleanups
    $p = Split-WOCheckStatuses $statuses $r $cleanups
    $c = Get-WOCounts $statuses
    Write-WOLog ((T '{0} en place, {1} à faire, {2} à lire en admin, {3} non concernés') -f $c.done, $c.todo, $c.unknown, $c.skip) INFO
    if ($r.First) { Write-WOLog (T 'Première vérification : référence enregistrée. Les suivantes signaleront ce qui aura été défait.') INFO }
    foreach ($st in $p.Drift) { Write-WOLog (T '  défait : {0}  {1}' $($st.Tweak.id) $($st.Tweak.title)) WARN }
    foreach ($st in $p.Todo) { Write-WOLog (T '  pas encore appliqué : {0}  {1}' $($st.Tweak.id) $($st.Tweak.title)) SIM }
    foreach ($st in $p.Unread) {
        $why = if ($r.Baseline -contains $st.Tweak.id) { (T 'en place au dernier contrôle admin') } else { (T 'jamais lu en admin') }
        Write-WOLog (T '  à lire en admin ({0}) : {1}  {2}' $why $($st.Tweak.id) $($st.Tweak.title)) SKIP
    }
    foreach ($st in $p.Cleanups) { Write-WOLog (T '  nettoyage possible ({0}) : {1}  {2}' $(Get-WOCleanupGain $st) $($st.Tweak.id) $($st.Tweak.title)) INFO }
    if ($r.Drift.Count) { Write-WOLog ((T 'Pour réappliquer : .\Start.ps1 -Id {0}') -f ($r.Drift -join ',')) INFO }
    if ($p.Cleanups.Count) { Write-WOLog ((T 'Pour nettoyer : .\Start.ps1 -Id {0}') -f (($p.Cleanups | ForEach-Object { $_.Tweak.id }) -join ',')) INFO }
    Write-WOLog (T 'Journal : {0}' $($script:WO.LogFile)) INFO
}

function Start-WOApps {
    param([string[]]$Categories, [bool]$Simulate)
    $script:WO.DryRun = $Simulate
    New-WOSession $(if ($Simulate) { 'apps-simulation' } else { 'apps' })
    $cfg = Read-WOApps
    $cats = @($cfg.categories | Where-Object { $Categories.Count -eq 0 -or $Categories -contains $_.key -or $Categories -contains $_.name })
    Write-WOLog ((T 'Applications winget : {0}') -f $(if ($Simulate) { (T 'vérification, rien n''est installé') } else { (T 'installation') })) TITLE
    foreach ($c in $cats) {
        Write-WOLog $c.name STEP
        foreach ($app in $c.apps) {
            try {
                if ((Invoke-WOWinget @('list', '--id', $app.id, '-e')) -eq 0) {
                    Write-WOLog (T '  déjà installé : {0}' $($app.name)) SKIP; $script:WO.Stats.Skipped++; continue
                }
                if ($Simulate) { Write-WOLog (T '  installerait : {0} ({1})' $($app.name) $($app.id)) SIM; $script:WO.Stats.Simulated++; continue }
                Write-WOLog (T '  installation : {0}...' $($app.name)) INFO
                $code = Invoke-WOWinget @('install', '--id', $app.id, '-e', '--silent', '--accept-package-agreements')
                if ($code -eq 0) { Write-WOLog (T '  installé : {0}' $($app.name)) OK; $script:WO.Stats.Applied++ }
                else { Write-WOLog (T '  échec : {0} (winget code {1})' $($app.name) $code) ERR; $script:WO.Stats.Failed++ }
            }
            catch { Write-WOLog (T '  échec : {0} : {1}' $($app.name) $($_.Exception.Message)) ERR; $script:WO.Stats.Failed++ }
        }
    }
    foreach ($x in $cfg.excluded) { Write-WOLog (T '  exclu volontairement : {0} ({1})' $($x.name) $($x.reason)) SKIP }
    Show-WOStats
}

function Start-WORollbackSession {
    param([string]$Dir)
    $Dir = (Resolve-Path -LiteralPath $Dir).Path
    $script:WO.DryRun = $false
    $script:WO.BackupDir = $Dir
    $script:WO.LogFile = Join-Path $Dir 'annulation.log'
    if (-not (Confirm-WO (T 'Annuler les modifications enregistrées dans {0}' $Dir))) { return }
    Invoke-WORollback $Dir
    Write-WOLog ((T 'Bilan annulation : {0} restauré(s), {1} échec(s)') -f $script:WO.Stats.Applied, $script:WO.Stats.Failed) TITLE
    Write-WOLog (T 'Redémarre pour terminer l''annulation.') WARN
}

function Start-WOPurge {
    # Purge des vieux journaux en ligne de commande (pas de dossier de session : rien à journaliser).
    param([int]$KeepCount, [bool]$Simulate)
    $plan = @(Get-WOPurgePlan @(Get-WOBackupInventory) $KeepCount)
    $size = Format-WOSize ([int64](($plan | Measure-Object Size -Sum).Sum))
    if (-not $plan.Count) { Write-Host (T '  Rien à purger (les {0} plus récents de chaque type sont gardés).' $KeepCount); return }
    foreach ($p in $plan) { Write-Host ('  {0}  {1}' -f $(if ($Simulate) { 'supprimerait' } else { (T 'supprime   ') }), $p.Name) }
    if ($Simulate) { Write-Host (T '  Simulation : {0} dossier(s), {1}. Applications et installations jamais supprimées.' $($plan.Count) $size); return }
    if (-not (Confirm-WO (T 'Supprimer {0} dossier(s) de journaux ({1})' $($plan.Count) $size))) { return }
    $r = Invoke-WOPurge $plan
    Write-Host ((T '  {0} dossier(s) supprimé(s), {1} libéré(s), {2} échec(s).') -f $r.Removed, (Format-WOSize $r.Freed), $r.Failed)
}

# ---------------------------------------------------------------- Point d'entrée

try {
    if ($Check) { Start-WOCheck }
    elseif ($Purge) { Start-WOPurge $Keep ([bool]$DryRun) }
    elseif ($Rollback) { Start-WORollbackSession $Rollback }
    elseif ($Report) { Start-WOReport }
    elseif ($Apps) { Start-WOApps $AppCategory ([bool]$DryRun) }
    elseif (-not $menuMode) {
        $selected = Select-WOTweaks (Get-WOCatalog) $Profil $Module $Id
        Start-WORun $selected ([bool]$DryRun) -FromMenu:$FromMenu
    }
    else {
        Start-WOMenu
        if ($script:WORestartMenu) {
            # Touche L : même lancement, langue lue dans settings.json.
            $p = @{} + $script:BoundParams; $p.Remove('Lang')
            & $script:WOStartPath @p
        }
    }
}
catch {
    Write-Host (T 'Erreur inattendue : {0}' $_.Exception.Message) -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
}
finally {
    if (Get-Command Dismount-WODefaultHive -ErrorAction SilentlyContinue) { Dismount-WODefaultHive }
    if ($Elevated -and -not $menuMode) { Write-Host ''; $null = Read-Host (T '  Terminé. Entrée pour fermer cette fenêtre et revenir au menu') }
}
