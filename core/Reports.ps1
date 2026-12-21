# Shushwin - rapports en lecture seule (type "report" du catalogue, écran Rapport du menu).
# Chaque rapport s'enregistre dans $script:WOCustom (défini dans Custom.ps1) avec Describe et Run.

# ================================================================ Rapports (lecture seule)
# Chaque rapport produit des lignes « libellé / valeur / état / conseil » avec Write-WOItem :
# l'écran Rapport les met en page ; ailleurs (application d'un profil) elles passent par le journal.

function Get-WOMemoryAdvice {
    # Mémoire restée à la vitesse de base JEDEC : profil EXPO (AMD, DDR5) ou XMP (Intel, DDR4) sans doute coupé.
    # SMBIOSMemoryType : 26 = DDR4, 34 = DDR5 ; inconnu : déduit de la vitesse. Portables exclus (mémoire
    # souvent soudée, sans profil). Renvoie $null si rien à signaler.
    param([int]$Type, [int]$Speed, [string]$CpuVendor, [bool]$IsLaptop)
    if ($IsLaptop -or $Speed -le 0) { return $null }
    $ddr = switch ($Type) { 34 { 'DDR5' } 26 { 'DDR4' } default { if ($Speed -gt 3600) { 'DDR5' } else { 'DDR4' } } }
    $base = if ($ddr -eq 'DDR5') { 4800 } else { 2666 }
    if ($Speed -gt $base) { return $null }
    $xmp = if ($CpuVendor -eq 'AMD' -and $ddr -eq 'DDR5') { 'EXPO' } elseif ($CpuVendor -eq 'AMD') { 'XMP (DOCP)' } elseif ($CpuVendor -eq 'Intel') { 'XMP' } else { 'EXPO / XMP' }
    return @{ Ddr = $ddr; Profile = $xmp }
}

function Get-WOBiosAdvice {
    # Réglages BIOS conseillés pour un PC fixe, selon le processeur ; $null pour un portable.
    param([string]$CpuVendor, [bool]$IsLaptop)
    if ($IsLaptop) { return $null }
    switch ($CpuVendor) {
        'AMD' { return (T 'EXPO · Above 4G + Resizable BAR · SVM + IOMMU (FACEIT) · iGPU coupé si aucun écran dessus') }
        'Intel' { return (T 'XMP · Above 4G + Resizable BAR · VT-x + VT-d (FACEIT)') }
        default { return $null }
    }
}

function Test-WOIntegratedGpu {
    # Puce graphique intégrée au processeur : son pilote vient souvent du fabricant du PC ou de Windows Update,
    # un pilote ancien n'y est pas un problème.
    param([string]$Name)
    return ($Name -match 'Radeon\(TM\)( \d+M)? Graphics$' -or $Name -match '^Intel.*(UHD|Iris|HD Graphics)' -or $Name -match '^Intel\(R\) (Arc\(TM\) )?Graphics$')
}

function Get-WOGpuTools {
    # Logiciels où se règlent l'overclock ou l'undervolt de la carte graphique, selon les cartes présentes.
    param($Sys = $script:WOSys)
    $tools = @()
    if ($Sys.HasAmdGpu) { $tools += 'Adrenalin' }
    if ($Sys.HasNvidia) { $tools += 'MSI Afterburner / NVIDIA App' }
    if ($Sys.HasIntelGpu -and -not $Sys.HasAmdGpu -and -not $Sys.HasNvidia) { $tools += 'Intel Graphics Software' }
    if (-not $tools.Count) { $tools += (T 'logiciel du pilote') }
    return ($tools -join ', ')
}

$script:WOCustom['ReportMachine'] = @{
    Report = {
        param($a)
        $s = $script:WOSys
        Write-WOItem (T 'Carte mère') (Get-WOShortBoard)
        Write-WOItem (T 'Processeur') ((T '{0} · {1} cœurs') -f (Get-WOShortCpu), $s.Cores)
        Write-WOItem (T 'Carte graphique') (Get-WOShortGpus)
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
        if ($mods.Count) {
            $gb = @($mods | ForEach-Object { [int]($_.Capacity / 1GB) })
            $speed = ($mods | Measure-Object ConfiguredClockSpeed -Maximum).Maximum
            $total = ($gb | Measure-Object -Sum).Sum
            $part = (@($mods | ForEach-Object { ([string]$_.PartNumber).Trim() } | Where-Object { $_ } | Sort-Object -Unique) -join ', ')
            $val = (T '{0} Go ({1} × {2} Go) à {3} MT/s') -f $total, $mods.Count, $gb[0], $speed
            if ($part) { $val += " · $part" }
            $adv = Get-WOMemoryAdvice ([int]@($mods)[0].SMBIOSMemoryType) ([int]$speed) $s.CpuVendor $s.IsLaptop
            if ($adv) {
                Write-WOItem (T 'Mémoire') $val WARN (T 'vitesse de base {0} : {1} semble désactivé dans le BIOS (gain réel en jeu, surtout sur les 1 % low)' $adv.Ddr $adv.Profile)
            }
            else { Write-WOItem (T 'Mémoire') $val }
        }
        Write-WOItem 'Windows' ((T '11 {0} {1} · build {2}.{3}{4}') -f (Get-WOEditionName), $s.DisplayVersion, $s.Build, $s.UBR, $(if ($s.IsInsider) { (T ' · Insider') } else { '' }))
        Write-WOItem (T 'Type de PC') $(if ($s.IsLaptop) { (T 'portable') } else { (T 'fixe') })
        if ($s.SteamLibraries.Count) { Write-WOItem (T 'Bibliothèques Steam') ($s.SteamLibraries -join ' · ') }
    }
}

$script:WOCustom['ReportNetwork'] = @{
    Report = {
        param($a)
        foreach ($ad in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Sort-Object Status, Name)) {
            if ($ad.Status -ne 'Up') { Write-WOItem $ad.Name ("{0} · {1}" -f $ad.InterfaceDescription, (T 'déconnectée')) SKIP; continue }
            $val = '{0} · {1}' -f $ad.InterfaceDescription, $ad.LinkSpeed
            $max = [regex]::Match($ad.InterfaceDescription, '(\d+(\.\d+)?)\s*G(b)?E', 'IgnoreCase')
            if ($max.Success -and $ad.Speed -lt [double]$max.Groups[1].Value * 1e9) {
                Write-WOItem $ad.Name $val WARN ((T 'la carte accepte {0} Gbit/s : câble (Cat 5e ou mieux), switch ou box à vérifier ; sans effet sur le ping' $($max.Groups[1].Value)))
            }
            else { Write-WOItem $ad.Name $val OK }
        }
        $dns = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up' | ForEach-Object {
                (Get-DnsClientServerAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses } | Where-Object { $_ } | Sort-Object -Unique)
        if ($dns.Count) {
            $doh = @($dns | Where-Object { Get-DnsClientDohServerAddress -ServerAddress $_ -ErrorAction SilentlyContinue })
            Write-WOItem 'DNS' (($dns -join ', ') + $(if ($doh.Count -eq $dns.Count) { (T ' · chiffré (DoH)') } else { '' })) $(if ($doh.Count -eq $dns.Count) { 'OK' } else { 'INFO' })
        }
    }
}

$script:WOCustom['ReportVirtualAdapters'] = @{
    Report = {
        param($a)
        $v = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { -not $_.HardwareInterface })
        if ($v.Count -eq 0) { Write-WOItem (T 'Cartes virtuelles') (T 'aucune') SKIP; return }
        $names = @($v | ForEach-Object { '{0} ({1})' -f $_.Name, $(if ($_.Status -eq 'Up') { (T 'active') } else { (T 'inactive') }) })
        Write-WOItem (T 'Cartes virtuelles') ($names -join ' · ') INFO
    }
}

$script:WOCustom['ReportDrivers'] = @{
    Report = {
        param($a)
        foreach ($g in @(Get-CimInstance Win32_VideoController)) {
            $date = if ($g.DriverDate) { ([datetime]$g.DriverDate) } else { $null }
            $val = (T 'pilote {0}{1}') -f $g.DriverVersion, $(if ($date) { (T ' du ') + $date.ToString('dd/MM/yyyy') } else { '' })
            $old = $date -and $date -lt (Get-Date).AddMonths(-6) -and -not (Test-WOIntegratedGpu $g.Name)
            Write-WOItem (($g.Name -replace '\((R|TM)\)', '') -replace '\s+', ' ').Trim() $val $(if ($old) { 'WARN' } else { 'INFO' }) $(if ($old) { (T 'pilote de plus de 6 mois : une mise à jour est conseillée') } else { '' })
        }
        foreach ($e in @(Get-WOUninstallEntry '^(AMD Software|AMD Chipset Software|NVIDIA Graphics Driver|NVIDIA App|Intel.*Graphics)')) {
            Write-WOItem $e.DisplayName ((T 'version ') + $e.DisplayVersion)
        }
        if ($script:WOSys.IsX3D -and $script:WOSys.Cores -gt 8) {
            Write-WOItem (T 'Pilote chipset') (T 'X3D à deux CCD') WARN (T 'le pilote chipset AMD (3D V-Cache Optimizer) est indispensable')
        }
        $links = @()
        if ($script:WOSys.CpuVendor -eq 'AMD' -or $script:WOSys.HasAmdGpu) { $links += (T 'amd.com/fr/support/download/drivers.html') }
        if ($script:WOSys.HasNvidia) { $links += 'nvidia.com/fr-fr/drivers' }
        if ($script:WOSys.CpuVendor -eq 'Intel' -or $script:WOSys.HasIntelGpu) { $links += (T 'intel.fr/content/www/fr/fr/support/detect.html') }
        if ($links.Count) { Write-WOItem (T 'Dernières versions') ($links -join ' · ') SKIP }
    }
}

$script:WOCustom['ReportBios'] = @{
    Report = {
        param($a)
        $s = $script:WOSys
        $val = '{0}{1}' -f $s.BiosVersion, $(if ($s.BiosDate) { (T ' du ') + $s.BiosDate.ToString('dd/MM/yyyy') } else { '' })
        if ($s.BiosDate -and $s.BiosDate -lt (Get-Date).AddMonths(-12)) {
            Write-WOItem 'BIOS' $val WARN (T 'plus d''un an : mise à jour conseillée depuis le site du fabricant de la carte mère')
        }
        else { Write-WOItem 'BIOS' $val OK }
        $adv = Get-WOBiosAdvice $s.CpuVendor $s.IsLaptop
        if ($adv) { Write-WOItem (T 'Réglages BIOS conseillés') $adv SKIP }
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
    if ($Events.Count -eq 0) { Write-WOItem $Label (T 'rien à signaler') OK; return }
    $last = ($Events | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated.ToString((T 'dd/MM à HH:mm'))
    Write-WOItem $Label ((T '{0} fois, la dernière le {1}{2}') -f $Events.Count, $last, $Extra) WARN $Advice
}

$script:WOCustom['ReportStability'] = @{
    Report = {
        param($a)
        $whea = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-WHEA-Logger' })
        $fatal = @($whea | Where-Object { $_.Id -in 1, 18, 20, 46 })
        Write-WOEventLine (T 'Erreurs matérielles (WHEA)') $whea (T 'souvent la RAM (EXPO ou XMP) ou un undervolt trop poussé : revenir aux réglages par défaut du BIOS et retester') $(if ($whea.Count) { (T ' · {0} fatale(s)' $fatal.Count) } else { '' })
        $bsod = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 })
        $codes = @($bsod | ForEach-Object { [regex]::Match($_.Message, '0x[0-9a-fA-F]{8}').Value } | Where-Object { $_ } | Sort-Object -Unique)
        Write-WOEventLine (T 'Écrans bleus') $bsod (T 'chercher le code ; minidumps dans C:\Windows\Minidump (lisibles avec WinDbg)') $(if ($codes.Count) { ' · ' + ($codes -join ', ') } else { '' })
        $kp = @(Get-WOEvents 'System' @{ ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 })
        Write-WOEventLine (T 'Arrêts brutaux') $kp (T 'coupure de courant ou bouton maintenu ? Sinon, instabilité RAM ou CPU à surveiller')
        $tdr = @(Get-WOEvents 'System' @{ ProviderName = 'Display'; Id = 4101 })
        Write-WOEventLine (T 'Plantages du pilote graphique') $tdr (T 'réinstaller le pilote proprement (DDU) ou retirer l''overclock/undervolt GPU ({0})' (Get-WOGpuTools))
        $cs2 = @(Get-WOEvents 'Application' @{ ProviderName = (T 'Application Error'); Id = 1000 } | Where-Object { $_.Message -match 'cs2\.exe' })
        Write-WOEventLine (T 'Plantages de CS2') $cs2 (T 'vérifier l''intégrité des fichiers dans Steam ; avec des WHEA ou des plantages GPU en plus : matériel ou pilote')
        try {
            $rel = Get-CimInstance Win32_ReliabilityStabilityMetrics -ErrorAction Stop | Sort-Object TimeGenerated -Descending | Select-Object -First 1
            if ($rel) {
                $idx = [Math]::Round($rel.SystemStabilityIndex, 1)
                Write-WOItem (T 'Indice de fiabilité') ('{0} / 10' -f $idx) $(if ($idx -lt 5) { 'WARN' } elseif ($idx -ge 9) { 'OK' } else { 'INFO' })
            }
        }
        catch { }
        $dumps = @(Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'Minidump') -Filter *.dmp -ErrorAction SilentlyContinue)
        if ($dumps.Count) { Write-WOItem 'Minidumps' ((T '{0}, le plus récent du {1:dd/MM/yyyy}') -f $dumps.Count, ($dumps | Sort-Object LastWriteTime -Descending)[0].LastWriteTime) INFO }
    }
}

$script:WOCustom['ReportSsd'] = @{
    Report = {
        param($a)
        $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Sort-Object DeviceId)
        if ($disks.Count -eq 0) { Write-WOItem (T 'Disques') (T 'illisibles') WARN; return }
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
            $health = switch ($d.HealthStatus) { 'Healthy' { (T 'bon état') } 'Warning' { (T 'à surveiller') } 'Unhealthy' { (T 'défaillant') } default { [string]$d.HealthStatus } }
            $val = (T '{0} · {1} {2} · {3} · firmware {4}') -f $health, $d.BusType, $d.MediaType, (Format-WOSize ([double]$d.Size)), $d.FirmwareVersion
            $lvl = if ($d.HealthStatus -eq 'Healthy') { 'OK' } elseif ($d.HealthStatus -eq 'Unhealthy') { 'ERR' } else { 'WARN' }
            $adv = if ($lvl -ne 'OK') { (T 'sauvegarder les données de ce disque sans attendre') } else { '' }
            Write-WOItem $label $val $lvl $adv
            foreach ($l in $drv) {
                $v = $vols[$l]
                if (-not $v) { continue }
                $pct = [int][Math]::Round(100 * $v.SizeRemaining / $v.Size)
                $txt = (T '{0} libres sur {1} ({2} %)') -f (Format-WOSize ([double]$v.SizeRemaining)), (Format-WOSize ([double]$v.Size)), $pct
                if ($pct -lt 15) { Write-WOItem (T '{0} espace libre' $l) $txt WARN (T 'moins de 15 % libres : un SSD presque plein ralentit') -Sub }
                else { Write-WOItem (T '{0} espace libre' $l) $txt INFO -Sub }
            }
            $rc = $null
            try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
            if ($rc -and ($null -ne $rc.Wear -or $rc.Temperature)) {
                $parts = @()
                if ($null -ne $rc.Wear) { $parts += (T 'usure {0} %' $($rc.Wear)) }
                if ($rc.Temperature) { $parts += (T '{0} °C (max {1} °C)' $($rc.Temperature) $($rc.TemperatureMax)) }
                if ($null -ne $rc.PowerOnHours) { $parts += "$($rc.PowerOnHours) h" }
                $errors = [int64]$rc.ReadErrorsUncorrected + [int64]$rc.WriteErrorsUncorrected
                $parts += (T '{0} erreur(s)' $errors)
                $bad = ($rc.Wear -ge 80) -or ($errors -gt 0) -or ($rc.Temperature -ge 70)
                Write-WOItem (T 'Santé détaillée') ($parts -join ' · ') $(if ($bad) { 'WARN' } else { 'INFO' }) $(if ($rc.Wear -ge 80) { (T 'usure élevée : prévoir le remplacement et sauvegarder') } else { '' }) -Sub
            }
            elseif (-not $script:WOSys.IsAdmin) { Write-WOItem (T 'Santé détaillée') (T 'usure, température et erreurs lisibles en admin') SKIP -Sub }
            if ($name -match 'Kingston') { Write-WOItem 'Firmware' (T 'à vérifier avec Kingston SSD Manager (winget Kingston.SSDManager)') SKIP -Sub }
            elseif ($name -match 'Samsung') { Write-WOItem 'Firmware' (T 'à vérifier avec Samsung Magician') SKIP -Sub }
        }
        $trim = (& fsutil.exe behavior query DisableDeleteNotify 2>$null) -join ' '
        if ($trim -match 'NTFS\D*=\s*0') { Write-WOItem 'TRIM' (T 'actif') OK }
        elseif ($trim -match 'NTFS\D*=\s*1') { Write-WOItem 'TRIM' (T 'désactivé') WARN (T 'à réactiver en admin : fsutil behavior set DisableDeleteNotify 0') }
        else { Write-WOItem 'TRIM' (T 'illisible sans admin') SKIP }
    }
}

$script:WOCustom['ReportHags'] = @{
    Report = {
        param($a)
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).HwSchMode
        $txt = switch ($v) { 2 { (T 'activée') } 1 { (T 'désactivée') } default { (T 'par défaut') } }
        Write-WOItem (T 'Planification GPU (HAGS)') (T '{0} · laissée telle quelle' $txt) INFO
    }
}

$script:WOCustom['ReportCopilotKey'] = @{
    Report = {
        param($a)
        Write-WOItem (T 'Touche Copilot') (T 'sans l''appli Copilot, Windows ouvre la recherche : rien à modifier') INFO
    }
}

$script:WOCustom['ReportSearchIndex'] = @{
    Report = {
        param($a)
        $rules = 'HKLM:\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules'
        $urls = @(Get-ChildItem -LiteralPath $rules -ErrorAction SilentlyContinue | ForEach-Object {
                try { if ($_.GetValue('Include') -eq 1) { $_.GetValue('URL') } } catch { }
            } | Where-Object { $_ })
        if ($urls.Count -eq 0) { Write-WOItem (T 'Indexation') (T 'emplacements illisibles (par défaut : menu Démarrer et profil)') INFO; return }
        $hit = @()
        foreach ($l in @($script:WOSys.SteamLibraries)) {
            if (-not $l) { continue }
            foreach ($u in $urls) { if ($u -match [regex]::Escape($l)) { $hit += $l } }
        }
        if ($hit.Count) { Write-WOItem (T 'Indexation') ($hit -join ' · ') WARN (T 'à exclure dans les Options d''indexation') }
        else { Write-WOItem (T 'Indexation') (T 'bibliothèques Steam non indexées') OK }
    }
}

$script:WOCustom['ReportNvidiaLeftovers'] = @{
    Report = {
        param($a)
        if ($script:WOSys.HasNvidia) { return }
        foreach ($e in @(Get-WOUninstallEntry '^NVIDIA')) {
            if ($e.UninstallString) { Write-WOItem (T 'Reste NVIDIA') $e.DisplayName WARN (T 'désinstallable depuis Paramètres > Applications') }
            else { Write-WOItem (T 'Reste NVIDIA') (T '{0} (sans désinstalleur)' $($e.DisplayName)) SKIP (T 'inoffensif ; nettoyage possible avec DDU (winget Wagnardsoft.DisplayDriverUninstaller)') }
        }
    }
}

$script:WOCustom['ReportCs2Advice'] = @{
    Report = {
        param($a)
        if ($script:WOSys.HasAmdGpu) {
            Write-WOItem (T 'Dans CS2') (T 'AMD Anti-Lag 2 activé dans le menu vidéo') INFO
            Write-WOItem (T 'Dans Adrenalin') (T 'profil CS2 : Chill, Boost, RSR et Anti-Lag du pilote désactivés') INFO
        }
        if ($script:WOSys.HasNvidia) { Write-WOItem (T 'Dans CS2') (T 'NVIDIA Reflex activé dans le menu vidéo') INFO }
        Write-WOItem (T 'Options de lancement') (T '+fps_max seulement ; jamais -insecure (désactive VAC)') INFO
    }
}

$script:WOCustom['ReportSecurity'] = @{
    # Constat seulement : rien n'est modifié (Credential Guard, LSA et pare-feu restent gérés par Windows).
    Report = {
        param($a)
        $lsa = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -ErrorAction SilentlyContinue
        if ($lsa.RunAsPPL -in 1, 2) { Write-WOItem (T 'LSA protégée') (T 'active (mots de passe en mémoire protégés)') OK }
        else { Write-WOItem (T 'LSA protégée') (T 'non configurée (Windows 11 l''active souvent sans clé)') INFO }

        $dg = $null
        try { $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop } catch { }
        if ($dg) {
            $run = @($dg.SecurityServicesRunning)
            Write-WOItem (T 'Credential Guard') $(if ($run -contains 1) { (T 'actif') } else { (T 'inactif') }) $(if ($run -contains 1) { 'OK' } else { 'INFO' })
        }
        else { Write-WOItem (T 'Credential Guard') (T 'illisible') SKIP }

        $fw = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)
        if ($fw.Count) {
            $off = @($fw | Where-Object { -not $_.Enabled } | ForEach-Object Name)
            if ($off.Count) { Write-WOItem (T 'Pare-feu') (T 'coupé sur : {0}' $($off -join ', ')) WARN (T 'à réactiver dans Sécurité Windows > Pare-feu') }
            else { Write-WOItem (T 'Pare-feu') (T 'actif sur les 3 profils (domaine, privé, public)') OK }
        }
        else { Write-WOItem (T 'Pare-feu') (T 'illisible') SKIP }

        $uac = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
        if ($uac.EnableLUA -eq 0) { Write-WOItem (T 'Contrôle de compte (UAC)') (T 'désactivé') WARN (T 'à réactiver : sans UAC tout programme a les droits admin') }
        else { Write-WOItem (T 'Contrôle de compte (UAC)') (T 'actif') OK }

        $smb1 = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10' -ErrorAction SilentlyContinue
        if ($smb1 -and $smb1.Start -ne 4) { Write-WOItem 'SMBv1' (T 'présent') WARN (T 'SEC-02 le retire') }
        else { Write-WOItem 'SMBv1' (T 'absent') OK }

        $rdp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -ErrorAction SilentlyContinue).fDenyTSConnections
        Write-WOItem (T 'Bureau à distance') $(if ($rdp -eq 0) { (T 'ouvert aux connexions') } else { (T 'fermé') }) $(if ($rdp -eq 0) { 'WARN' } else { 'OK' }) $(if ($rdp -eq 0) { (T 'SEC-10 le ferme si tu ne t''en sers pas') } else { '' })

        $mp = $null
        try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch { }
        if ($mp) {
            $age = [int]((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalDays
            $ok = $mp.RealTimeProtectionEnabled -and $age -le 3
            Write-WOItem 'Defender' ((T 'protection en temps réel {0} · signatures de {1} jour(s)') -f $(if ($mp.RealTimeProtectionEnabled) { (T 'active') } else { (T 'COUPÉE') }), $age) $(if ($ok) { 'OK' } else { 'WARN' })
        }
        else { Write-WOItem 'Defender' (T 'illisible') SKIP }
        if ($script:WOSys.IsAdmin) {
            $ex = @((Get-MpPreference -ErrorAction SilentlyContinue).ExclusionPath | Where-Object { $_ })
            if ($ex.Count) { Write-WOItem (T 'Exclusions Defender') ($ex -join ' · ') WARN (T 'Sécurité Windows > Protection contre les virus > Gérer les paramètres > Exclusions') }
            else { Write-WOItem (T 'Exclusions Defender') (T 'aucune') OK }
        }
        else { Write-WOItem (T 'Exclusions Defender') (T 'lisibles en admin') SKIP }
    }
}

function Get-WOFastFolderSize {
    # Taille d'un dossier par l'objet COM Scripting.FileSystemObject (bien plus rapide que Get-ChildItem) ;
    # repli sur Get-WOFolderSize si un sous-dossier est refusé.
    param([string]$Path)
    if (-not $script:WOFso) { $script:WOFso = New-Object -ComObject Scripting.FileSystemObject }
    try { return [int64]$script:WOFso.GetFolder($Path).Size } catch { return (Get-WOFolderSize @($Path)) }
}

$script:WOCustom['ReportLargeFolders'] = @{
    Report = {
        param($a)
        $sys = $env:SystemDrive
        $items = @()
        $fixed = [ordered]@{
            'Windows.old'                          = (Join-Path $sys 'Windows.old')
            'Cache Windows Update'                 = (Join-Path $env:SystemRoot 'SoftwareDistribution\Download')
            (T 'Windows\Installer (ne pas toucher)') = (Join-Path $env:SystemRoot 'Installer')
            'Fichiers temporaires'                 = $env:TEMP
            'Téléchargements'                      = (Join-Path $env:USERPROFILE 'Downloads')
            'Caches d''installation (Package Cache)' = (Join-Path $env:ProgramData (T 'Package Cache'))
        }
        foreach ($k in $fixed.Keys) {
            if (Test-Path -LiteralPath $fixed[$k]) { $items += [pscustomobject]@{ Label = $k; Size = (Get-WOFastFolderSize $fixed[$k]); Path = $fixed[$k] } }
        }
        foreach ($d in @(Get-ChildItem -LiteralPath $env:LOCALAPPDATA -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'Temp' })) {
            $items += [pscustomobject]@{ Label = "AppData\Local\$($d.Name)"; Size = (Get-WOFastFolderSize $d.FullName); Path = $d.FullName }
        }
        foreach ($f in 'pagefile.sys', 'hiberfil.sys', 'swapfile.sys') {
            $p = Get-Item -LiteralPath (Join-Path $sys $f) -Force -ErrorAction SilentlyContinue
            if ($p) { $items += [pscustomobject]@{ Label = (T '{0} (géré par Windows)' $f); Size = [int64]$p.Length; Path = $p.FullName } }
        }
        $top = @($items | Where-Object { $_.Size -ge 500MB } | Sort-Object Size -Descending | Select-Object -First 10)
        if (-not $top.Count) { Write-WOItem (T 'Gros dossiers sur {0}' $sys) (T 'aucun au-delà de 500 Mo') OK; return }
        Write-WOItem (T 'Gros dossiers sur {0}' $sys) (T '{0} au-delà de 500 Mo (les plus lourds d''abord)' $($top.Count)) INFO
        foreach ($i in $top) {
            $adv = switch -Wildcard ($i.Label) { 'Windows.old' { (T 'gardé volontairement : permet de revenir à la version précédente de Windows') } 'Cache Windows Update' { (T 'CLEAN-02 le vide') } 'Fichiers temporaires' { (T 'CLEAN-01 les vide') } default { '' } }
            Write-WOItem $i.Label (Format-WOSize $i.Size) INFO $adv -Sub
        }
    }
}

function Get-WOStartupTasks {
    # Tâches planifiées hors Microsoft lancées à l'ouverture de session ou au démarrage (lecture COM, récursive).
    $svc = New-Object -ComObject Schedule.Service
    $svc.Connect()
    $out = @()
    $stack = New-Object System.Collections.Stack
    $stack.Push($svc.GetFolder('\'))
    while ($stack.Count) {
        $f = $stack.Pop()
        if ($f.Path -like '\Microsoft*') { continue }
        try { foreach ($sub in @($f.GetFolders(0))) { $stack.Push($sub) } } catch { }
        try { $tasks = @($f.GetTasks(1)) } catch { $tasks = @() }
        foreach ($t in $tasks) {
            if (-not $t.Enabled) { continue }
            $types = @()
            try { foreach ($tr in @($t.Definition.Triggers)) { $types += [int]$tr.Type } } catch { }
            if ($types -contains 8 -or $types -contains 9) { $out += $t.Path }
        }
    }
    return $out
}

$script:WOCustom['ReportStartup'] = @{
    Report = {
        param($a)
        # Programmes : clés Run et dossiers Démarrage, en tenant compte de ce qui est désactivé dans le Gestionnaire des tâches.
        $approved = @{}
        foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder') {
            $i = Get-Item -LiteralPath $k -ErrorAction SilentlyContinue
            if (-not $i) { continue }
            foreach ($n in $i.GetValueNames()) { $b = $i.GetValue($n); if ($b -is [byte[]] -and $b.Length -and ($b[0] % 2) -eq 1) { $approved[$n] = $false } }
        }
        $progs = @()
        foreach ($e in @(Get-WORunEntries @('.'))) { if ($approved[$e.name] -ne $false) { $progs += $e.name } }
        foreach ($dir in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup'))) {
            foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini')) { if ($approved[$f.Name] -ne $false) { $progs += $f.BaseName } }
        }
        $progs = @($progs | Sort-Object -Unique)
        Write-WOItem (T 'Programmes au démarrage') $(if ($progs.Count) { (T '{0} actif(s)' $progs.Count) } else { (T 'aucun') }) INFO $(if ($progs.Count -gt 8) { (T 'à trier dans le Gestionnaire des tâches > Applications de démarrage') } else { '' })
        foreach ($p in $progs) { Write-WOItem $p (T 'au démarrage') INFO -Sub }

        $tasks = @()
        try { $tasks = @(Get-WOStartupTasks) } catch { }
        Write-WOItem (T 'Tâches planifiées tierces') $(if ($tasks.Count) { (T '{0} à l''ouverture de session ou au démarrage' $($tasks.Count)) } else { (T 'aucune') }) INFO
        foreach ($t in $tasks) { Write-WOItem ($t.TrimStart('\')) (T 'tâche') INFO -Sub }

        $svcs = @(Get-CimInstance Win32_Service -Filter "StartMode='Auto'" -Property Name, DisplayName, PathName -ErrorAction SilentlyContinue |
            Where-Object { $_.PathName -and $_.PathName.Trim('"') -notmatch '^(?i)(%SystemRoot%|%windir%|[A-Z]:\\Windows\\)' -and $_.PathName -notmatch '(?i)\\Windows Defender\\|\\Microsoft\\Windows Defender' } |
            Sort-Object DisplayName)
        Write-WOItem (T 'Services tiers automatiques') $(if ($svcs.Count) { "$($svcs.Count)" } else { (T 'aucun') }) INFO
        foreach ($s in $svcs) { Write-WOItem $s.DisplayName $s.Name INFO -Sub }
    }
}

# ================================================================ Export HTML du rapport

function Export-WOReportHtml {
    # Page autonome (aucune ressource externe), mêmes sections et même bilan que l'écran Rapport.
    param([object[]]$Sections, [object[]]$Alerts, [string]$Path)
    # Échappe seulement & < > " ' (WebUtility.HtmlEncode de .NET Framework code aussi les accents en &#233;).
    $e = { param($s) ([string]$s).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;').Replace("'", '&#39;') }
    $mark = @{ OK = '✓'; INFO = '·'; WARN = '▲'; ERR = '✕'; SKIP = '–' }
    $sb = New-Object System.Text.StringBuilder
    $now = Get-Date
    $title = T 'Shushwin · rapport du {0:dd/MM/yyyy HH:mm}' $now
    $sub = T 'Rapport du {0:dd/MM/yyyy à HH:mm} · {1} · lecture seule' $now (& $e $env:COMPUTERNAME)
    $null = $sb.Append(@"
<!DOCTYPE html>
<html lang="$script:WOLang"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<style>
:root { color-scheme: dark; --bg:#14121b; --panel:#1d1a27; --line:#2c2838; --text:#e9e6f2; --dim:#9a94ad; --ok:#5fd39a; --warn:#f2b85b; --err:#f2677a; --skip:#6f6984; --info:#8fb8ff; }
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--text); font: 15px/1.5 "Segoe UI", system-ui, sans-serif; }
main { max-width: 980px; margin: 0 auto; padding: 32px 20px 60px; }
header h1 { margin: 0; font-size: 30px; letter-spacing: .5px; background: linear-gradient(90deg,#ff6fb5,#a77bff,#4fd6e8); -webkit-background-clip: text; background-clip: text; color: transparent; }
header p { margin: 4px 0 24px; color: var(--dim); }
section { background: var(--panel); border: 1px solid var(--line); border-radius: 14px; padding: 6px 18px 12px; margin-bottom: 16px; }
h2 { font-size: 17px; margin: 12px 0 6px; }
h2 small { color: var(--warn); font-weight: 400; margin-left: 8px; }
table { width: 100%; border-collapse: collapse; }
td { padding: 6px 8px; border-top: 1px solid var(--line); vertical-align: top; }
tr:first-child td { border-top: 0; }
td.m { width: 22px; font-weight: 700; text-align: center; }
td.l { width: 34%; color: var(--text); }
td.v { color: var(--dim); overflow-wrap: anywhere; }
tr.sub td.l { padding-left: 26px; color: var(--dim); }
.OK { color: var(--ok); } .WARN { color: var(--warn); } .ERR { color: var(--err); } .SKIP { color: var(--skip); } .INFO { color: var(--info); }
.adv { display: block; color: var(--warn); font-size: 13px; margin-top: 2px; }
.bilan li { margin: 4px 0; } .bilan .s { color: var(--dim); margin-left: 6px; font-size: 13px; }
footer { color: var(--skip); font-size: 13px; text-align: center; margin-top: 24px; }
</style></head><body><main>
<header><h1>Shushwin</h1><p>$sub</p></header>
"@)
    foreach ($sec in $Sections) {
        $n = @($sec.Rows | Where-Object { $_.Level -in 'WARN', 'ERR' }).Count
        $badge = if ($n) { '<small>' + (T '{0} à surveiller' $n) + '</small>' } else { '' }
        $null = $sb.Append("<section><h2>$(& $e $sec.Title)$badge</h2><table>")
        foreach ($r in $sec.Rows) {
            $adv = if ($r.Advice) { "<span class=""adv"">↳ $(& $e $r.Advice)</span>" } else { '' }
            $cls = if ($r.Sub) { ' class="sub"' } else { '' }
            $null = $sb.Append("<tr$cls><td class=""m $($r.Level)"">$($mark[$r.Level])</td><td class=""l"">$(& $e $r.Label)</td><td class=""v"">$(& $e $r.Value)$adv</td></tr>")
        }
        $null = $sb.Append('</table></section>')
    }
    $null = $sb.Append((T '<section class="bilan"><h2>Bilan</h2>'))
    if (@($Alerts).Count) {
        $null = $sb.Append('<p class="WARN">▲ ' + (T '{0} point(s) à surveiller' @($Alerts).Count) + '</p><ul>')
        foreach ($al in $Alerts) { $null = $sb.Append("<li>$(& $e $al.Row.Label) · $(& $e $al.Row.Value)<span class=""s"">$(& $e $al.Section)</span></li>") }
        $null = $sb.Append('</ul>')
    }
    else { $null = $sb.Append((T '<p class="OK">✓ Rien à signaler : tout est en ordre.</p>')) }
    $null = $sb.Append('</section><footer>' + (T 'Généré par Shushwin {0} · fichier local, rien n''a été envoyé' (& $e $script:WOVersion)) + '</footer></main></body></html>')
    [IO.File]::WriteAllText($Path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
}
