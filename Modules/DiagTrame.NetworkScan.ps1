# ==============================================================================
# DIAGTRAME ENTERPRISE — Utilitaires & Sondes Reseau (v8.7b)
# Fichier : _Sources\Modules\DiagTrame.NetworkScan.ps1
# ==============================================================================
# Extrait de Trousse-Diag-GUI.ps1 : sondes Ping/Ports, decouverte sous-reseaux,
# scan LAN/ARP/DNS/MAC/OUI, topologie reseau et test de continuite 5 maillons.
# Validation des cibles via DiagTrame.Validation.ps1 et logs via DiagTrame.Logging.ps1.
# ==============================================================================

function Invoke-LanScannerBackend {
    $ProgressPreference = "SilentlyContinue"
    $ipLocal = $null
    try {
        $cfg = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.IPv4DefaultGateway -ne $null -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
        if ($cfg -and $cfg.IPv4Address) { $ipLocal = ($cfg.IPv4Address | Select-Object -First 1).IPAddress }
    } catch {}

    if (-not $ipLocal -or $ipLocal -notmatch "^(\d+\.\d+\.\d+)\.\d+$") {
        return [PSCustomObject]@{ SousReseau = "Introuvable"; Hotes = @() }
    }

    $prefix = $Matches[1]
    $subnetLabel = "$prefix.0/24"

    # Pings parallèles par lots de 64 pour scanner le /24 en ~1.5 seconde
    $reponses = @{}
    for ($start = 1; $start -le 254; $start += 64) {
        $end = [Math]::Min($start + 63, 254)
        $tasks = New-Object System.Collections.Generic.List[object]
        for ($i = $start; $i -le $end; $i++) {
            $ip = "$prefix.$i"
            $p = New-Object System.Net.NetworkInformation.Ping
            $tasks.Add([PSCustomObject]@{ IP = $ip; Ping = $p; Task = $p.SendPingAsync($ip, 250) })
        }
        try {
            $all = [System.Threading.Tasks.Task]::WhenAll([System.Threading.Tasks.Task[]]@($tasks | ForEach-Object { $_.Task }))
            [void]$all.Wait(1200)
        } catch {}
        foreach ($t in $tasks) {
            try {
                if ($t.Task.IsCompleted -and $t.Task.Status -eq 'RanToCompletion' -and $t.Task.Result.Status -eq 'Success') {
                    $reponses[$t.IP] = [int]$t.Task.Result.RoundtripTime
                }
            } catch {}
            try { $t.Ping.Dispose() } catch {}
        }
    }

    # Récupère les adresses MAC depuis la table ARP fraîchement peuplée
    $arpMap = @{}
    try {
        foreach ($n in (Get-NetNeighbor -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.LinkLayerAddress -and $_.LinkLayerAddress -ne "00-00-00-00-00-00" -and $_.State -ne "Unreachable" })) {
            $arpMap[$n.IPAddress] = $n.LinkLayerAddress
        }
    } catch {}

    # Fusionne les hôtes ayant répondu au ping ou présents en ARP sur ce sous-réseau
    $toutesIps = @($reponses.Keys) + @($arpMap.Keys | Where-Object { $_ -like "$prefix.*" -and $_ -notmatch "\.255$" }) | Select-Object -Unique
    $hotes = New-Object System.Collections.Generic.List[object]
    foreach ($ip in $toutesIps) {
        $nom = "-"
        if ($ip -eq $ipLocal) {
            $nom = "$($env:COMPUTERNAME) (Ce poste)"
        } else {
            try {
                $dnsTask = [System.Net.Dns]::GetHostEntryAsync($ip)
                if ($dnsTask.Wait(220) -and $dnsTask.Status -eq 'RanToCompletion') { $nom = $dnsTask.Result.HostName }
            } catch {}
        }
        $mac = if ($arpMap.ContainsKey($ip)) { $arpMap[$ip] } else { "-" }
        $lat = if ($reponses.ContainsKey($ip)) { "$($reponses[$ip]) ms" } else { "ARP seul" }
        $oct4 = [int]($ip.Split('.')[3])
        $hotes.Add([PSCustomObject]@{ Tri = $oct4; IP = $ip; NomHote = $nom; MAC = $mac; Latence = $lat })
    }

    return [PSCustomObject]@{ SousReseau = $subnetLabel; IpLocale = $ipLocal; Hotes = @($hotes | Sort-Object Tri) }
}

function Get-LocalSubnetsBackend {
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
                    IpLocale     = $u4
                    Passerelle   = $gw
                    HasGateway   = $hasGw
                    InterfaceNom = [string]$nic.Name
                    MacLocale    = $macRaw
                    Label        = "$cidr  ($($nic.Name) • $u4)"
                })
            } catch {}
        }
    } catch {}

    if ($list.Count -eq 0) {
        $list.Add([PSCustomObject]@{
            SubnetCidr   = "192.168.1.0/24"
            Prefix24     = "192.168.1"
            IpLocale     = "127.0.0.1"
            Passerelle   = "192.168.1.1"
            HasGateway   = $false
            InterfaceNom = "Défaut"
            MacLocale    = ""
            Label        = "192.168.1.0/24  (Aucun lien actif détecté)"
        })
    }
    return @($list | Sort-Object @{ Expression = { if ($_.HasGateway) { 0 } else { 1 } } }, SubnetCidr)
}

function Invoke-NetworkTopologyScanBackend {
    param(
        [string]$SubnetCidr = "",
        [string]$LocalIp    = "",
        [string]$GatewayIp  = "",
        [string]$LocalMac   = ""
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $detected = @(Get-LocalSubnetsBackend)
    if ([string]::IsNullOrWhiteSpace($SubnetCidr)) {
        $SubnetCidr = $detected[0].SubnetCidr
    } else {
        $cidrValid = if (Test-Path "Function:\Test-DiagTrameCidr") {
            Test-DiagTrameCidr -Cidr $SubnetCidr
        } else {
            ($SubnetCidr -match '^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}(?:/\d{1,2})?$')
        }
        if (-not $cidrValid) {
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level WARN -Module "NetworkScan" -Message "CIDR invalide rejete dans Invoke-NetworkTopologyScanBackend ('$SubnetCidr') — repli sur $($detected[0].SubnetCidr)."
            }
            $SubnetCidr = $detected[0].SubnetCidr
        }
    }
    $prefix = ""
    if ($SubnetCidr -match '^(\d{1,3}\.\d{1,3}\.\d{1,3})\.\d{1,3}(?:/\d+)?$') {
        $prefix = $Matches[1]
    } else {
        $prefix = $detected[0].Prefix24
        $SubnetCidr = "$prefix.0/24"
    }

    $matchSub = $detected | Where-Object { $_.Prefix24 -eq $prefix } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($LocalIp)   -and $matchSub) { $LocalIp   = $matchSub.IpLocale }
    if ([string]::IsNullOrWhiteSpace($GatewayIp) -and $matchSub) { $GatewayIp = $matchSub.Passerelle }
    if ([string]::IsNullOrWhiteSpace($LocalMac)  -and $matchSub) { $LocalMac  = $matchSub.MacLocale }
    if ([string]::IsNullOrWhiteSpace($GatewayIp)) { $GatewayIp = "$prefix.1" }

    # 1. Test connectivité Internet (1.1.1.1)
    $inetOk = $false; $inetMs = $null
    try {
        $pInet = New-Object System.Net.NetworkInformation.Ping
        try {
            $repI = $pInet.Send("1.1.1.1", 600)
            if ($repI -and $repI.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $inetOk = $true
                $inetMs = [int]$repI.RoundtripTime
            }
        } finally { $pInet.Dispose() }
    } catch {}

    # 2. Ping sweep parallèle (RunspacePool, 32 threads, timeout 250 ms) sur .1 .. .254
    $aliveLatency = @{}
    $pool = $null
    $pool1Disposed = $false
    $jobs = New-Object System.Collections.Generic.List[object]
    try {
        $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, 32)
        $pool.ApartmentState = "MTA"
        $pool.Open()

        $pingSb = {
            param([string]$TargetIp)
            $ok = $false; $ms = -1
            $p = $null
            try {
                $p = New-Object System.Net.NetworkInformation.Ping
                $rep = $p.Send($TargetIp, 250)
                if ($rep -and $rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                    $ok = $true
                    $ms = [int]$rep.RoundtripTime
                }
            } catch {}
            finally {
                if ($p) { try { $p.Dispose() } catch {} }
            }
            return [PSCustomObject]@{ IP = $TargetIp; Alive = $ok; LatencyMs = $ms }
        }

        for ($i = 1; $i -le 254; $i++) {
            $ipTarget = "$prefix.$i"
            $ps = [PowerShell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($pingSb).AddArgument($ipTarget)
            $h = $ps.BeginInvoke()
            $jobs.Add([PSCustomObject]@{ PS = $ps; Handle = $h; Ended = $false })
        }

        foreach ($j in $jobs) {
            try {
                $r = $j.PS.EndInvoke($j.Handle) | Select-Object -First 1
                $j.Ended = $true
                if ($r -and $r.Alive) { $aliveLatency[$r.IP] = $r.LatencyMs }
            } catch {
                $j.Ended = $true
            }
        }
    } finally {
        foreach ($j in $jobs) {
            if ($null -ne $j.PS) {
                if (-not $j.Ended -and $null -ne $j.Handle) {
                    try {
                        if ($j.Handle.IsCompleted) { $null = $j.PS.EndInvoke($j.Handle) }
                        else { $j.PS.Stop() }
                    } catch {}
                }
                try { $j.PS.Dispose() } catch {}
            }
        }
        $jobs.Clear()
        if ($pool) {
            try { $pool.Close() } catch {}
            try { $pool.Dispose(); $pool1Disposed = $true } catch {}
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($LocalIp) -and $LocalIp.StartsWith("$prefix.")) {
        $aliveLatency[$LocalIp] = 0
    }
    if (-not [string]::IsNullOrWhiteSpace($GatewayIp) -and $GatewayIp.StartsWith("$prefix.") -and (-not $aliveLatency.ContainsKey($GatewayIp))) {
        $aliveLatency[$GatewayIp] = -1
    }

    # 3. Fusion avec la table ARP (Get-NetNeighbor + secours arp -a)
    $macMap = @{}
    $arpOk = $false
    try {
        $neighs = @(Get-NetNeighbor -AddressFamily IPv4 -ErrorAction Stop | Where-Object {
            $_.IPAddress -like "$prefix.*" -and $_.IPAddress -ne "$prefix.255" -and
            $_.State -notin @("Unreachable", "Incomplete", "Permanent") -and
            -not [string]::IsNullOrWhiteSpace([string]$_.LinkLayerAddress) -and
            ([string]$_.LinkLayerAddress -notmatch '^(00[-:]?){6}$|^(FF[-:]?){6}$')
        })
        foreach ($n in $neighs) {
            $arpOk = $true
            $ipN = [string]$n.IPAddress
            $macNorm = ([string]$n.LinkLayerAddress).Replace("-", ":").ToUpperInvariant()
            $macMap[$ipN] = $macNorm
            if (-not $aliveLatency.ContainsKey($ipN)) { $aliveLatency[$ipN] = -1 }
        }
    } catch {}

    if (-not $arpOk) {
        try {
            $arpLines = & arp.exe -a 2>$null
            foreach ($ln in $arpLines) {
                if ($ln -match "^\s*($([regex]::Escape($prefix))\.\d{1,3})\s+([0-9a-fA-F\-]{17})\s+") {
                    $ipN = $Matches[1]
                    $macNorm = $Matches[2].Replace("-", ":").ToUpperInvariant()
                    if ($ipN -ne "$prefix.255" -and $macNorm -ne "FF:FF:FF:FF:FF:FF" -and $macNorm -ne "00:00:00:00:00:00") {
                        $macMap[$ipN] = $macNorm
                        if (-not $aliveLatency.ContainsKey($ipN)) { $aliveLatency[$ipN] = -1 }
                    }
                }
            }
        } catch {}
    }

    if (-not [string]::IsNullOrWhiteSpace($LocalIp) -and -not [string]::IsNullOrWhiteSpace($LocalMac)) {
        $macMap[$LocalIp] = $LocalMac
    }

    # 4. Enrichissement parallèle des hôtes actifs (DNS/NetBIOS + ports 22,80,443,445,3389,9100 + classification)
    $discoveredIps = @($aliveLatency.Keys)
    $enrichedHosts = New-Object System.Collections.Generic.List[object]
    $pool2 = $null
    $pool2Disposed = $false
    $jobs2 = New-Object System.Collections.Generic.List[object]
    try {
        $maxT = [Math]::Max(1, [Math]::Min(32, $discoveredIps.Count))
        $pool2 = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1, $maxT)
        $pool2.ApartmentState = "MTA"
        $pool2.Open()

        $enrichSb = {
            param([string]$Ip, [int]$LatMs, [string]$Mac, [string]$LocIp, [string]$GwIp, [string]$LocHost)
            $hostName = ""
            if ($Ip -eq $LocIp) {
                $hostName = $LocHost
            } else {
                try {
                    $dnsTask = [System.Net.Dns]::GetHostEntryAsync($Ip)
                    if ($dnsTask.Wait(350) -and $dnsTask.Result -and $dnsTask.Result.HostName) {
                        $hn = ([string]$dnsTask.Result.HostName).Trim()
                        if ($hn -and $hn -ne $Ip) { $hostName = ($hn.Split('.')[0]) }
                    }
                } catch {}
            }

            $portsToScan = @(22, 80, 443, 445, 3389, 9100)
            $openPorts = New-Object System.Collections.Generic.List[int]
            foreach ($pt in $portsToScan) {
                $tc = $null; $ar = $null
                try {
                    $tc = New-Object System.Net.Sockets.TcpClient
                    $ar = $tc.BeginConnect($Ip, $pt, $null, $null)
                    if ($ar.AsyncWaitHandle.WaitOne(200, $false) -and $tc.Connected) {
                        $openPorts.Add($pt)
                    }
                } catch {}
                finally {
                    if ($ar -and $ar.AsyncWaitHandle) { try { $ar.AsyncWaitHandle.Close() } catch {} }
                    if ($tc) { try { $tc.Close() } catch {}; try { $tc.Dispose() } catch {} }
                }
            }
            $portsArr = @($openPorts)

            # Classification de l'icône : Routeur, Ce PC, Serveur/NAS, Imprimante, Poste, Appareil
            $hnLow = $hostName.ToLowerInvariant()
            $cat = if ($Ip -eq $GwIp) {
                "Routeur"
            } elseif ($Ip -eq $LocIp) {
                "Ce PC"
            } elseif (($portsArr -contains 9100) -or ($hnLow -match 'print|epson|canon|brother|xerox|ricoh|kyocera|lexmark|hp-?laser|deskjet|officejet')) {
                "Imprimante"
            } elseif ((($portsArr -contains 22) -and (($portsArr -contains 445) -or ($portsArr -contains 80) -or ($portsArr -contains 443))) -or ($hnLow -match 'nas|synology|qnap|truenas|proxmox|esxi|srv|server|linux|ubuntu|debian|raspi|pi-?hole') -or (($portsArr -contains 22) -and (-not ($portsArr -contains 3389)))) {
                "Serveur/NAS"
            } elseif (($portsArr -contains 3389) -or ($portsArr -contains 445) -or ($hnLow -match 'desktop|laptop|pc-|workstation|macbook|imac|win|thinkpad|latitude')) {
                "Poste"
            } else {
                "Appareil"
            }

            $dispName = if (-not [string]::IsNullOrWhiteSpace($hostName)) {
                $hostName
            } elseif ($cat -eq "Routeur") {
                "Passerelle"
            } else {
                $cat
            }

            $lastOctet = 255
            try { $lastOctet = [int]($Ip.Split('.')[-1]) } catch {}

            return [PSCustomObject]@{
                IP           = $Ip
                MAC          = if ([string]::IsNullOrWhiteSpace($Mac)) { "Inconnue" } else { $Mac }
                Nom          = $dispName
                HostnameRaw  = $hostName
                Categorie    = $cat
                LatencyMs    = $LatMs
                LatencyLabel = if ($LatMs -ge 0) { "$LatMs ms" } else { "ARP" }
                OpenPorts    = $portsArr
                PortsText    = if ($portsArr.Count -gt 0) { ($portsArr -join ", ") } else { "Aucun (22/80/443/445/3389/9100)" }
                IsGateway    = ($Ip -eq $GwIp)
                IsLocalPc    = ($Ip -eq $LocIp)
                LastOctet    = $lastOctet
            }
        }

        foreach ($dIp in $discoveredIps) {
            $lat = [int]$aliveLatency[$dIp]
            $mc  = if ($macMap.ContainsKey($dIp)) { [string]$macMap[$dIp] } else { "" }
            $ps2 = [PowerShell]::Create()
            $ps2.RunspacePool = $pool2
            [void]$ps2.AddScript($enrichSb).AddArgument($dIp).AddArgument($lat).AddArgument($mc).AddArgument($LocalIp).AddArgument($GatewayIp).AddArgument($env:COMPUTERNAME)
            $h2 = $ps2.BeginInvoke()
            $jobs2.Add([PSCustomObject]@{ PS = $ps2; Handle = $h2; Ended = $false })
        }

        foreach ($j2 in $jobs2) {
            try {
                $obj = $j2.PS.EndInvoke($j2.Handle) | Select-Object -First 1
                $j2.Ended = $true
                if ($obj) { $enrichedHosts.Add($obj) }
            } catch {
                $j2.Ended = $true
            }
        }
    } finally {
        foreach ($j2 in $jobs2) {
            if ($null -ne $j2.PS) {
                if (-not $j2.Ended -and $null -ne $j2.Handle) {
                    try {
                        if ($j2.Handle.IsCompleted) { $null = $j2.PS.EndInvoke($j2.Handle) }
                        else { $j2.PS.Stop() }
                    } catch {}
                }
                try { $j2.PS.Dispose() } catch {}
            }
        }
        $jobs2.Clear()
        if ($pool2) {
            try { $pool2.Close() } catch {}
            try { $pool2.Dispose(); $pool2Disposed = $true } catch {}
        }
    }

    $reconciled  = Merge-DiagTrameLanInventory -Hosts $enrichedHosts.ToArray()
    $sortedHosts = @($reconciled.Hosts | Sort-Object @{ Expression = { if ($_.IsGateway) { 0 } elseif ($_.IsLocalPc) { 1 } else { 2 } } }, LastOctet)
    $sw.Stop()

    return [PSCustomObject]@{
        SubnetCidr          = $SubnetCidr
        LocalIp             = $LocalIp
        GatewayIp           = $GatewayIp
        InternetOnline      = $inetOk
        InternetLatencyMs   = $inetMs
        Hosts               = $sortedHosts
        HostCount           = $sortedHosts.Count
        RawHostCount        = $reconciled.RawCount
        DuplicatesMerged    = $reconciled.DuplicatesMerged
        ExposedHostsCount   = $reconciled.ExposedHostsCount
        ReconciledInventory = $reconciled
        DurationSec         = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        Horodatage          = (Get-Date -Format "HH:mm:ss")
        PoolsDisposed       = ($pool1Disposed -and $pool2Disposed)
    }
}

function Invoke-NetworkContinuityTestBackend {
    param([int]$MaxTimeoutMs = 2000)
    $timeoutCap = [Math]::Max(200, [Math]::Min(2000, $MaxTimeoutMs))

    function Test-PingMs {
        param([string]$Target, [int]$TimeoutMs = 700)
        $effTimeout = [Math]::Max(200, [Math]::Min($timeoutCap, $TimeoutMs))
        $p = $null
        try {
            $p = New-Object System.Net.NetworkInformation.Ping
            $rep = $p.Send($Target, $effTimeout)
            if ($rep -and $rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                return [PSCustomObject]@{ Ok = $true; Ms = [int]$rep.RoundtripTime }
            }
        } catch {}
        finally {
            if ($p) { try { $p.Dispose() } catch {} }
        }
        return [PSCustomObject]@{ Ok = $false; Ms = -1 }
    }

    $nodes = New-Object System.Collections.Generic.List[object]

    # Maillon 1 : Ce PC (pile TCP/IP locale 127.0.0.1)
    $pLoop = Test-PingMs -Target "127.0.0.1" -TimeoutMs 300
    $nodes.Add([PSCustomObject]@{
        Index        = 0
        Titre        = "Ce PC"
        IconCat      = "Ce PC"
        Detail       = if ($pLoop.Ok) { "$env:COMPUTERNAME • TCP/IP OK" } else { "$env:COMPUTERNAME • Pile TCP/IP KO" }
        Ok           = [bool]$pLoop.Ok
        LatencyMs    = if ($pLoop.Ok) { $pLoop.Ms } else { -1 }
        LatencyLabel = if ($pLoop.Ok) { "$($pLoop.Ms) ms" } else { "KO" }
        RepairAction = "FlushAndRenew"
        RepairLabel  = "Réparer ce maillon (Reset DNS & DHCP)"
    })

    # Maillon 2 : Carte réseau active (non-loopback, non-APIPA)
    $nicOk = $false; $nicName = "Aucune carte active"; $localIp = ""; $gwIp = ""; $dnsPrimary = ""
    try {
        $allNics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
        })
        $chosen = $allNics | Where-Object { $_.GetIPProperties().GatewayAddresses.Count -gt 0 } | Select-Object -First 1
        if (-not $chosen) { $chosen = $allNics | Select-Object -First 1 }
        if ($chosen) {
            $nicName = [string]$chosen.Name
            $props = $chosen.GetIPProperties()
            $u4 = @($props.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.Address.IPAddressToString }) | Select-Object -First 1
            $g4 = @($props.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.Address.IPAddressToString } | Where-Object { $_ -ne "0.0.0.0" }) | Select-Object -First 1
            $d4 = @($props.DnsAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.IPAddressToString } | Select-Object -Unique) | Select-Object -First 1
            if ($u4) { $localIp = [string]$u4 }
            if ($g4) { $gwIp = [string]$g4 }
            if ($d4) { $dnsPrimary = [string]$d4 }
            if (-not [string]::IsNullOrWhiteSpace($localIp) -and $localIp -notlike "169.254.*") {
                $nicOk = $true
            }
        }
    } catch {}
    $nicDetail = if ($nicOk) { "$nicName • $localIp" } elseif ($localIp -like "169.254.*") { "$nicName • APIPA ($localIp)" } else { "Aucune carte IPv4 active" }
    $nodes.Add([PSCustomObject]@{
        Index        = 1
        Titre        = "Carte réseau"
        IconCat      = "Poste"
        Detail       = $nicDetail
        Ok           = $nicOk
        LatencyMs    = if ($nicOk) { 0 } else { -1 }
        LatencyLabel = if ($nicOk) { "< 1 ms" } else { "Coupure" }
        RepairAction = "RenewDHCP"
        RepairLabel  = "Réparer ce maillon (Renouveler DHCP)"
    })

    # Maillon 3 : Passerelle par défaut
    $gwOk = $false; $gwMs = -1
    if ($nicOk -and (-not [string]::IsNullOrWhiteSpace($gwIp))) {
        $pGw = Test-PingMs -Target $gwIp -TimeoutMs 700
        $gwOk = [bool]$pGw.Ok
        $gwMs = $pGw.Ms
    }
    $gwDetail = if ($gwOk) { "$gwIp • Joignable" } elseif (-not [string]::IsNullOrWhiteSpace($gwIp)) { "$gwIp • Injoignable" } else { "Aucune passerelle configurée" }
    $nodes.Add([PSCustomObject]@{
        Index        = 2
        Titre        = "Passerelle"
        IconCat      = "Routeur"
        Detail       = $gwDetail
        Ok           = $gwOk
        LatencyMs    = $gwMs
        LatencyLabel = if ($gwOk) { "$gwMs ms" } else { "Coupure" }
        RepairAction = "RenewDHCP"
        RepairLabel  = "Réparer ce maillon (Renouveler DHCP)"
    })

    # Maillon 4 : Serveur DNS (résolution réelle bornée <= 2000 ms)
    $dnsOk = $false; $dnsMs = -1
    if ($nicOk) {
        $swDns = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $dnsTask = [System.Net.Dns]::GetHostAddressesAsync("cloudflare.com")
            if ($dnsTask.Wait([Math]::Min(1500, $timeoutCap)) -and $dnsTask.Result -and $dnsTask.Result.Count -gt 0) {
                $dnsOk = $true
                $dnsMs = [int]$swDns.ElapsedMilliseconds
            }
        } catch {}
        $swDns.Stop()
    }
    $dnsDisp = if (-not [string]::IsNullOrWhiteSpace($dnsPrimary)) { $dnsPrimary } else { "DNS système" }
    $dnsDetail = if ($dnsOk) { "$dnsDisp • Résolution OK" } else { "$dnsDisp • Échec résolution" }
    $nodes.Add([PSCustomObject]@{
        Index        = 3
        Titre        = "Serveur DNS"
        IconCat      = "Serveur/NAS"
        Detail       = $dnsDetail
        Ok           = $dnsOk
        LatencyMs    = $dnsMs
        LatencyLabel = if ($dnsOk) { "$dnsMs ms" } else { "Coupure" }
        RepairAction = "FlushDNS"
        RepairLabel  = "Réparer ce maillon (Clear-DnsClientCache)"
    })

    # Maillon 5 : Internet 1.1.1.1 (timeout borné <= 2000 ms)
    $inetOk = $false; $inetMs = -1
    if ($nicOk) {
        $pIn = Test-PingMs -Target "1.1.1.1" -TimeoutMs ([Math]::Min(1000, $timeoutCap))
        $inetOk = [bool]$pIn.Ok
        $inetMs = $pIn.Ms
    }
    $nodes.Add([PSCustomObject]@{
        Index        = 4
        Titre        = "Internet 1.1.1.1"
        IconCat      = "Internet"
        Detail       = if ($inetOk) { "1.1.1.1 • En ligne" } else { "1.1.1.1 • Hors ligne" }
        Ok           = $inetOk
        LatencyMs    = $inetMs
        LatencyLabel = if ($inetOk) { "$inetMs ms" } else { "Coupure" }
        RepairAction = "FlushAndRenew"
        RepairLabel  = "Réparer ce maillon (DNS & DHCP)"
    })

    $nodesArr = $nodes.ToArray()
    $breakIdx = -1
    for ($i = 0; $i -lt $nodesArr.Count; $i++) {
        if (-not $nodesArr[$i].Ok) { $breakIdx = $i; break }
    }

    $allOk = ($breakIdx -eq -1)
    $breakNode = if (-not $allOk) { $nodesArr[$breakIdx] } else { $null }
    $verdict = if ($allOk) {
        "✓ Continuité réseau complète : les 5 maillons répondent jusqu'à Internet (1.1.1.1 en $inetMs ms)."
    } else {
        "✕ Coupure identifiée au maillon $($breakIdx + 1)/5 (« $($breakNode.Titre) ») : $($breakNode.Detail)."
    }

    return [PSCustomObject]@{
        Nodes          = $nodesArr
        BreakIndex     = $breakIdx
        AllOk          = $allOk
        Verdict        = $verdict
        BreakNodeTitle = if ($breakNode) { $breakNode.Titre } else { "" }
        RepairAction   = if ($breakNode) { $breakNode.RepairAction } else { "" }
        RepairLabel    = if ($breakNode) { $breakNode.RepairLabel } else { "Réparer ce maillon" }
        MaxTimeoutMs   = $timeoutCap
        Horodatage     = (Get-Date -Format "HH:mm:ss")
    }
}

function Invoke-DiagTramePingPortsProbe {
    param(
        [string]$TargetIp      = "",
        [int[]]$Ports          = @(445, 3389, 5985, 80, 443),
        [int]$PingTimeoutMs    = 600,
        [int]$PortTimeoutMs    = 350
    )

    $cleanIp = if ($null -ne $TargetIp) { $TargetIp.Trim() } else { "" }
    $svcNames = @{ 445 = "SMB"; 3389 = "RDP"; 5985 = "WinRM"; 80 = "HTTP"; 443 = "HTTPS" }
    $portResults = New-Object System.Collections.Generic.List[object]
    $openPorts   = New-Object System.Collections.Generic.List[string]
    $closedPorts = New-Object System.Collections.Generic.List[string]

    $targetValid = $false
    if (-not [string]::IsNullOrWhiteSpace($cleanIp)) {
        $targetValid = if (Test-Path "Function:\Test-DiagTrameHostTarget") {
            Test-DiagTrameHostTarget -Target $cleanIp
        } else {
            ($cleanIp -match '^[A-Za-z0-9.\-:]+$')
        }
    }
    $portsValid = if (Test-Path "Function:\Test-DiagTramePortList") {
        Test-DiagTramePortList -Ports @($Ports)
    } else {
        (@($Ports).Count -gt 0 -and (@($Ports | Where-Object { $_ -lt 1 -or $_ -gt 65535 }).Count -eq 0))
    }

    if (-not $targetValid -or (-not $portsValid)) {
        $reason = if ([string]::IsNullOrWhiteSpace($cleanIp)) {
            "Adresse IP manquante"
        } elseif (-not $targetValid) {
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level WARN -Module "NetworkScan" -Message "Cible Ping/Ports rejetee par validation : '$cleanIp'"
            }
            "Cible invalide"
        } else {
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level WARN -Module "NetworkScan" -Message "Liste de ports invalide rejetee pour '$cleanIp'"
            }
            "Ports invalides"
        }
        foreach ($pt in @($Ports)) {
            $svcLbl = if ($svcNames.ContainsKey([int]$pt)) { $svcNames[[int]$pt] } else { "TCP" }
            $closedPorts.Add([string]$pt)
            $portResults.Add([PSCustomObject]@{ Port = [int]$pt; Service = $svcLbl; IsOpen = $false; Status = "Fermé" })
        }
        return [PSCustomObject]@{
            IP          = if ($targetValid) { $cleanIp } else { "" }
            ValidTarget = $false
            PingOk      = $false
            PingMs      = -1
            PingStatus  = $reason
            OpenPorts   = $openPorts.ToArray()
            ClosedPorts = $closedPorts.ToArray()
            PortResults = $portResults.ToArray()
        }
    }

    $pingOk     = $false
    $pingMs     = -1
    $pingStatus = "ICMP filtré"
    $pg         = $null
    try {
        $pg = New-Object System.Net.NetworkInformation.Ping
        $rp = $pg.Send($cleanIp, $PingTimeoutMs)
        if ($null -ne $rp) {
            if ($rp.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $pingOk     = $true
                $pingMs     = [int]$rp.RoundtripTime
                $pingStatus = "OK"
            } else {
                $pingStatus = [string]$rp.Status
            }
        } else {
            $pingStatus = "Aucune réponse"
        }
    } catch {
        $pingStatus = "ICMP bloqué"
        if (Test-Path "Function:\Write-DiagTrameLog") {
            Write-DiagTrameLog -Level WARN -Module "NetworkScan" -Message "Ping echoue sur $cleanIp : $($_.Exception.Message)"
        }
    } finally {
        if ($null -ne $pg) { try { $pg.Dispose() } catch { [void]$_.Exception } }
    }

    foreach ($pt in @($Ports)) {
        $pNum   = [int]$pt
        $svcLbl = if ($svcNames.ContainsKey($pNum)) { $svcNames[$pNum] } else { "TCP" }
        $isOpen = $false
        $tc     = $null
        $ar     = $null
        $wh     = $null
        try {
            $tc = New-Object System.Net.Sockets.TcpClient
            $ar = $tc.BeginConnect($cleanIp, $pNum, $null, $null)
            if ($null -ne $ar) {
                $wh = $ar.AsyncWaitHandle
                if ($null -ne $wh -and $wh.WaitOne($PortTimeoutMs, $false) -and $tc.Connected) {
                    try { $tc.EndConnect($ar) } catch {}
                    $isOpen = $true
                }
            }
        } catch {
            $isOpen = $false
        } finally {
            if ($null -ne $wh) { try { $wh.Close() } catch {} }
            if ($null -ne $tc) { try { $tc.Close() } catch {} }
            if ($null -ne $tc) { try { $tc.Dispose() } catch {} }
        }
        if ($isOpen) { $openPorts.Add([string]$pNum) } else { $closedPorts.Add([string]$pNum) }
        $portResults.Add([PSCustomObject]@{
            Port    = $pNum
            Service = $svcLbl
            IsOpen  = $isOpen
            Status  = $(if ($isOpen) { "Ouvert" } else { "Fermé" })
        })
    }

    return [PSCustomObject]@{
        IP          = $cleanIp
        ValidTarget = $true
        PingOk      = $pingOk
        PingMs      = $pingMs
        PingStatus  = $pingStatus
        OpenPorts   = $openPorts.ToArray()
        ClosedPorts = $closedPorts.ToArray()
        PortResults = $portResults.ToArray()
    }
}

# ==============================================================================
# RECONCILIATION LAN ANTI-DOUBLONS (v9.9 — CLE MATERIELLE COMPOSITE)
# ==============================================================================
function ConvertTo-DiagTrameNormalizedMac {
    param([string]$Mac = "")
    if ([string]::IsNullOrWhiteSpace($Mac)) { return "" }
    $hex = ($Mac.Trim().ToUpperInvariant() -replace '[^0-9A-F]', '')
    if ($hex.Length -ne 12) { return "" }
    if ($hex -eq "000000000000" -or $hex -eq "FFFFFFFFFFFF") { return "" }
    return (($hex -replace '(.{2})(?=.)', '$1:').Trim())
}

function ConvertTo-DiagTrameNormalizedHostKey {
    param([string]$HostName = "")
    if ([string]::IsNullOrWhiteSpace($HostName)) { return "" }
    $clean = $HostName.Trim().ToLowerInvariant()
    if ($clean -match '^(inconnue?|unknown|n/a|poste reseau|poste réseau|hote|hôte|local|-)$') { return "" }
    if ($clean -match '^\d{1,3}(\.\d{1,3}){3}$') { return "" }
    # Normalise la partie hote courte si FQDN ou conserve FQDN sans point final
    $clean = $clean.TrimEnd('.')
    if ([string]::IsNullOrWhiteSpace($clean)) { return "" }
    return $clean
}

function Merge-DiagTrameLanInventory {
    [CmdletBinding()]
    param(
        [object[]]$Hosts = @()
    )

    $criticalPortSet = @(445, 3389, 22, 23, 5985)
    $portLabels = @{
        22   = "22/SSH"
        23   = "23/Telnet"
        445  = "445/SMB"
        3389 = "3389/RDP"
        5985 = "5985/WinRM"
    }

    $rawList = @($Hosts | Where-Object { $null -ne $_ })
    if ($rawList.Count -eq 0) {
        return [PSCustomObject]@{
            Hosts                = @()
            RawCount             = 0
            UniqueCount          = 0
            DuplicatesMerged     = 0
            ExposedHostsCount    = 0
            CriticalPortsSummary = [ordered]@{ "445" = 0; "3389" = 0; "22" = 0; "23" = 0; "5985" = 0 }
            Summary              = "Inventaire LAN vide (0 hôte)."
        }
    }

    # Extraction uniforme d'une entree brute (compatible NetworkScan, Audit.LanDiscovery ou JSON externe)
    $parseEntry = {
        param($h)
        $ip = ""
        foreach ($p in @("IP", "IPAddress", "Ip")) {
            if ($h.PSObject.Properties[$p] -and (-not [string]::IsNullOrWhiteSpace([string]$h.$p))) {
                $ip = ([string]$h.$p).Trim(); break
            }
        }
        $extraIps = New-Object System.Collections.Generic.List[string]
        if (-not [string]::IsNullOrWhiteSpace($ip)) { $extraIps.Add($ip) }
        if ($h.PSObject.Properties["AllIPs"] -and $null -ne $h.AllIPs) {
            foreach ($aip in @($h.AllIPs)) {
                $s = ([string]$aip).Trim()
                if (-not [string]::IsNullOrWhiteSpace($s) -and $extraIps -notcontains $s) { $extraIps.Add($s) }
            }
        }

        $rawMac = ""
        foreach ($p in @("PrimaryMac", "MAC", "Mac", "MacAddress")) {
            if ($h.PSObject.Properties[$p] -and (-not [string]::IsNullOrWhiteSpace([string]$h.$p))) {
                $rawMac = [string]$h.$p; break
            }
        }
        $normMac = ConvertTo-DiagTrameNormalizedMac -Mac $rawMac
        $macList = New-Object System.Collections.Generic.List[string]
        if (-not [string]::IsNullOrWhiteSpace($normMac)) { $macList.Add($normMac) }
        if ($h.PSObject.Properties["AllMacs"] -and $null -ne $h.AllMacs) {
            foreach ($am in @($h.AllMacs)) {
                $nm = ConvertTo-DiagTrameNormalizedMac -Mac ([string]$am)
                if (-not [string]::IsNullOrWhiteSpace($nm) -and $macList -notcontains $nm) { $macList.Add($nm) }
            }
        }

        $fqdn = ""
        foreach ($p in @("FQDN", "HostnameRaw", "HostName", "Nom")) {
            if ($h.PSObject.Properties[$p] -and (-not [string]::IsNullOrWhiteSpace([string]$h.$p))) {
                $cand = ([string]$h.$p).Trim()
                if (-not [string]::IsNullOrWhiteSpace((ConvertTo-DiagTrameNormalizedHostKey -HostName $cand))) {
                    $fqdn = $cand; break
                }
            }
        }
        $dispNom = if ($h.PSObject.Properties["Nom"] -and (-not [string]::IsNullOrWhiteSpace([string]$h.Nom))) { [string]$h.Nom } elseif (-not [string]::IsNullOrWhiteSpace($fqdn)) { $fqdn } else { $ip }

        $vendor = ""
        foreach ($p in @("Vendor", "OuiVendor", "Fabricant")) {
            if ($h.PSObject.Properties[$p] -and (-not [string]::IsNullOrWhiteSpace([string]$h.$p))) {
                $vCand = ([string]$h.$p).Trim()
                if ($vCand -notmatch '^(?i)(inconnu|unknown|n/a)$') { $vendor = $vCand; break }
            }
        }
        if ([string]::IsNullOrWhiteSpace($vendor) -and (-not [string]::IsNullOrWhiteSpace($normMac)) -and (Test-Path "Function:\Get-DiagTrameOuiVendor")) {
            try {
                $vOui = Get-DiagTrameOuiVendor -Mac $normMac
                if (-not [string]::IsNullOrWhiteSpace($vOui) -and $vOui -notmatch '^(?i)(inconnu|unknown)') { $vendor = $vOui }
            } catch {}
        }

        $ports = New-Object System.Collections.Generic.List[int]
        $addPort = {
            param($rawP)
            $pStr = ([string]$rawP).Trim()
            if ($pStr -match '(\d+)') {
                $pInt = [int]$Matches[1]
                if ($pInt -gt 0 -and $pInt -le 65535 -and $ports -notcontains $pInt) { $ports.Add($pInt) }
            }
        }
        foreach ($pProp in @("OpenPorts", "Ports", "CriticalOpenPorts")) {
            if ($h.PSObject.Properties[$pProp] -and $null -ne $h.$pProp) {
                foreach ($pv in @($h.$pProp)) { & $addPort $pv }
            }
        }
        if ($h.PSObject.Properties["Port445"]  -and [bool]$h.Port445)  { & $addPort 445 }
        if ($h.PSObject.Properties["Port3389"] -and [bool]$h.Port3389) { & $addPort 3389 }
        if ($h.PSObject.Properties["Port5985"] -and [bool]$h.Port5985) { & $addPort 5985 }
        if ($h.PSObject.Properties["Port22"]   -and [bool]$h.Port22)   { & $addPort 22 }
        if ($h.PSObject.Properties["Port23"]   -and [bool]$h.Port23)   { & $addPort 23 }

        $cat = if ($h.PSObject.Properties["Categorie"] -and $h.Categorie) { [string]$h.Categorie } elseif ($h.PSObject.Properties["HostRole"] -and $h.HostRole) { [string]$h.HostRole } else { "Poste réseau" }
        $lat = if ($h.PSObject.Properties["LatencyMs"] -and $null -ne $h.LatencyMs) { [int]$h.LatencyMs } else { -1 }
        $isGw = ($h.PSObject.Properties["IsGateway"] -and [bool]$h.IsGateway)
        $isLp = ($h.PSObject.Properties["IsLocalPc"] -and [bool]$h.IsLocalPc)

        return [PSCustomObject]@{
            IPs         = $extraIps
            Macs        = $macList
            HostnameKey = ConvertTo-DiagTrameNormalizedHostKey -HostName $fqdn
            HostnameRaw = $fqdn
            Nom         = $dispNom
            Vendor      = $vendor
            Categorie   = $cat
            Ports       = $ports
            LatencyMs   = $lat
            IsGateway   = $isGw
            IsLocalPc   = $isLp
            MergedCount = 1
        }
    }

    $mergeInto = {
        param($dst, $src)
        foreach ($ipItem in $src.IPs) {
            if ($dst.IPs -notcontains $ipItem) { $dst.IPs.Add($ipItem) }
        }
        foreach ($macItem in $src.Macs) {
            if ($dst.Macs -notcontains $macItem) { $dst.Macs.Add($macItem) }
        }
        if ([string]::IsNullOrWhiteSpace($dst.HostnameRaw) -and (-not [string]::IsNullOrWhiteSpace($src.HostnameRaw))) {
            $dst.HostnameRaw = $src.HostnameRaw
            $dst.HostnameKey = $src.HostnameKey
        } elseif ((-not [string]::IsNullOrWhiteSpace($src.HostnameRaw)) -and $src.HostnameRaw.Length -gt $dst.HostnameRaw.Length -and $src.HostnameRaw.Contains(".")) {
            # Prefere le FQDN le plus complet
            $dst.HostnameRaw = $src.HostnameRaw
        }
        if (([string]::IsNullOrWhiteSpace($dst.Nom) -or $dst.Nom -match '^\d{1,3}(\.\d{1,3}){3}$') -and (-not [string]::IsNullOrWhiteSpace($src.Nom))) {
            $dst.Nom = $src.Nom
        }
        if ([string]::IsNullOrWhiteSpace($dst.Vendor) -and (-not [string]::IsNullOrWhiteSpace($src.Vendor))) {
            $dst.Vendor = $src.Vendor
        }
        if ($dst.Categorie -eq "Poste réseau" -and $src.Categorie -ne "Poste réseau") {
            $dst.Categorie = $src.Categorie
        }
        foreach ($pt in $src.Ports) {
            if ($dst.Ports -notcontains $pt) { $dst.Ports.Add($pt) }
        }
        if ($src.LatencyMs -ge 0 -and ($dst.LatencyMs -lt 0 -or $src.LatencyMs -lt $dst.LatencyMs)) {
            $dst.LatencyMs = $src.LatencyMs
        }
        if ($src.IsGateway) { $dst.IsGateway = $true }
        if ($src.IsLocalPc) { $dst.IsLocalPc = $true }
        $dst.MergedCount += $src.MergedCount
    }

    # Passe 1 : Regroupement prioritaire par adresse MAC normalisee (ex: changement bail DHCP)
    $bucketsByKey = [ordered]@{}
    foreach ($rawHost in $rawList) {
        $parsed = & $parseEntry $rawHost
        $primaryKey = if ($parsed.Macs.Count -gt 0) {
            "MAC:" + $parsed.Macs[0]
        } elseif (-not [string]::IsNullOrWhiteSpace($parsed.HostnameKey)) {
            "HOST:" + $parsed.HostnameKey
        } elseif ($parsed.IPs.Count -gt 0) {
            "IP:" + $parsed.IPs[0]
        } else {
            "UNK:" + [Guid]::NewGuid().ToString("N").Substring(0, 8)
        }

        if ($bucketsByKey.Contains($primaryKey)) {
            & $mergeInto $bucketsByKey[$primaryKey] $parsed
        } else {
            $bucketsByKey[$primaryKey] = $parsed
        }
    }

    # Passe 2 : Reconciliation multi-interfaces par Hostname/FQDN (ex: Ethernet + Wi-Fi sur un meme poste)
    $finalList   = New-Object System.Collections.Generic.List[object]
    $hostIdxMap  = @{}
    foreach ($entry in $bucketsByKey.Values) {
        $hKeyShort = if (-not [string]::IsNullOrWhiteSpace($entry.HostnameKey)) { ($entry.HostnameKey -split '\.')[0] } else { "" }
        if (-not [string]::IsNullOrWhiteSpace($hKeyShort) -and $hostIdxMap.ContainsKey($hKeyShort)) {
            & $mergeInto $hostIdxMap[$hKeyShort] $entry
        } else {
            $finalList.Add($entry)
            if (-not [string]::IsNullOrWhiteSpace($hKeyShort)) {
                $hostIdxMap[$hKeyShort] = $entry
            }
        }
    }

    # Construction des objets finaux + calcul de surface exposee
    $reconciledHosts = New-Object System.Collections.Generic.List[object]
    $exposedCount    = 0
    $critPortTotals  = [ordered]@{ "445" = 0; "3389" = 0; "22" = 0; "23" = 0; "5985" = 0 }

    foreach ($rec in $finalList) {
        $allIpsArr  = @($rec.IPs | Sort-Object)
        $primaryIp  = if ($allIpsArr.Count -gt 0) { [string]$allIpsArr[0] } else { "" }
        $allMacsArr = @($rec.Macs)
        $primaryMac = if ($allMacsArr.Count -gt 0) { [string]$allMacsArr[0] } else { "Inconnue" }
        $allPorts   = @($rec.Ports | Sort-Object)
        $critPorts  = @($allPorts | Where-Object { $criticalPortSet -contains $_ })

        foreach ($cp in $critPorts) {
            $cpKey = [string]$cp
            if ($critPortTotals.Contains($cpKey)) { $critPortTotals[$cpKey]++ }
        }

        $expScore = 0
        if ($critPorts -contains 23)   { $expScore += 45 } # Telnet en clair
        if ($critPorts -contains 3389) { $expScore += 30 } # RDP
        if ($critPorts -contains 445)  { $expScore += 25 } # SMB
        if ($critPorts -contains 5985) { $expScore += 20 } # WinRM HTTP
        if ($critPorts -contains 22)   { $expScore += 10 } # SSH
        if ($expScore -gt 100) { $expScore = 100 }

        $expLevel = if ($critPorts -contains 23 -or $expScore -ge 55 -or $critPorts.Count -ge 3) {
            "Critique"
        } elseif ($expScore -ge 25) {
            "Elevee"
        } elseif ($expScore -gt 0) {
            "Moderee"
        } else {
            "Faible"
        }
        if ($critPorts.Count -gt 0) { $exposedCount++ }

        $critLabels = @($critPorts | ForEach-Object { if ($portLabels.ContainsKey($_)) { $portLabels[$_] } else { [string]$_ } })
        $expSummary = if ($critLabels.Count -gt 0) {
            "Surface $expLevel ($($critLabels -join ', '))"
        } else {
            "Surface Faible (aucun port critique 445/3389/22/23/5985)"
        }

        $lastOctet = 255
        if ($primaryIp -match '\.(\d+)$') { try { $lastOctet = [int]$Matches[1] } catch {} }

        $reconKey = if ($allMacsArr.Count -gt 0) {
            "MAC:$primaryMac"
        } elseif (-not [string]::IsNullOrWhiteSpace($rec.HostnameKey)) {
            "HOST:$($rec.HostnameKey)"
        } else {
            "IP:$primaryIp"
        }

        $reconciledHosts.Add([PSCustomObject]@{
            ReconciliationKey     = $reconKey
            IP                    = $primaryIp
            AllIPs                = $allIpsArr
            MAC                   = $primaryMac
            PrimaryMac            = $primaryMac
            AllMacs               = $allMacsArr
            Nom                   = if (-not [string]::IsNullOrWhiteSpace($rec.Nom)) { $rec.Nom } else { $primaryIp }
            HostnameRaw           = $rec.HostnameRaw
            Vendor                = if (-not [string]::IsNullOrWhiteSpace($rec.Vendor)) { $rec.Vendor } else { "Inconnu" }
            Categorie             = $rec.Categorie
            LatencyMs             = $rec.LatencyMs
            LatencyLabel          = if ($rec.LatencyMs -ge 0) { "$($rec.LatencyMs) ms" } else { "ARP" }
            OpenPorts             = $allPorts
            CriticalOpenPorts     = $critPorts
            PortsText             = if ($allPorts.Count -gt 0) { ($allPorts -join ", ") } else { "Aucun (22/23/445/3389/5985)" }
            ExposedSurfaceLevel   = $expLevel
            ExposedSurfaceScore   = $expScore
            ExposedSurfaceSummary = $expSummary
            DuplicateCount        = $rec.MergedCount
            IsGateway             = $rec.IsGateway
            IsLocalPc             = $rec.IsLocalPc
            LastOctet             = $lastOctet
        })
    }

    $rawCount  = $rawList.Count
    $uniqCount = $reconciledHosts.Count
    $dupMerged = [Math]::Max(0, $rawCount - $uniqCount)
    $summary   = "Inventaire LAN réconcilié : $uniqCount hôte(s) unique(s) ($dupMerged doublon(s) fusionné(s) sur $rawCount brut(s)) | $exposedCount hôte(s) avec port(s) critique(s) (SMB=$($critPortTotals['445']), RDP=$($critPortTotals['3389']), SSH=$($critPortTotals['22']), Telnet=$($critPortTotals['23']), WinRM=$($critPortTotals['5985']))."

    return [PSCustomObject]@{
        Hosts                = $reconciledHosts.ToArray()
        RawCount             = $rawCount
        UniqueCount          = $uniqCount
        DuplicatesMerged     = $dupMerged
        ExposedHostsCount    = $exposedCount
        CriticalPortsSummary = $critPortTotals
        Summary              = $summary
    }
}
