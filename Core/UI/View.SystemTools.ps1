# Module UI : View.SystemTools.ps1 — Extrait automatiquement par AST

function Show-ViewOutilsAvances {
    param([int]$InitialTab = 0)
    Import-DiagTrameModules -Names @("HardwareHealth", "LocalSecurity", "NetworkScan", "Audit", "AI")
    Set-ActiveNavButton $BtnNavAvances
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    $openSecCard = ($InitialTab -eq 4)
    $safeTab = if ($InitialTab -eq 4) { 2 } elseif ($InitialTab -ge 0 -and $InitialTab -le 3) { $InitialTab } else { 0 }

    if ($null -ne $script:CachedOutilsView) {
        [void]$ContentHost.Children.Add($script:CachedOutilsView)
        Set-ActiveSegment $safeTab
        if ($safeTab -eq 2 -and $script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction }
        if ($openSecCard -and $script:Ui.OutilsExpSec) { $script:Ui.OutilsExpSec.IsExpanded = $true }
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    $outilsRoot = New-Object System.Windows.Controls.StackPanel
    $outilsRoot.Name = "OutilsView"
    $script:Ui.OutilsView = $outilsRoot

    $hdrOutils = New-Object System.Windows.Controls.StackPanel
    $hdrOutils.Margin = New-Object System.Windows.Thickness(0, 0, 0, 16)
    [void]$hdrOutils.Children.Add((New-AppleText -Text "Système & Pilotes" -Size 22 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$outilsRoot.Children.Add($hdrOutils)

    # Barre de sous-onglets unifiée (5 catégories) placée tout en haut de la vue Système & Pilotes
    $segBorder = New-Object System.Windows.Controls.Border
    $segBorder.Name                = "OutilsSubTabsBar"
    $segBorder.UseLayoutRounding   = $true
    $segBorder.SnapsToDevicePixels = $true
    $segBorder.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $segBorder.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $segBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $segBorder.CornerRadius    = New-Object System.Windows.CornerRadius(11)
    $segBorder.Padding         = New-Object System.Windows.Thickness(4)
    $segBorder.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 16)

    $segGrid = New-Object System.Windows.Controls.Grid
    for ($i = 0; $i -lt 5; $i++) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); [void]$segGrid.ColumnDefinitions.Add($c) }

    $bSegDrv = New-Object System.Windows.Controls.Button; $bSegDrv.Content = "Pilotes (SDIO)";      $bSegDrv.Style = $Window.FindResource("SegmentedButtonStyle"); $bSegDrv.FontSize = 12; $bSegDrv.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSegDrv, 0)
    $bSegDrv.Add_Click({ Show-ViewDrivers })
    $bSeg0   = New-Object System.Windows.Controls.Button; $bSeg0.Content   = "Disque & Services";   $bSeg0.Style   = $Window.FindResource("SegmentedButtonStyle"); $bSeg0.FontSize   = 12; $bSeg0.Padding   = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSeg0, 1)
    $bSeg1   = New-Object System.Windows.Controls.Button; $bSeg1.Content   = "Ports TCP & SSH";     $bSeg1.Style   = $Window.FindResource("SegmentedButtonStyle"); $bSeg1.FontSize   = 12; $bSeg1.Padding   = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSeg1, 2)
    $bSeg2   = New-Object System.Windows.Controls.Button; $bSeg2.Content   = "Matériel & Sécurité"; $bSeg2.Style   = $Window.FindResource("SegmentedButtonStyle"); $bSeg2.FontSize   = 12; $bSeg2.Padding   = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSeg2, 3)
    $bSeg3   = New-Object System.Windows.Controls.Button; $bSeg3.Content   = "Apps & Consoles";     $bSeg3.Style   = $Window.FindResource("SegmentedButtonStyle"); $bSeg3.FontSize   = 12; $bSeg3.Padding   = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSeg3, 4)
    [void]$segGrid.Children.Add($bSegDrv); [void]$segGrid.Children.Add($bSeg0); [void]$segGrid.Children.Add($bSeg1); [void]$segGrid.Children.Add($bSeg2); [void]$segGrid.Children.Add($bSeg3)
    $segBorder.Child = $segGrid
    [void]$outilsRoot.Children.Add($segBorder)

    # ==========================================================================
    # PANEL 0 : DISQUE & SERVICES (GRAPHE ADAPTATIF + CARTE DISQUE OUVERTE PAR DEFAUT)
    # ==========================================================================
    $pnlSysDisk = New-Object System.Windows.Controls.StackPanel

    # Expander 1 (ouvert par défaut) : Chaîne des services critiques Windows
    $expSvcChain = New-UiExpanderCard -Title "Chaîne des services critiques" -Subtitle "Graphe adaptatif maître → aval (RpcSs → Dhcp, Dnscache, wuauserv, bits, Spooler, Winmgmt)" -IsExpanded $true -Margin "0,0,0,14"
    $expSvcChain.Expander.Name = "ExpServiceDepGraph"
    $script:Ui.ExpServiceDepGraph = $expSvcChain.Expander
    $spSvc = $expSvcChain.Body

    $gSvcBar = New-Object System.Windows.Controls.Grid; $gSvcBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $sc0 = New-Object System.Windows.Controls.ColumnDefinition; $sc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $sc1 = New-Object System.Windows.Controls.ColumnDefinition; $sc1.Width = [System.Windows.GridLength]::Auto
    [void]$gSvcBar.ColumnDefinitions.Add($sc0); [void]$gSvcBar.ColumnDefinitions.Add($sc1)

    $txtSvcSum = New-AppleText -Text "Vérification de l'état de RpcSs et des 6 services critiques aval..." -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $txtSvcSum.VerticalAlignment = "Center"; $txtSvcSum.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $script:Ui.TxtSvcChainSummary = $txtSvcSum
    [System.Windows.Controls.Grid]::SetColumn($txtSvcSum, 0); [void]$gSvcBar.Children.Add($txtSvcSum)

    $spSvcBtns = New-Object System.Windows.Controls.WrapPanel; $spSvcBtns.Orientation = "Horizontal"; $spSvcBtns.VerticalAlignment = "Center"; $spSvcBtns.HorizontalAlignment = "Right"
    $btnRefSvc = New-Object System.Windows.Controls.Button
    $btnRefSvc.Name = "BtnRefreshSvcChain"; $btnRefSvc.Content = "Actualiser"
    $btnRefSvc.Style = $Window.FindResource("SecondaryButtonStyle"); $btnRefSvc.FontSize = 11.5; $btnRefSvc.Padding = New-Object System.Windows.Thickness(11, 5, 11, 5); $btnRefSvc.Margin = New-Object System.Windows.Thickness(0, 0, 6, 4)
    $btnRefSvc.Add_Click({ Invoke-ServiceDependencyGraph })
    $script:Ui.BtnRefreshSvcChain = $btnRefSvc

    $btnRstSvc = New-Object System.Windows.Controls.Button
    $btnRstSvc.Name = "BtnRestartSvcChain"; $btnRstSvc.Content = "Relancer la chaîne"
    $btnRstSvc.Style = $Window.FindResource("PrimaryButtonStyle"); $btnRstSvc.FontSize = 11.5; $btnRstSvc.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnRstSvc.Margin = New-Object System.Windows.Thickness(0, 0, 6, 4)
    $btnRstSvc.ToolTip = "Démarre les services arrêtés dans l'ordre maître (RpcSs) → aval puis rafraîchit le graphe"
    $btnRstSvc.Add_Click({ Invoke-ServiceDependencyGraph -RestartChain })
    $script:Ui.BtnRestartSvcChain = $btnRstSvc

    $btnSvcAi = New-Object System.Windows.Controls.Button
    $btnSvcAi.Name = "BtnSvcChainAiAssist"; $btnSvcAi.Content = "Analyser (IA)"
    $btnSvcAi.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnSvcAi.FontSize = 11.5; $btnSvcAi.Padding = New-Object System.Windows.Thickness(9, 5, 9, 5); $btnSvcAi.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
    $btnSvcAi.ToolTip = "Analyse la chaîne des services critiques et propose une commande de réparation sécurisée"
    $btnSvcAi.Add_Click({
        param($s, $e)
        Invoke-DiagTrameAiAssistAsync -Scope "Services" -TargetPanel $script:Ui.SvcAiAssistHost -TriggerButton $s
    })
    $script:Ui.BtnSvcChainAiAssist = $btnSvcAi

    [void]$spSvcBtns.Children.Add($btnRefSvc); [void]$spSvcBtns.Children.Add($btnRstSvc); [void]$spSvcBtns.Children.Add($btnSvcAi)
    [System.Windows.Controls.Grid]::SetColumn($spSvcBtns, 1); [void]$gSvcBar.Children.Add($spSvcBtns)
    [void]$spSvc.Children.Add($gSvcBar)

    # Conteneur proportionnel sans ScrollViewer horizontal parasite (rendu net UseLayoutRounding/SnapsToDevicePixels)
    $svcCanvasBox = New-Object System.Windows.Controls.Border
    $svcCanvasBox.Name                = "ServiceDependencyHostBox"
    $svcCanvasBox.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $svcCanvasBox.BorderThickness     = New-Object System.Windows.Thickness(1)
    $svcCanvasBox.Padding             = New-Object System.Windows.Thickness(8)
    $svcCanvasBox.ClipToBounds        = $true
    $svcCanvasBox.UseLayoutRounding   = $true
    $svcCanvasBox.SnapsToDevicePixels = $true
    $svcCanvasBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $svcCanvasBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $script:Ui.ServiceDependencyHostBox = $svcCanvasBox

    $svcCanvas = New-Object System.Windows.Controls.Canvas
    $svcCanvas.Name                = "ServiceDependencyCanvas"
    $svcCanvas.Background          = [System.Windows.Media.Brushes]::Transparent
    $svcCanvas.HorizontalAlignment = "Stretch"
    $svcCanvas.UseLayoutRounding   = $true
    $svcCanvas.SnapsToDevicePixels = $true
    $script:Ui.ServiceDependencyCanvas = $svcCanvas
    $svcCanvasBox.Child = $svcCanvas
    [void]$spSvc.Children.Add($svcCanvasBox)

    $script:Ui.SvcAiAssistHost = New-Object System.Windows.Controls.StackPanel
    [void]$spSvc.Children.Add($script:Ui.SvcAiAssistHost)

    if ($null -eq $script:LastServiceChainData) {
        $script:LastServiceChainData = Invoke-ServiceDependencyGraphBackend
    }
    Render-ServiceDependencyCanvas -GraphData $script:LastServiceChainData -Force

    # Expander 2 (OUVERT PAR DEFAUT v9.6) : Carte proportionnelle du disque C: + espace libre
    if ([string]::IsNullOrWhiteSpace($script:CurrentTreemapPath)) { $script:CurrentTreemapPath = "C:\" }
    $expDisk = New-UiExpanderCard -Title "Carte proportionnelle du disque" -Subtitle "Volume, espace libre et Top 8 des dossiers (Go/Mo) — cliquez pour explorer" -IsExpanded $true -Margin "0,0,0,14"
    $expDisk.Expander.Name = "ExpDiskTreemap"
    $script:Ui.ExpDiskTreemap = $expDisk.Expander
    $spDisk = $expDisk.Body

    $gDiskBar = New-Object System.Windows.Controls.Grid; $gDiskBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $dk0 = New-Object System.Windows.Controls.ColumnDefinition; $dk0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $dk1 = New-Object System.Windows.Controls.ColumnDefinition; $dk1.Width = [System.Windows.GridLength]::Auto
    [void]$gDiskBar.ColumnDefinitions.Add($dk0); [void]$gDiskBar.ColumnDefinitions.Add($dk1)

    $bcWrap = New-Object System.Windows.Controls.Border
    $bcWrap.CornerRadius        = New-Object System.Windows.CornerRadius(8)
    $bcWrap.BorderThickness     = New-Object System.Windows.Thickness(1)
    $bcWrap.Padding             = New-Object System.Windows.Thickness(8, 3, 8, 3)
    $bcWrap.Margin              = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $bcWrap.VerticalAlignment   = "Center"
    $bcWrap.UseLayoutRounding   = $true
    $bcWrap.SnapsToDevicePixels = $true
    $bcWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $bcWrap.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $spBc = New-Object System.Windows.Controls.WrapPanel
    $spBc.Name = "DiskTreemapBreadcrumb"
    $spBc.VerticalAlignment = "Center"
    $script:Ui.DiskTreemapBreadcrumb = $spBc
    $bcWrap.Child = $spBc
    [System.Windows.Controls.Grid]::SetColumn($bcWrap, 0); [void]$gDiskBar.Children.Add($bcWrap)

    $spDiskBtns = New-Object System.Windows.Controls.WrapPanel; $spDiskBtns.Orientation = "Horizontal"; $spDiskBtns.VerticalAlignment = "Center"; $spDiskBtns.HorizontalAlignment = "Right"
    $btnOpenExp = New-Object System.Windows.Controls.Button
    $btnOpenExp.Name = "BtnOpenDiskExplorer"; $btnOpenExp.Content = "Explorateur"
    $btnOpenExp.ToolTip = "Ouvrir le dossier courant dans l'Explorateur Windows"
    $btnOpenExp.Style = $Window.FindResource("SecondaryButtonStyle"); $btnOpenExp.FontSize = 11.5; $btnOpenExp.Padding = New-Object System.Windows.Thickness(10, 5, 10, 5); $btnOpenExp.Margin = New-Object System.Windows.Thickness(0, 0, 6, 2)
    $btnOpenExp.Tag = $script:CurrentTreemapPath
    $btnOpenExp.Add_Click({
        param($s, $e)
        $p = [string]$s.Tag
        if (-not [string]::IsNullOrWhiteSpace($p)) { try { Start-Process -FilePath "explorer.exe" -ArgumentList "`"$p`"" } catch {} }
    })
    $script:Ui.BtnOpenDiskExplorer = $btnOpenExp

    $btnScanDisk = New-Object System.Windows.Controls.Button
    $btnScanDisk.Name = "BtnScanDiskTreemap"; $btnScanDisk.Content = "Analyser l'espace"
    $btnScanDisk.Style = $Window.FindResource("PrimaryButtonStyle"); $btnScanDisk.FontSize = 11.5; $btnScanDisk.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnScanDisk.Margin = New-Object System.Windows.Thickness(0, 0, 0, 2)
    $btnScanDisk.Add_Click({ Invoke-DiskTreemapScan -Path $script:CurrentTreemapPath })
    $script:Ui.BtnScanDiskTreemap = $btnScanDisk

    [void]$spDiskBtns.Children.Add($btnOpenExp); [void]$spDiskBtns.Children.Add($btnScanDisk)
    [System.Windows.Controls.Grid]::SetColumn($spDiskBtns, 1); [void]$gDiskBar.Children.Add($spDiskBtns)
    [void]$spDisk.Children.Add($gDiskBar)

    $txtDiskSt = New-AppleText -Text "Vue espace disque prête — cliquez sur « Analyser l'espace » pour cartographier $($script:CurrentTreemapPath)." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,8"
    $script:Ui.TxtDiskTreemapStatus = $txtDiskSt
    [void]$spDisk.Children.Add($txtDiskSt)

    $tmBox = New-Object System.Windows.Controls.Border
    $tmBox.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $tmBox.BorderThickness     = New-Object System.Windows.Thickness(1)
    $tmBox.Padding             = New-Object System.Windows.Thickness(10)
    $tmBox.Height              = [double]::NaN
    $tmBox.UseLayoutRounding   = $true
    $tmBox.SnapsToDevicePixels = $true
    $tmBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $tmBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

    $tmGrid = New-Object System.Windows.Controls.Grid
    $tmGrid.Name   = "DiskTreemapGrid"
    $tmGrid.Height = [double]::NaN
    $script:Ui.DiskTreemapGrid = $tmGrid
    $tmBox.Child = $tmGrid
    [void]$spDisk.Children.Add($tmBox)

    # Grille responsive v9.6 : 1.35* / 1* des 1360 px, empilee sous 1360 px
    $sysDiskDual = New-ResponsiveTwoColumnGrid -LeftElement $expSvcChain.Card -RightElement $expDisk.Card -LeftWeight 1.35 -RightWeight 1.0 -Gap 14 -CompactRowGap 12 -BreakpointPx 1360 -Margin "0,0,0,14" -Name "ToolsSysDiskGrid" -VerticalAlignLarge "Top"
    [void]$pnlSysDisk.Children.Add($sysDiskDual)

    Render-DiskTreemapBreadcrumb -CurrentPath $script:CurrentTreemapPath
    Render-DiskTreemapGrid -ScanData $script:LastDiskTreemapData

    # ==========================================================================
    # PANEL 1 : PORTS TCP (PLEINE LARGEUR VIRTUALISEE) & SERVEURS LINUX SSH (2 COLONNES)
    # ==========================================================================
    $pnlNet = New-Object System.Windows.Controls.StackPanel; $pnlNet.Visibility = "Collapsed"

    $expPorts = New-UiExpanderCard -Title "Testeur de Ports TCP" -Subtitle "53 DNS, 445 SMB, 3389 RDP, 443 HTTPS ou port libre (Test-NetConnection)" -IsExpanded $true -Margin "0,0,0,14"
    $expPorts.Expander.Name = "ExpPortsTcp"
    $script:Ui.ExpPortsTcp = $expPorts.Expander
    $spPorts  = $expPorts.Body

    $rowIn = New-Object System.Windows.Controls.WrapPanel; $rowIn.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $script:Ui.PortsTarget = New-Object System.Windows.Controls.TextBox; $script:Ui.PortsTarget.Style = $Window.FindResource("DarkTextBoxStyle"); $script:Ui.PortsTarget.Width = 240; $script:Ui.PortsTarget.Text = "1.1.1.1"; $script:Ui.PortsTarget.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $script:Ui.PortCustomBox = New-Object System.Windows.Controls.TextBox; $script:Ui.PortCustomBox.Style = $Window.FindResource("DarkTextBoxStyle"); $script:Ui.PortCustomBox.Width = 90; $script:Ui.PortCustomBox.Text = "443"; $script:Ui.PortCustomBox.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6); $script:Ui.PortCustomBox.ToolTip = "Port TCP libre"
    $btnTestOne = New-Object System.Windows.Controls.Button; $btnTestOne.Content = "Tester ce port"; $btnTestOne.Style = $Window.FindResource("PrimaryButtonStyle"); $btnTestOne.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnScan = New-Object System.Windows.Controls.Button; $btnScan.Content = "Scanner les 8 ports"; $btnScan.Style = $Window.FindResource("SecondaryButtonStyle"); $btnScan.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    [void]$rowIn.Children.Add($script:Ui.PortsTarget); [void]$rowIn.Children.Add($script:Ui.PortCustomBox); [void]$rowIn.Children.Add($btnTestOne); [void]$rowIn.Children.Add($btnScan)

    $setPortsVirtualRows = {
        param([object[]]$Rows)
        $lbP = $script:Ui.LstPortsResults
        if ($null -eq $lbP) { return }
        $lbP.Items.Clear()
        foreach ($row in @($Rows)) {
            $itemCard = New-Object System.Windows.Controls.Border
            $itemCard.CornerRadius        = New-Object System.Windows.CornerRadius(8)
            $itemCard.BorderThickness     = New-Object System.Windows.Thickness(1)
            $itemCard.Padding             = New-Object System.Windows.Thickness(10, 6, 10, 6)
            $itemCard.Margin              = New-Object System.Windows.Thickness(0, 0, 0, 5)
            $itemCard.UseLayoutRounding   = $true
            $itemCard.SnapsToDevicePixels = $true
            $itemCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
            $itemCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

            $rg = New-Object System.Windows.Controls.Grid
            $rc0 = New-Object System.Windows.Controls.ColumnDefinition; $rc0.Width = New-Object System.Windows.GridLength(1.4, [System.Windows.GridUnitType]::Star)
            $rc1 = New-Object System.Windows.Controls.ColumnDefinition; $rc1.Width = New-Object System.Windows.GridLength(110)
            $rc2 = New-Object System.Windows.Controls.ColumnDefinition; $rc2.Width = New-Object System.Windows.GridLength(2.2, [System.Windows.GridUnitType]::Star)
            [void]$rg.ColumnDefinitions.Add($rc0); [void]$rg.ColumnDefinitions.Add($rc1); [void]$rg.ColumnDefinitions.Add($rc2)

            $tL = New-AppleText -Text ([string]$row.Label) -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
            $tL.VerticalAlignment = "Center"
            [System.Windows.Controls.Grid]::SetColumn($tL, 0); [void]$rg.Children.Add($tL)

            $bdgTxt = if ($row.Statut -eq "ECHEC") { "FERMÉ" } else { [string]$row.Statut }
            $bdg = New-UiBadge -Text $bdgTxt -Level ([string]$row.Statut)
            $bdg.HorizontalAlignment = "Left"
            [System.Windows.Controls.Grid]::SetColumn($bdg, 1); [void]$rg.Children.Add($bdg)

            $tD = New-AppleText -Text ([string]$row.Detail) -Size 11.5 -ColorKey "TextSecondaryBrush" -Mono
            $tD.VerticalAlignment = "Center"
            [System.Windows.Controls.Grid]::SetColumn($tD, 2); [void]$rg.Children.Add($tD)

            $itemCard.Child = $rg
            [void]$lbP.Items.Add($itemCard)
        }
    }
    $script:Ui.SetPortsVirtualRows = $setPortsVirtualRows

    $rowQuickPorts = New-Object System.Windows.Controls.WrapPanel; $rowQuickPorts.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    foreach ($qp in @(@(53,"53 DNS"), @(445,"445 SMB"), @(3389,"3389 RDP"), @(443,"443 HTTPS"))) {
        $bQp = New-Object System.Windows.Controls.Button; $bQp.Content = "Test $($qp[1])"; $bQp.Style = $Window.FindResource("CopySmallButtonStyle"); $bQp.Margin = New-Object System.Windows.Thickness(0, 0, 6, 4); $bQp.Tag = $qp[0]
        $bQp.Add_Click({
            param($s, $e)
            $script:Ui.PortCustomBox.Text = [string]$s.Tag
            $cible = $script:Ui.PortsTarget.Text.Trim(); if (-not $cible) { return }
            $pt = [int]$s.Tag
            $panel = $script:Ui.PortsResults; $panel.Children.Clear()
            Start-AsyncTask -StatusMessage "Test TCP $cible : $pt..." -ErrorPanel $panel -Arguments @{ Cible = $cible; Port = $pt } -WorkBlock {
                param($Cible, $Port)
                $ok = $false; $ip = ""
                try { $r = Test-NetConnection -ComputerName $Cible -Port $Port -WarningAction SilentlyContinue -ErrorAction Stop; $ok = [bool]$r.TcpTestSucceeded; $ip = [string]$r.RemoteAddress } catch {}
                return [PSCustomObject]@{ Cible = $Cible; Port = $Port; Ok = $ok; IP = $ip }
            } -OnComplete {
                param($raw); $p = $raw | Select-Object -First 1
                & $script:Ui.SetPortsVirtualRows @(
                    [PSCustomObject]@{
                        Label  = "TCP $($p.Cible):$($p.Port)"
                        Statut = $(if ($p.Ok) { "OK" } else { "ECHEC" })
                        Detail = $(if ($p.Ok) { "PORT OUVERT [$($p.IP)]" } else { "Fermé ou filtré" })
                    }
                )
            }
        })
        [void]$rowQuickPorts.Children.Add($bQp)
    }

    $script:Ui.PortsResults = New-Object System.Windows.Controls.StackPanel
    $portsBox = New-Object System.Windows.Controls.Border
    $portsBox.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $portsBox.BorderThickness     = New-Object System.Windows.Thickness(1)
    $portsBox.Padding             = New-Object System.Windows.Thickness(10, 8, 10, 8)
    $portsBox.UseLayoutRounding   = $true
    $portsBox.SnapsToDevicePixels = $true
    $portsBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $portsBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $portsBoxSp = New-Object System.Windows.Controls.StackPanel

    $portsColHdr = New-Object System.Windows.Controls.Grid; $portsColHdr.Margin = New-Object System.Windows.Thickness(10, 0, 10, 6)
    $ph0 = New-Object System.Windows.Controls.ColumnDefinition; $ph0.Width = New-Object System.Windows.GridLength(1.4, [System.Windows.GridUnitType]::Star)
    $ph1 = New-Object System.Windows.Controls.ColumnDefinition; $ph1.Width = New-Object System.Windows.GridLength(110)
    $ph2 = New-Object System.Windows.Controls.ColumnDefinition; $ph2.Width = New-Object System.Windows.GridLength(2.2, [System.Windows.GridUnitType]::Star)
    [void]$portsColHdr.ColumnDefinitions.Add($ph0); [void]$portsColHdr.ColumnDefinitions.Add($ph1); [void]$portsColHdr.ColumnDefinitions.Add($ph2)
    $phL0 = New-AppleText -Text "PORT & SERVICE" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $phL1 = New-AppleText -Text "STATUT" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $phL2 = New-AppleText -Text "RÉPONSE & ADRESSE DISTANTE" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    [System.Windows.Controls.Grid]::SetColumn($phL0, 0); [void]$portsColHdr.Children.Add($phL0)
    [System.Windows.Controls.Grid]::SetColumn($phL1, 1); [void]$portsColHdr.Children.Add($phL1)
    [System.Windows.Controls.Grid]::SetColumn($phL2, 2); [void]$portsColHdr.Children.Add($phL2)
    [void]$portsBoxSp.Children.Add($portsColHdr)

    $lbPorts = New-VirtualizedListBox -MaxHeight 250
    $lbPorts.Name = "LstPortsResults"
    $script:Ui.LstPortsResults = $lbPorts
    [void]$portsBoxSp.Children.Add($lbPorts)
    $portsBox.Child = $portsBoxSp

    & $setPortsVirtualRows @(
        [PSCustomObject]@{ Label = "Ports standards (22, 53, 80, 135, 139, 443, 445, 3389)"; Statut = "INFO"; Detail = "Prêt — renseignez une cible (IP/FQDN) puis cliquez sur « Tester ce port » ou « Scanner les 8 ports »." }
    )

    [void]$spPorts.Children.Add($rowIn)
    [void]$spPorts.Children.Add($rowQuickPorts)
    [void]$spPorts.Children.Add($script:Ui.PortsResults)
    [void]$spPorts.Children.Add($portsBox)

    $btnTestOne.Add_Click({
        $cible = $script:Ui.PortsTarget.Text.Trim(); $pTxt = $script:Ui.PortCustomBox.Text.Trim()
        if (-not $cible -or $pTxt -notmatch '^\d+$') { return }
        $pt = [int]$pTxt; $panel = $script:Ui.PortsResults; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Test TCP $cible : $pt..." -ErrorPanel $panel -Arguments @{ Cible = $cible; Port = $pt } -WorkBlock {
            param($Cible, $Port)
            $ok = $false; $ip = ""
            try { $r = Test-NetConnection -ComputerName $Cible -Port $Port -WarningAction SilentlyContinue -ErrorAction Stop; $ok = [bool]$r.TcpTestSucceeded; $ip = [string]$r.RemoteAddress } catch {}
            return [PSCustomObject]@{ Cible = $Cible; Port = $Port; Ok = $ok; IP = $ip }
        } -OnComplete {
            param($raw); $p = $raw | Select-Object -First 1
            & $script:Ui.SetPortsVirtualRows @(
                [PSCustomObject]@{
                    Label  = "TCP $($p.Cible):$($p.Port)"
                    Statut = $(if ($p.Ok) { "OK" } else { "ECHEC" })
                    Detail = $(if ($p.Ok) { "PORT OUVERT [$($p.IP)]" } else { "Fermé ou filtré" })
                }
            )
        }
    })

    $btnScan.Add_Click({
        $cible = $script:Ui.PortsTarget.Text.Trim(); if (-not $cible) { return }
        $panel = $script:Ui.PortsResults; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Scan TCP sur $cible..." -ErrorPanel $panel -Arguments @{ Cible = $cible } -WorkBlock {
            param($Cible)
            $ports = @(@{P=22;S="SSH"},@{P=53;S="DNS"},@{P=80;S="HTTP"},@{P=135;S="RPC"},@{P=139;S="NetBIOS"},@{P=443;S="HTTPS"},@{P=445;S="SMB"},@{P=3389;S="RDP"})
            $out = New-Object System.Collections.Generic.List[object]; foreach ($i in $ports) { $ok = $false; $ip = ""; try { $r = Test-NetConnection -ComputerName $Cible -Port $i.P -WarningAction SilentlyContinue -ErrorAction Stop; $ok = [bool]$r.TcpTestSucceeded; $ip = [string]$r.RemoteAddress } catch {}; $out.Add([PSCustomObject]@{ Port = $i.P; Service = $i.S; Ok = $ok; IP = $ip }) }; return $out.ToArray()
        } -OnComplete {
            param($res)
            $rowsOut = @($res | ForEach-Object {
                [PSCustomObject]@{
                    Label  = "Port $($_.Port) ($($_.Service))"
                    Statut = $(if ($_.Ok) { "OK" } else { "ECHEC" })
                    Detail = $(if ($_.Ok) { "OUVERT [$($_.IP)]" } else { "Fermé ou filtré" })
                }
            })
            & $script:Ui.SetPortsVirtualRows $rowsOut
        }
    })

    # ==========================================================================
    # EXPANDER LINUX / SSH (OUVERT PAR DEFAUT v9.6 — GRILLE 2 COLONNES ACTIONS / SORTIE)
    # ==========================================================================
    $expLinux = New-UiExpanderCard -Title "Serveurs & Postes Linux (SSH)" -Subtitle "Diagnostic multi-distrib 6 axes (Debian/Ubuntu, RHEL/Rocky, CentOS, Arch) + Analyse IA" -IsExpanded $true -Margin "0,0,0,14"
    $spLin    = $expLinux.Body
    $expLinux.Expander.Name = "ExpanderLinuxSsh"
    $script:Ui.ExpanderLinuxSsh = $expLinux.Expander

    $spLinLeft  = New-Object System.Windows.Controls.StackPanel
    $spLinRight = New-Object System.Windows.Controls.StackPanel

    # Ligne 1 : Hôte / IP | Utilisateur | Port
    $gLin1 = New-Object System.Windows.Controls.Grid; $gLin1.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $lc0 = New-Object System.Windows.Controls.ColumnDefinition; $lc0.Width = New-Object System.Windows.GridLength(2, [System.Windows.GridUnitType]::Star)
    $lc1 = New-Object System.Windows.Controls.ColumnDefinition; $lc1.Width = New-Object System.Windows.GridLength(1.2, [System.Windows.GridUnitType]::Star)
    $lc2 = New-Object System.Windows.Controls.ColumnDefinition; $lc2.Width = New-Object System.Windows.GridLength(86)
    [void]$gLin1.ColumnDefinitions.Add($lc0); [void]$gLin1.ColumnDefinitions.Add($lc1); [void]$gLin1.ColumnDefinitions.Add($lc2)

    $spLH = New-Object System.Windows.Controls.StackPanel; $spLH.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    [void]$spLH.Children.Add((New-AppleText -Text "Hôte / IP Linux" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,3"))
    $tbLinHost = New-Object System.Windows.Controls.TextBox; $tbLinHost.Style = $Window.FindResource("DarkTextBoxStyle"); $tbLinHost.Text = ""
    [void]$spLH.Children.Add($tbLinHost); [System.Windows.Controls.Grid]::SetColumn($spLH, 0); $script:Ui.LinuxSshHost = $tbLinHost

    $spLU = New-Object System.Windows.Controls.StackPanel; $spLU.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    [void]$spLU.Children.Add((New-AppleText -Text "Utilisateur" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,3"))
    $tbLinUser = New-Object System.Windows.Controls.TextBox; $tbLinUser.Style = $Window.FindResource("DarkTextBoxStyle"); $tbLinUser.Text = "root"
    [void]$spLU.Children.Add($tbLinUser); [System.Windows.Controls.Grid]::SetColumn($spLU, 1); $script:Ui.LinuxSshUser = $tbLinUser

    $spLP = New-Object System.Windows.Controls.StackPanel
    [void]$spLP.Children.Add((New-AppleText -Text "Port SSH" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,3"))
    $tbLinPort = New-Object System.Windows.Controls.TextBox; $tbLinPort.Style = $Window.FindResource("DarkTextBoxStyle"); $tbLinPort.Text = "22"
    [void]$spLP.Children.Add($tbLinPort); [System.Windows.Controls.Grid]::SetColumn($spLP, 2); $script:Ui.LinuxSshPort = $tbLinPort

    [void]$gLin1.Children.Add($spLH); [void]$gLin1.Children.Add($spLU); [void]$gLin1.Children.Add($spLP)
    [void]$spLinLeft.Children.Add($gLin1)

    # Ligne 2 : Clé SSH optionnelle (.pem / id_rsa) + Parcourir
    $gLin2 = New-Object System.Windows.Controls.Grid; $gLin2.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $kc0 = New-Object System.Windows.Controls.ColumnDefinition; $kc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $kc1 = New-Object System.Windows.Controls.ColumnDefinition; $kc1.Width = [System.Windows.GridLength]::Auto
    [void]$gLin2.ColumnDefinitions.Add($kc0); [void]$gLin2.ColumnDefinitions.Add($kc1)

    $spLK = New-Object System.Windows.Controls.StackPanel; $spLK.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    [void]$spLK.Children.Add((New-AppleText -Text "Clé SSH privée (optionnel — .pem / id_rsa / id_ed25519)" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,3"))
    $tbLinKey = New-Object System.Windows.Controls.TextBox; $tbLinKey.Style = $Window.FindResource("DarkTextBoxStyle"); $tbLinKey.Text = ""
    [void]$spLK.Children.Add($tbLinKey); [System.Windows.Controls.Grid]::SetColumn($spLK, 0); $script:Ui.LinuxSshKey = $tbLinKey

    $btnLinBrowse = New-Object System.Windows.Controls.Button; $btnLinBrowse.Content = "Parcourir..."; $btnLinBrowse.Style = $Window.FindResource("SecondaryButtonStyle"); $btnLinBrowse.VerticalAlignment = "Bottom"; $btnLinBrowse.Padding = New-Object System.Windows.Thickness(12, 7, 12, 7)
    $btnLinBrowse.Add_Click({
        try {
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Title  = "Sélectionner une clé privée SSH (.pem, id_rsa, id_ed25519)"
            $dlg.Filter = "Clés SSH (*.pem;*.key;id_*)|*.pem;*.key;id_*|Tous les fichiers (*.*)|*.*"
            if ($dlg.ShowDialog() -eq $true) { $script:Ui.LinuxSshKey.Text = $dlg.FileName }
        } catch {}
    })
    [System.Windows.Controls.Grid]::SetColumn($btnLinBrowse, 1)
    [void]$gLin2.Children.Add($spLK); [void]$gLin2.Children.Add($btnLinBrowse)
    [void]$spLinLeft.Children.Add($gLin2)

    # Actions principales : Diagnostic Complet + Analyser avec l'IA
    $wLinMain = New-Object System.Windows.Controls.WrapPanel; $wLinMain.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $btnLinFull = New-Object System.Windows.Controls.Button; $btnLinFull.Content = "Diagnostic Complet Linux (SSH)"; $btnLinFull.Style = $Window.FindResource("PrimaryButtonStyle"); $btnLinFull.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnLinIa   = New-Object System.Windows.Controls.Button; $btnLinIa.Content   = "Analyser (IA)"; $btnLinIa.Style = $Window.FindResource("SuccessButtonStyle"); $btnLinIa.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $script:Ui.BtnLinuxFull = $btnLinFull
    $script:Ui.BtnLinuxIa   = $btnLinIa
    [void]$wLinMain.Children.Add($btnLinFull); [void]$wLinMain.Children.Add($btnLinIa)
    [void]$spLinLeft.Children.Add($wLinMain)

    # Boutons de tests rapides ciblés (1 clic SSH)
    [void]$spLinLeft.Children.Add((New-AppleText -Text "Tests rapides ciblés (1 clic SSH, lecture seule)" -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,0,5"))
    $wLinQuick = New-Object System.Windows.Controls.WrapPanel; $wLinQuick.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
    $script:Ui.LinuxQuickButtons = @()

    $runLinuxSshAction = {
        param([string]$ModeName, [string]$LabelAff)
        $hVal = $script:Ui.LinuxSshHost.Text.Trim()
        $uVal = $script:Ui.LinuxSshUser.Text.Trim()
        $pTxt = $script:Ui.LinuxSshPort.Text.Trim()
        $kVal = $script:Ui.LinuxSshKey.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($hVal)) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Renseignez l'adresse Hôte / IP du serveur Linux avant de lancer la sonde SSH.", $script:AppNom, "OK", "Information") | Out-Null }
            return
        }
        $pNum = 22
        if ($pTxt -match '^\d+$') { $pNum = [int]$pTxt }
        $panel = $script:Ui.LinuxSshResults
        $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "SSH ($LabelAff) vers ${uVal}@${hVal}:${pNum} (timeout 15s)..." -ErrorPanel $panel -Arguments @{
            HostName = $hVal; User = $uVal; Port = $pNum; KeyPath = $kVal; Mode = $ModeName; LabelAff = $LabelAff
        } -WorkBlock {
            param($HostName, $User, $Port, $KeyPath, $Mode, $LabelAff)
            $r = Invoke-LinuxSshCommandBackend -HostName $HostName -User $User -Port $Port -KeyPath $KeyPath -Mode $Mode -TimeoutSec 15
            return [PSCustomObject]@{ Res = $r; Label = $LabelAff }
        } -OnComplete {
            param($raw)
            $wrap = $raw | Select-Object -First 1
            $r = $wrap.Res; $lbl = $wrap.Label
            $dest = $script:Ui.LinuxSshResults
            $dest.Children.Clear()

            $hdrSt = if ($r.Ok) { "OK" } else { "ECHEC" }
            $hdrDet = if ($r.Ok) { "$($r.Target) — terminé en $($r.DurationSec)s ($($r.Horodatage))" } else { "$($r.Target) — échec (code $($r.ExitCode), $($r.DurationSec)s)" }
            Add-StatusRow -ParentPanel $dest -Label "SSH Linux : $lbl" -Statut $hdrSt -Detail $hdrDet

            if (-not [string]::IsNullOrWhiteSpace($r.ErrorText) -and (-not $r.Ok -or $r.ErrorText -notmatch '^Warning: Permanently added')) {
                $errCard = New-UiCard -BorderKey "RedBrush" -BgKey "ErrorCardBgBrush" -Margin "0,6,0,8"
                $errCard.Padding = New-Object System.Windows.Thickness(12, 8, 12, 8)
                $spE = New-Object System.Windows.Controls.StackPanel
                [void]$spE.Children.Add((New-AppleText -Text "Sortie erreur SSH (stderr)" -Size 11.5 -Weight "SemiBold" -ColorKey "RedBrush" -Margin "0,0,0,4"))
                [void]$spE.Children.Add((New-AppleText -Text $r.ErrorText -Size 11.5 -ColorKey "TextPrimaryBrush" -Mono))
                $errCard.Child = $spE
                [void]$dest.Children.Add($errCard)
            }

            if (-not [string]::IsNullOrWhiteSpace($r.Output)) {
                $script:LastLinuxSshOutput = $r.Output
                $script:LastLinuxSshTarget = "$($r.Target) [$lbl]"

                $tbBar = New-Object System.Windows.Controls.StackPanel; $tbBar.Orientation = "Horizontal"; $tbBar.Margin = New-Object System.Windows.Thickness(0, 4, 0, 6)
                $bCopyLin = New-Object System.Windows.Controls.Button; $bCopyLin.Content = "Copier le relevé SSH"; $bCopyLin.Style = $Window.FindResource("CopySmallButtonStyle"); $bCopyLin.Tag = $r.Output
                $bCopyLin.Add_Click({
                    param($s, $e)
                    try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié"; $TxtStatusBar.Text = "Relevé SSH Linux copié dans le presse-papiers." } catch {}
                })
                [void]$tbBar.Children.Add($bCopyLin)
                [void]$dest.Children.Add($tbBar)

                $tbOut = New-Object System.Windows.Controls.TextBox
                $tbOut.Style = $Window.FindResource("DarkTextBoxStyle")
                $tbOut.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
                $tbOut.FontSize = 11.5; $tbOut.IsReadOnly = $true; $tbOut.TextWrapping = "NoWrap"
                $tbOut.MaxHeight = 320; $tbOut.VerticalScrollBarVisibility = "Auto"; $tbOut.HorizontalScrollBarVisibility = "Auto"
                $tbOut.Text = $r.Output
                [void]$dest.Children.Add($tbOut)
            }
        }
    }
    $script:Ui.RunLinuxSshAction = $runLinuxSshAction

    $btnLinFull.Add_Click({ & $script:Ui.RunLinuxSshAction "Full" "Diagnostic Complet (6 axes)" })

    foreach ($qItem in @(
        @{ Mode = "ServicesKO";    Label = "Services KO" },
        @{ Mode = "DisquesInodes"; Label = "Disques & Inodes" },
        @{ Mode = "PortsFirewall"; Label = "Ports & Pare-feu" },
        @{ Mode = "LogsErreurs";   Label = "Logs Erreurs (journalctl)" },
        @{ Mode = "ConfigWeb";     Label = "Tester Config Web" }
    )) {
        $bQ = New-Object System.Windows.Controls.Button
        $bQ.Content = $qItem.Label
        $bQ.Style   = $Window.FindResource("CopySmallButtonStyle")
        $bQ.Margin  = New-Object System.Windows.Thickness(0, 0, 6, 6)
        $bQ.Tag     = $qItem
        $bQ.Add_Click({ param($s, $e) $it = $s.Tag; & $script:Ui.RunLinuxSshAction $it.Mode $it.Label })
        [void]$wLinQuick.Children.Add($bQ)
        $script:Ui.LinuxQuickButtons += $bQ
    }
    [void]$spLinLeft.Children.Add($wLinQuick)

    $sshOutCard = New-Object System.Windows.Controls.Border
    $sshOutCard.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $sshOutCard.BorderThickness     = New-Object System.Windows.Thickness(1)
    $sshOutCard.Padding             = New-Object System.Windows.Thickness(12, 10, 12, 10)
    $sshOutCard.UseLayoutRounding   = $true
    $sshOutCard.SnapsToDevicePixels = $true
    $sshOutCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $sshOutCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $sshOutSp = New-Object System.Windows.Controls.StackPanel
    [void]$sshOutSp.Children.Add((New-AppleText -Text "Relevé SSH & Analyse IA" -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,6"))

    $script:Ui.LinuxSshResults = New-Object System.Windows.Controls.StackPanel
    Add-StatusRow -ParentPanel $script:Ui.LinuxSshResults -Label "Sonde SSH 6 axes" -Statut "INFO" -Detail "Prête : systemd, disques/inodes, réseau/pare-feu, journalctl, sécurité SSH et paquets (lecture seule)."
    [void]$sshOutSp.Children.Add($script:Ui.LinuxSshResults)

    $script:Ui.LinuxSshIaHost = New-Object System.Windows.Controls.StackPanel
    $script:Ui.LinuxSshIaHost.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
    [void]$sshOutSp.Children.Add($script:Ui.LinuxSshIaHost)
    $sshOutCard.Child = $sshOutSp
    [void]$spLinRight.Children.Add($sshOutCard)

    $sshDualGrid = New-ResponsiveTwoColumnGrid -LeftElement $spLinLeft -RightElement $spLinRight -LeftWeight 1.05 -RightWeight 1.0 -Gap 16 -CompactRowGap 12 -BreakpointPx 1280 -Margin "0,0,0,0" -Name "ToolsSshDualGrid" -VerticalAlignLarge "Top"
    [void]$spLin.Children.Add($sshDualGrid)

    $btnLinIa.Add_Click({
        if ([string]::IsNullOrWhiteSpace($script:LastLinuxSshOutput)) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Lancez d'abord un diagnostic SSH (complet ou test rapide) pour capturer l'état du serveur Linux avant de l'analyser avec l'IA.", $script:AppNom, "OK", "Information") | Out-Null }
            return
        }
        $ep = Get-IaEndpointConfig
        if (-not $ep.Ready) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Le moteur IA local n'est pas encore démarré. Démarrez-le via la pastille IA en haut à droite puis relancez l'analyse.", $script:AppNom, "OK", "Information") | Out-Null }
            Toggle-IaConfigDrawer -ForceOpen
            return
        }
        $capTrunc = if ($script:LastLinuxSshOutput.Length -gt 6500) { $script:LastLinuxSshOutput.Substring(0, 6500) + "`n[... sortie tronquée ...]" } else { $script:LastLinuxSshOutput }
        $sysLinuxExtra = @"
CONTEXTE LINUX / ADMINISTRATEUR SYSTEMES :
Tu analyses une capture SSH en lecture seule d'un serveur/poste Linux ($($script:LastLinuxSshTarget)).
1. Classe les anomalies par priorité (Critique > Avertissement > Sain/Info) : disques/inodes, partitions ro, OOM Killer, services systemd failed, réseau/DNS/pare-feu, paquets cassés, sécurité UID 0 / SSH, journaux critiques.
2. Pour chaque anomalie détectée, fournis les commandes Linux exactes de diagnostic ou résolution dans des blocs de code délimités par ```bash ... ``` afin que le technicien dispose du bouton « Copier la commande ».
3. Reste concis, structuré et strictement en lecture seule.
"@
        $usrLinuxPrompt = "Voici la capture SSH du serveur Linux $($script:LastLinuxSshTarget). Établis un diagnostic priorisé et propose les commandes Linux exactes de résolution :`n`n$capTrunc"
        Invoke-AiCopilotRequest -UserPrompt $usrLinuxPrompt -TargetPanel $script:Ui.LinuxSshIaHost -Title "Analyse IA — Serveur Linux ($($script:LastLinuxSshTarget))" -SystemPromptExtra $sysLinuxExtra -StrictDiagnostic
    })

    [void]$pnlNet.Children.Add($expPorts.Card)
    [void]$pnlNet.Children.Add($expLinux.Card)

    # ==========================================================================
    # PANEL 2 : MATERIEL & SECURITE (GRILLE 2 COLONNES OUVERTE PAR DEFAUT)
    # ==========================================================================
    $pnlHwCyber = New-Object System.Windows.Controls.StackPanel; $pnlHwCyber.Visibility = "Collapsed"

    $expHw = New-UiExpanderCard -Title "Santé Matérielle & Prévention" -Subtitle "Disques S.M.A.R.T., rapport Batterie, Pilotes en erreur & Clé Windows OEM" -IsExpanded $true -Margin "0,0,0,14"
    $expHw.Expander.Name = "ExpHwHealth"
    $script:Ui.ExpHwHealth = $expHw.Expander
    $spHw  = $expHw.Body

    $wHwBtns = New-Object System.Windows.Controls.WrapPanel; $wHwBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnScanHw  = New-Object System.Windows.Controls.Button; $btnScanHw.Content  = "Analyser le matériel"; $btnScanHw.Style  = $Window.FindResource("PrimaryButtonStyle");   $btnScanHw.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnReadOem = New-Object System.Windows.Controls.Button; $btnReadOem.Content = "Clé OEM (BIOS)";       $btnReadOem.Style = $Window.FindResource("SecondaryButtonStyle"); $btnReadOem.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    [void]$wHwBtns.Children.Add($btnScanHw); [void]$wHwBtns.Children.Add($btnReadOem)
    [void]$spHw.Children.Add($wHwBtns)

    $script:Ui.HwResults = New-Object System.Windows.Controls.StackPanel
    Add-StatusRow -ParentPanel $script:Ui.HwResults -Label "Contrôles matériels" -Statut "INFO" -Detail "Prêt — S.M.A.R.T. disques, usure batterie, pilotes PnP en erreur et clé Windows OEM."
    [void]$spHw.Children.Add($script:Ui.HwResults)

    $btnScanHw.Add_Click({
        $panel = $script:Ui.HwResults; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Collecte S.M.A.R.T., RAM, températures, rapport batterie, pilotes et clé OEM..." -ErrorPanel $panel -Arguments @{ BaseDir = $script:ScriptDir } -WorkBlock {
            param($BaseDir)
            $hwRes = Get-HardwareHealthData -BaseDir $BaseDir
            $modHw = $null
            if (Test-Path "Function:\Invoke-DiagTrameHardwareHealthCheck") {
                try { $modHw = Invoke-DiagTrameHardwareHealthCheck } catch { $null = $_ }
            }
            $hwRes | Add-Member -NotePropertyName ModuleHardwareHealth -NotePropertyValue $modHw -Force
            return $hwRes
        } -OnComplete {
            param($raw); $dest = $script:Ui.HwResults; $hw = $raw | Select-Object -First 1; $dest.Children.Clear()
            if ($hw.PSObject.Properties["ModuleHardwareHealth"] -and $hw.ModuleHardwareHealth -and $hw.ModuleHardwareHealth.Results) {
                [void]$dest.Children.Add((New-AppleText -Text "Synthèse Santé Matérielle (DiagTrame.HardwareHealth)" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,2,0,6"))
                foreach ($mr in @($hw.ModuleHardwareHealth.Results)) {
                    $mSt = switch ([string]$mr.Status) { "CRITIQUE" { "CRITIQUE" } "ALERTE" { "ALERTE" } "OK" { "OK" } default { "INFO" } }
                    $mDet = if ($mr.Recommendation) { "$($mr.Detail) — $($mr.Recommendation)" } else { [string]$mr.Detail }
                    Add-StatusRow -ParentPanel $dest -Label ([string]$mr.Name) -Statut $mSt -Detail $mDet
                }
            }
            [void]$dest.Children.Add((New-AppleText -Text "Disques S.M.A.R.T. & Fiabilité" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,10,0,6"))
            if ($hw.SmartCounters.Count -eq 0) {
                Add-StatusRow -ParentPanel $dest -Label "Disques physiques" -Statut "INFO" -Detail "Aucune donnée Get-PhysicalDisk retournée (droits admin requis)."
            } else {
                foreach ($sc in $hw.SmartCounters) {
                    Add-StatusRow -ParentPanel $dest -Label "$($sc.Modele) ($($sc.Media), $($sc.TailleGo) Go)" -Statut $sc.Statut -Detail "Santé: $($sc.Sante) | Temp: $($sc.Temp) | Usure: $($sc.Usure) | Err R/W: $($sc.ErrLecture)/$($sc.ErrEcriture) | Heures: $($sc.Heures)"
                }
            }
            [void]$dest.Children.Add((New-AppleText -Text "Batterie & Pilotes Windows" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,10,0,6"))
            if ($hw.BatteriePresente) {
                $bSt = if ($null -ne $hw.BatterieUsurePct -and $hw.BatterieUsurePct -ge 35) { "ALERTE" } else { "OK" }
                $bDet = "Charge : $($hw.BatteriePct)% | Usure réelle : $(if ($null -ne $hw.BatterieUsurePct){"$($hw.BatterieUsurePct)%"}else{'N/A'}) (Design: $($hw.DesignCapMwh) mWh / Actuelle: $($hw.FullChargeMwh) mWh)"
                Add-StatusRow -ParentPanel $dest -Label "Batterie PC portable" -Statut $bSt -Detail $bDet
                if ($hw.BatteryReportHtml -and (Test-Path $hw.BatteryReportHtml)) {
                    $bOpenBat = New-Object System.Windows.Controls.Button; $bOpenBat.Content = "Ouvrir le rapport Batterie HTML"; $bOpenBat.Style = $Window.FindResource("CopySmallButtonStyle"); $bOpenBat.HorizontalAlignment = "Left"; $bOpenBat.Margin = New-Object System.Windows.Thickness(0, 4, 0, 8); $bOpenBat.Tag = $hw.BatteryReportHtml
                    $bOpenBat.Add_Click({ param($s,$e) Start-Process ([string]$s.Tag) })
                    [void]$dest.Children.Add($bOpenBat)
                }
            } else {
                Add-StatusRow -ParentPanel $dest -Label "Batterie" -Statut "INFO" -Detail "Aucune batterie détectée (PC fixe)."
            }
            if ($hw.PilotesErreur.Count -eq 0) {
                Add-StatusRow -ParentPanel $dest -Label "Pilotes PnP" -Statut "OK" -Detail "Aucun périphérique en erreur (ConfigManagerErrorCode = 0)."
            } else {
                foreach ($pe in $hw.PilotesErreur) {
                    Add-StatusRow -ParentPanel $dest -Label "Pilote KO : $($pe.Nom)" -Statut "ECHEC" -Detail "Code erreur $($pe.CodeErreur) ($($pe.Classe))"
                }
            }
            Add-StatusRow -ParentPanel $dest -Label "Clé Windows OEM (BIOS)" -Statut "INFO" -Detail $hw.CleWindowsOem
        }
    })

    $btnReadOem.Add_Click({
        $panel = $script:Ui.HwResults
        Start-AsyncTask -StatusMessage "Lecture de la clé Windows OEM (SoftwareLicensingService)..." -ErrorPanel $panel -WorkBlock {
            try {
                $lic = Get-CimInstance -ClassName SoftwareLicensingService -ErrorAction Stop | Select-Object -First 1
                if ($lic -and (-not [string]::IsNullOrWhiteSpace($lic.OA3xOriginalProductKey))) { return $lic.OA3xOriginalProductKey.Trim() }
            } catch {}
            return "(Aucune clé OEM OA3 intégrée dans le BIOS/UEFI)"
        } -OnComplete {
            param($raw); $cle = [string]($raw | Select-Object -First 1)
            $cKey = New-UiCard -Subtle -BorderKey "AccentBrush" -Margin "0,6,0,8"
            $gK = New-Object System.Windows.Controls.Grid
            [void]$gK.Children.Add((New-AppleText -Text "Clé Windows OEM : $cle" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Mono))
            $bCp = New-Object System.Windows.Controls.Button; $bCp.Content = "Copier la clé"; $bCp.Style = $Window.FindResource("CopySmallButtonStyle"); $bCp.HorizontalAlignment = "Right"; $bCp.Tag = $cle
            $bCp.Add_Click({ param($s,$e) try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié" } catch {} })
            [void]$gK.Children.Add($bCp); $cKey.Child = $gK
            [void]$script:Ui.HwResults.Children.Add($cKey)
        }
    })

    # Carte Audit Cybersécurité Rapide (OUVERTE PAR DEFAUT v9.6 pour equilibrer la grille 2 colonnes)
    $expCyber = New-UiExpanderCard -Title "Audit Cybersécurité Rapide" -Subtitle "Admins locaux (SID S-1-5-32-544), Ports TCP Listen, Pare-feu, BitLocker & SMBv1" -IsExpanded $true -Margin "0,0,0,14"
    $expCyber.Expander.Name = "ExpCyberAudit"
    $script:Ui.ExpCyberAudit = $expCyber.Expander
    $spCy     = $expCyber.Body

    $btnCyber = New-Object System.Windows.Controls.Button; $btnCyber.Content = "Lancer l'Audit Cybersécurité Rapide"; $btnCyber.Style = $Window.FindResource("PrimaryButtonStyle"); $btnCyber.HorizontalAlignment = "Left"; $btnCyber.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $script:Ui.CyberResults = New-Object System.Windows.Controls.StackPanel
    Add-StatusRow -ParentPanel $script:Ui.CyberResults -Label "Sondes cybersécurité" -Statut "INFO" -Detail "Prêt — Pare-feu, BitLocker, SMBv1, Admins locaux (SID S-1-5-32-544) et ports TCP Listen."
    [void]$spCy.Children.Add($btnCyber); [void]$spCy.Children.Add($script:Ui.CyberResults)
    $hwCyberDual = New-ResponsiveTwoColumnGrid -LeftElement $expHw.Card -RightElement $expCyber.Card -LeftWeight 1.0 -RightWeight 1.0 -Gap 14 -CompactRowGap 12 -BreakpointPx 1280 -Margin "0,0,0,14" -Name "ToolsHwCyberGrid" -VerticalAlignLarge "Top"
    [void]$pnlHwCyber.Children.Add($hwCyberDual)

    $btnCyber.Add_Click({
        $panel = $script:Ui.CyberResults; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Audit Cybersécurité (SMBv1/Signature, Admins locaux, RDP/NLA, Ports Listen, Pare-feu, BitLocker)..." -ErrorPanel $panel -WorkBlock {
            $cyRes = Get-CyberAuditData
            $modLs = $null
            if (Test-Path "Function:\Invoke-DiagTrameLocalSecurityAudit") {
                try { $modLs = Invoke-DiagTrameLocalSecurityAudit } catch { $null = $_ }
            }
            $cyRes | Add-Member -NotePropertyName ModuleLocalSecurity -NotePropertyValue $modLs -Force
            return $cyRes
        } -OnComplete {
            param($raw); $dest = $script:Ui.CyberResults; $cy = $raw | Select-Object -First 1; $dest.Children.Clear()

            if ($cy.PSObject.Properties["ModuleLocalSecurity"] -and $cy.ModuleLocalSecurity -and $cy.ModuleLocalSecurity.Checks) {
                [void]$dest.Children.Add((New-AppleText -Text "Sondes Sécurité Locale (DiagTrame.LocalSecurity — $($cy.ModuleLocalSecurity.OverallStatus))" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,2,0,6"))
                foreach ($chk in @($cy.ModuleLocalSecurity.Checks)) {
                    $cSt = switch ([string]$chk.Status) { "CRITIQUE" { "CRITIQUE" } "ALERTE" { "ALERTE" } "OK" { "OK" } default { "INFO" } }
                    $cDet = if ($chk.Recommendation) { "$($chk.Detail) — $($chk.Recommendation)" } else { [string]$chk.Detail }
                    Add-StatusRow -ParentPanel $dest -Label ([string]$chk.Name) -Statut $cSt -Detail $cDet
                }
            }

            [void]$dest.Children.Add((New-AppleText -Text "Pare-feu, BitLocker & SMBv1" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,10,0,6"))
            foreach ($pf in $cy.PareFeu) { Add-StatusRow -ParentPanel $dest -Label "Pare-feu ($($pf.Profil))" -Statut $pf.Statut -Detail $(if ($pf.Active) { "Activé" } else { "DÉSACTIVÉ" }) }
            foreach ($bl in $cy.BitLocker) { Add-StatusRow -ParentPanel $dest -Label "BitLocker ($($bl.Lecteur))" -Statut $bl.Statut -Detail "$($bl.Etat) • Protection : $($bl.Protection) ($($bl.Pct))" }
            Add-StatusRow -ParentPanel $dest -Label "Protocole SMBv1" -Statut $cy.SmbV1Statut -Detail $cy.SmbV1Detail

            [void]$dest.Children.Add((New-AppleText -Text "Administrateurs locaux ($($cy.AdminsLocaux.Count) membre(s) — SID S-1-5-32-544)" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,10,0,6"))
            if ($cy.AdminsLocaux.Count -eq 0) {
                Add-StatusRow -ParentPanel $dest -Label "Admins locaux" -Statut "INFO" -Detail "Impossible de lister le groupe (droits ou contexte restreint)."
            } else {
                foreach ($adM in $cy.AdminsLocaux) { Add-StatusRow -ParentPanel $dest -Label $adM.Nom -Statut "INFO" -Detail "$($adM.Type) ($($adM.Source))" }
            }

            [void]$dest.Children.Add((New-AppleText -Text "Ports TCP en écoute ($($cy.PortsEcoute.Count) port(s))" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,10,0,6"))
            $tbListen = New-Object System.Windows.Controls.TextBox; $tbListen.Style = $Window.FindResource("DarkTextBoxStyle"); $tbListen.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $tbListen.FontSize = 11.5; $tbListen.IsReadOnly = $true; $tbListen.MaxHeight = 200; $tbListen.VerticalScrollBarVisibility = "Auto"
            $lLines = New-Object System.Collections.Generic.List[object]
            $lLines.Add(("{0,-10} {1,-22} {2,-26} {3}" -f "Port TCP", "Adresse locale", "Processus", "PID"))
            $lLines.Add(("-" * 68))
            foreach ($pe in $cy.PortsEcoute) { $lLines.Add(("{0,-10} {1,-22} {2,-26} {3}" -f $pe.Port, $pe.Adresse, $pe.Processus, $pe.PID)) }
            $tbListen.Text = ($lLines -join "`r`n")
            [void]$dest.Children.Add($tbListen)
        }
    })

    # (v9.1) Maintenance & Integrite Systeme Windows fusionnee dans Poste & Diag (One Click)

    # ==========================================================================
    # PANEL 3 : APPS & CONSOLES (WINGET PLEINE LARGEUR VIRTUALISEE + CONSOLES 2 COLONNES)
    # ==========================================================================
    $pnlCon = New-Object System.Windows.Controls.StackPanel; $pnlCon.Visibility = "Collapsed"

    # Carte Déploiement Rapide Winget (OUVERTE PAR DEFAUT — pleine largeur virtualisee)
    $expWg = New-UiExpanderCard -Title "Déploiement Rapide Winget (Productivité SAV)" -Subtitle "Installer ou mettre à jour silencieusement les logiciels indispensables" -IsExpanded $true -Margin "0,0,0,14"
    $expWg.Expander.Name = "ExpWingetDeploy"
    $script:Ui.ExpWingetDeploy = $expWg.Expander
    $spWg  = $expWg.Body

    $wgActionRow = New-Object System.Windows.Controls.WrapPanel; $wgActionRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRunWg    = New-Object System.Windows.Controls.Button; $btnRunWg.Content    = "Installer / Mettre à jour la sélection (Winget)"; $btnRunWg.Style    = $Window.FindResource("SuccessButtonStyle");   $btnRunWg.Margin    = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnWgSelAll = New-Object System.Windows.Controls.Button; $btnWgSelAll.Content = "Tout sélectionner"; $btnWgSelAll.Style = $Window.FindResource("SecondaryButtonStyle"); $btnWgSelAll.Margin = New-Object System.Windows.Thickness(0, 0, 6, 6)
    $btnWgSelNon = New-Object System.Windows.Controls.Button; $btnWgSelNon.Content = "Tout décocher";     $btnWgSelNon.Style = $Window.FindResource("SecondaryButtonStyle"); $btnWgSelNon.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $btnWgSelAll.Add_Click({ foreach ($c in @($script:Ui.WingetChecks)) { $c.IsChecked = $true } })
    $btnWgSelNon.Add_Click({ foreach ($c in @($script:Ui.WingetChecks)) { $c.IsChecked = $false } })
    [void]$wgActionRow.Children.Add($btnRunWg); [void]$wgActionRow.Children.Add($btnWgSelAll); [void]$wgActionRow.Children.Add($btnWgSelNon)
    [void]$spWg.Children.Add($wgActionRow)

    $wgListBoxWrap = New-Object System.Windows.Controls.Border
    $wgListBoxWrap.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $wgListBoxWrap.BorderThickness     = New-Object System.Windows.Thickness(1)
    $wgListBoxWrap.Padding             = New-Object System.Windows.Thickness(10, 8, 10, 8)
    $wgListBoxWrap.Margin              = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $wgListBoxWrap.UseLayoutRounding   = $true
    $wgListBoxWrap.SnapsToDevicePixels = $true
    $wgListBoxWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $wgListBoxWrap.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $wgListSp = New-Object System.Windows.Controls.StackPanel

    $wgHdr = New-Object System.Windows.Controls.Grid; $wgHdr.Margin = New-Object System.Windows.Thickness(8, 0, 8, 6)
    $wh0 = New-Object System.Windows.Controls.ColumnDefinition; $wh0.Width = New-Object System.Windows.GridLength(1.6, [System.Windows.GridUnitType]::Star)
    $wh1 = New-Object System.Windows.Controls.ColumnDefinition; $wh1.Width = New-Object System.Windows.GridLength(1.6, [System.Windows.GridUnitType]::Star)
    $wh2 = New-Object System.Windows.Controls.ColumnDefinition; $wh2.Width = New-Object System.Windows.GridLength(110)
    [void]$wgHdr.ColumnDefinitions.Add($wh0); [void]$wgHdr.ColumnDefinitions.Add($wh1); [void]$wgHdr.ColumnDefinitions.Add($wh2)
    $whL0 = New-AppleText -Text "APPLICATION" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $whL1 = New-AppleText -Text "IDENTIFIANT WINGET" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $whL2 = New-AppleText -Text "CATÉGORIE" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    [System.Windows.Controls.Grid]::SetColumn($whL0, 0); [void]$wgHdr.Children.Add($whL0)
    [System.Windows.Controls.Grid]::SetColumn($whL1, 1); [void]$wgHdr.Children.Add($whL1)
    [System.Windows.Controls.Grid]::SetColumn($whL2, 2); [void]$wgHdr.Children.Add($whL2)
    [void]$wgListSp.Children.Add($wgHdr)

    $lbWg = New-VirtualizedListBox -MaxHeight 250
    $lbWg.Name = "LstWingetPackages"
    $script:Ui.LstWingetPackages = $lbWg
    $script:Ui.WingetChecks = @()
    foreach ($app in @(
        @("7zip.7zip", "7-Zip", "Utilitaire"),
        @("VideoLAN.VLC", "VLC Media Player", "Multimédia"),
        @("Mozilla.Firefox", "Mozilla Firefox", "Navigateur"),
        @("Google.Chrome", "Google Chrome", "Navigateur"),
        @("TheDocumentFoundation.LibreOffice", "LibreOffice", "Bureautique"),
        @("Adobe.Acrobat.Reader.64-bit", "Adobe Acrobat Reader (64-bit)", "PDF")
    )) {
        $wgRow = New-Object System.Windows.Controls.Border
        $wgRow.CornerRadius        = New-Object System.Windows.CornerRadius(8)
        $wgRow.BorderThickness     = New-Object System.Windows.Thickness(1)
        $wgRow.Padding             = New-Object System.Windows.Thickness(10, 6, 10, 6)
        $wgRow.Margin              = New-Object System.Windows.Thickness(0, 0, 0, 5)
        $wgRow.UseLayoutRounding   = $true
        $wgRow.SnapsToDevicePixels = $true
        $wgRow.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
        $wgRow.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $wgGrid = New-Object System.Windows.Controls.Grid
        $wc0 = New-Object System.Windows.Controls.ColumnDefinition; $wc0.Width = New-Object System.Windows.GridLength(1.6, [System.Windows.GridUnitType]::Star)
        $wc1 = New-Object System.Windows.Controls.ColumnDefinition; $wc1.Width = New-Object System.Windows.GridLength(1.6, [System.Windows.GridUnitType]::Star)
        $wc2 = New-Object System.Windows.Controls.ColumnDefinition; $wc2.Width = New-Object System.Windows.GridLength(110)
        [void]$wgGrid.ColumnDefinitions.Add($wc0); [void]$wgGrid.ColumnDefinitions.Add($wc1); [void]$wgGrid.ColumnDefinitions.Add($wc2)

        $cbW = New-Object System.Windows.Controls.CheckBox
        $cbW.Content = $app[1]; $cbW.Tag = $app[0]; $cbW.FontSize = 12.5; $cbW.FontWeight = "SemiBold"; $cbW.Cursor = "Hand"; $cbW.VerticalAlignment = "Center"
        $cbW.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush")
        [System.Windows.Controls.Grid]::SetColumn($cbW, 0); [void]$wgGrid.Children.Add($cbW)
        $script:Ui.WingetChecks += $cbW

        $tId = New-AppleText -Text $app[0] -Size 11.5 -ColorKey "TextSecondaryBrush" -Mono
        $tId.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($tId, 1); [void]$wgGrid.Children.Add($tId)

        $bdgCat = New-UiBadge -Text $app[2] -Level "INFO"
        $bdgCat.HorizontalAlignment = "Left"
        [System.Windows.Controls.Grid]::SetColumn($bdgCat, 2); [void]$wgGrid.Children.Add($bdgCat)

        $wgRow.Child = $wgGrid
        [void]$lbWg.Items.Add($wgRow)
    }
    [void]$wgListSp.Children.Add($lbWg)
    $wgListBoxWrap.Child = $wgListSp
    [void]$spWg.Children.Add($wgListBoxWrap)

    [void]$spWg.Children.Add((New-AppleText -Text "Journal de suivi en direct" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,0,6"))
    $wgLiveProg = New-LiveLogProgressControl -NamePrefix "WingetLiveLog"
    $script:Ui.WingetLiveLogProgress = $wgLiveProg
    [void]$spWg.Children.Add($wgLiveProg.Container)
    $script:Ui.WingetLiveLog = New-Object System.Windows.Controls.TextBox
    $script:Ui.WingetLiveLog.Style = $Window.FindResource("DarkTextBoxStyle"); $script:Ui.WingetLiveLog.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $script:Ui.WingetLiveLog.FontSize = 11.5; $script:Ui.WingetLiveLog.IsReadOnly = $true; $script:Ui.WingetLiveLog.TextWrapping = "Wrap"; $script:Ui.WingetLiveLog.Height = 140; $script:Ui.WingetLiveLog.VerticalScrollBarVisibility = "Auto"
    $script:Ui.WingetLiveLog.Tag = $wgLiveProg
    $script:Ui.WingetLiveLog.Text = "Cochez un ou plusieurs logiciels puis cliquez sur Installer / Mettre à jour."
    [void]$spWg.Children.Add($script:Ui.WingetLiveLog)

    $btnRunWg.Add_Click({
        $selIds = @($script:Ui.WingetChecks | Where-Object { $_.IsChecked } | ForEach-Object { [string]$_.Tag })
        if ($selIds.Count -eq 0) {
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) { [System.Windows.MessageBox]::Show("Cochez au moins un logiciel à installer / mettre à jour.", $script:AppNom, "OK", "Information") | Out-Null }
            return
        }
        $askWg = "Lancer l'installation / mise à jour silencieuse via Winget pour :`n`n• " + ($selIds -join "`n• ")
        if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
            if ([System.Windows.MessageBox]::Show($askWg, "Déploiement Winget — $script:AppNom", "YesNo", "Question") -ne "Yes") { return }
        }
        $script:Ui.WingetLiveLog.Text = "=== Démarrage déploiement Winget ($($selIds.Count) paquet(s)) ===`r`n"
        Start-AsyncTask -StatusMessage "Déploiement Winget en cours..." -LiveLogBox $script:Ui.WingetLiveLog -Arguments @{ Ids = $selIds } -WorkBlock {
            param($Ids)
            $wgCmd = Get-Command winget.exe -ErrorAction SilentlyContinue
            if (-not $wgCmd) {
                [void]$LiveLog.Add("[ERREUR] winget.exe est introuvable sur ce poste (installez 'Programme d'installation d'application' depuis le Microsoft Store).")
                return [PSCustomObject]@{ Ok = $false }
            }
            foreach ($id in $Ids) {
                if (-not (Test-Path "Function:\Test-DiagTrameWingetId") -or -not (Test-DiagTrameWingetId -Id ([string]$id))) {
                    [void]$LiveLog.Add("[REFUS] Identifiant Winget invalide ignoré : $id")
                    continue
                }
                [void]$LiveLog.Add("--- Installation / Mise à jour : $id ---")
                $psi = New-Object System.Diagnostics.ProcessStartInfo("winget.exe", "install --id $id -e --silent --accept-package-agreements --accept-source-agreements")
                $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true; $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
                $p = [System.Diagnostics.Process]::Start($psi)
                while (-not $p.StandardOutput.EndOfStream) {
                    $ln = $p.StandardOutput.ReadLine()
                    if (-not [string]::IsNullOrWhiteSpace($ln)) { [void]$LiveLog.Add($ln.Trim()) }
                }
                $p.WaitForExit()
                [void]$LiveLog.Add("[Fin $id — code sortie : $($p.ExitCode)]")
                [void]$LiveLog.Add("")
            }
            return [PSCustomObject]@{ Ok = $true }
        } -OnComplete {
            param($raw)
            $TxtStatusBar.Text = "Déploiement Winget terminé — consultez le journal ci-dessus."
        }
    })

    $expSh = New-UiExpanderCard -Title "Consoles Windows (1 clic)" -Subtitle "Administration système, réseau, disques et journaux d'événements" -IsExpanded $true -Margin "0,0,0,14"
    $expSh.Expander.Name = "ExpWinConsoles"
    $script:Ui.ExpWinConsoles = $expSh.Expander
    $spSh  = $expSh.Body

    $conLeftCard = New-UiCard -Subtle -Margin "0,0,0,0"
    $conLeftSp   = New-Object System.Windows.Controls.StackPanel
    [void]$conLeftSp.Children.Add((New-AppleText -Text "Administration & Matériel" -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,8"))
    $wrapShLeft = New-Object System.Windows.Controls.WrapPanel
    foreach ($tool in @(
        @("devmgmt.msc","Périphériques"), @("services.msc","Services"), @("taskmgr","Gestionnaire tâches"), @("msinfo32","Infos système")
    )) {
        $b = New-Object System.Windows.Controls.Button; $b.Content = $tool[1]; $b.Style = $Window.FindResource("SecondaryButtonStyle"); $b.Margin = New-Object System.Windows.Thickness(0, 0, 8, 8); $b.Tag = $tool[0]
        $b.Add_Click({ param($s,$e) try { Start-Process $s.Tag; $TxtStatusBar.Text = "Ouvert : $($s.Tag)" } catch { Show-GuiError -Titre "Lancement $($s.Tag)" -Message $_.Exception.Message } })
        [void]$wrapShLeft.Children.Add($b)
    }
    [void]$conLeftSp.Children.Add($wrapShLeft)
    $conLeftCard.Child = $conLeftSp

    $conRightCard = New-UiCard -Subtle -Margin "0,0,0,0"
    $conRightSp   = New-Object System.Windows.Controls.StackPanel
    [void]$conRightSp.Children.Add((New-AppleText -Text "Réseau, Stockage & Journaux" -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,8"))
    $wrapShRight = New-Object System.Windows.Controls.WrapPanel
    foreach ($tool in @(
        @("ncpa.cpl","Cartes réseau"), @("diskmgmt.msc","Disques"), @("eventvwr.msc","Journaux"), @("wf.msc","Pare-feu avancé")
    )) {
        $b = New-Object System.Windows.Controls.Button; $b.Content = $tool[1]; $b.Style = $Window.FindResource("SecondaryButtonStyle"); $b.Margin = New-Object System.Windows.Thickness(0, 0, 8, 8); $b.Tag = $tool[0]
        $b.Add_Click({ param($s,$e) try { Start-Process $s.Tag; $TxtStatusBar.Text = "Ouvert : $($s.Tag)" } catch { Show-GuiError -Titre "Lancement $($s.Tag)" -Message $_.Exception.Message } })
        [void]$wrapShRight.Children.Add($b)
    }
    [void]$conRightSp.Children.Add($wrapShRight)
    $conRightCard.Child = $conRightSp

    $consolesDual = New-ResponsiveTwoColumnGrid -LeftElement $conLeftCard -RightElement $conRightCard -LeftWeight 1.0 -RightWeight 1.0 -Gap 14 -CompactRowGap 10 -BreakpointPx 1280 -Margin "0,0,0,0" -Name "ToolsConsolesDualGrid" -VerticalAlignLarge "Stretch"
    [void]$spSh.Children.Add($consolesDual)

    [void]$pnlCon.Children.Add($expWg.Card)
    [void]$pnlCon.Children.Add($expSh.Card)

    # (v9.1) Pare-feu & Services Critiques dedupliques (Diagnostic -> Details & Chaine des services)

    # ==========================================================================
    # EXPANDER 3 DE MATERIEL & SECURITE : SECURITE OUTIL (DEFENDER & SMART APP CONTROL)
    # ==========================================================================
    $expSec = New-UiExpanderCard -Title "Sécurité Windows & Exceptions (Outil Portable)" -Subtitle "Exclusions Defender ($($script:ScriptDir)) & Smart App Control Windows 11" -IsExpanded $false
    $spSw   = $expSec.Body

    $script:Ui.SecToolStatusPanel = New-Object System.Windows.Controls.StackPanel
    $script:Ui.SecToolStatusPanel.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12)
    [void]$spSw.Children.Add($script:Ui.SecToolStatusPanel)

    $refreshSecTool = {
        $pSt = $script:Ui.SecToolStatusPanel
        if ($null -eq $pSt) { return }
        $pSt.Children.Clear()
        $script:SmartAppControlInfo = Get-SmartAppControlInfo
        $defSt = Get-DefenderExclusionStatus -RootDir $script:ScriptDir
        Add-StatusRow -ParentPanel $pSt -Label "Exclusion Windows Defender" -Statut $(if ($defSt.EstExclu) { "OK" } else { "ALERTE" }) -Detail $defSt.Detail
        Add-StatusRow -ParentPanel $pSt -Label "Smart App Control (Windows 11)" -Statut $(if ($script:SmartAppControlInfo.IsBlocking) { "ALERTE" } else { "OK" }) -Detail "$($script:SmartAppControlInfo.Label) — $($script:SmartAppControlInfo.Detail)"
    }
    $script:Ui.RefreshSecToolAction = $refreshSecTool

    $wSecBtns = New-Object System.Windows.Controls.WrapPanel
    $btnAddDef  = New-Object System.Windows.Controls.Button; $btnAddDef.Content  = "Ajouter exclusion";                  $btnAddDef.Style  = $Window.FindResource("SuccessButtonStyle");   $btnAddDef.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 8)
    $btnRemDef  = New-Object System.Windows.Controls.Button; $btnRemDef.Content  = "Retirer exclusion";                           $btnRemDef.Style  = $Window.FindResource("SecondaryButtonStyle"); $btnRemDef.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 8)
    $btnDisSac  = New-Object System.Windows.Controls.Button; $btnDisSac.Content  = "⚠ Désactiver Smart App Control";                  $btnDisSac.Style  = $Window.FindResource("WarningButtonStyle");   $btnDisSac.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 8)
    $btnOpenDef = New-Object System.Windows.Controls.Button; $btnOpenDef.Content = "Sécurité Windows"; $btnOpenDef.Style = $Window.FindResource("PrimaryButtonStyle");   $btnOpenDef.Margin = New-Object System.Windows.Thickness(0, 0, 8, 8)
    $btnRefSec  = New-Object System.Windows.Controls.Button; $btnRefSec.Content  = "Actualiser";                             $btnRefSec.Style  = $Window.FindResource("SecondaryButtonStyle"); $btnRefSec.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 8)
    [void]$wSecBtns.Children.Add($btnAddDef); [void]$wSecBtns.Children.Add($btnRemDef); [void]$wSecBtns.Children.Add($btnDisSac); [void]$wSecBtns.Children.Add($btnOpenDef); [void]$wSecBtns.Children.Add($btnRefSec)
    [void]$spSw.Children.Add($wSecBtns)

    [void]$pnlHwCyber.Children.Add($expSec.Card)

    $btnAddDef.Add_Click({
        $ask = "CONFIRMATION EXPLICITE`n`nAjouter le dossier suivant aux exclusions Windows Defender ?`n$($script:ScriptDir)`n`nCommande : Add-MpPreference -ExclusionPath `"$($script:ScriptDir)`""
        if ([System.Windows.MessageBox]::Show($ask, "Exclusion Defender — $script:AppNom", "YesNo", "Question") -ne "Yes") { return }
        Start-AsyncTask -StatusMessage "Ajout exclusion Windows Defender..." -Arguments @{ BaseDir = $script:ScriptDir } -WorkBlock { param($BaseDir) return (Invoke-ActionAutoBackend -Action "AddDefenderExclusion" -BaseDir $BaseDir) } -OnComplete {
            param($raw); $r = $raw | Select-Object -First 1
            [System.Windows.MessageBox]::Show($r.Message, "Exclusion Defender", "OK", $(if ($r.Ok) { "Information" } else { "Warning" })) | Out-Null
            if ($script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction }
        }
    })
    $btnRemDef.Add_Click({
        $ask = "CONFIRMATION EXPLICITE`n`nRetirer le dossier suivant des exclusions Windows Defender ?`n$($script:ScriptDir)"
        if ([System.Windows.MessageBox]::Show($ask, "Retirer exclusion — $script:AppNom", "YesNo", "Question") -ne "Yes") { return }
        Start-AsyncTask -StatusMessage "Retrait exclusion Windows Defender..." -Arguments @{ BaseDir = $script:ScriptDir } -WorkBlock { param($BaseDir) return (Invoke-ActionAutoBackend -Action "RemoveDefenderExclusion" -BaseDir $BaseDir) } -OnComplete {
            param($raw); $r = $raw | Select-Object -First 1
            [System.Windows.MessageBox]::Show($r.Message, "Retirer exclusion", "OK", $(if ($r.Ok) { "Information" } else { "Warning" })) | Out-Null
            if ($script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction }
        }
    })
    $btnDisSac.Add_Click({
        $ask = "CONFIRMATION EXPLICITE — ACTION SENSIBLE`n`nDésactiver le Contrôle intelligent des applications (Smart App Control) en passant VerifiedAndReputablePolicyState à 0 ?`n`nNote : sous Windows 11, cette désactivation est définitive sans réinstallation du système et peut être bloquée si Tamper Protection est actif."
        if ([System.Windows.MessageBox]::Show($ask, "Smart App Control — $script:AppNom", "YesNo", "Warning") -ne "Yes") { return }
        Start-AsyncTask -StatusMessage "Modification registre Smart App Control..." -Arguments @{ BaseDir = $script:ScriptDir } -WorkBlock { param($BaseDir) return (Invoke-ActionAutoBackend -Action "DisableSmartAppControl" -BaseDir $BaseDir) } -OnComplete {
            param($raw); $r = $raw | Select-Object -First 1
            if ($script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction }
            if ($r.Ok -and $r.NeedsReboot) {
                $askRb = "$($r.Message)`n`nSouhaitez-vous redémarrer le PC maintenant ?"
                if ([System.Windows.MessageBox]::Show($askRb, "Redémarrage requis", "YesNo", "Question") -eq "Yes") {
                    Start-Process shutdown.exe -ArgumentList "/r /t 5"
                }
            } else {
                [System.Windows.MessageBox]::Show($r.Message, "Smart App Control", "OK", "Warning") | Out-Null
            }
        }
    })
    $btnOpenDef.Add_Click({
        try { Start-Process "windowsdefender://appbrowser"; $TxtStatusBar.Text = "Ouvert : Sécurité Windows — Contrôle des applications et du navigateur." }
        catch { Show-GuiError -Titre "Ouverture Sécurité Windows" -Message $_.Exception.Message }
    })
    $btnRefSec.Add_Click({ if ($script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction } })

    # (v9.6) Panneaux principaux ouverts librement en parallele (suppression du verrou accordeon exclusif)
    $script:Ui.OutilsAccordions = @{
        SysDisk = @($expSvcChain.Expander, $expDisk.Expander)
        Net     = @($expPorts.Expander, $expLinux.Expander)
        HwSec   = @($expHw.Expander, $expCyber.Expander, $expSec.Expander)
        Apps    = @($expWg.Expander, $expSh.Expander)
    }

    # Callback responsive decouple (v9.6) : redessine le graphe des services depuis le cache memoire au resize (0 WMI / 0 Get-Service)
    Register-ResponsiveCallback -Key "SystemToolsServiceGraph" -Action {
        param($winW, $isLarge)
        if ($null -ne $script:Ui -and $null -ne $script:Ui.ServiceDependencyCanvas) {
            Render-ServiceDependencyCanvas -GraphData $script:LastServiceChainData -WindowWidth $winW
        }
    }

    $script:Ui.SegButtons = @($bSeg0, $bSeg1, $bSeg2, $bSeg3)
    $script:Ui.SegPanels  = @($pnlSysDisk, $pnlNet, $pnlHwCyber, $pnlCon)

    $bSeg0.Add_Click({
        Set-ActiveSegment 0
        if ($null -ne $script:Ui.ServiceDependencyCanvas) {
            Render-ServiceDependencyCanvas -GraphData $script:LastServiceChainData
        }
    })
    $bSeg1.Add_Click({ Set-ActiveSegment 1 })
    $bSeg2.Add_Click({ Set-ActiveSegment 2; if ($script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction } })
    $bSeg3.Add_Click({ Set-ActiveSegment 3 })

    $script:Ui.OutilsExpSec = $expSec.Expander
    [void]$outilsRoot.Children.Add($pnlSysDisk)
    [void]$outilsRoot.Children.Add($pnlNet)
    [void]$outilsRoot.Children.Add($pnlHwCyber)
    [void]$outilsRoot.Children.Add($pnlCon)

    $script:CachedOutilsView = $outilsRoot
    $script:OutilsLoaded     = $true
    [void]$ContentHost.Children.Add($outilsRoot)
    [void](Update-DiagTrameResponsiveLayout -Force)
    Invoke-TabTransitionAnimation

    Set-ActiveSegment $safeTab
    if ($safeTab -eq 2 -and $script:Ui.RefreshSecToolAction) { & $script:Ui.RefreshSecToolAction }
    if ($openSecCard) { $expSec.Expander.IsExpanded = $true }
    # (v9.1) Services/Pare-feu charges via Diagnostic
}

function Show-ViewDrivers {
    Set-ActiveNavButton $BtnNavDrivers
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    if ($null -ne $script:CachedDriversView) {
        Update-DriversSdioVisibility
        Update-DriversHardwarePill
        [void]$ContentHost.Children.Add($script:CachedDriversView)
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    $root = New-Object System.Windows.Controls.StackPanel
    $root.Name = "DriversView"
    $script:Ui.DriversView = $root

    # En-tête épuré + barre de sous-onglets unifiée (5 catégories) + pilule matériel
    $hdrGrid = New-Object System.Windows.Controls.Grid
    $hdrGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 14)
    $hdC0 = New-Object System.Windows.Controls.ColumnDefinition; $hdC0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hdC1 = New-Object System.Windows.Controls.ColumnDefinition; $hdC1.Width = [System.Windows.GridLength]::Auto
    [void]$hdrGrid.ColumnDefinitions.Add($hdC0); [void]$hdrGrid.ColumnDefinitions.Add($hdC1)

    $hdrSp = New-Object System.Windows.Controls.StackPanel
    [void]$hdrSp.Children.Add((New-AppleText -Text "Système & Pilotes — Gestionnaire SDIO" -Size 22 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$hdrSp.Children.Add((New-AppleText -Text "Détection silencieuse des pilotes essentiels avec contrôle anti-BSOD" -Size 12.5 -ColorKey "TextSecondaryBrush" -Margin "0,3,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($hdrSp, 0); [void]$hdrGrid.Children.Add($hdrSp)

    $hwPill = New-Object System.Windows.Controls.Border
    $hwPill.Name                = "DriversHwPill"
    $hwPill.CornerRadius        = New-Object System.Windows.CornerRadius(12)
    $hwPill.Padding             = New-Object System.Windows.Thickness(10, 4, 10, 4)
    $hwPill.BorderThickness     = New-Object System.Windows.Thickness(1)
    $hwPill.VerticalAlignment   = "Center"
    $hwPill.HorizontalAlignment = "Right"
    $hwPill.UseLayoutRounding   = $true
    $hwPill.SnapsToDevicePixels = $true
    $hwPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $hwPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $tbHw = New-AppleText -Text (Get-DriversHardwarePillText) -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $script:Ui.TxtDriversHwBadge = $tbHw
    $hwPill.Child = $tbHw
    $script:Ui.DriversHwPill = $hwPill
    [System.Windows.Controls.Grid]::SetColumn($hwPill, 1); [void]$hdrGrid.Children.Add($hwPill)
    [void]$root.Children.Add($hdrGrid)

    # Barre 5 sous-onglets identique a Show-ViewOutilsAvances (Pilotes actif)
    $drvSegBorder = New-Object System.Windows.Controls.Border
    $drvSegBorder.Name                = "DriversSubTabsBar"
    $drvSegBorder.UseLayoutRounding   = $true
    $drvSegBorder.SnapsToDevicePixels = $true
    $drvSegBorder.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $drvSegBorder.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $drvSegBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $drvSegBorder.CornerRadius    = New-Object System.Windows.CornerRadius(11)
    $drvSegBorder.Padding         = New-Object System.Windows.Thickness(4)
    $drvSegBorder.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 16)
    $drvSegGrid = New-Object System.Windows.Controls.Grid
    for ($i = 0; $i -lt 5; $i++) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); [void]$drvSegGrid.ColumnDefinitions.Add($c) }
    $dSeg0 = New-Object System.Windows.Controls.Button; $dSeg0.Content = "Pilotes (SDIO)";      $dSeg0.Style = $Window.FindResource("SegmentedButtonStyle"); $dSeg0.FontSize = 12; $dSeg0.FontWeight = "SemiBold"; $dSeg0.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); $dSeg0.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "SegActiveBgBrush"); $dSeg0.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush"); [System.Windows.Controls.Grid]::SetColumn($dSeg0, 0)
    $dSeg1 = New-Object System.Windows.Controls.Button; $dSeg1.Content = "Disque & Services";   $dSeg1.Style = $Window.FindResource("SegmentedButtonStyle"); $dSeg1.FontSize = 12; $dSeg1.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); $dSeg1.Add_Click({ Show-ViewOutilsAvances -InitialTab 0 }); [System.Windows.Controls.Grid]::SetColumn($dSeg1, 1)
    $dSeg2 = New-Object System.Windows.Controls.Button; $dSeg2.Content = "Ports TCP & SSH";     $dSeg2.Style = $Window.FindResource("SegmentedButtonStyle"); $dSeg2.FontSize = 12; $dSeg2.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); $dSeg2.Add_Click({ Show-ViewOutilsAvances -InitialTab 1 }); [System.Windows.Controls.Grid]::SetColumn($dSeg2, 2)
    $dSeg3 = New-Object System.Windows.Controls.Button; $dSeg3.Content = "Matériel & Sécurité"; $dSeg3.Style = $Window.FindResource("SegmentedButtonStyle"); $dSeg3.FontSize = 12; $dSeg3.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); $dSeg3.Add_Click({ Show-ViewOutilsAvances -InitialTab 2 }); [System.Windows.Controls.Grid]::SetColumn($dSeg3, 3)
    $dSeg4 = New-Object System.Windows.Controls.Button; $dSeg4.Content = "Apps & Consoles";     $dSeg4.Style = $Window.FindResource("SegmentedButtonStyle"); $dSeg4.FontSize = 12; $dSeg4.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); $dSeg4.Add_Click({ Show-ViewOutilsAvances -InitialTab 3 }); [System.Windows.Controls.Grid]::SetColumn($dSeg4, 4)
    [void]$drvSegGrid.Children.Add($dSeg0); [void]$drvSegGrid.Children.Add($dSeg1); [void]$drvSegGrid.Children.Add($dSeg2); [void]$drvSegGrid.Children.Add($dSeg3); [void]$drvSegGrid.Children.Add($dSeg4)
    $drvSegBorder.Child = $drvSegGrid
    [void]$root.Children.Add($drvSegBorder)

    # Carte d'actions + filtres en pilules
    $topCard = New-UiCard -Margin "0,0,0,14"
    $topSp   = New-Object System.Windows.Controls.StackPanel

    $btnRow = New-Object System.Windows.Controls.WrapPanel
    $btnRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12)

    $btnScan = New-Object System.Windows.Controls.Button
    $btnScan.Name       = "BtnDriversScan"
    $btnScan.Style      = $Window.FindResource("PrimaryButtonStyle")
    $btnScan.Height     = 38
    $btnScan.Padding    = New-Object System.Windows.Thickness(18, 0, 18, 0)
    $btnScan.Margin     = New-Object System.Windows.Thickness(0, 0, 10, 6)
    $btnScan.Content    = "Analyser les pilotes"
    $btnScan.Add_Click({ Invoke-DriversScan })
    $script:Ui.BtnDriversScan = $btnScan
    [void]$btnRow.Children.Add($btnScan)

    $btnInst = New-Object System.Windows.Controls.Button
    $btnInst.Name       = "BtnDriversInstall"
    $btnInst.Style      = $Window.FindResource("SuccessButtonStyle")
    $btnInst.Height     = 38
    $btnInst.Padding    = New-Object System.Windows.Thickness(18, 0, 18, 0)
    $btnInst.Margin     = New-Object System.Windows.Thickness(0, 0, 10, 6)
    $btnInst.Content    = "Installer la sélection"
    $btnInst.ToolTip    = "Crée automatiquement un Point de restauration avant l'installation"
    $btnInst.IsEnabled  = $false
    $btnInst.Add_Click({ Invoke-DriversInstall })
    $script:Ui.BtnDriversInstall = $btnInst
    [void]$btnRow.Children.Add($btnInst)

    $btnCancelInst = New-Object System.Windows.Controls.Button
    $btnCancelInst.Name       = "BtnDriversCancelInstall"
    $btnCancelInst.Style      = $Window.FindResource("DangerButtonStyle")
    $btnCancelInst.Height     = 38
    $btnCancelInst.Padding    = New-Object System.Windows.Thickness(14, 0, 14, 0)
    $btnCancelInst.Margin     = New-Object System.Windows.Thickness(0, 0, 10, 6)
    $btnCancelInst.Content    = "Annuler"
    $btnCancelInst.IsEnabled  = $false
    $btnCancelInst.Visibility = "Collapsed"
    $btnCancelInst.Add_Click({
        if ($script:DriversInstallJob -and $script:DriversInstallJob.ProgressState) {
            $script:DriversInstallJob.ProgressState["Cancel"] = $true
            $script:DriversInstallJob.ProgressState["Label"]  = "Annulation en cours (arrêt SDIO/drvinst)..."
        }
        if ($script:Ui.BtnDriversCancelInstall) {
            $script:Ui.BtnDriversCancelInstall.IsEnabled = $false
            $script:Ui.BtnDriversCancelInstall.Content   = "Annulation..."
        }
        $TxtStatusBar.Text = "Pilotes : annulation demandée — arrêt propre de SDIO/drvinst..."
    })
    $script:Ui.BtnDriversCancelInstall = $btnCancelInst
    [void]$btnRow.Children.Add($btnCancelInst)

    $btnDlSdio = New-Object System.Windows.Controls.Button
    $btnDlSdio.Name    = "BtnDriversDownloadSdio"
    $btnDlSdio.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnDlSdio.Height  = 38
    $btnDlSdio.Padding = New-Object System.Windows.Thickness(14, 0, 14, 0)
    $btnDlSdio.Margin  = New-Object System.Windows.Thickness(0, 0, 10, 6)
    $btnDlSdio.Content = "Télécharger SDIO"
    $btnDlSdio.Add_Click({ Invoke-DownloadSdioPortable })
    $script:Ui.BtnDriversDownloadSdio = $btnDlSdio
    [void]$btnRow.Children.Add($btnDlSdio)

    $btnDrvAiAssist = New-Object System.Windows.Controls.Button
    $btnDrvAiAssist.Name    = "BtnDriversAiAssist"
    $btnDrvAiAssist.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnDrvAiAssist.Height  = 38
    $btnDrvAiAssist.Padding = New-Object System.Windows.Thickness(12, 0, 12, 0)
    $btnDrvAiAssist.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $btnDrvAiAssist.Content = "Analyser (IA)"
    $btnDrvAiAssist.ToolTip = "Analyse les pilotes et défauts PnP détectés et propose une commande de vérification/réparation sécurisée"
    $btnDrvAiAssist.Add_Click({
        param($s, $e)
        Invoke-DiagTrameAiAssistAsync -Scope "Drivers" -TargetPanel $script:Ui.DriversAiAssistHost -TriggerButton $s
    })
    $script:Ui.BtnDriversAiAssist = $btnDrvAiAssist
    [void]$btnRow.Children.Add($btnDrvAiAssist)
    [void]$topSp.Children.Add($btnRow)

    $script:Ui.DriversAiAssistHost = New-Object System.Windows.Controls.StackPanel
    [void]$topSp.Children.Add($script:Ui.DriversAiAssistHost)

    # Filtre rapide en pilules : Essentiels uniquement / Tous + pastille unique SDIO
    $filterGrid = New-Object System.Windows.Controls.Grid
    $fc0 = New-Object System.Windows.Controls.ColumnDefinition; $fc0.Width = [System.Windows.GridLength]::Auto
    $fc1 = New-Object System.Windows.Controls.ColumnDefinition; $fc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    [void]$filterGrid.ColumnDefinitions.Add($fc0); [void]$filterGrid.ColumnDefinitions.Add($fc1)

    $pillBox = New-Object System.Windows.Controls.Border
    $pillBox.CornerRadius = New-Object System.Windows.CornerRadius(9)
    $pillBox.Padding      = New-Object System.Windows.Thickness(3)
    $pillBox.BorderThickness = New-Object System.Windows.Thickness(1)
    $pillBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $pillBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $pillSp = New-Object System.Windows.Controls.StackPanel; $pillSp.Orientation = "Horizontal"

    $bEss = New-Object System.Windows.Controls.Button
    $bEss.Name = "BtnDriversFilterEss"; $bEss.Content = "Essentiels uniquement"
    $bEss.ToolTip = "Stockage/NVMe, Réseau, Chipset, GPU (hors composants logiciels SWC\)"
    $bEss.Style = $Window.FindResource("SegmentedButtonStyle"); $bEss.FontSize = 11.5; $bEss.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5)
    $bEss.Add_Click({ Set-DriversFilterMode -Mode "Essentials" })
    $script:Ui.BtnDriversFilterEss = $bEss
    [void]$pillSp.Children.Add($bEss)

    $bAll = New-Object System.Windows.Controls.Button
    $bAll.Name = "BtnDriversFilterAll"; $bAll.Content = "Tous"
    $bAll.Style = $Window.FindResource("SegmentedButtonStyle"); $bAll.FontSize = 11.5; $bAll.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5)
    $bAll.Add_Click({ Set-DriversFilterMode -Mode "All" })
    $script:Ui.BtnDriversFilterAll = $bAll
    [void]$pillSp.Children.Add($bAll)
    $pillBox.Child = $pillSp
    [System.Windows.Controls.Grid]::SetColumn($pillBox, 0); [void]$filterGrid.Children.Add($pillBox)

    $sdioPill = New-Object System.Windows.Controls.Border
    $sdioPill.Name                = "DriversSdioPill"
    $sdioPill.CornerRadius        = New-Object System.Windows.CornerRadius(12)
    $sdioPill.Padding             = New-Object System.Windows.Thickness(10, 4, 10, 4)
    $sdioPill.BorderThickness     = New-Object System.Windows.Thickness(1)
    $sdioPill.HorizontalAlignment = "Right"
    $sdioPill.VerticalAlignment   = "Center"
    $sdioPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $sdioPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $tbEng = New-AppleText -Text "● SDIO : Non installé" -Size 11.5 -Weight "SemiBold" -ColorKey "OrangeBrush"
    $script:Ui.TxtDriversEngineBadge = $tbEng
    $sdioPill.Child = $tbEng
    $script:Ui.DriversSdioPill = $sdioPill
    [System.Windows.Controls.Grid]::SetColumn($sdioPill, 1); [void]$filterGrid.Children.Add($sdioPill)
    [void]$topSp.Children.Add($filterGrid)

    $topCard.Child = $topSp
    [void]$root.Children.Add($topCard)

    # Barre de progression moderne (Collapsed au repos et en cas d'erreur)
    $progCard = New-UiCard -Margin "0,0,0,14" -BgKey "CardSubtleBgBrush"
    $progCard.Name       = "DriversProgressCard"
    $progCard.Visibility = "Collapsed"
    $progSp = New-Object System.Windows.Controls.StackPanel
    $progTop = New-Object System.Windows.Controls.Grid; $progTop.Margin = New-Object System.Windows.Thickness(0, 0, 0, 7)
    $pt0 = New-Object System.Windows.Controls.ColumnDefinition; $pt0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $pt1 = New-Object System.Windows.Controls.ColumnDefinition; $pt1.Width = [System.Windows.GridLength]::Auto
    [void]$progTop.ColumnDefinitions.Add($pt0); [void]$progTop.ColumnDefinitions.Add($pt1)
    $tbPMsg = New-AppleText -Text "Analyse en cours..." -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $script:Ui.TxtDriversProgMsg = $tbPMsg
    [System.Windows.Controls.Grid]::SetColumn($tbPMsg, 0); [void]$progTop.Children.Add($tbPMsg)
    $tbPPct = New-AppleText -Text "0 %" -Size 12 -Weight "Bold" -ColorKey "AccentBrush"
    $script:Ui.TxtDriversProgPct = $tbPPct
    [System.Windows.Controls.Grid]::SetColumn($tbPPct, 1); [void]$progTop.Children.Add($tbPPct)
    [void]$progSp.Children.Add($progTop)

    $pbWrap = New-Object System.Windows.Controls.Border
    $pbWrap.Height = 8; $pbWrap.CornerRadius = New-Object System.Windows.CornerRadius(4); $pbWrap.ClipToBounds = $true
    $pbWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")
    $pb = New-Object System.Windows.Controls.ProgressBar
    $pb.Height = 8; $pb.Minimum = 0; $pb.Maximum = 100; $pb.Value = 0; $pb.BorderThickness = New-Object System.Windows.Thickness(0)
    $pb.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "BorderBrush")
    $pb.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
    $script:Ui.PbDrivers = $pb
    $pbWrap.Child = $pb
    [void]$progSp.Children.Add($pbWrap)
    $progCard.Child = $progSp
    $script:Ui.DriversProgressCard = $progCard
    [void]$root.Children.Add($progCard)

    # Bandeau d'erreur explicite (Collapsed par défaut, affiché en cas d'échec SDIO/analyse)
    $errCard = New-Object System.Windows.Controls.Border
    $errCard.Name            = "DriversErrorCard"
    $errCard.Visibility      = "Collapsed"
    $errCard.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $errCard.BorderThickness = New-Object System.Windows.Thickness(1)
    $errCard.Padding         = New-Object System.Windows.Thickness(12, 9, 10, 9)
    $errCard.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 14)
    $errCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $errCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "RedBrush")
    $errGrid = New-Object System.Windows.Controls.Grid
    $ec0 = New-Object System.Windows.Controls.ColumnDefinition; $ec0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ec1 = New-Object System.Windows.Controls.ColumnDefinition; $ec1.Width = [System.Windows.GridLength]::Auto
    [void]$errGrid.ColumnDefinitions.Add($ec0); [void]$errGrid.ColumnDefinitions.Add($ec1)
    $tbErr = New-AppleText -Text "" -Size 12 -Weight "SemiBold" -ColorKey "RedBrush"
    $tbErr.TextWrapping = "Wrap"
    $tbErr.VerticalAlignment = "Center"
    $script:Ui.TxtDriversErrorMsg = $tbErr
    [System.Windows.Controls.Grid]::SetColumn($tbErr, 0); [void]$errGrid.Children.Add($tbErr)
    $btnErrClose = New-Object System.Windows.Controls.Button
    $btnErrClose.Content    = "×"
    $btnErrClose.Style      = $Window.FindResource("SegmentedButtonStyle")
    $btnErrClose.FontSize   = 13
    $btnErrClose.FontWeight = "Bold"
    $btnErrClose.Padding    = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $btnErrClose.Margin     = New-Object System.Windows.Thickness(10, 0, 0, 0)
    $btnErrClose.VerticalAlignment = "Center"
    $btnErrClose.Add_Click({ Set-DriversErrorBanner "" })
    [System.Windows.Controls.Grid]::SetColumn($btnErrClose, 1); [void]$errGrid.Children.Add($btnErrClose)
    $errCard.Child = $errGrid
    $script:Ui.DriversErrorCard = $errCard
    [void]$root.Children.Add($errCard)

    # Carte tableau/liste moderne virtualisée
    $listCard = New-UiCard -Margin "0,0,0,14"
    $listSp   = New-Object System.Windows.Controls.StackPanel

    $tbCount = New-AppleText -Text "Prêt — cliquez sur « Analyser les pilotes » pour détecter les pilotes essentiels (anti-BSOD)." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,8"
    $script:Ui.TxtDriversCountLine = $tbCount
    [void]$listSp.Children.Add($tbCount)

    # En-têtes de colonnes
    $colHdr = New-Object System.Windows.Controls.Grid
    $colHdr.Margin = New-Object System.Windows.Thickness(12, 0, 16, 6)
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(30)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = New-Object System.Windows.GridLength(2.2, [System.Windows.GridUnitType]::Star)
    $hc2 = New-Object System.Windows.Controls.ColumnDefinition; $hc2.Width = New-Object System.Windows.GridLength(1.6, [System.Windows.GridUnitType]::Star)
    $hc3 = New-Object System.Windows.Controls.ColumnDefinition; $hc3.Width = New-Object System.Windows.GridLength(2.1, [System.Windows.GridUnitType]::Star)
    [void]$colHdr.ColumnDefinitions.Add($hc0); [void]$colHdr.ColumnDefinitions.Add($hc1); [void]$colHdr.ColumnDefinitions.Add($hc2); [void]$colHdr.ColumnDefinitions.Add($hc3)
    $h1 = New-AppleText -Text "PÉRIPHÉRIQUE & FAMILLE" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $h2 = New-AppleText -Text "VERSION ACTUELLE → NOUVELLE" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $h3 = New-AppleText -Text "CONTRÔLE ANTI-BSOD" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    [System.Windows.Controls.Grid]::SetColumn($h1, 1); [void]$colHdr.Children.Add($h1)
    [System.Windows.Controls.Grid]::SetColumn($h2, 2); [void]$colHdr.Children.Add($h2)
    [System.Windows.Controls.Grid]::SetColumn($h3, 3); [void]$colHdr.Children.Add($h3)
    [void]$listSp.Children.Add($colHdr)

    $lb = New-Object System.Windows.Controls.ListBox
    $lb.Name            = "LstDriversResults"
    $lb.BorderThickness = New-Object System.Windows.Thickness(0)
    $lb.Background      = [System.Windows.Media.Brushes]::Transparent
    $lb.MaxHeight       = 500
    $lb.HorizontalContentAlignment = "Stretch"
    [System.Windows.Controls.VirtualizingStackPanel]::SetIsVirtualizing($lb, $true)
    [System.Windows.Controls.VirtualizingStackPanel]::SetVirtualizationMode($lb, [System.Windows.Controls.VirtualizationMode]::Recycling)
    [System.Windows.Controls.ScrollViewer]::SetCanContentScroll($lb, $true)
    [System.Windows.Controls.ScrollViewer]::SetHorizontalScrollBarVisibility($lb, [System.Windows.Controls.ScrollBarVisibility]::Disabled)
    [System.Windows.Controls.ScrollViewer]::SetVerticalScrollBarVisibility($lb, [System.Windows.Controls.ScrollBarVisibility]::Auto)
    $drvItemStyle = New-Object System.Windows.Style([System.Windows.Controls.ListBoxItem])
    [void]$drvItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::PaddingProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$drvItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BackgroundProperty, [System.Windows.Media.Brushes]::Transparent)))
    [void]$drvItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BorderThicknessProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$drvItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::HorizontalContentAlignmentProperty, [System.Windows.HorizontalAlignment]::Stretch)))
    $drvTpl = [System.Windows.Markup.XamlReader]::Parse('<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ListBoxItem"><ContentPresenter/></ControlTemplate>')
    [void]$drvItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::TemplateProperty, $drvTpl)))
    $lb.ItemContainerStyle = $drvItemStyle
    $script:Ui.LstDriversResults = $lb
    [void]$listSp.Children.Add($lb)

    $listCard.Child = $listSp
    [void]$root.Children.Add($listCard)

    $script:CachedDriversView = $root
    $script:DriversLoaded     = $true
    [void]$ContentHost.Children.Add($root)
    [void](Update-DiagTrameResponsiveLayout -Force)
    Invoke-TabTransitionAnimation

    Update-DriversSdioVisibility
    Set-DriversFilterMode -Mode "Essentials"
}
