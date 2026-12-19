# Module UI : View.Audit.ps1 — Extrait automatiquement par AST

function Show-ViewAudit {
    param([int]$InitialSubView = -1)
    Import-DiagTrameModules -Names @("Audit", "Topo3D", "NetConfig", "NetworkScan", "AI", "Scoring", "ComplianceEngine", "AdAudit", "EventHunt")
    Set-ActiveNavButton $BtnNavAudit
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    $targetSub = if ($InitialSubView -ge 0 -and $InitialSubView -le 3) { $InitialSubView } else { $script:AuditActiveSubView }

    if ($null -ne $script:CachedAuditView) {
        [void]$ContentHost.Children.Add($script:CachedAuditView)
        Sync-DiagTrameClientContext
        Sync-DiagTrameSigmaUi
        Set-AuditSubView $targetSub
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    if ($null -eq $script:LastAuditEnvInfo -and (Test-Path "Function:\Get-DiagTrameEnvironmentMode")) {
        try { $script:LastAuditEnvInfo = Get-DiagTrameEnvironmentMode -SkipDomainProbe } catch { Write-DiagTrameLog -Level WARN -Module "Audit" -Message "Detection mode environnement echouee : $($_.Exception.Message)" }
    }

    $auditRoot = New-Object System.Windows.Controls.StackPanel
    $auditRoot.Name = "AuditView"
    $script:Ui.AuditView = $auditRoot

    # 1. En-tête + Carte de détection automatique Domaine AD vs Workgroup avec bascule manuelle
    $hdrCard = New-UiCard -Margin "0,0,0,14"
    $hdrCard.Padding = New-Object System.Windows.Thickness(16, 14, 16, 14)
    $gHdr = New-Object System.Windows.Controls.Grid
    $hc0 = New-Object System.Windows.Controls.ColumnDefinition; $hc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = [System.Windows.GridLength]::Auto
    [void]$gHdr.ColumnDefinitions.Add($hc0); [void]$gHdr.ColumnDefinitions.Add($hc1)

    $spTitle = New-Object System.Windows.Controls.StackPanel
    [void]$spTitle.Children.Add((New-AppleText -Text "Audit Parc, Workgroup & AD" -Size 21 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spTitle.Children.Add((New-AppleText -Text "Audit sécurité poste & réseau en lecture seule, remédiation GPO/Workgroup et administration Active Directory." -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,3,0,8"))

    $bdgHost = New-Object System.Windows.Controls.StackPanel; $bdgHost.Orientation = "Horizontal"
    $script:Ui.BdgAuditEnvHost = $bdgHost
    [void]$spTitle.Children.Add($bdgHost)
    [System.Windows.Controls.Grid]::SetColumn($spTitle, 0); [void]$gHdr.Children.Add($spTitle)

    # Bascule manuelle (Auto / Domaine AD / Workgroup)
    $spModeWrap = New-Object System.Windows.Controls.StackPanel; $spModeWrap.VerticalAlignment = "Center"; $spModeWrap.Margin = New-Object System.Windows.Thickness(12, 0, 0, 0)
    [void]$spModeWrap.Children.Add((New-AppleText -Text "Mode cible" -Size 10.5 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "2,0,0,4"))
    $modePillBox = New-Object System.Windows.Controls.Border
    $modePillBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $modePillBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $modePillBox.BorderThickness = New-Object System.Windows.Thickness(1)
    $modePillBox.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $modePillBox.Padding         = New-Object System.Windows.Thickness(3)
    $spModeBtns = New-Object System.Windows.Controls.StackPanel; $spModeBtns.Orientation = "Horizontal"

    $bModeAuto = New-Object System.Windows.Controls.Button; $bModeAuto.Name = "BtnAuditModeAuto"; $bModeAuto.Content = "Auto";          $bModeAuto.Style = $Window.FindResource("SegmentedButtonStyle"); $bModeAuto.FontSize = 11; $bModeAuto.Padding = New-Object System.Windows.Thickness(10, 5, 10, 5)
    $bModeAd   = New-Object System.Windows.Controls.Button; $bModeAd.Name   = "BtnAuditModeAd";   $bModeAd.Content   = "Domaine AD";    $bModeAd.Style   = $Window.FindResource("SegmentedButtonStyle"); $bModeAd.FontSize   = 11; $bModeAd.Padding   = New-Object System.Windows.Thickness(10, 5, 10, 5)
    $bModeWg   = New-Object System.Windows.Controls.Button; $bModeWg.Name   = "BtnAuditModeWg";   $bModeWg.Content   = "Workgroup PME"; $bModeWg.Style   = $Window.FindResource("SegmentedButtonStyle"); $bModeWg.FontSize   = 11; $bModeWg.Padding   = New-Object System.Windows.Thickness(10, 5, 10, 5)
    $script:Ui.BtnAuditModeAuto = $bModeAuto
    $script:Ui.BtnAuditModeAd   = $bModeAd
    $script:Ui.BtnAuditModeWg   = $bModeWg
    $bModeAuto.Add_Click({ $script:AuditModeOverride = "Auto";      Update-AuditModeHeaderUi; $TxtStatusBar.Text = "Audit : détection automatique Domaine AD / Workgroup activée." })
    $bModeAd.Add_Click({   $script:AuditModeOverride = "DomainAD";  Update-AuditModeHeaderUi; $TxtStatusBar.Text = "Audit : mode manuel Domaine AD sélectionné (cible Exports\GPO\)." })
    $bModeWg.Add_Click({   $script:AuditModeOverride = "Workgroup"; Update-AuditModeHeaderUi; $TxtStatusBar.Text = "Audit : mode manuel Workgroup (PME) sélectionné (cible Exports\Workgroup\)." })
    [void]$spModeBtns.Children.Add($bModeAuto); [void]$spModeBtns.Children.Add($bModeAd); [void]$spModeBtns.Children.Add($bModeWg)
    $modePillBox.Child = $spModeBtns
    [void]$spModeWrap.Children.Add($modePillBox)
    [System.Windows.Controls.Grid]::SetColumn($spModeWrap, 1); [void]$gHdr.Children.Add($spModeWrap)

    $hdrCard.Child = $gHdr
    [void]$auditRoot.Children.Add($hdrCard)

    # 1b. Sélecteur compact Dossier Client (Clients\<NomClient>\ + Comparatif Avant/Après)
    if (Test-Path "Function:\Get-DiagTrameClientList") {
        [void]$auditRoot.Children.Add((New-DiagTrameClientSelectorBar -BarKey "ClientBarAudit" -ShowPhasePicker))
    }

    # 2. Barre de 4 sous-onglets équilibrés (v10.0 : 0 scroll excessif, 0 doublon)
    $segAuditBox = New-Object System.Windows.Controls.Border
    $segAuditBox.Name = "AuditSubViewsBar"
    $segAuditBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $segAuditBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $segAuditBox.BorderThickness = New-Object System.Windows.Thickness(1)
    $segAuditBox.CornerRadius    = New-Object System.Windows.CornerRadius(11)
    $segAuditBox.Padding         = New-Object System.Windows.Thickness(4)
    $segAuditBox.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 14)

    $segAuditGrid = New-Object System.Windows.Controls.Grid
    for ($i = 0; $i -lt 4; $i++) {
        $col = New-Object System.Windows.Controls.ColumnDefinition
        $col.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        [void]$segAuditGrid.ColumnDefinitions.Add($col)
    }

    $bSub0 = New-Object System.Windows.Controls.Button; $bSub0.Name = "BtnAuditSubCompliance"; $bSub0.Content = "Conformité & Sigma"; $bSub0.Style = $Window.FindResource("SegmentedButtonStyle"); $bSub0.FontSize = 12; $bSub0.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSub0, 0)
    $bSub1 = New-Object System.Windows.Controls.Button; $bSub1.Name = "BtnAuditSubParcLan";    $bSub1.Content = "Parc & LAN 3D";      $bSub1.Style = $Window.FindResource("SegmentedButtonStyle"); $bSub1.FontSize = 12; $bSub1.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSub1, 1)
    $bSub2 = New-Object System.Windows.Controls.Button; $bSub2.Name = "BtnAuditSubAd";         $bSub2.Content = "Active Directory";   $bSub2.Style = $Window.FindResource("SegmentedButtonStyle"); $bSub2.FontSize = 12; $bSub2.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSub2, 2)
    $bSub3 = New-Object System.Windows.Controls.Button; $bSub3.Name = "BtnAuditSubRem";        $bSub3.Content = "Remédiation GPO";    $bSub3.Style = $Window.FindResource("SegmentedButtonStyle"); $bSub3.FontSize = 12; $bSub3.Padding = New-Object System.Windows.Thickness(8, 8, 8, 8); [System.Windows.Controls.Grid]::SetColumn($bSub3, 3)
    $script:Ui.AuditSeg0 = $bSub0; $script:Ui.AuditSeg1 = $bSub1; $script:Ui.AuditSeg2 = $bSub2; $script:Ui.AuditSeg3 = $bSub3
    $bSub0.Add_Click({ Set-AuditSubView 0 })
    $bSub1.Add_Click({ Set-AuditSubView 1 })
    $bSub2.Add_Click({ Set-AuditSubView 2 })
    $bSub3.Add_Click({ Set-AuditSubView 3 })
    [void]$segAuditGrid.Children.Add($bSub0); [void]$segAuditGrid.Children.Add($bSub1); [void]$segAuditGrid.Children.Add($bSub2); [void]$segAuditGrid.Children.Add($bSub3)
    $segAuditBox.Child = $segAuditGrid
    [void]$auditRoot.Children.Add($segAuditBox)

    # 2b. Bandeau KPI unique contextualisé (Score Conformité / Parc / AD unifié — 0 double scoring)
    $gKpi = New-Object System.Windows.Controls.Primitives.UniformGrid
    $gKpi.Name    = "AuditUnifiedKpiBar"
    $gKpi.Columns = 4
    $gKpi.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 14)
    $script:Ui.AuditUnifiedKpiBar = $gKpi

    $makeAuditKpi = {
        param([string]$Title, [string]$Val, [string]$SubText, [string]$ValColorKey)
        $c = New-UiCard -Margin "0,0,8,8"
        $c.Padding = New-Object System.Windows.Thickness(14, 11, 14, 11)
        $sp = New-Object System.Windows.Controls.StackPanel
        $tl = New-AppleText -Text $Title -Size 11 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
        $tv = New-AppleText -Text $Val -Size 18 -Weight "Bold" -ColorKey $ValColorKey -Margin "0,3,0,0"
        $ts = New-AppleText -Text $SubText -Size 10.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"
        [void]$sp.Children.Add($tl)
        [void]$sp.Children.Add($tv)
        [void]$sp.Children.Add($ts)
        $c.Child = $sp
        [void]$gKpi.Children.Add($c)
        return [PSCustomObject]@{ Title = $tl; Val = $tv; Sub = $ts; Card = $c }
    }
    $kpiScoreObj    = & $makeAuditKpi "Score Conformité CIS" "— / 100" "En attente d'audit" "AccentBrush"
    $kpiHostsObj    = & $makeAuditKpi "Contrôles évalués" "0 PASS / 0 FAIL" "CIS L1 • ANSSI • MITRE" "TextPrimaryBrush"
    $kpiModeObj     = & $makeAuditKpi "Mode actif" "—" "Détection AD / Workgroup" "AccentBrush"
    $kpiFindingsObj = & $makeAuditKpi "Constats & Sigma" "0 crit. / 0 al." "Journaux & conformité" "TextSecondaryBrush"
    $script:Ui.KpiAuditScoreTitle    = $kpiScoreObj.Title
    $script:Ui.KpiAuditScoreVal      = $kpiScoreObj.Val
    $script:Ui.KpiAuditScoreSub      = $kpiScoreObj.Sub
    $script:Ui.KpiAuditHostsTitle    = $kpiHostsObj.Title
    $script:Ui.KpiAuditHostsVal      = $kpiHostsObj.Val
    $script:Ui.KpiAuditHostsSub      = $kpiHostsObj.Sub
    $script:Ui.KpiAuditModeVal       = $kpiModeObj.Val
    $script:Ui.KpiAuditModeSub       = $kpiModeObj.Sub
    $script:Ui.KpiAuditFindingsTitle = $kpiFindingsObj.Title
    $script:Ui.KpiAuditFindingsVal   = $kpiFindingsObj.Val
    $script:Ui.KpiAuditFindingsSub   = $kpiFindingsObj.Sub
    [void]$auditRoot.Children.Add($gKpi)

    # ==========================================================================
    # SOUS-VUE 1 (Index 0) : CONFORMITÉ & SIGMA (CIS/ANSSI/MITRE + CHASSE .EVTX)
    # ==========================================================================
    $pnlCompliance = New-Object System.Windows.Controls.StackPanel
    $pnlCompliance.Name = "AuditPnlCompliance"
    $script:Ui.AuditPnlCompliance = $pnlCompliance

    # Carte 0 : Audit Conformité CIS / ANSSI / MITRE (v9.7 — Moteur déclaratif lecture seule + Scoring plafonné + Export Rollback)
    $cComp = New-UiCard -Margin "0,0,0,14"
    $cComp.Name = "AuditComplianceCard"
    $spComp = New-Object System.Windows.Controls.StackPanel

    $gCompHdr = New-Object System.Windows.Controls.Grid; $gCompHdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $chc0 = New-Object System.Windows.Controls.ColumnDefinition; $chc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $chc1 = New-Object System.Windows.Controls.ColumnDefinition; $chc1.Width = [System.Windows.GridLength]::Auto
    [void]$gCompHdr.ColumnDefinitions.Add($chc0); [void]$gCompHdr.ColumnDefinitions.Add($chc1)

    $spCompTitle = New-Object System.Windows.Controls.StackPanel
    [void]$spCompTitle.Children.Add((New-AppleText -Text "Audit Conformité CIS / ANSSI / MITRE" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spCompTitle.Children.Add((New-AppleText -Text "Moteur déclaratif lecture seule (CIS L1, ANSSI Hygiène, ANSSI BP-028, MITRE ATT&CK) — scoring pondéré par domaine avec plafonnement critique." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($spCompTitle, 0)
    [void]$gCompHdr.Children.Add($spCompTitle)

    $txtCompMeta = New-AppleText -Text "Prêt (catalogue externe JSON)" -Size 11 -ColorKey "TextSecondaryBrush"
    $txtCompMeta.VerticalAlignment = "Center"
    $script:Ui.TxtComplianceMeta = $txtCompMeta
    [System.Windows.Controls.Grid]::SetColumn($txtCompMeta, 1)
    [void]$gCompHdr.Children.Add($txtCompMeta)
    [void]$spComp.Children.Add($gCompHdr)

    # Barre d'actions 1 clic (aucune exécution directe en prod)
    $wCompBtns = New-Object System.Windows.Controls.WrapPanel; $wCompBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRunComp = New-Object System.Windows.Controls.Button
    $btnRunComp.Name    = "BtnAuditRunCompliance"
    $btnRunComp.Content = "Lancer Audit Conformité"
    $btnRunComp.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnRunComp.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $script:Ui.BtnAuditRunCompliance = $btnRunComp

    $btnExportBundle = New-Object System.Windows.Controls.Button
    $btnExportBundle.Name      = "BtnAuditExportComplianceBundle"
    $btnExportBundle.Content   = "Exporter Scripts (Correction + Rollback)"
    $btnExportBundle.Style     = $Window.FindResource("SuccessButtonStyle")
    $btnExportBundle.Margin    = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnExportBundle.IsEnabled = $false
    $btnExportBundle.ToolTip   = "Génère Remediate-DiagTrame.ps1 (-WhatIf + impact métier) et Rollback-DiagTrame.ps1 (valeurs réelles) dans Exports\Compliance\ — jamais exécuté automatiquement."
    $script:Ui.BtnAuditExportComplianceBundle = $btnExportBundle

    $btnOpenCompDir = New-Object System.Windows.Controls.Button
    $btnOpenCompDir.Name    = "BtnAuditOpenComplianceDir"
    $btnOpenCompDir.Content = "Dossier Compliance"
    $btnOpenCompDir.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnOpenCompDir.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 6)

    [void]$wCompBtns.Children.Add($btnRunComp)
    [void]$wCompBtns.Children.Add($btnExportBundle)
    [void]$wCompBtns.Children.Add($btnOpenCompDir)
    [void]$spComp.Children.Add($wCompBtns)

    # Grille responsive : 4 scores domaines (Poste, Reseau, Identite, Resilience — Score Global unifié dans le bandeau KPI)
    $ugCompScores = New-Object System.Windows.Controls.Primitives.UniformGrid
    $ugCompScores.Name    = "ComplianceDomainScoreGrid"
    $ugCompScores.Columns = 4
    $ugCompScores.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $script:Ui.ComplianceDomainScoreGrid = $ugCompScores

    $makeCompTile = {
        param([string]$Label, [string]$SubText, [string]$ColorKey)
        $tile = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,8,8"
        $tile.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
        $tsp = New-Object System.Windows.Controls.StackPanel
        [void]$tsp.Children.Add((New-AppleText -Text $Label -Size 11 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"))
        $valTb = New-AppleText -Text "— / 100" -Size 17 -Weight "Bold" -ColorKey $ColorKey -Margin "0,2,0,1"
        $subTb = New-AppleText -Text $SubText -Size 10.5 -ColorKey "TextSecondaryBrush"
        [void]$tsp.Children.Add($valTb)
        [void]$tsp.Children.Add($subTb)
        $tile.Child = $tsp
        [void]$ugCompScores.Children.Add($tile)
        return [PSCustomObject]@{ Val = $valTb; Sub = $subTb; Card = $tile }
    }
    $script:Ui.CompTilePoste      = & $makeCompTile "Poste (25%)" "0 PASS / 0 FAIL" "TextPrimaryBrush"
    $script:Ui.CompTileReseau     = & $makeCompTile "Réseau (25%)" "0 PASS / 0 FAIL" "TextPrimaryBrush"
    $script:Ui.CompTileIdentite   = & $makeCompTile "Identité (30%)" "0 PASS / 0 FAIL" "TextPrimaryBrush"
    $script:Ui.CompTileResilience = & $makeCompTile "Résilience (20%)" "0 PASS / 0 FAIL" "TextPrimaryBrush"
    [void]$spComp.Children.Add($ugCompScores)

    # Bandeau d'alerte de plafonnement (affiché si faille Critique ou >= 2 Élevées)
    $capBanner = New-UiCard -BgKey "ErrorCardBgBrush" -BorderKey "RedBrush" -Margin "0,0,0,10"
    $capBanner.Name       = "ComplianceCapAlertBanner"
    $capBanner.Padding    = New-Object System.Windows.Thickness(12, 8, 12, 8)
    $capBanner.Visibility = "Collapsed"
    $spCap = New-Object System.Windows.Controls.StackPanel; $spCap.Orientation = "Horizontal"
    $bdgCap = New-UiBadge -Text "PLAFONNEMENT CRITIQUE" -Level "CRITIQUE"
    $txtCap = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "10,0,0,0"
    $txtCap.VerticalAlignment = "Center"
    [void]$spCap.Children.Add($bdgCap)
    [void]$spCap.Children.Add($txtCap)
    $capBanner.Child = $spCap
    $script:Ui.ComplianceCapAlertBanner = $capBanner
    $script:Ui.ComplianceCapAlertBadge  = $bdgCap
    $script:Ui.ComplianceCapAlertText   = $txtCap
    [void]$spComp.Children.Add($capBanner)

    # Barre de filtres (Sévérité / Référentiel / Statut)
    $wCompFilters = New-Object System.Windows.Controls.WrapPanel; $wCompFilters.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    [void]$wCompFilters.Children.Add((New-AppleText -Text "Sévérité :" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,5,6,4"))
    $cmbSev = New-Object System.Windows.Controls.ComboBox; $cmbSev.Name = "CmbComplianceSevFilter"; $cmbSev.Width = 115; $cmbSev.Margin = New-Object System.Windows.Thickness(0, 0, 12, 4)
    foreach ($sv in @("Toutes", "Critique", "Elevee", "Moyenne", "Faible")) { [void]$cmbSev.Items.Add($sv) }
    $cmbSev.SelectedIndex = 0
    $script:Ui.CmbComplianceSevFilter = $cmbSev
    [void]$wCompFilters.Children.Add($cmbSev)

    [void]$wCompFilters.Children.Add((New-AppleText -Text "Référentiel :" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,5,6,4"))
    $cmbRef = New-Object System.Windows.Controls.ComboBox; $cmbRef.Name = "CmbComplianceRefFilter"; $cmbRef.Width = 135; $cmbRef.Margin = New-Object System.Windows.Thickness(0, 0, 12, 4)
    foreach ($rf in @("Tous", "CIS L1", "ANSSI Hygiène", "ANSSI BP-028")) { [void]$cmbRef.Items.Add($rf) }
    $cmbRef.SelectedIndex = 0
    $script:Ui.CmbComplianceRefFilter = $cmbRef
    [void]$wCompFilters.Children.Add($cmbRef)

    [void]$wCompFilters.Children.Add((New-AppleText -Text "Statut :" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,5,6,4"))
    $cmbSt = New-Object System.Windows.Controls.ComboBox; $cmbSt.Name = "CmbComplianceStatusFilter"; $cmbSt.Width = 185; $cmbSt.Margin = New-Object System.Windows.Thickness(0, 0, 12, 4)
    foreach ($stf in @("Tous", "FAIL", "PASS", "Non vérifiable (Mode Standard)")) { [void]$cmbSt.Items.Add($stf) }
    $cmbSt.SelectedIndex = 0
    $script:Ui.CmbComplianceStatusFilter = $cmbSt
    [void]$wCompFilters.Children.Add($cmbSt)

    $txtCompCnt = New-AppleText -Text "0 contrôle affiché" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,5,0,4"
    $script:Ui.TxtComplianceFilterCount = $txtCompCnt
    [void]$wCompFilters.Children.Add($txtCompCnt)
    [void]$spComp.Children.Add($wCompFilters)

    # Ligne d'invitation discrète tant que 0 contrôle n'est chargé (masque le grand cadre gris vide)
    $compEmptyInvite = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,2,0,0"
    $compEmptyInvite.Name    = "ComplianceEmptyInviteRow"
    $compEmptyInvite.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
    $txtCompEmpty = New-AppleText -Text "Aucun contrôle chargé — cliquez sur « Lancer Audit Conformité » pour évaluer le poste (CIS L1, ANSSI, MITRE — lecture seule)." -Size 11.5 -ColorKey "TextSecondaryBrush"
    $compEmptyInvite.Child = $txtCompEmpty
    $script:Ui.ComplianceEmptyInviteRow = $compEmptyInvite
    $script:Ui.TxtComplianceEmptyInvite = $txtCompEmpty
    [void]$spComp.Children.Add($compEmptyInvite)

    # Liste virtualisée (masquée tant que 0 contrôle chargé)
    $lbComp = New-Object System.Windows.Controls.ListBox
    $lbComp.Name            = "LstComplianceResults"
    $lbComp.Visibility      = "Collapsed"
    $lbComp.BorderThickness = New-Object System.Windows.Thickness(1)
    $lbComp.SetResourceReference([System.Windows.Controls.Control]::BorderBrushProperty, "BorderBrush")
    $lbComp.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "InputBgBrush")
    $lbComp.MaxHeight       = 340
    $lbComp.MinHeight       = 90
    $lbComp.HorizontalContentAlignment = "Stretch"
    [System.Windows.Controls.VirtualizingStackPanel]::SetIsVirtualizing($lbComp, $true)
    [System.Windows.Controls.VirtualizingStackPanel]::SetVirtualizationMode($lbComp, [System.Windows.Controls.VirtualizationMode]::Recycling)
    [System.Windows.Controls.ScrollViewer]::SetCanContentScroll($lbComp, $true)
    [System.Windows.Controls.ScrollViewer]::SetHorizontalScrollBarVisibility($lbComp, [System.Windows.Controls.ScrollBarVisibility]::Disabled)
    [System.Windows.Controls.ScrollViewer]::SetVerticalScrollBarVisibility($lbComp, [System.Windows.Controls.ScrollBarVisibility]::Auto)

    $compItemStyle = New-Object System.Windows.Style([System.Windows.Controls.ListBoxItem])
    [void]$compItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::PaddingProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$compItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BackgroundProperty, [System.Windows.Media.Brushes]::Transparent)))
    [void]$compItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BorderThicknessProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$compItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::HorizontalContentAlignmentProperty, [System.Windows.HorizontalAlignment]::Stretch)))
    $compCtrlTpl = [System.Windows.Markup.XamlReader]::Parse('<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ListBoxItem"><ContentPresenter/></ControlTemplate>')
    [void]$compItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::TemplateProperty, $compCtrlTpl)))
    $lbComp.ItemContainerStyle = $compItemStyle

    $compDataTplXml = @'
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
  <Border BorderBrush="{DynamicResource BorderBrush}" BorderThickness="0,0,0,1" Padding="10,7" Background="Transparent">
    <Grid>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="{Binding StatusColor}" CornerRadius="6" Padding="7,2" Margin="0,2,10,0" VerticalAlignment="Top">
        <TextBlock Text="{Binding StatusShort}" Foreground="White" FontSize="10.5" FontWeight="SemiBold"/>
      </Border>
      <StackPanel Grid.Column="1">
        <WrapPanel>
          <TextBlock Text="{Binding Id}" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="{DynamicResource AccentBrush}" Margin="0,0,8,0"/>
          <TextBlock Text="{Binding Titre}" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimaryBrush}" TextWrapping="Wrap"/>
        </WrapPanel>
        <TextBlock Text="{Binding MetaLine}" FontSize="10.5" Foreground="{DynamicResource TextSecondaryBrush}" Margin="0,2,0,0" TextWrapping="Wrap"/>
        <TextBlock Text="{Binding Detail}" FontSize="11" Foreground="{DynamicResource TextSecondaryBrush}" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
      <Border Grid.Column="2" Background="{Binding SevColor}" CornerRadius="6" Padding="7,2" Margin="10,2,0,0" VerticalAlignment="Top">
        <TextBlock Text="{Binding Severite}" Foreground="White" FontSize="10.5" FontWeight="SemiBold"/>
      </Border>
    </Grid>
  </Border>
</DataTemplate>
'@
    $lbComp.ItemTemplate = [System.Windows.Markup.XamlReader]::Parse($compDataTplXml)
    $script:Ui.LstComplianceResults = $lbComp
    [void]$spComp.Children.Add($lbComp)

    $script:Ui.AuditComplianceExportHost = New-Object System.Windows.Controls.StackPanel
    $script:Ui.AuditComplianceExportHost.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
    [void]$spComp.Children.Add($script:Ui.AuditComplianceExportHost)

    $cComp.Child = $spComp
    [void]$pnlCompliance.Children.Add($cComp)

    # Carte compacte : Chasse Sigma .evtx (7j) — lecture seule, partagée avec l'onglet Rapport
    $cSigma = New-UiCard -Margin "0,0,0,14"
    $cSigma.Name    = "AuditSigmaHuntCard"
    $cSigma.Padding = New-Object System.Windows.Thickness(16, 13, 16, 13)
    $spSig = New-Object System.Windows.Controls.StackPanel

    $gSigHdr = New-Object System.Windows.Controls.Grid
    $sg0 = New-Object System.Windows.Controls.ColumnDefinition; $sg0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $sg1 = New-Object System.Windows.Controls.ColumnDefinition; $sg1.Width = [System.Windows.GridLength]::Auto
    [void]$gSigHdr.ColumnDefinitions.Add($sg0); [void]$gSigHdr.ColumnDefinitions.Add($sg1)

    $spSigTit = New-Object System.Windows.Controls.StackPanel
    [void]$spSigTit.Children.Add((New-AppleText -Text "Chasse Sigma .evtx (7j)" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spSigTit.Children.Add((New-AppleText -Text "Détection lecture seule sur les journaux Windows (PowerShell 4104, Security 1102 / 4625 / 4720...) — résumé synchronisé avec l'onglet Rapport." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,12,0"))
    [System.Windows.Controls.Grid]::SetColumn($spSigTit, 0); [void]$gSigHdr.Children.Add($spSigTit)

    $btnAuditSigma = New-Object System.Windows.Controls.Button
    $btnAuditSigma.Name    = "BtnAuditRunSigmaHunt"
    $btnAuditSigma.Content = "Chasse Sigma .evtx (7j)"
    $btnAuditSigma.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnAuditSigma.VerticalAlignment = "Center"
    $script:Ui.BtnAuditRunSigmaHunt = $btnAuditSigma
    [System.Windows.Controls.Grid]::SetColumn($btnAuditSigma, 1); [void]$gSigHdr.Children.Add($btnAuditSigma)
    [void]$spSig.Children.Add($gSigHdr)

    $txtSigSum = New-AppleText -Text "Aucune chasse exécutée dans cette session." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,10,0,0"
    $txtSigSum.Name = "TxtAuditSigmaSummary"
    $txtSigSum.TextWrapping = "Wrap"
    $script:Ui.TxtAuditSigmaSummary = $txtSigSum
    [void]$spSig.Children.Add($txtSigSum)

    $sigResHost = New-Object System.Windows.Controls.StackPanel
    $sigResHost.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
    $script:Ui.AuditSigmaResultsHost = $sigResHost
    [void]$spSig.Children.Add($sigResHost)

    $cSigma.Child = $spSig
    [void]$pnlCompliance.Children.Add($cSigma)
    [void]$auditRoot.Children.Add($pnlCompliance)

    $btnAuditSigma.Add_Click({
        Invoke-DiagTrameSigmaHuntShared -ErrorPanel $script:Ui.AuditSigmaResultsHost
    })

    # Événements de la carte Conformité CIS / ANSSI / MITRE
    $cmbSev.Add_SelectionChanged({ Update-AuditComplianceListFilter })
    $cmbRef.Add_SelectionChanged({ Update-AuditComplianceListFilter })
    $cmbSt.Add_SelectionChanged({  Update-AuditComplianceListFilter })

    $btnRunComp.Add_Click({
        [void](Import-DiagTrameModule -Name "Scoring")
        [void](Import-DiagTrameModule -Name "ComplianceEngine")
        if ($script:Ui.BtnAuditRunCompliance) {
            $script:Ui.BtnAuditRunCompliance.IsEnabled = $false
            $script:Ui.BtnAuditRunCompliance.Content   = "Audit en cours..."
        }
        $expHost = $script:Ui.AuditComplianceExportHost
        if ($expHost) { $expHost.Children.Clear() }

        Start-AsyncTask -StatusMessage "Audit Conformité CIS / ANSSI / MITRE en lecture seule..." -ErrorPanel $expHost -WorkBlock {
            return (Invoke-DiagTrameComplianceAudit)
        } -OnComplete {
            param($res)
            $data = if ($res -is [array] -and $res.Count -gt 0) { $res[0] } else { $res }
            if ($null -ne $data -and $data.PSObject.Properties["Score"]) {
                $script:LastComplianceAuditData = $data
                Render-AuditCompliancePanel -AuditData $data
                $TxtStatusBar.Text = "Audit Conformité terminé ($($data.DurationMs) ms) : $($data.Summary)"
            }
        } -OnFinally {
            if ($script:Ui.BtnAuditRunCompliance) {
                $script:Ui.BtnAuditRunCompliance.IsEnabled = $true
                $script:Ui.BtnAuditRunCompliance.Content   = "Lancer Audit Conformité"
            }
        }
    })

    $btnExportBundle.Add_Click({
        $expHost = $script:Ui.AuditComplianceExportHost
        if ($expHost) { $expHost.Children.Clear() }
        if ($null -eq $script:LastComplianceAuditData) {
            $TxtStatusBar.Text = "Lancez d'abord l'audit conformité avant d'exporter les scripts."
            return
        }
        try {
            [void](Import-DiagTrameModule -Name "ComplianceEngine")
            $bRes = Export-DiagTrameRemediationBundle -AuditResult $script:LastComplianceAuditData
            if (-not $bRes.Ok) {
                Show-GuiError -Titre "Export Scripts Conformité" -Message $bRes.Error -TargetPanel $expHost
                return
            }
            $cExp = New-UiCard -BgKey "CardSubtleBgBrush" -BorderKey "GreenBrush" -Margin "0,2,0,0"
            $cExp.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
            $spE = New-Object System.Windows.Controls.StackPanel
            [void]$spE.Children.Add((New-AppleText -Text "Pack Correction + Rollback exporté ($($bRes.RuleCount) règle(s) FAIL — aucune exécution directe)" -Size 12 -Weight "SemiBold" -ColorKey "GreenBrush"))
            [void]$spE.Children.Add((New-AppleText -Text "Dossier : $($bRes.BundleDir)" -Size 11 -ColorKey "TextPrimaryBrush" -Margin "0,3,0,2"))
            [void]$spE.Children.Add((New-AppleText -Text "Fichiers : Remediate-DiagTrame.ps1 (-WhatIf + commentaires d'impact métier) & Rollback-DiagTrame.ps1 (valeurs réelles capturées)." -Size 10.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,6"))
            $bOpenB = New-Object System.Windows.Controls.Button
            $bOpenB.Content = "Ouvrir le dossier généré"
            $bOpenB.Style   = $Window.FindResource("SecondaryButtonStyle")
            $bOpenB.FontSize = 11; $bOpenB.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4)
            $bOpenB.HorizontalAlignment = "Left"
            $bOpenB.Tag = $bRes.BundleDir
            $bOpenB.Add_Click({ param($s, $e) try { Start-Process "explorer.exe" -ArgumentList "`"$($s.Tag)`"" } catch {} })
            [void]$spE.Children.Add($bOpenB)
            $cExp.Child = $spE
            if ($expHost) { [void]$expHost.Children.Add($cExp) }
            $TxtStatusBar.Text = "Scripts Correction + Rollback générés dans $($bRes.BundleDir)."
        } catch {
            Show-GuiError -Titre "Export Scripts Conformité" -Message $_.Exception.Message -TargetPanel $expHost
        }
    })

    $btnOpenCompDir.Add_Click({ Open-DiagTrameExportsSubFolder -SubFolder "Compliance" })

    # ==========================================================================
    # SOUS-VUE 2 (Index 1) : PARC & LAN 3D (LAN/ARP 3D + COLLECTES MULTI-POSTES + CONFIG RÉSEAU)
    # ==========================================================================
    $pnlFleetLan = New-Object System.Windows.Controls.StackPanel
    $pnlFleetLan.Name       = "AuditPnlFleetLan"
    $pnlFleetLan.Visibility = "Collapsed"
    $script:Ui.AuditPnlFleetLan = $pnlFleetLan

    # Carte 1 : Découverte LAN / ARP Workgroup + Cartographie 3D interactive (bascule Vue 3D / Vue Liste)
    $cLan = New-UiCard -Margin "0,0,0,14"
    $spLan = New-Object System.Windows.Controls.StackPanel

    $gLanHdr = New-Object System.Windows.Controls.Grid; $gLanHdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $lhc0 = New-Object System.Windows.Controls.ColumnDefinition; $lhc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $lhc1 = New-Object System.Windows.Controls.ColumnDefinition; $lhc1.Width = [System.Windows.GridLength]::Auto
    [void]$gLanHdr.ColumnDefinitions.Add($lhc0); [void]$gLanHdr.ColumnDefinitions.Add($lhc1)

    $spLanTitle = New-Object System.Windows.Controls.StackPanel
    [void]$spLanTitle.Children.Add((New-AppleText -Text "Découverte LAN & Table ARP (Workgroup / PME)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spLanTitle.Children.Add((New-AppleText -Text "Ping parallèle + table ARP + DNS/NetBIOS + ports 445/3389/5985 • Cartographie 3D interactive & export HTML hors-ligne." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($spLanTitle, 0); [void]$gLanHdr.Children.Add($spLanTitle)

    # Bascule pilule Vue 3D / Vue Liste
    $lanViewPill = New-Object System.Windows.Controls.Border
    $lanViewPill.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $lanViewPill.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $lanViewPill.BorderThickness = New-Object System.Windows.Thickness(1)
    $lanViewPill.CornerRadius    = New-Object System.Windows.CornerRadius(9)
    $lanViewPill.Padding         = New-Object System.Windows.Thickness(3)
    $lanViewPill.VerticalAlignment = "Center"
    $spLanMode = New-Object System.Windows.Controls.StackPanel; $spLanMode.Orientation = "Horizontal"
    $bLan3D   = New-Object System.Windows.Controls.Button; $bLan3D.Name   = "BtnAuditLanMode3D";   $bLan3D.Content   = "Vue 3D";    $bLan3D.Style   = $Window.FindResource("SegmentedButtonStyle"); $bLan3D.FontSize   = 11.5; $bLan3D.Padding   = New-Object System.Windows.Thickness(12, 5, 12, 5)
    $bLanList = New-Object System.Windows.Controls.Button; $bLanList.Name = "BtnAuditLanModeList"; $bLanList.Content = "Vue Liste"; $bLanList.Style = $Window.FindResource("SegmentedButtonStyle"); $bLanList.FontSize = 11.5; $bLanList.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5)
    $script:Ui.BtnAuditLanMode3D   = $bLan3D
    $script:Ui.BtnAuditLanModeList = $bLanList
    $bLan3D.Add_Click({   Set-AuditLanDisplayMode -Mode "3D" })
    $bLanList.Add_Click({ Set-AuditLanDisplayMode -Mode "Liste" })
    [void]$spLanMode.Children.Add($bLan3D); [void]$spLanMode.Children.Add($bLanList)
    $lanViewPill.Child = $spLanMode
    [System.Windows.Controls.Grid]::SetColumn($lanViewPill, 1); [void]$gLanHdr.Children.Add($lanViewPill)
    [void]$spLan.Children.Add($gLanHdr)

    $gLanBar = New-Object System.Windows.Controls.Grid; $gLanBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $lc0 = New-Object System.Windows.Controls.ColumnDefinition; $lc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $lc1 = New-Object System.Windows.Controls.ColumnDefinition; $lc1.Width = [System.Windows.GridLength]::Auto
    [void]$gLanBar.ColumnDefinitions.Add($lc0); [void]$gLanBar.ColumnDefinitions.Add($lc1)

    $gLanSubnetWrap = New-Object System.Windows.Controls.Grid
    $gLanSubnetWrap.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $tbLanSubnet = New-Object System.Windows.Controls.TextBox
    $tbLanSubnet.Style = $Window.FindResource("DarkTextBoxStyle")
    $tbLanSubnet.Text  = ""
    $tbLanSubnet.ToolTip = "Sous-réseau CIDR optionnel (ex. 192.168.1.0/24). Laisser vide pour auto-détection."
    $tbLanPlaceholder = New-AppleText -Text "Sous-réseau auto (ex: 192.168.1.0/24)" -Size 12 -ColorKey "TextSecondaryBrush" -Margin "10,0,8,0"
    $tbLanPlaceholder.VerticalAlignment = "Center"
    $tbLanPlaceholder.IsHitTestVisible  = $false
    $tbLanPlaceholder.Opacity           = 0.65
    $tbLanSubnet.Tag = $tbLanPlaceholder
    $tbLanSubnet.Add_TextChanged({
        param($s, $e)
        if ($s.Tag) {
            $s.Tag.Visibility = if ([string]::IsNullOrEmpty($s.Text)) { "Visible" } else { "Collapsed" }
        }
    })
    $script:Ui.AuditLanSubnetBox = $tbLanSubnet
    [void]$gLanSubnetWrap.Children.Add($tbLanSubnet)
    [void]$gLanSubnetWrap.Children.Add($tbLanPlaceholder)
    [System.Windows.Controls.Grid]::SetColumn($gLanSubnetWrap, 0); [void]$gLanBar.Children.Add($gLanSubnetWrap)

    $spLanBtns = New-Object System.Windows.Controls.StackPanel; $spLanBtns.Orientation = "Horizontal"
    $btnLanDisc = New-Object System.Windows.Controls.Button; $btnLanDisc.Name = "BtnAuditLanDiscover"; $btnLanDisc.Content = "Découvrir le LAN"; $btnLanDisc.Style = $Window.FindResource("PrimaryButtonStyle"); $btnLanDisc.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $btnLanUse  = New-Object System.Windows.Controls.Button; $btnLanUse.Name  = "BtnAuditLanUseHosts"; $btnLanUse.Content  = "Cibler les hôtes Windows"; $btnLanUse.Style = $Window.FindResource("SecondaryButtonStyle")
    [void]$spLanBtns.Children.Add($btnLanDisc); [void]$spLanBtns.Children.Add($btnLanUse)
    [System.Windows.Controls.Grid]::SetColumn($spLanBtns, 1); [void]$gLanBar.Children.Add($spLanBtns)
    [void]$spLan.Children.Add($gLanBar)

    $txtLanSum = New-AppleText -Text "Cliquez sur « Découvrir le LAN » pour cartographier automatiquement le réseau en 3D et en liste." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,8"
    $script:Ui.TxtAuditLanSummary = $txtLanSum
    [void]$spLan.Children.Add($txtLanSum)

    # Conteneur Vue 3D : barre d'outils 3D (Export HTML 3D + Intégrer au Rapport) + Grille [Canvas 3D | Inspecteur latéral]
    $pnlLan3D = New-Object System.Windows.Controls.StackPanel
    $script:Ui.AuditLan3DContainer = $pnlLan3D

    $w3DBar = New-Object System.Windows.Controls.WrapPanel; $w3DBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $btnExpHtml3D = New-Object System.Windows.Controls.Button
    $btnExpHtml3D.Name    = "BtnAuditExportHtml3D"
    $btnExpHtml3D.Content = "Export HTML 3D (Client)"
    $btnExpHtml3D.Style   = $Window.FindResource("SuccessButtonStyle")
    $btnExpHtml3D.FontSize = 11.5; $btnExpHtml3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnExpHtml3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)
    $btnExpHtml3D.ToolTip = "Génère une carte 3D interactive 100 % hors-ligne dans Exports\Cartes\ et l'ouvre dans le navigateur"
    $script:Ui.BtnAuditExportHtml3D = $btnExpHtml3D

    $btnCapRep3D = New-Object System.Windows.Controls.Button
    $btnCapRep3D.Name    = "BtnAuditCapture3DRapport"
    $btnCapRep3D.Content = "Intégrer au Rapport"
    $btnCapRep3D.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnCapRep3D.FontSize = 11.5; $btnCapRep3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnCapRep3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)
    $btnCapRep3D.ToolTip = "Capture la vue 3D actuelle (PNG/Base64) pour l'insérer automatiquement dans le rapport HTML"
    $script:Ui.BtnAuditCapture3DRapport = $btnCapRep3D

    $btnExpand3D = New-Object System.Windows.Controls.Button
    $btnExpand3D.Name    = "BtnAuditExpand3D"
    $btnExpand3D.Content = "Agrandir"
    $btnExpand3D.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnExpand3D.FontSize = 11.5; $btnExpand3D.Padding = New-Object System.Windows.Thickness(12, 5, 12, 5); $btnExpand3D.Margin = New-Object System.Windows.Thickness(0, 0, 8, 4)
    $btnExpand3D.ToolTip = "Ouvrir la cartographie 3D interactive dans une fenêtre dédiée redimensionnable"
    $script:Ui.BtnAuditExpand3D = $btnExpand3D

    $txt3DStatus = New-AppleText -Text "" -Size 11 -ColorKey "GreenBrush" -Margin "4,0,0,0"
    $txt3DStatus.VerticalAlignment = "Center"
    $script:Ui.TxtAudit3DStatus = $txt3DStatus

    [void]$w3DBar.Children.Add($btnExpHtml3D)
    [void]$w3DBar.Children.Add($btnCapRep3D)
    [void]$w3DBar.Children.Add($btnExpand3D)
    [void]$w3DBar.Children.Add($txt3DStatus)
    [void]$pnlLan3D.Children.Add($w3DBar)

    $g3DSplit = New-Object System.Windows.Controls.Grid
    $sc3d0 = New-Object System.Windows.Controls.ColumnDefinition; $sc3d0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $sc3d1 = New-Object System.Windows.Controls.ColumnDefinition; $sc3d1.Width = New-Object System.Windows.GridLength(276)
    [void]$g3DSplit.ColumnDefinitions.Add($sc3d0); [void]$g3DSplit.ColumnDefinitions.Add($sc3d1)

    $topoHost = New-Object System.Windows.Controls.Border
    $topoHost.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
    $script:Ui.AuditTopo3DHost = $topoHost
    $topoHost.Child = New-AppleText -Text "⏳ Chargement de la topologie 3D réseau..." -Size 12 -ColorKey "TextSecondaryBrush"
    $Window.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{
        if ($null -eq $script:Ui.AuditTopo3DHost) { return }
        if (Test-Path "Function:\New-DiagTrameTopo3DControl") {
            $script:AuditTopo3DCtrl = New-DiagTrameTopo3DControl -Theme $script:CurrentTheme -Height 430 -HideExpandButton -OnNodeSelected {
                param($clickedNode)
                Render-AuditTopo3DInspector -Node $clickedNode
            }
            if ($script:AuditTopo3DCtrl -and $script:AuditTopo3DCtrl.State -and $script:AuditTopo3DCtrl.State.DetailCard) {
                $script:AuditTopo3DCtrl.State.DetailCard.MaxWidth = 0
            }
            $script:Ui.AuditTopo3DHost.Child = $script:AuditTopo3DCtrl.Control
        } else {
            $script:Ui.AuditTopo3DHost.Child = New-AppleText -Text "Module DiagTrame.Topo3D.ps1 non chargé." -Size 12 -ColorKey "OrangeBrush"
        }
    }) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($topoHost, 0); [void]$g3DSplit.Children.Add($topoHost)

    # Carte Inspecteur latéral dédiée
    $inspCard = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,0,0"
    $inspCard.Padding = New-Object System.Windows.Thickness(12, 12, 12, 12)
    $inspScroll = New-Object System.Windows.Controls.ScrollViewer
    $inspScroll.VerticalScrollBarVisibility = "Auto"
    $inspScroll.MaxHeight = 470
    $inspBody = New-Object System.Windows.Controls.StackPanel
    $script:Ui.AuditTopo3DInspectorBody = $inspBody
    $inspScroll.Content = $inspBody
    $inspCard.Child = $inspScroll
    [System.Windows.Controls.Grid]::SetColumn($inspCard, 1); [void]$g3DSplit.Children.Add($inspCard)
    [void]$pnlLan3D.Children.Add($g3DSplit)
    [void]$spLan.Children.Add($pnlLan3D)

    Render-AuditTopo3DInspector -Node $null

    # Conteneur Vue Liste (tableau texte classique)
    $pnlLanList = New-Object System.Windows.Controls.StackPanel
    $pnlLanList.Visibility = "Collapsed"
    $script:Ui.AuditLanListContainer = $pnlLanList
    $script:Ui.AuditLanResultsHost   = $pnlLanList
    [void]$spLan.Children.Add($pnlLanList)

    $cLan.Child = $spLan
    [void]$pnlFleetLan.Children.Add($cLan)

    $btnExpand3D.Add_Click({
        if ($null -eq $script:AuditTopo3DCtrl) { return }
        if (Test-Path "Function:\Show-DiagTrameTopo3DExpandedWindow") {
            $null = Show-DiagTrameTopo3DExpandedWindow -SourceState $script:AuditTopo3DCtrl.State
            $TxtStatusBar.Text = "Cartographie 3D ouverte en fenêtre dédiée redimensionnable."
        }
    })

    $btnExpHtml3D.Add_Click({
        if ($null -eq $script:AuditTopo3DCtrl -or $null -eq $script:AuditTopo3DCtrl.State.Model -or @($script:AuditTopo3DCtrl.State.Model.Nodes).Count -eq 0) {
            $TxtStatusBar.Text = "Lancez d'abord « Découvrir le LAN » pour exporter la carte 3D HTML."
            return
        }
        try {
            $expRes = Export-Topo3DInteractiveHtml -Source $script:AuditTopo3DCtrl -DefaultTheme $script:CurrentTheme
            if ($expRes -and $expRes.Ok) {
                if (Test-Path "Function:\Save-DiagTrameClientArtifact") {
                    try { $null = Save-DiagTrameClientArtifact -ClientName $script:ActiveClientName -SourcePath $expRes.FilePath -Kind "Cartes" } catch {}
                }
                if ($script:Ui.TxtAudit3DStatus) { $script:Ui.TxtAudit3DStatus.Text = "✓ Exporté : Exports\Cartes\$($expRes.FileName)" }
                $TxtStatusBar.Text = "Carte 3D interactive exportée dans Exports\Cartes\$($expRes.FileName) (+ copie dossier client) — ouverture navigateur..."
                Start-Process $expRes.FilePath
            }
        } catch {
            Show-GuiError -Titre "Export HTML 3D" -Message $_.Exception.Message
        }
    })

    $btnCapRep3D.Add_Click({
        if ($null -eq $script:AuditTopo3DCtrl -or $null -eq $script:AuditTopo3DCtrl.State.Model -or @($script:AuditTopo3DCtrl.State.Model.Nodes).Count -eq 0) {
            $TxtStatusBar.Text = "Lancez d'abord « Découvrir le LAN » pour capturer la carte 3D."
            return
        }
        try {
            $cap = Export-Topo3DCanvasPng -Target $script:AuditTopo3DCtrl -Width 960 -Height 520
            if ($cap -and $cap.Ok) {
                $m = $script:AuditTopo3DCtrl.State.Model
                $script:LastTopo3DCaptureData = [PSCustomObject]@{
                    CapturedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                    SubnetCidr = [string]$m.SubnetCidr
                    NodeCount  = @($m.Nodes).Count
                    Stats      = $m.Stats
                    Width      = $cap.Width
                    Height     = $cap.Height
                    DataUri    = $cap.DataUri
                }
                if ($script:Ui.TxtAudit3DStatus) { $script:Ui.TxtAudit3DStatus.Text = "✓ Capture 3D prête pour le Rapport HTML ($($m.SubnetCidr), $(@($m.Nodes).Count) nœuds)" }
                $TxtStatusBar.Text = "Capture 3D intégrée à la session — sera insérée automatiquement dans le Rapport HTML."
            }
        } catch {
            Show-GuiError -Titre "Capture 3D pour Rapport" -Message $_.Exception.Message
        }
    })

    $btnLanDisc.Add_Click({
        $cidr = if ($script:Ui.AuditLanSubnetBox) { $script:Ui.AuditLanSubnetBox.Text.Trim() } else { "" }
        $panel = $script:Ui.AuditLanResultsHost; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Découverte LAN Workgroup (ARP + ping parallèle + DNS/NetBIOS + 445/3389/5985)..." -ErrorPanel $panel -Arguments @{ SubnetArg = $cidr } -WorkBlock {
            param($SubnetArg)
            return (Invoke-DiagTrameLanDiscovery -SubnetCidr $SubnetArg)
        } -OnComplete {
            param($raw)
            $lan = $raw | Select-Object -First 1
            $dest = $script:Ui.AuditLanResultsHost
            if ($null -eq $dest -or $null -eq $lan) { return }
            $script:LastLanDiscoveryData = $lan
            $dest.Children.Clear()
            $sumLine = "Sous-réseau $($lan.SubnetCidr) — $($lan.HostCount) hôte(s) détecté(s) en $($lan.DurationMs) ms | SMB(445)=$($lan.SmbCount) • RDP(3389)=$($lan.RdpCount) • WinRM(5985)=$($lan.WinRmCount)"
            if ($script:Ui.TxtAuditLanSummary) {
                $script:Ui.TxtAuditLanSummary.Text = $sumLine
                $script:Ui.TxtAuditLanSummary.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "GreenBrush")
            }
            [void]$dest.Children.Add((New-AppleText -Text $sumLine -Size 12 -Weight "SemiBold" -ColorKey "GreenBrush" -Margin "0,4,0,6"))
            $tbOut = New-Object System.Windows.Controls.TextBox
            $tbOut.Style = $Window.FindResource("DarkTextBoxStyle")
            $tbOut.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
            $tbOut.FontSize = 11.5; $tbOut.IsReadOnly = $true; $tbOut.TextWrapping = "NoWrap"
            $tbOut.MaxHeight = 220; $tbOut.VerticalScrollBarVisibility = "Auto"; $tbOut.HorizontalScrollBarVisibility = "Auto"
            $lines = New-Object System.Collections.Generic.List[string]
            $lines.Add(("{0,-15} {1,-18} {2,-18} {3,-22} {4}" -f "IP", "Hôte (DNS/NB)", "MAC", "Ports ouverts", "Rôle"))
            $lines.Add(("-" * 96))
            foreach ($h in @($lan.Hosts)) {
                $ps = New-Object System.Collections.Generic.List[string]
                if ($h.Port445)  { $ps.Add("445") }
                if ($h.Port3389) { $ps.Add("3389") }
                if ($h.Port5985) { $ps.Add("5985") }
                $pTxt = if ($ps.Count -gt 0) { $ps -join "," } else { "-" }
                $lines.Add(("{0,-15} {1,-18} {2,-18} {3,-22} {4}" -f $h.IP, $h.HostName, $(if ($h.Mac) { $h.Mac } else { "N/A" }), $pTxt, $h.HostRole))
            }
            $tbOut.Text = ($lines -join "`r`n")
            [void]$dest.Children.Add($tbOut)

            # Alimentation automatique de la cartographie 3D interactive
            if ($null -ne $script:AuditTopo3DCtrl -and (Test-Path "Function:\Update-DiagTrameTopo3DData")) {
                $null = Update-DiagTrameTopo3DData -Controller $script:AuditTopo3DCtrl -DiscoveryData $lan -AuditData $script:LastFleetAuditData
                Render-AuditTopo3DInspector -Node $null
            }
            try { Update-AuditUnifiedKpiHeader } catch {}
            try { Update-RapportSessionPills } catch {}
            $TxtStatusBar.Text = "Découverte LAN terminée : $($lan.HostCount) hôte(s) cartographiés en 3D sur $($lan.SubnetCidr)."
        }
    })

    Set-AuditLanDisplayMode -Mode $script:AuditLanDisplayMode

    $btnLanUse.Add_Click({
        if ($null -eq $script:LastLanDiscoveryData -or @($script:LastLanDiscoveryData.Hosts).Count -eq 0) {
            $TxtStatusBar.Text = "Lancez d'abord « Découvrir le LAN » pour renseigner les cibles."
            return
        }
        $winHosts = @($script:LastLanDiscoveryData.Hosts | Where-Object { $_.Port5985 -or $_.Port445 -or $_.Port3389 -or $_.IsLocal } | ForEach-Object { if ($_.IsLocal) { $env:COMPUTERNAME } else { $_.IP } })
        if ($winHosts.Count -eq 0) { $winHosts = @($env:COMPUTERNAME) }
        if ($script:Ui.AuditFleetHostsBox) { $script:Ui.AuditFleetHostsBox.Text = ($winHosts -join ", ") }
        $TxtStatusBar.Text = "$($winHosts.Count) cible(s) Windows pré-remplie(s) pour l'audit parc."
    })

    # Carte 2 : Collectes Multi-Postes (Import JSON & Collecteur Portable — recentré multi-postes, sans doublon avec Conformité locale)
    $cFleet = New-UiCard -Margin "0,0,0,14"
    $cFleet.Name = "AuditMultiHostCollectCard"
    $spFl = New-Object System.Windows.Controls.StackPanel
    [void]$spFl.Children.Add((New-AppleText -Text "Collectes Multi-Postes (Import JSON & Collecteur Portable)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spFl.Children.Add((New-AppleText -Text "Consolidation parc PME/AD : import multi-JSON (Exports\Collectes\), générateur Collect-Node.ps1 ou sondage ciblé lecture seule." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,8"))

    $tbHosts = New-Object System.Windows.Controls.TextBox
    $tbHosts.Style = $Window.FindResource("DarkTextBoxStyle")
    $tbHosts.Text  = ""
    $tbHosts.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $tbHosts.ToolTip = "Ex. : PC-COMPTA01, 192.168.1.25 (laisser vide pour auditer ce poste en lecture seule)"
    $script:Ui.AuditFleetHostsBox = $tbHosts
    [void]$spFl.Children.Add($tbHosts)

    $wFlBtns = New-Object System.Windows.Controls.WrapPanel; $wFlBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRunAudit   = New-Object System.Windows.Controls.Button; $btnRunAudit.Name   = "BtnAuditRunFleet";       $btnRunAudit.Content   = "Lancer l'Audit (Lecture seule)"; $btnRunAudit.Style   = $Window.FindResource("PrimaryButtonStyle");   $btnRunAudit.Margin   = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnImportJson = New-Object System.Windows.Controls.Button; $btnImportJson.Name = "BtnAuditImportCollectes"; $btnImportJson.Content = "Importer JSON"; $btnImportJson.Style = $Window.FindResource("SecondaryButtonStyle"); $btnImportJson.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnGenCollect = New-Object System.Windows.Controls.Button; $btnGenCollect.Name = "BtnAuditGenCollectNode"; $btnGenCollect.Content = "Collecteur portable";   $btnGenCollect.Style = $Window.FindResource("SuccessButtonStyle");   $btnGenCollect.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnOpenCol    = New-Object System.Windows.Controls.Button; $btnOpenCol.Name    = "BtnAuditOpenCollectes";  $btnOpenCol.Content    = "Dossier Collectes";     $btnOpenCol.Style    = $Window.FindResource("FlatToolbarButtonStyle"); $btnOpenCol.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnAuditAi    = New-Object System.Windows.Controls.Button; $btnAuditAi.Name    = "BtnAuditAiAssist";       $btnAuditAi.Content    = "Analyser (IA)";  $btnAuditAi.Style    = $Window.FindResource("FlatToolbarButtonStyle"); $btnAuditAi.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnAuditAi.ToolTip = "Priorise les failles AD / Workgroup relevées et propose un plan d'action sécurisé"
    $btnAuditAi.Add_Click({
        param($s, $e)
        Invoke-DiagTrameAiAssistAsync -Scope "Audit" -TargetPanel $script:Ui.AuditAiAssistHost -TriggerButton $s
    })
    $script:Ui.BtnAuditAiAssist = $btnAuditAi
    $btnGoRem      = New-Object System.Windows.Controls.Button; $btnGoRem.Name      = "BtnAuditGoRemediation";  $btnGoRem.Content      = "Remédiation →";                 $btnGoRem.Style      = $Window.FindResource("FlatToolbarButtonStyle"); $btnGoRem.Margin    = New-Object System.Windows.Thickness(0, 0, 0, 6)
    [void]$wFlBtns.Children.Add($btnRunAudit); [void]$wFlBtns.Children.Add($btnImportJson); [void]$wFlBtns.Children.Add($btnGenCollect); [void]$wFlBtns.Children.Add($btnOpenCol); [void]$wFlBtns.Children.Add($btnAuditAi); [void]$wFlBtns.Children.Add($btnGoRem)
    [void]$spFl.Children.Add($wFlBtns)

    $script:Ui.AuditAiAssistHost = New-Object System.Windows.Controls.StackPanel
    [void]$spFl.Children.Add($script:Ui.AuditAiAssistHost)

    $script:Ui.AuditCollectBannerHost = New-Object System.Windows.Controls.StackPanel
    [void]$spFl.Children.Add($script:Ui.AuditCollectBannerHost)

    $script:Ui.AuditFleetResultsHost = New-Object System.Windows.Controls.StackPanel
    [void]$spFl.Children.Add($script:Ui.AuditFleetResultsHost)
    $cFleet.Child = $spFl

    # Carte 3 : Audit de Configuration Reseau (Cisco IOS, HP/Aruba, FortiGate, pfSense — DiagTrame.NetConfig.ps1)
    $cNetCfg = New-UiCard -Margin "0,0,0,14"
    $spNetCfg = New-Object System.Windows.Controls.StackPanel
    $gNetCfgHdr = New-Object System.Windows.Controls.Grid; $nch0 = New-Object System.Windows.Controls.ColumnDefinition; $nch0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); $nch1 = New-Object System.Windows.Controls.ColumnDefinition; $nch1.Width = [System.Windows.GridLength]::Auto; [void]$gNetCfgHdr.ColumnDefinitions.Add($nch0); [void]$gNetCfgHdr.ColumnDefinitions.Add($nch1); $spNetCfgTitle = New-Object System.Windows.Controls.StackPanel; [void]$spNetCfgTitle.Children.Add((New-AppleText -Text "Audit Configuration Réseau (Cisco / HP-Aruba / FortiGate / pfSense)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush")); [void]$spNetCfgTitle.Children.Add((New-AppleText -Text "Contrôle hors-ligne d'un export texte selon les baselines CIS (switch d'accès, cœur, pare-feu)." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0")); [System.Windows.Controls.Grid]::SetColumn($spNetCfgTitle, 0); [void]$gNetCfgHdr.Children.Add($spNetCfgTitle); $btnToggleNetCfg = New-Object System.Windows.Controls.Button; $btnToggleNetCfg.Name = "BtnToggleAuditNetCfg"; $btnToggleNetCfg.Content = "Déplier l'audit config ▾"; $btnToggleNetCfg.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnToggleNetCfg.FontSize = 11.5; $btnToggleNetCfg.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4); $btnToggleNetCfg.VerticalAlignment = "Center"; $script:Ui.BtnToggleAuditNetCfg = $btnToggleNetCfg; [System.Windows.Controls.Grid]::SetColumn($btnToggleNetCfg, 1); [void]$gNetCfgHdr.Children.Add($btnToggleNetCfg); [void]$spNetCfg.Children.Add($gNetCfgHdr); $netCfgBody = New-Object System.Windows.Controls.StackPanel; $netCfgBody.Name = "AuditNetConfigBodyHost"; $netCfgBody.Margin = New-Object System.Windows.Thickness(0, 10, 0, 0); $netCfgBody.Visibility = "Collapsed"; $script:Ui.AuditNetConfigBodyHost = $netCfgBody; $btnToggleNetCfg.Add_Click({ $v = ($script:Ui.AuditNetConfigBodyHost.Visibility -eq "Visible"); $script:Ui.AuditNetConfigBodyHost.Visibility = if ($v) { "Collapsed" } else { "Visible" }; $script:Ui.BtnToggleAuditNetCfg.Content = if ($v) { "Déplier l'audit config ▾" } else { "Masquer ▴" } }); [void]$spNetCfg.Children.Add($netCfgBody)

    $gNetFile = New-Object System.Windows.Controls.Grid; $gNetFile.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $nc0 = New-Object System.Windows.Controls.ColumnDefinition; $nc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $nc1 = New-Object System.Windows.Controls.ColumnDefinition; $nc1.Width = [System.Windows.GridLength]::Auto
    [void]$gNetFile.ColumnDefinitions.Add($nc0); [void]$gNetFile.ColumnDefinitions.Add($nc1)

    $tbNetCfgPath = New-Object System.Windows.Controls.TextBox
    $tbNetCfgPath.Name    = "TxtAuditNetConfigPath"
    $tbNetCfgPath.Style   = $Window.FindResource("DarkTextBoxStyle")
    $tbNetCfgPath.Text    = ""
    $tbNetCfgPath.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 0)
    $tbNetCfgPath.ToolTip = "Chemin d'un fichier de configuration texte (.txt, .cfg, .conf, .xml, .ios)"
    $script:Ui.AuditNetConfigPathBox = $tbNetCfgPath
    [System.Windows.Controls.Grid]::SetColumn($tbNetCfgPath, 0); [void]$gNetFile.Children.Add($tbNetCfgPath)

    $btnNetBrowse = New-Object System.Windows.Controls.Button
    $btnNetBrowse.Name    = "BtnAuditNetConfigBrowse"
    $btnNetBrowse.Content = "Parcourir..."
    $btnNetBrowse.Style   = $Window.FindResource("SecondaryButtonStyle")
    [System.Windows.Controls.Grid]::SetColumn($btnNetBrowse, 1); [void]$gNetFile.Children.Add($btnNetBrowse)
    [void]$netCfgBody.Children.Add($gNetFile)

    $wNetOpts = New-Object System.Windows.Controls.WrapPanel; $wNetOpts.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $lblRole = New-AppleText -Text "Rôle :" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,6,6,0"
    $cmbRole = New-Object System.Windows.Controls.ComboBox
    $cmbRole.Name = "CmbAuditNetConfigRole"; $cmbRole.Width = 155; $cmbRole.Margin = New-Object System.Windows.Thickness(0, 0, 12, 4)
    foreach ($rk in @("switch_acces", "switch_coeur", "pare_feu")) { [void]$cmbRole.Items.Add($rk) }
    $cmbRole.SelectedIndex = 0
    $script:Ui.AuditNetConfigRoleCombo = $cmbRole

    $lblVendor = New-AppleText -Text "Constructeur :" -Size 12 -Weight "SemiBold" -ColorKey "TextSecondaryBrush" -Margin "0,6,6,0"
    $cmbVendor = New-Object System.Windows.Controls.ComboBox
    $cmbVendor.Name = "CmbAuditNetConfigVendor"; $cmbVendor.Width = 135; $cmbVendor.Margin = New-Object System.Windows.Thickness(0, 0, 12, 4)
    foreach ($vk in @("Auto", "Cisco", "HP", "FortiGate", "pfSense")) { [void]$cmbVendor.Items.Add($vk) }
    $cmbVendor.SelectedIndex = 0
    $script:Ui.AuditNetConfigVendorCombo = $cmbVendor

    $btnRunNetCfg = New-Object System.Windows.Controls.Button
    $btnRunNetCfg.Name    = "BtnAuditNetConfigRun"
    $btnRunNetCfg.Content = "Auditer la configuration"
    $btnRunNetCfg.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnRunNetCfg.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 4)
    $btnRunNetCfg.Add_Click({ if ($script:Ui.AuditNetConfigBodyHost) { $script:Ui.AuditNetConfigBodyHost.Visibility = "Visible" }; if ($script:Ui.BtnToggleAuditNetCfg) { $script:Ui.BtnToggleAuditNetCfg.Content = "Masquer ▴" } }); $script:Ui.BtnAuditNetConfigRun = $btnRunNetCfg

    $btnNetRemAi = New-Object System.Windows.Controls.Button
    $btnNetRemAi.Name      = "BtnAuditNetConfigRemediation"
    $btnNetRemAi.Content   = "Générer script de remédiation (IA)"
    $btnNetRemAi.Style     = $Window.FindResource("SecondaryButtonStyle")
    $btnNetRemAi.Margin    = New-Object System.Windows.Thickness(0, 0, 0, 4)
    $btnNetRemAi.IsEnabled = $false
    $btnNetRemAi.ToolTip   = "Génère un script de remédiation en lecture seule (IA locale ou repli baselines CIS) à partir des IDs de règles non conformes uniquement (aucun secret transmis)."
    $script:Ui.BtnAuditNetConfigRemediation = $btnNetRemAi

    [void]$wNetOpts.Children.Add($lblRole); [void]$wNetOpts.Children.Add($cmbRole)
    [void]$wNetOpts.Children.Add($lblVendor); [void]$wNetOpts.Children.Add($cmbVendor)
    [void]$wNetOpts.Children.Add($btnRunNetCfg)
    [void]$wNetOpts.Children.Add($btnNetRemAi)
    [void]$netCfgBody.Children.Add($wNetOpts)

    $script:Ui.AuditNetConfigResultsHost = New-Object System.Windows.Controls.StackPanel
    [void]$netCfgBody.Children.Add($script:Ui.AuditNetConfigResultsHost)

    # Panneau lecture seule du script de remediation reseau (v9.0)
    $netRemPanel = New-Object System.Windows.Controls.StackPanel
    $netRemPanel.Name       = "AuditNetConfigRemediationPanel"
    $netRemPanel.Margin     = New-Object System.Windows.Thickness(0, 10, 0, 0)
    $netRemPanel.Visibility = "Collapsed"
    $script:Ui.AuditNetConfigRemediationPanel = $netRemPanel

    $netRemWarnBox = New-UiCard -BgKey "NoteBgBrush" -BorderKey "OrangeBrush" -Margin "0,0,0,8"
    $netRemWarnBox.Padding = New-Object System.Windows.Thickness(10, 8, 10, 8)
    $gRemWarn = New-Object System.Windows.Controls.Grid
    $rw0 = New-Object System.Windows.Controls.ColumnDefinition; $rw0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $rw1 = New-Object System.Windows.Controls.ColumnDefinition; $rw1.Width = [System.Windows.GridLength]::Auto
    [void]$gRemWarn.ColumnDefinitions.Add($rw0); [void]$gRemWarn.ColumnDefinitions.Add($rw1)

    $tbNetRemWarn = New-AppleText -Text "⚠ À relire et tester avant application en production — Script généré en lecture seule (aucune commande exécutée)." -Size 11.5 -Weight "SemiBold" -ColorKey "OrangeBrush"
    $tbNetRemWarn.TextWrapping = "Wrap"
    $tbNetRemWarn.VerticalAlignment = "Center"
    $script:Ui.TxtAuditNetConfigRemediationMeta = $tbNetRemWarn
    [System.Windows.Controls.Grid]::SetColumn($tbNetRemWarn, 0); [void]$gRemWarn.Children.Add($tbNetRemWarn)

    $btnCopyNetRem = New-Object System.Windows.Controls.Button
    $btnCopyNetRem.Name    = "BtnAuditNetConfigCopyScript"
    $btnCopyNetRem.Content = "Copier le script"
    $btnCopyNetRem.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnCopyNetRem.Margin  = New-Object System.Windows.Thickness(10, 0, 0, 0)
    $script:Ui.BtnAuditNetConfigCopyScript = $btnCopyNetRem
    [System.Windows.Controls.Grid]::SetColumn($btnCopyNetRem, 1); [void]$gRemWarn.Children.Add($btnCopyNetRem)
    $netRemWarnBox.Child = $gRemWarn
    [void]$netRemPanel.Children.Add($netRemWarnBox)

    $tbNetRemScript = New-Object System.Windows.Controls.TextBox
    $tbNetRemScript.Name       = "TxtAuditNetConfigRemediation"
    $tbNetRemScript.Style      = $Window.FindResource("DarkTextBoxStyle")
    $tbNetRemScript.IsReadOnly = $true
    $tbNetRemScript.AcceptsReturn = $true
    $tbNetRemScript.TextWrapping  = "NoWrap"
    $tbNetRemScript.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
    $tbNetRemScript.FontSize   = 11.5
    $tbNetRemScript.Height     = 220
    $tbNetRemScript.VerticalScrollBarVisibility   = "Auto"
    $tbNetRemScript.HorizontalScrollBarVisibility = "Auto"
    $script:Ui.TxtAuditNetConfigRemediation = $tbNetRemScript
    [void]$netRemPanel.Children.Add($tbNetRemScript)
    [void]$spNetCfg.Children.Add($netRemPanel)

    $cNetCfg.Child = $spNetCfg
    $auditDualGrid = New-ResponsiveTwoColumnGrid -LeftElement $cFleet -RightElement $cNetCfg -LeftWeight 1.15 -RightWeight 1.0 -Gap 14 -CompactRowGap 14 -BreakpointPx 1280 -Margin "0,0,0,14" -Name "AuditFleetNetCfgGrid" -VerticalAlignLarge "Top"
    [void]$pnlFleetLan.Children.Add($auditDualGrid)

    $btnCopyNetRem.Add_Click({
        $txtScr = if ($script:Ui.TxtAuditNetConfigRemediation) { [string]$script:Ui.TxtAuditNetConfigRemediation.Text } else { "" }
        if (-not [string]::IsNullOrWhiteSpace($txtScr)) {
            try {
                [System.Windows.Clipboard]::SetText($txtScr)
                $TxtStatusBar.Text = "Script de remédiation réseau copié dans le presse-papiers (à relire avant application)."
            } catch {
                $TxtStatusBar.Text = "Copie impossible : $($_.Exception.Message)"
            }
        }
    })

    $btnNetRemAi.Add_Click({
        $rep = $script:LastNetConfigAuditData
        if ($null -eq $rep -or (-not $rep.Ok)) {
            $TxtStatusBar.Text = "Lancez d'abord un audit de configuration réseau présentant au moins une dérive."
            return
        }
        $ep = if (Test-Path "Function:\Resolve-DiagTrameAiEndpoint") { Resolve-DiagTrameAiEndpoint } else { [PSCustomObject]@{ Port = 11435; Url = ""; Model = "local" } }
        $script:Ui.BtnAuditNetConfigRemediation.IsEnabled = $false
        Start-AsyncTask -StatusMessage "Génération du script de remédiation réseau ($($rep.Vendor) / $($rep.Role))..." -ErrorPanel $script:Ui.AuditNetConfigResultsHost -Arguments @{
            NetRepArg = $rep
            PortArg   = [int]$ep.Port
            UrlArg    = [string]$ep.Url
            ModelArg  = [string]$ep.Model
        } -WorkBlock {
            param($NetRepArg, $PortArg, $UrlArg, $ModelArg)
            return (Invoke-AiNetConfigRemediation -NetAuditReport $NetRepArg -Port $PortArg -Url $UrlArg -Model $ModelArg)
        } -OnComplete {
            param($raw)
            $rem = $raw | Select-Object -First 1
            if ($null -eq $rem -or (-not $rem.Ok)) {
                $errMsg = if ($rem -and $rem.Error) { $rem.Error } else { "Échec de génération du script de remédiation." }
                $TxtStatusBar.Text = "Remédiation réseau : $errMsg"
                return
            }
            $srcTag = if ($rem.Source -eq "AI") { "IA locale" } else { "Repli déterministe (baselines CIS)" }
            if ($script:Ui.TxtAuditNetConfigRemediationMeta) {
                $script:Ui.TxtAuditNetConfigRemediationMeta.Text = "⚠ $($rem.Warning) — Source : $srcTag ($($rem.Vendor) / $($rem.Role) • $($rem.DriftCount) dérive(s))."
            }
            if ($script:Ui.TxtAuditNetConfigRemediation) {
                $script:Ui.TxtAuditNetConfigRemediation.Text = $rem.ScriptText
            }
            if ($script:Ui.AuditNetConfigRemediationPanel) {
                $script:Ui.AuditNetConfigRemediationPanel.Visibility = "Visible"
            }
            $TxtStatusBar.Text = "Script de remédiation réseau généré ($srcTag) — À relire et tester avant application en production."
        } -OnFinally {
            if ($script:Ui.BtnAuditNetConfigRemediation -and $script:LastNetConfigAuditData -and $script:LastNetConfigAuditData.Summary.NonConformes -gt 0) {
                $script:Ui.BtnAuditNetConfigRemediation.IsEnabled = $true
            }
        }
    })

    $btnNetBrowse.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title  = "Sélectionner un fichier de configuration réseau"
        $dlg.Filter = "Configurations réseau (*.txt;*.cfg;*.conf;*.config;*.xml;*.ios;*.log;*.run)|*.txt;*.cfg;*.conf;*.config;*.xml;*.ios;*.log;*.run|Tous les fichiers (*.*)|*.*"
        if ($dlg.ShowDialog() -eq $true) {
            $script:Ui.AuditNetConfigPathBox.Text = $dlg.FileName
        }
    })

    $btnRunNetCfg.Add_Click({
        $dest = $script:Ui.AuditNetConfigResultsHost; $dest.Children.Clear()
        if (-not (Test-Path "Function:\Invoke-DiagTrameNetConfigAudit")) {
            Add-StatusRow -ParentPanel $dest -Label "Module DiagTrame.NetConfig" -Statut "ECHEC" -Detail "Module DiagTrame.NetConfig.ps1 non chargé."
            return
        }
        $cfgPath = if ($script:Ui.AuditNetConfigPathBox) { $script:Ui.AuditNetConfigPathBox.Text.Trim() } else { "" }
        if ([string]::IsNullOrWhiteSpace($cfgPath)) {
            Add-StatusRow -ParentPanel $dest -Label "Fichier requis" -Statut "ALERTE" -Detail "Sélectionnez un fichier de configuration texte via « Parcourir... »."
            return
        }
        $roleVal   = if ($script:Ui.AuditNetConfigRoleCombo -and $script:Ui.AuditNetConfigRoleCombo.SelectedItem) { [string]$script:Ui.AuditNetConfigRoleCombo.SelectedItem } else { "switch_acces" }
        $vendorVal = if ($script:Ui.AuditNetConfigVendorCombo -and $script:Ui.AuditNetConfigVendorCombo.SelectedItem) { [string]$script:Ui.AuditNetConfigVendorCombo.SelectedItem } else { "Auto" }

        $rep = Invoke-DiagTrameNetConfigAudit -Path $cfgPath -Role $roleVal -Vendor $vendorVal
        if ($script:Ui.AuditNetConfigRemediationPanel) { $script:Ui.AuditNetConfigRemediationPanel.Visibility = "Collapsed" }
        if ($script:Ui.BtnAuditNetConfigRemediation)   { $script:Ui.BtnAuditNetConfigRemediation.IsEnabled = $false }
        if (-not $rep.Ok) {
            Add-StatusRow -ParentPanel $dest -Label "Audit refusé / erreur" -Statut "ECHEC" -Detail $rep.Error
            $TxtStatusBar.Text = "Audit config réseau : $($rep.Error)"
            return
        }
        $script:LastNetConfigAuditData = $rep
        $scLvl = if ($rep.Summary.Score -ge 80) { "OK" } elseif ($rep.Summary.Score -ge 50) { "ALERTE" } else { "CRITIQUE" }
        $detTag = if ($rep.VendorDetected) { "$($rep.Vendor) (auto)" } else { "$($rep.Vendor)" }
        Add-StatusRow -ParentPanel $dest -Label "Score conformité ($detTag • $roleVal)" -Statut $scLvl -Detail "$($rep.Summary.Score)% — $($rep.Summary.Conformes) conforme(s), $($rep.Summary.NonConformes) dérive(s), $($rep.Summary.NonApplicables) N/A"

        $drifts = @($rep.Findings | Where-Object { $_.Status -eq "NonConforme" })
        if ($script:Ui.BtnAuditNetConfigRemediation) {
            $script:Ui.BtnAuditNetConfigRemediation.IsEnabled = ($drifts.Count -ge 1)
        }
        if ($drifts.Count -eq 0) {
            Add-StatusRow -ParentPanel $dest -Label "Conformité" -Statut "OK" -Detail "Aucune dérive détectée par rapport à la baseline $roleVal."
        } else {
            foreach ($df in $drifts) {
                $dSt = if ($df.Criticite -eq "Critique") { "CRITIQUE" } elseif ($df.Criticite -eq "Haute" -or $df.Criticite -eq "Moyenne") { "ALERTE" } else { "INFO" }
                $lnStr = if ($df.Ligne -gt 0) { " [L$($df.Ligne)]" } else { "" }
                Add-StatusRow -ParentPanel $dest -Label "$($df.Id) ($($df.Criticite)) — $($df.Titre)$lnStr" -Statut $dSt -Detail "$($df.Detail) Recommandation : $($df.Recommandation)"
            }
        }
        $TxtStatusBar.Text = "Audit config réseau ($detTag / $roleVal) : score $($rep.Summary.Score)% — $($drifts.Count) dérive(s)."
    })

    $btnRunAudit.Add_Click({
        $hTxt = if ($script:Ui.AuditFleetHostsBox) { $script:Ui.AuditFleetHostsBox.Text.Trim() } else { "" }
        $panel = $script:Ui.AuditFleetResultsHost; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Audit Sécurité lecture seule (Signature SMB, SMBv1, Admins/Invité, UAC, Defender/BitLocker, RDP NLA, LDAP AD)..." -ErrorPanel $panel -Arguments @{ HostsArg = $hTxt } -WorkBlock {
            param($HostsArg)
            return (Invoke-DiagTrameFleetAudit -HostsInput $HostsArg)
        } -OnComplete {
            param($raw)
            $aud = $raw | Select-Object -First 1
            if ($null -eq $aud) { return }
            $script:LastFleetAuditData = $aud
            Render-AuditFleetPanel -AuditData $aud
            $snapSuffix = ""
            if (Test-Path "Function:\Save-DiagTrameClientSnapshot") {
                try {
                    $svSnap = Save-DiagTrameClientSnapshot -ClientName $script:ActiveClientName -AuditData $aud -Phase $script:ActiveClientSnapshotPhase
                    if ($svSnap -and $svSnap.Ok) {
                        Sync-DiagTrameClientContext
                        $snapSuffix = " • Snapshot $($svSnap.PhaseLabel) archivé (Clients\$($svSnap.ClientSlug)\)"
                    }
                } catch { Write-DiagTrameLog -Level WARN -Module "Audit" -Message "Archivage snapshot client echoue : $($_.Exception.Message)" }
            }
            try { Update-AuditUnifiedKpiHeader } catch {}
            try { Update-RapportSessionPills } catch {}
            $TxtStatusBar.Text = "Audit Parc terminé : $($aud.Hosts.Count) cible(s) • Score sécurité moyen $($aud.AverageScore)/100$snapSuffix."
        }
    })

    $btnImportJson.Add_Click({
        $panel = $script:Ui.AuditFleetResultsHost; $panel.Children.Clear()
        Start-AsyncTask -StatusMessage "Import multi-JSON depuis Exports\Collectes\..." -ErrorPanel $panel -WorkBlock {
            return (Import-DiagTrameCollectesJson)
        } -OnComplete {
            param($raw)
            $imp = $raw | Select-Object -First 1
            if ($null -eq $imp) { return }
            if ($imp.HostCount -eq 0) {
                $cEmpty = New-UiCard -BgKey "NoteBgBrush" -BorderKey "NoteBorderBrush" -Margin "0,4,0,0"
                $cEmpty.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                $cEmpty.Child = New-AppleText -Text "Aucun snapshot JSON trouvé dans Exports\Collectes\. Utilisez « Générer collecteur portable » pour créer Collect-Node.ps1 et collecter vos postes Workgroup." -Size 12 -ColorKey "TextPrimaryBrush"
                [void]$script:Ui.AuditFleetResultsHost.Children.Add($cEmpty)
                $TxtStatusBar.Text = "Import multi-JSON : aucun fichier trouvé dans Exports\Collectes\."
                return
            }
            $script:LastFleetAuditData = $imp
            Render-AuditFleetPanel -AuditData $imp
            $snapImpSuffix = ""
            if (Test-Path "Function:\Save-DiagTrameClientSnapshot") {
                try {
                    $svImp = Save-DiagTrameClientSnapshot -ClientName $script:ActiveClientName -AuditData $imp -Phase $script:ActiveClientSnapshotPhase
                    if ($svImp -and $svImp.Ok) {
                        Sync-DiagTrameClientContext
                        $snapImpSuffix = " • Snapshot $($svImp.PhaseLabel) archivé (Clients\$($svImp.ClientSlug)\)"
                    }
                } catch { Write-DiagTrameLog -Level WARN -Module "Audit" -Message "Archivage snapshot import multi-JSON echoue : $($_.Exception.Message)" }
            }
            try { Update-AuditUnifiedKpiHeader } catch {}
            try { Update-RapportSessionPills } catch {}
            $TxtStatusBar.Text = "Import multi-JSON réussi : $($imp.FileCount) fichier(s) / $($imp.HostCount) poste(s) • Score moyen $($imp.AverageScore)/100$snapImpSuffix."
        }
    })

    $btnGenCollect.Add_Click({
        $dest = $script:Ui.AuditCollectBannerHost
        if ($dest) { $dest.Children.Clear() }
        try {
            $gen = Export-DiagTrameCollectNodeScript -IncludeBatchLauncher
            $cInfo = New-UiCard -BorderKey "GreenBrush" -BgKey "CardSubtleBgBrush" -Margin "0,0,0,10"
            $cInfo.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
            $spC = New-Object System.Windows.Controls.StackPanel
            [void]$spC.Children.Add((New-AppleText -Text "✓ Micro-collecteur portable généré (UTF-8 BOM, strictement lecture seule)" -Size 12.5 -Weight "SemiBold" -ColorKey "GreenBrush" -Margin "0,0,0,3"))
            [void]$spC.Children.Add((New-AppleText -Text "Script : $($gen.FilePath)" -Size 11 -ColorKey "AccentBrush" -Mono))
            if ($gen.BatchPath) {
                [void]$spC.Children.Add((New-AppleText -Text "Lanceur : $($gen.BatchPath)" -Size 11 -ColorKey "AccentBrush" -Margin "0,2,0,4" -Mono))
            }
            [void]$spC.Children.Add((New-AppleText -Text "Copiez ces fichiers sur clé USB, exécutez sur chaque poste PME puis ramenez les Collecte_*.json dans Exports\Collectes\." -Size 11.5 -ColorKey "TextSecondaryBrush"))
            $cInfo.Child = $spC
            if ($dest) { [void]$dest.Children.Add($cInfo) }
            $TxtStatusBar.Text = "Micro-collecteur généré : Exports\Collectes\$($gen.FileName)."
        } catch {
            Show-GuiError -Titre "Génération Collect-Node.ps1" -Message $_.Exception.Message -TargetPanel $dest
        }
    })

    $btnOpenCol.Add_Click({ Open-DiagTrameExportsSubFolder -SubFolder "Collectes" })
    $btnGoRem.Add_Click({ Set-AuditSubView 3 })

    [void]$auditRoot.Children.Add($pnlFleetLan)

    # ==========================================================================
    # SOUS-VUE 2 : REMEDIATION GPO / WORKGROUP (Exports\GPO\ ou Exports\Workgroup\)
    # ==========================================================================
    $pnlRem = New-Object System.Windows.Controls.StackPanel; $pnlRem.Visibility = "Collapsed"
    $script:Ui.AuditPnlRemediation = $pnlRem

    $cRem = New-UiCard -Margin "0,0,0,14"
    $spRm = New-Object System.Windows.Controls.StackPanel
    [void]$spRm.Children.Add((New-AppleText -Text "Générateur de Remédiation Idempotent (Domaine AD & Workgroup PME)" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    $txtRemHint = New-AppleText -Text "" -Size 12 -ColorKey "TextSecondaryBrush" -Margin "0,4,0,12"
    $script:Ui.TxtAuditRemTargetHint = $txtRemHint
    [void]$spRm.Children.Add($txtRemHint)

    $wRemBtns = New-Object System.Windows.Controls.WrapPanel; $wRemBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRemAuto   = New-Object System.Windows.Controls.Button; $btnRemAuto.Name   = "BtnAuditRemAuto";   $btnRemAuto.Content   = "Générer Remédiation Adaptée";      $btnRemAuto.Style   = $Window.FindResource("PrimaryButtonStyle");   $btnRemAuto.Margin   = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnRemGpo    = New-Object System.Windows.Controls.Button; $btnRemGpo.Name    = "BtnAuditRemGpo";    $btnRemGpo.Content    = "Script GPO";        $btnRemGpo.Style    = $Window.FindResource("SuccessButtonStyle");   $btnRemGpo.Margin    = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnRemWg     = New-Object System.Windows.Controls.Button; $btnRemWg.Name     = "BtnAuditRemWg";     $btnRemWg.Content     = "Pack Workgroup (.ps1 + .bat)";     $btnRemWg.Style     = $Window.FindResource("SecondaryButtonStyle"); $btnRemWg.Margin     = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnOpenGpoR  = New-Object System.Windows.Controls.Button; $btnOpenGpoR.Name  = "BtnAuditOpenGpoR";  $btnOpenGpoR.Content  = "Dossier GPO";              $btnOpenGpoR.Style  = $Window.FindResource("FlatToolbarButtonStyle"); $btnOpenGpoR.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnOpenWgR   = New-Object System.Windows.Controls.Button; $btnOpenWgR.Name   = "BtnAuditOpenWgR";   $btnOpenWgR.Content   = "Dossier Workgroup";        $btnOpenWgR.Style   = $Window.FindResource("FlatToolbarButtonStyle"); $btnOpenWgR.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 6)
    [void]$wRemBtns.Children.Add($btnRemAuto); [void]$wRemBtns.Children.Add($btnRemGpo); [void]$wRemBtns.Children.Add($btnRemWg); [void]$wRemBtns.Children.Add($btnOpenGpoR); [void]$wRemBtns.Children.Add($btnOpenWgR)
    [void]$spRm.Children.Add($wRemBtns)

    $script:Ui.AuditRemediationHost = New-Object System.Windows.Controls.StackPanel
    [void]$spRm.Children.Add($script:Ui.AuditRemediationHost)
    $cRem.Child = $spRm
    [void]$pnlRem.Children.Add($cRem)

    $invokeRemGen = {
        param([string]$RequestedTarget)
        $dest = $script:Ui.AuditRemediationHost
        if ($dest) { $dest.Children.Clear() }
        try {
            $modeEff = Get-EffectiveAuditMode
            $target  = if ($RequestedTarget -eq "Auto") { if ($modeEff -eq "DomainAD") { "GPO" } else { "Workgroup" } } else { $RequestedTarget }
            $res = if ($target -eq "GPO") {
                Export-DiagTrameGpoRemediation -AuditData $script:LastFleetAuditData
            } else {
                Export-DiagTrameWorkgroupRemediation -AuditData $script:LastFleetAuditData
            }
            $script:LastAuditRemediationResult = $res
            Render-AuditRemediationPanel -RemResult $res
            $dirLbl = if ($target -eq "GPO") { "Exports\GPO" } else { "Exports\Workgroup" }
            $TxtStatusBar.Text = "Remédiation générée ($target) : $dirLbl\$($res.FileName)."
        } catch {
            Show-GuiError -Titre "Génération Remédiation" -Message $_.Exception.Message -TargetPanel $dest
        }
    }
    $btnRemAuto.Tag = $invokeRemGen; $btnRemAuto.Add_Click({ param($s, $e) & $s.Tag "Auto" })
    $btnRemGpo.Tag  = $invokeRemGen; $btnRemGpo.Add_Click({  param($s, $e) & $s.Tag "GPO" })
    $btnRemWg.Tag   = $invokeRemGen; $btnRemWg.Add_Click({   param($s, $e) & $s.Tag "Workgroup" })
    $btnOpenGpoR.Add_Click({ Open-DiagTrameExportsSubFolder -SubFolder "GPO" })
    $btnOpenWgR.Add_Click({  Open-DiagTrameExportsSubFolder -SubFolder "Workgroup" })

    [void]$auditRoot.Children.Add($pnlRem)

    # ==========================================================================
    # SOUS-VUE 3 : ACTIVE DIRECTORY (TOPOLOGIE FSMO + CSV/AGDLP + DELEGATION N1)
    # ==========================================================================
    $pnlAd = New-Object System.Windows.Controls.StackPanel; $pnlAd.Visibility = "Collapsed"
    $script:Ui.AuditPnlActiveDir = $pnlAd

    # Bandeau discret affiché si le poste est en Workgroup
    $wgBanner = New-UiCard -BgKey "NoteBgBrush" -BorderKey "NoteBorderBrush" -Margin "0,0,0,12"
    $wgBanner.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $spWgB = New-Object System.Windows.Controls.StackPanel; $spWgB.Orientation = "Horizontal"
    [void]$spWgB.Children.Add((New-UiBadge -Text "WORKGROUP" -Level "INFO"))
    $tWgNote = New-AppleText -Text "Ce poste n'est pas joint à un domaine Active Directory. La sonde FSMO nécessite un domaine AD, mais les générateurs de scripts (CSV/AGDLP & Délégation N1) restent utilisables hors-ligne vers Exports\GPO\." -Size 11.5 -ColorKey "TextPrimaryBrush" -Margin "10,0,0,0"
    $tWgNote.VerticalAlignment = "Center"
    [void]$spWgB.Children.Add($tWgNote)
    $wgBanner.Child = $spWgB
    $script:Ui.BdgAdWorkgroupNotice = $wgBanner
    [void]$pnlAd.Children.Add($wgBanner)

    # ==========================================================================
    # CARTE RESPONSIVE v9.8 : AUDIT AD FURTIF & MINI-GRAPHE ACL TIER 0
    # ==========================================================================
    $cAdStealth = New-UiCard -Margin "0,0,0,14"
    $cAdStealth.Name = "AuditAdTier0Card"
    $spAdSt = New-Object System.Windows.Controls.StackPanel

    $gAdStHdr = New-Object System.Windows.Controls.Grid; $gAdStHdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $ahc0 = New-Object System.Windows.Controls.ColumnDefinition; $ahc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $ahc1 = New-Object System.Windows.Controls.ColumnDefinition; $ahc1.Width = [System.Windows.GridLength]::Auto
    [void]$gAdStHdr.ColumnDefinitions.Add($ahc0); [void]$gAdStHdr.ColumnDefinitions.Add($ahc1)

    $spAdStTitle = New-Object System.Windows.Controls.StackPanel
    [void]$spAdStTitle.Children.Add((New-AppleText -Text "Audit AD Furtif & Tier 0" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spAdStTitle.Children.Add((New-AppleText -Text "Interrogation .NET ADSI lecture seule sans RSAT (requêtes ciblées paginées 200) — hygiène ANSSI/PingCastle & mini-graphe ACL Tier 0." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,0"))
    [System.Windows.Controls.Grid]::SetColumn($spAdStTitle, 0)
    [void]$gAdStHdr.Children.Add($spAdStTitle)

    $isAdDetectedNow = ($null -ne $script:LastAuditEnvInfo -and [bool]$script:LastAuditEnvInfo.IsDomain)
    $initModeText    = if ($isAdDetectedNow) { "Domaine détecté ($($script:LastAuditEnvInfo.DomainOrWorkgroup))" } else { "Hors-domaine (Workgroup)" }
    $initModeLvl     = if ($isAdDetectedNow) { "OK" } else { "INFO" }
    $spAdModeRight   = New-Object System.Windows.Controls.StackPanel
    $spAdModeRight.VerticalAlignment = "Center"
    $spAdModeRight.HorizontalAlignment = "Right"
    $bdgAdMode = New-UiBadge -Text $initModeText -Level $initModeLvl
    $bdgAdMode.Name = "BdgAdAuditMode"
    $bdgAdMode.HorizontalAlignment = "Right"
    $txtAdMeta = New-AppleText -Text "Mode frugal ADSI (PageSize=200)" -Size 10.5 -ColorKey "TextSecondaryBrush" -Margin "0,3,0,0"
    $txtAdMeta.HorizontalAlignment = "Right"
    $script:Ui.BdgAdAuditMode  = $bdgAdMode
    $script:Ui.TxtAdAuditMeta  = $txtAdMeta
    [void]$spAdModeRight.Children.Add($bdgAdMode)
    [void]$spAdModeRight.Children.Add($txtAdMeta)
    [System.Windows.Controls.Grid]::SetColumn($spAdModeRight, 1)
    [void]$gAdStHdr.Children.Add($spAdModeRight)
    [void]$spAdSt.Children.Add($gAdStHdr)

    # Barre d'actions Audit AD (Lecture seule / Simulation Labo / Import JSON)
    $wAdStBtns = New-Object System.Windows.Controls.WrapPanel; $wAdStBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnRunAdStealth = New-Object System.Windows.Controls.Button
    $btnRunAdStealth.Name    = "BtnAuditRunAdStealth"
    $btnRunAdStealth.Content = "Lancer l'Audit AD (Lecture seule)"
    $btnRunAdStealth.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnRunAdStealth.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $script:Ui.BtnAuditRunAdStealth = $btnRunAdStealth

    $btnRunAdSim = New-Object System.Windows.Controls.Button
    $btnRunAdSim.Name    = "BtnAuditRunAdSim"
    $btnRunAdSim.Content = "Simulation Labo (Hors-domaine)"
    $btnRunAdSim.Style   = $Window.FindResource("SecondaryButtonStyle")
    $btnRunAdSim.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnRunAdSim.ToolTip = "Évalue le moteur d'hygiène AD, le mini-graphe ACL Tier 0 et le plafonnement de score sur un jeu de données de labo (fonctionne hors domaine)."
    $script:Ui.BtnAuditRunAdSim = $btnRunAdSim

    $btnImpAdJson = New-Object System.Windows.Controls.Button
    $btnImpAdJson.Name    = "BtnAuditImportAdJson"
    $btnImpAdJson.Content = "Importer JSON Labo"
    $btnImpAdJson.Style   = $Window.FindResource("FlatToolbarButtonStyle")
    $btnImpAdJson.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $script:Ui.BtnAuditImportAdJson = $btnImpAdJson

    [void]$wAdStBtns.Children.Add($btnRunAdStealth)
    [void]$wAdStBtns.Children.Add($btnRunAdSim)
    [void]$wAdStBtns.Children.Add($btnImpAdJson)
    [void]$spAdSt.Children.Add($wAdStBtns)

    # Grille KPI AD spécialisée (3 colonnes large / 1 compact — Score Global AD unifié dans le bandeau KPI)
    $ugAdKpi = New-Object System.Windows.Controls.Primitives.UniformGrid
    $ugAdKpi.Name    = "AdAuditKpiGrid"
    $ugAdKpi.Columns = 3
    $ugAdKpi.Margin  = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $script:Ui.AdAuditKpiGrid = $ugAdKpi

    $makeAdKpiTile = {
        param([string]$Label, [string]$InitVal, [string]$SubText, [string]$ColorKey)
        $tile = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,0,8,8"
        $tile.Padding = New-Object System.Windows.Thickness(12, 9, 12, 9)
        $tsp = New-Object System.Windows.Controls.StackPanel
        [void]$tsp.Children.Add((New-AppleText -Text $Label -Size 11 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"))
        $valTb = New-AppleText -Text $InitVal -Size 17 -Weight "Bold" -ColorKey $ColorKey -Margin "0,2,0,1"
        $subTb = New-AppleText -Text $SubText -Size 10.5 -ColorKey "TextSecondaryBrush"
        [void]$tsp.Children.Add($valTb)
        [void]$tsp.Children.Add($subTb)
        $tile.Child = $tsp
        [void]$ugAdKpi.Children.Add($tile)
        return [PSCustomObject]@{ Val = $valTb; Sub = $subTb; Card = $tile }
    }
    $script:Ui.AdTileIdentityScore = & $makeAdKpiTile "Score Identité / AD" "— / 100" "En attente" "AccentBrush"
    $script:Ui.AdTileTier0Paths    = & $makeAdKpiTile "Chemins Tier 0" "0" "ACL critiques vers Tier 0" "GreenBrush"
    $script:Ui.AdTileCriticals     = & $makeAdKpiTile "Constats Critiques" "0 crit. / 0 él." "Hygiène, Kerberos, ADCS" "TextSecondaryBrush"
    [void]$spAdSt.Children.Add($ugAdKpi)

    # Bandeau d'alerte visuelle immediate si chemin Tier 0 detecte
    $adTier0Banner = New-UiCard -BgKey "ErrorCardBgBrush" -BorderKey "RedBrush" -Margin "0,0,0,10"
    $adTier0Banner.Name       = "AdTier0AlertBanner"
    $adTier0Banner.Padding    = New-Object System.Windows.Thickness(12, 8, 12, 8)
    $adTier0Banner.Visibility = "Collapsed"
    $spT0Al = New-Object System.Windows.Controls.StackPanel
    $spT0Top = New-Object System.Windows.Controls.StackPanel; $spT0Top.Orientation = "Horizontal"
    $bdgT0Al = New-UiBadge -Text "ALERTE TIER 0 — PLAFONNEMENT ACTIF" -Level "CRITIQUE"
    $txtT0AlTitle = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "10,0,0,0"
    $txtT0AlTitle.VerticalAlignment = "Center"
    [void]$spT0Top.Children.Add($bdgT0Al)
    [void]$spT0Top.Children.Add($txtT0AlTitle)
    $txtT0AlPaths = New-AppleText -Text "" -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,4,0,0" -Mono
    [void]$spT0Al.Children.Add($spT0Top)
    [void]$spT0Al.Children.Add($txtT0AlPaths)
    $adTier0Banner.Child = $spT0Al
    $script:Ui.AdTier0AlertBanner = $adTier0Banner
    $script:Ui.AdTier0AlertTitle  = $txtT0AlTitle
    $script:Ui.AdTier0AlertPaths  = $txtT0AlPaths
    [void]$spAdSt.Children.Add($adTier0Banner)

    # Bandeau d'information hors-domaine / resultat synthetique
    $txtAdInfoMsg = New-AppleText -Text "Cliquez sur « Lancer l'Audit AD (Lecture seule) » sur un poste membre de domaine, ou « Simulation Labo » hors-domaine." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,8"
    $script:Ui.TxtAdAuditSummary = $txtAdInfoMsg
    [void]$spAdSt.Children.Add($txtAdInfoMsg)

    # Liste virtualisee des constats AD (gravite / MITRE / recommandation ANSSI)
    $lbAd = New-Object System.Windows.Controls.ListBox
    $lbAd.Name            = "LstAdAuditFindings"
    $lbAd.BorderThickness = New-Object System.Windows.Thickness(1)
    $lbAd.SetResourceReference([System.Windows.Controls.Control]::BorderBrushProperty, "BorderBrush")
    $lbAd.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, "InputBgBrush")
    $lbAd.MaxHeight       = 340
    $lbAd.MinHeight       = 84
    $lbAd.HorizontalContentAlignment = "Stretch"
    [System.Windows.Controls.VirtualizingStackPanel]::SetIsVirtualizing($lbAd, $true)
    [System.Windows.Controls.VirtualizingStackPanel]::SetVirtualizationMode($lbAd, [System.Windows.Controls.VirtualizationMode]::Recycling)
    [System.Windows.Controls.ScrollViewer]::SetCanContentScroll($lbAd, $true)
    [System.Windows.Controls.ScrollViewer]::SetHorizontalScrollBarVisibility($lbAd, [System.Windows.Controls.ScrollBarVisibility]::Disabled)
    [System.Windows.Controls.ScrollViewer]::SetVerticalScrollBarVisibility($lbAd, [System.Windows.Controls.ScrollBarVisibility]::Auto)

    $adItemStyle = New-Object System.Windows.Style([System.Windows.Controls.ListBoxItem])
    [void]$adItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::PaddingProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$adItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BackgroundProperty, [System.Windows.Media.Brushes]::Transparent)))
    [void]$adItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::BorderThicknessProperty, (New-Object System.Windows.Thickness(0)))))
    [void]$adItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::HorizontalContentAlignmentProperty, [System.Windows.HorizontalAlignment]::Stretch)))
    $adCtrlTpl = [System.Windows.Markup.XamlReader]::Parse('<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ListBoxItem"><ContentPresenter/></ControlTemplate>')
    [void]$adItemStyle.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.Control]::TemplateProperty, $adCtrlTpl)))
    $lbAd.ItemContainerStyle = $adItemStyle

    $adDataTplXml = @'
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
  <Border BorderBrush="{DynamicResource BorderBrush}" BorderThickness="0,0,0,1" Padding="10,7" Background="Transparent">
    <Grid>
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="{Binding StatusColor}" CornerRadius="6" Padding="7,2" Margin="0,2,10,0" VerticalAlignment="Top">
        <TextBlock Text="{Binding StatusShort}" Foreground="White" FontSize="10.5" FontWeight="SemiBold"/>
      </Border>
      <StackPanel Grid.Column="1">
        <WrapPanel>
          <TextBlock Text="{Binding Id}" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="{DynamicResource AccentBrush}" Margin="0,0,8,0"/>
          <TextBlock Text="{Binding Titre}" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextPrimaryBrush}" TextWrapping="Wrap"/>
        </WrapPanel>
        <TextBlock Text="{Binding MetaLine}" FontSize="10.5" Foreground="{DynamicResource TextSecondaryBrush}" Margin="0,2,0,0" TextWrapping="Wrap"/>
        <TextBlock Text="{Binding Detail}" FontSize="11" Foreground="{DynamicResource TextPrimaryBrush}" Margin="0,2,0,0" TextWrapping="Wrap"/>
        <TextBlock Text="{Binding RecoLine}" FontSize="10.5" Foreground="{DynamicResource AccentBrush}" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
      <Border Grid.Column="2" Background="{Binding SevColor}" CornerRadius="6" Padding="7,2" Margin="10,2,0,0" VerticalAlignment="Top">
        <TextBlock Text="{Binding Severite}" Foreground="White" FontSize="10.5" FontWeight="SemiBold"/>
      </Border>
    </Grid>
  </Border>
</DataTemplate>
'@
    $lbAd.ItemTemplate = [System.Windows.Markup.XamlReader]::Parse($adDataTplXml)
    $script:Ui.LstAdAuditFindings = $lbAd
    [void]$spAdSt.Children.Add($lbAd)

    $script:Ui.AuditAdStealthErrHost = New-Object System.Windows.Controls.StackPanel
    [void]$spAdSt.Children.Add($script:Ui.AuditAdStealthErrHost)

    $cAdStealth.Child = $spAdSt
    [void]$pnlAd.Children.Add($cAdStealth)

    $launchAdAuditAsync = {
        param([bool]$UseSimulation, [string]$JsonPath)
        [void](Import-DiagTrameModule -Name "Scoring")
        [void](Import-DiagTrameModule -Name "AdAudit")
        if ($script:Ui.BtnAuditRunAdStealth) {
            $script:Ui.BtnAuditRunAdStealth.IsEnabled = $false
            $script:Ui.BtnAuditRunAdStealth.Content   = "Audit AD en cours..."
        }
        if ($script:Ui.BtnAuditRunAdSim) { $script:Ui.BtnAuditRunAdSim.IsEnabled = $false }
        $errHost = $script:Ui.AuditAdStealthErrHost
        if ($errHost) { $errHost.Children.Clear() }

        $statusLabel = if ($UseSimulation) {
            "Audit AD Furtif & Tier 0 — Simulation Labo (hors-domaine)..."
        } elseif (-not [string]::IsNullOrWhiteSpace($JsonPath)) {
            "Audit AD Furtif & Tier 0 — Import JSON ($JsonPath)..."
        } else {
            "Audit AD Furtif en lecture seule (.NET ADSI, PageSize=200) + Mini-graphe ACL Tier 0..."
        }

        Start-AsyncTask -StatusMessage $statusLabel -ErrorPanel $errHost -Arguments @{ UseSim = $UseSimulation; InJson = $JsonPath } -WorkBlock {
            param([bool]$UseSim, [string]$InJson)
            if ($UseSim) {
                return (Invoke-DiagTrameAdAudit -Simulation)
            } elseif (-not [string]::IsNullOrWhiteSpace($InJson)) {
                return (Invoke-DiagTrameAdAudit -ImportJsonPath $InJson)
            } else {
                return (Invoke-DiagTrameAdAudit)
            }
        } -OnComplete {
            param($raw)
            $adRes = if ($raw -is [array] -and $raw.Count -gt 0) { $raw[0] } else { $raw }
            if ($null -ne $adRes) {
                $script:LastAdAuditData = $adRes
                Render-AuditAdTier0Panel -AuditData $adRes
                $TxtStatusBar.Text = [string]$adRes.Summary
            }
        } -OnFinally {
            if ($script:Ui.BtnAuditRunAdStealth) {
                $script:Ui.BtnAuditRunAdStealth.IsEnabled = $true
                $script:Ui.BtnAuditRunAdStealth.Content   = "Lancer l'Audit AD (Lecture seule)"
            }
            if ($script:Ui.BtnAuditRunAdSim) { $script:Ui.BtnAuditRunAdSim.IsEnabled = $true }
        }
    }

    $btnRunAdStealth.Tag = $launchAdAuditAsync
    $btnRunAdStealth.Add_Click({ param($s, $e) & $s.Tag $false "" })

    $btnRunAdSim.Tag = $launchAdAuditAsync
    $btnRunAdSim.Add_Click({ param($s, $e) & $s.Tag $true "" })

    $btnImpAdJson.Tag = $launchAdAuditAsync
    $btnImpAdJson.Add_Click({
        param($s, $e)
        try {
            $ofd = New-Object Microsoft.Win32.OpenFileDialog
            $ofd.Title  = "Importer un snapshot JSON d'audit AD de labo"
            $ofd.Filter = "Fichiers JSON (*.json)|*.json"
            if ($ofd.ShowDialog() -eq $true -and (-not [string]::IsNullOrWhiteSpace($ofd.FileName))) {
                & $s.Tag $false $ofd.FileName
            }
        } catch {
            Show-GuiError -Titre "Import JSON Audit AD" -Message $_.Exception.Message -TargetPanel $script:Ui.AuditAdStealthErrHost
        }
    })

    $cAd = New-UiCard -Margin "0,0,0,14"
    $spAdBody = New-Object System.Windows.Controls.StackPanel
    [void]$spAdBody.Children.Add((New-AppleText -Text "Administration Active Directory — Topologie FSMO & Générateurs" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spAdBody.Children.Add((New-AppleText -Text "Sonde topologie en lecture seule sans RSAT (DC, niveaux fonctionnels, 5 rôles FSMO) et générateurs idempotents → Exports\GPO\." -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,2,0,10"))

    $wAdBtns = New-Object System.Windows.Controls.WrapPanel; $wAdBtns.Margin = New-Object System.Windows.Thickness(0, 0, 0, 10)
    $btnAuditProbeAd = New-Object System.Windows.Controls.Button; $btnAuditProbeAd.Name = "BtnAuditProbeAdTopo";  $btnAuditProbeAd.Content = "Sonde Topologie AD (FSMO)";    $btnAuditProbeAd.Style = $Window.FindResource("PrimaryButtonStyle");   $btnAuditProbeAd.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnAuditCsv     = New-Object System.Windows.Controls.Button; $btnAuditCsv.Name     = "BtnAuditGenCsvAgdlp";  $btnAuditCsv.Content     = "Modèle Import CSV + OU/AGDLP"; $btnAuditCsv.Style     = $Window.FindResource("SuccessButtonStyle");   $btnAuditCsv.Margin     = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnAuditDeleg   = New-Object System.Windows.Controls.Button; $btnAuditDeleg.Name   = "BtnAuditGenDelegN1";   $btnAuditDeleg.Content   = "Script Délégation N1";         $btnAuditDeleg.Style   = $Window.FindResource("SecondaryButtonStyle"); $btnAuditDeleg.Margin   = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnAuditOpenGpo = New-Object System.Windows.Controls.Button; $btnAuditOpenGpo.Name = "BtnAuditOpenGpoAd";    $btnAuditOpenGpo.Content = "Dossier GPO";          $btnAuditOpenGpo.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnAuditOpenGpo.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    [void]$wAdBtns.Children.Add($btnAuditProbeAd); [void]$wAdBtns.Children.Add($btnAuditCsv); [void]$wAdBtns.Children.Add($btnAuditDeleg); [void]$wAdBtns.Children.Add($btnAuditOpenGpo)
    [void]$spAdBody.Children.Add($wAdBtns)

    $script:Ui.AuditAdTopoHost = New-Object System.Windows.Controls.StackPanel
    [void]$spAdBody.Children.Add($script:Ui.AuditAdTopoHost)

    $script:Ui.AuditAdScriptHost = New-Object System.Windows.Controls.StackPanel
    $script:Ui.AuditAdScriptHost.Margin = New-Object System.Windows.Thickness(0, 10, 0, 0)
    [void]$spAdBody.Children.Add($script:Ui.AuditAdScriptHost)
    $cAd.Child = $spAdBody
    [void]$pnlAd.Children.Add($cAd)

    $btnAuditProbeAd.Add_Click({
        $panel = $script:Ui.AuditAdTopoHost
        if ($panel) { $panel.Children.Clear() }
        Start-AsyncTask -StatusMessage "Sonde Topologie AD lecture seule (DC, niveaux fonctionnels, 5 rôles FSMO sans RSAT)..." -ErrorPanel $panel -WorkBlock {
            return (Get-DiagTrameAdTopology)
        } -OnComplete {
            param($raw)
            $topo = $raw | Select-Object -First 1
            $dest = $script:Ui.AuditAdTopoHost
            if ($null -eq $dest -or $null -eq $topo) { return }
            $script:LastAdTopologyData = $topo
            $dest.Children.Clear()

            $cT = New-UiCard -BgKey "CardSubtleBgBrush" -Margin "0,4,0,0"
            $cT.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
            $spT = New-Object System.Windows.Controls.StackPanel
            if (-not $topo.InDomain) {
                Add-StatusRow -ParentPanel $spT -Label "Topologie Active Directory" -Statut $topo.Statut -Detail $topo.Error
                $cT.Child = $spT
                [void]$dest.Children.Add($cT)
                $TxtStatusBar.Text = "Sonde Topologie AD : poste hors domaine ($($topo.DomainName))."
                return
            }

            $gTH = New-Object System.Windows.Controls.Grid; $gTH.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
            $tc0 = New-Object System.Windows.Controls.ColumnDefinition; $tc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
            $tc1 = New-Object System.Windows.Controls.ColumnDefinition; $tc1.Width = [System.Windows.GridLength]::Auto
            [void]$gTH.ColumnDefinitions.Add($tc0); [void]$gTH.ColumnDefinitions.Add($tc1)
            [void]$gTH.Children.Add((New-AppleText -Text "Topologie Active Directory — $($topo.DomainName) (sans RSAT)" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
            $bCpT = New-CopySmallButton -Label "Copier la topologie" -TextToCopy $topo.SummaryText -StatusMessage "Topologie AD copiée dans le presse-papiers."
            [System.Windows.Controls.Grid]::SetColumn($bCpT, 1); [void]$gTH.Children.Add($bCpT)
            [void]$spT.Children.Add($gTH)

            Add-StatusRow -ParentPanel $spT -Label "Domaine & Forêt" -Statut "OK" -Detail "$($topo.DomainName) ($($topo.DomainDn)) • Forêt : $($topo.ForestName)"
            Add-StatusRow -ParentPanel $spT -Label "Niveau fonctionnel" -Statut "INFO" -Detail "Domaine : $($topo.DomainMode) • Forêt : $($topo.ForestMode)"
            [void]$spT.Children.Add((New-AppleText -Text "Les 5 rôles FSMO" -Size 12 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,8,0,4"))
            foreach ($fr in @($topo.FsmoRoles)) {
                $fSt = if ($fr.Detenteur -match '(?i)^(Indisponible|Injoignable)') { "ALERTE" } else { "OK" }
                Add-StatusRow -ParentPanel $spT -Label "$($fr.Role) [$($fr.Portee)]" -Statut $fSt -Detail $fr.Detenteur
            }
            $dcs = @($topo.DomainControllers)
            [void]$spT.Children.Add((New-AppleText -Text "Contrôleurs de domaine ($($dcs.Count))" -Size 12 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,8,0,4"))
            foreach ($dc in $dcs) {
                $gcTxt = if ($dc.IsGlobalCatalog) { "Global Catalog" } else { "Standard" }
                $dcDet = "IP : $($dc.IPAddress) • Site : $($dc.SiteName) • $gcTxt • OS : $($dc.OSVersion)"
                if (@($dc.Roles).Count -gt 0) { $dcDet += " • FSMO : " + ($dc.Roles -join ", ") }
                Add-StatusRow -ParentPanel $spT -Label $dc.Name -Statut "OK" -Detail $dcDet
            }
            $cT.Child = $spT
            [void]$dest.Children.Add($cT)
            $TxtStatusBar.Text = "Topologie AD relevée : $($topo.DomainName) ($($dcs.Count) DC, 5 rôles FSMO)."
        }
    })

    $renderAuditAdScript = {
        param([string]$Kind)
        $dest = $script:Ui.AuditAdScriptHost
        if ($null -eq $dest) { return }
        $dest.Children.Clear()
        try {
            $gen = if ($Kind -eq "CsvAgdlp") {
                Export-DiagTrameAdCsvAgdlpScript -TopologyData $script:LastAdTopologyData
            } else {
                Export-DiagTrameAdDelegationN1Script -TopologyData $script:LastAdTopologyData
            }
            $cG = New-UiCard -BorderKey "GreenBrush" -BgKey "CardSubtleBgBrush" -Margin "0,2,0,0"
            $cG.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
            $spG = New-Object System.Windows.Controls.StackPanel
            [void]$spG.Children.Add((New-AppleText -Text "✓ $($gen.Title) généré (UTF-8 BOM, idempotent)" -Size 13 -Weight "SemiBold" -ColorKey "GreenBrush" -Margin "0,0,0,4"))
            [void]$spG.Children.Add((New-AppleText -Text "Fichier sauvegardé : $($gen.FilePath)" -Size 11.5 -ColorKey "AccentBrush" -Margin "0,0,0,8" -Mono))

            $wA = New-Object System.Windows.Controls.WrapPanel; $wA.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
            $bCp = New-CopySmallButton -Label "Copier le script .ps1" -TextToCopy $gen.ScriptText -StatusMessage "Script AD copié dans le presse-papiers." -Margin "0,0,8,4"
            $bSl = New-Object System.Windows.Controls.Button; $bSl.Content = "Afficher dans Exports\GPO\"; $bSl.Style = $Window.FindResource("SecondaryButtonStyle"); $bSl.FontSize = 11.5; $bSl.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4); $bSl.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4); $bSl.Tag = $gen.FilePath
            $bSl.Add_Click({ param($s, $e) try { Start-Process "explorer.exe" -ArgumentList "/select,`"$($s.Tag)`"" } catch {} })
            [void]$wA.Children.Add($bCp); [void]$wA.Children.Add($bSl)
            [void]$spG.Children.Add($wA)

            $tbG = New-Object System.Windows.Controls.TextBox
            $tbG.Style = $Window.FindResource("DarkTextBoxStyle")
            $tbG.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
            $tbG.FontSize = 11; $tbG.IsReadOnly = $true; $tbG.TextWrapping = "NoWrap"
            $tbG.MaxHeight = 240; $tbG.VerticalScrollBarVisibility = "Auto"; $tbG.HorizontalScrollBarVisibility = "Auto"
            $tbG.Text = $gen.ScriptText
            [void]$spG.Children.Add($tbG)

            $cG.Child = $spG
            [void]$dest.Children.Add($cG)
            $TxtStatusBar.Text = "Script AD généré dans Exports\GPO\$($gen.FileName)."
        } catch {
            Show-GuiError -Titre "Générateur AD" -Message $_.Exception.Message -TargetPanel $dest
        }
    }
    $btnAuditCsv.Tag   = $renderAuditAdScript; $btnAuditCsv.Add_Click({   param($s, $e) & $s.Tag "CsvAgdlp" })
    $btnAuditDeleg.Tag = $renderAuditAdScript; $btnAuditDeleg.Add_Click({ param($s, $e) & $s.Tag "DelegationN1" })
    $btnAuditOpenGpo.Add_Click({ Open-DiagTrameExportsSubFolder -SubFolder "GPO" })

    [void]$auditRoot.Children.Add($pnlAd)

    $script:CachedAuditView = $auditRoot
    [void]$ContentHost.Children.Add($auditRoot)
    Register-ResponsiveCallback -Key "AuditComplianceLayout" -Action {
        param([double]$WinW, [bool]$IsLarge)
        if ($script:Ui.AuditUnifiedKpiBar) {
            $script:Ui.AuditUnifiedKpiBar.Columns = if ($IsLarge) { 4 } else { 2 }
        }
        if ($script:Ui.ComplianceDomainScoreGrid) {
            $script:Ui.ComplianceDomainScoreGrid.Columns = if ($IsLarge) { 4 } else { 2 }
        }
        if ($script:Ui.AdAuditKpiGrid) {
            $script:Ui.AdAuditKpiGrid.Columns = if ($IsLarge) { 3 } else { 1 }
        }
    }
    [void](Update-DiagTrameResponsiveLayout -Force)
    Invoke-TabTransitionAnimation

    # Si un audit a déjà été lancé en session, l'afficher immédiatement
    if ($null -ne $script:LastComplianceAuditData)    { Render-AuditCompliancePanel -AuditData $script:LastComplianceAuditData }
    if ($null -ne $script:LastAdAuditData)            { Render-AuditAdTier0Panel -AuditData $script:LastAdAuditData }
    if ($null -ne $script:LastFleetAuditData)         { Render-AuditFleetPanel -AuditData $script:LastFleetAuditData }
    if ($null -ne $script:LastEventHuntData)          { Sync-DiagTrameSigmaUi }
    if ($null -ne $script:LastAuditRemediationResult) { Render-AuditRemediationPanel -RemResult $script:LastAuditRemediationResult }

    Set-AuditSubView $targetSub
}

function Render-AuditCompliancePanel {
    param($AuditData)
    if ($null -eq $AuditData -or $null -eq $AuditData.Score) { return }
    $sc = $AuditData.Score

    if ($script:Ui.TxtComplianceMeta) {
        $script:Ui.TxtComplianceMeta.Text = "Mode $($AuditData.Mode) | $($AuditData.Timestamp) | $($AuditData.DurationMs) ms"
    }
    if ($script:Ui.BtnAuditExportComplianceBundle) {
        $script:Ui.BtnAuditExportComplianceBundle.IsEnabled = $true
    }

    $pickScoreColor = {
        param($Val, [bool]$HasCrit)
        if ($null -eq $Val) { return "TextSecondaryBrush" }
        if ($HasCrit -or [int]$Val -lt 50) { return "RedBrush" }
        if ([int]$Val -lt 75) { return "OrangeBrush" }
        return "GreenBrush"
    }

    $tileMap = @{
        "Poste"      = $script:Ui.CompTilePoste
        "Reseau"     = $script:Ui.CompTileReseau
        "Identite"   = $script:Ui.CompTileIdentite
        "Resilience" = $script:Ui.CompTileResilience
    }
    foreach ($dObj in @($sc.DomainList)) {
        $tile = $tileMap[[string]$dObj.Domaine]
        if ($null -eq $tile) { continue }
        $tile.Val.Text = if ($null -ne $dObj.Score) { "$($dObj.Score) / 100" } else { "N/A" }
        $dKey = & $pickScoreColor $dObj.Score ([bool]($dObj.CriticalFailCount -gt 0))
        $tile.Val.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $dKey)
        $tile.Sub.Text = "$($dObj.PassCount) PASS / $($dObj.FailCount) FAIL" + $(if ($dObj.UnverifiableCount -gt 0) { " / $($dObj.UnverifiableCount) N/V" } else { "" })
    }

    if ($script:Ui.ComplianceCapAlertBanner) {
        if ($sc.CapActive) {
            $script:Ui.ComplianceCapAlertBanner.Visibility = "Visible"
            $bColor = if ($sc.CapLevel -eq "Critique") { "RedBrush" } else { "OrangeBrush" }
            $script:Ui.ComplianceCapAlertBanner.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, $bColor)
            if ($script:Ui.ComplianceCapAlertBadge -and $script:Ui.ComplianceCapAlertBadge.Child -is [System.Windows.Controls.TextBlock]) {
                $script:Ui.ComplianceCapAlertBadge.Child.Text = if ($sc.CapLevel -eq "Critique") { "PLAFONNEMENT CRITIQUE" } else { "PLAFONNEMENT ÉLEVÉ" }
            }
            if ($script:Ui.ComplianceCapAlertText) {
                $script:Ui.ComplianceCapAlertText.Text = "$($sc.CapReason) (Brut : $($sc.RawGlobalScore)/100 → Final : $($sc.GlobalScore)/100)"
            }
        } else {
            $script:Ui.ComplianceCapAlertBanner.Visibility = "Collapsed"
        }
    }

    Update-AuditComplianceListFilter
    try { Update-AuditUnifiedKpiHeader } catch {}
    try { Update-RapportSessionPills } catch {}
}

function Update-AuditComplianceListFilter {
    $lb = $script:Ui.LstComplianceResults
    if ($null -eq $lb) { return }
    if ($null -eq $script:LastComplianceAuditData -or $null -eq $script:LastComplianceAuditData.Results) {
        $lb.ItemsSource = $null
        $lb.Visibility  = "Collapsed"
        if ($script:Ui.ComplianceEmptyInviteRow) { $script:Ui.ComplianceEmptyInviteRow.Visibility = "Visible" }
        if ($script:Ui.TxtComplianceEmptyInvite) { $script:Ui.TxtComplianceEmptyInvite.Text = "Aucun contrôle chargé — cliquez sur « Lancer Audit Conformité » pour évaluer le poste (CIS L1, ANSSI, MITRE — lecture seule)." }
        if ($script:Ui.TxtComplianceFilterCount) { $script:Ui.TxtComplianceFilterCount.Text = "0 contrôle affiché" }
        return
    }

    $sevF = if ($script:Ui.CmbComplianceSevFilter -and $script:Ui.CmbComplianceSevFilter.SelectedItem) { [string]$script:Ui.CmbComplianceSevFilter.SelectedItem } else { "Toutes" }
    $refF = if ($script:Ui.CmbComplianceRefFilter -and $script:Ui.CmbComplianceRefFilter.SelectedItem) { [string]$script:Ui.CmbComplianceRefFilter.SelectedItem } else { "Tous" }
    $stF  = if ($script:Ui.CmbComplianceStatusFilter -and $script:Ui.CmbComplianceStatusFilter.SelectedItem) { [string]$script:Ui.CmbComplianceStatusFilter.SelectedItem } else { "Tous" }

    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($script:LastComplianceAuditData.Results)) {
        if ($sevF -ne "Toutes" -and ([string]$r.Severite -ine $sevF)) { continue }
        if ($refF -ne "Tous"   -and ([string]$r.Referentiel -ine $refF)) { continue }
        if ($stF  -ne "Tous"   -and ([string]$r.Status -ine $stF)) { continue }

        $stColor = switch ([string]$r.Status) {
            "PASS" { "#248A3D" }
            "FAIL" { "#D70015" }
            default { "#636366" }
        }
        $stShort = switch ([string]$r.Status) {
            "PASS" { "PASS" }
            "FAIL" { "FAIL" }
            default { "STANDARD (N/V)" }
        }
        $sevColor = switch ([string]$r.Severite) {
            "Critique" { "#C81E1E" }
            "Elevee"   { "#D97706" }
            "Moyenne"  { "#0A84FF" }
            default    { "#636366" }
        }
        $rows.Add([PSCustomObject]@{
            Id          = [string]$r.Id
            Titre       = [string]$r.Titre
            Severite    = [string]$r.Severite
            StatusShort = $stShort
            StatusColor = $stColor
            SevColor    = $sevColor
            MetaLine    = "Domaine: $($r.Domaine)  |  $($r.Referentiel)  |  MITRE: $($r.MitreId)  |  Impact métier: $($r.ImpactMetier)"
            Detail      = [string]$r.Detail
        })
    }

    $lb.ItemsSource = $rows.ToArray()
    if ($rows.Count -gt 0) {
        $lb.Visibility = "Visible"
        if ($script:Ui.ComplianceEmptyInviteRow) { $script:Ui.ComplianceEmptyInviteRow.Visibility = "Collapsed" }
    } else {
        $lb.Visibility = "Collapsed"
        if ($script:Ui.ComplianceEmptyInviteRow) { $script:Ui.ComplianceEmptyInviteRow.Visibility = "Visible" }
        if ($script:Ui.TxtComplianceEmptyInvite) { $script:Ui.TxtComplianceEmptyInvite.Text = "Aucun contrôle ne correspond aux filtres sélectionnés." }
    }
    if ($script:Ui.TxtComplianceFilterCount) {
        $script:Ui.TxtComplianceFilterCount.Text = "$($rows.Count) / $($script:LastComplianceAuditData.Results.Count) contrôle(s) affiché(s)"
    }
}

function Render-AuditAdTier0Panel {
    param($AuditData)
    if ($null -eq $AuditData) { return }

    if ($script:Ui.BdgAdAuditMode -and $script:Ui.BdgAdAuditMode.Child -is [System.Windows.Controls.TextBlock]) {
        $script:Ui.BdgAdAuditMode.Child.Text = [string]$AuditData.ModeLabel
    }
    if ($script:Ui.TxtAdAuditMeta) {
        $script:Ui.TxtAdAuditMeta.Text = "Mode $($AuditData.Mode) | $($AuditData.Timestamp) | $($AuditData.DurationMs) ms"
    }
    if ($script:Ui.TxtAdAuditSummary) {
        $script:Ui.TxtAdAuditSummary.Text = [string]$AuditData.Summary
    }

    if ($AuditData.Skipped -or $null -eq $AuditData.Score) {
        if ($script:Ui.AdTileIdentityScore) { $script:Ui.AdTileIdentityScore.Val.Text = "N/A"; $script:Ui.AdTileIdentityScore.Sub.Text = "Poste hors-domaine" }
        if ($script:Ui.AdTileTier0Paths)    { $script:Ui.AdTileTier0Paths.Val.Text    = "0";   $script:Ui.AdTileTier0Paths.Sub.Text    = "Aucune requête LDAP envoyée" }
        if ($script:Ui.AdTileCriticals)     { $script:Ui.AdTileCriticals.Val.Text     = "0 crit. / 0 él."; $script:Ui.AdTileCriticals.Sub.Text = "Hors-domaine" }
        if ($script:Ui.AdTier0AlertBanner)  { $script:Ui.AdTier0AlertBanner.Visibility = "Collapsed" }
        if ($script:Ui.LstAdAuditFindings)  { $script:Ui.LstAdAuditFindings.ItemsSource = $null }
        try { Update-AuditUnifiedKpiHeader } catch {}
        try { Update-RapportSessionPills } catch {}
        return
    }

    $sc    = $AuditData.Score
    $paths = @($AuditData.Tier0Paths)
    $dirC  = if ($AuditData.Tier0Graph) { [int]$AuditData.Tier0Graph.DirectPathCount } else { $paths.Count }

    $pickAdColor = {
        param([int]$Val, [bool]$HasCrit)
        if ($HasCrit -or $Val -lt 50) { return "RedBrush" }
        if ($Val -lt 75) { return "OrangeBrush" }
        return "GreenBrush"
    }

    if ($script:Ui.AdTileIdentityScore) {
        $idSc = [int]$AuditData.IdentityScore
        $script:Ui.AdTileIdentityScore.Val.Text = "$idSc / 100"
        $idClr = & $pickAdColor $idSc ([bool]($dirC -gt 0 -or $sc.CriticalFailCount -gt 0))
        $script:Ui.AdTileIdentityScore.Val.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $idClr)
        $script:Ui.AdTileIdentityScore.Sub.Text = if ($sc.Tier0CapActive) { "Plafonné Tier 0 (<= $($sc.CapLimit)/100)" } else { "Domaine : $($AuditData.DomainName)" }
    }
    if ($script:Ui.AdTileTier0Paths) {
        $script:Ui.AdTileTier0Paths.Val.Text = "$($paths.Count)"
        $tClr = if ($paths.Count -gt 0) { "RedBrush" } else { "GreenBrush" }
        $script:Ui.AdTileTier0Paths.Val.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $tClr)
        $script:Ui.AdTileTier0Paths.Sub.Text = if ($paths.Count -gt 0) { "$dirC direct(s) / $($paths.Count) total" } else { "Aucun chemin d'escalade" }
    }
    if ($script:Ui.AdTileCriticals) {
        $script:Ui.AdTileCriticals.Val.Text = "$($sc.CriticalFailCount) crit. / $($sc.HighFailCount) él."
        $cClr = if ($sc.CriticalFailCount -gt 0) { "RedBrush" } elseif ($sc.HighFailCount -gt 0) { "OrangeBrush" } else { "GreenBrush" }
        $script:Ui.AdTileCriticals.Val.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $cClr)
        $script:Ui.AdTileCriticals.Sub.Text = "$($AuditData.Findings.Count) contrôles évalués"
    }

    if ($script:Ui.AdTier0AlertBanner) {
        if ($paths.Count -gt 0) {
            $script:Ui.AdTier0AlertBanner.Visibility = "Visible"
            if ($script:Ui.AdTier0AlertTitle) {
                $script:Ui.AdTier0AlertTitle.Text = "$($paths.Count) chemin(s) d'escalade vers le Tier 0 détecté(s) — $($sc.CapReason)"
            }
            if ($script:Ui.AdTier0AlertPaths) {
                $previewPaths = (@($paths | Select-Object -First 4 | ForEach-Object { "• $($_.PathDisplay) [$($_.MitreId)]" }) -join "`r`n")
                $script:Ui.AdTier0AlertPaths.Text = $previewPaths
            }
        } else {
            $script:Ui.AdTier0AlertBanner.Visibility = "Collapsed"
        }
    }

    if ($script:Ui.LstAdAuditFindings) {
        $rows = New-Object System.Collections.Generic.List[object]
        foreach ($f in @($AuditData.Findings)) {
            $stColor = switch ([string]$f.Status) {
                "PASS" { "#248A3D" }
                "FAIL" { "#D70015" }
                default { "#636366" }
            }
            $stShort = switch ([string]$f.Status) {
                "PASS" { "PASS" }
                "FAIL" { "FAIL" }
                default { "N/V" }
            }
            $sevColor = switch ([string]$f.Severite) {
                "Critique" { "#C81E1E" }
                "Elevee"   { "#D97706" }
                "Moyenne"  { "#0A84FF" }
                default    { "#636366" }
            }
            $rows.Add([PSCustomObject]@{
                Id          = [string]$f.Id
                Titre       = [string]$f.Titre
                Severite    = [string]$f.Severite
                StatusShort = $stShort
                StatusColor = $stColor
                SevColor    = $sevColor
                MetaLine    = "Catégorie: $($f.Category)  |  $($f.Referentiel)  |  MITRE: $($f.MitreId)"
                Detail      = [string]$f.Detail
                RecoLine    = "Recommandation ANSSI : $($f.Recommendation)"
            })
        }
        $script:Ui.LstAdAuditFindings.ItemsSource = $rows.ToArray()
    }
    try { Update-AuditUnifiedKpiHeader } catch {}
    try { Update-RapportSessionPills } catch {}
}

function Render-AuditTopo3DInspector {
    param($Node)
    $hostPanel = $script:Ui.AuditTopo3DInspectorBody
    if ($null -eq $hostPanel) { return }
    $hostPanel.Children.Clear()
    $script:SelectedTopo3DNode = $Node

    if ($null -eq $Node) {
        [void]$hostPanel.Children.Add((New-AppleText -Text "Inspecteur d'hôte 3D" -Size 13 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,6"))
        [void]$hostPanel.Children.Add((New-AppleText -Text "Cliquez sur un nœud de la carte 3D pour afficher sa fiche complète (Nom, IP, MAC, fabricant OUI, ports, risque) et lancer les actions directes." -Size 11.5 -ColorKey "TextSecondaryBrush"))
        return
    }

    $secLvl = switch ([string]$Node.SecurityLevel) {
        "Critical" { "CRITIQUE" }
        "Warning"  { "ALERTE" }
        "Healthy"  { "OK" }
        "Infra"    { "INFO" }
        default    { "NEUTRE" }
    }

    # En-tête fiche hôte
    $spTop = New-Object System.Windows.Controls.StackPanel; $spTop.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    [void]$spTop.Children.Add((New-AppleText -Text ([string]$Node.HostName) -Size 14.5 -Weight "Bold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,4"))
    $spBdg = New-Object System.Windows.Controls.StackPanel; $spBdg.Orientation = "Horizontal"
    [void]$spBdg.Children.Add((New-UiBadge -Text $Node.SecurityLabel -Level $secLvl))
    $bRing = New-UiBadge -Text "Anneau $($Node.Ring)" -Level "NEUTRE"
    $bRing.Margin = New-Object System.Windows.Thickness(6, 0, 0, 0)
    [void]$spBdg.Children.Add($bRing)
    [void]$spTop.Children.Add($spBdg)
    [void]$hostPanel.Children.Add($spTop)

    # Métadonnées clés (Nom, IP, MAC, Fabricant OUI, Ports, Catégorie/Risque)
    $addKv = {
        param([string]$K, [string]$V, [switch]$Mono)
        $g = New-Object System.Windows.Controls.Grid; $g.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
        $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength(86)
        $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        [void]$g.ColumnDefinitions.Add($c0); [void]$g.ColumnDefinitions.Add($c1)
        $tk = New-AppleText -Text $K -Size 11 -Weight "SemiBold" -ColorKey "TextSecondaryBrush"
        $tv = if ($Mono) { New-AppleText -Text $V -Size 11 -ColorKey "TextPrimaryBrush" -Mono } else { New-AppleText -Text $V -Size 11 -ColorKey "TextPrimaryBrush" }
        [System.Windows.Controls.Grid]::SetColumn($tk, 0); [void]$g.Children.Add($tk)
        [System.Windows.Controls.Grid]::SetColumn($tv, 1); [void]$g.Children.Add($tv)
        [void]$hostPanel.Children.Add($g)
    }

    $portsArr = New-Object System.Collections.Generic.List[string]
    if ($Node.Port445)  { $portsArr.Add("445/SMB") }
    if ($Node.Port3389) { $portsArr.Add("3389/RDP") }
    if ($Node.Port5985) { $portsArr.Add("5985/WinRM") }
    $portsTxt = if ($portsArr.Count -gt 0) { $portsArr -join ", " } else { "Aucun port admin" }

    & $addKv "IP"        ([string]$Node.IP) -Mono
    & $addKv "MAC"       ([string]$Node.Mac) -Mono
    & $addKv "Fabricant" ([string]$Node.Vendor)
    & $addKv "Ports"     $portsTxt -Mono
    & $addKv "Catégorie" "$($Node.Role) ($($Node.Category))"
    if (-not [string]::IsNullOrWhiteSpace($Node.DnsName)) { & $addKv "DNS" ([string]$Node.DnsName) }
    if ($Node.SecurityScore -ge 0) { & $addKv "Score" "$($Node.SecurityScore) / 100" }
    if ($Node.Findings -and @($Node.Findings).Count -gt 0) {
        [void]$hostPanel.Children.Add((New-AppleText -Text "Alertes : " -Size 11 -Weight "SemiBold" -ColorKey "OrangeBrush" -Margin "0,4,0,2"))
        foreach ($fn in @($Node.Findings | Select-Object -First 3)) {
            [void]$hostPanel.Children.Add((New-AppleText -Text "• $fn" -Size 10.5 -ColorKey "TextSecondaryBrush"))
        }
    }

    # Zone de sortie dynamique (Ping/Ports ou Diagnostic IA Qwen)
    $actOutHost = New-Object System.Windows.Controls.StackPanel
    $actOutHost.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)

    # 4 boutons d'action directe
    $spBtns = New-Object System.Windows.Controls.StackPanel; $spBtns.Margin = New-Object System.Windows.Thickness(0, 10, 0, 0)

    $bTarget = New-Object System.Windows.Controls.Button
    $bTarget.Content = "Cibler pour Audit"
    $bTarget.Style   = $Window.FindResource("PrimaryButtonStyle")
    $bTarget.FontSize = 11.5; $bTarget.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $bTarget.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $bTarget.Tag = $Node
    $bTarget.Add_Click({
        param($s, $e)
        $nd = $s.Tag
        $targetVal = if ($nd.IsLocal) { $env:COMPUTERNAME } else { [string]$nd.IP }
        if ($script:Ui.AuditFleetHostsBox) {
            $cur = $script:Ui.AuditFleetHostsBox.Text.Trim()
            $items = New-Object System.Collections.Generic.List[string]
            if (-not [string]::IsNullOrWhiteSpace($cur)) {
                foreach ($tk in ($cur -split '[,;\r\n\s]+')) {
                    $cl = $tk.Trim()
                    if ($cl -and (-not $items.Contains($cl))) { $items.Add($cl) }
                }
            }
            if (-not $items.Contains($targetVal)) { $items.Add($targetVal) }
            $script:Ui.AuditFleetHostsBox.Text = ($items -join ", ")
        }
        $TxtStatusBar.Text = "$($nd.HostName) ($targetVal) ajouté à la file d'audit parc."
    })

    $bPing = New-Object System.Windows.Controls.Button
    $bPing.Content = "Test Ping/Ports"
    $bPing.Style   = $Window.FindResource("SecondaryButtonStyle")
    $bPing.FontSize = 11.5; $bPing.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $bPing.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $bPing.Tag = [PSCustomObject]@{ Node = $Node; Out = $actOutHost }
    $bPing.Add_Click({
        param($s, $e)
        if ($null -eq $s -or $null -eq $s.Tag) { return }
        $nd   = $s.Tag.Node
        $outP = $s.Tag.Out
        if ($null -eq $outP -or $null -eq $outP.Children) { return }
        $targetIpVal = if ($null -ne $nd -and $nd.PSObject.Properties["IP"] -and (-not [string]::IsNullOrWhiteSpace([string]$nd.IP))) { ([string]$nd.IP).Trim() } else { "" }
        if ([string]::IsNullOrWhiteSpace($targetIpVal)) {
            $outP.Children.Clear()
            [void]$outP.Children.Add((New-AppleText -Text "Adresse IP introuvable pour ce nœud." -Size 11 -ColorKey "OrangeBrush" -Margin "0,4,0,0"))
            return
        }

        $script:Ui.AuditTopo3DPingOutHost = $outP
        $script:Ui.AuditTopo3DPingBtn     = $s
        $s.IsEnabled = $false
        $s.Content   = "Test en cours..."
        $outP.Children.Clear()
        [void]$outP.Children.Add((New-AppleText -Text "⏳ Test Ping & ports (445, 3389, 5985, 80, 443) sur $targetIpVal..." -Size 11 -ColorKey "AccentBrush" -Margin "0,4,0,0"))

        [void](Import-DiagTrameModule -Name "NetworkScan")
        Start-AsyncTask -StatusMessage "Test Ping/Ports sur $targetIpVal..." -ErrorPanel $outP -Arguments @{ TargetIp = $targetIpVal } -WorkBlock {
            param($TargetIp)
            if (Test-Path "Function:\Invoke-DiagTramePingPortsProbe") {
                return (Invoke-DiagTramePingPortsProbe -TargetIp $TargetIp -Ports @(445, 3389, 5985, 80, 443) -PingTimeoutMs 600 -PortTimeoutMs 350)
            }
            return [PSCustomObject]@{ IP = $TargetIp; ValidTarget = $false; PingOk = $false; PingMs = -1; PingStatus = "Sonde indisponible"; OpenPorts = @(); ClosedPorts = @("445","3389","5985","80","443"); PortResults = @() }
        } -OnFinally {
            if ($null -ne $script:Ui -and $script:Ui.ContainsKey("AuditTopo3DPingBtn") -and $null -ne $script:Ui.AuditTopo3DPingBtn) {
                $script:Ui.AuditTopo3DPingBtn.IsEnabled = $true
                $script:Ui.AuditTopo3DPingBtn.Content   = "Test Ping/Ports"
            }
        } -OnComplete {
            param($raw)
            $r = @($raw) | Select-Object -First 1
            $targetOut = if ($null -ne $script:Ui -and $script:Ui.ContainsKey("AuditTopo3DPingOutHost")) { $script:Ui.AuditTopo3DPingOutHost } else { $null }
            if ($null -eq $r -or $null -eq $targetOut -or $null -eq $targetOut.Children) { return }

            $targetOut.Children.Clear()
            $ipDisp = if ($r.PSObject.Properties["IP"] -and $r.IP) { [string]$r.IP } else { "Inconnu" }
            $pingOk = ($r.PSObject.Properties["PingOk"] -and [bool]$r.PingOk)
            $pingMs = if ($r.PSObject.Properties["PingMs"] -and $null -ne $r.PingMs) { [int]$r.PingMs } else { -1 }
            $pingSt = if ($r.PSObject.Properties["PingStatus"] -and $r.PingStatus) { [string]$r.PingStatus } else { "ICMP filtré" }
            $pMsg   = if ($pingOk) { "Ping OK ($pingMs ms)" } else { "Ping sans réponse ($pingSt)" }

            $openArr = if ($r.PSObject.Properties["OpenPorts"] -and $null -ne $r.OpenPorts) { @($r.OpenPorts) } else { @() }
            $ptMsg   = if ($openArr.Count -gt 0) { "Ouverts : " + ($openArr -join ", ") } else { "Aucun port ouvert" }

            $cRes = New-UiCard -BgKey "InputBgBrush" -Margin "0,4,0,0"
            $cRes.Padding = New-Object System.Windows.Thickness(10, 8, 10, 8)
            $spR = New-Object System.Windows.Controls.StackPanel
            [void]$spR.Children.Add((New-AppleText -Text "$ipDisp — $pMsg" -Size 11 -Weight "SemiBold" -ColorKey $(if ($pingOk) { "GreenBrush" } else { "OrangeBrush" }) -Margin "0,0,0,5"))

            $portRows = if ($r.PSObject.Properties["PortResults"] -and $null -ne $r.PortResults) { @($r.PortResults) } else { @() }
            if ($portRows.Count -gt 0) {
                foreach ($pr in $portRows) {
                    $gPr = New-Object System.Windows.Controls.Grid; $gPr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 3)
                    $pc0 = New-Object System.Windows.Controls.ColumnDefinition; $pc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                    $pc1 = New-Object System.Windows.Controls.ColumnDefinition; $pc1.Width = [System.Windows.GridLength]::Auto
                    [void]$gPr.ColumnDefinitions.Add($pc0); [void]$gPr.ColumnDefinitions.Add($pc1)
                    $tPort = New-AppleText -Text "$($pr.Port) / $($pr.Service)" -Size 10.5 -ColorKey "TextPrimaryBrush" -Mono
                    $tPort.VerticalAlignment = "Center"
                    $isOp = [bool]$pr.IsOpen
                    $bLvl = if ($isOp) { if ($pr.Port -eq 3389) { "ALERTE" } else { "OK" } } else { "NEUTRE" }
                    $bSt  = New-UiBadge -Text $(if ($isOp) { "Ouvert" } else { "Fermé" }) -Level $bLvl
                    [System.Windows.Controls.Grid]::SetColumn($tPort, 0); [void]$gPr.Children.Add($tPort)
                    [System.Windows.Controls.Grid]::SetColumn($bSt, 1);   [void]$gPr.Children.Add($bSt)
                    [void]$spR.Children.Add($gPr)
                }
            } else {
                [void]$spR.Children.Add((New-AppleText -Text $ptMsg -Size 10.5 -ColorKey "TextPrimaryBrush" -Mono))
            }

            $cRes.Child = $spR
            [void]$targetOut.Children.Add($cRes)
            if ($null -ne $TxtStatusBar) { $TxtStatusBar.Text = "Test Ping/Ports ($ipDisp) : $pMsg | $ptMsg." }
        }
    })

    $bAi = New-Object System.Windows.Controls.Button
    $bAi.Content = "Diagnostic IA locale"
    $bAi.Style   = $Window.FindResource("SuccessButtonStyle")
    $bAi.FontSize = 11.5; $bAi.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6); $bAi.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $bAi.Tag = [PSCustomObject]@{ Node = $Node; Out = $actOutHost }
    $bAi.Add_Click({
        param($s, $e)
        Invoke-Topo3DNodeAiDiagnosisAsync -Node $s.Tag.Node -OutputPanel $s.Tag.Out -TriggerBtn $s
    })

    $isInfraNode = ([string]$Node.Category -ieq "Infrastructure") -or ([string]$Node.Role -match '(?i)Passerelle|Routeur|Switch|Pare-feu')
    $bRdp = New-Object System.Windows.Controls.Button
    $bRdp.Content = if ($isInfraNode) { "Ouvrir Web (HTTPS) / SSH" } else { "Copier IP / Ouvrir RDP" }
    $bRdp.Style   = $Window.FindResource("SecondaryButtonStyle")
    $bRdp.FontSize = 11.5; $bRdp.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
    $bRdp.Tag = [PSCustomObject]@{ Node = $Node; IsInfra = $isInfraNode }
    $bRdp.Add_Click({
        param($s, $e)
        $nd      = $s.Tag.Node
        $isInfra = [bool]$s.Tag.IsInfra
        $ipStr   = ([string]$nd.IP).Trim()
        try { [System.Windows.Clipboard]::SetText($ipStr) } catch {}
        $TxtStatusBar.Text = "IP $ipStr copiée dans le presse-papiers."
        if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
            if ($isInfra) {
                $ans = [System.Windows.MessageBox]::Show(
                    "L'adresse IP $ipStr a été copiée dans le presse-papiers.`n`n• Oui : Ouvrir l'interface Web (https://$ipStr)`n• Non : Ouvrir une session SSH (ssh $ipStr)`n• Annuler : Fermer",
                    "$script:AppNom — Administration Infrastructure",
                    "YesNoCancel",
                    "Question"
                )
                if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
                    $url = "https://$ipStr/"
                    if (Test-DiagTrameHttpUrl -Url $url) { try { Start-Process $url } catch {} } else { $TxtStatusBar.Text = "URL HTTPS refusée (IP invalide)." }
                } elseif ($ans -eq [System.Windows.MessageBoxResult]::No) {
                    if (Test-DiagTrameHostTarget -Target $ipStr) { try { Start-Process "cmd.exe" -ArgumentList "/k ssh $ipStr" } catch {} } else { $TxtStatusBar.Text = "Cible SSH refusée (IP invalide)." }
                }
            } else {
                $rdpHint = if ($nd.Port3389) { "Le port RDP 3389 est ouvert sur cet hôte." } else { "Attention : le port RDP 3389 n'a pas répondu lors du scan." }
                $ans = [System.Windows.MessageBox]::Show("L'adresse IP $ipStr a été copiée dans le presse-papiers.`n$rdpHint`n`nVoulez-vous ouvrir une session Bureau à distance (mstsc /v:$ipStr) ?", "$script:AppNom — Connexion RDP", "YesNo", "Question")
                if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
                    if (Test-DiagTrameHostTarget -Target $ipStr) { try { Start-Process "mstsc.exe" -ArgumentList "/v:$ipStr" } catch {} } else { $TxtStatusBar.Text = "Cible RDP refusée (IP invalide)." }
                }
            }
        }
    })

    [void]$spBtns.Children.Add($bTarget)
    [void]$spBtns.Children.Add($bPing)
    [void]$spBtns.Children.Add($bAi)
    [void]$spBtns.Children.Add($bRdp)
    [void]$hostPanel.Children.Add($spBtns)
    [void]$hostPanel.Children.Add($actOutHost)
}
