<#
.SYNOPSIS
    Shushwin : tests automatiques, sans dépendance (pas de Pester).

.DESCRIPTION
    Vérifie les fichiers (BOM, syntaxe, fins de ligne), le catalogue, les profils, les garde-fous,
    la purge des sauvegardes, l'application puis l'annulation (sur une clé jetable de HKCU, supprimée ensuite)
    et l'absence de données personnelles dans le dépôt. Rien d'autre dans Windows n'est modifié.
    À lancer avant chaque commit :  powershell -ExecutionPolicy Bypass -File .\Test.ps1
    -Full ajoute une simulation complète du profil Complet (plus lent, lit l'état réel du PC).
    Code de sortie : nombre de tests en échec (0 = tout est bon).
#>
[CmdletBinding()]
param([switch]$Full)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

# ---------------------------------------------------------------- Mini-cadre de test

$script:Results = New-Object System.Collections.ArrayList
$script:Group = ''

function Group-Tests([string]$Name) { $script:Group = $Name; Write-Host ''; Write-Host "  $Name" -ForegroundColor Magenta }

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $null = & $Body
        $ok = $true; $msg = ''
    }
    catch { $ok = $false; $msg = $_.Exception.Message }
    $sw.Stop()
    $null = $script:Results.Add([pscustomobject]@{ Group = $script:Group; Name = $Name; Ok = $ok; Skipped = $false; Message = $msg })
    if ($ok) { Write-Host ('    [OK]   {0}' -f $Name) -ForegroundColor Green }
    else {
        Write-Host ('    [ÉCHEC] {0}' -f $Name) -ForegroundColor Red
        foreach ($l in ($msg -split "`n")) { Write-Host "           $l" -ForegroundColor DarkYellow }
    }
}

function Skip-Case([string]$Name, [string]$Reason) {
    # Test impossible dans ce contexte (droits, dépôt absent) : ni réussi ni en échec.
    $null = $script:Results.Add([pscustomobject]@{ Group = $script:Group; Name = $Name; Ok = $true; Skipped = $true; Message = $Reason })
    Write-Host ('    [SAUTÉ] {0} ({1})' -f $Name, $Reason) -ForegroundColor DarkGray
}

function Assert-True([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Assert-Empty($List, [string]$Message) {
    $l = @($List | Where-Object { $null -ne $_ -and "$_" -ne '' })
    if ($l.Count) { throw ($Message + "`n" + (($l | Select-Object -First 15) -join "`n")) }
}

# ---------------------------------------------------------------- Chargement

$script:CoreFiles = 'Common', 'Style', 'Detect', 'Engine', 'Custom', 'Reports', 'Maintenance', 'Layout', 'Menu', 'Screens'
foreach ($c in $script:CoreFiles) { . (Join-Path $root "core\$c.ps1") }
$script:WO.Root = $root

function Read-TestJson([string]$Path) { return ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8) | ConvertFrom-Json) }

$git = Get-Command git.exe -ErrorAction SilentlyContinue
$tracked = if ($git -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
    @(& git.exe -C $root ls-files | ForEach-Object { Join-Path $root ($_ -replace '/', '\') })
}
else {
    @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.FullName -notmatch '\\(backups|\.git)\\' -and $_.Name -ne 'context.md' } | ForEach-Object { $_.FullName })
}
$ps1 = @($tracked | Where-Object { $_ -like '*.ps1' })
$rel = { param($p) $p.Substring($root.Length + 1) }

$catalog = @()
foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $root 'catalog') -Filter '*.json' | Sort-Object Name)) {
    $m = Read-TestJson $f.FullName
    foreach ($t in $m.tweaks) {
        $catalog += [pscustomobject]@{ File = $f.Name; Module = $m.module; Tweak = $t }
    }
}
$ids = @($catalog | ForEach-Object { $_.Tweak.id })
$profileFiles = [ordered]@{}
foreach ($n in 'gaming-safe', 'gaming-full', 'office-safe', 'office-full') { $profileFiles[$n] = @((Read-TestJson (Join-Path $root "profiles\$n.json")).tweaks) }
$prudent = $profileFiles['gaming-safe']
$complet = $profileFiles['gaming-full']
$gamingOnly = @($catalog | Where-Object { $_.Tweak.usage -eq 'gaming' } | ForEach-Object { $_.Tweak.id })

Write-Host ''
Write-Host '  Shushwin - tests' -ForegroundColor Cyan
Write-Host ("  {0} fichiers suivis, {1} scripts, {2} réglages" -f $tracked.Count, $ps1.Count, $ids.Count) -ForegroundColor DarkGray

# ---------------------------------------------------------------- Fichiers

Group-Tests 'Fichiers'

Test-Case 'Les .ps1 sont en UTF-8 avec BOM (sauf get.ps1)' {
    Assert-Empty ($ps1 | Where-Object { (Split-Path $_ -Leaf) -ne 'get.ps1' } | Where-Object { $b = [IO.File]::ReadAllBytes($_); -not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) } | ForEach-Object { & $rel $_ }) 'sans BOM :'
}

Test-Case 'Les .ps1 n''ont aucune erreur de syntaxe' {
    $bad = foreach ($f in $ps1) {
        $e = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e)
        foreach ($x in @($e)) { '{0}:{1} {2}' -f (& $rel $f), $x.Extent.StartLineNumber, $x.Message }
    }
    Assert-Empty $bad 'erreurs :'
}

Test-Case 'get.ps1 est en ASCII pur, sans BOM ni exit (exécuté par irm | iex)' {
    $f = Join-Path $root 'get.ps1'
    Assert-True (Test-Path -LiteralPath $f) 'get.ps1 absent'
    $b = [IO.File]::ReadAllBytes($f)
    Assert-True (-not ($b | Where-Object { $_ -gt 127 })) 'caractère non ASCII dans get.ps1'
    Assert-True ([IO.File]::ReadAllText($f) -notmatch '(?m)^\s*exit\b') 'exit fermerait la console de l''utilisateur'
}

Test-Case 'VERSION au format X.Y.Z, icône valide' {
    $v = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()
    Assert-True ($v -match '^\d+\.\d+\.\d+$') "VERSION « $v »"
    $ico = [IO.File]::ReadAllBytes((Join-Path $root 'assets\shushwin.ico'))
    Assert-True ($ico.Length -gt 1000 -and $ico[0] -eq 0 -and $ico[1] -eq 0 -and $ico[2] -eq 1 -and $ico[3] -eq 0) 'assets\shushwin.ico invalide'
}

Test-Case 'Les .cmd sont en CRLF' {
    Assert-Empty ($tracked | Where-Object { $_ -like '*.cmd' } | Where-Object { [IO.File]::ReadAllText($_) -match '(?<!\r)\n' } | ForEach-Object { & $rel $_ }) 'fins de ligne LF :'
}

Test-Case 'Chaque fichier de core\ est chargé par Start.ps1' {
    $start = [IO.File]::ReadAllText((Join-Path $root 'Start.ps1'))
    $m = [regex]::Match($start, "foreach \(\`$c in ([^)]+)\)")
    Assert-True $m.Success 'liste de chargement introuvable dans Start.ps1'
    # Common.ps1 est chargé à part, avant la langue ; les autres suivent dans la boucle.
    Assert-True ($start -match "\. \(Join-Path \`$root 'core\\Common\.ps1'\)") 'Common.ps1 n''est pas chargé en premier'
    $list = @('Common') + @([regex]::Matches($m.Groups[1].Value, "'(\w+)'") | ForEach-Object { $_.Groups[1].Value })
    Assert-True (($list -join ',') -eq ($script:CoreFiles -join ',')) "Start.ps1 et Test.ps1 ne chargent pas la même liste : $($list -join ', ')"
    $files = @(Get-ChildItem -LiteralPath (Join-Path $root 'core') -Filter *.ps1 | ForEach-Object BaseName)
    Assert-Empty ($files | Where-Object { $list -notcontains $_ }) 'jamais chargés :'
}

Test-Case 'Les .json se lisent' {
    # lang\*.json : lu comme Import-WOLanguage (sensible à la casse : « Retour » et « retour » y sont deux clés).
    Add-Type -AssemblyName System.Web.Extensions
    $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = 16MB
    $bad = foreach ($f in ($tracked | Where-Object { $_ -like '*.json' })) {
        try { if ($f -like '*\lang\*') { $null = $js.DeserializeObject([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8)) } else { $null = Read-TestJson $f } }
        catch { "$(& $rel $f) : $($_.Exception.Message)" }
    }
    Assert-Empty $bad 'JSON invalide :'
}

# ---------------------------------------------------------------- Catalogue

Group-Tests 'Catalogue'

Test-Case 'Identifiants uniques' {
    Assert-Empty ($ids | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name) 'en double :'
}

Test-Case 'Identifiant préfixé par son module (PERF-xx dans PERF)' {
    Assert-Empty ($catalog | Where-Object { $_.Tweak.id -notmatch ('^' + [regex]::Escape($_.Module) + '-\d{2}$') } | ForEach-Object { "$($_.File) : $($_.Tweak.id)" }) 'mal nommés :'
}

Test-Case 'Titre, risque et réversibilité valides' {
    Assert-Empty ($catalog | ForEach-Object {
            $t = $_.Tweak
            if (-not $t.title) { "$($t.id) : titre vide" }
            if ($t.risk -notin 'vert', 'orange') { "$($t.id) : risque « $($t.risk) »" }
            if ($t.reversible -notin 'oui', 'partiel', 'non') { "$($t.id) : réversible « $($t.reversible) »" }
            if (-not @($t.actions).Count) { "$($t.id) : aucune action" }
        }) 'invalides :'
}

Test-Case 'Types d''action connus, scripts et rapports existants' {
    $known = @($script:WOHandlers.Keys) + 'report'
    Assert-Empty ($catalog | ForEach-Object {
            $t = $_.Tweak
            foreach ($a in @($t.actions)) {
                if ($known -notcontains $a.type) { "$($t.id) : type « $($a.type) »" }
                elseif ($a.type -in 'script', 'report' -and -not $script:WOCustom.ContainsKey($a.name)) { "$($t.id) : script « $($a.name) » introuvable dans Custom.ps1 ni Reports.ps1" }
            }
        }) 'actions invalides :'
}

Test-Case 'Les scripts et rapports fournissent les blocs attendus' {
    $used = @($catalog | ForEach-Object { @($_.Tweak.actions) } | Where-Object { $_.type -in 'script', 'report' } | ForEach-Object { "$($_.type)|$($_.name)" } | Sort-Object -Unique)
    Assert-Empty ($used | ForEach-Object {
            $type, $name = $_ -split '\|'
            $need = if ($type -eq 'script') { 'Describe', 'Get', 'IsDesired', 'Apply' } else { @() }
            foreach ($k in $need) { if (-not $script:WOCustom[$name].ContainsKey($k)) { "$name : bloc $k manquant" } }
        }) 'incomplets :'
}

Test-Case 'Actions registre bien formées' {
    $kinds = 'String', 'ExpandString', 'DWord', 'QWord', 'MultiString', 'Binary'
    Assert-Empty ($catalog | ForEach-Object {
            $t = $_.Tweak
            foreach ($a in @($t.actions | Where-Object type -eq 'registry')) {
                if ($a.path -notmatch '^(HKLM:|HKCU:|Registry::)') { "$($t.id) : chemin « $($a.path) »" }
                if ($a.PSObject.Properties['values']) {
                    foreach ($v in @($a.values)) { $k = if ($v.kind) { $v.kind } else { $a.kind }; if (-not $v.name -or $kinds -notcontains $k) { "$($t.id) : valeur mal formée ($($v.name))" } }
                }
                elseif ($a.PSObject.Properties['delete']) { }
                elseif (-not $a.name -or $kinds -notcontains $a.kind) { "$($t.id) : nom ou type manquant ($($a.name) / $($a.kind))" }
            }
        }) 'mal formées :'
}

Test-Case 'Conditions « when » connues' {
    Assert-Empty ($catalog | ForEach-Object { $t = $_.Tweak; foreach ($w in @($t.when)) { if ($w -and -not $script:WOConditionLabels.ContainsKey($w)) { "$($t.id) : « $w »" } } }) 'conditions inconnues :'
}

# ---------------------------------------------------------------- Profils

Group-Tests 'Profils'

Test-Case 'Les 4 profils existent, avec des réglages connus et sans doublon' {
    foreach ($n in $profileFiles.Keys) {
        Assert-Empty ($profileFiles[$n] | Where-Object { $ids -notcontains $_ } | Sort-Object -Unique) "$n, inconnus :"
        Assert-Empty ($profileFiles[$n] | Group-Object | Where-Object Count -gt 1 | ForEach-Object { $_.Name }) "$n, en double :"
        $p = Read-TestJson (Join-Path $root "profiles\$n.json")
        Assert-True ("$($p.usage)-$($p.level)" -eq $n) "$n : usage et niveau ne correspondent pas au nom du fichier"
    }
}

Test-Case 'Prudent est inclus dans Complet, pour chaque usage' {
    foreach ($u in 'gaming', 'office') {
        Assert-Empty ($profileFiles["$u-safe"] | Where-Object { $profileFiles["$u-full"] -notcontains $_ }) "$u : dans Prudent mais pas dans Complet :"
    }
}

Test-Case 'Prudent ne contient que des réglages verts' {
    $safe = @($profileFiles['gaming-safe'] + $profileFiles['office-safe'])
    Assert-Empty ($catalog | Where-Object { $safe -contains $_.Tweak.id -and $_.Tweak.risk -ne 'vert' } | ForEach-Object { "$($_.Tweak.id) ($($_.Tweak.risk)) : $($_.Tweak.title)" }) 'réglages non verts dans un profil Prudent :'
}

Test-Case 'Bureautique = Jeu sans les réglages de jeu' {
    Assert-True ($gamingOnly.Count -gt 0) 'aucun réglage marqué « usage : gaming »'
    Assert-Empty ($catalog | Where-Object { $_.Tweak.usage -and $_.Tweak.usage -ne 'gaming' } | ForEach-Object { "$($_.Tweak.id) : $($_.Tweak.usage)" }) 'usage inconnu :'
    foreach ($l in 'safe', 'full') {
        $expected = @($profileFiles["gaming-$l"] | Where-Object { $gamingOnly -notcontains $_ })
        $office = $profileFiles["office-$l"]
        Assert-Empty (@($expected | Where-Object { $office -notcontains $_ }) + @($office | Where-Object { $expected -notcontains $_ })) "office-$l diffère de gaming-$l sans les réglages de jeu :"
    }
}

Test-Case 'Noms de profils et d''usages acceptés (français, anglais, anciens)' {
    Assert-True ((ConvertTo-WOLevel 'Prudent') -eq 'safe' -and (ConvertTo-WOLevel 'Full') -eq 'full') 'niveaux mal convertis'
    Assert-True ((ConvertTo-WOUsage 'Jeu') -eq 'gaming' -and (ConvertTo-WOUsage 'Office') -eq 'office' -and (ConvertTo-WOUsage 'Bureau') -eq 'office') 'usages mal convertis'
    Assert-True (@(Get-WOProfileIds 'Complet' 'Bureau').Count -eq $profileFiles['office-full'].Count) 'Get-WOProfileIds ne lit pas le bon fichier'
}

# ---------------------------------------------------------------- Garde-fous

Group-Tests 'Garde-fous FACEIT'

Test-Case 'Aucune action du catalogue ne vise un élément protégé' {
    Assert-Empty ($catalog | ForEach-Object {
            $t = $_.Tweak
            foreach ($a in @($t.actions)) {
                $parts = if ($a.type -eq 'appx' -and $a.names) { @($a.names | ForEach-Object { [pscustomobject]@{ type = 'appx'; name = $_ } }) } else { @($a) }
                foreach ($p in $parts) { $why = Test-WOForbidden $p; if ($why) { "$($t.id) : $why" } }
            }
        }) 'actions refusées :'
}

Test-Case 'Les garde-fous refusent VBS, Secure Boot, FACEIT et Defender' {
    $probes = @(
        [pscustomobject]@{ type = 'registry'; path = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard'; name = 'EnableVirtualizationBasedSecurity' },
        [pscustomobject]@{ type = 'registry'; path = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'; name = 'Enabled' },
        [pscustomobject]@{ type = 'registry'; path = 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'; name = 'UEFISecureBootEnabled' },
        [pscustomobject]@{ type = 'registry'; path = 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features'; name = 'TamperProtection' },
        [pscustomobject]@{ type = 'service'; name = 'FACEITService' },
        [pscustomobject]@{ type = 'service'; name = 'wuauserv' },
        [pscustomobject]@{ type = 'appx'; name = 'Microsoft.WindowsStore' }
    )
    Assert-Empty ($probes | Where-Object { -not (Test-WOForbidden $_) } | ForEach-Object { "$($_.type) $($_.path)$($_.name) accepté" }) 'garde-fous inopérants :'
}

# ---------------------------------------------------------------- Autres matériels (simulés)

Group-Tests 'Autres matériels (Intel, NVIDIA, DDR4, simulés)'

# Machine fictive Intel + NVIDIA : processeur Intel avec iGPU, carte NVIDIA, PC fixe, CS2 installé.
function New-TestSys([hashtable]$Over) {
    $s = [ordered]@{ CpuVendor = 'Intel'; IsX3D = $false; Cores = 8; IsLaptop = $false; HasNvidia = $true; HasAmdGpu = $false; HasIntelGpu = $true
        GpuCount = 2; Cs2Exe = 'E:\cs2.exe'; BiosVersion = '1.0'; BiosDate = (Get-Date); IsInsider = $false; IsEEA = $true; HasPhysicalPrinter = $false }
    foreach ($k in $Over.Keys) { $s[$k] = $Over[$k] }
    return [pscustomobject]$s
}
function Invoke-TestReport([string]$Name, $Sys) {
    $saved = $script:WOSys
    $script:WOSys = $Sys
    $script:WOReportRows = New-Object System.Collections.ArrayList
    try { & $script:WOCustom[$Name].Report ([pscustomobject]@{ name = $Name }); return @($script:WOReportRows | ForEach-Object { "$($_.Label) $($_.Value) $($_.Advice)" }) }
    finally { $script:WOReportRows = $null; $script:WOSys = $saved }
}

Test-Case 'Cartes graphiques reconnues par l''identifiant PCI, même sans pilote' {
    $nvNoDriver = [pscustomobject]@{ Name = 'Carte graphique de base Microsoft'; AdapterCompatibility = '(Cartes vidéo standard)'; PNPDeviceID = 'PCI\VEN_10DE&DEV_2786&SUBSYS_00000000&REV_A1\4&1' }
    $intel = [pscustomobject]@{ Name = 'Intel(R) UHD Graphics 770'; AdapterCompatibility = 'Intel Corporation'; PNPDeviceID = 'PCI\VEN_8086&DEV_4680&SUBSYS_00000000&REV_0C\3&1' }
    $f = Get-WOGpuFlags @($nvNoDriver, $intel)
    Assert-True ($f.Nvidia -and $f.Intel -and -not $f.Amd) "NVIDIA sans pilote + Intel : $($f | ConvertTo-Json -Compress)"
    $amd = Get-WOGpuFlags @([pscustomobject]@{ Name = 'AMD Radeon RX 7800 XT'; AdapterCompatibility = 'Advanced Micro Devices, Inc.'; PNPDeviceID = 'PCI\VEN_1002&DEV_747E' })
    Assert-True ($amd.Amd -and -not $amd.Nvidia -and -not $amd.Intel) 'carte AMD seule mal reconnue'
}

Test-Case 'Mémoire : EXPO pour AMD DDR5, XMP pour Intel, DDR4 à 3200 sans alerte' {
    $cases = @(
        @(34, 4800, 'Intel', $false, 'XMP'), @(34, 6000, 'Intel', $false, $null), @(26, 2133, 'Intel', $false, 'XMP'), @(26, 3200, 'Intel', $false, $null),
        @(34, 4800, 'AMD', $false, 'EXPO'), @(34, 5600, 'AMD', $false, $null), @(26, 3200, 'AMD', $false, $null), @(26, 2400, 'AMD', $false, 'XMP (DOCP)'),
        @(34, 4800, 'Intel', $true, $null), @(0, 4800, 'Intel', $false, 'XMP'), @(0, 3200, 'AMD', $false, $null)
    )
    Assert-Empty ($cases | ForEach-Object {
            $r = Get-WOMemoryAdvice $_[0] $_[1] $_[2] $_[3]
            $got = if ($r) { $r.Profile } else { $null }
            if ($got -ne $_[4]) { "type $($_[0]) à $($_[1]) MT/s, $($_[2]), portable=$($_[3]) : attendu « $($_[4]) », obtenu « $got »" }
        }) 'conseils mémoire faux :'
}

Test-Case 'Intel + NVIDIA : BIOS, IOMMU et conseils sans rien de propre à AMD' {
    Assert-True ((Get-WOIommuName 'Intel') -eq 'VT-d') 'Intel : VT-d attendu'
    Assert-True ((Get-WOIommuName 'AMD') -eq 'IOMMU') 'AMD : IOMMU attendu'
    $sys = New-TestSys @{}
    $rows = @(Invoke-TestReport 'ReportBios' $sys) + @(Invoke-TestReport 'ReportCs2Advice' $sys)
    Assert-True (@($rows | Where-Object { $_ -match 'VT-d' }).Count -gt 0) 'conseil BIOS Intel absent'
    Assert-True (@($rows | Where-Object { $_ -match 'Reflex' }).Count -gt 0) 'conseil NVIDIA Reflex absent'
    Assert-Empty ($rows | Where-Object { $_ -match 'AMD|Adrenalin|EXPO|SVM|Anti-Lag' }) 'conseils AMD sur un PC Intel + NVIDIA :'
    $tools = Get-WOGpuTools $sys
    Assert-True ($tools -match 'NVIDIA' -and $tools -notmatch 'Adrenalin') "outils GPU : $tools"
    Assert-True ((Invoke-TestReport 'ReportBios' (New-TestSys @{ IsLaptop = $true })) -notmatch 'VT-d') 'conseil BIOS sur un portable'
}

Test-Case 'Intel + NVIDIA : iGPU Intel sans alerte de pilote, réglages NVIDIA et multi-GPU bien ciblés' {
    Assert-Empty (@('Intel(R) UHD Graphics 770', 'Intel(R) Iris(R) Xe Graphics', 'Intel(R) Graphics', 'Intel(R) Arc(TM) Graphics', 'AMD Radeon(TM) Graphics') | Where-Object { -not (Test-WOIntegratedGpu $_) }) 'iGPU non reconnus :'
    Assert-Empty (@('NVIDIA GeForce RTX 4070', 'Intel(R) Arc(TM) A770 Graphics', 'AMD Radeon RX 7800 XT') | Where-Object { Test-WOIntegratedGpu $_ }) 'cartes dédiées prises pour des iGPU :'
    $saved = $script:WOSys
    try {
        $script:WOSys = New-TestSys @{}
        $byId = @{}; foreach ($c in $catalog) { $byId[$c.Tweak.id] = $c.Tweak }
        $ok = { param($id) @(@($byId[$id].when) | Where-Object { $_ -and -not (Test-WOCondition $_) }).Count -eq 0 }
        Assert-True (-not (& $ok 'TIER-01')) 'TIER-01 retirerait le panneau NVIDIA alors qu''une carte NVIDIA est là'
        Assert-True (& $ok 'PERF-04') 'PERF-04 (préférence GPU de CS2) devrait viser iGPU Intel + NVIDIA'
        Assert-True (& $ok 'PERF-13') 'PERF-13 devrait s''appliquer à un PC fixe'
        Assert-True (& $ok 'PERF-01') 'PERF-01 devrait s''appliquer à un PC fixe'
        $script:WOSys = New-TestSys @{ IsLaptop = $true }
        Assert-True (-not (& $ok 'PERF-01')) 'PERF-01 (Haute performance) ne doit pas viser un portable'
    }
    finally { $script:WOSys = $saved }
}

# ---------------------------------------------------------------- Lecture rapide de l'état

Group-Tests 'Lecture de l''état'

Test-Case 'Tâches planifiées par COM : même résultat que Get-ScheduledTask' {
    $absent = Get-WOTaskState '\Shushwin\Nexistepas\' 'Aucune'
    Assert-True (-not $absent.exists -and -not $absent.enabled) 'une tâche absente est vue comme présente'
    $ref = Get-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction SilentlyContinue
    if ($ref) {
        $s = Get-WOTaskState '\Microsoft\Windows\Defrag\' 'ScheduledDefrag'
        Assert-True ($s.exists -and $s.enabled -eq ($ref.State -ne 'Disabled')) "ScheduledDefrag : COM enabled=$($s.enabled), cmdlet State=$($ref.State)"
    }
}

Test-Case 'Le cache des applis est vidé après usage' {
    $script:WOSys = [pscustomobject]@{ IsAdmin = $false }
    $c = Get-WOAppxCache
    Assert-True ($c.Appx.Count -gt 0) 'aucune appli lue'
    Assert-True ([object]::ReferenceEquals($c, (Get-WOAppxCache))) 'la liste est relue à chaque appel'
    $script:WOAppxCache = $null
}

Test-Case 'PERF-01 : délais d''écran et de veille lus puis écrits sur un plan jetable' {
    # Copie du plan Utilisation normale, jamais activée, supprimée ensuite : le plan actif n'est pas touché.
    $o = (& powercfg.exe /duplicatescheme $script:WOBalancedGuid) -join ' '
    $guid = [regex]::Match($o, '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').Value
    Assert-True ([bool]$guid) 'copie du plan impossible'
    try {
        $want = @{ VIDEOIDLE = @{ ac = 0; dc = 420 }; STANDBYIDLE = @{ ac = 0; dc = 1260 } }
        Set-WOPowerTimeouts $guid $want
        $got = Get-WOPowerTimeouts $guid
        foreach ($k in $want.Keys) {
            Assert-True ($got[$k].ac -eq $want[$k].ac -and $got[$k].dc -eq $want[$k].dc) "$k : lu $($got[$k].ac)/$($got[$k].dc)"
        }
        # Après passage par state.json, l'état est un objet et non plus une table : l'écriture doit suivre.
        $json = ($want | ConvertTo-Json -Depth 4 | ConvertFrom-Json)
        $json.VIDEOIDLE.ac = 900
        Set-WOPowerTimeouts $guid $json
        Assert-True ((Get-WOPowerTimeouts $guid).VIDEOIDLE.ac -eq 900) 'écriture depuis un état relu en JSON'
    }
    finally { $null = & powercfg.exe /delete $guid }
}

# ---------------------------------------------------------------- Langues

Group-Tests 'Langues (lang\en.json)'

# Textes à traduire : arguments littéraux de T dans le code, plus les textes du catalogue et de apps\winget.json
# (traduits au chargement par T). Le français sert de clé ; en.json doit les avoir tous, même identiques (« Secure Boot »).
function Get-TestI18nKeys {
    $keys = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($f in @(Get-ChildItem (Join-Path $root 'core\*.ps1')) + @(Get-Item (Join-Path $root 'Start.ps1'))) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
        foreach ($c in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'T' }, $true)) {
            $a = $c.CommandElements[1]
            if ($a -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $null = $keys.Add($a.Value) }
        }
    }
    foreach ($f in Get-ChildItem (Join-Path $root 'catalog\*.json')) {
        $m = Read-WOJson $f.FullName
        $null = $keys.Add($m.title)
        foreach ($tw in $m.tweaks) {
            $null = $keys.Add($tw.title); $null = $keys.Add($tw.risk)
            if ($tw.note) { $null = $keys.Add($tw.note) }
            foreach ($a in @($tw.actions)) { if ($a.label) { $null = $keys.Add($a.label) } }
        }
    }
    $apps = Read-WOJson (Join-Path $root 'apps\winget.json')
    foreach ($c in $apps.categories) { $null = $keys.Add($c.name); foreach ($a in $c.apps) { if ($a.note) { $null = $keys.Add($a.note) } } }
    foreach ($x in $apps.excluded) { $null = $keys.Add($x.name); $null = $keys.Add($x.reason) }
    return , $keys
}

Test-Case 'en.json : chaque texte est traduit, avec les mêmes {0}' {
    Import-WOLanguage 'en' $root
    try {
        $keys = Get-TestI18nKeys
        Assert-Empty @($keys | Where-Object { -not $script:WOStrings.ContainsKey($_) }) 'sans traduction :'
        $ph = { param($s) (@([regex]::Matches($s, '\{(\d+)[,:}]') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object) -join ' ' }
        Assert-Empty @($keys | Where-Object { $script:WOStrings.ContainsKey($_) -and (& $ph $_) -ne (& $ph $script:WOStrings[$_]) }) 'champs {n} différents :'
        Assert-Empty @($script:WOStrings.Keys | Where-Object { -not $keys.Contains($_) }) 'traductions qui ne servent plus :'
        # Reste de français dans l'anglais : accents (hors noms propres) ou mots courants.
        $fr = '[àâçéèêëîïôûù]|\b(le|la|les|des|du|une|et|pour|avec|sans|dans|sur|pas)\b'
        $allowed = 'Français|passer le menu en français'
        Assert-Empty @($script:WOStrings.Values | Where-Object { $_ -cmatch $fr -and $_ -notmatch $allowed }) 'français resté dans en.json :'
    }
    finally { Import-WOLanguage 'fr' $root }
}

Test-Case 'T : français par défaut, anglais sur demande, {0} rempli' {
    Assert-True ((T 'Retour') -eq 'Retour') 'en français, T doit rendre le texte tel quel'
    Assert-True ((T 'Journal : {0}' 'x') -eq 'Journal : x') 'T ne remplit pas {0}'
    Import-WOLanguage 'en' $root
    try {
        Assert-True ((T 'Retour') -ceq 'Back' -and (T 'retour') -ceq 'back') 'Retour et retour doivent rester deux textes'
        Assert-True ((T 'Journal : {0}' 'x') -eq 'Log: x') 'traduction avec {0} incorrecte'
        Assert-True ((T 'texte absent du fichier') -eq 'texte absent du fichier') 'un texte absent doit rester en français'
    }
    finally { Import-WOLanguage 'fr' $root }
}

# ---------------------------------------------------------------- Vérification (écran V)

Group-Tests 'Vérification (écran V)'

$checkCatalog = @($catalog | ForEach-Object { $t = $_.Tweak.PSObject.Copy(); $t | Add-Member module $_.Module -Force; $t })

Test-Case 'Nettoyages et rapports reconnus, CLEAN-10 reste un réglage' {
    $cleanups = @($checkCatalog | Where-Object { Test-WOCleanupTweak $_ } | ForEach-Object { $_.id })
    $notClean = @($cleanups | Where-Object { $_ -notlike 'CLEAN-*' })
    Assert-Empty $notClean 'réglages hors CLEAN vus comme nettoyages :'
    Assert-True ($cleanups -notcontains 'CLEAN-10') 'CLEAN-10 (réversible) vu comme un nettoyage'
    Assert-True ($cleanups -notcontains 'CLEAN-11') 'CLEAN-11 (rapport) vu comme un nettoyage'
    Assert-True ($cleanups -contains 'CLEAN-01') 'CLEAN-01 non reconnu comme nettoyage'
    $reports = @($checkCatalog | Where-Object { Test-WOReportTweak $_ } | ForEach-Object { $_.id })
    Assert-True ($reports -contains 'CLEAN-11' -and $reports -contains 'DRV-03') 'rapports non reconnus'
}

Test-Case 'Vérification : réglages suivis sans nettoyages ni rapports, nettoyages à part' {
    $watched = @($complet + $prudent | Sort-Object -Unique)
    $check = @(Get-WOCheckTweaks $checkCatalog $watched | ForEach-Object { $_.id })
    $clean = @(Get-WOCleanupTweaks $checkCatalog $watched | ForEach-Object { $_.id })
    Assert-True ($check -contains 'CLEAN-10') 'CLEAN-10 absent de la vérification'
    Assert-Empty @($check | Where-Object { $clean -contains $_ }) 'réglages à la fois vérifiés et nettoyés :'
    Assert-Empty @($check | Where-Object { $watched -notcontains $_ }) 'réglages vérifiés hors profils :'
    Assert-True ($check -notcontains 'CLEAN-11') 'un rapport est vérifié'
    Assert-True ($clean.Count -gt 0 -and $clean -notcontains 'CLEAN-04') 'nettoyages suivis incorrects (CLEAN-04 est hors profil)'
}

Test-Case 'Illisible sans admin : ni à faire, ni défait, ni retiré de la référence' {
    $mk = { param($id, $state, $size = 0) [pscustomobject]@{ Tweak = [pscustomobject]@{ id = $id }; State = $state; Size = [int64]$size; Items = 0 } }
    $st = @((& $mk 'A' 'done'), (& $mk 'B' 'todo'), (& $mk 'C' 'unknown'), (& $mk 'D' 'unknown'), (& $mk 'E' 'todo'))
    $res = [pscustomobject]@{ Drift = @('B'); Baseline = @('A', 'B', 'C') }
    $cl = @((& $mk 'X' 'todo' 5MB), (& $mk 'Y' 'done'), (& $mk 'Z' 'unknown'))
    $p = Split-WOCheckStatuses $st $res $cl
    Assert-True (($p.Drift.Tweak.id -join ',') -eq 'B') "défaits : $($p.Drift.Tweak.id -join ',')"
    Assert-True (($p.Todo.Tweak.id -join ',') -eq 'E') "à faire : $($p.Todo.Tweak.id -join ',')"
    Assert-True (($p.Unread.Tweak.id -join ',') -eq 'C,D') "à lire en admin : $($p.Unread.Tweak.id -join ',')"
    Assert-True (($p.UnreadNew.Tweak.id -join ',') -eq 'D') "jamais lus : $($p.UnreadNew.Tweak.id -join ',')"
    Assert-True (($p.Cleanups.Tweak.id -join ',') -eq 'X,Z' -and ($p.CleanOk.Tweak.id -join ',') -eq 'Y') 'nettoyages mal rangés'
    $c = Get-WOCounts $st
    Assert-True ($c.todo -eq 2 -and $c.unknown -eq 2 -and $c.done -eq 1) "compteurs : $($c.todo) à faire, $($c.unknown) illisibles"
    Assert-True ((Get-WOCleanupGain $cl[0]) -eq '≈ 5 Mo' -and (Get-WOCleanupGain $cl[2]) -eq 'à lire en admin') 'gain des nettoyages'
}

Test-Case 'DISM : proposé sans passage connu ou après 30 jours, pas entre les deux' {
    $sandbox = Join-Path $env:TEMP ('Shushwin-Test-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path (Join-Path $sandbox 'backups') -Force
    $saved = $script:WO.Root
    $h = $script:WOCustom['ComponentCleanup']
    try {
        $script:WO.Root = $sandbox
        Assert-True (-not (& $h.IsDesired $null (& $h.Get $null))) 'sans passage connu, DISM devrait être proposé'
        $f = Join-Path $sandbox 'backups\dism.json'
        Save-WOJson -Object ([ordered]@{ last = (Get-Date).AddDays(-3).ToString('s') }) -Path $f
        Assert-True (& $h.IsDesired $null (& $h.Get $null)) 'DISM reproposé 3 jours après un passage'
        Save-WOJson -Object ([ordered]@{ last = (Get-Date).AddDays(-40).ToString('s') }) -Path $f
        Assert-True (-not (& $h.IsDesired $null (& $h.Get $null))) '40 jours après, DISM devrait être reproposé'
    }
    finally {
        $script:WO.Root = $saved
        Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Test-Case 'Référence : un réglage illisible y reste, un réglage repassé à faire est défait' {
    $mk = { param($id, $state, $size = 0) [pscustomobject]@{ Tweak = [pscustomobject]@{ id = $id }; State = $state; Size = [int64]$size; Items = 0 } }
    $sandbox = Join-Path $env:TEMP ('Shushwin-Test-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path (Join-Path $sandbox 'backups') -Force
    $saved = $script:WO.Root
    try {
        $script:WO.Root = $sandbox
        $r1 = Save-WOCheckResult @((& $mk 'A' 'done'), (& $mk 'B' 'done'))
        Assert-True $r1.First 'première vérification non reconnue'
        $r2 = Save-WOCheckResult @((& $mk 'A' 'unknown'), (& $mk 'B' 'todo')) @((& $mk 'X' 'todo' 3MB), (& $mk 'Y' 'todo'))
        Assert-True (($r2.Drift -join ',') -eq 'B') "défaits : $($r2.Drift -join ',')"
        Assert-True ($r2.Baseline -contains 'A') 'réglage illisible retiré de la référence'
        $j = Read-WOCheckState
        Assert-True ([int]$j.cleanups -eq 1 -and [int64]$j.cleanupBytes -eq 3MB) "nettoyages mesurés : $($j.cleanups), $($j.cleanupBytes) octets"
    }
    finally {
        $script:WO.Root = $saved
        Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------- Purge

Group-Tests 'Purge des sauvegardes'

$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('shushwin-test-' + [guid]::NewGuid().ToString('N'))
$fake = Join-Path $sandbox 'backups'
try {
    $null = New-Item -ItemType Directory -Path $fake
    $make = @(
        '20260101-100000-simulation', '20260102-100000-simulation', '20260103-100000-simulation', '20260104-100000-simulation', '20260105-100000-simulation',
        '20260101-110000-rapport', '20260102-110000-rapport', '20260103-110000-rapport', '20260104-110000-rapport',
        '20250101-120000-application', '20250102-120000-application',
        '20250101-130000-apps', '20260101-140000-verification', 'notes-perso'
    )
    foreach ($n in $make) { $d = New-Item -ItemType Directory -Path (Join-Path $fake $n); Set-Content -LiteralPath (Join-Path $d.FullName 'journal.log') -Value 'x' }
    Set-Content -LiteralPath (Join-Path $fake 'verification.json') -Value '{}'
    $inv = @(Get-WOBackupInventory $fake)
    $plan = @(Get-WOPurgePlan $inv 3)

    Test-Case 'L''inventaire ignore les dossiers et fichiers hors format' {
        Assert-True ($inv.Count -eq 13) "13 dossiers attendus, $($inv.Count) trouvés"
        Assert-True (-not ($inv | Where-Object Name -eq 'notes-perso')) 'notes-perso inventorié'
    }

    Test-Case 'Le plan garde les 3 plus récents de chaque journal' {
        $names = @($plan | ForEach-Object Name | Sort-Object)
        $expected = @('20260101-100000-simulation', '20260101-110000-rapport', '20260102-100000-simulation')
        Assert-True (($names -join ',') -eq ($expected -join ',')) ("plan : " + ($names -join ', '))
    }

    Test-Case 'Le plan ne contient jamais d''application ni d''installation' {
        Assert-Empty ($plan | Where-Object { $_.Kind -in 'application', 'apps' } | ForEach-Object Name) 'protégés dans le plan :'
        Assert-True (@(Get-WOPurgePlan $inv 0 | Where-Object { $_.Kind -in 'application', 'apps' }).Count -eq 0) 'protégés dans le plan avec -Keep 0'
    }

    Test-Case 'La purge refuse un dossier protégé ou hors de backups' {
        $forged = @(
            [pscustomobject]@{ Path = (Join-Path $fake '20250101-120000-application'); Size = 1 },
            [pscustomobject]@{ Path = (Join-Path $sandbox '20260101-100000-simulation'); Size = 1 },
            [pscustomobject]@{ Path = (Join-Path $fake 'notes-perso'); Size = 1 }
        )
        $null = New-Item -ItemType Directory -Path (Join-Path $sandbox '20260101-100000-simulation')
        $r = Invoke-WOPurge $forged $fake
        Assert-True ($r.Removed -eq 0 -and $r.Failed -eq 3) "supprimés : $($r.Removed), refusés : $($r.Failed)"
        Assert-True ((Test-Path (Join-Path $fake '20250101-120000-application')) -and (Test-Path (Join-Path $fake 'notes-perso')) -and (Test-Path (Join-Path $sandbox '20260101-100000-simulation'))) 'un dossier protégé a disparu'
    }

    Test-Case 'La purge supprime exactement le plan et rien d''autre' {
        $r = Invoke-WOPurge $plan $fake
        Assert-True ($r.Removed -eq 3 -and $r.Failed -eq 0) "supprimés : $($r.Removed), échecs : $($r.Failed)"
        $left = @(Get-ChildItem -LiteralPath $fake -Directory | ForEach-Object Name)
        Assert-True ($left.Count -eq 11) "11 dossiers restants attendus, $($left.Count)"
        Assert-True (Test-Path (Join-Path $fake 'verification.json')) 'verification.json supprimé'
    }
}
finally { Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------- Appliquer puis annuler (bac à sable)

Group-Tests 'Appliquer puis annuler (bac à sable dans HKCU)'

# Le vrai moteur (Invoke-WOTweaks, Invoke-WORollback, state.json) sur une clé jetable :
# rien d'autre dans Windows n'est touché, la clé et le dossier sont supprimés à la fin.
$sbKey = 'HKCU:\Software\Shushwin-Test-' + [guid]::NewGuid().ToString('N')
$sbDir = Join-Path ([IO.Path]::GetTempPath()) ('shushwin-apply-' + [guid]::NewGuid().ToString('N'))
$saved = @{ DryRun = $script:WO.DryRun; NoDefaultUser = $script:WO.NoDefaultUser; BackupDir = $script:WO.BackupDir; LogFile = $script:WO.LogFile; VT = $script:WOVT; Stats = $script:WO.Stats }

function Get-TestRegSnapshot([string]$Path) {
    # Toutes les clés et valeurs sous Path, avec leur type : sert à comparer avant / après.
    $out = @()
    if (-not (Test-Path -LiteralPath $Path)) { return $out }
    foreach ($k in @(Get-Item -LiteralPath $Path) + @(Get-ChildItem -LiteralPath $Path -Recurse)) {
        $rel = $k.Name.Substring($k.Name.IndexOf('Shushwin-Test-'))
        $out += "clé $rel"
        foreach ($n in ($k.GetValueNames() | Sort-Object)) {
            $v = $k.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
            if ($v -is [array]) { $v = ($v | ForEach-Object { if ($_ -is [byte]) { '{0:X2}' -f $_ } else { $_ } }) -join ',' }
            $out += "$rel\$n [$($k.GetValueKind($n))] = $v"
        }
    }
    return $out
}

function Reset-TestStats { $script:WO.Stats = @{ Applied = 0; Skipped = 0; Simulated = 0; Failed = 0; Refused = 0 } }

try {
    $null = New-Item -ItemType Directory -Path $sbDir
    $null = New-Item -Path $sbKey -Force
    $null = New-Item -Path "$sbKey\Vide" -Force
    $null = New-ItemProperty -LiteralPath $sbKey -Name 'Dw' -PropertyType DWord -Value 1
    $null = New-ItemProperty -LiteralPath $sbKey -Name 'Str' -PropertyType String -Value 'à garder'
    $null = New-ItemProperty -LiteralPath $sbKey -Name 'Exp' -PropertyType ExpandString -Value '%SystemRoot%\x'
    $null = New-ItemProperty -LiteralPath $sbKey -Name 'Bin' -PropertyType Binary -Value ([byte[]](1, 2, 3))
    $null = New-ItemProperty -LiteralPath $sbKey -Name 'Multi' -PropertyType MultiString -Value ([string[]]('a', 'b'))
    $original = @(Get-TestRegSnapshot $sbKey)

    # Réglages construits comme le catalogue (passage par JSON) : formes « values », simple et « remove ».
    # PowerShell 5.1 : ConvertFrom-Json renvoie le tableau d'un bloc, d'où le ForEach-Object qui le déplie.
    $tweaks = @((@(
        @{ id = 'TEST-01'; title = 'valeurs existantes et nouvelle'; risk = 'vert'; actions = @(
            @{ type = 'registry'; path = $sbKey; kind = 'DWord'; values = @(
                @{ name = 'Dw'; value = 0 },
                @{ name = 'Nouveau'; value = 5 },
                @{ name = 'Exp'; kind = 'ExpandString'; value = '%TEMP%\y' },
                @{ name = 'Bin'; kind = 'Binary'; value = [Convert]::ToBase64String([byte[]](9, 9)) },
                @{ name = 'Multi'; kind = 'MultiString'; value = @('c') }
            ) }
        ) },
        @{ id = 'TEST-02'; title = 'clé à créer et valeur à supprimer'; risk = 'vert'; actions = @(
            @{ type = 'registry'; path = "$sbKey\Sous\Profond"; name = 'Val'; kind = 'String'; value = 'x' },
            @{ type = 'registry'; path = $sbKey; name = 'Str'; op = 'remove' }
        ) }
    ) | ConvertTo-Json -Depth 8 | ConvertFrom-Json) | ForEach-Object { $_ })

    $script:WO.DryRun = $false
    $script:WO.NoDefaultUser = $true
    $script:WO.BackupDir = $sbDir
    $script:WO.LogFile = Join-Path $sbDir 'journal.log'
    $script:WOVT = $false

    Test-Case 'Appliquer écrit les valeurs voulues et enregistre l''état d''origine' {
        Reset-TestStats
        Invoke-WOTweaks $tweaks 6>$null
        Assert-True ($script:WO.Stats.Applied -eq 7 -and $script:WO.Stats.Failed -eq 0) "appliqués : $($script:WO.Stats.Applied) (7 attendus), échecs : $($script:WO.Stats.Failed)"
        $k = Get-Item -LiteralPath $sbKey
        Assert-True ($k.GetValue('Dw') -eq 0 -and $k.GetValue('Nouveau') -eq 5) 'DWord mal écrit'
        Assert-True ($k.GetValueKind('Exp') -eq 'ExpandString' -and $k.GetValue('Exp', $null, 'DoNotExpandEnvironmentNames') -eq '%TEMP%\y') 'ExpandString mal écrit'
        Assert-True ((@($k.GetValue('Bin')) -join ',') -eq '9,9' -and (@($k.GetValue('Multi')) -join ',') -eq 'c') 'Binary ou MultiString mal écrit'
        Assert-True (-not ($k.GetValueNames() -contains 'Str')) 'Str non supprimé'
        Assert-True ((Get-ItemProperty -LiteralPath "$sbKey\Sous\Profond").Val -eq 'x') 'clé Sous\Profond non créée'
        $k.Close()
        Assert-True (@(Read-WOJson (Join-Path $sbDir 'state.json')).Count -eq 7) 'state.json ne contient pas les 7 états d''origine'
    }

    Test-Case 'Une fois appliqués, les réglages sont vus « en place » et rien n''est réécrit' {
        $st = @($tweaks | ForEach-Object { (Get-WOTweakStatus $_).State })
        Assert-True (($st -join ',') -eq 'done,done') "états : $($st -join ', ')"
        $copy = Join-Path $sbDir 'state-1.json'
        Copy-Item -LiteralPath (Join-Path $sbDir 'state.json') -Destination $copy
        Reset-TestStats
        $script:WO.BackupDir = Join-Path $sbDir 'second'
        $null = New-Item -ItemType Directory -Path $script:WO.BackupDir
        Invoke-WOTweaks $tweaks 6>$null
        $script:WO.BackupDir = $sbDir
        Assert-True ($script:WO.Stats.Applied -eq 0 -and $script:WO.Stats.Skipped -eq 7) "deuxième passage : $($script:WO.Stats.Applied) appliqué(s), $($script:WO.Stats.Skipped) déjà en place"
        Assert-True (-not (Test-Path (Join-Path $sbDir 'second\state.json'))) 'un state.json vide a été écrit'
    }

    Test-Case 'L''annulation remet exactement l''état d''origine (types, valeurs, clés créées)' {
        Reset-TestStats
        Invoke-WORollback $sbDir 6>$null
        Assert-True ($script:WO.Stats.Applied -eq 7 -and $script:WO.Stats.Failed -eq 0) "restaurés : $($script:WO.Stats.Applied) (7 attendus), échecs : $($script:WO.Stats.Failed)"
        $after = @(Get-TestRegSnapshot $sbKey)
        $diff = @(Compare-Object $original $after | ForEach-Object { '{0} {1}' -f $(if ($_.SideIndicator -eq '<=') { 'manque :' } else { 'en trop :' }), $_.InputObject })
        Assert-Empty $diff 'différences avec l''état d''origine :'
    }

    Test-Case 'Le simulateur ne modifie rien' {
        $script:WO.DryRun = $true
        Reset-TestStats
        Invoke-WOTweaks $tweaks 6>$null
        $script:WO.DryRun = $false
        Assert-True ($script:WO.Stats.Simulated -eq 7 -and $script:WO.Stats.Applied -eq 0) "simulés : $($script:WO.Stats.Simulated), appliqués : $($script:WO.Stats.Applied)"
        Assert-Empty @(Compare-Object $original @(Get-TestRegSnapshot $sbKey) | ForEach-Object InputObject) 'la simulation a modifié :'
    }
}
finally {
    $script:WO.DryRun = $saved.DryRun; $script:WO.NoDefaultUser = $saved.NoDefaultUser
    $script:WO.BackupDir = $saved.BackupDir; $script:WO.LogFile = $saved.LogFile
    $script:WOVT = $saved.VT; $script:WO.Stats = $saved.Stats
    Remove-Item -LiteralPath $sbKey -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $sbDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- Services et tâches (bac à sable)

Group-Tests 'Services et tâches (bac à sable)'

# Une tâche et un service jetables, créés pour le test puis supprimés : rien d'autre n'est touché.
# La tâche n'a aucun déclencheur (elle ne peut jamais s'exécuter). Le service ne démarre jamais
# et demande les droits admin : sans eux, son test est sauté.
$tag = 'Shushwin-Test-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
$sbDir = Join-Path ([IO.Path]::GetTempPath()) ('shushwin-svc-' + [guid]::NewGuid().ToString('N'))
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$saved = @{ DryRun = $script:WO.DryRun; BackupDir = $script:WO.BackupDir; LogFile = $script:WO.LogFile; VT = $script:WOVT; Stats = $script:WO.Stats }

function New-TestTweak([string]$Id, [hashtable]$Action) {
    # Même forme que le catalogue (passage par JSON).
    return (@{ id = $Id; title = 'test'; risk = 'vert'; actions = @($Action) } | ConvertTo-Json -Depth 6 | ConvertFrom-Json)
}

function Invoke-TestRound([object[]]$Tweaks, [string]$Dir) {
    # Une application dans son propre dossier de sauvegarde, comme une vraie exécution.
    Reset-TestStats
    $null = New-Item -ItemType Directory -Path $Dir -Force
    $script:WO.BackupDir = $Dir
    $script:WO.LogFile = Join-Path $Dir 'journal.log'
    Invoke-WOTweaks $Tweaks 6>$null
    return $script:WO.Stats.Clone()
}

function Invoke-TestRollback([string]$Dir) {
    Reset-TestStats
    $script:WO.BackupDir = $Dir
    Invoke-WORollback $Dir 6>$null
    return $script:WO.Stats.Clone()
}

try {
    $null = New-Item -ItemType Directory -Path $sbDir
    $script:WO.DryRun = $false
    $script:WOVT = $false

    Test-Case 'Tâche planifiée : désactiver puis annuler la remet active' {
        $act = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument '/c exit 0'
        $null = Register-ScheduledTask -TaskName $tag -TaskPath '\' -Action $act -Description 'Test Shushwin, supprimée à la fin du test' -ErrorAction Stop
        Assert-True ((Get-WOTaskState '\' $tag).enabled) 'la tâche de test n''est pas active au départ'
        $tw = @(New-TestTweak 'TEST-T1' @{ type = 'task'; path = '\'; names = @($tag) })

        $r = Invoke-TestRound $tw (Join-Path $sbDir 'tache-1')
        Assert-True ($r.Applied -eq 1 -and $r.Failed -eq 0) "application : $($r.Applied) appliquée(s), $($r.Failed) échec(s)"
        Assert-True (-not (Get-WOTaskState '\' $tag).enabled) 'la tâche est encore active'
        Assert-True ((Get-ScheduledTask -TaskPath '\' -TaskName $tag).State -eq 'Disabled') 'Get-ScheduledTask ne la voit pas désactivée'

        $r = Invoke-TestRound $tw (Join-Path $sbDir 'tache-2')
        Assert-True ($r.Applied -eq 0 -and $r.Skipped -eq 1) "deuxième passage : $($r.Applied) appliquée(s), $($r.Skipped) déjà en place"

        $r = Invoke-TestRollback (Join-Path $sbDir 'tache-1')
        Assert-True ($r.Applied -eq 1 -and $r.Failed -eq 0) "annulation : $($r.Applied) restaurée(s), $($r.Failed) échec(s)"
        Assert-True ((Get-WOTaskState '\' $tag).enabled) 'la tâche n''est pas réactivée après l''annulation'
    }

    Test-Case 'Tâche ou service absent : vu « en place », sans erreur ni écriture' {
        $tw = @(
            (New-TestTweak 'TEST-A1' @{ type = 'task'; path = '\Shushwin-Absent\'; names = @('Absente') }),
            (New-TestTweak 'TEST-A2' @{ type = 'service'; name = "$tag-absent"; startup = 'Disabled' })
        )
        $st = @($tw | ForEach-Object { (Get-WOTweakStatus $_).State })
        Assert-True (($st -join ',') -eq 'done,done') "états : $($st -join ', ')"
        $r = Invoke-TestRound $tw (Join-Path $sbDir 'absent')
        Assert-True ($r.Applied -eq 0 -and $r.Failed -eq 0 -and $r.Skipped -eq 2) "appliqués : $($r.Applied), échecs : $($r.Failed), déjà en place : $($r.Skipped)"
        Assert-True (-not (Test-Path (Join-Path $sbDir 'absent\state.json'))) 'un state.json a été écrit pour rien'
    }

    if ($isAdmin) {
        Test-Case 'Service : changer le démarrage puis annuler remet l''état d''origine' {
            $null = & sc.exe create $tag binPath= "`"$env:SystemRoot\System32\svchost.exe`" -k ShushwinTest" start= demand DisplayName= 'Shushwin test (supprimé à la fin du test)'
            Assert-True ($LASTEXITCODE -eq 0) "sc.exe create a échoué (code $LASTEXITCODE)"
            $get = { (& $script:WOHandlers['service'].Get ([pscustomobject]@{ name = $tag })).startup }
            Assert-True ((& $get) -eq 'Manual') "départ : $(& $get)"
            $i = 0
            foreach ($target in 'Disabled', 'AutomaticDelayed', 'Automatic') {
                $i++
                $tw = @(New-TestTweak "TEST-S$i" @{ type = 'service'; name = $tag; startup = $target })
                $dir = Join-Path $sbDir "service-$i"
                $r = Invoke-TestRound $tw $dir
                Assert-True ($r.Applied -eq 1 -and $r.Failed -eq 0) "$target : $($r.Applied) appliqué(s), $($r.Failed) échec(s)"
                Assert-True ((& $get) -eq $target) "$target demandé, $(& $get) lu"
                $r = Invoke-TestRollback $dir
                Assert-True ($r.Failed -eq 0) "annulation de $target : $($r.Failed) échec(s)"
                Assert-True ((& $get) -eq 'Manual') "après annulation de $target : $(& $get) au lieu de Manual"
            }
            $svc = Get-Service -Name $tag -ErrorAction SilentlyContinue
            Assert-True ($svc -and $svc.Status -eq 'Stopped') 'le service de test a démarré'
        }
    }
    else { Skip-Case 'Service : changer le démarrage puis annuler remet l''état d''origine' 'droits administrateur requis' }
}
finally {
    $script:WO.DryRun = $saved.DryRun; $script:WO.BackupDir = $saved.BackupDir; $script:WO.LogFile = $saved.LogFile
    $script:WOVT = $saved.VT; $script:WO.Stats = $saved.Stats
    Unregister-ScheduledTask -TaskName $tag -TaskPath '\' -Confirm:$false -ErrorAction SilentlyContinue
    if ($isAdmin -and (Get-Service -Name $tag -ErrorAction SilentlyContinue)) { $null = & sc.exe delete $tag }
    Remove-Item -LiteralPath $sbDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- Nettoyage générique et export HTML (bac à sable)

Group-Tests 'Nettoyage et export HTML (bac à sable)'

$sbDir = Join-Path ([IO.Path]::GetTempPath()) ('shushwin-clean-' + [guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path "$sbDir\racine\sous\vide-ensuite" -Force
    $old = (Get-Date).AddDays(-40)
    foreach ($f in 'racine\vieux.dmp', 'racine\sous\vide-ensuite\vieux.log', 'seul.dmp') {
        $p = Join-Path $sbDir $f
        Set-Content -LiteralPath $p -Value ('x' * 2000)
        (Get-Item -LiteralPath $p).LastWriteTime = $old
    }
    Set-Content -LiteralPath "$sbDir\racine\recent.dmp" -Value 'garder'
    $env:SHUSHWIN_TEST_DIR = $sbDir
    $a = [pscustomobject]@{ name = 'CleanPaths'; label = 'test'; days = 30; paths = @('%SHUSHWIN_TEST_DIR%\racine', '%SHUSHWIN_TEST_DIR%\seul.dmp', '%SHUSHWIN_TEST_DIR%\absent') }
    $c = $script:WOCustom['CleanPaths']

    Test-Case 'CleanPaths : seuls les fichiers trop vieux partent, la racine et les récents restent' {
        $before = & $c.Get $a
        Assert-True ($before.size -ge 6000) "taille vue avant : $($before.size)"
        & $c.Apply $a
        Assert-True (-not (Test-Path "$sbDir\racine\vieux.dmp") -and -not (Test-Path "$sbDir\seul.dmp")) 'un vieux fichier est resté'
        Assert-True (Test-Path "$sbDir\racine\recent.dmp") 'un fichier récent a été supprimé'
        Assert-True (Test-Path "$sbDir\racine") 'la racine a été supprimée'
        Assert-True (-not (Test-Path "$sbDir\racine\sous")) 'les dossiers vidés sont restés'
        Assert-True ((& $c.IsDesired $a (& $c.Get $a))) 'le nettoyage n''est pas vu « en place » ensuite'
    }

    Test-Case 'Export HTML : page complète, texte échappé' {
        $rows = @(
            [pscustomobject]@{ Label = '<script>alert(1)</script>'; Value = 'a & b'; Level = 'WARN'; Advice = 'conseil "x"'; Sub = $false },
            [pscustomobject]@{ Label = 'détail'; Value = 'é ✓'; Level = 'OK'; Advice = ''; Sub = $true }
        )
        $secs = @([pscustomobject]@{ Title = 'Section <1>'; Rows = $rows })
        $al = @([pscustomobject]@{ Section = 'Section <1>'; Row = $rows[0] })
        $html = Join-Path $sbDir 'rapport.html'
        Export-WOReportHtml $secs $al $html
        $t = [IO.File]::ReadAllText($html, [Text.Encoding]::UTF8)
        Assert-True ($t.StartsWith('<!DOCTYPE html>') -and $t.TrimEnd().EndsWith('</html>')) 'page incomplète'
        Assert-True ($t -notmatch '<script>') 'texte non échappé (balise script présente)'
        Assert-True ($t.Contains('&lt;script&gt;') -and $t.Contains('a &amp; b') -and $t.Contains('é ✓')) 'échappement ou accents incorrects'
        Assert-True ($t -notmatch '(?i)https?://') 'la page charge une ressource externe'
    }
}
finally {
    Remove-Item Env:\SHUSHWIN_TEST_DIR -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $sbDir -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- Confidentialité

Group-Tests 'Confidentialité du dépôt'

Test-Case 'Aucune adresse e-mail personnelle ni mention d''assistant dans les fichiers' {
    # Motifs assemblés ici pour que ce fichier ne se signale pas lui-même.
    $patterns = @(('@' + 'gmail\.'), ('@' + 'outlook\.'), ('@' + 'hotmail\.'), ('cla' + 'ude'), ('anth' + 'ropic'), ('Co-Auth' + 'ored-By'))
    $bad = foreach ($f in $tracked) {
        if ($f -match '\.(png|jpg|ico|zip)$') { continue }
        $text = [IO.File]::ReadAllText($f)
        foreach ($p in $patterns) { if ($text -match $p) { "$(& $rel $f) : $($p -replace '\\', '')" } }
    }
    Assert-Empty $bad 'trouvé :'
}

if ($git -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
    Test-Case 'Historique git : auteurs anonymes, messages sans mention d''assistant' {
        $mails = @(& git.exe -C $root log --format='%ae%n%ce' | Sort-Object -Unique)
        Assert-Empty ($mails | Where-Object { $_ -notlike '*@users.noreply.github.com' }) 'adresses visibles :'
        Assert-Empty (@(& git.exe -C $root log --format='%h %B') | Where-Object { $_ -match ('cla' + 'ude|Co-Auth' + 'ored-By') }) 'messages :'
    }
    Test-Case 'Le zip de Release contient le nécessaire et pas les outils' {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('shushwin-zip-' + [guid]::NewGuid().ToString('N') + '.zip')
        try {
            & git.exe -C $root archive --format=zip --prefix=Shushwin/ -o $tmp HEAD
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $z = [IO.Compression.ZipFile]::OpenRead($tmp)
            $names = @($z.Entries | ForEach-Object FullName); $z.Dispose()
            foreach ($n in 'Shushwin/Start.ps1', 'Shushwin/Shushwin.cmd', 'Shushwin/VERSION', 'Shushwin/assets/shushwin.ico', 'Shushwin/install.ps1', 'Shushwin/Update.cmd', 'Shushwin/lang/en.json') { Assert-True ($names -contains $n) "$n absent du zip (fichier non commité ?)" }
            Assert-Empty ($names | Where-Object { $_ -like 'Shushwin/tools/*' -or $_ -like 'Shushwin/.git*' -or $_ -like '*context.md' -or $_ -like 'Shushwin/backups/*' }) 'ne devrait pas être dans le zip :'
        }
        finally { Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue }
    }
    Test-Case 'context.md et backups\ restent hors du dépôt' {
        Assert-Empty (@(& git.exe -C $root ls-files) | Where-Object { $_ -eq 'context.md' -or $_ -like 'backups/*' }) 'suivis par git :'
    }
}

# ---------------------------------------------------------------- Simulation complète (option -Full)

if ($Full) {
    Group-Tests 'Simulation complète (lit l''état réel du PC)'
    Test-Case 'Profil Complet simulé sans erreur' {
        $out = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Start.ps1') -Lang fr -Profil Complet -DryRun -Yes -NoRestorePoint 2>&1 | Out-String
        $m = [regex]::Match($out, '(\d+) erreur\(s\)')
        Assert-True $m.Success 'bilan de simulation introuvable'
        Assert-True ($m.Groups[1].Value -eq '0') "$($m.Groups[1].Value) erreur(s) dans la simulation"
        $log = [regex]::Match($out, 'Journal : (.+?simulation)\\journal\.log').Groups[1].Value
        if ($log -and (Test-Path -LiteralPath $log)) { Remove-Item -LiteralPath $log -Recurse -Force }
    }
}

# ---------------------------------------------------------------- Bilan

$failed = @($script:Results | Where-Object { -not $_.Ok })
Write-Host ''
if ($failed.Count) { Write-Host ("  {0} test(s) en échec sur {1}." -f $failed.Count, $script:Results.Count) -ForegroundColor Red }
else {
    $skipped = @($script:Results | Where-Object Skipped).Count
    $ran = $script:Results.Count - $skipped
    $note = if ($skipped) { " ({0} sauté(s) : relancer en administrateur pour tout tester)" -f $skipped } else { '' }
    Write-Host ("  Les {0} tests passent.{1}" -f $ran, $note) -ForegroundColor Green
}
Write-Host ''
exit $failed.Count
