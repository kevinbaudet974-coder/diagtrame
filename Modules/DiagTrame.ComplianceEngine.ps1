# ==============================================================================
# DIAGTRAME ENTERPRISE - Moteur d'Audit Declaratif (DiagTrame.ComplianceEngine.ps1)
# ==============================================================================
# Moteur d'audit pur (0 dependance WPF, lecture seule) base sur le catalogue
# externe Core\Data\audit-rules-cis-anssi.json (CIS L1 / ANSSI / MITRE).
#
# Fonctions exposees :
#   Resolve-DiagTrameComplianceRulesPath : localise audit-rules-cis-anssi.json
#   Clear-DiagTrameComplianceCache       : vide le cache memoire des regles
#   Get-DiagTrameComplianceRules         : chargement differe + cache memoire + filtres
#   Test-DiagTrameComplianceExpectedValue: evaluateur declaratif des valeurs attendues
#   Invoke-DiagTrameComplianceAudit      : execution lecture seule + scoring plafonne
#   Export-DiagTrameRemediationBundle    : export Remediate-DiagTrame.ps1 + Rollback-DiagTrame.ps1
# ==============================================================================

$script:DiagTrameComplianceModuleDir  = if ($PSScriptRoot) { $PSScriptRoot } else { "" }
$script:DiagTrameComplianceCache      = $null
$script:DiagTrameComplianceCachePath  = ""
$script:DiagTrameComplianceCacheMtime = [datetime]::MinValue

function Write-DiagTrameComplianceLog {
    param(
        [ValidateSet("INFO", "WARN", "ERROR")][string]$Level = "INFO",
        [string]$Message = ""
    )
    if (Test-Path "Function:\Write-DiagTrameLog") {
        try { Write-DiagTrameLog -Level $Level -Module "ComplianceEngine" -Message $Message } catch { $null = $_ }
    }
}

function Get-DiagTrameComplianceIsAdmin {
    if (Test-Path "Function:\Test-DiagTrameIsAdmin") {
        try { return [bool](Test-DiagTrameIsAdmin) } catch { $null = $_ }
    }
    try {
        $pr = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Import-DiagTrameComplianceScoring {
    if (Test-Path "Function:\Get-DiagTrameComplianceScore") { return $true }
    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($script:DiagTrameComplianceModuleDir)) {
        $candidates.Add((Join-Path -Path $script:DiagTrameComplianceModuleDir -ChildPath "DiagTrame.Scoring.ps1"))
        $parentDir = Split-Path -Parent $script:DiagTrameComplianceModuleDir
        if (-not [string]::IsNullOrWhiteSpace($parentDir)) {
            $candidates.Add((Join-Path -Path (Join-Path -Path $parentDir -ChildPath "Core") -ChildPath "DiagTrame.Scoring.ps1"))
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:CoreDir)) {
        $candidates.Add((Join-Path -Path $script:CoreDir -ChildPath "DiagTrame.Scoring.ps1"))
    }
    if (-not [string]::IsNullOrWhiteSpace($script:ModulesDir)) {
        $candidates.Add((Join-Path -Path $script:ModulesDir -ChildPath "DiagTrame.Scoring.ps1"))
    }
    if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
        $candidates.Add((Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "Core") -ChildPath "DiagTrame.Scoring.ps1"))
    }
    foreach ($p in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path -LiteralPath $p -PathType Leaf)) {
            try {
                . $p
                if (Test-Path "Function:\Get-DiagTrameComplianceScore") { return $true }
            } catch {
                Write-DiagTrameComplianceLog -Level WARN -Message "Chargement DiagTrame.Scoring.ps1 echoue ($p) : $($_.Exception.Message)"
            }
        }
    }
    return (Test-Path "Function:\Get-DiagTrameComplianceScore")
}

function Clear-DiagTrameComplianceCache {
    $script:DiagTrameComplianceCache      = $null
    $script:DiagTrameComplianceCachePath  = ""
    $script:DiagTrameComplianceCacheMtime = [datetime]::MinValue
}

function Resolve-DiagTrameComplianceRulesPath {
    param([string]$RulesPath = "")

    if (-not [string]::IsNullOrWhiteSpace($RulesPath)) {
        return $RulesPath.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($script:CheminAuditRules) -and (Test-Path -LiteralPath $script:CheminAuditRules -PathType Leaf)) {
        return $script:CheminAuditRules
    }
    if (-not [string]::IsNullOrWhiteSpace($script:CheminDbPannes)) {
        $dataDir = Split-Path -Parent $script:CheminDbPannes
        if (-not [string]::IsNullOrWhiteSpace($dataDir)) {
            $c0 = Join-Path -Path $dataDir -ChildPath "audit-rules-cis-anssi.json"
            if (Test-Path -LiteralPath $c0 -PathType Leaf) { return $c0 }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
        $c1 = Join-Path -Path (Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "Core") -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c1 -PathType Leaf) { return $c1 }
        $c1b = Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c1b -PathType Leaf) { return $c1b }
    }
    if (-not [string]::IsNullOrWhiteSpace($script:DiagTrameComplianceModuleDir)) {
        $srcDir = Split-Path -Parent $script:DiagTrameComplianceModuleDir
        $c2 = Join-Path -Path (Join-Path -Path (Join-Path -Path $srcDir -ChildPath "Core") -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c2 -PathType Leaf) { return $c2 }
        $c2b = Join-Path -Path (Join-Path -Path $srcDir -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c2b -PathType Leaf) { return $c2b }
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $srcDir2 = Split-Path -Parent $PSScriptRoot
        $c3 = Join-Path -Path (Join-Path -Path (Join-Path -Path $srcDir2 -ChildPath "Core") -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c3 -PathType Leaf) { return $c3 }
        $c3b = Join-Path -Path (Join-Path -Path $srcDir2 -ChildPath "Data") -ChildPath "audit-rules-cis-anssi.json"
        if (Test-Path -LiteralPath $c3b -PathType Leaf) { return $c3b }
    }
    return ""
}

function Get-DiagTrameComplianceRules {
    [CmdletBinding()]
    param(
        [string]$RulesPath = "",
        [string]$Domaine = "",
        [string]$Referentiel = "",
        [string]$Severite = "",
        [switch]$ForceReload
    )

    $resolvedPath = Resolve-DiagTrameComplianceRulesPath -RulesPath $RulesPath
    if ([string]::IsNullOrWhiteSpace($resolvedPath) -or (-not (Test-Path -LiteralPath $resolvedPath -PathType Leaf))) {
        Write-DiagTrameComplianceLog -Level WARN -Message "Catalogue audit-rules-cis-anssi.json introuvable ($resolvedPath)."
        return @()
    }

    $needLoad = $ForceReload -or ($null -eq $script:DiagTrameComplianceCache) -or ($script:DiagTrameComplianceCachePath -ne $resolvedPath)
    $mtime = [datetime]::MinValue
    try {
        $fi = Get-Item -LiteralPath $resolvedPath -ErrorAction Stop
        $mtime = $fi.LastWriteTimeUtc
        if (-not $needLoad -and $script:DiagTrameComplianceCacheMtime -ne $mtime) {
            $needLoad = $true
        }
    } catch {
        Write-DiagTrameComplianceLog -Level WARN -Message "Stat audit-rules-cis-anssi.json echoue ($resolvedPath) : $($_.Exception.Message)"
    }

    if ($needLoad) {
        try {
            $raw    = [System.IO.File]::ReadAllText($resolvedPath, [System.Text.Encoding]::UTF8)
            $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
            $list   = New-Object System.Collections.Generic.List[object]
            foreach ($item in @($parsed)) {
                if ($item -is [System.Array] -or $item -is [System.Collections.IList]) {
                    foreach ($sub in $item) {
                        if ($null -ne $sub -and $sub.PSObject.Properties["Id"] -and (-not [string]::IsNullOrWhiteSpace([string]$sub.Id))) {
                            $list.Add($sub)
                        }
                    }
                } elseif ($null -ne $item -and $item.PSObject.Properties["Id"] -and (-not [string]::IsNullOrWhiteSpace([string]$item.Id))) {
                    $list.Add($item)
                }
            }
            $script:DiagTrameComplianceCache      = $list.ToArray()
            $script:DiagTrameComplianceCachePath  = $resolvedPath
            $script:DiagTrameComplianceCacheMtime = $mtime
            Write-DiagTrameComplianceLog -Level INFO -Message "Catalogue conformite charge en cache ($($list.Count) regles, $resolvedPath)."
        } catch {
            Write-DiagTrameComplianceLog -Level ERROR -Message "Lecture/parsing audit-rules-cis-anssi.json echoue ($resolvedPath) : $($_.Exception.Message)"
            return @()
        }
    }

    $rules = @($script:DiagTrameComplianceCache)
    if (-not [string]::IsNullOrWhiteSpace($Domaine) -and $Domaine.Trim() -ine "Tous") {
        $dF = $Domaine.Trim()
        $rules = @($rules | Where-Object { ([string]$_.Domaine) -ieq $dF })
    }
    if (-not [string]::IsNullOrWhiteSpace($Referentiel) -and $Referentiel.Trim() -ine "Tous") {
        $rF = $Referentiel.Trim()
        $rules = @($rules | Where-Object { ([string]$_.Referentiel) -ieq $rF })
    }
    if (-not [string]::IsNullOrWhiteSpace($Severite) -and $Severite.Trim() -ine "Toutes") {
        $sF = $Severite.Trim()
        $rules = @($rules | Where-Object { ([string]$_.Severite) -ieq $sF })
    }
    return $rules
}

function Test-DiagTrameComplianceExpectedValue {
    param(
        $ActualValue,
        [string]$ExpectedSpec
    )

    if ($null -eq $ActualValue) { return $false }
    $spec = if ($null -ne $ExpectedSpec) { $ExpectedSpec.Trim() } else { "" }
    if ([string]::IsNullOrWhiteSpace($spec)) { return $false }

    $actualStr = ([string]$ActualValue).Trim()

    if ($spec -match '^>=\s*(-?\d+(?:\.\d+)?)$') {
        $numA = 0.0
        if ([double]::TryParse($actualStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numA)) {
            return ($numA -ge [double]$Matches[1])
        }
        return $false
    }
    if ($spec -match '^<=\s*(-?\d+(?:\.\d+)?)$') {
        $numA = 0.0
        if ([double]::TryParse($actualStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numA)) {
            return ($numA -le [double]$Matches[1])
        }
        return $false
    }
    if ($spec -match '^>\s*(-?\d+(?:\.\d+)?)$') {
        $numA = 0.0
        if ([double]::TryParse($actualStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numA)) {
            return ($numA -gt [double]$Matches[1])
        }
        return $false
    }
    if ($spec -match '^<\s*(-?\d+(?:\.\d+)?)$') {
        $numA = 0.0
        if ([double]::TryParse($actualStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numA)) {
            return ($numA -lt [double]$Matches[1])
        }
        return $false
    }
    if ($spec -match '^(-?\d+)\.\.(-?\d+)$') {
        $numA = 0.0
        if ([double]::TryParse($actualStr, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$numA)) {
            return ($numA -ge [double]$Matches[1] -and $numA -le [double]$Matches[2])
        }
        return $false
    }
    if ($spec -match '^!=\s*(.+)$') {
        $forb = $Matches[1].Trim()
        return ($actualStr -ine $forb)
    }
    if ($spec -match '^in:(.+)$') {
        $allowed = @($Matches[1] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
        foreach ($al in $allowed) {
            if ($actualStr -ieq $al) { return $true }
        }
        return $false
    }
    if ($spec -ieq "true" -or $spec -ieq "false") {
        $expBool = ($spec -ieq "true")
        if ($ActualValue -is [bool]) { return ($ActualValue -eq $expBool) }
        if ($actualStr -ieq "true" -or $actualStr -eq "1")  { return ($expBool -eq $true) }
        if ($actualStr -ieq "false" -or $actualStr -eq "0") { return ($expBool -eq $false) }
        return $false
    }

    return ($actualStr -ieq $spec)
}

function Test-DiagTrameAccessDeniedException {
    param($ErrorRecord)
    if ($null -eq $ErrorRecord) { return $false }
    $ex = $ErrorRecord.Exception
    if ($ex -is [System.UnauthorizedAccessException] -or $ex -is [System.Security.SecurityException]) {
        return $true
    }
    $msg = [string]$ErrorRecord
    if ($ex -and $ex.Message) { $msg += " " + [string]$ex.Message }
    return ($msg -match '(?i)access.*denied|acc[eè]s refus[eé]|unauthorized|privilege|elevation|0x80070005|erreur syst[eè]me 5|permission')
}

function New-DiagTrameComplianceRuleOutcome {
    param(
        [Parameter(Mandatory = $true)]$Rule,
        [Parameter(Mandatory = $true)][string]$Status,
        [string]$ActualValue = "",
        $RawPreviousValue = $null,
        [bool]$PreviousWasAbsent = $false,
        [string]$Detail = ""
    )
    return [PSCustomObject]@{
        Id                = [string]$Rule.Id
        Domaine           = [string]$Rule.Domaine
        Titre             = [string]$Rule.Titre
        Referentiel       = [string]$Rule.Referentiel
        MitreId           = [string]$Rule.MitreId
        Severite          = [string]$Rule.Severite
        ImpactMetier      = [string]$Rule.ImpactMetier
        RequiresAdmin     = [bool]$Rule.RequiresAdmin
        TestType          = [string]$Rule.TestType
        Target            = $Rule.Target
        Expected          = [string]$Rule.Expected
        ActualValue       = $ActualValue
        RawPreviousValue  = $RawPreviousValue
        PreviousWasAbsent = $PreviousWasAbsent
        Status            = $Status
        Detail            = $Detail
        RemediationCmd    = [string]$Rule.RemediationCmd
        RollbackCmd       = [string]$Rule.RollbackCmd
    }
}

function Get-DiagTrameComplianceSystemCache {
    param([bool]$IsAdmin = $false)
    return [PSCustomObject]@{
        IsAdmin             = $IsAdmin
        FirewallLoaded      = $false
        FirewallProfiles    = @{}
        DefenderLoaded      = $false
        DefenderStatus      = $null
        DefenderStatusErr   = ""
        DefenderPrefLoaded  = $false
        DefenderPref        = $null
        DefenderPrefErr     = ""
        LocalUsersLoaded    = $false
        LocalUsers          = @()
        LocalUsersErr       = ""
        NetAccountsLoaded   = $false
        NetAccountsData     = $null
        NetAccountsErr      = ""
    }
}

function Invoke-DiagTrameComplianceRegistryRule {
    param($Rule, $ProbeCache)

    $path = [string]$Rule.Target.Path
    $name = [string]$Rule.Target.Name
    $missingBehavior = if ($Rule.Target.PSObject.Properties["MissingBehavior"] -and $Rule.Target.MissingBehavior) {
        [string]$Rule.Target.MissingBehavior
    } else { "Fail" }

    if (-not (Test-Path -LiteralPath $path -ErrorAction SilentlyContinue)) {
        if ($missingBehavior -ieq "Pass") {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "<ABSENT>" -RawPreviousValue $null -PreviousWasAbsent $true -Detail "Clé registre absente (comportement par défaut conforme).")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "<ABSENT>" -RawPreviousValue $null -PreviousWasAbsent $true -Detail "Clé registre absente : $path")
    }

    try {
        $item = Get-ItemProperty -LiteralPath $path -ErrorAction Stop
        $hasProp = ($null -ne $item -and $null -ne $item.PSObject.Properties[$name])
        if (-not $hasProp) {
            if ($missingBehavior -ieq "Pass") {
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "<ABSENT>" -RawPreviousValue $null -PreviousWasAbsent $true -Detail "Valeur '$name' absente (défaut Windows conforme).")
            }
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "<ABSENT>" -RawPreviousValue $null -PreviousWasAbsent $true -Detail "Valeur registre '$name' absente sous $path.")
        }
        $val = $item.$name
        $ok  = Test-DiagTrameComplianceExpectedValue -ActualValue $val -ExpectedSpec ([string]$Rule.Expected)
        $st  = if ($ok) { "PASS" } else { "FAIL" }
        $det = "Registre $name = $val (attendu : $($Rule.Expected))"
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue ([string]$val) -RawPreviousValue $val -PreviousWasAbsent $false -Detail $det)
    } catch {
        if ((-not $ProbeCache.IsAdmin) -and ([bool]$Rule.RequiresAdmin -or (Test-DiagTrameAccessDeniedException -ErrorRecord $_))) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Accès refusé" -Detail "Lecture registre protégée (droits Administrateur requis).")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Illisible" -Detail "Lecture registre impossible : $($_.Exception.Message)")
    }
}

function Invoke-DiagTrameComplianceServiceRule {
    param($Rule, $ProbeCache)

    $svcName = [string]$Rule.Target.Name
    $check   = if ($Rule.Target.PSObject.Properties["Check"] -and $Rule.Target.Check) { [string]$Rule.Target.Check } else { "StartType" }

    try {
        $svc = Get-Service -Name $svcName -ErrorAction Stop
        $startType = "Manual"
        $regSvcPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$svcName"
        try {
            $sp = Get-ItemProperty -LiteralPath $regSvcPath -Name "Start" -ErrorAction Stop
            $startType = switch ([int]$sp.Start) {
                0 { "Boot" }
                1 { "System" }
                2 { "Automatic" }
                3 { "Manual" }
                4 { "Disabled" }
                default { "Manual" }
            }
        } catch {
            if ($svc.PSObject.Properties["StartType"] -and $svc.StartType) {
                $startType = [string]$svc.StartType
            }
        }
        $statusStr = [string]$svc.Status
        $testedVal = if ($check -ieq "Status") { $statusStr } else { $startType }
        $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $testedVal -ExpectedSpec ([string]$Rule.Expected)
        $st = if ($ok) { "PASS" } else { "FAIL" }
        $det = "Service $svcName : Status=$statusStr, StartType=$startType (attendu $check : $($Rule.Expected))"
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue $testedVal -RawPreviousValue $startType -PreviousWasAbsent $false -Detail $det)
    } catch {
        if ((-not $ProbeCache.IsAdmin) -and ([bool]$Rule.RequiresAdmin -or (Test-DiagTrameAccessDeniedException -ErrorRecord $_))) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Accès refusé" -Detail "Service '$svcName' non lisible en mode Standard.")
        }
        # Si le service n'existe pas sur cet OS et qu'on attend Disabled, considerer PASS
        if ([string]$Rule.Expected -ieq "Disabled") {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "Absent" -RawPreviousValue "Disabled" -PreviousWasAbsent $true -Detail "Service '$svcName' absent du système.")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Absent" -RawPreviousValue "Manual" -PreviousWasAbsent $true -Detail "Service '$svcName' introuvable : $($_.Exception.Message)")
    }
}

function Invoke-DiagTrameComplianceFirewallRule {
    param($Rule, $ProbeCache)

    $prof = [string]$Rule.Target.Profile
    if (-not $ProbeCache.FirewallLoaded) {
        $ProbeCache.FirewallLoaded = $true
        $mapReg = @{
            "Domain"  = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\DomainProfile"
            "Private" = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\StandardProfile"
            "Public"  = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile"
        }
        try {
            $fwAll = @(Get-NetFirewallProfile -ErrorAction Stop)
            foreach ($fp in $fwAll) {
                $ProbeCache.FirewallProfiles[[string]$fp.Name] = [bool]$fp.Enabled
            }
        } catch {
            # Secours lecture registre directe (ultra rapide et compatible Mode Standard)
            foreach ($k in $mapReg.Keys) {
                try {
                    $rp = Get-ItemProperty -LiteralPath $mapReg[$k] -Name "EnableFirewall" -ErrorAction Stop
                    $ProbeCache.FirewallProfiles[$k] = ([int]$rp.EnableFirewall -ne 0)
                } catch { $null = $_ }
            }
        }
    }

    if (-not $ProbeCache.FirewallProfiles.ContainsKey($prof)) {
        if (-not $ProbeCache.IsAdmin) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Indisponible" -Detail "Profil pare-feu '$prof' non lisible en mode Standard.")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Inconnu" -RawPreviousValue '$false' -Detail "Profil pare-feu '$prof' introuvable.")
    }

    $isEnabled = [bool]$ProbeCache.FirewallProfiles[$prof]
    $actualStr = if ($isEnabled) { "Enabled" } else { "Disabled" }
    $prevBool  = if ($isEnabled) { '$true' } else { '$false' }
    $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $actualStr -ExpectedSpec ([string]$Rule.Expected)
    $st = if ($ok) { "PASS" } else { "FAIL" }
    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue $actualStr -RawPreviousValue $prevBool -PreviousWasAbsent $false -Detail "Pare-feu profil $prof : $actualStr (attendu : $($Rule.Expected))")
}

function Invoke-DiagTrameComplianceBitLockerRule {
    param($Rule, $ProbeCache)

    $mp = if ($Rule.Target.PSObject.Properties["MountPoint"] -and $Rule.Target.MountPoint) { [string]$Rule.Target.MountPoint } else { "C:" }
    if (-not $ProbeCache.IsAdmin) {
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Admin requis" -Detail "L'état BitLocker ($mp) nécessite une exécution avec privilèges Administrateur.")
    }

    try {
        if (Get-Command -Name "Get-BitLockerVolume" -ErrorAction SilentlyContinue) {
            $vol = Get-BitLockerVolume -MountPoint $mp -ErrorAction Stop
            $prot = [string]$vol.ProtectionStatus
            $pct  = [string]$vol.EncryptionPercentage
            $ok   = Test-DiagTrameComplianceExpectedValue -ActualValue $prot -ExpectedSpec ([string]$Rule.Expected)
            $st   = if ($ok) { "PASS" } else { "FAIL" }
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue $prot -RawPreviousValue $prot -Detail "Volume $mp : Protection=$prot, Chiffrement=$pct% ($($vol.VolumeStatus))")
        }
        $cimVol = Get-CimInstance -Namespace "root\CIMV2\Security\MicrosoftVolumeEncryption" -ClassName "Win32_EncryptableVolume" -Filter "DriveLetter='$mp'" -ErrorAction Stop
        if ($null -eq $cimVol) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Off" -RawPreviousValue "Off" -Detail "Volume $mp non chiffré par BitLocker.")
        }
        $protStr = switch ([int]$cimVol.ProtectionStatus) {
            1 { "On" }
            0 { "Off" }
            default { "Unknown" }
        }
        $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $protStr -ExpectedSpec ([string]$Rule.Expected)
        $st = if ($ok) { "PASS" } else { "FAIL" }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue $protStr -RawPreviousValue $protStr -Detail "Volume $mp (CIM) : Protection=$protStr")
    } catch {
        if (Test-DiagTrameAccessDeniedException -ErrorRecord $_) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Accès refusé" -Detail "BitLocker ($mp) non lisible sans privilèges élevés.")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Indisponible" -RawPreviousValue "Off" -Detail "BitLocker ($mp) non actif ou non disponible : $($_.Exception.Message)")
    }
}

function Invoke-DiagTrameComplianceDefenderRule {
    param($Rule, $ProbeCache)

    $prop = [string]$Rule.Target.Property
    $needsPref = ($prop -ieq "PUAProtection")

    if ($needsPref) {
        if (-not $ProbeCache.DefenderPrefLoaded) {
            $ProbeCache.DefenderPrefLoaded = $true
            try {
                $ProbeCache.DefenderPref = Get-MpPreference -ErrorAction Stop
            } catch {
                $ProbeCache.DefenderPrefErr = $_.Exception.Message
            }
        }
        if ($null -eq $ProbeCache.DefenderPref) {
            # Fallback registre Defender
            try {
                $rp = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows Defender\MpEngine" -Name "MpEnablePus" -ErrorAction Stop
                $val = [int]$rp.MpEnablePus
                $ok  = Test-DiagTrameComplianceExpectedValue -ActualValue $val -ExpectedSpec ([string]$Rule.Expected)
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$val) -RawPreviousValue $val -Detail "Defender PUAProtection (Registre) = $val")
            } catch {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Admin requis" -Detail "Préférences Defender ($prop) protégées en mode Standard.")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Indisponible" -RawPreviousValue 0 -Detail "Get-MpPreference indisponible : $($ProbeCache.DefenderPrefErr)")
            }
        }
        $vPref = $ProbeCache.DefenderPref.$prop
        if ($null -eq $vPref -and (-not $ProbeCache.IsAdmin)) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Masqué (Standard)" -Detail "Propriété Defender '$prop' masquée en mode Standard.")
        }
        $prevTxt = switch ([string]$vPref) { "1" { "Enabled" } "2" { "AuditMode" } default { "Disabled" } }
        $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $vPref -ExpectedSpec ([string]$Rule.Expected)
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$vPref) -RawPreviousValue $prevTxt -Detail "Defender $prop = $vPref (attendu : $($Rule.Expected))")
    }

    if (-not $ProbeCache.DefenderLoaded) {
        $ProbeCache.DefenderLoaded = $true
        try {
            $ProbeCache.DefenderStatus = Get-MpComputerStatus -ErrorAction Stop
        } catch {
            $ProbeCache.DefenderStatusErr = $_.Exception.Message
        }
    }

    if ($null -eq $ProbeCache.DefenderStatus) {
        if (-not $ProbeCache.IsAdmin) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Indisponible" -Detail "Statut Microsoft Defender non accessible en mode Standard ($($ProbeCache.DefenderStatusErr)).")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Inactif/Indisponible" -RawPreviousValue $false -Detail "Microsoft Defender inactif ou inaccessible : $($ProbeCache.DefenderStatusErr)")
    }

    $val = $ProbeCache.DefenderStatus.$prop
    if ($null -eq $val) {
        if (-not $ProbeCache.IsAdmin) {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Non exposé" -Detail "Propriété Defender '$prop' non exposée en mode Standard.")
        }
        return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "<NULL>" -Detail "Propriété Defender '$prop' vide.")
    }

    $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $val -ExpectedSpec ([string]$Rule.Expected)
    $st = if ($ok) { "PASS" } else { "FAIL" }
    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $st -ActualValue ([string]$val) -RawPreviousValue $val -Detail "Defender $prop = $val (attendu : $($Rule.Expected))")
}

function Get-DiagTrameCachedNetAccounts {
    param($ProbeCache)
    if ($ProbeCache.NetAccountsLoaded) { return $ProbeCache.NetAccountsData }
    $ProbeCache.NetAccountsLoaded = $true
    try {
        $lines = @(& net.exe accounts 2>&1)
        if ($LASTEXITCODE -ne 0) {
            $ProbeCache.NetAccountsErr = ($lines -join " ").Trim()
            return $null
        }
        $minLen = $null
        $lockTh = $null
        foreach ($ln in $lines) {
            $s = ([string]$ln).Trim()
            if ($s -match '(?i)(?:longueur minimale du mot de passe|minimum password length)\s*:\s*(\d+)') {
                $minLen = [int]$Matches[1]
            } elseif ($s -match '(?i)(?:seuil de verrouillage|lockout threshold)\s*:\s*(\S+)') {
                $rawTh = $Matches[1].Trim()
                if ($rawTh -match '^\d+$') { $lockTh = [int]$rawTh } else { $lockTh = 0 }
            }
        }
        $ProbeCache.NetAccountsData = [PSCustomObject]@{
            MinPwLen        = $minLen
            LockoutThreshold = $lockTh
        }
        return $ProbeCache.NetAccountsData
    } catch {
        $ProbeCache.NetAccountsErr = $_.Exception.Message
        return $null
    }
}

function Get-DiagTrameCachedLocalUsers {
    param($ProbeCache)
    if ($ProbeCache.LocalUsersLoaded) { return $ProbeCache.LocalUsers }
    $ProbeCache.LocalUsersLoaded = $true
    try {
        $ProbeCache.LocalUsers = @(Get-LocalUser -ErrorAction Stop)
    } catch {
        $ProbeCache.LocalUsersErr = $_.Exception.Message
        $ProbeCache.LocalUsers = @()
    }
    return $ProbeCache.LocalUsers
}

function Invoke-DiagTrameComplianceLocalPolicyRule {
    param($Rule, $ProbeCache)

    $policy = [string]$Rule.Target.Policy

    switch ($policy) {
        "GuestAccountDisabled" {
            $users = @(Get-DiagTrameCachedLocalUsers -ProbeCache $ProbeCache)
            $guest = $users | Where-Object { $_.SID -and $_.SID.Value -like '*-501' } | Select-Object -First 1
            if ($null -eq $guest) {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Illisible" -Detail "Compte Invité non lisible en mode Standard ($($ProbeCache.LocalUsersErr)).")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "Absent" -Detail "Compte Invité (RID 501) introuvable.")
            }
            $disabled = (-not [bool]$guest.Enabled)
            $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $disabled -ExpectedSpec ([string]$Rule.Expected)
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$disabled) -RawPreviousValue $guest.Enabled -Detail "Compte Invité '$($guest.Name)' : Enabled=$($guest.Enabled)")
        }

        "BuiltinAdminHardened" {
            $users = @(Get-DiagTrameCachedLocalUsers -ProbeCache $ProbeCache)
            $adm = $users | Where-Object { $_.SID -and $_.SID.Value -like '*-500' } | Select-Object -First 1
            if ($null -eq $adm) {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Illisible" -Detail "Compte Administrateur (RID 500) non lisible en mode Standard.")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "Absent" -Detail "Compte RID 500 absent.")
            }
            $isDefaultName = ($adm.Name -ieq "Administrator" -or $adm.Name -ieq "Administrateur")
            $hardened = ((-not [bool]$adm.Enabled) -or (-not $isDefaultName))
            $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $hardened -ExpectedSpec ([string]$Rule.Expected)
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$hardened) -RawPreviousValue $adm.Enabled -Detail "Compte RID 500 '$($adm.Name)' : Enabled=$($adm.Enabled)")
        }

        "LocalAdminsCountMax" {
            $maxC = if ($Rule.Target.PSObject.Properties["MaxCount"] -and $Rule.Target.MaxCount) { [int]$Rule.Target.MaxCount } else { 3 }
            $groupName = "Administrators"
            try {
                $sid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
                $groupName = (($sid.Translate([System.Security.Principal.NTAccount]).Value) -split '\\')[-1]
            } catch { $null = $_ }
            $members = New-Object System.Collections.Generic.List[string]
            $readOk = $false
            try {
                foreach ($m in @(Get-LocalGroupMember -Name $groupName -ErrorAction Stop)) {
                    $members.Add([string]$m.Name)
                }
                $readOk = $true
            } catch {
                try {
                    $grp = [ADSI]"WinNT://./$groupName,group"
                    foreach ($ma in @($grp.Invoke("Members"))) {
                        $p = [string]$ma.GetType().InvokeMember("AdsPath", 'GetProperty', $null, $ma, $null)
                        if ($p -match 'WinNT://([^/]+)/([^/]+)$') { $members.Add("$($Matches[1])\$($Matches[2])") }
                    }
                    $readOk = $true
                } catch { $null = $_ }
            }
            if (-not $readOk) {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Illisible" -Detail "Groupe '$groupName' non lisible en mode Standard.")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Erreur" -Detail "Impossible d'énumérer le groupe '$groupName'.")
            }
            $cnt = $members.Count
            $ok  = Test-DiagTrameComplianceExpectedValue -ActualValue $cnt -ExpectedSpec ([string]$Rule.Expected)
            $preview = ($members.ToArray() | Select-Object -First 4) -join ", "
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$cnt) -RawPreviousValue $preview -Detail "$cnt membre(s) dans '$groupName' (seuil <= $maxC) : $preview")
        }

        "NetBiosDisabled" {
            $nbBase = "HKLM:\SYSTEM\CurrentControlSet\Services\NetBT\Parameters\Interfaces"
            if (-not (Test-Path -LiteralPath $nbBase -ErrorAction SilentlyContinue)) {
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "PASS" -ActualValue "true" -Detail "Clé NetBT absente (NetBIOS non actif).")
            }
            try {
                $ifaces = @(Get-ChildItem -LiteralPath $nbBase -ErrorAction Stop)
                $activeTotal = 0
                $nonDisabled = 0
                foreach ($ifk in $ifaces) {
                    $p = Get-ItemProperty -LiteralPath $ifk.PSPath -ErrorAction SilentlyContinue
                    if ($null -eq $p) { continue }
                    $hasIp = $false
                    if ($p.PSObject.Properties["NameServerList"] -and @($p.NameServerList).Count -gt 0) { $hasIp = $true }
                    if ($p.PSObject.Properties["NetbiosOptions"] -and $null -ne $p.NetbiosOptions) {
                        $opt = [int]$p.NetbiosOptions
                        $activeTotal++
                        if ($opt -ne 2) { $nonDisabled++ }
                    } elseif ($hasIp) {
                        $activeTotal++
                        $nonDisabled++
                    }
                }
                $allDisabled = ($nonDisabled -eq 0)
                $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $allDisabled -ExpectedSpec ([string]$Rule.Expected)
                $det = if ($allDisabled) {
                    "NetBIOS désactivé (NetbiosOptions=2) sur $activeTotal interface(s)."
                } else {
                    "$nonDisabled/$activeTotal interface(s) avec NetBIOS actif ou DHCP (NetbiosOptions != 2)."
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$allDisabled) -RawPreviousValue 0 -Detail $det)
            } catch {
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Illisible" -Detail "Lecture NetBT impossible : $($_.Exception.Message)")
            }
        }

        "PasswordMinLength" {
            $na = Get-DiagTrameCachedNetAccounts -ProbeCache $ProbeCache
            if ($null -eq $na -or $null -eq $na.MinPwLen) {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Accès refusé" -Detail "Politique mot de passe local (net accounts) non lisible en mode Standard.")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Inconnu" -RawPreviousValue 0 -Detail "Impossible de lire la longueur minimale de mot de passe ($($ProbeCache.NetAccountsErr)).")
            }
            $v = [int]$na.MinPwLen
            $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $v -ExpectedSpec ([string]$Rule.Expected)
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$v) -RawPreviousValue $v -Detail "Longueur minimale mot de passe = $v (attendu : $($Rule.Expected))")
        }

        "LockoutThreshold" {
            $na = Get-DiagTrameCachedNetAccounts -ProbeCache $ProbeCache
            if ($null -eq $na -or $null -eq $na.LockoutThreshold) {
                if (-not $ProbeCache.IsAdmin) {
                    return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Accès refusé" -Detail "Seuil de verrouillage (net accounts) non lisible en mode Standard.")
                }
                return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "FAIL" -ActualValue "Inconnu" -RawPreviousValue 0 -Detail "Impossible de lire le seuil de verrouillage ($($ProbeCache.NetAccountsErr)).")
            }
            $v = [int]$na.LockoutThreshold
            $ok = Test-DiagTrameComplianceExpectedValue -ActualValue $v -ExpectedSpec ([string]$Rule.Expected)
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status $(if ($ok) { "PASS" } else { "FAIL" }) -ActualValue ([string]$v) -RawPreviousValue $v -Detail "Seuil verrouillage de compte = $v (attendu : $($Rule.Expected))")
        }

        default {
            return (New-DiagTrameComplianceRuleOutcome -Rule $Rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Non supporté" -Detail "Politique locale '$policy' non reconnue.")
        }
    }
}

function Invoke-DiagTrameComplianceAudit {
    [CmdletBinding()]
    param(
        [string]$RulesPath = "",
        [string]$Domaine = "",
        [string]$Referentiel = "",
        [switch]$ForceReload,
        [switch]$SimulateStandardMode
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    [void](Import-DiagTrameComplianceScoring)

    $isAdmin = if ($SimulateStandardMode) { $false } else { Get-DiagTrameComplianceIsAdmin }
    $modeLbl = if ($isAdmin) { "Admin" } else { "Standard" }
    $resolvedPath = Resolve-DiagTrameComplianceRulesPath -RulesPath $RulesPath
    $rules = @(Get-DiagTrameComplianceRules -RulesPath $resolvedPath -Domaine $Domaine -Referentiel $Referentiel -ForceReload:$ForceReload)

    $probeCache = Get-DiagTrameComplianceSystemCache -IsAdmin $isAdmin
    $outcomes   = New-Object System.Collections.Generic.List[object]

    foreach ($rule in $rules) {
        try {
            $tt = [string]$rule.TestType
            $res = switch ($tt) {
                "Registry"    { Invoke-DiagTrameComplianceRegistryRule    -Rule $rule -ProbeCache $probeCache }
                "Service"     { Invoke-DiagTrameComplianceServiceRule     -Rule $rule -ProbeCache $probeCache }
                "Firewall"    { Invoke-DiagTrameComplianceFirewallRule    -Rule $rule -ProbeCache $probeCache }
                "BitLocker"   { Invoke-DiagTrameComplianceBitLockerRule   -Rule $rule -ProbeCache $probeCache }
                "Defender"    { Invoke-DiagTrameComplianceDefenderRule    -Rule $rule -ProbeCache $probeCache }
                "LocalPolicy" { Invoke-DiagTrameComplianceLocalPolicyRule -Rule $rule -ProbeCache $probeCache }
                default {
                    New-DiagTrameComplianceRuleOutcome -Rule $rule -Status "Non vérifiable (Mode Standard)" -ActualValue "Type inconnu" -Detail "TestType '$tt' non supporté."
                }
            }
            $outcomes.Add($res)
        } catch {
            $stFallback = if (-not $isAdmin) { "Non vérifiable (Mode Standard)" } else { "FAIL" }
            $outcomes.Add((New-DiagTrameComplianceRuleOutcome -Rule $rule -Status $stFallback -ActualValue "Erreur" -Detail "Exception contrôlée : $($_.Exception.Message)"))
        }
    }

    $resArr = $outcomes.ToArray()
    $scoreObj = if (Test-Path "Function:\Get-DiagTrameComplianceScore") {
        Get-DiagTrameComplianceScore -Results $resArr
    } else {
        [PSCustomObject]@{
            GlobalScore = 0; RawGlobalScore = 0; IsCapped = $false; CapActive = $false
            CapLimit = 100; CapLevel = "Aucun"; CapReason = ""; DomainScores = @{}; DomainList = @()
            TotalRules = $resArr.Count; EvaluatedCount = 0; PassCount = 0; FailCount = 0; UnverifiableCount = 0
            CriticalFailCount = 0; HighFailCount = 0; MediumFailCount = 0; LowFailCount = 0
            Summary = "Module Scoring indisponible."
        }
    }

    $sw.Stop()
    Write-DiagTrameComplianceLog -Level INFO -Message "Audit conformite ($modeLbl) termine en $($sw.ElapsedMilliseconds)ms : $($scoreObj.Summary)"

    return [PSCustomObject]@{
        Ok         = $true
        Computer   = $env:COMPUTERNAME
        Timestamp  = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Mode       = $modeLbl
        IsAdmin    = $isAdmin
        DurationMs = [int]$sw.ElapsedMilliseconds
        RulesPath  = $resolvedPath
        Results    = $resArr
        Score      = $scoreObj
        Summary    = $scoreObj.Summary
    }
}

function ConvertTo-DiagTrameRollbackStatement {
    param([Parameter(Mandatory = $true)]$RuleResult)

    $tpl = [string]$RuleResult.RollbackCmd
    if ([string]::IsNullOrWhiteSpace($tpl)) {
        return "Write-Output 'Aucune commande de rollback definie pour $($RuleResult.Id).'"
    }

    # Cas Registre : si la valeur etait absente avant remediation, la restaurer par suppression propre
    if ([string]$RuleResult.TestType -eq "Registry" -and [bool]$RuleResult.PreviousWasAbsent) {
        $regPath = if ($RuleResult.Target -and $RuleResult.Target.PSObject.Properties["Path"]) { ([string]$RuleResult.Target.Path).Replace("'", "''") } else { "" }
        $regName = if ($RuleResult.Target -and $RuleResult.Target.PSObject.Properties["Name"]) { ([string]$RuleResult.Target.Name).Replace("'", "''") } else { "" }
        if (-not [string]::IsNullOrWhiteSpace($regPath) -and (-not [string]::IsNullOrWhiteSpace($regName))) {
            return "if (Test-Path -LiteralPath '$regPath') { Remove-ItemProperty -LiteralPath '$regPath' -Name '$regName' -ErrorAction SilentlyContinue }"
        }
    }

    $prevVal = $RuleResult.RawPreviousValue
    $safePrev = ""
    if ($null -eq $prevVal -or [string]::IsNullOrWhiteSpace([string]$prevVal)) {
        $safePrev = switch ([string]$RuleResult.TestType) {
            "Service"     { "Manual" }
            "Firewall"    { '$false' }
            "Defender"    { "Disabled" }
            "LocalPolicy" { "0" }
            default       { "0" }
        }
    } else {
        $rawStr = ([string]$prevVal).Trim()
        if ($rawStr -match '^-?\d+$' -or $rawStr -in @('$true', '$false', 'Automatic', 'Manual', 'Disabled', 'Enabled', 'AuditMode')) {
            $safePrev = $rawStr
        } else {
            $safePrev = "'" + ($rawStr.Replace("'", "''")) + "'"
        }
    }

    return ($tpl -replace '\{\{PreviousValue\}\}', $safePrev)
}

function Export-DiagTrameRemediationBundle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$AuditResult,
        [string]$OutputRoot = "",
        [string[]]$Severities = @("Critique", "Elevee", "Moyenne", "Faible"),
        [string[]]$RuleIds = @()
    )

    if ($null -eq $AuditResult -or (-not $AuditResult.PSObject.Properties["Results"])) {
        return [PSCustomObject]@{ Ok = $false; BundleDir = ""; RemediatePath = ""; RollbackPath = ""; SnapshotPath = ""; RuleCount = 0; Error = "AuditResult invalide ou vide." }
    }

    $baseDir = $OutputRoot
    if ([string]::IsNullOrWhiteSpace($baseDir)) {
        if (-not [string]::IsNullOrWhiteSpace($script:ExportsRootDir)) {
            $baseDir = Join-Path -Path $script:ExportsRootDir -ChildPath "Compliance"
        } elseif (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
            $baseDir = Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "Exports") -ChildPath "Compliance"
        } elseif (-not [string]::IsNullOrWhiteSpace($script:DiagTrameComplianceModuleDir)) {
            $rootCand = Split-Path -Parent (Split-Path -Parent $script:DiagTrameComplianceModuleDir)
            $baseDir = Join-Path -Path (Join-Path -Path $rootCand -ChildPath "Exports") -ChildPath "Compliance"
        } else {
            $baseDir = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "DiagTrame_Compliance"
        }
    }

    $compSafe = (([string]$AuditResult.Computer) -replace '[^A-Za-z0-9_\-]', '_')
    if ([string]::IsNullOrWhiteSpace($compSafe)) { $compSafe = "POSTE" }
    $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $bundleDir = Join-Path -Path $baseDir -ChildPath ("Remediation_{0}_{1}" -f $compSafe, $stamp)

    $sevNorm = @($Severities | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() })
    $idNorm  = @($RuleIds | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim().ToUpperInvariant() })

    $failedRules = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($AuditResult.Results)) {
        if ([string]$r.Status -ine "FAIL") { continue }
        if ($idNorm.Count -gt 0 -and ($idNorm -notcontains ([string]$r.Id).ToUpperInvariant())) { continue }
        if ($sevNorm.Count -gt 0 -and ($sevNorm -notcontains ([string]$r.Severite).ToLowerInvariant())) { continue }
        $failedRules.Add($r)
    }

    try {
        if (-not (Test-Path -LiteralPath $bundleDir)) {
            New-Item -ItemType Directory -Path $bundleDir -Force | Out-Null
        }

        $remPath  = Join-Path -Path $bundleDir -ChildPath "Remediate-DiagTrame.ps1"
        $rbPath   = Join-Path -Path $bundleDir -ChildPath "Rollback-DiagTrame.ps1"
        $snapPath = Join-Path -Path $bundleDir -ChildPath "Audit-Snapshot.json"

        $scGlobal = if ($AuditResult.Score) { "$($AuditResult.Score.GlobalScore)/100" } else { "N/A" }
        $capInfo  = if ($AuditResult.Score -and $AuditResult.Score.CapActive) { [string]$AuditResult.Score.CapReason } else { "Aucun plafonnement actif" }

        # 1. Construction de Remediate-DiagTrame.ps1 (SupportsShouldProcess / -WhatIf)
        $remLines = New-Object System.Collections.Generic.List[string]
        $remLines.Add("# ==============================================================================")
        $remLines.Add("# DIAGTRAME ENTERPRISE v9.7 - SCRIPT DE REMEDIATION CONFORMITE CIS / ANSSI / MITRE")
        $remLines.Add("# ==============================================================================")
        $remLines.Add("# Poste source       : $($AuditResult.Computer)")
        $remLines.Add("# Horodatage audit   : $($AuditResult.Timestamp)")
        $remLines.Add("# Score constate     : $scGlobal ($capInfo)")
        $remLines.Add("# Regles a corriger  : $($failedRules.Count)")
        $remLines.Add("# SECURITE           : Supporte -WhatIf et -Confirm. JAMAIS execute automatiquement.")
        $remLines.Add("#                      Relire les commentaires d'impact metier avant execution.")
        $remLines.Add("# ==============================================================================")
        $remLines.Add("[CmdletBinding(SupportsShouldProcess = `$true, ConfirmImpact = 'High')]")
        $remLines.Add("param()")
        $remLines.Add("")
        $remLines.Add("`$ErrorActionPreference = 'Stop'")
        $remLines.Add("`$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)")
        $remLines.Add("if (-not `$isAdmin -and (-not `$WhatIfPreference)) {")
        $remLines.Add("    throw 'Ce script de remediation doit etre execute dans une console PowerShell Administrateur (ou avec -WhatIf pour simulation).'")
        $remLines.Add("}")
        $remLines.Add("")
        $remLines.Add("Write-Host '=== DiagTrame Remediation CIS/ANSSI/MITRE ($($failedRules.Count) regle(s)) ===' -ForegroundColor Cyan")
        $remLines.Add("")

        if ($failedRules.Count -eq 0) {
            $remLines.Add("Write-Host 'Aucune non-conformite a corriger dans cette selection.' -ForegroundColor Green")
        } else {
            foreach ($fr in $failedRules) {
                $safeTitle  = ([string]$fr.Titre).Replace("'", "''")
                $safeId     = ([string]$fr.Id).Replace("'", "''")
                $impactNote = if ([string]$fr.ImpactMetier -ieq "A verifier") {
                    "ATTENTION - Impact metier A VERIFIER avant application en production !"
                } else {
                    "Impact metier estime : $($fr.ImpactMetier)"
                }
                $remLines.Add("# ------------------------------------------------------------------------------")
                $remLines.Add("# [$($fr.Id)] $($fr.Titre)")
                $remLines.Add("# Domaine : $($fr.Domaine) | Referentiel : $($fr.Referentiel) | MITRE : $($fr.MitreId) | Severite : $($fr.Severite)")
                $remLines.Add("# $impactNote")
                $remLines.Add("# Valeur actuelle : $($fr.ActualValue) -> Attendu : $($fr.Expected)")
                $remLines.Add("# ------------------------------------------------------------------------------")
                $remLines.Add("if (`$PSCmdlet.ShouldProcess('$safeId - $safeTitle', 'Appliquer remediation ($($fr.Referentiel) / $($fr.MitreId))')) {")
                $remLines.Add("    try {")
                $remLines.Add("        $($fr.RemediationCmd)")
                $remLines.Add("        Write-Host '[OK] $safeId applique.' -ForegroundColor Green")
                $remLines.Add("    } catch {")
                $remLines.Add("        Write-Warning (`"[ECHEC] $safeId : `" + `$_.Exception.Message)")
                $remLines.Add("    }")
                $remLines.Add("}")
                $remLines.Add("")
            }
        }

        # 2. Construction de Rollback-DiagTrame.ps1 base sur les valeurs reelles capturees
        $rbLines = New-Object System.Collections.Generic.List[string]
        $rbLines.Add("# ==============================================================================")
        $rbLines.Add("# DIAGTRAME ENTERPRISE v9.7 - SCRIPT DE ROLLBACK (RESTAURATION VALEURS INITIALES)")
        $rbLines.Add("# ==============================================================================")
        $rbLines.Add("# Poste source       : $($AuditResult.Computer)")
        $rbLines.Add("# Horodatage capture : $($AuditResult.Timestamp)")
        $rbLines.Add("# Regles couvertes   : $($failedRules.Count)")
        $rbLines.Add("# SECURITE           : Supporte -WhatIf et -Confirm. Base sur les valeurs reelles")
        $rbLines.Add("#                      relevees avant toute modification.")
        $rbLines.Add("# ==============================================================================")
        $rbLines.Add("[CmdletBinding(SupportsShouldProcess = `$true, ConfirmImpact = 'High')]")
        $rbLines.Add("param()")
        $rbLines.Add("")
        $rbLines.Add("`$ErrorActionPreference = 'Stop'")
        $rbLines.Add("`$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)")
        $rbLines.Add("if (-not `$isAdmin -and (-not `$WhatIfPreference)) {")
        $rbLines.Add("    throw 'Ce script de rollback doit etre execute dans une console PowerShell Administrateur (ou avec -WhatIf pour simulation).'")
        $rbLines.Add("}")
        $rbLines.Add("")
        $rbLines.Add("Write-Host '=== DiagTrame Rollback CIS/ANSSI/MITRE ($($failedRules.Count) regle(s)) ===' -ForegroundColor Yellow")
        $rbLines.Add("")

        if ($failedRules.Count -eq 0) {
            $rbLines.Add("Write-Host 'Aucune restauration requise pour cette selection.' -ForegroundColor Green")
        } else {
            foreach ($fr in $failedRules) {
                $safeTitle = ([string]$fr.Titre).Replace("'", "''")
                $safeId    = ([string]$fr.Id).Replace("'", "''")
                $rbCmd     = ConvertTo-DiagTrameRollbackStatement -RuleResult $fr
                $rbLines.Add("# ------------------------------------------------------------------------------")
                $rbLines.Add("# [$($fr.Id)] Restauration : $($fr.Titre)")
                $rbLines.Add("# Valeur capturee avant modification : $($fr.ActualValue) (Absent=$($fr.PreviousWasAbsent))")
                $rbLines.Add("# ------------------------------------------------------------------------------")
                $rbLines.Add("if (`$PSCmdlet.ShouldProcess('$safeId - $safeTitle', 'Restaurer valeur initiale ($($fr.ActualValue))')) {")
                $rbLines.Add("    try {")
                $rbLines.Add("        $rbCmd")
                $rbLines.Add("        Write-Host '[ROLLBACK OK] $safeId restaure.' -ForegroundColor Yellow")
                $rbLines.Add("    } catch {")
                $rbLines.Add("        Write-Warning (`"[ROLLBACK ECHEC] $safeId : `" + `$_.Exception.Message)")
                $rbLines.Add("    }")
                $rbLines.Add("}")
                $rbLines.Add("")
            }
        }

        $utf8Bom   = New-Object System.Text.UTF8Encoding($true)
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($remPath, ($remLines -join "`r`n") + "`r`n", $utf8Bom)
        [System.IO.File]::WriteAllText($rbPath,  ($rbLines  -join "`r`n") + "`r`n", $utf8Bom)

        $snapPayload = [PSCustomObject]@{
            Computer   = $AuditResult.Computer
            Timestamp  = $AuditResult.Timestamp
            Mode       = $AuditResult.Mode
            Score      = $AuditResult.Score
            RuleCount  = $failedRules.Count
            FailedIds  = @($failedRules | ForEach-Object { [string]$_.Id })
        }
        [System.IO.File]::WriteAllText($snapPath, ($snapPayload | ConvertTo-Json -Depth 6), $utf8NoBom)

        Write-DiagTrameComplianceLog -Level INFO -Message "Bundle remediation/rollback exporte ($($failedRules.Count) regles) : $bundleDir"
        return [PSCustomObject]@{
            Ok            = $true
            BundleDir     = $bundleDir
            RemediatePath = $remPath
            RollbackPath  = $rbPath
            SnapshotPath  = $snapPath
            RuleCount     = $failedRules.Count
            Error         = ""
        }
    } catch {
        Write-DiagTrameComplianceLog -Level ERROR -Message "Export bundle remediation echoue : $($_.Exception.Message)"
        return [PSCustomObject]@{
            Ok            = $false
            BundleDir     = $bundleDir
            RemediatePath = ""
            RollbackPath  = ""
            SnapshotPath  = ""
            RuleCount     = 0
            Error         = $_.Exception.Message
        }
    }
}
