# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Sante Materielle (DiagTrame.HardwareHealth.ps1)
# ==============================================================================
# Sonde rapide "trousse de secours", LECTURE SEULE : SMART des disques, RAM, temperatures.
# Reprend la logique de Get-HardwareHealthData (GUI) : Get-PhysicalDisk,
# Get-StorageReliabilityCounter, Win32_OperatingSystem / Win32_PhysicalMemory.
#
# Chaque sonde retourne : Id, Name, Status (OK|ALERTE|CRITIQUE|Inconnu|NecessiteAdmin),
#                         Detail, Recommendation, RequiresAdmin
# Une sonde qui exige l'elevation n'echoue jamais : elle retourne NecessiteAdmin.
# ==============================================================================

function Get-DiagTrameHwIsAdmin {
    if (Test-Path "Function:\Test-DiagTrameIsAdmin") { return [bool](Test-DiagTrameIsAdmin) }
    try {
        $pr = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function New-DiagTrameHwResult {
    param([string]$Id, [string]$Name, [string]$Status, [string]$Detail, [string]$Recommendation = "", [bool]$RequiresAdmin = $false, $Data = $null)
    return [PSCustomObject]@{
        Id = $Id; Name = $Name; Status = $Status; Detail = $Detail
        Recommendation = $Recommendation; RequiresAdmin = $RequiresAdmin; Data = $Data
    }
}

# Evalue un disque a partir de ses attributs (fonction pure, testable sans materiel).
function Get-DiagTrameDiskVerdict {
    param([string]$HealthStatus, $Wear = $null, $TemperatureC = $null, $ReadErrors = $null, $WriteErrors = $null)
    $status = "OK"; $reasons = New-Object System.Collections.Generic.List[string]
    $raise = {
        param([string]$level, [string]$why)
        $reasons.Add($why)
        if ($level -eq "CRITIQUE") { $script:__dbxLvl = "CRITIQUE" }
        elseif ($level -eq "ALERTE" -and $script:__dbxLvl -ne "CRITIQUE") { $script:__dbxLvl = "ALERTE" }
    }
    $script:__dbxLvl = "OK"
    if ($HealthStatus -and $HealthStatus -ne "Healthy") {
        if ($HealthStatus -eq "Warning") { & $raise "ALERTE" "Sante SMART = Warning" } else { & $raise "CRITIQUE" "Sante SMART = $HealthStatus" }
    }
    if ($null -ne $Wear -and [double]$Wear -ge 90) { & $raise "CRITIQUE" "Usure SSD $Wear %" }
    elseif ($null -ne $Wear -and [double]$Wear -ge 70) { & $raise "ALERTE" "Usure SSD $Wear %" }
    if ($null -ne $TemperatureC -and [double]$TemperatureC -ge 70) { & $raise "CRITIQUE" "Temperature $TemperatureC C" }
    elseif ($null -ne $TemperatureC -and [double]$TemperatureC -ge 55) { & $raise "ALERTE" "Temperature $TemperatureC C" }
    if ($null -ne $ReadErrors -and [double]$ReadErrors -gt 0) { & $raise "ALERTE" "$ReadErrors erreur(s) de lecture" }
    if ($null -ne $WriteErrors -and [double]$WriteErrors -gt 0) { & $raise "ALERTE" "$WriteErrors erreur(s) d'ecriture" }
    $status = $script:__dbxLvl
    Remove-Variable -Name "__dbxLvl" -Scope Script -ErrorAction SilentlyContinue
    return [PSCustomObject]@{ Status = $status; Reasons = $reasons.ToArray() }
}

# Evalue l'occupation RAM (fonction pure).
function Get-DiagTrameRamVerdict {
    param([double]$TotalGb, [double]$FreeGb)
    if ($TotalGb -le 0) { return "Inconnu" }
    $usedPct = [math]::Round((($TotalGb - $FreeGb) / $TotalGb) * 100.0, 1)
    if ($usedPct -ge 95) { return "CRITIQUE" }
    if ($usedPct -ge 85) { return "ALERTE" }
    return "OK"
}

function Get-DiagTrameSmartStatus {
    $isAdmin = Get-DiagTrameHwIsAdmin
    $rows = New-Object System.Collections.Generic.List[object]
    try {
        $disks = @(Get-PhysicalDisk -ErrorAction Stop)
    } catch {
        $st = if ($isAdmin) { "Inconnu" } else { "NecessiteAdmin" }
        return @(New-DiagTrameHwResult -Id "HW-SMART" -Name "Disques (SMART)" -Status $st -Detail "Get-PhysicalDisk indisponible : $($_.Exception.Message)" `
            -Recommendation "Relancer DiagTrame en Admin pour lire l'etat SMART." -RequiresAdmin (-not $isAdmin))
    }
    $reliabilityDenied = $false
    foreach ($d in $disks) {
        $temp = $null; $wear = $null; $re = $null; $we = $null; $hrs = $null
        try {
            $rc = Get-StorageReliabilityCounter -PhysicalDisk $d -ErrorAction Stop
            if ($null -ne $rc.Temperature -and $rc.Temperature -gt 0) { $temp = [int]$rc.Temperature }
            if ($null -ne $rc.Wear) { $wear = [int]$rc.Wear }
            if ($null -ne $rc.ReadErrorsTotal)  { $re = [int64]$rc.ReadErrorsTotal }
            if ($null -ne $rc.WriteErrorsTotal) { $we = [int64]$rc.WriteErrorsTotal }
            if ($null -ne $rc.PowerOnHours)     { $hrs = [int64]$rc.PowerOnHours }
        } catch { $reliabilityDenied = $true }
        $v = Get-DiagTrameDiskVerdict -HealthStatus ([string]$d.HealthStatus) -Wear $wear -TemperatureC $temp -ReadErrors $re -WriteErrors $we
        $rows.Add([PSCustomObject]@{
            Model = [string]$d.FriendlyName; Media = [string]$d.MediaType; SizeGb = [math]::Round($d.Size / 1GB, 1)
            Health = [string]$d.HealthStatus; Status = $v.Status; Reasons = $v.Reasons
            TemperatureC = $temp; WearPct = $wear; ReadErrors = $re; WriteErrors = $we; PowerOnHours = $hrs
        })
    }
    $worst = "OK"
    foreach ($r in $rows) { if ($r.Status -eq "CRITIQUE") { $worst = "CRITIQUE"; break } elseif ($r.Status -eq "ALERTE") { $worst = "ALERTE" } }
    $detail = (@($rows | ForEach-Object { "$($_.Model) [$($_.Status)]" + $(if ($_.Reasons.Count -gt 0) { " : " + ($_.Reasons -join ", ") } else { "" }) }) -join " | ")
    if ($rows.Count -eq 0) { $detail = "Aucun disque physique detecte."; $worst = "Inconnu" }
    $reco = switch ($worst) {
        "CRITIQUE" { "Sauvegarder immediatement les donnees et remplacer le disque defaillant." }
        "ALERTE"   { "Surveiller le disque, planifier une sauvegarde et un remplacement." }
        default    { "Aucune action." }
    }
    $needAdm = ($reliabilityDenied -and -not $isAdmin)
    if ($needAdm) { $detail += " (compteurs de fiabilite : droits Admin requis)" }
    return @(New-DiagTrameHwResult -Id "HW-SMART" -Name "Disques (SMART)" -Status $worst -Detail $detail -Recommendation $reco -RequiresAdmin $needAdm -Data $rows.ToArray())
}

function Get-DiagTrameRamStatus {
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $totalGb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $freeGb  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $usedPct = if ($totalGb -gt 0) { [math]::Round((($totalGb - $freeGb) / $totalGb) * 100.0, 1) } else { 0 }
        $modules = @()
        try { $modules = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop) } catch { $null = $_ }
        $speed = ""
        if ($modules.Count -gt 0) { $speed = ", $($modules.Count) barrette(s) @ $(@($modules | Select-Object -First 1)[0].Speed) MHz" }
        $st = Get-DiagTrameRamVerdict -TotalGb $totalGb -FreeGb $freeGb
        $reco = if ($st -eq "OK") { "Aucune action." } else { "Occupation memoire elevee : fermer les applications gourmandes, verifier les fuites memoire ou ajouter de la RAM." }
        return @(New-DiagTrameHwResult -Id "HW-RAM" -Name "Memoire (RAM)" -Status $st -Detail "$usedPct % utilises ($totalGb Go au total, $freeGb Go libres)$speed" -Recommendation $reco `
            -Data ([PSCustomObject]@{ TotalGb = $totalGb; FreeGb = $freeGb; UsedPct = $usedPct; ModuleCount = $modules.Count }))
    } catch {
        return @(New-DiagTrameHwResult -Id "HW-RAM" -Name "Memoire (RAM)" -Status "Inconnu" -Detail "Lecture impossible : $($_.Exception.Message)" -Recommendation "Verifier le service WMI (winmgmt).")
    }
}

function Get-DiagTrameTemperatureStatus {
    param([object[]]$CachedSmartRows = $null)
    $isAdmin = Get-DiagTrameHwIsAdmin
    $temps = New-Object System.Collections.Generic.List[object]
    $denied = $false
    # 1. Zones thermiques ACPI (root\wmi : necessite generalement l'elevation)
    try {
        foreach ($z in @(Get-CimInstance -Namespace "root\wmi" -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)) {
            $c = [math]::Round(($z.CurrentTemperature / 10.0) - 273.15, 1)
            if ($c -gt -50 -and $c -lt 150) { $temps.Add([PSCustomObject]@{ Source = "ACPI $($z.InstanceName)"; TempC = $c }) }
        }
    } catch { $denied = $true }
    # 2. Compteurs de performance thermiques (sans elevation, selon le materiel)
    if ($temps.Count -eq 0) {
        try {
            foreach ($z in @(Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop)) {
                $c = [math]::Round([double]$z.Temperature - 273.15, 1)
                if ($c -gt -50 -and $c -lt 150) { $temps.Add([PSCustomObject]@{ Source = "Thermal $($z.Name)"; TempC = $c }) }
            }
        } catch { $null = $_ }
    }
    # 3. Temperature des disques (reutilise le cache SMART de Get-DiagTrameSmartStatus si fourni, sinon lecture directe)
    if ($null -ne $CachedSmartRows) {
        foreach ($sr in @($CachedSmartRows)) {
            if ($null -ne $sr -and $sr.PSObject.Properties["TemperatureC"] -and $null -ne $sr.TemperatureC -and [double]$sr.TemperatureC -gt 0) {
                $temps.Add([PSCustomObject]@{ Source = "Disque $($sr.Model)"; TempC = [double]$sr.TemperatureC })
            }
        }
    } else {
        try {
            foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                $rc = Get-StorageReliabilityCounter -PhysicalDisk $d -ErrorAction Stop
                if ($null -ne $rc.Temperature -and $rc.Temperature -gt 0) { $temps.Add([PSCustomObject]@{ Source = "Disque $($d.FriendlyName)"; TempC = [double]$rc.Temperature }) }
            }
        } catch { $null = $_ }
    }

    if ($temps.Count -eq 0) {
        if ($denied -and -not $isAdmin) {
            return @(New-DiagTrameHwResult -Id "HW-TEMP" -Name "Temperatures" -Status "NecessiteAdmin" -Detail "Aucune sonde lisible en mode Standard." `
                -Recommendation "Relancer DiagTrame en Admin pour lire les capteurs thermiques." -RequiresAdmin $true)
        }
        return @(New-DiagTrameHwResult -Id "HW-TEMP" -Name "Temperatures" -Status "Inconnu" -Detail "Aucun capteur de temperature expose par ce materiel (frequent sur VM/PC de bureau)." `
            -Recommendation "Utiliser l'outil constructeur (BIOS/UEFI) si besoin.")
    }
    $max = [double](($temps | Measure-Object -Property TempC -Maximum).Maximum)
    $st = if ($max -ge 85) { "CRITIQUE" } elseif ($max -ge 70) { "ALERTE" } else { "OK" }
    $reco = if ($st -eq "OK") { "Aucune action." } else { "Temperature elevee : nettoyer les ventilations, verifier la pate thermique et le flux d'air." }
    $detail = "Max $max C | " + (($temps | ForEach-Object { "$($_.Source)=$($_.TempC)C" }) -join ", ")
    return @(New-DiagTrameHwResult -Id "HW-TEMP" -Name "Temperatures" -Status $st -Detail $detail -Recommendation $reco -Data $temps.ToArray())
}

function Invoke-DiagTrameHardwareHealthCheck {
    $isAdmin = Get-DiagTrameHwIsAdmin
    $all = New-Object System.Collections.Generic.List[object]
    $smartRowsCache = $null

    try {
        $smartRes = @(Get-DiagTrameSmartStatus)
        foreach ($r in $smartRes) {
            $all.Add($r)
            if ($r.Id -eq "HW-SMART" -and $null -ne $r.Data) { $smartRowsCache = @($r.Data) }
        }
    } catch { $all.Add((New-DiagTrameHwResult -Id "HW-ERR" -Name "Get-DiagTrameSmartStatus" -Status "Inconnu" -Detail $_.Exception.Message)) }

    try { foreach ($r in @(Get-DiagTrameRamStatus)) { $all.Add($r) } }
    catch { $all.Add((New-DiagTrameHwResult -Id "HW-ERR" -Name "Get-DiagTrameRamStatus" -Status "Inconnu" -Detail $_.Exception.Message)) }

    try { foreach ($r in @(Get-DiagTrameTemperatureStatus -CachedSmartRows $smartRowsCache)) { $all.Add($r) } }
    catch { $all.Add((New-DiagTrameHwResult -Id "HW-ERR" -Name "Get-DiagTrameTemperatureStatus" -Status "Inconnu" -Detail $_.Exception.Message)) }
    $res = $all.ToArray()
    $crit = @($res | Where-Object { $_.Status -eq "CRITIQUE" }).Count
    $warn = @($res | Where-Object { $_.Status -eq "ALERTE" }).Count
    $needAdm = @($res | Where-Object { $_.RequiresAdmin }).Count
    $global = if ($crit -gt 0) { "CRITIQUE" } elseif ($warn -gt 0) { "ALERTE" } else { "OK" }
    $mode = if ($isAdmin) { "Admin" } else { "Standard" }
    $summary = "Sante materielle ($mode) : $global | $crit critique(s), $warn alerte(s)"
    if ($needAdm -gt 0) { $summary += " | $needAdm sonde(s) limitee(s) sans droits Admin" }
    return [PSCustomObject]@{
        Computer = $env:COMPUTERNAME; Mode = $mode; IsAdmin = $isAdmin
        Timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Results = $res; GlobalStatus = $global; CriticalCount = $crit; WarningCount = $warn
        NeedsAdminCount = $needAdm; Summary = $summary
    }
}
