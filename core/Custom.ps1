# Shushwin - réglages qui demandent du code (type "script"). Rapports : Reports.ps1 ; vérification et purge : Maintenance.ps1.
# Chaque script fournit Describe, Get, IsDesired, Apply et, s'il est réversible, Restore.

$script:WOCustom = @{}

# ================================================================ Performance

# Délais d'extinction de l'écran et de mise en veille : propres à chaque plan. Changer de plan les changerait
# aussi (Haute performance : jamais ; Utilisation normale : écran 5 min, veille 15 min) : PERF-01 les reporte.
$script:WOPowerTimeouts = @(@('SUB_VIDEO', 'VIDEOIDLE'), @('SUB_SLEEP', 'STANDBYIDLE'))
$script:WOBalancedGuid = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:WOHighPerfGuid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'

function Get-WOPowerTimeouts {
    # Délais d'un plan, en secondes, sur secteur (ac) et sur batterie (dc) : les deux derniers 0x........ de powercfg /q.
    param([string]$Scheme)
    $out = @{}
    foreach ($t in $script:WOPowerTimeouts) {
        $q = (& powercfg.exe /q $Scheme $t[0] $t[1]) -join "`n"
        if ($LASTEXITCODE -ne 0) { throw (T 'délai {0} illisible' $($t[1])) }
        $hex = @([regex]::Matches($q, '0x([0-9a-fA-F]{8})') | ForEach-Object { $_.Groups[1].Value })
        if ($hex.Count -lt 2) { throw (T 'délai {0} illisible' $($t[1])) }
        $out[$t[1]] = @{ ac = [Convert]::ToInt32($hex[-2], 16); dc = [Convert]::ToInt32($hex[-1], 16) }
    }
    return $out
}

function Set-WOPowerTimeouts {
    param([string]$Scheme, $Timeouts)
    foreach ($t in $script:WOPowerTimeouts) {
        $v = $Timeouts.($t[1])
        if ($null -eq $v) { continue }
        $null = & powercfg.exe /setacvalueindex $Scheme $t[0] $t[1] ([int]$v.ac)
        $null = & powercfg.exe /setdcvalueindex $Scheme $t[0] $t[1] ([int]$v.dc)
    }
}

function Get-WOActiveScheme {
    $o = (& powercfg.exe /getactivescheme) -join ' '
    return [regex]::Match($o, '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').Value
}

function Test-WOSchemeExists {
    param([string]$Guid)
    $null = & powercfg.exe /q $Guid SUB_SLEEP STANDBYIDLE
    return ($LASTEXITCODE -eq 0)
}

function New-WOPowerPlanScript {
    # Script « activer tel plan » : les délais d'écran et de veille du plan actuel sont reportés sur le plan visé,
    # ses délais d'origine sont gardés dans l'état pour l'annulation. Plan absent (masqué par Windows sur
    # certains PC) : recréé depuis le modèle de Windows avec le même identifiant.
    param([string]$Guid, [string]$Label)
    return @{
        Guid      = $Guid
        Label     = $Label
        Describe  = { param($a) T 'plan d''alimentation actif -> {0}, délais d''écran et de veille du plan actuel gardés' $script:WOCustom[$a.name].Label }
        Get       = {
            param($a)
            $target = $script:WOCustom[$a.name].Guid
            $s = @{ guid = (Get-WOActiveScheme) }
            if ($s.guid -ne $target) {
                $s.created = -not (Test-WOSchemeExists $target)
                if (-not $s.created) { try { $s.target = Get-WOPowerTimeouts $target } catch { } }
            }
            return $s
        }
        IsDesired = { param($a, $s) return ($s.guid -eq $script:WOCustom[$a.name].Guid) }
        Apply     = {
            param($a)
            $target = $script:WOCustom[$a.name].Guid
            $from = Get-WOActiveScheme
            if (-not (Test-WOSchemeExists $target)) {
                $null = & powercfg.exe /duplicatescheme $target $target
                if ($LASTEXITCODE -ne 0) { throw (T 'plan introuvable sur ce PC et impossible à recréer (PC en veille moderne ?)') }
            }
            $keep = $null
            try { $keep = Get-WOPowerTimeouts $from } catch { Write-WOLog (T '  délais du plan actuel illisibles : ceux du nouveau plan s''appliqueront') WARN }
            if ($keep) { Set-WOPowerTimeouts $target $keep }
            $null = & powercfg.exe /setactive $target
            if ($LASTEXITCODE -ne 0) { throw (T 'powercfg a échoué (code {0})' $LASTEXITCODE) }
        }
        Restore   = {
            param($a, $s)
            $target = $script:WOCustom[$a.name].Guid
            # Anciennes sauvegardes (avant le report des délais) : seul le plan est remis.
            if ($s.target) { Set-WOPowerTimeouts $target $s.target }
            if ($s.balanced) { Set-WOPowerTimeouts $target $s.balanced }
            if ($s.guid) { $null = & powercfg.exe /setactive $s.guid }
            if ($s.created -and $s.guid -ne $target) { $null = & powercfg.exe /delete $target }
        }
    }
}

# PERF-01 active Haute performance (choix de l'utilisateur le 2026-12-20). PowerPlanBalanced reste pour annuler
# les applications faites avant ce changement.
$script:WOCustom['PowerPlanHighPerf'] = New-WOPowerPlanScript $script:WOHighPerfGuid (T 'Haute performance')
$script:WOCustom['PowerPlanBalanced'] = New-WOPowerPlanScript $script:WOBalancedGuid (T 'Utilisation normale (Balanced)')

$script:WOCustom['Hibernation'] = @{
    Describe  = { param($a) (T 'hibernation désactivée (libère hiberfil.sys)') }
    Get       = {
        param($a)
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction SilentlyContinue).HibernateEnabled
        $file = Test-Path -LiteralPath (Join-Path $env:SystemDrive 'hiberfil.sys')
        return @{ enabled = (($v -eq 1) -or $file) }
    }
    IsDesired = { param($a, $s) return (-not $s.enabled) }
    Apply     = { param($a) $null = & powercfg.exe /hibernate off; if ($LASTEXITCODE -ne 0) { throw (T 'powercfg a échoué (code {0})' $LASTEXITCODE) } }
    Restore   = { param($a, $s) if ($s.enabled) { $null = & powercfg.exe /hibernate on } }
}

$script:WOCustom['RemoveUsePlatformClock'] = @{
    Describe  = { param($a) (T 'option de démarrage useplatformclock supprimée (HPET non forcé)') }
    Get       = {
        param($a)
        $b = Get-WOBcdValues
        if ($null -eq $b) { throw (T 'options de démarrage illisibles (droits administrateur requis)') }
        return @{ present = $b.ContainsKey('useplatformclock'); value = $b['useplatformclock'] }
    }
    IsDesired = { param($a, $s) return (-not $s.present) }
    Apply     = {
        param($a)
        $null = & bcdedit.exe /deletevalue '{current}' useplatformclock
        if ($LASTEXITCODE -ne 0) { throw (T 'bcdedit a échoué (code {0})' $LASTEXITCODE) }
    }
    Restore   = {
        param($a, $s)
        if ($s.present) {
            $v = if ($s.value -match 'Yes|Oui') { 'true' } else { 'false' }
            $null = & bcdedit.exe /set '{current}' useplatformclock $v
        }
    }
}

function Get-WOPowerSettingAC {
    # Valeur sur secteur d'un paramètre du plan d'alimentation actif (powercfg /q : avant-dernier 0x........, quelle que soit la langue).
    param([string]$Subgroup, [string]$Setting)
    $o = (& powercfg.exe /getactivescheme) -join ' '
    $scheme = [regex]::Match($o, '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').Value
    $q = (& powercfg.exe /q $scheme $Subgroup $Setting) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw (T 'paramètre d''alimentation introuvable ({0})' $Setting) }
    $hex = @([regex]::Matches($q, '0x([0-9a-fA-F]{8})') | ForEach-Object { $_.Groups[1].Value })
    if ($hex.Count -lt 2) { throw (T 'valeur illisible pour {0}' $Setting) }
    return @{ scheme = $scheme; ac = [Convert]::ToInt32($hex[-2], 16) }
}

$script:WOCustom['PowerSettingAC'] = @{
    Describe  = { param($a) (T 'plan d''alimentation actif, sur secteur : {0} -> désactivé' $($a.label)) }
    Get       = { param($a) Get-WOPowerSettingAC $a.subgroup $a.setting }
    IsDesired = { param($a, $s) return ($s.ac -eq [int]$a.value) }
    Apply     = {
        param($a)
        $null = & powercfg.exe /setacvalueindex SCHEME_CURRENT $a.subgroup $a.setting ([int]$a.value)
        if ($LASTEXITCODE -ne 0) { throw (T 'powercfg a échoué (code {0})' $LASTEXITCODE) }
        $null = & powercfg.exe /setactive SCHEME_CURRENT
    }
    Restore   = {
        param($a, $s)
        $null = & powercfg.exe /setacvalueindex $s.scheme $a.subgroup $a.setting ([int]$s.ac)
        $null = & powercfg.exe /setactive SCHEME_CURRENT
    }
}

$script:WOCustom['NtfsBehavior'] = @{
    # Lecture dans le registre (indépendante de la langue), écriture par fsutil. Seuls les 4 bits bas comptent
    # (0x80000000 = valeur posée à la main ; pour disablelastaccess, 1 et 3 veulent dire « désactivé »).
    Describe  = { param($a) (T 'NTFS : {0} -> désactivée' $($a.label)) }
    Get       = {
        param($a)
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name $a.regName -ErrorAction SilentlyContinue).($a.regName)
        if ($null -eq $v) { return @{ exists = $false; level = $null } }
        return @{ exists = $true; level = ([int64]$v -band 0xF) }
    }
    IsDesired = { param($a, $s) return ($s.exists -and (@($a.accept) -contains [int]$s.level)) }
    Apply     = {
        param($a)
        $null = & fsutil.exe behavior set $a.setting ([int]$a.value)
        if ($LASTEXITCODE -ne 0) { throw (T 'fsutil a échoué (code {0})' $LASTEXITCODE) }
    }
    Restore   = {
        param($a, $s)
        if ($s.exists) { $null = & fsutil.exe behavior set $a.setting ([int]$s.level) }
    }
}

function Get-WODxSetting {
    param([string]$Raw)
    $map = [ordered]@{}
    if ($Raw) {
        foreach ($pair in ($Raw -split ';')) {
            if ($pair -match '^\s*([^=]+)=(.*)$') { $map[$Matches[1].Trim()] = $Matches[2].Trim() }
        }
    }
    return $map
}

$script:WOCustom['DxGlobalSetting'] = @{
    Describe  = { param($a) (T 'DirectX : {0}={1} (optimisations des jeux fenêtrés)' $($a.setting) $($a.value)) }
    Get       = { param($a) Get-WORegState 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings' }
    IsDesired = { param($a, $s) $m = Get-WODxSetting $s.value; return ($m[$a.setting] -eq [string]$a.value) }
    Apply     = {
        param($a)
        $key = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
        $m = Get-WODxSetting (Get-WORegState $key 'DirectXUserGlobalSettings').value
        $m[$a.setting] = [string]$a.value
        $raw = (($m.Keys | ForEach-Object { "$_=$($m[$_])" }) -join ';') + ';'
        Set-WORegValue $key 'DirectXUserGlobalSettings' 'String' $raw
    }
    Restore   = { param($a, $s) & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; name = 'DirectXUserGlobalSettings' }) $s }
}

$script:WOCustom['Cs2GpuPreference'] = @{
    Describe  = { param($a) (T 'préférence GPU « Hautes performances » pour {0}' $($script:WOSys.Cs2Exe)) }
    Get       = { param($a) $st = Get-WORegState 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $script:WOSys.Cs2Exe; $st.exe = $script:WOSys.Cs2Exe; return $st }
    IsDesired = { param($a, $s) return ((Get-WODxSetting $s.value)['GpuPreference'] -eq '2') }
    Apply     = { param($a) Set-WORegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $script:WOSys.Cs2Exe 'String' 'GpuPreference=2;' }
    Restore   = { param($a, $s) & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; name = $s.exe }) $s }
}

# ================================================================ Windows Update

$script:WOMicrosoftUpdateId = '7971f918-a847-4430-9279-4a52d1efe18d'

$script:WOCustom['MicrosoftUpdateOff'] = @{
    Describe  = { param($a) (T 'Windows Update ne met plus à jour les autres produits Microsoft') }
    Get       = {
        param($a)
        $sm = New-Object -ComObject Microsoft.Update.ServiceManager
        $mu = @($sm.Services) | Where-Object { $_.ServiceID -eq $script:WOMicrosoftUpdateId }
        return @{
            registered = [bool]($mu -and $mu.IsRegisteredWithAU)
            reg        = (Get-WORegState 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' 'AllowMUUpdateService')
        }
    }
    IsDesired = { param($a, $s) return (-not $s.registered) }
    Apply     = {
        param($a)
        $sm = New-Object -ComObject Microsoft.Update.ServiceManager
        $sm.RemoveService($script:WOMicrosoftUpdateId)
        Set-WORegValue 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' 'AllowMUUpdateService' 'DWord' 0
    }
    Restore   = {
        param($a, $s)
        if ($s.registered) {
            $sm = New-Object -ComObject Microsoft.Update.ServiceManager
            $null = $sm.AddService2($script:WOMicrosoftUpdateId, 7, '')
        }
        & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'; name = 'AllowMUUpdateService' }) $s.reg
    }
}

# ================================================================ Applis : Edge, OneDrive, logiciels tiers

$script:WOCustom['EdgeUninstall'] = @{
    Describe  = { param($a) (T 'désinstaller Microsoft Edge (méthode officielle EEE ; WebView2 conservé)') }
    Get       = {
        param($a)
        $e = @(Get-WOUninstallEntry '^Microsoft Edge$')
        return @{ installed = ($e.Count -gt 0); version = $(if ($e.Count) { $e[0].DisplayVersion } else { $null }) }
    }
    IsDesired = { param($a, $s) return (-not $s.installed) }
    Apply     = {
        param($a)
        $e = @(Get-WOUninstallEntry '^Microsoft Edge$')[0]
        $cmd = Split-WOCommandLine $e.UninstallString
        Get-Process -Name msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $p = Start-Process -FilePath $cmd.File -ArgumentList $cmd.Args -Wait -PassThru
        Start-Sleep -Seconds 3
        if (@(Get-WOUninstallEntry '^Microsoft Edge$').Count) {
            if ($p.ExitCode -eq 532) {
                # Code 532 : Windows n'accepte la désinstallation EEE que depuis Paramètres.
                if ($script:WO.Interactive) { Start-Process 'ms-settings:appsfeatures' }
                throw (T 'Windows n''autorise la désinstallation d''Edge que depuis Paramètres > Applications > Applications installées > Microsoft Edge > Désinstaller (page ouverte si possible). En attendant, Edge reste bridé par APP-07')
            }
            throw (T 'Windows a refusé la désinstallation (code {0}) : Edge reste en place, bridé par APP-07' $($p.ExitCode))
        }
    }
    Restore   = {
        param($a, $s)
        if ($s.installed) { $null = Invoke-WOWinget @('install', '--id', 'Microsoft.Edge', '-e', '--silent', '--accept-package-agreements') }
    }
}

$script:WOCustom['OneDriveUninstall'] = @{
    Describe  = { param($a) (T 'désinstaller OneDrive') }
    Get       = { param($a) return @{ installed = (@(Get-WOUninstallEntry '^Microsoft OneDrive$').Count -gt 0) } }
    IsDesired = { param($a, $s) return (-not $s.installed) }
    Apply     = {
        param($a)
        $sf = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
        $redirected = @('Desktop', 'Personal', 'My Pictures', 'My Music', 'My Video', '{374DE290-123F-4565-9164-39C4925E467B}') |
            Where-Object { [string]$sf.$_ -match 'OneDrive' }
        if ($redirected.Count) {
            throw (T 'dossiers redirigés vers OneDrive ({0}) : désactive la sauvegarde des dossiers dans OneDrive, puis relance' $($redirected -join ', '))
        }
        $local = Join-Path $env:USERPROFILE 'OneDrive'
        if (Test-Path -LiteralPath $local) {
            Write-WOLog (T '  le dossier {0} reste en place : vérifie que tes fichiers y sont bien téléchargés' $local) WARN
        }
        Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $e = @(Get-WOUninstallEntry '^Microsoft OneDrive$')[0]
        $cmd = Split-WOCommandLine $e.UninstallString
        $null = Start-Process -FilePath $cmd.File -ArgumentList $cmd.Args -Wait -PassThru
        Start-Sleep -Seconds 3
        if (@(Get-WOUninstallEntry '^Microsoft OneDrive$').Count) { throw (T 'OneDrive est toujours installé') }
    }
    Restore   = {
        param($a, $s)
        if ($s.installed) { $null = Invoke-WOWinget @('install', '--id', 'Microsoft.OneDrive', '-e', '--silent', '--accept-package-agreements') }
    }
}

$script:WOCustom['WingetUninstall'] = @{
    Describe  = { param($a) (T 'désinstaller {0} (winget {1})' $($a.displayName) $($a.wingetId)) }
    Get       = { param($a) return @{ installed = (@(Get-WOUninstallEntry $a.match).Count -gt 0) } }
    IsDesired = { param($a, $s) return (-not $s.installed) }
    Apply     = {
        param($a)
        $code = Invoke-WOWinget @('uninstall', '--id', $a.wingetId, '-e', '--silent')
        # Certains désinstalleurs rendent la main avant d'avoir fini : on attend jusqu'à 60 s.
        for ($i = 0; $i -lt 30 -and @(Get-WOUninstallEntry $a.match).Count; $i++) { Start-Sleep -Seconds 2 }
        if (@(Get-WOUninstallEntry $a.match).Count) { throw (T 'toujours installé (winget code {0}) : désinstalle-le depuis Paramètres > Applications' $code) }
    }
    Restore   = {
        param($a, $s)
        if ($s.installed) { $null = Invoke-WOWinget @('install', '--id', $a.wingetId, '-e', '--silent', '--accept-package-agreements') }
    }
}

function Get-WORunEntries {
    param([string[]]$Patterns)
    $keys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
        'Registry::HKEY_USERS\.DEFAULT\Software\Microsoft\Windows\CurrentVersion\Run'
    )
    $found = @()
    foreach ($k in $keys) {
        if (-not (Test-Path -LiteralPath $k)) { continue }
        $item = Get-Item -LiteralPath $k
        foreach ($n in $item.GetValueNames()) {
            foreach ($p in $Patterns) {
                if ($n -match $p) {
                    $found += @{ key = $k; name = $n; kind = $item.GetValueKind($n).ToString(); value = $item.GetValue($n, $null, 'DoNotExpandEnvironmentNames') }
                    break
                }
            }
        }
        $item.Close()
    }
    return $found
}

$script:WOCustom['RemoveStartupEntries'] = @{
    Describe  = { param($a) (T 'retirer du démarrage automatique : {0}' $($a.label)) }
    Get       = { param($a) return @{ entries = @(Get-WORunEntries @($a.patterns)) } }
    IsDesired = { param($a, $s) return (@($s.entries).Count -eq 0) }
    Apply     = {
        param($a)
        foreach ($e in @(Get-WORunEntries @($a.patterns))) {
            Remove-ItemProperty -LiteralPath $e.key -Name $e.name -ErrorAction Stop
            Write-WOLog (T '  retiré : {0}\{1}' $($e.key) $($e.name)) INFO
        }
    }
    Restore   = {
        param($a, $s)
        foreach ($e in @($s.entries)) { Set-WORegValue $e.key $e.name $e.kind $e.value }
    }
}

$script:WOCustom['WidgetsPolicy'] = @{
    Describe  = { param($a) (T 'stratégie « Autoriser les widgets » désactivée (HKLM\...\Dsh\AllowNewsAndInterests = 0)') }
    Get       = { param($a) Get-WORegState 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' }
    IsDesired = { param($a, $s) return ($s.exists -and [int]$s.value -eq 0) }
    Apply     = {
        param($a)
        try { Set-WORegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 'DWord' 0 }
        catch [System.UnauthorizedAccessException] {
            # Le pilote UCPD de Windows bloque l'écriture de cette clé par script : seule la stratégie de groupe passe.
            throw (T 'clé protégée par Windows (UCPD), à faire à la main dans gpedit.msc : démarche pas à pas dans le menu, touche W (Configuration ordinateur > Modèles d''administration > Composants Windows > Widgets > « Autoriser les widgets » = Désactivé)')
        }
    }
    Restore   = { param($a, $s) & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; name = 'AllowNewsAndInterests' }) $s }
}

# ================================================================ Defender (ancien module DEF, retiré)

# Gardé seulement pour annuler les anciennes sauvegardes qui ont posé des exclusions Defender.
$script:WOCustom['DefenderExclusions'] = @{
    Describe  = { param($a) (T 'exclusions Defender posées par une ancienne version de l''outil (alors appelé WinOptimize)') }
    Restore   = {
        param($a, $s)
        $added = @($s.targets | Where-Object { @($s.existing) -notcontains $_ })
        if ($added.Count) { Remove-MpPreference -ExclusionPath $added -ErrorAction Stop }
    }
}

# ================================================================ Réseau

$script:WOEthernetPowerKeywords = @('*EEE', 'AdvancedEEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode')

function Get-WOEthernetPowerProps {
    $result = @()
    $adapters = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.MediaType -eq '802.3' })
    foreach ($ad in $adapters) {
        foreach ($p in @(Get-NetAdapterAdvancedProperty -Name $ad.Name -AllProperties -ErrorAction SilentlyContinue)) {
            if ($script:WOEthernetPowerKeywords -notcontains $p.RegistryKeyword) { continue }
            $off = $null
            for ($i = 0; $i -lt @($p.ValidDisplayValues).Count; $i++) {
                if ($p.ValidDisplayValues[$i] -match 'Disabled|Désactivé|Off') { $off = $p.ValidRegistryValues[$i]; break }
            }
            if ($null -eq $off) { $off = '0' }
            $result += @{ adapter = $ad.Name; keyword = $p.RegistryKeyword; display = $p.DisplayName; current = [string](@($p.RegistryValue)[0]); off = [string]$off }
        }
    }
    return $result
}

$script:WOCustom['EthernetPowerSaving'] = @{
    Describe  = { param($a) (T 'économies d''énergie de la carte Ethernet désactivées (coupure réseau de 2 à 5 s)') }
    Get       = { param($a) return @{ props = @(Get-WOEthernetPowerProps) } }
    IsDesired = { param($a, $s) return (@($s.props | Where-Object { $_.current -ne $_.off }).Count -eq 0) }
    Apply     = {
        param($a)
        foreach ($p in @(Get-WOEthernetPowerProps | Where-Object { $_.current -ne $_.off })) {
            Set-NetAdapterAdvancedProperty -Name $p.adapter -RegistryKeyword $p.keyword -RegistryValue $p.off -NoRestart -ErrorAction Stop
            Write-WOLog (T '  {0} : {1} -> désactivé' $($p.adapter) $($p.display)) INFO
        }
        foreach ($n in @(Get-WOEthernetPowerProps | ForEach-Object { $_.adapter } | Sort-Object -Unique)) {
            Restart-NetAdapter -Name $n -ErrorAction SilentlyContinue
            # Attend le retour du lien avant de passer au réglage suivant (jusqu'à 30 s).
            for ($i = 0; $i -lt 30 -and (Get-NetAdapter -Name $n -ErrorAction SilentlyContinue).Status -ne 'Up'; $i++) { Start-Sleep -Seconds 1 }
        }
    }
    Restore   = {
        param($a, $s)
        foreach ($p in @($s.props)) {
            Set-NetAdapterAdvancedProperty -Name $p.adapter -RegistryKeyword $p.keyword -RegistryValue $p.current -NoRestart -ErrorAction SilentlyContinue
        }
        foreach ($n in @($s.props | ForEach-Object { $_.adapter } | Sort-Object -Unique)) { Restart-NetAdapter -Name $n -ErrorAction SilentlyContinue }
    }
}

function Get-WODohServers {
    $servers = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | ForEach-Object {
            (Get-DnsClientServerAddress -InterfaceIndex $_.ifIndex -ErrorAction SilentlyContinue).ServerAddresses
        } | Where-Object { $_ } | Sort-Object -Unique)
    $list = @()
    foreach ($ip in $servers) {
        $d = Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue
        if ($d) { $list += @{ address = $ip; autoUpgrade = [bool]$d.AutoUpgrade; fallback = [bool]$d.AllowFallbackToUdp } }
    }
    return $list
}

$script:WOCustom['DnsOverHttps'] = @{
    Describe  = { param($a) (T 'DNS chiffré (DoH) automatique pour les DNS configurés, repli UDP autorisé') }
    Get       = {
        param($a)
        return @{
            servers = @(Get-WODohServers)
            policy  = (Get-WORegState 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'DoHPolicy')
        }
    }
    IsDesired = {
        param($a, $s)
        if (@($s.servers).Count -eq 0) { return $true }
        $policyOk = ($s.policy.exists -and [int]$s.policy.value -ge 2)
        return ($policyOk -and @($s.servers | Where-Object { -not $_.autoUpgrade }).Count -eq 0)
    }
    Apply     = {
        param($a)
        Set-WORegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' 'DoHPolicy' 'DWord' 2
        foreach ($srv in @(Get-WODohServers)) {
            Set-DnsClientDohServerAddress -ServerAddress $srv.address -AutoUpgrade $true -AllowFallbackToUdp $true -ErrorAction Stop | Out-Null
            Write-WOLog (T '  DoH activé pour {0}' $($srv.address)) INFO
        }
        Clear-DnsClientCache
    }
    Restore   = {
        param($a, $s)
        foreach ($srv in @($s.servers)) {
            Set-DnsClientDohServerAddress -ServerAddress $srv.address -AutoUpgrade $srv.autoUpgrade -AllowFallbackToUdp $srv.fallback -ErrorAction SilentlyContinue | Out-Null
        }
        & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'; name = 'DoHPolicy' }) $s.policy
    }
}

# ================================================================ Nettoyage (non réversible)

$script:WOCustom['CleanTemp'] = @{
    Describe  = { param($a) (T 'fichiers temporaires de plus de 2 jours ({0})' $(Format-WOSize (Get-WOFolderSize @($env:TEMP, (Join-Path $env:SystemRoot 'Temp')) 2))) }
    Get       = { param($a) return @{ size = (Get-WOFolderSize @($env:TEMP, (Join-Path $env:SystemRoot 'Temp')) 2) } }
    IsDesired = { param($a, $s) return ($s.size -lt 1MB) }
    Apply     = {
        param($a)
        $limit = (Get-Date).AddDays(-2)
        foreach ($p in @($env:TEMP, (Join-Path $env:SystemRoot 'Temp'))) {
            Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -lt $limit } | Remove-Item -Force -ErrorAction SilentlyContinue
            Get-ChildItem -LiteralPath $p -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending |
                Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue) } | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
}

$script:WOCustom['CleanUpdateCache'] = @{
    Describe  = { param($a) (T 'cache de téléchargement Windows Update ({0})' $(Format-WOSize (Get-WOFolderSize @(Join-Path $env:SystemRoot 'SoftwareDistribution\Download')))) }
    Get       = { param($a) return @{ size = (Get-WOFolderSize @(Join-Path $env:SystemRoot 'SoftwareDistribution\Download')) } }
    # Sous 100 Mo, arrêter Windows Update pour vider son cache ne vaut pas la peine.
    IsDesired = { param($a, $s) return ($s.size -lt 100MB) }
    Apply     = {
        param($a)
        $dl = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
        Stop-Service -Name wuauserv, BITS -Force -ErrorAction Stop
        try { Get-ChildItem -LiteralPath $dl -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
        finally { Start-Service -Name BITS, wuauserv -ErrorAction SilentlyContinue }
    }
}

# DISM ne trouve du nouveau qu'après des mises à jour : relancé au plus tous les 30 jours. La date du dernier
# passage réussi est gardée dans backups\dism.json (Windows lance aussi ce nettoyage de lui-même, sans le dire).
$script:WODismEvery = 30

function Get-WODismLast {
    $f = Join-Path $script:WO.Root 'backups\dism.json'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { return [datetime](Read-WOJson $f).last } catch { return $null }
}

$script:WOCustom['ComponentCleanup'] = @{
    Describe  = {
        param($a)
        $last = Get-WODismLast
        $when = if ($last) { (T ', dernier passage le ') + $last.ToString('dd/MM/yyyy') } else { '' }
        (T 'nettoyage des composants Windows obsolètes (DISM /StartComponentCleanup, plusieurs minutes{0})' $when)
    }
    Get       = { param($a) return @{ last = (Get-WODismLast) } }
    IsDesired = { param($a, $s) return ($s.last -and ((Get-Date) - [datetime]$s.last).TotalDays -lt $script:WODismEvery) }
    Apply     = {
        param($a)
        Write-WOLog (T '  DISM en cours, cela peut prendre plusieurs minutes...') INFO
        $null = & dism.exe /Online /Cleanup-Image /StartComponentCleanup /NoRestart
        if ($LASTEXITCODE -ne 0) { throw (T 'DISM a échoué (code {0})' $LASTEXITCODE) }
        Save-WOJson -Object ([ordered]@{ last = (Get-Date -Format s) }) -Path (Join-Path $script:WO.Root 'backups\dism.json')
    }
}

$script:WOCustom['CleanShaderCache'] = @{
    Describe  = { param($a) (T 'caches de shaders DirectX, AMD, NVIDIA et Intel ({0})' $(Format-WOSize (Get-WOFolderSize (& $script:WOCustom['CleanShaderCache'].Paths)))) }
    # NVIDIA : DXCache et GLCache dans Local (anciens pilotes), PerDriverVersion dans LocalLow (pilotes récents).
    Paths     = {
        @('D3DSCache', 'AMD\DxCache', 'AMD\DxcCache', 'AMD\VkCache', 'NVIDIA\DXCache', 'NVIDIA\GLCache', 'Intel\ShaderCache') | ForEach-Object { Join-Path $env:LOCALAPPDATA $_ }
        @('NVIDIA\PerDriverVersion\DXCache', 'NVIDIA\PerDriverVersion\GLCache') | ForEach-Object { Join-Path $env:USERPROFILE "AppData\LocalLow\$_" }
    }
    Get       = { param($a) return @{ size = (Get-WOFolderSize (& $script:WOCustom['CleanShaderCache'].Paths)) } }
    IsDesired = { param($a, $s) return ($s.size -lt 1MB) }
    Apply     = {
        param($a)
        foreach ($p in (& $script:WOCustom['CleanShaderCache'].Paths)) {
            if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}

$script:WOCustom['CleanPaths'] = @{
    # Nettoyage générique décrit dans le catalogue : label, paths (variables d'environnement admises), days.
    # Seuls les fichiers plus vieux que « days » sont supprimés ; les dossiers vidés aussi, jamais les racines.
    Paths     = { param($a) @($a.paths | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_) }) }
    Describe  = { param($a) (T '{0} de plus de {1} jours ({2})' $($a.label) $($a.days) $(Format-WOSize (Get-WOFolderSize (& $script:WOCustom['CleanPaths'].Paths $a) ([int]$a.days)))) }
    Get       = { param($a) return @{ size = (Get-WOFolderSize (& $script:WOCustom['CleanPaths'].Paths $a) ([int]$a.days)) } }
    IsDesired = { param($a, $s) return ($s.size -lt 1MB) }
    Apply     = {
        param($a)
        $limit = (Get-Date).AddDays(-[int]$a.days)
        foreach ($p in (& $script:WOCustom['CleanPaths'].Paths $a)) {
            if (-not (Test-Path -LiteralPath $p)) { continue }
            if (Test-Path -LiteralPath $p -PathType Leaf) {
                if ((Get-Item -LiteralPath $p -Force).LastWriteTime -lt $limit) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
                continue
            }
            Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTime -lt $limit } | Remove-Item -Force -ErrorAction SilentlyContinue
            Get-ChildItem -LiteralPath $p -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending |
                Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue) } | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
}

$script:WOCustom['CleanDeliveryOptimization'] = @{
    Folder    = { Join-Path $env:SystemRoot 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache' }
    Describe  = { param($a) (T 'cache de l''optimisation de la distribution ({0})' $(Format-WOSize (Get-WOFolderSize @(& $script:WOCustom['CleanDeliveryOptimization'].Folder)))) }
    Get       = {
        param($a)
        if (-not $script:WOSys.IsAdmin) { throw (T 'droits administrateur requis') }
        return @{ size = (Get-WOFolderSize @(& $script:WOCustom['CleanDeliveryOptimization'].Folder)) }
    }
    IsDesired = { param($a, $s) return ($s.size -lt 5MB) }
    Apply     = { param($a) Delete-DeliveryOptimizationCache -Force -ErrorAction Stop }
}

function Get-WOOldDrivers {
    # Pilotes tiers du magasin de pilotes en plusieurs versions : toutes sauf la plus récente, et sauf celles
    # qu'un périphérique utilise (Windows refuse de les retirer : sans ce filtre, le nettoyage restait « à faire »
    # pour toujours). Regroupés par fichier .inf d'origine, fournisseur et classe.
    $all = @(Get-WindowsDriver -Online -ErrorAction Stop)
    $inUse = @(Get-CimInstance Win32_PnPSignedDriver -Property InfName -ErrorAction SilentlyContinue | ForEach-Object { $_.InfName } | Where-Object { $_ } | ForEach-Object { $_.ToLower() })
    $old = @()
    foreach ($g in ($all | Group-Object { '{0}|{1}|{2}' -f (Split-Path $_.OriginalFileName -Leaf), $_.ProviderName, $_.ClassName })) {
        if ($g.Count -lt 2) { continue }
        $sorted = @($g.Group | Sort-Object @{ Expression = { try { [version]$_.Version } catch { [version]'0.0' } } }, @{ Expression = { $_.Date } } -Descending)
        foreach ($d in $sorted[1..($sorted.Count - 1)]) {
            if ($inUse -contains ([string]$d.Driver).ToLower()) { continue }
            $old += [pscustomobject]@{ inf = $d.Driver; name = (Split-Path $d.OriginalFileName -Leaf); provider = $d.ProviderName; version = $d.Version }
        }
    }
    return $old
}

$script:WOCustom['CleanOldDrivers'] = @{
    Describe  = { param($a) (T 'anciennes versions de pilotes (la plus récente de chaque pilote est gardée)') }
    Get       = {
        param($a)
        if (-not $script:WOSys.IsAdmin) { throw (T 'droits administrateur requis') }
        return @{ old = @(Get-WOOldDrivers) }
    }
    IsDesired = { param($a, $s) return (@($s.old).Count -eq 0) }
    Apply     = {
        param($a)
        $removed = 0; $kept = 0
        foreach ($d in @(Get-WOOldDrivers)) {
            # Sans /force : Windows refuse de retirer un pilote encore utilisé par un périphérique.
            $null = & pnputil.exe /delete-driver $d.inf 2>&1
            if ($LASTEXITCODE -eq 0) { $removed++; Write-WOLog (T '  retiré : {0} {1} ({2}, {3})' $($d.name) $($d.version) $($d.provider) $($d.inf)) INFO }
            else { $kept++; Write-WOLog (T '  gardé par Windows (encore utilisé) : {0} {1} ({2})' $($d.name) $($d.version) $($d.inf)) SKIP }
        }
        Write-WOLog (T '  {0} ancienne(s) version(s) retirée(s), {1} gardée(s) par Windows' $removed $kept) INFO
    }
}

# ================================================================ Stockage

$script:WOCustom['ReservedStorageOff'] = @{
    Describe  = { param($a) (T 'stockage réservé de Windows désactivé (environ 7 Go libérés)') }
    Get       = {
        param($a)
        if (-not $script:WOSys.IsAdmin) { throw (T 'droits administrateur requis') }
        return @{ state = [string](Get-WindowsReservedStorageState -ErrorAction Stop).ReservedStorageState }
    }
    IsDesired = { param($a, $s) return ($s.state -eq 'Disabled') }
    Apply     = {
        param($a)
        # Refusé par Windows tant qu'une mise à jour est en cours d'installation : réessayer après le redémarrage.
        $null = Set-WindowsReservedStorageState -State Disabled -ErrorAction Stop
    }
    Restore   = { param($a, $s) if ($s.state -eq 'Enabled') { $null = Set-WindowsReservedStorageState -State Enabled -ErrorAction Stop } }
}

# ================================================================ Sécurité

$script:WOCustom['OptionalFeatureOff'] = @{
    # Fonctionnalités facultatives de Windows (catalogue : features). Absente de cette version de Windows = rien à faire.
    # Désactivées sans retirer leurs fichiers, pour pouvoir les remettre à l'annulation.
    Describe  = { param($a) (T 'fonctionnalité Windows désactivée : {0}' $(@($a.features) -join ', ')) }
    Get       = {
        param($a)
        if (-not $script:WOSys.IsAdmin) { throw (T 'droits administrateur requis') }
        $state = @{}
        foreach ($f in @($a.features)) {
            $x = $null
            try { $x = Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction Stop } catch { }
            $state[$f] = if ($x) { [string]$x.State } else { 'Absent' }
        }
        return $state
    }
    IsDesired = {
        param($a, $s)
        foreach ($f in @($a.features)) { if ($s.$f -in 'Enabled', 'EnablePending') { return $false } }
        return $true
    }
    Apply     = {
        param($a)
        foreach ($f in @($a.features)) {
            $x = Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue
            if ($x -and [string]$x.State -in 'Enabled', 'EnablePending') { $null = Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -ErrorAction Stop }
        }
    }
    Restore   = {
        param($a, $s)
        foreach ($f in @($a.features)) {
            if ($s.$f -in 'Enabled', 'EnablePending') { $null = Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart -ErrorAction Stop }
        }
    }
}
