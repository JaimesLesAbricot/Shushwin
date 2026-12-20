# Shushwin - réglages qui demandent du code (type "script") et rapports en lecture seule (type "report").
# Chaque script fournit Describe, Get, IsDesired, Apply et, s'il est réversible, Restore.

$script:WOCustom = @{}

# ================================================================ Performance

$script:WOCustom['PowerPlanBalanced'] = @{
    Describe  = { param($a) 'plan d''alimentation actif -> Utilisation normale (Balanced)' }
    Get       = {
        param($a)
        $o = (& powercfg.exe /getactivescheme) -join ' '
        return @{ guid = [regex]::Match($o, '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').Value }
    }
    IsDesired = { param($a, $s) return ($s.guid -eq '381b4222-f694-41f0-9685-ff5bb260df2e') }
    Apply     = {
        param($a)
        $null = & powercfg.exe /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
        if ($LASTEXITCODE -ne 0) { throw "powercfg a échoué (code $LASTEXITCODE)" }
    }
    Restore   = { param($a, $s) if ($s.guid) { $null = & powercfg.exe /setactive $s.guid } }
}

$script:WOCustom['Hibernation'] = @{
    Describe  = { param($a) 'hibernation désactivée (libère hiberfil.sys)' }
    Get       = {
        param($a)
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction SilentlyContinue).HibernateEnabled
        $file = Test-Path -LiteralPath (Join-Path $env:SystemDrive 'hiberfil.sys')
        return @{ enabled = (($v -eq 1) -or $file) }
    }
    IsDesired = { param($a, $s) return (-not $s.enabled) }
    Apply     = { param($a) $null = & powercfg.exe /hibernate off; if ($LASTEXITCODE -ne 0) { throw "powercfg a échoué (code $LASTEXITCODE)" } }
    Restore   = { param($a, $s) if ($s.enabled) { $null = & powercfg.exe /hibernate on } }
}

$script:WOCustom['RemoveUsePlatformClock'] = @{
    Describe  = { param($a) 'option de démarrage useplatformclock supprimée (HPET non forcé)' }
    Get       = {
        param($a)
        $b = Get-WOBcdValues
        if ($null -eq $b) { throw 'options de démarrage illisibles (droits administrateur requis)' }
        return @{ present = $b.ContainsKey('useplatformclock'); value = $b['useplatformclock'] }
    }
    IsDesired = { param($a, $s) return (-not $s.present) }
    Apply     = {
        param($a)
        $null = & bcdedit.exe /deletevalue '{current}' useplatformclock
        if ($LASTEXITCODE -ne 0) { throw "bcdedit a échoué (code $LASTEXITCODE)" }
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
    if ($LASTEXITCODE -ne 0) { throw "paramètre d'alimentation introuvable ($Setting)" }
    $hex = @([regex]::Matches($q, '0x([0-9a-fA-F]{8})') | ForEach-Object { $_.Groups[1].Value })
    if ($hex.Count -lt 2) { throw "valeur illisible pour $Setting" }
    return @{ scheme = $scheme; ac = [Convert]::ToInt32($hex[-2], 16) }
}

$script:WOCustom['PowerSettingAC'] = @{
    Describe  = { param($a) "plan d'alimentation actif, sur secteur : $($a.label) -> désactivé" }
    Get       = { param($a) Get-WOPowerSettingAC $a.subgroup $a.setting }
    IsDesired = { param($a, $s) return ($s.ac -eq [int]$a.value) }
    Apply     = {
        param($a)
        $null = & powercfg.exe /setacvalueindex SCHEME_CURRENT $a.subgroup $a.setting ([int]$a.value)
        if ($LASTEXITCODE -ne 0) { throw "powercfg a échoué (code $LASTEXITCODE)" }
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
    Describe  = { param($a) "NTFS : $($a.label) -> désactivée" }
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
        if ($LASTEXITCODE -ne 0) { throw "fsutil a échoué (code $LASTEXITCODE)" }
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
    Describe  = { param($a) "DirectX : $($a.setting)=$($a.value) (optimisations des jeux fenêtrés)" }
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
    Describe  = { param($a) "préférence GPU « Hautes performances » pour $($script:WOSys.Cs2Exe)" }
    Get       = { param($a) $st = Get-WORegState 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $script:WOSys.Cs2Exe; $st.exe = $script:WOSys.Cs2Exe; return $st }
    IsDesired = { param($a, $s) return ((Get-WODxSetting $s.value)['GpuPreference'] -eq '2') }
    Apply     = { param($a) Set-WORegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $script:WOSys.Cs2Exe 'String' 'GpuPreference=2;' }
    Restore   = { param($a, $s) & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'; name = $s.exe }) $s }
}

# ================================================================ Windows Update

$script:WOMicrosoftUpdateId = '7971f918-a847-4430-9279-4a52d1efe18d'

$script:WOCustom['MicrosoftUpdateOff'] = @{
    Describe  = { param($a) 'Windows Update ne met plus à jour les autres produits Microsoft' }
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
    Describe  = { param($a) 'désinstaller Microsoft Edge (méthode officielle EEE ; WebView2 conservé)' }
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
                throw 'Windows n''autorise la désinstallation d''Edge que depuis Paramètres > Applications > Applications installées > Microsoft Edge > Désinstaller (page ouverte si possible). En attendant, Edge reste bridé par APP-07'
            }
            throw "Windows a refusé la désinstallation (code $($p.ExitCode)) : Edge reste en place, bridé par APP-07"
        }
    }
    Restore   = {
        param($a, $s)
        if ($s.installed) { $null = Invoke-WOWinget @('install', '--id', 'Microsoft.Edge', '-e', '--silent', '--accept-package-agreements') }
    }
}

$script:WOCustom['OneDriveUninstall'] = @{
    Describe  = { param($a) 'désinstaller OneDrive' }
    Get       = { param($a) return @{ installed = (@(Get-WOUninstallEntry '^Microsoft OneDrive$').Count -gt 0) } }
    IsDesired = { param($a, $s) return (-not $s.installed) }
    Apply     = {
        param($a)
        $sf = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
        $redirected = @('Desktop', 'Personal', 'My Pictures', 'My Music', 'My Video', '{374DE290-123F-4565-9164-39C4925E467B}') |
            Where-Object { [string]$sf.$_ -match 'OneDrive' }
        if ($redirected.Count) {
            throw "dossiers redirigés vers OneDrive ($($redirected -join ', ')) : désactive la sauvegarde des dossiers dans OneDrive, puis relance"
        }
        $local = Join-Path $env:USERPROFILE 'OneDrive'
        if (Test-Path -LiteralPath $local) {
            Write-WOLog "  le dossier $local reste en place : vérifie que tes fichiers y sont bien téléchargés" WARN
        }
        Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        $e = @(Get-WOUninstallEntry '^Microsoft OneDrive$')[0]
        $cmd = Split-WOCommandLine $e.UninstallString
        $null = Start-Process -FilePath $cmd.File -ArgumentList $cmd.Args -Wait -PassThru
        Start-Sleep -Seconds 3
        if (@(Get-WOUninstallEntry '^Microsoft OneDrive$').Count) { throw 'OneDrive est toujours installé' }
    }
    Restore   = {
        param($a, $s)
        if ($s.installed) { $null = Invoke-WOWinget @('install', '--id', 'Microsoft.OneDrive', '-e', '--silent', '--accept-package-agreements') }
    }
}

$script:WOCustom['WingetUninstall'] = @{
    Describe  = { param($a) "désinstaller $($a.displayName) (winget $($a.wingetId))" }
    Get       = { param($a) return @{ installed = (@(Get-WOUninstallEntry $a.match).Count -gt 0) } }
    IsDesired = { param($a, $s) return (-not $s.installed) }
    Apply     = {
        param($a)
        $code = Invoke-WOWinget @('uninstall', '--id', $a.wingetId, '-e', '--silent')
        # Certains désinstalleurs rendent la main avant d'avoir fini : on attend jusqu'à 60 s.
        for ($i = 0; $i -lt 30 -and @(Get-WOUninstallEntry $a.match).Count; $i++) { Start-Sleep -Seconds 2 }
        if (@(Get-WOUninstallEntry $a.match).Count) { throw "toujours installé (winget code $code) : désinstalle-le depuis Paramètres > Applications" }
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
    Describe  = { param($a) "retirer du démarrage automatique : $($a.label)" }
    Get       = { param($a) return @{ entries = @(Get-WORunEntries @($a.patterns)) } }
    IsDesired = { param($a, $s) return (@($s.entries).Count -eq 0) }
    Apply     = {
        param($a)
        foreach ($e in @(Get-WORunEntries @($a.patterns))) {
            Remove-ItemProperty -LiteralPath $e.key -Name $e.name -ErrorAction Stop
            Write-WOLog "  retiré : $($e.key)\$($e.name)" INFO
        }
    }
    Restore   = {
        param($a, $s)
        foreach ($e in @($s.entries)) { Set-WORegValue $e.key $e.name $e.kind $e.value }
    }
}

$script:WOCustom['WidgetsPolicy'] = @{
    Describe  = { param($a) 'stratégie « Autoriser les widgets » désactivée (HKLM\...\Dsh\AllowNewsAndInterests = 0)' }
    Get       = { param($a) Get-WORegState 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' }
    IsDesired = { param($a, $s) return ($s.exists -and [int]$s.value -eq 0) }
    Apply     = {
        param($a)
        try { Set-WORegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 'DWord' 0 }
        catch [System.UnauthorizedAccessException] {
            # Le pilote UCPD de Windows bloque l'écriture de cette clé par script : seule la stratégie de groupe passe.
            throw 'clé protégée par Windows (UCPD), à faire à la main dans gpedit.msc : démarche pas à pas dans le menu, touche W (Configuration ordinateur > Modèles d''administration > Composants Windows > Widgets > « Autoriser les widgets » = Désactivé)'
        }
    }
    Restore   = { param($a, $s) & $script:WOHandlers['registry'].Restore ([pscustomobject]@{ path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; name = 'AllowNewsAndInterests' }) $s }
}

# ================================================================ Defender (ancien module DEF, retiré)

# Gardé seulement pour annuler les anciennes sauvegardes qui ont posé des exclusions Defender.
$script:WOCustom['DefenderExclusions'] = @{
    Describe  = { param($a) 'exclusions Defender posées par une ancienne version de l''outil (alors appelé WinOptimize)' }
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
    Describe  = { param($a) 'économies d''énergie de la carte Ethernet désactivées (coupure réseau de 2 à 5 s)' }
    Get       = { param($a) return @{ props = @(Get-WOEthernetPowerProps) } }
    IsDesired = { param($a, $s) return (@($s.props | Where-Object { $_.current -ne $_.off }).Count -eq 0) }
    Apply     = {
        param($a)
        foreach ($p in @(Get-WOEthernetPowerProps | Where-Object { $_.current -ne $_.off })) {
            Set-NetAdapterAdvancedProperty -Name $p.adapter -RegistryKeyword $p.keyword -RegistryValue $p.off -NoRestart -ErrorAction Stop
            Write-WOLog "  $($p.adapter) : $($p.display) -> désactivé" INFO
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
    Describe  = { param($a) 'DNS chiffré (DoH) automatique pour les DNS configurés, repli UDP autorisé' }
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
            Write-WOLog "  DoH activé pour $($srv.address)" INFO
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
    Describe  = { param($a) "fichiers temporaires de plus de 2 jours ($(Format-WOSize (Get-WOFolderSize @($env:TEMP, (Join-Path $env:SystemRoot 'Temp')) 2)))" }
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
    Describe  = { param($a) "cache de téléchargement Windows Update ($(Format-WOSize (Get-WOFolderSize @(Join-Path $env:SystemRoot 'SoftwareDistribution\Download'))))" }
    Get       = { param($a) return @{ size = (Get-WOFolderSize @(Join-Path $env:SystemRoot 'SoftwareDistribution\Download')) } }
    IsDesired = { param($a, $s) return ($s.size -lt 5MB) }
    Apply     = {
        param($a)
        $dl = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
        Stop-Service -Name wuauserv, BITS -Force -ErrorAction Stop
        try { Get-ChildItem -LiteralPath $dl -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
        finally { Start-Service -Name BITS, wuauserv -ErrorAction SilentlyContinue }
    }
}

$script:WOCustom['ComponentCleanup'] = @{
    Describe  = { param($a) 'nettoyage des composants Windows obsolètes (DISM /StartComponentCleanup, plusieurs minutes)' }
    Get       = { param($a) return @{ done = $false } }
    IsDesired = { param($a, $s) return $false }
    Apply     = {
        param($a)
        Write-WOLog '  DISM en cours, cela peut prendre plusieurs minutes...' INFO
        $null = & dism.exe /Online /Cleanup-Image /StartComponentCleanup /NoRestart
        if ($LASTEXITCODE -ne 0) { throw "DISM a échoué (code $LASTEXITCODE)" }
    }
}

$script:WOCustom['CleanShaderCache'] = @{
    Describe  = { param($a) "caches de shaders DirectX et AMD ($(Format-WOSize (Get-WOFolderSize (& $script:WOCustom['CleanShaderCache'].Paths))))" }
    Paths     = { @('D3DSCache', 'AMD\DxCache', 'AMD\DxcCache', 'AMD\VkCache', 'NVIDIA\DXCache', 'NVIDIA\GLCache') | ForEach-Object { Join-Path $env:LOCALAPPDATA $_ } }
    Get       = { param($a) return @{ size = (Get-WOFolderSize (& $script:WOCustom['CleanShaderCache'].Paths)) } }
    IsDesired = { param($a, $s) return ($s.size -lt 1MB) }
    Apply     = {
        param($a)
        foreach ($p in (& $script:WOCustom['CleanShaderCache'].Paths)) {
            if (Test-Path -LiteralPath $p) { Get-ChildItem -LiteralPath $p -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
}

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

# ================================================================ Rapports (lecture seule)
# Chaque rapport produit des lignes « libellé / valeur / état / conseil » avec Write-WOItem :
# l'écran Rapport les met en page ; ailleurs (application d'un profil) elles passent par le journal.

$script:WOCustom['ReportMachine'] = @{
    Report = {
        param($a)
        $s = $script:WOSys
        Write-WOItem 'Carte mère' (Get-WOShortBoard)
        Write-WOItem 'Processeur' ('{0} · {1} cœurs' -f (Get-WOShortCpu), $s.Cores)
        Write-WOItem 'Carte graphique' (Get-WOShortGpus)
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
        if ($mods.Count) {
            $gb = @($mods | ForEach-Object { [int]($_.Capacity / 1GB) })
            $speed = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
            $total = ($gb | Measure-Object -Sum).Sum
            $part = (@($mods | ForEach-Object { ([string]$_.PartNumber).Trim() } | Where-Object { $_ } | Sort-Object -Unique) -join ', ')
            $val = '{0} Go ({1} × {2} Go) à {3} MT/s' -f $total, $mods.Count, $gb[0], $speed
            if ($part) { $val += " · $part" }
            if ($speed -and $speed -le 4800 -and $s.CpuVendor -eq 'AMD') {
                Write-WOItem 'Mémoire' $val WARN 'vitesse de base DDR5 : EXPO semble désactivé dans le BIOS (gain réel en jeu, surtout sur les 1 % low)'
            }
            else { Write-WOItem 'Mémoire' $val }
        }
        Write-WOItem 'Windows' ('11 {0} {1} · build {2}.{3}{4}' -f (Get-WOEditionName), $s.DisplayVersion, $s.Build, $s.UBR, $(if ($s.IsInsider) { ' · Insider' } else { '' }))
        Write-WOItem 'Type de PC' $(if ($s.IsLaptop) { 'portable' } else { 'fixe' })
        if ($s.SteamLibraries.Count) { Write-WOItem 'Bibliothèques Steam' ($s.SteamLibraries -join ' · ') }
    }
}

$script:WOCustom['ReportNetwork'] = @{
    Report = {
        param($a)
        foreach ($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Sort-Object Status, Name)) {
            if ($ad.Status -ne 'Up') { Write-WOItem $ad.Name ("{0} · {1}" -f $ad.InterfaceDescription, 'déconnectée') SKIP; continue }
            $val = '{0} · {1}' -f $ad.InterfaceDescription, $ad.LinkSpeed
            $max = [regex]::Match($ad.InterfaceDescription, '(\d+(\.\d+)?)\s*G(b)?E', 'IgnoreCase')
            if ($max.Success -and $ad.Speed -lt [double]$max.Groups[1].Value * 1e9) {
                Write-WOItem $ad.Name $val WARN ("la carte accepte $($max.Groups[1].Value) Gbit/s : câble (Cat 5e ou mieux), switch ou box à vérifier ; sans effet sur le ping")
            }
            else { Write-WOItem $ad.Name $val OK }
        }
        $dns = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | ForEach-Object {
                (Get-DnsClientServerAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses } | Where-Object { $_ } | Sort-Object -Unique)
        if ($dns.Count) {
            $doh = @($dns | Where-Object { Get-DnsClientDohServerAddress -ServerAddress $_ -ErrorAction SilentlyContinue })
            Write-WOItem 'DNS' (($dns -join ', ') + $(if ($doh.Count -eq $dns.Count) { ' · chiffré (DoH)' } else { '' })) $(if ($doh.Count -eq $dns.Count) { 'OK' } else { 'INFO' })
        }
    }
}

$script:WOCustom['ReportVirtualAdapters'] = @{
    Report = {
        param($a)
        $v = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { -not $_.HardwareInterface })
        if ($v.Count -eq 0) { Write-WOItem 'Cartes virtuelles' 'aucune' SKIP; return }
        $names = @($v | ForEach-Object { '{0} ({1})' -f $_.Name, $(if ($_.Status -eq 'Up') { 'active' } else { 'inactive' }) })
        Write-WOItem 'Cartes virtuelles' ($names -join ' · ') INFO
    }
}

$script:WOCustom['ReportDrivers'] = @{
    Report = {
        param($a)
        foreach ($g in @(Get-CimInstance Win32_VideoController)) {
            $date = if ($g.DriverDate) { ([datetime]$g.DriverDate) } else { $null }
            $val = 'pilote {0}{1}' -f $g.DriverVersion, $(if ($date) { ' du ' + $date.ToString('dd/MM/yyyy') } else { '' })
            $old = $date -and $date -lt (Get-Date).AddMonths(-6) -and $g.Name -notmatch 'Radeon\(TM\) Graphics'
            Write-WOItem (($g.Name -replace '\((R|TM)\)', '') -replace '\s+', ' ').Trim() $val $(if ($old) { 'WARN' } else { 'INFO' }) $(if ($old) { 'pilote de plus de 6 mois : une mise à jour est conseillée' } else { '' })
        }
        foreach ($e in @(Get-WOUninstallEntry '^(AMD Software|AMD Chipset Software|NVIDIA Graphics Driver|NVIDIA App|Intel.*Graphics)')) {
            Write-WOItem $e.DisplayName ('version ' + $e.DisplayVersion)
        }
        if ($script:WOSys.IsX3D -and $script:WOSys.Cores -gt 8) {
            Write-WOItem 'Pilote chipset' 'X3D à deux CCD' WARN 'le pilote chipset AMD (3D V-Cache Optimizer) est indispensable'
        }
        $links = @()
        if ($script:WOSys.CpuVendor -eq 'AMD' -or $script:WOSys.HasAmdGpu) { $links += 'amd.com/fr/support/download/drivers.html' }
        if ($script:WOSys.HasNvidia) { $links += 'nvidia.com/fr-fr/drivers' }
        if ($links.Count) { Write-WOItem 'Dernières versions' ($links -join ' · ') SKIP }
    }
}

$script:WOCustom['ReportBios'] = @{
    Report = {
        param($a)
        $s = $script:WOSys
        $val = '{0}{1}' -f $s.BiosVersion, $(if ($s.BiosDate) { ' du ' + $s.BiosDate.ToString('dd/MM/yyyy') } else { '' })
        if ($s.BiosDate -and $s.BiosDate -lt (Get-Date).AddMonths(-12)) {
            Write-WOItem 'BIOS' $val WARN 'plus d''un an : mise à jour conseillée depuis le site du fabricant de la carte mère'
        }
        else { Write-WOItem 'BIOS' $val OK }
        if ($s.CpuVendor -eq 'AMD' -and -not $s.IsLaptop) {
            Write-WOItem 'Réglages BIOS conseillés' 'EXPO · Above 4G + Resizable BAR · SVM + IOMMU (FACEIT) · iGPU coupé si aucun écran dessus' SKIP
        }
    }
}

function Get-WOEvents {
    # Événements d'un journal sur les derniers jours ; tableau vide si le journal est illisible.
    param([string]$Log, [hashtable]$Filter, [int]$Days = 30)
    $f = @{ LogName = $Log; StartTime = (Get-Date).AddDays(-$Days) } + $Filter
    try { return @(Get-WinEvent -FilterHashtable $f -ErrorAction Stop) } catch { return @() }
}

function Write-WOEventLine {
    # OK si aucun événement, sinon nombre + date du dernier, en avertissement avec un conseil.
    param([string]$Label, [object[]]$Events, [string]$Advice, [string]$Extra = '')
    if ($Events.Count -eq 0) { Write-WOItem $Label 'rien à signaler' OK; return }
    $last = ($Events | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated.ToString('dd/MM à HH:mm')
    Write-WOItem $Label ('{0} fois, la dernière le {1}{2}' -f $Events.Count, $last, $Extra) WARN $Advice
}

$script:WOCustom['ReportStability'] = @{
    Report = {
        param($a)
        $whea = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-WHEA-Logger' })
        $fatal = @($whea | Where-Object { $_.Id -in 1, 18, 20, 46 })
        Write-WOEventLine 'Erreurs matérielles (WHEA)' $whea 'souvent la RAM (EXPO) ou un undervolt trop poussé : revenir aux réglages par défaut du BIOS et retester' $(if ($whea.Count) { " · $($fatal.Count) fatale(s)" } else { '' })
        $bsod = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 })
        $codes = @($bsod | ForEach-Object { [regex]::Match($_.Message, '0x[0-9a-fA-F]{8}').Value } | Where-Object { $_ } | Sort-Object -Unique)
        Write-WOEventLine 'Écrans bleus' $bsod 'chercher le code ; minidumps dans C:\Windows\Minidump (lisibles avec WinDbg)' $(if ($codes.Count) { ' · ' + ($codes -join ', ') } else { '' })
        $kp = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 })
        Write-WOEventLine 'Arrêts brutaux' $kp 'coupure de courant ou bouton maintenu ? Sinon, instabilité RAM ou CPU à surveiller'
        $tdr = @(Get-WOEvents 'System' @{ ProviderName = 'Display'; Id = 4101 })
        Write-WOEventLine 'Plantages du pilote graphique' $tdr 'réinstaller le pilote proprement (DDU) ou retirer l''overclock/undervolt GPU dans Adrenalin'
        $cs2 = @(Get-WOEvents 'Application' @{ ProviderName = 'Application Error'; Id = 1000 } | Where-Object { $_.Message -match 'cs2\.exe' })
        Write-WOEventLine 'Plantages de CS2' $cs2 'vérifier l''intégrité des fichiers dans Steam ; avec des WHEA ou des plantages GPU en plus : matériel ou pilote'
        try {
            $rel = Get-CimInstance Win32_ReliabilityStabilityMetrics -ErrorAction Stop | Sort-Object TimeGenerated -Descending | Select-Object -First 1
            if ($rel) {
                $idx = [Math]::Round($rel.SystemStabilityIndex, 1)
                Write-WOItem 'Indice de fiabilité' ('{0} / 10' -f $idx) $(if ($idx -lt 5) { 'WARN' } elseif ($idx -ge 9) { 'OK' } else { 'INFO' })
            }
        }
        catch { }
        $dumps = @(Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'Minidump') -Filter *.dmp -ErrorAction SilentlyContinue)
        if ($dumps.Count) { Write-WOItem 'Minidumps' ('{0}, le plus récent du {1:dd/MM/yyyy}' -f $dumps.Count, ($dumps | Sort-Object LastWriteTime -Descending)[0].LastWriteTime) INFO }
    }
}

$script:WOCustom['ReportSsd'] = @{
    Report = {
        param($a)
        $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Sort-Object DeviceId)
        if ($disks.Count -eq 0) { Write-WOItem 'Disques' 'illisibles' WARN; return }
        # Lettres de lecteur par disque physique.
        $letters = @{}
        foreach ($p in @(Get-Partition -ErrorAction SilentlyContinue | Where-Object DriveLetter)) {
            $letters[[string]$p.DiskNumber] = @($letters[[string]$p.DiskNumber]) + "$($p.DriveLetter):" | Where-Object { $_ }
        }
        $vols = @{}
        foreach ($v in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.Size -gt 0 })) { $vols["$($v.DriveLetter):"] = $v }
        foreach ($d in $disks) {
            $name = ($d.FriendlyName -replace '\s+', ' ').Trim()
            $drv = @($letters[[string]$d.DeviceId])
            $label = if ($drv.Count) { '{0}  {1}' -f ($drv -join ' '), $name } else { $name }
            $health = switch ($d.HealthStatus) { 'Healthy' { 'bon état' } 'Warning' { 'à surveiller' } 'Unhealthy' { 'défaillant' } default { [string]$d.HealthStatus } }
            $val = '{0} · {1} {2} · {3} · firmware {4}' -f $health, $d.BusType, $d.MediaType, (Format-WOSize ([double]$d.Size)), $d.FirmwareVersion
            $lvl = if ($d.HealthStatus -eq 'Healthy') { 'OK' } elseif ($d.HealthStatus -eq 'Unhealthy') { 'ERR' } else { 'WARN' }
            $adv = if ($lvl -ne 'OK') { 'sauvegarder les données de ce disque sans attendre' } else { '' }
            Write-WOItem $label $val $lvl $adv
            foreach ($l in $drv) {
                $v = $vols[$l]
                if (-not $v) { continue }
                $pct = [int][Math]::Round(100 * $v.SizeRemaining / $v.Size)
                $txt = '{0} libres sur {1} ({2} %)' -f (Format-WOSize ([double]$v.SizeRemaining)), (Format-WOSize ([double]$v.Size)), $pct
                if ($pct -lt 15) { Write-WOItem "$l espace libre" $txt WARN 'moins de 15 % libres : un SSD presque plein ralentit' -Sub }
                else { Write-WOItem "$l espace libre" $txt INFO -Sub }
            }
            $rc = $null
            try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
            if ($rc -and ($null -ne $rc.Wear -or $rc.Temperature)) {
                $parts = @()
                if ($null -ne $rc.Wear) { $parts += "usure $($rc.Wear) %" }
                if ($rc.Temperature) { $parts += "$($rc.Temperature) °C (max $($rc.TemperatureMax) °C)" }
                if ($null -ne $rc.PowerOnHours) { $parts += "$($rc.PowerOnHours) h" }
                $errors = [int64]$rc.ReadErrorsUncorrected + [int64]$rc.WriteErrorsUncorrected
                $parts += "$errors erreur(s)"
                $bad = ($rc.Wear -ge 80) -or ($errors -gt 0) -or ($rc.Temperature -ge 70)
                Write-WOItem 'Santé détaillée' ($parts -join ' · ') $(if ($bad) { 'WARN' } else { 'INFO' }) $(if ($rc.Wear -ge 80) { 'usure élevée : prévoir le remplacement et sauvegarder' } else { '' }) -Sub
            }
            elseif (-not $script:WOSys.IsAdmin) { Write-WOItem 'Santé détaillée' 'usure, température et erreurs lisibles en admin' SKIP -Sub }
            if ($name -match 'Kingston') { Write-WOItem 'Firmware' 'à vérifier avec Kingston SSD Manager (winget Kingston.SSDManager)' SKIP -Sub }
            elseif ($name -match 'Samsung') { Write-WOItem 'Firmware' 'à vérifier avec Samsung Magician' SKIP -Sub }
        }
        $trim = (& fsutil.exe behavior query DisableDeleteNotify 2>$null) -join ' '
        if ($trim -match 'NTFS\D*=\s*0') { Write-WOItem 'TRIM' 'actif' OK }
        elseif ($trim -match 'NTFS\D*=\s*1') { Write-WOItem 'TRIM' 'désactivé' WARN 'à réactiver en admin : fsutil behavior set DisableDeleteNotify 0' }
        else { Write-WOItem 'TRIM' 'illisible sans admin' SKIP }
    }
}

$script:WOCustom['ReportHags'] = @{
    Report = {
        param($a)
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).HwSchMode
        $txt = switch ($v) { 2 { 'activée' } 1 { 'désactivée' } default { 'par défaut' } }
        Write-WOItem 'Planification GPU (HAGS)' "$txt · laissée telle quelle" INFO
    }
}

$script:WOCustom['ReportCopilotKey'] = @{
    Report = {
        param($a)
        Write-WOItem 'Touche Copilot' 'sans l''appli Copilot, Windows ouvre la recherche : rien à modifier' INFO
    }
}

$script:WOCustom['ReportSearchIndex'] = @{
    Report = {
        param($a)
        $rules = 'HKLM:\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules'
        $urls = @(Get-ChildItem -LiteralPath $rules -ErrorAction SilentlyContinue | ForEach-Object {
                try { if ($_.GetValue('Include') -eq 1) { $_.GetValue('URL') } } catch { }
            } | Where-Object { $_ })
        if ($urls.Count -eq 0) { Write-WOItem 'Indexation' 'emplacements illisibles (par défaut : menu Démarrer et profil)' INFO; return }
        $hit = @()
        foreach ($l in @($script:WOSys.SteamLibraries)) {
            if (-not $l) { continue }
            foreach ($u in $urls) { if ($u -match [regex]::Escape($l)) { $hit += $l } }
        }
        if ($hit.Count) { Write-WOItem 'Indexation' ($hit -join ' · ') WARN 'à exclure dans les Options d''indexation' }
        else { Write-WOItem 'Indexation' 'bibliothèques Steam non indexées' OK }
    }
}

$script:WOCustom['ReportNvidiaLeftovers'] = @{
    Report = {
        param($a)
        if ($script:WOSys.HasNvidia) { return }
        foreach ($e in @(Get-WOUninstallEntry '^NVIDIA')) {
            if ($e.UninstallString) { Write-WOItem 'Reste NVIDIA' $e.DisplayName WARN 'désinstallable depuis Paramètres > Applications' }
            else { Write-WOItem 'Reste NVIDIA' "$($e.DisplayName) (sans désinstalleur)" SKIP 'inoffensif ; nettoyage possible avec DDU (winget Wagnardsoft.DisplayDriverUninstaller)' }
        }
    }
}

$script:WOCustom['ReportCs2Advice'] = @{
    Report = {
        param($a)
        if ($script:WOSys.HasAmdGpu) {
            Write-WOItem 'Dans CS2' 'AMD Anti-Lag 2 activé dans le menu vidéo' INFO
            Write-WOItem 'Dans Adrenalin' 'profil CS2 : Chill, Boost, RSR et Anti-Lag du pilote désactivés' INFO
        }
        if ($script:WOSys.HasNvidia) { Write-WOItem 'Dans CS2' 'NVIDIA Reflex activé dans le menu vidéo' INFO }
        Write-WOItem 'Options de lancement' '+fps_max seulement ; jamais -insecure (désactive VAC)' INFO
    }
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
