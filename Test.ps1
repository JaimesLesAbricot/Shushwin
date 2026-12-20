<#
.SYNOPSIS
    Shushwin : tests automatiques, sans dépendance (pas de Pester), en lecture seule.

.DESCRIPTION
    Vérifie les fichiers (BOM, syntaxe, fins de ligne), le catalogue, les profils, les garde-fous,
    la purge des sauvegardes et l'absence de données personnelles dans le dépôt.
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
    $null = $script:Results.Add([pscustomobject]@{ Group = $script:Group; Name = $Name; Ok = $ok; Message = $msg })
    if ($ok) { Write-Host ('    [OK]   {0}' -f $Name) -ForegroundColor Green }
    else {
        Write-Host ('    [ÉCHEC] {0}' -f $Name) -ForegroundColor Red
        foreach ($l in ($msg -split "`n")) { Write-Host "           $l" -ForegroundColor DarkYellow }
    }
}

function Assert-True([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Assert-Empty($List, [string]$Message) {
    $l = @($List | Where-Object { $null -ne $_ -and "$_" -ne '' })
    if ($l.Count) { throw ($Message + "`n" + (($l | Select-Object -First 15) -join "`n")) }
}

# ---------------------------------------------------------------- Chargement

foreach ($c in 'Common', 'Style', 'Detect', 'Engine', 'Custom', 'Menu') { . (Join-Path $root "core\$c.ps1") }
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
$prudent = @((Read-TestJson (Join-Path $root 'profiles\Prudent.json')).tweaks)
$complet = @((Read-TestJson (Join-Path $root 'profiles\Complet.json')).tweaks)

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

Test-Case 'Les .json se lisent' {
    $bad = foreach ($f in ($tracked | Where-Object { $_ -like '*.json' })) { try { $null = Read-TestJson $f } catch { "$(& $rel $f) : $($_.Exception.Message)" } }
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
                elseif ($a.type -in 'script', 'report' -and -not $script:WOCustom.ContainsKey($a.name)) { "$($t.id) : script « $($a.name) » introuvable dans Custom.ps1" }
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

Test-Case 'Tous les réglages des profils existent, sans doublon' {
    Assert-Empty (@($prudent + $complet) | Where-Object { $ids -notcontains $_ } | Sort-Object -Unique) 'inconnus :'
    Assert-Empty (@($prudent | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "Prudent : $($_.Name)" }) + @($complet | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "Complet : $($_.Name)" })) 'en double :'
}

Test-Case 'Prudent est inclus dans Complet' {
    Assert-Empty ($prudent | Where-Object { $complet -notcontains $_ }) 'dans Prudent mais pas dans Complet :'
}

Test-Case 'Prudent ne contient que des réglages verts' {
    Assert-Empty ($catalog | Where-Object { $prudent -contains $_.Tweak.id -and $_.Tweak.risk -ne 'vert' } | ForEach-Object { "$($_.Tweak.id) ($($_.Tweak.risk)) : $($_.Tweak.title)" }) 'réglages non verts dans Prudent :'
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
            foreach ($n in 'Shushwin/Start.ps1', 'Shushwin/Shushwin.cmd', 'Shushwin/VERSION', 'Shushwin/assets/shushwin.ico', 'Shushwin/install.ps1', 'Shushwin/Update.cmd') { Assert-True ($names -contains $n) "$n absent du zip (fichier non commité ?)" }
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
        $out = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Start.ps1') -Profil Complet -DryRun -Yes -NoRestorePoint 2>&1 | Out-String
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
else { Write-Host ("  Les {0} tests passent." -f $script:Results.Count) -ForegroundColor Green }
Write-Host ''
exit $failed.Count
