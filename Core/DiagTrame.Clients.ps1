# ==============================================================================
# DIAGTRAME ENTERPRISE — Module Gestion Dossiers Clients & Comparatif Avant/Apres
# Fichier : _Sources\Modules\DiagTrame.Clients.ps1
# ==============================================================================
# Cible : Entreprises Domaine Active Directory ET PME/TPE sans AD (Workgroup).
# Stockage local non versionne : Clients\<NomClientSanitize>\
#   - Snapshots\ : snapshots JSON horodates (Avant / Apres / Suivi)
#   - Cartes\    : copies des cartographies reseau 3D (.html / .png)
#   - Rapports\  : copies des rapports HTML/TXT Client & Direction
#
# Fonctions principales :
#   - Resolve-DiagTrameClientsRoot       : Resout le dossier racine Clients\
#   - ConvertTo-DiagTrameClientSlug      : Sanitise un nom client en dossier valide
#   - Initialize-DiagTrameClientFolder   : Cree Clients\<Slug>\ (Snapshots, Cartes, Rapports)
#   - Get-DiagTrameClientList            : Liste les dossiers clients existants
#   - Save-DiagTrameClientSnapshot       : Sauvegarde un audit en snapshot JSON (Avant/Apres/Suivi)
#   - Get-DiagTrameClientSnapshots       : Charge l'historique chronologique d'un client
#   - Get-DiagTrameClientDelta           : Calcule le delta Avant -> Apres (score, resolues, restantes)
#   - Save-DiagTrameClientArtifact       : Copie un rapport ou une carte dans le dossier client
#   - Invoke-DiagTrameClientDeltaAiSummary : Synthese Direction Avant/Apres (DiagTrame.AI ou repli local)
#   - New-DiagTrameClientDeltaHtmlBlock  : Genere l'encadre visuel HTML Comparatif Avant / Apres
# ==============================================================================

function Resolve-DiagTrameClientsRoot {
    param([string]$ClientsRootOverride = "")

    if (-not [string]::IsNullOrWhiteSpace($ClientsRootOverride)) {
        $rootDir = $ClientsRootOverride.TrimEnd('\')
        if (-not (Test-Path -LiteralPath $rootDir)) { New-Item -ItemType Directory -Path $rootDir -Force | Out-Null }
        return $rootDir
    }

    $appRoot = ""
    if ($script:AppRoot -and (Test-Path -LiteralPath $script:AppRoot)) {
        $appRoot = ([string]$script:AppRoot).TrimEnd('\')
    } elseif (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $p1 = Split-Path -Parent $PSScriptRoot
        if ((Split-Path -Leaf $PSScriptRoot) -ieq "Modules" -and (Split-Path -Leaf $p1) -ieq "_Sources") {
            $appRoot = (Split-Path -Parent $p1).TrimEnd('\')
        } elseif ((Split-Path -Leaf $PSScriptRoot) -ieq "_Sources") {
            $appRoot = $p1.TrimEnd('\')
        } else {
            $appRoot = $PSScriptRoot.TrimEnd('\')
        }
    } else {
        $appRoot = (Get-Location).Path.TrimEnd('\')
    }

    $clientsDir = Join-Path -Path $appRoot -ChildPath "Clients"
    if (-not (Test-Path -LiteralPath $clientsDir)) {
        New-Item -ItemType Directory -Path $clientsDir -Force | Out-Null
    }
    return $clientsDir
}

function ConvertTo-DiagTrameClientSlug {
    param([string]$ClientName = "")

    if ([string]::IsNullOrWhiteSpace($ClientName)) { return "Intervention_Locale" }

    $norm = $ClientName.Trim().Normalize([System.Text.NormalizationForm]::FormD)
    $sb   = New-Object System.Text.StringBuilder
    foreach ($ch in $norm.ToCharArray()) {
        $cat = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
        if ($cat -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($ch)
        }
    }
    $ascii = $sb.ToString()
    $slug  = ($ascii -replace '[^A-Za-z0-9\-_]+', '_').Trim('_', '-')
    $slug  = ($slug -replace '_{2,}', '_')
    if ($slug.Length -gt 48) { $slug = $slug.Substring(0, 48).Trim('_', '-') }
    if ([string]::IsNullOrWhiteSpace($slug)) { return "Intervention_Locale" }

    # Evite les noms reserves Windows (CON, PRN, AUX, NUL, COM1..9, LPT1..9)
    if ($slug -match '^(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
        $slug = "Client_$slug"
    }
    return $slug
}

function Initialize-DiagTrameClientFolder {
    param(
        [string]$ClientName = "Intervention_Locale",
        [string]$ClientsRootOverride = ""
    )

    $clientsRoot = Resolve-DiagTrameClientsRoot -ClientsRootOverride $ClientsRootOverride
    $displayName = if ([string]::IsNullOrWhiteSpace($ClientName)) { "Intervention_Locale" } else { $ClientName.Trim() }
    if (Test-Path "Function:\Get-DiagTrameValidatedClientName") {
        $vCli = Get-DiagTrameValidatedClientName -ClientName $displayName
        $displayName = if ($vCli.IsValid) { $vCli.Clean } else { "Intervention_Locale" }
    }
    $slug        = ConvertTo-DiagTrameClientSlug -ClientName $displayName

    $rootDir      = Join-Path -Path $clientsRoot -ChildPath $slug
    $snapshotsDir = Join-Path -Path $rootDir -ChildPath "Snapshots"
    $cartesDir    = Join-Path -Path $rootDir -ChildPath "Cartes"
    $rapportsDir  = Join-Path -Path $rootDir -ChildPath "Rapports"

    foreach ($d in @($rootDir, $snapshotsDir, $cartesDir, $rapportsDir)) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }

    $metaPath = Join-Path -Path $rootDir -ChildPath "client-meta.json"
    $nowStr   = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $created  = $nowStr
    if (Test-Path -LiteralPath $metaPath) {
        try {
            $oldMeta = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
            if ($oldMeta) {
                if ($oldMeta.PSObject.Properties["CreatedAt"] -and (-not [string]::IsNullOrWhiteSpace([string]$oldMeta.CreatedAt))) {
                    $created = [string]$oldMeta.CreatedAt
                }
                if ([string]::IsNullOrWhiteSpace($ClientName) -and $oldMeta.PSObject.Properties["DisplayName"] -and (-not [string]::IsNullOrWhiteSpace([string]$oldMeta.DisplayName))) {
                    $displayName = [string]$oldMeta.DisplayName
                }
            }
        } catch {
            if (Test-Path "Function:\Write-DiagTrameLog") { Write-DiagTrameLog -Level WARN -Module "Clients" -Message "Lecture client-meta.json echouee ($metaPath) : $($_.Exception.Message)" }
        }
    }

    $metaObj = [PSCustomObject]@{
        SchemaVersion = "DiagTrame.ClientMeta.v1"
        ClientSlug    = $slug
        DisplayName   = $displayName
        CreatedAt     = $created
        UpdatedAt     = $nowStr
    }
    try {
        [System.IO.File]::WriteAllText($metaPath, ($metaObj | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    } catch {
        if (Test-Path "Function:\Write-DiagTrameLog") { Write-DiagTrameLog -Level ERROR -Module "Clients" -Message "Ecriture client-meta.json echouee ($metaPath) : $($_.Exception.Message)" }
    }

    return [PSCustomObject]@{
        ClientSlug   = $slug
        DisplayName  = $displayName
        RootDir      = $rootDir
        SnapshotsDir = $snapshotsDir
        CartesDir    = $cartesDir
        RapportsDir  = $rapportsDir
        MetaPath     = $metaPath
    }
}

function Get-DiagTrameClientList {
    param(
        [string]$ClientsRootOverride = "",
        [switch]$EnsureDefault
    )

    $clientsRoot = Resolve-DiagTrameClientsRoot -ClientsRootOverride $ClientsRootOverride
    $dirs = @(Get-ChildItem -LiteralPath $clientsRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike ".*" } | Sort-Object Name)

    if ($EnsureDefault -or ($dirs.Count -eq 0)) {
        $hasDef = @($dirs | Where-Object { $_.Name -ieq "Intervention_Locale" }).Count -gt 0
        if (-not $hasDef) {
            $null = Initialize-DiagTrameClientFolder -ClientName "Intervention_Locale" -ClientsRootOverride $clientsRoot
            $dirs = @(Get-ChildItem -LiteralPath $clientsRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike ".*" } | Sort-Object Name)
        }
    }

    $list = New-Object System.Collections.Generic.List[object]
    foreach ($d in $dirs) {
        $disp = $d.Name
        $updated = $d.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
        $metaPath = Join-Path -Path $d.FullName -ChildPath "client-meta.json"
        if (Test-Path -LiteralPath $metaPath) {
            try {
                $m = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
                if ($m -and $m.PSObject.Properties["DisplayName"] -and (-not [string]::IsNullOrWhiteSpace([string]$m.DisplayName))) {
                    $disp = [string]$m.DisplayName
                }
                if ($m -and $m.PSObject.Properties["UpdatedAt"] -and (-not [string]::IsNullOrWhiteSpace([string]$m.UpdatedAt))) {
                    $updated = [string]$m.UpdatedAt
                }
            } catch {
                if (Test-Path "Function:\Write-DiagTrameLog") { Write-DiagTrameLog -Level WARN -Module "Clients" -Message "Lecture client-meta.json echouee ($metaPath) : $($_.Exception.Message)" }
            }
        }

        $snapDir = Join-Path -Path $d.FullName -ChildPath "Snapshots"
        $cartDir = Join-Path -Path $d.FullName -ChildPath "Cartes"
        $rapDir  = Join-Path -Path $d.FullName -ChildPath "Rapports"

        $snapCnt = if (Test-Path -LiteralPath $snapDir) { @(Get-ChildItem -LiteralPath $snapDir -Filter "Snapshot_*.json" -File -ErrorAction SilentlyContinue).Count } else { 0 }
        $cartCnt = if (Test-Path -LiteralPath $cartDir) { @(Get-ChildItem -LiteralPath $cartDir -File -ErrorAction SilentlyContinue).Count } else { 0 }
        $rapCnt  = if (Test-Path -LiteralPath $rapDir)  { @(Get-ChildItem -LiteralPath $rapDir  -File -ErrorAction SilentlyContinue).Count } else { 0 }

        $list.Add([PSCustomObject]@{
            ClientSlug    = $d.Name
            DisplayName   = $disp
            RootDir       = $d.FullName
            SnapshotsDir  = $snapDir
            CartesDir     = $cartDir
            RapportsDir   = $rapDir
            SnapshotCount = $snapCnt
            CarteCount    = $cartCnt
            RapportCount  = $rapCnt
            LastActivity  = $updated
        })
    }

    return @($list | Sort-Object @{ Expression = { if ($_.ClientSlug -ieq "Intervention_Locale") { 0 } else { 1 } } }, DisplayName)
}

function ConvertTo-DiagTrameNormalizedFindings {
    param($AuditData)

    $out  = New-Object System.Collections.Generic.List[object]
    $seen = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    if ($null -eq $AuditData) { return @() }

    if ($AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) {
        foreach ($h in @($AuditData.Hosts)) {
            if ($h.PSObject.Properties["Reachable"] -and (-not $h.Reachable)) { continue }
            $hn = if ($h.PSObject.Properties["HostName"] -and $h.HostName) { [string]$h.HostName } else { $env:COMPUTERNAME }
            if ($h.PSObject.Properties["Findings"] -and $h.Findings) {
                foreach ($fn in @($h.Findings)) {
                    $code = if ($fn.PSObject.Properties["Code"] -and $fn.Code) { [string]$fn.Code } else { "CONSTAT" }
                    $sev  = if ($fn.PSObject.Properties["Severity"] -and $fn.Severity) { [string]$fn.Severity } else { "ALERTE" }
                    $cat  = if ($fn.PSObject.Properties["Category"] -and $fn.Category) { [string]$fn.Category } else { "Securite" }
                    $tit  = if ($fn.PSObject.Properties["Title"] -and $fn.Title) { [string]$fn.Title } else { $code }
                    $det  = if ($fn.PSObject.Properties["Detail"] -and $fn.Detail) { [string]$fn.Detail } else { "" }
                    $key  = "$hn|$code"
                    if ($seen.Add($key)) {
                        $out.Add([PSCustomObject]@{
                            Key      = $key
                            HostName = $hn
                            Code     = $code
                            Severity = $sev
                            Category = $cat
                            Title    = $tit
                            Detail   = $det
                        })
                    }
                }
            }
        }
    }

    if ($AuditData.PSObject.Properties["AdSecurityHygiene"] -and $AuditData.AdSecurityHygiene) {
        $adH = $AuditData.AdSecurityHygiene
        if ($adH.PSObject.Properties["Findings"] -and $adH.Findings) {
            $domLbl = if ($adH.PSObject.Properties["DomainName"] -and $adH.DomainName) { "AD:$($adH.DomainName)" } else { "AD" }
            foreach ($af in @($adH.Findings)) {
                $code = if ($af.PSObject.Properties["Code"] -and $af.Code) { [string]$af.Code } else { "AD_CONSTAT" }
                $sev  = if ($af.PSObject.Properties["Severity"] -and $af.Severity) { [string]$af.Severity } else { "ALERTE" }
                $cat  = if ($af.PSObject.Properties["Category"] -and $af.Category) { [string]$af.Category } else { "ActiveDirectory" }
                $tit  = if ($af.PSObject.Properties["Title"] -and $af.Title) { [string]$af.Title } else { $code }
                $det  = if ($af.PSObject.Properties["Detail"] -and $af.Detail) { [string]$af.Detail } else { "" }
                $key  = "$domLbl|$code"
                if ($seen.Add($key)) {
                    $out.Add([PSCustomObject]@{
                        Key      = $key
                        HostName = $domLbl
                        Code     = $code
                        Severity = $sev
                        Category = $cat
                        Title    = $tit
                        Detail   = $det
                    })
                }
            }
        }
    }

    return $out.ToArray()
}

function Save-DiagTrameClientSnapshot {
    param(
        [string]$ClientName = "Intervention_Locale",
        [Parameter(Mandatory = $true)]$AuditData,
        [ValidateSet("Auto", "Avant", "Apres", "Après", "Suivi")]
        [string]$Phase = "Auto",
        [string]$Note = "",
        [string]$ClientsRootOverride = ""
    )

    $folder   = Initialize-DiagTrameClientFolder -ClientName $ClientName -ClientsRootOverride $ClientsRootOverride
    $existing = @(Get-DiagTrameClientSnapshots -ClientName $folder.ClientSlug -ClientsRootOverride $ClientsRootOverride)

    $phaseKey = switch ($Phase) {
        "Auto"  { if ($existing.Count -eq 0) { "Avant" } else { "Apres" } }
        "Après" { "Apres" }
        default { $Phase }
    }
    $phaseLabel = switch ($phaseKey) {
        "Avant" { "Avant" }
        "Apres" { "Après" }
        default { "Suivi" }
    }

    $hostsRaw  = if ($AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) { @($AuditData.Hosts) } else { @() }
    $reachRaw  = @($hostsRaw | Where-Object { (-not $_.PSObject.Properties["Reachable"]) -or $_.Reachable })
    $avgScore  = if ($AuditData.PSObject.Properties["AverageScore"] -and $null -ne $AuditData.AverageScore) {
        [int]$AuditData.AverageScore
    } elseif ($reachRaw.Count -gt 0) {
        $s = 0
        foreach ($r in $reachRaw) { $s += $(if ($r.PSObject.Properties["SecurityScore"]) { [int]$r.SecurityScore } else { 70 }) }
        [int][Math]::Round($s / $reachRaw.Count)
    } else {
        0
    }
    $envMode = if ($AuditData.PSObject.Properties["EnvironmentMode"] -and (-not [string]::IsNullOrWhiteSpace([string]$AuditData.EnvironmentMode))) {
        [string]$AuditData.EnvironmentMode
    } else {
        "Workgroup"
    }

    $findingsArr = @(ConvertTo-DiagTrameNormalizedFindings -AuditData $AuditData)
    $critCnt     = @($findingsArr | Where-Object { $_.Severity -eq "CRITIQUE" }).Count
    $warnCnt     = @($findingsArr | Where-Object { $_.Severity -ne "CRITIQUE" }).Count

    $hostsCompact = New-Object System.Collections.Generic.List[object]
    foreach ($h in $hostsRaw) {
        $hostsCompact.Add([PSCustomObject]@{
            HostName      = if ($h.PSObject.Properties["HostName"]) { [string]$h.HostName } else { "" }
            Reachable     = if ($h.PSObject.Properties["Reachable"]) { [bool]$h.Reachable } else { $true }
            PartOfDomain  = if ($h.PSObject.Properties["PartOfDomain"]) { [bool]$h.PartOfDomain } else { $false }
            Domain        = if ($h.PSObject.Properties["Domain"]) { [string]$h.Domain } else { "" }
            Transport     = if ($h.PSObject.Properties["Transport"]) { [string]$h.Transport } else { "Local" }
            SecurityScore = if ($h.PSObject.Properties["SecurityScore"]) { [int]$h.SecurityScore } else { 0 }
            FindingCount  = if ($h.PSObject.Properties["Findings"] -and $h.Findings) { @($h.Findings).Count } else { 0 }
        })
    }

    $adSummary = $null
    if ($AuditData.PSObject.Properties["AdSecurityHygiene"] -and $AuditData.AdSecurityHygiene -and $AuditData.AdSecurityHygiene.InDomain) {
        $adH = $AuditData.AdSecurityHygiene
        $adSummary = [PSCustomObject]@{
            DomainName           = [string]$adH.DomainName
            TotalEnabledUsers    = [int]$adH.TotalEnabledUsers
            InactiveUsersCount   = [int]$adH.InactiveUsersCount
            PwdNeverExpiresCount = [int]$adH.PwdNeverExpiresCount
            Statut               = [string]$adH.Statut
        }
    }

    $now       = Get-Date
    $stampFile = $now.ToString("yyyyMMdd-HHmmss")
    $nowIso    = $now.ToString("yyyy-MM-dd HH:mm:ss")
    $nowSort   = $now.ToString("yyyy-MM-ddTHH:mm:ss.fffffff")
    $fileName  = "Snapshot_${phaseKey}_${stampFile}.json"
    $fullPath  = Join-Path -Path $folder.SnapshotsDir -ChildPath $fileName

    # Evite toute collision si deux snapshots tombent dans la meme seconde
    $seq = 1
    while (Test-Path -LiteralPath $fullPath) {
        $fileName = "Snapshot_${phaseKey}_${stampFile}_${seq}.json"
        $fullPath = Join-Path -Path $folder.SnapshotsDir -ChildPath $fileName
        $seq++
    }

    $snapObj = [PSCustomObject]@{
        SchemaVersion     = "DiagTrame.ClientSnapshot.v1"
        ClientSlug        = $folder.ClientSlug
        ClientName        = $folder.DisplayName
        Phase             = $phaseKey
        PhaseLabel        = $phaseLabel
        Timestamp         = $nowIso
        TimestampSort     = $nowSort
        Note              = $Note
        EnvironmentMode   = $envMode
        AverageScore      = $avgScore
        HostCount         = $hostsRaw.Count
        ReachableCount    = $reachRaw.Count
        CriticalCount     = $critCnt
        WarningCount      = $warnCnt
        TotalFindingCount = $findingsArr.Count
        Hosts             = $hostsCompact.ToArray()
        Findings          = $findingsArr
        AdSecurityHygiene = $adSummary
    }

    $jsonText = ($snapObj | ConvertTo-Json -Depth 6)
    [System.IO.File]::WriteAllText($fullPath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))

    return [PSCustomObject]@{
        Ok         = $true
        ClientSlug = $folder.ClientSlug
        ClientName = $folder.DisplayName
        Phase      = $phaseKey
        PhaseLabel = $phaseLabel
        FileName   = $fileName
        FilePath   = $fullPath
        Snapshot   = $snapObj
    }
}

function Get-DiagTrameClientSnapshots {
    param(
        [string]$ClientName = "Intervention_Locale",
        [string]$ClientsRootOverride = ""
    )

    $clientsRoot = Resolve-DiagTrameClientsRoot -ClientsRootOverride $ClientsRootOverride
    $slug        = ConvertTo-DiagTrameClientSlug -ClientName $ClientName
    $snapDir     = Join-Path -Path (Join-Path -Path $clientsRoot -ChildPath $slug) -ChildPath "Snapshots"
    if (-not (Test-Path -LiteralPath $snapDir)) { return @() }

    $files = @(Get-ChildItem -LiteralPath $snapDir -Filter "Snapshot_*.json" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime, Name)
    $list  = New-Object System.Collections.Generic.List[object]

    foreach ($f in $files) {
        try {
            $raw = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
            if ([string]::IsNullOrWhiteSpace($raw)) { continue }
            $obj = $raw | ConvertFrom-Json -ErrorAction Stop
            if ($null -eq $obj) { continue }
            $obj | Add-Member -NotePropertyName FileName -NotePropertyValue $f.Name -Force
            $obj | Add-Member -NotePropertyName FilePath -NotePropertyValue $f.FullName -Force
            $obj | Add-Member -NotePropertyName FileTicks -NotePropertyValue $f.LastWriteTimeUtc.Ticks -Force
            $sortKey = if ($obj.PSObject.Properties["TimestampSort"] -and (-not [string]::IsNullOrWhiteSpace([string]$obj.TimestampSort))) {
                [string]$obj.TimestampSort
            } elseif ($obj.PSObject.Properties["Timestamp"]) {
                [string]$obj.Timestamp
            } else {
                $f.LastWriteTimeUtc.ToString("yyyy-MM-ddTHH:mm:ss.fffffff")
            }
            $phaseOrd = switch ([string]$obj.Phase) { "Avant" { 0 } "Apres" { 1 } default { 2 } }
            $obj | Add-Member -NotePropertyName SortKey -NotePropertyValue $sortKey -Force
            $obj | Add-Member -NotePropertyName PhaseOrder -NotePropertyValue $phaseOrd -Force
            if (-not $obj.PSObject.Properties["Findings"] -or $null -eq $obj.Findings) {
                $obj | Add-Member -NotePropertyName Findings -NotePropertyValue @() -Force
            }
            $list.Add($obj)
        } catch {
            if (Test-Path "Function:\Write-DiagTrameLog") { Write-DiagTrameLog -Level WARN -Module "Clients" -Message "Lecture snapshot client echouee ($($f.FullName)) : $($_.Exception.Message)" }
        }
    }

    return @($list | Sort-Object SortKey, FileTicks, PhaseOrder, FileName)
}

function Get-DiagTrameClientDelta {
    param(
        [string]$ClientName = "Intervention_Locale",
        [string]$ClientsRootOverride = ""
    )

    $slug        = ConvertTo-DiagTrameClientSlug -ClientName $ClientName
    $clientsRoot = Resolve-DiagTrameClientsRoot -ClientsRootOverride $ClientsRootOverride
    $displayName = if ([string]::IsNullOrWhiteSpace($ClientName)) { $slug } else { $ClientName.Trim() }
    $metaPath    = Join-Path -Path (Join-Path -Path $clientsRoot -ChildPath $slug) -ChildPath "client-meta.json"
    if (Test-Path -LiteralPath $metaPath) {
        try {
            $m = [System.IO.File]::ReadAllText($metaPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
            if ($m -and $m.PSObject.Properties["DisplayName"] -and (-not [string]::IsNullOrWhiteSpace([string]$m.DisplayName))) {
                $displayName = [string]$m.DisplayName
            }
        } catch {
            if (Test-Path "Function:\Write-DiagTrameLog") { Write-DiagTrameLog -Level WARN -Module "Clients" -Message "Lecture client-meta.json echouee ($metaPath) : $($_.Exception.Message)" }
        }
    }

    $snaps = @(Get-DiagTrameClientSnapshots -ClientName $slug -ClientsRootOverride $ClientsRootOverride)
    if ($snaps.Count -eq 0) {
        return [PSCustomObject]@{
            ClientSlug        = $slug
            ClientName        = $displayName
            HasComparison     = $false
            SnapshotCount     = 0
            BeforeSnapshot    = $null
            AfterSnapshot     = $null
            ScoreBefore       = 0
            ScoreAfter        = 0
            ScoreDelta        = 0
            ScoreDeltaSign    = "0"
            Trend             = "Aucun"
            DeltaBadgeText    = "Aucun snapshot enregistré"
            ResolvedFindings  = @()
            RemainingFindings = @()
            NewFindings       = @()
            SummaryText       = "Client $displayName : aucun snapshot d'audit sauvegardé pour l'instant."
        }
    }

    if ($snaps.Count -eq 1) {
        $only = $snaps[0]
        $sc0  = [int]$only.AverageScore
        $f0   = @($only.Findings)
        return [PSCustomObject]@{
            ClientSlug        = $slug
            ClientName        = $displayName
            HasComparison     = $false
            SnapshotCount     = 1
            BeforeSnapshot    = $only
            AfterSnapshot     = $only
            ScoreBefore       = $sc0
            ScoreAfter        = $sc0
            ScoreDelta        = 0
            ScoreDeltaSign    = "0"
            Trend             = "Initial"
            DeltaBadgeText    = "Référence Avant : $sc0/100 ($($f0.Count) constat(s))"
            ResolvedFindings  = @()
            RemainingFindings = $f0
            NewFindings       = @()
            SummaryText       = "Client $displayName : 1 snapshot de référence ($($only.PhaseLabel) le $($only.Timestamp), score $sc0/100, $($f0.Count) constat(s)). Lancez un 2e audit après remédiation pour générer le comparatif Avant / Après."
        }
    }

    # Premier snapshot « Avant » (priorite au 1er snapshot de phase Avant, sinon le 1er chronologique)
    $beforeSnap = $snaps | Where-Object { $_.Phase -ieq "Avant" } | Select-Object -First 1
    if ($null -eq $beforeSnap) { $beforeSnap = $snaps[0] }

    # Snapshot le plus recent different de BeforeSnapshot
    $afterSnap = $snaps[$snaps.Count - 1]
    if ($afterSnap.FileName -eq $beforeSnap.FileName) {
        $beforeSnap = $snaps[0]
        $afterSnap  = $snaps[$snaps.Count - 1]
    }

    $scBefore = [int]$beforeSnap.AverageScore
    $scAfter  = [int]$afterSnap.AverageScore
    $scDelta  = $scAfter - $scBefore
    $deltaSign = if ($scDelta -gt 0) { "+$scDelta" } else { "$scDelta" }
    $trend = if ($scDelta -gt 0) { "Amelioration" } elseif ($scDelta -lt 0) { "Degradation" } else { "Stable" }
    $badgeText = "$scBefore → $scAfter ($deltaSign pts)"

    $beforeMap = @{}
    foreach ($bf in @($beforeSnap.Findings)) {
        $k = if ($bf.PSObject.Properties["Key"] -and $bf.Key) { [string]$bf.Key } else { "$($bf.HostName)|$($bf.Code)" }
        if (-not $beforeMap.ContainsKey($k)) { $beforeMap[$k] = $bf }
    }
    $afterMap = @{}
    foreach ($af in @($afterSnap.Findings)) {
        $k = if ($af.PSObject.Properties["Key"] -and $af.Key) { [string]$af.Key } else { "$($af.HostName)|$($af.Code)" }
        if (-not $afterMap.ContainsKey($k)) { $afterMap[$k] = $af }
    }

    $resolved  = New-Object System.Collections.Generic.List[object]
    $remaining = New-Object System.Collections.Generic.List[object]
    $newFinds  = New-Object System.Collections.Generic.List[object]

    foreach ($k in $beforeMap.Keys) {
        if (-not $afterMap.ContainsKey($k)) { $resolved.Add($beforeMap[$k]) }
    }
    foreach ($k in $afterMap.Keys) {
        $remaining.Add($afterMap[$k])
        if (-not $beforeMap.ContainsKey($k)) { $newFinds.Add($afterMap[$k]) }
    }

    $sumLine = "Client $displayName ($($snaps.Count) snapshots) : score $scBefore -> $scAfter/100 ($deltaSign pts) | $($resolved.Count) faille(s) resolue(s) | $($remaining.Count) faille(s) restante(s) | Avant ($($beforeSnap.Timestamp)) vs Apres ($($afterSnap.Timestamp))."

    return [PSCustomObject]@{
        ClientSlug        = $slug
        ClientName        = $displayName
        HasComparison     = $true
        SnapshotCount     = $snaps.Count
        BeforeSnapshot    = $beforeSnap
        AfterSnapshot     = $afterSnap
        ScoreBefore       = $scBefore
        ScoreAfter        = $scAfter
        ScoreDelta        = $scDelta
        ScoreDeltaSign    = $deltaSign
        Trend             = $trend
        DeltaBadgeText    = $badgeText
        ResolvedFindings  = $resolved.ToArray()
        RemainingFindings = $remaining.ToArray()
        NewFindings       = $newFinds.ToArray()
        SummaryText       = $sumLine
    }
}

function Save-DiagTrameClientArtifact {
    param(
        [string]$ClientName = "Intervention_Locale",
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [ValidateSet("Rapports", "Cartes")]
        [string]$Kind = "Rapports",
        [string]$ClientsRootOverride = ""
    )

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        return [PSCustomObject]@{ Ok = $false; DestPath = ""; Error = "Fichier source introuvable : $SourcePath" }
    }

    $folder  = Initialize-DiagTrameClientFolder -ClientName $ClientName -ClientsRootOverride $ClientsRootOverride
    $destDir = if ($Kind -eq "Cartes") { $folder.CartesDir } else { $folder.RapportsDir }
    $leaf    = Split-Path -Leaf $SourcePath
    $dest    = Join-Path -Path $destDir -ChildPath $leaf

    try {
        Copy-Item -LiteralPath $SourcePath -Destination $dest -Force -ErrorAction Stop
        return [PSCustomObject]@{
            Ok         = $true
            ClientSlug = $folder.ClientSlug
            ClientName = $folder.DisplayName
            Kind       = $Kind
            DestDir    = $destDir
            DestPath   = $dest
            FileName   = $leaf
            Error      = ""
        }
    } catch {
        return [PSCustomObject]@{
            Ok         = $false
            ClientSlug = $folder.ClientSlug
            ClientName = $folder.DisplayName
            Kind       = $Kind
            DestDir    = $destDir
            DestPath   = ""
            FileName   = $leaf
            Error      = $_.Exception.Message
        }
    }
}

function Invoke-DiagTrameClientDeltaAiSummary {
    param(
        [Parameter(Mandatory = $true)]$DeltaData,
        [switch]$AllowLiveAi,
        [int]$Port = 11435,
        [string]$Url = "",
        [string]$Model = "local",
        [int]$TimeoutMs = 12000
    )

    if ($null -eq $DeltaData -or (-not $DeltaData.HasComparison)) {
        return [PSCustomObject]@{ Ok = $false; Source = "None"; Summary = "" }
    }

    $resCnt  = @($DeltaData.ResolvedFindings).Count
    $remCnt  = @($DeltaData.RemainingFindings).Count
    $resList = (@($DeltaData.ResolvedFindings | Select-Object -First 4 | ForEach-Object { $_.Title }) -join " ; ")
    $remList = (@($DeltaData.RemainingFindings | Select-Object -First 4 | ForEach-Object { $_.Title }) -join " ; ")

    $localSummary = if ($DeltaData.ScoreDelta -gt 0) {
        "L'intervention sur le dossier $($DeltaData.ClientName) a fait progresser le niveau de sécurité de $($DeltaData.ScoreBefore)/100 à $($DeltaData.ScoreAfter)/100 ($($DeltaData.ScoreDeltaSign) pts), avec $resCnt faille(s) corrigée(s)$(if ($resList) { " ($resList)" }). $(if ($remCnt -gt 0) { "$remCnt point(s) restent à planifier pour finaliser le durcissement ($remList)." } else { "Aucune faille critique ou majeure ne subsiste sur le périmètre audité." })"
    } elseif ($DeltaData.ScoreDelta -eq 0) {
        "Le score global du dossier $($DeltaData.ClientName) reste stable à $($DeltaData.ScoreAfter)/100 entre les deux relevés ($resCnt faille(s) résolue(s), $remCnt point(s) restant(s)).$(if ($remList) { " Actions prioritaires restantes : $remList." })"
    } else {
        "Une baisse du score de sécurité a été relevée sur $($DeltaData.ClientName) ($($DeltaData.ScoreBefore) → $($DeltaData.ScoreAfter)/100, $($DeltaData.ScoreDeltaSign) pts) avec $remCnt constat(s) actif(s)$(if ($remList) { " ($remList)" }). Une remédiation prioritaire est recommandée."
    }

    if ($AllowLiveAi -and (Test-Path "Function:\Invoke-DiagTrameAi")) {
        $canCall = $true
        if (Test-Path "Function:\Test-DiagTrameAiHealth") {
            try { $canCall = [bool](Test-DiagTrameAiHealth -Port $Port -Url $Url -TimeoutMs 600) } catch { $canCall = $false }
        }
        if ($canCall) {
            try {
                $sysP = 'Tu es un consultant cybersecurite senior pour dirigeants PME. Redige en francais une synthese Direction claire, factuelle et rassurante de 3 phrases maximum (sans jargon technique ni markdown) resumant l''evolution Avant/Apres d''un audit IT. Reponds STRICTEMENT en JSON valide: {"synthese_direction":"texte en 3 phrases maximum"}.'
                $usrP = "Dossier: $($DeltaData.ClientName). Score Avant: $($DeltaData.ScoreBefore)/100 ($($DeltaData.BeforeSnapshot.Timestamp)). Score Apres: $($DeltaData.ScoreAfter)/100 ($($DeltaData.AfterSnapshot.Timestamp)). Evolution: $($DeltaData.ScoreDeltaSign) pts. Failles resolues ($resCnt): $resList. Failles restantes ($remCnt): $remList."
                $aiRes = Invoke-DiagTrameAi -SystemPrompt $sysP -UserPrompt $usrP -Port $Port -Url $Url -Model $Model -TaskType "summary" -MaxTokens 200 -Temperature 0.15 -TimeoutMs $TimeoutMs -SkipHealthProbe
                $extractedSum = ""
                if ($aiRes -and $aiRes.Ok) {
                    if ($null -ne $aiRes.Json -and $aiRes.Json.PSObject.Properties["synthese_direction"] -and (-not [string]::IsNullOrWhiteSpace([string]$aiRes.Json.synthese_direction))) {
                        $extractedSum = ([string]$aiRes.Json.synthese_direction).Trim()
                    } elseif ($null -ne $aiRes.Json -and $aiRes.Json.PSObject.Properties["resume"] -and (-not [string]::IsNullOrWhiteSpace([string]$aiRes.Json.resume))) {
                        $extractedSum = ([string]$aiRes.Json.resume).Trim()
                    } elseif ($aiRes.PSObject.Properties["RawContent"] -and (-not [string]::IsNullOrWhiteSpace([string]$aiRes.RawContent))) {
                        $rawTrim = ([string]$aiRes.RawContent).Trim()
                        if (-not $rawTrim.StartsWith("{")) { $extractedSum = $rawTrim }
                    }
                }
                if (-not [string]::IsNullOrWhiteSpace($extractedSum)) {
                    return [PSCustomObject]@{
                        Ok      = $true
                        Source  = "AI"
                        Summary = $extractedSum
                    }
                }
            } catch {}
        }
    }

    return [PSCustomObject]@{
        Ok      = $true
        Source  = "Local"
        Summary = $localSummary
    }
}

function New-DiagTrameClientDeltaHtmlBlock {
    param(
        [Parameter(Mandatory = $true)]$DeltaData,
        [string]$AiSummaryText = "",
        [string]$AiSummarySource = ""
    )

    if ($null -eq $DeltaData -or (-not $DeltaData.HasComparison)) { return "" }

    $esc = {
        param([string]$s)
        if ($null -eq $s) { return "" }
        return [System.Net.WebUtility]::HtmlEncode($s)
    }

    $badgeCls = if ($DeltaData.ScoreDelta -gt 0) { "ok" } elseif ($DeltaData.ScoreDelta -lt 0) { "fail" } else { "warn" }
    $borderCol = if ($DeltaData.ScoreDelta -gt 0) { "#16a34a" } elseif ($DeltaData.ScoreDelta -lt 0) { "#dc2626" } else { "#d97706" }
    $bgTint    = if ($DeltaData.ScoreDelta -gt 0) { "#f0fdf4" } elseif ($DeltaData.ScoreDelta -lt 0) { "#fef2f2" } else { "#fffbeb" }

    $resArr = @($DeltaData.ResolvedFindings)
    $remArr = @($DeltaData.RemainingFindings)

    $resItems = if ($resArr.Count -eq 0) {
        "<li><em>Aucune faille clôturée entre les deux relevés.</em></li>"
    } else {
        ($resArr | ForEach-Object {
            $hTag = if ($_.HostName) { "<strong>$(& $esc $_.HostName)</strong> — " } else { "" }
            "<li><span class='badge ok'>RÉSOLU</span> $hTag$(& $esc $_.Title)</li>"
        }) -join "`n"
    }

    $remItems = if ($remArr.Count -eq 0) {
        "<li><span class='badge ok'>CONFORME</span> Aucune faille restante détectée.</li>"
    } else {
        ($remArr | ForEach-Object {
            $cls  = if ($_.Severity -eq "CRITIQUE") { "fail" } else { "warn" }
            $hTag = if ($_.HostName) { "<strong>$(& $esc $_.HostName)</strong> — " } else { "" }
            "<li><span class='badge $cls'>$(& $esc $_.Severity)</span> $hTag$(& $esc $_.Title)</li>"
        }) -join "`n"
    }

    $aiHtml = ""
    if (-not [string]::IsNullOrWhiteSpace($AiSummaryText)) {
        $srcLbl = if ($AiSummarySource -eq "AI") { "Synthèse IA (Direction)" } else { "Synthèse exécutive" }
        $aiHtml = "<p style='margin:10px 0 0 0;padding:10px 12px;background:#ffffff;border:1px solid #dbe4ee;border-radius:6px'><strong>$(& $esc $srcLbl) :</strong> $(& $esc $AiSummaryText)</p>"
    }

    return @"
<h2>Comparatif Avant / Après — Dossier Client : $(& $esc $DeltaData.ClientName)</h2>
<div style="background:$bgTint;border:1px solid $borderCol;border-left:5px solid $borderCol;border-radius:8px;padding:16px;margin-top:10px">
  <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px">
    <div>
      <div style="font-size:1.05em;font-weight:700;color:#0f2942">Évolution du score de sécurité parc</div>
      <div style="font-size:.88em;color:#475569;margin-top:3px">
        <strong>Avant :</strong> $(& $esc $DeltaData.BeforeSnapshot.Timestamp) ($($DeltaData.ScoreBefore)/100)
        &nbsp;→&nbsp;
        <strong>Après :</strong> $(& $esc $DeltaData.AfterSnapshot.Timestamp) ($($DeltaData.ScoreAfter)/100)
        &nbsp;|&nbsp; $($DeltaData.SnapshotCount) snapshot(s) archivé(s)
      </div>
    </div>
    <div style="display:flex;align-items:center;gap:10px;flex-wrap:wrap">
      <span class="badge $badgeCls" style="font-size:1.05em;padding:7px 14px;border-radius:20px">$(& $esc $DeltaData.DeltaBadgeText)</span>
      <span class="badge ok" style="padding:6px 10px">$($resArr.Count) résolue(s)</span>
      <span class="badge $(if ($remArr.Count -eq 0) { 'ok' } else { 'warn' })" style="padding:6px 10px">$($remArr.Count) restante(s)</span>
    </div>
  </div>
  $aiHtml
  <div style="display:flex;gap:16px;flex-wrap:wrap;margin-top:14px">
    <div style="flex:1;min-width:280px;background:#fff;border:1px solid #d9e1eb;border-radius:6px;padding:12px">
      <div style="font-weight:700;color:#15803d;margin-bottom:6px">Failles résolues ($($resArr.Count))</div>
      <ul style="margin:0;padding-left:18px;line-height:1.55;font-size:.9em">$resItems</ul>
    </div>
    <div style="flex:1;min-width:280px;background:#fff;border:1px solid #d9e1eb;border-radius:6px;padding:12px">
      <div style="font-weight:700;color:#b45309;margin-bottom:6px">Failles restantes ($($remArr.Count))</div>
      <ul style="margin:0;padding-left:18px;line-height:1.55;font-size:.9em">$remItems</ul>
    </div>
  </div>
</div>
"@
}
