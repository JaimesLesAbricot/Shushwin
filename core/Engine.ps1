# Shushwin - moteur : lecture de l'état, application, simulation, sauvegarde et annulation.

function Expand-WOValue {
    param($Value)
    if ($Value -is [string]) { return $Value.Replace('{DisplayVersion}', [string]$script:WOSys.DisplayVersion) }
    return $Value
}

function New-WOAction {
    param($Source, [hashtable]$Override)
    $a = @{}
    foreach ($p in $Source.PSObject.Properties) { $a[$p.Name] = $p.Value }
    foreach ($k in $Override.Keys) { $a[$k] = $Override[$k] }
    return [pscustomobject]$a
}

function Expand-WOAction {
    # Déplie une action du catalogue en actions élémentaires (une valeur, une tâche, un paquet),
    # et duplique les actions HKCU vers le profil Default.
    param($Action)
    $list = @()
    switch ($Action.type) {
        'registry' {
            $values = @()
            if ($Action.values) {
                foreach ($v in $Action.values) {
                    $kind = if ($v.kind) { $v.kind } else { $Action.kind }
                    $values += New-WOAction $Action @{ name = $v.name; value = $v.value; kind = $kind; values = $null }
                }
            }
            else { $values += $Action }
            foreach ($v in $values) {
                $list += New-WOAction $v @{ hive = 'machine' }
                if ($v.path -like 'HKCU:\*') {
                    $list[-1].hive = 'user'
                    if (-not $script:WO.NoDefaultUser -and -not $v.noDefault) {
                        if (Mount-WODefaultHive) {
                            $list += New-WOAction $v @{ path = (ConvertTo-WOUserHivePath $v.path); hive = 'default' }
                        }
                        elseif (-not $script:WOWarnedDefault) {
                            $script:WOWarnedDefault = $true
                            Write-WOLog (T 'Profil Default non monté (droits administrateur requis) : les nouveaux comptes ne sont pas couverts.') WARN
                        }
                    }
                }
            }
        }
        'task' {
            foreach ($n in @($Action.names)) { $list += New-WOAction $Action @{ name = $n; names = $null } }
        }
        'appx' {
            foreach ($n in @($Action.names)) { $list += New-WOAction $Action @{ name = $n; names = $null } }
        }
        default { $list += $Action }
    }
    return $list
}

# ---------------------------------------------------------------- Gestionnaires par type d'action

$script:WOHandlers = @{}

$script:WOHandlers['registry'] = @{
    Describe  = {
        param($a)
        $where = switch ($a.hive) { 'default' { (T ' [profil Default]') } 'user' { (T ' [utilisateur]') } default { '' } }
        if ($a.op -eq 'remove') { return (T 'supprimer {0}\{1}{2}' $($a.path) $($a.name) $where) }
        return (T '{0}\{1} = {2}{3}' $($a.path) $($a.name) $(Expand-WOValue $a.value) $where)
    }
    Get       = { param($a) Get-WORegState $a.path $a.name }
    IsDesired = {
        param($a, $s)
        if ($a.op -eq 'remove') { return (-not $s.exists) }
        return ($s.exists -and (Test-WOValueEqual $s.value (Expand-WOValue $a.value) $s.kind $a.kind))
    }
    Apply     = {
        param($a)
        if ($a.op -eq 'remove') { Remove-WORegValue $a.path $a.name }
        else { Set-WORegValue $a.path $a.name $a.kind (Expand-WOValue $a.value) }
    }
    Restore   = {
        param($a, $s)
        if ($s.exists) { Set-WORegValue $a.path $a.name $s.kind $s.value }
        else {
            Remove-WORegValue $a.path $a.name
            if (-not $s.keyExists -and $s.createdRoot) { Remove-WOEmptyKeys $a.path $s.createdRoot }
        }
    }
}

$script:WOServiceStart = @{ 2 = 'Automatic'; 3 = 'Manual'; 4 = 'Disabled'; 0 = 'Boot'; 1 = 'System' }
$script:WOScStart = @{ Automatic = 'auto'; AutomaticDelayed = 'delayed-auto'; Manual = 'demand'; Disabled = 'disabled' }

$script:WOHandlers['service'] = @{
    Describe  = { param($a) (T 'service {0} -> {1}' $($a.name) $($a.startup)) }
    Get       = {
        param($a)
        $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$($a.name)"
        $state = @{ exists = $false; startup = $null; running = $false }
        if (Test-Path -LiteralPath $key) {
            $p = Get-ItemProperty -LiteralPath $key
            $state.exists = $true
            $state.startup = $script:WOServiceStart[[int]$p.Start]
            if ($state.startup -eq 'Automatic' -and $p.DelayedAutostart -eq 1) { $state.startup = 'AutomaticDelayed' }
            $svc = Get-Service -Name $a.name -ErrorAction SilentlyContinue
            $state.running = ($svc -and $svc.Status -eq 'Running')
        }
        return $state
    }
    IsDesired = {
        param($a, $s)
        if (-not $s.exists) { return $true }
        if ($s.startup -ne $a.startup) { return $false }
        if ($a.stop -and $s.running) { return $false }
        return $true
    }
    Apply     = {
        param($a)
        $null = & sc.exe config $a.name start= $script:WOScStart[$a.startup]
        if ($LASTEXITCODE -ne 0) { throw (T 'sc.exe config a échoué (code {0})' $LASTEXITCODE) }
        if ($a.stop) { Stop-Service -Name $a.name -Force -ErrorAction SilentlyContinue }
    }
    Restore   = {
        param($a, $s)
        if (-not $s.exists) { return }
        $null = & sc.exe config $a.name start= $script:WOScStart[$s.startup]
        if ($LASTEXITCODE -ne 0) { throw (T 'sc.exe config a échoué (code {0})' $LASTEXITCODE) }
        if ($s.running) { Start-Service -Name $a.name -ErrorAction SilentlyContinue }
    }
}

function Get-WOTaskState {
    # État d'une tâche planifiée par l'interface COM du Planificateur : environ 1 ms par tâche,
    # contre 400 ms pour Get-ScheduledTask. Repli sur Get-ScheduledTask si COM refuse l'accès.
    param([string]$Path, [string]$Name)
    try {
        if (-not $script:WOTaskService) {
            $svc = New-Object -ComObject Schedule.Service
            $svc.Connect()
            $script:WOTaskService = $svc
        }
        $folder = $Path.TrimEnd('\'); if (-not $folder) { $folder = '\' }
        $t = $script:WOTaskService.GetFolder($folder).GetTask($Name)
        return @{ exists = $true; enabled = [bool]$t.Enabled }
    }
    catch {
        # 0x80070002 / 0x80070003 : tâche ou dossier absent.
        if ($_.Exception.HResult -in -2147024894, -2147024893) { return @{ exists = $false; enabled = $false } }
        $t = Get-ScheduledTask -TaskPath $Path -TaskName $Name -ErrorAction SilentlyContinue
        return @{ exists = [bool]$t; enabled = [bool]($t -and $t.State -ne 'Disabled') }
    }
}

$script:WOHandlers['task'] = @{
    Describe  = { param($a) (T 'tâche {0}{1} -> désactivée' $($a.path) $($a.name)) }
    Get       = { param($a) Get-WOTaskState $a.path $a.name }
    IsDesired = { param($a, $s) return (-not $s.enabled) }
    Apply     = { param($a) $null = Disable-ScheduledTask -TaskPath $a.path -TaskName $a.name -ErrorAction Stop }
    Restore   = {
        param($a, $s)
        if ($s.enabled) { $null = Enable-ScheduledTask -TaskPath $a.path -TaskName $a.name -ErrorAction Stop }
    }
}

function Get-WOAppxCache {
    # Liste des applis lue une seule fois (environ 200 ms) au lieu d'une lecture par appli (100 ms chacune).
    # En admin : tous les utilisateurs + paquets provisionnés ; sinon : utilisateur courant seulement.
    # Vidée après chaque désinstallation et à la fin de chaque analyse ou exécution.
    if (-not $script:WOAppxCache) {
        if ($script:WOSys.IsAdmin) {
            $script:WOAppxCache = @{
                Appx = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)
                Prov = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)
            }
        }
        else { $script:WOAppxCache = @{ Appx = @(Get-AppxPackage -ErrorAction SilentlyContinue); Prov = @() } }
    }
    return $script:WOAppxCache
}

$script:WOHandlers['appx'] = @{
    Describe  = { param($a) (T 'désinstaller l''appli {0} (tous les utilisateurs + nouveaux comptes)' $($a.name)) }
    Get       = {
        param($a)
        $state = @{ installed = $false; provisioned = $false; families = @(); fullNames = @() }
        $cache = Get-WOAppxCache
        $pk = @($cache.Appx | Where-Object { $_.Name -like $a.name })
        $state.installed = ($pk.Count -gt 0)
        $state.families = @($pk | ForEach-Object { $_.PackageFamilyName } | Sort-Object -Unique)
        $state.fullNames = @($pk | ForEach-Object { $_.PackageFullName })
        $state.provisioned = (@($cache.Prov | Where-Object { $_.DisplayName -eq $a.name }).Count -gt 0)
        return $state
    }
    IsDesired = { param($a, $s) return (-not $s.installed -and -not $s.provisioned) }
    Apply     = {
        param($a)
        $errors = @()
        foreach ($p in @(Get-AppxPackage -AllUsers -Name $a.name -ErrorAction SilentlyContinue)) {
            try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers -ErrorAction Stop }
            catch { $errors += $_.Exception.Message }
        }
        foreach ($p in @(Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $a.name })) {
            try { $null = Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers -ErrorAction Stop }
            catch { $errors += $_.Exception.Message }
        }
        $script:WOAppxCache = $null
        if ($errors.Count) { throw ($errors -join ' | ') }
    }
    Restore   = {
        param($a, $s)
        foreach ($fam in @($s.families)) {
            try {
                Add-AppxPackage -RegisterByFamilyName -MainPackage $fam -ErrorAction Stop
                Write-WOLog (T '  réinstallée : {0}' $fam) OK
            }
            catch {
                Write-WOLog (T '  {0} : à réinstaller depuis le Store -> ms-windows-store://pdp/?PFN={1}' $fam $fam) WARN
            }
        }
    }
}

$script:WOHandlers['script'] = @{
    Describe  = {
        param($a)
        $c = $script:WOCustom[$a.name]
        if ($c.Describe) { return (& $c.Describe $a) }
        return $a.name
    }
    Get       = { param($a) & $script:WOCustom[$a.name].Get $a }
    IsDesired = { param($a, $s) & $script:WOCustom[$a.name].IsDesired $a $s }
    Apply     = { param($a) & $script:WOCustom[$a.name].Apply $a }
    Restore   = {
        param($a, $s)
        $c = $script:WOCustom[$a.name]
        if (-not $c.Restore) { Write-WOLog (T '  {0} : non réversible' $($a.name)) WARN; return }
        & $c.Restore $a $s
    }
}

# ---------------------------------------------------------------- Exécution

function Save-WOState {
    param($State)
    if ($script:WO.DryRun) { return }
    Save-WOJson -Object @($State) -Path (Join-Path $script:WO.BackupDir 'state.json')
}

function Invoke-WOTweaks {
    param([object[]]$Tweaks)
    $state = New-Object System.Collections.ArrayList
    $script:WOAppxCache = $null
    $mode = if ($script:WO.DryRun) { (T 'Simulation, rien n''est modifié') } else { (T 'Application') }
    Write-WOLog (T '{0} : {1} réglage(s)' $mode $($Tweaks.Count)) TITLE

    foreach ($t in $Tweaks) {
        Write-WOLog ((T '{0}  {1}  [risque {2}]') -f $t.id, $t.title, (T $t.risk)) STEP
        $unmet = @(@($t.when) | Where-Object { $_ -and -not (Test-WOCondition $_) })
        if ($unmet.Count) {
            Write-WOLog (T '  ignoré : condition non remplie ({0})' $($unmet -join ', ')) SKIP
            $script:WO.Stats.Skipped++
            continue
        }
        foreach ($raw in @($t.actions)) {
            foreach ($a in @(Expand-WOAction $raw)) {
                $desc = $a.name
                try {
                    $why = Test-WOForbidden $a
                    if ($why) {
                        Write-WOLog (T '  REFUSÉ par les garde-fous : {0}' $why) ERR
                        $script:WO.Stats.Refused++
                        continue
                    }
                    if ($a.type -eq 'report') {
                        & $script:WOCustom[$a.name].Report $a
                        continue
                    }
                    $h = $script:WOHandlers[$a.type]
                    $desc = & $h.Describe $a
                    $before = & $h.Get $a
                    if (& $h.IsDesired $a $before) {
                        Write-WOLog (T '  déjà en place : {0}' $desc) SKIP
                        $script:WO.Stats.Skipped++
                        continue
                    }
                    if ($script:WO.DryRun) {
                        Write-WOLog (T '  changerait : {0}' $desc) SIM
                        $script:WO.Stats.Simulated++
                        continue
                    }
                    # L'état d'origine est enregistré avant la modification, pour l'annulation.
                    [void]$state.Add([pscustomobject]@{ tweak = $t.id; time = (Get-Date -Format s); action = $a; before = $before })
                    Save-WOState $state
                    & $h.Apply $a
                    Write-WOLog (T '  appliqué : {0}' $desc) OK
                    # Nettoyage mesuré : place réellement libérée, et ce qui reste (fichiers ouverts par un logiciel).
                    if ($before -is [hashtable] -and $before.ContainsKey('size')) {
                        try {
                            $after = & $h.Get $a
                            $freed = [Math]::Max([int64]0, [int64]$before.size - [int64]$after.size)
                            $script:WOFreed += $freed
                            $rest = if ([int64]$after.size -ge 1MB) { (T ' ; reste {0} (fichiers en cours d''utilisation)' $(Format-WOSize ([int64]$after.size))) } else { '' }
                            Write-WOLog (T '  libéré : {0}{1}' $(Format-WOSize $freed) $rest) INFO
                        }
                        catch { }
                    }
                    $script:WO.Stats.Applied++
                    if ($t.reboot) { $script:WO.RebootNeeded = $true }
                }
                catch {
                    if ($script:WO.DryRun -and -not $script:WOSys.IsAdmin) {
                        Write-WOLog (T '  non vérifiable sans droits administrateur : {0} ({1})' $desc $($_.Exception.Message)) WARN
                        $script:WO.Stats.Skipped++
                    }
                    else {
                        Write-WOLog (T '  échec : {0} : {1}' $desc $($_.Exception.Message)) ERR
                        $script:WO.Stats.Failed++
                    }
                }
            }
        }
    }
    $script:WOAppxCache = $null
}

function Get-WOTweakStatus {
    # Évalue un réglage sans rien modifier ni écrire dans le journal.
    # State : done (en place), todo (à faire), unknown (illisible), skip (condition non remplie),
    #         info (rapport seul), refused (bloqué par les garde-fous).
    param($Tweak)
    # Size et Items : ce que rapporterait un nettoyage (octets à libérer, éléments à retirer), lus dans l'état.
    $r = [pscustomobject]@{ Tweak = $Tweak; State = 'done'; Pending = 0; Done = 0; Unknown = 0; Refused = 0; Reason = $null; Size = [int64]0; Items = 0 }
    $unmet = @(@($Tweak.when) | Where-Object { $_ -and -not (Test-WOCondition $_) })
    if ($unmet.Count) {
        $r.State = 'skip'
        $r.Reason = (@($unmet | ForEach-Object { Get-WOConditionLabel $_ }) -join ', ')
        return $r
    }
    foreach ($raw in @($Tweak.actions)) {
        foreach ($a in @(Expand-WOAction $raw)) {
            if (Test-WOForbidden $a) { $r.Refused++; continue }
            if ($a.type -eq 'report') { continue }
            $h = $script:WOHandlers[$a.type]
            try {
                $s = & $h.Get $a
                if (& $h.IsDesired $a $s) { $r.Done++ }
                else {
                    $r.Pending++
                    if ($s -is [hashtable]) {
                        if ($s.ContainsKey('size')) { $r.Size += [int64]$s.size }
                        if ($s.ContainsKey('old')) { $r.Items += @($s.old).Count }
                    }
                }
            }
            catch { $r.Unknown++ }
        }
    }
    if ($r.Pending) { $r.State = 'todo' }
    elseif ($r.Unknown) { $r.State = 'unknown' }
    elseif ($r.Refused) { $r.State = 'refused' }
    elseif (-not $r.Done) { $r.State = 'info' }
    return $r
}

function Get-WOStatusScan {
    # Évalue une liste de réglages, avec une barre de progression.
    # La liste des applis installées est lue une seule fois (Get-WOAppxCache).
    param([object[]]$Tweaks)
    $script:WOAppxCache = $null
    $list = New-Object System.Collections.ArrayList
    # Analyse silencieuse : pas d'avertissement « profil Default non monté » à l'écran.
    $warned = $script:WOWarnedDefault
    $script:WOWarnedDefault = $true
    try {
        for ($i = 0; $i -lt $Tweaks.Count; $i++) {
            $t = $Tweaks[$i]
            Show-WOScanProgress $i $Tweaks.Count $t
            [void]$list.Add((Get-WOTweakStatus $t))
        }
    }
    finally {
        Show-WOScanProgress -Done
        $script:WOAppxCache = $null
        $script:WOWarnedDefault = $warned
        Dismount-WODefaultHive
    }
    return @($list)
}

function Invoke-WORollback {
    param([string]$BackupDir)
    $file = Join-Path $BackupDir 'state.json'
    if (-not (Test-Path -LiteralPath $file)) { throw (T 'Aucun état sauvegardé dans {0}' $BackupDir) }
    $entries = @()
    foreach ($e in (Read-WOJson $file)) { $entries += $e }
    [array]::Reverse($entries)
    Write-WOLog (T 'Annulation : {0} modification(s) de {1}' $($entries.Count) $BackupDir) TITLE
    if (@($entries | Where-Object { $_.action.hive -eq 'default' }).Count) {
        if (-not (Mount-WODefaultHive)) { Write-WOLog (T 'Profil Default non monté : ses valeurs ne seront pas restaurées.') WARN }
    }
    foreach ($e in $entries) {
        $h = $script:WOHandlers[$e.action.type]
        try {
            $desc = & $h.Describe $e.action
            if ($e.action.hive -eq 'default' -and -not $script:WO.DefaultMounted) { continue }
            & $h.Restore $e.action $e.before
            Write-WOLog (T '  restauré ({0}) : {1}' $($e.tweak) $desc) OK
            $script:WO.Stats.Applied++
        }
        catch {
            Write-WOLog (T '  échec de restauration ({0}) : {1}' $($e.tweak) $($_.Exception.Message)) ERR
            $script:WO.Stats.Failed++
        }
    }
    Dismount-WODefaultHive
    $script:WO.RebootNeeded = $true
}

function New-WORestorePoint {
    $desc = "Shushwin $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $freq = Get-WORegState $srKey 'SystemRestorePointCreationFrequency'
    try {
        # Lève temporairement la limite d'un point de restauration par 24 h.
        Set-WORegValue $srKey 'SystemRestorePointCreationFrequency' 'DWord' 0
        try {
            Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
            Write-WOLog (T 'Point de restauration créé : {0}' $desc) OK
            return $true
        }
        catch {
            Write-WOLog (T 'Point de restauration impossible : {0}' $($_.Exception.Message)) WARN
            if (Confirm-WO (T 'La protection système semble désactivée sur {0}. L''activer maintenant' $env:SystemDrive)) {
                Enable-ComputerRestore -Drive "$env:SystemDrive\"
                Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
                Write-WOLog (T 'Protection système activée et point de restauration créé : {0}' $desc) OK
                return $true
            }
            return $false
        }
    }
    catch {
        Write-WOLog (T 'Point de restauration impossible : {0}' $($_.Exception.Message)) WARN
        return $false
    }
    finally {
        if ($freq.exists) { Set-WORegValue $srKey 'SystemRestorePointCreationFrequency' $freq.kind $freq.value }
        else { Remove-WORegValue $srKey 'SystemRestorePointCreationFrequency' }
    }
}

function New-WORollbackScript {
    $content = @'
# Annule les modifications enregistrées dans ce dossier (généré par Shushwin).
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$start = Join-Path $root 'Start.ps1'
if (-not (Test-Path -LiteralPath $start)) { $start = '__ROOT__\Start.ps1' }
& $start -Rollback $PSScriptRoot
'@
    $content = $content.Replace('__ROOT__', $script:WO.Root)
    $path = Join-Path $script:WO.BackupDir 'Rollback.ps1'
    # UTF-8 avec BOM pour Windows PowerShell 5.1.
    [IO.File]::WriteAllText($path, $content, (New-Object Text.UTF8Encoding $true))
}

function Export-WORegistryBackup {
    # Export .reg des clés HKLM/HKCU touchées par les réglages choisis (filet de sécurité en plus de state.json).
    param([object[]]$Tweaks)
    $keys = @()
    foreach ($t in $Tweaks) {
        foreach ($a in @($t.actions)) {
            if ($a.type -eq 'registry' -and $a.path -notlike 'Registry::*') { $keys += $a.path }
        }
    }
    $i = 0
    foreach ($k in ($keys | Sort-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $k)) { continue }
        $i++
        $native = $k -replace '^HKLM:', 'HKLM' -replace '^HKCU:', 'HKCU'
        $out = Join-Path $script:WO.BackupDir ('registry\{0:D3}.reg' -f $i)
        $null = & reg.exe export $native $out /y 2>$null
    }
    Write-WOLog (T 'Clés de registre exportées : {0} (dossier registry)' $i) INFO
}
