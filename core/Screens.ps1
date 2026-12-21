# Shushwin - écrans du menu : bilan avant application, vérification, choix libre, applications, annulation.

# ---------------------------------------------------------------- Bilan avant application

function Write-WOGauge {
    param([object[]]$Statuses)
    $w = Get-WOWidth
    $c = Get-WOCounts $Statuses
    Write-Host ''
    Write-Host ('  ' + (Get-WOBar @($c.done, $c.todo, $c.unknown, $c.skip, $c.info) @('ok', 'todo', 'warn', 'faint', 'dim') $w '█' '░'))
    Write-Host ''
    # Seuls les compteurs non nuls sont légendés (en place et à faire restent toujours affichés).
    $legend = @(@('ok', $c.done, (T 'en place')), @('todo', $c.todo, (T 'à faire')), @('warn', $c.unknown, (T 'à lire en admin')), @('faint', $c.skip, (T 'non concernés')), @('dim', $c.info, (T 'lecture seule')))
    $line = ''
    foreach ($l in $legend) {
        if (-not $l[1] -and $l[2] -notin (T 'en place'), (T 'à faire')) { continue }
        $line += (Ink '● ' $l[0]) + (Ink ([string]$l[1]) 'text!') + ' ' + (Ink $l[2] 'dim') + '      '
    }
    Write-Host ('  ' + $line)
}

function Write-WOTweakLine {
    param($Status)
    $t = $Status.Tweak
    $w = Get-WOWidth
    $detail = if (Test-WOCleanupTweak $t) { Get-WOCleanupGain $Status }
              elseif ($Status.State -eq 'unknown') { (T 'à lire en admin') } elseif ($Status.Pending -eq 1) { (T '1 changement') } else { (T '{0} changements' $Status.Pending) }
    # Colonne de détail de largeur fixe pour toutes les lignes (pastilles alignées), assez large pour
    # « à lire en admin » dans la langue affichée (« admin read needed » en anglais) : jamais de débordement.
    $detailW = [Math]::Max(14, (T 'à lire en admin').Length)
    $titleW = $w - 2 - 10 - 10 - $detailW
    $pill = Ink (' ' + (T $t.risk).ToUpper()).PadRight(8) 'ink!' $script:WORiskInk[$t.risk]
    Write-Host ('  ' + (Ink '◆ ' 'todo') + (Ink $t.id.PadRight(10) 'todo!') + (Ink (Format-WOFit $t.title $titleW) 'text') + $pill + '  ' + (Ink $detail $(if ($Status.State -eq 'unknown') { 'warn' } else { 'dim' })))
    if ($t.note) { Write-Host ('              ' + (Ink '└ ' 'faint') + (Ink (Format-WOFit $t.note ($w - 16)).TrimEnd() 'dim')) }
}

function Invoke-WOPlan {
    # Montre où en est chaque réglage choisi, puis applique seulement ce qui reste. $true si appliqué.
    param([string]$Title, [object[]]$Statuses)
    while ($true) {
        $todo = @($Statuses | Where-Object { $_.State -in 'todo', 'unknown' })
        $skip = @($Statuses | Where-Object { $_.State -eq 'skip' })
        $refused = @($Statuses | Where-Object { $_.State -eq 'refused' })
        $unknown = @($todo | Where-Object { $_.State -eq 'unknown' })
        $w = Get-WOWidth

        Write-WOTitle $Title ((T '{0} réglage(s)') -f $Statuses.Count)
        Write-WOGauge $Statuses

        if ($todo.Count) {
            Write-WOSection (T 'À faire') ([string]$todo.Count)
            foreach ($st in $todo) { Write-WOTweakLine $st }
            if ($unknown.Count -and -not $script:WOSys.IsAdmin) {
                Write-Host ''
                $lines = (Split-WOWrap ((T '{0} élément(s) « à lire en admin » : Windows ne les laisse pas lire sans droits ; contrôlés à l''application, sautés si déjà en place.') -f $unknown.Count) ($w - 2))
                for ($j = 0; $j -lt $lines.Count; $j++) { Write-Host ('  ' + $(if ($j) { '  ' } else { (Ink '▲ ' 'warn') }) + (Ink $lines[$j] 'dim')) }
            }
        }
        else {
            Write-Host ''
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink (T 'Tout est déjà en place : rien à appliquer.') 'ok'))
        }
        if ($skip.Count) {
            Write-WOSection (T 'Non concernés par ce PC') ([string]$skip.Count)
            foreach ($st in $skip) { Write-WORow @('○ ', 'faint', $st.Tweak.id.PadRight(10), 'dim', (Format-WOFit $st.Tweak.title ($w - 50)), 'dim', $st.Reason, 'faint') $w }
        }
        if ($refused.Count) {
            Write-WOSection (T 'Bloqués par les garde-fous') ([string]$refused.Count)
            foreach ($st in $refused) { Write-WORow @('■ ', 'err', $st.Tweak.id.PadRight(10), 'err', $st.Tweak.title, 'dim') $w }
        }

        Write-WOSection (T 'Actions')
        $keys = @('R')
        if ($todo.Count) {
            $admin = if ($script:WOSys.IsAdmin) { '' } else { (T ' · accord admin') }
            Write-WOAction 'A' ((T 'Appliquer ({0})') -f $todo.Count) ((T 'sauvegarde + point de restauration avant{0}') -f $admin) 'pink'
            Write-WOAction 'S' (T 'Simuler') (T 'voir chaque changement, sans rien modifier') 'cyan'
            $keys = @('A', 'S', 'R')
        }
        Write-WOAction 'R' (T 'Retour') '' 'faint'
        Write-WOFooter (T 'Échap pour revenir') ((T 'Shushwin › ') + $Title)
        $tweaks = @($todo | ForEach-Object { $_.Tweak })
        switch (Read-WOKey '' $keys) {
            'A' {
                if ($script:WOSys.IsAdmin) {
                    Write-WOTitle (T 'Application') ((T '{0} réglage(s)') -f $tweaks.Count)
                    Start-WORun $tweaks $false -FromMenu
                    Wait-WOKey
                }
                elseif (-not (Invoke-WOElevated @('-Id', (($tweaks | ForEach-Object { $_.id }) -join ','), '-FromMenu'))) { Wait-WOKey; continue }
                $script:WOGuardDirty = $true
                return $true
            }
            'S' {
                Write-WOTitle (T 'Simulation') (T 'rien n''est modifié')
                Start-WORun $tweaks $true -FromMenu
                Wait-WOKey
            }
            'R' { return $false }
        }
    }
}

function Start-WOScanScreen {
    param([string]$Title, [object[]]$Tweaks)
    Write-WOTitle $Title ((T '{0} réglage(s)') -f $Tweaks.Count)
    Write-Host ''
    return @(Get-WOStatusScan $Tweaks)
}

function Start-WOProfileScreen {
    param($Catalog, [string]$Name)
    $tweaks = @(Select-WOTweaks $Catalog $Name @() @())
    $title = Get-WOProfileTitle $Name
    # Après une application, nouvelle analyse : le bilan montre ce qui a vraiment pris (et ce qui reste).
    while (Invoke-WOPlan $title (Start-WOScanScreen $title $tweaks)) { }
}

# ---------------------------------------------------------------- Vérification

function Write-WOCleanupLine {
    # Nettoyage proposé : identifiant, titre, ce qu'il rapporterait (place, éléments), risque.
    param($Status)
    $t = $Status.Tweak
    $w = Get-WOWidth
    $gain = Get-WOCleanupGain $Status
    $titleW = $w - 2 - 10 - 10 - 18
    $pill = Ink (' ' + (T $t.risk).ToUpper()).PadRight(8) 'ink!' $script:WORiskInk[$t.risk]
    Write-Host ('  ' + (Ink '◇ ' 'cyan') + (Ink $t.id.PadRight(10) 'cyan!') + (Ink (Format-WOFit $t.title $titleW) 'text') + $pill + '  ' + (Ink $gain $(if ($Status.State -eq 'unknown') { 'warn' } else { 'soft' })))
}

function Get-WOCheckScan {
    # Analyse de l'écran V : réglages suivis puis nettoyages, une seule barre de progression.
    param($Catalog)
    $watched = @(Get-WOWatchedIds)
    $tweaks = @(Get-WOCheckTweaks $Catalog $watched)
    $cleanups = @(Get-WOCleanupTweaks $Catalog $watched)
    $all = @(Start-WOScanScreen (T 'Vérification') @($tweaks + $cleanups))
    $n = $tweaks.Count
    $st = if ($n) { @($all[0..($n - 1)]) } else { @() }
    $cl = if ($all.Count -gt $n) { @($all[$n..($all.Count - 1)]) } else { @() }
    $r = Save-WOCheckResult $st $cl
    return [pscustomobject]@{ Statuses = $st; Result = $r; Parts = (Split-WOCheckStatuses $st $r $cl) }
}

function Start-WOCheckScreen {
    param($Catalog)
    $scan = Get-WOCheckScan $Catalog
    while ($true) {
        $r = $scan.Result
        $p = $scan.Parts
        $statuses = $scan.Statuses
        $c = Get-WOCounts $statuses
        $sub = if ($r.First) { (T 'première vérification') } else { (T 'précédente : ') + ([datetime]$r.Previous).ToString('dd/MM/yyyy HH:mm') }
        Write-WOTitle (T 'Vérification') $sub
        Write-WOGauge $statuses

        # Verdict en une ligne, avant le détail.
        Write-Host ''
        if ($r.First) {
            Write-Host ('  ' + (Ink '● ' 'cyan') + (Ink ((T 'Référence enregistrée : {0} réglages en place. Les prochaines vérifications signaleront ceux que Windows aura défaits.') -f $c.done) 'dim'))
        }
        elseif ($p.Drift.Count) {
            Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ((T '{0} réglage(s) en place avant ne le sont plus (mise à jour de Windows, logiciel ou changement manuel).') -f $p.Drift.Count) 'warn'))
        }
        else {
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink (T 'Rien n''a été défait : tout ce qui était en place l''est toujours.') 'ok'))
        }

        if ($p.Drift.Count) {
            Write-WOSection (T 'Défaits') ([string]$p.Drift.Count)
            foreach ($st in $p.Drift) { Write-WOTweakLine $st }
        }
        if ($p.Todo.Count) {
            Write-WOSection (T 'Pas encore appliqués') ([string]$p.Todo.Count)
            foreach ($st in $p.Todo) { Write-WOTweakLine $st }
        }
        if ($p.Unread.Count) {
            Write-WOSection (T 'À lire en admin') ([string]$p.Unread.Count)
            $w = Get-WOWidth
            foreach ($st in $p.Unread) {
                $seen = $r.Baseline -contains $st.Tweak.id
                $why = if ($seen) { (T 'en place au dernier contrôle admin') } else { (T 'jamais lu en admin') }
                Write-WORow @('○ ', 'warn', $st.Tweak.id.PadRight(10), 'text!', (Format-WOFit $st.Tweak.title ($w - 50)), 'soft', $why, $(if ($seen) { 'dim' } else { 'warn' })) $w
            }
            Write-Host ''
            Write-Host ('  ' + (Ink '↳ ' 'faint') + (Ink (T 'Sans droits admin, Windows ne laisse pas les lire. Pour un contrôle complet : touche A de l''accueil, puis V.') 'dim'))
        }
        if ($p.Cleanups.Count -or $p.CleanOk.Count) {
            Write-WOSection (T 'Nettoyages') $(if ($p.Cleanups.Count) { (T '{0} possible(s)') -f $p.Cleanups.Count } else { (T 'rien à nettoyer') })
            Write-Host ('  ' + (Ink (T 'Ils ne sont pas des réglages : les fichiers reviennent avec le temps, ils ne comptent donc ni en place ni défaits.') 'dim'))
            Write-Host ''
            foreach ($st in $p.Cleanups) { Write-WOCleanupLine $st }
            if ($p.CleanOk.Count) {
                Write-Host ('  ' + (Ink '✓ ' 'ok') + (Ink ((T 'Rien à faire : ') + (($p.CleanOk | ForEach-Object { $_.Tweak.id }) -join ', ')) 'dim'))
            }
        }

        # « Tout le reste » : défaits, pas encore appliqués et illisibles jamais vus en place ; sans les nettoyages.
        $rest = @($p.Drift + $p.Todo + $p.UnreadNew)
        Write-WOSection (T 'Actions')
        $keys = @('R')
        if ($p.Drift.Count) { Write-WOAction 'D' ((T 'Défaits ({0})') -f $p.Drift.Count) (T 'les réappliquer : bilan puis application') 'pink'; $keys += 'D' }
        if ($rest.Count -gt $p.Drift.Count) { Write-WOAction 'T' ((T 'Réglages restants ({0})') -f $rest.Count) (T 'défaits, pas encore appliqués et jamais lus en admin') 'cyan'; $keys += 'T' }
        if ($p.Cleanups.Count) { Write-WOAction 'N' ((T 'Nettoyer ({0})') -f $p.Cleanups.Count) (T 'bilan des nettoyages, puis lancement (non réversible)') 'cyan'; $keys += 'N' }
        Write-WOAction 'R' (T 'Retour') '' 'faint'
        Write-WOFooter (T 'Échap pour revenir · après une application, la vérification est refaite') (T 'Shushwin › Vérification')
        $applied = switch (Read-WOKey '' $keys) {
            'D' { Invoke-WOPlan (T 'Réglages défaits') $p.Drift }
            'T' { Invoke-WOPlan (T 'Réglages restants') $rest }
            'N' { Invoke-WOPlan (T 'Nettoyages') $p.Cleanups }
            'R' { return }
        }
        # Après une application, on revérifie : l'écran montre l'état réel, pas celui d'avant.
        if ($applied) { $scan = Get-WOCheckScan $Catalog }
    }
}

# ---------------------------------------------------------------- Choix libre

function Start-WOBrowser {
    param($Catalog, $Profiles)
    $selected = New-Object 'System.Collections.Generic.HashSet[string]'
    $modules = @($Catalog | ForEach-Object { $_.module } | Select-Object -Unique)
    $statuses = $null
    while ($true) {
        if (-not $statuses) {
            $statuses = @{}
            foreach ($st in (Start-WOScanScreen (T 'Choix libre') $Catalog)) { $statuses[$st.Tweak.id] = $st }
        }
        $w = Get-WOWidth
        Write-WOTitle (T 'Choix libre') ((T 'sélection : {0} réglage(s)') -f $selected.Count)
        $themeW = $w - 4 - 8 - 24 - 9 - 9
        Write-Host ''
        Write-WORow @('#'.PadLeft(2), 'faint', '  ', 'faint', (T 'MODULE').PadRight(8), 'faint', (Format-WOFit (T 'THÈME') $themeW), 'faint', (T 'AVANCEMENT').PadRight(24), 'faint', (T 'À FAIRE').PadLeft(9), 'faint', (T 'CHOISIS').PadLeft(9), 'faint')
        for ($i = 0; $i -lt $modules.Count; $i++) {
            $m = $modules[$i]
            $items = @($Catalog | Where-Object { $_.module -eq $m })
            $c = Get-WOCounts @($items | ForEach-Object { $statuses[$_.id] })
            $chosen = @($items | Where-Object { $selected.Contains($_.id) }).Count
            $bar = Get-WOBar @($c.done, $c.todo, $c.unknown, $c.skip, $c.info) @('ok', 'todo', 'warn', 'faint', 'dim') 14 '■' '·'
            $frac = ('{0}/{1}' -f $c.done, $items.Count).PadRight(8)
            $left = $c.todo + $c.unknown
            Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink $m.PadRight(8) 'text!') + (Ink (Format-WOFit $items[0].moduleTitle $themeW) 'soft') + $bar + '  ' + (Ink $frac 'dim') + (Ink ([string]$left).PadLeft(9) $(if ($left) { 'todo!' } else { 'faint' })) + (Ink ([string]$chosen).PadLeft(9) $(if ($chosen) { 'pink!' } else { 'faint' })))
        }
        $pairs = @(('1-{0}' -f $modules.Count), (T 'ouvrir un module'))
        if ($selected.Count) { $pairs += @('V', ((T 'valider ({0})') -f $selected.Count), 'E', (T 'effacer')) }
        $pairs += @('R', (T 'retour'))
        Write-WOActions $pairs
        Write-WOFooter (T 'numéro puis Entrée') (T 'Shushwin › Choix libre')
        $in = (Read-WOLine).ToUpper()
        if ($in -eq '' -or $in -eq 'R') { return }
        if ($in -eq 'E') { $selected.Clear(); continue }
        if ($in -eq 'V' -and $selected.Count) {
            $chosenSt = @($Catalog | Where-Object { $selected.Contains($_.id) } | ForEach-Object { $statuses[$_.id] })
            if (Invoke-WOPlan (T 'Choix libre') $chosenSt) { $selected.Clear(); $statuses = $null }
            continue
        }
        if ($in -match '^\d+$' -and [int]$in -ge 1 -and [int]$in -le $modules.Count) {
            Show-WOModuleScreen @($Catalog | Where-Object { $_.module -eq $modules[[int]$in - 1] }) $statuses $selected $Profiles
        }
    }
}

function Show-WOModuleScreen {
    param([object[]]$Items, $Statuses, $Selected, $Profiles)
    while ($true) {
        $w = Get-WOWidth
        Write-WOTitle ('{0} · {1}' -f $Items[0].module, $Items[0].moduleTitle) ((T 'sélection : {0} réglage(s)') -f $Selected.Count)
        $titleW = $w - 6 - 10 - 13 - 10 - 16
        Write-Host ''
        Write-WORow @('      ', 'faint', 'ID'.PadRight(10), 'faint', (Format-WOFit (T 'RÉGLAGE') $titleW), 'faint', (T 'PROFIL').PadRight(13), 'faint', (T 'RISQUE').PadRight(10), 'faint', (T 'ÉTAT'), 'faint')
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $t = $Items[$i]
            $st = $Statuses[$t.id]
            $on = $Selected.Contains($t.id)
            $state = $script:WOStateInk[$st.State]
            $label = if ($st.State -eq 'skip') { $st.Reason } else { $state[0] }
            $box = if ($on) { Ink '■' 'pink!' } else { Ink '□' 'faint' }
            Write-Host ('  ' + $box + ' ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink $t.id.PadRight(10) $(if ($on) { 'pink!' } else { 'text!' })) + (Ink (Format-WOFit $t.title $titleW) $(if ($on) { 'text!' } else { 'soft' })) + (Ink (Get-WOProfileLabel $t.id $Profiles).PadRight(13) 'dim') + (Ink '● ' $script:WORiskInk[$t.risk]) + (Ink (T $t.risk).PadRight(8) 'dim') + (Ink $label $state[1]))
        }
        Write-WOActions @('n°', (T 'cocher / décocher (1,3 ou 2-5)'), 'T', (T 'tout ce qui reste'), 'R', (T 'retour'))
        Write-WOFooter (T 'numéros puis Entrée · sélection gardée entre modules') ((T 'Shushwin › Choix libre › ') + $Items[0].module)
        $in = (Read-WOLine).ToUpper()
        if ($in -eq '' -or $in -eq 'R') { return }
        if ($in -eq 'T') {
            $todo = @($Items | Where-Object { $Statuses[$_.id].State -in 'todo', 'unknown' })
            $allOn = $todo.Count -and -not @($todo | Where-Object { -not $Selected.Contains($_.id) }).Count
            foreach ($t in $todo) { if ($allOn) { [void]$Selected.Remove($t.id) } else { [void]$Selected.Add($t.id) } }
            continue
        }
        foreach ($n in (ConvertFrom-WONumbers $in $Items.Count)) {
            $id = $Items[$n - 1].id
            if (-not $Selected.Remove($id)) { [void]$Selected.Add($id) }
        }
    }
}

# ---------------------------------------------------------------- Applications

function Start-WOAppsScreen {
    $cfg = Read-WOApps
    $cats = @($cfg.categories)
    $w = Get-WOWidth
    Write-WOTitle (T 'Applications') (T 'installées avec winget')
    Write-Host ''
    for ($i = 0; $i -lt $cats.Count; $i++) {
        $names = (@($cats[$i].apps | ForEach-Object { $_.name }) -join ' · ')
        Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink ([string]$cats[$i].name).PadRight(30) 'text!') + (Ink ((T '{0,2} applis   ') -f @($cats[$i].apps).Count) 'dim') + (Ink (Format-WOFit $names ($w - 48)).TrimEnd() 'soft'))
    }
    if (@($cfg.excluded).Count) {
        Write-Host ''
        Write-Host ('  ' + (Ink '○ ' 'faint') + (Ink ((T 'exclues volontairement : ') + ((@($cfg.excluded) | ForEach-Object { $_.name }) -join ', ')) 'dim'))
    }
    Write-WOActions @('n°', (T 'catégories (1,3)'), (T 'Entrée'), (T 'toutes'), 'R', (T 'retour'))
    Write-WOFooter (T 'numéros puis Entrée') (T 'Shushwin › Applications')
    $in = (Read-WOLine).ToUpper()
    if ($in -eq 'R') { return }
    $chosen = @()
    if ($in) {
        $chosen = @(ConvertFrom-WONumbers $in $cats.Count | ForEach-Object { $cats[$_ - 1].key })
        if (-not $chosen.Count) { return }
    }
    $what = if ($chosen.Count) { $chosen -join ', ' } else { (T 'toutes les catégories') }
    Write-WOSection $what
    Write-WOAction 'S' (T 'Vérifier') (T 'liste ce qui manque, sans rien installer') 'cyan'
    Write-WOAction 'I' (T 'Installer') (T 'ce qui manque') 'pink'
    Write-WOAction 'R' (T 'Retour') '' 'faint'
    $k = Read-WOKey '' @('S', 'I', 'R')
    if ($k -eq 'R') { return }
    Write-WOTitle (T 'Applications') $(if ($k -eq 'S') { (T 'vérification') } else { (T 'installation') })
    Start-WOApps $chosen ($k -eq 'S')
    Wait-WOKey
}

# ---------------------------------------------------------------- Annulation

function Start-WORollbackScreen {
    while ($true) {
        $sessions = @(Get-WOSessions)
        $w = Get-WOWidth
        Write-WOTitle (T 'Annuler une application') ((T '{0} enregistrée(s)') -f $sessions.Count)
        if (-not $sessions.Count) {
            Write-WOEmpty (T 'Aucune application enregistrée : rien à annuler.')
            Wait-WOKey
            return
        }
        Write-Host ''
        Write-Host ('  ' + (Ink (T 'Chaque application se défait depuis son état sauvegardé. Annule de la plus récente à la plus ancienne.') 'dim'))
        $idW = $w - 4 - 20 - 12 - 12
        Write-Host ''
        Write-WORow @('    ', 'faint', 'DATE'.PadRight(20), 'faint', (T 'MODIFS').PadRight(12), 'faint', (Format-WOFit (T 'RÉGLAGES') $idW), 'faint', (T 'ÉTAT'), 'faint')
        for ($i = 0; $i -lt $sessions.Count; $i++) {
            $s = $sessions[$i]
            $state = if ($s.RolledBack) { Ink (T ' annulée ') 'dim' 'panel' } else { Ink (T ' ACTIVE ') 'ink!' 'ok' }
            Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink ('{0:dd/MM/yyyy  HH:mm}' -f $s.Date).PadRight(20) 'text!') + (Ink ([string]$s.Changes).PadRight(12) 'soft') + (Ink (Format-WOFit (Format-WOIdList $s.Tweaks 6) $idW) 'dim') + $state)
        }
        Write-WOActions @('n°', (T 'annuler cette application (confirmation demandée)'), 'R', (T 'retour'))
        Write-WOFooter (T 'numéro puis Entrée') (T 'Shushwin › Annuler')
        $in = (Read-WOLine).ToUpper()
        if ($in -eq '' -or $in -eq 'R') { return }
        if ($in -notmatch '^\d+$' -or [int]$in -lt 1 -or [int]$in -gt $sessions.Count) { continue }
        $idx = [int]$in - 1
        $newer = @($sessions | Select-Object -First $idx | Where-Object { -not $_.RolledBack })
        Write-WOTitle (T 'Annulation') ('{0:dd/MM/yyyy HH:mm}' -f $sessions[$idx].Date)
        if ($newer.Count) {
            Write-Host ''
            Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ((T '{0} application(s) plus récente(s) encore active(s) : si elles touchent les mêmes réglages, annule-les d''abord.') -f $newer.Count) 'warn'))
        }
        if ($script:WOSys.IsAdmin) { Start-WORollbackSession $sessions[$idx].Path; Wait-WOKey }
        elseif (-not (Invoke-WOElevated @('-Rollback', ('"{0}"' -f $sessions[$idx].Path)))) { Wait-WOKey }
        $script:WOGuardDirty = $true
    }
}
