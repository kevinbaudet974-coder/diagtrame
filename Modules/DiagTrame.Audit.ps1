# ==============================================================================
# DIAGTRAME ENTERPRISE — Module Audit Parc, Workgroup & Active Directory (v8.3)
# Fichier : _Sources\Modules\DiagTrame.Audit.ps1
# ==============================================================================
# Cible : Entreprises Domaine Active Directory ET PME/TPE sans AD (Workgroup).
# Chargé par dot-sourcing depuis Trousse-Diag-GUI.ps1 ou utilisable en autonome.
#
# Fonctions principales :
#   - Get-DiagTrameEnvironmentMode       : Détection auto Domaine AD vs Workgroup
#   - Invoke-DiagTrameLanDiscovery       : Découverte LAN (ARP + ping parallèle + DNS/NetBIOS + ports 445/3389/5985)
#   - Get-DiagTrameNodeProbeScriptBlock  : Sonde lecture seule complète (Domaine + contrôles Workgroup)
#   - Invoke-DiagTrameFleetAudit         : Audit parc lecture seule local / WinRM / repli CIM
#   - Export-DiagTrameCollectNodeScript  : Générateur du micro-collecteur portable Collect-Node.ps1
#   - Import-DiagTrameCollectesJson      : Import multi-JSON depuis Exports\Collectes\
#   - Export-DiagTrameGpoRemediation     : Générateur remédiation GPO idempotent -> Exports\GPO\
#   - Export-DiagTrameWorkgroupRemediation : Générateur remédiation autonome .ps1 + .bat -> Exports\Workgroup\
#   - Export-DiagTrameRemediationAuto    : Routeur auto Domaine AD -> GPO / Workgroup -> .ps1 + .bat
#   - Get-DiagTrameAdTopology            : Sonde Topologie AD lecture seule (DC + 5 rôles FSMO sans RSAT)
#   - Get-DiagTrameAdSecurityHygiene     : Sonde LDAP lecture seule sans RSAT (comptes AD inactifs > 90j & DONT_EXPIRE_PASSWORD)
#   - Export-DiagTrameAdCsvAgdlpScript   : Générateur script idempotent Import CSV + OU/AGDLP
#   - Export-DiagTrameAdDelegationN1Script : Générateur script idempotent Délégation N1 (dsacls)
# ==============================================================================

# ------------------------------------------------------------------------------
# HELPERS INTERNES : CHEMINS, UTF-8 BOM UNIQUE & VALIDATION SYNTAXIQUE
# ------------------------------------------------------------------------------
function Resolve-DiagTrameAuditPaths {
    param([string]$AppRootOverride = "")

    $root = ""
    if (-not [string]::IsNullOrWhiteSpace($AppRootOverride) -and (Test-Path -LiteralPath $AppRootOverride)) {
        $root = $AppRootOverride.TrimEnd('\')
    } elseif ($script:AppRoot -and (Test-Path -LiteralPath $script:AppRoot)) {
        $root = ([string]$script:AppRoot).TrimEnd('\')
    } elseif (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $p1 = Split-Path -Parent $PSScriptRoot
        if ((Split-Path -Leaf $PSScriptRoot) -ieq "Modules" -and (Split-Path -Leaf $p1) -ieq "_Sources") {
            $root = (Split-Path -Parent $p1).TrimEnd('\')
        } elseif ((Split-Path -Leaf $PSScriptRoot) -ieq "_Sources") {
            $root = $p1.TrimEnd('\')
        } else {
            $root = $PSScriptRoot.TrimEnd('\')
        }
    } else {
        $root = (Get-Location).Path.TrimEnd('\')
    }

    $exportsRoot = Join-Path -Path $root -ChildPath "Exports"
    $gpoDir      = if ($script:ExportsGpoDir -and ($script:ExportsGpoDir -like "*\Exports\GPO*")) { [string]$script:ExportsGpoDir } else { Join-Path -Path $exportsRoot -ChildPath "GPO" }
    $wgDir       = if ($script:ExportsWorkgroupDir) { [string]$script:ExportsWorkgroupDir } else { Join-Path -Path $exportsRoot -ChildPath "Workgroup" }
    $colDir      = if ($script:ExportsCollectesDir) { [string]$script:ExportsCollectesDir } else { Join-Path -Path $exportsRoot -ChildPath "Collectes" }

    return [PSCustomObject]@{
        AppRoot             = $root
        SourcesDir          = Join-Path -Path $root -ChildPath "_Sources"
        ModulesDir          = Join-Path -Path (Join-Path -Path $root -ChildPath "_Sources") -ChildPath "Modules"
        ExportsRootDir      = $exportsRoot
        ExportsGpoDir       = $gpoDir
        ExportsWorkgroupDir = $wgDir
        ExportsCollectesDir = $colDir
    }
}

function Write-DiagTrameAuditUtf8Bom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $parentDir = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($parentDir) -and (-not (Test-Path -LiteralPath $parentDir))) {
        New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
    }
    $cleanText = $Content
    # Supprime d'eventuels caracteres BOM en tete pour garantir un BOM unique
    while ($cleanText.Length -gt 0 -and [int]$cleanText[0] -eq 0xFEFF) {
        $cleanText = $cleanText.Substring(1)
    }
    $cleanText = ($cleanText -replace "`r?`n", "`r`n")
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($Path, $cleanText, $utf8Bom)
}

function Test-DiagTramePsSyntax {
    param([Parameter(Mandatory = $true)][string]$ScriptText)
    $toks = $null
    $errs = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput($ScriptText, [ref]$toks, [ref]$errs)
    return [PSCustomObject]@{
        Valid  = ($null -eq $errs -or $errs.Count -eq 0)
        Errors = if ($errs) { @($errs) } else { @() }
    }
}

# ------------------------------------------------------------------------------
# 1. DETECTION AUTO : DOMAINE ACTIVE DIRECTORY VS WORKGROUP (PME/TPE)
# ------------------------------------------------------------------------------
function Get-DiagTrameEnvironmentMode {
    param([switch]$SkipDomainProbe)

    $paths        = Resolve-DiagTrameAuditPaths
    $partOfDomain = $false
    $domainOrWg   = $env:USERDOMAIN
    $workgroup    = ""
    $domainRole   = 0
    $computerName = $env:COMPUTERNAME
    $fqdn         = $env:COMPUTERNAME

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop | Select-Object -First 1
        if ($cs) {
            $partOfDomain = [bool]$cs.PartOfDomain
            if (-not [string]::IsNullOrWhiteSpace($cs.Name))      { $computerName = [string]$cs.Name }
            if (-not [string]::IsNullOrWhiteSpace($cs.Domain))    { $domainOrWg   = [string]$cs.Domain }
            if (-not [string]::IsNullOrWhiteSpace($cs.Workgroup)) { $workgroup    = [string]$cs.Workgroup }
            if ($null -ne $cs.DomainRole)                         { $domainRole   = [int]$cs.DomainRole }
        }
    } catch {}

    $roleLabels = @{
        0 = "Poste de travail autonome (Workgroup)"
        1 = "Poste de travail membre de domaine AD"
        2 = "Serveur autonome (Workgroup)"
        3 = "Serveur membre de domaine AD"
        4 = "Controleur de domaine (Backup DC)"
        5 = "Controleur de domaine (Primary DC)"
    }
    $roleLabel = if ($roleLabels.ContainsKey($domainRole)) { $roleLabels[$domainRole] } else { "Inconnu ($domainRole)" }

    $dcReachable = $false
    $adDnsDomain = ""
    if ($partOfDomain) {
        $fqdn = "$computerName.$domainOrWg"
        if (-not $SkipDomainProbe) {
            try {
                Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue
                $dom = [System.DirectoryServices.ActiveDirectory.Domain]::GetCurrentDomain()
                if ($dom -and (-not [string]::IsNullOrWhiteSpace($dom.Name))) {
                    $dcReachable = $true
                    $adDnsDomain = [string]$dom.Name
                    $fqdn = "$computerName.$adDnsDomain"
                }
            } catch {}
        }
    } else {
        if (-not [string]::IsNullOrWhiteSpace($workgroup)) { $domainOrWg = $workgroup }
    }

    $mode      = if ($partOfDomain) { "DomainAD" } else { "Workgroup" }
    $remTarget = if ($partOfDomain) { "GPO" } else { "Workgroup" }
    $exportDir = if ($partOfDomain) { $paths.ExportsGpoDir } else { $paths.ExportsWorkgroupDir }
    $summary   = if ($partOfDomain) {
        $dcTag = if ($dcReachable) { "DC joignable" } elseif ($SkipDomainProbe) { "sonde DC ignoree" } else { "DC injoignable" }
        "Domaine Active Directory ($domainOrWg | $roleLabel | $dcTag)"
    } else {
        "PME / TPE Workgroup ($domainOrWg | $roleLabel)"
    }

    return [PSCustomObject]@{
        Horodatage                  = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Mode                        = $mode
        IsDomain                    = $partOfDomain
        IsWorkgroup                 = (-not $partOfDomain)
        IsDomainReachable           = $dcReachable
        ComputerName                = $computerName
        Fqdn                        = $fqdn
        DomainOrWorkgroup           = $domainOrWg
        AdDnsDomain                 = $adDnsDomain
        DomainRole                  = $domainRole
        DomainRoleLabel             = $roleLabel
        RecommendedRemediationTarget = $remTarget
        RecommendedExportsDir       = $exportDir
        Summary                     = $summary
    }
}

# ------------------------------------------------------------------------------
# 2. DECOUVERTE LAN WORKGROUP (ARP + PING PARALLELE + DNS/NETBIOS + 445/3389/5985)
# ------------------------------------------------------------------------------
function Get-DiagTrameLocalIpv4Subnets {
    $list = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    try {
        $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
        })
        foreach ($nic in $nics) {
            try {
                $props = $nic.GetIPProperties()
                $u4 = @($props.UnicastAddresses | Where-Object {
                    $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork
                } | ForEach-Object { $_.Address.IPAddressToString } | Where-Object { $_ -notlike "169.254.*" -and $_ -notlike "127.*" }) | Select-Object -First 1
                if (-not $u4) { continue }
                $parts = $u4.Split('.')
                if ($parts.Count -ne 4) { continue }
                $prefix = "$($parts[0]).$($parts[1]).$($parts[2])"
                $cidr   = "$prefix.0/24"
                if ($seen.ContainsKey($cidr)) { continue }
                $seen[$cidr] = $true

                $gw = @($props.GatewayAddresses | Where-Object {
                    $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork
                } | ForEach-Object { $_.Address.IPAddressToString } | Where-Object { $_ -ne "0.0.0.0" }) | Select-Object -First 1
                $hasGw = (-not [string]::IsNullOrWhiteSpace($gw))
                if (-not $hasGw) { $gw = "$prefix.1" }

                $macRaw = ""
                try {
                    $mb = $nic.GetPhysicalAddress().GetAddressBytes()
                    if ($mb -and $mb.Length -eq 6) { $macRaw = (($mb | ForEach-Object { $_.ToString("X2") }) -join ":") }
                } catch {}

                $list.Add([PSCustomObject]@{
                    SubnetCidr   = $cidr
                    Prefix24     = $prefix
                    LocalIp      = $u4
                    GatewayIp    = $gw
                    HasGateway   = $hasGw
                    InterfaceNom = [string]$nic.Name
                    LocalMac     = $macRaw
                })
            } catch {}
        }
    } catch {}

    if ($list.Count -eq 0) {
        $list.Add([PSCustomObject]@{
            SubnetCidr   = "192.168.1.0/24"
            Prefix24     = "192.168.1"
            LocalIp      = "127.0.0.1"
            GatewayIp    = "192.168.1.1"
            HasGateway   = $false
            InterfaceNom = "Defaut"
            LocalMac     = ""
        })
    }
    return @($list | Sort-Object @{ Expression = { if ($_.HasGateway) { 0 } else { 1 } } }, SubnetCidr)
}

function Get-DiagTrameArpTableMap {
    param([string]$Prefix24 = "")
    $arpMap = @{}
    $gotNetNeighbor = $false
    try {
        $neighbors = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
            $_.State -ne "Unreachable" -and $_.State -ne "Incomplete" -and
            (-not [string]::IsNullOrWhiteSpace($_.LinkLayerAddress)) -and
            $_.LinkLayerAddress -notmatch '^(00[-:]?){6}$' -and
            $_.LinkLayerAddress -notmatch '^(FF[-:]?){6}$'
        })
        foreach ($n in $neighbors) {
            $ip = [string]$n.IPAddress
            if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { continue }
            $oct0 = [int]($ip.Split('.')[0])
            if ($oct0 -ge 224 -or $oct0 -eq 127 -or $ip -like "*.255") { continue }
            if (-not [string]::IsNullOrWhiteSpace($Prefix24) -and (-not $ip.StartsWith("$Prefix24."))) { continue }
            $mac = ([string]$n.LinkLayerAddress).ToUpperInvariant().Replace('-', ':')
            $arpMap[$ip] = $mac
        }
        $gotNetNeighbor = $true
    } catch {}

    if (-not $gotNetNeighbor -or $arpMap.Count -eq 0) {
        try {
            $arpLines = @(arp -a 2>$null)
            foreach ($line in $arpLines) {
                if ($line -match '^\s*(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})\s+([0-9a-fA-F]{2}(?:-[0-9a-fA-F]{2}){5})\s+(dynam|stat)') {
                    $ip  = $Matches[1]
                    $mac = $Matches[2].ToUpperInvariant().Replace('-', ':')
                    if ($mac -eq "FF:FF:FF:FF:FF:FF" -or $mac -eq "00:00:00:00:00:00") { continue }
                    $oct0 = [int]($ip.Split('.')[0])
                    if ($oct0 -ge 224 -or $oct0 -eq 127 -or $ip -like "*.255") { continue }
                    if (-not [string]::IsNullOrWhiteSpace($Prefix24) -and (-not $ip.StartsWith("$Prefix24."))) { continue }
                    $arpMap[$ip] = $mac
                }
            }
        } catch {}
    }
    return $arpMap
}

function Invoke-DiagTrameLanDiscovery {
    param(
        [string]$SubnetCidr   = "",
        [int]$PingTimeoutMs   = 200,
        [int]$PortTimeoutMs   = 220,
        [int]$MaxThreads      = 48,
        [int]$StartHost       = 1,
        [int]$EndHost         = 254,
        [switch]$SkipPingSweep
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $subnets = @(Get-DiagTrameLocalIpv4Subnets)
    $selectedSub = $subnets[0]

    if (-not [string]::IsNullOrWhiteSpace($SubnetCidr) -and $SubnetCidr -match '^(\d{1,3}\.\d{1,3}\.\d{1,3})\.\d{1,3}(?:/\d+)?$') {
        $prefix = $Matches[1]
        $SubnetCidr = "$prefix.0/24"
        $matchSub = $subnets | Where-Object { $_.Prefix24 -eq $prefix } | Select-Object -First 1
        if ($matchSub) { $selectedSub = $matchSub }
    } else {
        $prefix     = $selectedSub.Prefix24
        $SubnetCidr = $selectedSub.SubnetCidr
    }

    $localIp   = $selectedSub.LocalIp
    $localMac  = $selectedSub.LocalMac
    $gatewayIp = $selectedSub.GatewayIp
    $sHost     = [Math]::Max(1, [Math]::Min(254, $StartHost))
    $eHost     = [Math]::Max($sHost, [Math]::Min(254, $EndHost))
    $threads   = [Math]::Max(4, [Math]::Min(64, $MaxThreads))

    # Phase 1 : Ping sweep 100 % asynchrone natif .NET (SendPingAsync) avec budget borne pour les hotes muets
    $aliveLatency = @{}
    if (-not $SkipPingSweep) {
        $pingEntries = New-Object System.Collections.Generic.List[object]
        $taskList    = New-Object System.Collections.Generic.List[System.Threading.Tasks.Task]
        try {
            $effPingTimeout = [Math]::Max(80, [Math]::Min(1000, $PingTimeoutMs))
            for ($i = $sHost; $i -le $eHost; $i++) {
                $ipTarget = "$prefix.$i"
                try {
                    $p = New-Object System.Net.NetworkInformation.Ping
                    $t = $p.SendPingAsync($ipTarget, $effPingTimeout)
                    $pingEntries.Add([PSCustomObject]@{ IP = $ipTarget; Ping = $p; Task = $t })
                    [void]$taskList.Add($t)
                } catch {
                    if (Test-Path "Function:\Write-DiagTrameLog") {
                        Write-DiagTrameLog -Level WARN -Module "LanDiscovery" -Message "SendPingAsync echoue pour $ipTarget : $($_.Exception.Message)"
                    }
                }
            }

            if ($taskList.Count -gt 0) {
                $sweepBudgetMs = [Math]::Max(900, [Math]::Min(2500, $effPingTimeout * 6))
                try {
                    [void][System.Threading.Tasks.Task]::WaitAll($taskList.ToArray(), $sweepBudgetMs)
                } catch {
                    if (Test-Path "Function:\Write-DiagTrameLog") {
                        Write-DiagTrameLog -Level WARN -Module "LanDiscovery" -Message "Attente Ping sweep interrompue : $($_.Exception.Message)"
                    }
                }
            }

            foreach ($pe in $pingEntries) {
                if ($pe.Task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
                    $rep = $pe.Task.Result
                    if ($rep -and $rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                        $aliveLatency[$pe.IP] = [int]$rep.RoundtripTime
                    }
                }
            }
        } finally {
            foreach ($pe in $pingEntries) {
                try {
                    if (-not $pe.Task.IsCompleted) { $pe.Ping.SendAsyncCancel() }
                } catch { [void]$_.Exception }
                try {
                    if ($pe.Task.IsCompleted) { $pe.Ping.Dispose() }
                } catch { [void]$_.Exception }
            }
        }
    }

    # Phase 2 : Lecture table ARP locale + union des hotes candidats
    $arpMap = Get-DiagTrameArpTableMap -Prefix24 $prefix
    $candidateIps = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($k in $aliveLatency.Keys) { [void]$candidateIps.Add([string]$k) }
    foreach ($k in $arpMap.Keys)       { [void]$candidateIps.Add([string]$k) }
    if ($localIp -and $localIp.StartsWith("$prefix.")) { [void]$candidateIps.Add($localIp) }

    # Phase 3 : Resolution DNS asynchrone bornee + NetBIOS (UDP/137 NBSTAT) + sondage TCP 445/3389/5985 en parallele
    $discovered = New-Object System.Collections.Generic.List[object]
    if ($candidateIps.Count -gt 0) {
        $pool2 = $null
        $jobs2 = New-Object System.Collections.Generic.List[object]
        try {
            $poolSize2 = [Math]::Min($threads, [Math]::Max(4, $candidateIps.Count))
            $pool2 = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $poolSize2)
            $pool2.ApartmentState = "MTA"
            $pool2.Open()

            $inspectHostSb = {
                param(
                    [string]$Ip,
                    [string]$Mac,
                    [bool]$AlivePing,
                    [bool]$InArp,
                    [int]$LatencyMs,
                    [string]$LocalIpRef,
                    [string]$LocalCompName,
                    [string]$GatewayIpRef,
                    [int]$TcpTimeoutMs
                )

                $dnsName      = ""
                $netBiosName  = ""
                $netBiosGroup = ""

                # A. Lancement asynchrone de la resolution DNS inverse (sans bloquer sur les hotes sans PTR)
                $dnsTask = $null
                try {
                    $dnsTask = [System.Net.Dns]::GetHostEntryAsync($Ip)
                } catch { $dnsTask = $null }

                # B. Sondage parallele des 3 ports TCP 445 (SMB), 3389 (RDP), 5985 (WinRM) avec budget unique
                $effTcpMs = [Math]::Max(100, [Math]::Min(1000, $TcpTimeoutMs))
                $portsToProbe = @(445, 3389, 5985)
                $tcpStates = @{}
                foreach ($pt in $portsToProbe) {
                    $tc = $null
                    $ar = $null
                    try {
                        $tc = New-Object System.Net.Sockets.TcpClient
                        $ar = $tc.BeginConnect($Ip, $pt, $null, $null)
                    } catch {
                        if ($tc) { try { $tc.Close() } catch { [void]$_.Exception } }
                        $tc = $null; $ar = $null
                    }
                    $tcpStates[$pt] = [PSCustomObject]@{ Client = $tc; Handle = $ar; Open = $false }
                }

                # C. Resolution NetBIOS rapide via paquet UDP/137 NBSTAT natif (.NET) pendant que TCP/DNS tournent
                $udp = $null
                try {
                    $udp = New-Object System.Net.Sockets.UdpClient
                    $udpMs = [Math]::Min(250, [Math]::Max(150, $effTcpMs))
                    $udp.Client.ReceiveTimeout = $udpMs
                    $udp.Client.SendTimeout    = $udpMs
                    [byte[]]$nbQuery = @(
                        0xA2, 0x48, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                        0x20, 0x43, 0x4B, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
                        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
                        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x00, 0x00, 0x21, 0x00, 0x01
                    )
                    $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($Ip), 137)
                    [void]$udp.Send($nbQuery, $nbQuery.Length, $ep)
                    $remoteEp = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                    $respBytes = $udp.Receive([ref]$remoteEp)
                    if ($respBytes -and $respBytes.Length -gt 57) {
                        $nameCount = [int]$respBytes[56]
                        $offset = 57
                        for ($idx = 0; $idx -lt $nameCount; $idx++) {
                            if (($offset + 18) -gt $respBytes.Length) { break }
                            $rawName = [System.Text.Encoding]::ASCII.GetString($respBytes, $offset, 15).Trim()
                            $suffix  = $respBytes[$offset + 15]
                            $flags   = ([int]$respBytes[$offset + 16] -shl 8) -bor [int]$respBytes[$offset + 17]
                            $isGroup = (($flags -band 0x8000) -ne 0)
                            if ($suffix -eq 0x00 -and (-not $isGroup) -and [string]::IsNullOrWhiteSpace($netBiosName)) {
                                $netBiosName = $rawName
                            } elseif ($suffix -eq 0x00 -and $isGroup -and [string]::IsNullOrWhiteSpace($netBiosGroup)) {
                                $netBiosGroup = $rawName
                            }
                            $offset += 18
                        }
                    }
                } catch { [void]$_.Exception }
                finally { if ($udp) { try { $udp.Close() } catch { [void]$_.Exception } } }

                if ($Ip -eq $LocalIpRef -and [string]::IsNullOrWhiteSpace($netBiosName)) {
                    $netBiosName = $LocalCompName
                }

                # Finalisation parallele des 3 connexions TCP avec budget residuel court
                $tcpSw = [System.Diagnostics.Stopwatch]::StartNew()
                foreach ($pt in $portsToProbe) {
                    $st = $tcpStates[$pt]
                    if ($st -and $st.Client -and $st.Handle) {
                        try {
                            $rem = [Math]::Max(20, $effTcpMs - [int]$tcpSw.ElapsedMilliseconds)
                            if ($st.Handle.IsCompleted -or $st.Handle.AsyncWaitHandle.WaitOne($rem, $false)) {
                                if ($st.Client.Connected) { $st.Open = $true }
                            }
                        } catch { $st.Open = $false }
                        finally {
                            try { $st.Handle.AsyncWaitHandle.Close() } catch { [void]$_.Exception }
                            try { $st.Client.Close() } catch { [void]$_.Exception }
                        }
                    }
                }

                # Collecte DNS inverse avec timeout court (max 250 ms) pour eviter tout blocage sur hote sans PTR
                if ($null -ne $dnsTask) {
                    try {
                        if ($dnsTask.Wait(250) -and $dnsTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) {
                            $entry = $dnsTask.Result
                            if ($entry -and (-not [string]::IsNullOrWhiteSpace($entry.HostName)) -and ($entry.HostName -ne $Ip)) {
                                $dnsName = [string]$entry.HostName
                            }
                        }
                    } catch { [void]$_.Exception }
                }

                $p445  = [bool]$tcpStates[445].Open
                $p3389 = [bool]$tcpStates[3389].Open
                $p5985 = [bool]$tcpStates[5985].Open

                $bestName = if (-not [string]::IsNullOrWhiteSpace($netBiosName)) {
                    $netBiosName
                } elseif (-not [string]::IsNullOrWhiteSpace($dnsName)) {
                    ($dnsName.Split('.')[0])
                } else {
                    $Ip
                }

                $role = if ($Ip -eq $LocalIpRef) {
                    "Station DiagTrame (Local)"
                } elseif ($Ip -eq $GatewayIpRef) {
                    "Passerelle / Routeur LAN"
                } elseif ($p5985) {
                    "Windows (WinRM pret)"
                } elseif ($p445 -or $p3389 -or (-not [string]::IsNullOrWhiteSpace($netBiosName))) {
                    "Poste / Serveur Windows"
                } else {
                    "Equipement LAN"
                }

                return [PSCustomObject]@{
                    IP           = $Ip
                    Mac          = $Mac
                    HostName     = $bestName
                    DnsName      = $dnsName
                    NetBiosName  = $netBiosName
                    NetBiosGroup = $netBiosGroup
                    IsLocal      = ($Ip -eq $LocalIpRef)
                    IsGateway    = ($Ip -eq $GatewayIpRef)
                    AlivePing    = $AlivePing
                    InArp        = $InArp
                    LatencyMs    = $LatencyMs
                    Port445      = $p445
                    Port3389     = $p3389
                    Port5985     = $p5985
                    SmbOpen      = $p445
                    RdpExposed   = $p3389
                    WinRmReady   = $p5985
                    HostRole     = $role
                }
            }

            foreach ($ip in $candidateIps) {
                $macVal = if ($arpMap.ContainsKey($ip)) { $arpMap[$ip] } elseif ($ip -eq $localIp) { $localMac } else { "" }
                $isPing = $aliveLatency.ContainsKey($ip)
                $latVal = if ($isPing) { [int]$aliveLatency[$ip] } else { -1 }
                $isArp  = $arpMap.ContainsKey($ip)

                $ps2 = [PowerShell]::Create()
                $ps2.RunspacePool = $pool2
                [void]$ps2.AddScript($inspectHostSb).
                    AddArgument($ip).
                    AddArgument($macVal).
                    AddArgument($isPing).
                    AddArgument($isArp).
                    AddArgument($latVal).
                    AddArgument($localIp).
                    AddArgument($env:COMPUTERNAME).
                    AddArgument($gatewayIp).
                    AddArgument($PortTimeoutMs)
                $h2 = $ps2.BeginInvoke()
                $jobs2.Add([PSCustomObject]@{ PS = $ps2; Handle = $h2; IP = $ip })
            }

            foreach ($j2 in $jobs2) {
                try {
                    $res2 = $j2.PS.EndInvoke($j2.Handle) | Select-Object -First 1
                    if ($res2) { $discovered.Add($res2) }
                } catch {
                    if (Test-Path "Function:\Write-DiagTrameLog") {
                        Write-DiagTrameLog -Level WARN -Module "LanDiscovery" -Message "Inspection hote $($j2.IP) echouee : $($_.Exception.Message)"
                    }
                }
            }
        } finally {
            foreach ($j2 in $jobs2) { try { $j2.PS.Dispose() } catch { [void]$_.Exception } }
            if ($pool2) { try { $pool2.Close(); $pool2.Dispose() } catch { [void]$_.Exception } }
        }
    }

    $sortedHosts = @($discovered | Sort-Object {
        $octs = $_.IP.Split('.')
        if ($octs.Count -eq 4) { [int]$octs[3] } else { 999 }
    })

    $sw.Stop()
    if (Test-Path "Function:\Write-DiagTrameLog") {
        Write-DiagTrameLog -Level INFO -Module "LanDiscovery" -Message "Decouverte $SubnetCidr terminee : $($sortedHosts.Count) hote(s) en $($sw.ElapsedMilliseconds) ms."
    }
    $winRmCount = @($sortedHosts | Where-Object { $_.Port5985 }).Count
    $rdpCount   = @($sortedHosts | Where-Object { $_.Port3389 }).Count
    $smbCount   = @($sortedHosts | Where-Object { $_.Port445 }).Count

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("DECOUVERTE LAN WORKGROUP ($SubnetCidr) — $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ($($sw.ElapsedMilliseconds) ms)")
    [void]$sb.AppendLine("Hotes actifs : $($sortedHosts.Count) | SMB(445)=$smbCount | RDP(3389)=$rdpCount | WinRM(5985)=$winRmCount")
    foreach ($h in $sortedHosts) {
        $ports = New-Object System.Collections.Generic.List[string]
        if ($h.Port445)  { $ports.Add("445/SMB") }
        if ($h.Port3389) { $ports.Add("3389/RDP") }
        if ($h.Port5985) { $ports.Add("5985/WinRM") }
        $pStr   = if ($ports.Count -gt 0) { $ports -join "," } else { "aucun" }
        $wgTag  = if ($h.NetBiosGroup) { " [$($h.NetBiosGroup)]" } else { "" }
        $macTag = if ($h.Mac) { $h.Mac } else { "N/A" }
        [void]$sb.AppendLine("  - $($h.IP) | $($h.HostName)$wgTag | MAC=$macTag | Ports=$pStr | $($h.HostRole)")
    }

    return [PSCustomObject]@{
        Horodatage   = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        SubnetCidr   = $SubnetCidr
        LocalIp      = $localIp
        GatewayIp    = $gatewayIp
        DurationMs   = [int]$sw.ElapsedMilliseconds
        HostCount    = $sortedHosts.Count
        SmbCount     = $smbCount
        RdpCount     = $rdpCount
        WinRmCount   = $winRmCount
        Hosts        = $sortedHosts
        SummaryText  = $sb.ToString().Trim()
    }
}

# ------------------------------------------------------------------------------
# 3. SONDE LECTURE SEULE COMPLETE (LOCALE / WINRM / CONTROLES WORKGROUP)
# ------------------------------------------------------------------------------
function Get-DiagTrameNodeProbeScriptBlock {
    # Strictement en lecture seule : aucune cmdlet Set-/New-/Stop-/Disable-/Remove- sur l'hote audite
    return {
        $cs = $null; $os = $null
        try { $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -First 1 } catch {}
        try { $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue | Select-Object -First 1 } catch {}

        $hostName     = if ($cs -and $cs.Name) { [string]$cs.Name } else { $env:COMPUTERNAME }
        $partOfDomain = if ($cs) { [bool]$cs.PartOfDomain } else { $false }
        $domainName   = if ($cs -and $cs.Domain) { [string]$cs.Domain } else { $env:USERDOMAIN }
        $workgroup    = if ($cs -and $cs.Workgroup) { [string]$cs.Workgroup } elseif (-not $partOfDomain) { $domainName } else { "" }
        $envMode      = if ($partOfDomain) { "DomainAD" } else { "Workgroup" }
        $osCaption    = if ($os -and $os.Caption) { ([string]$os.Caption).Trim() } else { "Windows" }
        $osBuild      = if ($os -and $os.BuildNumber) { [string]$os.BuildNumber } else { "" }
        $osArch       = if ($os -and $os.OSArchitecture) { [string]$os.OSArchitecture } else { "" }
        $uptimeDays   = -1
        if ($os -and $os.LastBootUpTime) {
            try { $uptimeDays = [Math]::Round(([DateTime]::Now - $os.LastBootUpTime).TotalDays, 1) } catch {}
        }

        $ipv4List = New-Object System.Collections.Generic.List[string]
        try {
            $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
                $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*"
            } | Select-Object -ExpandProperty IPAddress -Unique)
            foreach ($i in $ips) { $ipv4List.Add([string]$i) }
        } catch {}

        # A. Profil reseau Public / Prive / Domaine (controle cle Workgroup)
        $netProfiles = New-Object System.Collections.Generic.List[object]
        $hasPublicProfile = $false
        try {
            $cps = @(Get-NetConnectionProfile -ErrorAction Stop)
            foreach ($cp in $cps) {
                $cat = [string]$cp.NetworkCategory
                if ($cat -ieq "Public") { $hasPublicProfile = $true }
                $netProfiles.Add([PSCustomObject]@{
                    Name            = [string]$cp.Name
                    InterfaceAlias  = [string]$cp.InterfaceAlias
                    NetworkCategory = $cat
                    IPv4Connectivity = [string]$cp.IPv4Connectivity
                })
            }
        } catch {}

        # B. Pare-feu Windows (lecture seule)
        $fwProfiles = New-Object System.Collections.Generic.List[object]
        $fwDisabled = New-Object System.Collections.Generic.List[string]
        try {
            $pfs = @(Get-NetFirewallProfile -ErrorAction Stop)
            foreach ($pf in $pfs) {
                $en = [bool]$pf.Enabled
                $fwProfiles.Add([PSCustomObject]@{
                    Name    = [string]$pf.Name
                    Enabled = $en
                    Inbound = [string]$pf.DefaultInboundAction
                })
                if (-not $en) { $fwDisabled.Add([string]$pf.Name) }
            }
        } catch {
            $regMap = @(
                @{ Name = "Domain";  Key = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\DomainProfile" },
                @{ Name = "Private"; Key = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\StandardProfile" },
                @{ Name = "Public";  Key = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\PublicProfile" }
            )
            foreach ($rm in $regMap) {
                $enVal = $null
                try {
                    if (Test-Path -LiteralPath $rm.Key) {
                        $p = Get-ItemProperty -LiteralPath $rm.Key -Name "EnableFirewall" -ErrorAction SilentlyContinue
                        if ($null -ne $p -and $null -ne $p.EnableFirewall) { $enVal = ([int]$p.EnableFirewall -eq 1) }
                    }
                } catch {}
                $enBool = if ($null -ne $enVal) { $enVal } else { $false }
                $fwProfiles.Add([PSCustomObject]@{ Name = $rm.Name; Enabled = $enBool; Inbound = "N/A" })
                if (-not $enBool) { $fwDisabled.Add($rm.Name) }
            }
        }

        # C. SMBv1 & Signature SMB serveur/client (RequireSecuritySignature, lecture seule)
        $smb1ServerEnabled       = $null
        $smb1RegVal              = $null
        $smb1DriverState         = "Absent"
        $smbServerSignRequired   = $null
        $smbServerSignEnabled    = $null
        $smbClientSignRequired   = $null
        $smbClientSignEnabled    = $null
        try {
            $smbCfg = Get-SmbServerConfiguration -ErrorAction Stop
            $smb1ServerEnabled     = [bool]$smbCfg.EnableSMB1Protocol
            $smbServerSignRequired = [bool]$smbCfg.RequireSecuritySignature
            $smbServerSignEnabled  = [bool]$smbCfg.EnableSecuritySignature
        } catch {}
        try {
            $smbCliCfg = Get-SmbClientConfiguration -ErrorAction Stop
            $smbClientSignRequired = [bool]$smbCliCfg.RequireSecuritySignature
            $smbClientSignEnabled  = [bool]$smbCliCfg.EnableSecuritySignature
        } catch {}
        try {
            $smbKey = "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters"
            if (Test-Path -LiteralPath $smbKey) {
                $pSmb = Get-ItemProperty -LiteralPath $smbKey -ErrorAction SilentlyContinue
                if ($null -ne $pSmb) {
                    if ($null -ne $pSmb.PSObject.Properties["SMB1"] -and $null -ne $pSmb.SMB1) { $smb1RegVal = [int]$pSmb.SMB1 }
                    if ($null -eq $smbServerSignRequired -and $null -ne $pSmb.PSObject.Properties["RequireSecuritySignature"] -and $null -ne $pSmb.RequireSecuritySignature) {
                        $smbServerSignRequired = ([int]$pSmb.RequireSecuritySignature -eq 1)
                    }
                    if ($null -eq $smbServerSignEnabled -and $null -ne $pSmb.PSObject.Properties["EnableSecuritySignature"] -and $null -ne $pSmb.EnableSecuritySignature) {
                        $smbServerSignEnabled = ([int]$pSmb.EnableSecuritySignature -eq 1)
                    }
                }
            }
        } catch {}
        try {
            $smbCliKey = "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters"
            if (Test-Path -LiteralPath $smbCliKey) {
                $pSmbC = Get-ItemProperty -LiteralPath $smbCliKey -ErrorAction SilentlyContinue
                if ($null -ne $pSmbC) {
                    if ($null -eq $smbClientSignRequired -and $null -ne $pSmbC.PSObject.Properties["RequireSecuritySignature"] -and $null -ne $pSmbC.RequireSecuritySignature) {
                        $smbClientSignRequired = ([int]$pSmbC.RequireSecuritySignature -eq 1)
                    }
                    if ($null -eq $smbClientSignEnabled -and $null -ne $pSmbC.PSObject.Properties["EnableSecuritySignature"] -and $null -ne $pSmbC.EnableSecuritySignature) {
                        $smbClientSignEnabled = ([int]$pSmbC.EnableSecuritySignature -eq 1)
                    }
                }
            }
        } catch {}
        if ($null -eq $smbServerSignRequired) { $smbServerSignRequired = $false }
        if ($null -eq $smbClientSignRequired) { $smbClientSignRequired = $false }
        $smbSigningCompliant = ($smbServerSignRequired -eq $true -and $smbClientSignRequired -eq $true)
        try {
            $drvSmb1 = Get-Service -Name "mrxsmb10" -ErrorAction SilentlyContinue
            if ($drvSmb1) { $smb1DriverState = "$($drvSmb1.Status)/$($drvSmb1.StartType)" }
        } catch {}
        $smb1Active = (($smb1ServerEnabled -eq $true) -or ($smb1RegVal -eq 1) -or ($smb1DriverState -match '^Running'))

        # D. Partages ouverts (controle cle Workgroup)
        $openShares  = New-Object System.Collections.Generic.List[object]
        $riskyShares = New-Object System.Collections.Generic.List[object]
        $sharesCollected = $false
        try {
            $smbShares = @(Get-SmbShare -ErrorAction Stop | Where-Object {
                $_.Name -notin @("IPC$", "ADMIN$", "print$") -and ($_.Name -notmatch '^[A-Za-z]\$$')
            })
            foreach ($sh in $smbShares) {
                $accList = New-Object System.Collections.Generic.List[string]
                $isEveryone = $false
                $isFullOpen = $false
                try {
                    $acls = @(Get-SmbShareAccess -Name $sh.Name -ErrorAction SilentlyContinue)
                    foreach ($a in $acls) {
                        $acct = [string]$a.AccountName
                        $rgt  = [string]$a.AccessRight
                        $accList.Add("${acct}:${rgt}")
                        if ($acct -match '(?i)(everyone|tout le monde|anonymous|invit|guest|authenticated users|utilisateurs authentifi)') {
                            $isEveryone = $true
                            if ($rgt -match '(?i)(full|change)') { $isFullOpen = $true }
                        }
                    }
                } catch {}
                $shObj = [PSCustomObject]@{
                    Name        = [string]$sh.Name
                    Path        = [string]$sh.Path
                    Description = [string]$sh.Description
                    Access      = ($accList -join "; ")
                    WideOpen    = $isEveryone
                    WritableAll = $isFullOpen
                }
                $openShares.Add($shObj)
                if ($isEveryone) { $riskyShares.Add($shObj) }
            }
            $sharesCollected = $true
        } catch {}
        if (-not $sharesCollected) {
            try {
                $wmiSh = @(Get-CimInstance -ClassName Win32_Share -ErrorAction SilentlyContinue | Where-Object {
                    $_.Type -eq 0 -and $_.Name -notmatch '\$$'
                })
                foreach ($ws in $wmiSh) {
                    $openShares.Add([PSCustomObject]@{
                        Name        = [string]$ws.Name
                        Path        = [string]$ws.Path
                        Description = [string]$ws.Description
                        Access      = "ACL non lue (WMI)"
                        WideOpen    = $false
                        WritableAll = $false
                    })
                }
            } catch {}
        }

        # E. Administrateurs locaux (SID S-1-5-32-544 : comptes inattendus/hors standard + compte Invite actif, lecture seule)
        $adminGroupName = "Administrateurs"
        try {
            $sid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
            $nt  = $sid.Translate([System.Security.Principal.NTAccount]).Value
            $adminGroupName = ($nt -split '\\')[-1]
        } catch {}

        $localAdmins           = New-Object System.Collections.Generic.List[string]
        $unexpectedLocalAdmins = New-Object System.Collections.Generic.List[string]
        $stdAdminNameRegex     = '(?i)^(Administrator|Administrateur|Domain Admins|Admins du domaine|Enterprise Admins|Administrateurs de l''entreprise|SYSTEM)$'
        $adminsOk = $false
        try {
            $mems = @(Get-LocalGroupMember -Name $adminGroupName -ErrorAction Stop)
            foreach ($m in $mems) {
                $rawName   = [string]$m.Name
                $shortName = ($rawName -split '\\')[-1]
                $sidStr    = if ($m.SID) { [string]$m.SID.Value } else { "" }
                $lbl = if ($m.PrincipalSource) { "$rawName [$($m.PrincipalSource)]" } else { $rawName }
                $localAdmins.Add($lbl)
                $isStd = ($sidStr -match '-(500|512|519)$') -or ($shortName -match $stdAdminNameRegex)
                if (-not $isStd) { $unexpectedLocalAdmins.Add($lbl) }
            }
            $adminsOk = $true
        } catch {}
        if (-not $adminsOk) {
            try {
                $grpAdsi = [ADSI]"WinNT://./$adminGroupName,group"
                $memsAdsi = @($grpAdsi.Invoke("Members"))
                foreach ($ma in $memsAdsi) {
                    $mName = ""
                    try { $mName = $ma.GetType().InvokeMember("Name", 'GetProperty', $null, $ma, $null) } catch {}
                    $mAdsPath = ""
                    try { $mAdsPath = $ma.GetType().InvokeMember("AdsPath", 'GetProperty', $null, $ma, $null) } catch {}
                    $entryLbl = ""
                    if ($mAdsPath -match 'WinNT://([^/]+)/([^/]+)$') {
                        $entryLbl = "$($Matches[1])\$($Matches[2])"
                    } elseif (-not [string]::IsNullOrWhiteSpace($mName)) {
                        $entryLbl = [string]$mName
                    }
                    if (-not [string]::IsNullOrWhiteSpace($entryLbl)) {
                        $localAdmins.Add($entryLbl)
                        $shortN = ($entryLbl -split '\\')[-1]
                        if ($shortN -notmatch $stdAdminNameRegex) { $unexpectedLocalAdmins.Add($entryLbl) }
                    }
                }
            } catch {}
        }
        $excessiveAdmins = (($localAdmins.Count -gt 3) -or ((-not $partOfDomain) -and ($localAdmins.Count -gt 2)))

        # Compte Invite (RID -501 : Guest / Invite)
        $guestAccountName    = "Invite/Guest"
        $guestAccountEnabled = $null
        try {
            $gUser = Get-LocalUser -ErrorAction Stop | Where-Object { ($_.SID -and $_.SID.Value -like '*-501') -or ($_.Name -match '(?i)^(Guest|Invit)') } | Select-Object -First 1
            if ($gUser) {
                $guestAccountName    = [string]$gUser.Name
                $guestAccountEnabled = [bool]$gUser.Enabled
            }
        } catch {
            try {
                $gCim = Get-CimInstance -ClassName Win32_UserAccount -Filter "LocalAccount=True" -ErrorAction Stop | Where-Object { $_.SID -like '*-501' } | Select-Object -First 1
                if ($gCim) {
                    $guestAccountName    = [string]$gCim.Name
                    $guestAccountEnabled = (-not [bool]$gCim.Disabled)
                }
            } catch {
                foreach ($candGuest in @("Invité", "Guest", "Invite")) {
                    try {
                        $gAdsi = [ADSI]"WinNT://./$candGuest,user"
                        if ($gAdsi -and $gAdsi.UserFlags) {
                            $uf = [int]$gAdsi.UserFlags.Value
                            $guestAccountName    = $candGuest
                            $guestAccountEnabled = (($uf -band 2) -eq 0)
                            break
                        }
                    } catch {}
                }
            }
        }

        # E-bis. Controle de compte utilisateur (UAC — lecture seule registre)
        $uacEnabled       = $null
        $uacConsentAdmin  = $null
        $uacSecureDesktop = $null
        $uacStatus        = "Inconnu"
        try {
            $uacKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
            if (Test-Path -LiteralPath $uacKey) {
                $pUac = Get-ItemProperty -LiteralPath $uacKey -ErrorAction SilentlyContinue
                if ($null -ne $pUac) {
                    if ($null -ne $pUac.PSObject.Properties["EnableLUA"] -and $null -ne $pUac.EnableLUA) {
                        $uacEnabled = ([int]$pUac.EnableLUA -eq 1)
                    }
                    if ($null -ne $pUac.PSObject.Properties["ConsentPromptBehaviorAdmin"] -and $null -ne $pUac.ConsentPromptBehaviorAdmin) {
                        $uacConsentAdmin = [int]$pUac.ConsentPromptBehaviorAdmin
                    }
                    if ($null -ne $pUac.PSObject.Properties["PromptOnSecureDesktop"] -and $null -ne $pUac.PromptOnSecureDesktop) {
                        $uacSecureDesktop = ([int]$pUac.PromptOnSecureDesktop -eq 1)
                    }
                }
            }
        } catch {}
        if ($uacEnabled -eq $false) {
            $uacStatus = "CRITIQUE"
        } elseif ($uacEnabled -eq $true -and $uacConsentAdmin -eq 0) {
            $uacStatus = "ALERTE"
        } elseif ($uacEnabled -eq $true) {
            $uacStatus = "OK"
        }

        # F. Windows Defender & BitLocker (controles cles Workgroup)
        $defPresent  = $false
        $defRt       = $null
        $defAv       = $null
        $defTamper   = $null
        $defSigAge   = -1
        $defStatus   = "Inconnu"
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            if ($mp) {
                $defPresent = $true
                $defRt      = [bool]$mp.RealTimeProtectionEnabled
                $defAv      = [bool]$mp.AntivirusEnabled
                if ($mp.PSObject.Properties["IsTamperProtected"]) { $defTamper = [bool]$mp.IsTamperProtected }
                if ($null -ne $mp.AntivirusSignatureAge) { $defSigAge = [int]$mp.AntivirusSignatureAge }
                if (-not $defRt -or -not $defAv) {
                    $defStatus = "CRITIQUE"
                } elseif ($defSigAge -gt 7) {
                    $defStatus = "ALERTE"
                } else {
                    $defStatus = "OK"
                }
            }
        } catch {
            try {
                $wdSvc = Get-Service -Name "WinDefend" -ErrorAction SilentlyContinue
                if ($wdSvc) {
                    $defPresent = $true
                    $defStatus  = if ($wdSvc.Status -eq "Running") { "OK" } else { "ALERTE" }
                }
            } catch {}
        }

        $blOsStatus = "Inconnu"
        $blProtStat = "Inconnu"
        $blEncPct   = -1
        $blVolumes  = New-Object System.Collections.Generic.List[object]
        $blCollected = $false
        try {
            $bvs = @(Get-BitLockerVolume -ErrorAction Stop)
            foreach ($bv in $bvs) {
                $mpMount = [string]$bv.MountPoint
                $vStat   = [string]$bv.VolumeStatus
                $pStat   = [string]$bv.ProtectionStatus
                $pct     = [int]$bv.EncryptionPercentage
                $blVolumes.Add([PSCustomObject]@{
                    MountPoint           = $mpMount
                    VolumeStatus         = $vStat
                    ProtectionStatus     = $pStat
                    EncryptionPercentage = $pct
                })
                if ($mpMount -ieq $env:SystemDrive -or $mpMount -ieq "C:") {
                    $blProtStat = $pStat
                    $blEncPct   = $pct
                    if ($pStat -match '^(On|1)$' -and $pct -ge 99) {
                        $blOsStatus = "Chiffre"
                    } elseif ($vStat -match 'FullyEncrypted|EncryptionInProgress' -and $pStat -match '^(Off|0)$') {
                        $blOsStatus = "Suspendu"
                    } else {
                        $blOsStatus = "NonChiffre"
                    }
                }
            }
            $blCollected = $true
        } catch {}
        if (-not $blCollected) {
            try {
                $wmiBl = Get-CimInstance -Namespace "root\CIMV2\Security\MicrosoftVolumeEncryption" -ClassName "Win32_EncryptableVolume" -ErrorAction Stop | Where-Object { $_.DriveLetter -ieq $env:SystemDrive } | Select-Object -First 1
                if ($wmiBl) {
                    $psCode = [int]$wmiBl.ProtectionStatus
                    $blProtStat = switch ($psCode) { 1 { "On" } 2 { "Unknown" } default { "Off" } }
                    $blOsStatus = if ($psCode -eq 1) { "Chiffre" } else { "NonChiffre" }
                }
            } catch {}
        }

        # G. RDP expose (registre + NLA + service TermService + port)
        $rdpEnabled = $false
        $rdpNla     = $null
        $rdpPort    = 3389
        $rdpSvcRun  = $false
        try {
            $tsKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server"
            if (Test-Path -LiteralPath $tsKey) {
                $pTs = Get-ItemProperty -LiteralPath $tsKey -Name "fDenyTSConnections" -ErrorAction SilentlyContinue
                if ($null -ne $pTs -and $null -ne $pTs.fDenyTSConnections) {
                    $rdpEnabled = ([int]$pTs.fDenyTSConnections -eq 0)
                }
            }
            $rdpTcpKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp"
            if (Test-Path -LiteralPath $rdpTcpKey) {
                $pRdp = Get-ItemProperty -LiteralPath $rdpTcpKey -ErrorAction SilentlyContinue
                if ($pRdp) {
                    if ($null -ne $pRdp.UserAuthentication) { $rdpNla = ([int]$pRdp.UserAuthentication -eq 1) }
                    if ($null -ne $pRdp.PortNumber)         { $rdpPort = [int]$pRdp.PortNumber }
                }
            }
            $tsSvc = Get-Service -Name "TermService" -ErrorAction SilentlyContinue
            if ($tsSvc -and $tsSvc.Status -eq "Running") { $rdpSvcRun = $true }
        } catch {}

        $rdpRisk = "OK"
        if ($rdpEnabled) {
            if ($rdpNla -eq $false -or $hasPublicProfile) {
                $rdpRisk = "CRITIQUE"
            } elseif (-not $partOfDomain) {
                $rdpRisk = "ALERTE"
            } else {
                $rdpRisk = "INFO"
            }
        }

        # H. Services risques exposes (lecture seule)
        $riskyDefs = @(
            @{ Name = "RemoteRegistry"; Risk = "ELEVE";    Note = "Registre a distance" },
            @{ Name = "TlntSvr";        Risk = "CRITIQUE"; Note = "Serveur Telnet non chiffre" },
            @{ Name = "FTPSVC";         Risk = "ELEVE";    Note = "Serveur FTP" },
            @{ Name = "SNMP";           Risk = "ELEVE";    Note = "SNMP (v1/v2c potentiel)" },
            @{ Name = "WinRM";          Risk = "MODERE";   Note = "Gestion a distance WinRM" },
            @{ Name = "TermService";    Risk = "MODERE";   Note = "Bureau a distance (RDP)" },
            @{ Name = "Spooler";        Risk = "MODERE";   Note = "Spouleur d'impression" },
            @{ Name = "SSDPSRV";        Risk = "MODERE";   Note = "Decouverte SSDP/UPnP" },
            @{ Name = "upnphost";       Risk = "MODERE";   Note = "Hote de peripherique UPnP" },
            @{ Name = "Browser";        Risk = "ELEVE";    Note = "Explorateur NetBIOS" },
            @{ Name = "lltdsvc";        Risk = "MODERE";   Note = "Cartographie reseau LLTD" }
        )
        $riskyRunning = New-Object System.Collections.Generic.List[object]
        foreach ($rd in $riskyDefs) {
            try {
                $sv = Get-Service -Name $rd.Name -ErrorAction SilentlyContinue
                if ($sv -and ($sv.Status -eq "Running" -or ($rd.Risk -in @("CRITIQUE","ELEVE") -and $sv.StartType -eq "Automatic"))) {
                    $riskyRunning.Add([PSCustomObject]@{
                        Name      = $rd.Name
                        Status    = [string]$sv.Status
                        StartType = [string]$sv.StartType
                        Risk      = $rd.Risk
                        Note      = $rd.Note
                    })
                }
            } catch {}
        }

        # I. Statut Windows Update / WSUS (lecture seule)
        $wuSvcStatus = "Introuvable"; $wuSvcStart = ""
        try {
            $wus = Get-Service -Name "wuauserv" -ErrorAction SilentlyContinue
            if ($wus) { $wuSvcStatus = [string]$wus.Status; $wuSvcStart = [string]$wus.StartType }
        } catch {}

        $wsusServer = ""; $useWsus = $false; $noAutoUpdate = $false; $auOptions = $null
        try {
            $wuPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
            if (Test-Path -LiteralPath $wuPol) {
                $pWu = Get-ItemProperty -LiteralPath $wuPol -ErrorAction SilentlyContinue
                if ($pWu -and $pWu.WUServer) { $wsusServer = [string]$pWu.WUServer }
            }
            $wuAu = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
            if (Test-Path -LiteralPath $wuAu) {
                $pAu = Get-ItemProperty -LiteralPath $wuAu -ErrorAction SilentlyContinue
                if ($pAu) {
                    if ($null -ne $pAu.UseWUServer)  { $useWsus = ([int]$pAu.UseWUServer -eq 1) }
                    if ($null -ne $pAu.NoAutoUpdate) { $noAutoUpdate = ([int]$pAu.NoAutoUpdate -eq 1) }
                    if ($null -ne $pAu.AUOptions)    { $auOptions = [int]$pAu.AUOptions }
                }
            }
        } catch {}

        $rebootPending = (Test-Path -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired")
        $lastKbId = "Aucun"; $lastKbDate = ""; $lastKbAgeDays = -1
        try {
            $hf = Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
            if ($hf) {
                $lastKbId      = [string]$hf.HotFixID
                $lastKbDate    = $hf.InstalledOn.ToString("yyyy-MM-dd")
                $lastKbAgeDays = [int]([DateTime]::Now - $hf.InstalledOn).TotalDays
            }
        } catch {}

        # J. Calcul des constats (Findings) et du score securite poste (/100)
        $findings = New-Object System.Collections.Generic.List[object]
        $score = 100

        if ($fwDisabled.Count -gt 0) {
            $score -= 20
            $findings.Add([PSCustomObject]@{ Code = "FW_DISABLED"; Severity = "CRITIQUE"; Category = "Pare-feu"; Title = "Profil(s) Pare-feu Windows desactive(s)"; Detail = ($fwDisabled -join ", "); WorkgroupSpecific = $false })
        }
        if ($smb1Active) {
            $score -= 20
            $findings.Add([PSCustomObject]@{ Code = "SMB1_ACTIVE"; Severity = "CRITIQUE"; Category = "Reseau"; Title = "Protocole obsolete SMBv1 actif"; Detail = "ServerCfg=$smb1ServerEnabled, RegSMB1=$smb1RegVal, Driver=$smb1DriverState"; WorkgroupSpecific = $false })
        }
        if (-not $smbSigningCompliant) {
            $score -= 8
            $findings.Add([PSCustomObject]@{ Code = "SMB_SIGNING_NOT_REQUIRED"; Severity = "ALERTE"; Category = "Reseau"; Title = "Signature SMB non exigee (Serveur=$smbServerSignRequired, Client=$smbClientSignRequired)"; Detail = "Exiger RequireSecuritySignature protege les echanges de fichiers contre l'interception et le relais NTLM."; WorkgroupSpecific = $false })
        }
        if ($hasPublicProfile) {
            $score -= 10
            $findings.Add([PSCustomObject]@{ Code = "NET_PROFILE_PUBLIC"; Severity = "ALERTE"; Category = "Reseau"; Title = "Profil reseau en mode Public"; Detail = "Une carte reseau est classee Public (Public = plus sur hors bureau, Prive requis pour administration LAN)."; WorkgroupSpecific = $true })
        }
        if ($riskyShares.Count -gt 0) {
            $score -= 15
            $shNames = (@($riskyShares | ForEach-Object { $_.Name }) -join ", ")
            $findings.Add([PSCustomObject]@{ Code = "SHARES_WIDE_OPEN"; Severity = "CRITIQUE"; Category = "Partages"; Title = "Partage(s) SMB ouvert(s) a Everyone / Tout le monde"; Detail = $shNames; WorkgroupSpecific = $true })
        }
        if ($guestAccountEnabled -eq $true) {
            $score -= 15
            $findings.Add([PSCustomObject]@{ Code = "GUEST_ACCOUNT_ENABLED"; Severity = "CRITIQUE"; Category = "Identite"; Title = "Compte local Invite ($guestAccountName) actif"; Detail = "Le compte Invite integre (RID 501) est active et doit etre desactive immediatement."; WorkgroupSpecific = $false })
        }
        if ($unexpectedLocalAdmins.Count -gt 0) {
            $score -= 8
            $findings.Add([PSCustomObject]@{ Code = "LOCAL_ADMINS_UNEXPECTED"; Severity = "ALERTE"; Category = "Identite"; Title = "Compte(s) hors standard dans Administrateurs locaux ($($unexpectedLocalAdmins.Count))"; Detail = ($unexpectedLocalAdmins -join "; "); WorkgroupSpecific = $false })
        }
        if ($excessiveAdmins) {
            $score -= 5
            $findings.Add([PSCustomObject]@{ Code = "LOCAL_ADMINS_EXCESS"; Severity = "ALERTE"; Category = "Identite"; Title = "Nombre eleve d'administrateurs locaux ($($localAdmins.Count))"; Detail = ($localAdmins -join "; "); WorkgroupSpecific = $true })
        }
        if ($uacStatus -eq "CRITIQUE") {
            $score -= 15
            $findings.Add([PSCustomObject]@{ Code = "UAC_DISABLED"; Severity = "CRITIQUE"; Category = "Systeme"; Title = "Controle de compte utilisateur (UAC) desactive (EnableLUA=0)"; Detail = "Reactiver EnableLUA=1 pour bloquer les elevations silencieuses de malwares."; WorkgroupSpecific = $false })
        } elseif ($uacStatus -eq "ALERTE") {
            $score -= 8
            $findings.Add([PSCustomObject]@{ Code = "UAC_WEAK"; Severity = "ALERTE"; Category = "Systeme"; Title = "UAC affaibli : elevation silencieuse sans invite (ConsentPromptBehaviorAdmin=0)"; Detail = "Recommande : ConsentPromptBehaviorAdmin=5 et PromptOnSecureDesktop=1."; WorkgroupSpecific = $false })
        }
        if ($defStatus -eq "CRITIQUE") {
            $score -= 20
            $findings.Add([PSCustomObject]@{ Code = "DEFENDER_OFF"; Severity = "CRITIQUE"; Category = "Antivirus"; Title = "Windows Defender protection temps reel inactive"; Detail = "RealTime=$defRt, Antivirus=$defAv"; WorkgroupSpecific = $true })
        } elseif ($defStatus -eq "ALERTE") {
            $score -= 8
            $findings.Add([PSCustomObject]@{ Code = "DEFENDER_OUTDATED"; Severity = "ALERTE"; Category = "Antivirus"; Title = "Signatures Windows Defender anciennes ($defSigAge j)"; Detail = "Mettre a jour les definitions Defender."; WorkgroupSpecific = $true })
        }
        if ($blOsStatus -eq "NonChiffre") {
            $score -= 10
            $findings.Add([PSCustomObject]@{ Code = "BITLOCKER_OFF"; Severity = "ALERTE"; Category = "Chiffrement"; Title = "Volume systeme C: non chiffre par BitLocker"; Detail = "Protection=$blProtStat"; WorkgroupSpecific = $true })
        } elseif ($blOsStatus -eq "Suspendu") {
            $score -= 8
            $findings.Add([PSCustomObject]@{ Code = "BITLOCKER_SUSPENDED"; Severity = "ALERTE"; Category = "Chiffrement"; Title = "Protection BitLocker suspendue sur C:"; Detail = "Reprendre la protection BitLocker."; WorkgroupSpecific = $true })
        }
        if ($rdpRisk -eq "CRITIQUE") {
            $score -= 15
            $findings.Add([PSCustomObject]@{ Code = "RDP_EXPOSED_NO_NLA"; Severity = "CRITIQUE"; Category = "AccesDistant"; Title = "RDP expose sans NLA ou sur profil Public (port $rdpPort)"; Detail = "RdpEnabled=$rdpEnabled, NLA=$rdpNla, PublicProfile=$hasPublicProfile"; WorkgroupSpecific = $true })
        } elseif ($rdpRisk -eq "ALERTE") {
            $score -= 7
            $findings.Add([PSCustomObject]@{ Code = "RDP_EXPOSED_WG"; Severity = "ALERTE"; Category = "AccesDistant"; Title = "RDP actif sur poste Workgroup (port $rdpPort)"; Detail = "Verifier la necessite metier et restreindre le pare-feu par IP/VPN."; WorkgroupSpecific = $true })
        }
        if ($wuSvcStart -eq "Disabled" -or $noAutoUpdate) {
            $score -= 10
            $findings.Add([PSCustomObject]@{ Code = "WU_DISABLED"; Severity = "ALERTE"; Category = "MisesAJour"; Title = "Windows Update desactive"; Detail = "wuauserv=$wuSvcStatus/$wuSvcStart, NoAutoUpdate=$noAutoUpdate"; WorkgroupSpecific = $false })
        } elseif ($lastKbAgeDays -gt 60) {
            $score -= 7
            $findings.Add([PSCustomObject]@{ Code = "WU_STALE"; Severity = "ALERTE"; Category = "MisesAJour"; Title = "Derniere mise a jour Windows ancienne ($lastKbAgeDays j)"; Detail = "$lastKbId ($lastKbDate)"; WorkgroupSpecific = $false })
        }
        $highRiskSvcs = @($riskyRunning | Where-Object { $_.Risk -in @("CRITIQUE","ELEVE") })
        if ($highRiskSvcs.Count -gt 0) {
            $score -= 10
            $findings.Add([PSCustomObject]@{ Code = "RISKY_SERVICES"; Severity = "ALERTE"; Category = "Services"; Title = "Service(s) a risque actif(s)"; Detail = (@($highRiskSvcs | ForEach-Object { $_.Name }) -join ", "); WorkgroupSpecific = $false })
        }
        $score = [Math]::Max(0, [Math]::Min(100, $score))

        return [PSCustomObject]@{
            SchemaVersion            = "DiagTrame.AuditNode.v1"
            CollectedAt              = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
            Reachable                = $true
            Transport                = "Local"
            Error                    = ""
            HostName                 = $hostName
            EnvironmentMode          = $envMode
            Domain                   = $domainName
            Workgroup                = $workgroup
            PartOfDomain             = $partOfDomain
            OsCaption                = $osCaption
            OsBuild                  = $osBuild
            OsArchitecture           = $osArch
            UptimeDays               = $uptimeDays
            IPv4Addresses            = $ipv4List.ToArray()
            NetworkProfiles          = $netProfiles.ToArray()
            HasPublicProfile         = $hasPublicProfile
            FirewallProfiles         = $fwProfiles.ToArray()
            FirewallDisabled         = $fwDisabled.ToArray()
            Smb1Active               = $smb1Active
            Smb1ServerEnabled        = $smb1ServerEnabled
            Smb1RegVal               = $smb1RegVal
            Smb1DriverState          = $smb1DriverState
            SmbServerSignRequired    = $smbServerSignRequired
            SmbServerSignEnabled     = $smbServerSignEnabled
            SmbClientSignRequired    = $smbClientSignRequired
            SmbClientSignEnabled     = $smbClientSignEnabled
            SmbSigningCompliant      = $smbSigningCompliant
            OpenShares               = $openShares.ToArray()
            RiskyShares              = $riskyShares.ToArray()
            RiskyShareCount          = $riskyShares.Count
            AdminGroupName           = $adminGroupName
            LocalAdmins              = $localAdmins.ToArray()
            LocalAdminCount          = $localAdmins.Count
            UnexpectedLocalAdmins    = $unexpectedLocalAdmins.ToArray()
            UnexpectedLocalAdminCount = $unexpectedLocalAdmins.Count
            ExcessiveAdmins          = $excessiveAdmins
            GuestAccountName         = $guestAccountName
            GuestAccountEnabled      = $guestAccountEnabled
            UacEnabled               = $uacEnabled
            UacConsentBehaviorAdmin  = $uacConsentAdmin
            UacSecureDesktop         = $uacSecureDesktop
            UacStatus                = $uacStatus
            DefenderPresent          = $defPresent
            DefenderRealTimeEnabled  = $defRt
            DefenderAntivirusEnabled = $defAv
            DefenderTamperProtection = $defTamper
            DefenderSignatureAgeDays = $defSigAge
            DefenderStatus           = $defStatus
            BitLockerOsStatus        = $blOsStatus
            BitLockerProtectionStatus = $blProtStat
            BitLockerEncryptionPct   = $blEncPct
            BitLockerVolumes         = $blVolumes.ToArray()
            RdpEnabled               = $rdpEnabled
            RdpNlaRequired           = $rdpNla
            RdpPort                  = $rdpPort
            RdpServiceRunning        = $rdpSvcRun
            RdpExposedRisk           = $rdpRisk
            RiskyServices            = $riskyRunning.ToArray()
            WuServiceStatus          = $wuSvcStatus
            WuServiceStart           = $wuSvcStart
            WsusEnabled              = $useWsus
            WsusServer               = $wsusServer
            NoAutoUpdate             = $noAutoUpdate
            AuOptions                = $auOptions
            RebootPending            = $rebootPending
            LastKbId                 = $lastKbId
            LastKbDate               = $lastKbDate
            LastKbAgeDays            = $lastKbAgeDays
            SecurityScore            = $score
            Findings                 = $findings.ToArray()
        }
    }
}

function Format-DiagTrameFleetSummaryText {
    param(
        [object[]]$Hosts,
        [string]$EnvironmentMode = "Workgroup",
        [int]$AverageScore = 0,
        $AdSecurityHygiene = $null
    )
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("AUDIT PARC DIAGTRAME (LECTURE SEULE | MODE: $EnvironmentMode | SCORE MOYEN: $AverageScore/100) — $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    [void]$sb.AppendLine("Nombre d'hotes audites : $(@($Hosts).Count)")
    foreach ($h in @($Hosts)) {
        [void]$sb.AppendLine("")
        if (-not $h.Reachable) {
            [void]$sb.AppendLine("[HOTE: $($h.HostName)] INJOIGNABLE — $($h.Error)")
            continue
        }
        $domTag = if ($h.PartOfDomain) { "Domaine AD: $($h.Domain)" } else { "Workgroup: $($h.Domain)" }
        $scTxt  = if ($h.PSObject.Properties["SecurityScore"]) { "$($h.SecurityScore)/100" } else { "N/A" }
        [void]$sb.AppendLine("[HOTE: $($h.HostName)] ($domTag | OS: $($h.OsCaption) Build $($h.OsBuild) | Mode: $($h.Transport) | Score: $scTxt)")

        if ($h.PSObject.Properties["NetworkProfiles"] -and @($h.NetworkProfiles).Count -gt 0) {
            $npStr = (@($h.NetworkProfiles | ForEach-Object { "$($_.InterfaceAlias)=$($_.NetworkCategory)" }) -join ", ")
            [void]$sb.AppendLine("  - Profils reseau : $npStr$(if ($h.HasPublicProfile) { ' [ALERTE: Profil Public]' })")
        }
        $fwStr = if (@($h.FirewallProfiles).Count -gt 0) {
            (@($h.FirewallProfiles | ForEach-Object { "$($_.Name)=$(if ($_.Enabled) { 'ON' } else { 'OFF' })" }) -join ", ")
        } else { "Non releve" }
        [void]$sb.AppendLine("  - Pare-feu Windows : $fwStr | Desactives: $(if (@($h.FirewallDisabled).Count -gt 0) { $h.FirewallDisabled -join ', ' } else { 'Aucun' })")
        [void]$sb.AppendLine("  - SMBv1 : $(if ($h.Smb1Active) { 'ACTIF (CRITIQUE)' } else { 'Inactif' }) (ServerCfg=$($h.Smb1ServerEnabled), RegSMB1=$($h.Smb1RegVal), Driver=$($h.Smb1DriverState))")
        if ($h.PSObject.Properties["SmbSigningCompliant"]) {
            $smbSignLbl = if ($h.SmbSigningCompliant) { "Conforme (Serveur=Requis, Client=Requis)" } else { "ALERTE (Serveur=$($h.SmbServerSignRequired), Client=$($h.SmbClientSignRequired))" }
            [void]$sb.AppendLine("  - Signature SMB (RequireSecuritySignature) : $smbSignLbl")
        }
        if ($h.PSObject.Properties["OpenShares"]) {
            $shOpenCnt = @($h.OpenShares).Count
            $shRiskCnt = if ($h.PSObject.Properties["RiskyShareCount"]) { [int]$h.RiskyShareCount } else { @($h.RiskyShares).Count }
            $shDetail  = if ($shRiskCnt -gt 0) { " | EXPOSES Everyone: " + ((@($h.RiskyShares | ForEach-Object { $_.Name }) -join ", ")) } else { "" }
            [void]$sb.AppendLine("  - Partages SMB non-admin : $shOpenCnt partage(s)$shDetail")
        }
        $admStr = if (@($h.LocalAdmins).Count -gt 0) { "$(@($h.LocalAdmins).Count) membre(s): " + ($h.LocalAdmins -join "; ") } else { "Non releve" }
        $unexpTxt = if ($h.PSObject.Properties["UnexpectedLocalAdmins"] -and @($h.UnexpectedLocalAdmins).Count -gt 0) { " | Hors standard: $(@($h.UnexpectedLocalAdmins).Count)" } else { "" }
        $guestTxt = if ($h.PSObject.Properties["GuestAccountEnabled"]) { " | Invite($($h.GuestAccountName))=$(if ($h.GuestAccountEnabled -eq $true) { 'ACTIF (CRITIQUE)' } elseif ($h.GuestAccountEnabled -eq $false) { 'Desactive' } else { 'Inconnu' })" } else { "" }
        [void]$sb.AppendLine("  - Administrateurs locaux ($($h.AdminGroupName)) : $admStr$unexpTxt$guestTxt")
        if ($h.PSObject.Properties["UacStatus"]) {
            [void]$sb.AppendLine("  - UAC : $($h.UacStatus) (EnableLUA=$($h.UacEnabled), ConsentAdmin=$($h.UacConsentBehaviorAdmin), SecureDesktop=$($h.UacSecureDesktop))")
        }
        if ($h.PSObject.Properties["DefenderStatus"]) {
            [void]$sb.AppendLine("  - Defender / BitLocker : Defender=$($h.DefenderStatus) (RT=$($h.DefenderRealTimeEnabled), SigAge=$($h.DefenderSignatureAgeDays)j) | BitLocker C:=$($h.BitLockerOsStatus)")
        }
        if ($h.PSObject.Properties["RdpEnabled"]) {
            [void]$sb.AppendLine("  - RDP : Actif=$($h.RdpEnabled) (Port=$($h.RdpPort), NLA=$($h.RdpNlaRequired), Risque=$($h.RdpExposedRisk))")
        }
        $svcStr = if (@($h.RiskyServices).Count -gt 0) {
            (@($h.RiskyServices | ForEach-Object { "$($_.Name)[$($_.Status)/$($_.Risk)]" }) -join ", ")
        } else { "Aucun" }
        [void]$sb.AppendLine("  - Services risques : $svcStr")
        $wsusStr = if ($h.WsusEnabled) { "WSUS ($($h.WsusServer))" } else { "Windows Update direct" }
        $kbStr   = if ($h.LastKbDate) { "$($h.LastKbId) le $($h.LastKbDate) ($($h.LastKbAgeDays)j)" } else { $h.LastKbId }
        [void]$sb.AppendLine("  - Windows Update : wuauserv=$($h.WuServiceStatus)/$($h.WuServiceStart) | $wsusStr | Reboot=$($h.RebootPending) | Derniere MAJ=$kbStr")
    }
    if ($null -ne $AdSecurityHygiene -and $AdSecurityHygiene.InDomain) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("[HYGIENE ACTIVE DIRECTORY — LDAP SANS RSAT] ($($AdSecurityHygiene.DomainName))")
        [void]$sb.AppendLine("  - Comptes actifs analyses : $($AdSecurityHygiene.TotalEnabledUsers)")
        [void]$sb.AppendLine("  - Comptes AD inactifs (> $($AdSecurityHygiene.InactiveThresholdDays) j) : $($AdSecurityHygiene.InactiveUsersCount)")
        [void]$sb.AppendLine("  - Mots de passe sans expiration (DONT_EXPIRE_PASSWORD) : $($AdSecurityHygiene.PwdNeverExpiresCount)")
    }
    return $sb.ToString().Trim()
}

function Invoke-DiagTrameFleetAudit {
    param(
        [string]$HostsInput = "",
        [string[]]$Hosts    = @(),
        [System.Management.Automation.PSCredential]$Credential = $null,
        [int]$RemoteTimeoutSec = 20,
        [switch]$IncludeImportedCollectes,
        [string]$CollectesDir  = ""
    )

    $targets = New-Object System.Collections.Generic.List[string]
    foreach ($hArg in @($Hosts)) {
        if (-not [string]::IsNullOrWhiteSpace($hArg)) {
            $c = $hArg.Trim()
            if (-not $targets.Contains($c)) { $targets.Add($c) }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($HostsInput)) {
        foreach ($tok in ($HostsInput -split '[,;\r\n\s]+')) {
            $clean = $tok.Trim()
            if (-not [string]::IsNullOrWhiteSpace($clean) -and (-not $targets.Contains($clean))) {
                $targets.Add($clean)
            }
        }
    }
    if ($targets.Count -eq 0 -and (-not $IncludeImportedCollectes)) {
        $targets.Add($env:COMPUTERNAME)
    }

    $probeSb = Get-DiagTrameNodeProbeScriptBlock
    $results = New-Object System.Collections.Generic.List[object]

    foreach ($t in $targets) {
        $isLocal = ($t -ieq $env:COMPUTERNAME -or $t -ieq "localhost" -or $t -eq "." -or $t -eq "127.0.0.1")
        if ($isLocal) {
            $rLoc = & $probeSb
            $rLoc.Transport = "Local"
            $results.Add($rLoc)
        } else {
            $remoteDone = $false
            $lastErr = ""
            # 1. WinRM lecture seule
            try {
                $sOpt = New-PSSessionOption -OpenTimeout 6000 -OperationTimeout ($RemoteTimeoutSec * 1000) -ErrorAction Stop
                $icParams = @{
                    ComputerName  = $t
                    ScriptBlock   = $probeSb
                    SessionOption = $sOpt
                    ErrorAction   = "Stop"
                }
                if ($null -ne $Credential) { $icParams["Credential"] = $Credential }
                $rWinRm = Invoke-Command @icParams
                if ($rWinRm) {
                    $rWinRm.Transport = "WinRM"
                    $results.Add($rWinRm)
                    $remoteDone = $true
                }
            } catch {
                $lastErr = $_.Exception.Message
            }

            # 2. Repli CIM/DCOM lecture seule si WinRM indisponible
            if (-not $remoteDone) {
                $cimSess = $null
                try {
                    $cOpt = New-CimSessionOption -Protocol Dcom
                    $cimParams = @{
                        ComputerName        = $t
                        SessionOption       = $cOpt
                        OperationTimeoutSec = 10
                        ErrorAction         = "Stop"
                    }
                    if ($null -ne $Credential) { $cimParams["Credential"] = $Credential }
                    $cimSess = New-CimSession @cimParams
                    $csR   = Get-CimInstance -CimSession $cimSess -ClassName Win32_ComputerSystem -ErrorAction Stop
                    $osR   = Get-CimInstance -CimSession $cimSess -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
                    $svcsR = @(Get-CimInstance -CimSession $cimSess -ClassName Win32_Service -ErrorAction SilentlyContinue)
                    $shR   = @(Get-CimInstance -CimSession $cimSess -ClassName Win32_Share -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 0 -and $_.Name -notmatch '\$$' })
                    $riskyNames = @("RemoteRegistry","TlntSvr","FTPSVC","SNMP","WinRM","TermService","Spooler","SSDPSRV","upnphost","Browser","lltdsvc")
                    $rRisky = New-Object System.Collections.Generic.List[object]
                    foreach ($s in $svcsR) {
                        if ($s.Name -in $riskyNames -and $s.State -eq "Running") {
                            $rRisky.Add([PSCustomObject]@{ Name = [string]$s.Name; Status = "Running"; StartType = [string]$s.StartMode; Risk = "MODERE"; Note = [string]$s.DisplayName })
                        }
                    }
                    $wuR = $svcsR | Where-Object { $_.Name -eq "wuauserv" } | Select-Object -First 1
                    $partDomR = [bool]$csR.PartOfDomain
                    $results.Add([PSCustomObject]@{
                        SchemaVersion            = "DiagTrame.AuditNode.v1"
                        CollectedAt              = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                        Reachable                = $true
                        Transport                = "CIM/DCOM"
                        Error                    = "WinRM indisponible (repli CIM partiel) : $lastErr"
                        HostName                 = if ($csR.Name) { [string]$csR.Name } else { $t }
                        EnvironmentMode          = if ($partDomR) { "DomainAD" } else { "Workgroup" }
                        Domain                   = [string]$csR.Domain
                        Workgroup                = if (-not $partDomR) { [string]$csR.Domain } else { "" }
                        PartOfDomain             = $partDomR
                        OsCaption                = if ($osR) { [string]$osR.Caption } else { "Windows" }
                        OsBuild                  = if ($osR) { [string]$osR.BuildNumber } else { "" }
                        NetworkProfiles          = @()
                        HasPublicProfile         = $false
                        FirewallProfiles         = @()
                        FirewallDisabled         = @()
                        Smb1Active               = $false
                        Smb1ServerEnabled        = $null
                        Smb1RegVal               = $null
                        Smb1DriverState          = "N/A (CIM)"
                        SmbServerSignRequired    = $null
                        SmbClientSignRequired    = $null
                        SmbSigningCompliant      = $null
                        OpenShares               = @($shR | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Path = [string]$_.Path; Description = [string]$_.Description; Access = "CIM"; WideOpen = $false; WritableAll = $false } })
                        RiskyShares              = @()
                        RiskyShareCount          = 0
                        AdminGroupName           = "Administrateurs"
                        LocalAdmins              = @()
                        LocalAdminCount          = 0
                        UnexpectedLocalAdmins    = @()
                        UnexpectedLocalAdminCount = 0
                        ExcessiveAdmins          = $false
                        GuestAccountName         = "Invite/Guest"
                        GuestAccountEnabled      = $null
                        UacEnabled               = $null
                        UacConsentBehaviorAdmin  = $null
                        UacSecureDesktop         = $null
                        UacStatus                = "N/A (CIM)"
                        DefenderPresent          = $false
                        DefenderRealTimeEnabled  = $null
                        DefenderSignatureAgeDays = -1
                        DefenderStatus           = "N/A (CIM)"
                        BitLockerOsStatus        = "N/A (CIM)"
                        RdpEnabled               = (@($rRisky | Where-Object { $_.Name -eq "TermService" }).Count -gt 0)
                        RdpNlaRequired           = $null
                        RdpPort                  = 3389
                        RdpExposedRisk           = "Inconnu"
                        RiskyServices            = $rRisky.ToArray()
                        WuServiceStatus          = if ($wuR) { [string]$wuR.State } else { "Inconnu" }
                        WuServiceStart           = if ($wuR) { [string]$wuR.StartMode } else { "" }
                        WsusEnabled              = $false
                        WsusServer               = ""
                        NoAutoUpdate             = $false
                        RebootPending            = $false
                        LastKbId                 = "N/A (CIM)"
                        LastKbDate               = ""
                        LastKbAgeDays            = -1
                        SecurityScore            = 70
                        Findings                 = @()
                    })
                    $remoteDone = $true
                } catch {
                    $lastErr = "WinRM: $lastErr | CIM: $($_.Exception.Message)"
                } finally {
                    if ($cimSess) { try { Remove-CimSession -CimSession $cimSess -ErrorAction SilentlyContinue } catch {} }
                }
            }

            if (-not $remoteDone) {
                $results.Add([PSCustomObject]@{
                    SchemaVersion    = "DiagTrame.AuditNode.v1"
                    CollectedAt      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                    Reachable        = $false
                    Transport        = "Injoignable"
                    Error            = $lastErr
                    HostName         = $t
                    EnvironmentMode  = "Inconnu"
                    Domain           = ""
                    PartOfDomain     = $false
                    OsCaption        = ""
                    OsBuild          = ""
                    NetworkProfiles  = @()
                    HasPublicProfile = $false
                    FirewallProfiles = @()
                    FirewallDisabled = @()
                    Smb1Active       = $false
                    OpenShares       = @()
                    RiskyShares      = @()
                    RiskyShareCount  = 0
                    AdminGroupName   = ""
                    LocalAdmins      = @()
                    LocalAdminCount  = 0
                    DefenderStatus   = "Inconnu"
                    BitLockerOsStatus = "Inconnu"
                    RdpEnabled       = $false
                    RdpExposedRisk   = "Inconnu"
                    RiskyServices    = @()
                    WuServiceStatus  = "Inconnu"
                    WsusEnabled      = $false
                    WsusServer       = ""
                    NoAutoUpdate     = $false
                    RebootPending    = $false
                    LastKbId         = ""
                    LastKbDate       = ""
                    LastKbAgeDays    = -1
                    SecurityScore    = 0
                    Findings         = @()
                })
            }
        }
    }

    # Fusion optionnelle des snapshots JSON collectes hors-ligne (Exports\Collectes\)
    if ($IncludeImportedCollectes) {
        $imported = Import-DiagTrameCollectesJson -CollectesDir $CollectesDir
        $seenHosts = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($r in $results) { [void]$seenHosts.Add([string]$r.HostName) }
        foreach ($ih in @($imported.Hosts)) {
            if (-not $seenHosts.Contains([string]$ih.HostName)) {
                $results.Add($ih)
                [void]$seenHosts.Add([string]$ih.HostName)
            }
        }
    }

    $reachableHosts = @($results | Where-Object { $_.Reachable })
    $domCount = @($reachableHosts | Where-Object { $_.PartOfDomain }).Count
    $wgCount  = @($reachableHosts | Where-Object { -not $_.PartOfDomain }).Count
    $globalMode = if ($domCount -gt 0 -and $wgCount -gt 0) { "Mixte" } elseif ($domCount -gt 0) { "DomainAD" } else { "Workgroup" }

    $avgScore = 0
    if ($reachableHosts.Count -gt 0) {
        $sum = 0
        foreach ($rh in $reachableHosts) {
            if ($rh.PSObject.Properties["SecurityScore"]) { $sum += [int]$rh.SecurityScore } else { $sum += 70 }
        }
        $avgScore = [int][Math]::Round($sum / $reachableHosts.Count)
    }

    # Sonde hygiene Active Directory (LDAP / DirectorySearcher sans RSAT) uniquement en mode Domaine AD
    $adHygiene = $null
    if ($globalMode -in @("DomainAD", "Mixte")) {
        try {
            $adHygiene = Get-DiagTrameAdSecurityHygiene -InactiveDays 90 -SkipIfWorkgroup
            if ($adHygiene -and $adHygiene.InDomain -and $adHygiene.ScorePenalty -gt 0 -and $reachableHosts.Count -gt 0) {
                $avgScore = [Math]::Max(0, $avgScore - [int]$adHygiene.ScorePenalty)
            }
        } catch {}
    }

    $rawSummary = Format-DiagTrameFleetSummaryText -Hosts $results.ToArray() -EnvironmentMode $globalMode -AverageScore $avgScore -AdSecurityHygiene $adHygiene

    return [PSCustomObject]@{
        Horodatage        = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        EnvironmentMode   = $globalMode
        DomainHostCount   = $domCount
        WorkgroupCount    = $wgCount
        AverageScore      = $avgScore
        Targets           = $targets.ToArray()
        Hosts             = $results.ToArray()
        AdSecurityHygiene = $adHygiene
        RawSummaryText    = $rawSummary
    }
}

# ------------------------------------------------------------------------------
# 4. MICRO-COLLECTEUR PORTABLE Collect-Node.ps1 + IMPORT MULTI-JSON (Exports\Collectes\)
# ------------------------------------------------------------------------------
function Export-DiagTrameCollectNodeScript {
    param(
        [string]$OutputPath = "",
        [switch]$IncludeBatchLauncher
    )

    $paths = Resolve-DiagTrameAuditPaths
    if (-not (Test-Path -LiteralPath $paths.ExportsCollectesDir)) {
        New-Item -ItemType Directory -Path $paths.ExportsCollectesDir -Force | Out-Null
    }
    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $OutputPath = Join-Path -Path $paths.ExportsCollectesDir -ChildPath "Collect-Node.ps1"
    }

    $probeBody = (Get-DiagTrameNodeProbeScriptBlock).ToString().Trim()
    $genDate   = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('# DIAGTRAME ENTERPRISE — Micro-Collecteur Portable Audit Poste (Collect-Node.ps1)')
    [void]$sb.AppendLine("# Genere le : $genDate | Strictement LECTURE SEULE (aucune modification locale)")
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('# Usage PME/TPE (cle USB ou partage reseau, sans WinRM ni Active Directory) :')
    [void]$sb.AppendLine('#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Collect-Node.ps1')
    [void]$sb.AppendLine('#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Collect-Node.ps1 -OutputDir "E:\Exports\Collectes"')
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('[CmdletBinding()]')
    [void]$sb.AppendLine('param(')
    [void]$sb.AppendLine('    [string]$OutputDir = ""')
    [void]$sb.AppendLine(')')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$ErrorActionPreference = "SilentlyContinue"')
    [void]$sb.AppendLine('$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }')
    [void]$sb.AppendLine('if ([string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir = $scriptDir }')
    [void]$sb.AppendLine('if (-not (Test-Path -LiteralPath $OutputDir)) {')
    [void]$sb.AppendLine('    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Write-Host "=== DiagTrame Collect-Node (Lecture seule) — Poste : $env:COMPUTERNAME ===" -ForegroundColor Cyan')
    [void]$sb.AppendLine('$probeBlock = {')
    [void]$sb.AppendLine($probeBody)
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$snapshot = & $probeBlock')
    [void]$sb.AppendLine('$snapshot.Transport = "Collecte-JSON"')
    [void]$sb.AppendLine('$stamp = Get-Date -Format "yyyyMMdd-HHmmss"')
    [void]$sb.AppendLine('$safeHost = ($snapshot.HostName -replace "[^A-Za-z0-9\-_]", "_")')
    [void]$sb.AppendLine('$jsonPath = Join-Path -Path $OutputDir -ChildPath ("Collecte_{0}_{1}.json" -f $safeHost, $stamp)')
    [void]$sb.AppendLine('$jsonText = ($snapshot | ConvertTo-Json -Depth 6)')
    [void]$sb.AppendLine('[System.IO.File]::WriteAllText($jsonPath, $jsonText, (New-Object System.Text.UTF8Encoding($false)))')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('Write-Host "[OK] Snapshot exporte : $jsonPath" -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host ("     Mode: {0} | Score securite: {1}/100 | Constats: {2}" -f $snapshot.EnvironmentMode, $snapshot.SecurityScore, @($snapshot.Findings).Count) -ForegroundColor Yellow')
    [void]$sb.AppendLine('return $jsonPath')

    $scriptText = $sb.ToString().Trim() + "`r`n"
    $chk = Test-DiagTramePsSyntax -ScriptText $scriptText
    if (-not $chk.Valid) {
        throw "Erreur de syntaxe dans Collect-Node.ps1 genere : $($chk.Errors[0].Message)"
    }
    Write-DiagTrameAuditUtf8Bom -Path $OutputPath -Content $scriptText

    $batPath = ""
    if ($IncludeBatchLauncher) {
        $batPath = Join-Path -Path (Split-Path -Parent $OutputPath) -ChildPath "Lancer-Collect-Node.bat"
        $batLines = @(
            '@echo off',
            'setlocal',
            'title DiagTrame Enterprise - Micro-Collecteur Portable (Lecture seule)',
            'echo ========================================================================',
            'echo   DIAGTRAME ENTERPRISE - Collecte Audit Poste (Strictement lecture seule)',
            'echo ========================================================================',
            'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Collect-Node.ps1" -OutputDir "%~dp0"',
            'echo.',
            'echo Collecte terminee. Vous pouvez copier le fichier Collecte_*.json dans Exports\Collectes\.',
            'pause',
            'endlocal'
        ) -join "`r`n"
        [System.IO.File]::WriteAllText($batPath, $batLines + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    }

    return [PSCustomObject]@{
        FilePath   = $OutputPath
        FileName   = (Split-Path -Leaf $OutputPath)
        BatchPath  = $batPath
        ScriptText = $scriptText
    }
}

function Import-DiagTrameCollectesJson {
    param(
        [string]$CollectesDir = "",
        [switch]$KeepAllSnapshots
    )

    $paths = Resolve-DiagTrameAuditPaths
    $dir   = if (-not [string]::IsNullOrWhiteSpace($CollectesDir)) { $CollectesDir } else { $paths.ExportsCollectesDir }

    $importedFiles = New-Object System.Collections.Generic.List[string]
    $skippedFiles  = New-Object System.Collections.Generic.List[object]
    $rawNodes      = New-Object System.Collections.Generic.List[object]

    if (Test-Path -LiteralPath $dir) {
        $files = @(Get-ChildItem -LiteralPath $dir -Filter "*.json" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        foreach ($f in $files) {
            try {
                $txt = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
                if ([string]::IsNullOrWhiteSpace($txt)) {
                    $skippedFiles.Add([PSCustomObject]@{ File = $f.Name; Reason = "Fichier vide" })
                    continue
                }
                $obj = $txt | ConvertFrom-Json -ErrorAction Stop
                if ($null -eq $obj -or (-not $obj.PSObject.Properties["HostName"]) -or [string]::IsNullOrWhiteSpace([string]$obj.HostName)) {
                    $skippedFiles.Add([PSCustomObject]@{ File = $f.Name; Reason = "Schema JSON non reconnu (HostName absent)" })
                    continue
                }
                # Normalisation minimale des champs attendus
                if (-not $obj.PSObject.Properties["Reachable"]) { $obj | Add-Member -NotePropertyName Reachable -NotePropertyValue $true -Force }
                $obj | Add-Member -NotePropertyName Transport -NotePropertyValue "Collecte-JSON" -Force
                $obj | Add-Member -NotePropertyName SourceFile -NotePropertyValue $f.Name -Force
                if (-not $obj.PSObject.Properties["SecurityScore"]) { $obj | Add-Member -NotePropertyName SecurityScore -NotePropertyValue 70 -Force }
                if (-not $obj.PSObject.Properties["Findings"]) { $obj | Add-Member -NotePropertyName Findings -NotePropertyValue @() -Force }

                $rawNodes.Add($obj)
                $importedFiles.Add($f.Name)
            } catch {
                $skippedFiles.Add([PSCustomObject]@{ File = $f.Name; Reason = $_.Exception.Message })
            }
        }
    }

    # Deduplication par HostName (conserve le snapshot le plus recent car fichiers tries par LastWriteTime desc)
    $finalHosts = New-Object System.Collections.Generic.List[object]
    if ($KeepAllSnapshots) {
        foreach ($rn in $rawNodes) { $finalHosts.Add($rn) }
    } else {
        $seen = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($rn in $rawNodes) {
            $hn = [string]$rn.HostName
            if (-not $seen.Contains($hn)) {
                [void]$seen.Add($hn)
                $finalHosts.Add($rn)
            }
        }
    }

    $domCount = @($finalHosts | Where-Object { $_.PartOfDomain }).Count
    $wgCount  = @($finalHosts | Where-Object { -not $_.PartOfDomain }).Count
    $envMode  = if ($domCount -gt 0 -and $wgCount -gt 0) { "Mixte" } elseif ($domCount -gt 0) { "DomainAD" } else { "Workgroup" }

    $avgScore = 0
    if ($finalHosts.Count -gt 0) {
        $s = 0
        foreach ($fh in $finalHosts) { $s += [int]$fh.SecurityScore }
        $avgScore = [int][Math]::Round($s / $finalHosts.Count)
    }

    $rawSummary = if ($finalHosts.Count -gt 0) {
        Format-DiagTrameFleetSummaryText -Hosts $finalHosts.ToArray() -EnvironmentMode $envMode -AverageScore $avgScore
    } else {
        "Aucune collecte JSON trouvee dans $dir."
    }

    return [PSCustomObject]@{
        Horodatage      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        CollectesDir    = $dir
        EnvironmentMode = $envMode
        FileCount       = $importedFiles.Count
        HostCount       = $finalHosts.Count
        AverageScore    = $avgScore
        ImportedFiles   = $importedFiles.ToArray()
        SkippedFiles    = $skippedFiles.ToArray()
        Hosts           = $finalHosts.ToArray()
        RawSummaryText  = $rawSummary
    }
}

# ------------------------------------------------------------------------------
# 5. DOUBLE GENERATEUR DE REMEDIATION IDEMPOTENT (Exports\GPO\ & Exports\Workgroup\)
# ------------------------------------------------------------------------------
function New-DiagTrameIdempotentRemediationBody {
    param(
        $AuditData = $null,
        [ValidateSet("GPO", "Workgroup")]
        [string]$TargetMode = "GPO"
    )

    $hasPublicProf     = $false
    $hasOpenShares     = $false
    $hasRdpNoNla       = $false
    $hasDefOff         = $false
    $hasSmbSignMissing = $false
    $hasGuestEnabled   = $false
    $hasUacWeakOrOff   = $false
    $hasBitLockerSusp  = $false
    $hasAdInactive     = $false
    $hasAdPwdNoExp     = $false
    $adInactiveCount   = 0
    $adPwdNoExpCount   = 0
    $riskySvcs         = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    $openShareNames    = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)
    $unexpectedAdmins  = New-Object System.Collections.Generic.HashSet[string] ([System.StringComparer]::OrdinalIgnoreCase)

    if ($AuditData -and $AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) {
        foreach ($h in @($AuditData.Hosts)) {
            if ($h.PSObject.Properties["Reachable"] -and (-not $h.Reachable)) { continue }
            if ($h.PSObject.Properties["HasPublicProfile"] -and $h.HasPublicProfile) { $hasPublicProf = $true }
            if ($h.PSObject.Properties["SmbSigningCompliant"] -and $h.SmbSigningCompliant -eq $false) { $hasSmbSignMissing = $true }
            if ($h.PSObject.Properties["GuestAccountEnabled"] -and $h.GuestAccountEnabled -eq $true) { $hasGuestEnabled = $true }
            if ($h.PSObject.Properties["UacStatus"] -and $h.UacStatus -in @("CRITIQUE", "ALERTE")) { $hasUacWeakOrOff = $true }
            if ($h.PSObject.Properties["BitLockerOsStatus"] -and $h.BitLockerOsStatus -eq "Suspendu") { $hasBitLockerSusp = $true }
            if ($h.PSObject.Properties["UnexpectedLocalAdmins"] -and $h.UnexpectedLocalAdmins) {
                foreach ($ua in @($h.UnexpectedLocalAdmins)) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$ua)) { [void]$unexpectedAdmins.Add([string]$ua) }
                }
            }
            if ($h.PSObject.Properties["RiskyShares"] -and @($h.RiskyShares).Count -gt 0) {
                $hasOpenShares = $true
                foreach ($rs in @($h.RiskyShares)) {
                    if ($rs.Name) { [void]$openShareNames.Add([string]$rs.Name) }
                }
            }
            if ($h.PSObject.Properties["RdpExposedRisk"] -and $h.RdpExposedRisk -eq "CRITIQUE") { $hasRdpNoNla = $true }
            if ($h.PSObject.Properties["DefenderStatus"] -and $h.DefenderStatus -eq "CRITIQUE") { $hasDefOff = $true }
            if ($h.PSObject.Properties["RiskyServices"] -and $h.RiskyServices) {
                foreach ($svc in @($h.RiskyServices)) {
                    if ($svc.Name -in @("RemoteRegistry", "TlntSvr", "FTPSVC", "Browser", "SSDPSRV", "upnphost")) {
                        [void]$riskySvcs.Add([string]$svc.Name)
                    }
                }
            }
        }
    }
    if ($AuditData -and $AuditData.PSObject.Properties["AdSecurityHygiene"] -and $AuditData.AdSecurityHygiene -and $AuditData.AdSecurityHygiene.InDomain) {
        $adInactiveCount = [int]$AuditData.AdSecurityHygiene.InactiveUsersCount
        $adPwdNoExpCount = [int]$AuditData.AdSecurityHygiene.PwdNeverExpiresCount
        if ($adInactiveCount -gt 0) { $hasAdInactive = $true }
        if ($adPwdNoExpCount -gt 0) { $hasAdPwdNoExp = $true }
    }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('[CmdletBinding(SupportsShouldProcess = $true)]')
    [void]$sb.AppendLine('param(')
    if ($TargetMode -eq "Workgroup") {
        [void]$sb.AppendLine('    [switch]$FixPublicNetworkProfile,')
        [void]$sb.AppendLine('    [switch]$RestrictOpenShares,')
        [void]$sb.AppendLine('    [switch]$DisableRdp,')
        [void]$sb.AppendLine('    [switch]$SkipSmbSigning,')
        [void]$sb.AppendLine('    [string[]]$PruneLocalAdmins = @(),')
        [void]$sb.AppendLine('    [string]$LogDir = "$env:ProgramData\DiagTrame\Logs"')
    } else {
        [void]$sb.AppendLine('    [switch]$EnforceRdpNla = $true,')
        [void]$sb.AppendLine('    [switch]$SkipSmbSigning,')
        [void]$sb.AppendLine('    [string[]]$PruneLocalAdmins = @(),')
        [void]$sb.AppendLine('    [switch]$DisableInactiveAdAccounts,')
        [void]$sb.AppendLine('    [switch]$EnforceAdPasswordExpiration,')
        [void]$sb.AppendLine('    [int]$AdInactiveDays = 90')
    }
    [void]$sb.AppendLine(')')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$ErrorActionPreference = "Stop"')
    if ($TargetMode -eq "Workgroup") {
        [void]$sb.AppendLine('if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }')
        [void]$sb.AppendLine('$logFile = Join-Path -Path $LogDir -ChildPath ("Remediation_Workgroup_{0}_{1}.log" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd-HHmmss"))')
        [void]$sb.AppendLine('function Write-RemLog { param([string]$Msg) $line = "[$(Get-Date -Format ''yyyy-MM-dd HH:mm:ss'')] $Msg"; Write-Output $line; Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 }')
    } else {
        [void]$sb.AppendLine('function Write-RemLog { param([string]$Msg) Write-Output $Msg }')
    }
    [void]$sb.AppendLine('')

    # 1. Pare-feu Windows
    [void]$sb.AppendLine('# 1. Pare-feu Windows : activer Domain, Private et Public si desactives (idempotent)')
    [void]$sb.AppendLine('foreach ($prof in @("Domain", "Private", "Public")) {')
    [void]$sb.AppendLine('    $cur = Get-NetFirewallProfile -Name $prof -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    if ($cur -and (-not $cur.Enabled)) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess("Pare-feu $prof", "Activer le profil")) {')
    [void]$sb.AppendLine('            Set-NetFirewallProfile -Name $prof -Enabled True')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Pare-feu profil $prof active."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # 2. SMBv1
    [void]$sb.AppendLine('# 2. SMBv1 : desactiver le protocole obsolete SMBv1 (idempotent)')
    [void]$sb.AppendLine('$smbCfg = Get-SmbServerConfiguration -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('if ($smbCfg -and $smbCfg.EnableSMB1Protocol) {')
    [void]$sb.AppendLine('    if ($PSCmdlet.ShouldProcess("SmbServerConfiguration", "Desactiver SMBv1")) {')
    [void]$sb.AppendLine('        Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force')
    [void]$sb.AppendLine('        Write-RemLog "[FIX] SMBv1 desactive dans SmbServerConfiguration."')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('$smbKey = "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters"')
    [void]$sb.AppendLine('if (Test-Path -LiteralPath $smbKey) {')
    [void]$sb.AppendLine('    $curSmb1 = (Get-ItemProperty -LiteralPath $smbKey -Name "SMB1" -ErrorAction SilentlyContinue).SMB1')
    [void]$sb.AppendLine('    if ($null -eq $curSmb1 -or [int]$curSmb1 -ne 0) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($smbKey, "Fixer SMB1=0")) {')
    [void]$sb.AppendLine('            New-ItemProperty -LiteralPath $smbKey -Name "SMB1" -Value 0 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Cle registre LanmanServer\\Parameters\\SMB1 = 0."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # 2b. Signature SMB serveur & client (RequireSecuritySignature — protection contre l'interception)
    [void]$sb.AppendLine('# 2b. Signature SMB serveur et client (RequireSecuritySignature=1, idempotent)')
    if ($hasSmbSignMissing) {
        [void]$sb.AppendLine('# [AUDIT] Signature SMB non exigee sur au moins un poste audite.')
    }
    [void]$sb.AppendLine('if (-not $SkipSmbSigning) {')
    [void]$sb.AppendLine('    try {')
    [void]$sb.AppendLine('        $srvSmb = Get-SmbServerConfiguration -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('        if ($srvSmb -and ((-not $srvSmb.RequireSecuritySignature) -or (-not $srvSmb.EnableSecuritySignature))) {')
    [void]$sb.AppendLine('            if ($PSCmdlet.ShouldProcess("SmbServerConfiguration", "Exiger RequireSecuritySignature=True")) {')
    [void]$sb.AppendLine('                Set-SmbServerConfiguration -RequireSecuritySignature $true -EnableSecuritySignature $true -Force')
    [void]$sb.AppendLine('                Write-RemLog "[FIX] Signature SMB Serveur exigee (RequireSecuritySignature=True)."')
    [void]$sb.AppendLine('            }')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    } catch {}')
    [void]$sb.AppendLine('    try {')
    [void]$sb.AppendLine('        $cliSmb = Get-SmbClientConfiguration -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('        if ($cliSmb -and ((-not $cliSmb.RequireSecuritySignature) -or (-not $cliSmb.EnableSecuritySignature))) {')
    [void]$sb.AppendLine('            if ($PSCmdlet.ShouldProcess("SmbClientConfiguration", "Exiger RequireSecuritySignature=True")) {')
    [void]$sb.AppendLine('                Set-SmbClientConfiguration -RequireSecuritySignature $true -EnableSecuritySignature $true -Force')
    [void]$sb.AppendLine('                Write-RemLog "[FIX] Signature SMB Client exigee (RequireSecuritySignature=True)."')
    [void]$sb.AppendLine('            }')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    } catch {}')
    [void]$sb.AppendLine('    foreach ($regSmbPath in @("HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters", "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters")) {')
    [void]$sb.AppendLine('        if (Test-Path -LiteralPath $regSmbPath) {')
    [void]$sb.AppendLine('            foreach ($valName in @("EnableSecuritySignature", "RequireSecuritySignature")) {')
    [void]$sb.AppendLine('                $curSig = (Get-ItemProperty -LiteralPath $regSmbPath -Name $valName -ErrorAction SilentlyContinue).$valName')
    [void]$sb.AppendLine('                if ($null -eq $curSig -or [int]$curSig -ne 1) {')
    [void]$sb.AppendLine('                    if ($PSCmdlet.ShouldProcess("$regSmbPath\\$valName", "Fixer a 1")) {')
    [void]$sb.AppendLine('                        New-ItemProperty -LiteralPath $regSmbPath -Name $valName -Value 1 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('                        Write-RemLog "[FIX] $regSmbPath\\$valName = 1."')
    [void]$sb.AppendLine('                    }')
    [void]$sb.AppendLine('                }')
    [void]$sb.AppendLine('            }')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # 2c. Compte Invite (RID 501) & revue Administrateurs locaux (idempotent)
    [void]$sb.AppendLine('# 2c. Compte local Invite (RID 501) : desactiver si actif (idempotent)')
    if ($hasGuestEnabled) {
        [void]$sb.AppendLine('# [AUDIT] CRITIQUE : compte local Invite actif detecte lors de l''audit.')
    }
    [void]$sb.AppendLine('try {')
    [void]$sb.AppendLine('    $guestObj = Get-LocalUser -ErrorAction Stop | Where-Object { ($_.SID -and $_.SID.Value -like "*-501") -or ($_.Name -match "(?i)^(Guest|Invit)") } | Select-Object -First 1')
    [void]$sb.AppendLine('    if ($guestObj -and $guestObj.Enabled) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess("Compte local $($guestObj.Name)", "Desactiver le compte Invite")) {')
    [void]$sb.AppendLine('            Disable-LocalUser -Name $guestObj.Name')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Compte local Invite ($($guestObj.Name)) desactive."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('} catch {}')
    if ($unexpectedAdmins.Count -gt 0) {
        $uaLit = (@($unexpectedAdmins | ForEach-Object { $_ }) -join "; ")
        [void]$sb.AppendLine("# [AUDIT] Comptes hors standard releves dans Administrateurs locaux : $uaLit")
    }
    [void]$sb.AppendLine('if ($PruneLocalAdmins -and $PruneLocalAdmins.Count -gt 0) {')
    [void]$sb.AppendLine('    $admGrp = ((New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")).Translate([System.Security.Principal.NTAccount]).Value -split "\\")[-1]')
    [void]$sb.AppendLine('    foreach ($acctToRemove in $PruneLocalAdmins) {')
    [void]$sb.AppendLine('        if ([string]::IsNullOrWhiteSpace($acctToRemove)) { continue }')
    [void]$sb.AppendLine('        $existsAdm = @(Get-LocalGroupMember -Name $admGrp -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $acctToRemove -or (($_.Name -split "\\")[-1] -ieq $acctToRemove) })')
    [void]$sb.AppendLine('        if ($existsAdm.Count -gt 0 -and $PSCmdlet.ShouldProcess("$admGrp -> $acctToRemove", "Retirer du groupe Administrateurs locaux")) {')
    [void]$sb.AppendLine('            Remove-LocalGroupMember -Group $admGrp -Member $existsAdm[0].Name -ErrorAction Stop')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Compte $($existsAdm[0].Name) retire du groupe $admGrp."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # 2d. Controle de compte utilisateur (UAC : EnableLUA=1, ConsentPromptBehaviorAdmin=5, PromptOnSecureDesktop=1)
    [void]$sb.AppendLine('# 2d. Durcissement UAC : activer EnableLUA=1 et l''invite sur bureau securise (idempotent)')
    if ($hasUacWeakOrOff) {
        [void]$sb.AppendLine('# [AUDIT] UAC desactive ou affaibli detecte lors de l''audit.')
    }
    [void]$sb.AppendLine('$uacKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"')
    [void]$sb.AppendLine('if (Test-Path -LiteralPath $uacKey) {')
    [void]$sb.AppendLine('    $uacCur = Get-ItemProperty -LiteralPath $uacKey -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    if ($null -eq $uacCur.EnableLUA -or [int]$uacCur.EnableLUA -ne 1) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($uacKey, "Activer UAC (EnableLUA=1)")) {')
    [void]$sb.AppendLine('            New-ItemProperty -LiteralPath $uacKey -Name "EnableLUA" -Value 1 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] UAC active (EnableLUA=1, redemarrage requis si precedemment a 0)."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    if ($null -eq $uacCur.ConsentPromptBehaviorAdmin -or [int]$uacCur.ConsentPromptBehaviorAdmin -eq 0) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($uacKey, "Imposer invite UAC (ConsentPromptBehaviorAdmin=5)")) {')
    [void]$sb.AppendLine('            New-ItemProperty -LiteralPath $uacKey -Name "ConsentPromptBehaviorAdmin" -Value 5 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] UAC ConsentPromptBehaviorAdmin fixe a 5."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    if ($null -eq $uacCur.PromptOnSecureDesktop -or [int]$uacCur.PromptOnSecureDesktop -ne 1) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($uacKey, "Activer bureau securise UAC (PromptOnSecureDesktop=1)")) {')
    [void]$sb.AppendLine('            New-ItemProperty -LiteralPath $uacKey -Name "PromptOnSecureDesktop" -Value 1 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] UAC PromptOnSecureDesktop fixe a 1."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # 3. Controles & remediations specifiques Workgroup
    if ($TargetMode -eq "Workgroup") {
        [void]$sb.AppendLine('# 3. Profil reseau PME (option -FixPublicNetworkProfile : bascule Public -> Private sur le LAN de confiance)')
        if ($hasPublicProf) {
            [void]$sb.AppendLine('# [AUDIT] Un profil reseau Public a ete detecte sur ce parc.')
        }
        [void]$sb.AppendLine('if ($FixPublicNetworkProfile) {')
        [void]$sb.AppendLine('    $pubProfiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.NetworkCategory -eq "Public" })')
        [void]$sb.AppendLine('    foreach ($pp in $pubProfiles) {')
        [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess("$($pp.InterfaceAlias) ($($pp.Name))", "Passer le profil reseau de Public a Private")) {')
        [void]$sb.AppendLine('            Set-NetConnectionProfile -InterfaceIndex $pp.InterfaceIndex -NetworkCategory Private')
        [void]$sb.AppendLine('            Write-RemLog "[FIX] Profil reseau $($pp.InterfaceAlias) passe en Private."')
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('    }')
        [void]$sb.AppendLine('}')
        [void]$sb.AppendLine('')

        [void]$sb.AppendLine('# 4. Partages SMB ouverts a Everyone / Tout le monde (option -RestrictOpenShares, non-destructif sur ADMIN$/C$/IPC$)')
        if ($hasOpenShares -and $openShareNames.Count -gt 0) {
            $shLit = (@($openShareNames | ForEach-Object { "`"$_`"" }) -join ", ")
            [void]$sb.AppendLine("# [AUDIT] Partage(s) signale(s) lors de l'audit : $shLit")
        }
        [void]$sb.AppendLine('if ($RestrictOpenShares) {')
        [void]$sb.AppendLine('    $userShares = @(Get-SmbShare -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @("IPC$","ADMIN$","print$") -and ($_.Name -notmatch "^[A-Za-z]\$$") })')
        [void]$sb.AppendLine('    foreach ($sh in $userShares) {')
        [void]$sb.AppendLine('        $badAcls = @(Get-SmbShareAccess -Name $sh.Name -ErrorAction SilentlyContinue | Where-Object { $_.AccountName -match "(?i)(everyone|tout le monde|anonymous|guest|invit)" })')
        [void]$sb.AppendLine('        foreach ($ba in $badAcls) {')
        [void]$sb.AppendLine('            if ($PSCmdlet.ShouldProcess("Partage $($sh.Name)", "Revoquer acces $($ba.AccountName)")) {')
        [void]$sb.AppendLine('                Revoke-SmbShareAccess -Name $sh.Name -AccountName $ba.AccountName -Force | Out-Null')
        [void]$sb.AppendLine('                Write-RemLog "[FIX] Acces $($ba.AccountName) revoque sur le partage $($sh.Name)."')
        [void]$sb.AppendLine('            }')
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('    }')
        [void]$sb.AppendLine('}')
        [void]$sb.AppendLine('')
    }

    # 4/5. Durcissement RDP (NLA obligatoire + desactivation optionnelle Workgroup)
    [void]$sb.AppendLine('# Durcissement RDP : imposer NLA si RDP est actif (idempotent)')
    [void]$sb.AppendLine('$tsKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server"')
    [void]$sb.AppendLine('$rdpTcpKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp"')
    [void]$sb.AppendLine('$rdpActive = $false')
    [void]$sb.AppendLine('if (Test-Path -LiteralPath $tsKey) {')
    [void]$sb.AppendLine('    $denyVal = (Get-ItemProperty -LiteralPath $tsKey -Name "fDenyTSConnections" -ErrorAction SilentlyContinue).fDenyTSConnections')
    [void]$sb.AppendLine('    if ($null -ne $denyVal -and [int]$denyVal -eq 0) { $rdpActive = $true }')
    [void]$sb.AppendLine('}')
    if ($TargetMode -eq "Workgroup") {
        [void]$sb.AppendLine('if ($DisableRdp -and $rdpActive) {')
        [void]$sb.AppendLine('    if ($PSCmdlet.ShouldProcess($tsKey, "Desactiver le Bureau a distance (fDenyTSConnections=1)")) {')
        [void]$sb.AppendLine('        Set-ItemProperty -LiteralPath $tsKey -Name "fDenyTSConnections" -Value 1 -Type DWord')
        [void]$sb.AppendLine('        Write-RemLog "[FIX] Bureau a distance (RDP) desactive."')
        [void]$sb.AppendLine('        $rdpActive = $false')
        [void]$sb.AppendLine('    }')
        [void]$sb.AppendLine('}')
    }
    [void]$sb.AppendLine('if (Test-Path -LiteralPath $rdpTcpKey) {')
    [void]$sb.AppendLine('    $curNla = (Get-ItemProperty -LiteralPath $rdpTcpKey -Name "UserAuthentication" -ErrorAction SilentlyContinue).UserAuthentication')
    [void]$sb.AppendLine('    if ($null -eq $curNla -or [int]$curNla -ne 1) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($rdpTcpKey, "Activer NLA (UserAuthentication=1)")) {')
    [void]$sb.AppendLine('            New-ItemProperty -LiteralPath $rdpTcpKey -Name "UserAuthentication" -Value 1 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Authentification NLA activee sur RDP (UserAuthentication=1)."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    if ($rdpActive) {')
    [void]$sb.AppendLine('        $curSecLayer = (Get-ItemProperty -LiteralPath $rdpTcpKey -Name "SecurityLayer" -ErrorAction SilentlyContinue).SecurityLayer')
    [void]$sb.AppendLine('        if ($null -eq $curSecLayer -or [int]$curSecLayer -lt 2) {')
    [void]$sb.AppendLine('            if ($PSCmdlet.ShouldProcess($rdpTcpKey, "Imposer TLS sur RDP (SecurityLayer=2)")) {')
    [void]$sb.AppendLine('                New-ItemProperty -LiteralPath $rdpTcpKey -Name "SecurityLayer" -Value 2 -PropertyType DWord -Force | Out-Null')
    [void]$sb.AppendLine('                Write-RemLog "[FIX] Couche TLS imposee sur RDP (SecurityLayer=2)."')
    [void]$sb.AppendLine('            }')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # BitLocker volume systeme : reprendre si suspendu (non destructif, jamais de chiffrement sans sauvegarde cle)
    [void]$sb.AppendLine('# BitLocker volume systeme C: : reprendre la protection si suspendue (idempotent, non destructif)')
    if ($hasBitLockerSusp) {
        [void]$sb.AppendLine('# [AUDIT] Protection BitLocker suspendue detectee sur C:.')
    }
    [void]$sb.AppendLine('try {')
    [void]$sb.AppendLine('    $blSys = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop')
    [void]$sb.AppendLine('    if ($blSys -and $blSys.VolumeStatus -match "FullyEncrypted|EncryptionInProgress" -and $blSys.ProtectionStatus -match "^(Off|0)$") {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess("BitLocker $($env:SystemDrive)", "Reprendre la protection suspendue")) {')
    [void]$sb.AppendLine('            Resume-BitLocker -MountPoint $env:SystemDrive | Out-Null')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Protection BitLocker reprise sur $($env:SystemDrive)."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('} catch {}')
    [void]$sb.AppendLine('')

    # Defender (reactivation protection temps reel si inactive)
    if ($TargetMode -eq "Workgroup" -or $hasDefOff) {
        [void]$sb.AppendLine('# Windows Defender : reactiver la protection temps reel si desactivee (idempotent)')
        [void]$sb.AppendLine('try {')
        [void]$sb.AppendLine('    $mp = Get-MpComputerStatus -ErrorAction Stop')
        [void]$sb.AppendLine('    if ($mp -and (-not $mp.RealTimeProtectionEnabled)) {')
        [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess("Windows Defender", "Activer RealTimeProtection")) {')
        [void]$sb.AppendLine('            Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction SilentlyContinue')
        [void]$sb.AppendLine('            Write-RemLog "[FIX] Protection temps reel Windows Defender reactivee."')
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('    }')
        [void]$sb.AppendLine('} catch {}')
        [void]$sb.AppendLine('')
    }

    # Services risques
    if ($riskySvcs.Count -gt 0) {
        $svcLit = (@($riskySvcs | ForEach-Object { "`"$_`"" }) -join ", ")
        [void]$sb.AppendLine("# Durcissement des services risques detectes : $svcLit (idempotent)")
        [void]$sb.AppendLine("foreach (`$svcName in @($svcLit)) {")
    } else {
        [void]$sb.AppendLine('# Durcissement des services critiques obsoletes (Telnet, RemoteRegistry) (idempotent)')
        [void]$sb.AppendLine('foreach ($svcName in @("TlntSvr", "RemoteRegistry")) {')
    }
    [void]$sb.AppendLine('    $sv = Get-Service -Name $svcName -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    if ($sv) {')
    [void]$sb.AppendLine('        if ($sv.Status -eq "Running" -and $PSCmdlet.ShouldProcess($svcName, "Arreter le service")) {')
    [void]$sb.AppendLine('            Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('        if ($sv.StartType -ne "Disabled" -and $PSCmdlet.ShouldProcess($svcName, "Desactiver le service")) {')
    [void]$sb.AppendLine('            Set-Service -Name $svcName -StartupType Disabled')
    [void]$sb.AppendLine('            Write-RemLog "[FIX] Service $svcName desactive."')
    [void]$sb.AppendLine('        }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')

    # Windows Update
    [void]$sb.AppendLine('# Windows Update : s''assurer que wuauserv n''est pas bloque en Disabled (idempotent)')
    [void]$sb.AppendLine('$wua = Get-Service -Name "wuauserv" -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('if ($wua -and $wua.StartType -eq "Disabled") {')
    [void]$sb.AppendLine('    if ($PSCmdlet.ShouldProcess("wuauserv", "Passer en Manual")) {')
    [void]$sb.AppendLine('        Set-Service -Name "wuauserv" -StartupType Manual')
    [void]$sb.AppendLine('        Write-RemLog "[FIX] Service wuauserv repasse en Manual."')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    if ($TargetMode -eq "GPO") {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('# Hygiene Active Directory (a executer sur DC / poste RSAT avec -DisableInactiveAdAccounts / -EnforceAdPasswordExpiration)')
        if ($hasAdInactive -or $hasAdPwdNoExp) {
            [void]$sb.AppendLine("# [AUDIT AD] Comptes inactifs > 90j : $adInactiveCount | Mots de passe sans expiration : $adPwdNoExpCount")
        }
        [void]$sb.AppendLine('if ($DisableInactiveAdAccounts -or $EnforceAdPasswordExpiration) {')
        [void]$sb.AppendLine('    if (Get-Module -ListAvailable -Name ActiveDirectory) {')
        [void]$sb.AppendLine('        Import-Module ActiveDirectory -ErrorAction Stop')
        [void]$sb.AppendLine('        $cutoffDate = (Get-Date).AddDays(-$AdInactiveDays)')
        [void]$sb.AppendLine('        if ($DisableInactiveAdAccounts) {')
        [void]$sb.AppendLine('            $staleUsers = @(Get-ADUser -Filter { Enabled -eq $true } -Properties LastLogonDate, WhenCreated, AdminCount | Where-Object {')
        [void]$sb.AppendLine('                $_.SamAccountName -notin @("Administrator", "Administrateur", "krbtgt") -and $_.AdminCount -ne 1 -and (')
        [void]$sb.AppendLine('                    ($null -ne $_.LastLogonDate -and $_.LastLogonDate -lt $cutoffDate) -or ($null -eq $_.LastLogonDate -and $_.WhenCreated -lt $cutoffDate)')
        [void]$sb.AppendLine('                )')
        [void]$sb.AppendLine('            })')
        [void]$sb.AppendLine('            foreach ($su in $staleUsers) {')
        [void]$sb.AppendLine('                if ($PSCmdlet.ShouldProcess($su.SamAccountName, "Desactiver compte AD inactif (> $AdInactiveDays j)")) {')
        [void]$sb.AppendLine('                    Disable-ADAccount -Identity $su.DistinguishedName')
        [void]$sb.AppendLine('                    Write-RemLog "[FIX AD] Compte inactif desactive : $($su.SamAccountName)."')
        [void]$sb.AppendLine('                }')
        [void]$sb.AppendLine('            }')
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('        if ($EnforceAdPasswordExpiration) {')
        [void]$sb.AppendLine('            $noExpUsers = @(Get-ADUser -Filter { Enabled -eq $true -and PasswordNeverExpires -eq $true } -Properties PasswordNeverExpires | Where-Object {')
        [void]$sb.AppendLine('                $_.SamAccountName -notmatch "(?i)^(svc[_-]|service|krbtgt)"')
        [void]$sb.AppendLine('            })')
        [void]$sb.AppendLine('            foreach ($nu in $noExpUsers) {')
        [void]$sb.AppendLine('                if ($PSCmdlet.ShouldProcess($nu.SamAccountName, "Reactiver expiration mot de passe AD")) {')
        [void]$sb.AppendLine('                    Set-ADUser -Identity $nu.DistinguishedName -PasswordNeverExpires $false')
        [void]$sb.AppendLine('                    Write-RemLog "[FIX AD] Expiration mot de passe reactivee : $($nu.SamAccountName)."')
        [void]$sb.AppendLine('                }')
        [void]$sb.AppendLine('            }')
        [void]$sb.AppendLine('        }')
        [void]$sb.AppendLine('    } else {')
        [void]$sb.AppendLine('        Write-RemLog "[INFO AD] Module ActiveDirectory (RSAT) absent sur ce poste : section AD ignoree."')
        [void]$sb.AppendLine('    }')
        [void]$sb.AppendLine('}')
    }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('# Controle informatif Admins locaux & BitLocker (aucune suppression/chiffrement destructif auto)')
    [void]$sb.AppendLine('Write-RemLog "[INFO] Verifier manuellement les membres du groupe Administrateurs locaux (option -PruneLocalAdmins) et la sauvegarde cle BitLocker avant chiffrement."')
    [void]$sb.AppendLine("Write-RemLog `"[OK] Remediation idempotente ($TargetMode) terminee.`"")

    return $sb.ToString().Trim()
}

function Export-DiagTrameGpoRemediation {
    param(
        $AuditData = $null,
        [string]$AiScriptBody = "",
        [string[]]$NoticeLines = @(),
        [string]$TargetTag = ""
    )

    $paths = Resolve-DiagTrameAuditPaths
    if (-not (Test-Path -LiteralPath $paths.ExportsGpoDir)) {
        New-Item -ItemType Directory -Path $paths.ExportsGpoDir -Force | Out-Null
    }

    $cleanBody = ""
    if (-not [string]::IsNullOrWhiteSpace($AiScriptBody)) {
        $cleanBody = $AiScriptBody.Trim()
        $cleanBody = [regex]::Replace($cleanBody, '^\s*```(?:powershell|ps1)?\s*\r?\n', '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        $cleanBody = [regex]::Replace($cleanBody, '\r?\n\s*```\s*$', '')
        $cleanBody = $cleanBody.Trim()
    }

    $usedFallback = $false
    if ([string]::IsNullOrWhiteSpace($cleanBody)) {
        $cleanBody = New-DiagTrameIdempotentRemediationBody -AuditData $AuditData -TargetMode "GPO"
        $usedFallback = $true
    } else {
        $chkAi = Test-DiagTramePsSyntax -ScriptText $cleanBody
        if (-not $chkAi.Valid) {
            $cleanBody = New-DiagTrameIdempotentRemediationBody -AuditData $AuditData -TargetMode "GPO"
            $usedFallback = $true
        }
    }

    $defaultNotice = @(
        "1. Ouvrir la console Gestion des strategies de groupe (gpmc.msc) sur un DC ou poste RSAT.",
        "2. Creer un GPO (ex. GPO-Durcissement-DiagTrame) et le lier a une OU pilote avant deploiement global.",
        "3. Configuration ordinateur > Strategies > Parametres Windows > Scripts (Demarrage) > onglet Scripts PowerShell.",
        "4. Copier ce fichier .ps1 dans SYSVOL via Afficher les fichiers, puis l'ajouter.",
        "5. Valider en simulation (-WhatIf) puis sur un poste pilote avec gpupdate /force et gpresult /r."
    )
    $finalNotice = if ($NoticeLines -and $NoticeLines.Count -gt 0) { $NoticeLines } else { $defaultNotice }

    if ([string]::IsNullOrWhiteSpace($TargetTag)) {
        $TargetTag = if ($AuditData -and $AuditData.PSObject.Properties["Targets"] -and @($AuditData.Targets).Count -gt 0) {
            ([string]$AuditData.Targets[0] -replace '[^A-Za-z0-9\-_]', '')
        } else { $env:COMPUTERNAME }
    }
    if ([string]::IsNullOrWhiteSpace($TargetTag)) { $TargetTag = "Domaine" }

    $stamp    = Get-Date -Format "yyyyMMdd-HHmmss"
    $fileName = "Remediation-GPO_${TargetTag}_${stamp}.ps1"
    $fullPath = Join-Path -Path $paths.ExportsGpoDir -ChildPath $fileName

    $hdr = New-Object System.Text.StringBuilder
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("# Script de remediation GPO idempotent — DiagTrame Enterprise (v8.3)")
    [void]$hdr.AppendLine("# Genere le : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | Mode : Domaine Active Directory")
    [void]$hdr.AppendLine("# Source    : DiagTrame.Audit$(if ($usedFallback) { ' (socle idempotent verifie)' } else { ' + IA locale' })")
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("# NOTICE D'INTEGRATION gpmc.msc :")
    foreach ($nl in $finalNotice) { [void]$hdr.AppendLine("#   $nl") }
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("")
    [void]$hdr.AppendLine($cleanBody)

    $finalText = $hdr.ToString().Trim() + "`r`n"
    $chkFinal  = Test-DiagTramePsSyntax -ScriptText $finalText
    if (-not $chkFinal.Valid) {
        throw "Validation syntaxique GPO echouee : $($chkFinal.Errors[0].Message)"
    }
    Write-DiagTrameAuditUtf8Bom -Path $fullPath -Content $finalText

    return [PSCustomObject]@{
        TargetMode   = "GPO"
        FilePath     = $fullPath
        FileName     = $fileName
        BatchPath    = ""
        ScriptText   = $finalText
        NoticeLines  = $finalNotice
        UsedFallback = $usedFallback
    }
}

function Export-DiagTrameWorkgroupRemediation {
    param(
        $AuditData = $null,
        [string]$AiScriptBody = "",
        [string]$TargetTag = ""
    )

    $paths = Resolve-DiagTrameAuditPaths
    if (-not (Test-Path -LiteralPath $paths.ExportsWorkgroupDir)) {
        New-Item -ItemType Directory -Path $paths.ExportsWorkgroupDir -Force | Out-Null
    }

    $cleanBody = ""
    if (-not [string]::IsNullOrWhiteSpace($AiScriptBody)) {
        $cleanBody = $AiScriptBody.Trim()
        $cleanBody = [regex]::Replace($cleanBody, '^\s*```(?:powershell|ps1)?\s*\r?\n', '', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        $cleanBody = [regex]::Replace($cleanBody, '\r?\n\s*```\s*$', '')
        $cleanBody = $cleanBody.Trim()
    }

    $usedFallback = $false
    if ([string]::IsNullOrWhiteSpace($cleanBody)) {
        $cleanBody = New-DiagTrameIdempotentRemediationBody -AuditData $AuditData -TargetMode "Workgroup"
        $usedFallback = $true
    } else {
        $chkAi = Test-DiagTramePsSyntax -ScriptText $cleanBody
        if (-not $chkAi.Valid) {
            $cleanBody = New-DiagTrameIdempotentRemediationBody -AuditData $AuditData -TargetMode "Workgroup"
            $usedFallback = $true
        }
    }

    if ([string]::IsNullOrWhiteSpace($TargetTag)) {
        $TargetTag = if ($AuditData -and $AuditData.PSObject.Properties["Targets"] -and @($AuditData.Targets).Count -gt 0) {
            ([string]$AuditData.Targets[0] -replace '[^A-Za-z0-9\-_]', '')
        } else { $env:COMPUTERNAME }
    }
    if ([string]::IsNullOrWhiteSpace($TargetTag)) { $TargetTag = "PME" }

    $stamp      = Get-Date -Format "yyyyMMdd-HHmmss"
    $psFileName = "Remediation-Workgroup_${TargetTag}_${stamp}.ps1"
    $batName    = "Remediation-Workgroup_${TargetTag}_${stamp}.bat"
    $psFullPath = Join-Path -Path $paths.ExportsWorkgroupDir -ChildPath $psFileName
    $batPath    = Join-Path -Path $paths.ExportsWorkgroupDir -ChildPath $batName

    $hdr = New-Object System.Text.StringBuilder
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("# Script de remediation autonome PME/Workgroup idempotent — DiagTrame Enterprise (v8.3)")
    [void]$hdr.AppendLine("# Genere le : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | Mode : Workgroup autonome (sans AD)")
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("# UTILISATION SUR POSTE PME :")
    [void]$hdr.AppendLine("#   Double-cliquer sur $batName (elevation UAC + choix Simulation -WhatIf ou Application).")
    [void]$hdr.AppendLine("#   Ou en PowerShell Administrateur :")
    [void]$hdr.AppendLine("#     .\$psFileName -WhatIf")
    [void]$hdr.AppendLine("#     .\$psFileName -FixPublicNetworkProfile -RestrictOpenShares")
    [void]$hdr.AppendLine("# ==============================================================================")
    [void]$hdr.AppendLine("")
    [void]$hdr.AppendLine($cleanBody)

    $finalText = $hdr.ToString().Trim() + "`r`n"
    $chkFinal  = Test-DiagTramePsSyntax -ScriptText $finalText
    if (-not $chkFinal.Valid) {
        throw "Validation syntaxique Workgroup echouee : $($chkFinal.Errors[0].Message)"
    }
    Write-DiagTrameAuditUtf8Bom -Path $psFullPath -Content $finalText

    # Lanceur .bat autonome avec auto-elevation UAC et mode Simulation (-WhatIf) ou Application
    $batContent = @(
        '@echo off',
        'setlocal EnableExtensions',
        'title DiagTrame Enterprise - Remediation Autonome PME/Workgroup',
        '',
        'net session >nul 2>&1',
        'if %errorlevel% neq 0 (',
        '    echo Demande d''elevation Administrateur (UAC)...',
        '    powershell.exe -NoProfile -Command "Start-Process -FilePath ''%~f0'' -Verb RunAs"',
        '    exit /b',
        ')',
        '',
        'echo ========================================================================',
        'echo   DIAGTRAME ENTERPRISE - REMEDIATION AUTONOME WORKGROUP (IDEMPOTENTE)',
        "echo   Script : $psFileName",
        'echo ========================================================================',
        'echo   [1] Simulation sans modification (-WhatIf) [Recommande en premier]',
        'echo   [2] Appliquer le durcissement standard (Pare-feu, SMBv1, Signature SMB, Invite, UAC, NLA, Services, WU)',
        'echo   [3] Appliquer durcissement + Profil reseau Prive + Restriction partages ouverts',
        'echo   [Q] Quitter',
        'echo.',
        'set /p "CHOIX=Votre choix [1/2/3/Q] : "',
        'if /i "%CHOIX%"=="Q" exit /b 0',
        'if "%CHOIX%"=="1" (',
        "    powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0$psFileName`" -WhatIf",
        ') else if "%CHOIX%"=="2" (',
        "    powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0$psFileName`"",
        ') else if "%CHOIX%"=="3" (',
        "    powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0$psFileName`" -FixPublicNetworkProfile -RestrictOpenShares",
        ') else (',
        '    echo Choix invalide. Aucune action appliquee.',
        ')',
        'echo.',
        'pause',
        'endlocal'
    ) -join "`r`n"
    [System.IO.File]::WriteAllText($batPath, $batContent + "`r`n", (New-Object System.Text.UTF8Encoding($false)))

    return [PSCustomObject]@{
        TargetMode   = "Workgroup"
        FilePath     = $psFullPath
        FileName     = $psFileName
        BatchPath    = $batPath
        BatchName    = $batName
        ScriptText   = $finalText
        UsedFallback = $usedFallback
    }
}

function Export-DiagTrameRemediationAuto {
    param(
        $AuditData = $null,
        [ValidateSet("Auto", "GPO", "Workgroup", "Both")]
        [string]$TargetMode = "Auto",
        [string]$AiScriptBody = "",
        [string]$TargetTag = ""
    )

    $resolvedMode = $TargetMode
    if ($resolvedMode -eq "Auto") {
        if ($AuditData -and $AuditData.PSObject.Properties["EnvironmentMode"]) {
            $resolvedMode = switch ([string]$AuditData.EnvironmentMode) {
                "DomainAD" { "GPO" }
                "Mixte"    { "Both" }
                default    { "Workgroup" }
            }
        } else {
            $envInfo = Get-DiagTrameEnvironmentMode -SkipDomainProbe
            $resolvedMode = $envInfo.RecommendedRemediationTarget
        }
    }

    $gpoRes = $null
    $wgRes  = $null
    if ($resolvedMode -in @("GPO", "Both")) {
        $gpoRes = Export-DiagTrameGpoRemediation -AuditData $AuditData -AiScriptBody $AiScriptBody -TargetTag $TargetTag
    }
    if ($resolvedMode -in @("Workgroup", "Both")) {
        $wgRes = Export-DiagTrameWorkgroupRemediation -AuditData $AuditData -AiScriptBody $AiScriptBody -TargetTag $TargetTag
    }

    return [PSCustomObject]@{
        ResolvedMode    = $resolvedMode
        GpoExport       = $gpoRes
        WorkgroupExport = $wgRes
    }
}

# ------------------------------------------------------------------------------
# 6. SONDES & GENERATEURS ACTIVE DIRECTORY (TOPOLOGIE FSMO, CSV/AGDLP, DELEGATION N1)
# ------------------------------------------------------------------------------
function Get-DiagTrameAdTopology {
    try { Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue } catch {}

    $envInfo      = Get-DiagTrameEnvironmentMode -SkipDomainProbe
    $partOfDomain = [bool]$envInfo.IsDomain
    $csDomain     = [string]$envInfo.DomainOrWorkgroup

    $dom = $null
    try {
        $dom = [System.DirectoryServices.ActiveDirectory.Domain]::GetCurrentDomain()
    } catch {
        $errMsg = $_.Exception.Message
        $st     = if ($partOfDomain) { "ALERTE" } else { "INFO" }
        $detail = if ($partOfDomain) {
            "Poste joint au domaine ($csDomain), mais controleur de domaine injoignable ou acces AD refuse : $errMsg"
        } else {
            "Poste hors domaine Active Directory (Workgroup : $csDomain). Basculez sur l'audit PME/Workgroup ou connectez la station a un domaine AD."
        }
        return [PSCustomObject]@{
            InDomain          = $false
            PartOfDomain      = $partOfDomain
            Statut            = $st
            Horodatage        = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
            DomainName        = $csDomain
            DomainDn          = ""
            DomainNetBios     = $env:USERDOMAIN
            ForestName        = ""
            DomainMode        = "Indisponible"
            ForestMode        = "Indisponible"
            DomainControllers = @()
            FsmoRoles         = @()
            Error             = $detail
            SummaryText       = "=== SONDE TOPOLOGIE AD (LECTURE SEULE) ===`r`n$detail"
        }
    }

    $domName = [string]$dom.Name
    $domDn   = (@($domName -split '\.' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { "DC=$_" }) -join ",")
    $domNb   = $env:USERDOMAIN
    try {
        $de = $dom.GetDirectoryEntry()
        if ($de -and $de.Properties["distinguishedName"] -and $de.Properties["distinguishedName"].Value) {
            $domDn = [string]$de.Properties["distinguishedName"].Value
        }
    } catch {}

    $formatMode = {
        param([string]$ModeRaw, $LevelRaw)
        $m = if (-not [string]::IsNullOrWhiteSpace($ModeRaw)) { $ModeRaw.Trim() } else { "Inconnu" }
        if ($m -eq "Unknown" -and $null -ne $LevelRaw) {
            $lvlText = switch ([int]$LevelRaw) {
                7  { "Windows2016Domain (Niveau 7)" }
                10 { "Windows2025Domain (Niveau 10)" }
                default { "Niveau fonctionnel $LevelRaw" }
            }
            return $lvlText
        }
        return $m
    }

    $domModeRaw = ""; $domModeLvl = $null
    try { $domModeRaw = [string]$dom.DomainMode } catch {}
    try { $domModeLvl = $dom.DomainModeLevel } catch {}
    $domMode = & $formatMode $domModeRaw $domModeLvl

    $forestName = ""; $forestMode = "Inconnu"; $forest = $null
    try {
        $forest = $dom.Forest
        if ($forest) {
            $forestName = [string]$forest.Name
            $fModeRaw = ""; $fModeLvl = $null
            try { $fModeRaw = [string]$forest.ForestMode } catch {}
            try { $fModeLvl = $forest.ForestModeLevel } catch {}
            $forestMode = & $formatMode $fModeRaw $fModeLvl
        }
    } catch {}

    $getOwnerName = {
        param([scriptblock]$Getter)
        try {
            $o = & $Getter
            if ($o -and (-not [string]::IsNullOrWhiteSpace($o.Name))) { return [string]$o.Name }
            return "Indisponible"
        } catch {
            return "Injoignable ($($_.Exception.Message))"
        }
    }

    $fsmoRoles = @(
        [PSCustomObject]@{ Role = "Controleur de schema (Schema Master)";               Portee = "Foret";   Detenteur = (& $getOwnerName { $forest.SchemaRoleOwner }) },
        [PSCustomObject]@{ Role = "Maitre d'attribution de noms (Domain Naming Master)"; Portee = "Foret";   Detenteur = (& $getOwnerName { $forest.NamingRoleOwner }) },
        [PSCustomObject]@{ Role = "Emulateur PDC (PDC Emulator)";                        Portee = "Domaine"; Detenteur = (& $getOwnerName { $dom.PdcRoleOwner }) },
        [PSCustomObject]@{ Role = "Maitre RID (RID Master)";                             Portee = "Domaine"; Detenteur = (& $getOwnerName { $dom.RidRoleOwner }) },
        [PSCustomObject]@{ Role = "Maitre d'infrastructure (Infrastructure Master)";     Portee = "Domaine"; Detenteur = (& $getOwnerName { $dom.InfrastructureRoleOwner }) }
    )

    $dcList = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($dc in @($dom.DomainControllers)) {
            $dcIp = ""; $dcSite = ""; $dcOs = ""; $dcGc = $false; $dcRoles = @()
            try { $dcIp    = [string]$dc.IPAddress } catch {}
            try { $dcSite  = [string]$dc.SiteName } catch {}
            try { $dcOs    = [string]$dc.OSVersion } catch {}
            try { $dcGc    = [bool]$dc.IsGlobalCatalog() } catch {}
            try { $dcRoles = @($dc.Roles | ForEach-Object { [string]$_ }) } catch {}
            $dcList.Add([PSCustomObject]@{
                Name            = [string]$dc.Name
                IPAddress       = if ($dcIp) { $dcIp } else { "N/A" }
                SiteName        = if ($dcSite) { $dcSite } else { "N/A" }
                OSVersion       = if ($dcOs) { $dcOs } else { "Inconnu" }
                IsGlobalCatalog = $dcGc
                Roles           = $dcRoles
            })
        }
    } catch {}

    $horo = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("=== SONDE TOPOLOGIE ACTIVE DIRECTORY (LECTURE SEULE, SANS RSAT) ===")
    [void]$sb.AppendLine("Date               : $horo")
    [void]$sb.AppendLine("Domaine            : $domName ($domDn)")
    [void]$sb.AppendLine("Foret              : $(if ($forestName) { $forestName } else { $domName })")
    [void]$sb.AppendLine("Niveau fonctionnel : Domaine = $domMode | Foret = $forestMode")
    [void]$sb.AppendLine("--- 5 ROLES FSMO ---")
    foreach ($r in $fsmoRoles) { [void]$sb.AppendLine("  [$($r.Portee)] $($r.Role) : $($r.Detenteur)") }
    [void]$sb.AppendLine("--- CONTROLEURS DE DOMAINE ($($dcList.Count)) ---")
    foreach ($dc in $dcList) {
        $gcLbl = if ($dc.IsGlobalCatalog) { "GC=Oui" } else { "GC=Non" }
        $rLbl  = if ($dc.Roles.Count -gt 0) { " | FSMO: " + ($dc.Roles -join ", ") } else { "" }
        [void]$sb.AppendLine("  - $($dc.Name) | IP: $($dc.IPAddress) | Site: $($dc.SiteName) | $gcLbl | OS: $($dc.OSVersion)$rLbl")
    }

    return [PSCustomObject]@{
        InDomain          = $true
        PartOfDomain      = $true
        Statut            = "OK"
        Horodatage        = $horo
        DomainName        = $domName
        DomainDn          = $domDn
        DomainNetBios     = $domNb
        ForestName        = if ($forestName) { $forestName } else { $domName }
        DomainMode        = $domMode
        ForestMode        = $forestMode
        DomainControllers = $dcList.ToArray()
        FsmoRoles         = $fsmoRoles
        Error             = ""
        SummaryText       = $sb.ToString().Trim()
    }
}

function Get-DiagTrameAdSecurityHygiene {
    param(
        [int]$InactiveDays = 90,
        [int]$MaxSample    = 25,
        [switch]$SkipIfWorkgroup
    )

    try { Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue } catch {}

    $envInfo      = Get-DiagTrameEnvironmentMode -SkipDomainProbe
    $partOfDomain = [bool]$envInfo.IsDomain
    $csDomain     = [string]$envInfo.DomainOrWorkgroup
    $horo         = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    if (-not $partOfDomain) {
        return [PSCustomObject]@{
            InDomain              = $false
            PartOfDomain          = $false
            Skipped               = $true
            Statut                = "INFO"
            Horodatage            = $horo
            DomainName            = $csDomain
            DomainDn              = ""
            InactiveThresholdDays = $InactiveDays
            TotalEnabledUsers     = 0
            InactiveUsersCount    = 0
            InactiveUsers         = @()
            PwdNeverExpiresCount  = 0
            PwdNeverExpiresUsers  = @()
            ScorePenalty          = 0
            Findings              = @()
            Error                 = ""
            SummaryText           = "Sonde hygiene AD ignoree : poste en mode Workgroup ($csDomain)."
        }
    }

    $dom      = $null
    $de       = $null
    $searcher = $null
    $resCol   = $null

    try {
        $dom     = [System.DirectoryServices.ActiveDirectory.Domain]::GetCurrentDomain()
        $domName = [string]$dom.Name
        $de      = $dom.GetDirectoryEntry()
        $domDn   = if ($de -and $de.Properties["distinguishedName"] -and $de.Properties["distinguishedName"].Value) {
            [string]$de.Properties["distinguishedName"].Value
        } else {
            (@($domName -split '\.' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { "DC=$_" }) -join ",")
        }

        $searcher = New-Object System.DirectoryServices.DirectorySearcher($de)
        # Comptes utilisateurs actifs uniquement (exclut ACCOUNTDISABLE = bit 2)
        $searcher.Filter      = "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))"
        $searcher.SearchScope = [System.DirectoryServices.SearchScope]::Subtree
        $searcher.PageSize    = 500
        foreach ($propName in @("samaccountname", "displayname", "useraccountcontrol", "lastlogontimestamp", "pwdlastset", "whencreated", "distinguishedname")) {
            [void]$searcher.PropertiesToLoad.Add($propName)
        }

        $nowUtc    = [DateTime]::UtcNow
        $cutoffUtc = $nowUtc.AddDays(-$InactiveDays)

        $totalEnabled   = 0
        $inactiveCount  = 0
        $pwdNoExpCount  = 0
        $inactiveSample = New-Object System.Collections.Generic.List[object]
        $pwdNoExpSample = New-Object System.Collections.Generic.List[object]

        $resCol = $searcher.FindAll()
        foreach ($sr in $resCol) {
            $props = $sr.Properties
            $sam   = if ($props["samaccountname"] -and $props["samaccountname"].Count -gt 0) { [string]$props["samaccountname"][0] } else { "" }
            if ([string]::IsNullOrWhiteSpace($sam) -or $sam -ieq "krbtgt") { continue }

            $totalEnabled++
            $disp = if ($props["displayname"] -and $props["displayname"].Count -gt 0) { [string]$props["displayname"][0] } else { $sam }
            $uacVal = if ($props["useraccountcontrol"] -and $props["useraccountcontrol"].Count -gt 0) { [int64]$props["useraccountcontrol"][0] } else { 0 }

            # 1. Comptes AD inactifs (> InactiveDays jours) via lastLogonTimestamp (ou whenCreated si jamais connecte)
            $lastLogonUtc = $null
            if ($props["lastlogontimestamp"] -and $props["lastlogontimestamp"].Count -gt 0) {
                $llRaw = [int64]$props["lastlogontimestamp"][0]
                if ($llRaw -gt 0) {
                    try { $lastLogonUtc = [DateTime]::FromFileTimeUtc($llRaw) } catch {}
                }
            }
            $createdUtc = $null
            if ($props["whencreated"] -and $props["whencreated"].Count -gt 0) {
                try { $createdUtc = ([DateTime]$props["whencreated"][0]).ToUniversalTime() } catch {}
            }

            $isInactive = $false
            $daysInact  = -1
            $llLabel    = "Jamais connecte"
            if ($null -ne $lastLogonUtc) {
                $daysInact = [int][Math]::Floor(($nowUtc - $lastLogonUtc).TotalDays)
                $llLabel   = $lastLogonUtc.ToLocalTime().ToString("yyyy-MM-dd")
                if ($lastLogonUtc -lt $cutoffUtc) { $isInactive = $true }
            } elseif ($null -ne $createdUtc -and $createdUtc -lt $cutoffUtc) {
                $daysInact  = [int][Math]::Floor(($nowUtc - $createdUtc).TotalDays)
                $llLabel    = "Jamais (cree le $($createdUtc.ToLocalTime().ToString('yyyy-MM-dd')))"
                $isInactive = $true
            }

            if ($isInactive) {
                $inactiveCount++
                if ($inactiveSample.Count -lt $MaxSample) {
                    $inactiveSample.Add([PSCustomObject]@{
                        SamAccountName = $sam
                        DisplayName    = $disp
                        LastLogonDate  = $llLabel
                        DaysInactive   = $daysInact
                    })
                }
            }

            # 2. Mot de passe sans expiration (DONT_EXPIRE_PASSWORD = 0x10000 = 65536)
            if (($uacVal -band 0x10000) -ne 0) {
                $pwdNoExpCount++
                if ($pwdNoExpSample.Count -lt $MaxSample) {
                    $pwdSetLbl = "Inconnu"
                    if ($props["pwdlastset"] -and $props["pwdlastset"].Count -gt 0) {
                        $pRaw = [int64]$props["pwdlastset"][0]
                        if ($pRaw -gt 0) {
                            try { $pwdSetLbl = [DateTime]::FromFileTimeUtc($pRaw).ToLocalTime().ToString("yyyy-MM-dd") } catch {}
                        }
                    }
                    $pwdNoExpSample.Add([PSCustomObject]@{
                        SamAccountName = $sam
                        DisplayName    = $disp
                        PwdLastSet     = $pwdSetLbl
                    })
                }
            }
        }

        $findings = New-Object System.Collections.Generic.List[object]
        $penalty  = 0
        if ($inactiveCount -gt 0) {
            $sevInact = if ($inactiveCount -ge 10) { "CRITIQUE" } else { "ALERTE" }
            $penalty += if ($inactiveCount -ge 10) { 12 } else { 8 }
            $samsInact = (@($inactiveSample | Select-Object -First 6 | ForEach-Object { $_.SamAccountName }) -join ", ")
            $findings.Add([PSCustomObject]@{
                Code              = "AD_INACTIVE_ACCOUNTS"
                Severity          = $sevInact
                Category          = "ActiveDirectory"
                Title             = "$inactiveCount compte(s) AD actif(s) inactif(s) depuis > $InactiveDays jours"
                Detail            = "Echantillon : $samsInact"
                WorkgroupSpecific = $false
            })
        }
        if ($pwdNoExpCount -gt 0) {
            $sevPwd = if ($pwdNoExpCount -ge 10) { "CRITIQUE" } else { "ALERTE" }
            $penalty += if ($pwdNoExpCount -ge 10) { 12 } else { 8 }
            $samsPwd = (@($pwdNoExpSample | Select-Object -First 6 | ForEach-Object { $_.SamAccountName }) -join ", ")
            $findings.Add([PSCustomObject]@{
                Code              = "AD_PWD_NEVER_EXPIRES"
                Severity          = $sevPwd
                Category          = "ActiveDirectory"
                Title             = "$pwdNoExpCount compte(s) AD avec mot de passe sans expiration (DONT_EXPIRE_PASSWORD)"
                Detail            = "Echantillon : $samsPwd"
                WorkgroupSpecific = $false
            })
        }

        $statut = if (@($findings | Where-Object { $_.Severity -eq "CRITIQUE" }).Count -gt 0) {
            "CRITIQUE"
        } elseif ($findings.Count -gt 0) {
            "ALERTE"
        } else {
            "OK"
        }

        $sb = New-Object System.Text.StringBuilder
        [void]$sb.AppendLine("=== SONDE HYGIENE ACTIVE DIRECTORY (LDAP SANS RSAT, LECTURE SEULE) ===")
        [void]$sb.AppendLine("Domaine : $domName ($domDn) | Comptes actifs analyses : $totalEnabled")
        [void]$sb.AppendLine("Comptes inactifs > $InactiveDays j : $inactiveCount")
        [void]$sb.AppendLine("Mots de passe sans expiration (DONT_EXPIRE_PASSWORD) : $pwdNoExpCount")

        return [PSCustomObject]@{
            InDomain              = $true
            PartOfDomain          = $true
            Skipped               = $false
            Statut                = $statut
            Horodatage            = $horo
            DomainName            = $domName
            DomainDn              = $domDn
            InactiveThresholdDays = $InactiveDays
            TotalEnabledUsers     = $totalEnabled
            InactiveUsersCount    = $inactiveCount
            InactiveUsers         = $inactiveSample.ToArray()
            PwdNeverExpiresCount  = $pwdNoExpCount
            PwdNeverExpiresUsers  = $pwdNoExpSample.ToArray()
            ScorePenalty          = $penalty
            Findings              = $findings.ToArray()
            Error                 = ""
            SummaryText           = $sb.ToString().Trim()
        }
    } catch {
        $errMsg = $_.Exception.Message
        return [PSCustomObject]@{
            InDomain              = $false
            PartOfDomain          = $partOfDomain
            Skipped               = $false
            Statut                = "ALERTE"
            Horodatage            = $horo
            DomainName            = $csDomain
            DomainDn              = ""
            InactiveThresholdDays = $InactiveDays
            TotalEnabledUsers     = 0
            InactiveUsersCount    = 0
            InactiveUsers         = @()
            PwdNeverExpiresCount  = 0
            PwdNeverExpiresUsers  = @()
            ScorePenalty          = 0
            Findings              = @()
            Error                 = "Interrogation LDAP impossible : $errMsg"
            SummaryText           = "Sonde hygiene AD (LDAP) impossible : $errMsg"
        }
    } finally {
        if ($resCol)   { try { $resCol.Dispose() } catch {} }
        if ($searcher) { try { $searcher.Dispose() } catch {} }
        if ($de)       { try { $de.Dispose() } catch {} }
    }
}

function Export-DiagTrameAdCsvAgdlpScript {
    param(
        $TopologyData = $null,
        [string]$OutputDir = ""
    )

    $paths = Resolve-DiagTrameAuditPaths
    $destDir = if (-not [string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir } else { $paths.ExportsGpoDir }
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }

    $stamp      = Get-Date -Format "yyyyMMdd_HHmmss"
    $genDate    = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $defaultDn  = "DC=entreprise,DC=local"
    $defaultUpn = "example.local"
    if ($TopologyData -and $TopologyData.InDomain) {
        if (-not [string]::IsNullOrWhiteSpace($TopologyData.DomainDn))   { $defaultDn  = [string]$TopologyData.DomainDn }
        if (-not [string]::IsNullOrWhiteSpace($TopologyData.DomainName)) { $defaultUpn = [string]$TopologyData.DomainName }
    }

    $fileName = "AD_Import_CSV_OU_AGDLP_$stamp.ps1"
    $fullPath = Join-Path -Path $destDir -ChildPath $fileName

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('# DIAGTRAME ENTERPRISE — Import CSV Utilisateurs AD + OU & AGDLP (Idempotent)')
    [void]$sb.AppendLine("# Genere le : $genDate (aucune modification locale)")
    [void]$sb.AppendLine('# Architecture AGDLP : A (Comptes) -> G (GG_<Service>) -> DL (DL_Partage_<Service>_RW) -> P (NTFS)')
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('[CmdletBinding(SupportsShouldProcess = $true)]')
    [void]$sb.AppendLine('param(')
    [void]$sb.AppendLine('    [string]$CsvPath      = ".\utilisateurs_import.csv",')
    [void]$sb.AppendLine('    [string]$Delimiter    = ";",')
    [void]$sb.AppendLine("    [string]`$DomainDn     = `"$defaultDn`",")
    [void]$sb.AppendLine("    [string]`$UpnSuffix    = `"$defaultUpn`",")
    [void]$sb.AppendLine('    [string]$ParentOuName = "Utilisateurs_Entreprise",')
    [void]$sb.AppendLine('    [switch]$GenerateSampleCsv')
    [void]$sb.AppendLine(')')
    [void]$sb.AppendLine('$ErrorActionPreference = "Stop"')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('if ($GenerateSampleCsv) {')
    [void]$sb.AppendLine('    $sampleLines = @(')
    [void]$sb.AppendLine('        "Prenom;Nom;Service;Fonction;OU;GroupeGlobal;MotDePasseInitial",')
    [void]$sb.AppendLine('        "Alice;Martin;Comptabilite;Comptable;Comptabilite;GG_Comptabilite;ChangeMe!2026#",')
    [void]$sb.AppendLine('        "Jean;Dupont;Informatique;Technicien N2;Informatique;GG_Informatique;ChangeMe!2026#"')
    [void]$sb.AppendLine('    )')
    [void]$sb.AppendLine('    [System.IO.File]::WriteAllLines($CsvPath, $sampleLines, (New-Object System.Text.UTF8Encoding($true)))')
    [void]$sb.AppendLine('    Write-Output "[OK] Modele CSV genere : $CsvPath"')
    [void]$sb.AppendLine('    return')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('if (-not (Test-Path -LiteralPath $CsvPath)) { throw "CSV introuvable : $CsvPath (utilisez -GenerateSampleCsv)." }')
    [void]$sb.AppendLine('Import-Module ActiveDirectory -ErrorAction Stop')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('function ConvertTo-AdSamSafe {')
    [void]$sb.AppendLine('    param([string]$Text)')
    [void]$sb.AppendLine('    $norm = $Text.Normalize([System.Text.NormalizationForm]::FormD)')
    [void]$sb.AppendLine('    $out  = New-Object System.Text.StringBuilder')
    [void]$sb.AppendLine('    foreach ($ch in $norm.ToCharArray()) {')
    [void]$sb.AppendLine('        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$out.Append($ch) }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    return (($out.ToString().ToLowerInvariant()) -replace "[^a-z0-9\.\-_]", "")')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function Ensure-AdOu {')
    [void]$sb.AppendLine('    param([string]$Name, [string]$ParentPath)')
    [void]$sb.AppendLine('    $dn = "OU=$Name,$ParentPath"')
    [void]$sb.AppendLine('    if ($null -eq (Get-ADOrganizationalUnit -Filter "Name -eq ''$Name''" -SearchBase $ParentPath -SearchScope OneLevel -ErrorAction SilentlyContinue)) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($dn, "Creer OU AD")) { New-ADOrganizationalUnit -Name $Name -Path $ParentPath -ProtectedFromAccidentalDeletion $true; Write-Output "[CREE] OU : $dn" }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    return $dn')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function Ensure-AdGroup {')
    [void]$sb.AppendLine('    param([string]$Name, [ValidateSet("Global","DomainLocal")][string]$Scope, [string]$Path, [string]$Description)')
    [void]$sb.AppendLine('    if ($null -eq (Get-ADGroup -Filter "SamAccountName -eq ''$Name''" -ErrorAction SilentlyContinue)) {')
    [void]$sb.AppendLine('        if ($PSCmdlet.ShouldProcess($Name, "Creer groupe $Scope")) { New-ADGroup -Name $Name -SamAccountName $Name -GroupScope $Scope -GroupCategory Security -Path $Path -Description $Description; Write-Output "[CREE] Groupe $Scope : $Name" }')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('function Ensure-AdGroupMember {')
    [void]$sb.AppendLine('    param([string]$GroupName, [string]$MemberSam)')
    [void]$sb.AppendLine('    $members = @(Get-ADGroupMember -Identity $GroupName -ErrorAction SilentlyContinue | Select-Object -ExpandProperty SamAccountName)')
    [void]$sb.AppendLine('    if ($members -notcontains $MemberSam -and $PSCmdlet.ShouldProcess("$MemberSam -> $GroupName", "Ajouter membre AGDLP")) {')
    [void]$sb.AppendLine('        Add-ADGroupMember -Identity $GroupName -Members $MemberSam')
    [void]$sb.AppendLine('        Write-Output "[AGDLP] $MemberSam -> $GroupName"')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$rootOuDn = Ensure-AdOu -Name $ParentOuName -ParentPath $DomainDn')
    [void]$sb.AppendLine('$ggOuDn   = Ensure-AdOu -Name "Groupes_Globaux" -ParentPath $rootOuDn')
    [void]$sb.AppendLine('$dlOuDn   = Ensure-AdOu -Name "Groupes_Locaux"  -ParentPath $rootOuDn')
    [void]$sb.AppendLine('$rows = @(Import-Csv -LiteralPath $CsvPath -Delimiter $Delimiter)')
    [void]$sb.AppendLine('$created = 0; $existing = 0; $errors = 0')
    [void]$sb.AppendLine('foreach ($row in $rows) {')
    [void]$sb.AppendLine('    try {')
    [void]$sb.AppendLine('        $prenom  = ([string]$row.Prenom).Trim(); $nom = ([string]$row.Nom).Trim()')
    [void]$sb.AppendLine('        if ([string]::IsNullOrWhiteSpace($prenom) -or [string]::IsNullOrWhiteSpace($nom)) { continue }')
    [void]$sb.AppendLine('        $service = if (-not [string]::IsNullOrWhiteSpace($row.Service)) { $row.Service.Trim() } else { "General" }')
    [void]$sb.AppendLine('        $ouName  = if (-not [string]::IsNullOrWhiteSpace($row.OU)) { $row.OU.Trim() } else { $service }')
    [void]$sb.AppendLine('        $samRaw  = ConvertTo-AdSamSafe ($prenom.Substring(0,1) + "." + $nom)')
    [void]$sb.AppendLine('        $sam     = if ($samRaw.Length -gt 20) { $samRaw.Substring(0,20) } else { $samRaw }')
    [void]$sb.AppendLine('        $upn     = "$sam@$UpnSuffix"; $displayName = "$prenom $nom"')
    [void]$sb.AppendLine('        $targetOu = Ensure-AdOu -Name $ouName -ParentPath $rootOuDn')
    [void]$sb.AppendLine('        $ggName = if (-not [string]::IsNullOrWhiteSpace($row.GroupeGlobal)) { $row.GroupeGlobal.Trim() } else { "GG_" + ($service -replace "\s+", "_") }')
    [void]$sb.AppendLine('        $dlName = "DL_Partage_" + ($service -replace "\s+", "_") + "_RW"')
    [void]$sb.AppendLine('        Ensure-AdGroup -Name $ggName -Scope Global -Path $ggOuDn -Description "Groupe Global ($service)"')
    [void]$sb.AppendLine('        Ensure-AdGroup -Name $dlName -Scope DomainLocal -Path $dlOuDn -Description "Groupe Local ressource ($service)"')
    [void]$sb.AppendLine('        Ensure-AdGroupMember -GroupName $dlName -MemberSam $ggName')
    [void]$sb.AppendLine('        if ($null -eq (Get-ADUser -Filter "SamAccountName -eq ''$sam''" -ErrorAction SilentlyContinue)) {')
    [void]$sb.AppendLine('            $pwdPlain = if (-not [string]::IsNullOrWhiteSpace($row.MotDePasseInitial)) { $row.MotDePasseInitial.Trim() } else { "ChangeMe!2026#" }')
    [void]$sb.AppendLine('            $secPwd   = ConvertTo-SecureString -String $pwdPlain -AsPlainText -Force')
    [void]$sb.AppendLine('            if ($PSCmdlet.ShouldProcess("$displayName ($sam) -> $targetOu", "Creer compte AD")) {')
    [void]$sb.AppendLine('                New-ADUser -Name $displayName -GivenName $prenom -Surname $nom -DisplayName $displayName -SamAccountName $sam -UserPrincipalName $upn -Department $service -Title ([string]$row.Fonction) -Path $targetOu -AccountPassword $secPwd -ChangePasswordAtLogon $true -Enabled $true')
    [void]$sb.AppendLine('                Write-Output "[CREE] Utilisateur : $sam ($upn)"; $created++')
    [void]$sb.AppendLine('            }')
    [void]$sb.AppendLine('        } else { $existing++ }')
    [void]$sb.AppendLine('        Ensure-AdGroupMember -GroupName $ggName -MemberSam $sam')
    [void]$sb.AppendLine('    } catch { Write-Warning "[ERREUR] $($row.Prenom) $($row.Nom) : $($_.Exception.Message)"; $errors++ }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('Write-Output "=== BILAN CSV/AGDLP : Crees=$created | Existants=$existing | Erreurs=$errors ==="')

    $scriptText = $sb.ToString().Trim() + "`r`n"
    $chk = Test-DiagTramePsSyntax -ScriptText $scriptText
    if (-not $chk.Valid) { throw "Erreur syntaxe script CSV/AGDLP : $($chk.Errors[0].Message)" }
    Write-DiagTrameAuditUtf8Bom -Path $fullPath -Content $scriptText

    return [PSCustomObject]@{
        Title      = "Modele Import CSV + OU/AGDLP"
        FileName   = $fileName
        FilePath   = $fullPath
        ScriptText = $scriptText
    }
}

function Export-DiagTrameAdDelegationN1Script {
    param(
        $TopologyData = $null,
        [string]$OutputDir = ""
    )

    $paths = Resolve-DiagTrameAuditPaths
    $destDir = if (-not [string]::IsNullOrWhiteSpace($OutputDir)) { $OutputDir } else { $paths.ExportsGpoDir }
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Path $destDir -Force | Out-Null }

    $stamp     = Get-Date -Format "yyyyMMdd_HHmmss"
    $genDate   = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $defaultDn = "DC=entreprise,DC=local"
    $defaultNb = "ENTREPRISE"
    if ($TopologyData -and $TopologyData.InDomain) {
        if (-not [string]::IsNullOrWhiteSpace($TopologyData.DomainDn))      { $defaultDn = [string]$TopologyData.DomainDn }
        if (-not [string]::IsNullOrWhiteSpace($TopologyData.DomainNetBios)) { $defaultNb = [string]$TopologyData.DomainNetBios }
    }

    $fileName = "AD_Delegation_N1_ResetPwd_$stamp.ps1"
    $fullPath = Join-Path -Path $destDir -ChildPath $fileName

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('# DIAGTRAME ENTERPRISE — Delegation Support N1 (Reset Password uniquement, dsacls)')
    [void]$sb.AppendLine("# Genere le : $genDate | Strictement idempotent (moindre privilege / Tiering AD)")
    [void]$sb.AppendLine("# Reversibilite : dsacls `"OU=Utilisateurs,$defaultDn`" /R `"$defaultNb\GG_Support_N1`"")
    [void]$sb.AppendLine('# ==============================================================================')
    [void]$sb.AppendLine('[CmdletBinding(SupportsShouldProcess = $true)]')
    [void]$sb.AppendLine('param(')
    [void]$sb.AppendLine("    [string]`$TargetOuDn    = `"OU=Utilisateurs,$defaultDn`",")
    [void]$sb.AppendLine("    [string]`$DelegateGroup = `"$defaultNb\GG_Support_N1`",")
    [void]$sb.AppendLine('    [switch]$IncludeUnlockAccount,')
    [void]$sb.AppendLine('    [switch]$AuditOnly')
    [void]$sb.AppendLine(')')
    [void]$sb.AppendLine('$ErrorActionPreference = "Stop"')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$dsaclsExe = Join-Path -Path $env:WINDIR -ChildPath "System32\dsacls.exe"')
    [void]$sb.AppendLine('if (-not (Test-Path -LiteralPath $dsaclsExe)) { throw "dsacls.exe introuvable (executer sur DC ou poste RSAT AD DS)." }')
    [void]$sb.AppendLine('try {')
    [void]$sb.AppendLine('    $ouEntry = [ADSI]"LDAP://$TargetOuDn"')
    [void]$sb.AppendLine('    if ([string]::IsNullOrWhiteSpace([string]$ouEntry.distinguishedName)) { throw "OU introuvable." }')
    [void]$sb.AppendLine('    Write-Output "[OK] OU cible verifiee : $($ouEntry.distinguishedName)"')
    [void]$sb.AppendLine('} catch { throw "OU cible injoignable ($TargetOuDn) : $($_.Exception.Message)" }')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$currentAcl = ((& $dsaclsExe $TargetOuDn 2>&1) | Out-String)')
    [void]$sb.AppendLine('$escapedGrp = [regex]::Escape($DelegateGroup)')
    [void]$sb.AppendLine('if ($AuditOnly) {')
    [void]$sb.AppendLine('    $matched = @($currentAcl -split "`r?`n" | Where-Object { $_ -match $escapedGrp -or $_ -match "Reset Password|pwdLastSet|lockoutTime" })')
    [void]$sb.AppendLine('    if ($matched.Count -eq 0) { Write-Output "Aucune ACE trouvee pour $DelegateGroup." } else { $matched | ForEach-Object { Write-Output $_ } }')
    [void]$sb.AppendLine('    return')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('$rules = @(')
    [void]$sb.AppendLine('    [PSCustomObject]@{ Label = "Reset Password"; CheckRegex = "Reset Password"; Ace = "${DelegateGroup}:CA;Reset Password;user" },')
    [void]$sb.AppendLine('    [PSCustomObject]@{ Label = "pwdLastSet";     CheckRegex = "pwdLastSet";     Ace = "${DelegateGroup}:RPWP;pwdLastSet;user" }')
    [void]$sb.AppendLine(')')
    [void]$sb.AppendLine('if ($IncludeUnlockAccount) {')
    [void]$sb.AppendLine('    $rules += [PSCustomObject]@{ Label = "lockoutTime"; CheckRegex = "lockoutTime"; Ace = "${DelegateGroup}:RPWP;lockoutTime;user" }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('foreach ($rule in $rules) {')
    [void]$sb.AppendLine('    if ($currentAcl -match "(?is)$escapedGrp[^\r\n]*$($rule.CheckRegex)") {')
    [void]$sb.AppendLine('        Write-Output "[OK - DEJA DELEGUE] $($rule.Label) pour $DelegateGroup"; continue')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('    if ($PSCmdlet.ShouldProcess($TargetOuDn, "dsacls /I:S /G $($rule.Ace)")) {')
    [void]$sb.AppendLine('        & $dsaclsExe $TargetOuDn /I:S /G $rule.Ace | Out-Null')
    [void]$sb.AppendLine('        if ($LASTEXITCODE -ne 0) { throw "Echec dsacls ($LASTEXITCODE) sur $($rule.Ace)." }')
    [void]$sb.AppendLine('        Write-Output "[APPLIQUE] $($rule.Label) -> $($rule.Ace)"')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('Write-Output "[OK] Delegation Support N1 terminee."')

    $scriptText = $sb.ToString().Trim() + "`r`n"
    $chk = Test-DiagTramePsSyntax -ScriptText $scriptText
    if (-not $chk.Valid) { throw "Erreur syntaxe script Delegation N1 : $($chk.Errors[0].Message)" }
    Write-DiagTrameAuditUtf8Bom -Path $fullPath -Content $scriptText

    return [PSCustomObject]@{
        Title      = "Script Delegation N1 (dsacls)"
        FileName   = $fileName
        FilePath   = $fullPath
        ScriptText = $scriptText
    }
}

# ==============================================================================
# 10. ORCHESTRATEUR AUDIT RAPIDE PME 1-CLIC (v9.0)
#     Enchaine : 1) Decouverte LAN, 2) Securite locale, 3) Sante materielle,
#     4) Snapshot client + Scoring Avant/Apres + Rapport Pro HTML.
# ==============================================================================
function Invoke-DiagTrameQuickPmeAudit {
    [CmdletBinding()]
    param(
        [string]$BaseDir             = "",
        [string]$ClientName          = "PME_Audit_Rapide",
        [string]$CheminDb            = "",
        [string]$ClientsRootOverride = "",
        [string]$LogPath             = "",
        [ValidateSet("Auto", "Avant", "Apres", "Suivi")]
        [string]$SnapshotPhase       = "Auto",
        [switch]$FastMode
    )

    $swTotal = [System.Diagnostics.Stopwatch]::StartNew()

    $writeLog = {
        param([string]$Lvl, [string]$Msg)
        if (Test-Path "Function:\Write-DiagTrameLog") {
            if ([string]::IsNullOrWhiteSpace($LogPath)) {
                Write-DiagTrameLog -Level $Lvl -Module "QuickAuditPME" -Message $Msg
            } else {
                Write-DiagTrameLog -Level $Lvl -Module "QuickAuditPME" -Message $Msg -LogPath $LogPath
            }
        }
    }

    $paths = Resolve-DiagTrameAuditPaths
    if ([string]::IsNullOrWhiteSpace($BaseDir)) { $BaseDir = $paths.Root }
    if ([string]::IsNullOrWhiteSpace($CheminDb)) {
        $candDb = Join-Path -Path (Join-Path -Path (Join-Path -Path $BaseDir -ChildPath "_Sources") -ChildPath "Data") -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $candDb) { $CheminDb = $candDb }
    }

    $safeClient = if ([string]::IsNullOrWhiteSpace($ClientName)) { "PME_Audit_Rapide" } else { $ClientName.Trim() }
    if (Test-Path "Function:\Get-DiagTrameValidatedClientName") {
        $vc = Get-DiagTrameValidatedClientName -ClientName $safeClient
        if ($vc.IsValid) { $safeClient = $vc.Clean } else { $safeClient = "PME_Audit_Rapide" }
    }

    $stepsLog = New-Object System.Collections.Generic.List[object]
    & $writeLog "INFO" "=== Demarrage Audit Rapide PME 1-clic (client=$safeClient, FastMode=$FastMode) ==="

    # Chargement defensif des modules complementaires si non deja charges
    $modDir = if ($PSScriptRoot) { $PSScriptRoot } else { Join-Path -Path (Join-Path -Path $BaseDir -ChildPath "_Sources") -ChildPath "Modules" }
    foreach ($depMod in @("DiagTrame.Logging.ps1", "DiagTrame.Validation.ps1", "DiagTrame.LocalSecurity.ps1", "DiagTrame.HardwareHealth.ps1", "DiagTrame.Clients.ps1", "DiagTrame.Scoring.ps1", "DiagTrame.Report.ps1")) {
        $depPath = Join-Path -Path $modDir -ChildPath $depMod
        $needLoad = switch ($depMod) {
            "DiagTrame.Logging.ps1"        { -not (Test-Path "Function:\Write-DiagTrameLog") }
            "DiagTrame.Validation.ps1"     { -not (Test-Path "Function:\Get-DiagTrameValidatedPath") }
            "DiagTrame.LocalSecurity.ps1"  { -not (Test-Path "Function:\Invoke-DiagTrameLocalSecurityAudit") }
            "DiagTrame.HardwareHealth.ps1" { -not (Test-Path "Function:\Invoke-DiagTrameHardwareHealthCheck") }
            "DiagTrame.Clients.ps1"        { -not (Test-Path "Function:\Save-DiagTrameClientSnapshot") }
            "DiagTrame.Scoring.ps1"        { -not (Test-Path "Function:\Invoke-DiagTrameBeforeAfterScoring") }
            "DiagTrame.Report.ps1"         { -not (Test-Path "Function:\Export-RapportCompletBackend") }
            default { $false }
        }
        if ($needLoad -and (Test-Path -LiteralPath $depPath -PathType Leaf)) {
            try { . $depPath } catch { & $writeLog "WARN" "Chargement module $depMod echoue : $($_.Exception.Message)" }
        }
    }

    # --------------------------------------------------------------------------
    # ETAPE 1/4 : Decouverte LAN (Invoke-DiagTrameLanDiscovery optimisee v8.7a)
    # --------------------------------------------------------------------------
    $lanResult = $null
    $lanCount  = 0
    $lanSubnet = "Inconnu"
    try {
        & $writeLog "INFO" "Etape 1/4 : Lancement decouverte LAN (Invoke-DiagTrameLanDiscovery)..."
        if ($FastMode) {
            $lanResult = Invoke-DiagTrameLanDiscovery -SkipPingSweep
        } else {
            $lanResult = Invoke-DiagTrameLanDiscovery -PingTimeoutMs 180 -PortTimeoutMs 200
        }
        if ($lanResult) {
            $lanCount  = if ($lanResult.PSObject.Properties["HostCount"]) { [int]$lanResult.HostCount } elseif ($lanResult.PSObject.Properties["Hosts"]) { @($lanResult.Hosts).Count } else { 0 }
            $lanSubnet = if ($lanResult.PSObject.Properties["SubnetCidr"]) { [string]$lanResult.SubnetCidr } else { "LAN Local" }
        }
        $s1Msg = "Sous-reseau $lanSubnet : $lanCount equipement(s) detecte(s)"
        & $writeLog "INFO" "Etape 1/4 terminee : $s1Msg"
        $stepsLog.Add([PSCustomObject]@{ Step = 1; Name = "Decouverte LAN"; Status = "OK"; Detail = $s1Msg })
    } catch {
        & $writeLog "ERROR" "Etape 1/4 (Decouverte LAN) en erreur : $($_.Exception.Message)"
        $stepsLog.Add([PSCustomObject]@{ Step = 1; Name = "Decouverte LAN"; Status = "ALERTE"; Detail = $_.Exception.Message })
    }

    # --------------------------------------------------------------------------
    # ETAPE 2/4 : Audit securite locale (DiagTrame.LocalSecurity.ps1)
    # --------------------------------------------------------------------------
    $secResult    = $null
    $secScore     = 80
    $secNonConf   = 0
    $secFindings  = New-Object System.Collections.Generic.List[object]
    try {
        & $writeLog "INFO" "Etape 2/4 : Lancement audit securite locale (DiagTrame.LocalSecurity.ps1)..."
        if (Test-Path "Function:\Invoke-DiagTrameLocalSecurityAudit") {
            $secResult = Invoke-DiagTrameLocalSecurityAudit
        }
        if ($secResult -and $secResult.PSObject.Properties["Checks"]) {
            $checksArr = @($secResult.Checks)
            $ncArr     = @($checksArr | Where-Object { $_.Status -eq "NonConforme" })
            $secNonConf = $ncArr.Count
            $critCnt   = @($ncArr | Where-Object { $_.Severity -eq "CRITIQUE" }).Count
            $warnCnt   = @($ncArr | Where-Object { $_.Severity -eq "ALERTE" }).Count
            $secScore  = [Math]::Max(15, 100 - ($critCnt * 22) - ($warnCnt * 10))
            foreach ($c in $ncArr) {
                $fCode = if ($c.PSObject.Properties["Code"] -and (-not [string]::IsNullOrWhiteSpace([string]$c.Code))) { [string]$c.Code } else { [string]$c.Id }
                $secFindings.Add([PSCustomObject]@{
                    HostName = $env:COMPUTERNAME
                    Code     = $fCode
                    Severity = [string]$c.Severity
                    Category = if ($c.PSObject.Properties["Category"]) { [string]$c.Category } else { "Securite" }
                    Title    = [string]$c.Name
                    Detail   = [string]$c.Detail
                })
            }
            $s2St = if ($critCnt -gt 0) { "CRITIQUE" } elseif ($warnCnt -gt 0) { "ALERTE" } else { "OK" }
            $s2Msg = "Score securite locale $secScore/100 ($($checksArr.Count) controle(s), $secNonConf derive(s))"
            & $writeLog "INFO" "Etape 2/4 terminee : $s2Msg"
            $stepsLog.Add([PSCustomObject]@{ Step = 2; Name = "Securite locale"; Status = $s2St; Detail = $s2Msg })
        } else {
            & $writeLog "WARN" "Etape 2/4 : Invoke-DiagTrameLocalSecurityAudit indisponible"
            $stepsLog.Add([PSCustomObject]@{ Step = 2; Name = "Securite locale"; Status = "ALERTE"; Detail = "Module DiagTrame.LocalSecurity.ps1 indisponible" })
        }
    } catch {
        & $writeLog "ERROR" "Etape 2/4 (Securite locale) en erreur : $($_.Exception.Message)"
        $stepsLog.Add([PSCustomObject]@{ Step = 2; Name = "Securite locale"; Status = "ALERTE"; Detail = $_.Exception.Message })
    }

    # --------------------------------------------------------------------------
    # ETAPE 3/4 : Sante materielle (DiagTrame.HardwareHealth.ps1)
    # --------------------------------------------------------------------------
    $hwResult  = $null
    $hwWorst   = "OK"
    $hwSummary = "Non releve"
    try {
        & $writeLog "INFO" "Etape 3/4 : Lancement controle sante materielle (DiagTrame.HardwareHealth.ps1)..."
        if (Test-Path "Function:\Invoke-DiagTrameHardwareHealthCheck") {
            $hwResult = Invoke-DiagTrameHardwareHealthCheck
        }
        $hwChecks = $null
        if ($hwResult) {
            if ($hwResult.PSObject.Properties["Results"] -and $null -ne $hwResult.Results) {
                $hwChecks = @($hwResult.Results)
            } elseif ($hwResult.PSObject.Properties["Checks"] -and $null -ne $hwResult.Checks) {
                $hwChecks = @($hwResult.Checks)
            }
        }
        if ($null -ne $hwChecks) {
            if ($hwResult.PSObject.Properties["GlobalStatus"] -and $hwResult.GlobalStatus) {
                $hwWorst = [string]$hwResult.GlobalStatus
            } elseif ($hwResult.PSObject.Properties["OverallStatus"] -and $hwResult.OverallStatus) {
                $hwWorst = [string]$hwResult.OverallStatus
            } else {
                foreach ($hc in $hwChecks) {
                    if ($hc.Status -eq "CRITIQUE") { $hwWorst = "CRITIQUE"; break }
                    elseif ($hc.Status -eq "ALERTE" -and $hwWorst -ne "CRITIQUE") { $hwWorst = "ALERTE" }
                }
            }
            $hwSummary = (@($hwChecks | ForEach-Object { "$($_.Name)=$($_.Status)" }) -join " | ")
            if ($hwWorst -eq "CRITIQUE") {
                $secScore = [Math]::Max(15, $secScore - 15)
            } elseif ($hwWorst -eq "ALERTE") {
                $secScore = [Math]::Max(15, $secScore - 5)
            }
            & $writeLog "INFO" "Etape 3/4 terminee : Statut=$hwWorst ($hwSummary)"
            $stepsLog.Add([PSCustomObject]@{ Step = 3; Name = "Sante materielle"; Status = $hwWorst; Detail = $hwSummary })
        } else {
            & $writeLog "WARN" "Etape 3/4 : Invoke-DiagTrameHardwareHealthCheck indisponible"
            $stepsLog.Add([PSCustomObject]@{ Step = 3; Name = "Sante materielle"; Status = "ALERTE"; Detail = "Module DiagTrame.HardwareHealth.ps1 indisponible" })
        }
    } catch {
        & $writeLog "ERROR" "Etape 3/4 (Sante materielle) en erreur : $($_.Exception.Message)"
        $stepsLog.Add([PSCustomObject]@{ Step = 3; Name = "Sante materielle"; Status = "ALERTE"; Detail = $_.Exception.Message })
    }

    # --------------------------------------------------------------------------
    # ETAPE 4/4 : Snapshot client + Scoring Avant/Apres + Rapport Pro HTML
    # --------------------------------------------------------------------------
    $envModeInfo = Get-DiagTrameEnvironmentMode -SkipDomainProbe
    $envModeStr  = if ($envModeInfo -and $envModeInfo.Mode) { [string]$envModeInfo.Mode } else { "Workgroup" }
    $domLabel    = if ($envModeInfo -and $envModeInfo.DomainOrWorkgroup) { [string]$envModeInfo.DomainOrWorkgroup } else { $env:USERDOMAIN }

    $localHostEntry = [PSCustomObject]@{
        HostName         = $env:COMPUTERNAME
        Reachable        = $true
        PartOfDomain     = ($envModeStr -eq "DomainAD")
        Domain           = $domLabel
        OsCaption        = "Windows"
        Transport        = "Local"
        SecurityScore    = $secScore
        FirewallProfiles = @()
        FirewallDisabled = @()
        Smb1Active       = (@($secFindings | Where-Object { $_.Code -eq "SMB1_ACTIVE" }).Count -gt 0)
        LocalAdmins      = @()
        RiskyServices    = @()
        WuServiceStart   = "Auto"
        NoAutoUpdate     = $false
        RebootPending    = $false
        WsusEnabled      = $false
        WsusServer       = ""
        LastKbId         = "N/A"
        LastKbDate       = ""
        LastKbAgeDays    = 0
        Findings         = $secFindings.ToArray()
    }

    $fleetAuditData = [PSCustomObject]@{
        Horodatage      = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        EnvironmentMode = $envModeStr
        AverageScore    = $secScore
        Hosts           = @($localHostEntry)
        RawSummaryText  = "Audit Rapide PME 1-clic | LAN ($lanSubnet) : $lanCount hote(s) | Securite locale : $secScore/100 ($secNonConf derive(s)) | Materiel : $hwSummary"
    }

    $snapRes    = $null
    $scoringRes = $null
    $reportRes  = $null
    try {
        & $writeLog "INFO" "Etape 4/4 : Sauvegarde snapshot client, scoring Avant/Apres et generation Rapport Pro HTML..."
        if (Test-Path "Function:\Save-DiagTrameClientSnapshot") {
            $snapRes = Save-DiagTrameClientSnapshot -ClientName $safeClient -AuditData $fleetAuditData -Phase $SnapshotPhase -Note "Audit Rapide PME 1-clic (v9.0)" -ClientsRootOverride $ClientsRootOverride
            if ($snapRes -and $snapRes.Ok) {
                & $writeLog "INFO" "Snapshot client sauvegarde : $($snapRes.FilePath) (Phase=$($snapRes.PhaseLabel))"
            }
        }

        $clientDeltaObj = $null
        if (Test-Path "Function:\Invoke-DiagTrameBeforeAfterScoring") {
            $scoringRes = Invoke-DiagTrameBeforeAfterScoring -ClientName $safeClient -ClientsRootOverride $ClientsRootOverride -IncludeLocalSummary
            if ($scoringRes -and $scoringRes.Ok) {
                if ($scoringRes.HasComparison -and $scoringRes.DeltaSource) {
                    $clientDeltaObj = $scoringRes.DeltaSource
                } else {
                    $clientDeltaObj = [PSCustomObject]@{
                        HasComparison    = $false
                        ScoringHtmlBlock = $scoringRes.HtmlBlock
                    }
                }
                & $writeLog "INFO" "Scoring Avant/Apres calcule : $($scoringRes.Verdict)"
            }
        }

        $notesSb = New-Object System.Text.StringBuilder
        [void]$notesSb.AppendLine("Audit Rapide PME (1 clic — DiagTrame v9.0) — Client : $safeClient")
        [void]$notesSb.AppendLine("1. Decouverte LAN ($lanSubnet) : $lanCount equipement(s) detecte(s).")
        [void]$notesSb.AppendLine("2. Securite locale : Score $secScore/100 ($secNonConf non-conformite(s)).")
        [void]$notesSb.AppendLine("3. Sante materielle : Statut $hwWorst ($hwSummary).")
        if ($scoringRes -and $scoringRes.Ok) {
            [void]$notesSb.AppendLine("4. Scoring client : $($scoringRes.Verdict)")
        }

        if (Test-Path "Function:\Export-RapportCompletBackend") {
            # Construit le contexte de rapport directement depuis les sondes QuickAuditPME (evite ~25s de re-collecte sequentielle + tracert)
            $pmeRamTot = 0; $pmeRamFree = 0; $pmeRamUsed = 0; $pmeRamPct = 0; $pmeRamSt = "OK"
            $pmeDisks  = New-Object System.Collections.Generic.List[object]
            $pmeParts  = New-Object System.Collections.Generic.List[object]
            if ($hwResult -and $hwResult.PSObject.Properties["Results"] -and $hwResult.Results) {
                foreach ($hr in @($hwResult.Results)) {
                    if ($hr.Id -eq "HW-RAM" -and $hr.Data) {
                        $pmeRamTot  = [double]$hr.Data.TotalGb
                        $pmeRamFree = [double]$hr.Data.FreeGb
                        $pmeRamUsed = [math]::Round([Math]::Max(0, $pmeRamTot - $pmeRamFree), 2)
                        $pmeRamPct  = [double]$hr.Data.UsedPct
                        $pmeRamSt   = if ($hr.Status -eq "CRITIQUE") { "ECHEC" } elseif ($hr.Status -eq "ALERTE") { "ALERTE" } else { "OK" }
                    } elseif ($hr.Id -eq "HW-SMART" -and $hr.Data) {
                        foreach ($dk in @($hr.Data)) {
                            $dkSt = if ($dk.Status -eq "CRITIQUE") { "ECHEC" } elseif ($dk.Status -eq "ALERTE") { "ALERTE" } else { "OK" }
                            $pmeDisks.Add([PSCustomObject]@{ Modele = [string]$dk.Model; TypeMedia = [string]$dk.Media; TailleGo = $dk.SizeGb; Sante = [string]$dk.Health; Statut = $dkSt })
                        }
                    }
                }
            }
            try {
                foreach ($drv in @([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed -and $_.IsReady })) {
                    $totG = if ($drv.TotalSize -gt 0) { [math]::Round($drv.TotalSize / 1GB, 2) } else { 0 }
                    $libG = [math]::Round($drv.AvailableFreeSpace / 1GB, 2)
                    $pctL = if ($drv.TotalSize -gt 0) { [math]::Round(($drv.AvailableFreeSpace / $drv.TotalSize) * 100, 1) } else { 0 }
                    $pSt  = if ($pctL -lt 10) { "ECHEC" } elseif ($pctL -lt 20) { "ALERTE" } else { "OK" }
                    $pmeParts.Add([PSCustomObject]@{ Lettre = $drv.Name.TrimEnd('\'); NomVolume = $(if ($drv.VolumeLabel) { $drv.VolumeLabel } else { "Disque local" }); LibreGo = $libG; TotalGo = $totG; PourcentLibre = $pctL; Statut = $pSt })
                }
            } catch {}

            $pmeHwScore = if ($hwWorst -eq "CRITIQUE") { 45 } elseif ($hwWorst -eq "ALERTE") { 75 } else { 100 }
            $pmeInteg = [PSCustomObject]@{
                ScoreGlobal      = $secScore
                EtatLabel        = $(if ($secScore -ge 80) { "Système Sain" } elseif ($secScore -ge 55) { "Vigilance requise" } else { "Intervention critique" })
                ResumePeriphs    = "Audit Rapide PME — Matériel : $hwSummary"
                BarCpuRam        = [PSCustomObject]@{ Titre = "Processeur & RAM"; Score = $(if ($pmeRamSt -eq "OK") { 100 } elseif ($pmeRamSt -eq "ALERTE") { 70 } else { 40 }); Statut = $pmeRamSt; Detail = "RAM $pmeRamPct % ($pmeRamUsed/$pmeRamTot Go)" }
                BarStockage      = [PSCustomObject]@{ Titre = "Stockage & S.M.A.R.T."; Score = $pmeHwScore; Statut = $(if ($hwWorst -eq "CRITIQUE") { "ECHEC" } elseif ($hwWorst -eq "ALERTE") { "ALERTE" } else { "OK" }); Detail = $hwSummary }
                BarReseau        = [PSCustomObject]@{ Titre = "Réseau LAN"; Score = $(if ($lanCount -gt 0) { 100 } else { 70 }); Statut = $(if ($lanCount -gt 0) { "OK" } else { "ALERTE" }); Detail = "$lanSubnet ($lanCount équipement(s))" }
                BarSecurite      = [PSCustomObject]@{ Titre = "Sécurité locale"; Score = $secScore; Statut = $(if ($secNonConf -eq 0) { "OK" } elseif ($secScore -lt 60) { "ECHEC" } else { "ALERTE" }); Detail = "$secScore/100 ($secNonConf dérive(s))" }
                BarBatterie      = [PSCustomObject]@{ Titre = "Batterie"; Score = 100; Statut = "OK"; Detail = "Non évalué en mode PME rapide" }
                FamillesPnp      = @()
                DefautsMateriels = @()
            }
            $pmeCachedDiag = [PSCustomObject]@{
                Net = [PSCustomObject]@{
                    PasserelleDetectee = ""
                    Tests              = @([PSCustomObject]@{ Nom = "Découverte LAN ($lanSubnet)"; Statut = $(if ($lanCount -gt 0) { "OK" } else { "ALERTE" }); Detail = "$lanCount équipement(s) détecté(s)" })
                    Tracert            = @()
                }
                NetQual = $null
                Sec     = [PSCustomObject]@{
                    PareFeu        = @([PSCustomObject]@{ Nom = "Audit Sécurité Locale"; Statut = $(if ($secNonConf -eq 0) { "OK" } else { "ALERTE" }); Detail = "$secScore/100 ($secNonConf dérive(s))" })
                    Partages       = @()
                    LecteursReseau = @()
                }
                Svcs    = @([PSCustomObject]@{ Nom = "Contrôles PME"; Role = "Audit rapide"; Statut = $(if ($secNonConf -eq 0) { "OK" } else { "ALERTE" }); Etat = "Effectué"; ModeDemarrage = "Auto" })
                Sys     = [PSCustomObject]@{
                    NomPC               = $env:COMPUTERNAME
                    EnDomaine           = ($envModeStr -eq "DomainAD")
                    Domaine             = $domLabel
                    Utilisateur         = "$env:USERDOMAIN\$env:USERNAME"
                    DateCollecte        = (Get-Date -Format "dd/MM/yyyy HH:mm:ss")
                    VersionWindows      = "Windows"
                    BuildWindows        = [System.Environment]::OSVersion.Version.ToString()
                    Uptime              = "Mode PME rapide"
                    Processeur          = "$([Environment]::ProcessorCount) thread(s) logique(s)"
                    RamUtiliseeGo       = $pmeRamUsed
                    RamTotaleGo         = $pmeRamTot
                    RamPourcentUtil     = $pmeRamPct
                    RamStatut           = $pmeRamSt
                    Partitions          = $pmeParts.ToArray()
                    DisquesPhysiques    = $pmeDisks.ToArray()
                    Evenements          = @()
                    EvenementsCritiques = @()
                }
                Exp        = [PSCustomObject]@{ IpPublique = "Mode PME rapide"; ProxyActif = $false; ProxyServeur = ""; HostsAnomalies = @(); BsodDumps = @(); StartupItems = @() }
                RelBsod    = $null
                Bottleneck = $null
                Integ      = $pmeInteg
                Verdict    = @()
            }

            $reportRes = Export-RapportCompletBackend `
                -BaseDir $BaseDir `
                -CheminDb $CheminDb `
                -NotesTech $notesSb.ToString().Trim() `
                -IntegrityData $pmeInteg `
                -FleetAuditData $fleetAuditData `
                -ClientName $safeClient `
                -ClientDeltaData $clientDeltaObj `
                -CachedDiagnosticData $pmeCachedDiag `
                -SkipTracert `
                -SkipLiveProbes:$FastMode
            if ($reportRes -and $reportRes.PathHtml) {
                & $writeLog "INFO" "Etape 4/4 terminee : Rapport Pro HTML genere -> $($reportRes.PathHtml)"
                $stepsLog.Add([PSCustomObject]@{ Step = 4; Name = "Snapshot & Rapport HTML"; Status = "OK"; Detail = "Rapport : $(Split-Path -Leaf $reportRes.PathHtml)" })
            }
        } else {
            & $writeLog "ERROR" "Export-RapportCompletBackend indisponible"
            $stepsLog.Add([PSCustomObject]@{ Step = 4; Name = "Snapshot & Rapport HTML"; Status = "ECHEC"; Detail = "Module DiagTrame.Report.ps1 indisponible" })
        }
    } catch {
        & $writeLog "ERROR" "Etape 4/4 (Snapshot/Rapport) en erreur : $($_.Exception.Message)"
        $stepsLog.Add([PSCustomObject]@{ Step = 4; Name = "Snapshot & Rapport HTML"; Status = "ECHEC"; Detail = $_.Exception.Message })
    }

    $swTotal.Stop()
    $durSec = [math]::Round($swTotal.Elapsed.TotalSeconds, 1)
    $allOk  = ($null -ne $reportRes -and (-not [string]::IsNullOrWhiteSpace([string]$reportRes.PathHtml)) -and (Test-Path -LiteralPath $reportRes.PathHtml))
    & $writeLog "INFO" "=== Fin Audit Rapide PME 1-clic (Ok=$allOk, Duree=${durSec}s, Score=$secScore/100) ==="

    return [PSCustomObject]@{
        Ok             = $allOk
        ClientName     = $safeClient
        DurationSec    = $durSec
        ScoreGlobal    = $secScore
        LanDiscovery   = $lanResult
        LanHostCount   = $lanCount
        LanSubnet      = $lanSubnet
        LocalSecurity  = $secResult
        HardwareHealth = $hwResult
        HardwareStatus = $hwWorst
        FleetAuditData = $fleetAuditData
        SnapshotResult = $snapRes
        ScoringResult  = $scoringRes
        ReportResult   = $reportRes
        RapportsDir    = if ($reportRes) { [string]$reportRes.Dossier } else { (Join-Path -Path $BaseDir -ChildPath "Rapports") }
        Steps          = $stepsLog.ToArray()
    }
}
