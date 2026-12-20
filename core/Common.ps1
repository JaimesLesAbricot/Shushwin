# Shushwin - fonctions communes : journal, questions, registre, listes protégées.

$script:WO = @{
    Root           = $null
    BackupDir      = $null
    LogFile        = $null
    DryRun         = $true
    Interactive    = $true
    Yes            = $false
    NoDefaultUser  = $false
    DefaultHive    = 'WO_Default'
    DefaultMounted = $false
    RebootNeeded   = $false
    Stats          = @{ Applied = 0; Skipped = 0; Simulated = 0; Failed = 0; Refused = 0 }
}

# ---------------------------------------------------------------- Langue
# Le texte français sert de clé : T 'Retour' rend « Back » en anglais. Les traductions sont dans lang\<langue>.json ;
# un texte absent reste en français. T 'x {0}' $n remplit les {0} (comme -f). Langue : -Lang, sinon celle choisie
# dans le menu (backups\settings.json), sinon celle de Windows (fr si Windows est en français, en sinon).
$script:WOLang = 'fr'
$script:WOStrings = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)

function T {
    param([string]$Text)
    $s = $Text
    if ($script:WOLang -ne 'fr' -and $script:WOStrings.ContainsKey($Text)) { $s = $script:WOStrings[$Text] }
    if ($args.Count) { return ($s -f $args) }
    return $s
}

function Import-WOLanguage {
    param([string]$Lang, [string]$Root = $script:WO.Root)
    $script:WOLang = if ($Lang -in 'fr', 'en') { $Lang } else { 'en' }
    # Dictionnaire sensible à la casse (« Retour » et « retour » sont deux textes) : ni @{} ni ConvertFrom-Json ne le sont.
    $script:WOStrings = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    if ($script:WOLang -eq 'fr') { return }
    $f = Join-Path $Root "lang\$($script:WOLang).json"
    if (-not (Test-Path -LiteralPath $f)) { return }
    Add-Type -AssemblyName System.Web.Extensions
    $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $js.MaxJsonLength = 16MB
    $obj = $js.DeserializeObject([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8))
    foreach ($k in $obj.Keys) { $script:WOStrings[$k] = [string]$obj[$k] }
}

function Get-WODefaultLang {
    if ((Get-UICulture).TwoLetterISOLanguageName -eq 'fr') { return 'fr' } return 'en'
}

# Usage du PC : gaming (jeu, anti-triche) ou office (bureautique, travail). Choisi au premier lancement du menu,
# gardé dans backups\settings.json (conservé par les mises à jour), forcé par -Usage.
$script:WOUsage = 'gaming'

# ---------------------------------------------------------------- Préférences

function Get-WOSettings {
    $f = Join-Path $script:WO.Root 'backups\settings.json'
    if (-not $script:WO.Root -or -not (Test-Path -LiteralPath $f)) { return [pscustomobject]@{} }
    try { return (Read-WOJson $f) } catch { return [pscustomobject]@{} }
}

function Set-WOSetting {
    param([string]$Name, $Value)
    $s = [ordered]@{}
    foreach ($p in (Get-WOSettings).PSObject.Properties) { $s[$p.Name] = $p.Value }
    $s[$Name] = $Value
    $dir = Join-Path $script:WO.Root 'backups'
    if (-not (Test-Path -LiteralPath $dir)) { $null = New-Item -ItemType Directory -Path $dir -Force }
    Save-WOJson -Object $s -Path (Join-Path $dir 'settings.json')
}

function Test-WOGaming { return ($script:WOUsage -eq 'gaming') }

# ---------------------------------------------------------------- Profils (usage × niveau)
# Fichiers profiles\<usage>-<niveau>.json : gaming-safe, gaming-full, office-safe, office-full.
# Les anciens noms (Prudent, Complet) et les noms anglais (Safe, Full, Gaming, Office) sont acceptés.

function ConvertTo-WOUsage([string]$Name) {
    switch -regex ($Name) {
        '^(jeu|gaming)$' { return 'gaming' }
        '^(bureau|bureautique|office)$' { return 'office' }
        default { throw (T 'Usage inconnu : {0} (Jeu ou Bureau)' $Name) }
    }
}

function ConvertTo-WOLevel([string]$Name) {
    switch -regex ($Name) {
        '^(prudent|safe)$' { return 'safe' }
        '^(complet|full)$' { return 'full' }
        default { throw (T 'Profil inconnu : {0} (Prudent ou Complet)' $Name) }
    }
}

function Get-WOProfileIds {
    param([string]$Level, [string]$Usage = $script:WOUsage)
    $f = Join-Path $script:WO.Root ('profiles\{0}-{1}.json' -f (ConvertTo-WOUsage $Usage), (ConvertTo-WOLevel $Level))
    return @((Read-WOJson $f).tweaks)
}

# ---------------------------------------------------------------- Journal

function Write-WOLog {
    # Console : message seul, en couleur. Journal : heure et niveau en plus.
    param(
        [string]$Message,
        [ValidateSet('INFO', 'OK', 'SKIP', 'SIM', 'WARN', 'ERR', 'STEP', 'TITLE')]
        [string]$Level = 'INFO',
        [switch]$FileOnly
    )
    $colors = @{ INFO = 'Gray'; OK = 'Green'; SKIP = 'DarkGray'; SIM = 'Cyan'; WARN = 'Yellow'; ERR = 'Red'; STEP = 'White'; TITLE = 'Magenta' }
    if (-not $FileOnly) {
        if ($script:WOVT) { Write-WOLogStyled $Message $Level }
        else {
            if ($Level -eq 'TITLE') { Write-Host '' }
            Write-Host "  $Message" -ForegroundColor $colors[$Level]
        }
    }
    if ($script:WO.LogFile) {
        $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
        Add-Content -LiteralPath $script:WO.LogFile -Value $line -Encoding UTF8
    }
}

$script:WOReportRows = $null

function Write-WOItem {
    # Ligne de rapport : libellé, valeur, état (OK, INFO, WARN, ERR, SKIP) et conseil facultatif.
    # Pendant l'écran Rapport, les lignes sont collectées puis mises en page ; sinon elles vont au journal.
    param(
        [string]$Label,
        [string]$Value,
        [ValidateSet('OK', 'INFO', 'WARN', 'ERR', 'SKIP')]
        [string]$Level = 'INFO',
        [string]$Advice = '',
        [switch]$Sub
    )
    $line = '{0}{1} : {2}' -f $(if ($Sub) { '    ' } else { '  ' }), $Label, $Value
    if ($null -ne $script:WOReportRows) {
        [void]$script:WOReportRows.Add([pscustomobject]@{ Label = $Label; Value = $Value; Level = $Level; Advice = $Advice; Sub = [bool]$Sub })
        if ($script:WO.LogFile) {
            Add-Content -LiteralPath $script:WO.LogFile -Value ('{0} [{1,-5}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $line) -Encoding UTF8
            if ($Advice) { Add-Content -LiteralPath $script:WO.LogFile -Value ('{0} [INFO ]     -> {1}' -f (Get-Date -Format 'HH:mm:ss'), $Advice) -Encoding UTF8 }
        }
        return
    }
    Write-WOLog $line $Level
    if ($Advice) { Write-WOLog ('    -> ' + $Advice) INFO }
}

function Confirm-WO {
    param([string]$Question)
    if ($script:WO.Yes) { return $true }
    if (-not $script:WO.Interactive) { return $false }
    $answer = Read-Host (T '{0} (O/N)' $Question)
    return ($answer -match '^(o|oui|y|yes)$')
}

function Test-WOAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Read-WOJson {
    param([string]$Path)
    return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-WOJson {
    param($Object, [string]$Path)
    $json = ConvertTo-Json -InputObject $Object -Depth 12
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
}

# ---------------------------------------------------------------- Listes protégées (garde-fous)

$script:WOProtectedServices = @(
    'wuauserv', 'UsoSvc', 'WaaSMedicSvc', 'BITS', 'DoSvc', 'CryptSvc', 'AppXSvc', 'AppReadiness',
    'StateRepository', 'ClipSVC', 'LicenseManager', 'TokenBroker', 'wlidsvc', 'XblAuthManager',
    'GameInputSvc', 'WpnService', 'CDPSvc', 'TextInputManagementSvc', 'BFE', 'mpssvc', 'camsvc',
    'Winmgmt', 'Schedule', 'gpsvc', 'HvHost', 'vmcompute', 'WinDefend', 'SecurityHealthService',
    'EventLog', 'RpcSs', 'DcomLaunch', 'TrustedInstaller', 'msiserver', 'Dnscache', 'Dhcp', 'nsi'
)
# Xbox et Gaming Services : Minecraft Bedrock et son launcher en dépendent (incident du 2026-12-20).
$script:WOProtectedServicePatterns = @('FACEIT*', 'vmms', 'vmic*', 'WSLService', 'LxssManager', 'GamingServices*', 'XblGameSave', 'XboxNetApiSvc')

$script:WOProtectedAppx = @(
    'Microsoft.VCLibs*', 'Microsoft.UI.Xaml*', 'Microsoft.NET.Native*', 'Microsoft.WindowsAppRuntime*',
    'Microsoft.DesktopAppInstaller', 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp',
    'Microsoft.SecHealthUI', '*ShellExperienceHost', '*StartMenuExperienceHost',
    'MicrosoftWindows.Client.CBS', 'MicrosoftWindows.Client.Core', 'windows.immersivecontrolpanel',
    'Microsoft.LockApp', 'Microsoft.AAD.BrokerPlugin', 'Microsoft.AccountsControl', '*CloudExperienceHost',
    'Microsoft.XboxIdentityProvider', 'Microsoft.HEVCVideoExtension*', 'Microsoft.HEIFImageExtension',
    'Microsoft.VP9VideoExtensions', 'Microsoft.WebpImageExtension', 'Microsoft.AV1VideoExtension',
    'Microsoft.WebMediaExtensions', 'Microsoft.RawImageExtension', 'Microsoft.Windows.Search',
    'Microsoft.WindowsTerminal', 'Microsoft.GameInput*', 'Microsoft.Services.Store.Engagement',
    'Microsoft.GamingServices', 'Microsoft.Xbox.TCUI', 'Microsoft.MinecraftUWP', 'Microsoft.4297127D64EC6'
)

$script:WOProtectedRegistry = @(
    '*\Control\DeviceGuard*', '*\Control\SecureBoot*', '*\Policies\Microsoft\Windows\DeviceGuard*',
    '*\Services\FACEIT*', '*\Control\CI\*', '*\Microsoft\Windows Defender\Features*'
)

function Test-WOForbidden {
    # Retourne la raison du refus, ou $null si l'action est autorisée.
    param($Action)
    switch ($Action.type) {
        'service' {
            if ($script:WOProtectedServices -contains $Action.name) { return (T 'service protégé : {0}' $($Action.name)) }
            foreach ($p in $script:WOProtectedServicePatterns) { if ($Action.name -like $p) { return (T 'service protégé : {0}' $($Action.name)) } }
        }
        'appx' {
            foreach ($p in $script:WOProtectedAppx) { if ($Action.name -like $p) { return (T 'paquet protégé : {0}' $($Action.name)) } }
        }
        'registry' {
            foreach ($p in $script:WOProtectedRegistry) { if ($Action.path -like $p) { return (T 'clé protégée : {0}' $($Action.path)) } }
        }
        { $_ -in 'script', 'report' } {
            if (-not $script:WOCustom.ContainsKey($Action.name)) { return (T 'script inconnu : {0}' $($Action.name)) }
        }
    }
    return $null
}

# ---------------------------------------------------------------- Registre

function ConvertTo-WOUserHivePath {
    # Traduit un chemin HKCU:\ vers le profil Default monté.
    param([string]$Path)
    return 'Registry::HKEY_USERS\' + $script:WO.DefaultHive + $Path.Substring(5)
}

function Mount-WODefaultHive {
    if ($script:WO.DefaultMounted) { return $true }
    if (Test-Path -LiteralPath ('Registry::HKEY_USERS\' + $script:WO.DefaultHive)) {
        $script:WO.DefaultMounted = $true
        return $true
    }
    if (-not (Test-WOAdmin)) { return $false }
    $dat = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
    if (-not (Test-Path -LiteralPath $dat)) { return $false }
    $null = & reg.exe load ('HKU\' + $script:WO.DefaultHive) $dat 2>$null
    $script:WO.DefaultMounted = ($LASTEXITCODE -eq 0)
    return $script:WO.DefaultMounted
}

function Dismount-WODefaultHive {
    if (-not $script:WO.DefaultMounted) { return }
    [gc]::Collect()
    [gc]::WaitForPendingFinalizers()
    Start-Sleep -Milliseconds 500
    $null = & reg.exe unload ('HKU\' + $script:WO.DefaultHive) 2>$null
    if ($LASTEXITCODE -ne 0) {
        Write-WOLog (T 'Le profil Default n''a pas pu être démonté ; il sera libéré au prochain redémarrage.') WARN
    }
    $script:WO.DefaultMounted = $false
}

function Get-WOParentKey {
    param([string]$Path)
    $i = $Path.LastIndexOf('\')
    if ($i -lt 0) { return $null }
    return $Path.Substring(0, $i)
}

function Get-WORegState {
    param([string]$Path, [string]$Name)
    $state = @{ keyExists = $false; exists = $false; kind = $null; value = $null; createdRoot = $null }
    if (Test-Path -LiteralPath $Path) {
        $state.keyExists = $true
        $key = Get-Item -LiteralPath $Path
        $n = if ($Name -eq '(default)') { '' } else { $Name }
        if ($key.GetValueNames() -contains $n) {
            $state.exists = $true
            $state.kind = $key.GetValueKind($n).ToString()
            $v = $key.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
            if ($v -is [byte[]]) { $v = [Convert]::ToBase64String($v) }
            $state.value = $v
        }
        $key.Close()
    }
    else {
        # Ancêtre le plus haut qui n'existe pas : supprimé à l'annulation s'il est resté vide.
        $p = $Path
        $top = $Path
        while ($p -and -not (Test-Path -LiteralPath $p)) {
            $top = $p
            $p = Get-WOParentKey $p
        }
        $state.createdRoot = $top
    }
    return $state
}

function Set-WORegValue {
    param([string]$Path, [string]$Name, [string]$Kind, $Value)
    if (-not (Test-Path -LiteralPath $Path)) { $null = New-Item -Path $Path -Force }
    if ($Kind -eq 'Binary' -and $Value -is [string]) { $Value = [Convert]::FromBase64String($Value) }
    if ($Kind -eq 'MultiString') { $Value = [string[]]@($Value) }
    if ($Name -eq '(default)') {
        $key = Get-Item -LiteralPath $Path
        $hive = $key.OpenSubKey('', $true)
        if (-not $hive) {
            Set-ItemProperty -LiteralPath $Path -Name '(default)' -Value $Value
        }
        else {
            $hive.SetValue('', $Value, [Microsoft.Win32.RegistryValueKind]$Kind)
            $hive.Close()
        }
        $key.Close()
        return
    }
    $null = New-ItemProperty -LiteralPath $Path -Name $Name -PropertyType $Kind -Value $Value -Force
}

function Remove-WORegValue {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $key = Get-Item -LiteralPath $Path
    $n = if ($Name -eq '(default)') { '' } else { $Name }
    $has = $key.GetValueNames() -contains $n
    if ($has -and $n -eq '') {
        # La valeur « (par défaut) » se supprime via .NET, pas via Remove-ItemProperty.
        $w = $key.OpenSubKey('', $true)
        $w.DeleteValue('', $false)
        $w.Close()
        $key.Close()
        return
    }
    $key.Close()
    if ($has) { Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop }
}

function Remove-WOEmptyKeys {
    # Supprime la clé puis ses parents vides, jusqu'à la racine créée par le script.
    param([string]$Path, [string]$StopAt)
    $p = $Path
    while ($p) {
        if (Test-Path -LiteralPath $p) {
            $key = Get-Item -LiteralPath $p
            $empty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
            $key.Close()
            if (-not $empty) { break }
            Remove-Item -LiteralPath $p -ErrorAction SilentlyContinue
        }
        if ($p -eq $StopAt) { break }
        $p = Get-WOParentKey $p
    }
}

function Test-WOValueEqual {
    param($Current, $Desired, [string]$CurrentKind, [string]$DesiredKind)
    if ($null -eq $Current) { return $false }
    if ($DesiredKind -and $CurrentKind -and $DesiredKind -ne $CurrentKind) { return $false }
    if ($DesiredKind -in 'DWord', 'QWord') {
        $c = [int64]$Current
        $d = [int64]$Desired
        if ($DesiredKind -eq 'DWord' -and $c -lt 0) { $c = $c + 4294967296 }
        return ($c -eq $d)
    }
    if ($DesiredKind -eq 'MultiString') { return ((@($Current) -join "`n") -ceq (@($Desired) -join "`n")) }
    return ([string]$Current -ceq [string]$Desired)
}

function Get-WOUninstallEntry {
    param([string]$DisplayNamePattern)
    # Lecture clé par clé : une entrée corrompue ne doit pas interrompre la recherche.
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    $found = @()
    foreach ($r in $roots) {
        if (-not (Test-Path -LiteralPath $r)) { continue }
        foreach ($k in @(Get-ChildItem -LiteralPath $r -ErrorAction SilentlyContinue)) {
            try {
                $name = $k.GetValue('DisplayName')
                # Certains éditeurs mettent des espaces insécables dans le nom.
                if ($name) { $name = ($name -replace '[\u00A0\u2007\u202F]', ' ').Trim() }
                if ($name -and $name -match $DisplayNamePattern) {
                    $found += [pscustomobject]@{
                        DisplayName     = $name
                        DisplayVersion  = $k.GetValue('DisplayVersion')
                        UninstallString = $k.GetValue('UninstallString')
                        KeyPath         = $k.PSPath
                    }
                }
            }
            catch { }
        }
    }
    return $found
}

function Split-WOCommandLine {
    # Sépare « "C:\chemin\setup.exe" --arg1 --arg2 » en exécutable + arguments.
    param([string]$CommandLine)
    $c = $CommandLine.Trim()
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        return @{ File = $c.Substring(1, $end - 1); Args = $c.Substring($end + 1).Trim() }
    }
    $sp = $c.IndexOf(' ')
    if ($sp -lt 0) { return @{ File = $c; Args = '' } }
    return @{ File = $c.Substring(0, $sp); Args = $c.Substring($sp + 1).Trim() }
}

function Get-WOFolderSize {
    param([string[]]$Paths, [int]$OlderThanDays = 0)
    $limit = (Get-Date).AddDays(-$OlderThanDays)
    $total = [int64]0
    foreach ($p in $Paths) {
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { continue }
        Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $limit } |
            ForEach-Object { $total += $_.Length }
    }
    return $total
}

function Format-WOSize {
    param([int64]$Bytes)
    if ($Bytes -ge 1GB) { return (T '{0:N1} Go') -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return (T '{0:N0} Mo') -f ($Bytes / 1MB) }
    return (T '{0:N0} Ko') -f ($Bytes / 1KB)
}

function Read-WOApps {
    # apps\winget.json, écrit en français : catégories, notes et exclusions passent par T.
    $cfg = Read-WOJson (Join-Path $script:WO.Root 'apps\winget.json')
    # key : nom français d'origine, accepté par -AppCategory et transmis à la fenêtre admin quelle que soit la langue.
    foreach ($c in @($cfg.categories)) { $c | Add-Member -NotePropertyName key -NotePropertyValue $c.name -Force }
    if ($script:WOLang -ne 'fr') {
        foreach ($c in @($cfg.categories)) { $c.name = T $c.name; foreach ($a in @($c.apps)) { if ($a.note) { $a.note = T $a.note } } }
        foreach ($x in @($cfg.excluded)) { $x.name = T $x.name; $x.reason = T $x.reason }
    }
    return $cfg
}

function Invoke-WOWinget {
    # Lance winget et renvoie le code de sortie.
    param([string[]]$Arguments)
    $wg = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $wg) { throw (T 'winget introuvable (App Installer manquant).') }
    $null = & $wg.Source @Arguments --accept-source-agreements --disable-interactivity 2>$null
    return $LASTEXITCODE
}
