# Module UI : View.Diagnostic.ps1 — Composants Cockpit Unifie Poste & Diag (v9.5)

function Show-ViewDiagnosticExpress {
    param(
        [switch]$SkipAutoScan,
        [ValidateSet("Synthese", "Pc3D", "Details")][string]$Mode = "Synthese"
    )
    if (Test-Path "Function:\Show-ViewOneClick") {
        Show-ViewOneClick -Mode $Mode
    }
}

function New-CockpitDiagnosticWidgets {
    Import-DiagTrameModules -Names @("HardwareHealth", "LocalSecurity", "AI")

    # ==========================================================================
    # 1. BANDEAU STEPPER 4 ETAPES EN DIRECT (Collapsed au repos)
    # ==========================================================================
    $liveBanner = New-Object System.Windows.Controls.Border
    $liveBanner.Name            = "DiagLiveProgressBanner"
    $liveBanner.Visibility      = "Collapsed"
    $liveBanner.CornerRadius    = New-Object System.Windows.CornerRadius(12)
    $liveBanner.BorderThickness = New-Object System.Windows.Thickness(1)
    $liveBanner.Padding         = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $liveBanner.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $liveBanner.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
    $liveBanner.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "AccentBrush")

    $spLive = New-Object System.Windows.Controls.StackPanel

    $gLiveTop = New-Object System.Windows.Controls.Grid
    $lt0 = New-Object System.Windows.Controls.ColumnDefinition; $lt0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $lt1 = New-Object System.Windows.Controls.ColumnDefinition; $lt1.Width = [System.Windows.GridLength]::Auto
    [void]$gLiveTop.ColumnDefinitions.Add($lt0); [void]$gLiveTop.ColumnDefinitions.Add($lt1)

    $spLiveLeft = New-Object System.Windows.Controls.StackPanel
    $spLiveLeft.Orientation = "Horizontal"; $spLiveLeft.VerticalAlignment = "Center"
    $txtLiveStatus = New-AppleText -Text "Diagnostic en cours..." -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $txtLiveStatus.VerticalAlignment = "Center"
    $txtLiveTimer = New-AppleText -Text "0,0 s" -Size 11.5 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "10,0,0,0" -Mono
    $txtLiveTimer.Name = "TxtDiagLiveTimer"
    $txtLiveTimer.VerticalAlignment = "Center"
    [void]$spLiveLeft.Children.Add($txtLiveStatus); [void]$spLiveLeft.Children.Add($txtLiveTimer)
    [System.Windows.Controls.Grid]::SetColumn($spLiveLeft, 0); [void]$gLiveTop.Children.Add($spLiveLeft)

    $spLiveRight = New-Object System.Windows.Controls.StackPanel
    $spLiveRight.Orientation = "Horizontal"; $spLiveRight.VerticalAlignment = "Center"

    $btnLiveStop = New-Object System.Windows.Controls.Button
    $btnLiveStop.Name    = "BtnDiagLiveStop"
    $btnLiveStop.Content = "Arrêter"
    $btnLiveStop.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnLiveStop.FontSize = 11.5
    $btnLiveStop.Padding  = New-Object System.Windows.Thickness(10, 4, 10, 4)
    $btnLiveStop.Add_Click({
        if ($script:ActiveTimer) {
            try {
                $stAct = $script:ActiveTimer.Tag
                $script:ActiveTimer.Stop()
                $script:ActiveTimer = $null
                if ($stAct) {
                    if ($stAct.PS) { try { $stAct.PS.Stop() } catch {}; try { $stAct.PS.Dispose() } catch {}; $stAct.PS = $null }
                    if ($stAct.Runspace) { try { $stAct.Runspace.Close() } catch {}; try { $stAct.Runspace.Dispose() } catch {}; $stAct.Runspace = $null }
                }
            } catch {}
            $PnlBusy.Visibility = "Collapsed"
            $script:IsBusy = $false
        }
        try { Stop-AiStreaming } catch {}
        $script:DiagnosticRunning = $false
        $script:PendingForceIa    = $false
        if ($script:Ui.BtnRunDiagnosticIa) { $script:Ui.BtnRunDiagnosticIa.IsEnabled = $true }
        Update-DiagLiveStepper -Stopped -StatusText "■ Diagnostic arrêté par l'utilisateur"
        $TxtStatusBar.Text = "Diagnostic interrompu par l'utilisateur."
    })

    $btnLiveSee = New-Object System.Windows.Controls.Button
    $btnLiveSee.Name       = "BtnDiagLiveViewResults"
    $btnLiveSee.Content    = "Voir résultats ↓"
    $btnLiveSee.Style      = $Window.FindResource("PrimaryButtonStyle")
    $btnLiveSee.FontSize   = 11.5
    $btnLiveSee.Padding    = New-Object System.Windows.Thickness(11, 4, 11, 4)
    $btnLiveSee.Margin     = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnLiveSee.Visibility = "Collapsed"
    $btnLiveSee.Add_Click({
        Set-DiagViewMode -Mode "Synthese"
        if ($script:Ui.ExpressSynthHost -and $MainScroll) {
            try {
                $pt = $script:Ui.ExpressSynthHost.TransformToAncestor($MainScroll).Transform((New-Object System.Windows.Point(0, 0)))
                $MainScroll.ScrollToVerticalOffset([Math]::Max(0.0, ($MainScroll.VerticalOffset + $pt.Y - 12.0)))
            } catch {
                try { $script:Ui.ExpressSynthHost.BringIntoView() } catch {}
            }
        }
    })

    $btnLiveClose = New-Object System.Windows.Controls.Button
    $btnLiveClose.Name       = "BtnDiagLiveClose"
    $btnLiveClose.Content    = "×"
    $btnLiveClose.Style      = $Window.FindResource("FlatToolbarButtonStyle")
    $btnLiveClose.FontSize   = 14
    $btnLiveClose.FontWeight = "Bold"
    $btnLiveClose.Padding    = New-Object System.Windows.Thickness(7, 1, 7, 2)
    $btnLiveClose.ToolTip    = "Fermer le bandeau de progression"
    $btnLiveClose.Visibility = "Collapsed"
    $btnLiveClose.Add_Click({ Update-DiagLiveStepper -Hide })

    [void]$spLiveRight.Children.Add($btnLiveStop)
    [void]$spLiveRight.Children.Add($btnLiveSee)
    [void]$spLiveRight.Children.Add($btnLiveClose)
    [System.Windows.Controls.Grid]::SetColumn($spLiveRight, 1); [void]$gLiveTop.Children.Add($spLiveRight)
    [void]$spLive.Children.Add($gLiveTop)

    $stepGrid = New-Object System.Windows.Controls.Grid
    $stepGrid.Margin = New-Object System.Windows.Thickness(0, 10, 0, 8)
    for ($ci = 0; $ci -lt 7; $ci++) {
        $colD = New-Object System.Windows.Controls.ColumnDefinition
        $colD.Width = if (($ci % 2) -eq 0) { [System.Windows.GridLength]::Auto } else { New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star) }
        [void]$stepGrid.ColumnDefinitions.Add($colD)
    }

    $stepDefs   = @("1. Matériel", "2. Services & Logs", "3. Réseau", "4. Synthèse")
    $stepCircs  = New-Object System.Collections.Generic.List[object]
    $stepNums   = New-Object System.Collections.Generic.List[object]
    $stepLbls   = New-Object System.Collections.Generic.List[object]
    $stepLines  = New-Object System.Collections.Generic.List[object]

    for ($si = 0; $si -lt 4; $si++) {
        $spSt = New-Object System.Windows.Controls.StackPanel
        $spSt.Orientation = "Horizontal"; $spSt.VerticalAlignment = "Center"

        $circ = New-Object System.Windows.Controls.Border
        $circ.Width = 22; $circ.Height = 22
        $circ.CornerRadius = New-Object System.Windows.CornerRadius(11)
        $circ.BorderThickness = New-Object System.Windows.Thickness(1)
        $circ.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $circ.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $tNum = New-AppleText -Text "$($si + 1)" -Size 11 -Weight "Bold" -ColorKey "TextSecondaryBrush"
        $tNum.HorizontalAlignment = "Center"; $tNum.VerticalAlignment = "Center"
        $circ.Child = $tNum

        $tLbl = New-AppleText -Text $stepDefs[$si] -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "6,0,0,0"
        $tLbl.VerticalAlignment = "Center"

        [void]$spSt.Children.Add($circ); [void]$spSt.Children.Add($tLbl)
        [System.Windows.Controls.Grid]::SetColumn($spSt, ($si * 2))
        [void]$stepGrid.Children.Add($spSt)
        $stepCircs.Add($circ); $stepNums.Add($tNum); $stepLbls.Add($tLbl)

        if ($si -lt 3) {
            $ln = New-Object System.Windows.Controls.Border
            $ln.Height = 2; $ln.VerticalAlignment = "Center"
            $ln.Margin = New-Object System.Windows.Thickness(10, 0, 10, 0)
            $ln.CornerRadius = New-Object System.Windows.CornerRadius(1)
            $ln.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")
            [System.Windows.Controls.Grid]::SetColumn($ln, ($si * 2 + 1))
            [void]$stepGrid.Children.Add($ln)
            $stepLines.Add($ln)
        }
    }
    [void]$spLive.Children.Add($stepGrid)

    $pbLive = New-Object System.Windows.Controls.ProgressBar
    $pbLive.Name = "PbDiagLive"
    $pbLive.Height = 5; $pbLive.Minimum = 0; $pbLive.Maximum = 100; $pbLive.Value = 0
    $pbLive.BorderThickness = New-Object System.Windows.Thickness(0)
    $pbLive.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
    $pbLive.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "BorderBrush")
    [void]$spLive.Children.Add($pbLive)

    $liveBanner.Child = $spLive
    $script:Ui.DiagLiveProgressBanner = $liveBanner
    $script:Ui.TxtDiagLiveStatus      = $txtLiveStatus
    $script:Ui.TxtDiagLiveTimer       = $txtLiveTimer
    $script:Ui.BtnDiagLiveStop        = $btnLiveStop
    $script:Ui.BtnDiagLiveViewResults = $btnLiveSee
    $script:Ui.BtnDiagLiveClose       = $btnLiveClose
    $script:Ui.PbDiagLive             = $pbLive
    $script:Ui.DiagStepCircles        = $stepCircs.ToArray()
    $script:Ui.DiagStepNums           = $stepNums.ToArray()
    $script:Ui.DiagStepLabels         = $stepLbls.ToArray()
    $script:Ui.DiagStepLines          = $stepLines.ToArray()

    # ==========================================================================
    # 2. CARTE COMPACTE WINDOWS HORS-LIGNE (ATOUT WINTOGO — COLONNE GAUCHE)
    # ==========================================================================
    $offlineCard = New-UiCard -Margin "0,0,0,0"
    $offlineCard.Name    = "OfflineWindowsWinToGoCard"
    $offlineCard.Padding = New-Object System.Windows.Thickness(14, 11, 14, 11)
    $spOff = New-Object System.Windows.Controls.StackPanel

    $gOffHdr = New-Object System.Windows.Controls.Grid; $gOffHdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $oc0 = New-Object System.Windows.Controls.ColumnDefinition; $oc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $oc1 = New-Object System.Windows.Controls.ColumnDefinition; $oc1.Width = [System.Windows.GridLength]::Auto
    [void]$gOffHdr.ColumnDefinitions.Add($oc0); [void]$gOffHdr.ColumnDefinitions.Add($oc1)

    $spOffTitle = New-Object System.Windows.Controls.StackPanel; $spOffTitle.VerticalAlignment = "Center"
    [void]$spOffTitle.Children.Add((New-AppleText -Text "Windows hors-ligne (WinToGo)" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spOffTitle.Children.Add((New-AppleText -Text "BitLocker, SMART, .evtx / BSOD (IA) & réparation à froid" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,1,8,0"))
    [System.Windows.Controls.Grid]::SetColumn($spOffTitle, 0); [void]$gOffHdr.Children.Add($spOffTitle)

    $btnScanOff = New-Object System.Windows.Controls.Button
    $btnScanOff.Name    = "BtnScanOfflineWindows"
    $btnScanOff.Content = "Scanner les disques"
    $btnScanOff.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnScanOff.FontSize = 11.5; $btnScanOff.Height = 25; $btnScanOff.Padding = New-Object System.Windows.Thickness(10, 0, 10, 0)
    $btnScanOff.VerticalAlignment = "Center"
    $btnScanOff.Add_Click({
        if ($script:Ui.OfflineOsAnalysisHost) { $script:Ui.OfflineOsAnalysisHost.Children.Clear() }
        Render-OfflineWindowsPanel -ShowEmptyHint
        $TxtStatusBar.Text = "Scan des volumes Windows hors-ligne actualisé."
    })
    $script:Ui.BtnScanOfflineWindows = $btnScanOff
    [System.Windows.Controls.Grid]::SetColumn($btnScanOff, 1); [void]$gOffHdr.Children.Add($btnScanOff)
    [void]$spOff.Children.Add($gOffHdr)

    $script:Ui.OfflineOsListHost = New-Object System.Windows.Controls.StackPanel
    [void]$spOff.Children.Add($script:Ui.OfflineOsListHost)

    $script:Ui.OfflineOsAnalysisHost = New-Object System.Windows.Controls.StackPanel
    [void]$spOff.Children.Add($script:Ui.OfflineOsAnalysisHost)

    Render-OfflineWindowsPanel -ShowEmptyHint -SkipScan
    $offlineCard.Child = $spOff
    $script:Ui.OfflineWindowsWinToGoCard = $offlineCard

    # ==========================================================================
    # 3. ZONE BASSE DYNAMIQUE : SYNTHESE & ACTIONS RECOMMANDEES
    # ==========================================================================
    $mkToolbarBtn = {
        param([string]$Glyph, [string]$Label)
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $Window.FindResource("FlatToolbarButtonStyle")
        $b.Height = 27
        $b.Padding = New-Object System.Windows.Thickness(9, 0, 9, 0)
        $b.Margin = New-Object System.Windows.Thickness(0, 0, 6, 4)
        $spB = New-Object System.Windows.Controls.StackPanel; $spB.Orientation = "Horizontal"
        $icB = New-Object System.Windows.Controls.TextBlock; $icB.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets"); $icB.Text = $Glyph; $icB.FontSize = 11.5; $icB.VerticalAlignment = "Center"; $icB.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0)
        $txB = New-Object System.Windows.Controls.TextBlock; $txB.Text = $Label; $txB.FontSize = 11.5; $txB.VerticalAlignment = "Center"
        [void]$spB.Children.Add($icB); [void]$spB.Children.Add($txB)
        $b.Content = $spB
        return $b
    }

    $unifiedSynthCard = New-UiCard -Margin "0,0,0,12"
    $unifiedSynthCard.Name = "UnifiedSynthActionsCard"
    $unifiedSynthCard.Padding = New-Object System.Windows.Thickness(16, 13, 16, 13)
    $spUnifiedSynth = New-Object System.Windows.Controls.StackPanel

    $spDiagAiTitle = New-Object System.Windows.Controls.StackPanel
    $spDiagAiTitle.Orientation = "Horizontal"; $spDiagAiTitle.VerticalAlignment = "Center"
    [void]$spDiagAiTitle.Children.Add((New-AppleText -Text "Synthèse & Actions Recommandées" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $tbDiagAiStat = New-AppleText -Text "Bilan prêt" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "10,0,0,0"
    $tbDiagAiStat.VerticalAlignment = "Center"
    $script:Ui.TxtDiagAiSummaryStatus = $tbDiagAiStat
    [void]$spDiagAiTitle.Children.Add($tbDiagAiStat)
    [void]$spUnifiedSynth.Children.Add($spDiagAiTitle)

    # Barre d'actions recommandées unifiée (Avant/Après + IA + Corrélation + Synthèse)
    $spSynthBtns = New-Object System.Windows.Controls.WrapPanel
    $spSynthBtns.Name   = "CockpitSynthActionsBar"
    $spSynthBtns.Margin = New-Object System.Windows.Thickness(0, 8, 0, 2)

    $btnSnapAv = & $mkToolbarBtn ([char]0xE722) "Capturer Avant"
    $btnSnapAv.Name = "BtnSnapAvant"
    $btnSnapAv.Add_Click({
        Start-AsyncTask -StatusMessage "Capture Snapshot État Initial (Avant)..." -WorkBlock { return (Get-SnapshotMetricsBackend) } -OnComplete {
            param($raw)
            $script:SnapshotAvant = $raw | Select-Object -First 1
            $script:SnapshotApres = $null
            Render-SnapshotComparisonPanel
            $TxtStatusBar.Text = "Snapshot État Initial (Avant) capturé à $($script:SnapshotAvant.Horodatage)."
        }
    })
    $script:Ui.BtnSnapAvant = $btnSnapAv
    [void]$spSynthBtns.Children.Add($btnSnapAv)

    $btnSnapCmp = & $mkToolbarBtn ([char]0xE8AB) "Comparer Avant / Après"
    $btnSnapCmp.Name = "BtnSnapCompare"
    $btnSnapCmp.Add_Click({
        if ($null -eq $script:SnapshotAvant) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Capturez d'abord l'État Initial (Avant) avant de lancer la comparaison.", $script:AppNom, "OK", "Information") | Out-Null }
            return
        }
        Start-AsyncTask -StatusMessage "Capture Snapshot Après & comparaison..." -WorkBlock { return (Get-SnapshotMetricsBackend) } -OnComplete {
            param($raw)
            $script:SnapshotApres = $raw | Select-Object -First 1
            Render-SnapshotComparisonPanel
            $TxtStatusBar.Text = "Comparatif Avant / Après calculé (intégré au rapport HTML/TXT)."
        }
    })
    $script:Ui.BtnSnapCompare = $btnSnapCmp
    [void]$spSynthBtns.Children.Add($btnSnapCmp)

    $script:Ui.DiagAiAssistHost = New-Object System.Windows.Controls.StackPanel

    $btnDiagAiAssist = & $mkToolbarBtn ([char]0xE99A) "Analyser / Réparer avec l'IA"
    $btnDiagAiAssist.Name    = "BtnDiagAiAssist"
    $btnDiagAiAssist.ToolTip = "Corrèle Event Logs, défauts matériels et pannes-db.json pour proposer cause probable et commande sécurisée"
    $script:Ui.BtnDiagAiAssist = $btnDiagAiAssist
    $btnDiagAiAssist.Add_Click({
        param($s, $e)
        Invoke-DiagTrameAiAssistAsync -Scope "Diagnostic" -TargetPanel $script:Ui.DiagAiAssistHost -TriggerButton $s
    })
    [void]$spSynthBtns.Children.Add($btnDiagAiAssist)

    $btnDiagCorrel = New-Object System.Windows.Controls.Button
    $btnDiagCorrel.Name       = "BtnDiagAiCorrelate"
    $btnDiagCorrel.Content    = "Corréler (IA)"
    $btnDiagCorrel.Style      = $Window.FindResource("FlatToolbarButtonStyle")
    $btnDiagCorrel.FontSize   = 11.5
    $btnDiagCorrel.Height     = 27
    $btnDiagCorrel.Padding    = New-Object System.Windows.Thickness(10, 0, 10, 0)
    $btnDiagCorrel.Margin     = New-Object System.Windows.Thickness(0, 0, 6, 4)
    $btnDiagCorrel.VerticalAlignment = "Center"
    $btnDiagCorrel.ToolTip    = "Corrélation croisée multi-anomalies (Event IDs, SMART, PnP, réseau, sécurité) — à la demande, 100 % débrayable"
    $btnDiagCorrel.Add_Click({ Invoke-DiagnosticCrossCorrelationAsync })
    $script:Ui.BtnDiagAiCorrelate = $btnDiagCorrel
    [void]$spSynthBtns.Children.Add($btnDiagCorrel)

    $btnDiagAi = New-Object System.Windows.Controls.Button
    $btnDiagAi.Name       = "BtnDiagAiSummary"
    $btnDiagAi.Content    = "Synthétiser"
    $btnDiagAi.Style      = $Window.FindResource("FlatToolbarButtonStyle")
    $btnDiagAi.FontSize   = 11.5
    $btnDiagAi.Height     = 27
    $btnDiagAi.Padding    = New-Object System.Windows.Thickness(10, 0, 10, 0)
    $btnDiagAi.Margin     = New-Object System.Windows.Thickness(0, 0, 0, 4)
    $btnDiagAi.VerticalAlignment = "Center"
    $btnDiagAi.Add_Click({ Invoke-DiagnosticAiSummary -Manual })
    $script:Ui.BtnDiagAiSummary = $btnDiagAi
    [void]$spSynthBtns.Children.Add($btnDiagAi)

    # Référence interne conservée (Collapsed) pour compatibilité
    $chkAutoIa = New-Object System.Windows.Controls.CheckBox
    $chkAutoIa.Name = "ChkAutoIaAfterScan"
    $chkAutoIa.IsChecked = $script:AutoIaAfterScan
    $chkAutoIa.Visibility = "Collapsed"
    $script:Ui.ChkAutoIaAfterScan = $chkAutoIa

    [void]$spUnifiedSynth.Children.Add($spSynthBtns)
    [void]$spUnifiedSynth.Children.Add($script:Ui.DiagAiAssistHost)

    $spDiagCorrHost = New-Object System.Windows.Controls.StackPanel
    $spDiagCorrHost.Name = "DiagCorrelationHost"
    $spDiagCorrHost.Visibility = "Collapsed"
    $spDiagCorrHost.Margin = New-Object System.Windows.Thickness(0, 8, 0, 4)
    $script:Ui.DiagCorrelationHost = $spDiagCorrHost
    [void]$spUnifiedSynth.Children.Add($spDiagCorrHost)

    $spDiagAiBody = New-Object System.Windows.Controls.StackPanel
    $spDiagAiBody.Name       = "DiagAiSummaryBody"
    $spDiagAiBody.Visibility = "Collapsed"
    $spDiagAiBody.Margin     = New-Object System.Windows.Thickness(0, 8, 0, 4)

    $bdSynthBanner = New-Object System.Windows.Controls.Border
    $bdSynthBanner.Name         = "DiagSynthSummaryBanner"
    $bdSynthBanner.CornerRadius = New-Object System.Windows.CornerRadius(8)
    $bdSynthBanner.Padding      = New-Object System.Windows.Thickness(12, 9, 12, 9)
    $bdSynthBanner.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $spBannerInner = New-Object System.Windows.Controls.StackPanel

    $tbDiagAiTxt = New-AppleText -Text "" -Size 12.5 -ColorKey "TextPrimaryBrush"
    $tbDiagAiTxt.TextWrapping = "Wrap"
    $script:Ui.TxtDiagAiSummaryText = $tbDiagAiTxt
    [void]$spBannerInner.Children.Add($tbDiagAiTxt)

    $spDiagAiActs = New-Object System.Windows.Controls.StackPanel
    $spDiagAiActs.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
    $script:Ui.DiagAiSummaryActions = $spDiagAiActs
    [void]$spBannerInner.Children.Add($spDiagAiActs)

    $bdDiagAiPeda = New-Object System.Windows.Controls.Border
    $bdDiagAiPeda.Name            = "DiagAiSummaryPedaBox"
    $bdDiagAiPeda.Visibility      = "Collapsed"
    $bdDiagAiPeda.Margin          = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $bdDiagAiPeda.Padding         = New-Object System.Windows.Thickness(10, 7, 10, 7)
    $bdDiagAiPeda.CornerRadius    = New-Object System.Windows.CornerRadius(6)
    $bdDiagAiPeda.BorderThickness = New-Object System.Windows.Thickness(3, 0, 0, 0)
    $bdDiagAiPeda.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
    $bdDiagAiPeda.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "AccentBrush")
    $tbDiagAiPeda = New-AppleText -Text "" -Size 11.5 -ColorKey "TextSecondaryBrush"
    $tbDiagAiPeda.TextWrapping = "Wrap"
    $script:Ui.TxtDiagAiSummaryPeda = $tbDiagAiPeda
    $bdDiagAiPeda.Child = $tbDiagAiPeda
    $script:Ui.DiagAiSummaryPedaBox = $bdDiagAiPeda
    [void]$spBannerInner.Children.Add($bdDiagAiPeda)

    $bdSynthBanner.Child = $spBannerInner
    [void]$spDiagAiBody.Children.Add($bdSynthBanner)

    $script:Ui.DiagAiSummaryBody = $spDiagAiBody
    [void]$spUnifiedSynth.Children.Add($spDiagAiBody)

    $script:Ui.ExpressSynthHost = New-Object System.Windows.Controls.StackPanel
    [void]$spUnifiedSynth.Children.Add($script:Ui.ExpressSynthHost)

    $unifiedSynthCard.Child = $spUnifiedSynth
    $script:Ui.UnifiedSynthActionsCard = $unifiedSynthCard
    $script:Ui.DiagAiSummaryCard       = $null

    # ==========================================================================
    # 4. CONTENEUR MODE 2 : VUE 3D ARCHITECTURE INTERNE DU PC
    # ==========================================================================
    $pc3dContainer = New-Object System.Windows.Controls.StackPanel
    $pc3dContainer.Visibility = "Collapsed"
    $script:Ui.DiagPc3DContainer = $pc3dContainer

    $cPc3D = New-UiCard -Margin "0,0,0,14"
    $spPc3D = New-Object System.Windows.Controls.StackPanel

    $wPcBar = New-Object System.Windows.Controls.WrapPanel; $wPcBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRefPc3D = New-Object System.Windows.Controls.Button
    $btnRefPc3D.Name = "BtnDiagRefreshPc3D"; $btnRefPc3D.Content = "Actualiser 3D PC"; $btnRefPc3D.Style = $Window.FindResource("PrimaryButtonStyle")
    $btnRefPc3D.FontSize = 11.5; $btnRefPc3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnRefPc3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)

    $btnExpPc3D = New-Object System.Windows.Controls.Button
    $btnExpPc3D.Name = "BtnDiagExpandPc3D"; $btnExpPc3D.Content = "Agrandir"; $btnExpPc3D.Style = $Window.FindResource("SecondaryButtonStyle")
    $btnExpPc3D.FontSize = 11.5; $btnExpPc3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnExpPc3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)

    $btnCapPc3D = New-Object System.Windows.Controls.Button
    $btnCapPc3D.Name = "BtnDiagCapturePc3D"; $btnCapPc3D.Content = "Intégrer au Rapport"; $btnCapPc3D.Style = $Window.FindResource("SuccessButtonStyle")
    $btnCapPc3D.FontSize = 11.5; $btnCapPc3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnCapPc3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)
    $btnCapPc3D.ToolTip = "Capture la vue 3D PC en PNG/Base64 pour l'injecter automatiquement dans le rapport HTML"

    $txtPc3DStat = New-AppleText -Text "" -Size 11 -ColorKey "GreenBrush" -Margin "4,0,0,0"
    $txtPc3DStat.VerticalAlignment = "Center"
    $script:Ui.TxtDiagPc3DStatus = $txtPc3DStat

    [void]$wPcBar.Children.Add($btnRefPc3D); [void]$wPcBar.Children.Add($btnExpPc3D); [void]$wPcBar.Children.Add($btnCapPc3D); [void]$wPcBar.Children.Add($txtPc3DStat)
    [void]$spPc3D.Children.Add($wPcBar)

    $gPcSplit = New-Object System.Windows.Controls.Grid
    $pc0 = New-Object System.Windows.Controls.ColumnDefinition; $pc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $pc1 = New-Object System.Windows.Controls.ColumnDefinition; $pc1.Width = New-Object System.Windows.GridLength(286)
    [void]$gPcSplit.ColumnDefinitions.Add($pc0); [void]$gPcSplit.ColumnDefinitions.Add($pc1)

    $pc3dHost = New-Object System.Windows.Controls.Border
    $pc3dHost.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $script:Ui.DiagPc3DHost = $pc3dHost
    $pc3dHost.Child = New-AppleText -Text "⏳ Chargement de la vue 3D matérielle..." -Size 12 -ColorKey "TextSecondaryBrush"
    [System.Windows.Controls.Grid]::SetColumn($pc3dHost, 0); [void]$gPcSplit.Children.Add($pc3dHost)

    $pcInspCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,0,0"
    $pcInspCard.Padding = New-Object System.Windows.Thickness(12, 12, 12, 12)
    $pcInspScroll = New-Object System.Windows.Controls.ScrollViewer
    $pcInspScroll.VerticalScrollBarVisibility = "Auto"; $pcInspScroll.MaxHeight = 470
    $pcInspBody = New-Object System.Windows.Controls.StackPanel
    $script:Ui.DiagPcArch3DInspectorBody = $pcInspBody
    $pcInspScroll.Content = $pcInspBody
    $pcInspCard.Child = $pcInspScroll
    [System.Windows.Controls.Grid]::SetColumn($pcInspCard, 1); [void]$gPcSplit.Children.Add($pcInspCard)

    [void]$spPc3D.Children.Add($gPcSplit)
    $cPc3D.Child = $spPc3D
    [void]$pc3dContainer.Children.Add($cPc3D)

    Render-DiagPcArch3DInspector -Node $null

    $btnRefPc3D.Add_Click({
        [void](Import-DiagTrameModule -Name "DiagTrame.Topo3D.ps1")
        Invoke-RefreshDiagPcArch3DAsync
    })
    $btnExpPc3D.Add_Click({
        [void](Import-DiagTrameModule -Name "DiagTrame.Topo3D.ps1")
        if ($null -eq $script:DiagPcArch3DCtrl) { return }
        if (Test-Path "Function:\Show-DiagTramePcArch3DExpandedWindow") {
            $null = Show-DiagTramePcArch3DExpandedWindow -SourceState $script:DiagPcArch3DCtrl.State
            $TxtStatusBar.Text = "Vue 3D PC ouverte dans une fenêtre dédiée redimensionnable."
        }
    })
    $btnCapPc3D.Add_Click({
        [void](Import-DiagTrameModule -Name "DiagTrame.Topo3D.ps1")
        if ($null -eq $script:DiagPcArch3DCtrl -or $null -eq $script:DiagPcArch3DCtrl.State.Model) {
            $TxtStatusBar.Text = "Actualisez d'abord la Vue 3D PC avant de capturer pour le Rapport."
            return
        }
        try {
            $capPc = Export-Topo3DCanvasPng -Target $script:DiagPcArch3DCtrl -Width 960 -Height 520
            if ($capPc -and $capPc.Ok) {
                $mPc = $script:DiagPcArch3DCtrl.State.Model
                $script:LastPcArch3DCaptureData = [PSCustomObject]@{
                    CapturedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                    HostName   = [string]$mPc.HostName
                    Width      = $capPc.Width
                    Height     = $capPc.Height
                    DataUri    = $capPc.DataUri
                }
                if ($script:Ui.TxtDiagPc3DStatus) { $script:Ui.TxtDiagPc3DStatus.Text = "✓ Capture 3D PC prête pour le Rapport HTML ($($mPc.HostName))" }
                $TxtStatusBar.Text = "Capture 3D PC enregistrée — sera insérée automatiquement dans le Rapport HTML."
            }
        } catch {
            Show-GuiError -Titre "Capture 3D PC" -Message $_.Exception.Message
        }
    })

    # ==========================================================================
    # 5. CONTENEUR MODE 3 : DETAILS TECHNIQUES & JOURNAUX (navigation via sélecteur haut droit)
    # ==========================================================================
    $detailsContainer = New-Object System.Windows.Controls.StackPanel
    $detailsContainer.Visibility = "Collapsed"
    $script:Ui.DiagDetailsContainer = $detailsContainer

    $script:Ui.ExpressResults = New-Object System.Windows.Controls.StackPanel
    [void]$detailsContainer.Children.Add($script:Ui.ExpressResults)
    Render-DiagDetailsPlaceholderCard

    return [PSCustomObject]@{
        LiveBanner       = $liveBanner
        OfflineCard      = $offlineCard
        SynthActionsCard = $unifiedSynthCard
        Pc3DContainer    = $pc3dContainer
        DetailsContainer = $detailsContainer
    }
}

function Render-DiagDetailsPlaceholderCard {
    $dest = $script:Ui.ExpressResults
    if ($null -eq $dest) { return }
    if ($null -ne $script:LastDiagExpressData) { return }

    $dest.Children.Clear()
    $card = New-UiCard -Margin "0,0,0,14"
    $card.Name    = "DiagDetailsEmptyStateCard"
    $card.Padding = New-Object System.Windows.Thickness(20, 18, 20, 18)
    $sp = New-Object System.Windows.Controls.StackPanel

    $hdr = New-Object System.Windows.Controls.Grid
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
    [void]$hdr.ColumnDefinitions.Add($hc0); [void]$hdr.ColumnDefinitions.Add($hc1)

    $spTit = New-Object System.Windows.Controls.StackPanel
    [void]$spTit.Children.Add((New-AppleText -Text "Détails techniques & Journaux Windows" -Size 16 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spTit.Children.Add((New-AppleText -Text "Affiche les 4 tuiles capteurs (Réseau, Disques, Services, Sécurité), les fiches pannes détectées et la corrélation des journaux système." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,3,12,0"))
    [System.Windows.Controls.Grid]::SetColumn($spTit, 0); [void]$hdr.Children.Add($spTit)

    $btnRunFull = New-Object System.Windows.Controls.Button
    $btnRunFull.Name    = "BtnDetailsRunFullDiag"
    $btnRunFull.Content = "Lancer le Diagnostic complet"
    $btnRunFull.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnRunFull.Height  = 36
    $btnRunFull.Padding = New-Object System.Windows.Thickness(16, 0, 16, 0)
    $btnRunFull.VerticalAlignment = "Center"
    $btnRunFull.Add_Click({
        Invoke-DiagnosticExpressScan -ForceIaAfter
    })
    $script:Ui.BtnDetailsRunFullDiag = $btnRunFull
    [System.Windows.Controls.Grid]::SetColumn($btnRunFull, 1); [void]$hdr.Children.Add($btnRunFull)
    [void]$sp.Children.Add($hdr)

    # Résumé rapide des informations déjà chargées en session
    $summaryCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,14,0,0"
    $summaryCard.Padding = New-Object System.Windows.Thickness(14, 12, 14, 12)
    $spSum = New-Object System.Windows.Controls.StackPanel
    [void]$spSum.Children.Add((New-AppleText -Text "Résumé rapide des données déjà chargées en session" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,8"))

    $hostLabel = $env:COMPUTERNAME
    $integDetail = "Collecte matérielle en cours en arrière-plan..."
    $integStatut = "INFO"
    if ($null -ne $script:LastIntegrityData) {
        $ig = $script:LastIntegrityData
        $scI = [int]$ig.ScoreGlobal
        $integStatut = if ($scI -ge 80) { "OK" } elseif ($scI -ge 50) { "ALERTE" } else { "CRITIQUE" }
        $idObj = if ($ig.PSObject.Properties["IdentitePoste"]) { $ig.IdentitePoste } else { $null }
        $osPart = if ($idObj -and $idObj.PSObject.Properties["OsNom"] -and $idObj.OsNom) { " • $($idObj.OsNom)" } elseif ($idObj -and $idObj.PSObject.Properties["OsVersion"] -and $idObj.OsVersion) { " • $($idObj.OsVersion)" } else { "" }
        $ipPart = if ($idObj -and $idObj.PSObject.Properties["Ipv4Locale"] -and $idObj.Ipv4Locale) { " • IP $($idObj.Ipv4Locale)" } else { "" }
        $integDetail = "Score $scI/100 ($($ig.EtatLabel))$osPart$ipPart"
    }
    Add-StatusRow -ParentPanel $spSum -Label "Poste & Intégrité ($hostLabel)" -Statut $integStatut -Detail $integDetail

    if ($null -ne $script:LastOneClickResult) {
        $oc = $script:LastOneClickResult
        Add-StatusRow -ParentPanel $spSum -Label "Maintenance 1-clic" -Statut "OK" -Detail "Exécutée à $($oc.Horodatage) — Disque libéré : $($oc.DiskFreedLabel) • RAM : $($oc.RamFreedLabel)"
    } else {
        Add-StatusRow -ParentPanel $spSum -Label "Maintenance 1-clic" -Statut "INFO" -Detail "Non encore lancée dans cette session (disponible depuis Cockpit Synthèse ou Ctrl+K)."
    }

    if ($null -ne $script:LastComplianceAuditData -and $script:LastComplianceAuditData.Score) {
        $cs = $script:LastComplianceAuditData.Score
        $cSt = if ([int]$cs.GlobalScore -ge 75 -and [int]$cs.CriticalFailCount -eq 0) { "OK" } elseif ([int]$cs.GlobalScore -ge 50) { "ALERTE" } else { "CRITIQUE" }
        Add-StatusRow -ParentPanel $spSum -Label "Conformité CIS / ANSSI" -Statut $cSt -Detail "Score $($cs.GlobalScore)/100 ($($cs.PassCount) PASS / $($cs.FailCount) FAIL)"
    }
    if ($null -ne $script:LastEventHuntData) {
        $eh = $script:LastEventHuntData
        $ehSt = if ($eh.AlertCount -gt 0) { "ALERTE" } else { "OK" }
        Add-StatusRow -ParentPanel $spSum -Label "Chasse Sigma .evtx (7j)" -Statut $ehSt -Detail ([string]$eh.Summary)
    }

    $summaryCard.Child = $spSum
    [void]$sp.Children.Add($summaryCard)

    $card.Child = $sp
    [void]$dest.Children.Add($card)
}

function Render-HardwareIntegrityDashboard {
    param(
        $Data = $null,
        [switch]$Loading
    )
    $hostPnl = $script:Ui.IntegrityDashHost
    if ($null -eq $hostPnl) { return }
    $hostPnl.Children.Clear()
    $script:Ui.PnpTilesGrid  = $null
    $script:Ui.DefautsBanner = $null

    if ($Loading -or $null -eq $Data) {
        $loadCard = New-UiCard -Margin "0,0,0,14"
        $gLoad = New-Object System.Windows.Controls.Grid
        $lc0 = New-Object System.Windows.Controls.ColumnDefinition; $lc0.Width = [System.Windows.GridLength]::Auto
        $lc1 = New-Object System.Windows.Controls.ColumnDefinition; $lc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $lc2 = New-Object System.Windows.Controls.ColumnDefinition; $lc2.Width = [System.Windows.GridLength]::Auto
        [void]$gLoad.ColumnDefinitions.Add($lc0); [void]$gLoad.ColumnDefinitions.Add($lc1); [void]$gLoad.ColumnDefinitions.Add($lc2)

        $dotL = New-Object System.Windows.Shapes.Ellipse; $dotL.Width = 10; $dotL.Height = 10; $dotL.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0); $dotL.VerticalAlignment = "Center"
        $dotL.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, "AccentBrush")
        [System.Windows.Controls.Grid]::SetColumn($dotL, 0); [void]$gLoad.Children.Add($dotL)

        $spL = New-Object System.Windows.Controls.StackPanel; $spL.VerticalAlignment = "Center"
        [void]$spL.Children.Add((New-AppleText -Text "Tableau de bord d'Intégrité Matérielle & Périphériques" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
        [void]$spL.Children.Add((New-AppleText -Text "Collecte asynchrone en arrière-plan (CPU/RAM, S.M.A.R.T., Réseau, Sécurité, Batterie, PnP)..." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
        [System.Windows.Controls.Grid]::SetColumn($spL, 1); [void]$gLoad.Children.Add($spL)

        $btnR0 = New-Object System.Windows.Controls.Button; $btnR0.Content = "Actualiser l'intégrité"; $btnR0.Style = $Window.FindResource("SecondaryButtonStyle"); $btnR0.Padding = New-Object System.Windows.Thickness(10, 5, 10, 5); $btnR0.FontSize = 11.5; $btnR0.VerticalAlignment = "Center"
        $btnR0.Add_Click({ Invoke-IntegrityDashboardRefresh -Manual })
        $script:Ui.BtnRefreshIntegrity = $btnR0
        [System.Windows.Controls.Grid]::SetColumn($btnR0, 2); [void]$gLoad.Children.Add($btnR0)

        $loadCard.Child = $gLoad
        [void]$hostPnl.Children.Add($loadCard)
        Render-HostIdentityCard -Loading
        return
    }

    # Calcul des seuils couleur / libellé garantis (80-100 Vert, 50-79 Orange, 0-49 Rouge)
    $scoreVal = [Math]::Max(0, [Math]::Min(100, [int]$Data.ScoreGlobal))
    if ($scoreVal -ge 80) {
        $colorKey  = "GreenBrush"
        $etatLabel = if ($Data.EtatLabel) { [string]$Data.EtatLabel } else { "Système Sain" }
    } elseif ($scoreVal -ge 50) {
        $colorKey  = "OrangeBrush"
        $etatLabel = if ($Data.EtatLabel) { [string]$Data.EtatLabel } else { "Vigilance requise" }
    } else {
        $colorKey  = "RedBrush"
        $etatLabel = if ($Data.EtatLabel) { [string]$Data.EtatLabel } else { "Intervention critique" }
    }

    # ==========================================================================
    # CARTE 1 : JAUGE CIRCULAIRE D'INTEGRITE (GAUCHE) + 5 BARRES SANTE (DROITE)
    # ==========================================================================
    $mainCard = New-UiCard -Margin "0,0,0,14"
    $spMain = New-Object System.Windows.Controls.StackPanel

    # Barre supérieure de la carte : titre + horodatage + bouton discret « Actualiser l'intégrité »
    $hdrTop = New-Object System.Windows.Controls.Grid; $hdrTop.Margin = New-Object System.Windows.Thickness(0, 0, 0, 14)
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
    [void]$hdrTop.ColumnDefinitions.Add($hc0); [void]$hdrTop.ColumnDefinitions.Add($hc1)

    $spTitle = New-Object System.Windows.Controls.StackPanel; $spTitle.VerticalAlignment = "Center"
    [void]$spTitle.Children.Add((New-AppleText -Text "Intégrité Matérielle & Système" -Size 15 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $horoTxt = if ($Data.Horodatage) { "Dernière mesure : $($Data.Horodatage)" } else { "Santé matérielle instantanée" }
    [void]$spTitle.Children.Add((New-AppleText -Text $horoTxt -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))

    $txtOptSum = New-AppleText -Text $script:LastOptimizeSummaryText -Size 11.5 -Weight "Medium" -ColorKey "GreenBrush" -Margin "0,4,0,0"
    $txtOptSum.Name = "TxtOptimizeSummary"
    $txtOptSum.Visibility = if ([string]::IsNullOrWhiteSpace($script:LastOptimizeSummaryText)) { "Collapsed" } else { "Visible" }
    $script:Ui.TxtOptimizeSummary = $txtOptSum
    [void]$spTitle.Children.Add($txtOptSum)
    [System.Windows.Controls.Grid]::SetColumn($spTitle, 0); [void]$hdrTop.Children.Add($spTitle)

    $hdrBtns = New-Object System.Windows.Controls.StackPanel
    $hdrBtns.Orientation = "Horizontal"; $hdrBtns.VerticalAlignment = "Center"

    $btnRefresh = New-Object System.Windows.Controls.Button
    $btnRefresh.Content = "Actualiser"
    $btnRefresh.ToolTip = "Actualiser le score d'intégrité matérielle et les 6 familles de périphériques"
    $btnRefresh.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnRefresh.Padding = New-Object System.Windows.Thickness(11, 5, 11, 5)
    $btnRefresh.FontSize = 11.5
    $btnRefresh.VerticalAlignment = "Center"
    $btnRefresh.Add_Click({ Invoke-IntegrityDashboardRefresh -Manual })
    $script:Ui.BtnRefreshIntegrity = $btnRefresh

    [void]$hdrBtns.Children.Add($btnRefresh)
    [System.Windows.Controls.Grid]::SetColumn($hdrBtns, 1); [void]$hdrTop.Children.Add($hdrBtns)
    [void]$spMain.Children.Add($hdrTop)

    # Grille 2 colonnes : Grand anneau Score global (104x104 à gauche) | 5 mini-tuiles anneaux (à droite)
    $bodyGrid = New-Object System.Windows.Controls.Grid
    $bc0 = New-Object System.Windows.Controls.ColumnDefinition; $bc0.Width = New-Object System.Windows.GridLength(132)
    $bc1 = New-Object System.Windows.Controls.ColumnDefinition; $bc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    [void]$bodyGrid.ColumnDefinitions.Add($bc0); [void]$bodyGrid.ColumnDefinitions.Add($bc1)

    # --- Colonne gauche : Grand anneau Score global (104x104) ---
    $leftCol = New-Object System.Windows.Controls.StackPanel
    $leftCol.VerticalAlignment   = "Center"
    $leftCol.HorizontalAlignment = "Center"
    $leftCol.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)

    $gaugeBox = New-Object System.Windows.Controls.Grid
    $gaugeBox.Name  = "GlobalScoreRingBox"
    $gaugeBox.Width = 104; $gaugeBox.Height = 104
    $script:Ui.IntegrityGlobalRingBox = $gaugeBox

    $trackRing = New-Object System.Windows.Shapes.Ellipse
    $trackRing.Width = 95; $trackRing.Height = 95
    $trackRing.StrokeThickness = 8.5
    $trackRing.Opacity = 0.45
    $trackRing.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, "BorderBrush")
    [void]$gaugeBox.Children.Add($trackRing)

    $arcPath = New-Object System.Windows.Shapes.Path
    $arcPath.Width  = 104; $arcPath.Height = 104
    $arcPath.StrokeThickness    = 8.5
    $arcPath.StrokeStartLineCap = [System.Windows.Media.PenLineCap]::Round
    $arcPath.StrokeEndLineCap   = [System.Windows.Media.PenLineCap]::Round
    $arcPath.Data               = New-IntegrityArcGeometry -Score $scoreVal -Center 52.0 -Radius 43.0
    $arcPath.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, $colorKey)
    $script:Ui.IntegrityArcPath = $arcPath
    Set-AnimatedArcGauge -Key "IntegrityGlobal" -ArcPath $arcPath -TargetScore $scoreVal -Center 52.0 -Radius 43.0 -DurationMs 220
    [void]$gaugeBox.Children.Add($arcPath)

    $centerStack = New-Object System.Windows.Controls.StackPanel
    $centerStack.VerticalAlignment = "Center"; $centerStack.HorizontalAlignment = "Center"
    $txtScore = New-AppleText -Text "$scoreVal %" -Size 21.5 -Weight "Bold" -ColorKey $colorKey
    $txtScore.HorizontalAlignment = "Center"
    $script:Ui.IntegrityScoreText = $txtScore
    $txtSub = New-AppleText -Text "Score global" -Size 10 -ColorKey "TextSecondaryBrush" -Margin "0,-2,0,0"
    $txtSub.HorizontalAlignment = "Center"
    [void]$centerStack.Children.Add($txtScore); [void]$centerStack.Children.Add($txtSub)
    [void]$gaugeBox.Children.Add($centerStack)

    [void]$leftCol.Children.Add($gaugeBox)

    # Pilule d'état dynamique sous la jauge
    $statePill = New-Object System.Windows.Controls.Border
    $statePill.CornerRadius = New-Object System.Windows.CornerRadius(10)
    $statePill.Padding      = New-Object System.Windows.Thickness(12, 3, 12, 3)
    $statePill.Margin       = New-Object System.Windows.Thickness(0, 7, 0, 0)
    $statePill.HorizontalAlignment = "Center"
    $statePill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $statePill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, $colorKey)
    $statePill.BorderThickness = New-Object System.Windows.Thickness(1)
    $txtState = New-AppleText -Text $etatLabel -Size 11.5 -Weight "SemiBold" -ColorKey $colorKey
    $txtState.HorizontalAlignment = "Center"
    $script:Ui.IntegrityStateText = $txtState
    $statePill.Child = $txtState
    [void]$leftCol.Children.Add($statePill)

    [System.Windows.Controls.Grid]::SetColumn($leftCol, 0)
    [void]$bodyGrid.Children.Add($leftCol)

    # --- Colonne droite : Grille de 5 mini-tuiles colonnes avec mini-anneaux (46x46, épaisseur 4,5 px) ---
    $ringsGrid = New-Object System.Windows.Controls.Grid
    $ringsGrid.Name = "IntegrityMiniRingsGrid"
    $ringsGrid.VerticalAlignment = "Center"
    for ($ci = 0; $ci -lt 5; $ci++) {
        $colDef = New-Object System.Windows.Controls.ColumnDefinition
        $colDef.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        [void]$ringsGrid.ColumnDefinitions.Add($colDef)
    }

    $subSpecs = @(
        @{ Title = "Processeur"; Data = $Data.BarCpuRam },
        @{ Title = "Stockage";   Data = $Data.BarStockage },
        @{ Title = "Réseau";     Data = $Data.BarReseau },
        @{ Title = "Sécurité";   Data = $Data.BarSecurite },
        @{ Title = "Batterie";   Data = $Data.BarBatterie }
    )

    $script:Ui.IntegrityMiniRings = New-Object System.Collections.Generic.List[object]
    $tileIdx = 0
    foreach ($spec in $subSpecs) {
        $bar = $spec.Data
        $bScore = if ($null -ne $bar) { [Math]::Max(0, [Math]::Min(100, [int]$bar.Score)) } else { 0 }
        $bStat  = if ($null -ne $bar) { [string]$bar.Statut } else { "INFO" }
        $bDet   = if ($null -ne $bar -and -not [string]::IsNullOrWhiteSpace([string]$bar.Detail)) { [string]$bar.Detail } else { "—" }
        $bFullTitle = if ($null -ne $bar -and $bar.Titre) { [string]$bar.Titre } else { $spec.Title }

        $bColor = switch ($bStat) {
            "ECHEC"  { "RedBrush" }
            "ALERTE" { "OrangeBrush" }
            default  { if ($bScore -ge 80) { "GreenBrush" } elseif ($bScore -ge 50) { "OrangeBrush" } else { "RedBrush" } }
        }

        $tile = New-Object System.Windows.Controls.Border
        $tile.Name            = "IntegrityMiniTile_$tileIdx"
        $tile.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $tile.BorderThickness = New-Object System.Windows.Thickness(0)
        $tile.Padding         = New-Object System.Windows.Thickness(5, 8, 5, 8)
        $tile.Margin          = New-Object System.Windows.Thickness(0, 0, $(if ($tileIdx -lt 4) { 5 } else { 0 }), 0)
        $tile.ToolTip         = "$bFullTitle ($bScore %) — $bDet"
        $tile.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")

        $spTile = New-Object System.Windows.Controls.StackPanel
        $spTile.HorizontalAlignment = "Stretch"
        $spTile.VerticalAlignment   = "Center"

        # Mini-anneau circulaire vectoriel (46x46, épaisseur 4,5 px)
        $miniBox = New-Object System.Windows.Controls.Grid
        $miniBox.Name   = "MiniRingBox_$tileIdx"
        $miniBox.Width  = 46
        $miniBox.Height = 46
        $miniBox.HorizontalAlignment = "Center"
        $miniBox.Margin = New-Object System.Windows.Thickness(0, 0, 0, 7)

        $miniTrack = New-Object System.Windows.Shapes.Ellipse
        $miniTrack.Width           = 43.5
        $miniTrack.Height          = 43.5
        $miniTrack.StrokeThickness = 4.5
        $miniTrack.Opacity         = 0.45
        $miniTrack.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, "BorderBrush")
        [void]$miniBox.Children.Add($miniTrack)

        $miniArc = New-Object System.Windows.Shapes.Path
        $miniArc.Name               = "MiniRingArc_$tileIdx"
        $miniArc.Width              = 46
        $miniArc.Height             = 46
        $miniArc.StrokeThickness    = 4.5
        $miniArc.StrokeStartLineCap = [System.Windows.Media.PenLineCap]::Round
        $miniArc.StrokeEndLineCap   = [System.Windows.Media.PenLineCap]::Round
        $miniArc.Data               = New-IntegrityArcGeometry -Score $bScore -Center 23.0 -Radius 19.5
        $miniArc.SetResourceReference([System.Windows.Shapes.Shape]::StrokeProperty, $bColor)
        [void]$miniBox.Children.Add($miniArc)

        $txtPct = New-AppleText -Text "$bScore%" -Size 11 -Weight "Bold" -ColorKey $bColor
        $txtPct.HorizontalAlignment = "Center"
        $txtPct.VerticalAlignment   = "Center"
        [void]$miniBox.Children.Add($txtPct)

        [void]$spTile.Children.Add($miniBox)

        # Titre en gras du sous-système
        $txtTitle = New-AppleText -Text $spec.Title -Size 12 -Weight "Bold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,3"
        $txtTitle.HorizontalAlignment = "Center"
        $txtTitle.TextAlignment       = "Center"
        [void]$spTile.Children.Add($txtTitle)

        # Métrique compacte en dessous (2 lignes max, détail complet au survol)
        $txtMetric = New-AppleText -Text $bDet -Size 10.5 -ColorKey "TextSecondaryBrush"
        $txtMetric.HorizontalAlignment = "Center"
        $txtMetric.TextAlignment       = "Center"
        $txtMetric.TextTrimming        = [System.Windows.TextTrimming]::CharacterEllipsis
        $txtMetric.MaxHeight           = 30
        [void]$spTile.Children.Add($txtMetric)

        $tile.Child = $spTile
        [System.Windows.Controls.Grid]::SetColumn($tile, $tileIdx)
        [void]$ringsGrid.Children.Add($tile)

        $script:Ui.IntegrityMiniRings.Add([PSCustomObject]@{
            Title      = $spec.Title
            Score      = $bScore
            ColorKey   = $bColor
            TileBorder = $tile
            RingBox    = $miniBox
            ArcPath    = $miniArc
            PctText    = $txtPct
            MetricText = $txtMetric
        })
        $tileIdx++
    }

    [System.Windows.Controls.Grid]::SetColumn($ringsGrid, 1)
    [void]$bodyGrid.Children.Add($ringsGrid)
    [void]$spMain.Children.Add($bodyGrid)
    $mainCard.Child = $spMain
    [void]$hostPnl.Children.Add($mainCard)

    # ==========================================================================
    # CARTE 2 : ETAT DES PERIPHERIQUES COMPACT (6 MINI-BADGES SUR 1 LIGNE + DEFAUTS)
    # ==========================================================================
    $defauts = @($Data.DefautsMateriels)
    # Style uniforme sans bordure orange criarde autour de la carte (v7.5)
    $pnpCard = New-UiCard -BorderKey "BorderBrush" -Margin "0,0,0,14"
    $pnpCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $spPnp = New-Object System.Windows.Controls.StackPanel

    $pnpHdr = New-Object System.Windows.Controls.Grid; $pnpHdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $pc0 = New-Object System.Windows.Controls.ColumnDefinition; $pc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $pc1 = New-Object System.Windows.Controls.ColumnDefinition; $pc1.Width = [System.Windows.GridLength]::Auto
    [void]$pnpHdr.ColumnDefinitions.Add($pc0); [void]$pnpHdr.ColumnDefinitions.Add($pc1)

    [void]$pnpHdr.Children.Add((New-AppleText -Text "État des Périphériques" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $pnpBadgeTxt = if ($defauts.Count -gt 0) { "$($defauts.Count) défaut(s) détecté(s)" } else { "6 familles • OK" }
    $pnpBadgeLvl = if ($defauts.Count -gt 0) { "ECHEC" } else { "OK" }
    $pnpBadge = New-UiBadge -Text $pnpBadgeTxt -Level $pnpBadgeLvl
    [System.Windows.Controls.Grid]::SetColumn($pnpBadge, 1); [void]$pnpHdr.Children.Add($pnpBadge)
    [void]$spPnp.Children.Add($pnpHdr)

    # 6 mini-badges compacts adaptatifs (3x2 en colonne étroite, 6x1 en large — zéro troncature)
    $uGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
    $wCurPnp = if (Test-Path "Function:\Get-SafeResponsiveWidth") { Get-SafeResponsiveWidth } else { 1280.0 }
    if ($wCurPnp -ge 1280.0 -and $wCurPnp -lt 1520.0) {
        $uGrid.Columns = 3
        $uGrid.Rows    = 2
    } else {
        $uGrid.Columns = 6
        $uGrid.Rows    = 1
    }
    $uGrid.Margin  = New-Object System.Windows.Thickness(-3, 0, -3, -4)
    $script:Ui.PnpTilesGrid = $uGrid

    $shortNamesMap = @{
        "Affichage (GPU)"         = "GPU"
        "Réseau / Wi-Fi"          = "Réseau"
        "Audio"                   = "Audio"
        "USB & Contrôleurs"       = "USB"
        "Stockage"                = "Stockage"
        "Imprimantes / Bluetooth" = "Impr. / BT"
    }

    foreach ($fam in @($Data.FamillesPnp)) {
        $fColor = switch ([string]$fam.Statut) {
            "ECHEC"  { "RedBrush" }
            "ALERTE" { "OrangeBrush" }
            default  { "GreenBrush" }
        }
        $shortLbl = if ($shortNamesMap.ContainsKey([string]$fam.Famille)) { $shortNamesMap[[string]$fam.Famille] } else { [string]$fam.Famille }

        $pill = New-Object System.Windows.Controls.Border
        $pill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $pill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $pill.BorderThickness = New-Object System.Windows.Thickness(1)
        $pill.CornerRadius    = New-Object System.Windows.CornerRadius(9)
        $pill.Padding         = New-Object System.Windows.Thickness(8, 6, 8, 6)
        $pill.Margin          = New-Object System.Windows.Thickness(3, 0, 3, 4)
        $pill.ToolTip         = "$($fam.Famille)`nPériphérique : $($fam.Principal)`nÉtat : $($fam.Badge)"

        $gPill = New-Object System.Windows.Controls.Grid
        $gc0 = New-Object System.Windows.Controls.ColumnDefinition; $gc0.Width = [System.Windows.GridLength]::Auto
        $gc1 = New-Object System.Windows.Controls.ColumnDefinition; $gc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $gc2 = New-Object System.Windows.Controls.ColumnDefinition; $gc2.Width = [System.Windows.GridLength]::Auto
        [void]$gPill.ColumnDefinitions.Add($gc0); [void]$gPill.ColumnDefinitions.Add($gc1); [void]$gPill.ColumnDefinitions.Add($gc2)

        if ($fam.Glyph) {
            $icF = New-Object System.Windows.Controls.TextBlock
            $icF.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
            $icF.Text = [string]$fam.Glyph; $icF.FontSize = 12.5; $icF.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0); $icF.VerticalAlignment = "Center"
            $icF.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush")
            [System.Windows.Controls.Grid]::SetColumn($icF, 0); [void]$gPill.Children.Add($icF)
        }

        $lblShort = New-AppleText -Text $shortLbl -Size 11.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
        $lblShort.TextWrapping = "NoWrap"; $lblShort.TextTrimming = "CharacterEllipsis"; $lblShort.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($lblShort, 1); [void]$gPill.Children.Add($lblShort)

        $dotF = New-Object System.Windows.Shapes.Ellipse; $dotF.Width = 7; $dotF.Height = 7; $dotF.Margin = New-Object System.Windows.Thickness(5, 0, 0, 0); $dotF.VerticalAlignment = "Center"
        $dotF.SetResourceReference([System.Windows.Shapes.Shape]::FillProperty, $fColor)
        [System.Windows.Controls.Grid]::SetColumn($dotF, 2); [void]$gPill.Children.Add($dotF)

        $pill.Child = $gPill
        [void]$uGrid.Children.Add($pill)
    }
    [void]$spPnp.Children.Add($uGrid)

    # Priorité aux défauts : bandeau immédiatement visible sous les 6 mini-badges, boutons alignés à droite
    if ($defauts.Count -gt 0) {
        $banner = New-Object System.Windows.Controls.Border
        $banner.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "ErrorCardBgBrush")
        $banner.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $banner.BorderThickness = New-Object System.Windows.Thickness(1)
        $banner.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $banner.Padding         = New-Object System.Windows.Thickness(12, 9, 12, 9)
        $banner.Margin          = New-Object System.Windows.Thickness(0, 10, 0, 0)
        $script:Ui.DefautsBanner = $banner

        $gDef = New-Object System.Windows.Controls.Grid
        $dc0 = New-Object System.Windows.Controls.ColumnDefinition; $dc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $dc1 = New-Object System.Windows.Controls.ColumnDefinition; $dc1.Width = [System.Windows.GridLength]::Auto
        [void]$gDef.ColumnDefinitions.Add($dc0); [void]$gDef.ColumnDefinitions.Add($dc1)

        $spDefList = New-Object System.Windows.Controls.StackPanel; $spDefList.VerticalAlignment = "Center"; $spDefList.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
        [void]$spDefList.Children.Add((New-AppleText -Text "⚠ Défauts matériels / pilotes détectés ($($defauts.Count))" -Size 12 -Weight "SemiBold" -ColorKey "RedBrush" -Margin "0,0,0,4"))

        $defSummaryLines = New-Object System.Collections.Generic.List[object]
        foreach ($dItem in ($defauts | Select-Object -First 6)) {
            $lineTxt = "• $($dItem.Nom) — $($dItem.Libelle)"
            $defSummaryLines.Add($lineTxt)
            [void]$spDefList.Children.Add((New-AppleText -Text $lineTxt -Size 11.5 -ColorKey "TextPrimaryBrush" -Margin "0,1,0,1"))
        }
        if ($defauts.Count -gt 6) {
            [void]$spDefList.Children.Add((New-AppleText -Text "... et $($defauts.Count - 6) autre(s) périphérique(s) en erreur." -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
        }
        [System.Windows.Controls.Grid]::SetColumn($spDefList, 0); [void]$gDef.Children.Add($spDefList)

        $btnBarDef = New-Object System.Windows.Controls.StackPanel
        $btnBarDef.Orientation = "Horizontal"
        $btnBarDef.VerticalAlignment = "Center"
        $btnBarDef.HorizontalAlignment = "Right"

        $btnDevMgmt = New-Object System.Windows.Controls.Button
        $btnDevMgmt.Content = "Gestionnaire de périphériques"
        $btnDevMgmt.Style   = $Window.FindResource("SecondaryButtonStyle")
        $btnDevMgmt.FontSize = 11.5
        $btnDevMgmt.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
        $btnDevMgmt.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 0)
        $btnDevMgmt.Add_Click({ try { Start-Process "devmgmt.msc" } catch {} })

        $iaPromptDef = "Les périphériques Windows suivants présentent une erreur dans le Gestionnaire de périphériques (ConfigManagerErrorCode != 0) :`n" + ($defSummaryLines -join "`n") + "`nExplique la cause probable de chaque code d'erreur et propose les actions de dépannage SysAdmin précises (pilote, chipset, matériel, registre)."
        $btnIaDef = New-Object System.Windows.Controls.Button
        $btnIaDef.Content = "Diagnostiquer (IA)"
        $btnIaDef.Style   = $Window.FindResource("SecondaryButtonStyle")
        $btnIaDef.FontSize = 11.5
        $btnIaDef.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
        $btnIaDef.Tag     = $iaPromptDef
        $btnIaDef.Add_Click({
            param($s, $e)
            $qDef = [string]$s.Tag
            $ep = Get-IaEndpointConfig
            if (-not $ep.Ready) {
                if ($script:Ui.IntegrityIaHost) {
                    $script:Ui.IntegrityIaHost.Children.Clear()
                    [void]$script:Ui.IntegrityIaHost.Children.Add((New-AppleText -Text "◌ Démarrage 1-clic du moteur IA en cours… Le diagnostic des périphériques démarrera automatiquement." -Size 12 -ColorKey "OrangeBrush" -Margin "4,4,4,4"))
                }
                $script:Ui.PendingDefQuery = $qDef
                Start-IaOneClick -OnReady {
                    Invoke-DiagnosticAiJsonAnalysis -UserQuery $script:Ui.PendingDefQuery -TargetPanel $script:Ui.IntegrityIaHost -Title "Diagnostic IA — Périphériques en erreur"
                }
                return
            }
            Invoke-DiagnosticAiJsonAnalysis -UserQuery $qDef -TargetPanel $script:Ui.IntegrityIaHost -Title "Diagnostic IA — Périphériques en erreur"
        })

        [void]$btnBarDef.Children.Add($btnDevMgmt)
        [void]$btnBarDef.Children.Add($btnIaDef)
        [System.Windows.Controls.Grid]::SetColumn($btnBarDef, 1); [void]$gDef.Children.Add($btnBarDef)

        $banner.Child = $gDef
        [void]$spPnp.Children.Add($banner)

        $script:Ui.IntegrityIaHost = New-Object System.Windows.Controls.StackPanel
        $script:Ui.IntegrityIaHost.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
        [void]$spPnp.Children.Add($script:Ui.IntegrityIaHost)
    }

    $pnpCard.Child = $spPnp
    [void]$hostPnl.Children.Add($pnpCard)

    # Met à jour la pilule compacte Identité du Poste dans le bandeau supérieur (plus de doublon sous les périphériques)
    $idInfo = if ($Data.PSObject.Properties["IdentitePoste"]) { $Data.IdentitePoste } else { $null }
    Render-HostIdentityCard -Identity $idInfo
    if ($null -eq $script:LastDiagExpressData -and (Test-Path "Function:\Render-DiagDetailsPlaceholderCard")) {
        Render-DiagDetailsPlaceholderCard
    }
    if (Test-Path "Function:\Invoke-CardEntranceAnimation") {
        Invoke-CardEntranceAnimation -Elements @($mainCard, $pnpCard) -StaggerMs 45 -DurationMs 165
    }
}

function Render-OfflineWindowsPanel {
    param([switch]$ShowEmptyHint, [switch]$SkipScan)
    $listHost = $script:Ui.OfflineOsListHost
    if ($null -eq $listHost) { return }
    $listHost.Children.Clear()

    $vols = @()
    if (-not $SkipScan) {
        try { $vols = @(Get-OfflineWindowsInstallationsBackend) } catch {}
    }

    if ($vols.Count -eq 0) {
        $sysD = if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) { $env:SystemDrive } else { "C:" }
        [void]$listHost.Children.Add((New-AppleText -Text "Aucun autre volume Windows monté ou volume BitLocker verrouillé détecté (système actif : $sysD\). Branchez un disque client à froid puis cliquez sur « Scanner les disques »." -Size 11.5 -ColorKey "TextSecondaryBrush"))
        return
    }

    foreach ($v in $vols) {
        $isBdeLocked = ($v.PSObject.Properties["BitLockerLocked"] -and [bool]$v.BitLockerLocked)
        $isBdeEnc    = ($v.PSObject.Properties["BitLockerEncrypted"] -and [bool]$v.BitLockerEncrypted)
        $smartStat   = if ($v.PSObject.Properties["SmartStatus"] -and $v.SmartStatus) { [string]$v.SmartStatus } else { "INFO" }
        $smartSum    = if ($v.PSObject.Properties["SmartSummary"] -and $v.SmartSummary) { [string]$v.SmartSummary } else { "" }

        $rowCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,0,8"
        $rowCard.Padding = New-Object System.Windows.Thickness(12, 8, 12, 8)
        $gRow = New-Object System.Windows.Controls.Grid
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::Auto
        [void]$gRow.ColumnDefinitions.Add($c0); [void]$gRow.ColumnDefinitions.Add($c1)

        $spL = New-Object System.Windows.Controls.StackPanel; $spL.VerticalAlignment = "Center"; $spL.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
        $spTop = New-Object System.Windows.Controls.WrapPanel; $spTop.VerticalAlignment = "Center"
        if ($isBdeLocked) {
            $bdgLock = New-UiBadge -Text "BitLocker verrouillé" -Level "ALERTE"
            $bdgLock.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
            [void]$spTop.Children.Add($bdgLock)
        } else {
            $bdgOff = New-UiBadge -Text "HORS-LIGNE" -Level "INFO"
            $bdgOff.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
            [void]$spTop.Children.Add($bdgOff)
            if ($isBdeEnc) {
                $bdgDec = New-UiBadge -Text "BitLocker déverrouillé" -Level "OK"
                $bdgDec.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
                [void]$spTop.Children.Add($bdgDec)
            }
        }
        if ($smartStat -in @("ALERTE", "CRITIQUE")) {
            $bdgSm = New-UiBadge -Text "SMART $smartStat" -Level $smartStat
            $bdgSm.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
            [void]$spTop.Children.Add($bdgSm)
        }
        [void]$spTop.Children.Add((New-AppleText -Text "$($v.RootPath) ($($v.VolumeLabel)) — $($v.OsLabel)" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
        [void]$spL.Children.Add($spTop)

        if ($isBdeLocked) {
            $detTxt = "Volume chiffré inaccessible tant qu'il est verrouillé — utilisez la clé de récupération 48 chiffres pour le déverrouiller en lecture."
            if (-not [string]::IsNullOrWhiteSpace($smartSum)) { $detTxt = "$smartSum • $detTxt" }
            $detColor = if ($smartStat -eq "CRITIQUE") { "RedBrush" } elseif ($smartStat -eq "ALERTE") { "OrangeBrush" } else { "TextSecondaryBrush" }
            [void]$spL.Children.Add((New-AppleText -Text $detTxt -Size 11.5 -ColorKey $detColor -Margin "0,3,0,0"))
        } else {
            $freeWarn = if ($v.FreePct -lt 10 -or $smartStat -eq "CRITIQUE") { "CRITIQUE" } elseif ($v.FreePct -lt 20 -or $smartStat -eq "ALERTE") { "ALERTE" } else { "TextSecondaryBrush" }
            $freeColor = switch ($freeWarn) { "CRITIQUE" { "RedBrush" } "ALERTE" { "OrangeBrush" } default { "TextSecondaryBrush" } }
            $detTxt = "Espace libre : $($v.FreeGb) Go / $($v.TotalGb) Go ($($v.FreePct) %)"
            if ($v.KernelVersion) { $detTxt += " • Noyau : $($v.KernelVersion)" }
            if ($v.MinidumpCount -gt 0) { $detTxt += " • $($v.MinidumpCount) minidump(s) BSOD" }
            if (-not [string]::IsNullOrWhiteSpace($smartSum)) { $detTxt += " • $smartSum" }
            [void]$spL.Children.Add((New-AppleText -Text $detTxt -Size 11.5 -ColorKey $freeColor -Margin "0,3,0,0"))
        }
        [System.Windows.Controls.Grid]::SetColumn($spL, 0); [void]$gRow.Children.Add($spL)

        if ($isBdeLocked) {
            $btnUnlock = New-Object System.Windows.Controls.Button
            $btnUnlock.Name    = "BtnUnlockBitLocker_$($v.DriveLetter.Substring(0,1))"
            $btnUnlock.Content = "Déverrouiller"
            $btnUnlock.Style   = $Window.FindResource("FlatToolbarButtonStyle")
            $btnUnlock.FontSize = 11.5
            $btnUnlock.Padding  = New-Object System.Windows.Thickness(10, 5, 10, 5)
            $btnUnlock.VerticalAlignment = "Center"
            $btnUnlock.Tag     = $v.DriveLetter
            $btnUnlock.ToolTip = "Déverrouiller $($v.DriveLetter) via manage-bde -unlock avec la clé de récupération 48 chiffres (sans désactiver BitLocker)"
            $btnUnlock.Add_Click({
                param($s, $e)
                $drvLet = ([string]$s.Tag).TrimEnd('\').ToUpperInvariant()
                if ($drvLet -notmatch '^[A-Z]:$') { return }
                if ($env:TROUSSE_GUI_NO_MSGBOX) { return }

                # Boîte de dialogue modale WPF pour la clé de récupération BitLocker 48 chiffres
                $dlgBde = New-Object System.Windows.Window
                $dlgBde.Title = "Déverrouiller BitLocker — $drvLet"
                $dlgBde.Owner = $Window
                $dlgBde.WindowStartupLocation = "CenterOwner"
                $dlgBde.ResizeMode = "NoResize"
                $dlgBde.SizeToContent = "Height"
                $dlgBde.Width = 490
                $dlgBde.Resources = $Window.Resources
                $dlgBde.SetResourceReference([System.Windows.Window]::BackgroundProperty, "AppBgBrush")

                $spDlg = New-Object System.Windows.Controls.StackPanel
                $spDlg.Margin = New-Object System.Windows.Thickness(18, 16, 18, 16)
                [void]$spDlg.Children.Add((New-AppleText -Text "Déverrouillage BitLocker en lecture — Volume $drvLet" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,6"))
                [void]$spDlg.Children.Add((New-AppleText -Text "Saisissez ou collez la clé de récupération BitLocker (48 chiffres, avec ou sans tirets). Le chiffrement reste intact (déverrouillage de session uniquement)." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,12"))

                $tbKey = New-Object System.Windows.Controls.TextBox
                $tbKey.Style = $Window.FindResource("DarkTextBoxStyle")
                $tbKey.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
                $tbKey.FontSize = 12.5
                $tbKey.Padding = New-Object System.Windows.Thickness(10, 7, 10, 7)
                $tbKey.ToolTip = "Format : 000000-000000-000000-000000-000000-000000-000000-000000"
                [void]$spDlg.Children.Add($tbKey)

                $tbErr = New-AppleText -Text "" -Size 11 -ColorKey "RedBrush" -Margin "0,6,0,0"
                $tbErr.Visibility = "Collapsed"
                [void]$spDlg.Children.Add($tbErr)

                $spBtns = New-Object System.Windows.Controls.StackPanel
                $spBtns.Orientation = "Horizontal"; $spBtns.HorizontalAlignment = "Right"; $spBtns.Margin = New-Object System.Windows.Thickness(0, 14, 0, 0)
                $bCancel = New-Object System.Windows.Controls.Button; $bCancel.Content = "Annuler"; $bCancel.Style = $Window.FindResource("SecondaryButtonStyle"); $bCancel.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $bCancel.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0); $bCancel.IsCancel = $true
                $bOk = New-Object System.Windows.Controls.Button; $bOk.Content = "Déverrouiller"; $bOk.Style = $Window.FindResource("PrimaryButtonStyle"); $bOk.Padding = New-Object System.Windows.Thickness(14, 6, 14, 6); $bOk.IsDefault = $true
                [void]$spBtns.Children.Add($bCancel); [void]$spBtns.Children.Add($bOk)
                [void]$spDlg.Children.Add($spBtns)
                $dlgBde.Content = $spDlg

                $dlgState = @{ RecoveryKey = "" }
                $bCancel.Add_Click({ $dlgBde.DialogResult = $false; $dlgBde.Close() }.GetNewClosure())
                $bOk.Add_Click({
                    $digitsOnly = ($tbKey.Text -replace '[\s\-]', '')
                    if ($digitsOnly -notmatch '^\d{48}$') {
                        $tbErr.Text = "Clé invalide : exactement 48 chiffres requis ($($digitsOnly.Length) détecté(s))."
                        $tbErr.Visibility = "Visible"
                        return
                    }
                    $groups = for ($gi = 0; $gi -lt 48; $gi += 6) { $digitsOnly.Substring($gi, 6) }
                    $dlgState.RecoveryKey = ($groups -join "-")
                    $dlgBde.DialogResult = $true
                    $dlgBde.Close()
                }.GetNewClosure())

                $tbKey.Focus() | Out-Null
                $okRes = $dlgBde.ShowDialog()
                if ($okRes -ne $true -or [string]::IsNullOrWhiteSpace($dlgState.RecoveryKey)) { return }

                $outHost = $script:Ui.OfflineOsAnalysisHost
                Start-AsyncTask -StatusMessage "Déverrouillage BitLocker en lecture sur $drvLet (manage-bde -unlock)..." -ErrorPanel $outHost -Arguments @{ DriveLetter = $drvLet; RecoveryKeyValue = $dlgState.RecoveryKey } -WorkBlock {
                    param($DriveLetter, $RecoveryKeyValue)
                    $sysD = if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) { $env:SystemDrive.TrimEnd('\').ToUpperInvariant() } else { "C:" }
                    if ($DriveLetter -eq $sysD) { throw "Refus de sécurité : impossible d'opérer sur le volume système actif ($sysD)." }
                    if ($DriveLetter -notmatch '^[A-Z]:$' -or $RecoveryKeyValue -notmatch '^\d{6}(-\d{6}){7}$') {
                        throw "Paramètres BitLocker invalides."
                    }
                    $mbdeExe = Join-Path -Path $env:WINDIR -ChildPath "System32\manage-bde.exe"
                    if (-not (Test-Path -LiteralPath $mbdeExe)) { $mbdeExe = "manage-bde.exe" }
                    $psi = New-Object System.Diagnostics.ProcessStartInfo($mbdeExe, "-unlock $DriveLetter -RecoveryPassword $RecoveryKeyValue")
                    $psi.UseShellExecute        = $false
                    $psi.RedirectStandardOutput = $true
                    $psi.RedirectStandardError  = $true
                    $psi.CreateNoWindow         = $true
                    try {
                        $oemCp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage
                        $psi.StandardOutputEncoding = [System.Text.Encoding]::GetEncoding($oemCp)
                        $psi.StandardErrorEncoding  = [System.Text.Encoding]::GetEncoding($oemCp)
                    } catch {}
                    $p = [System.Diagnostics.Process]::Start($psi)
                    $outTxt = $p.StandardOutput.ReadToEnd()
                    $errTxt = $p.StandardError.ReadToEnd()
                    if (-not $p.WaitForExit(15000)) {
                        try { $p.Kill() } catch {}
                        return [PSCustomObject]@{ Ok = $false; DriveLetter = $DriveLetter; ExitCode = -1; Output = "Timeout manage-bde -unlock (15s)." }
                    }
                    $combined = (($outTxt + "`n" + $errTxt).Trim())
                    return [PSCustomObject]@{ Ok = ($p.ExitCode -eq 0); DriveLetter = $DriveLetter; ExitCode = $p.ExitCode; Output = $combined }
                } -OnComplete {
                    param($raw)
                    $uRes = $raw | Select-Object -First 1
                    if ($uRes -and $uRes.Ok) {
                        Render-OfflineWindowsPanel -ShowEmptyHint
                        $TxtStatusBar.Text = "Volume $($uRes.DriveLetter) déverrouillé en lecture (BitLocker) — prêt pour l'analyse hors-ligne."
                    } else {
                        $msgErr = if ($uRes -and (-not [string]::IsNullOrWhiteSpace($uRes.Output))) { $uRes.Output } else { "Échec du déverrouillage BitLocker (vérifiez la clé 48 chiffres et les droits administrateur)." }
                        Show-GuiError -Titre "Déverrouillage BitLocker ($($uRes.DriveLetter))" -Message $msgErr -TargetPanel $script:Ui.OfflineOsAnalysisHost
                    }
                }
            })
            [System.Windows.Controls.Grid]::SetColumn($btnUnlock, 1); [void]$gRow.Children.Add($btnUnlock)
        } else {
            $btnAnalyze = New-Object System.Windows.Controls.Button
            $btnAnalyze.Content = "Analyser journaux .evtx / DISM hors-ligne"
            $btnAnalyze.Style   = $Window.FindResource("PrimaryButtonStyle")
            $btnAnalyze.FontSize = 11.5
            $btnAnalyze.Padding  = New-Object System.Windows.Thickness(12, 6, 12, 6)
            $btnAnalyze.VerticalAlignment = "Center"
            $btnAnalyze.Tag     = $v.RootPath
            $btnAnalyze.ToolTip = "Analyse strictement en lecture seule des journaux .evtx, BugCheck (ID 1001), Minidumps et de l'image DISM (/CheckHealth) sur $($v.RootPath)"
            $btnAnalyze.Add_Click({
                param($s, $e)
                $rootPath = [string]$s.Tag
                $outHost  = $script:Ui.OfflineOsAnalysisHost
                if ($outHost) { $outHost.Children.Clear() }
                Start-AsyncTask -StatusMessage "Analyse hors-ligne (lecture seule) de $rootPath (.evtx, BugCheck 1001 & DISM /CheckHealth)..." -ErrorPanel $outHost -Arguments @{ TargetRoot = $rootPath } -WorkBlock {
                    param($TargetRoot)
                    return (Invoke-OfflineWindowsAnalysisBackend -TargetRoot $TargetRoot)
                } -OnComplete {
                    param($raw)
                    $res = $raw | Select-Object -First 1
                    $dest = $script:Ui.OfflineOsAnalysisHost
                    if ($null -eq $dest -or $null -eq $res) { return }
                    $script:LastOfflineAnalysisData = $res
                    $dest.Children.Clear()

                    $resCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,6,0,0"
                    $resCard.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                    $spR = New-Object System.Windows.Controls.StackPanel

                    $gResTop = New-Object System.Windows.Controls.Grid; $gResTop.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
                    $rc0 = New-Object System.Windows.Controls.ColumnDefinition; $rc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                    $rc1 = New-Object System.Windows.Controls.ColumnDefinition; $rc1.Width = [System.Windows.GridLength]::Auto
                    [void]$gResTop.ColumnDefinitions.Add($rc0); [void]$gResTop.ColumnDefinitions.Add($rc1)
                    [void]$gResTop.Children.Add((New-AppleText -Text "Bilan Windows hors-ligne — $($res.TargetRoot) (lecture seule)" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
                    $bCp = New-CopySmallButton -Label "Copier l'analyse" -TextToCopy $res.ReportText -StatusMessage "Rapport d'analyse Windows hors-ligne copié."
                    [System.Windows.Controls.Grid]::SetColumn($bCp, 1); [void]$gResTop.Children.Add($bCp)
                    [void]$spR.Children.Add($gResTop)

                    Add-StatusRow -ParentPanel $spR -Label "Édition Windows (DISM)" -Statut "INFO" -Detail $res.Edition
                    Add-StatusRow -ParentPanel $spR -Label "Santé DISM (/CheckHealth)" -Statut $res.DismStatus -Detail $res.DismSummary
                    if ($res.PSObject.Properties["SmartSummary"] -and (-not [string]::IsNullOrWhiteSpace($res.SmartSummary)) -and $res.SmartSummary -ne "Non relevé") {
                        Add-StatusRow -ParentPanel $spR -Label "SMART disque cible" -Statut $res.SmartStatus -Detail $res.SmartSummary
                    }
                    $evSt = if ($res.CriticalCount -gt 0) { "CRITIQUE" } elseif ($res.Events.Count -gt 0) { "ALERTE" } else { "OK" }
                    Add-StatusRow -ParentPanel $spR -Label "Journaux .evtx hors-ligne" -Statut $evSt -Detail "$($res.Events.Count) erreur(s) récente(s) dont $($res.CriticalCount) critique(s) (System.evtx & Application.evtx)"

                    $bcCount = if ($res.PSObject.Properties["BugCheckEvents"] -and $res.BugCheckEvents) { @($res.BugCheckEvents).Count } else { 0 }
                    $bcSt    = if ($bcCount -gt 0) { "CRITIQUE" } else { "OK" }
                    $bcDet   = if ($bcCount -gt 0) {
                        $topBc = $res.BugCheckEvents[0]
                        "$bcCount événement(s) ID 1001 — dernier : $($topBc.StopCode)$(if ($topBc.Driver) { " ($($topBc.Driver))" }) le $($topBc.Time)"
                    } else { "Aucun événement BugCheck (ID 1001) détecté dans System.evtx" }
                    Add-StatusRow -ParentPanel $spR -Label "BugCheck BSOD (ID 1001)" -Statut $bcSt -Detail $bcDet

                    $dmpCount = @($res.Minidumps).Count
                    $dmpSt = if ($dmpCount -gt 0) { "ALERTE" } else { "OK" }
                    $dmpDet = if ($dmpCount -gt 0) {
                        $dmpPreview = (@($res.Minidumps | Select-Object -First 3 | ForEach-Object { "$($_.Name) ($($_.Date))" }) -join ", ")
                        "$dmpCount fichier(s) .dmp — $dmpPreview"
                    } else { "Aucun minidump détecté dans Minidump\" }
                    Add-StatusRow -ParentPanel $spR -Label "Minidumps BSOD (*.dmp)" -Statut $dmpSt -Detail $dmpDet

                    # Barre d'actions hors-ligne : 1) Diagnostic BSOD (IA) via Invoke-DiagTrameAi  |  2) Bouton séparé Réparer OS hors-ligne (avec confirmation)
                    $barOffAct = New-Object System.Windows.Controls.WrapPanel
                    $barOffAct.Margin = New-Object System.Windows.Thickness(0, 10, 0, 8)

                    $btnBsodAi = New-Object System.Windows.Controls.Button
                    $btnBsodAi.Name    = "BtnOfflineBsodAi"
                    $btnBsodAi.Content = "Diagnostiquer BSOD (IA)"
                    $btnBsodAi.Style   = $Window.FindResource("SecondaryButtonStyle")
                    $btnBsodAi.FontSize = 11.5
                    $btnBsodAi.Padding  = New-Object System.Windows.Thickness(12, 6, 12, 6)
                    $btnBsodAi.Margin   = New-Object System.Windows.Thickness(0, 0, 10, 4)
                    $btnBsodAi.Tag      = $res
                    $btnBsodAi.ToolTip  = "Analyser les événements BugCheck (ID 1001) et fichiers Minidump\*.dmp avec l'IA locale (Invoke-DiagTrameAi)"
                    $script:Ui.BtnOfflineBsodAi = $btnBsodAi

                    $btnRepairOs = New-Object System.Windows.Controls.Button
                    $btnRepairOs.Name    = "BtnOfflineRepairOs"
                    $btnRepairOs.Content = "Réparer OS hors-ligne"
                    $btnRepairOs.Style   = $Window.FindResource("WarningButtonStyle")
                    $btnRepairOs.FontSize = 11.5
                    $btnRepairOs.Padding  = New-Object System.Windows.Thickness(12, 6, 12, 6)
                    $btnRepairOs.Margin   = New-Object System.Windows.Thickness(0, 0, 0, 4)
                    $btnRepairOs.Tag      = $res
                    $btnRepairOs.ToolTip  = "Exécuter DISM /RestoreHealth puis SFC /scannow sur $($res.TargetRoot) (modification hors-ligne après confirmation)"
                    $script:Ui.BtnOfflineRepairOs = $btnRepairOs

                    [void]$barOffAct.Children.Add($btnBsodAi)
                    [void]$barOffAct.Children.Add($btnRepairOs)
                    [void]$spR.Children.Add($barOffAct)

                    $bsodAiHost = New-Object System.Windows.Controls.StackPanel
                    $bsodAiHost.Name = "OfflineBsodAiHost"
                    $script:Ui.OfflineBsodAiHost = $bsodAiHost
                    [void]$spR.Children.Add($bsodAiHost)

                    $repairHost = New-Object System.Windows.Controls.StackPanel
                    $repairHost.Name = "OfflineRepairHost"
                    $script:Ui.OfflineRepairHost = $repairHost
                    [void]$spR.Children.Add($repairHost)

                    $btnBsodAi.Add_Click({
                        param($sb, $eb)
                        $offData = $sb.Tag
                        if ($null -eq $offData) { return }

                        $ep = Get-IaEndpointConfig
                        if (-not $ep.Ready) {
                            if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                                [System.Windows.MessageBox]::Show("Le moteur IA local n'est pas encore démarré.`n`n$($ep.Reason)", $script:AppNom, "OK", "Information") | Out-Null
                            }
                            Toggle-IaConfigDrawer -ForceOpen
                            return
                        }

                        # Arrête un éventuel appel BSOD IA précédent
                        Stop-BackgroundJobAndTimer -TimerVarName "OfflineBsodAiTimer" -JobVarName "OfflineBsodAiJob"

                        $aiPanel = $script:Ui.OfflineBsodAiHost
                        if ($aiPanel) {
                            $aiPanel.Children.Clear()
                            $waitCard = New-UiCard -BgKey "NoteBgBrush" -BorderKey "AccentBrush" -Margin "0,0,0,8"
                            $waitCard.Padding = New-Object System.Windows.Thickness(12, 8, 12, 8)
                            $waitCard.Child = New-AppleText -Text "Analyse IA des événements BugCheck (ID 1001) et Minidumps (*.dmp) sur $($offData.TargetRoot) en cours..." -Size 11.5 -Weight "SemiBold" -ColorKey "AccentBrush"
                            [void]$aiPanel.Children.Add($waitCard)
                        }
                        if ($script:Ui.BtnOfflineBsodAi) { $script:Ui.BtnOfflineBsodAi.IsEnabled = $false }
                        $TxtStatusBar.Text = "Diagnostic BSOD hors-ligne (IA) en cours sur $($offData.TargetRoot)..."

                        $sbCtx = New-Object System.Text.StringBuilder
                        [void]$sbCtx.AppendLine("DIAGNOSTIC BSOD WINDOWS HORS-LIGNE (WINTOGO)")
                        [void]$sbCtx.AppendLine("Volume: $($offData.TargetRoot) | Edition: $($offData.Edition) | DISM CheckHealth: [$($offData.DismStatus)] $($offData.DismSummary)")
                        if ($offData.SmartSummary) { [void]$sbCtx.AppendLine("SMART disque: [$($offData.SmartStatus)] $($offData.SmartSummary)") }
                        $bcs = @(if ($offData.BugCheckEvents) { $offData.BugCheckEvents })
                        [void]$sbCtx.AppendLine("Evenements BugCheck (ID 1001) : $($bcs.Count)")
                        foreach ($bc in ($bcs | Select-Object -First 8)) {
                            [void]$sbCtx.AppendLine("  - $($bc.Time) | StopCode=$($bc.StopCode) | Pilote=$($bc.Driver) | Dump=$($bc.DumpRef) | $($bc.Message)")
                        }
                        $dmps = @(if ($offData.Minidumps) { $offData.Minidumps })
                        [void]$sbCtx.AppendLine("Fichiers Minidump\*.dmp : $($dmps.Count)")
                        foreach ($dm in ($dmps | Select-Object -First 10)) {
                            [void]$sbCtx.AppendLine("  - $($dm.Name) ($($dm.Date), $($dm.SizeKb) Ko)")
                        }
                        $critEvs = @($offData.Events | Where-Object { $_.KeyId -or $_.Level -eq "CRITIQUE" } | Select-Object -First 6)
                        if ($critEvs.Count -gt 0) {
                            [void]$sbCtx.AppendLine("Evenements critiques .evtx correles :")
                            foreach ($ce in $critEvs) {
                                [void]$sbCtx.AppendLine("  - $($ce.Time) | $($ce.Log) | ID $($ce.Id) | $($ce.Provider) : $($ce.Message)")
                            }
                        }

                        $sysPrompt = 'Tu es un expert diagnostic BSOD / noyau Windows SysAdmin N3 intervenant depuis une station SSD WinToGo hors-ligne. Analyse les evenements BugCheck (ID 1001), les noms de fichiers Minidump (*.dmp) et les logs .evtx hors-ligne fournis. Reponds STRICTEMENT en JSON valide sans texte hors JSON : {"synthese":"diagnostic technique concis en 1-2 phrases","cause_probable":"code stop / pilote / composant ou materiel le plus probable","pilotes_suspects":["pilote.sys ou composant"],"actions_wintogo":["action concrete hors-ligne 1","action concrete 2"],"reparation_dism_sfc":"OUI|NON - justification courte"}. /no_think'

                        $pool = [runspacefactory]::CreateRunspacePool(1, 1)
                        $pool.ApartmentState = "MTA"
                        $pool.Open()
                        $ps = [powershell]::Create()
                        $ps.RunspacePool = $pool
                        [void]$ps.AddScript($script:AiGatewayScript)
                        [void]$ps.AddScript({
                            param($SysP, $UsrP, $PortP, $UrlP, $ModP)
                            return (Invoke-DiagTrameAi -SystemPrompt $SysP -UserPrompt $UsrP -Port $PortP -Url $UrlP -Model $ModP -MaxTokens 320 -Temperature 0.1 -TimeoutMs 30000)
                        }).AddArgument($sysPrompt).AddArgument($sbCtx.ToString()).AddArgument([int]$script:LlamaPort).AddArgument([string]$ep.Url).AddArgument([string]$ep.Model)

                        $ar = $ps.BeginInvoke()
                        $script:OfflineBsodAiJob = [PSCustomObject]@{ RunspacePool = $pool; PowerShell = $ps; Handle = $ar; OffData = $offData }

                        $tBsod = New-Object System.Windows.Threading.DispatcherTimer
                        $tBsod.Interval = [TimeSpan]::FromMilliseconds(160)
                        $tBsod.Add_Tick({
                            $job = $script:OfflineBsodAiJob
                            if ($null -eq $job) {
                                if ($script:OfflineBsodAiTimer) { try { $script:OfflineBsodAiTimer.Stop() } catch {}; $script:OfflineBsodAiTimer = $null }
                                return
                            }
                            if (-not $job.Handle.IsCompleted) { return }

                            $aiRes = $null
                            $targetObj = $job.OffData
                            try { $aiRes = ($job.PowerShell.EndInvoke($job.Handle) | Select-Object -Last 1) } catch {}
                            finally {
                                try { if ($job.Handle -and $job.Handle.AsyncWaitHandle) { $job.Handle.AsyncWaitHandle.Close() } } catch {}
                                try { if ($job.PowerShell) { $job.PowerShell.Dispose() } } catch {}
                                try { if ($job.RunspacePool) { $job.RunspacePool.Close(); $job.RunspacePool.Dispose() } } catch {}
                                if ($script:OfflineBsodAiTimer) { try { $script:OfflineBsodAiTimer.Stop() } catch {}; $script:OfflineBsodAiTimer = $null }
                                $script:OfflineBsodAiJob = $null
                                if ($script:Ui.BtnOfflineBsodAi) { $script:Ui.BtnOfflineBsodAi.IsEnabled = $true }
                            }

                            $destAi = $script:Ui.OfflineBsodAiHost
                            if ($null -eq $destAi) { return }
                            $destAi.Children.Clear()

                            if (-not $aiRes -or (-not $aiRes.Ok)) {
                                $errMsg = if ($aiRes -and $aiRes.Error) { $aiRes.Error } else { "Aucune réponse du moteur IA local." }
                                Show-GuiError -Titre "Diagnostic BSOD (IA)" -Message $errMsg -TargetPanel $destAi
                                return
                            }

                            $syn = ""; $cause = ""; $pilotes = @(); $actions = @(); $repRec = ""
                            if ($null -ne $aiRes.Json) {
                                if ($aiRes.Json.PSObject.Properties["synthese"] -and $aiRes.Json.synthese)                     { $syn     = [string]$aiRes.Json.synthese }
                                if ($aiRes.Json.PSObject.Properties["cause_probable"] -and $aiRes.Json.cause_probable)         { $cause   = [string]$aiRes.Json.cause_probable }
                                if ($aiRes.Json.PSObject.Properties["pilotes_suspects"] -and $aiRes.Json.pilotes_suspects)     { $pilotes = @($aiRes.Json.pilotes_suspects | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) }
                                if ($aiRes.Json.PSObject.Properties["actions_wintogo"] -and $aiRes.Json.actions_wintogo)       { $actions = @($aiRes.Json.actions_wintogo | ForEach-Object { [string]$_ } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) }
                                if ($aiRes.Json.PSObject.Properties["reparation_dism_sfc"] -and $aiRes.Json.reparation_dism_sfc) { $repRec = [string]$aiRes.Json.reparation_dism_sfc }
                            } elseif (-not [string]::IsNullOrWhiteSpace($aiRes.RawContent)) {
                                $syn = $aiRes.RawContent.Trim()
                            }

                            $bsodSummaryObj = [PSCustomObject]@{
                                GeneratedAt       = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                                Synthese          = $syn
                                CauseProbable     = $cause
                                PilotesSuspects   = $pilotes
                                ActionsWinToGo    = $actions
                                ReparationDismSfc = $repRec
                            }
                            if ($targetObj -and $targetObj.PSObject.Properties["BsodAiSummary"]) {
                                $targetObj.BsodAiSummary = $bsodSummaryObj
                            }
                            if ($script:LastOfflineAnalysisData -and $targetObj -and $script:LastOfflineAnalysisData.TargetRoot -eq $targetObj.TargetRoot) {
                                $script:LastOfflineAnalysisData.BsodAiSummary = $bsodSummaryObj
                            }

                            $cAi = New-UiCard -BgKey "NoteBgBrush" -BorderKey "AccentBrush" -Margin "0,0,0,8"
                            $cAi.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                            $spAi = New-Object System.Windows.Controls.StackPanel
                            $gAiH = New-Object System.Windows.Controls.Grid; $gAiH.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
                            $ac0 = New-Object System.Windows.Controls.ColumnDefinition; $ac0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                            $ac1 = New-Object System.Windows.Controls.ColumnDefinition; $ac1.Width = [System.Windows.GridLength]::Auto
                            [void]$gAiH.ColumnDefinitions.Add($ac0); [void]$gAiH.ColumnDefinitions.Add($ac1)
                            [void]$gAiH.Children.Add((New-AppleText -Text "Diagnostic BSOD hors-ligne (IA)" -Size 12.5 -Weight "SemiBold" -ColorKey "AccentBrush"))

                            $copyTxt = "Synthèse : $syn`r`nCause probable : $cause`r`nPilotes suspects : $($pilotes -join ', ')`r`nActions WinToGo : $($actions -join ' ; ')`r`nRéparation DISM/SFC : $repRec"
                            $bCpAi = New-CopySmallButton -Label "Copier" -TextToCopy $copyTxt
                            [System.Windows.Controls.Grid]::SetColumn($bCpAi, 1); [void]$gAiH.Children.Add($bCpAi)
                            [void]$spAi.Children.Add($gAiH)

                            if ($syn) { [void]$spAi.Children.Add((New-AppleText -Text $syn -Size 12 -ColorKey "TextPrimaryBrush" -Margin "0,0,0,6")) }
                            if ($cause) { Add-StatusRow -ParentPanel $spAi -Label "Cause probable" -Statut "ALERTE" -Detail $cause }
                            if ($pilotes.Count -gt 0) { Add-StatusRow -ParentPanel $spAi -Label "Pilotes / composants suspects" -Statut "CRITIQUE" -Detail ($pilotes -join ", ") }
                            if ($actions.Count -gt 0) {
                                $actIdx = 1
                                foreach ($ac in $actions) {
                                    [void]$spAi.Children.Add((New-AppleText -Text "  $actIdx. $ac" -Size 11.5 -ColorKey "TextPrimaryBrush" -Margin "0,2,0,0"))
                                    $actIdx++
                                }
                            }
                            if ($repRec) {
                                $rSt = if ($repRec -match '(?i)^OUI') { "ALERTE" } else { "INFO" }
                                Add-StatusRow -ParentPanel $spAi -Label "Réparation DISM / SFC" -Statut $rSt -Detail $repRec
                            }
                            $cAi.Child = $spAi
                            [void]$destAi.Children.Add($cAi)
                            $TxtStatusBar.Text = "Diagnostic BSOD (IA) terminé (intégré au rapport unifié)."
                        })
                        $script:OfflineBsodAiTimer = $tBsod
                        $tBsod.Start()
                    })

                    $btnRepairOs.Add_Click({
                        param($sb, $eb)
                        $offData = $sb.Tag
                        if ($null -eq $offData) { return }
                        $volLet = ($offData.TargetRoot.TrimEnd('\')).ToUpperInvariant()
                        $sysD   = if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) { $env:SystemDrive.TrimEnd('\').ToUpperInvariant() } else { "C:" }
                        if ($volLet -eq $sysD -or $volLet -notmatch '^[A-Z]:$') {
                            Show-GuiError -Titre "Sécurité Réparation hors-ligne" -Message "Refus d'exécution : le volume cible ($volLet) est invalide ou correspond au système actif ($sysD)." -TargetPanel $script:Ui.OfflineRepairHost
                            return
                        }
                        if ($env:TROUSSE_GUI_NO_MSGBOX) { return }

                        $confirmMsg = "Vous êtes sur le point de lancer une RÉPARATION EN ÉCRITURE sur le volume hors-ligne $volLet\ (sortie du mode lecture seule).`n`nCommandes exécutées séquentiellement :`n  1. DISM /Image:$volLet\ /Cleanup-Image /RestoreHealth`n  2. sfc /scannow /offbootdir=$volLet\ /offwindir=$volLet\Windows`n`nCette opération peut prendre plusieurs minutes. Confirmer le lancement ?"
                        $ans = [System.Windows.MessageBox]::Show($confirmMsg, "$($script:AppNom) — Confirmation réparation à froid", "YesNo", "Warning")
                        if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }

                        $repPanel = $script:Ui.OfflineRepairHost
                        if ($repPanel) { $repPanel.Children.Clear() }
                        $cLiveRep = New-UiCard -BgKey "NoteBgBrush" -BorderKey "OrangeBrush" -Margin "0,0,0,8"
                        $cLiveRep.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                        $spLiveRep = New-Object System.Windows.Controls.StackPanel
                        [void]$spLiveRep.Children.Add((New-AppleText -Text "Réparation OS hors-ligne en cours sur $volLet\ (DISM /RestoreHealth → SFC /scannow)..." -Size 12 -Weight "SemiBold" -ColorKey "OrangeBrush" -Margin "0,0,0,6"))
                        $tbLiveRep = New-Object System.Windows.Controls.TextBox
                        $tbLiveRep.Style = $Window.FindResource("DarkTextBoxStyle")
                        $tbLiveRep.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
                        $tbLiveRep.FontSize = 11; $tbLiveRep.IsReadOnly = $true; $tbLiveRep.TextWrapping = "Wrap"
                        $tbLiveRep.Height = 140; $tbLiveRep.VerticalScrollBarVisibility = "Auto"
                        [void]$spLiveRep.Children.Add($tbLiveRep)
                        $cLiveRep.Child = $spLiveRep
                        if ($repPanel) { [void]$repPanel.Children.Add($cLiveRep) }
                        if ($script:Ui.BtnOfflineRepairOs) { $script:Ui.BtnOfflineRepairOs.IsEnabled = $false }

                        Start-AsyncTask -StatusMessage "Réparation OS hors-ligne $volLet\ (DISM /RestoreHealth puis SFC)..." -ErrorPanel $repPanel -LiveLogBox $tbLiveRep -Arguments @{ VolLetter = $volLet } -WorkBlock {
                            param($VolLetter)
                            $sysAct = if (-not [string]::IsNullOrWhiteSpace($env:SystemDrive)) { $env:SystemDrive.TrimEnd('\').ToUpperInvariant() } else { "C:" }
                            if ($VolLetter -eq $sysAct) { throw "Refus de sécurité : le volume cible correspond au système actif ($sysAct)." }
                            $winTarget = "$VolLetter\Windows"
                            if (-not (Test-Path -LiteralPath $winTarget)) { throw "Dossier $winTarget introuvable." }

                            $logAll = New-Object System.Collections.Generic.List[string]
                            $emit = {
                                param([string]$Line)
                                if ([string]::IsNullOrWhiteSpace($Line)) { return }
                                $clean = ($Line -replace "`0", "").TrimEnd()
                                if ([string]::IsNullOrWhiteSpace($clean)) { return }
                                $logAll.Add($clean)
                                if ($LiveLog) { [void]$LiveLog.Add($clean) }
                            }

                            $runStep = {
                                param([string]$ExePath, [string]$ArgStr, [int]$TimeoutMs)
                                $psi = New-Object System.Diagnostics.ProcessStartInfo($ExePath, $ArgStr)
                                $psi.UseShellExecute        = $false
                                $psi.RedirectStandardOutput = $true
                                $psi.RedirectStandardError  = $true
                                $psi.CreateNoWindow         = $true
                                $p = [System.Diagnostics.Process]::Start($psi)
                                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                                while (-not $p.HasExited) {
                                    while (-not $p.StandardOutput.EndOfStream) {
                                        $ln = $p.StandardOutput.ReadLine()
                                        if ($null -ne $ln) { & $emit $ln }
                                        if ($sw.ElapsedMilliseconds -gt $TimeoutMs) { break }
                                    }
                                    if ($sw.ElapsedMilliseconds -gt $TimeoutMs) {
                                        try { $p.Kill() } catch {}
                                        & $emit "[TIMEOUT] Processus interrompu après $($TimeoutMs / 1000)s."
                                        return -1
                                    }
                                    Start-Sleep -Milliseconds 120
                                }
                                $remOut = $p.StandardOutput.ReadToEnd()
                                if ($remOut) { foreach ($l in ($remOut -split '\r?\n')) { & $emit $l } }
                                $remErr = $p.StandardError.ReadToEnd()
                                if ($remErr) { foreach ($l in ($remErr -split '\r?\n')) { & $emit $l } }
                                return $p.ExitCode
                            }

                            $dismExe = Join-Path -Path $env:WINDIR -ChildPath "System32\dism.exe"
                            if (-not (Test-Path -LiteralPath $dismExe)) { $dismExe = "dism.exe" }
                            $sfcExe  = Join-Path -Path $env:WINDIR -ChildPath "System32\sfc.exe"
                            if (-not (Test-Path -LiteralPath $sfcExe)) { $sfcExe = "sfc.exe" }

                            $dismArgs = "/Image:$VolLetter\ /Cleanup-Image /RestoreHealth"
                            $sfcArgs  = "/scannow /offbootdir=$VolLetter\ /offwindir=$VolLetter\Windows"

                            & $emit "=== [1/2] DISM $dismArgs ==="
                            $dismCode = & $runStep $dismExe $dismArgs 1200000
                            & $emit "--> Fin DISM (Code sortie : $dismCode)"
                            & $emit ""
                            & $emit "=== [2/2] SFC $sfcArgs ==="
                            $sfcCode  = & $runStep $sfcExe $sfcArgs 900000
                            & $emit "--> Fin SFC (Code sortie : $sfcCode)"

                            $stGlobal = if ($dismCode -eq 0 -and $sfcCode -eq 0) { "OK" } elseif ($dismCode -eq 0 -or $sfcCode -eq 0) { "ALERTE" } else { "ECHEC" }
                            $sumTxt   = "DISM /RestoreHealth : code $dismCode • SFC /scannow hors-ligne : code $sfcCode"
                            return [PSCustomObject]@{
                                TargetRoot   = "$VolLetter\"
                                ExecutedAt   = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                                DismCommand  = "DISM $dismArgs"
                                SfcCommand   = "sfc $sfcArgs"
                                DismExitCode = $dismCode
                                SfcExitCode  = $sfcCode
                                Statut       = $stGlobal
                                Summary      = $sumTxt
                                LogText      = ($logAll -join "`r`n")
                            }
                        } -OnComplete {
                            param($raw)
                            $repRes = $raw | Select-Object -First 1
                            if ($script:Ui.BtnOfflineRepairOs) { $script:Ui.BtnOfflineRepairOs.IsEnabled = $true }
                            $destRep = $script:Ui.OfflineRepairHost
                            if ($null -eq $destRep -or $null -eq $repRes) { return }
                            if ($script:LastOfflineAnalysisData -and $script:LastOfflineAnalysisData.TargetRoot -eq $repRes.TargetRoot) {
                                $script:LastOfflineAnalysisData.RepairResult = $repRes
                            }
                            $destRep.Children.Clear()
                            $borderK = switch ($repRes.Statut) { "OK" { "GreenBrush" } "ALERTE" { "OrangeBrush" } default { "RedBrush" } }
                            $cDone = New-UiCard -BgKey "NoteBgBrush" -BorderKey $borderK -Margin "0,0,0,8"
                            $cDone.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                            $spDone = New-Object System.Windows.Controls.StackPanel
                            $gDoneH = New-Object System.Windows.Controls.Grid; $gDoneH.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
                            $dc0 = New-Object System.Windows.Controls.ColumnDefinition; $dc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                            $dc1 = New-Object System.Windows.Controls.ColumnDefinition; $dc1.Width = [System.Windows.GridLength]::Auto
                            [void]$gDoneH.ColumnDefinitions.Add($dc0); [void]$gDoneH.ColumnDefinitions.Add($dc1)
                            [void]$gDoneH.Children.Add((New-AppleText -Text "Réparation OS hors-ligne terminée — $($repRes.TargetRoot)" -Size 12.5 -Weight "SemiBold" -ColorKey $borderK))
                            $bCpRep = New-CopySmallButton -Label "Copier journal" -TextToCopy $repRes.LogText
                            [System.Windows.Controls.Grid]::SetColumn($bCpRep, 1); [void]$gDoneH.Children.Add($bCpRep)
                            [void]$spDone.Children.Add($gDoneH)

                            Add-StatusRow -ParentPanel $spDone -Label "Résultat DISM + SFC" -Statut $repRes.Statut -Detail $repRes.Summary
                            $tbLogOut = New-Object System.Windows.Controls.TextBox
                            $tbLogOut.Style = $Window.FindResource("DarkTextBoxStyle")
                            $tbLogOut.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
                            $tbLogOut.FontSize = 11; $tbLogOut.IsReadOnly = $true; $tbLogOut.TextWrapping = "Wrap"
                            $tbLogOut.MaxHeight = 160; $tbLogOut.VerticalScrollBarVisibility = "Auto"
                            $tbLogOut.Text = $repRes.LogText
                            [void]$spDone.Children.Add($tbLogOut)
                            $cDone.Child = $spDone
                            [void]$destRep.Children.Add($cDone)
                            $TxtStatusBar.Text = "Réparation OS hors-ligne $($repRes.TargetRoot) terminée ($($repRes.Summary))."
                        } -OnFinally {
                            if ($script:Ui.BtnOfflineRepairOs) { $script:Ui.BtnOfflineRepairOs.IsEnabled = $true }
                        }
                    })

                    $tbRep = New-Object System.Windows.Controls.TextBox
                    $tbRep.Style = $Window.FindResource("DarkTextBoxStyle")
                    $tbRep.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
                    $tbRep.FontSize = 11; $tbRep.IsReadOnly = $true; $tbRep.TextWrapping = "NoWrap"
                    $tbRep.MaxHeight = 200; $tbRep.VerticalScrollBarVisibility = "Auto"; $tbRep.HorizontalScrollBarVisibility = "Auto"
                    $tbRep.Text = $res.ReportText
                    [void]$spR.Children.Add($tbRep)

                    $resCard.Child = $spR
                    [void]$dest.Children.Add($resCard)
                    $TxtStatusBar.Text = "Analyse hors-ligne $($res.TargetRoot) terminée (DISM : $($res.DismStatus), $bcCount BugCheck 1001, $dmpCount minidump(s))."
                }
            })
            [System.Windows.Controls.Grid]::SetColumn($btnAnalyze, 1); [void]$gRow.Children.Add($btnAnalyze)
        }

        $rowCard.Child = $gRow
        [void]$listHost.Children.Add($rowCard)
    }
}
