# Module UI : View.OneClick.ps1 — Cockpit Accueil Unifie « Poste & Diag » (v9.5)

function Show-ViewOneClick {
    param(
        [ValidateSet("", "Synthese", "Pc3D", "Details")][string]$Mode = ""
    )
    Set-ActiveNavButton $BtnNavOneClick
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    if ($null -ne $script:CachedOneClickView) {
        $script:CachedOneClickView.Visibility = "Visible"
        $ocRapDirCache = if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) { Join-Path $script:AppRoot "Rapports" } else { Join-Path $env:LOCALAPPDATA "DiagTrame" }
        if ($script:Ui.BtnOneClickRestoreDisabled) {
            $script:Ui.BtnOneClickRestoreDisabled.Visibility = if (Test-Path -LiteralPath (Join-Path $ocRapDirCache "OneClick-DisabledItems.json")) { "Visible" } else { "Collapsed" }
        }
        [void]$ContentHost.Children.Add($script:CachedOneClickView)
        if (-not [string]::IsNullOrWhiteSpace($Mode)) {
            Set-DiagViewMode -Mode $Mode
        }
        Update-AdminHeaderVisibility
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    $root = New-Object System.Windows.Controls.Grid
    $root.Name                = "OneClickView"
    $root.HorizontalAlignment = "Stretch"
    $script:Ui.OneClickView   = $root

    # Conteneur fluide (dimensionné proportionnellement par ContentHost jusqu'à 1680 px)
    $centerHost = New-Object System.Windows.Controls.StackPanel
    $centerHost.Name                = "OneClickCenterHost"
    $centerHost.HorizontalAlignment = "Stretch"
    [void]$root.Children.Add($centerHost)

    # ==========================================================================
    # A. BANDEAU SUPERIEUR D'ACTION : Identité compacte + Switch 3 modes + Symptôme + 3 CTA
    # ==========================================================================
    $topActionCard = New-UiCard -Margin "0,0,0,12"
    $topActionCard.Name    = "CockpitTopActionBanner"
    $topActionCard.Padding = New-Object System.Windows.Thickness(16, 12, 16, 12)
    $spTopBanner = New-Object System.Windows.Controls.StackPanel

    # Ligne 1 : Titre « Poste & Diag » + Pilule Identité machine | Sélecteur compact 3 modes à droite
    $hdrGrid = New-Object System.Windows.Controls.Grid
    $hdrGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $hgTop0 = New-Object System.Windows.Controls.ColumnDefinition; $hgTop0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hgTop1 = New-Object System.Windows.Controls.ColumnDefinition; $hgTop1.Width = [System.Windows.GridLength]::Auto
    [void]$hdrGrid.ColumnDefinitions.Add($hgTop0); [void]$hdrGrid.ColumnDefinitions.Add($hgTop1)

    $hdrLeftWrap = New-Object System.Windows.Controls.WrapPanel
    $hdrLeftWrap.Orientation = "Horizontal"
    $hdrLeftWrap.VerticalAlignment = "Center"

    $tCockpit = New-AppleText -Text "Poste & Diag" -Size 19 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,12,2"
    $tCockpit.VerticalAlignment = "Center"
    [void]$hdrLeftWrap.Children.Add($tCockpit)

    # Hôte de la pilule compacte Identité machine (Nom PC • OS • IP + Copier + ▾)
    $idHost = New-Object System.Windows.Controls.StackPanel
    $idHost.Name              = "IdentityCardHost"
    $idHost.VerticalAlignment = "Center"
    $idHost.Margin            = New-Object System.Windows.Thickness(0, 0, 8, 2)
    $script:Ui.IdentityCardHost = $idHost
    [void]$hdrLeftWrap.Children.Add($idHost)

    [System.Windows.Controls.Grid]::SetColumn($hdrLeftWrap, 0)
    [void]$hdrGrid.Children.Add($hdrLeftWrap)

    # Sélecteur compact en haut à droite : Cockpit Synthèse | Vue 3D PC | Détails & Journaux
    $modeSwitchFrame = New-Object System.Windows.Controls.Border
    $modeSwitchFrame.Name            = "CockpitModeSwitcher"
    $modeSwitchFrame.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $modeSwitchFrame.BorderThickness = New-Object System.Windows.Thickness(1)
    $modeSwitchFrame.Padding         = New-Object System.Windows.Thickness(3)
    $modeSwitchFrame.VerticalAlignment = "Center"
    $modeSwitchFrame.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $modeSwitchFrame.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

    $viewSwitch = New-Object System.Windows.Controls.StackPanel
    $viewSwitch.Name        = "DiagViewMicroSwitch"
    $viewSwitch.Orientation = "Horizontal"

    $bViewS = New-Object System.Windows.Controls.Button
    $bViewS.Name    = "BtnViewSynth"
    $bViewS.Content = "Cockpit Synthèse"
    $bViewS.Style   = $Window.FindResource("SegmentedButtonStyle")
    $bViewS.Height  = 27; $bViewS.FontSize = 11.5
    $bViewS.Padding = New-Object System.Windows.Thickness(10, 0, 10, 0)
    $bViewS.Margin  = New-Object System.Windows.Thickness(0, 0, 2, 0)

    $bViewPc3D = New-Object System.Windows.Controls.Button
    $bViewPc3D.Name    = "BtnViewPc3D"
    $bViewPc3D.Content = "Vue 3D PC"
    $bViewPc3D.Style   = $Window.FindResource("SegmentedButtonStyle")
    $bViewPc3D.Height  = 27; $bViewPc3D.FontSize = 11.5
    $bViewPc3D.Padding = New-Object System.Windows.Thickness(10, 0, 10, 0)
    $bViewPc3D.Margin  = New-Object System.Windows.Thickness(0, 0, 2, 0)

    $bViewD = New-Object System.Windows.Controls.Button
    $bViewD.Name    = "BtnViewDetails"
    $bViewD.Content = "Détails & Journaux"
    $bViewD.Style   = $Window.FindResource("SegmentedButtonStyle")
    $bViewD.Height  = 27; $bViewD.FontSize = 11.5
    $bViewD.Padding = New-Object System.Windows.Thickness(10, 0, 10, 0)

    [void]$viewSwitch.Children.Add($bViewS)
    [void]$viewSwitch.Children.Add($bViewPc3D)
    [void]$viewSwitch.Children.Add($bViewD)
    $script:Ui.BtnViewSynth   = $bViewS
    $script:Ui.BtnViewPc3D    = $bViewPc3D
    $script:Ui.BtnViewDetails = $bViewD
    $bViewS.Add_Click({    Set-DiagViewMode -Mode "Synthese" })
    $bViewPc3D.Add_Click({ Set-DiagViewMode -Mode "Pc3D" })
    $bViewD.Add_Click({    Set-DiagViewMode -Mode "Details" })

    $modeSwitchFrame.Child = $viewSwitch
    [System.Windows.Controls.Grid]::SetColumn($modeSwitchFrame, 1)
    [void]$hdrGrid.Children.Add($modeSwitchFrame)
    [void]$spTopBanner.Children.Add($hdrGrid)

    # Tiroir identité machine 3 colonnes (replié par défaut sous la ligne 1)
    $idDrawerHost = New-Object System.Windows.Controls.StackPanel
    $idDrawerHost.Name = "IdentityDetailsDrawerHost"
    $script:Ui.IdentityDetailsDrawerHost = $idDrawerHost
    [void]$spTopBanner.Children.Add($idDrawerHost)

    # Ligne 2 : Barre symptôme (Search-DiagTrameKnowledge / IA) + bouton primaire unique (Lancer le Diagnostic)
    $cmdBarGrid = New-Object System.Windows.Controls.Grid
    $cmdBarGrid.Name = "CockpitCommandBar"
    $script:Ui.CockpitCommandBar = $cmdBarGrid

    $spotWrap = New-Object System.Windows.Controls.Border
    $spotWrap.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "InputBgBrush")
    $spotWrap.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $spotWrap.BorderThickness = New-Object System.Windows.Thickness(1)
    $spotWrap.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $spotWrap.Padding         = New-Object System.Windows.Thickness(11, 4, 4, 4)

    $spGrid = New-Object System.Windows.Controls.Grid
    $sc0 = New-Object System.Windows.Controls.ColumnDefinition; $sc0.Width = New-Object System.Windows.GridLength(22)
    $sc1 = New-Object System.Windows.Controls.ColumnDefinition; $sc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $sc2 = New-Object System.Windows.Controls.ColumnDefinition; $sc2.Width = [System.Windows.GridLength]::Auto
    [void]$spGrid.ColumnDefinitions.Add($sc0); [void]$spGrid.ColumnDefinitions.Add($sc1); [void]$spGrid.ColumnDefinitions.Add($sc2)

    $spIc = New-Object System.Windows.Controls.TextBlock
    $spIc.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets"); $spIc.Text = [char]0xE721; $spIc.FontSize = 13.5; $spIc.VerticalAlignment = "Center"
    $spIc.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush")
    [System.Windows.Controls.Grid]::SetColumn($spIc, 0); [void]$spGrid.Children.Add($spIc)

    $inputHost = New-Object System.Windows.Controls.Grid; $inputHost.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $lblPh = New-AppleText -Text "Décrire un symptôme client..." -Size 12.5 -ColorKey "TextSecondaryBrush"
    $lblPh.VerticalAlignment = "Center"; $lblPh.IsHitTestVisible = $false; $lblPh.Margin = New-Object System.Windows.Thickness(2, 0, 0, 0)
    $tbSpot = New-Object System.Windows.Controls.TextBox
    $tbSpot.Name = "TxtSymptomSearch"
    $tbSpot.Background = [System.Windows.Media.Brushes]::Transparent; $tbSpot.BorderThickness = New-Object System.Windows.Thickness(0)
    $tbSpot.FontSize = 12.5; $tbSpot.VerticalAlignment = "Center"
    $tbSpot.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush")
    $tbSpot.SetResourceReference([System.Windows.Controls.TextBox]::CaretBrushProperty, "AccentBrush")
    $script:Ui.SpotlightInput = $tbSpot
    $script:Ui.SpotlightPh    = $lblPh
    $tbSpot.Add_TextChanged({ $script:Ui.SpotlightPh.Visibility = if ([string]::IsNullOrEmpty($script:Ui.SpotlightInput.Text)) { "Visible" } else { "Collapsed" } })
    [void]$inputHost.Children.Add($lblPh); [void]$inputHost.Children.Add($tbSpot)
    [System.Windows.Controls.Grid]::SetColumn($inputHost, 1); [void]$spGrid.Children.Add($inputHost)

    $btnSpotIa = New-Object System.Windows.Controls.Button
    $btnSpotIa.Name    = "BtnSpotIa"
    $btnSpotIa.Content = "Analyser"
    $btnSpotIa.ToolTip = "Rechercher dans la base de connaissances (Search-DiagTrameKnowledge) et analyser avec l'IA"
    $btnSpotIa.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnSpotIa.FontSize = 11.5; $btnSpotIa.Padding = New-Object System.Windows.Thickness(11, 5, 11, 5)
    $script:Ui.BtnSpotIa = $btnSpotIa
    [System.Windows.Controls.Grid]::SetColumn($btnSpotIa, 2); [void]$spGrid.Children.Add($btnSpotIa)
    $spotWrap.Child = $spGrid
    $script:Ui.CockpitSymptomBox = $spotWrap

    # Bouton primaire unique (Maintenance et Audit PME sont accessibles dans leurs cartes dédiées + Ctrl+K)
    $ctaActionsSp = New-Object System.Windows.Controls.StackPanel
    $ctaActionsSp.Name        = "CockpitPrimaryActionsBar"
    $ctaActionsSp.Orientation = "Horizontal"
    $ctaActionsSp.VerticalAlignment = "Center"
    $script:Ui.CockpitPrimaryActionsBar = $ctaActionsSp

    $btnRunDiag = New-Object System.Windows.Controls.Button
    $btnRunDiag.Name     = "BtnRunDiagnosticIa"
    $btnRunDiag.Content  = "Lancer le Diagnostic"
    $btnRunDiag.ToolTip  = "Lance le diagnostic complet parallèle (Matériel, Services & Logs, Réseau, Synthèse)"
    $btnRunDiag.Style    = $Window.FindResource("PrimaryButtonStyle")
    $btnRunDiag.FontSize = 12.5
    $btnRunDiag.Height   = 34
    $btnRunDiag.Padding  = New-Object System.Windows.Thickness(16, 0, 16, 0)
    $btnRunDiag.Margin   = New-Object System.Windows.Thickness(0)
    $btnRunDiag.Add_Click({
        Set-DiagViewMode -Mode "Synthese"
        Invoke-DiagnosticExpressScan -ForceIaAfter
    })
    $script:Ui.BtnRunDiagnosticIa = $btnRunDiag
    [void]$ctaActionsSp.Children.Add($btnRunDiag)

    [void]$cmdBarGrid.Children.Add($spotWrap)
    [void]$cmdBarGrid.Children.Add($ctaActionsSp)
    [void]$spTopBanner.Children.Add($cmdBarGrid)

    $topActionCard.Child = $spTopBanner
    [void]$centerHost.Children.Add($topActionCard)

    # ==========================================================================
    # B. INSTANCIATION DES BLOCS DIAGNOSTIC PARTAGES (LiveBanner, Offline, Synthèse, 3D, Détails)
    # ==========================================================================
    $diagWidgets = New-CockpitDiagnosticWidgets

    # ==========================================================================
    # C. CONTENEUR MODE 1 : COCKPIT SYNTHESE (VUE PRINCIPALE UNIFIEE)
    # ==========================================================================
    $synthContainer = New-Object System.Windows.Controls.StackPanel
    $synthContainer.Name = "DiagSynthContainer"
    $script:Ui.DiagSynthContainer = $synthContainer

    # Bandeau Stepper 4 étapes en direct (Collapsed au repos)
    [void]$synthContainer.Children.Add($diagWidgets.LiveBanner)

    # Zone résultats symptôme (Search-DiagTrameKnowledge + IA)
    $script:Ui.SpotlightIaPanel = New-Object System.Windows.Controls.StackPanel
    [void]$synthContainer.Children.Add($script:Ui.SpotlightIaPanel)

    $runSpotlight = {
        Set-DiagViewMode -Mode "Synthese"
        $q = if ($script:Ui.SpotlightInput) { $script:Ui.SpotlightInput.Text.Trim() } else { "" }
        Invoke-SymptomAiAnalysis -Query $q -TargetPanel $script:Ui.SpotlightIaPanel
    }
    $btnSpotIa.Tag = $runSpotlight
    $btnSpotIa.Add_Click({ param($s, $e) & $s.Tag })
    $tbSpot.Tag = $runSpotlight
    $tbSpot.Add_KeyDown({ param($s, $e) if ($e.Key -eq [System.Windows.Input.Key]::Enter) { $e.Handled = $true; & $s.Tag } })

    # Zone comparatif Snapshot Avant / Après (vide au repos)
    $script:Ui.SnapshotCompareHost = New-Object System.Windows.Controls.StackPanel
    [void]$synthContainer.Children.Add($script:Ui.SnapshotCompareHost)
    Render-SnapshotComparisonPanel

    # ==========================================================================
    # D. GRILLE CENTRALE RESPONSIVE 2 COLONNES (1.25* / 1* dès 1280 px, empilée sous 1280 px)
    # ==========================================================================

    # --- COLONNE GAUCHE (1.25*) : État Santé & Matériel en direct + Windows hors-ligne ---
    $leftColStack = New-Object System.Windows.Controls.StackPanel
    $leftColStack.Name = "CockpitLeftColumn"

    $script:Ui.IntegrityDashHost = New-Object System.Windows.Controls.StackPanel
    [void]$leftColStack.Children.Add($script:Ui.IntegrityDashHost)
    if ($script:LastIntegrityData) {
        Render-HardwareIntegrityDashboard -Data $script:LastIntegrityData
    } else {
        Render-HardwareIntegrityDashboard -Loading
    }

    [void]$leftColStack.Children.Add($diagWidgets.OfflineCard)

    # --- COLONNE DROITE (1*) : Carte Maintenance (Jauge + 4 switches + Accordéon 7 étapes intégré) + Audit Rapide PME ---
    $rightColStack = New-Object System.Windows.Controls.StackPanel
    $rightColStack.Name = "CockpitRightColumn"

    # 1. CARTE MAINTENANCE UNIFIEE (sans cadre séparé vide pour les 7 étapes)
    $maintCard = New-UiCard -Margin "0,0,0,12"
    $maintCard.Name         = "OneClickMaintenanceCard"
    $maintCard.CornerRadius = New-Object System.Windows.CornerRadius(14)
    $maintCard.Padding      = New-Object System.Windows.Thickness(15, 13, 15, 12)
    $spMaint = New-Object System.Windows.Controls.StackPanel

    $heroGrid = New-Object System.Windows.Controls.Grid
    $heroGrid.HorizontalAlignment = "Stretch"
    $heroGrid.Margin              = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $hg0 = New-Object System.Windows.Controls.ColumnDefinition; $hg0.Width = [System.Windows.GridLength]::Auto
    $hg1 = New-Object System.Windows.Controls.ColumnDefinition; $hg1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    [void]$heroGrid.ColumnDefinitions.Add($hg0); [void]$heroGrid.ColumnDefinitions.Add($hg1)

    # Jauge circulaire vectorielle 170x170 dans un Viewbox 126x126 (conserve Center=85, Radius=68 et tous les FindName/Storyboards)
    $gaugeBtnXaml = @'
<Button xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Name="BtnOneClickGauge"
        Width="170" Height="170"
        Cursor="Hand"
        FocusVisualStyle="{x:Null}"
        UseLayoutRounding="True"
        SnapsToDevicePixels="True"
        ToolTip="Cliquer pour lancer la maintenance &amp; conformité poste">
    <Button.Template>
        <ControlTemplate TargetType="Button">
            <Grid x:Name="GaugeRoot" Width="170" Height="170"
                  RenderTransformOrigin="0.5,0.5"
                  UseLayoutRounding="True" SnapsToDevicePixels="True">
                <Grid.RenderTransform>
                    <ScaleTransform x:Name="GaugeHoverScale" ScaleX="1" ScaleY="1"/>
                </Grid.RenderTransform>
                <Ellipse Width="170" Height="170" Fill="Transparent"/>
                <Ellipse x:Name="GaugeInnerDisc" Width="150" Height="150"
                         HorizontalAlignment="Center" VerticalAlignment="Center"
                         Fill="{DynamicResource CardSubtleBgBrush}"
                         Stroke="{DynamicResource BorderBrush}" StrokeThickness="1.2"/>
                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter TargetName="GaugeInnerDisc" Property="Stroke" Value="{DynamicResource AccentBrush}"/>
                    <Setter TargetName="GaugeInnerDisc" Property="StrokeThickness" Value="2"/>
                    <Trigger.EnterActions>
                        <BeginStoryboard>
                            <Storyboard>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleX" To="1.04" Duration="0:0:0.18">
                                    <DoubleAnimation.EasingFunction>
                                        <CubicEase EasingMode="EaseOut"/>
                                    </DoubleAnimation.EasingFunction>
                                </DoubleAnimation>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleY" To="1.04" Duration="0:0:0.18">
                                    <DoubleAnimation.EasingFunction>
                                        <CubicEase EasingMode="EaseOut"/>
                                    </DoubleAnimation.EasingFunction>
                                </DoubleAnimation>
                            </Storyboard>
                        </BeginStoryboard>
                    </Trigger.EnterActions>
                    <Trigger.ExitActions>
                        <BeginStoryboard>
                            <Storyboard>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleX" To="1.0" Duration="0:0:0.18">
                                    <DoubleAnimation.EasingFunction>
                                        <CubicEase EasingMode="EaseOut"/>
                                    </DoubleAnimation.EasingFunction>
                                </DoubleAnimation>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleY" To="1.0" Duration="0:0:0.18">
                                    <DoubleAnimation.EasingFunction>
                                        <CubicEase EasingMode="EaseOut"/>
                                    </DoubleAnimation.EasingFunction>
                                </DoubleAnimation>
                            </Storyboard>
                        </BeginStoryboard>
                    </Trigger.ExitActions>
                </Trigger>
                <Trigger Property="IsPressed" Value="True">
                    <Setter TargetName="GaugeRoot" Property="Opacity" Value="0.90"/>
                </Trigger>
                <Trigger Property="IsEnabled" Value="False">
                    <Setter TargetName="GaugeInnerDisc" Property="Stroke" Value="{DynamicResource BorderBrush}"/>
                    <Setter TargetName="GaugeInnerDisc" Property="StrokeThickness" Value="1.2"/>
                    <Trigger.EnterActions>
                        <BeginStoryboard>
                            <Storyboard>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleX" To="1.0" Duration="0:0:0.14"/>
                                <DoubleAnimation Storyboard.TargetName="GaugeHoverScale" Storyboard.TargetProperty="ScaleY" To="1.0" Duration="0:0:0.14"/>
                            </Storyboard>
                        </BeginStoryboard>
                    </Trigger.EnterActions>
                </Trigger>
            </ControlTemplate.Triggers>
        </ControlTemplate>
    </Button.Template>
    <Grid x:Name="GaugeVisualHost" Width="170" Height="170"
          RenderTransformOrigin="0.5,0.5"
          UseLayoutRounding="True" SnapsToDevicePixels="True">
        <Grid.RenderTransform>
            <ScaleTransform ScaleX="1" ScaleY="1"/>
        </Grid.RenderTransform>
        <Canvas Width="170" Height="170" UseLayoutRounding="True" SnapsToDevicePixels="True">
            <Ellipse x:Name="GaugeHaloRing" Width="162" Height="162" Canvas.Left="4" Canvas.Top="4"
                     Stroke="{DynamicResource AccentBrush}" StrokeThickness="2" Opacity="0.22"/>
            <Ellipse x:Name="GaugeTrack" Width="136" Height="136" Canvas.Left="17" Canvas.Top="17"
                     Stroke="{DynamicResource BorderBrush}" StrokeThickness="10" Opacity="0.55"/>
            <Path x:Name="OneClickArcPath" StrokeThickness="10"
                  StrokeStartLineCap="Round" StrokeEndLineCap="Round">
                <Path.Stroke>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                        <GradientStop Color="#38BDF8" Offset="0.0"/>
                        <GradientStop Color="#0A84FF" Offset="0.55"/>
                        <GradientStop Color="#2563EB" Offset="1.0"/>
                    </LinearGradientBrush>
                </Path.Stroke>
            </Path>
            <Canvas x:Name="GaugeOrbitLayer" Width="170" Height="170"
                    RenderTransformOrigin="0.5,0.5" Visibility="Collapsed">
                <Canvas.RenderTransform>
                    <RotateTransform Angle="0"/>
                </Canvas.RenderTransform>
                <Path Data="M 85,6 A 79,79 0 0 1 149.71,39.69"
                      StrokeThickness="2.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round">
                    <Path.Stroke>
                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                            <GradientStop Color="#000A84FF" Offset="0.0"/>
                            <GradientStop Color="#CC0A84FF" Offset="0.65"/>
                            <GradientStop Color="#FF38BDF8" Offset="1.0"/>
                        </LinearGradientBrush>
                    </Path.Stroke>
                </Path>
                <Ellipse Width="6" Height="6" Canvas.Left="146.71" Canvas.Top="36.69" Fill="#38BDF8"/>
            </Canvas>
        </Canvas>
        <StackPanel HorizontalAlignment="Center" VerticalAlignment="Center">
            <TextBlock x:Name="TxtOneClickPct" Text="0 %" FontSize="32" FontWeight="Bold"
                       HorizontalAlignment="Center" Foreground="{DynamicResource TextPrimaryBrush}"/>
            <TextBlock x:Name="TxtOneClickGaugeSub" Text="Démarrer" FontSize="12.5" FontWeight="SemiBold"
                       HorizontalAlignment="Center" Margin="0,2,0,0" Foreground="{DynamicResource AccentBrush}"/>
        </StackPanel>
    </Grid>
</Button>
'@
    $btnGauge        = [System.Windows.Markup.XamlReader]::Parse($gaugeBtnXaml)
    $gaugeVisualHost = $btnGauge.FindName("GaugeVisualHost")
    $haloRing        = $btnGauge.FindName("GaugeHaloRing")
    $arcPath         = $btnGauge.FindName("OneClickArcPath")
    $orbitLayer      = $btnGauge.FindName("GaugeOrbitLayer")
    $tbPct           = $btnGauge.FindName("TxtOneClickPct")
    $tbSub           = $btnGauge.FindName("TxtOneClickGaugeSub")

    $arcPath.Data = New-IntegrityArcGeometry -Score 0 -Center 85.0 -Radius 68.0
    $script:Ui.BtnOneClickGauge        = $btnGauge
    $script:Ui.OneClickGaugeVisualHost = $gaugeVisualHost
    $script:Ui.OneClickGaugeHaloRing   = $haloRing
    $script:Ui.OneClickArcPath         = $arcPath
    $script:Ui.OneClickArcBlueBrush    = $arcPath.Stroke
    $script:Ui.OneClickGaugeOrbitLayer = $orbitLayer
    $script:Ui.TxtOneClickPct          = $tbPct
    $script:Ui.TxtOneClickGaugeSub     = $tbSub
    $script:Ui.OneClickGaugeAnimState  = "Idle"

    # Storyboard 1 : Pulsation douce au repos
    $sbIdlePulse = New-Object System.Windows.Media.Animation.Storyboard
    $idleAnim    = New-Object System.Windows.Media.Animation.DoubleAnimation
    $idleAnim.From           = 0.14
    $idleAnim.To             = 0.50
    $idleAnim.Duration       = New-Object System.Windows.Duration([TimeSpan]::FromSeconds(1.6))
    $idleAnim.AutoReverse    = $true
    $idleAnim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $idleEase                = New-Object System.Windows.Media.Animation.SineEase
    $idleEase.EasingMode     = [System.Windows.Media.Animation.EasingMode]::EaseInOut
    $idleAnim.EasingFunction = $idleEase
    [System.Windows.Media.Animation.Storyboard]::SetTarget($idleAnim, $haloRing)
    [System.Windows.Media.Animation.Storyboard]::SetTargetProperty($idleAnim, (New-Object System.Windows.PropertyPath("Opacity")))
    [void]$sbIdlePulse.Children.Add($idleAnim)
    $script:Ui.OneClickSbIdlePulse = $sbIdlePulse

    # Storyboard 2 : Indicateur orbital rotatif
    $sbOrbit   = New-Object System.Windows.Media.Animation.Storyboard
    $orbitAnim = New-Object System.Windows.Media.Animation.DoubleAnimation
    $orbitAnim.From           = 0.0
    $orbitAnim.To             = 360.0
    $orbitAnim.Duration       = New-Object System.Windows.Duration([TimeSpan]::FromSeconds(1.5))
    $orbitAnim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    [System.Windows.Media.Animation.Storyboard]::SetTarget($orbitAnim, $orbitLayer)
    [System.Windows.Media.Animation.Storyboard]::SetTargetProperty($orbitAnim, (New-Object System.Windows.PropertyPath("(UIElement.RenderTransform).(RotateTransform.Angle)")))
    [void]$sbOrbit.Children.Add($orbitAnim)
    $script:Ui.OneClickSbOrbit = $sbOrbit

    # Storyboard 3 : Rebond de fin 100 %
    $sbCompleteBounce = New-Object System.Windows.Media.Animation.Storyboard
    $backEase         = New-Object System.Windows.Media.Animation.BackEase
    $backEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $backEase.Amplitude  = 0.55
    foreach ($scaleProp in @("(UIElement.RenderTransform).(ScaleTransform.ScaleX)", "(UIElement.RenderTransform).(ScaleTransform.ScaleY)")) {
        $bAnim = New-Object System.Windows.Media.Animation.DoubleAnimation
        $bAnim.From           = 0.92
        $bAnim.To             = 1.0
        $bAnim.Duration       = New-Object System.Windows.Duration([TimeSpan]::FromSeconds(0.48))
        $bAnim.EasingFunction = $backEase
        [System.Windows.Media.Animation.Storyboard]::SetTarget($bAnim, $gaugeVisualHost)
        [System.Windows.Media.Animation.Storyboard]::SetTargetProperty($bAnim, (New-Object System.Windows.PropertyPath($scaleProp)))
        [void]$sbCompleteBounce.Children.Add($bAnim)
    }
    $doneHaloAnim = New-Object System.Windows.Media.Animation.DoubleAnimation
    $doneHaloAnim.From     = 0.85
    $doneHaloAnim.To       = 0.28
    $doneHaloAnim.Duration = New-Object System.Windows.Duration([TimeSpan]::FromSeconds(0.55))
    $doneHaloEase          = New-Object System.Windows.Media.Animation.CubicEase
    $doneHaloEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $doneHaloAnim.EasingFunction = $doneHaloEase
    [System.Windows.Media.Animation.Storyboard]::SetTarget($doneHaloAnim, $haloRing)
    [System.Windows.Media.Animation.Storyboard]::SetTargetProperty($doneHaloAnim, (New-Object System.Windows.PropertyPath("Opacity")))
    [void]$sbCompleteBounce.Children.Add($doneHaloAnim)
    $script:Ui.OneClickSbCompleteBounce = $sbCompleteBounce

    $btnGauge.Add_Click({
        if (-not $script:OneClickRunning) {
            Import-DiagTrameModules -Names @("Audit", "Scoring", "HardwareHealth", "LocalSecurity", "AI")
            Invoke-OneClickMaintenance
        }
    })
    try { $sbIdlePulse.Begin($gaugeVisualHost, $true) } catch {}

    $gaugeVb = New-Object System.Windows.Controls.Viewbox
    $gaugeVb.Width   = 118
    $gaugeVb.Height  = 118
    $gaugeVb.Stretch = [System.Windows.Media.Stretch]::Uniform
    $gaugeVb.Margin  = New-Object System.Windows.Thickness(2, 2, 14, 2)
    $gaugeVb.VerticalAlignment = "Center"
    $gaugeVb.Child   = $btnGauge
    [System.Windows.Controls.Grid]::SetColumn($gaugeVb, 0)
    [void]$heroGrid.Children.Add($gaugeVb)

    # Colonne texte & boutons à droite de la jauge
    $heroRight = New-Object System.Windows.Controls.StackPanel
    $heroRight.VerticalAlignment   = "Center"
    $heroRight.HorizontalAlignment = "Stretch"

    [void]$heroRight.Children.Add((New-AppleText -Text "Maintenance & Conformité" -Size 15 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$heroRight.Children.Add((New-AppleText -Text "Nettoyage, RAM, disque, MAJ, Defender & pilotes" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,4"))

    $ocRapDirInit = if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) { Join-Path $script:AppRoot "Rapports" } else { Join-Path $env:LOCALAPPDATA "DiagTrame" }
    $lastRunInitPath = Join-Path $ocRapDirInit "OneClick-LastRun.json"
    $lastRunText = "Aucune maintenance enregistrée sur ce poste"
    if (Test-Path -LiteralPath $lastRunInitPath) {
        try {
            $lrData = [System.IO.File]::ReadAllText($lastRunInitPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($lrData -and $lrData.PSObject.Properties["LastRunLabel"] -and (-not [string]::IsNullOrWhiteSpace($lrData.LastRunLabel))) {
                $lastRunText = "Dernière : $($lrData.LastRunLabel)"
            } elseif ($lrData -and $lrData.PSObject.Properties["LastRunIso"] -and (-not [string]::IsNullOrWhiteSpace($lrData.LastRunIso))) {
                $dtLr = [DateTime]::Parse($lrData.LastRunIso)
                $lastRunText = "Dernière : $($dtLr.ToString("dd/MM/yyyy 'à' HH:mm"))"
            }
        } catch {}
    }

    $tbStatus = New-AppleText -Text $lastRunText -Size 11 -Weight "Medium" -ColorKey "TextSecondaryBrush" -Margin "0,0,0,7"
    $tbStatus.TextWrapping = "Wrap"
    $script:Ui.TxtOneClickStatus = $tbStatus
    [void]$heroRight.Children.Add($tbStatus)

    $ctaRow = New-Object System.Windows.Controls.WrapPanel
    $ctaRow.Orientation = "Horizontal"

    $btnStart = New-Object System.Windows.Controls.Button
    $btnStart.Name       = "BtnOneClickStart"
    $btnStart.Content    = "Lancer la maintenance"
    $btnStart.Style      = $Window.FindResource("PrimaryButtonStyle")
    $btnStart.Height     = 30
    $btnStart.FontSize   = 12
    $btnStart.Padding    = New-Object System.Windows.Thickness(12, 0, 12, 0)
    $btnStart.Add_Click({
        Import-DiagTrameModules -Names @("Audit", "Scoring", "HardwareHealth", "LocalSecurity", "AI")
        Invoke-OneClickMaintenance
    })
    $script:Ui.BtnOneClickStart = $btnStart
    [void]$ctaRow.Children.Add($btnStart)

    $gaugeEnableBind = New-Object System.Windows.Data.Binding("IsEnabled")
    $gaugeEnableBind.Source = $btnStart
    [void]$btnGauge.SetBinding([System.Windows.UIElement]::IsEnabledProperty, $gaugeEnableBind)
    $btnStart.Add_IsEnabledChanged({
        if ($script:Ui.BtnOneClickStart -and (-not $script:Ui.BtnOneClickStart.IsEnabled)) {
            if ($script:Ui.OneClickStepsGrid) {
                $script:Ui.OneClickStepsGrid.Visibility = "Visible"
                Invoke-TabTransitionAnimation -Target $script:Ui.OneClickStepsGrid
            }
            if ($script:Ui.BtnToggleOneClickSteps) { $script:Ui.BtnToggleOneClickSteps.Content = "Masquer ▴" }
        }
        if ($script:Ui.BtnOneClickStart -and $script:Ui.BtnOneClickStart.IsEnabled -and (-not $script:OneClickRunning) -and $script:Ui.OneClickGaugeAnimState -eq "Running") {
            Update-OneClickLiveUi -Percent 0
        }
    })

    $tbHint = New-AppleText -Text "Cliquez sur le cercle pour démarrer" -Size 11 -Weight "Medium" -ColorKey "TextSecondaryBrush"
    $tbHint.Name       = "TxtOneClickHint"
    $tbHint.Visibility = "Collapsed"
    $script:Ui.TxtOneClickHint = $tbHint
    [void]$ctaRow.Children.Add($tbHint)

    $stopPillTplXml = @'
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                 xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
                 TargetType="Button">
    <Border x:Name="StopPillBd" CornerRadius="14" Background="{DynamicResource RedBrush}"
            Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="StopPillBd" Property="Opacity" Value="0.88"/>
        </Trigger>
        <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="StopPillBd" Property="Opacity" Value="0.76"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
            <Setter TargetName="StopPillBd" Property="Opacity" Value="0.48"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
'@
    $btnStop = New-Object System.Windows.Controls.Button
    $btnStop.Name       = "BtnOneClickStop"
    $btnStop.Template   = [System.Windows.Markup.XamlReader]::Parse($stopPillTplXml)
    $btnStop.Height     = 28
    $btnStop.FontSize   = 11.5
    $btnStop.FontWeight = "SemiBold"
    $btnStop.Foreground = [System.Windows.Media.Brushes]::White
    $btnStop.Cursor     = "Hand"
    $btnStop.Padding    = New-Object System.Windows.Thickness(12, 0, 12, 0)
    $btnStop.Margin     = New-Object System.Windows.Thickness(8, 0, 0, 0)
    $btnStop.Content    = "Arrêter"
    $btnStop.IsEnabled  = $false
    $btnStop.Visibility = "Collapsed"
    $btnStop.Add_Click({ Stop-OneClickMaintenance })
    $script:Ui.BtnOneClickStop = $btnStop
    [void]$ctaRow.Children.Add($btnStop)

    [void]$heroRight.Children.Add($ctaRow)
    [System.Windows.Controls.Grid]::SetColumn($heroRight, 1)
    [void]$heroGrid.Children.Add($heroRight)
    [void]$spMaint.Children.Add($heroGrid)

    # 4 interrupteurs compacts (Corbeille, Mises à jour, Antivirus, Pilotes) intégrés dans la carte Maintenance
    $optGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
    $optGrid.Name    = "OneClickOptionsGrid"
    $optGrid.Columns = 2
    $optGrid.Margin  = New-Object System.Windows.Thickness(0, 0, -8, 6)
    $script:Ui.OneClickOptionsGrid = $optGrid

    $optDefs = @(
        @{ Key = "ChkOneClickRecycle";  Icon = [char]0xE74D; Accent = "AccentBrush"; Title = "Corbeille";    Sub = "Vidage sécurisé";      Tip = "Vider la Corbeille : libère immédiatement l'espace des fichiers supprimés." },
        @{ Key = "ChkOneClickUpdates";  Icon = [char]0xE895; Accent = "AccentBrush"; Title = "Mises à jour"; Sub = "Windows & Winget";     Tip = "Mises à jour Windows & logiciels en tâche de fond sans bloquer le PC." },
        @{ Key = "ChkOneClickDefender"; Icon = [char]0xE83D; Accent = "GreenBrush";  Title = "Antivirus";    Sub = "Scan rapide Defender"; Tip = "Analyse antivirus rapide Windows Defender en arrière-plan." },
        @{ Key = "ChkOneClickDrivers";  Icon = [char]0xE964; Accent = "GreenBrush";  Title = "Pilotes";      Sub = "Essentiels anti-BSOD"; Tip = "Mise à jour silencieuse des pilotes essentiels validés (anti-BSOD)." }
    )
    $switchStyle = $Window.FindResource("IosSwitchStyle")
    foreach ($od in $optDefs) {
        $tile = New-Object System.Windows.Controls.Border
        $tile.CornerRadius    = New-Object System.Windows.CornerRadius(10)
        $tile.BorderThickness = New-Object System.Windows.Thickness(1)
        $tile.Padding         = New-Object System.Windows.Thickness(9, 7, 9, 7)
        $tile.Margin          = New-Object System.Windows.Thickness(0, 0, 8, 7)
        $tile.ToolTip         = $od.Tip
        $tile.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $tile.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $tileG = New-Object System.Windows.Controls.Grid
        $tc0 = New-Object System.Windows.Controls.ColumnDefinition; $tc0.Width = [System.Windows.GridLength]::Auto
        $tc1 = New-Object System.Windows.Controls.ColumnDefinition; $tc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $tc2 = New-Object System.Windows.Controls.ColumnDefinition; $tc2.Width = [System.Windows.GridLength]::Auto
        [void]$tileG.ColumnDefinitions.Add($tc0); [void]$tileG.ColumnDefinitions.Add($tc1); [void]$tileG.ColumnDefinitions.Add($tc2)

        $icPill = New-Object System.Windows.Controls.Border
        $icPill.Width = 26; $icPill.Height = 26
        $icPill.CornerRadius    = New-Object System.Windows.CornerRadius(7)
        $icPill.BorderThickness = New-Object System.Windows.Thickness(1)
        $icPill.Margin          = New-Object System.Windows.Thickness(0, 0, 8, 0)
        $icPill.VerticalAlignment = "Center"
        $icPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
        $icPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
        $icTxt = New-Object System.Windows.Controls.TextBlock
        $icTxt.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
        $icTxt.Text = [string]$od.Icon; $icTxt.FontSize = 12.5
        $icTxt.HorizontalAlignment = "Center"; $icTxt.VerticalAlignment = "Center"
        $icTxt.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $od.Accent)
        $icPill.Child = $icTxt
        [System.Windows.Controls.Grid]::SetColumn($icPill, 0); [void]$tileG.Children.Add($icPill)

        $tileTxtSp = New-Object System.Windows.Controls.StackPanel
        $tileTxtSp.VerticalAlignment = "Center"
        $tbOptTitle = New-AppleText -Text $od.Title -Size 11.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
        $tbOptTitle.TextWrapping = "NoWrap"; $tbOptTitle.TextTrimming = "CharacterEllipsis"
        [void]$tileTxtSp.Children.Add($tbOptTitle)
        $tbOptSub = New-AppleText -Text $od.Sub -Size 10 -ColorKey "TextSecondaryBrush" -Margin "0,1,0,0"
        $tbOptSub.TextWrapping = "NoWrap"; $tbOptSub.TextTrimming = "CharacterEllipsis"
        [void]$tileTxtSp.Children.Add($tbOptSub)
        [System.Windows.Controls.Grid]::SetColumn($tileTxtSp, 1); [void]$tileG.Children.Add($tileTxtSp)

        $chk = New-Object System.Windows.Controls.CheckBox
        $chk.Name      = $od.Key
        $chk.Style     = $switchStyle
        $chk.IsChecked = $true
        $chk.Margin    = New-Object System.Windows.Thickness(6, 0, 0, 0)
        $chk.VerticalAlignment = "Center"
        $script:Ui[$od.Key] = $chk
        [System.Windows.Controls.Grid]::SetColumn($chk, 2); [void]$tileG.Children.Add($chk)

        $tile.Child = $tileG
        [void]$optGrid.Children.Add($tile)
    }
    [void]$spMaint.Children.Add($optGrid)

    # Séparateur discret + Accordéon des 7 étapes INTÉGRÉ directement dans la carte Maintenance (zéro cadre vide séparé)
    $stepsDiv = New-Object System.Windows.Controls.Border
    $stepsDiv.Height = 1
    $stepsDiv.Margin = New-Object System.Windows.Thickness(0, 2, 0, 8)
    $stepsDiv.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")
    [void]$spMaint.Children.Add($stepsDiv)

    $gStepsHdr = New-Object System.Windows.Controls.Grid
    $shc0 = New-Object System.Windows.Controls.ColumnDefinition; $shc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $shc1 = New-Object System.Windows.Controls.ColumnDefinition; $shc1.Width = [System.Windows.GridLength]::Auto
    [void]$gStepsHdr.ColumnDefinitions.Add($shc0); [void]$gStepsHdr.ColumnDefinitions.Add($shc1)

    $lblStepsT = New-AppleText -Text "Contrôles de maintenance (7 étapes)" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
    $lblStepsT.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblStepsT, 0); [void]$gStepsHdr.Children.Add($lblStepsT)

    $disLogInitPath = Join-Path $ocRapDirInit "OneClick-DisabledItems.json"
    $btnRestoreDis = New-Object System.Windows.Controls.Button
    $btnRestoreDis.Name       = "BtnOneClickRestoreDisabled"
    $btnRestoreDis.Content    = "↺ Restaurer"
    $btnRestoreDis.Style      = $Window.FindResource("FlatToolbarButtonStyle")
    $btnRestoreDis.FontSize   = 11
    $btnRestoreDis.Padding    = New-Object System.Windows.Thickness(7, 2, 7, 2)
    $btnRestoreDis.VerticalAlignment = "Center"
    $btnRestoreDis.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
    $btnRestoreDis.Visibility = if (Test-Path -LiteralPath $disLogInitPath) { "Visible" } else { "Collapsed" }
    $btnRestoreDis.ToolTip    = "Réactive en 1 clic les tâches planifiées et services journalisés dans Rapports\OneClick-DisabledItems.json"
    $btnRestoreDis.Add_Click({
        $rapDir = if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) { Join-Path $script:AppRoot "Rapports" } else { Join-Path $env:LOCALAPPDATA "DiagTrame" }
        $logPath = Join-Path $rapDir "OneClick-DisabledItems.json"
        if (-not (Test-Path -LiteralPath $logPath)) {
            if ($script:Ui.BtnOneClickRestoreDisabled) { $script:Ui.BtnOneClickRestoreDisabled.Visibility = "Collapsed" }
            return
        }
        $entries = @()
        try {
            $parsed = [System.IO.File]::ReadAllText($logPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
            $entries = @($parsed | ForEach-Object { $_ } | Where-Object { $null -ne $_ })
        } catch {}

        if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
            $ans = [System.Windows.MessageBox]::Show(
                "Voulez-vous réactiver les $($entries.Count) élément(s) (tâches planifiées et services) précédemment désactivés par l'entretien automatique ?",
                "Restaurer les éléments désactivés — $script:AppNom",
                "YesNo",
                "Question"
            )
            if ($ans -ne "Yes") { return }
        }

        $restored = 0
        $failed   = 0
        foreach ($it in $entries) {
            try {
                if ($it.Type -eq "Task" -and (-not [string]::IsNullOrWhiteSpace($it.Name))) {
                    $tp = if ($it.PSObject.Properties["TaskPath"] -and (-not [string]::IsNullOrWhiteSpace($it.TaskPath))) { [string]$it.TaskPath } else { "\" }
                    Enable-ScheduledTask -TaskPath $tp -TaskName ([string]$it.Name) -ErrorAction Stop | Out-Null
                    $restored++
                } elseif ($it.Type -eq "Service" -and (-not [string]::IsNullOrWhiteSpace($it.Name))) {
                    Set-Service -Name ([string]$it.Name) -StartupType Automatic -ErrorAction Stop
                    $restored++
                }
            } catch { $failed++ }
        }

        try {
            $archDir = Join-Path $rapDir "_Archive"
            if (-not (Test-Path -LiteralPath $archDir)) { New-Item -ItemType Directory -Path $archDir -Force | Out-Null }
            $archPath = Join-Path $archDir ("OneClick-DisabledItems.restored-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".json")
            Move-Item -LiteralPath $logPath -Destination $archPath -Force -ErrorAction Stop
        } catch {
            try { Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue } catch {}
        }

        if ($script:Ui.BtnOneClickRestoreDisabled) { $script:Ui.BtnOneClickRestoreDisabled.Visibility = "Collapsed" }
        $msgRest = if ($failed -gt 0) {
            "Restauration terminée : $restored élément(s) réactivé(s), $failed déjà absent(s) ou ignoré(s)."
        } else {
            "✓ $restored élément(s) restauré(s) (tâches planifiées et services réactivés)."
        }
        $TxtStatusBar.Text = $msgRest
        if ($script:Ui.TxtOneClickStatus) { $script:Ui.TxtOneClickStatus.Text = $msgRest }
    })
    $script:Ui.BtnOneClickRestoreDisabled = $btnRestoreDis

    $spStepsAct = New-Object System.Windows.Controls.StackPanel; $spStepsAct.Orientation = "Horizontal"; $spStepsAct.VerticalAlignment = "Center"
    $btnRestoreDis.Margin = New-Object System.Windows.Thickness(0, 0, 4, 0)
    [void]$spStepsAct.Children.Add($btnRestoreDis)

    $btnToggleSteps = New-Object System.Windows.Controls.Button
    $btnToggleSteps.Name    = "BtnToggleOneClickSteps"
    $btnToggleSteps.Content = "Voir les 7 étapes ▾"
    $btnToggleSteps.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnToggleSteps.FontSize = 11.5; $btnToggleSteps.Padding = New-Object System.Windows.Thickness(8, 2, 8, 2)
    $script:Ui.BtnToggleOneClickSteps = $btnToggleSteps
    [void]$spStepsAct.Children.Add($btnToggleSteps)
    [System.Windows.Controls.Grid]::SetColumn($spStepsAct, 1); [void]$gStepsHdr.Children.Add($spStepsAct)
    [void]$spMaint.Children.Add($gStepsHdr)

    # Liste compacte des 7 étapes (repliée par défaut, dépliage animé à l'intérieur de la carte Maintenance)
    $stepsGrid = New-Object System.Windows.Controls.StackPanel
    $stepsGrid.Name       = "OneClickStepsGrid"
    $stepsGrid.Visibility = "Collapsed"
    $stepsGrid.Margin     = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $script:Ui.OneClickStepsGrid = $stepsGrid
    $btnToggleSteps.Add_Click({
        $vis = ($script:Ui.OneClickStepsGrid.Visibility -eq "Visible")
        $script:Ui.OneClickStepsGrid.Visibility = if ($vis) { "Collapsed" } else { "Visible" }
        $script:Ui.BtnToggleOneClickSteps.Content = if ($vis) { "Voir les 7 étapes ▾" } else { "Masquer ▴" }
        if (-not $vis) { Invoke-TabTransitionAnimation -Target $script:Ui.OneClickStepsGrid }
    })

    $stepTitles = @(
        "Nettoyage « Zéro Déconnexion » (caches, GPU, pilotes & DISM)",
        "Boost RAM & nettoyage démarrage / tâches fantômes",
        "Optimisation disque SSD / HDD",
        "Vérification système, DNS adaptatif & services",
        "Analyse antivirus rapide (tâche de fond)",
        "Déblocage Windows Update & mises à jour",
        "Mise à jour des pilotes essentiels (anti-BSOD)"
    )

    $stepRows = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $stepTitles.Count; $i++) {
        $rBorder = New-Object System.Windows.Controls.Border
        $rBorder.CornerRadius    = New-Object System.Windows.CornerRadius(8)
        $rBorder.BorderThickness = New-Object System.Windows.Thickness(1)
        $rBorder.Padding         = New-Object System.Windows.Thickness(9, 5, 9, 5)
        $rBorder.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 5)
        $rBorder.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $rBorder.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $rg = New-Object System.Windows.Controls.Grid
        $rc0 = New-Object System.Windows.Controls.ColumnDefinition; $rc0.Width = New-Object System.Windows.GridLength(26)
        $rc1 = New-Object System.Windows.Controls.ColumnDefinition; $rc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $rc2 = New-Object System.Windows.Controls.ColumnDefinition; $rc2.Width = [System.Windows.GridLength]::Auto
        [void]$rg.ColumnDefinitions.Add($rc0); [void]$rg.ColumnDefinitions.Add($rc1); [void]$rg.ColumnDefinitions.Add($rc2)

        $dot = New-Object System.Windows.Controls.Border
        $dot.Width = 20; $dot.Height = 20; $dot.CornerRadius = New-Object System.Windows.CornerRadius(10)
        $dot.HorizontalAlignment = "Left"; $dot.VerticalAlignment = "Center"
        $dot.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SwitchOffBrush")
        $dotIc = New-Object System.Windows.Controls.TextBlock
        $dotIc.Text = "$($i + 1)"; $dotIc.FontSize = 10; $dotIc.FontWeight = "Bold"
        $dotIc.Foreground = [System.Windows.Media.Brushes]::White
        $dotIc.HorizontalAlignment = "Center"; $dotIc.VerticalAlignment = "Center"
        $dot.Child = $dotIc
        [System.Windows.Controls.Grid]::SetColumn($dot, 0); [void]$rg.Children.Add($dot)

        $stTitle = New-AppleText -Text $stepTitles[$i] -Size 11.5 -ColorKey "TextSecondaryBrush"
        $stTitle.TextWrapping      = "Wrap"
        $stTitle.VerticalAlignment = "Center"
        [System.Windows.Controls.Grid]::SetColumn($stTitle, 1); [void]$rg.Children.Add($stTitle)

        $stBadge = New-Object System.Windows.Controls.Border
        $stBadge.CornerRadius      = New-Object System.Windows.CornerRadius(8)
        $stBadge.BorderThickness   = New-Object System.Windows.Thickness(1)
        $stBadge.Padding           = New-Object System.Windows.Thickness(7, 2, 7, 2)
        $stBadge.Margin            = New-Object System.Windows.Thickness(6, 0, 0, 0)
        $stBadge.VerticalAlignment = "Center"
        $stBadge.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardBgBrush")
        $stBadge.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $stState = New-AppleText -Text "" -Size 10 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
        $stState.Visibility        = "Collapsed"
        $stState.VerticalAlignment = "Center"
        $stBadge.Child             = $stState

        $visBind = New-Object System.Windows.Data.Binding("Visibility")
        $visBind.Source = $stState
        [void]$stBadge.SetBinding([System.Windows.UIElement]::VisibilityProperty, $visBind)

        [System.Windows.Controls.Grid]::SetColumn($stBadge, 2); [void]$rg.Children.Add($stBadge)

        $rBorder.Child = $rg
        [void]$stepsGrid.Children.Add($rBorder)
        $stepRows.Add([PSCustomObject]@{ Dot = $dot; DotIcon = $dotIc; Title = $stTitle; StateText = $stState; BadgeBorder = $stBadge })
    }
    $script:Ui.OneClickStepRows = $stepRows

    [void]$spMaint.Children.Add($stepsGrid)
    $maintCard.Child = $spMaint
    [void]$rightColStack.Children.Add($maintCard)

    # 2. CARTE AUDIT RAPIDE PME (4 ETAPES) — directement sous Maintenance dans la colonne droite
    $pmeCard = New-UiCard -Margin "0,0,0,0"
    $pmeCard.Name    = "OneClickQuickPmeCard"
    $pmeCard.Padding = New-Object System.Windows.Thickness(15, 12, 15, 12)
    $pmeWrap = New-Object System.Windows.Controls.StackPanel

    $gPmeHdr = New-Object System.Windows.Controls.Grid
    $pc0 = New-Object System.Windows.Controls.ColumnDefinition; $pc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $pc1 = New-Object System.Windows.Controls.ColumnDefinition; $pc1.Width = [System.Windows.GridLength]::Auto
    [void]$gPmeHdr.ColumnDefinitions.Add($pc0); [void]$gPmeHdr.ColumnDefinitions.Add($pc1)

    $spPmeTxt = New-Object System.Windows.Controls.StackPanel
    [void]$spPmeTxt.Children.Add((New-AppleText -Text "Audit Rapide PME (4 étapes)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spPmeTxt.Children.Add((New-AppleText -Text "1) LAN • 2) Sécurité locale • 3) Santé matérielle • 4) Rapport HTML Pro" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,2,10,0"))
    [System.Windows.Controls.Grid]::SetColumn($spPmeTxt, 0); [void]$gPmeHdr.Children.Add($spPmeTxt)

    $btnQuickPme = New-Object System.Windows.Controls.Button
    $btnQuickPme.Name    = "BtnQuickAuditPme"
    $btnQuickPme.Content = "Lancer l'audit PME"
    $btnQuickPme.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnQuickPme.FontSize = 11.5
    $btnQuickPme.Padding  = New-Object System.Windows.Thickness(11, 6, 11, 6)
    $btnQuickPme.VerticalAlignment = "Center"
    $btnQuickPme.ToolTip = "Lance en 1 clic l'audit complet PME (LAN + Sécurité locale + Matériel + Rapport Pro HTML) sans figer l'interface."
    $script:Ui.BtnQuickAuditPme = $btnQuickPme
    [System.Windows.Controls.Grid]::SetColumn($btnQuickPme, 1); [void]$gPmeHdr.Children.Add($btnQuickPme)
    [void]$pmeWrap.Children.Add($gPmeHdr)

    $pmeResHost = New-Object System.Windows.Controls.StackPanel
    $pmeResHost.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
    $script:Ui.QuickAuditPmeResultsHost = $pmeResHost
    [void]$pmeWrap.Children.Add($pmeResHost)

    $runQuickPmeAction = {
        Set-DiagViewMode -Mode "Synthese"
        Import-DiagTrameModules -Names @("Audit", "Scoring", "HardwareHealth", "LocalSecurity", "AI")
        $dest = $script:Ui.QuickAuditPmeResultsHost
        if ($dest) { $dest.Children.Clear() }
        $cliArg = if (-not [string]::IsNullOrWhiteSpace($script:ActiveClientName)) { $script:ActiveClientName } else { "PME_Audit_Rapide" }
        $snapPhaseArg = if (-not [string]::IsNullOrWhiteSpace($script:ActiveClientSnapshotPhase)) { $script:ActiveClientSnapshotPhase } else { "Auto" }
        if ($script:Ui.BtnQuickAuditPme) { $script:Ui.BtnQuickAuditPme.IsEnabled = $false }

        Start-AsyncTask -StatusMessage "Audit Rapide PME en cours (1/4 LAN → 2/4 Sécurité → 3/4 Matériel → 4/4 Rapport HTML)..." -ErrorPanel $dest -Arguments @{
            BaseDirArg   = $script:AppRoot
            ClientArg    = $cliArg
            DbPathArg    = $script:CheminDbPannes
            PhaseArg     = $snapPhaseArg
        } -WorkBlock {
            param($BaseDirArg, $ClientArg, $DbPathArg, $PhaseArg)
            return (Invoke-DiagTrameQuickPmeAudit -BaseDir $BaseDirArg -ClientName $ClientArg -CheminDb $DbPathArg -SnapshotPhase $PhaseArg)
        } -OnComplete {
            param($raw)
            $res = $raw | Select-Object -First 1
            if ($null -eq $res) { return }
            $dPanel = $script:Ui.QuickAuditPmeResultsHost
            if ($dPanel) {
                $dPanel.Children.Clear()
                foreach ($st in @($res.Steps)) {
                    Add-StatusRow -ParentPanel $dPanel -Label "Étape $($st.Step)/4 — $($st.Name)" -Statut $st.Status -Detail $st.Detail
                }
            }
            if ($res.FleetAuditData) { $script:LastFleetAuditData = $res.FleetAuditData }
            if ($res.LocalSecurity)  { $script:LastLocalSecurityData = $res.LocalSecurity }
            if ($res.HardwareHealth) { $script:LastHardwareHealthData = $res.HardwareHealth }
            try { Sync-DiagTrameClientContext } catch {}
            try { Update-RapportSessionPills } catch {}

            if ($res.Ok -and $res.RapportsDir -and (Test-Path -LiteralPath $res.RapportsDir) -and (-not $env:TROUSSE_GUI_NO_MSGBOX)) {
                try { Start-Process -FilePath "explorer.exe" -ArgumentList $res.RapportsDir } catch {}
            }
            $TxtStatusBar.Text = "Audit Rapide PME terminé en $($res.DurationSec)s — Score $($res.ScoreGlobal)/100 • $($res.LanHostCount) hôte(s) LAN • Rapport HTML généré dans Rapports\."
        } -OnFinally {
            if ($script:Ui.BtnQuickAuditPme) { $script:Ui.BtnQuickAuditPme.IsEnabled = $true }
        }
    }
    $btnQuickPme.Tag = $runQuickPmeAction
    $btnQuickPme.Add_Click({ param($s, $e) & $s.Tag })

    $pmeCard.Child = $pmeWrap
    [void]$rightColStack.Children.Add($pmeCard)

    # Assemblage de la grille centrale responsive 2 colonnes 1.25* / 1* dès 1280 px (empilée sous 1280 px)
    $cockpitMainGrid = New-ResponsiveTwoColumnGrid -LeftElement $leftColStack -RightElement $rightColStack -LeftWeight 1.25 -RightWeight 1.0 -Gap 14 -CompactRowGap 12 -BreakpointPx 1280 -Margin "0,0,0,12" -Name "CockpitMainGrid" -VerticalAlignLarge "Top"
    $script:Ui.CockpitMainGrid = $cockpitMainGrid
    [void]$synthContainer.Children.Add($cockpitMainGrid)

    # Bilan simplifié & Graphique Avant / Après Maintenance (Collapsed au repos)
    $resPanel = New-Object System.Windows.Controls.StackPanel
    $resPanel.Name       = "OneClickResultsPanel"
    $resPanel.Visibility = "Collapsed"
    $script:Ui.OneClickResultsPanel = $resPanel

    $resCard = New-UiCard -Margin "0,0,0,12"
    $resCard.Padding = New-Object System.Windows.Thickness(14, 12, 14, 12)
    $resSp   = New-Object System.Windows.Controls.StackPanel

    [void]$resSp.Children.Add((New-AppleText -Text "Bilan de maintenance & conformité" -Size 15 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $tbSum = New-AppleText -Text "" -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,10"
    $script:Ui.TxtOneClickSummaryLine = $tbSum
    [void]$resSp.Children.Add($tbSum)

    $cardsGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
    $cardsGrid.Columns = 2
    $cardsGrid.Margin  = New-Object System.Windows.Thickness(0, 0, -8, 6)
    $script:Ui.OneClickCardsGrid = $cardsGrid
    [void]$resSp.Children.Add($cardsGrid)

    $chartHost = New-Object System.Windows.Controls.StackPanel
    $chartHost.Name   = "OneClickChartHost"
    $chartHost.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
    $script:Ui.OneClickChartHost = $chartHost
    [void]$resSp.Children.Add($chartHost)

    $ocAiCard = New-Object System.Windows.Controls.Border
    $ocAiCard.Name            = "OneClickAiSummaryCard"
    $ocAiCard.Visibility      = "Collapsed"
    $ocAiCard.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $ocAiCard.BorderThickness = New-Object System.Windows.Thickness(1)
    $ocAiCard.Padding         = New-Object System.Windows.Thickness(12, 10, 12, 10)
    $ocAiCard.Margin          = New-Object System.Windows.Thickness(0, 12, 0, 0)
    $ocAiCard.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
    $ocAiCard.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "AccentBrush")
    $spOcAi = New-Object System.Windows.Controls.StackPanel
    [void]$spOcAi.Children.Add((New-AppleText -Text "Bilan commenté (IA)" -Size 12.5 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,0,0,4"))
    $tbOcBilan = New-AppleText -Text "" -Size 12.5 -ColorKey "TextPrimaryBrush"
    $tbOcBilan.TextWrapping = "Wrap"
    $script:Ui.TxtOneClickAiBilan = $tbOcBilan
    [void]$spOcAi.Children.Add($tbOcBilan)
    $tbOcReb = New-AppleText -Text "" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,6,0,0"
    $tbOcReb.TextWrapping = "Wrap"
    $script:Ui.TxtOneClickAiReboot = $tbOcReb
    [void]$spOcAi.Children.Add($tbOcReb)
    $ocAiCard.Child = $spOcAi
    $script:Ui.OneClickAiSummaryCard = $ocAiCard
    [void]$resSp.Children.Add($ocAiCard)

    $resCard.Child = $resSp
    [void]$resPanel.Children.Add($resCard)
    [void]$synthContainer.Children.Add($resPanel)

    # Zone basse dynamique : Panneau Synthèse & Actions Recommandées
    [void]$synthContainer.Children.Add($diagWidgets.SynthActionsCard)

    [void]$centerHost.Children.Add($synthContainer)
    [void]$centerHost.Children.Add($diagWidgets.Pc3DContainer)
    [void]$centerHost.Children.Add($diagWidgets.DetailsContainer)

    $initMode = if (-not [string]::IsNullOrWhiteSpace($Mode)) { $Mode } elseif (-not [string]::IsNullOrWhiteSpace($script:DiagViewMode)) { $script:DiagViewMode } else { "Synthese" }
    Set-DiagViewMode -Mode $initMode

    $script:CachedOneClickView   = $root
    $script:CachedDiagnosticView = $root
    [void]$ContentHost.Children.Add($root)

    Register-ResponsiveCallback -Key "CockpitUnifiedLayout" -Action {
        param([double]$WinW, [bool]$IsLarge)
        if ($script:Ui.CockpitCommandBar -and $script:Ui.CockpitSymptomBox -and $script:Ui.CockpitPrimaryActionsBar) {
            $cb = $script:Ui.CockpitCommandBar
            $cb.ColumnDefinitions.Clear()
            $cb.RowDefinitions.Clear()
            if ($WinW -ge 1140.0) {
                $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = [System.Windows.GridLength]::Auto
                [void]$cb.ColumnDefinitions.Add($c0); [void]$cb.ColumnDefinitions.Add($c1)
                $r0 = New-Object System.Windows.Controls.RowDefinition; $r0.Height = [System.Windows.GridLength]::Auto
                [void]$cb.RowDefinitions.Add($r0)
                [System.Windows.Controls.Grid]::SetRow($script:Ui.CockpitSymptomBox, 0)
                [System.Windows.Controls.Grid]::SetColumn($script:Ui.CockpitSymptomBox, 0)
                $script:Ui.CockpitSymptomBox.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
                [System.Windows.Controls.Grid]::SetRow($script:Ui.CockpitPrimaryActionsBar, 0)
                [System.Windows.Controls.Grid]::SetColumn($script:Ui.CockpitPrimaryActionsBar, 1)
                $script:Ui.CockpitPrimaryActionsBar.HorizontalAlignment = "Right"
                $script:Ui.CockpitPrimaryActionsBar.Margin = New-Object System.Windows.Thickness(0)
            } else {
                $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                [void]$cb.ColumnDefinitions.Add($c0)
                $r0 = New-Object System.Windows.Controls.RowDefinition; $r0.Height = [System.Windows.GridLength]::Auto
                $r1 = New-Object System.Windows.Controls.RowDefinition; $r1.Height = [System.Windows.GridLength]::Auto
                [void]$cb.RowDefinitions.Add($r0); [void]$cb.RowDefinitions.Add($r1)
                [System.Windows.Controls.Grid]::SetRow($script:Ui.CockpitSymptomBox, 0)
                [System.Windows.Controls.Grid]::SetColumn($script:Ui.CockpitSymptomBox, 0)
                $script:Ui.CockpitSymptomBox.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
                [System.Windows.Controls.Grid]::SetRow($script:Ui.CockpitPrimaryActionsBar, 1)
                [System.Windows.Controls.Grid]::SetColumn($script:Ui.CockpitPrimaryActionsBar, 0)
                $script:Ui.CockpitPrimaryActionsBar.HorizontalAlignment = "Left"
                $script:Ui.CockpitPrimaryActionsBar.Margin = New-Object System.Windows.Thickness(0)
            }
        }
        if ($script:Ui.PnpTilesGrid) {
            if ($IsLarge -and $WinW -lt 1520.0) {
                $script:Ui.PnpTilesGrid.Columns = 3
                $script:Ui.PnpTilesGrid.Rows    = 2
            } else {
                $script:Ui.PnpTilesGrid.Columns = 6
                $script:Ui.PnpTilesGrid.Rows    = 1
            }
        }
        if ($script:Ui.OneClickOptionsGrid) {
            $script:Ui.OneClickOptionsGrid.Columns = 2
        }
        if ($script:Ui.OneClickCardsGrid) {
            $script:Ui.OneClickCardsGrid.Columns = if ($IsLarge) { 4 } else { 2 }
        }
    }
    [void](Update-DiagTrameResponsiveLayout -Force)
    if (Test-Path "Function:\Invoke-CardEntranceAnimation") {
        Invoke-CardEntranceAnimation -Elements @($topActionCard, $leftColStack, $rightColStack, $diagWidgets.SynthActionsCard) -StaggerMs 40 -DurationMs 175
    } else {
        Invoke-TabTransitionAnimation
    }

    if ($null -ne $script:LastOneClickResult) {
        Render-OneClickResultsPanel -Result $script:LastOneClickResult
    }
}

function Render-OneClickResultsPanel {
    param([Parameter(Mandatory = $true)]$Result)
    if ($null -eq $script:Ui.OneClickResultsPanel -or $null -eq $script:Ui.OneClickCardsGrid) { return }

    if ($script:Ui.TxtOneClickSummaryLine) {
        $durStr = ([double]$Result.DurationSec).ToString("0.0").Replace(".", ",")
        $script:Ui.TxtOneClickSummaryLine.Text = if ($Result.Cancelled) {
            "Maintenance interrompue après $durStr s — bilan partiel calculé à $($Result.Horodatage)."
        } else {
            "Maintenance & conformité poste terminée en $durStr s (à $($Result.Horodatage))."
        }
    }

    $cardsGrid = $script:Ui.OneClickCardsGrid
    $cardsGrid.Children.Clear()

    $svcInfo = if ($Result.ServicesRestarted -and $Result.ServicesRestarted.Count -gt 0) {
        "$($Result.ServicesRestarted.Count) service(s) relancé(s)"
    } else {
        "Services critiques sains"
    }
    $dnsInfo = if ($Result.DnsFlushed) { "Cache DNS rafraîchi" } else { "Réseau vérifié" }

    $drvLine = if ($Result.PSObject.Properties["DriversStatus"] -and -not [string]::IsNullOrWhiteSpace($Result.DriversStatus)) {
        [string]$Result.DriversStatus
    } else {
        "0 pilote modifié"
    }
    $drvCnt = if ($Result.PSObject.Properties["DriversUpdatedCount"]) { [int]$Result.DriversUpdatedCount } else { 0 }

    $cards = @(
        @{
            Title    = "Espace libéré"
            Value    = $Result.DiskFreedLabel
            Sub      = "$($Result.FilesRemoved) fichier(s) inutile(s) supprimé(s) en sécurité"
            ColorKey = "AccentBrush"
            Icon     = [char]0xE74D
        },
        @{
            Title    = "Mémoire RAM libérée"
            Value    = $Result.RamFreedLabel
            Sub      = $(
                $ramSub = "$($Result.TrimmedProcesses) processus allégé(s) • $($Result.StartupAppsCount) appli(s) au démarrage"
                if ($Result.PSObject.Properties["PowerPlanStatus"] -and $Result.PowerPlanStatus -match 'activé') { $ramSub += " • $($Result.PowerPlanStatus)" }
                $ramSub
            )
            ColorKey = "GreenBrush"
            Icon     = [char]0xE950
        },
        @{
            Title    = "Optimisation SSD & Réseau"
            Value    = $Result.SsdStatus
            Sub      = "$dnsInfo • $svcInfo • $($Result.DismStatus)"
            ColorKey = "AccentBrush"
            Icon     = [char]0xEDA2
        },
        @{
            Title    = "Mises à jour, Pilotes & Sécurité"
            Value    = if ($drvCnt -gt 0) { "$drvCnt pilote(s) mis à jour" } else { $Result.UpdatesStatus }
            Sub      = "Pilotes : $drvLine • Antivirus : $($Result.DefenderStatus)"
            ColorKey = "GreenBrush"
            Icon     = [char]0xE83D
        }
    )

    foreach ($c in $cards) {
        $card = New-Object System.Windows.Controls.Border
        $card.CornerRadius    = New-Object System.Windows.CornerRadius(11)
        $card.BorderThickness = New-Object System.Windows.Thickness(1)
        $card.Padding         = New-Object System.Windows.Thickness(12, 9, 12, 9)
        $card.Margin          = New-Object System.Windows.Thickness(0, 0, 8, 8)
        $card.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
        $card.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

        $sp = New-Object System.Windows.Controls.StackPanel
        $hdr = New-Object System.Windows.Controls.StackPanel
        $hdr.Orientation = "Horizontal"; $hdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
        $ic = New-Object System.Windows.Controls.TextBlock
        $ic.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe MDL2 Assets")
        $ic.Text = [string]$c.Icon; $ic.FontSize = 13.5; $ic.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0); $ic.VerticalAlignment = "Center"
        $ic.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $c.ColorKey)
        [void]$hdr.Children.Add($ic)
        $ct = New-AppleText -Text $c.Title -Size 11.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
        $ct.VerticalAlignment = "Center"
        [void]$hdr.Children.Add($ct)
        [void]$sp.Children.Add($hdr)

        [void]$sp.Children.Add((New-AppleText -Text ([string]$c.Value) -Size 17 -Weight "Bold" -ColorKey $c.ColorKey -Margin "0,0,0,2"))
        [void]$sp.Children.Add((New-AppleText -Text ([string]$c.Sub) -Size 11.5 -ColorKey "TextSecondaryBrush"))
        $card.Child = $sp
        [void]$cardsGrid.Children.Add($card)
    }

    # Met à jour les mini-badges de résultat dans la grille des 7 étapes (cohérence coche verte ✓ et badge court « Ignorée »)
    if ($script:Ui.OneClickStepRows -and $script:Ui.OneClickStepRows.Count -ge 7) {
        $stepBadges = @(
            $(if (-not [string]::IsNullOrWhiteSpace($Result.DiskFreedLabel)) { $Result.DiskFreedLabel } else { "Nettoyé" }),
            $(if (-not [string]::IsNullOrWhiteSpace($Result.RamFreedLabel))  { $Result.RamFreedLabel }  else { "Optimisé" }),
            $(if (-not [string]::IsNullOrWhiteSpace($Result.SsdStatus))      { [string]$Result.SsdStatus } else { "Vérifié" }),
            $(if ($Result.DnsFlushed) { "DNS & Services" } else { "Sain" }),
            $(if (-not [string]::IsNullOrWhiteSpace($Result.DefenderStatus)) { [string]$Result.DefenderStatus } else { "OK" }),
            $(if (-not [string]::IsNullOrWhiteSpace($Result.UpdatesStatus))  { [string]$Result.UpdatesStatus }  else { "Vérifié" }),
            $(if ($drvCnt -gt 0) { "$drvCnt mis à jour" } else { $drvLine })
        )
        for ($si = 0; $si -lt 7; $si++) {
            $sRow = $script:Ui.OneClickStepRows[$si]
            if ($null -eq $sRow -or $null -eq $sRow.StateText) { continue }

            $rawBadge  = if ($null -ne $stepBadges[$si]) { ([string]$stepBadges[$si]).Trim() } else { "" }
            $curState  = if ($null -ne $sRow.StateText.Text) { ([string]$sRow.StateText.Text).Trim() } else { "" }
            $isIgnored = ($curState -match '(?i)^ignor') -or ($rawBadge -match '(?i)^ignor')

            if ($isIgnored) {
                if ($sRow.Dot)     { $sRow.Dot.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SwitchOffBrush") }
                if ($sRow.DotIcon) { $sRow.DotIcon.Text = "—"; $sRow.DotIcon.Foreground = [System.Windows.Media.Brushes]::White }
                if ($sRow.Title)   { $sRow.Title.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush"); $sRow.Title.FontWeight = "Regular" }
                $sRow.StateText.Text       = "Ignorée"
                $sRow.StateText.Visibility = "Visible"
                $sRow.StateText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush")
                continue
            }

            if (-not [string]::IsNullOrWhiteSpace($rawBadge)) {
                $bTxt = $rawBadge
                if ($bTxt.Length -gt 24) { $bTxt = $bTxt.Substring(0, 21) + "..." }
                $sRow.StateText.Text       = $bTxt
                $sRow.StateText.Visibility = "Visible"

                $isStep4Healthy = ($si -eq 3 -and ($rawBadge -ieq "Sain" -or $rawBadge -ieq "DNS & Services"))
                $isDoneStep     = ((-not $Result.Cancelled) -and ($rawBadge -notmatch '(?i)^(sdio non install|defender indisponible)'))
                if ($isStep4Healthy -or $isDoneStep) {
                    if ($sRow.Dot)     { $sRow.Dot.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "GreenBrush") }
                    if ($sRow.DotIcon) { $sRow.DotIcon.Text = [char]0x2713; $sRow.DotIcon.Foreground = [System.Windows.Media.Brushes]::White }
                    if ($sRow.Title)   { $sRow.Title.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextPrimaryBrush"); $sRow.Title.FontWeight = "Medium" }
                    $sRow.StateText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "GreenBrush")
                }
            }
        }
    }

    Render-OneClickComparisonChart -Result $Result

    # Ligne compacte « Gros fichiers oubliés (> 500 Mo) » dans Téléchargements / Bureau (sans suppression)
    $resSpParent = $cardsGrid.Parent
    if ($null -ne $resSpParent -and $resSpParent -is [System.Windows.Controls.Panel]) {
        if ($script:Ui.OneClickLargeFilesRow -and $resSpParent.Children.Contains($script:Ui.OneClickLargeFilesRow)) {
            $resSpParent.Children.Remove($script:Ui.OneClickLargeFilesRow)
        }
        $script:Ui.OneClickLargeFilesRow = $null
        $bigFiles = if ($Result.PSObject.Properties["LargeForgottenFiles"] -and $Result.LargeForgottenFiles) { @($Result.LargeForgottenFiles | Select-Object -First 3) } else { @() }
        if ($bigFiles.Count -gt 0) {
            $totLbl = if ($Result.PSObject.Properties["LargeFilesTotalLabel"] -and $Result.LargeFilesTotalLabel) { [string]$Result.LargeFilesTotalLabel } else { "" }
            $namesTxt = ($bigFiles | ForEach-Object { "$($_.Name) ($($_.SizeLabel))" }) -join ", "
            $tipTxt   = ($bigFiles | ForEach-Object { "$($_.FullName) — $($_.SizeLabel)" }) -join "`n"

            $lfRow = New-Object System.Windows.Controls.Border
            $lfRow.Name            = "OneClickLargeFilesRow"
            $lfRow.CornerRadius    = New-Object System.Windows.CornerRadius(9)
            $lfRow.BorderThickness = New-Object System.Windows.Thickness(1)
            $lfRow.Padding         = New-Object System.Windows.Thickness(12, 8, 10, 8)
            $lfRow.Margin          = New-Object System.Windows.Thickness(0, 10, 0, 0)
            $lfRow.ToolTip         = $tipTxt
            $lfRow.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "CardSubtleBgBrush")
            $lfRow.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")

            $gLf = New-Object System.Windows.Controls.Grid
            $lfc0 = New-Object System.Windows.Controls.ColumnDefinition; $lfc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $lfc1 = New-Object System.Windows.Controls.ColumnDefinition; $lfc1.Width = [System.Windows.GridLength]::Auto
            [void]$gLf.ColumnDefinitions.Add($lfc0); [void]$gLf.ColumnDefinitions.Add($lfc1)

            $tbLf = New-AppleText -Text "Gros fichiers oubliés (> 500 Mo) : $namesTxt — $totLbl récupérables" -Size 11.5 -ColorKey "TextSecondaryBrush"
            $tbLf.TextTrimming      = "CharacterEllipsis"
            $tbLf.VerticalAlignment = "Center"
            $tbLf.Margin            = New-Object System.Windows.Thickness(0, 0, 10, 0)
            $script:Ui.TxtOneClickLargeFiles = $tbLf
            [System.Windows.Controls.Grid]::SetColumn($tbLf, 0); [void]$gLf.Children.Add($tbLf)

            $btnOpenLf = New-Object System.Windows.Controls.Button
            $btnOpenLf.Name     = "BtnOneClickOpenLargeDir"
            $btnOpenLf.Content  = "Ouvrir le dossier"
            $btnOpenLf.Style    = $Window.FindResource("FlatToolbarButtonStyle")
            $btnOpenLf.FontSize = 11.5
            $btnOpenLf.Padding  = New-Object System.Windows.Thickness(9, 3, 9, 3)
            $btnOpenLf.VerticalAlignment = "Center"
            $btnOpenLf.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "AccentBrush")
            $btnOpenLf.Tag      = [PSCustomObject]@{ FullName = [string]$bigFiles[0].FullName; Directory = [string]$bigFiles[0].Directory }
            $btnOpenLf.Add_Click({
                param($s, $e)
                $t = $s.Tag
                if ($null -eq $t) { return }
                try {
                    if (-not [string]::IsNullOrWhiteSpace($t.FullName) -and (Test-Path -LiteralPath $t.FullName)) {
                        Start-Process "explorer.exe" -ArgumentList "/select,`"$($t.FullName)`""
                    } elseif (-not [string]::IsNullOrWhiteSpace($t.Directory) -and (Test-Path -LiteralPath $t.Directory)) {
                        Start-Process "explorer.exe" -ArgumentList "`"$($t.Directory)`""
                    }
                } catch {}
            })
            $script:Ui.BtnOneClickOpenLargeDir = $btnOpenLf
            [System.Windows.Controls.Grid]::SetColumn($btnOpenLf, 1); [void]$gLf.Children.Add($btnOpenLf)

            $lfRow.Child = $gLf
            $script:Ui.OneClickLargeFilesRow = $lfRow
            [void]$resSpParent.Children.Add($lfRow)
        }
    }

    if ($script:Ui.OneClickAiSummaryCard) {
        $bilanTxt  = if ($Result.PSObject.Properties["AiClientSummary"] -and $Result.AiClientSummary) { ([string]$Result.AiClientSummary).Trim() } else { "" }
        $rebootTxt = if ($Result.PSObject.Properties["AiRebootAdvice"]  -and $Result.AiRebootAdvice)  { ([string]$Result.AiRebootAdvice).Trim() }  else { "" }
        if (-not [string]::IsNullOrWhiteSpace($bilanTxt)) {
            if ($script:Ui.TxtOneClickAiBilan)  { $script:Ui.TxtOneClickAiBilan.Text = $bilanTxt }
            if ($script:Ui.TxtOneClickAiReboot) {
                $script:Ui.TxtOneClickAiReboot.Text       = if ($rebootTxt) { "↻ Conseil : $rebootTxt" } else { "" }
                $script:Ui.TxtOneClickAiReboot.Visibility = if ($rebootTxt) { "Visible" } else { "Collapsed" }
            }
            $script:Ui.OneClickAiSummaryCard.Visibility = "Visible"
        } else {
            $script:Ui.OneClickAiSummaryCard.Visibility = "Collapsed"
        }
    }
    $script:Ui.OneClickResultsPanel.Visibility = "Visible"

    # Enregistre la date du dernier entretien dans Rapports\OneClick-LastRun.json et actualise le lien Rollback
    $ocRapDir = if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) { Join-Path $script:AppRoot "Rapports" } else { Join-Path $env:LOCALAPPDATA "DiagTrame" }
    if (-not $Result.Cancelled) {
        try {
            if (-not (Test-Path -LiteralPath $ocRapDir)) { New-Item -ItemType Directory -Path $ocRapDir -Force | Out-Null }
            $lastRunFile = Join-Path $ocRapDir "OneClick-LastRun.json"
            $nowLabel    = Get-Date -Format "dd/MM/yyyy 'à' HH:mm"
            $lastRunObj  = [ordered]@{
                LastRunIso     = (Get-Date -Format "o")
                LastRunLabel   = $nowLabel
                DiskFreedLabel = [string]$Result.DiskFreedLabel
                ComputerName   = $env:COMPUTERNAME
            }
            [System.IO.File]::WriteAllText($lastRunFile, ($lastRunObj | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($false)))
            if ($script:Ui.TxtOneClickStatus) {
                $script:Ui.TxtOneClickStatus.Text = "Dernière maintenance : $nowLabel"
            }
        } catch {}
    }
    if ($script:Ui.BtnOneClickRestoreDisabled) {
        $disLogPath = Join-Path $ocRapDir "OneClick-DisabledItems.json"
        $script:Ui.BtnOneClickRestoreDisabled.Visibility = if (Test-Path -LiteralPath $disLogPath) { "Visible" } else { "Collapsed" }
    }
    if (-not $Result.Cancelled -and $script:Ui.OneClickGaugeAnimState -eq "Idle") {
        Update-OneClickLiveUi -Percent 100 -IsDone
    }
    if ($script:Ui.TxtOneClickHint -and (-not $script:OneClickRunning)) {
        $script:Ui.TxtOneClickHint.Text = "Cliquez sur le cercle pour relancer"
        $script:Ui.TxtOneClickHint.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush")
    }
    if ($script:Ui.BtnOneClickStop -and (-not $script:OneClickRunning)) {
        $script:Ui.BtnOneClickStop.Visibility = "Collapsed"
        $script:Ui.BtnOneClickStop.IsEnabled  = $false
    }
}
