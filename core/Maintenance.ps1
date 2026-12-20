# Shushwin - vérification de l'état des optimisations (touche V, -Check) et purge des sauvegardes (touche 7, -Purge).

# ================================================================ Vérification de l'état des optimisations

function Read-WOCheckState {
    $f = Join-Path $script:WO.Root 'backups\verification.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return (Read-WOJson $f) } catch { return $null }
}

function Test-WOReportTweak {
    # Rapport seul : rien à mettre en place, donc rien à vérifier.
    param($Tweak)
    $acts = @($Tweak.actions)
    return ($acts.Count -gt 0 -and -not @($acts | Where-Object { $_.type -ne 'report' }).Count)
}

function Test-WOCleanupTweak {
    # Nettoyage : scripts sans état à restaurer (fichiers supprimés). Il « revient » à chaque passage,
    # il n'a donc pas sa place dans la référence de la vérification. CLEAN-10 (stockage réservé), réversible,
    # est un vrai réglage et reste vérifié.
    param($Tweak)
    $acts = @($Tweak.actions)
    if (-not $acts.Count) { return $false }
    foreach ($a in $acts) {
        if ($a.type -ne 'script') { return $false }
        $h = $script:WOCustom[$a.name]
        if (-not $h -or $h.Restore -or $h.Report) { return $false }
    }
    return $true
}

function Get-WOWatchedIds {
    # Réglages suivis : ceux des profils et ceux déjà appliqués, hors réglages annulés volontairement
    # (présents seulement dans des applications annulées).
    $sessions = @(Get-WOSessions)
    $active = @($sessions | Where-Object { -not $_.RolledBack } | ForEach-Object { $_.Tweaks })
    $rolled = @($sessions | Where-Object { $_.RolledBack } | ForEach-Object { $_.Tweaks } | Where-Object { $active -notcontains $_ })
    # Profils de l'usage choisi (Jeu ou Bureautique) : un PC de bureau ne se voit pas reprocher les réglages de jeu.
    $watched = @(@(Get-WOProfileIds 'full') + @(Get-WOProfileIds 'safe') + $active | Sort-Object -Unique)
    return @($watched | Where-Object { $rolled -notcontains $_ })
}

function Get-WOCheckTweaks {
    # Réglages à vérifier : les réglages suivis, hors rapports et hors nettoyages (voir Get-WOCleanupTweaks).
    param($Catalog, [string[]]$Watched = @(Get-WOWatchedIds))
    return @($Catalog | Where-Object { $Watched -contains $_.id -and -not (Test-WOReportTweak $_) -and -not (Test-WOCleanupTweak $_) })
}

function Get-WOCleanupTweaks {
    # Nettoyages suivis, proposés à part sur l'écran de vérification.
    param($Catalog, [string[]]$Watched = @(Get-WOWatchedIds))
    return @($Catalog | Where-Object { $Watched -contains $_.id -and (Test-WOCleanupTweak $_) })
}

function Get-WOCleanupGain {
    # Ce que rapporterait un nettoyage, d'après l'analyse : place libérée, versions retirées, ou rien de mesurable.
    param($Status)
    if ($Status.State -eq 'unknown') { return (T 'à lire en admin') }
    if ($Status.Size -gt 0) { return ('≈ ' + (Format-WOSize $Status.Size)) }
    if ($Status.Items -gt 0) { return ((T '{0} élément(s)') -f $Status.Items) }
    return (T 'à lancer')
}

function Save-WOCheckResult {
    # Référence = réglages déjà vus en place lors d'une vérification. Un réglage de la référence
    # qui n'est plus en place a été défait (mise à jour de Windows, logiciel, changement manuel).
    # Un réglage illisible (sans admin) n'est ni retiré de la référence ni compté comme défait.
    # Cleanups : nettoyages au gain mesuré (place ou éléments), pour la ligne de l'accueil.
    param([object[]]$Statuses, [object[]]$Cleanups = @())
    $old = Read-WOCheckState
    $ids = @($Statuses | ForEach-Object { $_.Tweak.id })
    $done = @($Statuses | Where-Object { $_.State -eq 'done' } | ForEach-Object { $_.Tweak.id })
    $todo = @($Statuses | Where-Object { $_.State -eq 'todo' } | ForEach-Object { $_.Tweak.id })
    $oldBase = if ($old) { @($old.baseline | Where-Object { $ids -contains $_ }) } else { @() }
    $baseline = @($oldBase + $done | Sort-Object -Unique)
    $drift = @($baseline | Where-Object { $todo -contains $_ })
    $gain = @($Cleanups | Where-Object { $_.State -eq 'todo' -and ($_.Size -gt 0 -or $_.Items -gt 0) })
    $bytes = [int64](($gain | Measure-Object Size -Sum).Sum)
    Save-WOJson -Object ([ordered]@{ checked = (Get-Date -Format s); baseline = @($baseline); drift = @($drift); cleanups = $gain.Count; cleanupBytes = $bytes }) `
        -Path (Join-Path $script:WO.Root 'backups\verification.json')
    return [pscustomobject]@{ First = (-not $old); Previous = $(if ($old) { $old.checked } else { $null }); Drift = $drift; Baseline = $baseline }
}

function Split-WOCheckStatuses {
    # Range le résultat d'une vérification dans les sections de l'écran V (et de -Check).
    param([object[]]$Statuses, $Result, [object[]]$Cleanups = @())
    $drift = @($Statuses | Where-Object { $Result.Drift -contains $_.Tweak.id })
    $todo = @($Statuses | Where-Object { $_.State -eq 'todo' -and $Result.Drift -notcontains $_.Tweak.id })
    $unread = @($Statuses | Where-Object { $_.State -eq 'unknown' })
    return [pscustomobject]@{
        Drift    = $drift
        Todo     = $todo
        # Illisibles sans admin : ceux déjà vus en place ne sont pas à refaire, les autres peut-être.
        Unread   = $unread
        UnreadNew = @($unread | Where-Object { $Result.Baseline -notcontains $_.Tweak.id })
        Cleanups = @($Cleanups | Where-Object { $_.State -in 'todo', 'unknown' })
        CleanOk  = @($Cleanups | Where-Object { $_.State -eq 'done' })
    }
}

# ================================================================ Sauvegardes : inventaire et purge

# Seuls ces types de dossiers peuvent être purgés : ce sont des journaux (un nettoyage ne s'annule pas).
# Les dossiers « application » (état d'origine, Rollback.ps1, réglages annulés lus par la vérification)
# et « apps » (installations winget) ne sont jamais supprimés.
$script:WOPurgeableKinds = @('simulation', 'rapport', 'verification', 'apps-simulation', 'nettoyage')
$script:WOBackupKindLabels = [ordered]@{
    'application'     = (T 'Applications (annulables)')
    'apps'            = (T 'Installations winget')
    'simulation'      = (T 'Simulations')
    'apps-simulation' = (T 'Simulations winget')
    'rapport'         = (T 'Rapports')
    'verification'    = (T 'Vérifications')
    'nettoyage'       = (T 'Nettoyages')
}

function Get-WOBackupInventory {
    # Dossiers de session de backups\ (aaaammjj-hhmmss-type), les plus récents d'abord. Les fichiers
    # posés directement dans backups\ (verification.json) ne font pas partie de l'inventaire.
    param([string]$Root = (Join-Path $script:WO.Root 'backups'))
    if (-not (Test-Path -LiteralPath $Root)) { return @() }
    $list = @()
    foreach ($d in (Get-ChildItem -LiteralPath $Root -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
        if ($d.Name -notmatch '^(\d{8}-\d{6})-(.+)$') { continue }
        $date = [datetime]::MinValue
        if (-not [datetime]::TryParseExact($Matches[1], 'yyyyMMdd-HHmmss', $null, 'None', [ref]$date)) { continue }
        $size = (Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        $list += [pscustomobject]@{
            Name      = $d.Name
            Path      = $d.FullName
            Date      = $date
            Kind      = $Matches[2]
            Size      = [int64]$size
            Purgeable = ($script:WOPurgeableKinds -contains $Matches[2])
        }
    }
    return $list
}

function Get-WOPurgePlan {
    # Dossiers à supprimer : pour chaque type purgeable, tout sauf les $Keep plus récents.
    param([object[]]$Inventory, [int]$Keep = 3)
    if ($Keep -lt 0) { $Keep = 0 }
    $plan = @()
    foreach ($g in (@($Inventory) | Where-Object { $_.Purgeable } | Group-Object Kind)) {
        $plan += @($g.Group | Sort-Object Date -Descending | Select-Object -Skip $Keep)
    }
    return @($plan | Sort-Object Date)
}

function Invoke-WOPurge {
    # Supprime les dossiers du plan, après avoir revérifié chacun (nom, type, emplacement).
    param([object[]]$Plan, [string]$Root = (Join-Path $script:WO.Root 'backups'))
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $r = [pscustomobject]@{ Removed = 0; Freed = [int64]0; Failed = 0 }
    foreach ($p in @($Plan)) {
        $full = [IO.Path]::GetFullPath($p.Path)
        $ok = $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase) -and
              ((Split-Path $full -Parent).TrimEnd('\') + '\') -ieq $rootFull -and
              (Split-Path $full -Leaf) -match '^\d{8}-\d{6}-(.+)$' -and
              ($script:WOPurgeableKinds -contains $Matches[1])
        if (-not $ok) { $r.Failed++; continue }
        try {
            Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction Stop
            $r.Removed++
            $r.Freed += $p.Size
        }
        catch { $r.Failed++ }
    }
    return $r
}
