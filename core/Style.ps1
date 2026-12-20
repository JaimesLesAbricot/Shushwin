# Shushwin - style console : couleurs 24 bits (séquences VT), dégradés, cadres et barres.
# Sans VT (sortie redirigée, vieille console), tout retombe sur du texte simple.

$script:WOVT = $false
$script:WOTheme = @{
    pink   = 255, 121, 198
    violet = 199, 146, 234
    cyan   = 127, 219, 255
    text   = 232, 232, 240
    soft   = 190, 192, 210
    dim    = 138, 143, 168
    faint  = 82, 86, 110
    ok     = 126, 231, 135
    todo   = 121, 192, 255
    warn   = 255, 184, 108
    err    = 255, 107, 129
    ink    = 24, 25, 36
    panel  = 40, 42, 60
}
$script:WOGradient = @('pink', 'violet', 'cyan')

function Enable-WOVirtualTerminal {
    # Active le traitement des séquences VT de la console (Windows 10 et plus).
    try {
        if (-not ('WOConsole.Native' -as [type])) {
            Add-Type -Namespace WOConsole -Name Native -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
'@ -ErrorAction Stop
        }
        $h = [WOConsole.Native]::GetStdHandle(-11)
        $mode = [uint32]0
        if (-not [WOConsole.Native]::GetConsoleMode($h, [ref]$mode)) { return ($script:WOVT = $false) }
        if (-not ($mode -band 4)) { $null = [WOConsole.Native]::SetConsoleMode($h, ($mode -bor 4)) }
        $null = [WOConsole.Native]::GetConsoleMode($h, [ref]$mode)
        $script:WOVT = [bool]($mode -band 4)
    }
    catch { $script:WOVT = $false }
    return $script:WOVT
}

function Get-WORgb {
    param($Color)
    if ($Color -is [array]) { return $Color }
    return $script:WOTheme[$Color]
}

function Ink {
    # Colore un texte. Couleur suivie de « ! » = gras. Ink 'texte' 'violet!' 'panel'
    param([string]$Text, $Fg, $Bg)
    if (-not $script:WOVT -or $Text -eq '') { return $Text }
    $e = [char]27
    $s = ''
    if ($Fg -is [string] -and $Fg.EndsWith('!')) { $s += "$e[1m"; $Fg = $Fg.TrimEnd('!') }
    if ($Fg) { $c = Get-WORgb $Fg; if ($c) { $s += "$e[38;2;$($c[0]);$($c[1]);$($c[2])m" } }
    if ($Bg) { $c = Get-WORgb $Bg; if ($c) { $s += "$e[48;2;$($c[0]);$($c[1]);$($c[2])m" } }
    return "$s$Text$e[0m"
}

function Get-WOBlend {
    # Couleur à la position T (0..1) d'un dégradé à plusieurs étapes.
    param([double]$T, [string[]]$Stops = $script:WOGradient)
    if ($Stops.Count -eq 1) { return (Get-WORgb $Stops[0]) }
    $T = [Math]::Max([double]0, [Math]::Min([double]1, $T))
    $seg = [Math]::Min($Stops.Count - 2, [int][Math]::Floor($T * ($Stops.Count - 1)))
    $frac = $T * ($Stops.Count - 1) - $seg
    $from = Get-WORgb $Stops[$seg]; $to = Get-WORgb $Stops[$seg + 1]
    $rgb = New-Object 'int[]' 3
    for ($k = 0; $k -lt 3; $k++) { $rgb[$k] = [int]($from[$k] + ($to[$k] - $from[$k]) * $frac) }
    return ,$rgb
}

function Format-WOGradient {
    # Texte en dégradé, caractère par caractère. -Span : largeur sur laquelle étaler le dégradé.
    param([string]$Text, [int]$Span = 0, [string[]]$Stops = $script:WOGradient, [int]$Offset = 0)
    if (-not $script:WOVT) { return $Text }
    if ($Span -le 1) { $Span = [Math]::Max(2, $Text.Length) }
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $ch = [string]$Text[$i]
        if ($ch -eq ' ') { [void]$sb.Append(' '); continue }
        [void]$sb.Append((Ink $ch (Get-WOBlend (($i + $Offset) / ($Span - 1)) $Stops)))
    }
    return $sb.ToString()
}

function Join-WOParts {
    # Assemble des morceaux 'texte','couleur',... en une ligne de largeur visible fixe (coupe avec « … »).
    param([object[]]$Parts, [int]$Width = 0, $Bg = $null)
    $out = ''
    $len = 0
    for ($i = 0; $i -lt $Parts.Count; $i += 2) {
        $t = [string]$Parts[$i]
        $c = if ($i + 1 -lt $Parts.Count) { $Parts[$i + 1] } else { 'text' }
        if ($Width -gt 0) {
            $room = $Width - $len
            if ($room -le 0) { break }
            if ($t.Length -gt $room) { $t = if ($room -ge 2) { $t.Substring(0, $room - 1) + '…' } else { '…' } }
        }
        $out += (Ink $t $c $Bg)
        $len += $t.Length
    }
    if ($Width -gt $len) { $out += (Ink (' ' * ($Width - $len)) $null $Bg) }
    return $out
}

function Get-WOBar {
    # Barre segmentée : Counts et Colors de même taille, Width en caractères.
    param([int[]]$Counts, [object[]]$Colors, [int]$Width, [string]$Fill = '█', [string]$Rest = '░')
    $total = 0; foreach ($n in $Counts) { $total += $n }
    if ($total -le 0) { return (Ink ($Rest * $Width) 'faint') }
    $out = ''; $acc = 0; $drawn = 0
    for ($i = 0; $i -lt $Counts.Count; $i++) {
        $acc += $Counts[$i]
        $end = [int][Math]::Round($Width * $acc / $total)
        $n = $end - $drawn
        if ($n -gt 0) { $out += (Ink ($Fill * $n) $Colors[$i]); $drawn = $end }
    }
    if ($drawn -lt $Width) { $out += (Ink ($Rest * ($Width - $drawn)) 'faint') }
    return $out
}

function New-WOBox {
    # Cadre arrondi. Lines : tableau de lignes, chacune au format de Join-WOParts. Renvoie les lignes peintes.
    param([string]$Title, [object[]]$Lines, [int]$Width, [int]$Height = 0, $Accent = 'violet')
    $inner = $Width - 4
    $top = (Ink '╭─ ' 'faint') + (Ink $Title.ToUpper() ($Accent.ToString() + '!')) + (Ink (' ' + ('─' * [Math]::Max(0, $Width - 5 - $Title.Length)) + '╮') 'faint')
    $rows = @($top)
    $count = [Math]::Max($Height, $Lines.Count)
    for ($i = 0; $i -lt $count; $i++) {
        $parts = if ($i -lt $Lines.Count) { @($Lines[$i]) } else { @('', 'text') }
        $rows += (Ink '│ ' 'faint') + (Join-WOParts $parts $inner) + (Ink ' │' 'faint')
    }
    $rows += (Ink ('╰' + ('─' * ($Width - 2)) + '╯') 'faint')
    return $rows
}

function Show-WOScanProgress {
    # Barre de progression sur une ligne, réécrite sur place.
    param([int]$Index, [int]$Total, $Tweak, [switch]$Done)
    if (-not $script:WOVT) {
        if ($Done) { Write-Progress -Activity (T 'Analyse du PC') -Completed }
        else { Write-Progress -Activity (T 'Analyse du PC') -Status ('{0}  {1}' -f $Tweak.id, $Tweak.title) -PercentComplete ([int](100 * $Index / [Math]::Max(1, $Total))) }
        return
    }
    $width = 32
    try { $win = $Host.UI.RawUI.WindowSize.Width } catch { $win = 100 }
    if ($Done) {
        Write-Host ("`r" + (' ' * [Math]::Max(10, $win - 1)) + "`r") -NoNewline
        try { [Console]::CursorVisible = $true } catch { }
        return
    }
    try { [Console]::CursorVisible = $false } catch { }
    $f = [int][Math]::Round($width * $Index / [Math]::Max(1, $Total))
    $bar = (Format-WOGradient ('█' * $f) $width) + (Ink ('░' * ($width - $f)) 'faint')
    $pct = '{0,3} %' -f [int](100 * $Index / [Math]::Max(1, $Total))
    $label = '{0}  {1}' -f $Tweak.id, $Tweak.title
    $room = [Math]::Max(10, $win - 2 - 15 - $width - 8 - 3)
    if ($label.Length -gt $room) { $label = $label.Substring(0, $room - 1) + '…' }
    Write-Host ("`r  " + (Ink (T 'Analyse du PC  ') 'soft') + $bar + '  ' + (Ink $pct 'text!') + '   ' + (Ink $label.PadRight($room) 'dim')) -NoNewline
}

function Write-WOLogStyled {
    # Rendu console de Write-WOLog : repères colorés, retrait selon l'imbrication du message.
    param([string]$Message, [string]$Level)
    $msg = $Message.TrimStart()
    $lead = $Message.Length - $msg.Length
    $pad = ' ' * (2 + [Math]::Min(4, $lead))
    switch ($Level) {
        'TITLE' {
            Write-Host ''
            Write-Host ('  ' + (Ink '◆ ' 'pink') + (Ink $msg 'text!'))
            return
        }
        'STEP' {
            if ($msg -match '^(\S+)\s{2}(.*?)\s{2}\[risque (\w+)\]$') {
                $rc = switch ($Matches[3]) { 'vert' { 'ok' } 'orange' { 'warn' } default { 'err' } }
                Write-Host ''
                Write-Host ('  ' + (Ink '► ' 'violet') + (Ink $Matches[1].PadRight(10) 'violet!') + (Ink $Matches[2] 'text!') + '  ' + (Ink '● ' $rc) + (Ink $Matches[3] 'dim'))
            }
            else { Write-Host ('  ' + (Ink '► ' 'violet') + (Ink $msg 'text!')) }
            return
        }
        'OK' { $g = '● '; $c = 'ok'; $t = 'text' }
        'SKIP' { $g = '○ '; $c = 'faint'; $t = 'dim' }
        'SIM' { $g = '◆ '; $c = 'todo'; $t = 'text' }
        'WARN' { $g = '▲ '; $c = 'warn'; $t = 'warn' }
        'ERR' { $g = '■ '; $c = 'err'; $t = 'err' }
        default { $g = ''; $c = 'dim'; $t = 'soft' }
    }
    Write-Host ($pad + (Ink $g $c) + (Ink $msg $t))
}
