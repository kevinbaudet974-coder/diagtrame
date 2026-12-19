# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Scoring Avant / Apres (DiagTrame.Scoring.ps1)
# ==============================================================================
# Calcule le score global Avant / Apres intervention a partir des snapshots
# geres par DiagTrame.Clients.ps1 (reutilisation directe de Get-DiagTrameClientDelta,
# Invoke-DiagTrameClientDeltaAiSummary et New-DiagTrameClientDeltaHtmlBlock).
#
# Fonctions principales :
#   Get-DiagTrameSnapshotFromPath     : valide et charge un fichier snapshot JSON
#   Get-DiagTrameScoringVerdict       : calcule tendance et verdict lisible (pur)
#   New-DiagTrameScoringHtmlBlock     : genere le bloc HTML pret pour le rapport
#   Invoke-DiagTrameBeforeAfterScoring: scoring complet par client ou par fichiers
#
# Securite : validation systematique via DiagTrame.Validation.ps1 (nom client,
# chemins de snapshots, confinement optionnel) et encodage HTML des sorties.
# ==============================================================================

$script:DiagTrameScoringModuleDir = if ($PSScriptRoot) { $PSScriptRoot } else { "" }
$script:DiagTrameScoringMaxBytes  = 10MB

function Import-DiagTrameScoringDependencies {
    $missing = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path "Function:\Get-DiagTrameValidatedPath")) {
        $valPath = if ($script:DiagTrameScoringModuleDir) { Join-Path -Path $script:DiagTrameScoringModuleDir -ChildPath "DiagTrame.Validation.ps1" } else { "" }
        if ($valPath -and (Test-Path -LiteralPath $valPath -PathType Leaf)) {
            . $valPath
        } else {
            $missing.Add("DiagTrame.Validation.ps1")
        }
    }
    if (-not (Test-Path "Function:\Get-DiagTrameClientDelta")) {
        $cliPath = if ($script:DiagTrameScoringModuleDir) { Join-Path -Path $script:DiagTrameScoringModuleDir -ChildPath "DiagTrame.Clients.ps1" } else { "" }
        if ($cliPath -and (Test-Path -LiteralPath $cliPath -PathType Leaf)) {
            . $cliPath
        } else {
            $missing.Add("DiagTrame.Clients.ps1")
        }
    }
    return [PSCustomObject]@{
        Ok      = ($missing.Count -eq 0)
        Missing = $missing.ToArray()
    }
}

function New-DiagTrameScoringResult {
    param(
        [bool]$Ok = $false,
        [string]$ErrorMessage = "",
        [string]$ClientName = "",
        [string]$ClientSlug = ""
    )
    return [PSCustomObject]@{
        Ok                 = $Ok
        Error              = $ErrorMessage
        HasComparison      = $false
        ClientName         = $ClientName
        ClientSlug         = $ClientSlug
        SnapshotCount      = 0
        BeforeTimestamp    = ""
        AfterTimestamp     = ""
        BeforeSnapshotPath = ""
        AfterSnapshotPath  = ""
        ScoreInitial       = 0
        ScoreFinal         = 0
        DeltaPoints        = 0
        DeltaSign          = "0"
        AlertesResolues    = 0
        AlertesRestantes   = 0
        AlertesNouvelles   = 0
        CritiquesAvant     = 0
        CritiquesApres     = 0
        Tendance           = if ($Ok) { "Incomplet" } else { "Erreur" }
        Verdict            = if ($ErrorMessage) { $ErrorMessage } else { "" }
        ResolvedFindings   = @()
        RemainingFindings  = @()
        NewFindings        = @()
        HtmlBlock          = ""
        DeltaSource        = $null
    }
}

# ------------------------------------------------------------------------------
# 1. LECTURE VALIDEE D'UN FICHIER SNAPSHOT JSON
# ------------------------------------------------------------------------------
function Get-DiagTrameSnapshotFromPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$AllowedRoot = ""
    )
    $out = [PSCustomObject]@{ Ok = $false; Error = ""; FilePath = ""; Snapshot = $null }
    $deps = Import-DiagTrameScoringDependencies
    if (-not $deps.Ok) {
        $out.Error = "Dependance(s) introuvable(s) : $($deps.Missing -join ', ')."
        return $out
    }

    $vp = Get-DiagTrameValidatedPath -Path $Path -AllowedRoot $AllowedRoot -MustExist
    if (-not $vp.IsValid) {
        $out.Error = "Chemin de snapshot refuse : $($vp.Reason)"
        return $out
    }
    $full = $vp.Resolved
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) {
        $out.Error = "Le chemin de snapshot n'est pas un fichier : $full"
        return $out
    }
    $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
    if ($ext -ne ".json") {
        $out.Error = "Extension de snapshot non autorisee ('$ext', attendu '.json')."
        return $out
    }
    $info = Get-Item -LiteralPath $full
    if ($info.Length -le 0) {
        $out.Error = "Fichier snapshot vide."
        return $out
    }
    if ($info.Length -gt $script:DiagTrameScoringMaxBytes) {
        $out.Error = "Fichier snapshot trop volumineux (> 10 Mo)."
        return $out
    }

    $obj = $null
    try {
        $raw = [System.IO.File]::ReadAllText($full, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        $out.Error = "Snapshot JSON illisible : $($_.Exception.Message)"
        return $out
    }
    if ($null -eq $obj -or (-not $obj.PSObject.Properties["AverageScore"])) {
        $out.Error = "Structure de snapshot invalide (propriete AverageScore absente)."
        return $out
    }
    if (-not $obj.PSObject.Properties["Findings"] -or $null -eq $obj.Findings) {
        $obj | Add-Member -NotePropertyName Findings -NotePropertyValue @() -Force
    }
    if (-not $obj.PSObject.Properties["Timestamp"] -or [string]::IsNullOrWhiteSpace([string]$obj.Timestamp)) {
        $obj | Add-Member -NotePropertyName Timestamp -NotePropertyValue $info.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss") -Force
    }
    $obj | Add-Member -NotePropertyName FileName -NotePropertyValue $info.Name -Force
    $obj | Add-Member -NotePropertyName FilePath -NotePropertyValue $full -Force

    $out.Ok       = $true
    $out.FilePath = $full
    $out.Snapshot = $obj
    return $out
}

# ------------------------------------------------------------------------------
# 2. CALCUL DU VERDICT LISIBLE (fonction pure)
# ------------------------------------------------------------------------------
function Get-DiagTrameScoringVerdict {
    [CmdletBinding()]
    param(
        [int]$ScoreInitial = 0,
        [int]$ScoreFinal = 0,
        [int]$AlertesResolues = 0,
        [int]$AlertesRestantes = 0,
        [int]$AlertesNouvelles = 0,
        [bool]$HasComparison = $false,
        [int]$SnapshotCount = 0
    )
    $delta = $ScoreFinal - $ScoreInitial
    $sign  = if ($delta -gt 0) { "+$delta" } else { "$delta" }

    if (-not $HasComparison) {
        $msg = if ($SnapshotCount -le 0) {
            "Aucun snapshot disponible : comparaison Avant / Après impossible."
        } else {
            "Référence initiale uniquement ($ScoreInitial/100, $AlertesRestantes alerte(s)) : un second snapshot est requis pour mesurer l'évolution."
        }
        return [PSCustomObject]@{
            DeltaPoints = 0
            DeltaSign   = "0"
            Tendance    = "Incomplet"
            Verdict     = $msg
        }
    }

    $tendance = if ($delta -gt 0) { "Amelioration" } elseif ($delta -lt 0) { "Regression" } else { "Stable" }
    $verdict = if ($delta -ge 15) {
        "Amélioration nette ($ScoreInitial → $ScoreFinal/100, $sign pts) : $AlertesResolues alerte(s) résolue(s), $AlertesRestantes restante(s)."
    } elseif ($delta -gt 0) {
        "Amélioration constatée ($ScoreInitial → $ScoreFinal/100, $sign pts) : $AlertesResolues alerte(s) résolue(s), $AlertesRestantes restante(s)."
    } elseif ($delta -lt 0) {
        "Régression détectée ($ScoreInitial → $ScoreFinal/100, $sign pts) : $AlertesNouvelles nouvelle(s) alerte(s), $AlertesRestantes restante(s)."
    } else {
        "Niveau de sécurité stable ($ScoreFinal/100, 0 pt) : $AlertesResolues alerte(s) résolue(s), $AlertesRestantes restante(s)."
    }

    return [PSCustomObject]@{
        DeltaPoints = $delta
        DeltaSign   = $sign
        Tendance    = $tendance
        Verdict     = $verdict
    }
}

# ------------------------------------------------------------------------------
# 3. GENERATION DU BLOC HTML POUR RAPPORT CLIENT
#    Reutilise New-DiagTrameClientDeltaHtmlBlock quand une comparaison existe.
# ------------------------------------------------------------------------------
function New-DiagTrameScoringHtmlBlock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$ScoringResult,
        [string]$AiSummaryText = "",
        [string]$AiSummarySource = ""
    )
    if ($null -eq $ScoringResult -or (-not $ScoringResult.Ok)) { return "" }

    if ($ScoringResult.HasComparison -and $ScoringResult.DeltaSource -and (Test-Path "Function:\New-DiagTrameClientDeltaHtmlBlock")) {
        $sumText = $AiSummaryText
        $sumSrc  = $AiSummarySource
        if ([string]::IsNullOrWhiteSpace($sumText)) {
            $sumText = [string]$ScoringResult.Verdict
            $sumSrc  = "Local"
        }
        return (New-DiagTrameClientDeltaHtmlBlock -DeltaData $ScoringResult.DeltaSource -AiSummaryText $sumText -AiSummarySource $sumSrc)
    }

    $encClient  = [System.Net.WebUtility]::HtmlEncode([string]$ScoringResult.ClientName)
    $encVerdict = [System.Net.WebUtility]::HtmlEncode([string]$ScoringResult.Verdict)
    $scoreBadge = if ($ScoringResult.SnapshotCount -gt 0) {
        "<span class='badge warn' style='font-size:1em;padding:6px 12px;border-radius:18px'>Référence : $($ScoringResult.ScoreInitial)/100</span>"
    } else {
        "<span class='badge warn' style='font-size:1em;padding:6px 12px;border-radius:18px'>En attente de snapshot</span>"
    }
    $dateLine = if (-not [string]::IsNullOrWhiteSpace([string]$ScoringResult.BeforeTimestamp)) {
        $encTs = [System.Net.WebUtility]::HtmlEncode([string]$ScoringResult.BeforeTimestamp)
        "<div style='font-size:.88em;color:#475569;margin-top:3px'><strong>Relevé initial :</strong> $encTs ($($ScoringResult.AlertesRestantes) alerte(s))</div>"
    } else {
        "<div style='font-size:.88em;color:#475569;margin-top:3px'>Aucun relevé archivé dans ce dossier client.</div>"
    }

    return @"
<h2>Comparatif Avant / Après — Dossier Client : $encClient</h2>
<div style="background:#fffbeb;border:1px solid #d97706;border-left:5px solid #d97706;border-radius:8px;padding:16px;margin-top:10px">
  <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px">
    <div>
      <div style="font-size:1.05em;font-weight:700;color:#0f2942">Suivi du score de sécurité</div>
      $dateLine
    </div>
    <div>$scoreBadge</div>
  </div>
  <p style="margin:10px 0 0 0;padding:10px 12px;background:#ffffff;border:1px solid #dbe4ee;border-radius:6px"><strong>Statut :</strong> $encVerdict</p>
</div>
"@
}

function ConvertTo-DiagTrameDeltaFromSnapshots {
    param(
        [Parameter(Mandatory = $true)]$BeforeSnap,
        [Parameter(Mandatory = $true)]$AfterSnap,
        [string]$ClientName = "",
        [string]$ClientSlug = ""
    )
    $scBefore  = [int]$BeforeSnap.AverageScore
    $scAfter   = [int]$AfterSnap.AverageScore
    $scDelta   = $scAfter - $scBefore
    $deltaSign = if ($scDelta -gt 0) { "+$scDelta" } else { "$scDelta" }
    $trend     = if ($scDelta -gt 0) { "Amelioration" } elseif ($scDelta -lt 0) { "Degradation" } else { "Stable" }

    $beforeMap = @{}
    foreach ($bf in @($BeforeSnap.Findings)) {
        $k = if ($bf.PSObject.Properties["Key"] -and $bf.Key) { [string]$bf.Key } else { "$($bf.HostName)|$($bf.Code)" }
        if (-not $beforeMap.ContainsKey($k)) { $beforeMap[$k] = $bf }
    }
    $afterMap = @{}
    foreach ($af in @($AfterSnap.Findings)) {
        $k = if ($af.PSObject.Properties["Key"] -and $af.Key) { [string]$af.Key } else { "$($af.HostName)|$($af.Code)" }
        if (-not $afterMap.ContainsKey($k)) { $afterMap[$k] = $af }
    }

    $resolved  = New-Object System.Collections.Generic.List[object]
    $remaining = New-Object System.Collections.Generic.List[object]
    $newFinds  = New-Object System.Collections.Generic.List[object]
    foreach ($k in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($k)) { $resolved.Add($beforeMap[$k]) }
    }
    foreach ($k in $afterMap.Keys) {
        $remaining.Add($afterMap[$k])
        if (-not $beforeMap.ContainsKey($k)) { $newFinds.Add($afterMap[$k]) }
    }

    return [PSCustomObject]@{
        ClientSlug        = $ClientSlug
        ClientName        = $ClientName
        HasComparison     = $true
        SnapshotCount     = 2
        BeforeSnapshot    = $BeforeSnap
        AfterSnapshot     = $AfterSnap
        ScoreBefore       = $scBefore
        ScoreAfter        = $scAfter
        ScoreDelta        = $scDelta
        ScoreDeltaSign    = $deltaSign
        Trend             = $trend
        DeltaBadgeText    = "$scBefore → $scAfter ($deltaSign pts)"
        ResolvedFindings  = $resolved.ToArray()
        RemainingFindings = $remaining.ToArray()
        NewFindings       = $newFinds.ToArray()
        SummaryText       = "Client $ClientName (2 snapshots) : score $scBefore -> $scAfter/100 ($deltaSign pts) | $($resolved.Count) faille(s) resolue(s) | $($remaining.Count) faille(s) restante(s)."
    }
}

# ------------------------------------------------------------------------------
# 4. POINT D'ENTREE PRINCIPAL : SCORING AVANT / APRES
# ------------------------------------------------------------------------------
function Invoke-DiagTrameBeforeAfterScoring {
    [CmdletBinding(DefaultParameterSetName = "ByClient")]
    param(
        [Parameter(ParameterSetName = "ByClient", Mandatory = $true)]
        [Parameter(ParameterSetName = "BySnapshotPaths", Mandatory = $false)]
        [string]$ClientName = "",

        [Parameter(ParameterSetName = "ByClient")]
        [string]$ClientsRootOverride = "",

        [Parameter(ParameterSetName = "BySnapshotPaths", Mandatory = $true)]
        [string]$BeforeSnapshotPath,

        [Parameter(ParameterSetName = "BySnapshotPaths", Mandatory = $true)]
        [string]$AfterSnapshotPath,

        [Parameter(ParameterSetName = "BySnapshotPaths")]
        [string]$AllowedRoot = "",

        [switch]$IncludeLocalSummary
    )

    $deps = Import-DiagTrameScoringDependencies
    if (-not $deps.Ok) {
        return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Dependance(s) introuvable(s) : $($deps.Missing -join ', ').")
    }

    $delta = $null

    if ($PSCmdlet.ParameterSetName -eq "ByClient") {
        $vCli = Get-DiagTrameValidatedClientName -ClientName $ClientName
        if (-not $vCli.IsValid) {
            return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Nom client invalide : $($vCli.Reason)")
        }
        $resolvedRoot = ""
        if (-not [string]::IsNullOrWhiteSpace($ClientsRootOverride)) {
            $vRoot = Get-DiagTrameValidatedPath -Path $ClientsRootOverride -MustExist
            if (-not $vRoot.IsValid) {
                return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Dossier Clients invalide : $($vRoot.Reason)")
            }
            $resolvedRoot = $vRoot.Resolved
        }
        $delta = Get-DiagTrameClientDelta -ClientName $vCli.Clean -ClientsRootOverride $resolvedRoot
    } else {
        $rBefore = Get-DiagTrameSnapshotFromPath -Path $BeforeSnapshotPath -AllowedRoot $AllowedRoot
        if (-not $rBefore.Ok) {
            return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Snapshot Avant invalide : $($rBefore.Error)")
        }
        $rAfter = Get-DiagTrameSnapshotFromPath -Path $AfterSnapshotPath -AllowedRoot $AllowedRoot
        if (-not $rAfter.Ok) {
            return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Snapshot Apres invalide : $($rAfter.Error)")
        }

        $dispName = $ClientName
        if (-not [string]::IsNullOrWhiteSpace($dispName)) {
            $vCli = Get-DiagTrameValidatedClientName -ClientName $dispName
            if (-not $vCli.IsValid) {
                return (New-DiagTrameScoringResult -Ok $false -ErrorMessage "Nom client invalide : $($vCli.Reason)")
            }
            $dispName = $vCli.Clean
        } elseif ($rAfter.Snapshot.PSObject.Properties["ClientName"] -and (-not [string]::IsNullOrWhiteSpace([string]$rAfter.Snapshot.ClientName))) {
            $dispName = [string]$rAfter.Snapshot.ClientName
        } elseif ($rBefore.Snapshot.PSObject.Properties["ClientName"] -and (-not [string]::IsNullOrWhiteSpace([string]$rBefore.Snapshot.ClientName))) {
            $dispName = [string]$rBefore.Snapshot.ClientName
        } else {
            $dispName = "Intervention_Locale"
        }
        $slug = ConvertTo-DiagTrameClientSlug -ClientName $dispName
        $delta = ConvertTo-DiagTrameDeltaFromSnapshots -BeforeSnap $rBefore.Snapshot -AfterSnap $rAfter.Snapshot -ClientName $dispName -ClientSlug $slug
    }

    $resArr = @($delta.ResolvedFindings)
    $remArr = @($delta.RemainingFindings)
    $newArr = @($delta.NewFindings)

    $verdictObj = Get-DiagTrameScoringVerdict `
        -ScoreInitial ([int]$delta.ScoreBefore) `
        -ScoreFinal ([int]$delta.ScoreAfter) `
        -AlertesResolues $resArr.Count `
        -AlertesRestantes $remArr.Count `
        -AlertesNouvelles $newArr.Count `
        -HasComparison ([bool]$delta.HasComparison) `
        -SnapshotCount ([int]$delta.SnapshotCount)

    $critBefore = if ($delta.BeforeSnapshot -and $delta.BeforeSnapshot.PSObject.Properties["Findings"]) {
        @($delta.BeforeSnapshot.Findings | Where-Object { $_.Severity -eq "CRITIQUE" }).Count
    } else { 0 }
    $critAfter = if ($delta.AfterSnapshot -and $delta.AfterSnapshot.PSObject.Properties["Findings"]) {
        @($delta.AfterSnapshot.Findings | Where-Object { $_.Severity -eq "CRITIQUE" }).Count
    } else { 0 }

    $out = New-DiagTrameScoringResult -Ok $true -ClientName ([string]$delta.ClientName) -ClientSlug ([string]$delta.ClientSlug)
    $out.HasComparison      = [bool]$delta.HasComparison
    $out.SnapshotCount      = [int]$delta.SnapshotCount
    $out.BeforeTimestamp    = if ($delta.BeforeSnapshot -and $delta.BeforeSnapshot.PSObject.Properties["Timestamp"]) { [string]$delta.BeforeSnapshot.Timestamp } else { "" }
    $out.AfterTimestamp     = if ($delta.AfterSnapshot -and $delta.AfterSnapshot.PSObject.Properties["Timestamp"]) { [string]$delta.AfterSnapshot.Timestamp } else { "" }
    $out.BeforeSnapshotPath = if ($delta.BeforeSnapshot -and $delta.BeforeSnapshot.PSObject.Properties["FilePath"]) { [string]$delta.BeforeSnapshot.FilePath } else { "" }
    $out.AfterSnapshotPath  = if ($delta.AfterSnapshot -and $delta.AfterSnapshot.PSObject.Properties["FilePath"]) { [string]$delta.AfterSnapshot.FilePath } else { "" }
    $out.ScoreInitial       = [int]$delta.ScoreBefore
    $out.ScoreFinal         = [int]$delta.ScoreAfter
    $out.DeltaPoints        = [int]$verdictObj.DeltaPoints
    $out.DeltaSign          = [string]$verdictObj.DeltaSign
    $out.AlertesResolues    = $resArr.Count
    $out.AlertesRestantes   = $remArr.Count
    $out.AlertesNouvelles   = $newArr.Count
    $out.CritiquesAvant     = $critBefore
    $out.CritiquesApres     = $critAfter
    $out.Tendance           = [string]$verdictObj.Tendance
    $out.Verdict            = [string]$verdictObj.Verdict
    $out.ResolvedFindings   = $resArr
    $out.RemainingFindings  = $remArr
    $out.NewFindings        = $newArr
    $out.DeltaSource        = $delta

    $summaryTxt = ""
    $summarySrc = ""
    if ($IncludeLocalSummary -and $out.HasComparison -and (Test-Path "Function:\Invoke-DiagTrameClientDeltaAiSummary")) {
        $ai = Invoke-DiagTrameClientDeltaAiSummary -DeltaData $delta
        if ($ai -and $ai.Ok) {
            $summaryTxt = [string]$ai.Summary
            $summarySrc = [string]$ai.Source
        }
    }
    $out.HtmlBlock = New-DiagTrameScoringHtmlBlock -ScoringResult $out -AiSummaryText $summaryTxt -AiSummarySource $summarySrc
    return $out
}

# ------------------------------------------------------------------------------
# 5. SCORING PONDERE CONFORMITE CIS / ANSSI / MITRE AVEC PLAFONNEMENT CRITIQUE
#    Fonction pure (0 dependance WPF, 0 appel systeme) :
#      - Calcule un score par domaine (Poste, Reseau, Identite, Resilience) [0-100]
#      - Exclut les controles "Non verifiable (Mode Standard)" du denominateur
#      - Calcule un score global pondere par domaine
#      - Plafonne automatiquement a 45/100 si >= 1 controle Critique FAIL
#        et a 65/100 si >= 2 controles Elevee FAIL
# ------------------------------------------------------------------------------
function ConvertTo-DiagTrameComplianceKey {
    param([string]$Text = "")
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    try {
        $formD = $Text.Normalize([System.Text.NormalizationForm]::FormD)
        $sb = New-Object System.Text.StringBuilder($formD.Length)
        foreach ($ch in $formD.ToCharArray()) {
            if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
                [void]$sb.Append($ch)
            }
        }
        return ($sb.ToString().ToLowerInvariant() -replace '\s+', ' ').Trim()
    } catch {
        return ($Text.ToLowerInvariant() -replace '\s+', ' ').Trim()
    }
}

function Get-DiagTrameComplianceScore {
    [CmdletBinding()]
    param(
        [object[]]$Results = @(),
        [int]$CriticalCapLimit = 45,
        [int]$HighCapLimit = 65,
        [int]$HighCapMinFailures = 2,
        [object[]]$Tier0Paths = @(),
        [int]$Tier0CapLimit = 35
    )

    $domainOrder = @("Poste", "Reseau", "Identite", "Resilience")
    $domainWeights = [ordered]@{
        "Poste"      = 0.25
        "Reseau"     = 0.25
        "Identite"   = 0.30
        "Resilience" = 0.20
    }
    $severityWeights = @{
        "critique" = 4
        "elevee"   = 3
        "moyenne"  = 2
        "faible"   = 1
    }

    $domainBuckets = [ordered]@{}
    foreach ($dName in $domainOrder) {
        $domainBuckets[$dName] = [PSCustomObject]@{
            Domaine           = $dName
            Weight            = [double]$domainWeights[$dName]
            TotalCount        = 0
            EvaluatedCount    = 0
            PassCount         = 0
            FailCount         = 0
            UnverifiableCount = 0
            CriticalFailCount = 0
            HighFailCount     = 0
            PassWeight        = 0
            TotalWeight       = 0
            Score             = $null
            DisplayScore      = "N/A"
        }
    }

    $totalRules      = 0
    $evaluatedTotal  = 0
    $passTotal       = 0
    $failTotal       = 0
    $unverifTotal    = 0
    $critFailTotal   = 0
    $highFailTotal   = 0
    $medFailTotal    = 0
    $lowFailTotal    = 0
    $critFailedIds   = New-Object System.Collections.Generic.List[string]
    $highFailedIds   = New-Object System.Collections.Generic.List[string]
    $tier0DirectIds  = New-Object System.Collections.Generic.List[string]

    foreach ($t0 in @($Tier0Paths)) {
        if ($null -eq $t0) { continue }
        $isDir = if ($t0.PSObject.Properties["IsDirect"]) { [bool]$t0.IsDirect } else { $true }
        if ($isDir) {
            $t0Disp = if ($t0.PSObject.Properties["PathDisplay"] -and $t0.PathDisplay) { [string]$t0.PathDisplay } elseif ($t0.PSObject.Properties["Id"] -and $t0.Id) { [string]$t0.Id } else { "Tier0-Direct" }
            if ($tier0DirectIds -notcontains $t0Disp) { $tier0DirectIds.Add($t0Disp) }
        }
    }

    foreach ($item in @($Results)) {
        if ($null -eq $item) { continue }
        $totalRules++

        $rawDom = if ($item.PSObject.Properties["Domaine"] -and $item.Domaine) { [string]$item.Domaine } else { "Poste" }
        $domKey = switch (ConvertTo-DiagTrameComplianceKey -Text $rawDom) {
            "poste"      { "Poste" }
            "reseau"     { "Reseau" }
            "identite"   { "Identite" }
            "resilience" { "Resilience" }
            default      { "Poste" }
        }
        $bucket = $domainBuckets[$domKey]
        $bucket.TotalCount++

        $rawSev = if ($item.PSObject.Properties["Severite"] -and $item.Severite) { [string]$item.Severite } else { "Moyenne" }
        $sevKey = ConvertTo-DiagTrameComplianceKey -Text $rawSev
        $sevW   = if ($severityWeights.ContainsKey($sevKey)) { [int]$severityWeights[$sevKey] } else { 2 }

        $rawSt  = if ($item.PSObject.Properties["Status"] -and $item.Status) { [string]$item.Status } else { "Inconnu" }
        $stKey  = ConvertTo-DiagTrameComplianceKey -Text $rawSt
        $ruleId = if ($item.PSObject.Properties["Id"] -and $item.Id) { [string]$item.Id } else { "RULE-$totalRules" }

        if ($stKey -eq "pass" -or $stKey -eq "conforme") {
            $bucket.EvaluatedCount++
            $bucket.PassCount++
            $bucket.PassWeight  += $sevW
            $bucket.TotalWeight += $sevW
            $evaluatedTotal++
            $passTotal++
        } elseif ($stKey -eq "fail" -or $stKey -eq "nonconforme" -or $stKey -eq "non conforme") {
            $bucket.EvaluatedCount++
            $bucket.FailCount++
            $bucket.TotalWeight += $sevW
            $evaluatedTotal++
            $failTotal++
            switch ($sevKey) {
                "critique" {
                    $bucket.CriticalFailCount++
                    $critFailTotal++
                    $critFailedIds.Add($ruleId)
                }
                "elevee" {
                    $bucket.HighFailCount++
                    $highFailTotal++
                    $highFailedIds.Add($ruleId)
                }
                "moyenne" { $medFailTotal++ }
                "faible"  { $lowFailTotal++ }
            }
            if ($item.PSObject.Properties["IsTier0Path"] -and [bool]$item.IsTier0Path) {
                $t0Lbl = if ($item.PSObject.Properties["Titre"] -and $item.Titre) { [string]$item.Titre } else { $ruleId }
                if ($tier0DirectIds.Count -eq 0 -or ($tier0DirectIds -notcontains $t0Lbl -and (-not ($tier0DirectIds | Where-Object { $t0Lbl.Contains($_) })))) {
                    $tier0DirectIds.Add($t0Lbl)
                }
            }
        } else {
            # Non verifiable (Mode Standard) / Inconnu / NA : exclu du denominateur
            $bucket.UnverifiableCount++
            $unverifTotal++
        }
    }

    $weightedSum = 0.0
    $activeWeightSum = 0.0
    $domainList = New-Object System.Collections.Generic.List[object]
    foreach ($dName in $domainOrder) {
        $b = $domainBuckets[$dName]
        if ($b.TotalWeight -gt 0) {
            $sc = [int][Math]::Round((([double]$b.PassWeight / [double]$b.TotalWeight) * 100.0))
            if ($sc -lt 0) { $sc = 0 }
            if ($sc -gt 100) { $sc = 100 }
            $b.Score        = $sc
            $b.DisplayScore = "$sc/100"
            $weightedSum     += ([double]$sc * $b.Weight)
            $activeWeightSum += $b.Weight
        }
        $domainList.Add($b)
    }

    $rawGlobalScore = if ($activeWeightSum -gt 0.0) {
        $g = [int][Math]::Round($weightedSum / $activeWeightSum)
        [Math]::Max(0, [Math]::Min(100, $g))
    } else {
        0
    }

    $globalScore    = $rawGlobalScore
    $capActive      = $false
    $tier0CapActive = $false
    $isCapped       = $false
    $capLimit       = 100
    $capLevel       = "Aucun"
    $capReason      = ""
    $tier0PathCount = $tier0DirectIds.Count

    if ($tier0PathCount -ge 1) {
        $capActive      = $true
        $tier0CapActive = $true
        $capLimit       = $Tier0CapLimit
        $capLevel       = "Tier0Critique"
        $globalScore    = [Math]::Min($rawGlobalScore, $Tier0CapLimit)
        $isCapped       = ($rawGlobalScore -gt $Tier0CapLimit)
        if ($domainBuckets.Contains("Identite") -and $null -ne $domainBuckets["Identite"].Score) {
            $idCapped = [Math]::Min([int]$domainBuckets["Identite"].Score, $Tier0CapLimit)
            $domainBuckets["Identite"].Score        = $idCapped
            $domainBuckets["Identite"].DisplayScore = "$idCapped/100"
        }
        $previewT0 = ($tier0DirectIds.ToArray() | Select-Object -First 2) -join " ; "
        if ($tier0DirectIds.Count -gt 2) { $previewT0 += " (+$($tier0DirectIds.Count - 2))" }
        $capReason = "Plafonnement Tier 0 ($Tier0CapLimit/100) : $tier0PathCount chemin(s) direct(s) vers le Tier 0 ($previewT0)."
    } elseif ($critFailTotal -ge 1) {
        $capActive   = $true
        $capLimit    = $CriticalCapLimit
        $capLevel    = "Critique"
        $globalScore = [Math]::Min($rawGlobalScore, $CriticalCapLimit)
        $isCapped    = ($rawGlobalScore -gt $CriticalCapLimit)
        $previewIds  = ($critFailedIds.ToArray() | Select-Object -First 4) -join ", "
        if ($critFailedIds.Count -gt 4) { $previewIds += " (+$($critFailedIds.Count - 4))" }
        $capReason = "Plafonnement critique ($CriticalCapLimit/100) : $critFailTotal contrôle(s) Critique(s) en échec ($previewIds)."
    } elseif ($highFailTotal -ge $HighCapMinFailures) {
        $capActive   = $true
        $capLimit    = $HighCapLimit
        $capLevel    = "Elevee"
        $globalScore = [Math]::Min($rawGlobalScore, $HighCapLimit)
        $isCapped    = ($rawGlobalScore -gt $HighCapLimit)
        $previewIds  = ($highFailedIds.ToArray() | Select-Object -First 4) -join ", "
        if ($highFailedIds.Count -gt 4) { $previewIds += " (+$($highFailedIds.Count - 4))" }
        $capReason = "Plafonnement élevé ($HighCapLimit/100) : $highFailTotal contrôles de sévérité Élevée en échec (>= $HighCapMinFailures : $previewIds)."
    }

    $summary = "Conformité globale : $globalScore/100"
    if ($isCapped) {
        $summary += " (brut $rawGlobalScore/100, plafonné à $capLimit/100)"
    }
    $summary += " | $passTotal PASS, $failTotal FAIL ($critFailTotal crit., $highFailTotal él.), $unverifTotal non vérifiable(s)."

    return [PSCustomObject]@{
        GlobalScore       = $globalScore
        RawGlobalScore    = $rawGlobalScore
        IsCapped          = $isCapped
        CapActive         = $capActive
        Tier0CapActive    = $tier0CapActive
        Tier0PathCount    = $tier0PathCount
        CapLimit          = $capLimit
        CapLevel          = $capLevel
        CapReason         = $capReason
        DomainScores      = $domainBuckets
        DomainList        = $domainList.ToArray()
        TotalRules        = $totalRules
        EvaluatedCount    = $evaluatedTotal
        PassCount         = $passTotal
        FailCount         = $failTotal
        UnverifiableCount = $unverifTotal
        CriticalFailCount = $critFailTotal
        HighFailCount     = $highFailTotal
        MediumFailCount   = $medFailTotal
        LowFailCount      = $lowFailTotal
        CriticalFailedIds = $critFailedIds.ToArray()
        HighFailedIds     = $highFailedIds.ToArray()
        Tier0DirectPaths  = $tier0DirectIds.ToArray()
        Summary           = $summary
    }
}

function Get-DiagTrameAdAuditScore {
    [CmdletBinding()]
    param(
        [object[]]$Findings = @(),
        [object[]]$Tier0Paths = @(),
        [int]$Tier0CapLimit = 35
    )

    return (Get-DiagTrameComplianceScore -Results $Findings -Tier0Paths $Tier0Paths -Tier0CapLimit $Tier0CapLimit)
}
