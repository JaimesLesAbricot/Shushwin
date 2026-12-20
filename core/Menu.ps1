# Shushwin - menu interactif : écrans, tableaux et saisie.
# Principe : chaque écran analyse d'abord le PC, montre ce qui est en place et ce qui reste,
# puis n'applique que ce qui reste à faire. Rendu : core\Style.ps1.

$script:WORiskInk = @{ vert = 'ok'; orange = 'warn'; rouge = 'err' }
$script:WOStateInk = @{
    done    = @('en place', 'ok')
    todo    = @('à faire', 'todo')
    unknown = @('à vérifier', 'warn')
    skip    = @('non concerné', 'faint')
    info    = @('lecture seule', 'dim')
    refused = @('refusé', 'err')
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

# ---------------------------------------------------------------- Mise en page

function Get-WOWidth {
    # Largeur utile (sans les marges de 2 caractères).
    $w = 0
    try { $w = $Host.UI.RawUI.WindowSize.Width } catch { }
    if ($w -lt 80) { $w = 100 }
    return ([Math]::Min($w, 128) - 4)
}

function Format-WOFit {
    param([string]$Text, [int]$Width)
    if ($Width -lt 2) { return '' }
    if ($Text.Length -gt $Width) { $Text = $Text.Substring(0, $Width - 1) + '…' }
    return $Text.PadRight($Width)
}

function Write-WORow {
    param([object[]]$Parts, [int]$Width = 0)
    Write-Host ('  ' + (Join-WOParts $Parts $Width))
}

function Get-WOBadge {
    param([string]$Key, $Bg = 'violet')
    return (Ink " $Key " 'ink!' $Bg)
}

function Write-WOTitle {
    # En-tête d'écran : losange, titre en dégradé, info à droite, filet en dégradé.
    param([string]$Title, [string]$Right = '')
    Clear-Host
    $w = Get-WOWidth
    Write-Host ''
    $t = $Title.ToUpper()
    $pad = [Math]::Max(2, $w - 2 - $t.Length - $Right.Length)
    Write-Host ('  ' + (Ink '◆ ' 'pink') + (Format-WOGradient $t $w -Offset 2) + (' ' * $pad) + (Ink $Right 'dim'))
    Write-Host ('  ' + (Format-WOGradient ('━' * $w) $w))
}

function Write-WOSection {
    param([string]$Title, [string]$Right = '')
    $w = Get-WOWidth
    $label = $Title.ToUpper()
    $tail = if ($Right) { ' ' + $Right } else { '' }
    Write-Host ''
    Write-Host ('  ' + (Ink $label 'violet!') + (Ink (' ' + ('─' * [Math]::Max(2, $w - $label.Length - $tail.Length - 1))) 'faint') + (Ink $tail 'dim'))
}

function Write-WOActions {
    param([string[]]$Pairs)
    $line = ''
    for ($i = 0; $i -lt $Pairs.Count; $i += 2) {
        if ($i) { $line += '    ' }
        $line += (Get-WOBadge $Pairs[$i]) + ' ' + (Ink $Pairs[$i + 1] 'soft')
    }
    Write-Host ''
    Write-Host ('  ' + $line)
}

function Write-WOAction {
    param([string]$Key, [string]$Label, [string]$Hint = '', $Bg = 'violet')
    Write-Host ('   ' + (Get-WOBadge $Key $Bg) + '  ' + (Ink $Label.PadRight(24) 'text!') + (Ink $Hint 'dim'))
}

function Write-WOFooter {
    param([string]$Left, [string]$Right = 'Shushwin')
    $w = Get-WOWidth
    Write-Host ''
    $pad = [Math]::Max(1, $w - $Left.Length - $Right.Length - 2)
    Write-Host ('  ' + (Ink (' ' + $Left + (' ' * $pad)) 'dim' 'panel') + (Ink ($Right + ' ') 'violet' 'panel'))
}

function Write-WOEmpty {
    param([string]$Text)
    Write-Host ''
    Write-Host ('  ' + (Ink '○ ' 'faint') + (Ink $Text 'dim'))
}

# ---------------------------------------------------------------- Rapport

function Split-WOWrap {
    # Coupe un texte en lignes de largeur maximale, entre les mots.
    param([string]$Text, [int]$Width)
    if ($Width -lt 10) { $Width = 10 }
    $lines = @()
    $cur = ''
    foreach ($word in ($Text -split ' ')) {
        if ($cur -and ($cur.Length + 1 + $word.Length) -gt $Width) { $lines += $cur; $cur = $word }
        else { $cur = if ($cur) { "$cur $word" } else { $word } }
        while ($cur.Length -gt $Width) { $lines += $cur.Substring(0, $Width); $cur = $cur.Substring($Width) }
    }
    if ($cur) { $lines += $cur }
    return , $lines
}

$script:WOItemInk = @{
    OK   = @('● ', 'ok', 'text')
    INFO = @('● ', 'violet', 'soft')
    WARN = @('▲ ', 'warn', 'warn')
    ERR  = @('■ ', 'err', 'err')
    SKIP = @('○ ', 'faint', 'dim')
}

function Write-WOReportRow {
    # Libellé aligné en colonne, valeur sur le reste de la ligne (repliée si longue), conseil dessous.
    param($Row, [int]$LabelWidth)
    $w = Get-WOWidth
    $ink = $script:WOItemInk[$Row.Level]
    $indent = if ($Row.Sub) { '      ' } else { '   ' }
    $labelW = $LabelWidth - ($indent.Length - 3)
    $valueCol = 2 + $indent.Length + 2 + $labelW + 2
    $valueW = [Math]::Max(20, $w + 2 - $valueCol)
    $label = Format-WOFit $Row.Label $labelW
    $labelInk = if ($Row.Sub) { 'dim' } else { 'text!' }
    $vals = Split-WOWrap $Row.Value $valueW
    Write-Host ('  ' + $indent + (Ink $ink[0] $ink[1]) + (Ink $label $labelInk) + '  ' + (Ink $vals[0] $ink[2]))
    for ($i = 1; $i -lt $vals.Count; $i++) { Write-Host ((' ' * $valueCol) + (Ink $vals[$i] $ink[2])) }
    if ($Row.Advice) {
        $adv = Split-WOWrap $Row.Advice ($valueW - 2)
        $advInk = if ($Row.Level -in 'WARN', 'ERR') { 'soft' } else { 'dim' }
        Write-Host ((' ' * $valueCol) + (Ink '↳ ' 'faint') + (Ink $adv[0] $advInk))
        for ($i = 1; $i -lt $adv.Count; $i++) { Write-Host ((' ' * ($valueCol + 2)) + (Ink $adv[$i] $advInk)) }
    }
}

function Write-WOReportSection {
    param([string]$Title, [object[]]$Rows, [int]$LabelWidth)
    $alerts = @($Rows | Where-Object { $_.Level -in 'WARN', 'ERR' }).Count
    $right = if ($alerts) { "▲ $alerts à surveiller" } else { '✓ rien à signaler' }
    Write-WOSection $Title $right
    Write-Host ''
    foreach ($r in $Rows) { Write-WOReportRow $r $LabelWidth }
}

# ---------------------------------------------------------------- Saisie

function Read-WOKey {
    # Une touche, sans Entrée. Échap vaut R (retour) ou Q (quitter) si l'écran les propose.
    param([string]$Prompt = '', [string[]]$Allowed)
    Write-Host ''
    Write-Host ('  ' + (Ink '❯ ' 'pink!') + (Ink $Prompt 'soft')) -NoNewline
    while ($true) {
        $ch = $null
        try {
            $k = [Console]::ReadKey($true)
            $ch = switch ($k.Key) { 'Enter' { 'ENTER' } 'Escape' { 'ESC' } default { ([string]$k.KeyChar).ToUpper() } }
        }
        catch {
            $line = [string](Read-Host)
            $ch = if ($line.Trim()) { $line.Trim().Substring(0, 1).ToUpper() } else { 'ENTER' }
        }
        if ($ch -eq 'ESC') { foreach ($c in 'R', 'Q') { if ($Allowed -contains $c) { $ch = $c; break } } }
        if (-not $Allowed -or $Allowed -contains $ch) {
            Write-Host (Ink $(if ($ch.Length -eq 1) { $ch } else { '' }) 'text!')
            return $ch
        }
    }
}

function Read-WOLine {
    param([string]$Prompt = '')
    Write-Host ''
    Write-Host ('  ' + (Ink '❯ ' 'pink!') + (Ink $Prompt 'soft')) -NoNewline
    return ([string](Read-Host)).Trim()
}

function Wait-WOKey {
    $null = Read-WOKey 'une touche pour revenir' $null
}

function ConvertFrom-WONumbers {
    # « 1,3 5-7 » -> 1, 3, 5, 6, 7 (limité à 1..Max).
    param([string]$Text, [int]$Max)
    $out = @()
    foreach ($p in ($Text -split '[,; ]+' | Where-Object { $_ })) {
        if ($p -match '^(\d+)-(\d+)$') {
            $a = [int]$Matches[1]; $b = [int]$Matches[2]
            if ($a -gt $b) { $a, $b = $b, $a }
            $out += $a..$b
        }
        elseif ($p -match '^\d+$') { $out += [int]$p }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $Max } | Select-Object -Unique)
}

# ---------------------------------------------------------------- Données affichées

function Get-WOShortCpu {
    return (($script:WOSys.CpuName -replace '\((R|TM)\)', '' -replace '^(AMD|Intel)\s+', '' -replace '\s+\d+-Core Processor$', '') -replace '\s+', ' ').Trim()
}

function Get-WOShortBoard {
    $b = $script:WOSys.Board -replace '^ASUSTeK COMPUTER INC\.', 'ASUS' -replace '^Micro-Star International Co\., Ltd\.', 'MSI' -replace '^Gigabyte Technology Co\., Ltd\.', 'Gigabyte'
    return ($b -replace '\s+', ' ').Trim()
}

function Get-WOShortGpus {
    return (@($script:WOSys.Gpus | ForEach-Object { (($_ -replace '\((R|TM)\)', '' -replace '^\s*(AMD|NVIDIA|Intel)\s+', '') -replace '\s+', ' ').Trim() }) -join ' + ')
}

function Get-WOEditionName {
    switch ($script:WOSys.Edition) {
        'Professional' { return 'Pro' } 'Core' { return 'Famille' } 'Enterprise' { return 'Entreprise' } 'Education' { return 'Éducation' }
        default { return $script:WOSys.Edition }
    }
}

function Format-WOIdList {
    param([string[]]$Ids, [int]$Max = 4)
    if ($Ids.Count -le $Max) { return ($Ids -join ', ') }
    return ('{0} … (+{1})' -f (($Ids | Select-Object -First ($Max - 1)) -join ', '), ($Ids.Count - $Max + 1))
}

function Get-WOSessions {
    # Applications réelles enregistrées dans backups, la plus récente d'abord.
    param([int]$First = 0)
    $list = @()
    $dirs = @(Get-ChildItem -LiteralPath (Join-Path $script:WO.Root 'backups') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d{8}-\d{6}-application$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'state.json')) } |
        Sort-Object Name -Descending)
    foreach ($d in $dirs) {
        $entries = @()
        try { $entries = @(Read-WOJson (Join-Path $d.FullName 'state.json')) } catch { }
        $list += [pscustomobject]@{
            Path       = $d.FullName
            Date       = [datetime]::ParseExact($d.Name.Substring(0, 15), 'yyyyMMdd-HHmmss', $null)
            Changes    = $entries.Count
            Tweaks     = @($entries | ForEach-Object { $_.tweak } | Select-Object -Unique)
            RolledBack = (Test-Path -LiteralPath (Join-Path $d.FullName 'annulation.log'))
        }
        if ($First -and $list.Count -ge $First) { break }
    }
    return $list
}

function Get-WOProfileLabel {
    param([string]$Id, $Profiles)
    if ($Profiles.Prudent -contains $Id) { return 'Prudent' }
    if ($Profiles.Complet -contains $Id) { return 'Complet' }
    return 'hors profil'
}

function Get-WOCounts {
    param([object[]]$Statuses)
    $c = [ordered]@{ done = 0; todo = 0; skip = 0; info = 0 }
    foreach ($st in $Statuses) {
        switch ($st.State) {
            'done' { $c.done++ } 'todo' { $c.todo++ } 'unknown' { $c.todo++ } 'skip' { $c.skip++ } default { $c.info++ }
        }
    }
    return $c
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
        @('Windows 11 silencieux et optimisé', 'soft'),
        @(('v{0} · jeu · dev · FACEIT' -f $script:WOVersion), 'dim'),
        @((Get-Date -Format 'dddd d MMMM, HH:mm'), 'faint'),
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
    param($Checks, [int]$Inner)
    $items = @(
        @('Secure Boot', 'Secure Boot (FACEIT)'), @('TPM 2.0', 'TPM 2.0 (FACEIT)'),
        @('VBS', 'VBS actif (FACEIT)'), @('HVCI', 'Intégrité de la mémoire (HVCI)'),
        @('IOMMU', 'Protection DMA / IOMMU (FACEIT)'), @('Service', 'Service FACEIT')
    )
    $dot = @{ OK = 'ok'; WARN = 'warn'; KO = 'err'; '?' = 'faint'; INFO = 'faint' }
    $col = [int][Math]::Floor($Inner / 2)
    $lines = @()
    for ($i = 0; $i -lt $items.Count; $i += 2) {
        $parts = @()
        foreach ($it in $items[$i], $items[$i + 1]) {
            $c = @($Checks | Where-Object { $_.Name -eq $it[1] })[0]
            $st = if ($c) { $c.Status } else { '?' }
            $name = $it[0] + $(if ($st -eq '?') { ' (admin)' } else { '' })
            $parts += @('● ', $dot[$st], $name.PadRight($col - 2), $(if ($st -eq '?') { 'dim' } else { 'text' }))
        }
        $lines += , $parts
    }
    $bad = @($Checks | Where-Object { $_.Status -in 'KO', 'WARN' -and $_.Name -ne 'Droits administrateur' })
    if ($bad.Count) { $lines += , @('▲ ', 'warn', ('{0} alerte(s) : {1}' -f $bad.Count, (($bad | ForEach-Object { $_.Name }) -join ', ')), 'warn') }
    else { $lines += , @('✓ ', 'ok!', 'compatible FACEIT', 'ok') }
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
        , @('Carte    ', 'dim', (Get-WOShortBoard), 'text')
        , @('CPU      ', 'dim', (Get-WOShortCpu), 'text')
        , @('GPU      ', 'dim', (Get-WOShortGpus), 'text')
        , @('Windows  ', 'dim', ('11 {0} {1}' -f (Get-WOEditionName), $s.DisplayVersion), 'text', (' · {0}.{1} · {2}' -f $s.Build, $s.UBR, $(if ($s.IsInsider) { 'Insider' } else { 'stable' })), 'dim')
    )
    $faceit = @(Get-WOFaceitLines $script:WOGuard ($rw - 4))
    $h = [Math]::Max($sysLines.Count, $faceit.Count)
    $left = @(New-WOBox 'Machine' $sysLines $lw $h 'cyan')
    $right = @(New-WOBox 'FACEIT' $faceit $rw $h 'pink')
    for ($i = 0; $i -lt $left.Count; $i++) { Write-Host ('  ' + $left[$i] + '  ' + $right[$i]) }

    $last = @(Get-WOSessions -First 1)
    $lastText = if ($last.Count) {
        $l = $last[0]
        '{0:dd/MM/yyyy HH:mm} · {1} modification(s) · {2}{3}' -f $l.Date, $l.Changes, (Format-WOIdList $l.Tweaks 3), $(if ($l.RolledBack) { ' · annulée' } else { '' })
    }
    else { 'aucune pour l''instant' }
    $rights = if ($s.IsAdmin) { @('administrateur', 'ok') } else { @('standard (A : admin)', 'warn') }
    $rightLen = 8 + $rights[0].Length
    # La ligne tient toujours sur une seule ligne : le texte de gauche est raccourci si la fenêtre est étroite.
    $room = $w - $rightLen - 2 - 24
    if ($lastText.Length -gt $room) { $lastText = (Format-WOFit $lastText $room).TrimEnd() }
    $leftLen = 2 + 22 + $lastText.Length
    Write-Host ''
    Write-Host ('  ' + (Join-WOParts @('▸ ', 'violet', 'Dernière application  ', 'dim', $lastText, 'soft')) + (' ' * [Math]::Max(2, $w - $leftLen - $rightLen)) + (Join-WOParts @('Droits  ', 'dim', $rights[0], $rights[1])))
    $chk = Read-WOCheckState
    if ($chk) {
        $when = try { ([datetime]$chk.checked).ToString('dd/MM/yyyy HH:mm') } catch { '?' }
        $nd = @($chk.drift | Where-Object { $_ }).Count
        $res = if ($nd) { @(('{0} réglage(s) défait(s) : {1}' -f $nd, (Format-WOIdList @($chk.drift) 4)), 'warn') } else { @('tout ce qui était en place l''est toujours', 'ok') }
        Write-Host ('  ' + (Join-WOParts @('▸ ', 'violet', 'Dernière vérification ', 'dim', "$when · ", 'soft', $res[0], $res[1]) ($w - 2)))
    }

    Write-WOSection 'Optimiser'
    Write-WOAction '1' 'Profil Prudent' ("{0} réglages sans risque, pour n'importe quel PC" -f $Profiles.Prudent.Count)
    Write-WOAction '2' 'Profil Complet' ('{0} réglages, taillé pour ce PC (jeu et dev)' -f $Profiles.Complet.Count)
    Write-WOAction '3' 'Choix libre' ('les {0} réglages, module par module, hors profil compris' -f $CatalogCount)
    Write-WOSection 'Outils'
    Write-WOAction 'V' 'Vérifier' 'état de tes optimisations : en place, défaites par Windows, à faire' 'cyan'
    Write-WOAction '4' 'Rapport' 'garde-fous, pilotes, BIOS, stabilité, SSD, réseau, conseils CS2' 'cyan'
    Write-WOAction '5' 'Applications' 'installer des logiciels avec winget' 'cyan'
    Write-WOAction '6' 'Annuler' 'revenir sur une application précédente' 'cyan'
    Write-WOAction '7' 'Sauvegardes' 'inventaire, purge des vieux journaux, ouvrir le dossier' 'cyan'
    if (-not (Test-WOWidgetsPolicySet)) { Write-WOAction 'W' 'Widgets (gpedit)' 'la seule étape à faire à la main : démarche pas à pas' 'warn' }
    if (-not $s.IsAdmin) { Write-WOAction 'A' 'Passer en admin' 'rouvre le menu en administrateur : tout se lit, plus d''accord à chaque application' 'pink' }
    Write-Host ''
    Write-WOAction 'Q' 'Quitter' '' 'faint'
    Write-WOFooter 'une touche pour choisir · Échap pour quitter' 'Shushwin'
}

function Start-WOAdminMenu {
    # Rouvre le menu dans une fenêtre administrateur ; $true si elle a démarré (cette fenêtre se ferme alors).
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script:WOStartPath`"")
    Write-Host ''
    Write-Host '  Windows va demander l''accord administrateur ; le menu s''ouvre dans une nouvelle fenêtre.' -ForegroundColor Yellow
    try {
        $null = Start-Process -FilePath $winPs -ArgumentList $list -Verb RunAs -WorkingDirectory $script:WO.Root
        return $true
    }
    catch {
        Write-Host '  Accord administrateur refusé : le menu reste en mode standard.' -ForegroundColor Red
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
        Write-WOTitle 'Sauvegardes' ('{0} dossiers · {1}' -f $inv.Count, (Format-WOSize $total))
        Write-Host ''
        Write-Host ('  ' + (Ink ('{0,-28}{1,9}{2,12}{3,12}' -f 'Type', 'Dossiers', 'Taille', 'À purger') 'dim'))
        Write-Host ('  ' + (Ink ('─' * 61) 'faint'))
        $kinds = @($script:WOBackupKindLabels.Keys) + @($inv | ForEach-Object { $_.Kind } | Where-Object { $script:WOBackupKindLabels.Keys -notcontains $_ } | Select-Object -Unique)
        foreach ($k in $kinds) {
            $items = @($inv | Where-Object { $_.Kind -eq $k })
            if (-not $items.Count) { continue }
            $label = if ($script:WOBackupKindLabels.Contains($k)) { $script:WOBackupKindLabels[$k] } else { $k }
            $size = Format-WOSize ([int64](($items | Measure-Object Size -Sum).Sum))
            $purge = @($plan | Where-Object { $_.Kind -eq $k }).Count
            $tail = if ($script:WOPurgeableKinds -contains $k) { Ink ('{0,12}' -f $purge) $(if ($purge) { 'warn' } else { 'dim' }) } else { Ink ('{0,12}' -f 'gardés') 'ok' }
            Write-Host ('  ' + (Ink ('{0,-28}' -f $label) 'text') + (Ink ('{0,9}{1,12}' -f $items.Count, $size) 'soft') + $tail)
        }
        Write-Host ''
        Write-Host ('  ' + (Ink '● ' 'cyan') + (Ink ('La purge garde les {0} plus récents de chaque type de journal. Les applications (nécessaires pour annuler) et les installations ne sont jamais supprimées.' -f $keep) 'dim'))

        Write-WOSection 'Actions'
        if ($plan.Count) {
            $freed = Format-WOSize ([int64](($plan | Measure-Object Size -Sum).Sum))
            Write-WOAction 'P' 'Purger' ('supprime {0} vieux journal(aux), libère {1}' -f $plan.Count, $freed) 'warn'
        }
        Write-WOAction 'O' 'Ouvrir le dossier' 'backups dans l''Explorateur' 'cyan'
        Write-Host ''
        Write-WOAction 'Q' 'Retour' '' 'faint'
        Write-WOFooter 'une touche pour choisir · Échap pour revenir' 'Shushwin › Sauvegardes'
        $keys = @('O', 'Q'); if ($plan.Count) { $keys += 'P' }
        switch (Read-WOKey '' $keys) {
            'O' { Invoke-Item -LiteralPath (Join-Path $script:WO.Root 'backups') }
            'P' {
                if ((Read-WOKey ('Supprimer {0} dossier(s) de journaux ? (O/N) ' -f $plan.Count) @('O', 'N')) -eq 'O') {
                    $r = Invoke-WOPurge $plan
                    Write-Host ''
                    Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink ('{0} dossier(s) supprimé(s), {1} libéré(s).' -f $r.Removed, (Format-WOSize $r.Freed)) 'ok'))
                    if ($r.Failed) { Write-Host ('  ' + (Ink '▲ ' 'warn') + (Ink ('{0} dossier(s) non supprimé(s) (fichier ouvert ou dossier inattendu).' -f $r.Failed) 'warn')) }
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
        Write-WOTitle 'Widgets : stratégie de groupe' $(if ($done) { 'fait' } else { 'à faire à la main' })
        Write-Host ''
        if ($done) {
            Write-Host ('  ' + (Ink '✓ ' 'ok!') + (Ink 'La stratégie « Autoriser les widgets » est désactivée : IA-06 est complet.' 'ok'))
            Write-Host ('  ' + (Ink '  Si l''icône Widgets reste dans la barre des tâches, ferme puis rouvre ta session.' 'dim'))
            Write-Host ''
            Write-WOAction 'Q' 'Retour' '' 'faint'
            Write-WOFooter 'une touche pour choisir' 'Shushwin'
            $null = Read-WOKey '' @('Q')
            return
        }
        Write-Host ('  ' + (Ink 'Pourquoi à la main : ' 'dim') + (Ink 'Windows protège cette clé (pilote UCPD). PowerShell et reg.exe sont refusés, même en admin ; seul gpedit peut l''écrire.' 'soft'))
        Write-Host ('  ' + (Ink 'Ce que ça change : ' 'dim') + (Ink 'les applis Widgets sont déjà supprimées ; la stratégie empêche Windows de les remettre et retire le bouton.' 'soft'))

        Write-WOSection 'Démarche' '5 étapes'
        $steps = @(
            @('Ouvrir l''éditeur', 'touche O ci-dessous (accord administrateur demandé), ou Win + R, taper gpedit.msc, Entrée.'),
            @('Descendre dans l''arbre de gauche', 'Configuration ordinateur > Modèles d''administration > Composants Windows > Widgets (dossiers à déplier avec la flèche ; Widgets est vers le bas de la liste, par ordre alphabétique).'),
            @('Ouvrir le réglage', 'dans le volet de droite, double-cliquer sur « Autoriser les widgets » (état actuel : Non configuré).'),
            @('Le désactiver', 'cocher « Désactivé » en haut à gauche, puis cliquer sur OK. Surtout pas « Activé ».'),
            @('Vérifier', 'fermer gpedit, revenir ici et appuyer sur R : l''écran doit passer à « fait ». Fermer et rouvrir la session pour que la barre des tâches suive.')
        )
        $n = 1
        foreach ($s in $steps) {
            Write-Host ('  ' + (Ink (' {0} ' -f $n) 'pink!') + ' ' + (Ink $s[0] 'text!'))
            foreach ($line in (Split-WOWrap $s[1] ((Get-WOWidth) - 10))) { Write-Host ('       ' + (Ink $line 'soft')) }
            $n++
        }
        Write-Host ''
        Write-Host ('  ' + (Ink 'À éviter : ' 'warn') + (Ink 'ne touche à rien d''autre dans gpedit, surtout pas sous « Device Guard » ou « Sécurité Windows » (FACEIT).' 'soft'))

        Write-WOSection 'Actions'
        Write-WOAction 'O' 'Ouvrir gpedit' 'Éditeur de stratégie de groupe locale, en administrateur' 'cyan'
        Write-WOAction 'R' 'Revérifier' 'relit la stratégie après ton passage dans gpedit' 'cyan'
        Write-Host ''
        Write-WOAction 'Q' 'Retour' '' 'faint'
        Write-WOFooter 'une touche pour choisir · Échap pour revenir' 'Shushwin'
        switch (Read-WOKey '' @('O', 'R', 'Q')) {
            'O' {
                $gp = Join-Path $env:SystemRoot 'System32\gpedit.msc'
                if (-not (Test-Path -LiteralPath $gp)) {
                    Write-Host ''
                    Write-Host '  gpedit.msc est introuvable (Windows Famille ?) : cette démarche demande Windows Pro.' -ForegroundColor Red
                    Wait-WOKey
                }
                else {
                    try { $null = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\mmc.exe') -ArgumentList "`"$gp`"" -Verb RunAs }
                    catch {
                        Write-Host ''
                        Write-Host '  Accord administrateur refusé : gpedit n''a pas été ouvert.' -ForegroundColor Red
                        Wait-WOKey
                    }
                }
            }
            'R' { }
            default { return }
        }
    }
}

function Start-WOMenu {
    $catalog = @(Get-WOCatalog)
    $profiles = @{ Prudent = @(Get-WOProfileIds 'Prudent'); Complet = @(Get-WOProfileIds 'Complet') }
    while ($true) {
        $script:WO.LogFile = $null
        if ($script:WOGuardDirty -or -not $script:WOGuard) {
            $script:WOGuard = Get-WOGuardChecks
            $script:WOGuardDirty = $false
        }
        Show-WOMainMenu $profiles $catalog.Count
        $keys = @('1', '2', '3', 'V', '4', '5', '6', '7', 'Q')
        if (-not $script:WOSys.IsAdmin) { $keys += 'A' }
        if (-not (Test-WOWidgetsPolicySet)) { $keys += 'W' }
        switch (Read-WOKey '' $keys) {
            'W' { Start-WOWidgetsGuide }
            '1' { Start-WOProfileScreen $catalog 'Prudent' }
            '2' { Start-WOProfileScreen $catalog 'Complet' }
            '3' { Start-WOBrowser $catalog $profiles }
            '4' { Write-WOTitle 'Rapport' ('lecture seule · ' + (Get-Date -Format 'dd/MM/yyyy HH:mm')); Start-WOReport -Screen; $script:WOGuardDirty = $true; Wait-WOKey }
            '5' { Start-WOAppsScreen }
            '6' { Start-WORollbackScreen }
            '7' { Start-WOBackupsScreen }
            'A' { if (Start-WOAdminMenu) { Clear-Host; return } }
            'V' { Start-WOCheckScreen $catalog }
            'Q' { Clear-Host; return }
        }
    }
}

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
