# Controleur UI : Controller.Diagnostic.ps1 — Extrait automatiquement par AST

function Invoke-DiagnosticExpressScan {
    param([switch]$ForceIaAfter)
    Import-DiagTrameModules -Names @("HardwareHealth", "LocalSecurity", "Topo3D", "AI")
    if ($script:DiagnosticRunning) {
        $TxtStatusBar.Text = "Un diagnostic est déjà en cours — double-clic ignoré."
        return
    }
    $panel = $script:Ui.ExpressResults; if ($null -eq $panel) { return }
    $script:DiagnosticRunning          = $true
    $script:InitialDiagnosticCompleted = $true
    $script:CurrentDiagnosticScanId    = [guid]::NewGuid().ToString()
    $script:CachedExpressIaJson        = $null
    $script:CachedExpressIaScanId      = ""
    $script:DiagScanCompletedOk        = $false
    if ($script:Ui.BtnRunDiagnosticIa) { $script:Ui.BtnRunDiagnosticIa.IsEnabled = $false }

    Update-DiagLiveStepper -Start -Step 1 -StatusText "1/4 — Collecte Matériel & Capteurs..."

    $panel.Children.Clear()
    $profileCourant = $script:DiagProfile
    $script:PendingForceIa = [bool]$ForceIaAfter

    Start-AsyncTask -StatusMessage "Scan parallèle (4 sondes — Profil $profileCourant : Réseau/Jitter, Stockage/PnP, Fiabilité/BSOD, Lenteurs)..." -ErrorPanel $panel -Arguments @{ CheminDb = $script:CheminDbPannes; BaseDir = $script:ScriptDir; Profil = $profileCourant } -WorkBlock {
        param($CheminDb, $BaseDir, $Profil)
        $res = Invoke-ParallelProbesBackend -CheminDb $CheminDb -BaseDir $BaseDir -Profil $Profil

        # 1. Réutilisation directe de la télémétrie réseau déjà collectée par Invoke-ParallelProbesBackend (évite 1 à 2,5 s de sondes redondantes)
        $activeNicName = ""
        $activeGw      = ""
        $activeDnsList = New-Object System.Collections.Generic.List[string]
        $activeIpv4    = ""
        $liveGwOk      = $false
        $liveDnsOk     = $false
        $liveGwMs      = $null
        $liveDnsDetail = ""

        try {
            $virtPat = 'Virtual|VMware|Hyper-V|WSL|vEthernet|Loopback|TAP|Npcap|Bluetooth|Pseudo'
            if ($null -ne $res -and $null -ne $res.Net) {
                $activeGw  = if ($res.Net.PasserelleDetectee) { [string]$res.Net.PasserelleDetectee } else { "" }
                $liveGwOk  = [bool]$res.Net.PingPasserelleOK
                $liveDnsOk = [bool]$res.Net.DnsOK
                if ($res.NetQual -and $null -ne $res.NetQual.GwAvgMs) {
                    $liveGwMs = [int][math]::Round([double]$res.NetQual.GwAvgMs)
                }
                if ($res.Net.ConfigsIP) {
                    $pickCfg = @($res.Net.ConfigsIP | Where-Object { $_.StatutCarte -eq 'Up' -and $_.PasserelleIPv4 -and $_.PasserelleIPv4 -ne 'Aucune' } | Sort-Object @{ Expression = { if ($_.Interface -match $virtPat) { 1 } else { 0 } } } | Select-Object -First 1)
                    if ($pickCfg) {
                        $activeNicName = [string]$pickCfg.Interface
                        if ([string]::IsNullOrWhiteSpace($activeGw) -and $pickCfg.PasserelleIPv4 -match '(\d+\.\d+\.\d+\.\d+)') { $activeGw = $Matches[1] }
                        if ($pickCfg.IPv4 -match '^(\d+\.\d+\.\d+\.\d+)') { $activeIpv4 = $Matches[1] }
                        if ($pickCfg.ServeursDNS -and $pickCfg.ServeursDNS -ne 'Aucun') {
                            foreach ($sd in ($pickCfg.ServeursDNS -split '[,;\s]+')) {
                                $sdClean = $sd.Trim()
                                if (-not [string]::IsNullOrWhiteSpace($sdClean) -and (-not $activeDnsList.Contains($sdClean))) { $activeDnsList.Add($sdClean) }
                            }
                        }
                    }
                }
                if ($liveDnsOk) {
                    $firstDnsTmp = $activeDnsList | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' } | Select-Object -First 1
                    $liveDnsDetail = if ($firstDnsTmp -and $activeNicName) { "Résolution OK via $firstDnsTmp ($activeNicName)" } else { "Résolution DNS système OK" }
                }
            }

            # Repli ciblé uniquement si la sonde parallèle n'a pas pu confirmer GW ou DNS
            if ([string]::IsNullOrWhiteSpace($activeGw) -or (-not $liveGwOk) -or (-not $liveDnsOk)) {
                if ([string]::IsNullOrWhiteSpace($activeGw)) {
                    $rt0 = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' } | Sort-Object RouteMetric, InterfaceMetric | Select-Object -First 1)
                    if ($rt0) {
                        $activeGw = [string]$rt0.NextHop
                        if ([string]::IsNullOrWhiteSpace($activeNicName)) { $activeNicName = [string]$rt0.InterfaceAlias }
                    }
                }
                if (-not $liveGwOk -and (-not [string]::IsNullOrWhiteSpace($activeGw))) {
                    $pGw = New-Object System.Net.NetworkInformation.Ping
                    try {
                        $rep = $pGw.Send($activeGw, 700)
                        if ($rep -and $rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                            $liveGwOk = $true
                            $liveGwMs = [int]$rep.RoundtripTime
                        }
                    } catch {}
                    finally { $pGw.Dispose() }
                }
                if (-not $liveDnsOk) {
                    try {
                        $addrs = [System.Net.Dns]::GetHostAddresses('www.msftconnecttest.com')
                        if ($addrs -and $addrs.Length -gt 0) {
                            $liveDnsOk     = $true
                            $liveDnsDetail = "Résolution DNS système OK ($($addrs[0].IPAddressToString))"
                        }
                    } catch {}
                }
                if (-not $liveDnsOk) {
                    $firstIpv4Dns = $activeDnsList | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' } | Select-Object -First 1
                    $liveDnsDetail = if ($firstIpv4Dns) { "Échec résolution DNS via $firstIpv4Dns ($activeNicName)" } else { "Aucun serveur DNS actif joignable" }
                }
            }
        } catch {}

        # Réconciliation de $res.Net avec la vérité terrain de la carte route par défaut
        if ($null -ne $res -and $null -ne $res.Net) {
            if (-not [string]::IsNullOrWhiteSpace($activeGw)) {
                $res.Net.PasserelleDetectee = $activeGw
            }
            $res.Net.PingPasserelleOK = $liveGwOk
            $res.Net.DnsOK            = $liveDnsOk
            if (-not [string]::IsNullOrWhiteSpace($activeIpv4) -and ($activeIpv4 -notlike '169.254.*')) {
                $res.Net.APIPADetectee = $false
            }
            if ($res.Net.Tests) {
                foreach ($tNet in $res.Net.Tests) {
                    if ($tNet.Nom -match '(?i)Passerelle|Gateway') {
                        $tNet.Statut = if ($liveGwOk) { "OK" } else { "ECHEC" }
                        $tNet.Detail = if ($liveGwOk) { "$activeGw joignable ($liveGwMs ms • $activeNicName)" } elseif ($activeGw) { "$activeGw injoignable ($activeNicName)" } else { "Aucune passerelle par défaut active" }
                    } elseif ($tNet.Nom -match '(?i)DNS') {
                        $tNet.Statut = if ($liveDnsOk) { "OK" } else { "ECHEC" }
                        $tNet.Detail = $liveDnsDetail
                    }
                }
            }
            if ($res.NetQual -and $liveGwOk -and $res.NetQual.GwStatut -eq 'ECHEC') {
                $res.NetQual.GwStatut = 'OK'
                $res.NetQual.GwDetail = "$activeGw • $liveGwMs ms ($activeNicName)"
            }
        }

        if ($null -ne $res) {
            $res | Add-Member -NotePropertyName "LiveTelemetry" -NotePropertyValue ([PSCustomObject]@{
                LiveGwOk        = [bool]$liveGwOk
                LiveDnsOk       = [bool]$liveDnsOk
                ActiveInterface = $activeNicName
                ActiveGateway   = $activeGw
                ActiveDns       = ($activeDnsList.ToArray() -join ', ')
                GwLatencyMs     = $liveGwMs
                DnsDetail       = $liveDnsDetail
                Profil          = [string]$Profil
            }) -Force
        }
        return $res
    } -OnComplete {
        param($raw)
        $dest = $script:Ui.ExpressResults; $d = $raw | Select-Object -First 1
        if ($null -eq $d -or $null -eq $dest) { return }
        $dest.Children.Clear()

        # Met à jour la jauge d'intégrité avec les données collectées en parallèle (Sonde 2) sans relancer de thread
        $script:LastDiagExpressData = $d
        try { Update-RapportSessionPills } catch {}
        if ($d.Integ) {
            $script:LastIntegrityData = $d.Integ
            Render-HardwareIntegrityDashboard -Data $d.Integ
        }
        if ($null -ne $script:DiagPcArch3DCtrl -and (Test-Path "Function:\Update-DiagTramePcArch3DData")) {
            try {
                $null = Update-DiagTramePcArch3DData -Controller $script:DiagPcArch3DCtrl -DiagnosticData $d -IntegrityData $d.Integ -AuditData $script:LastFleetAuditData
                Render-DiagPcArch3DInspector -Node $null
            } catch {}
        }

        # Chronomètre réel dans la barre de statut
        if ($null -ne $d.ScanDurationSec) {
            $durFr = ([double]$d.ScanDurationSec).ToString("0.0").Replace(".", ",")
            $TxtStatusBar.Text = "Scan terminé en $durFr s (4 sondes parallèles — Profil $($d.Profil))."
        }

        # 1. Les 4 tuiles KPI côte à côte (Réseau, Disques, Services, Sécurité)
        $kpiGrid = New-Object System.Windows.Controls.Grid; $kpiGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 18)
        for ($i = 0; $i -lt 4; $i++) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star); [void]$kpiGrid.ColumnDefinitions.Add($c) }

        # Tuile Réseau
        $netSt  = if (-not $d.Net.PingPasserelleOK -or (-not $d.Net.PingInternetOK) -or $d.Net.APIPADetectee) { "ECHEC" } elseif (-not $d.Net.DnsOK) { "ALERTE" } else { "OK" }
        $netVal = if ($netSt -eq "OK") { "En ligne" } elseif (-not $d.Net.DnsOK -and $d.Net.PingInternetOK) { "DNS en échec" } else { "Hors ligne" }
        $netSub = "IP : $($d.Exp.IpPublique)"
        [void]$kpiGrid.Children.Add((New-KpiTile -Titre "Réseau" -StatutLevel $netSt -ValeurPrincipale $netVal -SousDetail $netSub -ColIdx 0))

        # Tuile Disques
        $cPart = $d.Sys.Partitions | Where-Object { $_.Lettre -eq "C:" } | Select-Object -First 1
        $smartBad  = @($d.Sys.DisquesPhysiques | Where-Object { $_.Statut -eq "ECHEC" }).Count -gt 0
        $smartWarn = @($d.Sys.DisquesPhysiques | Where-Object { $_.Statut -eq "ALERTE" }).Count -gt 0
        $dskSt  = if ($smartBad -or ($cPart -and $cPart.Statut -eq "ECHEC")) { "ECHEC" } elseif ($smartWarn -or ($cPart -and $cPart.Statut -eq "ALERTE")) { "ALERTE" } else { "OK" }
        $dskVal = if ($cPart) { "$($cPart.LibreGo) Go libres" } else { "Contrôlé" }
        $dskSub = "C: $(if ($cPart){"$($cPart.PourcentLibre)%"}else{"-"}) • SMART $(if ($smartBad){"Critique"}elseif($smartWarn){"Alerte"}else{"Sain"})"
        [void]$kpiGrid.Children.Add((New-KpiTile -Titre "Disques" -StatutLevel $dskSt -ValeurPrincipale $dskVal -SousDetail $dskSub -ColIdx 1))

        # Tuile Services
        $svcRun = @($d.Svcs | Where-Object { $_.Etat -eq "Running" }).Count
        $svcKo  = @($d.Svcs | Where-Object { $_.Statut -eq "ECHEC" }).Count
        $svcSt  = if ($svcKo -gt 0) { "ECHEC" } elseif ($svcRun -lt $d.Svcs.Count) { "ALERTE" } else { "OK" }
        [void]$kpiGrid.Children.Add((New-KpiTile -Titre "Services" -StatutLevel $svcSt -ValeurPrincipale "$svcRun / $($d.Svcs.Count) actifs" -SousDetail $(if ($svcKo -gt 0) { "$svcKo service(s) critique(s) arrêté(s)" } else { "Services essentiels OK" }) -ColIdx 2))

        # Tuile Sécurité
        $pfOff = @($d.Sec.PareFeu | Where-Object { -not $_.Active }).Count
        $secSt = if ($d.Exp.BsodDumps.Count -gt 0 -or ($d.Cyber -and $d.Cyber.SmbV1Actif)) { "ECHEC" } elseif ($pfOff -gt 0 -or $d.Exp.ProxyActif -or $d.Exp.HostsAnomalies.Count -gt 0 -or ($d.Hw -and $d.Hw.PilotesErreur.Count -gt 0)) { "ALERTE" } else { "OK" }
        $secVal = if ($secSt -eq "OK") { "Protégé" } elseif ($d.Cyber -and $d.Cyber.SmbV1Actif) { "SMBv1 actif" } elseif ($d.Exp.BsodDumps.Count -gt 0) { "$($d.Exp.BsodDumps.Count) BSOD" } else { "À vérifier" }
        $secSub = "Proxy $(if ($d.Exp.ProxyActif){"Actif"}else{"Off"}) • Pilotes KO: $(if ($d.Hw){$d.Hw.PilotesErreur.Count}else{0})"
        [void]$kpiGrid.Children.Add((New-KpiTile -Titre "Sécurité" -StatutLevel $secSt -ValeurPrincipale $secVal -SousDetail $secSub -ColIdx 3))

        [void]$dest.Children.Add($kpiGrid)


        # Mémorise la télémétrie réseau temps réel (carte route par défaut) pour le contexte session et l'IA
        $liveGwOk  = if ($d.PSObject.Properties["LiveTelemetry"] -and $null -ne $d.LiveTelemetry) { [bool]$d.LiveTelemetry.LiveGwOk } else { [bool]$d.Net.PingPasserelleOK }
        $liveDnsOk = if ($d.PSObject.Properties["LiveTelemetry"] -and $null -ne $d.LiveTelemetry) { [bool]$d.LiveTelemetry.LiveDnsOk } else { [bool]$d.Net.DnsOK }
        $activeNic = if ($d.PSObject.Properties["LiveTelemetry"] -and $d.LiveTelemetry.ActiveInterface) { [string]$d.LiveTelemetry.ActiveInterface } else { "Carte par défaut" }
        $activeGw  = if ($d.PSObject.Properties["LiveTelemetry"] -and $d.LiveTelemetry.ActiveGateway) { [string]$d.LiveTelemetry.ActiveGateway } else { [string]$d.Net.PasserelleDetectee }
        $activeDns = if ($d.PSObject.Properties["LiveTelemetry"] -and $d.LiveTelemetry.ActiveDns) { [string]$d.LiveTelemetry.ActiveDns } else { "N/A" }

        $script:LastLiveNetTelemetry = [PSCustomObject]@{
            LiveGwOk        = $liveGwOk
            LiveDnsOk       = $liveDnsOk
            ActiveInterface = $activeNic
            ActiveGateway   = $activeGw
            ActiveDns       = $activeDns
            Profil          = [string]$d.Profil
            UpdatedAt       = (Get-Date -Format "HH:mm:ss")
        }

        # Règle Event ID 1014 : n'élever en CRITIQUE que si le test DNS temps réel échoue aussi (sinon INFO historique)
        $hasEv1014 = $false
        if ($d.Sys -and $d.Sys.Evenements) {
            foreach ($evItem in @($d.Sys.Evenements)) {
                if ([int]$evItem.EventID -eq 1014) {
                    $hasEv1014 = $true
                    if ($liveDnsOk) {
                        $evItem.Statut = "INFO"
                        if ([string]$evItem.Contexte -notmatch 'DNS temps réel OK') {
                            $evItem.Contexte = (([string]$evItem.Contexte).Trim() + " [Historique transitoire — DNS temps réel OK]").Trim()
                        }
                    } else {
                        $evItem.Statut = "CRITIQUE"
                    }
                }
            }
        }

        # 2. Contexte ultra-compact « Anomalies uniquement » (objectif < 600 tokens pour prefill CPU rapide)
        # Filtre les faux positifs : GW/DNS réconciliés avec la télémétrie live, Event 1014 non critique si LiveDnsOk=True
        $verdictFiltered = New-Object System.Collections.Generic.List[object]
        foreach ($vCand in @($d.Verdict)) {
            $vBlob = ("$($vCand.Id) $($vCand.Categorie) $($vCand.Titre) $($vCand.Preuve)")
            # (1) Ignorer les faux positifs GW / APIPA si la passerelle active répond en temps réel
            if ($liveGwOk -and $vBlob -match '(?i)passerelle|gateway|apipa|169\.254') {
                continue
            }
            # (2) Event ID 1014 ou alerte DNS : jamais CRITIQUE si LiveDnsOk = True
            if ($vBlob -match '(?i)\b1014\b|dns') {
                if ($liveDnsOk) {
                    if ($vCand.Gravite -ieq "CRITIQUE" -or $vBlob -match '(?i)\b1014\b') { continue }
                } else {
                    $vCand.Gravite = "CRITIQUE"
                }
            }
            $verdictFiltered.Add($vCand)
        }
        $verdictList = @($verdictFiltered.ToArray())
        $sum = New-Object System.Collections.Generic.List[string]
        $intScoreTxt = if ($d.Integ) { "$($d.Integ.ScoreGlobal)/100 ($($d.Integ.EtatLabel))" } else { "N/A" }
        $sum.Add("POSTE: $($d.Sys.NomPC) ($($d.Profil)) | Intégrité: $intScoreTxt")
        $sum.Add("TELEMETRIE_TEMPS_REEL (VERITE TERRAIN): LiveGwOk=$liveGwOk (Carte=$activeNic, GW=$activeGw) | LiveDnsOk=$liveDnsOk (DNS=$activeDns) | Profil=$($d.Profil)")

        # Services critiques arrêtés (exclut les faux positifs StartType = Manual comme bits, wuauserv, TermService)
        $stoppedSvcs = @($d.Svcs | Where-Object {
            $_.Statut -ne "OK" -and (-not ($_.ModeDemarrage -ieq "Manual" -and $_.Etat -ne "Running"))
        })
        if ($stoppedSvcs.Count -gt 0) {
            $sum.Add("SERVICES_KO ($($stoppedSvcs.Count)): " + (($stoppedSvcs | ForEach-Object { "$($_.Nom) [$($_.Etat)]" }) -join ", "))
        }

        # Périphériques / pilotes KO (nom + code exact)
        $pnpDefList = if ($d.Integ -and $d.Integ.DefautsMateriels.Count -gt 0) {
            @($d.Integ.DefautsMateriels | Select-Object -First 6 | ForEach-Object { "$($_.Nom) [$($_.Libelle)]" })
        } elseif ($d.Hw -and $d.Hw.PilotesErreur.Count -gt 0) {
            @($d.Hw.PilotesErreur | Select-Object -First 6 | ForEach-Object { "$($_.Nom) [Code $($_.CodeErreur)]" })
        } else { @() }
        if ($pnpDefList.Count -gt 0) {
            $sum.Add("PILOTES_KO ($($pnpDefList.Count)): " + ($pnpDefList -join " ; "))
        }

        # Anomalies réseau / qualité / proxy / hosts / cyber / AD uniquement si en défaut
        $netAlerts = New-Object System.Collections.Generic.List[string]
        foreach ($t in $d.Net.Tests) { if ($t.Statut -ne "OK") { $netAlerts.Add("$($t.Nom)=$($t.Detail)") } }
        if ($d.NetQual) {
            if ($d.NetQual.GwStatut -ne "OK" -and $d.NetQual.GwStatut -ne "INFO")   { $netAlerts.Add("GW:$($d.NetQual.GwDetail)") }
            if ($d.NetQual.InetStatut -ne "OK" -and $d.NetQual.InetStatut -ne "INFO"){ $netAlerts.Add("1.1.1.1:$($d.NetQual.InetDetail)") }
            if ($d.NetQual.WifiActive -and $null -ne $d.NetQual.WifiSignalPct -and $d.NetQual.WifiSignalPct -lt 50) { $netAlerts.Add("WiFi:$($d.NetQual.WifiDetailCourt)") }
        }
        if ($d.Exp.ProxyActif) { $netAlerts.Add("ProxyActif=$($d.Exp.ProxyServeur)") }
        if ($d.Exp.HostsAnomalies.Count -gt 0) { $netAlerts.Add("HostsModifie=$($d.Exp.HostsAnomalies.Count)") }
        if ($d.Cyber -and $d.Cyber.SmbV1Actif) { $netAlerts.Add("SMBv1=ACTIF") }
        if ($d.Ad -and $d.Ad.CanalStatut -ne "OK" -and $d.Ad.PartOfDomain) { $netAlerts.Add("AD_Canal=$($d.Ad.CanalSecurise)") }
        if ($netAlerts.Count -gt 0) {
            $sum.Add("RESEAU_SECU_KO: " + ($netAlerts -join " | "))
        }

        # Goulots CPU / RAM / Disque uniquement si > 80 % (ou C: libre < 20 %)
        $goulots = New-Object System.Collections.Generic.List[string]
        if ($null -ne $d.Sys.ChargeCpu -and $d.Sys.ChargeCpu -gt 80) { $goulots.Add("CPU=$($d.Sys.ChargeCpu)%") }
        if ($null -ne $d.Sys.RamPourcentUtil -and $d.Sys.RamPourcentUtil -gt 80) { $goulots.Add("RAM=$($d.Sys.RamPourcentUtil)%") }
        foreach ($p in $d.Sys.Partitions) { if ($p.PourcentLibre -lt 20) { $goulots.Add("Disque $($p.Lettre) libre=$($p.PourcentLibre)% ($($p.LibreGo)Go)") } }
        if ($goulots.Count -gt 0) {
            $sum.Add("GOULOTS_>80%: " + ($goulots -join " | "))
            if ($d.Bottleneck) { $sum.Add("TOPS: CPU=$($d.Bottleneck.TopCpuText) | RAM=$($d.Bottleneck.TopRamText) | IO=$($d.Bottleneck.TopIoText)") }
        }

        # BSOD (Event ID 1001) & Fiabilité réelle
        if ($d.RelBsod -and ($d.RelBsod.BsodEvents.Count -gt 0 -or $d.RelBsod.MinidumpCount -gt 0)) {
            $bsTxt = ($d.RelBsod.BsodEvents | Select-Object -First 3 | ForEach-Object { "ID1001 $($_.Detail)" }) -join "; "
            if (-not $bsTxt) { $bsTxt = "$($d.RelBsod.MinidumpCount) minidump(s)" }
            $sum.Add("BSOD: $bsTxt")
        }

        # Top 5 événements Error/Critical dédupliqués (Event ID + source + code hexa type 0x80073D02)
        $evSeen = @{}
        $evTop5 = New-Object System.Collections.Generic.List[string]
        foreach ($ev in @($d.Sys.Evenements)) {
            $kEv = "$($ev.EventID)|$($ev.Source)"
            if ($evSeen.ContainsKey($kEv)) { continue }
            $evSeen[$kEv] = $true
            $hexTag = ""
            if ($ev.Message -match '(0x[0-9a-fA-F]{6,8})') { $hexTag = " [$($Matches[1].ToUpperInvariant())]" }
            $mClean = ([string]$ev.Message -replace '\s+', ' ').Trim()
            if ($mClean.Length -gt 75) { $mClean = $mClean.Substring(0, 75) + "..." }
            $evTop5.Add("ID $($ev.EventID) ($($ev.Source) x$($ev.Occurrences))${hexTag}: $mClean")
            if ($evTop5.Count -ge 5) { break }
        }
        if ($evTop5.Count -gt 0) {
            $sum.Add("TOP5_ERR: " + ($evTop5 -join " ; "))
        }

        # Verdict moteur interne (titres courts)
        if ($verdictList.Count -gt 0) {
            $sum.Add("VERDICT_LOCAL: " + (($verdictList | Select-Object -First 5 | ForEach-Object { "[$($_.Gravite)] $($_.Titre)" }) -join " ; "))
        }
        if ($sum.Count -le 2) {
            $sum.Add("STATUT: Aucune anomalie critique détectée sur les capteurs.")
        }

        $script:LastDiagnosticSummary = ($sum -join "`n")
        $script:LastDiagnosticPcName  = $d.Sys.NomPC
        try { [void](Get-DiagTrameSessionContextJson) } catch {}

        # 3. Bloc « Synthèse & Actions Recommandées » placé dans la Vue Synthèse (carte neutre sans bordure bleue extérieure)
        $synthHost = if ($script:Ui.ExpressSynthHost) { $script:Ui.ExpressSynthHost } else { $dest }
        $synthHost.Children.Clear()

        # 4. Compteur réel des anomalies (Moteur 75 fiches + services arrêtés, pilotes KO, BSOD, erreurs critiques)
        $extraAnomalies = New-Object System.Collections.Generic.List[object]
        $existingTitles = ($verdictList | ForEach-Object { ([string]$_.Titre + " " + [string]$_.Preuve).ToLowerInvariant() }) -join " "
        if ($stoppedSvcs.Count -gt 0 -and ($existingTitles -notmatch 'service|spooler|wuauserv|bits|dhcp')) {
            $extraAnomalies.Add([PSCustomObject]@{ Gravite = "CRITIQUE"; Titre = "Service(s) critique(s) arrêté(s) ($($stoppedSvcs.Count))"; Detail = (($stoppedSvcs | ForEach-Object { "$($_.Nom) ($($_.Etat))" }) -join ", ") })
        }
        if ($pnpDefList.Count -gt 0 -and ($existingTitles -notmatch 'pilote|pnp|périphérique')) {
            $extraAnomalies.Add([PSCustomObject]@{ Gravite = "ALERTE"; Titre = "Périphérique(s) / Pilote(s) en erreur ($($pnpDefList.Count))"; Detail = ($pnpDefList -join " ; ") })
        }
        if ($d.RelBsod -and ($d.RelBsod.BsodEvents.Count -gt 0 -or $d.RelBsod.MinidumpCount -gt 0) -and ($existingTitles -notmatch 'bsod|bugcheck|minidump')) {
            $extraAnomalies.Add([PSCustomObject]@{ Gravite = "CRITIQUE"; Titre = "Écran bleu (BSOD / BugCheck) détecté"; Detail = $d.RelBsod.ResumeCourt })
        }
        if ($d.NetQual -and ($d.NetQual.GwStatut -eq "ALERTE" -or $d.NetQual.InetStatut -eq "ALERTE")) {
            $extraAnomalies.Add([PSCustomObject]@{ Gravite = "ALERTE"; Titre = "Dégradation qualité réseau (Perte de paquets / Jitter)"; Detail = "Passerelle: $($d.NetQual.GwDetail) | 1.1.1.1: $($d.NetQual.InetDetail)" })
        }
        if ($hasEv1014 -and (-not $liveDnsOk) -and ($existingTitles -notmatch '1014|dns')) {
            $extraAnomalies.Add([PSCustomObject]@{ Gravite = "CRITIQUE"; Titre = "Échec DNS confirmé (Event ID 1014 + DNS temps réel KO)"; Detail = "Résolution DNS en échec sur $activeNic (DNS: $activeDns) avec événement système 1014." })
        }
        if ($evTop5.Count -gt 0 -and $verdictList.Count -eq 0 -and $extraAnomalies.Count -eq 0) {
            $non1014OrDnsFail = @($d.Sys.Evenements | Where-Object { ([int]$_.EventID -ne 1014) -or (-not $liveDnsOk) })
            if ($non1014OrDnsFail.Count -gt 0) {
                $extraAnomalies.Add([PSCustomObject]@{ Gravite = "ALERTE"; Titre = "Erreurs système/applicatives récentes ($($non1014OrDnsFail.Count) type(s))"; Detail = ($evTop5 | Select-Object -First 3) -join " | " })
            }
        }
        $totalPointsReleves = $verdictList.Count + $extraAnomalies.Count

        # Contenu de scan injecté directement dans la carte unifiée « Synthèse & Actions Recommandées » (sans double encadré)
        $isMergedHost = ($null -ne $script:Ui.ExpressSynthHost -and [object]::ReferenceEquals($synthHost, $script:Ui.ExpressSynthHost))
        $spIaS = New-Object System.Windows.Controls.StackPanel
        if ($isMergedHost) {
            $sepSynth = New-Object System.Windows.Controls.Border
            $sepSynth.Height = 1
            $sepSynth.Margin = New-Object System.Windows.Thickness(0, 6, 0, 10)
            $sepSynth.Opacity = 0.6
            $sepSynth.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "BorderBrush")
            [void]$spIaS.Children.Add($sepSynth)
        }
        $hdrIaS = New-Object System.Windows.Controls.Grid; $hdrIaS.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
        $hiC0 = New-Object System.Windows.Controls.ColumnDefinition; $hiC0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $hiC1 = New-Object System.Windows.Controls.ColumnDefinition; $hiC1.Width = [System.Windows.GridLength]::Auto
        [void]$hdrIaS.ColumnDefinitions.Add($hiC0); [void]$hdrIaS.ColumnDefinitions.Add($hiC1)

        $spIaSTitle = New-Object System.Windows.Controls.StackPanel; $spIaSTitle.VerticalAlignment = "Center"; $spIaSTitle.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
        if (-not $isMergedHost) {
            [void]$spIaSTitle.Children.Add((New-AppleText -Text "Synthèse & Actions Recommandées" -Size 15 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
        }
        $verdictOneLine = if ($totalPointsReleves -eq 0) {
            "✓ Poste $($d.Sys.NomPC) sain — aucune anomalie critique relevée sur les 4 sondes."
        } else {
            "$totalPointsReleves point(s) relevé(s) sur $($d.Sys.NomPC) — services actifs : $svcRun/$($d.Svcs.Count) • pilotes KO : $($pnpDefList.Count)."
        }
        $verdictOneColor = if ($totalPointsReleves -eq 0) { "GreenBrush" } else { "TextSecondaryBrush" }
        $lblVerdictOne = New-AppleText -Text $verdictOneLine -Size 12 -ColorKey $verdictOneColor -Margin "0,2,0,0"
        $script:Ui.TxtSynthSubtitle = $lblVerdictOne
        [void]$spIaSTitle.Children.Add($lblVerdictOne)
        [System.Windows.Controls.Grid]::SetColumn($spIaSTitle, 0); [void]$hdrIaS.Children.Add($spIaSTitle)

        $spIaBtns = New-Object System.Windows.Controls.StackPanel
        $spIaBtns.Orientation = "Horizontal"; $spIaBtns.HorizontalAlignment = "Right"; $spIaBtns.VerticalAlignment = "Center"

        $btnClearSynth = New-Object System.Windows.Controls.Button
        $btnClearSynth.Name    = "BtnClearSynth"
        $btnClearSynth.Content = "Vider"
        $btnClearSynth.Style   = $Window.FindResource("FlatToolbarButtonStyle")
        $btnClearSynth.FontSize = 11.5; $btnClearSynth.Padding = New-Object System.Windows.Thickness(9, 5, 9, 5)
        $btnClearSynth.Margin  = New-Object System.Windows.Thickness(0, 0, 6, 0)
        $btnClearSynth.ToolTip = "Efface les alertes locales et les cartes affichées"
        $script:Ui.BtnClearSynth = $btnClearSynth
        [void]$spIaBtns.Children.Add($btnClearSynth)

        $btnPurgeLogs = New-Object System.Windows.Controls.Button
        $btnPurgeLogs.Name    = "BtnPurgeLogs"
        $btnPurgeLogs.Content = "Purger logs"
        $btnPurgeLogs.Style   = $Window.FindResource("FlatToolbarButtonStyle")
        $btnPurgeLogs.FontSize = 11.5; $btnPurgeLogs.Padding = New-Object System.Windows.Thickness(9, 5, 9, 5)
        $btnPurgeLogs.Margin  = New-Object System.Windows.Thickness(0, 0, 8, 0)
        $btnPurgeLogs.ToolTip = "Vide les journaux System & Application et archive les minidumps (.dmp)"
        $script:Ui.BtnPurgeLogs = $btnPurgeLogs
        [void]$spIaBtns.Children.Add($btnPurgeLogs)

        $btnGenIa = New-Object System.Windows.Controls.Button
        $btnGenIa.Name    = "BtnGenIaSynth"
        $btnGenIa.Content = "Approfondir"
        $btnGenIa.Style   = $Window.FindResource("SecondaryButtonStyle")
        $btnGenIa.FontSize = 12; $btnGenIa.Padding = New-Object System.Windows.Thickness(12, 6, 12, 6)
        $btnGenIa.VerticalAlignment = "Center"
        $script:Ui.BtnGenIaSynth = $btnGenIa
        [void]$spIaBtns.Children.Add($btnGenIa)

        [System.Windows.Controls.Grid]::SetColumn($spIaBtns, 1); [void]$hdrIaS.Children.Add($spIaBtns)
        [void]$spIaS.Children.Add($hdrIaS)

        # Alertes locales propres : lignes compactes à fond subtil, pastille de gravité à gauche et bouton discret Détails à droite
        $script:Ui.LastLocalAlertRows = New-Object System.Collections.Generic.List[object]
        $spCompactList = New-Object System.Windows.Controls.StackPanel
        $spCompactList.Name   = "LocalAlertsContainer"
        $spCompactList.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
        $spCompactList.Visibility = if ($totalPointsReleves -gt 0) { "Visible" } else { "Collapsed" }
        $script:Ui.LocalAlertsContainer = $spCompactList

        if ($totalPointsReleves -gt 0) {
            $localItems = New-Object System.Collections.Generic.List[object]
            foreach ($exItem in $extraAnomalies) {
                $localItems.Add([PSCustomObject]@{ Gravite = [string]$exItem.Gravite; Titre = [string]$exItem.Titre })
            }
            foreach ($vItem in ($verdictList | Select-Object -First 5)) {
                $localItems.Add([PSCustomObject]@{ Gravite = [string]$vItem.Gravite; Titre = [string]$vItem.Titre })
            }
            foreach ($lItem in $localItems) {
                $rowBox = New-Object System.Windows.Controls.Border
                $rowBox.Name = "LocalAlertRow"
                $rowBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, "AiStreamBannerBgBrush")
                $rowBox.BorderThickness = New-Object System.Windows.Thickness(0)
                $rowBox.CornerRadius    = New-Object System.Windows.CornerRadius(8)
                $rowBox.Padding         = New-Object System.Windows.Thickness(10, 7, 10, 7)
                $rowBox.Margin          = New-Object System.Windows.Thickness(0, 0, 0, 6)

                $rowGrid = New-Object System.Windows.Controls.Grid
                $rc0 = New-Object System.Windows.Controls.ColumnDefinition; $rc0.Width = [System.Windows.GridLength]::Auto
                $rc1 = New-Object System.Windows.Controls.ColumnDefinition; $rc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
                $rc2 = New-Object System.Windows.Controls.ColumnDefinition; $rc2.Width = [System.Windows.GridLength]::Auto
                [void]$rowGrid.ColumnDefinitions.Add($rc0); [void]$rowGrid.ColumnDefinitions.Add($rc1); [void]$rowGrid.ColumnDefinitions.Add($rc2)

                $gBadge = New-UiBadge -Text $lItem.Gravite -Level $lItem.Gravite
                $gBadge.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
                [System.Windows.Controls.Grid]::SetColumn($gBadge, 0); [void]$rowGrid.Children.Add($gBadge)

                $tAlert = New-AppleText -Text $lItem.Titre -Size 12 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"
                $tAlert.VerticalAlignment = "Center"
                [System.Windows.Controls.Grid]::SetColumn($tAlert, 1); [void]$rowGrid.Children.Add($tAlert)

                $btnRowDet = New-Object System.Windows.Controls.Button
                $btnRowDet.Content  = "Détails"
                $btnRowDet.Style    = $Window.FindResource("FlatToolbarButtonStyle")
                $btnRowDet.FontSize = 11.5
                $btnRowDet.Padding  = New-Object System.Windows.Thickness(8, 3, 8, 3)
                $btnRowDet.Margin   = New-Object System.Windows.Thickness(10, 0, 0, 0)
                $btnRowDet.VerticalAlignment = "Center"
                $btnRowDet.Add_Click({ Set-DiagViewMode -Mode "Details" })
                [System.Windows.Controls.Grid]::SetColumn($btnRowDet, 2); [void]$rowGrid.Children.Add($btnRowDet)

                $rowBox.Child = $rowGrid
                [void]$spCompactList.Children.Add($rowBox)
                $script:Ui.LastLocalAlertRows.Add([PSCustomObject]@{ Border = $rowBox; DetailsButton = $btnRowDet; Title = $lItem.Titre; Gravite = $lItem.Gravite })
            }
        }
        [void]$spIaS.Children.Add($spCompactList)

        $script:Ui.ExpressIaPanel = New-Object System.Windows.Controls.StackPanel
        [void]$spIaS.Children.Add($script:Ui.ExpressIaPanel)
        if ($isMergedHost) {
            [void]$synthHost.Children.Add($spIaS)
        } else {
            $cardIaSynth = New-UiCard -Margin "0,0,0,14"
            $cardIaSynth.Child = $spIaS
            [void]$synthHost.Children.Add($cardIaSynth)
        }

        # Découplage strict v9.1.1 : la synthèse IA n'est plus lancée automatiquement en fin de scan (bouton « Synthèse IA » à la demande)

        # Action Vider : efface alertes locales, cache IA et cartes IA affichées
        $btnClearSynth.Add_Click({
            if ($null -ne $script:AiStreamState) { Stop-AiStreaming }
            $script:CachedExpressIaJson   = $null
            $script:CachedExpressIaScanId = ""
            if ($script:Ui.LocalAlertsContainer) {
                $script:Ui.LocalAlertsContainer.Children.Clear()
                $script:Ui.LocalAlertsContainer.Visibility = "Collapsed"
            }
            if ($script:Ui.LastLocalAlertRows) { $script:Ui.LastLocalAlertRows.Clear() }
            if ($script:Ui.ExpressIaPanel)     { $script:Ui.ExpressIaPanel.Children.Clear() }
            if ($script:Ui.LastAiAccordions)   { $script:Ui.LastAiAccordions.Clear() }
            if ($script:Ui.TxtSynthSubtitle) {
                $script:Ui.TxtSynthSubtitle.Text = "Synthèse vidée — relancez un diagnostic ou une résolution IA."
                $script:Ui.TxtSynthSubtitle.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, "TextSecondaryBrush")
            }
            $TxtStatusBar.Text = "Synthèse vidée (alertes locales, cache IA et cartes effacées)."
        })

        # Action Purger logs : confirmation + wevtutil cl System/Application + archivage .dmp Minidump + vidage affichage
        $btnPurgeLogs.Add_Click({
            $msgPurge = "Confirmez-vous la purge des journaux Windows et l'archivage des minidumps ?`n`n• Journaux vidés : wevtutil cl System et wevtutil cl Application`n• Minidumps : déplacement des .dmp de C:\Windows\Minidump vers C:\Windows\Minidump\Archive`n`nSeules les nouvelles erreurs apparues après cette purge remonteront au prochain scan."
            if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                if ([System.Windows.MessageBox]::Show($msgPurge, "Purger les journaux & minidumps — $script:AppNom", "YesNo", "Warning") -ne "Yes") { return }
            }
            if ($null -ne $script:AiStreamState) { Stop-AiStreaming }
            if ($script:Ui.BtnPurgeLogs) { $script:Ui.BtnPurgeLogs.IsEnabled = $false }

            Start-AsyncTask -StatusMessage "Purge des journaux System/Application et archivage des minidumps..." -WorkBlock {
                $sysOk = $false; $appOk = $false; $moved = 0; $errs = New-Object System.Collections.Generic.List[string]
                try {
                    $o1 = & wevtutil.exe cl System 2>&1
                    if ($LASTEXITCODE -eq 0) { $sysOk = $true } else { $errs.Add("wevtutil System : $(($o1 | Out-String).Trim())") }
                } catch { $errs.Add("wevtutil System : $($_.Exception.Message)") }
                try {
                    $o2 = & wevtutil.exe cl Application 2>&1
                    if ($LASTEXITCODE -eq 0) { $appOk = $true } else { $errs.Add("wevtutil Application : $(($o2 | Out-String).Trim())") }
                } catch { $errs.Add("wevtutil Application : $($_.Exception.Message)") }
                try {
                    $dumpDir = "C:\Windows\Minidump"
                    if (Test-Path $dumpDir -ErrorAction SilentlyContinue) {
                        $dmps = @(Get-ChildItem -Path $dumpDir -Filter "*.dmp" -File -ErrorAction SilentlyContinue)
                        if ($dmps.Count -gt 0) {
                            $archDir = Join-Path $dumpDir "Archive"
                            if (-not (Test-Path $archDir)) { New-Item -Path $archDir -ItemType Directory -Force -ErrorAction Stop | Out-Null }
                            foreach ($f in $dmps) {
                                try {
                                    Move-Item -LiteralPath $f.FullName -Destination (Join-Path $archDir $f.Name) -Force -ErrorAction Stop
                                    $moved++
                                } catch { $errs.Add("Minidump $($f.Name) : $($_.Exception.Message)") }
                            }
                        }
                    }
                } catch { $errs.Add("Minidump : $($_.Exception.Message)") }

                return [PSCustomObject]@{
                    SysCleared = $sysOk
                    AppCleared = $appOk
                    MovedDumps = $moved
                    Errors     = @($errs)
                }
            } -OnComplete {
                param($res)
                $r = $res | Select-Object -First 1
                $script:CachedExpressIaJson   = $null
                $script:CachedExpressIaScanId = ""
                if ($script:Ui.LocalAlertsContainer) {
                    $script:Ui.LocalAlertsContainer.Children.Clear()
                    $script:Ui.LocalAlertsContainer.Visibility = "Collapsed"
                }
                if ($script:Ui.LastLocalAlertRows) { $script:Ui.LastLocalAlertRows.Clear() }
                if ($script:Ui.ExpressIaPanel)     { $script:Ui.ExpressIaPanel.Children.Clear() }
                if ($script:Ui.LastAiAccordions)   { $script:Ui.LastAiAccordions.Clear() }

                $summaryMsg = if ($r.SysCleared -and $r.AppCleared) {
                    "✓ Journaux System/Application purgés • $($r.MovedDumps) minidump(s) archivé(s) — seules les nouvelles erreurs remonteront au prochain scan."
                } else {
                    "⚠ Purge partielle (droits administrateur requis pour wevtutil) • $($r.MovedDumps) minidump(s) archivé(s) — liste vidée."
                }
                if ($script:Ui.TxtSynthSubtitle) {
                    $script:Ui.TxtSynthSubtitle.Text = $summaryMsg
                    $script:Ui.TxtSynthSubtitle.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($r.SysCleared -and $r.AppCleared) { "GreenBrush" } else { "OrangeBrush" }))
                }
                $TxtStatusBar.Text = $summaryMsg
                if (-not $env:TROUSSE_GUI_NO_MSGBOX) {
                    $detailPop = $summaryMsg
                    if ($r.Errors.Count -gt 0) { $detailPop += "`n`nDétails :`n• " + ($r.Errors -join "`n• ") }
                    [System.Windows.MessageBox]::Show($detailPop, "Purger logs — $script:AppNom", "OK", $(if ($r.SysCleared -and $r.AppCleared) { "Information" } else { "Warning" })) | Out-Null
                }
            } -OnFinally {
                if ($script:Ui.BtnPurgeLogs) { $script:Ui.BtnPurgeLogs.IsEnabled = $true }
            }
        })

        $runExpressIaJson = {
            $pcNom = if ($script:LastDiagnosticPcName) { $script:LastDiagnosticPcName } else { $env:COMPUTERNAME }
            Invoke-DiagnosticAiJsonAnalysis -TargetPanel $script:Ui.ExpressIaPanel -Title "Résolution IA (Mini-RAG Top 3) — $pcNom"
        }
        $btnGenIa.Tag = $runExpressIaJson
        $btnGenIa.Add_Click({ param($s,$e) & $s.Tag })

        # Contenu détaillé dans l'onglet « Détails techniques » ($dest = $script:Ui.ExpressResults)
        [void]$dest.Children.Add((New-AppleText -Text "Diagnostic détaillé ($totalPointsReleves point(s) relevé(s) — Base 75 fiches)" -Size 16 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,2,0,12"))

        if ($totalPointsReleves -eq 0) {
            $okCard = New-UiCard -BorderKey "GreenBrush"
            $okCard.Child = New-AppleText -Text "✓ Tout est conforme : aucune panne, aucun service arrêté ni défaut matériel détecté." -Size 13.5 -Weight "SemiBold" -ColorKey "GreenBrush"
            [void]$dest.Children.Add($okCard)
        } else {
            foreach ($exA in $extraAnomalies) {
                $bKeyEx = if ($exA.Gravite -eq "CRITIQUE") { "RedBrush" } else { "OrangeBrush" }
                $cEx = New-UiCard -BorderKey $bKeyEx -Margin "0,0,0,10"
                $spEx = New-Object System.Windows.Controls.StackPanel
                $rowEx = New-Object System.Windows.Controls.StackPanel; $rowEx.Orientation = "Horizontal"; $rowEx.Margin = New-Object System.Windows.Thickness(0, 0, 0, 5)
                [void]$rowEx.Children.Add((New-UiBadge -Text $exA.Gravite -Level $exA.Gravite))
                [void]$rowEx.Children.Add((New-AppleText -Text "   $($exA.Titre)" -Size 13.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
                [void]$spEx.Children.Add($rowEx)
                [void]$spEx.Children.Add((New-AppleText -Text $exA.Detail -Size 12 -ColorKey "TextSecondaryBrush"))
                $cEx.Child = $spEx
                [void]$dest.Children.Add($cEx)
            }
            foreach ($v in $verdictList) {
                $bKey = switch ($v.Gravite) { "CRITIQUE" { "RedBrush" } "ALERTE" { "OrangeBrush" } default { "BorderBrush" } }
                $cPanne = New-UiCard -BorderKey $bKey
                $spP = New-Object System.Windows.Controls.StackPanel

                $topRow = New-Object System.Windows.Controls.Grid; $topRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
                $leftRow = New-Object System.Windows.Controls.StackPanel; $leftRow.Orientation = "Horizontal"; $leftRow.VerticalAlignment = "Center"
                [void]$leftRow.Children.Add((New-UiBadge -Text $v.Gravite -Level $v.Gravite))
                [void]$leftRow.Children.Add((New-AppleText -Text "   $($v.Titre)" -Size 14 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
                [void]$topRow.Children.Add($leftRow)

                $rightBtns = New-Object System.Windows.Controls.StackPanel; $rightBtns.Orientation = "Horizontal"; $rightBtns.HorizontalAlignment = "Right"; $rightBtns.VerticalAlignment = "Center"
                $pnlIaCard = New-Object System.Windows.Controls.StackPanel; $pnlIaCard.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)

                $btnIaPanne = New-Object System.Windows.Controls.Button
                $btnIaPanne.Content = "Expliquer / Résoudre (IA)"; $btnIaPanne.Style = $Window.FindResource("CopySmallButtonStyle"); $btnIaPanne.Margin = New-Object System.Windows.Thickness(0, 0, 8, 0)
                $btnIaPanne.Tag = [PSCustomObject]@{
                    Panel  = $pnlIaCard
                    Title  = "Résolution ciblée — $($v.Titre)"
                    Prompt = "Explique précisément cette panne détectée sur le poste $($d.Sys.NomPC) et donne la procédure de résolution pas à pas avec les commandes exactes à copier :`n- Panne : [$($v.Gravite)] $($v.Titre)`n- Constat : $($v.Preuve)`n- Commande connue : $($v.CommandeCle)`n`nContexte système :`n$($script:LastDiagnosticSummary)"
                }
                $btnIaPanne.Add_Click({ param($s,$e) $ctx = $s.Tag; Invoke-AiCopilotRequest -UserPrompt $ctx.Prompt -TargetPanel $ctx.Panel -Title $ctx.Title })
                [void]$rightBtns.Children.Add($btnIaPanne)

                if ($v.ActionAuto) {
                    $btnFix = New-Object System.Windows.Controls.Button; $btnFix.Content = "Réparer"; $btnFix.Style = $Window.FindResource("PrimaryButtonStyle"); $btnFix.Padding = New-Object System.Windows.Thickness(14, 5, 14, 5); $btnFix.FontSize = 12; $btnFix.Tag = $v.ActionAuto
                    $btnFix.Add_Click({ param($s,$e) Invoke-GuiRepairAction -ActionCode $s.Tag -LabelAffichage "Réparation $($s.Tag)" })
                    [void]$rightBtns.Children.Add($btnFix)
                }
                [void]$topRow.Children.Add($rightBtns)
                [void]$spP.Children.Add($topRow)

                [void]$spP.Children.Add((New-AppleText -Text "Constat : $($v.Preuve)" -Size 12.5 -Weight "SemiBold" -ColorKey "OrangeBrush" -Margin "0,0,0,4"))
                [void]$spP.Children.Add((New-AppleText -Text $v.ExplicationSimple -Size 12.5 -ColorKey "TextSecondaryBrush" -Margin "0,0,0,6"))
                [void]$spP.Children.Add((New-AppleText -Text "Solution : $($v.Solution)" -Size 12.5 -Weight "SemiBold" -ColorKey "GreenBrush" -Margin "0,0,0,4"))
                [void]$spP.Children.Add((New-AppleText -Text "Commande : $($v.CommandeCle)" -Size 11.5 -ColorKey "AccentBrush" -Mono))
                [void]$spP.Children.Add($pnlIaCard)

                $cPanne.Child = $spP; [void]$dest.Children.Add($cPanne)
            }
        }

        # 5. Carte Journaux d'Événements Windows récents (Error / Critical) avec « Expliquer / Résoudre (IA) »
        if ($d.Sys.Evenements -and $d.Sys.Evenements.Count -gt 0) {
            $cardEvt = New-UiCard
            $spEvt = New-Object System.Windows.Controls.StackPanel
            [void]$spEvt.Children.Add((New-AppleText -Text "Événements Windows récents (Error / Critical — $($d.Sys.Evenements.Count) relevé(s))" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,10"))
            foreach ($ev in ($d.Sys.Evenements | Select-Object -First 15)) {
                $evBox = New-UiCard -Subtle -Margin "0,0,0,8"
                $evBox.Padding = New-Object System.Windows.Thickness(12, 10, 12, 10)
                $spEvItem = New-Object System.Windows.Controls.StackPanel
                $evRow = New-Object System.Windows.Controls.Grid; $evRow.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
                $evLeft = New-Object System.Windows.Controls.StackPanel; $evLeft.Orientation = "Horizontal"; $evLeft.VerticalAlignment = "Center"
                [void]$evLeft.Children.Add((New-UiBadge -Text "ID $($ev.EventID)" -Level $ev.Statut))
                [void]$evLeft.Children.Add((New-AppleText -Text "  [$($ev.Journal)] $($ev.Source) (x$($ev.Occurrences)) • $($ev.Date)" -Size 12.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush"))
                [void]$evRow.Children.Add($evLeft)

                $pnlIaEvt = New-Object System.Windows.Controls.StackPanel; $pnlIaEvt.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0)
                $btnIaEvt = New-Object System.Windows.Controls.Button
                $btnIaEvt.Content = "Expliquer / Résoudre (IA)"; $btnIaEvt.Style = $Window.FindResource("CopySmallButtonStyle"); $btnIaEvt.HorizontalAlignment = "Right"
                $btnIaEvt.Tag = [PSCustomObject]@{
                    Panel  = $pnlIaEvt
                    Title  = "Analyse Événement Windows ID $($ev.EventID) ($($ev.Source))"
                    Prompt = "Explique cet événement Windows relevé sur $($d.Sys.NomPC), indique s'il est bénin ou critique, sa cause probable et les commandes exactes de vérification/résolution :`n- Journal : $($ev.Journal) | Niveau : $($ev.Niveau)`n- Source : $($ev.Source) | EventID : $($ev.EventID) | Occurrences : $($ev.Occurrences)`n- Message : $($ev.Message)`n- Contexte : $($ev.Contexte)`n`nContexte poste :`n$($script:LastDiagnosticSummary)"
                }
                $btnIaEvt.Add_Click({ param($s,$e) $ctx = $s.Tag; Invoke-AiCopilotRequest -UserPrompt $ctx.Prompt -TargetPanel $ctx.Panel -Title $ctx.Title })
                [void]$evRow.Children.Add($btnIaEvt)
                [void]$spEvItem.Children.Add($evRow)
                [void]$spEvItem.Children.Add((New-AppleText -Text $ev.Message -Size 11.5 -ColorKey "TextSecondaryBrush"))
                if ($ev.Contexte) { [void]$spEvItem.Children.Add((New-AppleText -Text $ev.Contexte -Size 11 -ColorKey "AccentBrush" -Margin "0,2,0,0")) }
                [void]$spEvItem.Children.Add($pnlIaEvt)
                $evBox.Child = $spEvItem
                [void]$spEvt.Children.Add($evBox)
            }
            $cardEvt.Child = $spEvt
            [void]$dest.Children.Add($cardEvt)
        }

        # 6. Carte récapitulative technique complète (+ AD/Entreprise & Matériel/Batterie)
        $cardDetail = New-UiCard
        $spDet = New-Object System.Windows.Controls.StackPanel
        [void]$spDet.Children.Add((New-AppleText -Text "Relevé technique complet — $($d.Sys.NomPC) (Profil $($d.Profil))" -Size 14.5 -Weight "SemiBold" -ColorKey "TextPrimaryBrush" -Margin "0,0,0,12"))
        foreach ($t in $d.Net.Tests) { Add-StatusRow -ParentPanel $spDet -Label $t.Nom -Statut $t.Statut -Detail $t.Detail }
        if ($d.NetQual) {
            Add-StatusRow -ParentPanel $spDet -Label "Qualité Passerelle (Jitter/Perte)" -Statut $d.NetQual.GwStatut -Detail $d.NetQual.GwDetail
            Add-StatusRow -ParentPanel $spDet -Label "Qualité Internet 1.1.1.1" -Statut $d.NetQual.InetStatut -Detail $d.NetQual.InetDetail
            if ($d.NetQual.WifiActive) {
                $wSt = if ($null -ne $d.NetQual.WifiSignalPct -and $d.NetQual.WifiSignalPct -lt 50) { "ALERTE" } else { "OK" }
                Add-StatusRow -ParentPanel $spDet -Label "Wi-Fi (Signal / Bande / Débit)" -Statut $wSt -Detail $d.NetQual.WifiDetailCourt
            }
        } elseif ($d.Exp.WifiConnecte) {
            Add-StatusRow -ParentPanel $spDet -Label "Wi-Fi ($($d.Exp.WifiSsid))" -Statut $(if ($d.Exp.WifiSignalPct -lt 50) { "ALERTE" } else { "OK" }) -Detail "$($d.Exp.WifiSignalPct) %"
        }
        Add-StatusRow -ParentPanel $spDet -Label "Proxy Windows" -Statut $(if ($d.Exp.ProxyActif) { "ALERTE" } else { "OK" }) -Detail $(if ($d.Exp.ProxyActif) { "Actif ($($d.Exp.ProxyServeur))" } else { "Accès direct" })
        Add-StatusRow -ParentPanel $spDet -Label "Fichier hosts" -Statut $(if ($d.Exp.HostsAnomalies.Count -gt 0) { "ALERTE" } else { "OK" }) -Detail $(if ($d.Exp.HostsAnomalies.Count -gt 0) { "$($d.Exp.HostsAnomalies.Count) redirection(s)" } else { "Propre" })
        Add-StatusRow -ParentPanel $spDet -Label "Mémoire RAM" -Statut $d.Sys.RamStatut -Detail "$($d.Sys.RamUtiliseeGo) / $($d.Sys.RamTotaleGo) Go ($($d.Sys.RamPourcentUtil)%)"
        if ($d.RelBsod) {
            Add-StatusRow -ParentPanel $spDet -Label "Fiabilité (14j) & BSOD (1001)" -Statut $d.RelBsod.Statut -Detail $d.RelBsod.ResumeCourt
        }
        if ($d.Bottleneck) {
            Add-StatusRow -ParentPanel $spDet -Label "Programmes au démarrage" -Statut $d.Bottleneck.Statut -Detail "$($d.Bottleneck.StartupCount) entrée(s) Win32_StartupCommand"
            Add-StatusRow -ParentPanel $spDet -Label "Goulots CPU / RAM / I/O" -Statut "INFO" -Detail "CPU : $($d.Bottleneck.TopCpuText) | RAM : $($d.Bottleneck.TopRamText) | I/O : $($d.Bottleneck.TopIoText)"
        }
        foreach ($p in $d.Sys.Partitions) { Add-StatusRow -ParentPanel $spDet -Label "Disque $($p.Lettre) ($($p.NomVolume))" -Statut $p.Statut -Detail "$($p.LibreGo) / $($p.TotalGo) Go libres ($($p.PourcentLibre)%)" }
        if ($d.Hw) {
            if ($d.Hw.BatteriePresente) {
                $batSt = if ($null -ne $d.Hw.BatterieUsurePct -and $d.Hw.BatterieUsurePct -ge 35) { "ALERTE" } else { "OK" }
                Add-StatusRow -ParentPanel $spDet -Label "Batterie portable" -Statut $batSt -Detail "Charge : $($d.Hw.BatteriePct)% • Usure : $(if ($null -ne $d.Hw.BatterieUsurePct){"$($d.Hw.BatterieUsurePct)%"}else{'N/A'})"
            }
            Add-StatusRow -ParentPanel $spDet -Label "Pilotes Windows (PnP)" -Statut $(if ($d.Hw.PilotesErreur.Count -gt 0) { "ALERTE" } else { "OK" }) -Detail $(if ($d.Hw.PilotesErreur.Count -gt 0) { "$($d.Hw.PilotesErreur.Count) périphérique(s) en erreur" } else { "Tous les pilotes sont sains" })
        }
        if ($d.Cyber) {
            Add-StatusRow -ParentPanel $spDet -Label "Protocole SMBv1" -Statut $d.Cyber.SmbV1Statut -Detail $d.Cyber.SmbV1Detail
        }
        if ($d.Ad) {
            Add-StatusRow -ParentPanel $spDet -Label "Domaine Active Directory" -Statut $(if ($d.Ad.PartOfDomain) { "OK" } else { "INFO" }) -Detail $(if ($d.Ad.PartOfDomain) { $d.Ad.Domaine } else { "Hors domaine (Workgroup)" })
            Add-StatusRow -ParentPanel $spDet -Label "Canal sécurisé AD" -Statut $d.Ad.CanalStatut -Detail $d.Ad.CanalSecurise
        }
        $cardDetail.Child = $spDet; [void]$dest.Children.Add($cardDetail)

        # Découplage strict v9.1.1 : synthèse locale déterministe immédiate, étape 4/4 au vert (arrêt chrono), IA uniquement à la demande
        $script:DiagScanCompletedOk = $true
        $script:PendingForceIa      = $false
        Update-DiagLiveStepper -Completed -StatusText "✓ Diagnostic terminé ($totalPointsReleves point(s) relevé(s)) — synthèse locale prête"
        if ($null -ne $TxtStatusBar) {
            $TxtStatusBar.Text = "Analyse terminée — Prêt ($totalPointsReleves point(s) relevé(s))."
        }
    } -OnFinally {
        $script:DiagnosticRunning = $false
        if ($script:Ui.BtnRunDiagnosticIa) { $script:Ui.BtnRunDiagnosticIa.IsEnabled = $true }
        if ((-not $script:DiagScanCompletedOk) -and $script:DiagLiveRunning) {
            Update-DiagLiveStepper -Error -StatusText "⚠ Diagnostic interrompu ou en erreur"
        }
        if ($null -ne $TxtStatusBar -and $TxtStatusBar.Text -eq "Analyse en cours...") {
            $TxtStatusBar.Text = "Prêt"
        }
    }
}
