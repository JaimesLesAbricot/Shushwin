# Shushwin - vérification de l'état des optimisations (touche V, -Check) et purge des sauvegardes (touche 7, -Purge).

# ================================================================ Vérification de l'état des optimisations

function Read-WOCheckState {
    $f = Join-Path $script:WO.Root 'backups\verification.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return (Read-WOJson $f) } catch { return $null }
}

function Get-WOCheckTweaks {
    # Réglages à vérifier : ceux des profils et ceux déjà appliqués, hors nettoyage (qui se refait toujours)
    # et hors réglages annulés volontairement (présents seulement dans des applications annulées).
    param($Catalog)
    $sessions = @(Get-WOSessions)
    $active = @($sessions | Where-Object { -not $_.RolledBack } | ForEach-Object { $_.Tweaks })
    $rolled = @($sessions | Where-Object { $_.RolledBack } | ForEach-Object { $_.Tweaks } | Where-Object { $active -notcontains $_ })
    $watched = @(@(Get-WOProfileIds 'Complet') + @(Get-WOProfileIds 'Prudent') + $active | Sort-Object -Unique)
    return @($Catalog | Where-Object { $_.module -ne 'CLEAN' -and $watched -contains $_.id -and $rolled -notcontains $_.id })
}

function Save-WOCheckResult {
    # Référence = réglages déjà vus en place lors d'une vérification. Un réglage de la référence
    # qui n'est plus en place a été défait (mise à jour de Windows, logiciel, changement manuel).
    param([object[]]$Statuses)
    $old = Read-WOCheckState
    $ids = @($Statuses | ForEach-Object { $_.Tweak.id })
    $done = @($Statuses | Where-Object { $_.State -eq 'done' } | ForEach-Object { $_.Tweak.id })
    $todo = @($Statuses | Where-Object { $_.State -eq 'todo' } | ForEach-Object { $_.Tweak.id })
    $oldBase = if ($old) { @($old.baseline | Where-Object { $ids -contains $_ }) } else { @() }
    $baseline = @($oldBase + $done | Sort-Object -Unique)
    $drift = @($baseline | Where-Object { $todo -contains $_ })
    Save-WOJson -Object ([ordered]@{ checked = (Get-Date -Format s); baseline = @($baseline); drift = @($drift) }) `
        -Path (Join-Path $script:WO.Root 'backups\verification.json')
    return [pscustomobject]@{ First = (-not $old); Previous = $(if ($old) { $old.checked } else { $null }); Drift = $drift }
}

# ================================================================ Sauvegardes : inventaire et purge

# Seuls ces types de dossiers peuvent être purgés : ce sont des journaux en lecture seule.
# Les dossiers « application » (état d'origine, Rollback.ps1, réglages annulés lus par la vérification)
# et « apps » (installations winget) ne sont jamais supprimés.
$script:WOPurgeableKinds = @('simulation', 'rapport', 'verification', 'apps-simulation')
$script:WOBackupKindLabels = [ordered]@{
    'application'     = 'Applications (annulables)'
    'apps'            = 'Installations winget'
    'simulation'      = 'Simulations'
    'apps-simulation' = 'Simulations winget'
    'rapport'         = 'Rapports'
    'verification'    = 'Vérifications'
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
