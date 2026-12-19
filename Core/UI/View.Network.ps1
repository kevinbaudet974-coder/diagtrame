# Module UI : View.Network.ps1 — Extrait automatiquement par AST

function Show-ViewNetworkMap {
    Import-DiagTrameModules -Names @("NetworkScan", "Topo3D", "Audit", "AI")
    Set-ActiveNavButton $BtnNavNetwork
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    if ($null -ne $script:CachedNetworkMapView) {
        [void]$ContentHost.Children.Add($script:CachedNetworkMapView)
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    $netRoot = New-Object System.Windows.Controls.StackPanel
    $netRoot.Name = "NetworkMapView"
    $script:Ui.NetworkMapView = $netRoot
    $script:NetMapZoomLevel   = 1.0

    # En-tête : Titre à gauche | Pilule Zoom (- | 100% | +) + Compteur d'hôtes actifs à droite
    $hdrGrid = New-Object System.Windows.Controls.Grid
    $hdrGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
    [void]$hdrGrid.ColumnDefinitions.Add($hc0); [void]$hdrGrid.ColumnDefinitions.Add($hc1)

    $spH = New-Object System.Windows.Controls.StackPanel
    [void]$spH.Children.Add((New-AppleText -Text "Réseau" -Size 22 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spH.Children.Add((New-AppleText -Text "Cartographie visuelle, continuité 5 maillons et diagnostic réseau" -Size 12.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($spH, 0); [void]$hdrGrid.Children.Add($spH)

    $spHdrRight = New-Object System.Windows.Controls.StackPanel
    $spHdrRight.Orientation = "Horizontal"; $spHdrRight.VerticalAlignment = "Center"

    # Pilule compacte de zoom : - | 100% | +
    $zoomPill = New-Object System.Windows.Controls.Border
    $zoomPill.Name            = "NetZoomPill"
    $zoomPill.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $zoomPill.BorderThickness = New-Object System.Windows.Thickness(1)
    $zoomPill.Padding         = New-Object System.Windows.Thickness(4, 2, 4, 2)
    $zoomPill.Margin          = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $zoomPill.VerticalAlignment = "Center"
    $zoomPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
    $zoomPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $script:Ui.NetZoomPill = $zoomPill

    $spZoom = New-Object System.Windows.Controls.StackPanel
    $spZoom.Orientation = "Horizontal"; $spZoom.VerticalAlignment = "Center"

    $btnZOut = New-Object System.Windows.Controls.Button
    $btnZOut.Name = "BtnNetZoomOut"; $btnZOut.Content = "−"
    $btnZOut.Style = $Window.FindResource("FlatToolbarButtonStyle")
    $btnZOut.FontSize = 13; $btnZOut.FontWeight = "Bold"; $btnZOut.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $btnZOut.ToolTip = "Dézoomer (Ctrl + Molette bas)"
    $btnZOut.Add_Click({ Set-NetworkMapZoom -Factor ($script:NetMapZoomLevel - 0.15) })
    $script:Ui.BtnNetZoomOut = $btnZOut

    $zDiv1 = New-Object System.Windows.Controls.Border; $zDiv1.Width = 1; $zDiv1.Height = 14; $zDiv1.Margin = New-Object System.Windows.Thickness(2, 0, 2, 0)
    $zDiv1.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")

    $btnZReset = New-Object System.Windows.Controls.Button
    $btnZReset.Name = "BtnNetZoomReset"; $btnZReset.Content = "100%"
    $btnZReset.Style = $Window.FindResource("FlatToolbarButtonStyle")
    $btnZReset.FontSize = 11.5; $btnZReset.FontWeight = "SemiBold"; $btnZReset.MinWidth = 46; $btnZReset.Padding = New-Object System.Windows.Thickness(6, 2, 6, 2)
    $btnZReset.ToolTip = "Réinitialiser le zoom à 100 %"
    $btnZReset.Add_Click({ Set-NetworkMapZoom -Factor 1.0 })
    $script:Ui.BtnNetZoomReset = $btnZReset

    $zDiv2 = New-Object System.Windows.Controls.Border; $zDiv2.Width = 1; $zDiv2.Height = 14; $zDiv2.Margin = New-Object System.Windows.Thickness(2, 0, 2, 0)
    $zDiv2.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")

    $btnZIn = New-Object System.Windows.Controls.Button
    $btnZIn.Name = "BtnNetZoomIn"; $btnZIn.Content = "+"
    $btnZIn.Style = $Window.FindResource("FlatToolbarButtonStyle")
    $btnZIn.FontSize = 13; $btnZIn.FontWeight = "Bold"; $btnZIn.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $btnZIn.ToolTip = "Zoomer (Ctrl + Molette haut)"
    $btnZIn.Add_Click({ Set-NetworkMapZoom -Factor ($script:NetMapZoomLevel + 0.15) })
    $script:Ui.BtnNetZoomIn = $btnZIn

    [void]$spZoom.Children.Add($btnZOut)
    [void]$spZoom.Children.Add($zDiv1)
    [void]$spZoom.Children.Add($btnZReset)
    [void]$spZoom.Children.Add($zDiv2)
    [void]$spZoom.Children.Add($btnZIn)
    $zoomPill.Child = $spZoom
    [void]$spHdrRight.Children.Add($zoomPill)

    $cntPill = New-Object System.Windows.Controls.Border
    $cntPill.Name = "NetHostCountPill"
    $script:Ui.NetHostCountPill = $cntPill
    $cntPill.CornerRadius = New-Object System.Windows.CornerRadius(10)
    $cntPill.BorderThickness = New-Object System.Windows.Thickness(1)
    $cntPill.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6)
    $cntPill.VerticalAlignment = "Center"
    $cntPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
    $cntPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $txtCount = New-AppleText -Text "0 hôte actif" -Size 12 -Weight "SemiBold" -ColorKey "AccentBrush"
    $txtCount.Name = "TxtNetHostCount"
    $script:Ui.TxtNetHostCount = $txtCount
    $cntPill.Child = $txtCount
    [void]$spHdrRight.Children.Add($cntPill)

    [System.Windows.Controls.Grid]::SetColumn($spHdrRight, 1); [void]$hdrGrid.Children.Add($spHdrRight)
    [void]$netRoot.Children.Add($hdrGrid)

    # Barre de vues segmentée en tête de NetworkMapView : Topologie LAN | Continuité | Radar | Active Directory
    $netSegBar = New-Object System.Windows.Controls.Border
    $netSegBar.Name            = "NetViewSwitchBar"
    $netSegBar.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $netSegBar.BorderThickness = New-Object System.Windows.Thickness(1)
    $netSegBar.Padding         = New-Object System.Windows.Thickness(4)
    $netSegBar.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $netSegBar.HorizontalAlignment = "Left"
    $netSegBar.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $netSegBar.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

    $spTabs = New-Object System.Windows.Controls.StackPanel
    $spTabs.Orientation = "Horizontal"

    $mkNetTab = {
        param([string]$CtrlName, [string]$Label, [string]$ViewKey)
        $b = New-Object System.Windows.Controls.Button
        $b.Name    = $CtrlName
        $b.Content = $Label
        $b.Style   = $Window.FindResource("SegmentedButtonStyle")
        $b.FontSize = 12
        $b.Padding = New-Object System.Windows.Thickness(14, 5, 14, 5)
        $b.Tag     = $ViewKey
        $b.Add_Click({ param($s,$e) Set-NetworkSubView -ViewName ([string]$s.Tag) })
        return $b
    }

    $bTabTopo   = & $mkNetTab "BtnNetTabTopo"   "Topologie LAN"    "Topologie"
    $bTabCont   = & $mkNetTab "BtnNetTabCont"   "Continuité"       "Continuite"
    $bTabRadar  = & $mkNetTab "BtnNetTabRadar"  "Radar"            "Radar"
    $bTabConfig = & $mkNetTab "BtnNetTabConfig" "Configuration"    "Configuration"
    $script:Ui.BtnNetTabTopo   = $bTabTopo
    $script:Ui.BtnNetTabCont   = $bTabCont
    $script:Ui.BtnNetTabRadar  = $bTabRadar
    $script:Ui.BtnNetTabConfig = $bTabConfig

    [void]$spTabs.Children.Add($bTabTopo)
    [void]$spTabs.Children.Add($bTabCont)
    [void]$spTabs.Children.Add($bTabRadar)
    [void]$spTabs.Children.Add($bTabConfig)
    $netSegBar.Child = $spTabs
    [void]$netRoot.Children.Add($netSegBar)

    # ==========================================================================
    # SOUS-VUE 1 : TOPOLOGIE LAN (VISIBLE PAR DEFAUT)
    # ==========================================================================
    $topoPanel = New-Object System.Windows.Controls.StackPanel
    $topoPanel.Name = "NetworkTopologyPanel"
    $script:Ui.NetworkTopologyPanel = $topoPanel

    # Barre de contrôle : Sélecteur de sous-réseau + Bouton primaire Scanner le réseau
    $ctrlCard = New-UiCard -Margin "0,0,0,12"
    $ctrlCard.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $gCtrl = New-Object System.Windows.Controls.Grid
    $cc0 = New-Object System.Windows.Controls.ColumnDefinition; $cc0.Width = [System.Windows.GridLength]::Auto
    $cc1 = New-Object System.Windows.Controls.ColumnDefinition; $cc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $cc2 = New-Object System.Windows.Controls.ColumnDefinition; $cc2.Width = [System.Windows.GridLength]::Auto
    [void]$gCtrl.ColumnDefinitions.Add($cc0); [void]$gCtrl.ColumnDefinitions.Add($cc1); [void]$gCtrl.ColumnDefinitions.Add($cc2)

    $lblSub = New-AppleText -Text "Sous-réseau :" -Size 12.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,10,0"
    $lblSub.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblSub, 0); [void]$gCtrl.Children.Add($lblSub)

    $cmbSub = New-Object System.Windows.Controls.ComboBox
    $cmbSub.Name = "CmbNetworkSubnet"
    $cmbSub.Height = 34; $cmbSub.FontSize = 12.5; $cmbSub.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
    $cmbSub.DisplayMemberPath = "Label"
    $subnets = @(Get-LocalSubnetsBackend)
    foreach ($sn in $subnets) { [void]$cmbSub.Items.Add($sn) }
    if ($cmbSub.Items.Count -gt 0) { $cmbSub.SelectedIndex = 0 }
    $script:Ui.CmbNetworkSubnet = $cmbSub
    [System.Windows.Controls.Grid]::SetColumn($cmbSub, 1); [void]$gCtrl.Children.Add($cmbSub)

    $btnScan = New-Object System.Windows.Controls.Button
    $btnScan.Name    = "BtnScanNetwork"
    $btnScan.Content = "Scanner le réseau"
    $btnScan.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnScan.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $btnScan.FontSize = 12.5
    $btnScan.Add_Click({ Invoke-NetworkTopologyScan })
    $script:Ui.BtnScanNetwork = $btnScan
    [System.Windows.Controls.Grid]::SetColumn($btnScan, 2); [void]$gCtrl.Children.Add($btnScan)

    $ctrlCard.Child = $gCtrl
    [void]$topoPanel.Children.Add($ctrlCard)

    # Zone centrale : ScrollViewer (Auto/Auto) + NetworkTopologyCanvas muni d'un ScaleTransform (0.6 à 1.8) + Ctrl+Molette
    $mapCard = New-UiCard -Margin "0,0,0,12"
    $mapCard.Padding      = New-Object System.Windows.Thickness(4)
    $mapCard.MinHeight    = 300
    $mapCard.MaxHeight    = 468
    $mapCard.ClipToBounds = $true
    $mapCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $script:Ui.NetworkMapCard = $mapCard

    $svMap = New-Object System.Windows.Controls.ScrollViewer
    $svMap.Name = "NetMapScrollViewer"
    $svMap.HorizontalScrollBarVisibility = "Auto"
    $svMap.VerticalScrollBarVisibility   = "Auto"
    $svMap.Background = [System.Windows.Media.Brushes]::Transparent
    $script:Ui.NetMapScrollViewer = $svMap

    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.Name                = "NetworkTopologyCanvas"
    $canvas.Background          = [System.Windows.Media.Brushes]::Transparent
    $canvas.HorizontalAlignment = "Center"
    $canvas.VerticalAlignment   = "Top"

    $scaleTx = New-Object System.Windows.Media.ScaleTransform(1.0, 1.0)
    $canvas.LayoutTransform          = $scaleTx
    $script:Ui.NetMapScaleTransform  = $scaleTx
    $script:Ui.NetworkTopologyCanvas = $canvas

    $svMap.Add_PreviewMouseWheel({
        param($s, $e)
        if (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0) {
            $step = if ($e.Delta -gt 0) { 0.1 } else { -0.1 }
            Set-NetworkMapZoom -Factor ($script:NetMapZoomLevel + $step)
            $e.Handled = $true
        }
    })

    $svMap.Content = $canvas
    $mapCard.Child = $svMap
    [void]$topoPanel.Children.Add($mapCard)

    # Barre de détails en bas (Collapsed tant qu'aucun nœud n'est cliqué)
    $detBar = New-UiCard -Margin "0,0,0,12"
    $detBar.Name       = "NetNodeDetailsBar"
    $detBar.Padding    = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $detBar.Visibility = "Collapsed"
    $script:Ui.NetNodeDetailsBar = $detBar

    $gDet = New-Object System.Windows.Controls.Grid
    $dc0 = New-Object System.Windows.Controls.ColumnDefinition; $dc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $dc1 = New-Object System.Windows.Controls.ColumnDefinition; $dc1.Width = [System.Windows.GridLength]::Auto
    [void]$gDet.ColumnDefinitions.Add($dc0); [void]$gDet.ColumnDefinitions.Add($dc1)

    $spDetL = New-Object System.Windows.Controls.StackPanel; $spDetL.VerticalAlignment = "Center"; $spDetL.Margin = New-Object System.Windows.Thickness(0, 0, 14, 0)
    $tDetTitle = New-AppleText -Text "Équipement sélectionné" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $tDetIpMac = New-AppleText -Text "" -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,3,0,2" -Mono
    $tDetPorts = New-AppleText -Text "" -Size 11.5 -ColorKey "AccentBrush" -Mono
    $script:Ui.TxtNetDetTitle = $tDetTitle
    $script:Ui.TxtNetDetIpMac = $tDetIpMac
    $script:Ui.TxtNetDetPorts = $tDetPorts
    [void]$spDetL.Children.Add($tDetTitle); [void]$spDetL.Children.Add($tDetIpMac); [void]$spDetL.Children.Add($tDetPorts)
    [System.Windows.Controls.Grid]::SetColumn($spDetL, 0); [void]$gDet.Children.Add($spDetL)

    $spDetR = New-Object System.Windows.Controls.StackPanel; $spDetR.Orientation = "Horizontal"; $spDetR.VerticalAlignment = "Center"

    $btnWeb = New-Object System.Windows.Controls.Button
    $btnWeb.Name = "BtnNetActionWeb"; $btnWeb.Content = "Web (HTTP/S)"
    $btnWeb.Style = $Window.FindResource("SecondaryButtonStyle"); $btnWeb.FontSize = 11.5; $btnWeb.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $btnWeb.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnWeb.Add_Click({ param($s,$e) if ($s.Tag -and (Test-DiagTrameHttpUrl -Url ([string]$s.Tag))) { try { Start-Process ([string]$s.Tag) } catch {} } elseif ($s.Tag) { $TxtStatusBar.Text = "URL refusée (http/https uniquement)." } })
    $script:Ui.BtnNetActionWeb = $btnWeb

    $btnSsh = New-Object System.Windows.Controls.Button
    $btnSsh.Name = "BtnNetActionSsh"; $btnSsh.Content = "SSH"
    $btnSsh.Style = $Window.FindResource("SecondaryButtonStyle"); $btnSsh.FontSize = 11.5; $btnSsh.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $btnSsh.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnSsh.Add_Click({ param($s,$e) if ($s.Tag -and (Test-DiagTrameHostTarget -Target ([string]$s.Tag))) { try { Start-Process "cmd.exe" -ArgumentList "/k ssh $(([string]$s.Tag).Trim())" } catch {} } elseif ($s.Tag) { $TxtStatusBar.Text = "Cible SSH refusée (IP/nom d'hôte invalide)." } })
    $script:Ui.BtnNetActionSsh = $btnSsh

    $btnRdp = New-Object System.Windows.Controls.Button
    $btnRdp.Name = "BtnNetActionRdp"; $btnRdp.Content = "RDP"
    $btnRdp.Style = $Window.FindResource("SecondaryButtonStyle"); $btnRdp.FontSize = 11.5; $btnRdp.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $btnRdp.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnRdp.Add_Click({ param($s,$e) if ($s.Tag -and (Test-DiagTrameHostTarget -Target ([string]$s.Tag))) { try { Start-Process "mstsc.exe" -ArgumentList "/v:$(([string]$s.Tag).Trim())" } catch {} } elseif ($s.Tag) { $TxtStatusBar.Text = "Cible RDP refusée (IP/nom d'hôte invalide)." } })
    $script:Ui.BtnNetActionRdp = $btnRdp

    $btnSmb = New-Object System.Windows.Controls.Button
    $btnSmb.Name = "BtnNetActionSmb"; $btnSmb.Content = "SMB"
    $btnSmb.Style = $Window.FindResource("SecondaryButtonStyle"); $btnSmb.FontSize = 11.5; $btnSmb.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $btnSmb.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnSmb.Add_Click({ param($s,$e) if ($s.Tag -and (Test-DiagTrameHostTarget -Target ([string]$s.Tag))) { try { Start-Process "explorer.exe" -ArgumentList "\\$(([string]$s.Tag).Trim())" } catch {} } elseif ($s.Tag) { $TxtStatusBar.Text = "Cible SMB refusée (IP/nom d'hôte invalide)." } })
    $script:Ui.BtnNetActionSmb = $btnSmb

    $btnCloseDet = New-Object System.Windows.Controls.Button
    $btnCloseDet.Content = "✕"; $btnCloseDet.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnCloseDet.FontSize = 12; $btnCloseDet.Padding = New-Object System.Windows.Thickness(7, 4, 7, 4)
    $btnCloseDet.Add_Click({
        if ($script:Ui.NetNodeDetailsBar) { $script:Ui.NetNodeDetailsBar.Visibility = "Collapsed" }
        if ($script:Ui.SelectedNetNodeBorder) {
            $script:Ui.SelectedNetNodeBorder.BorderThickness = New-Object System.Windows.Thickness(1)
            $script:Ui.SelectedNetNodeBorder.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
            $script:Ui.SelectedNetNodeBorder = $null
        }
    })

    [void]$spDetR.Children.Add($btnWeb); [void]$spDetR.Children.Add($btnSsh); [void]$spDetR.Children.Add($btnRdp); [void]$spDetR.Children.Add($btnSmb); [void]$spDetR.Children.Add($btnCloseDet)
    [System.Windows.Controls.Grid]::SetColumn($spDetR, 1); [void]$gDet.Children.Add($spDetR)
    $detBar.Child = $gDet
    [void]$topoPanel.Children.Add($detBar)
    [void]$netRoot.Children.Add($topoPanel)

    # ==========================================================================
    # SOUS-VUE 2 : CONTINUITE RESEAU 5 MAILLONS (NetworkContinuityView — COLLAPSED)
    # ==========================================================================
    $contView = New-Object System.Windows.Controls.StackPanel
    $contView.Name       = "NetworkContinuityView"
    $contView.Visibility = "Collapsed"
    $script:Ui.NetworkContinuityView = $contView

    $contCtrlCard = New-UiCard -Margin "0,0,0,12"
    $contCtrlCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $gContTop = New-Object System.Windows.Controls.Grid
    $ct0 = New-Object System.Windows.Controls.ColumnDefinition; $ct0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ct1 = New-Object System.Windows.Controls.ColumnDefinition; $ct1.Width = [System.Windows.GridLength]::Auto
    [void]$gContTop.ColumnDefinitions.Add($ct0); [void]$gContTop.ColumnDefinitions.Add($ct1)

    $spContInfo = New-Object System.Windows.Controls.StackPanel; $spContInfo.VerticalAlignment = "Center"; $spContInfo.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
    [void]$spContInfo.Children.Add((New-AppleText -Text "Testeur de continuité réseau (5 maillons)" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spContInfo.Children.Add((New-AppleText -Text "Isole instantanément le maillon exact d'une coupure : Ce PC → Carte réseau → Passerelle → DNS → Internet (1.1.1.1)." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($spContInfo, 0); [void]$gContTop.Children.Add($spContInfo)

    $btnRunCont = New-Object System.Windows.Controls.Button
    $btnRunCont.Name     = "BtnRunContinuityTest"
    $btnRunCont.Content  = "Tester la continuité"
    $btnRunCont.Style    = $Window.FindResource("PrimaryButtonStyle")
    $btnRunCont.FontSize = 12.5; $btnRunCont.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $btnRunCont.VerticalAlignment = "Center"
    $btnRunCont.Add_Click({ Invoke-NetworkContinuityTest })
    $script:Ui.BtnRunContinuityTest = $btnRunCont
    [System.Windows.Controls.Grid]::SetColumn($btnRunCont, 1); [void]$gContTop.Children.Add($btnRunCont)
    $contCtrlCard.Child = $gContTop
    [void]$contView.Children.Add($contCtrlCard)

    # Canvas horizontal de la chaîne 5 maillons
    $contCanvasCard = New-UiCard -Margin "0,0,0,12"
    $contCanvasCard.Padding = New-Object System.Windows.Thickness(8)
    $contCanvasCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $svCont = New-Object System.Windows.Controls.ScrollViewer
    $svCont.HorizontalScrollBarVisibility = "Auto"
    $svCont.VerticalScrollBarVisibility   = "Disabled"
    $contCanvas = New-Object System.Windows.Controls.Canvas
    $contCanvas.Name                = "NetworkContinuityCanvas"
    $contCanvas.Background          = [System.Windows.Media.Brushes]::Transparent
    $contCanvas.HorizontalAlignment = "Center"
    $script:Ui.NetworkContinuityCanvas = $contCanvas
    $svCont.Content = $contCanvas
    $contCanvasCard.Child = $svCont
    [void]$contView.Children.Add($contCanvasCard)

    # Bandeau diagnostic & bouton contextuel « Réparer ce maillon »
    $contActCard = New-UiCard -Margin "0,0,0,12"
    $contActCard.Name       = "ContinuityActionCard"
    $contActCard.Padding    = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $contActCard.Visibility = "Collapsed"
    $script:Ui.ContinuityActionCard = $contActCard

    $gContAct = New-Object System.Windows.Controls.Grid
    $ca0 = New-Object System.Windows.Controls.ColumnDefinition; $ca0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ca1 = New-Object System.Windows.Controls.ColumnDefinition; $ca1.Width = [System.Windows.GridLength]::Auto
    [void]$gContAct.ColumnDefinitions.Add($ca0); [void]$gContAct.ColumnDefinitions.Add($ca1)

    $txtContVerdict = New-AppleText -Text "" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $txtContVerdict.VerticalAlignment = "Center"; $txtContVerdict.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
    $script:Ui.TxtContinuityVerdict = $txtContVerdict
    [System.Windows.Controls.Grid]::SetColumn($txtContVerdict, 0); [void]$gContAct.Children.Add($txtContVerdict)

    $btnRepLink = New-Object System.Windows.Controls.Button
    $btnRepLink.Name       = "BtnRepairContinuityLink"
    $btnRepLink.Content    = "Réparer ce maillon"
    $btnRepLink.Style      = $Window.FindResource("PrimaryButtonStyle")
    $btnRepLink.FontSize   = 12; $btnRepLink.Padding = New-Object System.Windows.Thickness(14, 6, 14, 6)
    $btnRepLink.Visibility = "Collapsed"
    $btnRepLink.Add_Click({
        param($s, $e)
        $act = [string]$s.Tag
        if ([string]::IsNullOrWhiteSpace($act)) { $act = "FlushDNS" }
        $s.IsEnabled = $false
        Start-AsyncTask -StatusMessage "Réparation du maillon réseau ($act)..." -Arguments @{ Act = $act } -WorkBlock {
            param($Act) return (Invoke-ContinuityRepairBackend -Action $Act)
        } -OnComplete {
            param($raw)
            $r = $raw | Select-Object -First 1
            if ($r) { $TxtStatusBar.Text = "Réparation maillon : $($r.Message)" }
            Invoke-NetworkContinuityTest
        } -OnFinally {
            if ($script:Ui.BtnRepairContinuityLink) { $script:Ui.BtnRepairContinuityLink.IsEnabled = $true }
        }
    })
    $script:Ui.BtnRepairContinuityLink = $btnRepLink
    [System.Windows.Controls.Grid]::SetColumn($btnRepLink, 1); [void]$gContAct.Children.Add($btnRepLink)
    $contActCard.Child = $gContAct
    [void]$contView.Children.Add($contActCard)
    [void]$netRoot.Children.Add($contView)

    # ==========================================================================
    # SOUS-VUE 3 : RADAR DES PROCESSUS & CONNEXIONS (NetworkRadarView — COLLAPSED)
    # ==========================================================================
    $radarView = New-Object System.Windows.Controls.StackPanel
    $radarView.Name       = "NetworkRadarView"
    $radarView.Visibility = "Collapsed"
    $script:Ui.NetworkRadarView = $radarView

    $radarCtrlCard = New-UiCard -Margin "0,0,0,12"
    $radarCtrlCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $gRadTop = New-Object System.Windows.Controls.Grid
    $rt0 = New-Object System.Windows.Controls.ColumnDefinition; $rt0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $rt1 = New-Object System.Windows.Controls.ColumnDefinition; $rt1.Width = [System.Windows.GridLength]::Auto
    [void]$gRadTop.ColumnDefinitions.Add($rt0); [void]$gRadTop.ColumnDefinitions.Add($rt1)

    $spRadInfo = New-Object System.Windows.Controls.StackPanel; $spRadInfo.VerticalAlignment = "Center"; $spRadInfo.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
    [void]$spRadInfo.Children.Add((New-AppleText -Text "Radar des processus et connexions actives" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $txtRadSum = New-AppleText -Text "Cartographie en temps réel des applications reliées à Ce PC (Get-NetTCPConnection Established)." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"
    $script:Ui.TxtRadarSummary = $txtRadSum
    [void]$spRadInfo.Children.Add($txtRadSum)
    [System.Windows.Controls.Grid]::SetColumn($spRadInfo, 0); [void]$gRadTop.Children.Add($spRadInfo)

    $btnScanRad = New-Object System.Windows.Controls.Button
    $btnScanRad.Name     = "BtnScanRadar"
    $btnScanRad.Content  = "Scanner les connexions"
    $btnScanRad.Style    = $Window.FindResource("PrimaryButtonStyle")
    $btnScanRad.FontSize = 12.5; $btnScanRad.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $btnScanRad.VerticalAlignment = "Center"
    $btnScanRad.Add_Click({ Invoke-NetworkProcessRadar })
    $script:Ui.BtnScanRadar = $btnScanRad
    [System.Windows.Controls.Grid]::SetColumn($btnScanRad, 1); [void]$gRadTop.Children.Add($btnScanRad)
    $radarCtrlCard.Child = $gRadTop
    [void]$radarView.Children.Add($radarCtrlCard)

    # Canvas radial centré autour de Ce PC
    $radarCanvasCard = New-UiCard -Margin "0,0,0,12"
    $radarCanvasCard.Padding      = New-Object System.Windows.Thickness(6)
    $radarCanvasCard.MinHeight    = 260
    $radarCanvasCard.MaxHeight    = 420
    $radarCanvasCard.ClipToBounds = $true
    $radarCanvasCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")

    $svRadar = New-Object System.Windows.Controls.ScrollViewer
    $svRadar.HorizontalScrollBarVisibility = "Auto"
    $svRadar.VerticalScrollBarVisibility   = "Auto"
    $radarCanvas = New-Object System.Windows.Controls.Canvas
    $radarCanvas.Name                = "NetworkRadarCanvas"
    $radarCanvas.Background          = [System.Windows.Media.Brushes]::Transparent
    $radarCanvas.HorizontalAlignment = "Center"
    $radarCanvas.VerticalAlignment   = "Center"
    $script:Ui.NetworkRadarCanvas = $radarCanvas
    $svRadar.Content = $radarCanvas
    $radarCanvasCard.Child = $svRadar
    [void]$radarView.Children.Add($radarCanvasCard)

    # Barre d'action en bas (Collapsed tant qu'aucun processus n'est cliqué) : Stopper le processus | Ouvrir l'emplacement
    $radActBar = New-UiCard -Margin "0,0,0,12"
    $radActBar.Name       = "RadarActionBar"
    $radActBar.Padding    = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $radActBar.Visibility = "Collapsed"
    $script:Ui.RadarActionBar = $radActBar

    $gRadAct = New-Object System.Windows.Controls.Grid
    $ra0 = New-Object System.Windows.Controls.ColumnDefinition; $ra0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ra1 = New-Object System.Windows.Controls.ColumnDefinition; $ra1.Width = [System.Windows.GridLength]::Auto
    [void]$gRadAct.ColumnDefinitions.Add($ra0); [void]$gRadAct.ColumnDefinitions.Add($ra1)

    $spRadL = New-Object System.Windows.Controls.StackPanel; $spRadL.VerticalAlignment = "Center"; $spRadL.Margin = New-Object System.Windows.Thickness(0, 0, 14, 0)
    $tRadTitle = New-AppleText -Text "Processus sélectionné" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $tRadNet   = New-AppleText -Text "" -Size 11.5 -ColorKey "AccentBrush" -Margin "0,3,0,2" -Mono
    $tRadPath  = New-AppleText -Text "" -Size 11 -ColorKey "TextSecondaryBrush" -Mono
    $script:Ui.TxtRadarDetTitle = $tRadTitle
    $script:Ui.TxtRadarDetNet   = $tRadNet
    $script:Ui.TxtRadarDetPath  = $tRadPath
    [void]$spRadL.Children.Add($tRadTitle); [void]$spRadL.Children.Add($tRadNet); [void]$spRadL.Children.Add($tRadPath)
    [System.Windows.Controls.Grid]::SetColumn($spRadL, 0); [void]$gRadAct.Children.Add($spRadL)

    $spRadR = New-Object System.Windows.Controls.StackPanel; $spRadR.Orientation = "Horizontal"; $spRadR.VerticalAlignment = "Center"

    $btnOpenLoc = New-Object System.Windows.Controls.Button
    $btnOpenLoc.Name    = "BtnRadarOpenLoc"
    $btnOpenLoc.Content = "Ouvrir l'emplacement"
    $btnOpenLoc.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnOpenLoc.FontSize = 11.5; $btnOpenLoc.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $btnOpenLoc.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $btnOpenLoc.Add_Click({
        param($s, $e)
        $p = [string]$s.Tag
        if (-not [string]::IsNullOrWhiteSpace($p)) {
            try { Start-Process -FilePath "explorer.exe" -ArgumentList "/select,`"$p`"" } catch {}
        }
    })
    $script:Ui.BtnRadarOpenLoc = $btnOpenLoc

    $btnStopProc = New-Object System.Windows.Controls.Button
    $btnStopProc.Name    = "BtnRadarStopProc"
    $btnStopProc.Content = "Stopper le processus"
    $btnStopProc.Style   = $Window.FindResource("DangerButtonStyle")
    $btnStopProc.FontSize = 11.5; $btnStopProc.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $btnStopProc.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnStopProc.Add_Click({
        param($s, $e)
        $pd = $s.Tag
        if ($null -eq $pd) { return }
        $msgKill = "Confirmez-vous l'arrêt forcé de ce processus ?`n`n• Processus : $($pd.ProcessName) (PID $($pd.PID))`n• Connexions actives : $($pd.SocketCount) socket(s) ($($pd.RemoteIps))"
        if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
            if ([System.Windows.MessageBox]::Show($msgKill, "Stopper le processus — $script:AppNom", "YesNo", "Warning") -ne "Yes") { return }
        }
        $s.IsEnabled = $false
        Start-AsyncTask -StatusMessage "Arrêt du processus $($pd.ProcessName) (PID $($pd.PID))..." -Arguments @{ TargetPid = [int]$pd.PID; ProcName = [string]$pd.ProcessName } -WorkBlock {
            param($TargetPid, $ProcName)
            try {
                Stop-Process -Id $TargetPid -Force -ErrorAction Stop
                return [PSCustomObject]@{ Ok = $true; Message = "Processus $ProcName (PID $TargetPid) arrêté avec succès." }
            } catch {
                return [PSCustomObject]@{ Ok = $false; Message = "Impossible d'arrêter $ProcName (PID $TargetPid) : $($_.Exception.Message)" }
            }
        } -OnComplete {
            param($raw)
            $r = $raw | Select-Object -First 1
            if ($r) {
                $TxtStatusBar.Text = $r.Message
                if (-not $r.Ok -and (-not $env:TROUSSE_GUI_NO_MSGBOX)) {
                    [System.Windows.MessageBox]::Show($r.Message, "Stopper le processus — $script:AppNom", "OK", "Warning") | Out-Null
                }
            }
            Invoke-NetworkProcessRadar
        } -OnFinally {
            if ($script:Ui.BtnRadarStopProc) { $script:Ui.BtnRadarStopProc.IsEnabled = $true }
        }
    })
    $script:Ui.BtnRadarStopProc = $btnStopProc

    $btnCloseRad = New-Object System.Windows.Controls.Button
    $btnCloseRad.Content = "✕"; $btnCloseRad.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnCloseRad.FontSize = 12; $btnCloseRad.Padding = New-Object System.Windows.Thickness(7, 4, 7, 4)
    $btnCloseRad.Add_Click({
        if ($script:Ui.RadarActionBar) { $script:Ui.RadarActionBar.Visibility = "Collapsed" }
        if ($script:Ui.SelectedRadarCard) {
            $script:Ui.SelectedRadarCard.BorderThickness = New-Object System.Windows.Thickness(1)
            $script:Ui.SelectedRadarCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
            $script:Ui.SelectedRadarCard = $null
        }
    })

    [void]$spRadR.Children.Add($btnOpenLoc); [void]$spRadR.Children.Add($btnStopProc); [void]$spRadR.Children.Add($btnCloseRad)
    [System.Windows.Controls.Grid]::SetColumn($spRadR, 1); [void]$gRadAct.Children.Add($spRadR)
    $radActBar.Child = $gRadAct
    [void]$radarView.Children.Add($radActBar)
    $radListCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,0,12"
    $spRadList = New-Object System.Windows.Controls.StackPanel
    [void]$spRadList.Children.Add((New-AppleText -Text "Liste virtualisée des processus & connexions actives" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,0,6"))
    $lbRadar = New-VirtualizedListBox -Name "LstRadarProcesses" -MaxHeight 260
    $script:Ui.LstRadarProcesses = $lbRadar
    [void]$spRadList.Children.Add($lbRadar)
    $radListCard.Child = $spRadList
    [void]$radarView.Children.Add($radListCard)
    [void]$netRoot.Children.Add($radarView)

    # (v9.1) Sous-vue Active Directory deplacee vers l'onglet dedie Audit & AD

    # ==========================================================================
    # SOUS-VUE 5 : CONFIGURATION RESEAU (NetworkConfigView — COLLAPSED & LAZY LOADING)
    # ==========================================================================
    $cfgView = New-Object System.Windows.Controls.StackPanel
    $cfgView.Name       = "NetworkConfigView"
    $cfgView.Visibility = "Collapsed"
    $script:Ui.NetworkConfigView = $cfgView
    $script:NetConfigViewLoaded  = $false
    [void]$netRoot.Children.Add($cfgView)

    # Carte compacte Diagnostic IA Réseau (affichée automatiquement après un test réseau si IA active)
    $netAiCard = New-UiCard -Margin "0,0,0,12" -BgKey "CardSubtleBgBrush"
    $netAiCard.Name       = "NetworkAiDiagCard"
    $netAiCard.Visibility = "Collapsed"
    $netAiCard.Padding    = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $netAiCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "AccentBrush")
    $spNetAi = New-Object System.Windows.Controls.StackPanel

    $gNetAiH = New-Object System.Windows.Controls.Grid
    $nah0 = New-Object System.Windows.Controls.ColumnDefinition; $nah0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $nah1 = New-Object System.Windows.Controls.ColumnDefinition; $nah1.Width = [System.Windows.GridLength]::Auto
    [void]$gNetAiH.ColumnDefinitions.Add($nah0); [void]$gNetAiH.ColumnDefinitions.Add($nah1)

    $spNetAiTitle = New-Object System.Windows.Controls.StackPanel; $spNetAiTitle.Orientation = "Horizontal"; $spNetAiTitle.VerticalAlignment = "Center"
    [void]$spNetAiTitle.Children.Add((New-AppleText -Text "Diagnostic IA Réseau" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush"))
    $tbNetAiStat = New-AppleText -Text "" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "8,0,0,0"
    $tbNetAiStat.VerticalAlignment = "Center"
    $script:Ui.TxtNetAiStatus = $tbNetAiStat
    [void]$spNetAiTitle.Children.Add($tbNetAiStat)
    [System.Windows.Controls.Grid]::SetColumn($spNetAiTitle, 0); [void]$gNetAiH.Children.Add($spNetAiTitle)

    $btnCloseNetAi = New-Object System.Windows.Controls.Button
    $btnCloseNetAi.Content = "×"; $btnCloseNetAi.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnCloseNetAi.FontSize = 13; $btnCloseNetAi.Padding = New-Object System.Windows.Thickness(7, 1, 7, 1)
    $btnCloseNetAi.Add_Click({ if ($script:Ui.NetworkAiDiagCard) { $script:Ui.NetworkAiDiagCard.Visibility = "Collapsed" } })
    [System.Windows.Controls.Grid]::SetColumn($btnCloseNetAi, 1); [void]$gNetAiH.Children.Add($btnCloseNetAi)
    [void]$spNetAi.Children.Add($gNetAiH)

    $tbNetAiExp = New-AppleText -Text "" -Size 12.5 -ColorKey "TextPrimaryBrush" -Margin "0,6,0,0"
    $tbNetAiExp.TextWrapping = "Wrap"
    $script:Ui.TxtNetAiExplanation = $tbNetAiExp
    [void]$spNetAi.Children.Add($tbNetAiExp)

    $cmdBox = New-Object System.Windows.Controls.Border
    $cmdBox.Name            = "NetAiCmdBox"
    $cmdBox.CornerRadius    = New-Object System.Windows.CornerRadius(7)
    $cmdBox.BorderThickness = New-Object System.Windows.Thickness(1)
    $cmdBox.Padding         = New-Object System.Windows.Thickness(10, 6, 8, 6)
    $cmdBox.Margin          = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $cmdBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
    $cmdBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $gNetCmd = New-Object System.Windows.Controls.Grid
    $nc0 = New-Object System.Windows.Controls.ColumnDefinition; $nc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $nc1 = New-Object System.Windows.Controls.ColumnDefinition; $nc1.Width = [System.Windows.GridLength]::Auto
    [void]$gNetCmd.ColumnDefinitions.Add($nc0); [void]$gNetCmd.ColumnDefinitions.Add($nc1)
    $tbNetCmd = New-AppleText -Text "" -Size 12 -ColorKey "AccentBrush" -Mono
    $tbNetCmd.VerticalAlignment = "Center"; $tbNetCmd.TextWrapping = "Wrap"
    $script:Ui.TxtNetAiCommand = $tbNetCmd
    [System.Windows.Controls.Grid]::SetColumn($tbNetCmd, 0); [void]$gNetCmd.Children.Add($tbNetCmd)
    $btnCopyNetCmd = New-Object System.Windows.Controls.Button
    $btnCopyNetCmd.Name = "BtnNetAiCopyCmd"; $btnCopyNetCmd.Content = "Copier"
    $btnCopyNetCmd.Style = $Window.FindResource("CopySmallButtonStyle"); $btnCopyNetCmd.Margin = New-Object System.Windows.Thickness(10, 0, 0, 0)
    $btnCopyNetCmd.Add_Click({
        param($s, $e)
        if (-not [string]::IsNullOrWhiteSpace([string]$s.Tag)) {
            try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié"; $TxtStatusBar.Text = "Commande réseau copiée : $($s.Tag)" } catch {}
        }
    })
    $script:Ui.BtnNetAiCopyCmd = $btnCopyNetCmd
    [System.Windows.Controls.Grid]::SetColumn($btnCopyNetCmd, 1); [void]$gNetCmd.Children.Add($btnCopyNetCmd)
    $cmdBox.Child = $gNetCmd
    $script:Ui.NetAiCmdBox = $cmdBox
    [void]$spNetAi.Children.Add($cmdBox)

    $netAiCard.Child = $spNetAi
    $script:Ui.NetworkAiDiagCard = $netAiCard
    [void]$netRoot.Children.Add($netAiCard)

    $script:CachedNetworkMapView = $netRoot
    [void]$ContentHost.Children.Add($netRoot)
    Register-ResponsiveCallback -Key "NetworkViewLayout" -Action {
        param([double]$WinW, [bool]$IsLarge)
        if ($script:Ui.NetworkMapCard) {
            $script:Ui.NetworkMapCard.MaxHeight = if ($IsLarge) { 540 } else { 420 }
        }
        if ($script:Ui.NetCfgSummaryGrid) {
            $script:Ui.NetCfgSummaryGrid.Columns = if ($IsLarge) { 4 } else { 2 }
        }
    }
    [void](Update-DiagTrameResponsiveLayout -Force)
    Invoke-TabTransitionAnimation
    Set-NetworkSubView -ViewName "Topologie"
    Render-NetworkTopologyCanvas -MapData $script:LastNetworkMapData
    Render-NetworkContinuityCanvas -Result $script:LastContinuityData
    Render-NetworkRadarCanvas -RadarData $script:LastRadarData
    Render-NetworkAdCanvas -AdData $script:LastAdMapData
}

function Initialize-NetworkConfigView {
    if ($script:NetConfigViewLoaded) { return }
    $cfgView = $script:Ui.NetworkConfigView
    if ($null -eq $cfgView) { return }
    $cfgView.Children.Clear()
    $script:NetConfigViewLoaded = $true

    $isCfgAdmin = $false
    try {
        $prCfg = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $isCfgAdmin = $prCfg.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {}
    if (-not $isCfgAdmin) {
        $admBanner = New-Object System.Windows.Controls.Border
        $admBanner.Name            = "NetCfgAdminNotice"
        $admBanner.CornerRadius    = New-Object System.Windows.CornerRadius(9)
        $admBanner.BorderThickness = New-Object System.Windows.Thickness(1)
        $admBanner.Padding         = New-Object System.Windows.Thickness(12, 8, 12, 8)
        $admBanner.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 10)
        $admBanner.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $admBanner.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "OrangeBrush")
        $admBanner.Child = (New-AppleText -Text "Mode Standard : lecture carte réseau et clés Wi-Fi actives. Relancez DiagTrame en Administrateur pour modifier IPv4/DNS ou réinitialiser TCP/IP." -Size 11.5 -ColorKey "OrangeBrush")
        [void]$cfgView.Children.Add($admBanner)
    }

    # 1. Carte Sélecteur de carte réseau active + bandeau résumé (MAC, vitesse, IP, mode DHCP/Statique)
    $adCard = New-UiCard -Margin "0,0,0,12"
    $adCard.Name    = "NetCfgAdapterCard"
    $adCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $spAd = New-Object System.Windows.Controls.StackPanel

    $gSel = New-Object System.Windows.Controls.Grid
    $sc0 = New-Object System.Windows.Controls.ColumnDefinition; $sc0.Width = [System.Windows.GridLength]::Auto
    $sc1 = New-Object System.Windows.Controls.ColumnDefinition; $sc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $sc2 = New-Object System.Windows.Controls.ColumnDefinition; $sc2.Width = [System.Windows.GridLength]::Auto
    [void]$gSel.ColumnDefinitions.Add($sc0); [void]$gSel.ColumnDefinitions.Add($sc1); [void]$gSel.ColumnDefinitions.Add($sc2)

    $lblAd = New-AppleText -Text "Carte réseau active :" -Size 12.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,10,0"
    $lblAd.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblAd, 0); [void]$gSel.Children.Add($lblAd)

    $cmbAd = New-Object System.Windows.Controls.ComboBox
    $cmbAd.Name              = "CmbNetCfgAdapter"
    $cmbAd.Height            = 34
    $cmbAd.FontSize          = 12.5
    $cmbAd.Margin            = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $cmbAd.DisplayMemberPath = "DisplayLabel"
    $cmbAd.Add_SelectionChanged({ Update-NetworkConfigSelectedAdapterUi })
    $script:Ui.CmbNetCfgAdapter = $cmbAd
    [System.Windows.Controls.Grid]::SetColumn($cmbAd, 1); [void]$gSel.Children.Add($cmbAd)

    $btnRefAd = New-Object System.Windows.Controls.Button
    $btnRefAd.Name     = "BtnNetCfgRefresh"
    $btnRefAd.Content  = "Actualiser"
    $btnRefAd.Style    = $Window.FindResource("SecondaryButtonStyle")
    $btnRefAd.FontSize = 12; $btnRefAd.Padding = New-Object System.Windows.Thickness(14, 6, 14, 6)
    $btnRefAd.Add_Click({ Refresh-NetworkConfigAdapters })
    $script:Ui.BtnNetCfgRefresh = $btnRefAd
    [System.Windows.Controls.Grid]::SetColumn($btnRefAd, 2); [void]$gSel.Children.Add($btnRefAd)
    [void]$spAd.Children.Add($gSel)

    # Bandeau résumé (MAC, vitesse, IP, mode DHCP/Statique)
    $sumBar = New-Object System.Windows.Controls.Border
    $sumBar.Name         = "NetCfgSummaryBar"
    $sumBar.CornerRadius = New-Object System.Windows.CornerRadius(8)
    $sumBar.Padding      = New-Object System.Windows.Thickness(12, 7, 12, 7)
    $sumBar.Margin       = New-Object System.Windows.Thickness(0, 10, 0, 0)
    $sumBar.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")

    $gSum = New-Object System.Windows.Controls.Primitives.UniformGrid
    $gSum.Columns = 4
    $script:Ui.NetCfgSummaryGrid = $gSum
    $tbMac   = New-AppleText -Text "MAC : —"     -Size 11.5 -ColorKey "TextSecondaryBrush" -Mono
    $tbSpd   = New-AppleText -Text "Vitesse : —" -Size 11.5 -ColorKey "TextSecondaryBrush" -Mono
    $tbIp    = New-AppleText -Text "IP : —"      -Size 11.5 -Weight "SemiBold" -ColorKey "AccentBrush" -Mono
    $tbMod   = New-AppleText -Text "Mode : —"    -Size 11.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $script:Ui.TxtNetCfgSummaryMac   = $tbMac
    $script:Ui.TxtNetCfgSummarySpeed = $tbSpd
    $script:Ui.TxtNetCfgSummaryIp    = $tbIp
    $script:Ui.TxtNetCfgSummaryMode  = $tbMod
    [void]$gSum.Children.Add($tbMac); [void]$gSum.Children.Add($tbSpd); [void]$gSum.Children.Add($tbIp); [void]$gSum.Children.Add($tbMod)
    $sumBar.Child = $gSum
    [void]$spAd.Children.Add($sumBar)

    $adCard.Child = $spAd
    [void]$cfgView.Children.Add($adCard)

    # 2 & 3. Grille adaptative : Carte IPv4 (gauche) | Carte DNS (droite) — 2 colonnes >= 1280 px, empilée < 1280 px
    $mkInputRow = {
        param([string]$LabelTxt, [string]$CtrlName, [string]$Placeholder = "")
        $spF = New-Object System.Windows.Controls.StackPanel
        $spF.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
        [void]$spF.Children.Add((New-AppleText -Text $LabelTxt -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,0,0,3"))
        $tb = New-Object System.Windows.Controls.TextBox
        $tb.Name       = $CtrlName
        $tb.Style      = $Window.FindResource("DarkTextBoxStyle")
        $tb.Height     = 32
        $tb.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
        $tb.FontSize   = 12.5
        $tb.Padding    = New-Object System.Windows.Thickness(9, 5, 9, 5)
        $tb.ToolTip    = $Placeholder
        [void]$spF.Children.Add($tb)
        return [PSCustomObject]@{ Container = $spF; Box = $tb }
    }

    # --- CARTE IPv4 ---
    $ipv4Card = New-UiCard -Margin "0"
    $ipv4Card.Name    = "NetCfgIpv4Card"
    $ipv4Card.Padding = New-Object System.Windows.Thickness(16, 14, 16, 14)
    $spIp4 = New-Object System.Windows.Controls.StackPanel

    $gIp4H = New-Object System.Windows.Controls.Grid; $gIp4H.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $ih0 = New-Object System.Windows.Controls.ColumnDefinition; $ih0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ih1 = New-Object System.Windows.Controls.ColumnDefinition; $ih1.Width = [System.Windows.GridLength]::Auto
    [void]$gIp4H.ColumnDefinitions.Add($ih0); [void]$gIp4H.ColumnDefinitions.Add($ih1)

    $lblIp4T = New-AppleText -Text "Configuration IPv4" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
    $lblIp4T.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblIp4T, 0); [void]$gIp4H.Children.Add($lblIp4T)

    # Bascule segmentée DHCP | Statique
    $segIp = New-Object System.Windows.Controls.Border
    $segIp.CornerRadius    = New-Object System.Windows.CornerRadius(8)
    $segIp.BorderThickness = New-Object System.Windows.Thickness(1)
    $segIp.Padding         = New-Object System.Windows.Thickness(3)
    $segIp.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $segIp.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $spSegIp = New-Object System.Windows.Controls.StackPanel; $spSegIp.Orientation = "Horizontal"

    $btnDhcp = New-Object System.Windows.Controls.Button
    $btnDhcp.Name = "BtnNetIpv4Dhcp"; $btnDhcp.Content = "DHCP"
    $btnDhcp.Style = $Window.FindResource("SegmentedButtonStyle"); $btnDhcp.FontSize = 11.5; $btnDhcp.Padding = New-Object System.Windows.Thickness(11, 3, 11, 3)
    $btnDhcp.Add_Click({ Set-NetworkConfigIpv4ModeUi -Mode "DHCP" })
    $script:Ui.BtnNetIpv4Dhcp = $btnDhcp

    $btnStat = New-Object System.Windows.Controls.Button
    $btnStat.Name = "BtnNetIpv4Static"; $btnStat.Content = "Statique"
    $btnStat.Style = $Window.FindResource("SegmentedButtonStyle"); $btnStat.FontSize = 11.5; $btnStat.Padding = New-Object System.Windows.Thickness(11, 3, 11, 3)
    $btnStat.Add_Click({ Set-NetworkConfigIpv4ModeUi -Mode "Statique" })
    $script:Ui.BtnNetIpv4Static = $btnStat

    [void]$spSegIp.Children.Add($btnDhcp); [void]$spSegIp.Children.Add($btnStat)
    $segIp.Child = $spSegIp
    [System.Windows.Controls.Grid]::SetColumn($segIp, 1); [void]$gIp4H.Children.Add($segIp)
    [void]$spIp4.Children.Add($gIp4H)

    $tbDhcpHint = New-AppleText -Text "Attribution automatique (DHCP) : adresse IP, masque et passerelle fournis par le réseau." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,10"
    $tbDhcpHint.TextWrapping = "Wrap"
    $script:Ui.TxtNetIpv4DhcpHint = $tbDhcpHint
    [void]$spIp4.Children.Add($tbDhcpHint)

    $spStaticIp4 = New-Object System.Windows.Controls.StackPanel
    $spStaticIp4.Name       = "NetIpv4StaticFieldsPanel"
    $spStaticIp4.Visibility = "Collapsed"
    $script:Ui.NetIpv4StaticFieldsPanel = $spStaticIp4

    $fIp = & $mkInputRow "Adresse IPv4" "TxtNetIpv4Address" "Ex. 192.168.1.50"
    $fMk = & $mkInputRow "Masque ou préfixe (/24)" "TxtNetIpv4Mask" "Ex. 255.255.255.0 ou /24"
    $fGw = & $mkInputRow "Passerelle par défaut" "TxtNetIpv4Gateway" "Ex. 192.168.1.1 (optionnel)"
    $script:Ui.TxtNetIpv4Address = $fIp.Box
    $script:Ui.TxtNetIpv4Mask    = $fMk.Box
    $script:Ui.TxtNetIpv4Gateway = $fGw.Box
    [void]$spStaticIp4.Children.Add($fIp.Container); [void]$spStaticIp4.Children.Add($fMk.Container); [void]$spStaticIp4.Children.Add($fGw.Container)
    [void]$spIp4.Children.Add($spStaticIp4)

    $tbIpErr = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "RedBrush" -Margin "0,0,0,8"
    $tbIpErr.TextWrapping = "Wrap"; $tbIpErr.Visibility = "Collapsed"
    $script:Ui.TxtNetIpv4Error = $tbIpErr
    [void]$spIp4.Children.Add($tbIpErr)

    $btnApplyIp = New-Object System.Windows.Controls.Button
    $btnApplyIp.Name     = "BtnNetApplyIpv4"
    $btnApplyIp.Content  = "Appliquer IP"
    $btnApplyIp.Style    = $Window.FindResource("PrimaryButtonStyle")
    $btnApplyIp.FontSize = 12.5; $btnApplyIp.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $btnApplyIp.HorizontalAlignment = "Left"
    $btnApplyIp.Add_Click({
        $ad = if ($script:Ui.CmbNetCfgAdapter) { $script:Ui.CmbNetCfgAdapter.SelectedItem } else { $null }
        if ($null -eq $ad) {
            $script:Ui.TxtNetIpv4Error.Text = "Sélectionnez d'abord une carte réseau active."
            $script:Ui.TxtNetIpv4Error.Visibility = "Visible"
            return
        }
        $mode = if ($script:NetCfgIpv4Mode) { $script:NetCfgIpv4Mode } else { "DHCP" }
        $ipV  = $script:Ui.TxtNetIpv4Address.Text.Trim()
        $mkV  = $script:Ui.TxtNetIpv4Mask.Text.Trim()
        $gwV  = $script:Ui.TxtNetIpv4Gateway.Text.Trim()

        # Validation de format avant exécution
        if ($mode -eq "Statique") {
            if (-not (Test-ValidIpv4Address -Address $ipV)) {
                $script:Ui.TxtNetIpv4Error.Text = "Adresse IPv4 invalide (ex. 192.168.1.50)."
                $script:Ui.TxtNetIpv4Error.Visibility = "Visible"
                return
            }
            if ((Convert-NetMaskOrPrefixToLength -MaskOrPrefix $mkV) -lt 1) {
                $script:Ui.TxtNetIpv4Error.Text = "Masque ou préfixe CIDR invalide (ex. 255.255.255.0 ou /24)."
                $script:Ui.TxtNetIpv4Error.Visibility = "Visible"
                return
            }
            if (-not [string]::IsNullOrWhiteSpace($gwV) -and (-not (Test-ValidIpv4Address -Address $gwV))) {
                $script:Ui.TxtNetIpv4Error.Text = "Adresse de passerelle IPv4 invalide (ex. 192.168.1.1)."
                $script:Ui.TxtNetIpv4Error.Visibility = "Visible"
                return
            }
        }
        $script:Ui.TxtNetIpv4Error.Visibility = "Collapsed"
        $script:Ui.BtnNetApplyIpv4.IsEnabled  = $false
        $script:Ui.BtnNetApplyIpv4.Content    = "Application..."

        Start-AsyncTask -StatusMessage "Application de la configuration IPv4 ($mode) sur $($ad.Name)..." -Arguments @{
            Idx = [int]$ad.InterfaceIndex; Alias = [string]$ad.Name; Mode = $mode; Ip = $ipV; Mask = $mkV; Gw = $gwV
        } -WorkBlock {
            param($Idx, $Alias, $Mode, $Ip, $Mask, $Gw)
            return (Set-NetworkAdapterIpv4Backend -InterfaceIndex $Idx -InterfaceAlias $Alias -Mode $Mode -IpAddress $Ip -MaskOrPrefix $Mask -Gateway $Gw)
        } -OnComplete {
            param($raw)
            $r = $raw | Select-Object -First 1
            if ($r) { Show-NetworkConfigActionResult -Title "Configuration IPv4" -Message $r.Message -Ok ([bool]$r.Ok) }
            Refresh-NetworkConfigAdapters
        } -OnFinally {
            if ($script:Ui.BtnNetApplyIpv4) {
                $script:Ui.BtnNetApplyIpv4.IsEnabled = $true
                $script:Ui.BtnNetApplyIpv4.Content   = "Appliquer IP"
            }
        }
    })
    $script:Ui.BtnNetApplyIpv4 = $btnApplyIp
    [void]$spIp4.Children.Add($btnApplyIp)

    $ipv4Card.Child = $spIp4

    # --- CARTE DNS ---
    $dnsCard = New-UiCard -Margin "0"
    $dnsCard.Name    = "NetCfgDnsCard"
    $dnsCard.Padding = New-Object System.Windows.Thickness(16, 14, 16, 14)
    $spDns = New-Object System.Windows.Controls.StackPanel

    [void]$spDns.Children.Add((New-AppleText -Text "Serveurs DNS (1 clic ou manuel)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,10"))

    # Pilules 1 clic : Auto, Cloudflare, Google, Quad9, AdGuard
    $wpDns = New-Object System.Windows.Controls.WrapPanel
    $wpDns.Name   = "NetCfgDnsPresetsPanel"
    $wpDns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $dnsPresets = @(
        @{ Key = "Auto";       Label = "Auto";       P1 = "";            P2 = "";              Tip = "Obtenir automatiquement les serveurs DNS via DHCP" },
        @{ Key = "Cloudflare"; Label = "Cloudflare"; P1 = "1.1.1.1";     P2 = "1.0.0.1";       Tip = "Cloudflare : 1.1.1.1 / 1.0.0.1" },
        @{ Key = "Google";     Label = "Google";     P1 = "8.8.8.8";     P2 = "8.8.4.4";       Tip = "Google : 8.8.8.8 / 8.8.4.4" },
        @{ Key = "Quad9";      Label = "Quad9";      P1 = "9.9.9.9";     P2 = "149.112.112.112"; Tip = "Quad9 (sécurité) : 9.9.9.9 / 149.112.112.112" },
        @{ Key = "AdGuard";    Label = "AdGuard";    P1 = "94.140.14.14"; P2 = "94.140.15.15"; Tip = "AdGuard (anti-pub) : 94.140.14.14 / 94.140.15.15" }
    )
    $script:Ui.NetCfgDnsPresetButtons = @{}
    foreach ($pr in $dnsPresets) {
        $bp = New-Object System.Windows.Controls.Button
        $bp.Name            = "BtnNetDnsPreset_$($pr.Key)"
        $bp.Content         = $pr.Label
        $bp.Style           = $Window.FindResource("FlatToolbarButtonStyle")
        $bp.FontSize        = 11.5
        $bp.FontWeight      = "SemiBold"
        $bp.Padding         = New-Object System.Windows.Thickness(10, 4, 10, 4)
        $bp.Margin          = New-Object System.Windows.Thickness(0, 0, 6, 6)
        $bp.ToolTip         = $pr.Tip
        $bp.Tag             = $pr
        $bp.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "CardSubtleBgBrush")
        $bp.Add_Click({
            param($s, $e)
            $d = $s.Tag
            Set-NetworkConfigDnsPresetUi -PresetKey $d.Key -Primary $d.P1 -Secondary $d.P2
        })
        $script:Ui.NetCfgDnsPresetButtons[$pr.Key] = $bp
        [void]$wpDns.Children.Add($bp)
    }
    [void]$spDns.Children.Add($wpDns)

    $fDns1 = & $mkInputRow "DNS Primaire"   "TxtNetDnsPrimary"   "Ex. 1.1.1.1"
    $fDns2 = & $mkInputRow "DNS Secondaire" "TxtNetDnsSecondary" "Ex. 1.0.0.1 (optionnel)"
    $script:Ui.TxtNetDnsPrimary   = $fDns1.Box
    $script:Ui.TxtNetDnsSecondary = $fDns2.Box
    [void]$spDns.Children.Add($fDns1.Container); [void]$spDns.Children.Add($fDns2.Container)

    $tbDnsErr = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "RedBrush" -Margin "0,0,0,8"
    $tbDnsErr.TextWrapping = "Wrap"; $tbDnsErr.Visibility = "Collapsed"
    $script:Ui.TxtNetDnsError = $tbDnsErr
    [void]$spDns.Children.Add($tbDnsErr)

    $btnApplyDns = New-Object System.Windows.Controls.Button
    $btnApplyDns.Name     = "BtnNetApplyDns"
    $btnApplyDns.Content  = "Appliquer DNS"
    $btnApplyDns.Style    = $Window.FindResource("PrimaryButtonStyle")
    $btnApplyDns.FontSize = 12.5; $btnApplyDns.Padding = New-Object System.Windows.Thickness(16, 7, 16, 7)
    $btnApplyDns.HorizontalAlignment = "Left"
    $btnApplyDns.Add_Click({
        $ad = if ($script:Ui.CmbNetCfgAdapter) { $script:Ui.CmbNetCfgAdapter.SelectedItem } else { $null }
        if ($null -eq $ad) {
            $script:Ui.TxtNetDnsError.Text = "Sélectionnez d'abord une carte réseau active."
            $script:Ui.TxtNetDnsError.Visibility = "Visible"
            return
        }
        $isAuto = ($script:NetCfgDnsPreset -eq "Auto")
        $d1 = $script:Ui.TxtNetDnsPrimary.Text.Trim()
        $d2 = $script:Ui.TxtNetDnsSecondary.Text.Trim()
        if (-not $isAuto) {
            if (-not (Test-ValidIpv4Address -Address $d1)) {
                $script:Ui.TxtNetDnsError.Text = "Adresse DNS primaire invalide (ex. 1.1.1.1)."
                $script:Ui.TxtNetDnsError.Visibility = "Visible"
                return
            }
            if (-not [string]::IsNullOrWhiteSpace($d2) -and (-not (Test-ValidIpv4Address -Address $d2))) {
                $script:Ui.TxtNetDnsError.Text = "Adresse DNS secondaire invalide (ex. 1.0.0.1)."
                $script:Ui.TxtNetDnsError.Visibility = "Visible"
                return
            }
        }
        $script:Ui.TxtNetDnsError.Visibility = "Collapsed"
        $script:Ui.BtnNetApplyDns.IsEnabled  = $false
        $script:Ui.BtnNetApplyDns.Content    = "Application..."

        Start-AsyncTask -StatusMessage "Application des serveurs DNS sur $($ad.Name)..." -Arguments @{
            Idx = [int]$ad.InterfaceIndex; Alias = [string]$ad.Name; Auto = $isAuto; D1 = $d1; D2 = $d2
        } -WorkBlock {
            param($Idx, $Alias, $Auto, $D1, $D2)
            if ($Auto) {
                return (Set-NetworkAdapterDnsBackend -InterfaceIndex $Idx -InterfaceAlias $Alias -ResetAuto)
            }
            return (Set-NetworkAdapterDnsBackend -InterfaceIndex $Idx -InterfaceAlias $Alias -PrimaryDns $D1 -SecondaryDns $D2)
        } -OnComplete {
            param($raw)
            $r = $raw | Select-Object -First 1
            if ($r) { Show-NetworkConfigActionResult -Title "Serveurs DNS" -Message $r.Message -Ok ([bool]$r.Ok) }
            Refresh-NetworkConfigAdapters
        } -OnFinally {
            if ($script:Ui.BtnNetApplyDns) {
                $script:Ui.BtnNetApplyDns.IsEnabled = $true
                $script:Ui.BtnNetApplyDns.Content   = "Appliquer DNS"
            }
        }
    })
    $script:Ui.BtnNetApplyDns = $btnApplyDns
    [void]$spDns.Children.Add($btnApplyDns)

    $dnsCard.Child = $spDns
    $twoCols = New-ResponsiveTwoColumnGrid -LeftElement $ipv4Card -RightElement $dnsCard -LeftWeight 1.0 -RightWeight 1.0 -Gap 14 -CompactRowGap 12 -BreakpointPx 1280 -Margin "0,0,0,12" -Name "NetCfgIpDnsGrid" -VerticalAlignLarge "Stretch"
    [void]$cfgView.Children.Add($twoCols)

    # 4. Barre d'actions rapides 1 clic
    $qaCard = New-UiCard -Margin "0,0,0,12"
    $qaCard.Name    = "NetCfgQuickActionsCard"
    $qaCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $spQa = New-Object System.Windows.Controls.StackPanel
    [void]$spQa.Children.Add((New-AppleText -Text "Actions réseau rapides (1 clic)" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,10"))

    $wpQa = New-Object System.Windows.Controls.WrapPanel

    $runQuickNetAct = {
        param([string]$ActKey, [string]$BusyMsg, [System.Windows.Controls.Button]$BtnRef, [string]$OrigLabel)
        if ($BtnRef) { $BtnRef.IsEnabled = $false; $BtnRef.Content = "En cours..." }
        Start-AsyncTask -StatusMessage $BusyMsg -Arguments @{ Act = $ActKey } -WorkBlock {
            param($Act) return (Invoke-NetworkQuickActionBackend -Action $Act)
        } -OnComplete {
            param($raw)
            $r = $raw | Select-Object -First 1
            if ($r) { Show-NetworkConfigActionResult -Title $r.Title -Message $r.Message -Detail ([string]$r.Detail) -Ok ([bool]$r.Ok) }
            if ($ActKey -eq "RenewDhcp") { Refresh-NetworkConfigAdapters }
        } -OnFinally {
            if ($BtnRef) { $BtnRef.IsEnabled = $true; $BtnRef.Content = $OrigLabel }
        }
    }

    $btnFlushDns = New-Object System.Windows.Controls.Button
    $btnFlushDns.Name = "BtnNetActFlushDns"; $btnFlushDns.Content = "Vider cache DNS"
    $btnFlushDns.Style = $Window.FindResource("SecondaryButtonStyle"); $btnFlushDns.FontSize = 12
    $btnFlushDns.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $btnFlushDns.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnFlushDns.Tag = $runQuickNetAct
    $btnFlushDns.Add_Click({ param($s,$e) & $s.Tag "FlushDns" "Vidage du cache DNS Windows..." $s "Vider cache DNS" })
    $script:Ui.BtnNetActFlushDns = $btnFlushDns

    $btnRenewDhcp = New-Object System.Windows.Controls.Button
    $btnRenewDhcp.Name = "BtnNetActRenewDhcp"; $btnRenewDhcp.Content = "Renouveler bail DHCP"
    $btnRenewDhcp.Style = $Window.FindResource("SecondaryButtonStyle"); $btnRenewDhcp.FontSize = 12
    $btnRenewDhcp.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $btnRenewDhcp.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnRenewDhcp.Tag = $runQuickNetAct
    $btnRenewDhcp.Add_Click({ param($s,$e) & $s.Tag "RenewDhcp" "Renouvellement du bail DHCP (ipconfig /release & /renew)..." $s "Renouveler bail DHCP" })
    $script:Ui.BtnNetActRenewDhcp = $btnRenewDhcp

    $btnResetTcp = New-Object System.Windows.Controls.Button
    $btnResetTcp.Name = "BtnNetActResetTcp"; $btnResetTcp.Content = "⚠ Reset TCP/IP + Winsock"
    $btnResetTcp.Style = $Window.FindResource("SecondaryButtonStyle"); $btnResetTcp.FontSize = 12
    $btnResetTcp.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $btnResetTcp.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnResetTcp.Tag = $runQuickNetAct
    $btnResetTcp.Add_Click({
        param($s, $e)
        if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
            $ans = [System.Windows.MessageBox]::Show(
                "Confirmez-vous la réinitialisation complète de la pile TCP/IP et de Winsock (netsh int ip reset + netsh winsock reset) ?`n`nUn redémarrage du poste sera recommandé pour appliquer intégralement la remise à zéro.",
                "Reset TCP/IP + Winsock — $script:AppNom",
                "YesNo",
                "Warning"
            )
            if ($ans -ne "Yes") { return }
        }
        & $s.Tag "ResetTcpWinsock" "Réinitialisation TCP/IP + Winsock en cours..." $s "⚠ Reset TCP/IP + Winsock"
    })
    $script:Ui.BtnNetActResetTcp = $btnResetTcp

    $btnWifiKeys = New-Object System.Windows.Controls.Button
    $btnWifiKeys.Name = "BtnNetActWifiKeys"; $btnWifiKeys.Content = "Afficher clés Wi-Fi enregistrées"
    $btnWifiKeys.Style = $Window.FindResource("SecondaryButtonStyle"); $btnWifiKeys.FontSize = 12
    $btnWifiKeys.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6); $btnWifiKeys.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $btnWifiKeys.Tag = $runQuickNetAct
    $btnWifiKeys.Add_Click({ param($s,$e) & $s.Tag "ShowWifiKeys" "Extraction des profils et clés Wi-Fi enregistrés (netsh wlan)..." $s "Afficher clés Wi-Fi enregistrées" })
    $script:Ui.BtnNetActWifiKeys = $btnWifiKeys

    [void]$wpQa.Children.Add($btnFlushDns); [void]$wpQa.Children.Add($btnRenewDhcp); [void]$wpQa.Children.Add($btnResetTcp); [void]$wpQa.Children.Add($btnWifiKeys)
    [void]$spQa.Children.Add($wpQa)
    $qaCard.Child = $spQa
    [void]$cfgView.Children.Add($qaCard)

    # Zone de retour / résultat (Collapsed par défaut — affiche confirmations, logs DHCP ou clés Wi-Fi)
    $outCard = New-UiCard -Margin "0,0,0,12"
    $outCard.Name       = "NetCfgOutputCard"
    $outCard.Visibility = "Collapsed"
    $outCard.Padding    = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $spOut = New-Object System.Windows.Controls.StackPanel

    $gOutH = New-Object System.Windows.Controls.Grid
    $oh0 = New-Object System.Windows.Controls.ColumnDefinition; $oh0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $oh1 = New-Object System.Windows.Controls.ColumnDefinition; $oh1.Width = [System.Windows.GridLength]::Auto
    [void]$gOutH.ColumnDefinitions.Add($oh0); [void]$gOutH.ColumnDefinitions.Add($oh1)

    $tbOutT = New-AppleText -Text "Résultat" -Size 13 -Weight "SemiBold" -ColorKey "GreenBrush"
    $tbOutT.VerticalAlignment = "Center"
    $script:Ui.TxtNetCfgOutTitle = $tbOutT
    [System.Windows.Controls.Grid]::SetColumn($tbOutT, 0); [void]$gOutH.Children.Add($tbOutT)

    $spOutBtns = New-Object System.Windows.Controls.StackPanel; $spOutBtns.Orientation = "Horizontal"
    $btnOutCopy = New-Object System.Windows.Controls.Button
    $btnOutCopy.Name = "BtnNetCfgOutCopy"; $btnOutCopy.Content = "Copier"
    $btnOutCopy.Style = $Window.FindResource("CopySmallButtonStyle"); $btnOutCopy.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
    $btnOutCopy.Add_Click({
        param($s, $e)
        if (-not [string]::IsNullOrWhiteSpace([string]$s.Tag)) {
            try { [System.Windows.Clipboard]::SetText([string]$s.Tag); $s.Content = "✓ Copié" } catch {}
        }
    })
    $script:Ui.BtnNetCfgOutCopy = $btnOutCopy
    $btnOutClose = New-Object System.Windows.Controls.Button
    $btnOutClose.Content = "×"; $btnOutClose.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnOutClose.FontSize = 13; $btnOutClose.Padding = New-Object System.Windows.Thickness(7, 1, 7, 1)
    $btnOutClose.Add_Click({ if ($script:Ui.NetCfgOutputCard) { $script:Ui.NetCfgOutputCard.Visibility = "Collapsed" } })
    [void]$spOutBtns.Children.Add($btnOutCopy); [void]$spOutBtns.Children.Add($btnOutClose)
    [System.Windows.Controls.Grid]::SetColumn($spOutBtns, 1); [void]$gOutH.Children.Add($spOutBtns)
    [void]$spOut.Children.Add($gOutH)

    $tbOutM = New-AppleText -Text "" -Size 12 -ColorKey "TextPrimaryBrush" -Margin "0,4,0,0"
    $tbOutM.TextWrapping = "Wrap"
    $script:Ui.TxtNetCfgOutMsg = $tbOutM
    [void]$spOut.Children.Add($tbOutM)

    $tbOutD = New-Object System.Windows.Controls.TextBox
    $tbOutD.Name       = "TxtNetCfgOutDetail"
    $tbOutD.Style      = $Window.FindResource("DarkTextBoxStyle")
    $tbOutD.IsReadOnly = $true
    $tbOutD.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
    $tbOutD.FontSize   = 11.5
    $tbOutD.MaxHeight  = 210
    $tbOutD.Margin     = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $tbOutD.TextWrapping = "NoWrap"
    $tbOutD.VerticalScrollBarVisibility   = "Auto"
    $tbOutD.HorizontalScrollBarVisibility = "Auto"
    $tbOutD.Visibility = "Collapsed"
    $script:Ui.TxtNetCfgOutDetail = $tbOutD
    [void]$spOut.Children.Add($tbOutD)

    $outCard.Child = $spOut
    $script:Ui.NetCfgOutputCard = $outCard
    [void]$cfgView.Children.Add($outCard)

    Set-NetworkConfigIpv4ModeUi -Mode "DHCP"
    Set-NetworkConfigDnsPresetUi -PresetKey "Custom"

    if (-not $env:TROUSSE_GUI_VALIDATE_ONLY) {
        Refresh-NetworkConfigAdapters
    }
}
