# Module UI : View.AI.ps1 — Extrait automatiquement par AST

function Render-AiDiagnosticJsonResult {
    param(
        [System.Windows.Controls.StackPanel]$TargetPanel,
        [string]$RawAiText
    )
    if ($null -eq $TargetPanel) { return }
    $parsed = ConvertFrom-AiDiagnosticJson -RawText $RawAiText
    if (-not $parsed.Ok) {
        # Secours propre (plat & neutre) : masque le JSON/texte brut derrière un lien discret « Voir JSON brut »
        $fbCard = New-Object System.Windows.Controls.Border
        $fbCard.Name = "AiJsonFallbackBanner"
        $fbCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "AiStreamBannerBgBrush")
        $fbCard.BorderThickness = New-Object System.Windows.Thickness(0)
        $fbCard.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $fbCard.Padding         = New-Object System.Windows.Thickness(14, 12, 14, 12)
        $fbCard.Margin          = New-Object System.Windows.Thickness(0, 4, 0, 10)

        $spFb = New-Object System.Windows.Controls.StackPanel
        $gFbTop = New-Object System.Windows.Controls.Grid
        $fc0 = New-Object System.Windows.Controls.ColumnDefinition; $fc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $fc1 = New-Object System.Windows.Controls.ColumnDefinition; $fc1.Width = [System.Windows.GridLength]::Auto
        [void]$gFbTop.ColumnDefinitions.Add($fc0); [void]$gFbTop.ColumnDefinitions.Add($fc1)

        $spFbTxt = New-Object System.Windows.Controls.StackPanel; $spFbTxt.VerticalAlignment = "Center"
        [void]$spFbTxt.Children.Add((New-AppleText -Text "Impossible de structurer la réponse IA en cartes d'action" -Size 12.5 -Weight "SemiBold" -ColorKey "OrangeBrush"))
        [void]$spFbTxt.Children.Add((New-AppleText -Text "Le modèle n'a pas renvoyé un objet JSON exploitable." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
        [System.Windows.Controls.Grid]::SetColumn($spFbTxt, 0); [void]$gFbTop.Children.Add($spFbTxt)

        $pnlRawJson = New-Object System.Windows.Controls.Border
        $pnlRawJson.Name = "PnlRawAiJson"
        $pnlRawJson.Visibility = "Collapsed"
        $pnlRawJson.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
        $pnlRawJson.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $pnlRawJson.BorderThickness = New-Object System.Windows.Thickness(1)
        $pnlRawJson.CornerRadius    = New-Object System.Windows.CornerRadius(8)
        $pnlRawJson.Padding         = New-Object System.Windows.Thickness(10, 8, 10, 8)
        $pnlRawJson.Margin          = New-Object System.Windows.Thickness(0, 10, 0, 0)

        $tbRaw = New-Object System.Windows.Controls.TextBox
        $tbRaw.IsReadOnly = $true; $tbRaw.BorderThickness = New-Object System.Windows.Thickness(0)
        $tbRaw.Background = [System.Windows.Media.Brushes]::Transparent
        $tbRaw.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush")
        $tbRaw.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $tbRaw.FontSize = 11.5
        $tbRaw.TextWrapping = "Wrap"; $tbRaw.MaxHeight = 240; $tbRaw.VerticalScrollBarVisibility = "Auto"
        $tbRaw.Text = [string]$parsed.Raw
        $pnlRawJson.Child = $tbRaw

        $btnRawJson = New-Object System.Windows.Controls.Button
        $btnRawJson.Name    = "BtnShowRawJson"
        $btnRawJson.Content = "Voir JSON brut"
        $btnRawJson.Style   = $Window.FindResource("FlatToolbarButtonStyle")
        $btnRawJson.FontSize = 11.5
        $btnRawJson.Padding  = New-Object System.Windows.Thickness(8, 4, 8, 4)
        $btnRawJson.VerticalAlignment = "Center"
        $btnRawJson.Margin  = New-Object System.Windows.Thickness(10, 0, 0, 0)
        $btnRawJson.Tag     = $pnlRawJson
        $btnRawJson.Add_Click({
            param($s, $e)
            $box = $s.Tag
            if ($box.Visibility -eq "Visible") {
                $box.Visibility = "Collapsed"
                $s.Content      = "Voir JSON brut"
            } else {
                $box.Visibility = "Visible"
                $s.Content      = "Masquer JSON brut"
            }
        })
        [System.Windows.Controls.Grid]::SetColumn($btnRawJson, 1); [void]$gFbTop.Children.Add($btnRawJson)

        [void]$spFb.Children.Add($gFbTop)
        [void]$spFb.Children.Add($pnlRawJson)
        $fbCard.Child = $spFb

        $script:Ui.LastRawJsonToggleBtn = $btnRawJson
        $script:Ui.LastRawJsonPanel     = $pnlRawJson
        $TargetPanel.Children.Clear()
        [void]$TargetPanel.Children.Add($fbCard)
        return
    }

    $TargetPanel.Children.Clear()
    # Épuration anti-doublon : masque les alertes locales au-dessus dès que les cartes IA sont affichées
    if ($script:Ui.LocalAlertsContainer -and ($null -eq $script:Ui.ExpressIaPanel -or $TargetPanel -eq $script:Ui.ExpressIaPanel)) {
        $script:Ui.LocalAlertsContainer.Visibility = "Collapsed"
    }

    $data = $parsed.Data
    $resumeRaw = if ($data.PSObject.Properties["resume_global"] -and $data.resume_global) { ([string]$data.resume_global -replace '\s+', ' ').Trim() } else { "Analyse IA terminée." }
    # Synthèse executive concise (1 phrase directe)
    $resumeExec = if ($resumeRaw -match '^([^.!?]+[.!?])') { $Matches[1].Trim() } else { $resumeRaw }
    $rawProbs  = if ($data.PSObject.Properties["problemes"] -and $data.problemes) { @($data.problemes) } else { @() }

    # Tri des cartes d'action 1 clic par gravité : Critique (0) -> Avertissement/Alerte (1) -> Info (2)
    $probs = @($rawProbs | Sort-Object @{
        Expression = {
            $g = if ($_.gravite) { [string]$_.gravite } else { "Info" }
            if ($g -match '(?i)Critique') { 0 }
            elseif ($g -match '(?i)Avertissement|Alerte') { 1 }
            else { 2 }
        }
    })

    # Bandeau de Synthèse Executive épuré (résumé 1 ligne sans carré de double score XX / 100)
    $hdrCard = New-Object System.Windows.Controls.Border
    $hdrCard.Name = "AiExecSummaryBanner"
    $hdrCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "AiStreamBannerBgBrush")
    $hdrCard.BorderThickness = New-Object System.Windows.Thickness(0)
    $hdrCard.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $hdrCard.Padding         = New-Object System.Windows.Thickness(14, 11, 14, 11)
    $hdrCard.Margin          = New-Object System.Windows.Thickness(0, 4, 0, 10)
    $gTop = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::Auto
    [void]$gTop.ColumnDefinitions.Add($c0); [void]$gTop.ColumnDefinitions.Add($c1)

    $spRes = New-Object System.Windows.Controls.StackPanel; $spRes.VerticalAlignment = "Center"
    $nbCrit = @($probs | Where-Object { $_.gravite -match '(?i)Critique' }).Count
    $critTag = if ($nbCrit -gt 0) { " • $nbCrit critique(s)" } else { "" }
    [void]$spRes.Children.Add((New-AppleText -Text $resumeExec -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,2"))
    [void]$spRes.Children.Add((New-AppleText -Text "$($probs.Count) action(s) recommandée(s)$critTag" -Size 11.5 -ColorKey "TextSecondaryBrush"))
    [System.Windows.Controls.Grid]::SetColumn($spRes, 0); [void]$gTop.Children.Add($spRes)

    $validInternal = @("FlushDNS","ResetProxy","BackupResetHosts","ResetWindowsUpdate","RestartNetAdapter","DISM_SFC","GpUpdate","ResetSpooler","RestartSpooler","CleanTemp")
    $lowRiskActions = @($probs | Where-Object {
        $_.type_action -ieq "Interne" -and $_.risque -ieq "Faible" -and ($validInternal -contains $_.action_interne)
    } | ForEach-Object { [string]$_.action_interne } | Select-Object -Unique)

    if ($lowRiskActions.Count -gt 0) {
        $btnFixAllLow = New-Object System.Windows.Controls.Button
        $btnFixAllLow.Content = "Tout réparer (risque faible : $($lowRiskActions.Count))"
        $btnFixAllLow.Style   = $Window.FindResource("SuccessButtonStyle")
        $btnFixAllLow.FontSize = 11.5; $btnFixAllLow.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6)
        $btnFixAllLow.VerticalAlignment = "Center"; $btnFixAllLow.Margin = New-Object System.Windows.Thickness(12, 0, 0, 0)
        $btnFixAllLow.Tag = $lowRiskActions
        $btnFixAllLow.Add_Click({
            param($s, $e)
            $acts = @($s.Tag)
            $msgC = "Exécuter automatiquement ces $($acts.Count) réparation(s) interne(s) de risque faible ?`n`n• " + ($acts -join "`n• ")
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                if ([System.Windows.MessageBox]::Show($msgC, "Tout réparer (risque faible) — $script:AppNom", "YesNo", "Question") -ne "Yes") { return }
            }
            Start-AsyncTask -StatusMessage "Exécution des réparations automatiques (risque faible)..." -Arguments @{ Actions = $acts; BaseDir = $script:ScriptDir } -WorkBlock {
                param($Actions, $BaseDir)
                $swBatch = [System.Diagnostics.Stopwatch]::StartNew()
                $bilan = New-Object System.Collections.Generic.List[object]
                foreach ($a in $Actions) {
                    $r = Invoke-ActionAutoBackend -Action $a -BaseDir $BaseDir
                    $bilan.Add([PSCustomObject]@{ Action = $a; Ok = $r.Ok; Message = $r.Message; BannerMessage = $r.BannerMessage; DurationLabel = $r.DurationLabel })
                }
                $swBatch.Stop()
                $totFr = ([Math]::Round($swBatch.Elapsed.TotalSeconds, 1)).ToString("0.0").Replace(".", ",")
                return [PSCustomObject]@{ Items = $bilan.ToArray(); DurationLabel = "Terminé en $totFr s" }
            } -OnComplete {
                param($raw)
                $pack = $raw | Select-Object -First 1
                $items = if ($pack -and $pack.PSObject.Properties["Items"]) { @($pack.Items) } else { @($raw) }
                $durLbl = if ($pack -and $pack.PSObject.Properties["DurationLabel"]) { [string]$pack.DurationLabel } else { "Terminé en 0,0 s" }
                $lines = @($items | ForEach-Object { "[$(if ($_.Ok){'OK'}else{'ÉCHEC'})] $($_.Action) : $($_.Message)" })
                $dismBanner = ($items | Where-Object { $_.BannerMessage -match 'Magasin Windows sain' } | Select-Object -First 1).BannerMessage
                if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                    [System.Windows.MessageBox]::Show(($lines -join "`n`n"), "Bilan — Tout réparer ($durLbl)", "OK", "Information") | Out-Null
                }
                $TxtStatusBar.Text = if ($dismBanner) { "$dismBanner • Réparations risque faible ($($items.Count)) — $durLbl." } else { "Réparations risque faible terminées ($($items.Count) action(s)) — $durLbl." }
            }
        })
        [System.Windows.Controls.Grid]::SetColumn($btnFixAllLow, 1); [void]$gTop.Children.Add($btnFixAllLow)
    }

    $hdrCard.Child = $gTop
    [void]$TargetPanel.Children.Add($hdrCard)

    # Lignes d'anomalies IA ultra-compactes en accordéon dépliable (fermées par défaut)
    # Les cartes AVERTISSEMENT de risque faible sont repliées par défaut sous un lien discret
    $script:Ui.LastAiAccordions       = New-Object System.Collections.Generic.List[object]
    $script:Ui.BtnToggleMinorWarnings = $null
    $script:Ui.PnlMinorAiWarnings     = $null
    $minorWarnPanel = New-Object System.Windows.Controls.StackPanel
    $minorWarnPanel.Name       = "PnlMinorAiWarnings"
    $minorWarnPanel.Visibility = "Collapsed"
    $minorWarnPanel.Margin     = New-Object System.Windows.Thickness(0, 4, 0, 0)
    $minorWarnCount = 0

    foreach ($p in $probs) {
        $grav = if ($p.gravite) { [string]$p.gravite } else { "Info" }
        $risq = if ($p.risque)  { [string]$p.risque }  else { "Moyen" }
        $typ  = if ($p.type_action) { [string]$p.type_action } else { "Manuel" }
        $actI = if ($p.action_interne) { [string]$p.action_interne } else { "Aucune" }
        $cmdP = if ($p.commande_ps) { [string]$p.commande_ps } else { "" }

        $barColorKey = if ($grav -match "(?i)Critique") { "RedBrush" } elseif ($grav -match "(?i)Avertissement|Alerte|Moyen") { "OrangeBrush" } else { "AccentBrush" }
        $lvlBadge    = if ($grav -match "(?i)Critique") { "CRITIQUE" } elseif ($grav -match "(?i)Avertissement|Alerte|Moyen") { "ALERTE" } else { "INFO" }
        $risqLvl     = if ($risq -match "(?i)Eleve|Élevé") { "CRITIQUE" } elseif ($risq -match "(?i)Moyen") { "ALERTE" } else { "OK" }

        $accBorder = New-Object System.Windows.Controls.Border
        $accBorder.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
        $accBorder.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $accBorder.BorderThickness = New-Object System.Windows.Thickness(1)
        $accBorder.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $accBorder.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 7)
        $accBorder.ClipToBounds    = $true

        $accGrid = New-Object System.Windows.Controls.Grid
        $ag0 = New-Object System.Windows.Controls.ColumnDefinition; $ag0.Width = New-Object System.Windows.GridLength(4)
        $ag1 = New-Object System.Windows.Controls.ColumnDefinition; $ag1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        [void]$accGrid.ColumnDefinitions.Add($ag0); [void]$accGrid.ColumnDefinitions.Add($ag1)

        # Fine barre verticale colorée à gauche (Rouge Critique, Orange Moyen/Alerte, Bleu Info)
        $leftBar = New-Object System.Windows.Controls.Border
        $leftBar.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, $barColorKey)
        [System.Windows.Controls.Grid]::SetColumn($leftBar, 0); [void]$accGrid.Children.Add($leftBar)

        $spBody = New-Object System.Windows.Controls.StackPanel
        $spBody.Margin = New-Object System.Windows.Thickness(12, 8, 10, 8)
        [System.Windows.Controls.Grid]::SetColumn($spBody, 1)

        # Panneau dépliable (fermé par défaut — créé avant la ligne header pour liaison directe avec le bouton Détails ▾)
        $pnlDetails = New-Object System.Windows.Controls.StackPanel
        $pnlDetails.Visibility = "Collapsed"
        $pnlDetails.Margin     = New-Object System.Windows.Thickness(0, 8, 0, 2)

        $pnlCmdOut = New-Object System.Windows.Controls.StackPanel
        $pnlCmdOut.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)

        # Ligne compacte unique (toujours visible) : Badge gravité + Titre court | Action rapide + Détails ▾
        $hdrRow = New-Object System.Windows.Controls.Grid
        $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
        [void]$hdrRow.ColumnDefinitions.Add($hc0); [void]$hdrRow.ColumnDefinitions.Add($hc1)

        $lTop = New-Object System.Windows.Controls.StackPanel; $lTop.Orientation = "Horizontal"; $lTop.VerticalAlignment = "Center"; $lTop.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
        [void]$lTop.Children.Add((New-UiBadge -Text $grav.ToUpper() -Level $lvlBadge))
        $lblTitle = New-AppleText -Text ([string]$p.titre) -Size 13 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "9,0,0,0"
        $lblTitle.VerticalAlignment = "Center"
        [void]$lTop.Children.Add($lblTitle)
        [System.Windows.Controls.Grid]::SetColumn($lTop, 0); [void]$hdrRow.Children.Add($lTop)

        $rBtns = New-Object System.Windows.Controls.StackPanel; $rBtns.Orientation = "Horizontal"; $rBtns.VerticalAlignment = "Center"; $rBtns.HorizontalAlignment = "Right"

        $btnToggleDet = New-Object System.Windows.Controls.Button
        $btnToggleDet.Content = "Détails ▾"
        $btnToggleDet.Style   = $Window.FindResource("FlatToolbarButtonStyle")
        $btnToggleDet.FontSize = 11.5
        $btnToggleDet.Padding  = New-Object System.Windows.Thickness(8, 4, 8, 4)
        $btnToggleDet.Tag      = $pnlDetails
        $btnToggleDet.Add_Click({
            param($s, $e)
            $det = $s.Tag
            if ($det.Visibility -eq "Visible") {
                $det.Visibility = "Collapsed"
                $s.Content      = "Détails ▾"
            } else {
                $det.Visibility = "Visible"
                $s.Content      = "Masquer ▴"
            }
        })

        if ($typ -ieq "Interne" -and ($validInternal -contains $actI)) {
            $btnAuto = New-Object System.Windows.Controls.Button
            $btnAuto.Content = "Réparer"
            $btnAuto.Style   = $Window.FindResource("SuccessButtonStyle")
            $btnAuto.Padding = New-Object System.Windows.Thickness(11, 4, 11, 4); $btnAuto.FontSize = 11.5; $btnAuto.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
            $btnAuto.Tag = $actI
            $btnAuto.Add_Click({ param($s,$e) Invoke-GuiRepairAction -ActionCode ([string]$s.Tag) -LabelAffichage "Réparation IA ($($s.Tag))" })
            [void]$rBtns.Children.Add($btnAuto)
        } elseif ($typ -ieq "CommandePS" -and (-not [string]::IsNullOrWhiteSpace($cmdP))) {
            $bExecQuick = New-Object System.Windows.Controls.Button
            $bExecQuick.Content = "Exécuter"
            $bExecQuick.Style   = $Window.FindResource("SecondaryButtonStyle")
            $bExecQuick.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4); $bExecQuick.FontSize = 11.5; $bExecQuick.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
            $bExecQuick.Tag = [PSCustomObject]@{ Cmd = $cmdP; OutPanel = $pnlCmdOut; DetailsPanel = $pnlDetails; ToggleBtn = $btnToggleDet; Titre = [string]$p.titre; Risque = $risq }
            $bExecQuick.Add_Click({
                param($s, $e)
                $info = $s.Tag
                $ask = "CONFIRMATION REQUISE — Risque : $($info.Risque)`n`nVoulez-vous vraiment exécuter cette commande PowerShell proposée par l'IA ?`n`n$($info.Cmd)"
                if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                    if ([System.Windows.MessageBox]::Show($ask, "Exécuter cette réparation — $script:AppNom", "YesNo", "Warning") -ne "Yes") { return }
                }
                # Déplie automatiquement l'accordéon pour afficher le résultat d'exécution
                $info.DetailsPanel.Visibility = "Visible"
                $info.ToggleBtn.Content       = "Masquer ▴"
                $info.OutPanel.Children.Clear()
                $script:Ui.LastExecOutPanel = $info.OutPanel
                Start-AsyncTask -StatusMessage "Exécution de la réparation : $($info.Titre)..." -ErrorPanel $info.OutPanel -Arguments @{ Cmd = $info.Cmd; BaseDir = $script:ScriptDir } -WorkBlock {
                    param($Cmd, $BaseDir)
                    return (Invoke-ActionAutoBackend -Action "RunCustomPs" -BaseDir $BaseDir -ParamExtra $Cmd)
                } -OnComplete {
                    param($raw)
                    $r = $raw | Select-Object -First 1
                    $durLbl = if ($r -and $r.PSObject.Properties["DurationLabel"] -and $r.DurationLabel) { [string]$r.DurationLabel } else { "Terminé en 0,0 s" }
                    $cRes = New-UiCard -BgKey "CardSubtleBgBrush" -BorderKey $(if ($r.Ok) { "GreenBrush" } else { "RedBrush" }) -Margin "0,6,0,0"
                    $cRes.Padding = New-Object System.Windows.Thickness(10, 8, 10, 8)
                    $spR = New-Object System.Windows.Controls.StackPanel
                    [void]$spR.Children.Add((New-AppleText -Text $(if ($r.Ok) { "✓ Résultat d'exécution — $durLbl" } else { "✕ Erreur d'exécution — $durLbl" }) -Size 11.5 -Weight "SemiBold" -ColorKey $(if ($r.Ok) { "GreenBrush" } else { "RedBrush" }) -Margin "0,0,0,4"))
                    [void]$spR.Children.Add((New-AppleText -Text $r.Message -Size 11.5 -ColorKey "TextPrimaryBrush" -Mono))
                    $cRes.Child = $spR
                    if ($script:Ui.LastExecOutPanel) { $script:Ui.LastExecOutPanel.Children.Clear(); [void]$script:Ui.LastExecOutPanel.Children.Add($cRes) }
                    $TxtStatusBar.Text = "Réparation exécutée — $durLbl."
                }
            })
            [void]$rBtns.Children.Add($bExecQuick)
        }

        [void]$rBtns.Children.Add($btnToggleDet)
        [System.Windows.Controls.Grid]::SetColumn($rBtns, 1); [void]$hdrRow.Children.Add($rBtns)
        [void]$spBody.Children.Add($hdrRow)

        # Contenu déplié : Badge de Risque + Explication complète + Encadré monospace commande + Résultat
        $sepDet = New-Object System.Windows.Controls.Border; $sepDet.Height = 1; $sepDet.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush"); $sepDet.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
        [void]$pnlDetails.Children.Add($sepDet)

        $metaRow = New-Object System.Windows.Controls.StackPanel; $metaRow.Orientation = "Horizontal"; $metaRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
        [void]$metaRow.Children.Add((New-UiBadge -Text "Risque : $risq" -Level $risqLvl))
        $typeInfoTxt = if ($typ -ieq "Interne" -and ($validInternal -contains $actI)) { "   •   Action interne sécurisée ($actI)" } elseif ($typ -ieq "CommandePS") { "   •   Commande PowerShell (confirmation requise)" } else { "   •   Action manuelle recommandée" }
        [void]$metaRow.Children.Add((New-AppleText -Text $typeInfoTxt -Size 11.5 -ColorKey "TextSecondaryBrush"))
        [void]$pnlDetails.Children.Add($metaRow)

        if ($p.explication) {
            [void]$pnlDetails.Children.Add((New-AppleText -Text ([string]$p.explication) -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,8"))
        }

        if (-not [string]::IsNullOrWhiteSpace($cmdP)) {
            $cBox = New-Object System.Windows.Controls.Border
            $cBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
            $cBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
            $cBox.BorderThickness = New-Object System.Windows.Thickness(1)
            $cBox.CornerRadius = New-Object System.Windows.CornerRadius(8); $cBox.Padding = New-Object System.Windows.Thickness(10, 7, 10, 8)
            $gCmd = New-Object System.Windows.Controls.Grid
            $cc0 = New-Object System.Windows.Controls.ColumnDefinition; $cc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $cc1 = New-Object System.Windows.Controls.ColumnDefinition; $cc1.Width = [System.Windows.GridLength]::Auto
            [void]$gCmd.ColumnDefinitions.Add($cc0); [void]$gCmd.ColumnDefinitions.Add($cc1)

            $tbCmd = New-Object System.Windows.Controls.TextBox
            $tbCmd.IsReadOnly = $true; $tbCmd.BorderThickness = New-Object System.Windows.Thickness(0); $tbCmd.Background = [System.Windows.Media.Brushes]::Transparent
            $tbCmd.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush")
            $tbCmd.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $tbCmd.FontSize = 11.5; $tbCmd.TextWrapping = "Wrap"; $tbCmd.VerticalAlignment = "Center"
            $tbCmd.Text = $cmdP
            [System.Windows.Controls.Grid]::SetColumn($tbCmd, 0); [void]$gCmd.Children.Add($tbCmd)

            $bCopyPs = New-Object System.Windows.Controls.Button; $bCopyPs.Content = "Copier"; $bCopyPs.Style = $Window.FindResource("CopySmallButtonStyle"); $bCopyPs.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0); $bCopyPs.VerticalAlignment = "Center"; $bCopyPs.Tag = $cmdP
            $bCopyPs.Add_Click({ param($s,$e) try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié" } catch {} })
            [System.Windows.Controls.Grid]::SetColumn($bCopyPs, 1); [void]$gCmd.Children.Add($bCopyPs)

            $cBox.Child = $gCmd
            [void]$pnlDetails.Children.Add($cBox)
        }
        [void]$pnlDetails.Children.Add($pnlCmdOut)

        [void]$spBody.Children.Add($pnlDetails)
        [void]$accGrid.Children.Add($spBody)
        $accBorder.Child = $accGrid

        $isMinorWarn = ($grav -match '(?i)Avertissement|Alerte') -and ($risq -match '(?i)^Faible$')
        if ($isMinorWarn) {
            [void]$minorWarnPanel.Children.Add($accBorder)
            $minorWarnCount++
        } else {
            [void]$TargetPanel.Children.Add($accBorder)
        }

        $script:Ui.LastAiAccordions.Add([PSCustomObject]@{
            Title        = [string]$p.titre
            Gravite      = $grav
            Risque       = $risq
            IsMinorWarn  = $isMinorWarn
            ToggleButton = $btnToggleDet
            DetailsPanel = $pnlDetails
        })
    }

    if ($minorWarnCount -gt 0) {
        $btnMinorToggle = New-Object System.Windows.Controls.Button
        $btnMinorToggle.Name                = "BtnToggleMinorWarnings"
        $btnMinorToggle.Content             = "Afficher les avertissements mineurs ($minorWarnCount) ▾"
        $btnMinorToggle.Style               = $Window.FindResource("FlatToolbarButtonStyle")
        $btnMinorToggle.FontSize            = 11.5
        $btnMinorToggle.Padding             = New-Object System.Windows.Thickness(6, 4, 6, 4)
        $btnMinorToggle.Margin              = New-Object System.Windows.Thickness(0, 2, 0, 2)
        $btnMinorToggle.HorizontalAlignment = "Left"
        $btnMinorToggle.Tag                 = [PSCustomObject]@{ Panel = $minorWarnPanel; Count = $minorWarnCount }
        $btnMinorToggle.Add_Click({
            param($s, $e)
            $info = $s.Tag
            if ($info.Panel.Visibility -eq "Visible") {
                $info.Panel.Visibility = "Collapsed"
                $s.Content             = "Afficher les avertissements mineurs ($($info.Count)) ▾"
            } else {
                $info.Panel.Visibility = "Visible"
                $s.Content             = "Masquer les avertissements mineurs ($($info.Count)) ▴"
            }
        })
        $script:Ui.BtnToggleMinorWarnings = $btnMinorToggle
        $script:Ui.PnlMinorAiWarnings     = $minorWarnPanel
        [void]$TargetPanel.Children.Add($btnMinorToggle)
        [void]$TargetPanel.Children.Add($minorWarnPanel)
    }
}

function Initialize-IaDrawerContent {
    [void](Import-DiagTrameModule -Name "AI")
    $IaDrawerHost.Children.Clear()

    # Carte moderne compacte (compatible Clair/Sombre)
    $drawerCard = New-UiCard -Margin "0,0,0,0" -BgKey "CardBgBrush" -BorderKey "BorderBrush"
    $drawerCard.Name         = "AiDrawerPanel"
    $drawerCard.CornerRadius = New-Object System.Windows.CornerRadius(12)
    $drawerCard.Padding      = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $cardSp = New-Object System.Windows.Controls.StackPanel

    # 1. En-tête compact : Statut « Moteur d'analyse » | Bascule « Local / Réseau LAN » + ×
    $hdrBar = New-Object System.Windows.Controls.Grid
    $hdrBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
    [void]$hdrBar.ColumnDefinitions.Add($hc0); [void]$hdrBar.ColumnDefinitions.Add($hc1)

    $spLeft = New-Object System.Windows.Controls.StackPanel
    $spLeft.Orientation = "Horizontal"; $spLeft.VerticalAlignment = "Center"
    [void]$spLeft.Children.Add((New-AppleText -Text "Moteur d'analyse" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))

    $stPill = New-Object System.Windows.Controls.Border
    $stPill.Name            = "IaStatusPill"
    $stPill.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $stPill.Padding         = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $stPill.BorderThickness = New-Object System.Windows.Thickness(1)
    $stPill.Margin          = New-Object System.Windows.Thickness(10, 0, 0, 0)
    $stPill.VerticalAlignment = "Center"
    $stPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $stPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $sTxt = New-AppleText -Text "● En veille" -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $sTxt.VerticalAlignment = "Center"
    $stPill.Child = $sTxt
    $script:Ui.IaStatusPill = $stPill
    $script:Ui.IaStatusText = $sTxt
    $script:Ui.IaStatusDot  = $null
    [void]$spLeft.Children.Add($stPill)
    [System.Windows.Controls.Grid]::SetColumn($spLeft, 0); [void]$hdrBar.Children.Add($spLeft)

    $spRight = New-Object System.Windows.Controls.StackPanel
    $spRight.Orientation = "Horizontal"; $spRight.VerticalAlignment = "Center"

    # Bascule pilule : Local / Réseau LAN
    $segWrap = New-Object System.Windows.Controls.Border
    $segWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $segWrap.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $segWrap.BorderThickness = New-Object System.Windows.Thickness(1); $segWrap.CornerRadius = New-Object System.Windows.CornerRadius(8)
    $segWrap.Padding = New-Object System.Windows.Thickness(2); $segWrap.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $segSp = New-Object System.Windows.Controls.StackPanel; $segSp.Orientation = "Horizontal"
    $bEmb = New-Object System.Windows.Controls.Button; $bEmb.Content = "Local";       $bEmb.Style = $Window.FindResource("SegmentedButtonStyle"); $bEmb.FontSize = 11.5; $bEmb.Padding = New-Object System.Windows.Thickness(11, 3, 11, 3)
    $bLan = New-Object System.Windows.Controls.Button; $bLan.Content = "Réseau LAN";  $bLan.Style = $Window.FindResource("SegmentedButtonStyle"); $bLan.FontSize = 11.5; $bLan.Padding = New-Object System.Windows.Thickness(11, 3, 11, 3)
    [void]$segSp.Children.Add($bEmb); [void]$segSp.Children.Add($bLan)
    $segWrap.Child = $segSp
    $script:Ui.BtnIaSegEmb = $bEmb; $script:Ui.BtnIaSegLan = $bLan
    [void]$spRight.Children.Add($segWrap)

    $btnCloseDrw = New-Object System.Windows.Controls.Button
    $btnCloseDrw.Name = "BtnIaCloseDrawer"; $btnCloseDrw.Content = "×"
    $btnCloseDrw.Style = $Window.FindResource("FlatToolbarButtonStyle")
    $btnCloseDrw.FontSize = 14; $btnCloseDrw.FontWeight = "Bold"; $btnCloseDrw.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $btnCloseDrw.ToolTip = "Fermer le panneau moteur"
    $btnCloseDrw.Add_Click({ Toggle-IaConfigDrawer -ForceClose })
    [void]$spRight.Children.Add($btnCloseDrw)
    [System.Windows.Controls.Grid]::SetColumn($spRight, 1); [void]$hdrBar.Children.Add($spRight)
    [void]$cardSp.Children.Add($hdrBar)

    # Bandeau discret non bloquant si Smart App Control Activé (1) ou Évaluation (2)
    if ($script:SmartAppControlInfo -and $script:SmartAppControlInfo.IsBlocking) {
        $sacBanner = New-UiCard -BorderKey "OrangeBrush" -BgKey "NoteBgBrush" -Margin "0,0,0,8"
        $sacBanner.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
        $gSac = New-Object System.Windows.Controls.Grid
        $tSac = New-AppleText -Text "ⓘ Smart App Control ($($script:SmartAppControlInfo.Label)) : mode Réseau LAN activé par défaut." -Size 11.5 -ColorKey "NoteTextBrush"
        $tSac.VerticalAlignment = "Center"; $tSac.Margin = New-Object System.Windows.Thickness(0, 0, 120, 0)
        $bGoSec = New-Object System.Windows.Controls.Button; $bGoSec.Content = "Sécurité Outil"; $bGoSec.Style = $Window.FindResource("CopySmallButtonStyle"); $bGoSec.HorizontalAlignment = "Right"; $bGoSec.VerticalAlignment = "Center"
        $bGoSec.Add_Click({ Toggle-IaConfigDrawer -ForceClose; Show-ViewOutilsAvances -InitialTab 2 })
        [void]$gSac.Children.Add($tSac); [void]$gSac.Children.Add($bGoSec)
        $sacBanner.Child = $gSac
        [void]$cardSp.Children.Add($sacBanner)
    }

    # 2. Ligne principale simplifiée : Sélecteur de profil (« Rapide » / « Équilibré » / « Précis ») ou champs LAN | Bouton « Activer / Mettre en veille »
    $mainRow = New-Object System.Windows.Controls.Grid
    $mr0 = New-Object System.Windows.Controls.ColumnDefinition; $mr0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $mr1 = New-Object System.Windows.Controls.ColumnDefinition; $mr1.Width = [System.Windows.GridLength]::Auto
    [void]$mainRow.ColumnDefinitions.Add($mr0); [void]$mainRow.ColumnDefinitions.Add($mr1)

    # Slot gauche : Mode Local (profils simples + bouton téléchargement uniquement si 0 modèle)
    $spEmb = New-Object System.Windows.Controls.StackPanel
    $spEmb.Orientation = "Horizontal"; $spEmb.VerticalAlignment = "Center"

    $lblProf = New-AppleText -Text "Profil :" -Size 12 -Weight "Medium" -ColorKey "TextSecondaryBrush" -Margin "0,0,8,0"
    $lblProf.VerticalAlignment = "Center"
    [void]$spEmb.Children.Add($lblProf)

    $profWrap = New-Object System.Windows.Controls.Border
    $profWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $profWrap.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $profWrap.BorderThickness = New-Object System.Windows.Thickness(1); $profWrap.CornerRadius = New-Object System.Windows.CornerRadius(8)
    $profWrap.Padding = New-Object System.Windows.Thickness(2); $profWrap.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $profSp = New-Object System.Windows.Controls.StackPanel; $profSp.Orientation = "Horizontal"

    $bProfFast = New-Object System.Windows.Controls.Button; $bProfFast.Name = "BtnIaProfFast";     $bProfFast.Content = "Rapide";    $bProfFast.Style = $Window.FindResource("SegmentedButtonStyle"); $bProfFast.FontSize = 11.5; $bProfFast.Padding = New-Object System.Windows.Thickness(12, 4, 12, 4); $bProfFast.ToolTip = "Modèle léger et réactif (faible RAM)"
    $bProfBal  = New-Object System.Windows.Controls.Button; $bProfBal.Name  = "BtnIaProfBalanced"; $bProfBal.Content  = "Équilibré"; $bProfBal.Style  = $Window.FindResource("SegmentedButtonStyle"); $bProfBal.FontSize  = 11.5; $bProfBal.Padding  = New-Object System.Windows.Thickness(12, 4, 12, 4); $bProfBal.ToolTip  = "Bon compromis vitesse / qualité d'analyse"
    $bProfPrec = New-Object System.Windows.Controls.Button; $bProfPrec.Name = "BtnIaProfPrecise";  $bProfPrec.Content = "Précis";    $bProfPrec.Style = $Window.FindResource("SegmentedButtonStyle"); $bProfPrec.FontSize = 11.5; $bProfPrec.Padding = New-Object System.Windows.Thickness(12, 4, 12, 4); $bProfPrec.ToolTip = "Modèle le plus détaillé disponible (RAM élevée)"
    [void]$profSp.Children.Add($bProfFast); [void]$profSp.Children.Add($bProfBal); [void]$profSp.Children.Add($bProfPrec)
    $profWrap.Child = $profSp
    $script:Ui.BtnIaProfFast     = $bProfFast
    $script:Ui.BtnIaProfBalanced = $bProfBal
    $script:Ui.BtnIaProfPrecise  = $bProfPrec
    [void]$spEmb.Children.Add($profWrap)

    # Bouton téléchargement visible UNIQUEMENT si 0 modèle .gguf est détecté
    $btnDlEmpty = New-Object System.Windows.Controls.Button
    $btnDlEmpty.Name = "BtnDownloadCompactModel"; $btnDlEmpty.Content = "Télécharger modèle"
    $btnDlEmpty.Style = $Window.FindResource("PrimaryButtonStyle")
    $btnDlEmpty.Height = 30; $btnDlEmpty.Padding = New-Object System.Windows.Thickness(12, 0, 12, 0)
    $btnDlEmpty.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $btnDlEmpty.Visibility = "Collapsed"
    $btnDlEmpty.ToolTip = "Télécharge automatiquement un modèle léger dans _IA\"
    [void]$spEmb.Children.Add($btnDlEmpty)

    $selectProfileAction = {
        param([string]$ProfKey)
        Update-IaProfileButtonsUi -ActiveProfile $ProfKey
        $chosenObj = Resolve-IaModelForProfile -ProfileName $ProfKey
        if ($null -eq $chosenObj) {
            $TxtStatusBar.Text = "Aucun modèle disponible dans _IA\ — cliquez sur « Télécharger modèle »."
            return
        }
        $chosenPath = $chosenObj.FullName
        if ($script:Ui.IaModelCombo -and $script:Ui.IaModelPaths) {
            $prevG = $script:IsUpdatingIaCombo
            $script:IsUpdatingIaCombo = $true
            try {
                for ($pi = 0; $pi -lt $script:Ui.IaModelPaths.Count; $pi++) {
                    if ($script:Ui.IaModelPaths[$pi] -ieq $chosenPath) {
                        $script:Ui.IaModelCombo.SelectedIndex = $pi
                        break
                    }
                }
            } finally { $script:IsUpdatingIaCombo = $prevG }
        }
        $profFr = switch ($ProfKey) { "Fast" { "Rapide" } "Precise" { "Précis" } default { "Équilibré" } }
        $isRunningNow = ($null -ne $script:LlamaProcess -and (-not $script:LlamaProcess.HasExited))
        if ($isRunningNow -and ($chosenPath -ine $script:LlamaLastModelPath)) {
            $TxtStatusBar.Text = "Profil moteur « $profFr » sélectionné — bascule en cours..."
            Start-LlamaServerProcess -AutoModelPath $chosenPath
        } else {
            $TxtStatusBar.Text = "Profil moteur défini sur « $profFr »."
        }
    }
    $bProfFast.Add_Click({ & $selectProfileAction "Fast" }.GetNewClosure())
    $bProfBal.Add_Click({  & $selectProfileAction "Balanced" }.GetNewClosure())
    $bProfPrec.Add_Click({ & $selectProfileAction "Precise" }.GetNewClosure())

    # Slot gauche alternatif : Mode Réseau LAN (1 ligne compacte)
    $spLan = New-Object System.Windows.Controls.StackPanel; $spLan.Visibility = "Collapsed"; $spLan.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $lanGrid = New-Object System.Windows.Controls.Grid
    $lc0 = New-Object System.Windows.Controls.ColumnDefinition; $lc0.Width = New-Object System.Windows.GridLength(2, [System.Windows.GridUnitType]::Star)
    $lc1 = New-Object System.Windows.Controls.ColumnDefinition; $lc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    [void]$lanGrid.ColumnDefinitions.Add($lc0); [void]$lanGrid.ColumnDefinitions.Add($lc1)
    $spUrl = New-Object System.Windows.Controls.StackPanel; $spUrl.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    [void]$spUrl.Children.Add((New-AppleText -Text "Adresse du serveur LAN / Ollama" -Size 10.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,2"))
    $tbUrl = New-Object System.Windows.Controls.TextBox; $tbUrl.Style = $Window.FindResource("DarkTextBoxStyle"); $tbUrl.Text = $script:IaLanUrl; $tbUrl.Height = 30
    [void]$spUrl.Children.Add($tbUrl); [System.Windows.Controls.Grid]::SetColumn($spUrl, 0)
    $spMod = New-Object System.Windows.Controls.StackPanel
    [void]$spMod.Children.Add((New-AppleText -Text "Modèle distant" -Size 10.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,2"))
    $tbMod = New-Object System.Windows.Controls.TextBox; $tbMod.Style = $Window.FindResource("DarkTextBoxStyle"); $tbMod.Text = $script:IaLanModel; $tbMod.Height = 30
    [void]$spMod.Children.Add($tbMod); [System.Windows.Controls.Grid]::SetColumn($spMod, 1)
    [void]$lanGrid.Children.Add($spUrl); [void]$lanGrid.Children.Add($spMod)
    [void]$spLan.Children.Add($lanGrid)
    $script:Ui.IaLanUrlBox = $tbUrl; $script:Ui.IaLanModelBox = $tbMod; $script:Ui.IaLanPanel = $spLan

    $leftSlot = New-Object System.Windows.Controls.Grid
    $leftSlot.VerticalAlignment = "Center"
    [void]$leftSlot.Children.Add($spEmb)
    [void]$leftSlot.Children.Add($spLan)
    [System.Windows.Controls.Grid]::SetColumn($leftSlot, 0); [void]$mainRow.Children.Add($leftSlot)

    # Slot droit : Bouton unique « Activer / Mettre en veille »
    $btnStartStop = New-Object System.Windows.Controls.Button
    $btnStartStop.Name = "BtnIaStartStop"; $btnStartStop.Content = "Activer"
    $btnStartStop.Style = $Window.FindResource("SuccessButtonStyle")
    $btnStartStop.Height = 32; $btnStartStop.Padding = New-Object System.Windows.Thickness(16, 0, 16, 0)
    $btnStartStop.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($btnStartStop, 1); [void]$mainRow.Children.Add($btnStartStop)
    [void]$cardSp.Children.Add($mainRow)

    # Barre de progression dédiée au téléchargement asynchrone du modèle
    $pnlDlProg = New-Object System.Windows.Controls.StackPanel
    $pnlDlProg.Name = "PnlIaDownloadProgress"; $pnlDlProg.Visibility = "Collapsed"; $pnlDlProg.Margin = New-Object System.Windows.Thickness(0, 8, 0, 2)
    $txtDlStat = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,0,0,4"
    $pbDl = New-Object System.Windows.Controls.ProgressBar
    $pbDl.Height = 6; $pbDl.Minimum = 0; $pbDl.Maximum = 100; $pbDl.Value = 0; $pbDl.BorderThickness = New-Object System.Windows.Thickness(0)
    $pbDl.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
    $pbDl.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "BorderBrush")
    [void]$pnlDlProg.Children.Add($txtDlStat); [void]$pnlDlProg.Children.Add($pbDl)
    [void]$cardSp.Children.Add($pnlDlProg)

    # 3. Volet repliable « Réglages avancés ▾ » (port, chemin, RAM, choix manuel .gguf)
    $btnAdvToggle = New-Object System.Windows.Controls.Button
    $btnAdvToggle.Name    = "BtnIaAdvancedToggle"
    $btnAdvToggle.Content = "Réglages avancés ▾"
    $btnAdvToggle.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnAdvToggle.FontSize = 11
    $btnAdvToggle.Padding  = New-Object System.Windows.Thickness(2, 2, 6, 2)
    $btnAdvToggle.Margin   = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $btnAdvToggle.HorizontalAlignment = "Left"
    $btnAdvToggle.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextSecondaryBrush")
    $script:Ui.IaAdvancedToggle = $btnAdvToggle
    [void]$cardSp.Children.Add($btnAdvToggle)

    $advCard = New-Object System.Windows.Controls.Border
    $advCard.Name            = "IaAdvancedPanel"
    $advCard.CornerRadius    = New-Object System.Windows.CornerRadius(9)
    $advCard.BorderThickness = New-Object System.Windows.Thickness(1)
    $advCard.Padding         = New-Object System.Windows.Thickness(10, 8, 10, 8)
    $advCard.Margin          = New-Object System.Windows.Thickness(0, 4, 0, 0)
    $advCard.Visibility      = "Collapsed"
    $advCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $advCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $advSp = New-Object System.Windows.Controls.StackPanel

    $advGrid = New-Object System.Windows.Controls.Grid
    $ag0 = New-Object System.Windows.Controls.ColumnDefinition; $ag0.Width = [System.Windows.GridLength]::Auto
    $ag1 = New-Object System.Windows.Controls.ColumnDefinition; $ag1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ag2 = New-Object System.Windows.Controls.ColumnDefinition; $ag2.Width = [System.Windows.GridLength]::Auto
    $ag3 = New-Object System.Windows.Controls.ColumnDefinition; $ag3.Width = [System.Windows.GridLength]::Auto
    [void]$advGrid.ColumnDefinitions.Add($ag0); [void]$advGrid.ColumnDefinitions.Add($ag1); [void]$advGrid.ColumnDefinitions.Add($ag2); [void]$advGrid.ColumnDefinitions.Add($ag3)

    $lblGguf = New-AppleText -Text "Fichier .gguf :" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,8,0"
    $lblGguf.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblGguf, 0); [void]$advGrid.Children.Add($lblGguf)

    $cbMod = New-Object System.Windows.Controls.ComboBox
    $cbMod.Name = "IaModelCombo"; $cbMod.Height = 30; $cbMod.FontSize = 11.5; $cbMod.VerticalContentAlignment = "Center"; $cbMod.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $cbMod.Add_SelectionChanged({
        if ($script:IsUpdatingIaCombo) { return }
        if ($script:Ui.IaModelCombo.SelectedIndex -lt 0 -or $null -eq $script:Ui.IaModelPaths -or $script:Ui.IaModelCombo.SelectedIndex -ge $script:Ui.IaModelPaths.Count) { return }
        $chosenPath = [string]$script:Ui.IaModelPaths[$script:Ui.IaModelCombo.SelectedIndex]
        if ([string]::IsNullOrWhiteSpace($chosenPath) -or (-not (Test-Path -LiteralPath $chosenPath -PathType Leaf))) { return }
        $isRunning = ($null -ne $script:LlamaProcess -and (-not $script:LlamaProcess.HasExited))
        if ($isRunning -and ($chosenPath -ine $script:LlamaLastModelPath)) {
            $TxtStatusBar.Text = "Changement de modèle IA → $([System.IO.Path]::GetFileName($chosenPath)) (redémarrage automatique)..."
            Start-LlamaServerProcess -AutoModelPath $chosenPath
        }
    })
    [System.Windows.Controls.Grid]::SetColumn($cbMod, 1); $script:Ui.IaModelCombo = $cbMod
    [void]$advGrid.Children.Add($cbMod)

    $btnRefresh = New-Object System.Windows.Controls.Button
    $btnRefresh.Name = "BtnIaRefreshModels"; $btnRefresh.Content = "↻"
    $btnRefresh.Style = $Window.FindResource("SecondaryButtonStyle")
    $btnRefresh.Width = 30; $btnRefresh.Height = 30; $btnRefresh.Padding = New-Object System.Windows.Thickness(0); $btnRefresh.FontSize = 13.5
    $btnRefresh.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnRefresh.ToolTip = "Actualiser la liste des modèles .gguf"
    [System.Windows.Controls.Grid]::SetColumn($btnRefresh, 2); [void]$advGrid.Children.Add($btnRefresh)

    $btnOpts = New-Object System.Windows.Controls.Button
    $btnOpts.Name = "BtnIaOptionsMenu"; $btnOpts.Content = "Options ▾"
    $btnOpts.Style = $Window.FindResource("SecondaryButtonStyle")
    $btnOpts.Height = 30; $btnOpts.FontSize = 11.5; $btnOpts.Padding = New-Object System.Windows.Thickness(10, 0, 10, 0)

    $ctxMenu = New-Object System.Windows.Controls.ContextMenu
    $miReset = New-Object System.Windows.Controls.MenuItem; $miReset.Header = "Réinitialiser le moteur IA"
    $miReset.Add_Click({ Reset-LlamaEngineHard })
    $miDl15  = New-Object System.Windows.Controls.MenuItem; $miDl15.Header  = "Télécharger un modèle (Express 1.5B ~1 Go)"
    $miDl15.Add_Click({ Invoke-IaDownloadCompactModel })
    $miDlAll = New-Object System.Windows.Controls.MenuItem; $miDlAll.Header = "Télécharger Moteur & Modèles (assistant)"
    $miDlAll.Add_Click({
        if (-not (Test-Path -Path $script:TelechargerIaScript)) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Script introuvable : $($script:TelechargerIaScript)", $script:AppNom, "OK", "Warning") | Out-Null }
            return
        }
        try {
            Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$($script:TelechargerIaScript)`"") -WorkingDirectory $script:IaDir
            $TxtStatusBar.Text = "Téléchargeur IA ouvert. Cliquez sur ↻ une fois le téléchargement terminé."
        } catch { Show-GuiError -Titre "Lancement téléchargeur IA" -Message $_.Exception.Message -TargetPanel $script:Ui.IaErrorHost }
    })
    [void]$ctxMenu.Items.Add($miReset)
    [void]$ctxMenu.Items.Add((New-Object System.Windows.Controls.Separator))
    [void]$ctxMenu.Items.Add($miDl15)
    [void]$ctxMenu.Items.Add($miDlAll)
    $btnOpts.ContextMenu = $ctxMenu
    $btnOpts.Add_Click({
        param($s, $e)
        if ($s.ContextMenu) {
            $s.ContextMenu.PlacementTarget = $s
            $s.ContextMenu.Placement       = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
            $s.ContextMenu.IsOpen          = $true
        }
    })
    $script:Ui.BtnIaOptionsMenu = $btnOpts
    [System.Windows.Controls.Grid]::SetColumn($btnOpts, 3); [void]$advGrid.Children.Add($btnOpts)
    [void]$advSp.Children.Add($advGrid)

    # Détails techniques (port, chemin, RAM, moteur) regroupés dans Réglages avancés
    $script:Ui.IaEngineInfo = New-AppleText -Text "" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,6,0,0"
    $script:Ui.IaEngineInfo.Visibility = "Visible"
    [void]$advSp.Children.Add($script:Ui.IaEngineInfo)
    $script:Ui.IaRamHint = $null

    $advCard.Child = $advSp
    $script:Ui.IaAdvancedPanel = $advCard
    [void]$cardSp.Children.Add($advCard)

    $btnAdvToggle.Add_Click({
        if ($script:Ui.IaAdvancedPanel.Visibility -eq "Visible") {
            $script:Ui.IaAdvancedPanel.Visibility = "Collapsed"
            $script:Ui.IaAdvancedToggle.Content   = "Réglages avancés ▾"
        } else {
            $script:Ui.IaAdvancedPanel.Visibility = "Visible"
            $script:Ui.IaAdvancedToggle.Content   = "Réglages avancés ▴"
        }
    })

    $script:Ui.IaErrorHost = New-Object System.Windows.Controls.StackPanel; $script:Ui.IaErrorHost.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
    [void]$cardSp.Children.Add($script:Ui.IaErrorHost)

    $drawerCard.Child = $cardSp
    $script:Ui.AiDrawerPanel           = $drawerCard
    $script:Ui.BtnDownloadCompactModel = $btnDlEmpty
    $script:Ui.PnlIaDownloadProgress   = $pnlDlProg
    $script:Ui.TxtIaDownloadStatus     = $txtDlStat
    $script:Ui.PbIaDownload            = $pbDl
    $script:Ui.BtnIaStartStop          = $btnStartStop
    $script:Ui.IaEmbeddedPanel         = $spEmb
    [void]$IaDrawerHost.Children.Add($drawerCard)

    $bEmb.Add_Click({ Set-IaModeSegment -Mode "Embedded" })
    $bLan.Add_Click({ Set-IaModeSegment -Mode "Lan" })
    $btnRefresh.Add_Click({ Update-IaModelsList })
    $btnDlEmpty.Add_Click({ Invoke-IaDownloadCompactModel })
    $btnStartStop.Add_Click({
        $runningNow = ($null -ne $script:LlamaProcess -and (-not $script:LlamaProcess.HasExited))
        if ($runningNow -or $script:IaStarting -or ($script:IaMode -eq "Lan" -and $script:IaLanConnected)) {
            Stop-IaOneClick
        } else {
            Start-IaOneClick
        }
    })

    Update-IaModelsList
    Set-IaModeSegment -Mode $script:IaMode
}

function Show-AiSecurityExclusionDialog {
    param(
        [ValidateSet("Blocage Windows Defender", "Blocage Pare-feu Windows", "Port local occupé")]
        [string]$Cause = "Blocage Windows Defender",
        [string]$Detail = "",
        [string]$BinaryPath = "",
        [int]$Port = 11435,
        [switch]$ForceShow,
        [switch]$NoDialogShow
    )

    $cfgDir      = Join-Path -Path $(if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) { $env:LOCALAPPDATA } else { [System.IO.Path]::GetTempPath() }) -ChildPath "DiagTrame"
    $dismissFile = Join-Path -Path $cfgDir -ChildPath "ai-exclusion-dismissed.flag"

    if (-not $ForceShow -and (-not $NoDialogShow)) {
        if (Test-Path -LiteralPath $dismissFile) { return $null }
        if ($env:TROUSSE_GUI_NO_MSGBOX) { return $null }
    }

    $execRoot    = if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) { $script:AppRoot } else { (Get-Location).Path }
    $iaDirTarget = if (-not [string]::IsNullOrWhiteSpace($script:IaDir))   { $script:IaDir }   else { Join-Path -Path $execRoot -ChildPath "_IA" }
    $exeTarget   = if (-not [string]::IsNullOrWhiteSpace($BinaryPath)) {
        $BinaryPath
    } else {
        $bDetect = $null
        try { $bDetect = Find-IaEngineBinary } catch {}
        if ($bDetect -and $bDetect.Path) { [string]$bDetect.Path } else { Join-Path -Path $iaDirTarget -ChildPath "llama-server.exe" }
    }

    $manualCmd = "Add-MpPreference -ExclusionPath `"$execRoot`"; Add-MpPreference -ExclusionPath `"$iaDirTarget`"; New-NetFirewallRule -DisplayName `"DiagTrame Moteur IA (llama-server)`" -Direction Inbound -Action Allow -Program `"$exeTarget`" -Profile Private,Domain -Protocol TCP -LocalPort $Port -ErrorAction SilentlyContinue"

    $causeExplanation = switch ($Cause) {
        "Blocage Pare-feu Windows" {
            "Le Pare-feu Windows empêche le moteur d'analyse de communiquer sur le port $Port (ou bloque l'accès réseau LAN). Autorisez llama-server.exe sur les profils Privé et Domaine pour rétablir la connexion."
        }
        "Port local occupé" {
            "Un autre programme occupe déjà le port local $Port, ce qui empêche le moteur d'analyse de répondre. Vous pouvez appliquer les exclusions préventives et relancer le moteur."
        }
        default {
            "Windows Defender bloque ou a mis en quarantaine le moteur d'analyse local (llama-server.exe). Ajoutez une exclusion sur le dossier DiagTrame pour autoriser son démarrage."
        }
    }

    $accentKey = if ($Cause -eq "Blocage Windows Defender") { "RedBrush" } else { "OrangeBrush" }

    $dlg = New-Object System.Windows.Window
    $dlg.Name                  = "AiSecurityExclusionDialog"
    $dlg.Title                 = "$Cause — DiagTrame"
    $dlg.Width                 = 540
    $dlg.SizeToContent         = "Height"
    $dlg.ResizeMode            = "NoResize"
    $dlg.WindowStyle           = "None"
    $dlg.AllowsTransparency    = $true
    $dlg.Background            = [System.Windows.Media.Brushes]::Transparent
    $dlg.ShowInTaskbar         = $false
    $dlg.FontFamily            = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $dlg.WindowStartupLocation = if ($null -ne $Window -and $Window.IsVisible) { "CenterOwner" } else { "CenterScreen" }
    if ($null -ne $Window -and $Window.IsVisible) { try { $dlg.Owner = $Window } catch {} }

    # Hérite intégralement les ressources Clair/Sombre dynamiques de la fenêtre principale
    if ($null -ne $Window -and $null -ne $Window.Resources) {
        $dlg.Resources.MergedDictionaries.Add($Window.Resources)
    }

    $outer = New-Object System.Windows.Controls.Border
    $outer.CornerRadius    = New-Object System.Windows.CornerRadius(14)
    $outer.BorderThickness = New-Object System.Windows.Thickness(1)
    $outer.Padding         = New-Object System.Windows.Thickness(20, 18, 20, 16)
    $outer.Margin          = New-Object System.Windows.Thickness(10)
    $outer.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "WindowBgBrush")
    $outer.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
    $shadow.Color = [System.Windows.Media.Colors]::Black; $shadow.BlurRadius = 18; $shadow.ShadowDepth = 4; $shadow.Opacity = 0.28
    $outer.Effect = $shadow

    $spMain = New-Object System.Windows.Controls.StackPanel

    # En-tête : icône alerte + cause précise + bouton fermer ×
    $hdrG = New-Object System.Windows.Controls.Grid
    $hdrG.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = [System.Windows.GridLength]::Auto
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc2 = New-Object System.Windows.Controls.ColumnDefinition; $hc2.Width = [System.Windows.GridLength]::Auto
    [void]$hdrG.ColumnDefinitions.Add($hc0); [void]$hdrG.ColumnDefinitions.Add($hc1); [void]$hdrG.ColumnDefinitions.Add($hc2)

    $icBadge = New-Object System.Windows.Controls.Border
    $icBadge.Width = 34; $icBadge.Height = 34; $icBadge.CornerRadius = New-Object System.Windows.CornerRadius(9)
    $icBadge.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0); $icBadge.VerticalAlignment = "Center"
    $icBadge.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, $accentKey)
    $icGl = New-Object System.Windows.Controls.TextBlock
    $icGl.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
    $icGl.Text = [char]0xE730; $icGl.FontSize = 16; $icGl.Foreground = [System.Windows.Media.Brushes]::White
    $icGl.HorizontalAlignment = "Center"; $icGl.VerticalAlignment = "Center"
    $icBadge.Child = $icGl
    [System.Windows.Controls.Grid]::SetColumn($icBadge, 0); [void]$hdrG.Children.Add($icBadge)

    $hdrTxtSp = New-Object System.Windows.Controls.StackPanel; $hdrTxtSp.VerticalAlignment = "Center"
    $tbTitle = New-AppleText -Text $Cause -Size 16 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $tbSub   = New-AppleText -Text "Assistance sécurité moteur d'analyse local" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,1,0,0"
    [void]$hdrTxtSp.Children.Add($tbTitle); [void]$hdrTxtSp.Children.Add($tbSub)
    [System.Windows.Controls.Grid]::SetColumn($hdrTxtSp, 1); [void]$hdrG.Children.Add($hdrTxtSp)

    $btnX = New-Object System.Windows.Controls.Button
    $btnX.Content = "×"; $btnX.FontSize = 15; $btnX.FontWeight = "Bold"
    $btnX.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2); $btnX.VerticalAlignment = "Top"
    try { $btnX.Style = $Window.FindResource("FlatToolbarButtonStyle") } catch {}
    [System.Windows.Controls.Grid]::SetColumn($btnX, 2); [void]$hdrG.Children.Add($btnX)
    [void]$spMain.Children.Add($hdrG)

    # Explication simple
    $tbExp = New-AppleText -Text $causeExplanation -Size 12.5 -ColorKey "TextPrimaryBrush" -Margin "0,0,0,10"
    $tbExp.TextWrapping = "Wrap"
    [void]$spMain.Children.Add($tbExp)

    # Détail technique discret si présent
    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        $detCard = New-Object System.Windows.Controls.Border
        $detCard.CornerRadius    = New-Object System.Windows.CornerRadius(8)
        $detCard.BorderThickness = New-Object System.Windows.Thickness(1)
        $detCard.Padding         = New-Object System.Windows.Thickness(10, 7, 10, 7)
        $detCard.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 12)
        $detCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $detCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $tbDet = New-AppleText -Text $Detail.Trim() -Size 11 -ColorKey "TextSecondaryBrush"
        $tbDet.TextWrapping = "Wrap"
        $detCard.Child = $tbDet
        [void]$spMain.Children.Add($detCard)
    }

    # (1) Bouton principal : Ajouter l'exclusion automatiquement + relancer le moteur
    $btnAutoExcl = New-Object System.Windows.Controls.Button
    $btnAutoExcl.Name    = "BtnAiAutoExclude"
    $btnAutoExcl.Content = "Ajouter l'exclusion automatiquement"
    $btnAutoExcl.Height  = 38
    $btnAutoExcl.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $btnAutoExcl.HorizontalAlignment = "Stretch"
    try { $btnAutoExcl.Style = $Window.FindResource("PrimaryButtonStyle") } catch {}
    [void]$spMain.Children.Add($btnAutoExcl)

    # (2) Boutons secondaires : Ouvrir Sécurité Windows + Copier la commande (en cas de GPO)
    $secRow = New-Object System.Windows.Controls.Primitives.UniformGrid
    $secRow.Columns = 2
    $secRow.Margin  = New-Object System.Windows.Thickness(0, 0, -8, 10)

    $btnOpenDef = New-Object System.Windows.Controls.Button
    $btnOpenDef.Name    = "BtnAiOpenDefender"
    $btnOpenDef.Content = "Ouvrir Sécurité Windows"
    $btnOpenDef.Height  = 34
    $btnOpenDef.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 0)
    try { $btnOpenDef.Style = $Window.FindResource("SecondaryButtonStyle") } catch {}
    [void]$secRow.Children.Add($btnOpenDef)

    $btnCopyCmd = New-Object System.Windows.Controls.Button
    $btnCopyCmd.Name    = "BtnAiCopyExclusionCmd"
    $btnCopyCmd.Content = "Copier la commande"
    $btnCopyCmd.Height  = 34
    $btnCopyCmd.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $btnCopyCmd.ToolTip = $manualCmd
    try { $btnCopyCmd.Style = $Window.FindResource("SecondaryButtonStyle") } catch {}
    [void]$secRow.Children.Add($btnCopyCmd)
    [void]$spMain.Children.Add($secRow)

    # Retour en direct (ex. si GPO bloque Add-MpPreference)
    $tbFeedback = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "OrangeBrush" -Margin "0,0,0,8"
    $tbFeedback.Name       = "TxtAiExclFeedback"
    $tbFeedback.Visibility = "Collapsed"
    $tbFeedback.TextWrapping = "Wrap"
    [void]$spMain.Children.Add($tbFeedback)

    # (3) Pied de page : case « Ne plus afficher sur ce poste » + Fermer
    $footG = New-Object System.Windows.Controls.Grid
    $fc0 = New-Object System.Windows.Controls.ColumnDefinition; $fc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $fc1 = New-Object System.Windows.Controls.ColumnDefinition; $fc1.Width = [System.Windows.GridLength]::Auto
    [void]$footG.ColumnDefinitions.Add($fc0); [void]$footG.ColumnDefinitions.Add($fc1)

    $chkDismiss = New-Object System.Windows.Controls.CheckBox
    $chkDismiss.Name              = "ChkAiExclDismiss"
    $chkDismiss.Content           = "Ne plus afficher sur ce poste"
    $chkDismiss.FontSize          = 11.5
    $chkDismiss.VerticalAlignment = "Center"
    $chkDismiss.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextSecondaryBrush")
    [System.Windows.Controls.Grid]::SetColumn($chkDismiss, 0); [void]$footG.Children.Add($chkDismiss)

    $btnClose = New-Object System.Windows.Controls.Button
    $btnClose.Name    = "BtnAiExclClose"
    $btnClose.Content = "Fermer"
    $btnClose.Padding = New-Object System.Windows.Thickness(12, 4, 12, 4)
    $btnClose.FontSize = 11.5
    try { $btnClose.Style = $Window.FindResource("FlatToolbarButtonStyle") } catch {}
    [System.Windows.Controls.Grid]::SetColumn($btnClose, 1); [void]$footG.Children.Add($btnClose)
    [void]$spMain.Children.Add($footG)

    $outer.Child = $spMain
    $dlg.Content = $outer

    $saveDismissIfChecked = {
        if ($chkDismiss.IsChecked) {
            try {
                if (-not (Test-Path -LiteralPath $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null }
                [System.IO.File]::WriteAllText($dismissFile, "$env:COMPUTERNAME|$(Get-Date -Format 'o')", (New-Object System.Text.UTF8Encoding($false)))
            } catch {}
        }
    }

    $ctxState = [PSCustomObject]@{ RelaunchRequested = $false; ManualCommand = $manualCmd }

    $btnAutoExcl.Add_Click({
        $mpOk = $false; $fwOk = $false; $errs = New-Object System.Collections.Generic.List[string]
        try {
            Add-MpPreference -ExclusionPath $execRoot -ErrorAction Stop
            if ($iaDirTarget -ine $execRoot -and (Test-Path -LiteralPath $iaDirTarget)) {
                Add-MpPreference -ExclusionPath $iaDirTarget -ErrorAction SilentlyContinue
            }
            $mpOk = $true
        } catch {
            $errs.Add("Defender (GPO/Protection) : $($_.Exception.Message)")
        }
        try {
            $ruleNameIn  = "DiagTrame Moteur IA (llama-server)"
            $ruleNameOut = "DiagTrame Moteur IA (llama-server - Out)"
            if (-not (Get-NetFirewallRule -DisplayName $ruleNameIn -ErrorAction SilentlyContinue)) {
                New-NetFirewallRule -DisplayName $ruleNameIn -Direction Inbound -Action Allow -Program $exeTarget -Profile Private,Domain -Protocol TCP -LocalPort $Port -ErrorAction Stop | Out-Null
            }
            if (-not (Get-NetFirewallRule -DisplayName $ruleNameOut -ErrorAction SilentlyContinue)) {
                New-NetFirewallRule -DisplayName $ruleNameOut -Direction Outbound -Action Allow -Program $exeTarget -Profile Private,Domain -Protocol TCP -ErrorAction SilentlyContinue | Out-Null
            }
            $fwOk = $true
        } catch {
            $errs.Add("Pare-feu : $($_.Exception.Message)")
        }

        & $saveDismissIfChecked
        if ($mpOk -or $fwOk) {
            $ctxState.RelaunchRequested = $true
            $TxtStatusBar.Text = "Exclusions sécurité appliquées — relance immédiate du moteur d'analyse..."
            $dlg.Close()
        } else {
            $tbFeedback.Text       = "Application automatique restreinte (GPO ou droits) : utilisez « Ouvrir Sécurité Windows » ou « Copier la commande »."
            $tbFeedback.Visibility = "Visible"
            $tbFeedback.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "OrangeBrush")
        }
    }.GetNewClosure())

    $btnOpenDef.Add_Click({
        try {
            Start-Process "windowsdefender://threatsettings" -ErrorAction Stop
        } catch {
            try { Start-Process "explorer.exe" -ArgumentList "windowsdefender://threatsettings" } catch {}
        }
    }.GetNewClosure())

    $btnCopyCmd.Add_Click({
        try {
            [System.Windows.Clipboard]::SetText($manualCmd)
            $btnCopyCmd.Content    = "✓ Commande copiée"
            $tbFeedback.Text       = "Commande PowerShell copiée dans le presse-papiers (à coller dans un terminal administrateur)."
            $tbFeedback.Visibility = "Visible"
            $tbFeedback.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "GreenBrush")
        } catch {}
    }.GetNewClosure())

    $closeAction = {
        & $saveDismissIfChecked
        $dlg.Close()
    }.GetNewClosure()
    $btnClose.Add_Click($closeAction)
    $btnX.Add_Click($closeAction)
    $outer.Add_MouseLeftButtonDown({ try { $dlg.DragMove() } catch {} }.GetNewClosure())

    if ($NoDialogShow) {
        return [PSCustomObject]@{
            Dialog        = $dlg
            Cause         = $Cause
            ManualCommand = $manualCmd
            AutoButton    = $btnAutoExcl
            OpenDefButton = $btnOpenDef
            CopyButton    = $btnCopyCmd
            DismissCheck  = $chkDismiss
        }
    }

    [void]$dlg.ShowDialog()
    if ($ctxState.RelaunchRequested) {
        Start-LlamaServerProcess
    }
    return $ctxState
}
