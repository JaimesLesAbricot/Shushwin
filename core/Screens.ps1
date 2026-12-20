# Shushwin - écrans du menu : bilan avant application, vérification, choix libre, applications, annulation.

# ---------------------------------------------------------------- Bilan avant application

function Write-WOGauge {
    param([object[]]$Statuses)
    $w = Get-WOWidth
    $c = Get-WOCounts $Statuses
    Write-Host ''
    Write-Host ('  ' + (Get-WOBar @($c.done, $c.todo, $c.skip, $c.info) @('ok', 'todo', 'faint', 'dim') $w '█' '░'))
    Write-Host ''
    $legend = @(@('ok', $c.done, 'en place'), @('todo', $c.todo, 'à faire'), @('faint', $c.skip, 'non concernés'), @('dim', $c.info, 'lecture seule'))
    $line = ''
    foreach ($l in $legend) { $line += (Ink '● ' $l[0]) + (Ink ([string]$l[1]) 'text!') + ' ' + (Ink $l[2] 'dim') + '      ' }
    Write-Host ('  ' + $line)
}

function Write-WOTweakLine {
    param($Status)
    $t = $Status.Tweak
    $w = Get-WOWidth
    $detail = if ($Status.State -eq 'unknown') { 'à vérifier' } elseif ($Status.Pending -eq 1) { '1 changement' } else { "$($Status.Pending) changements" }
    $titleW = $w - 2 - 10 - 10 - 14
    $pill = Ink (' ' + $t.risk.ToUpper()).PadRight(8) 'ink!' $script:WORiskInk[$t.risk]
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

        Write-WOTitle $Title ('{0} réglage(s)' -f $Statuses.Count)
        Write-WOGauge $Statuses

        if ($todo.Count) {
            Write-WOSection 'À faire' ([string]$todo.Count)
            foreach ($st in $todo) { Write-WOTweakLine $st }
            if ($unknown.Count -and -not $script:WOSys.IsAdmin) {
                Write-Host ''
                Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ('{0} réglage(s) « à vérifier » ne se lisent qu''en admin : contrôlés à l''application, sautés si déjà en place.' -f $unknown.Count) 'dim'))
            }
        }
        else {
            Write-Host ''
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink 'Tout est déjà en place : rien à appliquer.' 'ok'))
        }
        if ($skip.Count) {
            Write-WOSection 'Non concernés par ce PC' ([string]$skip.Count)
            foreach ($st in $skip) { Write-WORow @('○ ', 'faint', $st.Tweak.id.PadRight(10), 'dim', (Format-WOFit $st.Tweak.title ($w - 50)), 'dim', $st.Reason, 'faint') $w }
        }
        if ($refused.Count) {
            Write-WOSection 'Bloqués par les garde-fous' ([string]$refused.Count)
            foreach ($st in $refused) { Write-WORow @('■ ', 'err', $st.Tweak.id.PadRight(10), 'err', $st.Tweak.title, 'dim') $w }
        }

        Write-WOSection 'Actions'
        $keys = @('R')
        if ($todo.Count) {
            $admin = if ($script:WOSys.IsAdmin) { '' } else { ' · accord admin' }
            Write-WOAction 'A' ('Appliquer ({0})' -f $todo.Count) ('sauvegarde + point de restauration avant{0}' -f $admin) 'pink'
            Write-WOAction 'S' 'Simuler' 'voir chaque changement, sans rien modifier' 'cyan'
            $keys = @('A', 'S', 'R')
        }
        Write-WOAction 'R' 'Retour' '' 'faint'
        Write-WOFooter 'Échap pour revenir' ('Shushwin › ' + $Title)
        $tweaks = @($todo | ForEach-Object { $_.Tweak })
        switch (Read-WOKey '' $keys) {
            'A' {
                if ($script:WOSys.IsAdmin) {
                    Write-WOTitle 'Application' ('{0} réglage(s)' -f $tweaks.Count)
                    Start-WORun $tweaks $false -FromMenu
                    Wait-WOKey
                }
                elseif (-not (Invoke-WOElevated @('-Id', (($tweaks | ForEach-Object { $_.id }) -join ','), '-FromMenu'))) { Wait-WOKey; continue }
                $script:WOGuardDirty = $true
                return $true
            }
            'S' {
                Write-WOTitle 'Simulation' 'rien n''est modifié'
                Start-WORun $tweaks $true -FromMenu
                Wait-WOKey
            }
            'R' { return $false }
        }
    }
}

function Start-WOScanScreen {
    param([string]$Title, [object[]]$Tweaks)
    Write-WOTitle $Title ('{0} réglage(s)' -f $Tweaks.Count)
    Write-Host ''
    return @(Get-WOStatusScan $Tweaks)
}

function Start-WOProfileScreen {
    param($Catalog, [string]$Name)
    $tweaks = @(Select-WOTweaks $Catalog $Name @() @())
    $null = Invoke-WOPlan "Profil $Name" (Start-WOScanScreen "Profil $Name" $tweaks)
}

# ---------------------------------------------------------------- Vérification

function Start-WOCheckScreen {
    param($Catalog)
    $statuses = @(Start-WOScanScreen 'Vérification' @(Get-WOCheckTweaks $Catalog))
    $r = Save-WOCheckResult $statuses
    while ($true) {
        $drift = @($statuses | Where-Object { $r.Drift -contains $_.Tweak.id })
        $todo = @($statuses | Where-Object { $_.State -in 'todo', 'unknown' -and $r.Drift -notcontains $_.Tweak.id })
        $c = Get-WOCounts $statuses
        $sub = if ($r.First) { 'première vérification' } else { 'depuis le ' + ([datetime]$r.Previous).ToString('dd/MM/yyyy HH:mm') }
        Write-WOTitle 'Vérification' $sub
        Write-WOGauge $statuses

        Write-Host ''
        if ($r.First) {
            Write-Host ('  ' + (Ink '● ' 'cyan') + (Ink ('Référence enregistrée : {0} réglages en place. Les prochaines vérifications signaleront ceux que Windows aura défaits.' -f $c.done) 'dim'))
        }
        elseif ($drift.Count) {
            Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ('{0} réglage(s) en place avant ne le sont plus (mise à jour de Windows, logiciel ou changement manuel).' -f $drift.Count) 'warn'))
        }
        else {
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink 'Rien n''a été défait : tout ce qui était en place l''est toujours.' 'ok'))
        }
        if ($drift.Count) {
            Write-WOSection 'Défaits' ([string]$drift.Count)
            foreach ($st in $drift) { Write-WOTweakLine $st }
        }
        if ($todo.Count) {
            Write-WOSection 'Pas encore appliqués' ([string]$todo.Count)
            foreach ($st in $todo) { Write-WOTweakLine $st }
            if (@($todo | Where-Object { $_.State -eq 'unknown' }).Count -and -not $script:WOSys.IsAdmin) {
                Write-Host ''
                Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink 'Les réglages « à vérifier » ne se lisent qu''en admin.' 'dim'))
            }
        }

        Write-WOSection 'Actions'
        $keys = @('R')
        if ($drift.Count) { Write-WOAction 'D' ('Défaits ({0})' -f $drift.Count) 'les réappliquer : bilan puis application (accord admin)' 'pink'; $keys += 'D' }
        if ($drift.Count + $todo.Count) { Write-WOAction 'T' ('Tout le reste ({0})' -f ($drift.Count + $todo.Count)) 'défaits + pas encore appliqués' 'cyan'; $keys += 'T' }
        Write-WOAction 'R' 'Retour' '' 'faint'
        Write-WOFooter 'Échap pour revenir' 'Shushwin › Vérification'
        switch (Read-WOKey '' $keys) {
            'D' { if (Invoke-WOPlan 'Réglages défaits' $drift) { return } }
            'T' { if (Invoke-WOPlan 'Tout ce qui reste' @($drift + $todo)) { return } }
            'R' { return }
        }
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
            foreach ($st in (Start-WOScanScreen 'Choix libre' $Catalog)) { $statuses[$st.Tweak.id] = $st }
        }
        $w = Get-WOWidth
        Write-WOTitle 'Choix libre' ('sélection : {0} réglage(s)' -f $selected.Count)
        $themeW = $w - 4 - 8 - 24 - 9 - 9
        Write-Host ''
        Write-WORow @('#'.PadLeft(2), 'faint', '  ', 'faint', 'MODULE'.PadRight(8), 'faint', (Format-WOFit 'THÈME' $themeW), 'faint', 'AVANCEMENT'.PadRight(24), 'faint', 'À FAIRE'.PadLeft(9), 'faint', 'CHOISIS'.PadLeft(9), 'faint')
        for ($i = 0; $i -lt $modules.Count; $i++) {
            $m = $modules[$i]
            $items = @($Catalog | Where-Object { $_.module -eq $m })
            $c = Get-WOCounts @($items | ForEach-Object { $statuses[$_.id] })
            $chosen = @($items | Where-Object { $selected.Contains($_.id) }).Count
            $bar = Get-WOBar @($c.done, $c.todo, $c.skip, $c.info) @('ok', 'todo', 'faint', 'dim') 14 '■' '·'
            $frac = ('{0}/{1}' -f $c.done, $items.Count).PadRight(8)
            Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink $m.PadRight(8) 'text!') + (Ink (Format-WOFit $items[0].moduleTitle $themeW) 'soft') + $bar + '  ' + (Ink $frac 'dim') + (Ink ([string]$c.todo).PadLeft(9) $(if ($c.todo) { 'todo!' } else { 'faint' })) + (Ink ([string]$chosen).PadLeft(9) $(if ($chosen) { 'pink!' } else { 'faint' })))
        }
        $pairs = @(('1-{0}' -f $modules.Count), 'ouvrir un module')
        if ($selected.Count) { $pairs += @('V', ('valider ({0})' -f $selected.Count), 'E', 'effacer') }
        $pairs += @('R', 'retour')
        Write-WOActions $pairs
        Write-WOFooter 'numéro puis Entrée' 'Shushwin › Choix libre'
        $in = (Read-WOLine).ToUpper()
        if ($in -eq '' -or $in -eq 'R') { return }
        if ($in -eq 'E') { $selected.Clear(); continue }
        if ($in -eq 'V' -and $selected.Count) {
            $chosenSt = @($Catalog | Where-Object { $selected.Contains($_.id) } | ForEach-Object { $statuses[$_.id] })
            if (Invoke-WOPlan 'Choix libre' $chosenSt) { $selected.Clear(); $statuses = $null }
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
        Write-WOTitle ('{0} · {1}' -f $Items[0].module, $Items[0].moduleTitle) ('sélection : {0} réglage(s)' -f $Selected.Count)
        $titleW = $w - 6 - 10 - 13 - 10 - 16
        Write-Host ''
        Write-WORow @('      ', 'faint', 'ID'.PadRight(10), 'faint', (Format-WOFit 'RÉGLAGE' $titleW), 'faint', 'PROFIL'.PadRight(13), 'faint', 'RISQUE'.PadRight(10), 'faint', 'ÉTAT', 'faint')
        for ($i = 0; $i -lt $Items.Count; $i++) {
            $t = $Items[$i]
            $st = $Statuses[$t.id]
            $on = $Selected.Contains($t.id)
            $state = $script:WOStateInk[$st.State]
            $label = if ($st.State -eq 'skip') { $st.Reason } else { $state[0] }
            $box = if ($on) { Ink '■' 'pink!' } else { Ink '□' 'faint' }
            Write-Host ('  ' + $box + ' ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink $t.id.PadRight(10) $(if ($on) { 'pink!' } else { 'text!' })) + (Ink (Format-WOFit $t.title $titleW) $(if ($on) { 'text!' } else { 'soft' })) + (Ink (Get-WOProfileLabel $t.id $Profiles).PadRight(13) 'dim') + (Ink '● ' $script:WORiskInk[$t.risk]) + (Ink $t.risk.PadRight(8) 'dim') + (Ink $label $state[1]))
        }
        Write-WOActions @('n°', 'cocher / décocher (1,3 ou 2-5)', 'T', 'tout ce qui reste', 'R', 'retour')
        Write-WOFooter 'numéros puis Entrée · sélection gardée entre modules' ('Shushwin › Choix libre › ' + $Items[0].module)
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
    $cfg = Read-WOJson (Join-Path $script:WO.Root 'apps\winget.json')
    $cats = @($cfg.categories)
    $w = Get-WOWidth
    Write-WOTitle 'Applications' 'installées avec winget'
    Write-Host ''
    for ($i = 0; $i -lt $cats.Count; $i++) {
        $names = (@($cats[$i].apps | ForEach-Object { $_.name }) -join ' · ')
        Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink ([string]$cats[$i].name).PadRight(30) 'text!') + (Ink ('{0,2} applis   ' -f @($cats[$i].apps).Count) 'dim') + (Ink (Format-WOFit $names ($w - 48)).TrimEnd() 'soft'))
    }
    if (@($cfg.excluded).Count) {
        Write-Host ''
        Write-Host ('  ' + (Ink '○ ' 'faint') + (Ink ('exclues volontairement : ' + ((@($cfg.excluded) | ForEach-Object { $_.name }) -join ', ')) 'dim'))
    }
    Write-WOActions @('n°', 'catégories (1,3)', 'Entrée', 'toutes', 'R', 'retour')
    Write-WOFooter 'numéros puis Entrée' 'Shushwin › Applications'
    $in = (Read-WOLine).ToUpper()
    if ($in -eq 'R') { return }
    $chosen = @()
    if ($in) {
        $chosen = @(ConvertFrom-WONumbers $in $cats.Count | ForEach-Object { $cats[$_ - 1].name })
        if (-not $chosen.Count) { return }
    }
    $what = if ($chosen.Count) { $chosen -join ', ' } else { 'toutes les catégories' }
    Write-WOSection $what
    Write-WOAction 'S' 'Vérifier' 'liste ce qui manque, sans rien installer' 'cyan'
    Write-WOAction 'I' 'Installer' 'ce qui manque' 'pink'
    Write-WOAction 'R' 'Retour' '' 'faint'
    $k = Read-WOKey '' @('S', 'I', 'R')
    if ($k -eq 'R') { return }
    Write-WOTitle 'Applications' $(if ($k -eq 'S') { 'vérification' } else { 'installation' })
    Start-WOApps $chosen ($k -eq 'S')
    Wait-WOKey
}

# ---------------------------------------------------------------- Annulation

function Start-WORollbackScreen {
    while ($true) {
        $sessions = @(Get-WOSessions)
        $w = Get-WOWidth
        Write-WOTitle 'Annuler une application' ('{0} enregistrée(s)' -f $sessions.Count)
        if (-not $sessions.Count) {
            Write-WOEmpty 'Aucune application enregistrée : rien à annuler.'
            Wait-WOKey
            return
        }
        Write-Host ''
        Write-Host ('  ' + (Ink 'Chaque application se défait depuis son état sauvegardé. Annule de la plus récente à la plus ancienne.' 'dim'))
        $idW = $w - 4 - 20 - 12 - 12
        Write-Host ''
        Write-WORow @('    ', 'faint', 'DATE'.PadRight(20), 'faint', 'MODIFS'.PadRight(12), 'faint', (Format-WOFit 'RÉGLAGES' $idW), 'faint', 'ÉTAT', 'faint')
        for ($i = 0; $i -lt $sessions.Count; $i++) {
            $s = $sessions[$i]
            $state = if ($s.RolledBack) { Ink ' annulée ' 'dim' 'panel' } else { Ink ' ACTIVE ' 'ink!' 'ok' }
            Write-Host ('  ' + (Ink ([string]($i + 1)).PadLeft(2) 'violet!') + '  ' + (Ink ('{0:dd/MM/yyyy  HH:mm}' -f $s.Date).PadRight(20) 'text!') + (Ink ([string]$s.Changes).PadRight(12) 'soft') + (Ink (Format-WOFit (Format-WOIdList $s.Tweaks 6) $idW) 'dim') + $state)
        }
        Write-WOActions @('n°', 'annuler cette application (confirmation demandée)', 'R', 'retour')
        Write-WOFooter 'numéro puis Entrée' 'Shushwin › Annuler'
        $in = (Read-WOLine).ToUpper()
        if ($in -eq '' -or $in -eq 'R') { return }
        if ($in -notmatch '^\d+$' -or [int]$in -lt 1 -or [int]$in -gt $sessions.Count) { continue }
        $idx = [int]$in - 1
        $newer = @($sessions | Select-Object -First $idx | Where-Object { -not $_.RolledBack })
        Write-WOTitle 'Annulation' ('{0:dd/MM/yyyy HH:mm}' -f $sessions[$idx].Date)
        if ($newer.Count) {
            Write-Host ''
            Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ("{0} application(s) plus récente(s) encore active(s) : si elles touchent les mêmes réglages, annule-les d'abord." -f $newer.Count) 'warn'))
        }
        if ($script:WOSys.IsAdmin) { Start-WORollbackSession $sessions[$idx].Path; Wait-WOKey }
        elseif (-not (Invoke-WOElevated @('-Rollback', ('"{0}"' -f $sessions[$idx].Path)))) { Wait-WOKey }
        $script:WOGuardDirty = $true
    }
}
