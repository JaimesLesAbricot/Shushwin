# Shushwin - rapports en lecture seule (type "report" du catalogue, écran Rapport du menu).
# Chaque rapport s'enregistre dans $script:WOCustom (défini dans Custom.ps1) avec Describe et Run.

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
