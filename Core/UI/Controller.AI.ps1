# Controleur UI : Controller.AI.ps1 — Extrait automatiquement par AST

function Test-DiagTrameAiMarkdownCommands {
    param([string]$MarkdownText)
    if ([string]::IsNullOrWhiteSpace($MarkdownText)) { return $MarkdownText }
    $bt3 = ([string][char]96) * 3
    $rx  = '(?ms)' + $bt3 + '(?:powershell|ps1)\s*\r?\n(.*?)' + $bt3
    return [regex]::Replace($MarkdownText, $rx, {
        param($m)
        $fullBlock = $m.Value; $codeBody = $m.Groups[1].Value.Trim()
        if ([string]::IsNullOrWhiteSpace($codeBody)) { return $fullBlock }
        $notes = New-Object System.Collections.Generic.List[string]
        $toks = $null; $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($codeBody, [ref]$toks, [ref]$errs)
        if ($errs -and $errs.Count -gt 0) {
            $notes.Add("> ⚠️ **[Contrôle AST]** Erreur de syntaxe PowerShell détectée ($($errs[0].Message)) — vérifiez la commande avant exécution.")
        }
        $isUnsafe = $false
        if (Test-Path "Function:\Test-DiagTrameSafeRepairCommand") {
            try { if (-not (Test-DiagTrameSafeRepairCommand -Command $codeBody)) { $isUnsafe = $true } } catch {}
        } elseif ($codeBody -match '(?i)\b(Format-Volume|Clear-Disk|Initialize-Disk|Stop-Computer|Restart-Computer|Remove-Item\s+.*-Recurse\s+.*-Force|bcdedit\s+/delete)\b') {
            $isUnsafe = $true
        }
        if ($isUnsafe) { $notes.Add("> 🛡️ **[Garde-fou Sécurité]** Commande à fort impact système — validation humaine et sauvegarde obligatoires.") }
        if ($notes.Count -gt 0) { return ($fullBlock + "`r`n" + ($notes -join "`r`n")) }
        return $fullBlock
    })
}

function Invoke-AiCopilotRequest {
    param(
        [string]$UserPrompt,
        [System.Windows.Controls.StackPanel]$TargetPanel,
        [string]$Title = "Copilote IA (N2/N3)",
        [string]$SystemPromptExtra = "",
        [scriptblock]$OnCompleted = $null,
        [switch]$AppendToPanel,
        [System.Windows.Controls.ScrollViewer]$AutoScrollViewer = $null,
        [switch]$StrictDiagnostic,
        [switch]$HideRawStream
    )
    if ($null -eq $TargetPanel) { return }
    if ([string]::IsNullOrWhiteSpace($UserPrompt)) { return }
    [void](Import-DiagTrameModule -Name "AI")

    if ($null -ne $script:AiStreamState) {
        Stop-AiStreaming
    }

    $cfg = Get-IaEndpointConfig
    if (-not $cfg.Ready) {
        if (-not $AppendToPanel) { $TargetPanel.Children.Clear() }
        $cWarn = if ($HideRawStream) {
            $bW = New-Object System.Windows.Controls.Border
            $bW.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "AiStreamBannerBgBrush")
            $bW.BorderThickness = New-Object System.Windows.Thickness(0)
            $bW.CornerRadius    = New-Object System.Windows.CornerRadius(10)
            $bW.Padding         = New-Object System.Windows.Thickness(14, 12, 14, 12)
            $bW.Margin          = New-Object System.Windows.Thickness(0, 4, 0, 10)
            $bW
        } else {
            New-UiCard -BorderKey "OrangeBrush" -Margin "0,6,0,10"
        }
        $spW = New-Object System.Windows.Controls.StackPanel
        [void]$spW.Children.Add((New-AppleText -Text "Moteur IA non prêt" -Size 13.5 -Weight "SemiBold" -ColorKey "OrangeBrush" -Margin "0,0,0,4"))
        [void]$spW.Children.Add((New-AppleText -Text $cfg.Reason -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,10"))
        $btnGoIa = New-Object System.Windows.Controls.Button
        $btnGoIa.Content = "Configurer / Démarrer le moteur IA"
        $btnGoIa.Style = $Window.FindResource("PrimaryButtonStyle")
        $btnGoIa.HorizontalAlignment = "Left"
        $btnGoIa.Add_Click({ Toggle-IaConfigDrawer -ForceOpen })
        [void]$spW.Children.Add($btnGoIa)
        $cWarn.Child = $spW
        [void]$TargetPanel.Children.Add($cWarn)
        return
    }

    if (-not $AppendToPanel) { $TargetPanel.Children.Clear() }

    $pbStream    = $null
    $expThink    = $null
    $tbThink     = $null
    $tbLive      = $null
    $pnlRendered = $null
    $btnCopyAll  = $null

    if ($HideRawStream) {
        # Bandeau neutre sans cadre bleu pendant le streaming JSON (masque les caractères JSON bruts)
        $respCard = New-Object System.Windows.Controls.Border
        $respCard.Name = "AiStreamBanner"
        $respCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "AiStreamBannerBgBrush")
        $respCard.BorderThickness = New-Object System.Windows.Thickness(0)
        $respCard.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $respCard.Padding         = New-Object System.Windows.Thickness(14, 12, 14, 12)
        $respCard.Margin          = New-Object System.Windows.Thickness(0, 4, 0, 10)

        $spResp = New-Object System.Windows.Controls.StackPanel

        $hdrGrid = New-Object System.Windows.Controls.Grid
        $hg0 = New-Object System.Windows.Controls.ColumnDefinition; $hg0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $hg1 = New-Object System.Windows.Controls.ColumnDefinition; $hg1.Width = [System.Windows.GridLength]::Auto
        [void]$hdrGrid.ColumnDefinitions.Add($hg0); [void]$hdrGrid.ColumnDefinitions.Add($hg1)

        $lblStatus = New-AppleText -Text "Analyse IA en cours — 0,0 s..." -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
        $lblStatus.Name = "TxtAiStreamTimer"
        $lblStatus.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($lblStatus, 0); [void]$hdrGrid.Children.Add($lblStatus)

        $btnStopInline = New-Object System.Windows.Controls.Button
        $btnStopInline.Name    = "BtnStopAiStream"
        $btnStopInline.Content = "Arrêter"
        $btnStopInline.Style   = $Window.FindResource("CopySmallButtonStyle")
        $btnStopInline.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4)
        $btnStopInline.FontSize = 11.5
        $btnStopInline.VerticalAlignment = "Center"
        $btnStopInline.Margin  = New-Object System.Windows.Thickness(10, 0, 0, 0)
        $btnStopInline.Add_Click({ Stop-AiStreaming })
        [System.Windows.Controls.Grid]::SetColumn($btnStopInline, 1); [void]$hdrGrid.Children.Add($btnStopInline)
        [void]$spResp.Children.Add($hdrGrid)

        $pbStream = New-Object System.Windows.Controls.ProgressBar
        $pbStream.Name            = "AiStreamProgressBar"
        $pbStream.Height          = 4
        $pbStream.IsIndeterminate = $true
        $pbStream.BorderThickness = New-Object System.Windows.Thickness(0)
        $pbStream.Margin          = New-Object System.Windows.Thickness(0, 9, 0, 0)
        $pbStream.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
        $pbStream.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "BorderBrush")
        [void]$spResp.Children.Add($pbStream)

        $respCard.Child = $spResp
        $script:Ui.LastAiStreamBanner = $respCard
        [void]$TargetPanel.Children.Add($respCard)
    } else {
        # Construction de la carte de réponse live standard (Copilote / Linux / Carnet)
        $respCard = New-UiCard -BorderKey "AccentBrush" -Margin "0,6,0,12"
        $spResp = New-Object System.Windows.Controls.StackPanel

        $hdrGrid = New-Object System.Windows.Controls.Grid
        $hdrGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
        $hdrLeft = New-Object System.Windows.Controls.StackPanel
        $hdrLeft.Orientation = "Horizontal"; $hdrLeft.VerticalAlignment = "Center"
        $icIa = New-Object System.Windows.Controls.TextBlock
        $icIa.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
        $icIa.Text = [char]0xE99A; $icIa.FontSize = 14; $icIa.Margin = New-Object System.Windows.Thickness(0, 0, 7, 0); $icIa.VerticalAlignment = "Center"
        $icIa.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "AccentBrush")
        [void]$hdrLeft.Children.Add($icIa)
        [void]$hdrLeft.Children.Add((New-AppleText -Text $Title -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
        [void]$hdrGrid.Children.Add($hdrLeft)

        $hdrBtns = New-Object System.Windows.Controls.StackPanel
        $hdrBtns.Orientation = "Horizontal"; $hdrBtns.HorizontalAlignment = "Right"
        $btnStopInline = New-Object System.Windows.Controls.Button
        $btnStopInline.Content = "Arrêter"; $btnStopInline.Style = $Window.FindResource("CopySmallButtonStyle")
        $btnStopInline.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
        $btnStopInline.Add_Click({ Stop-AiStreaming })
        $btnCopyAll = New-Object System.Windows.Controls.Button
        $btnCopyAll.Content = "Copier"; $btnCopyAll.Style = $Window.FindResource("CopySmallButtonStyle")
        $btnCopyAll.Tag = ""
        $btnCopyAll.Add_Click({
            param($s, $e)
            if (-not [string]::IsNullOrWhiteSpace([string]$s.Tag)) {
                try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié"; $TxtStatusBar.Text = "Réponse IA copiée dans le presse-papiers." } catch {}
            }
        })
        [void]$hdrBtns.Children.Add($btnStopInline); [void]$hdrBtns.Children.Add($btnCopyAll)
        [void]$hdrGrid.Children.Add($hdrBtns)
        [void]$spResp.Children.Add($hdrGrid)

        $lblStatus = New-AppleText -Text "Connexion à $($cfg.Model) en cours (streaming)..." -Size 11.5 -ColorKey "AccentBrush" -Margin "0,0,0,8"
        [void]$spResp.Children.Add($lblStatus)

        # Expander réflexion interne (<think> / reasoning_content)
        $expThink = New-Object System.Windows.Controls.Expander
        $expThink.Header = "Voir la réflexion interne de l'IA"
        $expThink.FontSize = 11.5; $expThink.FontWeight = "SemiBold"; $expThink.IsExpanded = $false; $expThink.Visibility = "Collapsed"
        $expThink.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
        $expThink.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextSecondaryBrush")
        $tbThink = New-Object System.Windows.Controls.TextBox
        $tbThink.Style = $Window.FindResource("DarkTextBoxStyle")
        $tbThink.IsReadOnly = $true; $tbThink.TextWrapping = "Wrap"; $tbThink.MinHeight = 60; $tbThink.MaxHeight = 200
        $tbThink.VerticalScrollBarVisibility = "Auto"; $tbThink.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $tbThink.FontSize = 11
        $tbThink.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
        $expThink.Content = $tbThink
        [void]$spResp.Children.Add($expThink)

        # Zone texte live pendant le streaming (remplacée par Render-AiMarkdownBlocks dès que terminé)
        $tbLive = New-Object System.Windows.Controls.TextBox
        $tbLive.IsReadOnly = $true; $tbLive.BorderThickness = New-Object System.Windows.Thickness(0)
        $tbLive.Background = [System.Windows.Media.Brushes]::Transparent
        $tbLive.TextWrapping = "Wrap"; $tbLive.FontSize = 13
        $tbLive.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush")
        [void]$spResp.Children.Add($tbLive)

        $pnlRendered = New-Object System.Windows.Controls.StackPanel
        $pnlRendered.Visibility = "Collapsed"
        [void]$spResp.Children.Add($pnlRendered)

        $respCard.Child = $spResp
        [void]$TargetPanel.Children.Add($respCard)
    }
    if ($AutoScrollViewer) { $AutoScrollViewer.ScrollToEnd() }

    $script:LastAiQuestion  = $UserPrompt.Trim()
    $script:LastAiAnswer    = ""
    $script:LastAiReasoning = ""

    if ($script:Ui.BtnIaSend) { $script:Ui.BtnIaSend.IsEnabled = $false }
    if ($script:Ui.BtnIaDiag) { $script:Ui.BtnIaDiag.IsEnabled = $false }
    if ($script:Ui.BtnIaStop) { $script:Ui.BtnIaStop.IsEnabled = $true }
    $TxtStatusBar.Text = "Analyse en cours..."

    $curProfilIa = "Entreprise"
    $liveGwStr   = "Inconnu"
    $liveDnsStr  = "Inconnu"
    $liveGwInfo  = ""
    $liveDnsInfo = ""
    if ($null -ne $script:LastLiveNetTelemetry) {
        $ltIa = $script:LastLiveNetTelemetry
        $liveGwStr   = if ($ltIa.LiveGwOk) { "True" } else { "False" }
        $liveDnsStr  = if ($ltIa.LiveDnsOk) { "True" } else { "False" }
        $liveGwInfo  = " (GW=$($ltIa.ActiveGateway), Carte=$($ltIa.ActiveInterface))"
        $liveDnsInfo = " (DNS=$($ltIa.ActiveDns))"
        if (-not [string]::IsNullOrWhiteSpace($ltIa.Profil)) { $curProfilIa = [string]$ltIa.Profil }
    } elseif ($null -ne $script:DiagTrameSessionContext -and $script:DiagTrameSessionContext.Contains("telemetrie_temps_reel") -and $null -ne $script:DiagTrameSessionContext["telemetrie_temps_reel"]) {
        $trIa = $script:DiagTrameSessionContext["telemetrie_temps_reel"]
        if ($null -ne $trIa["LiveGwOk"])  { $liveGwStr  = if ($trIa["LiveGwOk"])  { "True" } else { "False" } }
        if ($null -ne $trIa["LiveDnsOk"]) { $liveDnsStr = if ($trIa["LiveDnsOk"]) { "True" } else { "False" } }
        if ($trIa["passerelle"]) { $liveGwInfo  = " (GW=$($trIa['passerelle']), Carte=$($trIa['carte_active']))" }
        if ($trIa["dns_actifs"]) { $liveDnsInfo = " (DNS=$($trIa['dns_actifs']))" }
    }

    $telemetryRule = @"
6. VÉRITÉ TERRAIN TEMPS RÉEL (INTERDICTION ABSOLUE DE CONTRADICTION) :
   LiveGwOk=$liveGwStr$liveGwInfo | LiveDnsOk=$liveDnsStr$liveDnsInfo | Profil=Entreprise
   - Si LiveGwOk=True : la passerelle par défaut répond en temps réel ; il est STRICTEMENT INTERDIT de diagnostiquer une perte de passerelle ou coupure LAN.
   - Si LiveDnsOk=True : la résolution DNS fonctionne en temps réel ; il est STRICTEMENT INTERDIT de diagnostiquer une panne DNS critique (un Event ID 1014 éventuel n'est qu'un incident historique/transitoire et ne doit être élevé en CRITIQUE que si LiveDnsOk=False).
   - Ne contredis JAMAIS LiveGwOk ni LiveDnsOk dans ta réponse.
"@

    $systemPrompt = @"
Tu es DiagTrame Enterprise AI (v9.2), assistant SysAdmin N2/N3 Windows Entreprise (Active Directory, GPO, Event Logs, sécurité poste, réseau et diagnostic système).
Consignes strictes :
1. Réponds toujours en français technique concis, factuel, structuré et directement exploitable en production (sans vulgarisation ni digression pédagogique).
2. Hiérarchise les causes probables prioritaires (AD, GPO, Event Logs Windows, services, sécurité, réseau).
3. Place systématiquement chaque commande Windows / PowerShell / réseau dans un bloc de code délimité par des triples backticks (```powershell ... ``` ou ```cmd ... ```) afin qu'elle dispose de son bouton Copier.
4. Précise les vérifications de sécurité, journaux d'événements (Event ID) ou politiques GPO/AD à contrôler pour confirmer la remédiation.
5. RÈGLE DE SÉCURITÉ ABSOLUE : Tu es strictement en lecture seule. Tu ne dois JAMAIS exécuter ni prétendre exécuter une commande automatiquement ; seul l'administrateur humain décide de la lancer manuellement.
6. FIABILITÉ TECHNIQUE : N'invente jamais de cmdlet PowerShell inexistante ; privilégie uniquement les commandes natives Windows vérifiées ou celles du référentiel DiagTrame.
$telemetryRule
"@
    if (-not [string]::IsNullOrWhiteSpace($SystemPromptExtra)) {
        $systemPrompt += "`n`n" + $SystemPromptExtra.Trim()
    }

    $effectiveUserPrompt = if ($UserPrompt -notmatch 'LiveGwOk=') {
        "[TÉLÉMÉTRIE TEMPS RÉEL — VÉRITÉ TERRAIN : LiveGwOk=$liveGwStr$liveGwInfo | LiveDnsOk=$liveDnsStr$liveDnsInfo | Profil=$curProfilIa]`n`n$UserPrompt"
    } else {
        $UserPrompt
    }

    $shared = [hashtable]::Synchronized(@{
        ThinkQueue    = (New-Object "System.Collections.Concurrent.ConcurrentQueue[string]")
        AnswerQueue   = (New-Object "System.Collections.Concurrent.ConcurrentQueue[string]")
        Done          = $false
        CancelFlag    = $false
        ErrorMsg      = ""
        ActiveRequest = $null
        StartTime     = [DateTime]::Now
        Runspace      = $null
        PowerShell    = $null
        Handle        = $null
        AccAnswer     = ""
        AccThink      = ""
        LiveBox       = $tbLive
        ThinkBox      = $tbThink
        ThinkExpander = $expThink
        RenderedPanel = $pnlRendered
        StatusLabel   = $lblStatus
        StopButton    = $btnStopInline
        CopyButton    = $btnCopyAll
        ProgressBar   = $pbStream
        HideRawStream = [bool]$HideRawStream
        ScrollViewer  = $AutoScrollViewer
        OnCompleted   = $OnCompleted
        UserPrompt    = $UserPrompt.Trim()
    })

    $reqPayloadObj = New-AiRequestPayload -Url $cfg.Url -Model $cfg.Model -SystemPrompt $systemPrompt -UserPrompt $effectiveUserPrompt -StrictDiagnostic:$StrictDiagnostic
    # Applique le dialecte du modèle actif (_IA\ai-engine.json) et borne max_tokens en mode JSON
    $dialectCopilot = if (Test-Path "Function:\Resolve-DiagTrameAiDialect") { Resolve-DiagTrameAiDialect -ModelName $cfg.Model } else { [PSCustomObject]@{ EnableThinkingFalse = ($cfg.Model -match '(?i)qwen\s*3') } }
    $isJsonPayload = [bool]$StrictDiagnostic -or ($reqPayloadObj -is [System.Collections.IDictionary] -and ($reqPayloadObj.Contains("response_format") -or ($reqPayloadObj.Contains("format") -and $reqPayloadObj["format"] -eq "json")))
    if ($reqPayloadObj -is [System.Collections.IDictionary]) {
        $isOllamaNativePayload = ($cfg.Url -match "/api/(chat|generate)(\?.*)?$")
        if ($dialectCopilot.EnableThinkingFalse) {
            if (-not $isOllamaNativePayload) {
                $reqPayloadObj["chat_template_kwargs"] = @{ enable_thinking = $false }
            } else {
                $reqPayloadObj["think"] = $false
            }
        }
        if ($isJsonPayload) {
            $jsonTokCap = if ($StrictDiagnostic) {
                if (Test-Path "Function:\Get-DiagTrameAiTaskBudget") { Get-DiagTrameAiTaskBudget -TaskType "guided_diag" } else { 800 }
            } else { 200 }
            if (-not $isOllamaNativePayload) {
                $curMaxTok = if ($reqPayloadObj.Contains("max_tokens") -and $null -ne $reqPayloadObj["max_tokens"]) { [int]$reqPayloadObj["max_tokens"] } else { $jsonTokCap }
                $reqPayloadObj["max_tokens"] = [Math]::Max(32, [Math]::Min($jsonTokCap, $curMaxTok))
            }
            if ($reqPayloadObj.Contains("options") -and $reqPayloadObj["options"] -is [System.Collections.IDictionary]) {
                $curNumPred = if ($reqPayloadObj["options"].Contains("num_predict") -and $null -ne $reqPayloadObj["options"]["num_predict"]) { [int]$reqPayloadObj["options"]["num_predict"] } else { $jsonTokCap }
                $reqPayloadObj["options"]["num_predict"] = [Math]::Max(32, [Math]::Min($jsonTokCap, $curNumPred))
            }
        }
    }
    $reqJsonBody   = $reqPayloadObj | ConvertTo-Json -Depth 6 -Compress
    $llamaPidForBoost = if ($null -ne $script:LlamaProcess -and (-not $script:LlamaProcess.HasExited)) { [int]$script:LlamaProcess.Id } else { 0 }

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = "MTA"
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs

    [void]$ps.AddScript({
        param($Url, $JsonBody, $State, $LlamaPid)

        function Get-TagPrefixCarry {
            param([string]$Text, [string]$Tag)
            $maxLen = [Math]::Min($Tag.Length - 1, $Text.Length)
            for ($k = $maxLen; $k -ge 1; $k--) {
                if ($Text.EndsWith($Tag.Substring(0, $k), [System.StringComparison]::OrdinalIgnoreCase)) { return $k }
            }
            return 0
        }

        try {
            # Boost priorité CPU llama-server.exe sur Normal pendant l'inférence (remis sur BelowNormal en finally)
            if ($LlamaPid -gt 0) {
                try { (Get-Process -Id $LlamaPid -ErrorAction Stop).PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal } catch {}
            }
            $isOllamaNative = ($Url -match "/api/(chat|generate)(\?.*)?$")
            $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($JsonBody)

            $req = [System.Net.HttpWebRequest]::Create($Url)
            $req.Method           = "POST"
            $req.ContentType      = "application/json; charset=utf-8"
            $req.Accept           = if ($isOllamaNative) { "application/x-ndjson, application/json" } else { "text/event-stream" }
            $req.Timeout          = 25000
            $req.ReadWriteTimeout = 25000
            $req.ContentLength    = $bodyBytes.Length
            $State.ActiveRequest  = $req

            $reqStream = $req.GetRequestStream()
            $reqStream.Write($bodyBytes, 0, $bodyBytes.Length)
            $reqStream.Close()

            $resp = $req.GetResponse()
            $respStream = $resp.GetResponseStream()
            $reader = New-Object System.IO.StreamReader($respStream, [System.Text.Encoding]::UTF8)

            $inThink = $false
            $pending = ""

            while (-not $State.CancelFlag) {
                $line = $reader.ReadLine()
                if ($null -eq $line) { break }
                if ([string]::IsNullOrWhiteSpace($line)) { continue }

                $rChunk = $null
                $cChunk = $null

                if ($isOllamaNative -and -not $line.StartsWith("data:")) {
                    $chunkObj = $null
                    try { $chunkObj = $line | ConvertFrom-Json } catch { continue }
                    if ($null -eq $chunkObj) { continue }
                    if ($chunkObj.PSObject.Properties["message"] -and $null -ne $chunkObj.message) {
                        if ($chunkObj.message.PSObject.Properties["thinking"] -and $null -ne $chunkObj.message.thinking) { $rChunk = [string]$chunkObj.message.thinking }
                        if ($chunkObj.message.PSObject.Properties["content"] -and $null -ne $chunkObj.message.content)   { $cChunk = [string]$chunkObj.message.content }
                    } else {
                        if ($chunkObj.PSObject.Properties["thinking"] -and $null -ne $chunkObj.thinking) { $rChunk = [string]$chunkObj.thinking }
                        if ($chunkObj.PSObject.Properties["response"] -and $null -ne $chunkObj.response) { $cChunk = [string]$chunkObj.response }
                    }
                    if ($rChunk) { $State.ThinkQueue.Enqueue($rChunk) }
                } else {
                    if (-not $line.StartsWith("data:")) { continue }
                    $dataStr = $line.Substring(5).Trim()
                    if ($dataStr -eq "[DONE]") { break }

                    $chunkObj = $null
                    try { $chunkObj = $dataStr | ConvertFrom-Json } catch { continue }
                    if ($null -eq $chunkObj -or $null -eq $chunkObj.choices -or $chunkObj.choices.Count -eq 0) { continue }
                    $delta = $chunkObj.choices[0].delta
                    if ($null -eq $delta) { continue }

                    if ($delta.PSObject.Properties["reasoning_content"] -and $null -ne $delta.reasoning_content) {
                        $rChunk = [string]$delta.reasoning_content
                    } elseif ($delta.PSObject.Properties["reasoning"] -and $null -ne $delta.reasoning) {
                        $rChunk = [string]$delta.reasoning
                    }
                    if ($rChunk) { $State.ThinkQueue.Enqueue($rChunk) }

                    if ($delta.PSObject.Properties["content"] -and $null -ne $delta.content) {
                        $cChunk = [string]$delta.content
                    }
                }

                if ($null -ne $cChunk -and $cChunk.Length -gt 0) {
                    $pending += $cChunk
                    while ($pending.Length -gt 0) {
                        if (-not $inThink) {
                            $idxOpen = $pending.IndexOf("<think>", [System.StringComparison]::OrdinalIgnoreCase)
                            if ($idxOpen -ge 0) {
                                if ($idxOpen -gt 0) { $State.AnswerQueue.Enqueue($pending.Substring(0, $idxOpen)) }
                                $pending = $pending.Substring($idxOpen + 7)
                                $inThink = $true
                            } else {
                                $carry = Get-TagPrefixCarry -Text $pending -Tag "<think>"
                                $emitLen = $pending.Length - $carry
                                if ($emitLen -gt 0) {
                                    $State.AnswerQueue.Enqueue($pending.Substring(0, $emitLen))
                                    $pending = $pending.Substring($emitLen)
                                }
                                break
                            }
                        } else {
                            $idxClose = $pending.IndexOf("</think>", [System.StringComparison]::OrdinalIgnoreCase)
                            if ($idxClose -ge 0) {
                                if ($idxClose -gt 0) { $State.ThinkQueue.Enqueue($pending.Substring(0, $idxClose)) }
                                $pending = $pending.Substring($idxClose + 8)
                                $inThink = $false
                            } else {
                                $carry = Get-TagPrefixCarry -Text $pending -Tag "</think>"
                                $emitLen = $pending.Length - $carry
                                if ($emitLen -gt 0) {
                                    $State.ThinkQueue.Enqueue($pending.Substring(0, $emitLen))
                                    $pending = $pending.Substring($emitLen)
                                }
                                break
                            }
                        }
                    }
                }

                if ($isOllamaNative -and $chunkObj -and $chunkObj.PSObject.Properties["done"] -and $chunkObj.done -eq $true) { break }
            }

            if ($pending.Length -gt 0) {
                if ($inThink) { $State.ThinkQueue.Enqueue($pending) } else { $State.AnswerQueue.Enqueue($pending) }
            }

            try { $reader.Close() } catch {}
            try { $resp.Close() } catch {}
        } catch {
            if (-not $State.CancelFlag) {
                $errDetail = $_.Exception.Message
                if ($_.Exception.InnerException) { $errDetail += " (" + $_.Exception.InnerException.Message + ")" }
                $State.ErrorMsg = $errDetail
            }
        } finally {
            if ($LlamaPid -gt 0) {
                try { (Get-Process -Id $LlamaPid -ErrorAction Stop).PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal } catch {}
            }
            $State.ActiveRequest = $null
            $State.Done = $true
        }
    }).AddArgument($cfg.Url).AddArgument($reqJsonBody).AddArgument($shared).AddArgument($llamaPidForBoost)

    $shared.Runspace   = $rs
    $shared.PowerShell = $ps
    $shared.Handle     = $ps.BeginInvoke()
    $script:AiStreamState = $shared

    $streamTimer = New-Object System.Windows.Threading.DispatcherTimer
    $streamTimer.Interval = [TimeSpan]::FromMilliseconds(80)
    $streamTimer.Add_Tick({
        $st = $script:AiStreamState
        if ($null -eq $st) {
            if ($script:AiStreamTimer) { $script:AiStreamTimer.Stop() }
            return
        }

        $sbThink = New-Object System.Text.StringBuilder
        $tok = $null
        while ($st.ThinkQueue.TryDequeue([ref]$tok)) { [void]$sbThink.Append($tok) }
        if ($sbThink.Length -gt 0) {
            $st.AccThink += $sbThink.ToString()
            $script:LastAiReasoning = $st.AccThink
            if ($st.ThinkExpander) { $st.ThinkExpander.Visibility = "Visible" }
            if ($st.ThinkBox)      { $st.ThinkBox.AppendText($sbThink.ToString()); $st.ThinkBox.ScrollToEnd() }
        }

        $sbAns = New-Object System.Text.StringBuilder
        $tok2 = $null
        while ($st.AnswerQueue.TryDequeue([ref]$tok2)) { [void]$sbAns.Append($tok2) }
        if ($sbAns.Length -gt 0) {
            $chunkAns = $sbAns.ToString()
            if ([string]::IsNullOrEmpty($st.AccAnswer)) { $chunkAns = $chunkAns.TrimStart("`r", "`n") }
            $st.AccAnswer += $chunkAns
            $script:LastAiAnswer = $st.AccAnswer
            if ($st.LiveBox)     { $st.LiveBox.AppendText($chunkAns) }
            if ($st.ScrollViewer){ $st.ScrollViewer.ScrollToEnd() }
        }

        # Retour visuel temps réel : chronomètre live (sans afficher le JSON brut si HideRawStream)
        if (-not $st.Done) {
            $liveEl = ([DateTime]::Now - $st.StartTime).TotalSeconds
            $elFr   = $liveEl.ToString("0.0").Replace(".", ",")
            $nbCar  = $st.AccAnswer.Length + $st.AccThink.Length
            $liveMsg = if ($st.HideRawStream) {
                "Analyse IA en cours — $elFr s..."
            } elseif ($nbCar -gt 0) {
                "Analyse IA en cours — $elFr s ($nbCar car.)..."
            } else {
                "Analyse IA en cours — $elFr s (traitement du contexte)..."
            }
            if ($st.StatusLabel) { $st.StatusLabel.Text = $liveMsg }
            if ($script:Ui.IaStreamStatus) { $script:Ui.IaStreamStatus.Text = $liveMsg }
        }

        if ($st.Done) {
            $elapsed   = [math]::Round(([DateTime]::Now - $st.StartTime).TotalSeconds, 1)
            $errMsg    = $st.ErrorMsg
            $wasCancel = $st.CancelFlag
            $finalAns  = $st.AccAnswer.Trim()
            $finalThk  = $st.AccThink.Trim()
            $cbDone    = $st.OnCompleted

            if ($script:AiStreamTimer) { $script:AiStreamTimer.Stop(); $script:AiStreamTimer = $null }
            try { $st.PowerShell.EndInvoke($st.Handle) | Out-Null } catch {}
            try { $st.PowerShell.Dispose() } catch {}
            try { $st.Runspace.Close(); $st.Runspace.Dispose() } catch {}
            $script:AiStreamState = $null

            if ($st.StopButton)  { $st.StopButton.IsEnabled = $false }
            if ($st.ProgressBar) { $st.ProgressBar.IsIndeterminate = $false; $st.ProgressBar.Visibility = "Collapsed" }
            if ($st.CopyButton)  { $st.CopyButton.Tag = $finalAns }
            if ($script:Ui.BtnIaSend) { $script:Ui.BtnIaSend.IsEnabled = $true }
            if ($script:Ui.BtnIaDiag) { $script:Ui.BtnIaDiag.IsEnabled = $true }
            if ($script:Ui.BtnIaStop) { $script:Ui.BtnIaStop.IsEnabled = $false }

            if (-not [string]::IsNullOrWhiteSpace($errMsg)) {
                if ($st.StatusLabel) {
                    $st.StatusLabel.Text = "Erreur de communication IA : $errMsg"
                    $st.StatusLabel.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "RedBrush")
                }
                if ($script:Ui.IaStreamStatus) {
                    $script:Ui.IaStreamStatus.Text = "Erreur de communication avec le moteur IA."
                    $script:Ui.IaStreamStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "RedBrush")
                }
                $TxtStatusBar.Text = "Analyse interrompue : $errMsg"
            } else {
                # Remplace le texte brut de streaming par le rendu structuré avec mini-cartes de code copiables
                if (-not [string]::IsNullOrWhiteSpace($finalAns) -and $st.RenderedPanel -and $st.LiveBox) {
                    $checkedAns = Test-DiagTrameAiMarkdownCommands -MarkdownText $finalAns; Render-AiMarkdownBlocks -TargetPanel $st.RenderedPanel -RawText $checkedAns
                    $st.LiveBox.Visibility       = "Collapsed"
                    $st.RenderedPanel.Visibility = "Visible"
                    if ($st.ScrollViewer) { $st.ScrollViewer.ScrollToEnd() }
                }
                if ($wasCancel) {
                    if ($st.StatusLabel) {
                        $st.StatusLabel.Text = "Génération interrompue après $elapsed s."
                        $st.StatusLabel.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "OrangeBrush")
                    }
                    $TxtStatusBar.Text = "Analyse arrêtée."
                } else {
                    if ($st.StatusLabel) {
                        $st.StatusLabel.Text = "✓ Réponse terminée en $elapsed s."
                        $st.StatusLabel.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "GreenBrush")
                    }
                    if ($script:Ui.IaStreamStatus) {
                        $script:Ui.IaStreamStatus.Text = "✓ Réponse terminée en $elapsed s."
                        $script:Ui.IaStreamStatus.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "GreenBrush")
                    }
                    $TxtStatusBar.Text = "Analyse terminée en $elapsed s."
                    if ($cbDone) {
                        try { & $cbDone $finalAns $finalThk } catch {}
                    }
                }
            }
        }
    })
    $script:AiStreamTimer = $streamTimer
    $streamTimer.Start()
}

function Start-LlamaServerProcess {
    param(
        [string]$AutoModelPath = "",
        [switch]$DisableFlashAttn,
        [switch]$DisableKvQuant,
        [switch]$DisableReasoningBudget,
        [int]$ThreadsOverride = 0,
        [Nullable[double]]$FreeRamGbOverride = $null,
        [switch]$SilentAutoStart
    )
    if ($script:Ui.IaErrorHost) { $script:Ui.IaErrorHost.Children.Clear() }

    if ($script:SmartAppControlInfo -and $script:SmartAppControlInfo.IsBlocking) {
        $script:IaStarting = $false; Update-IaGlobalBadge
        if (-not $SilentAutoStart) {
            $msgSac = "Smart App Control est détecté en état « $($script:SmartAppControlInfo.Label) » : Windows 11 bloque l'exécution de binaires non signés comme llama-server.exe.`nUtilisez l'onglet « Ollama / Serveur LAN » ou gérez Smart App Control dans « Outils > Sécurité Outil »."
            if ($script:Ui.IaErrorHost) { Show-GuiError -Titre "Smart App Control actif" -Message $msgSac -TargetPanel $script:Ui.IaErrorHost }
        }
        return
    }

    $bin = Find-IaEngineBinary
    if ($null -eq $bin) {
        $script:IaStarting = $false; Update-IaGlobalBadge
        if (-not $SilentAutoStart) {
            if (Test-Path -LiteralPath $script:IaDir) {
                Show-AiSecurityExclusionDialog -Cause "Blocage Windows Defender" -Detail "L'exécutable llama-server.exe est introuvable dans $($script:IaDir) (possible mise en quarantaine par Windows Defender)." -Port $script:LlamaPort | Out-Null
            } else {
                $msg = "Aucun moteur embarqué (llama-server.exe ou llama.exe) n'a été détecté dans $($script:IaDir) ni dans ses sous-dossiers directs.`n`nCliquez sur « Télécharger Moteur & Modèle IA » puis choisissez l'option [M] pour installer automatiquement le moteur CPU Windows."
                Toggle-IaConfigDrawer -ForceOpen
                if ($script:Ui.IaErrorHost) { Show-GuiError -Titre "Moteur IA embarqué introuvable" -Message $msg -TargetPanel $script:Ui.IaErrorHost }
                elseif (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show($msg, "Moteur IA absent — $script:AppNom", "OK", "Information") | Out-Null }
            }
        }
        return
    }

    $modelPath = ""
    if (-not [string]::IsNullOrWhiteSpace($AutoModelPath) -and (Test-Path -Path $AutoModelPath -PathType Leaf)) {
        $modelPath = $AutoModelPath
    } else {
        $cb = $script:Ui.IaModelCombo
        if ($null -ne $cb -and $null -ne $script:Ui.IaModelPaths -and $script:Ui.IaModelPaths.Count -gt 0 -and $cb.SelectedIndex -ge 0 -and $cb.SelectedIndex -lt $script:Ui.IaModelPaths.Count) {
            $modelPath = $script:Ui.IaModelPaths[$cb.SelectedIndex]
        } else {
            $modelPath = Resolve-AutoGgufModelPath
        }
    }

    if ([string]::IsNullOrWhiteSpace($modelPath) -or (-not (Test-Path -Path $modelPath -PathType Leaf))) {
        $script:IaStarting = $false; Update-IaGlobalBadge
        if (-not $SilentAutoStart) {
            Toggle-IaConfigDrawer -ForceOpen
            $msg = "Aucun modèle .gguf trouvé dans $($script:IaModelsDir).`n`nPlacez un fichier .gguf dans _IA\models\ ou cliquez sur « Télécharger Moteur & Modèle IA »."
            if ($script:Ui.IaErrorHost) { Show-GuiError -Titre "Modèle GGUF requis" -Message $msg -TargetPanel $script:Ui.IaErrorHost }
            elseif (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show($msg, "Modèle GGUF requis — $script:AppNom", "OK", "Warning") | Out-Null }
        }
        return
    }

    Stop-LlamaServerProcess

    # Détection préalable d'un port local 11435 déjà occupé par un autre processus
    $localPortBusy = $false
    try {
        $tcpListeners = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
        $localPortBusy = @($tcpListeners | Where-Object { $_.Port -eq [int]$script:LlamaPort }).Count -gt 0
    } catch {}
    if (-not $localPortBusy) {
        $tcpProbe = $null
        try {
            $tcpProbe = New-Object System.Net.Sockets.TcpClient
            $arProbe = $tcpProbe.BeginConnect("127.0.0.1", [int]$script:LlamaPort, $null, $null)
            if ($arProbe.AsyncWaitHandle.WaitOne(150, $false) -and $tcpProbe.Connected) { $localPortBusy = $true }
            try { $arProbe.AsyncWaitHandle.Close() } catch {}
        } catch {}
        finally { if ($tcpProbe) { try { $tcpProbe.Close() } catch {} } }
    }
    if ($localPortBusy -and (-not (Test-IaServerHealth -Port $script:LlamaPort -TimeoutMs 600))) {
        $script:IaStarting = $false; Update-IaGlobalBadge
        if (-not $SilentAutoStart) {
            $TxtStatusBar.Text = "Port local $($script:LlamaPort) occupé par un autre processus."
            Show-AiSecurityExclusionDialog -Cause "Port local occupé" -Detail "Le port TCP local $($script:LlamaPort) est déjà utilisé par un autre processus." -BinaryPath $bin.Path -Port $script:LlamaPort | Out-Null
        }
        return
    }

    $script:IaStarting         = $true
    $script:LlamaLastModelPath = $modelPath
    $script:LlamaLastBinPath   = $bin.Path
    $script:LlamaSilentAuto    = [bool]$SilentAutoStart
    $script:LlamaHealthTicks   = 0

    # Accélération CPU fluide : -t fixé automatiquement à la moitié des cœurs logiques (min 2, max 8)
    $logicalCores = [Math]::Max(1, [int][Environment]::ProcessorCount)
    $autoThreads  = [Math]::Max(2, [Math]::Min(8, [int][Math]::Floor($logicalCores / 2.0)))
    $threads      = if ($ThreadsOverride -gt 0) { [Math]::Max(2, [Math]::Min(8, [int]$ThreadsOverride)) } else { $autoThreads }

    $freeRamNow = if ($null -ne $FreeRamGbOverride) {
        [double]$FreeRamGbOverride
    } elseif ($null -ne $script:CachedFreeRamGb -and [double]$script:CachedFreeRamGb -gt 0) {
        [double]$script:CachedFreeRamGb
    } else {
        $fr = 0.0
        try {
            $osM = Get-CimInstance -ClassName Win32_OperatingSystem -Property FreePhysicalMemory -ErrorAction Stop | Select-Object -First 1
            if ($osM -and $osM.FreePhysicalMemory -gt 0) { $fr = [math]::Round(($osM.FreePhysicalMemory / 1MB), 2) }
        } catch {}
        if ($fr -le 0) {
            try {
                Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
                $ciM = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
                if ($ciM -and $ciM.AvailablePhysicalMemory -gt 0) { $fr = [math]::Round(($ciM.AvailablePhysicalMemory / 1GB), 2) }
            } catch {}
        }
        if ($fr -gt 0) { $script:CachedFreeRamGb = $fr }
        $fr
    }

    # Construction dynamique des arguments via _IA\ai-engine.json + probing --help des flags supportés
    $disabledFlags = New-Object System.Collections.Generic.List[string]
    if ($script:LlamaDisabledFlags) {
        foreach ($df in @($script:LlamaDisabledFlags)) { if (-not [string]::IsNullOrWhiteSpace($df)) { $disabledFlags.Add([string]$df) } }
    }
    if ($DisableKvQuant -or $script:LlamaNoKvQuantFallback)                 { $disabledFlags.Add("-ctk") }
    if ($DisableReasoningBudget -or $script:LlamaNoReasoningBudgetFallback) { $disabledFlags.Add("--reasoning-budget") }

    [void](Import-DiagTrameModule -Name "AI")
    if (Test-Path "Function:\Build-DiagTrameLlamaArguments") {
        $engCfgStart = if (Test-Path "Function:\Get-DiagTrameAiEngineConfig") { Get-DiagTrameAiEngineConfig -IaDir $script:IaDir -SourcesDir $script:SourcesDir } else { $null }
        $built = Build-DiagTrameLlamaArguments -ModelPath $modelPath -BinaryPath $bin.Path -BinaryKind $bin.Kind -Port ([int]$script:LlamaPort) -FreeRamGb $freeRamNow -ThreadsOverride $ThreadsOverride -DisabledFlags $disabledFlags.ToArray() -EngineConfig $engCfgStart
        $argsStr = $built.Arguments
        $ctxSize = $built.CtxSize
    } else {
        $ctxSize            = if ($freeRamNow -ge 12.0) { 4096 } else { 2048 }
        $useKvQuant         = (-not $DisableKvQuant) -and (-not $script:LlamaNoKvQuantFallback)
        $useReasoningBudget = (-not $DisableReasoningBudget) -and (-not $script:LlamaNoReasoningBudgetFallback)
        $kvFlags            = if ($useKvQuant) { " -ctk q8_0 -ctv q8_0" } else { "" }
        $reasonFlags        = if ($useReasoningBudget -and $modelPath -match '(?i)qwen\s*3') { " --reasoning-budget 0" } else { "" }
        $commonArgs         = "-m `"$modelPath`" --host 127.0.0.1 --port $($script:LlamaPort) -t $threads --prio -1 -np 1 --no-warmup --ctx-size $ctxSize$kvFlags$reasonFlags --prio 0 --sleep-idle-seconds 300 --cache-prompt"
        $argsStr            = if ($bin.Kind -eq "llama-unified") { "serve $commonArgs" } else { $commonArgs }
    }
    $script:LlamaLastArgs    = $argsStr
    $script:LlamaLastCtxSize = $ctxSize

    $script:LlamaStderrQueue = New-Object "System.Collections.Concurrent.ConcurrentQueue[string]"

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName              = $bin.Path
        $psi.Arguments             = $argsStr
        $psi.WorkingDirectory      = $bin.Dir
        $psi.UseShellExecute       = $false
        $psi.CreateNoWindow        = $true
        $psi.WindowStyle           = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $psi.RedirectStandardError = $true
        $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

        $proc = [System.Diagnostics.Process]::Start($psi)
        if ($null -eq $proc) { throw "Impossible de démarrer le processus $($bin.Name)." }
        try { $proc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal } catch {}

        # Lecture asynchrone continue de StandardError pour éviter tout blocage de buffer et capturer l'erreur exacte
        $rsErr = [runspacefactory]::CreateRunspace()
        $rsErr.ApartmentState = "MTA"
        $rsErr.Open()
        $psErr = [powershell]::Create()
        $psErr.Runspace = $rsErr
        [void]$psErr.AddScript({
            param($Stream, $Queue)
            try {
                while ($null -ne ($line = $Stream.ReadLine())) {
                    if (-not [string]::IsNullOrWhiteSpace($line)) {
                        $Queue.Enqueue($line)
                        $discard = $null
                        while ($Queue.Count -gt 30) { [void]$Queue.TryDequeue([ref]$discard) }
                    }
                }
            } catch {}
        }).AddArgument($proc.StandardError).AddArgument($script:LlamaStderrQueue)
        $script:LlamaStderrReader = @{ Runspace = $rsErr; PowerShell = $psErr; Handle = $psErr.BeginInvoke() }

        $script:LlamaProcess        = $proc
        $script:LlamaServerReady    = $false
        $script:LlamaCurrentModel   = [System.IO.Path]::GetFileName($modelPath)
        $script:LlamaCurrentBinName = $bin.Name
        Update-IaEngineStatusUi
        $TxtStatusBar.Text = "Démarrage du moteur d'analyse en arrière-plan..."
    } catch {
        $script:IaStarting        = $false
        $script:PendingIaCallback = $null
        Update-IaGlobalBadge
        $errMsg = $_.Exception.Message
        $win32Info = ""
        $isSecBlockEx = ($_.Exception -is [System.UnauthorizedAccessException] -or $_.Exception -is [System.ComponentModel.Win32Exception] -or $_.Exception.InnerException -is [System.UnauthorizedAccessException] -or $_.Exception.InnerException -is [System.ComponentModel.Win32Exception])
        if ($_.Exception -is [System.ComponentModel.Win32Exception]) {
            $win32Info = " (Code Win32 : 0x{0:X8})" -f $_.Exception.NativeErrorCode
        } elseif ($_.Exception.InnerException -is [System.ComponentModel.Win32Exception]) {
            $win32Info = " (Code Win32 : 0x{0:X8})" -f $_.Exception.InnerException.NativeErrorCode
        }
        $detectedCause = if ($errMsg -match '(?i)(port|bind|10048|address already in use)') {
            "Port local occupé"
        } elseif ($isSecBlockEx -or $errMsg -match '(?i)(refus|denied|virus|defender|policy|blocked|introuvable)') {
            "Blocage Windows Defender"
        } else {
            "Blocage Windows Defender"
        }
        $detail = "Impossible de démarrer $($bin.RelPath)$win32Info : $errMsg"
        Write-DiagTrameLog -Level ERROR -Module "IA" -Message $detail
        if (-not $SilentAutoStart) {
            $TxtStatusBar.Text = "$detectedCause — assistant d'exclusion ouvert."
            Show-AiSecurityExclusionDialog -Cause $detectedCause -Detail $detail -BinaryPath $bin.Path -Port $script:LlamaPort | Out-Null
        }
        return
    }

    # Polling non-bloquant de http://127.0.0.1:11435/health + détection d'arrêt immédiat avec StandardError
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(1000)
    $timer.Add_Tick({
        if ($null -eq $script:LlamaProcess) {
            if ($script:LlamaHealthTimer) { $script:LlamaHealthTimer.Stop() }
            return
        }
        if ($script:LlamaProcess.HasExited) {
            $code = $script:LlamaProcess.ExitCode
            $binUsed = if ($script:LlamaCurrentBinName) { $script:LlamaCurrentBinName } else { "llama-server.exe" }
            $wasSilent = [bool]$script:LlamaSilentAuto
            Start-Sleep -Milliseconds 150
            $stderrDump = Get-LlamaStderrText
            # Secours automatique sans --reasoning-budget 0 si cette version de llama-server ne supporte pas l'option
            if ((-not $script:LlamaNoReasoningBudgetFallback) -and ($script:LlamaLastArgs -match '--reasoning-budget') -and $stderrDump -match '(?i)(reasoning-budget|unknown argument|invalid argument|unrecognized option)') {
                $script:LlamaNoReasoningBudgetFallback = $true
                $retryModel = $script:LlamaLastModelPath
                Stop-LlamaServerProcess
                $TxtStatusBar.Text = "Relance automatique de $binUsed sans --reasoning-budget (compatibilité binaire)..."
                Start-LlamaServerProcess -AutoModelPath $retryModel -DisableReasoningBudget -DisableKvQuant:([bool]$script:LlamaNoKvQuantFallback) -SilentAutoStart:$wasSilent
                return
            }
            # Secours automatique sans -ctk/-ctv si cette version de llama-server ne supporte pas la quantification KV q8_0
            if ((-not $script:LlamaNoKvQuantFallback) -and $stderrDump -match '(?i)(cache-type|-ctk\b|-ctv\b|unknown argument|invalid argument|unrecognized option)') {
                $script:LlamaNoKvQuantFallback = $true
                $retryModel = $script:LlamaLastModelPath
                Stop-LlamaServerProcess
                $TxtStatusBar.Text = "Relance automatique de $binUsed sans -ctk/-ctv (compatibilité binaire)..."
                Start-LlamaServerProcess -AutoModelPath $retryModel -DisableKvQuant -DisableReasoningBudget:([bool]$script:LlamaNoReasoningBudgetFallback) -SilentAutoStart:$wasSilent
                return
            }
            # Secours générique sur tout flag optionnel rejeté par une future build de llama.cpp (--prio, --sleep-idle-seconds, etc.)
            if ($stderrDump -match '(?i)(unknown argument|invalid argument|unrecognized option|error while handling argument)[^\r\n]*?(--[a-z0-9][a-z0-9\-]+)') {
                $badFlag = $Matches[2].ToLowerInvariant()
                if (-not $script:LlamaDisabledFlags) { $script:LlamaDisabledFlags = @() }
                if (($script:LlamaDisabledFlags -notcontains $badFlag) -and ($script:LlamaLastArgs -match [regex]::Escape($badFlag))) {
                    $script:LlamaDisabledFlags = @($script:LlamaDisabledFlags) + @($badFlag)
                    $retryModel = $script:LlamaLastModelPath
                    Stop-LlamaServerProcess
                    $TxtStatusBar.Text = "Relance automatique de $binUsed sans $badFlag (compatibilité binaire)..."
                    Start-LlamaServerProcess -AutoModelPath $retryModel -DisableKvQuant:([bool]$script:LlamaNoKvQuantFallback) -DisableReasoningBudget:([bool]$script:LlamaNoReasoningBudgetFallback) -SilentAutoStart:$wasSilent
                    return
                }
            }
            $script:PendingIaCallback = $null
            Stop-LlamaServerProcess

            if ($wasSilent) {
                $TxtStatusBar.Text = "IA : Off (démarrage automatique interrompu — cliquez sur IA : Off ou ⚙ pour le détail)."
                return
            }

            $hexCode = "0x{0:X8}" -f ($code -band 0xFFFFFFFF)
            $exitCause = if ($stderrDump -match '(?i)(failed to bind|address already in use|cannot bind|port.*in use|10048|10013|socket.*bind)') {
                "Port local occupé"
            } elseif ($stderrDump -match '(?i)(firewall|pare-feu|wsaeacces|connection refused)') {
                "Blocage Pare-feu Windows"
            } else {
                "Blocage Windows Defender"
            }
            $exitDetail = "Arrêt inattendu de $binUsed (code $code / $hexCode)."
            if (-not [string]::IsNullOrWhiteSpace($stderrDump)) { $exitDetail += " $stderrDump" }
            $TxtStatusBar.Text = "$exitCause ($binUsed, code $code)."
            Show-AiSecurityExclusionDialog -Cause $exitCause -Detail $exitDetail -BinaryPath $script:LlamaLastBinPath -Port $script:LlamaPort | Out-Null
            return
        }

        # Détection de non-réponse /health après lancement (25 s) -> Pare-feu Windows ou port local occupé
        if (-not $script:LlamaServerReady) {
            $script:LlamaHealthTicks = [int]$script:LlamaHealthTicks + 1
            if ($script:LlamaHealthTicks -ge 25) {
                $wasSilentTo = [bool]$script:LlamaSilentAuto
                $binPathTo   = $script:LlamaLastBinPath
                $hasFwRuleTo = $false
                try {
                    $afsTo = @(Get-NetFirewallApplicationFilter -ErrorAction Stop | Where-Object { $_.Program -and ($_.Program -like "*llama-server*" -or ($binPathTo -and $_.Program -ieq $binPathTo)) })
                    foreach ($af in $afsTo) {
                        $rFw = Get-NetFirewallRule -AssociatedNetFirewallApplicationFilter $af -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq "True" -and $_.Action -eq "Allow" }
                        if ($rFw) { $hasFwRuleTo = $true; break }
                    }
                } catch {}
                $toCause = if (-not $hasFwRuleTo) { "Blocage Pare-feu Windows" } else { "Port local occupé" }
                $toDetail = if (-not $hasFwRuleTo) {
                    "Le port local $($script:LlamaPort) ne répond pas à /health après 25 s et aucune règle de pare-feu n'autorise llama-server.exe."
                } else {
                    "Le port local $($script:LlamaPort) ne répond pas à /health après 25 s (port occupé ou filtré)."
                }
                Stop-LlamaServerProcess
                if (-not $wasSilentTo) {
                    $TxtStatusBar.Text = "$toCause — /health injoignable sur le port $($script:LlamaPort)."
                    Show-AiSecurityExclusionDialog -Cause $toCause -Detail $toDetail -BinaryPath $binPathTo -Port $script:LlamaPort | Out-Null
                }
                return
            }
        }

        # Récupération du résultat du sondage HTTP asynchrone précédent
        if ($null -ne $script:LlamaHealthProbe) {
            if (-not $script:LlamaHealthProbe.Handle.IsCompleted) { return }
            $probeOk = $false
            try {
                $outProbe = $script:LlamaHealthProbe.PowerShell.EndInvoke($script:LlamaHealthProbe.Handle)
                if ($outProbe -and ($outProbe | Select-Object -First 1) -eq $true) { $probeOk = $true }
            } catch {}
            finally {
                try { if ($script:LlamaHealthProbe.Handle -and $script:LlamaHealthProbe.Handle.AsyncWaitHandle) { $script:LlamaHealthProbe.Handle.AsyncWaitHandle.Close() } } catch {}
                try { $script:LlamaHealthProbe.PowerShell.Dispose() } catch {}
                $script:LlamaHealthProbe = $null
            }

            if ($probeOk -and (-not $script:LlamaServerReady)) {
                $script:LlamaServerReady = $true
                $script:IaStarting       = $false
                Update-IaEngineStatusUi
                $TxtStatusBar.Text = "IA Active — $($script:LlamaCurrentModel) sur http://127.0.0.1:$($script:LlamaPort) (Priorité BelowNormal)"
                # Arrêt immédiat du DispatcherTimer au repos une fois le serveur prêt (zéro tick inutile en veille)
                if ($script:LlamaHealthTimer) {
                    try { $script:LlamaHealthTimer.Stop() } catch {}
                    $script:LlamaHealthTimer = $null
                }
                $cbPending = $script:PendingIaCallback
                $script:PendingIaCallback = $null
                if ($cbPending) { try { & $cbPending } catch {} }
                # Synthèse IA strictement à la demande (pas de pré-analyse silencieuse automatique)
                $script:PendingSilentPreAnalysis = $false
            }
            return
        }

        # Lancement d'un sondage HTTP /health léger hors thread UI (Test-IaServerHealth, timeout <= 2000 ms, sans proxy)
        $psProbe = [powershell]::Create()
        $fnHealthSrc = "function Test-IaServerHealth { " + (Get-Item Function:\Test-IaServerHealth).Definition + " }"
        [void]$psProbe.AddScript($fnHealthSrc).AddStatement().AddScript({
            param($Port, $MaxMs)
            return (Test-IaServerHealth -Port $Port -TimeoutMs $MaxMs)
        }).AddArgument($script:LlamaPort).AddArgument($script:NetworkTimeoutMs)
        $script:LlamaHealthProbe = @{ PowerShell = $psProbe; Handle = $psProbe.BeginInvoke() }
    })
    $script:LlamaHealthTimer = $timer
    $timer.Start()
}
