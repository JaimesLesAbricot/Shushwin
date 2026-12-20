# Shushwin - menu interactif : accueil, droits admin, sauvegardes, Widgets. Briques : Layout.ps1 ; autres écrans : Screens.ps1.
# Principe : chaque écran analyse d'abord le PC, montre ce qui est en place et ce qui reste,
# puis n'applique que ce qui reste à faire. Rendu : core\Style.ps1.

$script:WORiskInk = @{ vert = 'ok'; orange = 'warn'; rouge = 'err' }
$script:WOStateInk = @{
    done    = @((T 'en place'), 'ok')
    todo    = @((T 'à faire'), 'todo')
    unknown = @((T 'à lire en admin'), 'warn')
    skip    = @((T 'non concerné'), 'faint')
    info    = @((T 'lecture seule'), 'dim')
    refused = @((T 'refusé'), 'err')
}
$script:WOGuard = $null
$script:WOGuardDirty = $true

$script:WOLogoFont = @{
    'S' = @(' ████', '█    ', ' ███ ', '    █', '████ ')
    'H' = @('█   █', '█   █', '█████', '█   █', '█   █')
    'U' = @('█   █', '█   █', '█   █', '█   █', ' ███ ')
    'W' = @('█   █', '█   █', '█ █ █', '██ ██', '█   █')
    'I' = @('███', ' █ ', ' █ ', ' █ ', '███')
    'N' = @('█   █', '██  █', '█ █ █', '█  ██', '█   █')
    'O' = @(' ███ ', '█   █', '█   █', '█   █', ' ███ ')
    'P' = @('████ ', '█   █', '████ ', '█    ', '█    ')
    'T' = @('█████', '  █  ', '  █  ', '  █  ', '  █  ')
    'M' = @('█   █', '██ ██', '█ █ █', '█   █', '█   █')
    'Z' = @('█████', '   █ ', '  █  ', ' █   ', '█████')
    'E' = @('█████', '█    ', '████ ', '█    ', '█████')
}

# ---------------------------------------------------------------- Accueil

function Write-WOLogo {
    $rows = @('', '', '', '', '')
    foreach ($ch in 'SHUSHWIN'.ToCharArray()) {
        $g = $script:WOLogoFont[[string]$ch]
        for ($r = 0; $r -lt 5; $r++) { $rows[$r] += $g[$r] + ' ' }
    }
    $span = $rows[0].Length
    $w = Get-WOWidth
    $side = @(
        @('', 'dim'),
        @((T 'Windows 11 silencieux et optimisé'), 'soft'),
        @($(if (Test-WOGaming) { (T 'v{0} · jeu · FACEIT · Vanguard') -f $script:WOVersion } else { (T 'v{0} · bureautique · travail') -f $script:WOVersion }), 'dim'),
        @((Get-Date).ToString('dddd d MMMM, HH:mm', [Globalization.CultureInfo]$(if ($script:WOLang -eq 'fr') { 'fr-FR' } else { 'en-US' })), 'faint'),
        @('', 'dim')
    )
    Write-Host ''
    for ($r = 0; $r -lt 5; $r++) {
        $line = '  ' + (Format-WOGradient $rows[$r] $span)
        if ($w - $span -ge 30) {
            $txt = $side[$r][0]
            $line += (' ' * ($w - $span - $txt.Length)) + (Ink $txt $side[$r][1])
        }
        Write-Host $line
    }
}

function Get-WOFaceitLines {
    # Encadré de l'accueil : exigences des anti-triche (usage Jeu) ou sécurité de Windows (Bureautique).
    # Mêmes vérifications ; le service FACEIT est remplacé par DEP hors jeu.
    param($Checks, [int]$Inner)
    $items = @(
        @((T 'Secure Boot'), 'secureboot'), @((T 'TPM 2.0'), 'tpm'),
        @('VBS', 'vbs'), @('HVCI', 'hvci'),
        @('IOMMU', 'dma'), $(if (Test-WOGaming) { , @((T 'Service FACEIT'), 'faceit') } else { , @('DEP', 'nx') })
    )
    $dot = @{ OK = 'ok'; WARN = 'warn'; KO = 'err'; '?' = 'faint'; INFO = 'faint' }
    $col = [int][Math]::Floor($Inner / 2)
    $lines = @()
    for ($i = 0; $i -lt $items.Count; $i += 2) {
        $parts = @()
        foreach ($it in $items[$i], $items[$i + 1]) {
            $c = @($Checks | Where-Object { $_.Id -eq $it[1] })[0]
            $st = if ($c) { $c.Status } else { '?' }
            $name = $it[0] + $(if ($st -eq '?') { (T ' (admin)') } else { '' })
            $parts += @('● ', $dot[$st], $name.PadRight($col - 2), $(if ($st -eq '?') { 'dim' } else { 'text' }))
        }
        $lines += , $parts
    }
    $bad = @($Checks | Where-Object { $_.Status -in 'KO', 'WARN' -and $_.Id -ne 'admin' })
    if ($bad.Count) { $lines += , @('▲ ', 'warn', ((T '{0} alerte(s) : {1}') -f $bad.Count, (($bad | ForEach-Object { $_.Name }) -join ', ')), 'warn') }
    elseif (Test-WOGaming) { $lines += , @('✓ ', 'ok!', (T 'compatible FACEIT et Vanguard'), 'ok') }
    else { $lines += , @('✓ ', 'ok!', (T 'sécurité de Windows intacte'), 'ok') }
    return $lines
}

function Show-WOMainMenu {
    param($Profiles, [int]$CatalogCount)
    Clear-Host
    $s = $script:WOSys
    $w = Get-WOWidth
    Write-WOLogo
    Write-Host ''

    $lw = [int][Math]::Floor(($w - 2) * 0.56)
    $rw = $w - 2 - $lw
    $sysLines = @(
        , @((T 'Carte    '), 'dim', (Get-WOShortBoard), 'text')
        , @((T 'CPU      '), 'dim', (Get-WOShortCpu), 'text')
        , @((T 'GPU      '), 'dim', (Get-WOShortGpus), 'text')
        , @((T 'Windows  '), 'dim', ('11 {0} {1}' -f (Get-WOEditionName), $s.DisplayVersion), 'text', (' · {0}.{1} · {2}' -f $s.Build, $s.UBR, $(if ($s.IsInsider) { 'Insider' } else { 'stable' })), 'dim')
        , $(if ($s.IsAdmin) { @((T 'Droits   '), 'dim', (T 'administrateur'), 'ok') } else { @((T 'Droits   '), 'dim', (T 'standard'), 'warn', (T ' · A pour tout lire'), 'dim') })
    )
    $faceit = @(Get-WOFaceitLines $script:WOGuard ($rw - 4))
    $h = [Math]::Max($sysLines.Count, $faceit.Count)
    $left = @(New-WOBox (T 'Machine') $sysLines $lw $h 'cyan')
    $right = @(New-WOBox $(if (Test-WOGaming) { (T 'Anti-triche') } else { (T 'Sécurité') }) $faceit $rw $h 'pink')
    for ($i = 0; $i -lt $left.Count; $i++) { Write-Host ('  ' + $left[$i] + '  ' + $right[$i]) }

    $last = @(Get-WOSessions -First 1)
    $lastText = if ($last.Count) {
        $l = $last[0]
        (T '{0:dd/MM/yyyy HH:mm} · {1} modification(s) · {2}{3}') -f $l.Date, $l.Changes, (Format-WOIdList $l.Tweaks 3), $(if ($l.RolledBack) { (T ' · annulée') } else { '' })
    }
    else { (T 'aucune pour l''instant') }
    Write-Host ''
    # Les droits sont dans le cadre Machine : chaque ligne d'état a toute la largeur.
    Write-Host ('  ' + (Join-WOParts @('▸ ', 'violet', (T 'Dernière application  '), 'dim', (Format-WOFit $lastText ($w - 26)).TrimEnd(), 'soft')))
    $chk = Read-WOCheckState
    if ($chk) {
        $when = try { ([datetime]$chk.checked).ToString('dd/MM/yyyy HH:mm') } catch { '?' }
        $nd = @($chk.drift | Where-Object { $_ }).Count
        $res = if ($nd) { @(((T '{0} réglage(s) défait(s) : {1}') -f $nd, (Format-WOIdList @($chk.drift) 4)), 'warn') } else { @((T 'rien de défait'), 'ok') }
        $ncl = [int]$chk.cleanups
        $clean = if ($ncl) { @(((T ' · {0} nettoyage(s) possible(s), {1}') -f $ncl, (Format-WOSize ([int64]$chk.cleanupBytes))), 'cyan') } else { @('', 'dim') }
        Write-Host ('  ' + (Join-WOParts @('▸ ', 'violet', (T 'Dernière vérification '), 'dim', (T '{0} · ' $when), 'soft', $res[0], $res[1], $clean[0], $clean[1]) ($w - 2)))
    }
    else {
        Write-Host ('  ' + (Join-WOParts @('▸ ', 'violet', (T 'Dernière vérification '), 'dim', (T 'jamais : touche V pour enregistrer la référence'), 'warn') ($w - 2)))
    }

    $usage = Get-WOUsageLabel
    Write-WOSection (T 'Optimiser') ((T 'usage : {0} · U pour changer') -f $usage)
    if (Test-WOGaming) {
        Write-WOAction '1' (T 'Prudent') ((T '{0} réglages sans risque, réglages de jeu compris') -f $Profiles.safe.Count)
        Write-WOAction '2' (T 'Complet') ((T '{0} réglages, verts et orange, pour un PC de jeu') -f $Profiles.full.Count)
    }
    else {
        Write-WOAction '1' (T 'Prudent') ((T '{0} réglages sans risque, pour n''importe quel PC') -f $Profiles.safe.Count)
        Write-WOAction '2' (T 'Complet') ((T '{0} réglages, verts et orange, pour un PC de travail') -f $Profiles.full.Count)
    }
    Write-WOAction '3' (T 'Choix libre') ((T 'les {0} réglages, module par module, hors profil compris') -f $CatalogCount)
    Write-WOSection (T 'Outils')
    Write-WOAction 'V' (T 'Vérifier') (T 'en place, défaites par Windows, à faire, nettoyages possibles') 'cyan'
    Write-WOAction '4' (T 'Rapport') (T 'garde-fous, pilotes, BIOS, stabilité, SSD, réseau, conseils CS2') 'cyan'
    Write-WOAction '5' (T 'Applications') (T 'installer des logiciels avec winget') 'cyan'
    Write-WOAction '6' (T 'Annuler') (T 'revenir sur une application précédente') 'cyan'
    Write-WOAction '7' (T 'Sauvegardes') (T 'inventaire, purge des vieux journaux, ouvrir le dossier') 'cyan'
    if (-not (Test-WOWidgetsPolicySet)) { Write-WOAction 'W' (T 'Widgets (gpedit)') (T 'la seule étape à faire à la main : démarche pas à pas') 'warn' }
    if (-not $s.IsAdmin) { Write-WOAction 'A' (T 'Passer en admin') (T 'rouvre le menu en administrateur : tout se lit, plus d''accord à chaque application') 'pink' }
    # Toujours écrit dans l'autre langue, pour qu'on le trouve même sans lire celle affichée.
    if ($script:WOLang -eq 'fr') { Write-WOAction 'L' 'English' 'switch the menu to English' 'violet' }
    else { Write-WOAction 'L' 'Français' 'passer le menu en français' 'violet' }
    Write-Host ''
    Write-WOAction 'Q' (T 'Quitter') '' 'faint'
    Write-WOFooter (T 'une touche pour choisir · Échap pour quitter') 'Shushwin'
}

function Start-WOAdminMenu {
    # Rouvre le menu dans une fenêtre administrateur ; $true si elle a démarré (cette fenêtre se ferme alors).
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script:WOStartPath`"", '-Usage', $script:WOUsage, '-Lang', $script:WOLang)
    Write-Host ''
    Write-Host (T '  Windows va demander l''accord administrateur ; le menu s''ouvre dans une nouvelle fenêtre.') -ForegroundColor Yellow
    try {
        $null = Start-Process -FilePath $winPs -ArgumentList $list -Verb RunAs -WorkingDirectory $script:WO.Root
        return $true
    }
    catch {
        Write-Host (T '  Accord administrateur refusé : le menu reste en mode standard.') -ForegroundColor Red
        Wait-WOKey
        return $false
    }
}

function Start-WOBackupsScreen {
    # Inventaire de backups\ et purge des vieux journaux (simulations, rapports, vérifications).
    $keep = 3
    while ($true) {
        $inv = @(Get-WOBackupInventory)
        $plan = @(Get-WOPurgePlan $inv $keep)
        $total = [int64](($inv | Measure-Object Size -Sum).Sum)
        Write-WOTitle (T 'Sauvegardes') ((T '{0} dossiers · {1}') -f $inv.Count, (Format-WOSize $total))
        Write-Host ''
        Write-Host ('  ' + (Ink ('{0,-28}{1,9}{2,12}{3,12}' -f (T 'Type'), (T 'Dossiers'), (T 'Taille'), (T 'À purger')) 'dim'))
        Write-Host ('  ' + (Ink ('─' * 61) 'faint'))
        $kinds = @($script:WOBackupKindLabels.Keys) + @($inv | ForEach-Object { $_.Kind } | Where-Object { $script:WOBackupKindLabels.Keys -notcontains $_ } | Select-Object -Unique)
        foreach ($k in $kinds) {
            $items = @($inv | Where-Object { $_.Kind -eq $k })
            if (-not $items.Count) { continue }
            $label = if ($script:WOBackupKindLabels.Contains($k)) { $script:WOBackupKindLabels[$k] } else { $k }
            $size = Format-WOSize ([int64](($items | Measure-Object Size -Sum).Sum))
            $purge = @($plan | Where-Object { $_.Kind -eq $k }).Count
            $tail = if ($script:WOPurgeableKinds -contains $k) { Ink ('{0,12}' -f $purge) $(if ($purge) { 'warn' } else { 'dim' }) } else { Ink ('{0,12}' -f (T 'gardés')) 'ok' }
            Write-Host ('  ' + (Ink ('{0,-28}' -f $label) 'text') + (Ink ('{0,9}{1,12}' -f $items.Count, $size) 'soft') + $tail)
        }
        Write-Host ''
        Write-Host ('  ' + (Ink '● ' 'cyan') + (Ink ((T 'La purge garde les {0} plus récents de chaque type de journal. Les applications (nécessaires pour annuler) et les installations ne sont jamais supprimées.') -f $keep) 'dim'))

        Write-WOSection (T 'Actions')
        if ($plan.Count) {
            $freed = Format-WOSize ([int64](($plan | Measure-Object Size -Sum).Sum))
            Write-WOAction 'P' (T 'Purger') ((T 'supprime {0} vieux journal(aux), libère {1}') -f $plan.Count, $freed) 'warn'
        }
        Write-WOAction 'O' (T 'Ouvrir le dossier') (T 'backups dans l''Explorateur') 'cyan'
        Write-Host ''
        Write-WOAction 'R' (T 'Retour') '' 'faint'
        Write-WOFooter (T 'une touche pour choisir · Échap pour revenir') (T 'Shushwin › Sauvegardes')
        $keys = @('O', 'R'); if ($plan.Count) { $keys += 'P' }
        switch (Read-WOKey '' $keys) {
            'O' { Invoke-Item -LiteralPath (Join-Path $script:WO.Root 'backups') }
            'P' {
                if ((Read-WOKey ((T 'Supprimer {0} dossier(s) de journaux ? (O/N) ') -f $plan.Count) @('O', 'N')) -eq 'O') {
                    $r = Invoke-WOPurge $plan
                    Write-Host ''
                    Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink ((T '{0} dossier(s) supprimé(s), {1} libéré(s).') -f $r.Removed, (Format-WOSize $r.Freed)) 'ok'))
                    if ($r.Failed) { Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ((T '{0} dossier(s) non supprimé(s) (fichier ouvert ou dossier inattendu).') -f $r.Failed) 'warn')) }
                    Wait-WOKey
                }
            }
            default { return }
        }
    }
}

function Test-WOWidgetsPolicySet {
    $v = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -ErrorAction SilentlyContinue).AllowNewsAndInterests
    return ($null -ne $v -and [int]$v -eq 0)
}

function Start-WOWidgetsGuide {
    # Démarche gpedit pour la stratégie Widgets : la clé est verrouillée par le pilote UCPD de Windows,
    # aucun script ne peut l'écrire, seul l'Éditeur de stratégie de groupe locale y arrive.
    while ($true) {
        $done = Test-WOWidgetsPolicySet
        Write-WOTitle (T 'Widgets : stratégie de groupe') $(if ($done) { (T 'fait') } else { (T 'à faire à la main') })
        Write-Host ''
        if ($done) {
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink (T 'La stratégie « Autoriser les widgets » est désactivée : IA-06 est complet.') 'ok'))
            Write-Host ('  ' + (Ink (T '  Si l''icône Widgets reste dans la barre des tâches, ferme puis rouvre ta session.') 'dim'))
            Write-Host ''
            Write-WOAction 'R' (T 'Retour') '' 'faint'
            Write-WOFooter (T 'Échap pour revenir') (T 'Shushwin › Widgets')
            $null = Read-WOKey '' @('R')
            return
        }
        Write-Host ('  ' + (Ink (T 'Pourquoi à la main : ') 'dim') + (Ink (T 'Windows protège cette clé (pilote UCPD). PowerShell et reg.exe sont refusés, même en admin ; seul gpedit peut l''écrire.') 'soft'))
        Write-Host ('  ' + (Ink (T 'Ce que ça change : ') 'dim') + (Ink (T 'les applis Widgets sont déjà supprimées ; la stratégie empêche Windows de les remettre et retire le bouton.') 'soft'))

        Write-WOSection (T 'Démarche') (T '5 étapes')
        $steps = @(
            @((T 'Ouvrir l''éditeur'), (T 'touche O ci-dessous (accord administrateur demandé), ou Win + R, taper gpedit.msc, Entrée.')),
            @((T 'Descendre dans l''arbre de gauche'), (T 'Configuration ordinateur > Modèles d''administration > Composants Windows > Widgets (dossiers à déplier avec la flèche ; Widgets est vers le bas de la liste, par ordre alphabétique).')),
            @((T 'Ouvrir le réglage'), (T 'dans le volet de droite, double-cliquer sur « Autoriser les widgets » (état actuel : Non configuré).')),
            @((T 'Le désactiver'), (T 'cocher « Désactivé » en haut à gauche, puis cliquer sur OK. Surtout pas « Activé ».')),
            @((T 'Vérifier'), (T 'fermer gpedit, revenir ici et appuyer sur V : l''écran doit passer à « fait ». Fermer et rouvrir la session pour que la barre des tâches suive.'))
        )
        $n = 1
        foreach ($s in $steps) {
            Write-Host ('  ' + (Ink (' {0} ' -f $n) 'pink!') + ' ' + (Ink $s[0] 'text!'))
            foreach ($line in (Split-WOWrap $s[1] ((Get-WOWidth) - 10))) { Write-Host ('       ' + (Ink $line 'soft')) }
            $n++
        }
        Write-Host ''
        Write-Host ('  ' + (Ink (T 'À éviter : ') 'warn') + (Ink (T 'ne touche à rien d''autre dans gpedit, surtout pas sous « Device Guard » ou « Sécurité Windows » (FACEIT).') 'soft'))

        Write-WOSection (T 'Actions')
        Write-WOAction 'O' (T 'Ouvrir gpedit') (T 'Éditeur de stratégie de groupe locale, en administrateur') 'cyan'
        Write-WOAction 'V' (T 'Revérifier') (T 'relit la stratégie après ton passage dans gpedit') 'cyan'
        Write-Host ''
        Write-WOAction 'R' (T 'Retour') '' 'faint'
        Write-WOFooter (T 'une touche pour choisir · Échap pour revenir') (T 'Shushwin › Widgets')
        switch (Read-WOKey '' @('O', 'V', 'R')) {
            'O' {
                $gp = Join-Path $env:SystemRoot 'System32\gpedit.msc'
                if (-not (Test-Path -LiteralPath $gp)) {
                    Write-Host ''
                    Write-Host (T '  gpedit.msc est introuvable (Windows Famille ?) : cette démarche demande Windows Pro.') -ForegroundColor Red
                    Wait-WOKey
                }
                else {
                    try { $null = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\mmc.exe') -ArgumentList "`"$gp`"" -Verb RunAs }
                    catch {
                        Write-Host ''
                        Write-Host (T '  Accord administrateur refusé : gpedit n''a pas été ouvert.') -ForegroundColor Red
                        Wait-WOKey
                    }
                }
            }
            'V' { }
            default { return }
        }
    }
}

function Start-WOUsageScreen {
    # Choix de l'usage : au premier lancement, puis touche U. Enregistré dans backups\settings.json.
    param([switch]$First)
    Write-WOTitle (T 'Usage de ce PC') $(if ($First) { (T 'premier lancement') } else { (T 'actuel : ') + (Get-WOUsageLabel) })
    Write-Host ''
    Write-Host ('  ' + (Ink (T 'Les profils et la vérification s''adaptent à l''usage. Les garde-fous de sécurité restent actifs dans les deux cas.') 'dim'))
    Write-WOSection 'Usage'
    # Touches selon la langue (J/B en français, G/O en anglais) ; les quatre sont acceptées.
    $kg = if ($script:WOLang -eq 'fr') { 'J' } else { 'G' }
    $ko = if ($script:WOLang -eq 'fr') { 'B' } else { 'O' }
    Write-WOAction $kg (T 'Jeu') (T 'Haute performance, Mode Jeu, souris, USB en plus ; contrôle FACEIT et Vanguard') 'pink'
    Write-WOAction $ko (T 'Bureautique') (T 'vie privée, IA, interface, nettoyage, sécurité ; aucun réglage de jeu') 'cyan'
    $keys = @('J', 'B', 'G', 'O')
    if (-not $First) { Write-Host ''; Write-WOAction 'R' (T 'Retour') '' 'faint'; $keys += 'R' }
    Write-WOFooter (T 'une touche pour choisir') (T 'Shushwin › Usage')
    switch (Read-WOKey '' $keys) {
        { $_ -in 'J', 'G' } { $script:WOUsage = 'gaming' }
        { $_ -in 'B', 'O' } { $script:WOUsage = 'office' }
        default { return }
    }
    Set-WOSetting 'usage' $script:WOUsage
    $script:WOGuardDirty = $true
}

function Start-WOMenu {
    $catalog = @(Get-WOCatalog)
    if (-not (Get-WOSettings).usage -and -not $script:BoundParams.ContainsKey('Usage')) { Start-WOUsageScreen -First }
    while ($true) {
        $profiles = @{ safe = @(Get-WOProfileIds 'safe'); full = @(Get-WOProfileIds 'full') }
        $script:WO.LogFile = $null
        if ($script:WOGuardDirty -or -not $script:WOGuard) {
            $script:WOGuard = Get-WOGuardChecks
            $script:WOGuardDirty = $false
        }
        Show-WOMainMenu $profiles $catalog.Count
        $keys = @('1', '2', '3', 'U', 'V', '4', '5', '6', '7', 'L', 'Q')
        if (-not $script:WOSys.IsAdmin) { $keys += 'A' }
        if (-not (Test-WOWidgetsPolicySet)) { $keys += 'W' }
        switch (Read-WOKey '' $keys) {
            'W' { Start-WOWidgetsGuide }
            'L' {
                # Les textes sont lus au chargement des fichiers : Start.ps1 relance le menu dans la nouvelle langue.
                Set-WOSetting 'lang' $(if ($script:WOLang -eq 'fr') { 'en' } else { 'fr' })
                $script:WORestartMenu = $true
                Clear-Host; return
            }
            '1' { Start-WOProfileScreen $catalog 'safe' }
            '2' { Start-WOProfileScreen $catalog 'full' }
            'U' { Start-WOUsageScreen }
            '3' { Start-WOBrowser $catalog $profiles }
            '4' {
                Write-WOTitle (T 'Rapport') ((T 'lecture seule · ') + (Get-Date -Format 'dd/MM/yyyy HH:mm'))
                $script:WOLastReportHtml = $null
                Start-WOReport -Screen
                $script:WOGuardDirty = $true
                if ($script:WOLastReportHtml) {
                    Write-WOActions @('H', (T 'ouvrir le rapport HTML'), 'R', (T 'retour'))
                    if ((Read-WOKey '' @('H', 'R', 'ENTER')) -eq 'H') { Start-Process $script:WOLastReportHtml }
                }
                else { Wait-WOKey }
            }
            '5' { Start-WOAppsScreen }
            '6' { Start-WORollbackScreen }
            '7' { Start-WOBackupsScreen }
            'A' { if (Start-WOAdminMenu) { Clear-Host; return } }
            'V' { Start-WOCheckScreen $catalog }
            'Q' { Clear-Host; return }
        }
    }
}
