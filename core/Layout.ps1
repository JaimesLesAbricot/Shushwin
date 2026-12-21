# Shushwin - briques d'affichage du menu : mise en page, rendu du rapport, saisie, données affichées.
# Rendu des couleurs et cadres : core\Style.ps1.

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
    # Description coupée à la largeur de la fenêtre (3 + badge 3 + 2 + libellé 24 = 32 colonnes avant) :
    # sinon la fin passe seule à la ligne suivante.
    $max = 0
    try { $max = $Host.UI.RawUI.WindowSize.Width - 33 } catch { }
    if ($max -gt 10 -and $Hint.Length -gt $max) { $Hint = $Hint.Substring(0, $max - 1) + '…' }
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
    $right = if ($alerts) { (T '▲ {0} à surveiller' $alerts) } else { (T '✓ rien à signaler') }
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
        # Confirmation O/N : Y (yes) vaut O, pour l'anglais.
        if ($ch -eq 'Y' -and $Allowed -contains 'O' -and $Allowed -contains 'N' -and $Allowed -notcontains 'Y') { $ch = 'O' }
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
    $null = Read-WOKey (T 'une touche pour revenir') $null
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
        'Professional' { return 'Pro' } 'Core' { return (T 'Famille') } 'Enterprise' { return (T 'Entreprise') } 'Education' { return (T 'Éducation') }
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

function Get-WOUsageLabel {
    if (Test-WOGaming) { return (T 'Jeu') } return (T 'Bureautique')
}

function Get-WOProfileTitle {
    # « Jeu · Prudent », « Bureautique · Complet »…
    param([string]$Level)
    return ('{0} · {1}' -f (Get-WOUsageLabel), $(if ((ConvertTo-WOLevel $Level) -eq 'safe') { (T 'Prudent') } else { (T 'Complet') }))
}

function Get-WOProfileLabel {
    param([string]$Id, $Profiles)
    if ($Profiles.safe -contains $Id) { return (T 'Prudent') }
    if ($Profiles.full -contains $Id) { return (T 'Complet') }
    return (T 'hors profil')
}

function Get-WOCounts {
    param([object[]]$Statuses)
    # todo : à faire (lu) ; unknown : illisible sans admin, compté à part pour ne pas gonfler « à faire ».
    $c = [ordered]@{ done = 0; todo = 0; unknown = 0; skip = 0; info = 0 }
    foreach ($st in $Statuses) {
        switch ($st.State) {
            'done' { $c.done++ } 'todo' { $c.todo++ } 'unknown' { $c.unknown++ } 'skip' { $c.skip++ } default { $c.info++ }
        }
    }
    return $c
}
