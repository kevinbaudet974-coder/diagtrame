# Module UI : View.CarnetRapport.ps1 — Modale légère Base de Connaissances (Ctrl+K) + Vue Export Rapport (v10.0)

function Show-KnowledgeBaseQuickModal {
    param(
        [string]$InitialQuery = "",
        [string]$InitialFicheId = "",
        [switch]$OpenAddTab
    )

    [void](Import-DiagTrameModule -Name "KnowledgeBase")
    if (-not (Test-Path "Function:\Search-DiagTrameKnowledge")) {
        Show-GuiError -Titre "Base de connaissances" -Message "Le module DiagTrame.KnowledgeBase.ps1 est indisponible."
        return
    }

    $dlg = New-Object System.Windows.Window
    $dlg.Title                 = "Base de connaissances DiagTrame (v10.0)"
    $dlg.Width                 = 820
    $dlg.Height                = 600
    $dlg.MinWidth              = 680
    $dlg.MinHeight             = 480
    $dlg.WindowStartupLocation = "CenterOwner"
    $dlg.Owner                 = $Window
    $dlg.Resources             = $Window.Resources
    $dlg.SetResourceReference([System.Windows.Window]::BackgroundProperty, "WindowBgBrush")

    $root = New-Object System.Windows.Controls.DockPanel
    $root.Margin = New-Object System.Windows.Thickness(16)

    # En-tête : barre de recherche + bouton Ajouter
    $topGrid = New-Object System.Windows.Controls.Grid
    $topGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12)
    $tc0 = New-Object System.Windows.Controls.ColumnDefinition; $tc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $tc1 = New-Object System.Windows.Controls.ColumnDefinition; $tc1.Width = [System.Windows.GridLength]::Auto
    [void]$topGrid.ColumnDefinitions.Add($tc0); [void]$topGrid.ColumnDefinitions.Add($tc1)

    $tbSearch = New-Object System.Windows.Controls.TextBox
    $tbSearch.Style = $Window.FindResource("DarkTextBoxStyle")
    $tbSearch.FontSize = 13; $tbSearch.Height = 34; $tbSearch.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
    $tbSearch.Text = if ($InitialFicheId) { $InitialFicheId } else { $InitialQuery }
    [System.Windows.Controls.Grid]::SetColumn($tbSearch, 0); [void]$topGrid.Children.Add($tbSearch)

    $btnToggleAdd = New-Object System.Windows.Controls.Button
    $btnToggleAdd.Content = "+ Nouvelle fiche"
    $btnToggleAdd.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnToggleAdd.Height  = 34; $btnToggleAdd.Padding = New-Object System.Windows.Thickness(12, 0, 12, 0); $btnToggleAdd.Margin = New-Object System.Windows.Thickness(8, 0, 0, 0)
    [System.Windows.Controls.Grid]::SetColumn($btnToggleAdd, 1); [void]$topGrid.Children.Add($btnToggleAdd)

    [System.Windows.Controls.DockPanel]::SetDock($topGrid, "Top")
    [void]$root.Children.Add($topGrid)

    # Formulaire d'ajout compact (masqué par défaut)
    $addCard = New-UiCard -Margin "0,0,0,10" -BgKey "CardSubtleBgBrush"
    $addCard.Visibility = if ($OpenAddTab) { "Visible" } else { "Collapsed" }
    $spAdd = New-Object System.Windows.Controls.StackPanel
    [void]$spAdd.Children.Add((New-AppleText -Text "Ajouter une fiche dans pannes-db.json" -Size 13 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,0,0,6"))

    $tbNewTitre = New-Object System.Windows.Controls.TextBox; $tbNewTitre.Style = $Window.FindResource("DarkTextBoxStyle"); $tbNewTitre.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6); $tbNewTitre.ToolTip = "Titre de la panne"
    $tbNewCat   = New-Object System.Windows.Controls.TextBox; $tbNewCat.Style   = $Window.FindResource("DarkTextBoxStyle"); $tbNewCat.Margin   = New-Object System.Windows.Thickness(0, 0, 0, 6); $tbNewCat.Text = "Système"
    $tbNewCause = New-Object System.Windows.Controls.TextBox; $tbNewCause.Style = $Window.FindResource("DarkTextBoxStyle"); $tbNewCause.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6); $tbNewCause.ToolTip = "Cause probable"
    $tbNewSol   = New-Object System.Windows.Controls.TextBox; $tbNewSol.Style   = $Window.FindResource("DarkTextBoxStyle"); $tbNewSol.Margin   = New-Object System.Windows.Thickness(0, 0, 0, 6); $tbNewSol.ToolTip = "Solution recommandée"
    $tbNewCmd   = New-Object System.Windows.Controls.TextBox; $tbNewCmd.Style   = $Window.FindResource("DarkTextBoxStyle"); $tbNewCmd.Margin   = New-Object System.Windows.Thickness(0, 0, 0, 8); $tbNewCmd.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas"); $tbNewCmd.ToolTip = "Commande clé (optionnelle)"

    foreach ($pair in @(
        @("Titre *", $tbNewTitre), @("Catégorie", $tbNewCat), @("Cause", $tbNewCause), @("Solution *", $tbNewSol), @("Commande clé", $tbNewCmd)
    )) {
        [void]$spAdd.Children.Add((New-AppleText -Text $pair[0] -Size 11 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,2"))
        [void]$spAdd.Children.Add($pair[1])
    }

    $lblAddStatus = New-AppleText -Text "" -Size 11.5 -ColorKey "OrangeBrush" -Margin "0,0,0,6"
    [void]$spAdd.Children.Add($lblAddStatus)

    $btnSaveNew = New-Object System.Windows.Controls.Button
    $btnSaveNew.Content = "Enregistrer la fiche"
    $btnSaveNew.Style   = $Window.FindResource("PrimaryButtonStyle")
    $btnSaveNew.HorizontalAlignment = "Right"; $btnSaveNew.Padding = New-Object System.Windows.Thickness(14, 5, 14, 5)
    [void]$spAdd.Children.Add($btnSaveNew)
    $addCard.Child = $spAdd
    [System.Windows.Controls.DockPanel]::SetDock($addCard, "Top")
    [void]$root.Children.Add($addCard)

    # Liste des résultats (ScrollViewer)
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = "Auto"
    $resStack = New-Object System.Windows.Controls.StackPanel
    $sv.Content = $resStack
    [void]$root.Children.Add($sv)

    $renderResults = {
        param([string]$q)
        $resStack.Children.Clear()
        $searchRes = Search-DiagTrameKnowledge -Query $q -TopK 12 -DbPath $script:CheminDbPannes
        if (-not $searchRes -or $searchRes.Matches.Count -eq 0) {
            [void]$resStack.Children.Add((New-AppleText -Text "Aucune fiche correspondante pour « $q »." -Size 12.5 -ColorKey "TextSecondaryBrush" -Margin "4,8,4,8"))
            return
        }
        foreach ($m in $searchRes.Matches) {
            $f = $m.Fiche
            $c = New-UiCard -Margin "0,0,0,8" -BgKey "CardBgBrush"
            $c.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
            $sp = New-Object System.Windows.Controls.StackPanel
            $hdr = New-Object System.Windows.Controls.WrapPanel
            [void]$hdr.Children.Add((New-UiBadge -Text ([string]$f.gravite) -Level ([string]$f.gravite)))
            [void]$hdr.Children.Add((New-AppleText -Text "  [$($f.id)] $($f.titre)" -Size 13 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
            [void]$sp.Children.Add($hdr)
            $cauTxt = if ($f.PSObject.Properties["cause"] -and $f.cause) { [string]$f.cause } else { [string]$f.explication_simple }
            if ($cauTxt) { [void]$sp.Children.Add((New-AppleText -Text "Cause : $cauTxt" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,4,0,0")) }
            if ($f.solution) { [void]$sp.Children.Add((New-AppleText -Text "Solution : $($f.solution)" -Size 12 -ColorKey "TextPrimaryBrush" -Margin "0,4,0,0")) }
            if (-not [string]::IsNullOrWhiteSpace([string]$f.commande_cle)) {
                $cmdRow = New-Object System.Windows.Controls.WrapPanel; $cmdRow.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
                [void]$cmdRow.Children.Add((New-AppleText -Text ([string]$f.commande_cle) -Size 11.5 -ColorKey "AccentBrush" -Mono -Margin "0,4,10,0"))
                [void]$cmdRow.Children.Add((New-CopySmallButton -Label "Copier commande" -TextToCopy ([string]$f.commande_cle) -StatusMessage "Commande copiée : $($f.commande_cle)"))
                [void]$sp.Children.Add($cmdRow)
            }
            $c.Child = $sp
            [void]$resStack.Children.Add($c)
        }
    }.GetNewClosure()

    $btnToggleAdd.Add_Click({
        $addCard.Visibility = if ($addCard.Visibility -eq "Visible") { "Collapsed" } else { "Visible" }
    }.GetNewClosure())

    $btnSaveNew.Add_Click({
        $addRes = Add-DiagTrameKnowledgeItem -Titre $tbNewTitre.Text -Categorie $tbNewCat.Text -Cause $tbNewCause.Text -Solution $tbNewSol.Text -CommandeCle $tbNewCmd.Text -DbPath $script:CheminDbPannes
        if ($addRes.Ok) {
            $lblAddStatus.Text = "Fiche [$($addRes.Id)] enregistrée."
            $tbNewTitre.Text = ""; $tbNewCause.Text = ""; $tbNewSol.Text = ""; $tbNewCmd.Text = ""
            $addCard.Visibility = "Collapsed"
            $script:PannesList = @(Get-DiagTrameKnowledgeItems -DbPath $script:CheminDbPannes)
            $script:CommandPaletteCatalog = $null
            & $renderResults $addRes.Id
        } else {
            $lblAddStatus.Text = $addRes.Error
        }
    }.GetNewClosure())

    $tbSearch.Add_TextChanged({ & $renderResults $tbSearch.Text }.GetNewClosure())

    & $renderResults $tbSearch.Text
    $dlg.Content = $root
    [void]$dlg.ShowDialog()
}
function Show-ViewExportRapport {
    Import-DiagTrameModules -Names @("Report", "Scoring", "AI", "EventHunt", "NetworkScan")
    Set-ActiveNavButton $BtnNavExport
    $ContentHost.Children.Clear()
    $MainScroll.ScrollToTop()

    if ($null -ne $script:CachedExportView) {
        [void]$ContentHost.Children.Add($script:CachedExportView)
        try { Sync-DiagTrameClientContext } catch {}
        try { Sync-DiagTrameSigmaUi } catch {}
        Update-RapportSessionPills
        Update-ExportRapportHints
        Update-RapportRecipientUi
        [void](Update-DiagTrameResponsiveLayout -Force)
        Invoke-TabTransitionAnimation
        return
    }

    $exportRoot = New-Object System.Windows.Controls.StackPanel
    $spHdrExp = New-Object System.Windows.Controls.StackPanel; $spHdrExp.Margin = New-Object System.Windows.Thickness(0, 0, 0, 18)
    [void]$spHdrExp.Children.Add((New-AppleText -Text "Rapport d'intervention" -Size 22 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
    [void]$spHdrExp.Children.Add((New-AppleText -Text "Générez un rapport HTML & TXT vérifié (score /100, comparatif Avant/Après, synthèse IA et empreinte SHA-256)." -Size 13 -ColorKey "TextSecondaryBrush" -Margin "0,4,0,0"))
    [void]$exportRoot.Children.Add($spHdrExp)

    # Sélecteur compact Dossier Client (Clients\<NomClient>\Rapports\ + Comparatif Avant/Après)
    if (Test-Path "Function:\Get-DiagTrameClientList") {
        [void]$exportRoot.Children.Add((New-DiagTrameClientSelectorBar -BarKey "ClientBarRapport"))
    }

    # Bandeau dynamique « Modules prêts pour ce rapport » (pastilles vertes dès données en session)
    $pillsCard = New-UiCard -Margin "0,0,0,12" -BgKey "CardSubtleBgBrush"
    $pillsCard.Name    = "RapportSessionPillsCard"
    $pillsCard.Padding = New-Object System.Windows.Thickness(14, 10, 14, 10)
    $spPills = New-Object System.Windows.Controls.StackPanel
    $gPillsHdr = New-Object System.Windows.Controls.Grid
    $ph0 = New-Object System.Windows.Controls.ColumnDefinition; $ph0.Width = [System.Windows.GridLength]::Auto
    $ph1 = New-Object System.Windows.Controls.ColumnDefinition; $ph1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    [void]$gPillsHdr.ColumnDefinitions.Add($ph0); [void]$gPillsHdr.ColumnDefinitions.Add($ph1)
    $lblPills = New-AppleText -Text "Modules prêts pour ce rapport" -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,10,0"
    $lblPills.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($lblPills, 0); [void]$gPillsHdr.Children.Add($lblPills)
    $txtPillsCount = New-AppleText -Text "0/6 module(s) actif(s)" -Size 11 -ColorKey "TextSecondaryBrush"
    $txtPillsCount.VerticalAlignment = "Center"
    $script:Ui.TxtRapportSessionPillsCount = $txtPillsCount
    [System.Windows.Controls.Grid]::SetColumn($txtPillsCount, 1); [void]$gPillsHdr.Children.Add($txtPillsCount)
    [void]$spPills.Children.Add($gPillsHdr)

    $wpPills = New-Object System.Windows.Controls.WrapPanel
    $wpPills.Name   = "RapportSessionPillsHost"
    $wpPills.Margin = New-Object System.Windows.Thickness(0, 7, 0, 0)
    $script:Ui.RapportSessionPillsHost = $wpPills
    [void]$spPills.Children.Add($wpPills)
    $pillsCard.Child = $spPills
    [void]$exportRoot.Children.Add($pillsCard)

    $cMeta = New-UiCard; $spM = New-Object System.Windows.Controls.StackPanel

    # Sélecteur de destinataire (Client / Direction | Technique Admin | Complet)
    [void]$spM.Children.Add((New-AppleText -Text "Destinataire du rapport" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,8"))
    $destBox = New-Object System.Windows.Controls.Border
    $destBox.Name = "RapportRecipientBar"
    $destBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "SegBgBrush")
    $destBox.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, "BorderBrush")
    $destBox.BorderThickness = New-Object System.Windows.Thickness(1)
    $destBox.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $destBox.Padding         = New-Object System.Windows.Thickness(4)
    $destBox.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 14)

    $destGrid = New-Object System.Windows.Controls.Grid
    for ($di = 0; $di -lt 3; $di++) { $dc = New-Object System.Windows.Controls.ColumnDefinition; $dc.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); [void]$destGrid.ColumnDefinitions.Add($dc) }
    $bDstCli = New-Object System.Windows.Controls.Button; $bDstCli.Name = "BtnRepDestClient";  $bDstCli.Content = "Client / Direction";       $bDstCli.Style = $Window.FindResource("SegmentedButtonStyle"); $bDstCli.FontSize = 12; $bDstCli.Padding = New-Object System.Windows.Thickness(8, 7, 8, 7); [System.Windows.Controls.Grid]::SetColumn($bDstCli, 0)
    $bDstAdm = New-Object System.Windows.Controls.Button; $bDstAdm.Name = "BtnRepDestAdmin";   $bDstAdm.Content = "Technique Admin";             $bDstAdm.Style = $Window.FindResource("SegmentedButtonStyle"); $bDstAdm.FontSize = 12; $bDstAdm.Padding = New-Object System.Windows.Thickness(8, 7, 8, 7); [System.Windows.Controls.Grid]::SetColumn($bDstAdm, 1)
    $bDstCmp = New-Object System.Windows.Controls.Button; $bDstCmp.Name = "BtnRepDestComplet"; $bDstCmp.Content = "Complet (Client + Tech)";     $bDstCmp.Style = $Window.FindResource("SegmentedButtonStyle"); $bDstCmp.FontSize = 12; $bDstCmp.Padding = New-Object System.Windows.Thickness(8, 7, 8, 7); [System.Windows.Controls.Grid]::SetColumn($bDstCmp, 2)
    $script:Ui.BtnRepDestClient  = $bDstCli
    $script:Ui.BtnRepDestAdmin   = $bDstAdm
    $script:Ui.BtnRepDestComplet = $bDstCmp
    $bDstCli.Add_Click({ $script:RapportDestinataireMode = "Client";  Update-RapportRecipientUi })
    $bDstAdm.Add_Click({ $script:RapportDestinataireMode = "Admin";   Update-RapportRecipientUi })
    $bDstCmp.Add_Click({ $script:RapportDestinataireMode = "Complet"; Update-RapportRecipientUi })
    [void]$destGrid.Children.Add($bDstCli); [void]$destGrid.Children.Add($bDstAdm); [void]$destGrid.Children.Add($bDstCmp)
    $destBox.Child = $destGrid
    [void]$spM.Children.Add($destBox)

    [void]$spM.Children.Add((New-AppleText -Text "Notes d'intervention du technicien" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,8"))
    $script:Ui.ExportNotes = New-Object System.Windows.Controls.TextBox; $script:Ui.ExportNotes.Style = $Window.FindResource("DarkTextBoxStyle"); $script:Ui.ExportNotes.AcceptsReturn = $true; $script:Ui.ExportNotes.TextWrapping = "Wrap"; $script:Ui.ExportNotes.Height = 112; $script:Ui.ExportNotes.VerticalScrollBarVisibility = "Auto"; $script:Ui.ExportNotes.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
    [void]$spM.Children.Add($script:Ui.ExportNotes)
    $cMeta.Child = $spM

    $cActions = New-UiCard; $spAct = New-Object System.Windows.Controls.StackPanel
    $gChkH = New-Object System.Windows.Controls.Grid; $gChkH.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8); $cc0 = New-Object System.Windows.Controls.ColumnDefinition; $cc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); $cc1 = New-Object System.Windows.Controls.ColumnDefinition; $cc1.Width = [System.Windows.GridLength]::Auto; [void]$gChkH.ColumnDefinitions.Add($cc0); [void]$gChkH.ColumnDefinitions.Add($cc1); [void]$gChkH.Children.Add((New-AppleText -Text "Checklist qualité post-dépannage" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush")); $btnTogChk = New-Object System.Windows.Controls.Button; $btnTogChk.Name = "BtnToggleRapportChecklist"; $btnTogChk.Content = "Checklist qualité (4) ▾"; $btnTogChk.Style = $Window.FindResource("FlatToolbarButtonStyle"); $btnTogChk.FontSize = 11.5; $btnTogChk.Padding = New-Object System.Windows.Thickness(10, 3, 10, 3); $script:Ui.BtnToggleRapportChecklist = $btnTogChk; [System.Windows.Controls.Grid]::SetColumn($btnTogChk, 1); [void]$gChkH.Children.Add($btnTogChk); [void]$spAct.Children.Add($gChkH); $wrapChk = New-Object System.Windows.Controls.WrapPanel; $wrapChk.Name = "RapportChecklistPanel"; $wrapChk.Visibility = "Collapsed"; $wrapChk.Margin = New-Object System.Windows.Thickness(0, 0, 0, 12); $script:Ui.RapportChecklistPanel = $wrapChk; $btnTogChk.Add_Click({ $v = ($script:Ui.RapportChecklistPanel.Visibility -eq "Visible"); $script:Ui.RapportChecklistPanel.Visibility = if ($v) { "Collapsed" } else { "Visible" }; $script:Ui.BtnToggleRapportChecklist.Content = if ($v) { "Checklist qualité (4) ▾" } else { "Masquer checklist ▴" } })
    $mkChk = { param([string]$Txt) $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $Txt; $cb.FontSize = 13; $cb.Margin = New-Object System.Windows.Thickness(0, 0, 20, 8); $cb.Cursor = "Hand"; $cb.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, "TextPrimaryBrush"); [void]$wrapChk.Children.Add($cb); return $cb }
    $script:Ui.ChkInternet = & $mkChk "Internet OK"
    $script:Ui.ChkDns      = & $mkChk "DNS OK"
    $script:Ui.ChkPrint    = & $mkChk "Imprimante / Partages OK"
    $script:Ui.ChkReboot   = & $mkChk "Reboot vérifié"
    [void]$spAct.Children.Add($wrapChk)

    $tbUnifiedHints = New-AppleText -Text "" -Size 11.5 -Weight "SemiBold" -ColorKey "AccentBrush" -Margin "0,0,0,12"
    $tbUnifiedHints.TextWrapping = "Wrap"
    $tbUnifiedHints.Visibility   = "Collapsed"
    $script:Ui.TxtExportUnifiedHints = $tbUnifiedHints
    [void]$spAct.Children.Add($tbUnifiedHints)

    $btnRowRep = New-Object System.Windows.Controls.WrapPanel
    $btnGen = New-Object System.Windows.Controls.Button; $btnGen.Name = "BtnRapportGeneratePro"; $btnGen.Content = "Générer le Rapport Pro (NIST CSF 2.0)"; $btnGen.Style = $Window.FindResource("PrimaryButtonStyle"); $btnGen.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnExecAi = New-Object System.Windows.Controls.Button; $btnExecAi.Name = "BtnRapportExecAiSummary"; $btnExecAi.Content = "Synthèse Dirigeant PME (IA Qwen)"; $btnExecAi.Style = $Window.FindResource("SecondaryButtonStyle"); $btnExecAi.Margin = New-Object System.Windows.Thickness(0, 0, 8, 6)
    $btnExecAi.ToolTip = "Envoie uniquement le résumé JSON structuré (sans données brutes sensibles) à Qwen local pour rédiger une synthèse dirigeant PME, avec repli déterministe si l'IA est éteinte."
    $btnSigma = New-Object System.Windows.Controls.Button; $btnSigma.Name = "BtnRapportRunSigmaHunt"; $btnSigma.Content = "Chasse Sigma .evtx (7j)"; $btnSigma.Style = $Window.FindResource("SecondaryButtonStyle"); $btnSigma.Margin = New-Object System.Windows.Thickness(0, 0, 0, 6)
    $script:Ui.BtnRapportExecAiSummary = $btnExecAi
    $script:Ui.BtnRapportRunSigmaHunt  = $btnSigma
    [void]$btnRowRep.Children.Add($btnGen)
    [void]$btnRowRep.Children.Add($btnExecAi)
    [void]$btnRowRep.Children.Add($btnSigma)
    [void]$spAct.Children.Add($btnRowRep)

    $tbExecPreview = New-AppleText -Text "" -Size 11.5 -ColorKey "TextSecondaryBrush" -Margin "0,8,0,0"
    $tbExecPreview.Name = "TxtRapportExecPreview"
    $tbExecPreview.TextWrapping = "Wrap"
    $tbExecPreview.Visibility = "Collapsed"
    $script:Ui.TxtRapportExecPreview = $tbExecPreview
    [void]$spAct.Children.Add($tbExecPreview)
    $cActions.Child = $spAct

    $repDualGrid = New-ResponsiveTwoColumnGrid -LeftElement $cMeta -RightElement $cActions -LeftWeight 1.2 -RightWeight 1.0 -Gap 14 -CompactRowGap 12 -BreakpointPx 1280 -Margin "0,0,0,14" -Name "RapportConfigGrid" -VerticalAlignLarge "Stretch"
    [void]$exportRoot.Children.Add($repDualGrid)

    $script:Ui.ExportResults = New-Object System.Windows.Controls.StackPanel
    $script:Ui.ExportResults.Margin = New-Object System.Windows.Thickness(0, 0, 0, 36)
    [void]$exportRoot.Children.Add($script:Ui.ExportResults)
    $script:CachedExportView = $exportRoot
    [void]$ContentHost.Children.Add($exportRoot)
    Update-RapportSessionPills
    Update-ExportRapportHints
    Update-RapportRecipientUi
    try { Sync-DiagTrameSigmaUi } catch {}
    [void](Update-DiagTrameResponsiveLayout -Force)
    Invoke-TabTransitionAnimation

    $btnSigma.Add_Click({
        Invoke-DiagTrameSigmaHuntShared -ErrorPanel $script:Ui.ExportResults
    })

    $btnExecAi.Add_Click({
        [void](Import-DiagTrameModule -Name "Report")
        [void](Import-DiagTrameModule -Name "AI")
        if ($script:Ui.BtnRapportExecAiSummary) { $script:Ui.BtnRapportExecAiSummary.IsEnabled = $false; $script:Ui.BtnRapportExecAiSummary.Content = "Synthèse en cours..." }
        $epCfgExec = Get-IaEndpointConfig
        $lanArgExec = if ($null -ne $script:LastLanReconciledData) { $script:LastLanReconciledData } elseif ($null -ne $script:LastLanDiscoveryData) { $script:LastLanDiscoveryData } else { $null }
        $cliArgExec = if (-not [string]::IsNullOrWhiteSpace($script:ActiveClientName)) { $script:ActiveClientName } else { "Intervention_Locale" }
        Start-AsyncTask -StatusMessage "Rédaction de la Synthèse Dirigeant PME (IA Qwen sur résumé JSON uniquement)..." -ErrorPanel $script:Ui.ExportResults -Arguments @{ CompArg = $script:LastComplianceAuditData; AdArg = $script:LastAdAuditData; LanArg = $lanArgExec; HuntArg = $script:LastEventHuntData; CliArg = $cliArgExec; IaPortArg = [int]$script:LlamaPort; IaUrlArg = $epCfgExec.Url; IaModelArg = $epCfgExec.Model } -WorkBlock {
            param($CompArg, $AdArg, $LanArg, $HuntArg, $CliArg, $IaPortArg, $IaUrlArg, $IaModelArg)
            return (Invoke-DiagTrameExecutivePmeAiSummary -ComplianceAuditData $CompArg -AdAuditData $AdArg -LanInventoryData $LanArg -EventHuntData $HuntArg -ClientName $CliArg -AllowLiveAi -Port $IaPortArg -Url $IaUrlArg -Model $IaModelArg -TimeoutMs 12000)
        } -OnComplete {
            param($raw)
            $exRes = if ($raw -is [array] -and $raw.Count -gt 0) { $raw[0] } else { $raw }
            if ($null -ne $exRes -and $exRes.Ok) {
                $script:LastExecutiveAiSummary = $exRes
                if ($script:Ui.TxtRapportExecPreview) {
                    $script:Ui.TxtRapportExecPreview.Visibility = "Visible"
                    $script:Ui.TxtRapportExecPreview.Text = "Synthèse Dirigeant ($($exRes.Source)) : $($exRes.Summary)"
                }
                $TxtStatusBar.Text = "Synthèse Dirigeant PME prête ($($exRes.Source)) — sera intégrée au rapport NIST CSF 2.0."
            }
        } -OnFinally {
            if ($script:Ui.BtnRapportExecAiSummary) { $script:Ui.BtnRapportExecAiSummary.IsEnabled = $true; $script:Ui.BtnRapportExecAiSummary.Content = "Synthèse Dirigeant PME (IA Qwen)" }
        }
    })

    $btnGen.Add_Click({
        $panel = $script:Ui.ExportResults; $panel.Children.Clear()
        $notesTxt = $script:Ui.ExportNotes.Text
        $chkObj = [PSCustomObject]@{ InternetOk = [bool]$script:Ui.ChkInternet.IsChecked; DnsOk = [bool]$script:Ui.ChkDns.IsChecked; ImprimanteOk = [bool]$script:Ui.ChkPrint.IsChecked; RebootOk = [bool]$script:Ui.ChkReboot.IsChecked }

        $repList = New-Object System.Collections.Generic.List[object]
        if ($script:AppliedSafeCommandsLog) {
            foreach ($rc in $script:AppliedSafeCommandsLog) { $repList.Add($rc) }
        }
        if ($script:LastOneClickResult) {
            $oc = $script:LastOneClickResult
            $repList.Add([PSCustomObject]@{ ExecutedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss"); Ok = $true; Command = "Maintenance One Click"; Output = "Disque libéré : $($oc.DiskFreedLabel) | RAM libérée : $($oc.RamFreedLabel) | Pilotes : $($oc.DriversStatus)" })
        }

        $activeCliForRep = if (-not [string]::IsNullOrWhiteSpace($script:ActiveClientName)) { $script:ActiveClientName } else { "Intervention_Locale" }
        $epCfgRep = Get-IaEndpointConfig
        $lanForRep = if ($null -ne $script:LastLanReconciledData) { $script:LastLanReconciledData } elseif ($null -ne $script:LastLanDiscoveryData) { $script:LastLanDiscoveryData } else { $null }
        $execTxtRep = if ($null -ne $script:LastExecutiveAiSummary) { [string]$script:LastExecutiveAiSummary.Summary } else { "" }
        $execSrcRep = if ($null -ne $script:LastExecutiveAiSummary) { [string]$script:LastExecutiveAiSummary.Source } else { "" }

        Start-AsyncTask -StatusMessage "Génération du rapport Pro NIST CSF 2.0 ($($script:RapportDestinataireMode) — Dossier $activeCliForRep — HTML & TXT)..." -ErrorPanel $panel -Arguments @{ BaseDir = $script:ScriptDir; CheminDb = $script:CheminDbPannes; NotesTech = $notesTxt; Checklist = $chkObj; SnapAv = $script:SnapshotAvant; SnapAp = $script:SnapshotApres; IntegData = $script:LastIntegrityData; FleetData = $script:LastFleetAuditData; OfflineData = $script:LastOfflineAnalysisData; AiDualData = $script:LastAiDualReportData; DestMode = $script:RapportDestinataireMode; Repairs = $repList.ToArray(); Topo3DData = $script:LastTopo3DCaptureData; PcArch3DData = $script:LastPcArch3DCaptureData; DiagExpressData = $script:LastDiagExpressData; CompAuditData = $script:LastComplianceAuditData; AdAuditDataArg = $script:LastAdAuditData; LanInvDataArg = $lanForRep; HuntDataArg = $script:LastEventHuntData; ExecAiTxtArg = $execTxtRep; ExecAiSrcArg = $execSrcRep; ClientNameArg = $activeCliForRep; IaPortArg = [int]$script:LlamaPort; IaUrlArg = $epCfgRep.Url; IaModelArg = $epCfgRep.Model } -WorkBlock {
            param($BaseDir, $CheminDb, $NotesTech, $Checklist, $SnapAv, $SnapAp, $IntegData, $FleetData, $OfflineData, $AiDualData, $DestMode, $Repairs, $Topo3DData, $PcArch3DData, $DiagExpressData, $CompAuditData, $AdAuditDataArg, $LanInvDataArg, $HuntDataArg, $ExecAiTxtArg, $ExecAiSrcArg, $ClientNameArg, $IaPortArg, $IaUrlArg, $IaModelArg)
            $clientDelta = $null
            $deltaAiTxt  = ""
            $deltaAiSrc  = ""
            if (Test-Path "Function:\Invoke-DiagTrameBeforeAfterScoring") {
                try {
                    $scRep = Invoke-DiagTrameBeforeAfterScoring -ClientName $ClientNameArg -IncludeLocalSummary
                    if ($scRep -and $scRep.Ok) {
                        $clientDelta = $scRep.DeltaSource
                        if ($clientDelta -and (-not $scRep.HasComparison) -and (-not [string]::IsNullOrWhiteSpace($scRep.HtmlBlock))) {
                            $clientDelta | Add-Member -NotePropertyName ScoringHtmlBlock -NotePropertyValue $scRep.HtmlBlock -Force
                        }
                        if ($scRep.HasComparison) {
                            $deltaAiTxt = [string]$scRep.Verdict
                            $deltaAiSrc = "Local"
                            if (Test-Path "Function:\Invoke-DiagTrameClientDeltaAiSummary") {
                                $aiDeltaRes = Invoke-DiagTrameClientDeltaAiSummary -DeltaData $clientDelta -AllowLiveAi -Port $IaPortArg -Url $IaUrlArg -Model $IaModelArg -TimeoutMs 10000
                                if ($aiDeltaRes -and $aiDeltaRes.Ok) {
                                    $deltaAiTxt = [string]$aiDeltaRes.Summary
                                    $deltaAiSrc = [string]$aiDeltaRes.Source
                                }
                            }
                        }
                    }
                } catch { Write-DiagTrameLog -Level WARN -Module "Rapport" -Message "Calcul scoring Avant/Apres rapport echoue : $($_.Exception.Message)" }
            } elseif (Test-Path "Function:\Get-DiagTrameClientDelta") {
                try {
                    $clientDelta = Get-DiagTrameClientDelta -ClientName $ClientNameArg
                    if ($clientDelta -and $clientDelta.HasComparison -and (Test-Path "Function:\Invoke-DiagTrameClientDeltaAiSummary")) {
                        $aiDeltaRes = Invoke-DiagTrameClientDeltaAiSummary -DeltaData $clientDelta -AllowLiveAi -Port $IaPortArg -Url $IaUrlArg -Model $IaModelArg -TimeoutMs 10000
                        if ($aiDeltaRes -and $aiDeltaRes.Ok) {
                            $deltaAiTxt = [string]$aiDeltaRes.Summary
                            $deltaAiSrc = [string]$aiDeltaRes.Source
                        }
                    }
                } catch { Write-DiagTrameLog -Level WARN -Module "Rapport" -Message "Calcul delta client rapport echoue : $($_.Exception.Message)" }
            }
            $dualFinal = $AiDualData
            if ($null -eq $dualFinal -and (Test-Path "Function:\Invoke-AiDualReport")) {
                try {
                    # Si aucune synthèse IA n'a encore été générée, construit une synthèse locale structurée (0 blocage)
                    Remove-Item -Path Function:\Invoke-DiagTrameAi -ErrorAction SilentlyContinue
                    $dualFinal = Invoke-AiDualReport -AuditData $FleetData -SkipHealthProbe
                } catch { Write-DiagTrameLog -Level WARN -Module "Rapport" -Message "Generation synthese locale DualReport echouee : $($_.Exception.Message)" }
            }
            return (Export-RapportCompletBackend -BaseDir $BaseDir -CheminDb $CheminDb -NotesTech $NotesTech -Checklist $Checklist -SnapshotAvant $SnapAv -SnapshotApres $SnapAp -IntegrityData $IntegData -FleetAuditData $FleetData -OfflineAnalysisData $OfflineData -AiDualReportData $dualFinal -RecipientMode $DestMode -RepairsApplied $Repairs -Topo3DCaptureData $Topo3DData -ClientName $ClientNameArg -ClientDeltaData $clientDelta -ClientDeltaAiSummary $deltaAiTxt -ClientDeltaAiSource $deltaAiSrc -PcArch3DCaptureData $PcArch3DData -CachedDiagnosticData $DiagExpressData -ComplianceAuditData $CompAuditData -AdAuditData $AdAuditDataArg -LanInventoryData $LanInvDataArg -EventHuntData $HuntDataArg -ExecutiveAiSummary $ExecAiTxtArg -ExecutiveAiSource $ExecAiSrcArg -SkipTracert)
        } -OnComplete {
            param($raw); $dest = $script:Ui.ExportResults; $r = $raw | Select-Object -First 1; $dest.Children.Clear()
            $card = New-UiCard -BorderKey "GreenBrush" -Margin "0,0,0,28"; $sp = New-Object System.Windows.Controls.StackPanel
            [void]$sp.Children.Add((New-AppleText -Text "✓ Rapports générés avec succès (Client : $($r.ClientName) • Destinataire : $($r.RecipientMode) • Score $($r.GlobalHealthScore)/100)" -Size 15 -Weight "SemiBold" -ColorKey "GreenBrush" -Margin "0,0,0,10"))
            Add-StatusRow -ParentPanel $sp -Label "Synthèse" -Statut "OK" -Detail "$($r.NbOk) OK • $($r.NbAlertes) Alerte(s) • $($r.NbEchecs) Échec(s) • $($r.NbPannes) fiche(s)"
            $incMods = New-Object System.Collections.Generic.List[string]
            if ($r.PSObject.Properties["HasClientDelta"] -and $r.HasClientDelta)           { $incMods.Add("Comparatif Avant/Après ($($r.ClientDeltaBadge))") }
            if ($r.PSObject.Properties["HasAiDualReport"] -and $r.HasAiDualReport)         { $incMods.Add("Synthèse IA ($($r.RecipientMode))") }
            if ($r.PSObject.Properties["HasPcArch3DCapture"] -and $r.HasPcArch3DCapture)   { $incMods.Add("Architecture 3D PC") }
            if ($r.PSObject.Properties["HasTopo3DCapture"] -and $r.HasTopo3DCapture)       { $incMods.Add("Cartographie réseau 3D") }
            if ($r.PSObject.Properties["HasFleetAudit"] -and $r.HasFleetAudit)             { $incMods.Add("Audit Parc AD/Workgroup") }
            if ($r.PSObject.Properties["HasOfflineAnalysis"] -and $r.HasOfflineAnalysis)   { $incMods.Add("Analyse OS hors-ligne") }
            if ($incMods.Count -gt 0) {
                Add-StatusRow -ParentPanel $sp -Label "Modules unifiés" -Statut "INFO" -Detail ($incMods -join " • ")
            }
            Add-StatusRow -ParentPanel $sp -Label "HTML" -Statut "OK" -Detail $r.PathHtml
            if ($r.PSObject.Properties["ClientReportPath"] -and (-not [string]::IsNullOrWhiteSpace([string]$r.ClientReportPath))) {
                Add-StatusRow -ParentPanel $sp -Label "Copie Dossier Client" -Statut "OK" -Detail $r.ClientReportPath
            }
            Add-StatusRow -ParentPanel $sp -Label "TXT"  -Statut "OK" -Detail $r.PathTxt
            $htmlOk = (-not [string]::IsNullOrWhiteSpace([string]$r.PathHtml)) -and (Test-Path -LiteralPath $r.PathHtml) -and ((Get-Item -LiteralPath $r.PathHtml).Length -gt 200); $txtOk = (-not [string]::IsNullOrWhiteSpace([string]$r.PathTxt)) -and (Test-Path -LiteralPath $r.PathTxt) -and ((Get-Item -LiteralPath $r.PathTxt).Length -gt 50); $shaHtml = if ($htmlOk) { (Get-FileHash -LiteralPath $r.PathHtml -Algorithm SHA256).Hash.Substring(0, 16) } else { "ABSENT" }; $aiVerif = if ($r.PSObject.Properties["HasAiDualReport"] -and $r.HasAiDualReport) { "IA structurée OK" } else { "Synthèse locale OK" }; Add-StatusRow -ParentPanel $sp -Label "Intégrité & IA" -Statut $(if ($htmlOk -and $txtOk) { "OK" } else { "ALERTE" }) -Detail "Export vérifié • $aiVerif • SHA-256 : $shaHtml..."
            $bar = New-Object System.Windows.Controls.WrapPanel; $bar.Margin = New-Object System.Windows.Thickness(0, 14, 0, 8)
            $bHtml = New-Object System.Windows.Controls.Button; $bHtml.Content = "Ouvrir le rapport HTML"; $bHtml.Style = $Window.FindResource("SuccessButtonStyle"); $bHtml.Margin = New-Object System.Windows.Thickness(0, 0, 10, 4); $bHtml.Tag = $r.PathHtml
            $bHtml.Add_Click({ param($s,$e) if ($s.Tag -and (Test-Path -LiteralPath ([string]$s.Tag))) { Start-Process ([string]$s.Tag) } })
            $bDir = New-Object System.Windows.Controls.Button; $bDir.Content = "Ouvrir le dossier Rapports"; $bDir.Style = $Window.FindResource("SecondaryButtonStyle"); $bDir.Margin = New-Object System.Windows.Thickness(0, 0, 10, 4); $bDir.Tag = $r.Dossier
            $bDir.Add_Click({ param($s,$e) if ($s.Tag -and (Test-Path -LiteralPath ([string]$s.Tag))) { Start-Process explorer.exe -ArgumentList ([string]$s.Tag) } })
            [void]$bar.Children.Add($bHtml); [void]$bar.Children.Add($bDir)
            if ($r.PSObject.Properties["ClientRapportsDir"] -and (-not [string]::IsNullOrWhiteSpace([string]$r.ClientRapportsDir))) {
                $bCliDir = New-Object System.Windows.Controls.Button; $bCliDir.Content = "Ouvrir dossier Client"; $bCliDir.Style = $Window.FindResource("SecondaryButtonStyle"); $bCliDir.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4); $bCliDir.Tag = $r.ClientRapportsDir
                $bCliDir.Add_Click({ param($s,$e) Start-Process explorer.exe -ArgumentList $s.Tag })
                [void]$bar.Children.Add($bCliDir)
            }
            [void]$sp.Children.Add($bar)
            $card.Child = $sp; [void]$dest.Children.Add($card)
            Sync-DiagTrameClientContext
        }
    })
}
