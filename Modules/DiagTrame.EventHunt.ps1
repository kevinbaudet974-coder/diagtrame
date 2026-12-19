# ==============================================================================
# DIAGTRAME ENTERPRISE — Mini-Moteur de Chasse Sigma sur .evtx (v9.9)
# Fichier : Modules\DiagTrame.EventHunt.ps1
# Architecture : 0 dependance WPF, lecture seule Get-WinEvent (-FilterHashtable),
#                compatible mode Standard (asInvoker) + mode hors-ligne (.evtx).
# ==============================================================================

$script:DiagTrameSigmaRulesCache = $null

function Resolve-DiagTrameSigmaRulesPath {
    param([string]$RulesPath = "")
    if (-not [string]::IsNullOrWhiteSpace($RulesPath) -and (Test-Path -LiteralPath $RulesPath -PathType Leaf)) {
        return $RulesPath
    }
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($script:CoreDir) {
        $candidates.Add((Join-Path -Path (Join-Path -Path $script:CoreDir -ChildPath "Data") -ChildPath "sigma-rules-light.json"))
    }
    if ($script:SourcesDir) {
        $candidates.Add((Join-Path -Path (Join-Path -Path $script:SourcesDir -ChildPath "Data") -ChildPath "sigma-rules-light.json"))
    }
    if ($PSScriptRoot) {
        $srcParent = Split-Path -Parent $PSScriptRoot
        $candidates.Add((Join-Path -Path (Join-Path -Path (Join-Path -Path $srcParent -ChildPath "Core") -ChildPath "Data") -ChildPath "sigma-rules-light.json"))
        $candidates.Add((Join-Path -Path (Join-Path -Path $srcParent -ChildPath "Data") -ChildPath "sigma-rules-light.json"))
    }
    foreach ($c in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($c) -and (Test-Path -LiteralPath $c -PathType Leaf)) {
            return $c
        }
    }
    return ""
}

function Get-DiagTrameSigmaRules {
    [CmdletBinding()]
    param(
        [string]$RulesPath = "",
        [switch]$ForceReload
    )

    if ((-not $ForceReload) -and [string]::IsNullOrWhiteSpace($RulesPath) -and ($null -ne $script:DiagTrameSigmaRulesCache)) {
        return $script:DiagTrameSigmaRulesCache
    }

    $resolved = Resolve-DiagTrameSigmaRulesPath -RulesPath $RulesPath
    if ([string]::IsNullOrWhiteSpace($resolved)) {
        throw "Catalogue Sigma introuvable (sigma-rules-light.json)."
    }

    $rawJson = [System.IO.File]::ReadAllText($resolved, [System.Text.Encoding]::UTF8)
    $parsed  = $rawJson | ConvertFrom-Json -ErrorAction Stop
    $arr     = @($parsed)
    if ($arr.Count -eq 1 -and ($arr[0] -is [System.Array] -or $arr[0] -is [System.Collections.IList])) {
        $arr = @($arr[0])
    }

    if ([string]::IsNullOrWhiteSpace($RulesPath)) {
        $script:DiagTrameSigmaRulesCache = $arr
    }
    return $arr
}

function Test-DiagTrameSigmaRuleMatch {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Rule,
        [Parameter(Mandatory = $true)]$EventRecord
    )

    $evId = -1
    if ($EventRecord.PSObject.Properties["Id"] -and $null -ne $EventRecord.Id) {
        $evId = [int]$EventRecord.Id
    } elseif ($EventRecord.PSObject.Properties["EventId"] -and $null -ne $EventRecord.EventId) {
        $evId = [int]$EventRecord.EventId
    }
    if ($evId -ne [int]$Rule.EventId) { return $false }

    # Verification optionnelle du LogName si present sur l'evenement
    if ($EventRecord.PSObject.Properties["LogName"] -and (-not [string]::IsNullOrWhiteSpace([string]$EventRecord.LogName)) -and (-not [string]::IsNullOrWhiteSpace([string]$Rule.LogName))) {
        $evLog = ([string]$EventRecord.LogName).Trim()
        $ruLog = ([string]$Rule.LogName).Trim()
        if ($evLog -ine $ruLog) { return $false }
    }

    # Assemblage du texte d'evenement (Message + proprietes XML/payload si Message est vide)
    $msgText = ""
    if ($EventRecord.PSObject.Properties["Message"] -and (-not [string]::IsNullOrWhiteSpace([string]$EventRecord.Message))) {
        $msgText = [string]$EventRecord.Message
    }
    if ($EventRecord.PSObject.Properties["Properties"] -and $null -ne $EventRecord.Properties) {
        try {
            $propVals = @($EventRecord.Properties | ForEach-Object {
                if ($null -ne $_ -and $_.PSObject.Properties["Value"] -and $null -ne $_.Value) { [string]$_.Value } else { [string]$_ }
            } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($propVals.Count -gt 0) {
                $joined = $propVals -join " "
                if ([string]::IsNullOrWhiteSpace($msgText)) { $msgText = $joined }
                elseif (-not $msgText.Contains($propVals[0])) { $msgText = "$msgText $joined" }
            }
        } catch {}
    }

    # Pour les evenements intrinsequement critiques (1102 effacement securite, 4720 creation compte, 4625 echec auth)
    # un match sur EventId seul suffit si le message est generique ou localise
    $rxPat = if ($Rule.PSObject.Properties["RegexPattern"] -and $Rule.RegexPattern) { [string]$Rule.RegexPattern } else { "" }
    $kwArr = if ($Rule.PSObject.Properties["Keywords"] -and $null -ne $Rule.Keywords) { @($Rule.Keywords) } else { @() }

    if (-not [string]::IsNullOrWhiteSpace($rxPat)) {
        try {
            if ([regex]::IsMatch($msgText, $rxPat, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                return $true
            }
        } catch {}
    }

    foreach ($kw in $kwArr) {
        $kStr = [string]$kw
        if ([string]::IsNullOrWhiteSpace($kStr)) { continue }
        if ($msgText.IndexOf($kStr, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            return $true
        }
    }

    # Si l'evenement 1102 / 104 / 4625 / 4720 n'avait pas de Message lisible (ex: EVTX hors-ligne sans DLL de ressources)
    if (([int]$Rule.EventId -in @(1102, 104, 4625, 4720)) -and [string]::IsNullOrWhiteSpace($msgText)) {
        return $true
    }

    return $false
}

function Invoke-DiagTrameSigmaEventHunt {
    [CmdletBinding()]
    param(
        [string]$RulesPath = "",
        [int]$LookbackDays = 7,
        [int]$MaxEventsPerLog = 350,
        [string]$OfflineEvtxPath = "",
        [object[]]$SimulatedEvents = @(),
        [switch]$SimulateStandardMode
    )

    $sw   = [System.Diagnostics.Stopwatch]::StartNew()
    $horo = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    if ($LookbackDays -lt 1 -or $LookbackDays -gt 365) { $LookbackDays = 7 }
    if ($MaxEventsPerLog -lt 20 -or $MaxEventsPerLog -gt 5000) { $MaxEventsPerLog = 350 }

    $rules = @(Get-DiagTrameSigmaRules -RulesPath $RulesPath)
    $startTime = (Get-Date).AddDays(-$LookbackDays)

    $modeTag          = "Live"
    $scannedTotal     = 0
    $logStatuses      = New-Object System.Collections.Generic.List[object]
    $unverifiableLogs = New-Object System.Collections.Generic.List[string]
    $matchesByRule    = @{}
    foreach ($r in $rules) {
        $matchesByRule[[string]$r.Id] = New-Object System.Collections.Generic.List[object]
    }

    $evaluateBatch = {
        param([object[]]$BatchEvents, [object[]]$CandidateRules)
        foreach ($ev in @($BatchEvents)) {
            if ($null -eq $ev) { continue }
            $script:__huntScanned++
            foreach ($cr in @($CandidateRules)) {
                if (Test-DiagTrameSigmaRuleMatch -Rule $cr -EventRecord $ev) {
                    $tCreated = if ($ev.PSObject.Properties["TimeCreated"] -and $null -ne $ev.TimeCreated) { [DateTime]$ev.TimeCreated } else { Get-Date }
                    $msgRaw   = if ($ev.PSObject.Properties["Message"] -and $ev.Message) { [string]$ev.Message } else { "" }
                    $msgClean = ($msgRaw -replace '\s+', ' ').Trim()
                    if ($msgClean.Length -gt 220) { $msgClean = $msgClean.Substring(0, 217) + "..." }
                    $matchesByRule[[string]$cr.Id].Add([PSCustomObject]@{
                        TimeCreated = $tCreated
                        EventId     = if ($ev.PSObject.Properties["Id"]) { [int]$ev.Id } else { [int]$ev.EventId }
                        LogName     = if ($ev.PSObject.Properties["LogName"] -and $ev.LogName) { [string]$ev.LogName } else { [string]$cr.LogName }
                        Sample      = $msgClean
                    })
                }
            }
        }
    }

    $script:__huntScanned = 0

    if (@($SimulatedEvents).Count -gt 0) {
        # Mode test unitaire / labo sur evenements simules
        $modeTag = "Simulated"
        & $evaluateBatch $SimulatedEvents $rules
        $logStatuses.Add([PSCustomObject]@{
            LogName       = "Simulated"
            Status        = "OK"
            EventsScanned = $script:__huntScanned
            Detail        = "$($script:__huntScanned) événement(s) simulé(s) analysé(s)"
        })
    } elseif (-not [string]::IsNullOrWhiteSpace($OfflineEvtxPath)) {
        # Mode analyse de fichiers .evtx hors-ligne (disque client)
        $modeTag = "OfflineEvtx"
        if (-not (Test-Path -LiteralPath $OfflineEvtxPath)) {
            $sw.Stop()
            return [PSCustomObject]@{
                Ok                    = $false
                Mode                  = $modeTag
                Timestamp             = $horo
                DurationMs            = [int]$sw.ElapsedMilliseconds
                LookbackDays          = $LookbackDays
                RulesLoaded           = $rules.Count
                EventsScanned         = 0
                LogStatuses           = @()
                UnverifiableLogs      = @()
                UnverifiableRuleCount = 0
                Detections            = @()
                CriticalCount         = 0
                HighCount             = 0
                MediumCount           = 0
                Summary               = "Chemin .evtx hors-ligne introuvable : $OfflineEvtxPath"
                Error                 = "Chemin introuvable : $OfflineEvtxPath"
            }
        }

        $evtxFiles = if (Test-Path -LiteralPath $OfflineEvtxPath -PathType Leaf) {
            @($OfflineEvtxPath)
        } else {
            @(Get-ChildItem -LiteralPath $OfflineEvtxPath -Filter "*.evtx" -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
        }
        $allIds = @($rules | ForEach-Object { [int]$_.EventId } | Select-Object -Unique)

        foreach ($ef in $evtxFiles) {
            $leaf = Split-Path -Leaf $ef
            try {
                $evs = @(Get-WinEvent -FilterHashtable @{ Path = $ef; Id = $allIds } -MaxEvents $MaxEventsPerLog -ErrorAction Stop)
                & $evaluateBatch $evs $rules
                $logStatuses.Add([PSCustomObject]@{ LogName = $leaf; Status = "OK"; EventsScanned = $evs.Count; Detail = "$($evs.Count) événement(s) correspondant(s) lu(s)" })
            } catch {
                $errMsg = $_.Exception.Message
                if ($errMsg -match '(?i)(No events were found|Aucun événement)') {
                    $logStatuses.Add([PSCustomObject]@{ LogName = $leaf; Status = "OK"; EventsScanned = 0; Detail = "0 événement critique dans la fenêtre" })
                } else {
                    $logStatuses.Add([PSCustomObject]@{ LogName = $leaf; Status = "ALERTE"; EventsScanned = 0; Detail = $errMsg })
                }
            }
        }
    } else {
        # Mode lecture directe des journaux locaux Windows (rapide, < 3s, compatible asInvoker)
        $modeTag = "Live"
        $rulesByLog = [ordered]@{}
        foreach ($r in $rules) {
            $ln = [string]$r.LogName
            if (-not $rulesByLog.Contains($ln)) {
                $rulesByLog[$ln] = New-Object System.Collections.Generic.List[object]
            }
            $rulesByLog[$ln].Add($r)
        }
        # Garantit egalement la sonde Application si besoin sans alourdir
        foreach ($ln in @($rulesByLog.Keys)) {
            $logRules = $rulesByLog[$ln].ToArray()
            $idsForLog = @($logRules | ForEach-Object { [int]$_.EventId } | Select-Object -Unique)

            if ($SimulateStandardMode -and ($ln -ieq "Security")) {
                $unverifiableLogs.Add($ln)
                $logStatuses.Add([PSCustomObject]@{
                    LogName       = $ln
                    Status        = "Non vérifiable (Mode Standard)"
                    EventsScanned = 0
                    Detail        = "Accès lecture au journal Security réservé aux Administrateurs (Mode Standard asInvoker)."
                })
                continue
            }

            try {
                $filterHt = @{
                    LogName   = $ln
                    Id        = $idsForLog
                    StartTime = $startTime
                }
                $evs = @(Get-WinEvent -FilterHashtable $filterHt -MaxEvents $MaxEventsPerLog -ErrorAction Stop)
                & $evaluateBatch $evs $logRules
                $logStatuses.Add([PSCustomObject]@{
                    LogName       = $ln
                    Status        = "OK"
                    EventsScanned = $evs.Count
                    Detail        = "$($evs.Count) événement(s) ciblé(s) analysé(s) sur $LookbackDays j"
                })
            } catch {
                $errMsg = $_.Exception.Message
                if ($errMsg -match '(?i)(No events were found|Aucun événement)') {
                    $logStatuses.Add([PSCustomObject]@{
                        LogName       = $ln
                        Status        = "OK"
                        EventsScanned = 0
                        Detail        = "0 événement correspondant sur $LookbackDays j"
                    })
                } elseif ($errMsg -match '(?i)(unauthorized|access.*denied|accès.*refusé|privilège|privilege)') {
                    $unverifiableLogs.Add($ln)
                    $logStatuses.Add([PSCustomObject]@{
                        LogName       = $ln
                        Status        = "Non vérifiable (Mode Standard)"
                        EventsScanned = 0
                        Detail        = "Journal protégé en mode Standard ($ln) — relancez en Administrateur pour l'auditer."
                    })
                } else {
                    $logStatuses.Add([PSCustomObject]@{
                        LogName       = $ln
                        Status        = "Non vérifiable (Indisponible)"
                        EventsScanned = 0
                        Detail        = "Journal non disponible : $errMsg"
                    })
                }
            }
        }
        # Verifie egalement la lisibilite du journal Application en mode Standard
        if (-not $rulesByLog.Contains("Application")) {
            try {
                $appProbe = @(Get-WinEvent -LogName "Application" -MaxEvents 1 -ErrorAction Stop)
                $logStatuses.Add([PSCustomObject]@{
                    LogName       = "Application"
                    Status        = "OK"
                    EventsScanned = $appProbe.Count
                    Detail        = "Journal Application accessible en lecture seule"
                })
            } catch {
                $logStatuses.Add([PSCustomObject]@{
                    LogName       = "Application"
                    Status        = "Non vérifiable (Indisponible)"
                    EventsScanned = 0
                    Detail        = "Journal Application indisponible"
                })
            }
        }
    }

    $scannedTotal = $script:__huntScanned
    Remove-Variable -Name __huntScanned -Scope Script -ErrorAction SilentlyContinue

    # Agregation par regle avec prise en compte de ThresholdCount
    $detections  = New-Object System.Collections.Generic.List[object]
    $unverifRule = 0
    $critCount   = 0
    $highCount   = 0
    $medCount    = 0

    foreach ($r in $rules) {
        $rId  = [string]$r.Id
        $rLog = [string]$r.LogName
        if ($unverifiableLogs -contains $rLog) {
            $unverifRule++
            continue
        }
        $thr = if ($r.PSObject.Properties["ThresholdCount"] -and [int]$r.ThresholdCount -ge 1) { [int]$r.ThresholdCount } else { 1 }
        $hitList = $matchesByRule[$rId]
        if ($null -ne $hitList -and $hitList.Count -ge $thr) {
            $sortedHits = @($hitList | Sort-Object TimeCreated)
            $firstDt    = $sortedHits[0].TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")
            $lastDt     = $sortedHits[$sortedHits.Count - 1].TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")
            $sampleMsg  = [string]$sortedHits[$sortedHits.Count - 1].Sample
            $sev        = [string]$r.Severite
            switch -Regex ($sev) {
                '(?i)critique' { $critCount++ }
                '(?i)eleve'    { $highCount++ }
                default        { $medCount++ }
            }
            $detections.Add([PSCustomObject]@{
                Id             = $rId
                Titre          = [string]$r.Titre
                LogName        = $rLog
                EventId        = [int]$r.EventId
                Severite       = $sev
                MitreId        = [string]$r.MitreId
                MatchCount     = $hitList.Count
                ThresholdCount = $thr
                FirstSeen      = $firstDt
                LastSeen       = $lastDt
                SampleMessage  = $sampleMsg
                Recommandation = [string]$r.Recommandation
                Status         = "FAIL"
            })
        }
    }

    $sw.Stop()
    $unvTxt = if ($unverifiableLogs.Count -gt 0) { " | Non vérifiable (Mode Standard) : $($unverifiableLogs -join ', ')" } else { "" }
    $summary = "Chasse Sigma ($modeTag, $($rules.Count) règles, $($sw.ElapsedMilliseconds) ms) : $($detections.Count) détection(s) ($critCount crit., $highCount él., $medCount moy.) sur $scannedTotal événement(s)$unvTxt."

    return [PSCustomObject]@{
        Ok                    = $true
        Mode                  = $modeTag
        Timestamp             = $horo
        DurationMs            = [int]$sw.ElapsedMilliseconds
        LookbackDays          = $LookbackDays
        RulesLoaded           = $rules.Count
        EventsScanned         = $scannedTotal
        LogStatuses           = $logStatuses.ToArray()
        UnverifiableLogs      = $unverifiableLogs.ToArray()
        UnverifiableRuleCount = $unverifRule
        Detections            = $detections.ToArray()
        CriticalCount         = $critCount
        HighCount             = $highCount
        MediumCount           = $medCount
        Summary               = $summary
        Error                 = ""
    }
}
