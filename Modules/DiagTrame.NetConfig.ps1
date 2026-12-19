# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Audit Configs Reseau (DiagTrame.NetConfig.ps1)
# ==============================================================================
# Audit LECTURE SEULE de fichiers de configuration texte d'equipements reseau :
#   Cisco IOS, HP/Aruba, FortiGate, pfSense (config.xml).
# Detection automatique du constructeur ou choix explicite (-Vendor).
# Les regles viennent de baselines JSON par role (_Sources\Baselines\*.json) :
#   switch_acces, switch_coeur, pare_feu (inspirees des CIS Benchmarks).
#
# Fonctions principales :
#   Get-DiagTrameNetVendor        : detecte le constructeur d'un texte de config
#   Get-DiagTrameNetBaseline      : charge et valide une baseline
#   Test-DiagTrameNetRule         : evalue UNE regle (fonction pure, testable)
#   Invoke-DiagTrameNetConfigAudit: audit complet -> rapport de derives structure
#
# Securite : chemins valides via DiagTrame.Validation.ps1, taille et extension
# bornees, expressions regulieres avec delai maximal, aucun secret recopie
# dans le rapport (seul le numero de ligne est indique).
# ==============================================================================

$script:DiagTrameNetModuleDir = if ($PSScriptRoot) { $PSScriptRoot } else { "" }
$script:DiagTrameNetMaxBytes  = 2MB
$script:DiagTrameNetExtensions = @(".txt", ".cfg", ".conf", ".config", ".xml", ".log", ".run", ".ios", "")
$script:DiagTrameNetSeverityWeight = @{ "Critique" = 10; "Haute" = 5; "Moyenne" = 3; "Basse" = 1 }
$script:DiagTrameNetSeverityOrder  = @{ "Critique" = 0; "Haute" = 1; "Moyenne" = 2; "Basse" = 3 }
$script:DiagTrameNetVendorKeys     = @{ "Cisco" = "cisco"; "HP" = "hp"; "FortiGate" = "fortigate"; "pfSense" = "pfsense" }

function Get-DiagTrameNetBaselineDir {
    if ($script:DiagTrameNetModuleDir) {
        $src = Split-Path -Parent $script:DiagTrameNetModuleDir
        return (Join-Path -Path $src -ChildPath "Baselines")
    }
    return ""
}

function New-DiagTrameNetReport {
    param([bool]$Ok, [string]$Err = "", [string]$File = "", [string]$Vendor = "", [string]$Role = "")
    return [PSCustomObject]@{
        Ok = $Ok; Error = $Err; File = $File; Vendor = $Vendor; VendorDetected = $false
        Role = $Role; BaselineVersion = ""; Date = (Get-Date).ToString("s")
        Verdict = if ($Ok) { "Conforme" } else { "Erreur" }
        Summary = [PSCustomObject]@{ Total = 0; Conformes = 0; NonConformes = 0; NonApplicables = 0; Indetermines = 0; Score = 0 }
        Findings = @()
    }
}

# ------------------------------------------------------------------------------
# 1. DETECTION DU CONSTRUCTEUR (scores par signatures)
# ------------------------------------------------------------------------------
function Get-DiagTrameNetVendor {
    param([string]$Text)
    $res = [PSCustomObject]@{ Vendor = "Inconnu"; Confidence = 0; Scores = @{ Cisco = 0; HP = 0; FortiGate = 0; pfSense = 0 } }
    if ([string]::IsNullOrWhiteSpace($Text)) { return $res }
    $sig = @{
        FortiGate = @(
            @('#config-version=FG', 5), @('(?m)^\s*config system global\b', 3),
            @('(?m)^\s*config firewall policy\b', 2), @('(?m)^\s*config system interface\b', 1))
        pfSense = @(
            @('<pfsense[\s>]', 5), @('<\?xml', 1), @('<filter>', 1), @('<webgui>', 1))
        Cisco = @(
            @('(?m)^\s*Building configuration', 3), @('(?m)^\s*service timestamps', 3),
            @('(?m)^\s*version\s+\d+\.\d', 2), @('(?m)^\s*line vty', 2),
            @('(?mi)^\s*interface\s+(GigabitEthernet|FastEthernet|TenGigabitEthernet|Vlan\d)', 2),
            @('(?m)^\s*hostname\s+[^"\s]+\s*$', 1), @('(?m)^\s*enable secret\b', 1))
        HP = @(
            @('(?m)^;\s*\S+\s+Configuration Editor', 5), @('(?m)^\s*hostname\s+"', 3),
            @('(?m)^\s*module\s+\d+\s+type\b', 3), @('(?i)ArubaOS|Aruba', 2),
            @('(?m)^\s*Running configuration:', 2), @('(?m)^\s*(snmpv3 enable|password manager|web-management)\b', 2),
            @('(?m)^\s*interface\s+\d+/\d+/\d+', 2))
    }
    foreach ($v in $sig.Keys) {
        $score = 0
        foreach ($s in $sig[$v]) {
            try {
                $rx = New-Object System.Text.RegularExpressions.Regex([string]$s[0], [System.Text.RegularExpressions.RegexOptions]::None, [TimeSpan]::FromSeconds(2))
                if ($rx.IsMatch($Text)) { $score += [int]$s[1] }
            } catch { continue }
        }
        $res.Scores[$v] = $score
    }
    $ranked = @($res.Scores.GetEnumerator() | Sort-Object -Property Value -Descending)
    $best = $ranked[0]; $second = $ranked[1]
    if ($best.Value -ge 3 -and $best.Value -gt $second.Value) {
        $res.Vendor = [string]$best.Key
        $res.Confidence = [int]$best.Value
    }
    return $res
}

# ------------------------------------------------------------------------------
# 2. BASELINES JSON
# ------------------------------------------------------------------------------
function Get-DiagTrameNetBaseline {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("switch_acces", "switch_coeur", "pare_feu")][string]$Role,
        [string]$BaselineDir = ""
    )
    $out = [PSCustomObject]@{ Ok = $false; Error = ""; Baseline = $null }
    if ([string]::IsNullOrWhiteSpace($BaselineDir)) { $BaselineDir = Get-DiagTrameNetBaselineDir }
    if ([string]::IsNullOrWhiteSpace($BaselineDir)) { $out.Error = "Dossier des baselines introuvable."; return $out }
    $file = Join-Path -Path $BaselineDir -ChildPath ($Role + ".json")
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { $out.Error = "Baseline introuvable : $file"; return $out }
    try {
        $bl = [System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch { $out.Error = "Baseline illisible (JSON invalide) : $($_.Exception.Message)"; return $out }
    if (-not $bl.regles -or @($bl.regles).Count -eq 0) { $out.Error = "Baseline vide."; return $out }
    $out.Ok = $true
    $out.Baseline = $bl
    return $out
}

# ------------------------------------------------------------------------------
# 3. EVALUATION D'UNE REGLE (fonction pure)
#    Retourne Status : Conforme | NonConforme | NonApplicable | Indetermine
# ------------------------------------------------------------------------------
function Test-DiagTrameNetRule {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)]$Rule,
        [Parameter(Mandatory = $true)][ValidateSet("Cisco", "HP", "FortiGate", "pfSense")][string]$Vendor
    )
    $key = $script:DiagTrameNetVendorKeys[$Vendor]
    $res = [PSCustomObject]@{
        Id = [string]$Rule.id; Categorie = [string]$Rule.categorie; Titre = [string]$Rule.titre
        Status = "NonApplicable"; Criticite = [string]$Rule.criticite
        Detail = "Controle non applicable a ce constructeur."; Recommandation = [string]$Rule.recommandation; Ligne = 0
    }
    $ctl = $null
    if ($Rule.controles -and $Rule.controles.PSObject.Properties[$key]) { $ctl = $Rule.controles.PSObject.Properties[$key].Value }
    if (-not $ctl) { $res.Recommandation = ""; return $res }

    $m = $null
    try {
        $rx = New-Object System.Text.RegularExpressions.Regex([string]$ctl.pattern, [System.Text.RegularExpressions.RegexOptions]::None, [TimeSpan]::FromSeconds(3))
        $m = $rx.Match($Text)
    } catch {
        $res.Status = "Indetermine"
        $res.Detail = "Expression invalide ou delai depasse : $($_.Exception.GetType().Name)"
        return $res
    }
    $line = 0
    if ($m.Success) { $line = ($Text.Substring(0, $m.Index).Split("`n")).Count }

    if ([string]$ctl.mode -eq "present") {
        if ($m.Success) { $res.Status = "Conforme"; $res.Detail = "Parametre requis present (ligne $line)."; $res.Ligne = $line; $res.Recommandation = "" }
        else { $res.Status = "NonConforme"; $res.Detail = "Parametre requis absent de la configuration." }
    } else {
        if ($m.Success) { $res.Status = "NonConforme"; $res.Detail = "Configuration non souhaitee detectee (ligne $line)."; $res.Ligne = $line }
        else { $res.Status = "Conforme"; $res.Detail = "Aucune configuration non souhaitee detectee."; $res.Recommandation = "" }
    }
    return $res
}

# ------------------------------------------------------------------------------
# 4. AUDIT COMPLET D'UN FICHIER
# ------------------------------------------------------------------------------
function Invoke-DiagTrameNetConfigAudit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][ValidateSet("switch_acces", "switch_coeur", "pare_feu")][string]$Role,
        [ValidateSet("Auto", "Cisco", "HP", "FortiGate", "pfSense")][string]$Vendor = "Auto",
        [string]$BaselineDir = ""
    )
    $rep = New-DiagTrameNetReport -Ok $false -Role $Role

    # Validation du chemin via DiagTrame.Validation.ps1
    if (-not (Test-Path "Function:\Get-DiagTrameValidatedPath")) {
        $valPath = if ($script:DiagTrameNetModuleDir) { Join-Path -Path $script:DiagTrameNetModuleDir -ChildPath "DiagTrame.Validation.ps1" } else { "" }
        if ($valPath -and (Test-Path -LiteralPath $valPath)) { . $valPath }
    }
    if (-not (Test-Path "Function:\Get-DiagTrameValidatedPath")) {
        $rep.Error = "Module DiagTrame.Validation.ps1 indisponible : audit refuse."
        return $rep
    }
    $vp = Get-DiagTrameValidatedPath -Path $Path -MustExist
    if (-not $vp.IsValid) { $rep.Error = "Chemin refuse : $($vp.Reason)"; return $rep }
    $file = $vp.Resolved
    $rep.File = $file
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { $rep.Error = "Le chemin n'est pas un fichier."; return $rep }
    $ext = [System.IO.Path]::GetExtension($file).ToLowerInvariant()
    if ($script:DiagTrameNetExtensions -notcontains $ext) { $rep.Error = "Extension '$ext' non autorisee (attendu : txt, cfg, conf, config, xml, log, run, ios)."; return $rep }
    $info = Get-Item -LiteralPath $file
    if ($info.Length -le 0) { $rep.Error = "Fichier vide."; return $rep }
    if ($info.Length -gt $script:DiagTrameNetMaxBytes) { $rep.Error = "Fichier trop volumineux (> 2 Mo)."; return $rep }

    $text = $null
    try { $text = [System.IO.File]::ReadAllText($file) } catch { $rep.Error = "Lecture impossible : $($_.Exception.Message)"; return $rep }
    if ($text.IndexOf([char]0) -ge 0) { $rep.Error = "Fichier binaire : une configuration texte est attendue."; return $rep }
    $text = $text.Replace("`r`n", "`n").Replace("`r", "`n")

    # Constructeur
    $vendorName = $Vendor
    if ($Vendor -eq "Auto") {
        $det = Get-DiagTrameNetVendor -Text $text
        if ($det.Vendor -eq "Inconnu") { $rep.Vendor = "Inconnu"; $rep.Error = "Constructeur non reconnu : preciser -Vendor (Cisco, HP, FortiGate, pfSense)."; return $rep }
        $vendorName = $det.Vendor
        $rep.VendorDetected = $true
    }
    $rep.Vendor = $vendorName

    # Baseline
    $bl = Get-DiagTrameNetBaseline -Role $Role -BaselineDir $BaselineDir
    if (-not $bl.Ok) { $rep.Error = $bl.Error; return $rep }
    $rep.BaselineVersion = [string]$bl.Baseline.version

    $findings = New-Object System.Collections.Generic.List[object]
    foreach ($rule in @($bl.Baseline.regles)) {
        $findings.Add((Test-DiagTrameNetRule -Text $text -Rule $rule -Vendor $vendorName))
    }
    $sorted = @($findings | Sort-Object -Property @{ Expression = { if ($_.Status -eq "NonConforme") { 0 } elseif ($_.Status -eq "Indetermine") { 1 } else { 2 } } }, @{ Expression = { $script:DiagTrameNetSeverityOrder[$_.Criticite] } }, Id)

    $applicable = @($sorted | Where-Object { $_.Status -eq "Conforme" -or $_.Status -eq "NonConforme" })
    $ok = @($sorted | Where-Object { $_.Status -eq "Conforme" })
    $bad = @($sorted | Where-Object { $_.Status -eq "NonConforme" })
    $wTotal = 0; $wOk = 0
    foreach ($f in $applicable) {
        $w = [int]$script:DiagTrameNetSeverityWeight[$f.Criticite]
        $wTotal += $w
        if ($f.Status -eq "Conforme") { $wOk += $w }
    }
    $rep.Summary.Total = $sorted.Count
    $rep.Summary.Conformes = $ok.Count
    $rep.Summary.NonConformes = $bad.Count
    $rep.Summary.NonApplicables = @($sorted | Where-Object { $_.Status -eq "NonApplicable" }).Count
    $rep.Summary.Indetermines = @($sorted | Where-Object { $_.Status -eq "Indetermine" }).Count
    $rep.Summary.Score = if ($wTotal -gt 0) { [math]::Round(($wOk * 100.0) / $wTotal, 1) } else { 0 }
    $rep.Findings = $sorted
    $rep.Verdict = if ($bad.Count -eq 0 -and $rep.Summary.Indetermines -eq 0) { "Conforme" } else { "NonConforme" }
    $rep.Ok = $true
    return $rep
}
