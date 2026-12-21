# Shushwin - détection du matériel, de Windows et des garde-fous FACEIT.

# Identifiants géographiques Windows (GeoID) des pays de l'Espace économique européen.
$script:WOEeaGeoIds = @(
    14, 21, 35, 108, 59, 75, 61, 70, 77, 84, 94, 98, 109, 68, 118, 140, 141, 147, 163, 176,
    191, 193, 200, 143, 212, 217, 221, 110, 145, 177
)

function Get-WOSteamLibraries {
    $libs = @()
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $steam) { return $libs }
    $steam = $steam -replace '/', '\'
    $libs += $steam
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
            $libs += ($m.Groups[1].Value -replace '\\\\', '\')
        }
    }
    return @($libs | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique)
}

function Get-WOGpuFlags {
    # Fabricants des cartes graphiques. L'identifiant PCI (VEN_10DE NVIDIA, VEN_1002 AMD, VEN_8086 Intel) reste
    # lisible sans pilote (carte vue comme « Carte graphique de base Microsoft »), le nom seul ne l'est pas.
    param($Controllers)
    $has = {
        param([string]$Ven, [string]$Pattern)
        return (@($Controllers | Where-Object { "$($_.PNPDeviceID)" -match "VEN_$Ven" -or "$($_.Name)" -match $Pattern -or "$($_.AdapterCompatibility)" -match $Pattern }).Count -gt 0)
    }
    return @{
        Nvidia = (& $has '10DE' 'NVIDIA')
        Amd    = (& $has '1002' 'AMD|Radeon|Advanced Micro Devices')
        Intel  = (& $has '8086' '^Intel')
    }
}

function Get-WOIommuName {
    # Nom de l'IOMMU dans le BIOS : VT-d chez Intel, IOMMU chez AMD.
    param([string]$CpuVendor = $script:WOSys.CpuVendor)
    switch ($CpuVendor) { 'Intel' { return 'VT-d' } 'AMD' { return 'IOMMU' } default { return 'IOMMU / VT-d' } }
}

function Get-WOSystemInfo {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    # Propriétés ciblées : la classe complète prend environ 1 s (calcul de la charge processeur).
    $cpu = Get-CimInstance Win32_Processor -Property Name, Manufacturer, NumberOfCores | Select-Object -First 1
    $gpus = @(Get-CimInstance Win32_VideoController)
    $chassis = @((Get-CimInstance Win32_SystemEnclosure).ChassisTypes)
    $battery = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $bios = Get-CimInstance Win32_BIOS
    $board = Get-CimInstance Win32_BaseBoard
    $laptopTypes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $isLaptop = ($battery.Count -gt 0) -or (@($chassis | Where-Object { $laptopTypes -contains $_ }).Count -gt 0)

    $region = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Control Panel\DeviceRegion' -ErrorAction SilentlyContinue).DeviceRegion
    $selfHost = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsSelfHost\Applicability' -ErrorAction SilentlyContinue
    $isInsider = [bool]($selfHost -and ($selfHost.BranchName -or $selfHost.Ring -or ($selfHost.EnablePreviewBuilds -eq 1)))

    $printers = @(Get-Printer -ErrorAction SilentlyContinue | Where-Object {
            $_.PortName -notmatch '^(nul:|PORTPROMPT:|SHRFAX:|FILE:|XPS|PDF|ONENOTE)' -and
            $_.DriverName -notmatch 'Print To PDF|XPS Document Writer|OneNote|Shared Fax'
        })

    $steamLibs = Get-WOSteamLibraries
    $cs2 = $null
    foreach ($l in $steamLibs) {
        $exe = Join-Path $l 'steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe'
        if (Test-Path -LiteralPath $exe) { $cs2 = $exe; break }
    }

    $biosDate = $null
    if ($bios.ReleaseDate) { $biosDate = [datetime]$bios.ReleaseDate }
    $gpuFlags = Get-WOGpuFlags $gpus

    return [pscustomobject]@{
        Build              = [int]$cv.CurrentBuildNumber
        UBR                = $cv.UBR
        DisplayVersion     = $cv.DisplayVersion
        Edition            = $cv.EditionID
        CpuName            = $cpu.Name.Trim()
        CpuVendor          = $(if ($cpu.Manufacturer -match 'AMD') { 'AMD' } elseif ($cpu.Manufacturer -match 'Intel') { 'Intel' } else { $cpu.Manufacturer })
        IsX3D              = ($cpu.Name -match 'X3D')
        Cores              = $cpu.NumberOfCores
        Gpus               = @($gpus | ForEach-Object { $_.Name })
        GpuCount           = $gpus.Count
        HasNvidia          = $gpuFlags.Nvidia
        HasAmdGpu          = $gpuFlags.Amd
        HasIntelGpu        = $gpuFlags.Intel
        IsLaptop           = $isLaptop
        RegionGeoId        = $region
        IsEEA              = ($script:WOEeaGeoIds -contains [int]$region)
        IsInsider          = $isInsider
        IsAdmin            = (Test-WOAdmin)
        HasPhysicalPrinter = ($printers.Count -gt 0)
        SteamLibraries     = $steamLibs
        Cs2Exe             = $cs2
        BiosVersion        = $bios.SMBIOSBIOSVersion
        BiosDate           = $biosDate
        Board              = ('{0} {1}' -f $board.Manufacturer, $board.Product).Trim()
    }
}

$script:WOInstalledCache = @{}

function Test-WOInstalled {
    # Logiciel présent dans la liste des programmes installés (résultat gardé en cache).
    param([string]$Pattern)
    if (-not $script:WOInstalledCache.ContainsKey($Pattern)) {
        $script:WOInstalledCache[$Pattern] = (@(Get-WOUninstallEntry $Pattern).Count -gt 0)
    }
    return $script:WOInstalledCache[$Pattern]
}

function Test-WOCondition {
    param([string]$Name)
    $s = $script:WOSys
    switch ($Name) {
        'desktop' { return (-not $s.IsLaptop) }
        'laptop' { return $s.IsLaptop }
        'noNvidiaGpu' { return (-not $s.HasNvidia) }
        'eea' { return $s.IsEEA }
        'notInsider' { return (-not $s.IsInsider) }
        'noPhysicalPrinter' { return (-not $s.HasPhysicalPrinter) }
        'multiGpu' { return ($s.GpuCount -gt 1) }
        'cs2Installed' { return [bool]$s.Cs2Exe }
        'firefoxInstalled' { return (Test-WOInstalled '^Mozilla Firefox') }
        'officeInstalled' { return (Test-WOInstalled '^(Microsoft 365|Microsoft Office)') }
        'vscodeInstalled' { return (Test-WOInstalled '^Microsoft Visual Studio Code') }
        default { return $false }
    }
}

$script:WOConditionLabels = @{
    desktop           = (T 'PC fixe uniquement')
    laptop            = (T 'PC portable uniquement')
    noNvidiaGpu       = (T 'sans carte NVIDIA uniquement')
    eea               = (T 'région EEE uniquement')
    notInsider        = (T 'hors programme Insider uniquement')
    noPhysicalPrinter = (T 'sans imprimante uniquement')
    multiGpu          = (T 'plusieurs GPU uniquement')
    cs2Installed      = (T 'CS2 installé uniquement')
    firefoxInstalled  = (T 'Firefox installé uniquement')
    officeInstalled   = (T 'Office installé uniquement')
    vscodeInstalled   = (T 'VS Code installé uniquement')
}

function Get-WOConditionLabel {
    param([string]$Name)
    if ($script:WOConditionLabels.ContainsKey($Name)) { return $script:WOConditionLabels[$Name] }
    return $Name
}

function Get-WOBcdValues {
    # Lit l'entrée de démarrage courante. Nécessite les droits administrateur ; $null sinon.
    $out = & bcdedit.exe /enum '{current}' 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $out) { return $null }
    $values = @{}
    foreach ($line in $out) {
        if ($line -match '^([A-Za-z]+)\s+(.+)$') { $values[$Matches[1].ToLower()] = $Matches[2].Trim() }
    }
    return $values
}

function Get-WOGuardChecks {
    # Garde-fous, pour tous les usages : ils protègent la sécurité de Windows et, en usage Jeu, les exigences
    # des anti-triche (FACEIT, Vanguard). Id : identifiant stable (le libellé, lui, est traduit).
    $checks = New-Object System.Collections.ArrayList
    $game = Test-WOGaming
    function Add-Check($Id, $Name, $Status, $Detail) {
        [void]$checks.Add([pscustomobject]@{ Id = $Id; Name = $Name; Status = $Status; Detail = $Detail })
    }
    function Get-Why([string]$Gaming, [string]$Office) { if ($game) { return $Gaming } return $Office }
    $s = $script:WOSys

    Add-Check 'admin' (T 'Droits administrateur') $(if ($s.IsAdmin) { 'OK' } else { 'WARN' }) $(if ($s.IsAdmin) { (T 'oui') } else { (T 'non : lecture limitée, application impossible') })
    Add-Check 'ps51' (T 'Windows PowerShell 5.1') $(if ($PSVersionTable.PSEdition -eq 'Desktop') { 'OK' } else { 'KO' }) $PSVersionTable.PSVersion.ToString()
    $lm = $ExecutionContext.SessionState.LanguageMode
    Add-Check 'langmode' (T 'Mode de langage complet') $(if ($lm -eq 'FullLanguage') { 'OK' } else { 'KO' }) $lm
    $insider = if (-not $s.IsInsider) { (T ' - canal stable') } elseif ($game) { (T ' - Insider : non supporté par les anti-triche') } else { (T ' - Insider') }
    Add-Check 'winver' (T 'Version de Windows') $(if ($s.IsInsider -and $game) { 'WARN' } else { 'OK' }) ((T '{0} {1} (build {2}.{3}){4}') -f $s.Edition, $s.DisplayVersion, $s.Build, $s.UBR, $insider)

    $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    Add-Check 'reboot' (T 'Pas de redémarrage en attente') $(if ($pending) { 'WARN' } else { 'OK' }) $(if ($pending) { (T 'redémarre avant d''appliquer') } else { (T 'aucun') })

    # Secure Boot
    $sb = $null
    try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {
        $v = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction SilentlyContinue).UEFISecureBootEnabled
        if ($null -ne $v) { $sb = ($v -eq 1) }
    }
    Add-Check 'secureboot' (T 'Secure Boot') $(if ($sb -eq $true) { 'OK' } elseif ($sb -eq $false) { 'KO' } else { '?' }) $(if ($null -eq $sb) { (T 'illisible') } elseif ($sb) { (T 'actif') } else { Get-Why (T 'inactif : FACEIT et Vanguard refuseront de se lancer') (T 'inactif : le démarrage n''est plus protégé') })

    # TPM
    $tpm = $null
    try { $tpm = Get-Tpm -ErrorAction Stop } catch { }
    if ($tpm -and $null -ne $tpm.TpmPresent) {
        Add-Check 'tpm' (T 'TPM 2.0') $(if ($tpm.TpmPresent -and $tpm.TpmReady) { 'OK' } else { 'KO' }) ((T 'présent={0}, prêt={1}') -f $tpm.TpmPresent, $tpm.TpmReady)
    }
    else { Add-Check 'tpm' (T 'TPM 2.0') '?' (T 'illisible sans droits administrateur') }

    # VBS / HVCI / DMA
    $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
    if ($dg) {
        $vbs = ($dg.VirtualizationBasedSecurityStatus -eq 2)
        $hvci = (@($dg.SecurityServicesRunning) -contains 2)
        $dma = (@($dg.AvailableSecurityProperties) -contains 3)
        Add-Check 'vbs' (T 'VBS actif') $(if ($vbs) { 'OK' } else { 'WARN' }) $(if ($vbs) { (T 'en cours d''exécution') } else { Get-Why (T 'inactif : FACEIT peut l''exiger') (T 'inactif : protection du noyau réduite') })
        Add-Check 'hvci' (T 'Intégrité de la mémoire (HVCI)') $(if ($hvci) { 'OK' } else { 'WARN' }) $(if ($hvci) { (T 'active') } else { Get-Why (T 'inactive : FACEIT peut l''exiger') (T 'inactive : protection du noyau réduite') })
        Add-Check 'dma' (T 'Protection DMA / IOMMU') $(if ($dma) { 'OK' } else { 'WARN' }) $(if ($dma) { (T 'disponible') } else { (T 'indisponible : activer {0} dans le BIOS' (Get-WOIommuName)) })
    }
    else { Add-Check 'vbs' (T 'VBS / HVCI') '?' (T 'Win32_DeviceGuard illisible') }

    # Démarrage (bcdedit)
    $bcd = Get-WOBcdValues
    if ($bcd) {
        $nx = $bcd['nx']
        Add-Check 'nx' (T 'DEP (nx)') $(if ($nx -match 'AlwaysOff') { 'KO' } else { 'OK' }) $(if ($nx) { $nx } else { (T 'par défaut') })
        Add-Check 'testsigning' (T 'Pas de mode test des pilotes') $(if ($bcd['testsigning'] -match 'Yes|Oui') { 'KO' } else { 'OK' }) $(if ($bcd['testsigning']) { $bcd['testsigning'] } else { (T 'non défini') })
        Add-Check 'debug' (T 'Pas de débogage noyau') $(if ($bcd['debug'] -match 'Yes|Oui') { 'KO' } else { 'OK' }) $(if ($bcd['debug']) { $bcd['debug'] } else { (T 'non défini') })
        Add-Check 'hypervisor' (T 'Hyperviseur au démarrage') $(if ($bcd['hypervisorlaunchtype'] -match 'Off') { 'KO' } else { 'OK' }) $(if ($bcd['hypervisorlaunchtype']) { $bcd['hypervisorlaunchtype'] } else { (T 'par défaut') })
        Add-Check 'hpet' (T 'Horloge HPET non forcée') $(if ($bcd.ContainsKey('useplatformclock')) { 'WARN' } else { 'OK' }) $(if ($bcd.ContainsKey('useplatformclock')) { (T 'useplatformclock présent : corrigé par PERF-08') } else { (T 'non défini') })
    }
    else { Add-Check 'bcd' (T 'Options de démarrage (bcdedit)') '?' (T 'illisibles sans droits administrateur') }

    # Service FACEIT (usage Jeu seulement)
    if ($game) {
        $fs = @(Get-Service -Name 'FACEIT*' -ErrorAction SilentlyContinue)
        if ($fs.Count -gt 0) {
            $bad = @($fs | Where-Object { $_.StartType -eq 'Disabled' })
            Add-Check 'faceit' (T 'Service FACEIT') $(if ($bad.Count) { 'KO' } else { 'OK' }) (($fs | ForEach-Object { "$($_.Name)=$($_.StartType)" }) -join ', ')
        }
        else { Add-Check 'faceit' (T 'Service FACEIT') 'INFO' (T 'non installé') }
    }

    return $checks
}

function Show-WOGuardChecks {
    # -Compact : à l'écran, une seule ligne si tout va bien, sinon les seuls points en alerte.
    # Le journal reçoit toujours la liste complète.
    param($Checks, [switch]$Compact)
    $colors = @{ OK = 'Green'; WARN = 'Yellow'; KO = 'Red'; '?' = 'DarkGray'; INFO = 'Gray' }
    foreach ($c in $Checks) {
        $line = '  [{0,-4}] {1,-34} {2}' -f $c.Status, $c.Name, $c.Detail
        if (-not $Compact -or $c.Status -in 'KO', 'WARN') {
            if ($script:WOVT) {
                $dot = @{ OK = 'ok'; WARN = 'warn'; KO = 'err'; '?' = 'faint'; INFO = 'dim' }[$c.Status]
                Write-Host ('  ' + (Ink '● ' $dot) + (Ink $c.Name.PadRight(34) 'text') + (Ink $c.Detail 'dim'))
            }
            else { Write-Host $line -ForegroundColor $colors[$c.Status] }
        }
        if ($script:WO.LogFile) { Add-Content -LiteralPath $script:WO.LogFile -Value $line -Encoding UTF8 }
    }
    if ($Compact -and -not @($Checks | Where-Object { $_.Status -in 'KO', 'WARN' }).Count) {
        if ($script:WOVT) { Write-Host ('  ' + (Ink '● ' 'ok') + (Ink (T 'Garde-fous conformes') 'text') + (Ink $(if (Test-WOGaming) { (T ' · {0} vérifications, anti-triche compris') -f @($Checks).Count } else { (T ' · {0} vérifications') -f @($Checks).Count }) 'dim')) }
        else { Write-Host ((T '  Garde-fous : tout est conforme ({0} vérifications)') -f @($Checks).Count) -ForegroundColor Green }
    }
}

function Show-WOSystemSummary {
    param([switch]$FileOnly)
    $s = $script:WOSys
    Write-WOLog ((T 'Machine : {0} | {1} | {2}') -f $s.Board, $s.CpuName, ($s.Gpus -join ' + ')) INFO -FileOnly:$FileOnly
    Write-WOLog ((T 'Type : {0} | Région EEE : {1} | Imprimante physique : {2}') -f $(if ($s.IsLaptop) { (T 'portable') } else { (T 'fixe') }), $(if ($s.IsEEA) { (T 'oui') } else { (T 'non') }), $(if ($s.HasPhysicalPrinter) { (T 'oui') } else { (T 'non') })) INFO -FileOnly:$FileOnly
    if ($s.SteamLibraries.Count) { Write-WOLog ((T 'Bibliothèques Steam : {0}') -f ($s.SteamLibraries -join ' ; ')) INFO -FileOnly:$FileOnly }
}
