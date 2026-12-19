# ==============================================================================
# DIAGTRAME ENTERPRISE — Generation des Rapports Pro HTML & TXT (v10.0)
# Fichier : _Sources\Modules\DiagTrame.Report.ps1
# ==============================================================================
# Extrait de Trousse-Diag-GUI.ps1 : assemblage HTML/TXT, integration du bloc
# DiagTrame.Scoring.ps1, sauvegarde dans Rapports\ et archivage dossier client.
# ==============================================================================

if (-not (Test-Path "Function:\ConvertTo-HtmlSafe")) {
    function ConvertTo-HtmlSafe {
        param([string]$Text)
        if ([string]::IsNullOrEmpty($Text)) { return "" }
        return [System.Net.WebUtility]::HtmlEncode($Text)
    }
}

if (-not (Test-Path "Function:\Write-Utf8BomFile")) {
    function Write-Utf8BomFile {
        param([string]$Path, [string]$Content = "", [System.Collections.Generic.IEnumerable[string]]$Lines = $null)
        $enc = New-Object System.Text.UTF8Encoding($true)
        if ($null -ne $Lines) {
            [System.IO.File]::WriteAllLines($Path, $Lines, $enc)
        } else {
            [System.IO.File]::WriteAllText($Path, $Content, $enc)
        }
    }
}

function Get-DiagTrameSha256Hex {
    param([string]$Text = "")
    $sha = $null
    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        $hash  = $sha.ComputeHash($bytes)
        return ([System.BitConverter]::ToString($hash) -replace '-', '').ToUpperInvariant()
    } finally {
        if ($null -ne $sha) { try { $sha.Dispose() } catch {} }
    }
}

function New-DiagTrameNistCsf2ExecutiveBlock {
    [CmdletBinding()]
    param(
        $ComplianceAuditData = $null,
        $AdAuditData = $null,
        $LanInventoryData = $null,
        $EventHuntData = $null,
        [string]$ExecutiveAiSummary = "",
        [string]$ExecutiveAiSource = "",
        [int]$GlobalHealthScore = 100,
        [string]$ClientName = "Intervention_Locale"
    )

    # Normalisation des 4 sources (v9.7 Conformite, v9.8 AD/Tier 0, v9.9 LAN reconcilie & Chasse Sigma)
    $compScore   = if ($null -ne $ComplianceAuditData -and $ComplianceAuditData.PSObject.Properties["Score"] -and $null -ne $ComplianceAuditData.Score) { $ComplianceAuditData.Score } else { $null }
    $adTier0Cnt  = if ($null -ne $AdAuditData -and $AdAuditData.PSObject.Properties["Tier0Paths"]) { @($AdAuditData.Tier0Paths).Count } else { 0 }
    $adScore     = if ($null -ne $AdAuditData -and $AdAuditData.PSObject.Properties["Score"] -and $null -ne $AdAuditData.Score) { $AdAuditData.Score } else { $null }
    $lanObj      = $null
    if ($null -ne $LanInventoryData) {
        if ($LanInventoryData.PSObject.Properties["UniqueCount"]) {
            $lanObj = $LanInventoryData
        } elseif ($LanInventoryData.PSObject.Properties["ReconciledInventory"] -and $null -ne $LanInventoryData.ReconciledInventory) {
            $lanObj = $LanInventoryData.ReconciledInventory
        } elseif ($LanInventoryData.PSObject.Properties["Hosts"] -and (Test-Path "Function:\Merge-DiagTrameLanInventory")) {
            $lanObj = Merge-DiagTrameLanInventory -Hosts @($LanInventoryData.Hosts)
        }
    }
    $sigmaDets   = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["Detections"]) { @($EventHuntData.Detections) } else { @() }
    $sigmaCrit   = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["CriticalCount"]) { [int]$EventHuntData.CriticalCount } else { 0 }
    $sigmaHigh   = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["HighCount"]) { [int]$EventHuntData.HighCount } else { 0 }
    $sigmaUnv    = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["UnverifiableLogs"]) { @($EventHuntData.UnverifiableLogs) } else { @() }

    # Plan d'action priorise : Quick Wins (< 1 h) vs Chantiers moyen terme
    $quickWins  = New-Object System.Collections.Generic.List[string]
    $mediumTerm = New-Object System.Collections.Generic.List[string]

    if ($adTier0Cnt -gt 0) {
        $t0First = [string](@($AdAuditData.Tier0Paths | Select-Object -First 1 | ForEach-Object { $_.PathDisplay }) -join "")
        $quickWins.Add("Révoquer immédiatement les $adTier0Cnt chemin(s) ACL critique(s) vers le Tier 0 (ex. $t0First).")
        $mediumTerm.Add("Mettre en place le modèle de Tiering AD (ANSSI) et la revue trimestrielle des ACL AdminSDHolder / Domain Admins.")
    }
    if ($null -ne $AdAuditData -and (-not $AdAuditData.Skipped) -and $AdAuditData.PSObject.Properties["Findings"]) {
        foreach ($af in @($AdAuditData.Findings | Where-Object { $_.Status -eq "FAIL" })) {
            if ($af.Id -in @("AD-HYG-03", "AD-KERB-02", "AD-DEL-01", "AD-RES-01")) {
                $quickWins.Add("[$($af.Id)] $($af.Titre) — $($af.Recommendation)")
            } elseif ($af.Id -in @("AD-KERB-01", "AD-HYG-04", "AD-RES-02", "AD-ADCS-01", "AD-DEL-02")) {
                $mediumTerm.Add("[$($af.Id)] $($af.Titre) — $($af.Recommendation)")
            }
        }
    }
    if ($sigmaDets.Count -gt 0) {
        foreach ($sd in @($sigmaDets | Select-Object -First 3)) {
            $quickWins.Add("[Sigma $($sd.Id) / $($sd.MitreId)] $($sd.Titre) ($($sd.MatchCount) év.) — $($sd.Recommandation)")
        }
        $mediumTerm.Add("Centraliser les journaux Sécurité, PowerShell 4104 et Système vers un collecteur WEF/SIEM avec rétention >= 90 jours.")
    }
    if ($null -ne $lanObj -and $lanObj.ExposedHostsCount -gt 0) {
        $cp = $lanObj.CriticalPortsSummary
        if ($cp -and $cp["23"] -gt 0)   { $quickWins.Add("Désactiver immédiatement le protocole Telnet en clair (port 23) sur $($cp['23']) équipement(s) LAN.") }
        if ($cp -and $cp["3389"] -gt 0) { $quickWins.Add("Restreindre l'accès RDP (port 3389) détecté sur $($cp['3389']) hôte(s) (NLA + pare-feu / VPN).") }
        if ($cp -and $cp["445"] -gt 0)  { $mediumTerm.Add("Segmenter les flux SMB (port 445 exposé sur $($cp['445']) hôte(s)) et imposer la signature SMB.") }
    }
    if ($null -ne $compScore -and $compScore.FailCount -gt 0) {
        if ($compScore.CriticalFailCount -gt 0) {
            $quickWins.Add("Corriger les $($compScore.CriticalFailCount) non-conformité(s) Critique(s) CIS/ANSSI via Remediate-DiagTrame.ps1 (-WhatIf).")
        }
        $mediumTerm.Add("Déployer par lots les corrections CIS L1 / ANSSI BP-028 ($($compScore.FailCount) écarts) avec plan de retour arrière Rollback-DiagTrame.ps1.")
    }
    if ($quickWins.Count -eq 0) {
        $quickWins.Add("Aucune urgence critique immédiate relevée sur le périmètre audité ; valider les mises à jour de sécurité mensuelles.")
    }
    if ($mediumTerm.Count -eq 0) {
        $mediumTerm.Add("Planifier un audit récurrent trimestriel (Conformité CIS/ANSSI, inventaire LAN réconcilié, chasse .evtx) pour maintenir le niveau.")
    }

    # Construction des 6 fonctions NIST CSF 2.0 (Gouverner, Identifier, Proteger, Detecter, Repondre, Recuperer)
    $gvStatus = if ($adTier0Cnt -gt 0 -or ($null -ne $compScore -and $compScore.CapActive)) { "ALERTE" } else { "OK" }
    $gvDetail = if ($null -ne $compScore) {
        "Score conformité CIS/ANSSI : $($compScore.GlobalScore)/100" + $(if ($compScore.IsCapped) { " (brut $($compScore.RawGlobalScore)/100, plafonné <= $($compScore.CapLimit)/100)" } else { "" }) + " • $($compScore.PassCount) PASS / $($compScore.FailCount) FAIL."
    } else {
        "Score santé poste : $GlobalHealthScore/100 • Gouvernance d'intervention tracée (Client : $ClientName)."
    }
    if ($null -ne $adScore) { $gvDetail += " | Audit AD ($($AdAuditData.Mode)) : Identité $($AdAuditData.IdentityScore)/100." }

    $idStatus = if ($null -ne $lanObj -and $lanObj.ExposedHostsCount -gt 0) { "ALERTE" } else { "OK" }
    $idDetail = if ($null -ne $lanObj) {
        "Inventaire LAN réconcilié anti-doublons : $($lanObj.UniqueCount) hôte(s) unique(s) ($($lanObj.DuplicatesMerged) doublon(s) fusionné(s) sur $($lanObj.RawCount) brut(s)) • $($lanObj.ExposedHostsCount) hôte(s) avec port(s) critique(s) (445/3389/22/23/5985)."
    } else {
        "Actif local inventorié (aucun scan LAN multi-hôtes joint à cette session)."
    }

    $prStatus = if ($adTier0Cnt -gt 0 -or ($null -ne $compScore -and $compScore.CriticalFailCount -gt 0)) { "CRITIQUE" } elseif (($null -ne $adScore -and $adScore.FailCount -gt 0) -or ($null -ne $compScore -and $compScore.FailCount -gt 0)) { "ALERTE" } else { "OK" }
    $prParts  = New-Object System.Collections.Generic.List[string]
    if ($null -ne $AdAuditData -and (-not $AdAuditData.Skipped)) {
        $prParts.Add("Tier 0 ACL : $adTier0Cnt chemin(s) d'escalade détecté(s)")
        $prParts.Add("Hygiène AD/Kerberos : $($adScore.FailCount) constat(s) en échec")
    } elseif ($null -ne $AdAuditData -and $AdAuditData.Skipped) {
        $prParts.Add("Audit AD : poste hors-domaine (Workgroup)")
    }
    if ($null -ne $compScore) { $prParts.Add("Durcissement CIS/ANSSI : $($compScore.CriticalFailCount) crit., $($compScore.HighFailCount) él.") }
    $prDetail = if ($prParts.Count -gt 0) { $prParts -join " | " } else { "Contrôles de protection locaux (pare-feu, sécurité poste) évalués." }

    $deStatus = if ($sigmaCrit -gt 0) { "CRITIQUE" } elseif ($sigmaHigh -gt 0 -or $sigmaDets.Count -gt 0) { "ALERTE" } else { "OK" }
    $deDetail = if ($null -ne $EventHuntData) {
        "Chasse Sigma .evtx ($($EventHuntData.Mode), $($EventHuntData.RulesLoaded) règles, $($EventHuntData.EventsScanned) év.) : $($sigmaDets.Count) détection(s) ($sigmaCrit crit., $sigmaHigh él.)" + $(if ($sigmaUnv.Count -gt 0) { " • Non vérifiable (Mode Standard) : $($sigmaUnv -join ', ')" } else { "" }) + "."
    } else {
        "Journaux d'événements locaux collectés (chasse Sigma .evtx non exécutée sur cette session)."
    }

    $rsStatus = if ($adTier0Cnt -gt 0 -or $sigmaCrit -gt 0) { "ALERTE" } else { "OK" }
    $rsDetail = "$($quickWins.Count) action(s) immédiate(s) Quick Win (< 1 h) identifiée(s) ; remédiations générées exclusivement en mode revue préalable (-WhatIf, zéro exécution aveugle)."

    $rcStatus = "OK"
    $rcParts  = New-Object System.Collections.Generic.List[string]
    if ($null -ne $AdAuditData -and (-not $AdAuditData.Skipped) -and $AdAuditData.PSObject.Properties["Dataset"] -and $null -ne $AdAuditData.Dataset) {
        $rbLbl = if ($AdAuditData.Dataset.RecycleBinEnabled) { "Corbeille AD active" } else { $rcStatus = "ALERTE"; "Corbeille AD inactive" }
        $krbLbl = if ($AdAuditData.Dataset.KrbtgtAgeDays -gt 180) { $rcStatus = "ALERTE"; "KRBTGT âgé ($($AdAuditData.Dataset.KrbtgtAgeDays) j)" } elseif ($AdAuditData.Dataset.KrbtgtAgeDays -ge 0) { "KRBTGT OK ($($AdAuditData.Dataset.KrbtgtAgeDays) j)" } else { "KRBTGT N/V" }
        $rcParts.Add("$rbLbl • $krbLbl")
    }
    $rcParts.Add("Plan de retour arrière Rollback-DiagTrame.ps1 + empreinte SHA-256 d'intégrité du rapport.")
    $rcDetail = $rcParts -join " | "

    $nistFunctions = @(
        [PSCustomObject]@{ Code = "GV"; Nom = "Gouverner"; Statut = $gvStatus; Detail = $gvDetail }
        [PSCustomObject]@{ Code = "ID"; Nom = "Identifier"; Statut = $idStatus; Detail = $idDetail }
        [PSCustomObject]@{ Code = "PR"; Nom = "Protéger";  Statut = $prStatus; Detail = $prDetail }
        [PSCustomObject]@{ Code = "DE"; Nom = "Détecter";  Statut = $deStatus; Detail = $deDetail }
        [PSCustomObject]@{ Code = "RS"; Nom = "Répondre";  Statut = $rsStatus; Detail = $rsDetail }
        [PSCustomObject]@{ Code = "RC"; Nom = "Récupérer"; Statut = $rcStatus; Detail = $rcDetail }
    )

    # JSON structure non sensible destine a la synthese dirigeant Qwen (jamais de mots de passe ni de logs bruts)
    $sanitizedPayload = [ordered]@{
        globalHealthScore  = $GlobalHealthScore
        compliance         = if ($null -ne $compScore) { [ordered]@{ score = $compScore.GlobalScore; raw = $compScore.RawGlobalScore; capped = $compScore.IsCapped; criticalFails = $compScore.CriticalFailCount; highFails = $compScore.HighFailCount; totalFails = $compScore.FailCount } } else { $null }
        activeDirectory    = if ($null -ne $AdAuditData -and (-not $AdAuditData.Skipped)) { [ordered]@{ mode = $AdAuditData.Mode; identityScore = $AdAuditData.IdentityScore; tier0PathsCount = $adTier0Cnt; tier0Capped = $AdAuditData.Tier0CapActive; failedControlIds = @($AdAuditData.Findings | Where-Object { $_.Status -eq "FAIL" } | ForEach-Object { $_.Id }) } } else { [ordered]@{ mode = "WorkgroupOuNonExecute" } }
        lanInventory       = if ($null -ne $lanObj) { [ordered]@{ uniqueHosts = $lanObj.UniqueCount; duplicatesMerged = $lanObj.DuplicatesMerged; exposedHosts = $lanObj.ExposedHostsCount; criticalPorts = $lanObj.CriticalPortsSummary } } else { $null }
        sigmaEventHunt     = if ($null -ne $EventHuntData) { [ordered]@{ rulesLoaded = $EventHuntData.RulesLoaded; detectionsCount = $sigmaDets.Count; critical = $sigmaCrit; high = $sigmaHigh; detectedRuleIds = @($sigmaDets | ForEach-Object { "$($_.Id):$($_.MitreId)" }); unverifiableLogsCount = $sigmaUnv.Count } } else { $null }
        nistSummary        = @($nistFunctions | ForEach-Object { [ordered]@{ code = $_.Code; fonction = $_.Nom; statut = $_.Statut } })
    }
    $structuredJson = ($sanitizedPayload | ConvertTo-Json -Depth 5 -Compress)

    # Rendu HTML
    $sbHtml = New-Object System.Text.StringBuilder
    [void]$sbHtml.AppendLine('<h2>Bilan Dirigeant PME — Référentiel NIST CSF 2.0 (Consolidation v9.7 / v9.8 / v9.9)</h2>')

    if (-not [string]::IsNullOrWhiteSpace($ExecutiveAiSummary)) {
        $srcLbl = if (-not [string]::IsNullOrWhiteSpace($ExecutiveAiSource)) { $ExecutiveAiSource } else { "Synthèse Dirigeant" }
        [void]$sbHtml.AppendLine("<div class='notes-box' style='border-left-color:#7c3aed;background:#f5f3ff'><strong>Synthèse Dirigeant PME ($(ConvertTo-HtmlSafe $srcLbl)) :</strong><br>$(ConvertTo-HtmlSafe $ExecutiveAiSummary)</div>")
    }

    [void]$sbHtml.AppendLine('<table><thead><tr><th style="width:18%">Fonction NIST CSF 2.0</th><th style="width:12%">Statut</th><th>Constats consolidés (Conformité, AD Tier 0, LAN &amp; Sigma)</th></tr></thead><tbody>')
    foreach ($nf in $nistFunctions) {
        $bCls = switch ($nf.Statut) { "OK" { "ok" } "CRITIQUE" { "fail" } default { "warn" } }
        [void]$sbHtml.AppendLine("<tr><td><strong>$($nf.Code) — $(ConvertTo-HtmlSafe $nf.Nom)</strong></td><td><span class='badge $bCls'>$($nf.Statut)</span></td><td>$(ConvertTo-HtmlSafe $nf.Detail)</td></tr>")
    }
    [void]$sbHtml.AppendLine('</tbody></table>')

    # Plan d'action priorise (Quick Wins < 1h vs Chantiers moyen terme)
    [void]$sbHtml.AppendLine('<table><thead><tr><th style="width:50%">Plan d&#39;action — Quick Wins (&lt; 1 h)</th><th style="width:50%">Plan d&#39;action — Chantiers moyen terme</th></tr></thead><tbody><tr><td><ul>')
    foreach ($qw in $quickWins) { [void]$sbHtml.AppendLine("<li>$(ConvertTo-HtmlSafe $qw)</li>") }
    [void]$sbHtml.AppendLine('</ul></td><td><ul>')
    foreach ($mt in $mediumTerm) { [void]$sbHtml.AppendLine("<li>$(ConvertTo-HtmlSafe $mt)</li>") }
    [void]$sbHtml.AppendLine('</ul></td></tr></tbody></table>')

    # Sections detaillees consolidees des lots si presents
    if ($null -ne $lanObj -and $lanObj.UniqueCount -gt 0) {
        [void]$sbHtml.AppendLine("<h3>Inventaire LAN Réconcilié Anti-Doublons ($($lanObj.UniqueCount) hôtes uniques, $($lanObj.DuplicatesMerged) doublons fusionnés)</h3>")
        [void]$sbHtml.AppendLine('<table><thead><tr><th>Hôte / Nom</th><th>IP(s)</th><th>MAC principale</th><th>Fabricant</th><th>Surface exposée</th></tr></thead><tbody>')
        foreach ($lh in @($lanObj.Hosts | Select-Object -First 30)) {
            $ipsTxt = (@($lh.AllIPs) -join ", ")
            [void]$sbHtml.AppendLine("<tr><td>$(ConvertTo-HtmlSafe $lh.Nom)</td><td><code>$(ConvertTo-HtmlSafe $ipsTxt)</code></td><td><code>$(ConvertTo-HtmlSafe $lh.PrimaryMac)</code></td><td>$(ConvertTo-HtmlSafe $lh.Vendor)</td><td>$(ConvertTo-HtmlSafe $lh.ExposedSurfaceSummary)</td></tr>")
        }
        [void]$sbHtml.AppendLine('</tbody></table>')
    }

    if ($sigmaDets.Count -gt 0) {
        [void]$sbHtml.AppendLine("<h3>Détections Chasse Sigma .evtx ($($sigmaDets.Count) alerte(s))</h3>")
        [void]$sbHtml.AppendLine('<table><thead><tr><th>Règle</th><th>Gravité</th><th>MITRE</th><th>Journal / EventID</th><th>Occurrences &amp; Recommandation</th></tr></thead><tbody>')
        foreach ($sd in $sigmaDets) {
            $sCls = if ($sd.Severite -match '(?i)critique') { "fail" } else { "warn" }
            [void]$sbHtml.AppendLine("<tr><td><strong>$(ConvertTo-HtmlSafe $sd.Id)</strong> — $(ConvertTo-HtmlSafe $sd.Titre)</td><td><span class='badge $sCls'>$(ConvertTo-HtmlSafe $sd.Severite)</span></td><td><code>$(ConvertTo-HtmlSafe $sd.MitreId)</code></td><td>$(ConvertTo-HtmlSafe $sd.LogName) ($($sd.EventId))</td><td><strong>$($sd.MatchCount) év.</strong> ($($sd.LastSeen)) — $(ConvertTo-HtmlSafe $sd.Recommandation)</td></tr>")
        }
        [void]$sbHtml.AppendLine('</tbody></table>')
    }

    # Rendu TXT
    $txtLines = New-Object System.Collections.Generic.List[string]
    $txtLines.Add("")
    $txtLines.Add("[NIST CSF 2.0] BILAN DIRIGEANT PME (CONSOLIDATION v9.7 / v9.8 / v9.9)")
    if (-not [string]::IsNullOrWhiteSpace($ExecutiveAiSummary)) {
        $txtLines.Add("  Synthese Dirigeant ($ExecutiveAiSource) : $ExecutiveAiSummary")
    }
    foreach ($nf in $nistFunctions) {
        $txtLines.Add("  [$($nf.Statut)] $($nf.Code) - $($nf.Nom) : $($nf.Detail)")
    }
    $txtLines.Add("  -- Quick Wins (< 1 h) --")
    foreach ($qw in $quickWins) { $txtLines.Add("    * $qw") }
    $txtLines.Add("  -- Chantiers moyen terme --")
    foreach ($mt in $mediumTerm) { $txtLines.Add("    * $mt") }

    return [PSCustomObject]@{
        NistFunctions         = $nistFunctions
        QuickWins             = $quickWins.ToArray()
        MediumTermActions     = $mediumTerm.ToArray()
        StructuredSummaryJson = $structuredJson
        HtmlBlock             = $sbHtml.ToString()
        TxtLines              = $txtLines.ToArray()
    }
}

function Invoke-DiagTrameExecutivePmeAiSummary {
    [CmdletBinding()]
    param(
        $ComplianceAuditData = $null,
        $AdAuditData = $null,
        $LanInventoryData = $null,
        $EventHuntData = $null,
        [int]$GlobalHealthScore = 100,
        [string]$ClientName = "Intervention_Locale",
        [switch]$AllowLiveAi,
        [int]$Port = 0,
        [string]$Url = "",
        [string]$Model = "",
        [int]$TimeoutMs = 15000
    )

    $nistCtx = New-DiagTrameNistCsf2ExecutiveBlock `
        -ComplianceAuditData $ComplianceAuditData `
        -AdAuditData $AdAuditData `
        -LanInventoryData $LanInventoryData `
        -EventHuntData $EventHuntData `
        -GlobalHealthScore $GlobalHealthScore `
        -ClientName $ClientName

    $jsonPayload = $nistCtx.StructuredSummaryJson

    # Tentative IA Qwen locale uniquement sur le resume structure JSON (jamais de donnees brutes sensibles)
    if ($AllowLiveAi -and (Test-Path "Function:\Invoke-DiagTrameAiGatewaySafe")) {
        try {
            $sysPrompt = "Tu es un DSI/RSSI senior s'adressant au dirigeant d'une PME en français clair, direct et sans jargon excessif. En 1 paragraphe de 4 à 6 phrases maximum, croise les failles clés du JSON fourni (Conformité, AD Tier 0, surface LAN, alertes Sigma) pour expliquer le risque métier concret et les 2 priorités immédiates."
            $usrPrompt = "Rédige la synthèse dirigeant PME à partir uniquement de ce résumé structuré d'anomalies (aucune donnée brute) :`n$jsonPayload"
            $aiRes = Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -TaskType "summary" -MaxTokens 200 -Temperature 0.15 -Port $Port -Url $Url -Model $Model -TimeoutMs $TimeoutMs
            if ($null -ne $aiRes -and $aiRes.Ok -and (-not [string]::IsNullOrWhiteSpace([string]$aiRes.RawContent))) {
                $cleanTxt = ([string]$aiRes.RawContent -replace '<think>[\s\S]*?</think>', '' -replace '\s+', ' ').Trim()
                if ($cleanTxt.Length -ge 40) {
                    return [PSCustomObject]@{
                        Ok                    = $true
                        Source                = "IA Qwen (locale)"
                        UsedLiveAi            = $true
                        Summary               = $cleanTxt
                        StructuredSummaryJson = $jsonPayload
                    }
                }
            }
        } catch {}
    }

    # Repli deterministe propre et vulgarise (zero blocage si l'IA locale est eteinte)
    $parts = New-Object System.Collections.Generic.List[string]
    $adT0  = if ($null -ne $AdAuditData -and $AdAuditData.PSObject.Properties["Tier0Paths"]) { @($AdAuditData.Tier0Paths).Count } else { 0 }
    $sigC  = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["CriticalCount"]) { [int]$EventHuntData.CriticalCount } else { 0 }
    $sigT  = if ($null -ne $EventHuntData -and $EventHuntData.PSObject.Properties["Detections"]) { @($EventHuntData.Detections).Count } else { 0 }
    $lanEx = if ($null -ne $LanInventoryData -and $LanInventoryData.PSObject.Properties["ExposedHostsCount"]) { [int]$LanInventoryData.ExposedHostsCount } else { 0 }
    $cFail = if ($null -ne $ComplianceAuditData -and $ComplianceAuditData.PSObject.Properties["Score"] -and $null -ne $ComplianceAuditData.Score) { [int]$ComplianceAuditData.Score.CriticalFailCount } else { 0 }

    if ($adT0 -gt 0 -and ($lanEx -gt 0 -or $sigC -gt 0)) {
        $parts.Add("Exposition critique croisée détectée : $adT0 chemin(s) d'escalade directe vers le cœur Active Directory (Tier 0) coexistent avec une exposition opérationnelle active ($lanEx hôte(s) LAN exposé(s), $sigC alerte(s) Sigma critique(s)), ce qui expose la PME à une compromission rapide de l'ensemble du système d'information.")
    } elseif ($adT0 -gt 0) {
        $parts.Add("Un risque majeur sur l'annuaire Active Directory a été identifié ($adT0 chemin(s) d'escalade vers le Tier 0), justifiant le plafonnement automatique du score de maturité jusqu'à révocation des droits ACL concernés.")
    } elseif ($sigC -gt 0) {
        $parts.Add("La chasse dans les journaux Windows a relevé $sigC indicateur(s) critique(s) sur $sigT détection(s) Sigma, nécessitant une vérification immédiate des postes concernés afin d'écarter toute activité malveillante ou ransomware.")
    } elseif ($cFail -gt 0 -or $lanEx -gt 0) {
        $parts.Add("Le socle informatique présente $cFail non-conformité(s) critique(s) CIS/ANSSI et $lanEx équipement(s) exposant des ports d'administration sur le réseau local, créant une surface d'attaque évitable par durcissement rapide.")
    } else {
        $parts.Add("Le niveau global de sécurité évalué est maîtrisé (score santé $GlobalHealthScore/100) sans chemin critique Tier 0 ni alerte Sigma majeure détectée sur le périmètre audité.")
    }

    if ($nistCtx.QuickWins.Count -gt 0) {
        $parts.Add("Priorité immédiate (< 1 h) : $($nistCtx.QuickWins[0])")
    }
    if ($nistCtx.MediumTermActions.Count -gt 0) {
        $parts.Add("À moyen terme, la trajectoire recommandée selon NIST CSF 2.0 consiste à engager : $($nistCtx.MediumTermActions[0])")
    }

    return [PSCustomObject]@{
        Ok                    = $true
        Source                = "Synthèse déterministe (IA locale hors-ligne)"
        UsedLiveAi            = $false
        Summary               = ($parts -join " ")
        StructuredSummaryJson = $jsonPayload
    }
}

function Export-RapportCompletBackend {
    param(
        [string]$BaseDir,
        [string]$CheminDb,
        [string]$NotesTech = "",
        $Checklist = $null,
        $SnapshotAvant = $null,
        $SnapshotApres = $null,
        $IntegrityData = $null,
        $FleetAuditData = $null,
        $OfflineAnalysisData = $null,
        $AiDualReportData = $null,
        [string]$RecipientMode = "Complet",
        $RepairsApplied = @(),
        $Topo3DCaptureData = $null,
        [string]$ClientName = "Intervention_Locale",
        $ClientDeltaData = $null,
        [string]$ClientDeltaAiSummary = "",
        [string]$ClientDeltaAiSource = "",
        $PcArch3DCaptureData = $null,
        $CachedDiagnosticData = $null,
        $ComplianceAuditData = $null,
        $AdAuditData = $null,
        $LanInventoryData = $null,
        $EventHuntData = $null,
        [string]$ExecutiveAiSummary = "",
        [string]$ExecutiveAiSource = "",
        [switch]$SkipTracert,
        [switch]$SkipLiveProbes
    )
    $dossier = Join-Path -Path $BaseDir -ChildPath "Rapports"
    if (-not (Test-Path -LiteralPath $dossier)) {
        try {
            New-Item -Path $dossier -ItemType Directory -Force | Out-Null
        } catch {
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level ERROR -Module "Report" -Message "Creation dossier Rapports echouee ($dossier) : $($_.Exception.Message)"
            }
            throw
        }
    }

    $nowStr    = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $usedCache = ($null -ne $CachedDiagnosticData) -and (
        ($CachedDiagnosticData.PSObject.Properties["Net"] -and $null -ne $CachedDiagnosticData.Net) -or
        ($CachedDiagnosticData.PSObject.Properties["Sys"] -and $null -ne $CachedDiagnosticData.Sys)
    )
    $useLive = (-not $usedCache) -and (-not $SkipLiveProbes) -and (Test-Path "Function:\Get-DiagnosticReseauData")

    $defaultNet = [PSCustomObject]@{ PasserelleDetectee = ""; Tests = @([PSCustomObject]@{ Nom = "Connectivite"; Statut = "OK"; Detail = "Mode autonome" }); Tracert = @() }
    $defaultSec = [PSCustomObject]@{ PareFeu = @([PSCustomObject]@{ Nom = "Pare-feu"; Statut = "OK"; Detail = "Actif" }); Partages = @(); LecteursReseau = @() }
    $defaultSvcs = @([PSCustomObject]@{ Nom = "EventLog"; Role = "Journalisation"; Statut = "OK"; Etat = "Running"; ModeDemarrage = "Auto" })
    $defaultSys = [PSCustomObject]@{
        NomPC = $env:COMPUTERNAME; EnDomaine = $false; Domaine = "WORKGROUP"; Utilisateur = "$env:USERDOMAIN\$env:USERNAME"
        DateCollecte = $nowStr; VersionWindows = "Windows"; BuildWindows = ""; Uptime = "N/A"
        Processeur = "CPU"; RamUtiliseeGo = 0; RamTotaleGo = 0; RamPourcentUtil = 0; RamStatut = "OK"
        Partitions = @(); DisquesPhysiques = @(); Evenements = @(); EvenementsCritiques = @()
    }
    $defaultExp = [PSCustomObject]@{ IpPublique = "N/A"; ProxyActif = $false; ProxyServeur = ""; HostsAnomalies = @(); BsodDumps = @(); StartupItems = @() }
    $defaultInteg = [PSCustomObject]@{
        ScoreGlobal = 100; EtatLabel = "Sain"; ResumePeriphs = "OK"
        BarCpuRam   = [PSCustomObject]@{ Titre = "CPU/RAM";  Score = 100; Statut = "OK"; Detail = "OK" }
        BarStockage = [PSCustomObject]@{ Titre = "Stockage"; Score = 100; Statut = "OK"; Detail = "OK" }
        BarReseau   = [PSCustomObject]@{ Titre = "Reseau";   Score = 100; Statut = "OK"; Detail = "OK" }
        BarSecurite = [PSCustomObject]@{ Titre = "Securite"; Score = 100; Statut = "OK"; Detail = "OK" }
        BarBatterie = [PSCustomObject]@{ Titre = "Batterie"; Score = 100; Statut = "OK"; Detail = "OK" }
        FamillesPnp = @(); DefautsMateriels = @()
    }

    if ($usedCache) {
        $net     = if ($CachedDiagnosticData.PSObject.Properties["Net"] -and $null -ne $CachedDiagnosticData.Net) { $CachedDiagnosticData.Net } else { $defaultNet }
        $netQual = if ($CachedDiagnosticData.PSObject.Properties["NetQual"]) { $CachedDiagnosticData.NetQual } else { $null }
        $sec     = if ($CachedDiagnosticData.PSObject.Properties["Sec"] -and $null -ne $CachedDiagnosticData.Sec) { $CachedDiagnosticData.Sec } else { $defaultSec }
        $svcs    = if ($CachedDiagnosticData.PSObject.Properties["Svcs"] -and $null -ne $CachedDiagnosticData.Svcs) { @($CachedDiagnosticData.Svcs) } else { $defaultSvcs }
        $sys     = if ($CachedDiagnosticData.PSObject.Properties["Sys"] -and $null -ne $CachedDiagnosticData.Sys) { $CachedDiagnosticData.Sys } else { $defaultSys }
        $exp     = if ($CachedDiagnosticData.PSObject.Properties["Exp"] -and $null -ne $CachedDiagnosticData.Exp) { $CachedDiagnosticData.Exp } else { $defaultExp }
        $relBsod = if ($CachedDiagnosticData.PSObject.Properties["RelBsod"]) { $CachedDiagnosticData.RelBsod } else { $null }
        $bottl   = if ($CachedDiagnosticData.PSObject.Properties["Bottleneck"]) { $CachedDiagnosticData.Bottleneck } else { $null }
        $integ   = if ($IntegrityData) { $IntegrityData } elseif ($CachedDiagnosticData.PSObject.Properties["Integ"] -and $null -ne $CachedDiagnosticData.Integ) { $CachedDiagnosticData.Integ } else { $defaultInteg }
        $verdict = if ($CachedDiagnosticData.PSObject.Properties["Verdict"] -and $null -ne $CachedDiagnosticData.Verdict) { @($CachedDiagnosticData.Verdict) } else { @() }
    } elseif ($useLive) {
        if (Test-Path "Function:\Invoke-ParallelProbesBackend") {
            $par     = Invoke-ParallelProbesBackend -CheminDb $CheminDb -BaseDir $BaseDir
            $net     = if ($par.Net) { $par.Net } else { $defaultNet }
            $netQual = $par.NetQual
            $sec     = if ($par.Sec) { $par.Sec } else { $defaultSec }
            $svcs    = if ($par.Svcs) { @($par.Svcs) } else { $defaultSvcs }
            $sys     = if ($par.Sys) { $par.Sys } else { $defaultSys }
            $exp     = if ($par.Exp) { $par.Exp } else { $defaultExp }
            $relBsod = $par.RelBsod
            $bottl   = $par.Bottleneck
            $integ   = if ($IntegrityData) { $IntegrityData } elseif ($par.Integ) { $par.Integ } else { $defaultInteg }
            $verdict = if ($null -ne $par.Verdict) { @($par.Verdict) } else { @() }
            if (-not $SkipTracert -and (-not $net.Tracert -or @($net.Tracert).Count -eq 0)) {
                $trList = New-Object System.Collections.Generic.List[string]
                try { foreach ($l in (tracert.exe -d -h 8 -w 1000 1.1.1.1 2>&1)) { $t = "$l".Trim(); if ($t) { $trList.Add($t) } } } catch {}
                $net.Tracert = $trList.ToArray()
            }
        } else {
            $net     = Get-DiagnosticReseauData -InclureTracert:(-not $SkipTracert)
            $gwIpRep = if ($net.PSObject.Properties["PasserelleDetectee"] -and $net.PasserelleDetectee) { [string]$net.PasserelleDetectee } else { "" }
            $netQual = Get-AdvancedNetworkQualityData -PasserelleIP $gwIpRep
            $sec     = Get-SecuriteEtPartagesData
            $svcs    = Get-ServicesCritiquesData
            $sys     = Get-BilanSystemeData
            $exp     = Get-ExpertTerrainData
            $relBsod = Get-ReliabilityAndBsodData
            $bottl   = Get-BottleneckAndStartupData
            $integ   = if ($IntegrityData) { $IntegrityData } else { Get-HardwareIntegrityDashboardData }
            $verdict = Invoke-MoteurDePannes -Net $net -Sec $sec -Svcs $svcs -Sys $sys -Expert $exp -CheminDb $CheminDb
        }
    } else {
        $net     = $defaultNet
        $netQual = $null
        $sec     = $defaultSec
        $svcs    = $defaultSvcs
        $sys     = $defaultSys
        $exp     = $defaultExp
        $relBsod = $null
        $bottl   = $null
        $integ   = if ($IntegrityData) { $IntegrityData } else { $defaultInteg }
        $verdict = @()
    }

    $horo = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
    $base = "KBAUDET_$($sys.NomPC)_$horo"
    $pathTxt  = Join-Path $dossier "$base.txt"
    $pathHtml = Join-Path $dossier "$base.html"

    $allSt = @($net.Tests.Statut) + @($sec.PareFeu.Statut) + @($svcs.Statut) + @($sys.RamStatut) + @($sys.Partitions.Statut) + @($sys.DisquesPhysiques.Statut)
    $nbOk = @($allSt | Where-Object { $_ -eq "OK" }).Count
    $nbAl = @($allSt | Where-Object { $_ -eq "ALERTE" }).Count
    $nbEc = @($allSt | Where-Object { $_ -eq "ECHEC" }).Count

    $domaineAdLabel = if ($sys.EnDomaine) { "$($sys.Domaine) (Joint AD)" } else { "Hors domaine ($($sys.Domaine))" }
    $sessionUser    = if (-not [string]::IsNullOrWhiteSpace($sys.Utilisateur)) { [string]$sys.Utilisateur } else { "$env:USERDOMAIN\$env:USERNAME" }

    # TXT
    $txt = New-Object System.Collections.Generic.List[string]
    $txt.Add("============================================================================")
    $txt.Add("  DiagTrame Enterprise — Station WinToGo (v10.0)")
    $txt.Add("  Poste : $($sys.NomPC) | Domaine AD : $domaineAdLabel | Session utilisateur : $sessionUser")
    $txt.Add("  Date : $($sys.DateCollecte) | IP Publique : $($exp.IpPublique)")
    $txt.Add("  Score Integrite Materielle : $($integ.ScoreGlobal)/100 ($($integ.EtatLabel)) | Peripheriques : $($integ.ResumePeriphs)")
    $txt.Add("  Synthese : $nbOk OK | $nbAl Alerte(s) | $nbEc Echec(s) | $($verdict.Count) Fiche(s) Moteur")
    $txt.Add("============================================================================")
    if ($SnapshotAvant -and $SnapshotApres) {
        $txt.Add("")
        $txt.Add("[00] COMPARATIF AVANT / APRES INTERVENTION (SNAPSHOT)")
        $txt.Add("  Capture Avant : $($SnapshotAvant.Horodatage) | Capture Apres : $($SnapshotApres.Horodatage)")
        $txt.Add("  Score Integrite : $($SnapshotAvant.ScoreIntegrite)/100 -> $($SnapshotApres.ScoreIntegrite)/100")
        $txt.Add("  Peripheriques KO: $($SnapshotAvant.NbPeripheriquesKo) -> $($SnapshotApres.NbPeripheriquesKo)")
        $txt.Add("  CPU (%)         : $($SnapshotAvant.CpuPct) -> $($SnapshotApres.CpuPct)")
        $txt.Add("  RAM libre (Go)  : $($SnapshotAvant.RamLibreGo) -> $($SnapshotApres.RamLibreGo)")
        $txt.Add("  C: libre (Go)   : $($SnapshotAvant.DisqueCLibre) -> $($SnapshotApres.DisqueCLibre)")
        $txt.Add("  Ping 1.1.1.1 ms : $($SnapshotAvant.PingMs) -> $($SnapshotApres.PingMs)")
        $txt.Add("  Erreurs 24h     : $($SnapshotAvant.NbErreursLog) -> $($SnapshotApres.NbErreursLog)")
        $txt.Add("  Services KO     : $($SnapshotAvant.ServicesKo) -> $($SnapshotApres.ServicesKo)")
    }
    $txt.Add("")
    $txt.Add("[0a] INTEGRITE MATERIELLE & ETAT DES PERIPHERIQUES")
    foreach ($bI in @($integ.BarCpuRam, $integ.BarStockage, $integ.BarReseau, $integ.BarSecurite, $integ.BarBatterie)) {
        $txt.Add("  [$($bI.Statut)] $($bI.Titre) ($($bI.Score)%) : $($bI.Detail)")
    }
    foreach ($fp in $integ.FamillesPnp) {
        $txt.Add("  [$($fp.Statut)] Periph $($fp.Famille) : $($fp.Principal) [$($fp.Badge)]")
    }
    $txt.Add("")
    $txt.Add("[0] NOTES D'INTERVENTION DU TECHNICIEN")
    $txt.Add($(if ([string]::IsNullOrWhiteSpace($NotesTech)) { "  (Aucune note saisie)" } else { "  " + ($NotesTech -replace "`r?`n", "`n  ") }))
    $txt.Add("")
    $txt.Add("[0b] CHECKLIST QUALITE POST-DEPANNAGE")
    if ($Checklist) {
        $txt.Add("  [$(if ($Checklist.InternetOk){'X'}else{' '})] Internet OK")
        $txt.Add("  [$(if ($Checklist.DnsOk){'X'}else{' '})] DNS OK")
        $txt.Add("  [$(if ($Checklist.ImprimanteOk){'X'}else{' '})] Imprimante / Partages OK")
        $txt.Add("  [$(if ($Checklist.RebootOk){'X'}else{' '})] Reboot verifie")
    }
    $txt.Add("")
    $txt.Add("[1] VERDICT DU MOTEUR DE PANNES (75 FICHES)")
    if ($verdict.Count -eq 0) { $txt.Add("  [OK] Aucune panne detectee.") }
    else { foreach ($v in $verdict) { $txt.Add("  [$($v.Gravite)] $($v.Titre) — Constat: $($v.Preuve)"); $txt.Add("    Solution : $($v.Solution) | Commande : $($v.CommandeCle)") } }
    $txt.Add("")
    $txt.Add("[2] TESTS RESEAU, QUALITE (PERTE/JITTER), WIFI, PROXY & HOSTS")
    $txt.Add("  IP Publique : $($exp.IpPublique)")
    $txt.Add("  Proxy       : $(if ($exp.ProxyActif){'ACTIF (' + $exp.ProxyServeur + ')'}else{'Inactif (Acces direct)'})")
    $txt.Add("  Hosts       : $($exp.HostsAnomalies.Count) entree(s) personnalisee(s)")
    if ($netQual) {
        $txt.Add("  Qualite GW  : [$($netQual.GwStatut)] $($netQual.GwDetail)")
        $txt.Add("  Qualite 1.1 : [$($netQual.InetStatut)] $($netQual.InetDetail)")
        if ($netQual.WifiActive) { $txt.Add("  Wi-Fi       : $($netQual.WifiDetailCourt)") }
    }
    if ($relBsod) {
        $txt.Add("  BSOD / 1001 : $($relBsod.BsodEvents.Count) BugCheck(s), $($relBsod.MinidumpCount) Minidump(s) | Fiabilite 14j : $($relBsod.ReliabilityRecords.Count) incident(s)")
    } else {
        $txt.Add("  BSOD Dumps  : $($exp.BsodDumps.Count) fichier(s) dans C:\Windows\Minidump")
    }
    foreach ($t in $net.Tests) { $txt.Add("  [$($t.Statut)] $($t.Nom) : $($t.Detail)") }
    if ($bottl) {
        $txt.Add("  Demarrage   : $($bottl.StartupCount) programme(s) | Top CPU : $($bottl.TopCpuText) | Top RAM : $($bottl.TopRamText) | Top I/O : $($bottl.TopIoText)")
    }
    $txt.Add("")
    $txt.Add("[3] SYSTEME, STOCKAGE & SMART")
    $txt.Add("  OS : $($sys.VersionWindows) | Build : $($sys.BuildWindows) | Uptime : $($sys.Uptime)")
    $txt.Add("  CPU : $($sys.Processeur) | RAM : $($sys.RamUtiliseeGo)/$($sys.RamTotaleGo) Go ($($sys.RamPourcentUtil)%)")
    foreach ($p in $sys.Partitions) { $txt.Add("  [$($p.Statut)] $($p.Lettre) : $($p.LibreGo)/$($p.TotalGo) Go libres ($($p.PourcentLibre)%)") }
    foreach ($pd in $sys.DisquesPhysiques) { $txt.Add("  [$($pd.Statut)] $($pd.Modele) ($($pd.TailleGo) Go) : Sante=$($pd.Sante)") }
    $txt.Add("")
    $txt.Add("[4] SERVICES CRITIQUES")
    foreach ($s in $svcs) { $txt.Add("  [$($s.Statut)] $($s.Nom) : $($s.Etat) ($($s.ModeDemarrage))") }
    $txt.Add("")
    $txt.Add("[5] 8 EVENEMENTS RECENTS ERROR/CRITICAL")
    foreach ($ev in $sys.Evenements) { $txt.Add("  [$($ev.Niveau)] [$($ev.Journal)] $($ev.Date) | $($ev.Source) (ID $($ev.EventID)) x$($ev.Occurrences) — $($ev.Contexte)") }

    if ($FleetAuditData) {
        $txt.Add("")
        $txt.Add("[6] AUDIT PARC & REMEDIATION GPO (SESSION — $($FleetAuditData.Horodatage))")
        if (-not [string]::IsNullOrWhiteSpace($FleetAuditData.RawSummaryText)) {
            foreach ($fl in ($FleetAuditData.RawSummaryText -split '\r?\n')) { $txt.Add("  $fl") }
        }
        $gpoDirTxt = Join-Path -Path (Join-Path -Path $BaseDir -ChildPath "Exports") -ChildPath "GPO"
        if (Test-Path -LiteralPath $gpoDirTxt) {
            $gpoFilesTxt = @(Get-ChildItem -LiteralPath $gpoDirTxt -Filter "*.ps1" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 3)
            if ($gpoFilesTxt.Count -gt 0) {
                $txt.Add("  Scripts GPO recents (Exports\GPO\) : " + (($gpoFilesTxt | ForEach-Object { "$($_.Name) ($($_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')))" }) -join ", "))
            }
        }
    }

    if ($OfflineAnalysisData) {
        $txt.Add("")
        $txt.Add("[7] ANALYSE OS HORS-LIGNE (STATION WINTOGO — $($OfflineAnalysisData.TargetRoot))")
        if (-not [string]::IsNullOrWhiteSpace($OfflineAnalysisData.ReportText)) {
            foreach ($ol in ($OfflineAnalysisData.ReportText -split '\r?\n')) { $txt.Add("  $ol") }
        }
        if ($OfflineAnalysisData.PSObject.Properties["BsodAiSummary"] -and $OfflineAnalysisData.BsodAiSummary) {
            $bai = $OfflineAnalysisData.BsodAiSummary
            $txt.Add("  -- Diagnostic BSOD (IA) ($($bai.GeneratedAt)) --")
            if ($bai.Synthese)      { $txt.Add("  Synthese : $($bai.Synthese)") }
            if ($bai.CauseProbable) { $txt.Add("  Cause probable : $($bai.CauseProbable)") }
            if ($bai.PilotesSuspects -and @($bai.PilotesSuspects).Count -gt 0) { $txt.Add("  Pilotes suspects : " + (@($bai.PilotesSuspects) -join ", ")) }
            if ($bai.ReparationDismSfc) { $txt.Add("  Recommandation DISM/SFC : $($bai.ReparationDismSfc)") }
        }
        if ($OfflineAnalysisData.PSObject.Properties["RepairResult"] -and $OfflineAnalysisData.RepairResult) {
            $rr = $OfflineAnalysisData.RepairResult
            $txt.Add("  -- Reparation OS hors-ligne ($($rr.ExecutedAt)) --")
            $txt.Add("  [$($rr.Statut)] $($rr.Summary)")
        }
    }

    # HTML
    $badge = {
        param([string]$St, [string]$Lbl = "")
        $cls = switch ($St) { "OK" { "ok" } "BENIN" { "info" } "ECHEC" { "fail" } "CRITIQUE" { "fail" } "GRAY" { "muted" } default { "warn" } }
        $t = if ($Lbl) { $Lbl } elseif ($St -eq "ECHEC") { "ÉCHEC" } else { $St }
        return "<span class='badge $cls'>$(ConvertTo-HtmlSafe $t)</span>"
    }
    $notesHtml = if ([string]::IsNullOrWhiteSpace($NotesTech)) { "<em>Aucune note saisie par le technicien.</em>" } else { (ConvertTo-HtmlSafe $NotesTech) -replace "`r?`n", "<br>" }
    $chkHtml = ""
    if ($Checklist) {
        $chkItems = @(
            @{ L = "Internet OK"; V = $Checklist.InternetOk },
            @{ L = "DNS OK"; V = $Checklist.DnsOk },
            @{ L = "Imprimante / Partages OK"; V = $Checklist.ImprimanteOk },
            @{ L = "Reboot vérifié"; V = $Checklist.RebootOk }
        )
        $chkHtml = ($chkItems | ForEach-Object { "<tr><td><strong>$($_.L)</strong></td><td>$(if ($_.V) { & $badge 'OK' 'VALIDÉ' } else { & $badge 'GRAY' 'NON COCHÉ' })</td></tr>" }) -join "`n"
    }
    $rVer = if ($verdict.Count -eq 0) { "<tr><td colspan='5'>$(& $badge 'OK') Aucune panne détectée.</td></tr>" } else {
        ($verdict | ForEach-Object { "<tr><td>$(& $badge $_.Gravite)</td><td><strong>$(ConvertTo-HtmlSafe $_.Titre)</strong><br><small>$(ConvertTo-HtmlSafe $_.Preuve)</small></td><td>$(ConvertTo-HtmlSafe $_.ExplicationSimple)</td><td>$(ConvertTo-HtmlSafe $_.Solution)</td><td><code>$(ConvertTo-HtmlSafe $_.CommandeCle)</code></td></tr>" }) -join "`n"
    }
    $rNet = ($net.Tests | ForEach-Object { "<tr><td>$(ConvertTo-HtmlSafe $_.Nom)</td><td>$(& $badge $_.Statut)</td><td>$(ConvertTo-HtmlSafe $_.Detail)</td></tr>" }) -join "`n"
    $rPar = ($sys.Partitions | ForEach-Object { "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Lettre)</strong> ($(ConvertTo-HtmlSafe $_.NomVolume))</td><td>$($_.LibreGo) Go</td><td>$($_.TotalGo) Go</td><td>$($_.PourcentLibre)%</td><td>$(& $badge $_.Statut)</td></tr>" }) -join "`n"
    $rSmt = ($sys.DisquesPhysiques | ForEach-Object { "<tr><td>$(ConvertTo-HtmlSafe $_.Modele)</td><td>$(ConvertTo-HtmlSafe $_.TypeMedia)</td><td>$($_.TailleGo) Go</td><td>$(& $badge $_.Statut $_.Sante)</td></tr>" }) -join "`n"
    $rSvc = ($svcs | ForEach-Object { "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Nom)</strong></td><td>$(ConvertTo-HtmlSafe $_.Role)</td><td>$(& $badge $_.Statut $_.Etat)</td><td>$(ConvertTo-HtmlSafe $_.ModeDemarrage)</td></tr>" }) -join "`n"
    $rEvt = if ($sys.Evenements.Count -eq 0) { "<tr><td colspan='6'>$(& $badge 'OK') Aucune erreur récente.</td></tr>" } else {
        ($sys.Evenements | ForEach-Object { "<tr><td>$(ConvertTo-HtmlSafe $_.Date)</td><td>$(ConvertTo-HtmlSafe $_.Journal)</td><td>$(& $badge $_.Statut $_.Niveau)</td><td>$(ConvertTo-HtmlSafe $_.Source) (x$($_.Occurrences))</td><td>$($_.EventID)</td><td>$(ConvertTo-HtmlSafe $_.Message)<br><em>$(ConvertTo-HtmlSafe $_.Contexte)</em></td></tr>" }) -join "`n"
    }
    $trHtml = ConvertTo-HtmlSafe ($net.Tracert -join "`n")
    $integRowsHtml = (@($integ.BarCpuRam, $integ.BarStockage, $integ.BarReseau, $integ.BarSecurite, $integ.BarBatterie) | ForEach-Object {
        "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Titre)</strong></td><td>$(& $badge $_.Statut "$($_.Score)%")</td><td>$(ConvertTo-HtmlSafe $_.Detail)</td></tr>"
    }) -join "`n"
    $pnpRowsHtml = ($integ.FamillesPnp | ForEach-Object {
        "<tr><td><strong>$(ConvertTo-HtmlSafe $_.Famille)</strong></td><td>$(ConvertTo-HtmlSafe $_.Principal)</td><td>$(& $badge $_.Statut $_.Badge)</td></tr>"
    }) -join "`n"
    $integHtml = @"
<h2>0a. Intégrité Matérielle Globale ($($integ.ScoreGlobal)/100 — $(ConvertTo-HtmlSafe $integ.EtatLabel)) &amp; Périphériques</h2>
<p><strong>Résumé périphériques :</strong> $(ConvertTo-HtmlSafe $integ.ResumePeriphs)</p>
<table><thead><tr><th>Axe d'intégrité</th><th>Score</th><th>Détail</th></tr></thead><tbody>$integRowsHtml</tbody></table>
<table><thead><tr><th>Famille de périphériques</th><th>Périphérique principal</th><th>État</th></tr></thead><tbody>$pnpRowsHtml</tbody></table>
"@
    $snapHtml = ""
    if ($SnapshotAvant -and $SnapshotApres) {
        $snapHtml = @"
<h2>0. Comparatif Avant / Après Intervention (Snapshot)</h2>
<p><strong>Avant :</strong> $(ConvertTo-HtmlSafe $SnapshotAvant.Horodatage) &nbsp;|&nbsp; <strong>Après :</strong> $(ConvertTo-HtmlSafe $SnapshotApres.Horodatage)</p>
<table><thead><tr><th>Indicateur</th><th>Avant</th><th>Après</th></tr></thead><tbody>
<tr><td>Score Intégrité Matérielle</td><td>$($SnapshotAvant.ScoreIntegrite) / 100</td><td>$($SnapshotApres.ScoreIntegrite) / 100</td></tr>
<tr><td>Périphériques en erreur (PnP)</td><td>$($SnapshotAvant.NbPeripheriquesKo)</td><td>$($SnapshotApres.NbPeripheriquesKo)</td></tr>
<tr><td>Charge CPU (%)</td><td>$($SnapshotAvant.CpuPct)</td><td>$($SnapshotApres.CpuPct)</td></tr>
<tr><td>RAM libre (Go)</td><td>$($SnapshotAvant.RamLibreGo) Go</td><td>$($SnapshotApres.RamLibreGo) Go</td></tr>
<tr><td>Disque C: libre (Go)</td><td>$($SnapshotAvant.DisqueCLibre) Go</td><td>$($SnapshotApres.DisqueCLibre) Go</td></tr>
<tr><td>Latence Ping 1.1.1.1</td><td>$($SnapshotAvant.PingMs) ms</td><td>$($SnapshotApres.PingMs) ms</td></tr>
<tr><td>Erreurs journaux (24h)</td><td>$($SnapshotAvant.NbErreursLog)</td><td>$($SnapshotApres.NbErreursLog)</td></tr>
<tr><td>Services critiques KO</td><td>$($SnapshotAvant.ServicesKo)</td><td>$($SnapshotApres.ServicesKo)</td></tr>
</tbody></table>
"@
    }

    $netQualHtml = ""
    if ($netQual) {
        $wifiPartHtml = if ($netQual.WifiActive) { " &nbsp;|&nbsp; <strong>Wi-Fi :</strong> " + (ConvertTo-HtmlSafe $netQual.WifiDetailCourt) } else { "" }
        $netQualHtml = "<p><strong>Qualité Réseau :</strong> Passerelle ($(ConvertTo-HtmlSafe $netQual.GwDetail)) &nbsp;|&nbsp; Internet 1.1.1.1 ($(ConvertTo-HtmlSafe $netQual.InetDetail))$wifiPartHtml</p>"
    }
    $bottlHtml = if ($bottl) {
        "<p><strong>Goulots d'étranglement :</strong> Top CPU ($(ConvertTo-HtmlSafe $bottl.TopCpuText)) &nbsp;|&nbsp; Top RAM ($(ConvertTo-HtmlSafe $bottl.TopRamText)) &nbsp;|&nbsp; Top I/O ($(ConvertTo-HtmlSafe $bottl.TopIoText))</p>"
    } else { "" }
    $relHtml = if ($relBsod -and $relBsod.ReliabilityRecords.Count -gt 0) {
        $relJoined = ($relBsod.ReliabilityRecords | Select-Object -First 4 | ForEach-Object { ConvertTo-HtmlSafe "$($_.Date) $($_.Source) : $($_.Resume)" }) -join " ; "
        "<p><strong>Fiabilité Windows (14 jours — $($relBsod.ReliabilityRecords.Count) incident(s)) :</strong> $relJoined</p>"
    } else { "" }
    $bsodTxtHtml = if ($relBsod) { "$($relBsod.BsodEvents.Count) BugCheck(s), $($relBsod.MinidumpCount) Minidump(s)" } else { "$($exp.BsodDumps.Count) Minidump(s)" }
    $startCntHtml = if ($bottl) { $bottl.StartupCount } else { $exp.StartupItems.Count }

    # Section unifiée 8 : Audit Parc & Remédiation (AD ou Workgroup)
    $fleetHtml = ""
    if ($FleetAuditData) {
        $fHosts = @(if ($FleetAuditData.PSObject.Properties["Hosts"] -and $FleetAuditData.Hosts) { $FleetAuditData.Hosts })
        $fReach = @($fHosts | Where-Object { $_.Reachable }).Count
        $fMode  = if ($FleetAuditData.PSObject.Properties["EnvironmentMode"] -and $FleetAuditData.EnvironmentMode) { [string]$FleetAuditData.EnvironmentMode } else { if ($sys.EnDomaine) { "DomainAD" } else { "Workgroup" } }
        $fScore = if ($FleetAuditData.PSObject.Properties["AverageScore"] -and [int]$FleetAuditData.AverageScore -gt 0) { "$($FleetAuditData.AverageScore)/100" } else { "N/A" }
        $fRows = ($fHosts | ForEach-Object {
            $h = $_
            if (-not $h.Reachable) {
                "<tr><td><strong>$(ConvertTo-HtmlSafe $h.HostName)</strong></td><td colspan='5'>$(& $badge 'ECHEC' 'INJOIGNABLE') $(ConvertTo-HtmlSafe $h.Error)</td></tr>"
            } else {
                $domTxt = if ($h.PartOfDomain) { "AD: $($h.Domain)" } else { "Workgroup: $($h.Domain)" }
                $fwSt  = if ($h.FirewallProfiles.Count -eq 0) { "INFO" } elseif ($h.FirewallDisabled.Count -gt 0) { "CRITIQUE" } else { "OK" }
                $fwDet = if ($h.FirewallProfiles.Count -gt 0) { (@($h.FirewallProfiles | ForEach-Object { "$($_.Name):$(if ($_.Enabled){'ON'}else{'OFF'})" }) -join ", ") } else { "Repli CIM" }
                $smbSt = if ($h.Smb1Active) { "CRITIQUE" } else { "OK" }
                $smbLb = if ($h.Smb1Active) { "ACTIF" } else { "Inactif" }
                $admCnt = @($h.LocalAdmins).Count
                $admSt  = if ($admCnt -eq 0) { "INFO" } elseif ($admCnt -gt 3) { "ALERTE" } else { "OK" }
                $admTxt = if ($admCnt -gt 0) { "$admCnt : " + (($h.LocalAdmins | Select-Object -First 6) -join ", ") } else { "Non relevé" }
                $wgExtra = New-Object System.Collections.Generic.List[string]
                if ($h.PSObject.Properties["HasPublicProfile"] -and $h.HasPublicProfile) { $wgExtra.Add("Profil Public") }
                if ($h.PSObject.Properties["RiskyShareCount"] -and [int]$h.RiskyShareCount -gt 0) { $wgExtra.Add("Partages Everyone ($($h.RiskyShareCount))") }
                if ($h.PSObject.Properties["DefenderStatus"] -and $h.DefenderStatus -in @("CRITIQUE","ALERTE")) { $wgExtra.Add("Defender:$($h.DefenderStatus)") }
                if ($h.PSObject.Properties["BitLockerOsStatus"] -and $h.BitLockerOsStatus -in @("NonChiffre","Suspendu")) { $wgExtra.Add("BitLocker:$($h.BitLockerOsStatus)") }
                if ($h.PSObject.Properties["RdpExposedRisk"] -and $h.RdpExposedRisk -in @("CRITIQUE","ALERTE")) { $wgExtra.Add("RDP:$($h.RdpExposedRisk)") }
                $hasHi  = @($h.RiskyServices | Where-Object { $_.Risk -in @("CRITIQUE","ELEVE") }).Count -gt 0
                if ($hasHi -or @($h.RiskyServices).Count -gt 0) { $wgExtra.Add("Services: " + ((@($h.RiskyServices | Select-Object -First 3 | ForEach-Object { $_.Name }) -join ", "))) }
                $svcSt  = if ($hasHi -or ($h.PSObject.Properties["RiskyShareCount"] -and [int]$h.RiskyShareCount -gt 0)) { "CRITIQUE" } elseif ($wgExtra.Count -gt 0) { "ALERTE" } else { "OK" }
                $svcTxt = if ($wgExtra.Count -gt 0) { $wgExtra -join " • " } else { "Conforme" }
                $wuSt   = if ($h.WuServiceStart -eq "Disabled" -or $h.NoAutoUpdate) { "CRITIQUE" } elseif ($h.RebootPending -or ($h.LastKbAgeDays -gt 45)) { "ALERTE" } else { "OK" }
                $wsusLb = if ($h.WsusEnabled) { "WSUS: $($h.WsusServer)" } else { "WU direct" }
                $kbLb   = if ($h.LastKbDate) { "$($h.LastKbId) ($($h.LastKbDate))" } else { "$($h.LastKbId)" }
                "<tr><td><strong>$(ConvertTo-HtmlSafe $h.HostName)</strong><br><small>$(ConvertTo-HtmlSafe $domTxt) • $(ConvertTo-HtmlSafe $h.OsCaption) ($(ConvertTo-HtmlSafe $h.Transport))</small></td><td>$(& $badge $fwSt)<br><small>$(ConvertTo-HtmlSafe $fwDet)</small></td><td>$(& $badge $smbSt $smbLb)</td><td>$(& $badge $admSt "$admCnt")<br><small>$(ConvertTo-HtmlSafe $admTxt)</small></td><td>$(& $badge $svcSt)<br><small>$(ConvertTo-HtmlSafe $svcTxt)</small></td><td>$(& $badge $wuSt)<br><small>$(ConvertTo-HtmlSafe $wsusLb) • $(ConvertTo-HtmlSafe $kbLb)</small></td></tr>"
            }
        }) -join "`n"
        $gpoBoxHtml = ""
        $gpoDirHtml = Join-Path -Path (Join-Path -Path $BaseDir -ChildPath "Exports") -ChildPath "GPO"
        $wgDirHtml  = Join-Path -Path (Join-Path -Path $BaseDir -ChildPath "Exports") -ChildPath "Workgroup"
        $remLinks = New-Object System.Collections.Generic.List[string]
        foreach ($rDir in @(@{ Dir = $gpoDirHtml; Label = "Exports\GPO" }, @{ Dir = $wgDirHtml; Label = "Exports\Workgroup" })) {
            if (Test-Path -LiteralPath $rDir.Dir) {
                $rFiles = @(Get-ChildItem -LiteralPath $rDir.Dir -Filter "*.ps1" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 2)
                foreach ($rf in $rFiles) {
                    $remLinks.Add("<code>$(ConvertTo-HtmlSafe ($rDir.Label + '\' + $rf.Name))</code> ($($rf.LastWriteTime.ToString('dd/MM/yyyy HH:mm')))")
                }
            }
        }
        if ($remLinks.Count -gt 0) {
            $gpoBoxHtml = "<div class='notes-box'><strong>Scripts de remédiation générés :</strong> " + ($remLinks -join " &nbsp;|&nbsp; ") + "</div>"
        }
        $fleetHtml = @"
<h2>8. Audit Parc &amp; Sécurité — Mode $(ConvertTo-HtmlSafe $fMode) (Session — $(ConvertTo-HtmlSafe $FleetAuditData.Horodatage))</h2>
<p><strong>Cibles auditées :</strong> $($fHosts.Count) poste(s) ($fReach joignable(s)) &nbsp;|&nbsp; <strong>Score sécurité parc :</strong> $(ConvertTo-HtmlSafe $fScore)</p>
<table><thead><tr><th>Hôte &amp; OS</th><th>Pare-feu</th><th>SMBv1</th><th>Admins locaux</th><th>Contrôles Workgroup / Services</th><th>Windows Update / WSUS</th></tr></thead><tbody>$fRows</tbody></table>
$gpoBoxHtml
"@
    }

    # Section unifiée 9 : Analyse OS hors-ligne Station WinToGo (si lancée dans la session)
    $offlineHtml = ""
    if ($OfflineAnalysisData) {
        $offAt  = if ($OfflineAnalysisData.PSObject.Properties["AnalyzedAt"] -and $OfflineAnalysisData.AnalyzedAt) { [string]$OfflineAnalysisData.AnalyzedAt } else { "" }
        $offSm  = if ($OfflineAnalysisData.PSObject.Properties["SmartSummary"] -and $OfflineAnalysisData.SmartSummary -and $OfflineAnalysisData.SmartSummary -ne "Non relevé") { " &nbsp;|&nbsp; <strong>SMART :</strong> " + (& $badge $OfflineAnalysisData.SmartStatus) + " " + (ConvertTo-HtmlSafe $OfflineAnalysisData.SmartSummary) } else { "" }
        $offBcs = @(if ($OfflineAnalysisData.PSObject.Properties["BugCheckEvents"] -and $OfflineAnalysisData.BugCheckEvents) { $OfflineAnalysisData.BugCheckEvents })
        $offDmp = @(if ($OfflineAnalysisData.PSObject.Properties["Minidumps"] -and $OfflineAnalysisData.Minidumps) { $OfflineAnalysisData.Minidumps })
        $offEvs = @(if ($OfflineAnalysisData.PSObject.Properties["Events"] -and $OfflineAnalysisData.Events) { $OfflineAnalysisData.Events | Select-Object -First 15 })

        $offBcHtml = ""
        if ($offBcs.Count -gt 0) {
            $bcRows = ($offBcs | ForEach-Object {
                "<tr><td>$(ConvertTo-HtmlSafe $_.Time)</td><td>1001</td><td><code>$(ConvertTo-HtmlSafe $_.StopCode)</code></td><td>$(ConvertTo-HtmlSafe $(if ($_.Driver) { $_.Driver } else { '-' }))</td><td>$(ConvertTo-HtmlSafe $_.Message)</td></tr>"
            }) -join "`n"
            $offBcHtml = "<table><thead><tr><th>Date</th><th>ID</th><th>Code arrêt BugCheck</th><th>Pilote suspect</th><th>Détail</th></tr></thead><tbody>$bcRows</tbody></table>"
        }
        $offDmpTxt = if ($offDmp.Count -gt 0) {
            ($offDmp | ForEach-Object { "<code>$(ConvertTo-HtmlSafe $_.Name)</code> ($(ConvertTo-HtmlSafe $_.Date), $($_.SizeKb) Ko)" }) -join " &nbsp;|&nbsp; "
        } else { "<em>Aucun minidump détecté dans Minidump\.</em>" }

        $offBsodAiHtml = ""
        if ($OfflineAnalysisData.PSObject.Properties["BsodAiSummary"] -and $OfflineAnalysisData.BsodAiSummary) {
            $bai = $OfflineAnalysisData.BsodAiSummary
            $pList = if ($bai.PilotesSuspects -and @($bai.PilotesSuspects).Count -gt 0) { "<br><strong>Pilotes / composants suspects :</strong> " + (ConvertTo-HtmlSafe (@($bai.PilotesSuspects) -join ", ")) } else { "" }
            $aList = if ($bai.ActionsWinToGo -and @($bai.ActionsWinToGo).Count -gt 0) { "<br><strong>Actions WinToGo :</strong> " + (ConvertTo-HtmlSafe (@($bai.ActionsWinToGo) -join " ; ")) } else { "" }
            $rList = if ($bai.ReparationDismSfc) { "<br><strong>Recommandation DISM / SFC :</strong> " + (ConvertTo-HtmlSafe $bai.ReparationDismSfc) } else { "" }
            $offBsodAiHtml = "<div class='notes-box'><strong>Diagnostic BSOD hors-ligne (IA — $(ConvertTo-HtmlSafe $bai.GeneratedAt)) :</strong><br>$(ConvertTo-HtmlSafe $bai.Synthese)<br><strong>Cause probable :</strong> $(ConvertTo-HtmlSafe $bai.CauseProbable)$pList$aList$rList</div>"
        }

        $offRepairHtml = ""
        if ($OfflineAnalysisData.PSObject.Properties["RepairResult"] -and $OfflineAnalysisData.RepairResult) {
            $rr = $OfflineAnalysisData.RepairResult
            $logShort = if ($rr.LogText -and $rr.LogText.Length -gt 2400) { $rr.LogText.Substring(0, 2400) + "`n... (tronqué)" } else { [string]$rr.LogText }
            $offRepairHtml = "<div class='notes-box'><strong>Réparation OS hors-ligne ($(ConvertTo-HtmlSafe $rr.ExecutedAt)) :</strong> $(& $badge $rr.Statut) $(ConvertTo-HtmlSafe $rr.Summary)<br><code>$(ConvertTo-HtmlSafe $rr.DismCommand)</code> &nbsp;→&nbsp; <code>$(ConvertTo-HtmlSafe $rr.SfcCommand)</code></div><pre>$(ConvertTo-HtmlSafe $logShort)</pre>"
        }

        $offEvRows = if ($offEvs.Count -eq 0) {
            "<tr><td colspan='6'>$(& $badge 'OK') Aucun événement Critique/Erreur récent dans les journaux .evtx hors-ligne.</td></tr>"
        } else {
            ($offEvs | ForEach-Object {
                "<tr><td>$(ConvertTo-HtmlSafe $_.Time)</td><td>$(ConvertTo-HtmlSafe $_.Log)</td><td>$(& $badge $_.Level)</td><td>$($_.Id)</td><td>$(ConvertTo-HtmlSafe $_.Provider)</td><td>$(ConvertTo-HtmlSafe $_.Message)</td></tr>"
            }) -join "`n"
        }

        $offlineHtml = @"
<h2>9. Analyse OS Hors-Ligne — Station WinToGo ($(ConvertTo-HtmlSafe $OfflineAnalysisData.TargetRoot)$(if ($offAt) { " — $(ConvertTo-HtmlSafe $offAt)" }))</h2>
<p><strong>Édition Windows (DISM) :</strong> $(ConvertTo-HtmlSafe $OfflineAnalysisData.Edition) &nbsp;|&nbsp; <strong>Santé DISM (/CheckHealth) :</strong> $(& $badge $OfflineAnalysisData.DismStatus) $(ConvertTo-HtmlSafe $OfflineAnalysisData.DismSummary)$offSm</p>
<p><strong>BugCheck (ID 1001) :</strong> $($offBcs.Count) événement(s) &nbsp;|&nbsp; <strong>Minidumps (*.dmp) :</strong> $offDmpTxt</p>
$offBcHtml
$offBsodAiHtml
$offRepairHtml
<table><thead><tr><th>Date</th><th>Journal .evtx</th><th>Niveau</th><th>ID</th><th>Source</th><th>Message</th></tr></thead><tbody>$offEvRows</tbody></table>
"@
    }

    # Enrichissement IA Dual Report (Synthèse Client/Direction + Annexe Technique Admin) & Réparations effectuées
    $safeRecipient = if ($RecipientMode -in @("Client", "Admin", "Complet")) { $RecipientMode } else { "Complet" }
    $recipientLabel = switch ($safeRecipient) {
        "Client" { "Synthèse Client / Direction" }
        "Admin"  { "Technique Admin (N2/N3)" }
        default  { "Complet (Client + Technique Admin)" }
    }
    $globalHealthScore = if ($AiDualReportData -and $AiDualReportData.PSObject.Properties["ScoreSante"] -and $null -ne $AiDualReportData.ScoreSante) {
        [int]$AiDualReportData.ScoreSante
    } elseif ($FleetAuditData -and $FleetAuditData.PSObject.Properties["AverageScore"] -and [int]$FleetAuditData.AverageScore -gt 0) {
        [int][Math]::Round(([int]$integ.ScoreGlobal + [int]$FleetAuditData.AverageScore) / 2)
    } else {
        [int]$integ.ScoreGlobal
    }
    $scoreCssClass = if ($globalHealthScore -ge 80) { "ok" } elseif ($globalHealthScore -ge 55) { "warn" } else { "fail" }

    $aiDualHtml = ""
    if ($AiDualReportData) {
        $txt.Add("")
        $txt.Add("[IA] SYNTHESE ENRICHIE ($recipientLabel | SCORE GLOBAL: $globalHealthScore/100)")
        if ($safeRecipient -in @("Client", "Complet") -and $AiDualReportData.PSObject.Properties["SyntheseClient"] -and $AiDualReportData.SyntheseClient) {
            $scObj = $AiDualReportData.SyntheseClient
            $ptsLi = (@($scObj.PointsCles | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join "")
            $priLi = (@($scObj.Priorites  | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join "")
            $impHtml = if ($scObj.PSObject.Properties["ImpactMetier"] -and (-not [string]::IsNullOrWhiteSpace([string]$scObj.ImpactMetier))) {
                "<p><strong>Impact métier &amp; risque entreprise :</strong> $(ConvertTo-HtmlSafe $scObj.ImpactMetier)</p>"
            } else { "" }
            $aiDualHtml += @"
<h2>Synthèse Client / Direction — Score Global de Santé : $globalHealthScore / 100 ($(ConvertTo-HtmlSafe $scObj.EtatGlobal))</h2>
<div class="notes-box">
<p><strong>Résumé exécutif :</strong> $(ConvertTo-HtmlSafe $scObj.ResumeDirection)</p>
$impHtml
<p><strong>Points clés relevés :</strong></p><ul>$ptsLi</ul>
<p><strong>Recommandations priorisées :</strong></p><ol>$priLi</ol>
</div>
"@
            if ($AiDualReportData.PSObject.Properties["SyntheseClientText"] -and $AiDualReportData.SyntheseClientText) {
                foreach ($sl in ($AiDualReportData.SyntheseClientText -split '\r?\n')) { $txt.Add("  $sl") }
            }
        }
        if ($safeRecipient -in @("Admin", "Complet") -and $AiDualReportData.PSObject.Properties["AnnexeTechnique"] -and $AiDualReportData.AnnexeTechnique) {
            $atObj = $AiDualReportData.AnnexeTechnique
            $ctLi  = (@($atObj.ConstatsTechniques | ForEach-Object { "<li>$(ConvertTo-HtmlSafe $_)</li>" }) -join "")
            $cmLi  = (@($atObj.CommandesCles      | ForEach-Object { "<li><code>$(ConvertTo-HtmlSafe $_)</code></li>" }) -join "")
            $aiDualHtml += @"
<h2>Annexe Technique Administrateur (N2/N3 — Mode $(ConvertTo-HtmlSafe $atObj.Environnement))</h2>
<div class="notes-box">
<p><strong>Constats techniques :</strong></p><ul>$ctLi</ul>
<p><strong>Commandes clés de vérification / remédiation :</strong></p><ul>$cmLi</ul>
<p><strong>Déploiement recommandé :</strong> $(ConvertTo-HtmlSafe $atObj.RecommandationDeploiement)</p>
</div>
"@
            if ($AiDualReportData.PSObject.Properties["AnnexeTechniqueText"] -and $AiDualReportData.AnnexeTechniqueText) {
                foreach ($al in ($AiDualReportData.AnnexeTechniqueText -split '\r?\n')) { $txt.Add("  $al") }
            }
        }
    }

    $repairsHtml = ""
    $repairsList = @($RepairsApplied | Where-Object { $null -ne $_ })
    if ($repairsList.Count -gt 0) {
        $txt.Add("")
        $txt.Add("[REPARATIONS] ACTIONS ET REPARATIONS EFFECTUEES ($($repairsList.Count))")
        $repRows = ($repairsList | ForEach-Object {
            $rAt  = if ($_.PSObject.Properties["ExecutedAt"]) { [string]$_.ExecutedAt } else { (Get-Date -Format "yyyy-MM-dd HH:mm") }
            $rCmd = if ($_.PSObject.Properties["Command"])    { [string]$_.Command }    else { [string]$_ }
            $rSt  = if ($_.PSObject.Properties["Ok"] -and (-not $_.Ok)) { "ALERTE" } else { "OK" }
            $rDet = if ($_.PSObject.Properties["Output"])     { [string]$_.Output }     else { "Appliqué" }
            if ($rDet.Length -gt 240) { $rDet = $rDet.Substring(0, 240) + "..." }
            $txt.Add("  [$rSt] $rAt | $rCmd -> $rDet")
            "<tr><td>$(ConvertTo-HtmlSafe $rAt)</td><td>$(& $badge $rSt)</td><td><code>$(ConvertTo-HtmlSafe $rCmd)</code></td><td>$(ConvertTo-HtmlSafe $rDet)</td></tr>"
        }) -join "`n"
        $repairsHtml = @"
<h2>Réparations &amp; Actions Effectuées durant l'Intervention</h2>
<table><thead><tr><th>Horodatage</th><th>Statut</th><th>Action / Commande</th><th>Résultat</th></tr></thead><tbody>$repRows</tbody></table>
"@
    }

    $techDetailsHtml = if ($safeRecipient -eq "Client") {
        ""
    } else {
        @"
<h2>2. Verdict du Moteur de Pannes (Base 75 fiches)</h2><table><thead><tr><th>Gravité</th><th>Panne &amp; Constat</th><th>Explication</th><th>Solution</th><th>Commande clé</th></tr></thead><tbody>$rVer</tbody></table>
<h2>3. Tests Réseau, Qualité (Perte / Jitter), Wi-Fi, Proxy &amp; BSOD</h2>
<p><strong>IP Publique :</strong> $(ConvertTo-HtmlSafe $exp.IpPublique) | <strong>Proxy :</strong> $(if ($exp.ProxyActif){'ACTIF (' + (ConvertTo-HtmlSafe $exp.ProxyServeur) + ')'}else{'Inactif'}) | <strong>Hosts :</strong> $($exp.HostsAnomalies.Count) entrée(s) | <strong>BSOD / BugCheck :</strong> $bsodTxtHtml | <strong>Démarrage :</strong> $startCntHtml programme(s)</p>
$netQualHtml
$bottlHtml
$relHtml
<table><thead><tr><th>Test</th><th>Statut</th><th>Détail</th></tr></thead><tbody>$rNet</tbody></table>
<h2>4. Système, Stockage &amp; SMART</h2><p><strong>OS :</strong> $(ConvertTo-HtmlSafe $sys.VersionWindows) ($(ConvertTo-HtmlSafe $sys.BuildWindows)) | <strong>Uptime :</strong> $(ConvertTo-HtmlSafe $sys.Uptime) | <strong>CPU :</strong> $(ConvertTo-HtmlSafe $sys.Processeur) | <strong>RAM :</strong> $($sys.RamUtiliseeGo)/$($sys.RamTotaleGo) Go ($($sys.RamPourcentUtil)%)</p>
<table><thead><tr><th>Partition</th><th>Libre</th><th>Total</th><th>% Libre</th><th>État</th></tr></thead><tbody>$rPar</tbody></table>
<table><thead><tr><th>Disque</th><th>Type</th><th>Taille</th><th>SMART</th></tr></thead><tbody>$rSmt</tbody></table>
<h2>5. Services Critiques (Réseau, Impression &amp; Windows Update)</h2><table><thead><tr><th>Service</th><th>Rôle</th><th>État</th><th>Démarrage</th></tr></thead><tbody>$rSvc</tbody></table>
<h2>6. Tracert rapide vers 1.1.1.1</h2><pre>$trHtml</pre>
<h2>7. Journaux System &amp; Application (8 événements regroupés)</h2><table><thead><tr><th>Date</th><th>Journal</th><th>Niveau</th><th>Source</th><th>ID</th><th>Détail &amp; Contexte</th></tr></thead><tbody>$rEvt</tbody></table>
"@
    }

    # Section dédiée : Cartographie réseau 3D (si une capture PNG/Base64 existe dans la session)
    $topo3dHtml = ""
    if ($Topo3DCaptureData -and $Topo3DCaptureData.PSObject.Properties["DataUri"] -and (-not [string]::IsNullOrWhiteSpace([string]$Topo3DCaptureData.DataUri))) {
        $tSub  = if ($Topo3DCaptureData.PSObject.Properties["SubnetCidr"]) { [string]$Topo3DCaptureData.SubnetCidr } else { "LAN Local" }
        $tCnt  = if ($Topo3DCaptureData.PSObject.Properties["NodeCount"])  { [int]$Topo3DCaptureData.NodeCount }     else { 0 }
        $tAt   = if ($Topo3DCaptureData.PSObject.Properties["CapturedAt"]) { [string]$Topo3DCaptureData.CapturedAt } else { "" }
        $tStat = ""
        if ($Topo3DCaptureData.PSObject.Properties["Stats"] -and $Topo3DCaptureData.Stats) {
            $st3 = $Topo3DCaptureData.Stats
            $tStat = " &nbsp;|&nbsp; <strong>Répartition :</strong> Anneau 1 (Serveurs/DC/DiagTrame) : $($st3.Ring1) • Anneau 2 (Postes Windows) : $($st3.Ring2) • Anneau 3 (Imprimantes/Mobiles/IoT) : $($st3.Ring3)"
        }
        $txt.Add("")
        $txt.Add("[CARTOGRAPHIE 3D] Reseau $tSub ($tCnt noeuds — capturee le $tAt) incluse en image dans le rapport HTML.")
        $topo3dHtml = @"
<h2>Cartographie réseau 3D ($(ConvertTo-HtmlSafe $tSub) — $tCnt nœud(s))</h2>
<p><strong>Capture :</strong> $(ConvertTo-HtmlSafe $tAt)$tStat</p>
<div style="text-align:center;background:#0f1218;border:1px solid #cbd5e1;border-radius:10px;padding:12px;margin-top:8px">
  <img src="$($Topo3DCaptureData.DataUri)" alt="Cartographie réseau 3D $(ConvertTo-HtmlSafe $tSub)" style="max-width:100%;height:auto;border-radius:6px;display:block;margin:0 auto" />
</div>
<div class="notes-box" style="margin-top:8px;font-size:.88em">
  <strong>Légende sécurité &amp; anneaux :</strong>
  <span class="badge ok">Vert : Poste sain</span> &nbsp;
  <span class="badge info">Bleu : Infra / Passerelle / DC</span> &nbsp;
  <span class="badge warn">Orange : Port admin exposé (RDP/WinRM)</span> &nbsp;
  <span class="badge fail">Rouge : Alerte critique</span> &nbsp;
  <span class="badge muted">Gris : Équipement LAN / Mobile / IoT</span>
</div>
"@
    }

    # Section dédiée : Architecture Matérielle & Système 3D du PC (si capturée dans Diagnostic)
    $pcArch3dHtml = ""
    if ($PcArch3DCaptureData -and $PcArch3DCaptureData.PSObject.Properties["DataUri"] -and (-not [string]::IsNullOrWhiteSpace([string]$PcArch3DCaptureData.DataUri))) {
        $pHost = if ($PcArch3DCaptureData.PSObject.Properties["HostName"])   { [string]$PcArch3DCaptureData.HostName }   else { [string]$sys.NomPC }
        $pAt   = if ($PcArch3DCaptureData.PSObject.Properties["CapturedAt"]) { [string]$PcArch3DCaptureData.CapturedAt } else { "" }
        $txt.Add("")
        $txt.Add("[ARCHITECTURE 3D PC] Poste $pHost (capturee le $pAt) incluse en image dans le rapport HTML.")
        $pcArch3dHtml = @"
<h2>Architecture Matérielle &amp; Système 3D du PC ($(ConvertTo-HtmlSafe $pHost))</h2>
<p><strong>Capture :</strong> $(ConvertTo-HtmlSafe $pAt) &nbsp;|&nbsp; <strong>Sous-systèmes :</strong> Carte Mère / OS • CPU • RAM • Stockage (SMART &amp; BitLocker) • Réseau • Services Critiques</p>
<div style="text-align:center;background:#0f1218;border:1px solid #cbd5e1;border-radius:10px;padding:12px;margin-top:8px">
  <img src="$($PcArch3DCaptureData.DataUri)" alt="Architecture 3D PC $(ConvertTo-HtmlSafe $pHost)" style="max-width:100%;height:auto;border-radius:6px;display:block;margin:0 auto" />
</div>
"@
    }

    # Encadré visuel Comparatif Avant / Après (Dossier Client — via DiagTrame.Scoring / DiagTrame.Clients)
    $safeClientDisplay = if (-not [string]::IsNullOrWhiteSpace($ClientName)) { $ClientName.Trim() } else { "Intervention_Locale" }
    $clientDeltaHtml = ""
    if ($ClientDeltaData -and $ClientDeltaData.PSObject.Properties["HasComparison"] -and $ClientDeltaData.HasComparison) {
        $txt.Add("")
        $txt.Add("[CLIENT] COMPARATIF AVANT / APRES — $($ClientDeltaData.ClientName) : $($ClientDeltaData.DeltaBadgeText)")
        $txt.Add("  Avant : $($ClientDeltaData.BeforeSnapshot.Timestamp) ($($ClientDeltaData.ScoreBefore)/100) | Apres : $($ClientDeltaData.AfterSnapshot.Timestamp) ($($ClientDeltaData.ScoreAfter)/100)")
        $txt.Add("  Failles resolues : $(@($ClientDeltaData.ResolvedFindings).Count) | Failles restantes : $(@($ClientDeltaData.RemainingFindings).Count)")
        if (-not [string]::IsNullOrWhiteSpace($ClientDeltaAiSummary)) {
            $txt.Add("  Synthese : $ClientDeltaAiSummary")
        }
        if (Test-Path "Function:\New-DiagTrameClientDeltaHtmlBlock") {
            $clientDeltaHtml = New-DiagTrameClientDeltaHtmlBlock -DeltaData $ClientDeltaData -AiSummaryText $ClientDeltaAiSummary -AiSummarySource $ClientDeltaAiSource
        }
    } elseif ($ClientDeltaData -and $ClientDeltaData.PSObject.Properties["ScoringHtmlBlock"] -and (-not [string]::IsNullOrWhiteSpace([string]$ClientDeltaData.ScoringHtmlBlock))) {
        $clientDeltaHtml = [string]$ClientDeltaData.ScoringHtmlBlock
    }

    # Consolidation NIST CSF 2.0 (v9.7 Conformite + v9.8 AD/Tier 0 + v9.9 LAN reconcilie & Chasse Sigma)
    $nistBlock = New-DiagTrameNistCsf2ExecutiveBlock `
        -ComplianceAuditData $ComplianceAuditData `
        -AdAuditData $AdAuditData `
        -LanInventoryData $LanInventoryData `
        -EventHuntData $EventHuntData `
        -ExecutiveAiSummary $ExecutiveAiSummary `
        -ExecutiveAiSource $ExecutiveAiSource `
        -GlobalHealthScore $globalHealthScore `
        -ClientName $safeClientDisplay
    $nistCsfHtml = $nistBlock.HtmlBlock
    foreach ($nl in @($nistBlock.TxtLines)) { $txt.Add([string]$nl) }

    # Empreinte SHA-256 horodatee du contenu du rapport (preuve d'integrite inscrite dans le document)
    $canonicalIntegrityInput = ($txt -join "`n") + "`n|SCORE=$globalHealthScore|CLIENT=$safeClientDisplay|DATE=$nowStr|"
    $reportContentSha256 = Get-DiagTrameSha256Hex -Text $canonicalIntegrityInput
    $txt.Add("")
    $txt.Add("============================================================================")
    $txt.Add("  PREUVE D'INTEGRITE HORODATEE (SHA-256)")
    $txt.Add("  Horodatage : $nowStr")
    $txt.Add("  SHA-256    : $reportContentSha256")
    $txt.Add("============================================================================")
    $shaFooterHtml = "<div class='notes-box' style='margin-top:22px;border-left-color:#16a34a;background:#f0fdf4;font-size:.86em'><strong>Preuve d&#39;intégrité horodatée (SHA-256)</strong> — Généré le $(ConvertTo-HtmlSafe $nowStr)<br><code>SHA-256 : $reportContentSha256</code></div>"

    $html = @"
<!DOCTYPE html>
<html lang="fr"><head><meta charset="UTF-8"><title>DiagTrame Enterprise — $(ConvertTo-HtmlSafe $recipientLabel) — $(ConvertTo-HtmlSafe $safeClientDisplay) — $(ConvertTo-HtmlSafe $sys.NomPC)</title>
<style>
body{font-family:'Segoe UI',sans-serif;background:#eef1f6;color:#1f2937;margin:0;padding:24px}
.container{max-width:1220px;margin:0 auto;background:#fff;border-radius:12px;box-shadow:0 4px 18px rgba(0,0,0,.08);padding:28px}
header{background:linear-gradient(135deg,#0f2942,#1e4b7a);color:#fff;padding:20px 24px;border-radius:8px;display:flex;justify-content:space-between;flex-wrap:wrap}
header h1{margin:0;font-size:1.4em} .kpi-bar{display:flex;gap:12px;margin:18px 0;flex-wrap:wrap}
.kpi{flex:1;min-width:140px;padding:12px;border-radius:8px;color:#fff;text-align:center;font-weight:bold}
.kpi span{display:block;font-size:1.6em} .ok{background:#16a34a}.warn{background:#d97706}.fail{background:#dc2626}.info{background:#0284c7}.muted{background:#64748b}
h2{color:#0f2942;border-left:5px solid #f59e0b;padding-left:10px;margin-top:26px;font-size:1.15em}
.notes-box{background:#f8fafc;border:1px solid #cbd5e1;border-left:4px solid #2563eb;border-radius:6px;padding:14px;margin-top:10px;line-height:1.5}
table{width:100%;border-collapse:collapse;margin-top:10px;font-size:.9em}
th,td{border:1px solid #d9e1eb;padding:8px 10px;text-align:left;vertical-align:top} th{background:#f1f5f9;color:#0f2942}
.badge{display:inline-block;padding:3px 9px;border-radius:4px;font-weight:bold;font-size:.82em;color:#fff}
code{background:#f1f5f9;padding:2px 5px;border-radius:4px} pre{background:#0f172a;color:#e2e8f0;padding:12px;border-radius:6px;overflow-x:auto}
</style></head><body><div class="container">
<header><div><h1>DiagTrame Enterprise — Station WinToGo (v10.0)</h1><div>Dossier Client : <strong>$(ConvertTo-HtmlSafe $safeClientDisplay)</strong> &nbsp;|&nbsp; Destinataire : <strong>$(ConvertTo-HtmlSafe $recipientLabel)</strong></div></div>
<div style="text-align:right"><strong>Poste :</strong> $(ConvertTo-HtmlSafe $sys.NomPC) | <strong>Environnement :</strong> $(ConvertTo-HtmlSafe $domaineAdLabel)<br><strong>Session utilisateur :</strong> $(ConvertTo-HtmlSafe $sessionUser) | <strong>IP Publique :</strong> $(ConvertTo-HtmlSafe $exp.IpPublique)<br>$(ConvertTo-HtmlSafe $sys.DateCollecte)</div></header>
<div class="kpi-bar"><div class="kpi $scoreCssClass"><span>$globalHealthScore / 100</span>Score Santé</div><div class="kpi ok"><span>$nbOk</span>OK</div><div class="kpi warn"><span>$nbAl</span>Alertes</div><div class="kpi fail"><span>$nbEc</span>Échecs</div><div class="kpi info"><span>$($verdict.Count)</span>Fiches Pannes</div></div>
$nistCsfHtml
$clientDeltaHtml
$aiDualHtml
$pcArch3dHtml
$topo3dHtml
$snapHtml
$integHtml
$repairsHtml
<h2>1. Notes d'Intervention du Technicien &amp; Checklist Qualité</h2>
<div class="notes-box">$notesHtml</div>
<table><thead><tr><th>Point de contrôle post-dépannage</th><th>Statut</th></tr></thead><tbody>$chkHtml</tbody></table>
$techDetailsHtml
$fleetHtml
$offlineHtml
$shaFooterHtml
</div></body></html>
"@

    try {
        Write-Utf8BomFile -Path $pathTxt -Lines $txt
        Write-Utf8BomFile -Path $pathHtml -Content $html
        if (Test-Path "Function:\Write-DiagTrameLog") {
            Write-DiagTrameLog -Level INFO -Module "Report" -Message "Rapports generes : $pathHtml (client=$safeClientDisplay, score=$globalHealthScore/100, sha256=$($reportContentSha256.Substring(0,16)))"
        }
    } catch {
        if (Test-Path "Function:\Write-DiagTrameLog") {
            Write-DiagTrameLog -Level ERROR -Module "Report" -Message "Ecriture rapport HTML/TXT echouee ($pathHtml) : $($_.Exception.Message)"
        }
        throw
    }

    $htmlFileSha256 = try { (Get-FileHash -LiteralPath $pathHtml -Algorithm SHA256).Hash } catch { $reportContentSha256 }
    $txtFileSha256  = try { (Get-FileHash -LiteralPath $pathTxt -Algorithm SHA256).Hash } catch { $reportContentSha256 }

    # Copie automatique du rapport HTML/TXT dans Clients\<NomClient>\Rapports\
    $clientHtmlCopy = ""
    $clientRapDir   = ""
    if (Test-Path "Function:\Save-DiagTrameClientArtifact") {
        try {
            $cpH = Save-DiagTrameClientArtifact -ClientName $safeClientDisplay -SourcePath $pathHtml -Kind "Rapports"
            if ($cpH -and $cpH.Ok) {
                $clientHtmlCopy = $cpH.DestPath
                $clientRapDir   = $cpH.DestDir
            }
            $null = Save-DiagTrameClientArtifact -ClientName $safeClientDisplay -SourcePath $pathTxt -Kind "Rapports"
        } catch {
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level WARN -Module "Report" -Message "Archivage rapport client echoue ($safeClientDisplay) : $($_.Exception.Message)"
            }
        }
    }

    return [PSCustomObject]@{ Dossier = $dossier; PathTxt = $pathTxt; PathHtml = $pathHtml; ClientName = $safeClientDisplay; ClientReportPath = $clientHtmlCopy; ClientRapportsDir = $clientRapDir; HasClientDelta = (-not [string]::IsNullOrWhiteSpace($clientDeltaHtml)); ClientDeltaBadge = $(if ($ClientDeltaData -and $ClientDeltaData.HasComparison) { $ClientDeltaData.DeltaBadgeText } else { "" }); NbOk = $nbOk; NbAlertes = $nbAl; NbEchecs = $nbEc; NbPannes = $verdict.Count; HasFleetAudit = ($null -ne $FleetAuditData); HasOfflineAnalysis = ($null -ne $OfflineAnalysisData); HasAiDualReport = ($null -ne $AiDualReportData); HasTopo3DCapture = (-not [string]::IsNullOrWhiteSpace($topo3dHtml)); HasPcArch3DCapture = (-not [string]::IsNullOrWhiteSpace($pcArch3dHtml)); HasNistCsf2 = $true; HasComplianceAudit = ($null -ne $ComplianceAuditData); HasAdAudit = ($null -ne $AdAuditData); HasLanReconciled = ($null -ne $LanInventoryData); HasSigmaHunt = ($null -ne $EventHuntData); ReportContentSha256 = $reportContentSha256; HtmlFileSha256 = $htmlFileSha256; TxtFileSha256 = $txtFileSha256; RecipientMode = $safeRecipient; GlobalHealthScore = $globalHealthScore; UsedCachedData = [bool]$usedCache }
}
