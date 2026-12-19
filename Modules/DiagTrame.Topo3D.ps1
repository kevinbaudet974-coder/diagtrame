# ==============================================================================
# DIAGTRAME ENTERPRISE — Moteur Topologie Reseau 3D WPF Natif & Export HTML 3D (v8.4)
# Fichier : _Sources\Modules\DiagTrame.Topo3D.ps1
# ==============================================================================
# Charge par dot-sourcing depuis Trousse-Diag-GUI.ps1 ou utilisable en autonome.
#
# Fonctions principales :
#   - Resolve-DiagTrameMacVendor        : Table OUI locale + secours par prefixe DNS/nom
#   - ConvertTo-DiagTrameTopo3DModel    : Repartition 3 anneaux espaces/alternes + securite
#   - New-DiagTrameTopo3DControl        : Controle WPF Canvas 3D natif (camera plongeante 48 deg,
#                                       Z-sorting, pilules anti-collision Auto/Toutes, Focus survol/clic)
#   - Show-DiagTrameTopo3DExpandedWindow: Fenetre WPF dediee redimensionnable ("Agrandir")
#   - Update-DiagTrameTopo3DData        : Met a jour les noeuds/liaisons depuis DiagTrame.Audit.ps1
#   - Export-Topo3DCanvasPng          : Capture RenderTargetBitmap -> PNG + Base64 / DataUri
#   - Export-Topo3DInteractiveHtml    : Export autonome 100% hors-ligne -> Exports\Cartes\Topo3D_<stamp>.html
# ==============================================================================

try {
    Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
    Add-Type -AssemblyName PresentationCore      -ErrorAction SilentlyContinue
    Add-Type -AssemblyName WindowsBase           -ErrorAction SilentlyContinue
} catch {}

# ------------------------------------------------------------------------------
# 1. TABLE OUI LOCALE LEGERE + SECOURS PAR PREFIXE DNS / NOM D'HOTE
# ------------------------------------------------------------------------------
$script:DiagTrameOuiTable = @{
    # Dell
    "00:06:5B" = "Dell"; "00:08:74" = "Dell"; "00:0B:DB" = "Dell"; "00:11:43" = "Dell"; "00:14:22" = "Dell"
    "00:1A:A0" = "Dell"; "00:21:70" = "Dell"; "00:24:E8" = "Dell"; "14:FE:B5" = "Dell"; "18:03:73" = "Dell"
    "24:B6:FD" = "Dell"; "34:17:EB" = "Dell"; "54:BF:64" = "Dell"; "78:2B:CB" = "Dell"; "84:7B:EB" = "Dell"
    "B8:AC:6F" = "Dell"; "D4:BE:D9" = "Dell"; "F0:1F:AF" = "Dell"; "F8:B1:56" = "Dell"; "F8:BC:12" = "Dell"
    # HP / Hewlett-Packard
    "00:01:E6" = "HP"; "00:08:02" = "HP"; "00:0F:20" = "HP"; "00:11:85" = "HP"; "00:14:38" = "HP"
    "00:17:A4" = "HP"; "00:1B:78" = "HP"; "00:1E:0B" = "HP"; "00:21:5A" = "HP"; "00:25:B3" = "HP"
    "10:1F:74" = "HP"; "18:A9:05" = "HP"; "2C:41:38" = "HP"; "3C:D9:2B" = "HP"; "64:51:06" = "HP"
    "70:10:6F" = "HP"; "9C:8E:99" = "HP"; "B4:B5:2F" = "HP"; "D8:9D:67" = "HP"; "EC:B1:D7" = "HP"
    # Lenovo
    "00:06:1B" = "Lenovo"; "00:59:07" = "Lenovo"; "14:36:C6" = "Lenovo"; "20:7C:8F" = "Lenovo"; "28:D2:44" = "Lenovo"
    "40:B0:34" = "Lenovo"; "50:3E:AA" = "Lenovo"; "54:EE:75" = "Lenovo"; "60:D9:C7" = "Lenovo"; "70:72:0D" = "Lenovo"
    "88:70:8C" = "Lenovo"; "98:FA:9B" = "Lenovo"; "A4:4C:C8" = "Lenovo"; "C8:5B:76" = "Lenovo"; "E8:2A:44" = "Lenovo"
    # Intel
    "00:02:B3" = "Intel"; "00:03:47" = "Intel"; "00:0E:0C" = "Intel"; "00:13:02" = "Intel"; "00:15:17" = "Intel"
    "00:1B:21" = "Intel"; "00:1E:67" = "Intel"; "00:21:6A" = "Intel"; "00:24:D7" = "Intel"; "18:5E:0F" = "Intel"
    "34:02:86" = "Intel"; "3C:A9:F4" = "Intel"; "48:51:B7" = "Intel"; "5C:51:4F" = "Intel"; "68:05:CA" = "Intel"
    "7C:B0:C2" = "Intel"; "8C:8D:28" = "Intel"; "A0:36:9F" = "Intel"; "B4:B6:76" = "Intel"; "D4:3D:7E" = "Intel"
    # Apple
    "00:03:93" = "Apple"; "00:0A:95" = "Apple"; "00:14:51" = "Apple"; "00:17:F2" = "Apple"; "00:1C:B3" = "Apple"
    "00:23:12" = "Apple"; "00:25:00" = "Apple"; "14:10:9F" = "Apple"; "28:CF:E9" = "Apple"; "3C:07:54" = "Apple"
    "40:33:1A" = "Apple"; "58:55:CA" = "Apple"; "60:F8:1D" = "Apple"; "70:56:81" = "Apple"; "88:63:DF" = "Apple"
    "A4:5E:60" = "Apple"; "AC:BC:32" = "Apple"; "BC:52:B7" = "Apple"; "D0:23:DB" = "Apple"; "F0:18:98" = "Apple"
    # Samsung
    "00:00:F0" = "Samsung"; "00:07:AB" = "Samsung"; "00:12:47" = "Samsung"; "00:15:99" = "Samsung"; "00:1A:8A" = "Samsung"
    "00:21:19" = "Samsung"; "00:24:54" = "Samsung"; "10:1D:C0" = "Samsung"; "18:3A:2D" = "Samsung"; "28:98:7B" = "Samsung"
    "34:23:BA" = "Samsung"; "50:01:BB" = "Samsung"; "64:B3:10" = "Samsung"; "78:47:1D" = "Samsung"; "8C:77:12" = "Samsung"
    "A0:0B:BA" = "Samsung"; "BC:20:A4" = "Samsung"; "C8:19:F7" = "Samsung"; "D0:22:BE" = "Samsung"; "F4:7B:5E" = "Samsung"
    # Realtek
    "00:0A:EB" = "Realtek"; "00:13:EF" = "Realtek"; "00:E0:4C" = "Realtek"; "10:FE:ED" = "Realtek"; "1C:6F:65" = "Realtek"
    "24:0A:64" = "Realtek"; "48:5B:39" = "Realtek"; "52:54:00" = "Realtek"; "64:70:02" = "Realtek"; "74:DA:38" = "Realtek"
    "80:1F:02" = "Realtek"; "94:DE:80" = "Realtek"; "B0:4E:26" = "Realtek"; "C8:3A:35" = "Realtek"; "E0:3F:49" = "Realtek"
    # VMware
    "00:05:69" = "VMware"; "00:0C:29" = "VMware"; "00:1C:14" = "VMware"; "00:50:56" = "VMware"
    # Asus
    "00:0C:6E" = "Asus"; "00:11:2F" = "Asus"; "00:15:F2" = "Asus"; "00:1A:92" = "Asus"; "00:1E:8C" = "Asus"
    "00:22:15" = "Asus"; "04:92:26" = "Asus"; "10:BF:48" = "Asus"; "1C:87:2C" = "Asus"; "2C:56:DC" = "Asus"
    "38:D5:47" = "Asus"; "50:46:5D" = "Asus"; "60:45:CB" = "Asus"; "74:D0:2B" = "Asus"; "AC:22:0B" = "Asus"
    "B0:6E:BF" = "Asus"; "D8:50:E6" = "Asus"; "F0:79:59" = "Asus"
    # Cisco
    "00:00:0C" = "Cisco"; "00:01:42" = "Cisco"; "00:0A:41" = "Cisco"; "00:0B:BE" = "Cisco"; "00:0F:23" = "Cisco"
    "00:12:43" = "Cisco"; "00:14:1C" = "Cisco"; "00:18:BA" = "Cisco"; "00:1B:D5" = "Cisco"; "00:1C:58" = "Cisco"
    "00:21:55" = "Cisco"; "00:24:C4" = "Cisco"; "00:26:0B" = "Cisco"; "18:8B:9D" = "Cisco"; "2C:3F:38" = "Cisco"
    "34:DB:FD" = "Cisco"; "40:55:39" = "Cisco"; "58:AC:78" = "Cisco"; "6C:9C:ED" = "Cisco"; "70:EA:1A" = "Cisco"
    "88:5A:92" = "Cisco"; "A4:6C:2A" = "Cisco"; "B0:AA:77" = "Cisco"; "C0:62:6B" = "Cisco"; "CC:46:D6" = "Cisco"
    "D4:8C:B5" = "Cisco"; "F4:CF:E2" = "Cisco"
    # HP / Aruba (switches & bornes Wi-Fi)
    "00:0B:86" = "HP/Aruba"; "00:1A:1E" = "HP/Aruba"; "00:24:6C" = "HP/Aruba"; "20:4C:03" = "HP/Aruba"; "24:DE:C6" = "HP/Aruba"
    "40:E3:D6" = "HP/Aruba"; "6C:F3:7F" = "HP/Aruba"; "94:B4:0F" = "HP/Aruba"; "9C:1C:12" = "HP/Aruba"; "D8:C7:C8" = "HP/Aruba"
    # Fortinet (FortiGate / FortiSwitch / FortiAP)
    "00:09:0F" = "Fortinet"; "08:5B:0E" = "Fortinet"; "70:4C:A5" = "Fortinet"; "90:6C:AC" = "Fortinet"; "D4:76:A0" = "Fortinet"
    "E8:1C:BA" = "Fortinet"
    # Ubiquiti
    "00:15:6D" = "Ubiquiti"; "00:27:22" = "Ubiquiti"; "04:18:D6" = "Ubiquiti"; "18:E8:29" = "Ubiquiti"
    "1C:6A:7A" = "Ubiquiti"; "24:5A:4C" = "Ubiquiti"; "24:A4:3C" = "Ubiquiti"; "44:D9:E7" = "Ubiquiti"
    "60:22:32" = "Ubiquiti"; "68:72:51" = "Ubiquiti"; "70:A7:41" = "Ubiquiti"; "74:83:C2" = "Ubiquiti"
    "78:8A:20" = "Ubiquiti"; "80:2A:A8" = "Ubiquiti"; "AC:8B:A9" = "Ubiquiti"; "B4:FB:E4" = "Ubiquiti"
    "D0:21:F9" = "Ubiquiti"; "DC:9F:DB" = "Ubiquiti"; "E0:63:DA" = "Ubiquiti"; "F0:9F:C2" = "Ubiquiti"
    "F4:92:BF" = "Ubiquiti"; "FC:EC:DA" = "Ubiquiti"
    # Box operateurs (SFR, Orange/Sagemcom, Freebox, Bouygues Bbox)
    "00:06:91" = "SFR / Box Opérateur"
    "00:1E:74" = "Sagemcom / Livebox"; "34:8A:AE" = "Sagemcom / Box"; "58:23:8C" = "Sagemcom / Box"
    "78:94:B4" = "Sagemcom / Box"; "A0:1B:29" = "Sagemcom / Box"; "CC:2D:1B" = "Sagemcom / Box"
    "00:07:CB" = "Freebox"; "00:24:D4" = "Freebox"; "14:0C:76" = "Freebox"; "24:95:04" = "Freebox"
    "34:27:92" = "Freebox"; "68:A3:78" = "Freebox"; "E4:9E:12" = "Freebox"; "F4:CA:E5" = "Freebox"
    "00:1F:9F" = "Bouygues / Bbox"; "18:62:2C" = "Bouygues / Bbox"; "3C:98:72" = "Bouygues / Bbox"
    "5C:A3:9D" = "Bouygues / Bbox"; "90:01:3B" = "Bouygues / Bbox"
}

function Resolve-DiagTrameMacVendor {
    param(
        [string]$MacAddress = "",
        [string]$HostName   = "",
        [string]$DnsName    = ""
    )
    if (-not [string]::IsNullOrWhiteSpace($MacAddress)) {
        $clean = ($MacAddress.Trim().ToUpperInvariant() -replace '[-.\s]', ':')
        if ($clean -match '^[0-9A-F]{12}$') {
            $clean = ($clean.Substring(0,2) + ":" + $clean.Substring(2,2) + ":" + $clean.Substring(4,2))
        }
        if ($clean -match '^([0-9A-F]{2}:[0-9A-F]{2}:[0-9A-F]{2})') {
            $oui = $Matches[1]
            if ($script:DiagTrameOuiTable.ContainsKey($oui)) {
                return $script:DiagTrameOuiTable[$oui]
            }
        }
    }

    # Secours par prefixe DNS / nom d'hote lorsque l'OUI MAC est inconnu (ex. MAC aleatoire mobile ou imprimante)
    $candidates = @($DnsName, $HostName) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    foreach ($cand in $candidates) {
        $short = ($cand.Trim().Split('.')[0])
        if ([string]::IsNullOrWhiteSpace($short) -or $short -match '^\d{1,3}(\.\d{1,3}){3}$') { continue }
        if ($short -match '^(?i)(HP|NPI|LASERJET|OFFICEJET|DESKJET)')    { return "HP" }
        if ($short -match '^(?i)(PIXEL|NEST|CHROMECAST)')                { return "Google" }
        if ($short -match '^(?i)(IPHONE|IPAD|MACBOOK|IMAC|APPLE|WATCH)') { return "Apple" }
        if ($short -match '^(?i)(REDMI|XIAOMI|POCO|MI[-_])')             { return "Xiaomi" }
        if ($short -match '^(?i)(TAB[-_]|GALAXY|SM[-_]|SAMSUNG)')        { return "Samsung" }
        if ($short -match '^(?i)(DELL|OPTIPLEX|LATITUDE|PRECISION)')     { return "Dell" }
        if ($short -match '^(?i)(LENOVO|THINKPAD|THINKCENTRE)')          { return "Lenovo" }
        if ($short -match '^(?i)(ASUS|ROG[-_]|ZENBOOK)')                 { return "Asus" }
        if ($short -match '^(?i)(UNIFI|UBNT|UAP|USW|USG|UDM)')           { return "Ubiquiti" }
        if ($short -match '^(?i)(CISCO|CATALYST|MERAKI)')                { return "Cisco" }
        if ($short -match '^(?i)(VMWARE|ESXI|VCSA)')                     { return "VMware" }
        if ($short -match '^(?i)(CANON|EPSON|BROTHER|KYOCERA|SYNOLOGY|DISKSTATION)') {
            $m = $Matches[1].ToLowerInvariant()
            if ($m -eq "diskstation") { return "Synology" }
            return ($m.Substring(0,1).ToUpperInvariant() + $m.Substring(1))
        }
    }
    return "Inconnu"
}

function Resolve-DiagTrameTopo3DExportDir {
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
    return (Join-Path -Path (Join-Path -Path $root -ChildPath "Exports") -ChildPath "Cartes")
}

function ConvertFrom-Topo3DColorSafe {
    param(
        [AllowNull()][AllowEmptyString()][string]$Hex,
        [string]$Theme = "Light",
        [string]$FallbackHex = ""
    )
    $defaultHex = if (-not [string]::IsNullOrWhiteSpace($FallbackHex)) {
        $FallbackHex.Trim()
    } elseif ($Theme -eq "Dark") {
        "#E2E8F0"
    } else {
        "#1E293B"
    }
    $candidate = if ([string]::IsNullOrWhiteSpace($Hex)) { $defaultHex } else { $Hex.Trim() }
    try {
        return [System.Windows.Media.ColorConverter]::ConvertFromString($candidate)
    } catch {
        try {
            return [System.Windows.Media.ColorConverter]::ConvertFromString($defaultHex)
        } catch {
            if ($Theme -eq "Dark") {
                return [System.Windows.Media.Color]::FromRgb(226, 232, 240)
            }
            return [System.Windows.Media.Color]::FromRgb(30, 41, 59)
        }
    }
}

function Get-Topo3DSolidBrush {
    param(
        [AllowNull()][AllowEmptyString()][string]$Hex,
        [byte]$Alpha = 255,
        [string]$Theme = "Light",
        [string]$FallbackHex = ""
    )
    $c = ConvertFrom-Topo3DColorSafe -Hex $Hex -Theme $Theme -FallbackHex $FallbackHex
    if ($Alpha -lt 255) {
        $c = [System.Windows.Media.Color]::FromArgb($Alpha, $c.R, $c.G, $c.B)
    }
    $b = New-Object System.Windows.Media.SolidColorBrush($c)
    if ($b.CanFreeze) { $b.Freeze() }
    return $b
}

function Get-Topo3DPalette {
    param([ValidateSet("Dark", "Light")][string]$Theme = "Dark")
    if ($Theme -eq "Light") {
        return @{
            BgHex         = "#F6F7FB"
            PanelBgHex    = "#FFFFFF"
            PanelSubHex   = "#F1F3F9"
            ChipBgHex     = "#F1F3F9"
            PillBgHex     = "#FFFFFF"
            PillBorderHex = "#CFD6E6"
            BorderHex     = "#D8DCE8"
            GridHex       = "#D6DDEB"
            RingHex       = "#B7C2D9"
            RingStrokeHex = "#B7C2D9"
            TextHex       = "#1E293B"
            TextMainHex   = "#1E293B"
            SubTextHex    = "#5E6472"
            TextMutedHex  = "#5E6472"
            LinkHex       = "#94A3B8"
            AccentHex     = "#007AFF"
            HealthyHex    = "#22C55E"
            InfraHex      = "#007AFF"
            WarningHex    = "#F59E0B"
            CriticalHex   = "#EF4444"
            LanHex        = "#64748B"
            ShadowAlpha   = [byte]45
        }
    }
    return @{
        BgHex         = "#111319"
        PanelBgHex    = "#1A1D26"
        PanelSubHex   = "#222633"
        ChipBgHex     = "#222633"
        PillBgHex     = "#181C26"
        PillBorderHex = "#343D54"
        BorderHex     = "#2D3345"
        GridHex       = "#222838"
        RingHex       = "#333D54"
        RingStrokeHex = "#333D54"
        TextHex       = "#E2E8F0"
        TextMainHex   = "#E2E8F0"
        SubTextHex    = "#9AA4B8"
        TextMutedHex  = "#9AA4B8"
        LinkHex       = "#475569"
        AccentHex     = "#0A84FF"
        HealthyHex    = "#30D158"
        InfraHex      = "#0A84FF"
        WarningHex    = "#FF9F0A"
        CriticalHex   = "#FF453A"
        LanHex        = "#8E8E93"
        ShadowAlpha   = [byte]95
    }
}

# ------------------------------------------------------------------------------
# 2. CONSTRUCTION DU MODELE 3D (3 ANNEAUX ESPACES/ALTERNES + SECURITE + OUI/DNS)
# ------------------------------------------------------------------------------
function ConvertTo-DiagTrameTopo3DModel {
    param(
        $DiscoveryData = $null,
        $AuditData     = $null
    )

    $auditByHost = @{}
    if ($null -ne $AuditData -and $AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) {
        foreach ($ah in @($AuditData.Hosts)) {
            if ($ah.PSObject.Properties["HostName"] -and (-not [string]::IsNullOrWhiteSpace([string]$ah.HostName))) {
                $auditByHost[([string]$ah.HostName).ToUpperInvariant()] = $ah
            }
            if ($ah.PSObject.Properties["IPv4Addresses"] -and $ah.IPv4Addresses) {
                foreach ($aip in @($ah.IPv4Addresses)) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$aip)) { $auditByHost[[string]$aip] = $ah }
                }
            }
        }
    }

    $rawHosts   = New-Object System.Collections.Generic.List[object]
    $subnetCidr = "LAN Local"
    $gatewayIp  = ""
    $localIp    = ""

    if ($null -ne $DiscoveryData) {
        if ($DiscoveryData -is [System.Array] -or $DiscoveryData -is [System.Collections.IList]) {
            foreach ($h in $DiscoveryData) { if ($null -ne $h) { $rawHosts.Add($h) } }
        } elseif ($DiscoveryData.PSObject.Properties["Hosts"] -and $DiscoveryData.Hosts) {
            if ($DiscoveryData.PSObject.Properties["SubnetCidr"] -and $DiscoveryData.SubnetCidr) { $subnetCidr = [string]$DiscoveryData.SubnetCidr }
            if ($DiscoveryData.PSObject.Properties["GatewayIp"]  -and $DiscoveryData.GatewayIp)  { $gatewayIp  = [string]$DiscoveryData.GatewayIp }
            if ($DiscoveryData.PSObject.Properties["LocalIp"]    -and $DiscoveryData.LocalIp)    { $localIp    = [string]$DiscoveryData.LocalIp }
            foreach ($h in @($DiscoveryData.Hosts)) { if ($null -ne $h) { $rawHosts.Add($h) } }
        } elseif ($DiscoveryData.PSObject.Properties["IP"] -or $DiscoveryData.PSObject.Properties["HostName"]) {
            $rawHosts.Add($DiscoveryData)
        }
    } elseif ($null -ne $AuditData -and $AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) {
        foreach ($ah in @($AuditData.Hosts)) { $rawHosts.Add($ah) }
    }

    $centerNodes = New-Object System.Collections.Generic.List[object]
    $ring1Nodes  = New-Object System.Collections.Generic.List[object]
    $ring2Nodes  = New-Object System.Collections.Generic.List[object]
    $ring3Nodes  = New-Object System.Collections.Generic.List[object]

    $idxCounter = 0
    foreach ($rh in $rawHosts) {
        $idxCounter++
        $ip = ""
        if ($rh.PSObject.Properties["IP"] -and $rh.IP) { $ip = [string]$rh.IP }
        elseif ($rh.PSObject.Properties["IPv4Addresses"] -and @($rh.IPv4Addresses).Count -gt 0) { $ip = [string]$rh.IPv4Addresses[0] }
        else { $ip = "0.0.0.$idxCounter" }

        $hostName = if ($rh.PSObject.Properties["HostName"] -and (-not [string]::IsNullOrWhiteSpace([string]$rh.HostName))) { [string]$rh.HostName } else { $ip }
        $dnsName  = if ($rh.PSObject.Properties["DnsName"])      { [string]$rh.DnsName }      else { "" }
        $nbName   = if ($rh.PSObject.Properties["NetBiosName"])  { [string]$rh.NetBiosName }  else { "" }
        $nbGroup  = if ($rh.PSObject.Properties["NetBiosGroup"]) { [string]$rh.NetBiosGroup } else { "" }
        $mac      = if ($rh.PSObject.Properties["Mac"])          { [string]$rh.Mac }          else { "" }
        $latMs    = if ($rh.PSObject.Properties["LatencyMs"] -and $null -ne $rh.LatencyMs) { [int]$rh.LatencyMs } else { -1 }
        $isLocal  = [bool]($rh.PSObject.Properties["IsLocal"]   -and $rh.IsLocal)
        $isGw     = [bool]($rh.PSObject.Properties["IsGateway"] -and $rh.IsGateway)
        $p445     = [bool]($rh.PSObject.Properties["Port445"]   -and $rh.Port445)
        $p3389    = [bool]($rh.PSObject.Properties["Port3389"]  -and $rh.Port3389)
        $p5985    = [bool]($rh.PSObject.Properties["Port5985"]  -and $rh.Port5985)
        $roleRaw  = if ($rh.PSObject.Properties["HostRole"]) { [string]$rh.HostRole } else { "" }

        if (-not $isGw -and (-not [string]::IsNullOrWhiteSpace($gatewayIp)) -and $ip -eq $gatewayIp) { $isGw = $true }
        if (-not $isLocal -and ((-not [string]::IsNullOrWhiteSpace($localIp) -and $ip -eq $localIp) -or $hostName -ieq $env:COMPUTERNAME)) { $isLocal = $true }

        $vendor = Resolve-DiagTrameMacVendor -MacAddress $mac -HostName $hostName -DnsName $dnsName

        $audMatch = $null
        if ($auditByHost.ContainsKey($hostName.ToUpperInvariant())) { $audMatch = $auditByHost[$hostName.ToUpperInvariant()] }
        elseif ($auditByHost.ContainsKey($ip))                      { $audMatch = $auditByHost[$ip] }
        elseif ($rh.PSObject.Properties["SecurityScore"])           { $audMatch = $rh }

        $secScore     = if ($audMatch -and $audMatch.PSObject.Properties["SecurityScore"]) { [int]$audMatch.SecurityScore } else { -1 }
        $findingsList = New-Object System.Collections.Generic.List[string]
        $hasCritical  = $false
        $hasWarning   = $false

        if ($audMatch) {
            if ($audMatch.PSObject.Properties["Smb1Active"] -and $audMatch.Smb1Active) { $hasCritical = $true; $findingsList.Add("SMBv1 actif (CRITIQUE)") }
            if ($audMatch.PSObject.Properties["FirewallDisabled"] -and @($audMatch.FirewallDisabled).Count -gt 0) { $hasCritical = $true; $findingsList.Add("Pare-feu desactive (" + ($audMatch.FirewallDisabled -join ",") + ")") }
            if ($audMatch.PSObject.Properties["RiskyShareCount"] -and [int]$audMatch.RiskyShareCount -gt 0) { $hasCritical = $true; $findingsList.Add("$($audMatch.RiskyShareCount) partage(s) Everyone") }
            if ($audMatch.PSObject.Properties["RdpExposedRisk"] -and $audMatch.RdpExposedRisk -eq "CRITIQUE") { $hasCritical = $true; $findingsList.Add("RDP expose sans NLA / profil Public") }
            elseif ($audMatch.PSObject.Properties["RdpExposedRisk"] -and $audMatch.RdpExposedRisk -eq "ALERTE") { $hasWarning = $true; $findingsList.Add("RDP actif (Workgroup)") }
            if ($audMatch.PSObject.Properties["DefenderStatus"] -and $audMatch.DefenderStatus -eq "CRITIQUE") { $hasCritical = $true; $findingsList.Add("Defender protection temps reel OFF") }
            elseif ($audMatch.PSObject.Properties["DefenderStatus"] -and $audMatch.DefenderStatus -eq "ALERTE") { $hasWarning = $true; $findingsList.Add("Signatures Defender anciennes") }
            if ($audMatch.PSObject.Properties["HasPublicProfile"] -and $audMatch.HasPublicProfile) { $hasWarning = $true; $findingsList.Add("Profil reseau Public") }
            if ($audMatch.PSObject.Properties["BitLockerOsStatus"] -and $audMatch.BitLockerOsStatus -in @("NonChiffre","Suspendu")) { $hasWarning = $true; $findingsList.Add("BitLocker C: $($audMatch.BitLockerOsStatus)") }
            if ($secScore -ge 0 -and $secScore -lt 55) { $hasCritical = $true }
            elseif ($secScore -ge 55 -and $secScore -lt 80) { $hasWarning = $true }
        }

        if ($p3389 -and (-not $isGw)) {
            $hasWarning = $true
            if ($findingsList.Count -eq 0) { $findingsList.Add("Port RDP 3389 ouvert sur le LAN") }
        }
        if ($p5985 -and (-not $isLocal)) {
            $hasWarning = $true
            if ($findingsList.Count -eq 0) { $findingsList.Add("Port WinRM 5985 ouvert sur le LAN") }
        }

        $nameUpper = "$hostName $dnsName $roleRaw".ToUpperInvariant()
        $isServerOrDc = ($nameUpper -match '(^|[\W_])(DC\d*|SRV|SERVER|AD|NAS|ESXI|HYPERV|PROXMOX|SQL|FILE|EXCH|VMHOST)([\W_]|$)' -or $vendor -in @("VMware","Synology"))
        $isPrinterOrMobile = ($nameUpper -match '(PRINTER|PRINT|HP[0-9A-F]{4}|NPI[0-9A-F]{4}|CANON|EPSON|BROTHER|KYOCERA|IPHONE|IPAD|ANDROID|GALAXY|PIXEL|REDMI|XIAOMI|TAB-|IOT|CAM|AP-|UBNT|UNIFI)' -or ($vendor -in @("Apple","Samsung","Google","Xiaomi","Ubiquiti") -and (-not $p445) -and (-not $p3389) -and (-not $p5985)))
        $isWindowsHost = ($p445 -or $p3389 -or $p5985 -or (-not [string]::IsNullOrWhiteSpace($nbName)) -or ($roleRaw -match '(?i)windows') -or ($null -ne $audMatch))

        $ring = 3
        $category = "Mobiles / IoT"
        $displayRole = if (-not [string]::IsNullOrWhiteSpace($roleRaw)) { $roleRaw } else { "Equipement LAN" }

        if ($isGw) {
            $ring = 0; $category = "Infrastructure"; $displayRole = "Passerelle / Routeur LAN"
        } elseif ($isLocal) {
            $ring = 1; $category = "Windows / Serveurs"; $displayRole = "Station DiagTrame (Locale)"
        } elseif ($isServerOrDc) {
            $ring = 1; $category = "Windows / Serveurs"
            $displayRole = if ($nameUpper -match '(^|[\W_])DC\d*([\W_]|$)') { "Controleur de Domaine / Serveur" } else { "Serveur / Infrastructure" }
        } elseif ($isWindowsHost -and (-not $isPrinterOrMobile)) {
            $ring = 2; $category = "Windows / Serveurs"
            $displayRole = if ($p5985) { "Poste Windows (WinRM)" } elseif ($p3389) { "Poste Windows (RDP)" } else { "Poste Windows (SMB)" }
        } else {
            $ring = 3; $category = "Mobiles / IoT"
            if ($nameUpper -match 'PRINT|CANON|EPSON|BROTHER|KYOCERA|NPI') { $displayRole = "Imprimante reseau" }
            elseif ($vendor -in @("Apple","Samsung","Google","Xiaomi"))    { $displayRole = "Mobile / Tablette ($vendor)" }
            elseif ($vendor -in @("Cisco","Ubiquiti"))                     { $displayRole = "Equipement reseau ($vendor)" }
            else { $displayRole = "Peripherique LAN / IoT" }
        }

        $secLevel = "LanDevice"; $secLabel = "Equipement LAN"
        if ($hasCritical) { $secLevel = "Critical"; $secLabel = "Alerte critique" }
        elseif ($hasWarning) { $secLevel = "Warning"; $secLabel = "Port admin / Alerte" }
        elseif ($ring -eq 0 -or $ring -eq 1) { $secLevel = "Infra"; $secLabel = "Infrastructure" }
        elseif ($ring -eq 2) { $secLevel = "Healthy"; $secLabel = "Poste sain" }

        $nodeObj = [PSCustomObject]@{
            Id = "N$idxCounter"; IP = $ip; HostName = $hostName; DnsName = $dnsName; NetBiosName = $nbName; NetBiosGroup = $nbGroup
            Mac = if ($mac) { $mac } else { "N/A" }; Vendor = $vendor; Ring = $ring; Category = $category; Role = $displayRole
            IsGateway = $isGw; IsLocal = $isLocal; LatencyMs = $latMs; Port445 = $p445; Port3389 = $p3389; Port5985 = $p5985
            SecurityLevel = $secLevel; SecurityLabel = $secLabel; SecurityScore = $secScore; Findings = $findingsList.ToArray()
            IsRisk = ($secLevel -in @("Critical", "Warning"))
            X = 0.0; Y = 0.0; Z = 0.0; Radius = 13.0
        }

        switch ($ring) {
            0 { $centerNodes.Add($nodeObj) }
            1 { $ring1Nodes.Add($nodeObj) }
            2 { $ring2Nodes.Add($nodeObj) }
            default { $ring3Nodes.Add($nodeObj) }
        }
    }

    if ($centerNodes.Count -eq 0 -and ($ring1Nodes.Count + $ring2Nodes.Count + $ring3Nodes.Count) -gt 0) {
        $gwSyntIp = if (-not [string]::IsNullOrWhiteSpace($gatewayIp)) { $gatewayIp } else { "Passerelle" }
        $centerNodes.Add([PSCustomObject]@{
            Id = "GW0"; IP = $gwSyntIp; HostName = "Passerelle LAN"; DnsName = ""; NetBiosName = ""; NetBiosGroup = ""
            Mac = "N/A"; Vendor = "Inconnu"; Ring = 0; Category = "Infrastructure"; Role = "Passerelle / Routeur LAN"
            IsGateway = $true; IsLocal = $false; LatencyMs = -1; Port445 = $false; Port3389 = $false; Port5985 = $false
            SecurityLevel = "Infra"; SecurityLabel = "Infrastructure"; SecurityScore = -1; Findings = @(); IsRisk = $false
            X = 0.0; Y = 28.0; Z = 0.0; Radius = 19.0
        })
    }

    # Placement 3D : rayons bien ecartes + repartition angulaire alternee anti-paquets
    $allNodes = New-Object System.Collections.Generic.List[object]
    $gwNode = $null
    for ($i = 0; $i -lt $centerNodes.Count; $i++) {
        $cn = $centerNodes[$i]
        $cn.X = if ($i -eq 0) { 0.0 } else { 36.0 * [Math]::Cos($i * 2.1) }
        $cn.Y = 28.0
        $cn.Z = if ($i -eq 0) { 0.0 } else { 36.0 * [Math]::Sin($i * 2.1) }
        $cn.Radius = 19.0
        if ($null -eq $gwNode) { $gwNode = $cn }
        $allNodes.Add($cn)
    }

    $placeRing = {
        param($List, [double]$RingRadius, [double]$Elevation, [double]$NodeRadius, [double]$PhaseOffset, [double]$StaggerDelta)
        $cnt = $List.Count
        if ($cnt -eq 0) { return }
        # Ordonne en alternant haut/bas pour disperser les risques et les etiquettes sur l'anneau
        $ordered = New-Object System.Collections.Generic.List[object]
        $hi = 0; $lo = $cnt - 1
        $takeHi = $true
        while ($hi -le $lo) {
            if ($takeHi) { $ordered.Add($List[$hi]); $hi++ } else { $ordered.Add($List[$lo]); $lo-- }
            $takeHi = (-not $takeHi)
        }
        for ($i = 0; $i -lt $cnt; $i++) {
            $ang = $PhaseOffset + (2.0 * [Math]::PI * $i / $cnt)
            $rEff = $RingRadius
            if ($cnt -gt 5 -and $StaggerDelta -gt 0) {
                $rEff = if (($i % 2) -eq 0) { $RingRadius - $StaggerDelta } else { $RingRadius + $StaggerDelta }
            }
            $n = $ordered[$i]
            $n.X = [Math]::Round($rEff * [Math]::Cos($ang), 2)
            $n.Y = $Elevation
            $n.Z = [Math]::Round($rEff * [Math]::Sin($ang), 2)
            $n.Radius = $NodeRadius
            $allNodes.Add($n)
        }
    }

    & $placeRing $ring1Nodes 138.0 22.0 15.5 0.22 12.0
    & $placeRing $ring2Nodes 252.0 15.0 13.0 0.78 20.0
    & $placeRing $ring3Nodes 368.0 10.0 11.5 1.34 22.0

    $links = New-Object System.Collections.Generic.List[object]
    if ($null -ne $gwNode) {
        foreach ($n in $allNodes) {
            if ($n.Id -eq $gwNode.Id) { continue }
            $links.Add([PSCustomObject]@{
                FromId        = $gwNode.Id
                ToId          = $n.Id
                SecurityLevel = $n.SecurityLevel
                Speed         = if ($n.SecurityLevel -eq "Critical") { 0.028 } elseif ($n.SecurityLevel -eq "Warning") { 0.020 } elseif ($n.Ring -eq 1) { 0.017 } else { 0.012 }
                Phase         = ([double](([int]($links.Count * 37) % 100)) / 100.0)
            })
        }
    }

    return [PSCustomObject]@{
        Horodatage = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        SubnetCidr = $subnetCidr
        GatewayIp  = $gatewayIp
        LocalIp    = $localIp
        Nodes      = $allNodes.ToArray()
        Links      = $links.ToArray()
        Stats      = [PSCustomObject]@{
            Total    = $allNodes.Count
            Ring1    = $ring1Nodes.Count
            Ring2    = $ring2Nodes.Count
            Ring3    = $ring3Nodes.Count
            Critical = @($allNodes | Where-Object { $_.SecurityLevel -eq "Critical" }).Count
            Warning  = @($allNodes | Where-Object { $_.SecurityLevel -eq "Warning" }).Count
            Healthy  = @($allNodes | Where-Object { $_.SecurityLevel -eq "Healthy" }).Count
            Infra    = @($allNodes | Where-Object { $_.SecurityLevel -eq "Infra" }).Count
        }
    }
}

# ------------------------------------------------------------------------------
# 3. PROJECTION 3D, ETIQUETTES ANTI-COLLISION, FOCUS & RENDU WPF NATIF
# ------------------------------------------------------------------------------
function Invoke-Topo3DProjectPoint {
    param(
        [double]$X, [double]$Y, [double]$Z,
        [double]$CosY, [double]$SinY, [double]$CosP, [double]$SinP,
        [double]$CenterX, [double]$CenterY, [double]$Zoom,
        [string]$ProjectionMode = "Perspective"
    )
    $rx = ($X * $CosY) - ($Z * $SinY)
    $rz = ($X * $SinY) + ($Z * $CosY)
    $ry = ($Y * $CosP) - ($rz * $SinP)
    $fz = ($Y * $SinP) + ($rz * $CosP)

    if ($ProjectionMode -eq "Isometrique") {
        $scale = 0.78 * $Zoom
        return [PSCustomObject]@{ SX = $CenterX + ($rx * $scale); SY = $CenterY - ($ry * $scale); Depth = $fz; Scale = $scale }
    }

    $fov     = 720.0
    $camDist = 760.0
    $denom   = [Math]::Max(140.0, ($camDist + $fz))
    $scale   = ($fov / $denom) * $Zoom
    return [PSCustomObject]@{ SX = $CenterX + ($rx * $scale); SY = $CenterY - ($ry * $scale); Depth = $fz; Scale = $scale }
}

function Test-Topo3DNodeVisible {
    param($Node, [string]$Filter = "Tout")
    switch ($Filter) {
        "Windows / Serveurs" { return ($Node.Ring -in @(0, 1, 2) -or $Node.Category -eq "Windows / Serveurs") }
        "Risques"            { return ($Node.IsRisk -or $Node.Ring -eq 0) }
        "Mobiles / IoT"      { return ($Node.Ring -eq 3 -or $Node.Category -eq "Mobiles / IoT" -or $Node.Ring -eq 0) }
        default              { return $true }
    }
}

function Test-Topo3DShouldShowLabel {
    param($Node, $State)
    if ($State.LabelMode -eq "Toutes") { return $true }
    if ($State.Zoom -gt 1.35)          { return $true }
    if ($Node.Id -eq $State.HoveredNodeId -or $Node.Id -eq $State.SelectedNodeId) { return $true }
    if ($Node.Ring -eq 0 -or $Node.Ring -eq 1) { return $true }
    if ($Node.SecurityLevel -in @("Warning", "Critical")) { return $true }
    return $false
}

function Get-Topo3DSecurityHex {
    param([string]$Level, [hashtable]$Palette)
    switch ($Level) {
        "Critical"  { return $Palette.CriticalHex }
        "Warning"   { return $Palette.WarningHex }
        "Infra"     { return $Palette.InfraHex }
        "Healthy"   { return $Palette.HealthyHex }
        default     { return $Palette.LanHex }
    }
}

function Invoke-Topo3DRenderScene {
    param($State)
    if ($null -eq $State -or $null -eq $State.Canvas) { return }

    $canvas = $State.Canvas
    $canvas.Children.Clear()
    $State.ProjectedNodes.Clear()
    $State.AnimatedPackets.Clear()

    $w = if ($canvas.ActualWidth  -gt 40) { [double]$canvas.ActualWidth }  elseif ($canvas.Width  -gt 40) { [double]$canvas.Width }  else { 880.0 }
    $h = if ($canvas.ActualHeight -gt 40) { [double]$canvas.ActualHeight } elseif ($canvas.Height -gt 40) { [double]$canvas.Height } else { 460.0 }

    $pal = Get-Topo3DPalette -Theme $State.Theme
    $canvas.Background = Get-Topo3DSolidBrush -Hex $pal.BgHex

    $cx   = $w / 2.0
    $cy   = ($h / 2.0) + 18.0
    $zoom = [double]$State.Zoom * ([Math]::Min($w / 920.0, $h / 490.0))
    $zoom = [Math]::Max(0.32, $zoom)

    $yawRad   = $State.YawDeg   * [Math]::PI / 180.0
    $pitchRad = $State.PitchDeg * [Math]::PI / 180.0
    $cosY = [Math]::Cos($yawRad);   $sinY = [Math]::Sin($yawRad)
    $cosP = [Math]::Cos($pitchRad); $sinP = [Math]::Sin($pitchRad)
    $projMode = [string]$State.ProjectionMode

    $focusId   = if (-not [string]::IsNullOrWhiteSpace($State.HoveredNodeId)) { $State.HoveredNodeId } elseif (-not [string]::IsNullOrWhiteSpace($State.SelectedNodeId)) { $State.SelectedNodeId } else { "" }
    $hasFocus  = (-not [string]::IsNullOrWhiteSpace($focusId))

    # 1. Grille de sol 3D elargie [-420..+420]
    $gridBrush = Get-Topo3DSolidBrush -Hex $pal.GridHex -Alpha 130
    $gridStep  = 84.0
    $gridHalf  = 420.0
    for ($g = -$gridHalf; $g -le $gridHalf; $g += $gridStep) {
        $pA = Invoke-Topo3DProjectPoint $g 0 -$gridHalf $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $pB = Invoke-Topo3DProjectPoint $g 0  $gridHalf $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $l1 = New-Object System.Windows.Shapes.Line
        $l1.X1 = $pA.SX; $l1.Y1 = $pA.SY; $l1.X2 = $pB.SX; $l1.Y2 = $pB.SY
        $l1.Stroke = $gridBrush; $l1.StrokeThickness = 1.0; $l1.IsHitTestVisible = $false
        [void]$canvas.Children.Add($l1)

        $pC = Invoke-Topo3DProjectPoint -$gridHalf 0 $g $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $pD = Invoke-Topo3DProjectPoint  $gridHalf 0 $g $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $l2 = New-Object System.Windows.Shapes.Line
        $l2.X1 = $pC.SX; $l2.Y1 = $pC.SY; $l2.X2 = $pD.SX; $l2.Y2 = $pD.SY
        $l2.Stroke = $gridBrush; $l2.StrokeThickness = 1.0; $l2.IsHitTestVisible = $false
        [void]$canvas.Children.Add($l2)
    }

    # 2. Les 3 anneaux concentriques projetes (sans libelles en bas qui chevauchaient les noeuds)
    $ringBrush = Get-Topo3DSolidBrush -Hex $pal.RingHex -Alpha 175
    foreach ($ringRad in @(138.0, 252.0, 368.0)) {
        $poly = New-Object System.Windows.Shapes.Polyline
        $pts  = New-Object System.Windows.Media.PointCollection
        $segs = 56
        for ($s = 0; $s -le $segs; $s++) {
            $ang = 2.0 * [Math]::PI * $s / $segs
            $pr  = Invoke-Topo3DProjectPoint ($ringRad * [Math]::Cos($ang)) 0 ($ringRad * [Math]::Sin($ang)) $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
            $pts.Add((New-Object System.Windows.Point($pr.SX, $pr.SY)))
        }
        $poly.Points = $pts
        $poly.Stroke = $ringBrush
        $poly.StrokeThickness = 1.15
        $poly.StrokeDashArray = [System.Windows.Media.DoubleCollection]::Parse("4,4")
        $poly.IsHitTestVisible = $false
        [void]$canvas.Children.Add($poly)
    }

    if ($null -eq $State.Model -or @($State.Model.Nodes).Count -eq 0) {
        $tEmpty = New-Object System.Windows.Controls.TextBlock
        $tEmpty.Text = "Aucune donnee reseau chargee — lancez « Decouvrir le LAN » pour afficher la topologie 3D."
        $tEmpty.FontSize = 13
        $tEmpty.Foreground = Get-Topo3DSolidBrush -Hex $pal.SubTextHex
        [System.Windows.Controls.Canvas]::SetLeft($tEmpty, [Math]::Max(20, ($cx - 265)))
        [System.Windows.Controls.Canvas]::SetTop($tEmpty,  ($cy - 20))
        [void]$canvas.Children.Add($tEmpty)
        return
    }

    # 3. Projection des noeuds visibles
    $projMap     = @{}
    $visibleList = New-Object System.Collections.Generic.List[object]
    foreach ($n in @($State.Model.Nodes)) {
        if (-not (Test-Topo3DNodeVisible -Node $n -Filter $State.ActiveFilter)) { continue }
        $pNode   = Invoke-Topo3DProjectPoint $n.X $n.Y $n.Z $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $pGround = Invoke-Topo3DProjectPoint $n.X 0.0  $n.Z $cosY $sinY $cosP $sinP $cx $cy $zoom $projMode
        $entry   = [PSCustomObject]@{
            Node    = $n
            SX      = $pNode.SX
            SY      = $pNode.SY
            GroundX = $pGround.SX
            GroundY = $pGround.SY
            Depth   = $pNode.Depth
            Scale   = $pNode.Scale
            DrawR   = [Math]::Max(6.5, [Math]::Min(28.0, ($n.Radius * $pNode.Scale)))
        }
        $projMap[$n.Id] = $entry
        $visibleList.Add($entry)
    }

    # 4. Liaisons 3D (Z-sorting + mise en evidence de la liaison en Focus)
    $linkDrawItems = New-Object System.Collections.Generic.List[object]
    foreach ($lk in @($State.Model.Links)) {
        if (-not ($projMap.ContainsKey($lk.FromId) -and $projMap.ContainsKey($lk.ToId))) { continue }
        $a = $projMap[$lk.FromId]
        $b = $projMap[$lk.ToId]
        $isFocusLk = ($hasFocus -and ($lk.ToId -eq $focusId -or $lk.FromId -eq $focusId))
        $linkDrawItems.Add([PSCustomObject]@{
            Link      = $lk
            From      = $a
            To        = $b
            Depth     = ($a.Depth + $b.Depth) / 2.0
            IsFocusLk = $isFocusLk
        })
    }

    foreach ($li in @($linkDrawItems | Sort-Object @{ Expression = { if ($_.IsFocusLk) { 1 } else { 0 } } }, @{ Expression = { -$_.Depth } })) {
        $secHex = Get-Topo3DSecurityHex -Level $li.Link.SecurityLevel -Palette $pal
        $lCol   = if ($li.IsFocusLk) { if ($li.Link.SecurityLevel -in @("Critical","Warning")) { $secHex } else { $pal.AccentHex } } elseif ($li.Link.SecurityLevel -in @("Critical", "Warning")) { $secHex } else { $pal.LinkHex }
        $lAlpha = if ($li.IsFocusLk) { [byte]255 } elseif ($hasFocus) { [byte]52 } elseif ($li.Link.SecurityLevel -eq "Critical") { [byte]210 } elseif ($li.Link.SecurityLevel -eq "Warning") { [byte]175 } else { [byte]125 }

        $line = New-Object System.Windows.Shapes.Line
        $line.X1 = $li.From.SX; $line.Y1 = $li.From.SY
        $line.X2 = $li.To.SX;   $line.Y2 = $li.To.SY
        $line.Stroke = Get-Topo3DSolidBrush -Hex $lCol -Alpha $lAlpha
        $line.StrokeThickness = if ($li.IsFocusLk) { 3.0 } elseif ($li.Link.SecurityLevel -eq "Critical") { 2.0 } else { 1.25 }
        $line.IsHitTestVisible = $false
        [void]$canvas.Children.Add($line)

        # Paquet anime sur la liaison
        $pkt = New-Object System.Windows.Shapes.Ellipse
        $pktSize = if ($li.IsFocusLk) { 7.0 } else { 5.0 }
        $pkt.Width = $pktSize; $pkt.Height = $pktSize
        $pkt.Fill  = Get-Topo3DSolidBrush -Hex $(if ($li.IsFocusLk) { $lCol } else { $secHex }) -Alpha $(if ($hasFocus -and (-not $li.IsFocusLk)) { [byte]65 } else { [byte]235 })
        $pkt.IsHitTestVisible = $false
        $tPos = ($li.Link.Phase + $State.AnimTick * $li.Link.Speed) % 1.0
        $px   = $li.From.SX + (($li.To.SX - $li.From.SX) * $tPos)
        $py   = $li.From.SY + (($li.To.SY - $li.From.SY) * $tPos)
        [System.Windows.Controls.Canvas]::SetLeft($pkt, $px - ($pktSize / 2.0))
        [System.Windows.Controls.Canvas]::SetTop($pkt,  $py - ($pktSize / 2.0))
        [void]$canvas.Children.Add($pkt)

        $State.AnimatedPackets.Add([PSCustomObject]@{
            Shape = $pkt; Half = ($pktSize / 2.0)
            X1 = $li.From.SX; Y1 = $li.From.SY; X2 = $li.To.SX; Y2 = $li.To.SY
            Speed = $li.Link.Speed; Phase = $li.Link.Phase
        })
    }

    # 5. Noeuds 3D tries par profondeur Z (attenuation douce hors Focus)
    $sortedNodes = @($visibleList | Sort-Object Depth -Descending)
    $selBrush    = Get-Topo3DSolidBrush -Hex $pal.AccentHex
    $shadowBr    = Get-Topo3DSolidBrush -Hex "#000000" -Alpha $pal.ShadowAlpha

    foreach ($pn in $sortedNodes) {
        $n        = $pn.Node
        $r        = $pn.DrawR
        $secHex   = Get-Topo3DSecurityHex -Level $n.SecurityLevel -Palette $pal
        $isSel    = ($State.SelectedNodeId -eq $n.Id)
        $isHov    = ($State.HoveredNodeId  -eq $n.Id)
        $isActive = ($isSel -or $isHov -or $n.Ring -eq 0)
        $dimmed   = ($hasFocus -and (-not $isActive))
        $nodeOp   = if ($dimmed) { 0.36 } else { 1.0 }

        # Ombre au sol + tige d'elevation
        $shEl = New-Object System.Windows.Shapes.Ellipse
        $shEl.Width = $r * 1.65; $shEl.Height = $r * 0.65; $shEl.Fill = $shadowBr; $shEl.Opacity = $nodeOp; $shEl.IsHitTestVisible = $false
        [System.Windows.Controls.Canvas]::SetLeft($shEl, $pn.GroundX - ($shEl.Width / 2.0))
        [System.Windows.Controls.Canvas]::SetTop($shEl,  $pn.GroundY - ($shEl.Height / 2.0))
        [void]$canvas.Children.Add($shEl)

        $stem = New-Object System.Windows.Shapes.Line
        $stem.X1 = $pn.GroundX; $stem.Y1 = $pn.GroundY; $stem.X2 = $pn.SX; $stem.Y2 = $pn.SY
        $stem.Stroke = Get-Topo3DSolidBrush -Hex $secHex -Alpha 120; $stem.StrokeThickness = 1.1; $stem.Opacity = $nodeOp; $stem.IsHitTestVisible = $false
        [void]$canvas.Children.Add($stem)

        # Halo de selection / survol / critique
        if ($isSel -or $isHov -or $n.SecurityLevel -eq "Critical") {
            $halo = New-Object System.Windows.Shapes.Ellipse
            $haloR = $r * $(if ($isSel -or $isHov) { 1.62 } else { 1.40 })
            $halo.Width = $haloR * 2; $halo.Height = $haloR * 2
            $halo.Stroke = if ($isSel -or $isHov) { $selBrush } else { Get-Topo3DSolidBrush -Hex $pal.CriticalHex -Alpha 180 }
            $halo.StrokeThickness = if ($isSel -or $isHov) { 2.4 } else { 1.5 }
            $halo.Fill = Get-Topo3DSolidBrush -Hex $(if ($isSel -or $isHov) { $pal.AccentHex } else { $pal.CriticalHex }) -Alpha 36
            $halo.Opacity = $nodeOp; $halo.IsHitTestVisible = $false
            [System.Windows.Controls.Canvas]::SetLeft($halo, $pn.SX - $haloR)
            [System.Windows.Controls.Canvas]::SetTop($halo,  $pn.SY - $haloR)
            [void]$canvas.Children.Add($halo)
        }

        # Sphere 3D radiale
        $baseCol = ConvertFrom-Topo3DColorSafe -Hex $secHex -Theme $State.Theme -FallbackHex $pal.LanHex
        $hiCol   = [System.Windows.Media.Color]::FromArgb(255, [byte][Math]::Min(255, $baseCol.R + 75), [byte][Math]::Min(255, $baseCol.G + 75), [byte][Math]::Min(255, $baseCol.B + 75))
        $dkCol   = [System.Windows.Media.Color]::FromArgb(255, [byte][Math]::Max(0, $baseCol.R - 55), [byte][Math]::Max(0, $baseCol.G - 55), [byte][Math]::Max(0, $baseCol.B - 55))

        $radBrush = New-Object System.Windows.Media.RadialGradientBrush
        $radBrush.GradientOrigin = New-Object System.Windows.Point(0.32, 0.28)
        $radBrush.Center         = New-Object System.Windows.Point(0.42, 0.40)
        $radBrush.RadiusX        = 0.75; $radBrush.RadiusY = 0.75
        [void]$radBrush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($hiCol,   0.0)))
        [void]$radBrush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($baseCol, 0.55)))
        [void]$radBrush.GradientStops.Add((New-Object System.Windows.Media.GradientStop($dkCol,   1.0)))
        if ($radBrush.CanFreeze) { $radBrush.Freeze() }

        $sphere = New-Object System.Windows.Shapes.Ellipse
        $sphere.Width = $r * 2.0; $sphere.Height = $r * 2.0; $sphere.Fill = $radBrush
        $sphere.Stroke = if ($isSel -or $isHov) { [System.Windows.Media.Brushes]::White } else { Get-Topo3DSolidBrush -Hex $pal.BgHex -Alpha 180 }
        $sphere.StrokeThickness = if ($isSel -or $isHov) { 2.0 } else { 1.0 }
        $sphere.Opacity = $nodeOp; $sphere.IsHitTestVisible = $false
        [System.Windows.Controls.Canvas]::SetLeft($sphere, $pn.SX - $r)
        [System.Windows.Controls.Canvas]::SetTop($sphere,  $pn.SY - $r)
        [void]$canvas.Children.Add($sphere)

        $State.ProjectedNodes.Add($pn)
    }

    # 6. Etiquettes intelligentes en pilules semi-opaques + anti-collision 2D
    $labelCandidates = New-Object System.Collections.Generic.List[object]
    foreach ($pn in $sortedNodes) {
        $n = $pn.Node
        if (-not (Test-Topo3DShouldShowLabel -Node $n -State $State)) { continue }
        $prio = 10
        if ($n.Id -eq $State.HoveredNodeId)  { $prio = 100 }
        elseif ($n.Id -eq $State.SelectedNodeId) { $prio = 95 }
        elseif ($n.Ring -eq 0)               { $prio = 85 }
        elseif ($n.SecurityLevel -eq "Critical") { $prio = 75 }
        elseif ($n.SecurityLevel -eq "Warning")  { $prio = 65 }
        elseif ($n.Ring -eq 1)               { $prio = 55 }
        $labelCandidates.Add([PSCustomObject]@{ PN = $pn; Prio = $prio })
    }

    $placedRects = New-Object System.Collections.Generic.List[object]
    $pillBgBr    = Get-Topo3DSolidBrush -Hex $pal.PillBgHex -Alpha 228
    $pillBdrDef  = Get-Topo3DSolidBrush -Hex $pal.PillBorderHex -Alpha 210
    $txtBrush    = Get-Topo3DSolidBrush -Hex $pal.TextHex
    $subBrush    = Get-Topo3DSolidBrush -Hex $pal.SubTextHex

    foreach ($lc in @($labelCandidates | Sort-Object Prio -Descending)) {
        $pn        = $lc.PN
        $n         = $pn.Node
        $isTopPrio = ($lc.Prio -ge 90)
        $isDim     = ($hasFocus -and (-not ($n.Id -eq $focusId -or $n.Ring -eq 0)))

        $lblName   = if ($n.HostName.Length -gt 18) { $n.HostName.Substring(0, 17) + "…" } else { $n.HostName }
        # Supprime la 2e ligne IP si le nom d'hote est identique a l'IP
        $showIpSub = ((-not [string]::IsNullOrWhiteSpace($n.IP)) -and ($n.HostName -ine $n.IP))
        $maxChars  = if ($showIpSub) { [Math]::Max($lblName.Length, $n.IP.Length) } else { $lblName.Length }
        $estW      = [Math]::Max(68.0, [Math]::Min(164.0, (18.0 + ($maxChars * 6.5))))
        $estH      = if ($showIpSub) { 30.0 } else { 20.0 }

        # Positions candidates autour du noeud pour l'anti-collision 2D
        $r = $pn.DrawR
        $tryCoords = @(
            @{ X = ($pn.SX + $r + 6.0);              Y = ($pn.SY - ($estH / 2.0)) },
            @{ X = ($pn.SX - ($estW / 2.0));         Y = ($pn.SY - $r - $estH - 5.0) },
            @{ X = ($pn.SX - $r - $estW - 6.0);      Y = ($pn.SY - ($estH / 2.0)) },
            @{ X = ($pn.SX - ($estW / 2.0));         Y = ($pn.SY + $r + 5.0) },
            @{ X = ($pn.SX + $r + 6.0);              Y = ($pn.SY - $estH - 12.0) },
            @{ X = ($pn.SX + $r + 6.0);              Y = ($pn.SY + 12.0) }
        )

        $chosen = $null
        foreach ($cand in $tryCoords) {
            $cxL = [Math]::Max(4.0, [Math]::Min(($w - $estW - 4.0), $cand.X))
            $cyT = [Math]::Max(4.0, [Math]::Min(($h - $estH - 4.0), $cand.Y))
            $overlaps = $false
            foreach ($pr in $placedRects) {
                if (($cxL -lt ($pr.X + $pr.W + 4.0)) -and (($cxL + $estW + 4.0) -gt $pr.X) -and
                    ($cyT -lt ($pr.Y + $pr.H + 3.0)) -and (($cyT + $estH + 3.0) -gt $pr.Y)) {
                    $overlaps = $true
                    break
                }
            }
            if (-not $overlaps) {
                $chosen = [PSCustomObject]@{ X = $cxL; Y = $cyT; W = $estW; H = $estH }
                break
            }
        }

        if ($null -eq $chosen) {
            if (-not $isTopPrio -and $State.LabelMode -eq "Auto") { continue }
            $cxL = [Math]::Max(4.0, [Math]::Min(($w - $estW - 4.0), ($pn.SX + $r + 6.0)))
            $cyT = [Math]::Max(4.0, [Math]::Min(($h - $estH - 4.0), ($pn.SY - ($estH / 2.0))))
            $chosen = [PSCustomObject]@{ X = $cxL; Y = $cyT; W = $estW; H = $estH }
        }
        $placedRects.Add($chosen)

        $secHex = Get-Topo3DSecurityHex -Level $n.SecurityLevel -Palette $pal
        $pill = New-Object System.Windows.Controls.Border
        $pill.CornerRadius    = New-Object System.Windows.CornerRadius(7)
        $pill.Padding         = New-Object System.Windows.Thickness(7, 2, 7, 2)
        $pill.BorderThickness = New-Object System.Windows.Thickness($(if ($isTopPrio -or $n.SecurityLevel -eq "Critical") { 1.3 } else { 1.0 }))
        $pill.Background      = $pillBgBr
        $pill.BorderBrush     = if ($isTopPrio) { $selBrush } elseif ($n.SecurityLevel -in @("Critical","Warning")) { Get-Topo3DSolidBrush -Hex $secHex -Alpha 210 } else { $pillBdrDef }
        $pill.Opacity         = if ($isDim) { 0.42 } else { 0.96 }
        $pill.IsHitTestVisible = $false

        $spPill = New-Object System.Windows.Controls.StackPanel
        $tbN = New-Object System.Windows.Controls.TextBlock
        $tbN.Text       = $lblName
        $tbN.FontSize   = if ($n.Ring -eq 0 -or $isTopPrio) { 11.0 } else { 10.2 }
        $tbN.FontWeight = if ($isTopPrio -or $n.Ring -le 1) { "SemiBold" } else { "Normal" }
        $tbN.Foreground = $txtBrush
        [void]$spPill.Children.Add($tbN)

        if ($showIpSub) {
            $tbIp = New-Object System.Windows.Controls.TextBlock
            $tbIp.Text       = $n.IP
            $tbIp.FontSize   = 8.8
            $tbIp.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
            $tbIp.Foreground = $subBrush
            [void]$spPill.Children.Add($tbIp)
        }

        $pill.Child = $spPill
        [System.Windows.Controls.Canvas]::SetLeft($pill, $chosen.X)
        [System.Windows.Controls.Canvas]::SetTop($pill,  $chosen.Y)
        [void]$canvas.Children.Add($pill)
    }
}

function Update-Topo3DNodeDetailCard {
    param($State, $Node)
    if ($null -eq $State -or $null -eq $State.DetailCard -or $null -eq $State.DetailBody) { return }
    $body = $State.DetailBody
    $body.Children.Clear()
    if ($null -eq $Node) {
        $State.DetailCard.Visibility = "Collapsed"
        return
    }

    $pal    = Get-Topo3DPalette -Theme $State.Theme
    $secHex = Get-Topo3DSecurityHex -Level $Node.SecurityLevel -Palette $pal
    $State.DetailCard.Background  = Get-Topo3DSolidBrush -Hex $pal.PanelBgHex -Alpha 242
    $State.DetailCard.BorderBrush = Get-Topo3DSolidBrush -Hex $secHex
    $State.DetailCard.Visibility  = "Visible"

    $addLine = {
        param([string]$Txt, [double]$Size = 11.0, [string]$ColorHex = $pal.TextHex, [string]$Weight = "Normal", [switch]$Mono)
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = $Txt; $t.FontSize = $Size; $t.FontWeight = $Weight; $t.TextWrapping = "Wrap"
        $t.Foreground = Get-Topo3DSolidBrush -Hex $ColorHex
        if ($Mono) { $t.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas") }
        $t.Margin = New-Object System.Windows.Thickness(0, 1, 0, 2)
        [void]$body.Children.Add($t)
    }

    & $addLine "$($Node.HostName)" 13.0 $pal.TextHex "Bold"
    & $addLine "$($Node.Role) • $($Node.SecurityLabel)" 11.0 $secHex "SemiBold"
    & $addLine "IP : $($Node.IP) | Anneau $($Node.Ring)" 11.0 $pal.TextHex "Normal" -Mono
    & $addLine "MAC : $($Node.Mac) ($($Node.Vendor))" 10.5 $pal.SubTextHex "Normal" -Mono
    if (-not [string]::IsNullOrWhiteSpace($Node.DnsName)) { & $addLine "DNS : $($Node.DnsName)" 10.5 $pal.SubTextHex }
    $ports = New-Object System.Collections.Generic.List[string]
    if ($Node.Port445)  { $ports.Add("445/SMB") }
    if ($Node.Port3389) { $ports.Add("3389/RDP") }
    if ($Node.Port5985) { $ports.Add("5985/WinRM") }
    & $addLine ("Ports : " + $(if ($ports.Count -gt 0) { $ports -join ", " } else { "Aucun port admin" })) 10.5 $pal.TextHex "Normal" -Mono
    if ($Node.SecurityScore -ge 0) { & $addLine "Score securite : $($Node.SecurityScore) / 100" 11.0 $secHex "SemiBold" }
    if ($Node.Findings -and @($Node.Findings).Count -gt 0) {
        foreach ($fn in @($Node.Findings | Select-Object -First 4)) { & $addLine "• $fn" 10.5 $secHex }
    }
}

# ------------------------------------------------------------------------------
# 4. FENETRE AGRANDIE DEDIEE ("Agrandir") & CONTROLE WPF New-DiagTrameTopo3DControl
# ------------------------------------------------------------------------------
function Show-DiagTrameTopo3DExpandedWindow {
    param(
        $SourceState,
        [string]$WindowTitle = "DiagTrame Enterprise — Cartographie Reseau 3D (Vue Agrandie)"
    )
    if ($null -eq $SourceState) { return }

    $theme = if ($SourceState.Theme) { [string]$SourceState.Theme } else { "Dark" }
    $pal   = Get-Topo3DPalette -Theme $theme

    $win = New-Object System.Windows.Window
    $win.Title                 = $WindowTitle
    $win.Width                 = 1180
    $win.Height                = 760
    $win.MinWidth              = 780
    $win.MinHeight             = 520
    $win.ResizeMode            = "CanResize"
    $win.WindowStartupLocation = "CenterScreen"
    $win.Background            = Get-Topo3DSolidBrush -Hex $pal.BgHex

    $expCtrl = New-DiagTrameTopo3DControl -Theme $theme -ProjectionMode $SourceState.ProjectionMode -Height ([double]::NaN) -HideExpandButton -OnNodeSelected $SourceState.OnNodeSelected
    $expCtrl.State.Model        = $SourceState.Model
    $expCtrl.State.ActiveFilter = $SourceState.ActiveFilter
    $expCtrl.State.LabelMode    = $SourceState.LabelMode
    $expCtrl.State.YawDeg       = $SourceState.YawDeg
    $expCtrl.State.PitchDeg     = $SourceState.PitchDeg
    $expCtrl.State.Zoom         = $SourceState.Zoom
    & $expCtrl.ApplyFilterFn $expCtrl.State
    if ($expCtrl.State.LabelButton) { $expCtrl.State.LabelButton.Content = "Étiquettes : $($expCtrl.State.LabelMode)" }

    $wrap = New-Object System.Windows.Controls.Grid
    $wrap.Margin = New-Object System.Windows.Thickness(12)
    [void]$wrap.Children.Add($expCtrl.Control)
    $win.Content = $wrap

    $win.Tag = $expCtrl
    $win.Add_Loaded({
        param($s, $e)
        if ($s.Tag) { $s.Tag.Refresh() }
    })
    $win.Add_Closed({
        param($s, $e)
        if ($s.Tag) { $s.Tag.StopAnimation() }
    })
    $win.Show()
    return $win
}

function New-DiagTrameTopo3DControl {
    param(
        [ValidateSet("Dark", "Light")]
        [string]$Theme = "Dark",
        [ValidateSet("Perspective", "Isometrique")]
        [string]$ProjectionMode = "Perspective",
        [double]$Height = 480.0,
        [scriptblock]$OnNodeSelected = $null,
        [switch]$HideExpandButton
    )

    $pal = Get-Topo3DPalette -Theme $Theme

    $rootBorder = New-Object System.Windows.Controls.Border
    $rootBorder.CornerRadius    = New-Object System.Windows.CornerRadius(14)
    $rootBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $rootBorder.Background      = Get-Topo3DSolidBrush -Hex $pal.PanelBgHex
    $rootBorder.BorderBrush     = Get-Topo3DSolidBrush -Hex $pal.BorderHex
    $rootBorder.Padding         = New-Object System.Windows.Thickness(12)

    $outerGrid = New-Object System.Windows.Controls.Grid
    $r0 = New-Object System.Windows.Controls.RowDefinition; $r0.Height = [System.Windows.GridLength]::Auto
    $r1 = New-Object System.Windows.Controls.RowDefinition; $r1.Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $r2 = New-Object System.Windows.Controls.RowDefinition; $r2.Height = [System.Windows.GridLength]::Auto
    [void]$outerGrid.RowDefinitions.Add($r0)
    [void]$outerGrid.RowDefinitions.Add($r1)
    [void]$outerGrid.RowDefinitions.Add($r2)

    # Barre superieure : filtres + Etiquettes Auto/Toutes + Projection + Recentrer + Agrandir
    $topBar = New-Object System.Windows.Controls.DockPanel
    $topBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $topBar.LastChildFill = $false

    $filterPanel = New-Object System.Windows.Controls.WrapPanel
    [System.Windows.Controls.DockPanel]::SetDock($filterPanel, [System.Windows.Controls.Dock]::Left)

    $ctrlPanel = New-Object System.Windows.Controls.WrapPanel
    [System.Windows.Controls.DockPanel]::SetDock($ctrlPanel, [System.Windows.Controls.Dock]::Right)

    [void]$topBar.Children.Add($filterPanel)
    [void]$topBar.Children.Add($ctrlPanel)
    [System.Windows.Controls.Grid]::SetRow($topBar, 0)
    [void]$outerGrid.Children.Add($topBar)

    # Zone Canvas 3D + Fiche overlay
    $stageGrid = New-Object System.Windows.Controls.Grid
    if (-not [double]::IsNaN($Height) -and $Height -gt 0) { $stageGrid.Height = $Height }
    $stageGrid.MinHeight    = 360
    $stageGrid.ClipToBounds = $true

    $canvasBorder = New-Object System.Windows.Controls.Border
    $canvasBorder.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $canvasBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $canvasBorder.BorderBrush     = Get-Topo3DSolidBrush -Hex $pal.BorderHex
    $canvasBorder.ClipToBounds    = $true

    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.Name       = "DiagTrameTopo3DCanvas"
    $canvas.Background = Get-Topo3DSolidBrush -Hex $pal.BgHex
    $canvas.Cursor     = [System.Windows.Input.Cursors]::Hand
    $canvas.ClipToBounds = $true
    $canvasBorder.Child = $canvas
    [void]$stageGrid.Children.Add($canvasBorder)

    $detailCard = New-Object System.Windows.Controls.Border
    $detailCard.HorizontalAlignment = "Right"
    $detailCard.VerticalAlignment   = "Top"
    $detailCard.Width               = 270
    $detailCard.Margin              = New-Object System.Windows.Thickness(0, 12, 12, 0)
    $detailCard.Padding             = New-Object System.Windows.Thickness(12, 10, 12, 10)
    $detailCard.CornerRadius        = New-Object System.Windows.CornerRadius(10)
    $detailCard.BorderThickness     = New-Object System.Windows.Thickness(1.5)
    $detailCard.Visibility          = "Collapsed"
    $detailBody = New-Object System.Windows.Controls.StackPanel
    $detailCard.Child = $detailBody
    [void]$stageGrid.Children.Add($detailCard)

    [System.Windows.Controls.Grid]::SetRow($stageGrid, 1)
    [void]$outerGrid.Children.Add($stageGrid)

    # Barre inferieure : legende + aide camera courte (jamais tronquee)
    $botBar = New-Object System.Windows.Controls.DockPanel
    $botBar.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $botBar.LastChildFill = $false

    $legendPanel = New-Object System.Windows.Controls.WrapPanel
    [System.Windows.Controls.DockPanel]::SetDock($legendPanel, [System.Windows.Controls.Dock]::Left)
    foreach ($leg in @(
        @{ Label = "Sain";       Hex = $pal.HealthyHex },
        @{ Label = "Infra / DC"; Hex = $pal.InfraHex },
        @{ Label = "Port admin"; Hex = $pal.WarningHex },
        @{ Label = "Critique";   Hex = $pal.CriticalHex },
        @{ Label = "LAN / IoT";  Hex = $pal.LanHex }
    )) {
        $spL = New-Object System.Windows.Controls.StackPanel
        $spL.Orientation = "Horizontal"; $spL.Margin = New-Object System.Windows.Thickness(0, 0, 10, 0)
        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 8.5; $dot.Height = 8.5; $dot.Fill = Get-Topo3DSolidBrush -Hex $leg.Hex
        $dot.VerticalAlignment = "Center"; $dot.Margin = New-Object System.Windows.Thickness(0, 0, 4, 0)
        $tL = New-Object System.Windows.Controls.TextBlock
        $tL.Text = $leg.Label; $tL.FontSize = 10.5; $tL.Foreground = Get-Topo3DSolidBrush -Hex $pal.SubTextHex
        $tL.VerticalAlignment = "Center"
        [void]$spL.Children.Add($dot); [void]$spL.Children.Add($tL)
        [void]$legendPanel.Children.Add($spL)
    }

    $hintTxt = New-Object System.Windows.Controls.TextBlock
    $hintTxt.Text = "Glisser : tourner • Molette : zoom • 2×clic : recentrer"
    $hintTxt.FontSize = 10.0; $hintTxt.Foreground = Get-Topo3DSolidBrush -Hex $pal.SubTextHex
    $hintTxt.VerticalAlignment = "Center"
    [System.Windows.Controls.DockPanel]::SetDock($hintTxt, [System.Windows.Controls.Dock]::Right)

    [void]$botBar.Children.Add($legendPanel)
    [void]$botBar.Children.Add($hintTxt)
    [System.Windows.Controls.Grid]::SetRow($botBar, 2)
    [void]$outerGrid.Children.Add($botBar)
    $rootBorder.Child = $outerGrid

    # Etat partage attache via .Tag (camera plongeante 48 deg, mode Etiquettes Auto par defaut)
    $state = [PSCustomObject]@{
        RootBorder       = $rootBorder
        Canvas           = $canvas
        CanvasBorder     = $canvasBorder
        DetailCard       = $detailCard
        DetailBody       = $detailBody
        Theme            = $Theme
        ProjectionMode   = $ProjectionMode
        LabelMode        = "Auto"
        YawDeg           = 32.0
        PitchDeg         = 48.0
        Zoom             = 0.88
        ActiveFilter     = "Tout"
        SelectedNodeId   = ""
        HoveredNodeId    = ""
        Model            = $null
        ProjectedNodes   = (New-Object System.Collections.Generic.List[object])
        AnimatedPackets  = (New-Object System.Collections.Generic.List[object])
        AnimTick         = 0.0
        AnimTimer        = $null
        IsDragging       = $false
        DragMovedPx      = 0.0
        LastMousePos     = $null
        LastClickUtc     = [DateTime]::MinValue
        FilterButtons    = @{}
        ToolbarButtons   = (New-Object System.Collections.Generic.List[object])
        LabelButton      = $null
        ProjButton       = $null
        OnNodeSelected   = $OnNodeSelected
    }

    $applyFilterBtnStyles = {
        param($St)
        $pCur = Get-Topo3DPalette -Theme $St.Theme
        foreach ($fk in $St.FilterButtons.Keys) {
            $fb = $St.FilterButtons[$fk]
            if ($St.ActiveFilter -eq $fk) {
                $fb.Background  = Get-Topo3DSolidBrush -Hex $pCur.AccentHex
                $fb.Foreground  = [System.Windows.Media.Brushes]::White
                $fb.BorderBrush = Get-Topo3DSolidBrush -Hex $pCur.AccentHex
                $fb.FontWeight  = "SemiBold"
            } else {
                $fb.Background  = Get-Topo3DSolidBrush -Hex $pCur.PanelSubHex
                $fb.Foreground  = Get-Topo3DSolidBrush -Hex $pCur.TextHex
                $fb.BorderBrush = Get-Topo3DSolidBrush -Hex $pCur.BorderHex
                $fb.FontWeight  = "Normal"
            }
        }
        foreach ($tb in $St.ToolbarButtons) {
            $tb.Background  = Get-Topo3DSolidBrush -Hex $pCur.PanelSubHex
            $tb.Foreground  = Get-Topo3DSolidBrush -Hex $pCur.TextHex
            $tb.BorderBrush = Get-Topo3DSolidBrush -Hex $pCur.BorderHex
        }
    }

    foreach ($fName in @("Tout", "Windows / Serveurs", "Risques", "Mobiles / IoT")) {
        $bf = New-Object System.Windows.Controls.Button
        $bf.Content = $fName; $bf.FontSize = 11.0
        $bf.Padding = New-Object System.Windows.Thickness(9, 4, 9, 4)
        $bf.Margin  = New-Object System.Windows.Thickness(0, 0, 5, 4)
        $bf.BorderThickness = New-Object System.Windows.Thickness(1)
        $bf.Cursor  = [System.Windows.Input.Cursors]::Hand
        $bf.Tag     = [PSCustomObject]@{ State = $state; Filter = $fName; StyleFn = $applyFilterBtnStyles }
        $bf.Add_Click({
            param($s, $e)
            $tg = $s.Tag
            $tg.State.ActiveFilter = $tg.Filter
            & $tg.StyleFn $tg.State
            Invoke-Topo3DRenderScene -State $tg.State
        })
        $state.FilterButtons[$fName] = $bf
        [void]$filterPanel.Children.Add($bf)
    }

    # Bouton pilule Etiquettes : Auto / Toutes
    $bLbl = New-Object System.Windows.Controls.Button
    $bLbl.Name    = "BtnTopo3DLabelsMode"
    $bLbl.Content = "Étiquettes : Auto"; $bLbl.FontSize = 11.0
    $bLbl.Padding = New-Object System.Windows.Thickness(9, 4, 9, 4); $bLbl.Margin = New-Object System.Windows.Thickness(0, 0, 5, 4)
    $bLbl.BorderThickness = New-Object System.Windows.Thickness(1); $bLbl.Cursor = [System.Windows.Input.Cursors]::Hand
    $bLbl.ToolTip = "Auto : Passerelle, Anneau 1, risques, survol/sélection ou zoom > 1.35"
    $bLbl.Tag = $state
    $bLbl.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.LabelMode = if ($st.LabelMode -eq "Auto") { "Toutes" } else { "Auto" }
        $s.Content = "Étiquettes : $($st.LabelMode)"
        Invoke-Topo3DRenderScene -State $st
    })
    $state.LabelButton = $bLbl
    $state.ToolbarButtons.Add($bLbl)

    $bProj = New-Object System.Windows.Controls.Button
    $bProj.Content = "Projection : $ProjectionMode"; $bProj.FontSize = 11.0
    $bProj.Padding = New-Object System.Windows.Thickness(9, 4, 9, 4); $bProj.Margin = New-Object System.Windows.Thickness(0, 0, 5, 4)
    $bProj.BorderThickness = New-Object System.Windows.Thickness(1); $bProj.Cursor = [System.Windows.Input.Cursors]::Hand
    $bProj.Tag = $state
    $bProj.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.ProjectionMode = if ($st.ProjectionMode -eq "Perspective") { "Isometrique" } else { "Perspective" }
        $s.Content = "Projection : $($st.ProjectionMode)"
        Invoke-Topo3DRenderScene -State $st
    })
    $state.ProjButton = $bProj
    $state.ToolbarButtons.Add($bProj)

    $bReset = New-Object System.Windows.Controls.Button
    $bReset.Content = "Recentrer"; $bReset.FontSize = 11.0
    $bReset.Padding = New-Object System.Windows.Thickness(9, 4, 9, 4); $bReset.Margin = New-Object System.Windows.Thickness(0, 0, 5, 4)
    $bReset.BorderThickness = New-Object System.Windows.Thickness(1); $bReset.Cursor = [System.Windows.Input.Cursors]::Hand
    $bReset.Tag = $state
    $bReset.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.YawDeg = 32.0; $st.PitchDeg = 48.0; $st.Zoom = 0.88
        Invoke-Topo3DRenderScene -State $st
    })
    $state.ToolbarButtons.Add($bReset)

    [void]$ctrlPanel.Children.Add($bLbl)
    [void]$ctrlPanel.Children.Add($bProj)
    [void]$ctrlPanel.Children.Add($bReset)

    if (-not $HideExpandButton) {
        $bExpand = New-Object System.Windows.Controls.Button
        $bExpand.Name    = "BtnTopo3DExpand"
        $bExpand.Content = "Agrandir"; $bExpand.FontSize = 11.0
        $bExpand.Padding = New-Object System.Windows.Thickness(9, 4, 9, 4); $bExpand.Margin = New-Object System.Windows.Thickness(0, 0, 0, 4)
        $bExpand.BorderThickness = New-Object System.Windows.Thickness(1); $bExpand.Cursor = [System.Windows.Input.Cursors]::Hand
        $bExpand.ToolTip = "Ouvrir la carte 3D interactive dans une fenêtre dédiée redimensionnable"
        $bExpand.Tag = $state
        $bExpand.Add_Click({
            param($s, $e)
            $null = Show-DiagTrameTopo3DExpandedWindow -SourceState $s.Tag
        })
        $state.ToolbarButtons.Add($bExpand)
        [void]$ctrlPanel.Children.Add($bExpand)
    }

    & $applyFilterBtnStyles $state

    # Evenements souris : rotation, zoom, double-clic recentrage, survol Focus + clic noeud
    $canvas.Tag = $state
    $canvas.Add_SizeChanged({
        param($s, $e)
        Invoke-Topo3DRenderScene -State $s.Tag
    })

    $canvas.Add_MouseLeftButtonDown({
        param($s, $e)
        $st  = $s.Tag
        $now = [DateTime]::UtcNow
        if (($now - $st.LastClickUtc).TotalMilliseconds -lt 320 -or $e.ClickCount -ge 2) {
            $st.YawDeg = 32.0; $st.PitchDeg = 48.0; $st.Zoom = 0.88
            $st.IsDragging = $false; $st.LastClickUtc = [DateTime]::MinValue
            Invoke-Topo3DRenderScene -State $st
            $e.Handled = $true
            return
        }
        $st.LastClickUtc = $now; $st.IsDragging = $true; $st.DragMovedPx = 0.0
        $st.LastMousePos = $e.GetPosition($s)
        [void]$s.CaptureMouse()
        $e.Handled = $true
    })

    $canvas.Add_MouseMove({
        param($s, $e)
        $st  = $s.Tag
        $pos = $e.GetPosition($s)
        if ($st.IsDragging -and $null -ne $st.LastMousePos) {
            $dx = $pos.X - $st.LastMousePos.X
            $dy = $pos.Y - $st.LastMousePos.Y
            $st.DragMovedPx += ([Math]::Abs($dx) + [Math]::Abs($dy))
            $st.LastMousePos = $pos
            $st.YawDeg   = (($st.YawDeg + ($dx * 0.55)) % 360.0)
            $st.PitchDeg = [Math]::Max(15.0, [Math]::Min(82.0, ($st.PitchDeg + ($dy * 0.42))))
            Invoke-Topo3DRenderScene -State $st
            return
        }
        # Survol (effet Focus + apparition etiquette du noeud survole)
        $hovId = ""
        for ($idx = ($st.ProjectedNodes.Count - 1); $idx -ge 0; $idx--) {
            $pn = $st.ProjectedNodes[$idx]
            $dist = [Math]::Sqrt([Math]::Pow($pos.X - $pn.SX, 2) + [Math]::Pow($pos.Y - $pn.SY, 2))
            if ($dist -le ($pn.DrawR + 6.0)) { $hovId = $pn.Node.Id; break }
        }
        if ($hovId -ne $st.HoveredNodeId) {
            $st.HoveredNodeId = $hovId
            Invoke-Topo3DRenderScene -State $st
        }
    })

    $canvas.Add_MouseLeave({
        param($s, $e)
        $st = $s.Tag
        if (-not [string]::IsNullOrWhiteSpace($st.HoveredNodeId)) {
            $st.HoveredNodeId = ""
            Invoke-Topo3DRenderScene -State $st
        }
    })

    $canvas.Add_MouseLeftButtonUp({
        param($s, $e)
        $st = $s.Tag
        if (-not $st.IsDragging) { return }
        $st.IsDragging = $false
        $s.ReleaseMouseCapture()

        if ($st.DragMovedPx -lt 6.0) {
            $pos = $e.GetPosition($s)
            $hitNode = $null
            for ($idx = ($st.ProjectedNodes.Count - 1); $idx -ge 0; $idx--) {
                $pn = $st.ProjectedNodes[$idx]
                $dist = [Math]::Sqrt([Math]::Pow($pos.X - $pn.SX, 2) + [Math]::Pow($pos.Y - $pn.SY, 2))
                if ($dist -le ($pn.DrawR + 6.0)) { $hitNode = $pn.Node; break }
            }
            if ($null -ne $hitNode) {
                $st.SelectedNodeId = $hitNode.Id
                Update-Topo3DNodeDetailCard -State $st -Node $hitNode
                if ($st.OnNodeSelected) { try { & $st.OnNodeSelected $hitNode } catch {} }
            } else {
                $st.SelectedNodeId = ""
                Update-Topo3DNodeDetailCard -State $st -Node $null
            }
            Invoke-Topo3DRenderScene -State $st
        }
        $e.Handled = $true
    })

    $canvas.Add_MouseWheel({
        param($s, $e)
        $st = $s.Tag
        $step = if ($e.Delta -gt 0) { 1.10 } else { 0.91 }
        $st.Zoom = [Math]::Max(0.45, [Math]::Min(2.50, ($st.Zoom * $step)))
        Invoke-Topo3DRenderScene -State $st
        $e.Handled = $true
    })

    $animTimer = New-Object System.Windows.Threading.DispatcherTimer
    $animTimer.Interval = [TimeSpan]::FromMilliseconds(55)
    $animTimer.Tag = $state
    $animTimer.Add_Tick({
        param($sender, $e)
        $st = $sender.Tag
        if ($null -eq $st -or $st.AnimatedPackets.Count -eq 0) { return }
        if ($st.Canvas -and (-not $st.Canvas.IsVisible)) { return }
        $st.AnimTick += 1.0
        foreach ($pk in $st.AnimatedPackets) {
            $tPos = ($pk.Phase + ($st.AnimTick * $pk.Speed)) % 1.0
            $px   = $pk.X1 + (($pk.X2 - $pk.X1) * $tPos)
            $py   = $pk.Y1 + (($pk.Y2 - $pk.Y1) * $tPos)
            [System.Windows.Controls.Canvas]::SetLeft($pk.Shape, $px - $pk.Half)
            [System.Windows.Controls.Canvas]::SetTop($pk.Shape,  $py - $pk.Half)
        }
    })
    $state.AnimTimer = $animTimer
    $animTimer.Start()

    $controller = [PSCustomObject]@{ Control = $rootBorder; Canvas = $canvas; State = $state; ApplyFilterFn = $applyFilterBtnStyles }
    $controller | Add-Member -MemberType ScriptMethod -Name "SetFilter" -Value {
        param([string]$FilterName)
        $this.State.ActiveFilter = $FilterName
        & $this.ApplyFilterFn $this.State
        Invoke-Topo3DRenderScene -State $this.State
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "SetLabelMode" -Value {
        param([ValidateSet("Auto", "Toutes")][string]$Mode)
        $this.State.LabelMode = $Mode
        if ($this.State.LabelButton) { $this.State.LabelButton.Content = "Étiquettes : $Mode" }
        Invoke-Topo3DRenderScene -State $this.State
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "ResetCamera" -Value {
        $this.State.YawDeg = 32.0; $this.State.PitchDeg = 48.0; $this.State.Zoom = 0.88
        Invoke-Topo3DRenderScene -State $this.State
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "SetTheme" -Value {
        param([ValidateSet("Dark", "Light")][string]$Mode)
        $this.State.Theme = $Mode
        $pNew = Get-Topo3DPalette -Theme $Mode
        $this.State.RootBorder.Background    = Get-Topo3DSolidBrush -Hex $pNew.PanelBgHex
        $this.State.RootBorder.BorderBrush   = Get-Topo3DSolidBrush -Hex $pNew.BorderHex
        $this.State.CanvasBorder.BorderBrush = Get-Topo3DSolidBrush -Hex $pNew.BorderHex
        & $this.ApplyFilterFn $this.State
        Invoke-Topo3DRenderScene -State $this.State
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "StopAnimation"  -Value { if ($this.State.AnimTimer) { try { $this.State.AnimTimer.Stop() } catch {} } }
    $controller | Add-Member -MemberType ScriptMethod -Name "StartAnimation" -Value { if ($this.State.AnimTimer) { try { $this.State.AnimTimer.Start() } catch {} } }
    $controller | Add-Member -MemberType ScriptMethod -Name "Refresh"        -Value { Invoke-Topo3DRenderScene -State $this.State }

    Invoke-Topo3DRenderScene -State $state
    return $controller
}

function Update-DiagTrameTopo3DData {
    param(
        [Parameter(Mandatory = $true)]$Controller,
        $DiscoveryData = $null,
        $AuditData     = $null
    )
    if ($null -eq $Controller -or (-not $Controller.PSObject.Properties["State"])) {
        throw "Update-DiagTrameTopo3DData : controleur Topo3D invalide."
    }
    $model = ConvertTo-DiagTrameTopo3DModel -DiscoveryData $DiscoveryData -AuditData $AuditData
    $Controller.State.Model          = $model
    $Controller.State.SelectedNodeId = ""
    $Controller.State.HoveredNodeId  = ""
    Update-Topo3DNodeDetailCard -State $Controller.State -Node $null
    Invoke-Topo3DRenderScene -State $Controller.State
    return $model
}

# ------------------------------------------------------------------------------
# 5. CAPTURE PNG / BASE64 (RenderTargetBitmap) POUR L'ONGLET RAPPORT
# ------------------------------------------------------------------------------
function Export-Topo3DCanvasPng {
    param(
        [Parameter(Mandatory = $true)]$Target,
        [string]$OutputPath = "",
        [int]$Width         = 960,
        [int]$Height        = 520,
        [int]$Dpi           = 96
    )

    $canvas = $null; $state = $null
    if ($Target -is [System.Windows.Controls.Canvas]) {
        $canvas = $Target
        if ($Target.Tag -and $Target.Tag.PSObject.Properties["Canvas"]) { $state = $Target.Tag }
    } elseif ($Target -and $Target.PSObject.Properties["Canvas"]) {
        $canvas = $Target.Canvas
        if ($Target.PSObject.Properties["State"]) { $state = $Target.State }
    }
    if ($null -eq $canvas) { throw "Export-Topo3DCanvasPng : cible Canvas ou Controleur Topo3D invalide." }

    $w = if ($canvas.ActualWidth  -ge 100) { [int][Math]::Round($canvas.ActualWidth) }  else { [Math]::Max(320, $Width) }
    $h = if ($canvas.ActualHeight -ge 100) { [int][Math]::Round($canvas.ActualHeight) } else { [Math]::Max(240, $Height) }

    $visualToRender = $canvas
    if (($canvas.ActualWidth -lt 100 -or $canvas.ActualHeight -lt 100) -and $null -ne $state) {
        $offCanvas = New-Object System.Windows.Controls.Canvas
        $offCanvas.Width  = $w
        $offCanvas.Height = $h
        $offState = [PSCustomObject]@{
            Canvas          = $offCanvas
            Theme           = $state.Theme
            ProjectionMode  = $state.ProjectionMode
            LabelMode       = $state.LabelMode
            YawDeg          = $state.YawDeg
            PitchDeg        = $state.PitchDeg
            Zoom            = $state.Zoom
            ActiveFilter    = $state.ActiveFilter
            SelectedNodeId  = $state.SelectedNodeId
            HoveredNodeId   = ""
            Model           = $state.Model
            SceneKind       = $(if ($state.PSObject.Properties["SceneKind"]) { $state.SceneKind } else { "Network" })
            ProjectedNodes  = (New-Object System.Collections.Generic.List[object])
            AnimatedPackets = (New-Object System.Collections.Generic.List[object])
            AnimTick        = $state.AnimTick
        }
        if ($offState.SceneKind -eq "PcArch" -and (Test-Path "Function:\Invoke-PcArch3DRenderScene")) {
            Invoke-PcArch3DRenderScene -State $offState
        } else {
            Invoke-Topo3DRenderScene -State $offState
        }
        $sz = New-Object System.Windows.Size($w, $h)
        $offCanvas.Measure($sz)
        $offCanvas.Arrange((New-Object System.Windows.Rect(0, 0, $w, $h)))
        $offCanvas.UpdateLayout()
        $visualToRender = $offCanvas
    }

    $scaleDpi = [double]$Dpi / 96.0
    $pxW = [int][Math]::Max(1, [Math]::Round($w * $scaleDpi))
    $pxH = [int][Math]::Max(1, [Math]::Round($h * $scaleDpi))

    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($pxW, $pxH, $Dpi, $Dpi, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($visualToRender)

    $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))

    $ms = New-Object System.IO.MemoryStream
    try { $encoder.Save($ms); $pngBytes = $ms.ToArray() } finally { $ms.Dispose() }

    $savedPath = ""
    if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
        $dir = Split-Path -Parent $OutputPath
        if (-not [string]::IsNullOrWhiteSpace($dir) -and (-not (Test-Path -LiteralPath $dir))) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($OutputPath, $pngBytes)
        $savedPath = $OutputPath
    }

    $b64 = [Convert]::ToBase64String($pngBytes)
    return [PSCustomObject]@{
        Ok = ($pngBytes.Length -gt 8); FilePath = $savedPath; Width = $pxW; Height = $pxH
        ByteLength = $pngBytes.Length; Base64 = $b64; DataUri = "data:image/png;base64,$b64"
    }
}

# ------------------------------------------------------------------------------
# 6. EXPORT HTML 3D INTERACTIF 100 % AUTONOME (MEMES REGLES DE LISIBILITE)
# ------------------------------------------------------------------------------
function Export-Topo3DInteractiveHtml {
    param(
        $Source          = $null,
        $AuditData       = $null,
        [string]$OutputPath = "",
        [string]$Title   = "DiagTrame Enterprise — Cartographie Reseau 3D",
        [ValidateSet("Dark", "Light")]
        [string]$DefaultTheme = "Dark"
    )

    $model = $null
    if ($null -ne $Source) {
        if ($Source.PSObject.Properties["State"] -and $Source.State -and $Source.State.Model) {
            $model = $Source.State.Model
        } elseif ($Source.PSObject.Properties["Nodes"] -and $Source.PSObject.Properties["Links"]) {
            $model = $Source
        } else {
            $model = ConvertTo-DiagTrameTopo3DModel -DiscoveryData $Source -AuditData $AuditData
        }
    } elseif ($null -ne $AuditData) {
        $model = ConvertTo-DiagTrameTopo3DModel -DiscoveryData $null -AuditData $AuditData
    } else {
        $model = ConvertTo-DiagTrameTopo3DModel -DiscoveryData @()
    }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    if ([string]::IsNullOrWhiteSpace($OutputPath)) {
        $cartesDir  = Resolve-DiagTrameTopo3DExportDir
        if (-not (Test-Path -LiteralPath $cartesDir)) { New-Item -ItemType Directory -Path $cartesDir -Force | Out-Null }
        $OutputPath = Join-Path -Path $cartesDir -ChildPath "Topo3D_$stamp.html"
    } else {
        $outDir = Split-Path -Parent $OutputPath
        if (-not [string]::IsNullOrWhiteSpace($outDir) -and (-not (Test-Path -LiteralPath $outDir))) {
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        }
    }

    $jsonPayload = ($model | ConvertTo-Json -Depth 6 -Compress)
    $jsonSafe    = $jsonPayload -replace '</script>', '<\/script>'
    $safeTitle   = [System.Net.WebUtility]::HtmlEncode($Title)
    $safeSubnet  = [System.Net.WebUtility]::HtmlEncode([string]$model.SubnetCidr)
    $safeDate    = [System.Net.WebUtility]::HtmlEncode([string]$model.Horodatage)
    $themeLower  = $DefaultTheme.ToLowerInvariant()

    $htmlTemplate = @'
<!DOCTYPE html>
<html lang="fr" data-theme="__THEME__">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>__TITLE__</title>
<style>
:root[data-theme="dark"]{
  --bg:#0f1218;--panel:#181c25;--panel2:#202634;--pill:rgba(24,28,38,0.88);--pillb:#343d54;--border:#2b3346;--text:#f3f6fb;--sub:#94a3b8;
  --accent:#0a84ff;--ok:#30d158;--warn:#ff9f0a;--crit:#ff453a;--lan:#8e8e93;--grid:#212838;--ring:#36425c;--link:#475569;
}
:root[data-theme="light"]{
  --bg:#f4f6fa;--panel:#ffffff;--panel2:#eef2f8;--pill:rgba(255,255,255,0.90);--pillb:#cfd6e6;--border:#d7deea;--text:#181c24;--sub:#5e687a;
  --accent:#007aff;--ok:#22c55e;--warn:#f59e0b;--crit:#ef4444;--lan:#64748b;--grid:#d5ddeb;--ring:#b4c1d8;--link:#94a3b8;
}
*{box-sizing:border-box}
body{margin:0;font-family:"Segoe UI",system-ui,-apple-system,sans-serif;background:var(--bg);color:var(--text);height:100vh;display:flex;flex-direction:column;overflow:hidden}
header{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:12px 18px;background:var(--panel);border-bottom:1px solid var(--border);flex-wrap:wrap}
.brand h1{margin:0;font-size:15px;font-weight:600}.brand small{color:var(--sub);font-size:11.5px}
.toolbar{display:flex;align-items:center;gap:6px;flex-wrap:wrap}
button{border:1px solid var(--border);background:var(--panel2);color:var(--text);padding:6px 11px;border-radius:8px;font-size:12px;cursor:pointer;transition:.15s}
button:hover{border-color:var(--accent)}
button.active{background:var(--accent);border-color:var(--accent);color:#fff;font-weight:600}
main{flex:1;position:relative;display:flex;min-height:0}
#scene{flex:1;width:100%;height:100%;display:block;cursor:grab}
#scene:active{cursor:grabbing}
aside{width:300px;background:var(--panel);border-left:1px solid var(--border);padding:16px;overflow-y:auto;display:flex;flex-direction:column;gap:10px}
.badge{display:inline-block;padding:3px 9px;border-radius:999px;font-size:11px;font-weight:600;color:#fff}
.kv{background:var(--panel2);border:1px solid var(--border);border-radius:10px;padding:10px 12px;font-size:12px;line-height:1.55}
.kv code{font-family:Consolas,monospace;font-size:11.5px}
.legend{display:flex;gap:14px;align-items:center;padding:8px 18px;background:var(--panel);border-top:1px solid var(--border);font-size:11.5px;color:var(--sub);flex-wrap:wrap;justify-content:space-between}
.dots{display:flex;gap:12px;flex-wrap:wrap}.dot{display:inline-flex;align-items:center;gap:5px}.dot i{width:9px;height:9px;border-radius:50%;display:inline-block}
@media(max-width:860px){main{flex-direction:column}aside{width:100%;height:220px;border-left:none;border-top:1px solid var(--border)}}
</style>
</head>
<body>
<header>
  <div class="brand">
    <h1>__TITLE__</h1>
    <small>Sous-r&eacute;seau : __SUBNET__ &bull; Export&eacute; le __DATE__ &bull; 100 % hors-ligne</small>
  </div>
  <div class="toolbar">
    <button class="flt active" data-filter="Tout">Tout</button>
    <button class="flt" data-filter="Windows / Serveurs">Windows / Serveurs</button>
    <button class="flt" data-filter="Risques">Risques</button>
    <button class="flt" data-filter="Mobiles / IoT">Mobiles / IoT</button>
    <button id="btnLabels">&Eacute;tiquettes : Auto</button>
    <button id="btnProj">Projection : Perspective</button>
    <button id="btnReset">Recentrer</button>
    <button id="btnTheme">Clair / Sombre</button>
  </div>
</header>
<main>
  <canvas id="scene"></canvas>
  <aside id="inspector">
    <h3 style="margin:0;font-size:14px">Fiche h&ocirc;te</h3>
    <div class="kv" id="inspectorBody">Cliquez sur un n&oelig;ud 3D pour inspecter son IP, sa MAC, son fabricant OUI/DNS, ses ports ouverts et son statut de s&eacute;curit&eacute;.</div>
  </aside>
</main>
<div class="legend">
  <div class="dots">
    <span class="dot"><i style="background:var(--ok)"></i>Sain</span>
    <span class="dot"><i style="background:var(--accent)"></i>Infra / DC</span>
    <span class="dot"><i style="background:var(--warn)"></i>Port admin</span>
    <span class="dot"><i style="background:var(--crit)"></i>Critique</span>
    <span class="dot"><i style="background:var(--lan)"></i>LAN / IoT</span>
  </div>
  <div>Glisser : tourner &bull; Molette : zoom &bull; 2&times;clic : recentrer</div>
</div>
<script>
(function(){
  const DATA = __JSON_PAYLOAD__;
  const canvas = document.getElementById('scene');
  const ctx = canvas.getContext('2d');
  const inspectorBody = document.getElementById('inspectorBody');

  const state = {
    yaw: 32, pitch: 48, zoom: 0.88, proj: 'Perspective', filter: 'Tout', labelMode: 'Auto',
    selectedId: '', hoveredId: '', dragging: false, moved: 0, lastX: 0, lastY: 0, tick: 0, projected: []
  };

  function cssVar(name){ return getComputedStyle(document.documentElement).getPropertyValue(name).trim(); }
  function secColor(lvl){
    if(lvl === 'Critical') return cssVar('--crit');
    if(lvl === 'Warning')  return cssVar('--warn');
    if(lvl === 'Infra')    return cssVar('--accent');
    if(lvl === 'Healthy')  return cssVar('--ok');
    return cssVar('--lan');
  }
  function isVisible(n){
    if(state.filter === 'Windows / Serveurs') return n.Ring <= 2 || n.Category === 'Windows / Serveurs';
    if(state.filter === 'Risques')            return n.IsRisk || n.Ring === 0;
    if(state.filter === 'Mobiles / IoT')      return n.Ring === 3 || n.Category === 'Mobiles / IoT' || n.Ring === 0;
    return true;
  }
  function shouldShowLabel(n){
    if(state.labelMode === 'Toutes') return true;
    if(state.zoom > 1.35) return true;
    if(n.Id === state.hoveredId || n.Id === state.selectedId) return true;
    if(n.Ring === 0 || n.Ring === 1) return true;
    if(n.SecurityLevel === 'Warning' || n.SecurityLevel === 'Critical') return true;
    return false;
  }
  function esc(s){ return String(s||'').replace(/[&<>"]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c])); }
  function roundRect(x,y,w,h,r){
    ctx.beginPath();
    ctx.moveTo(x+r,y); ctx.arcTo(x+w,y,x+w,y+h,r); ctx.arcTo(x+w,y+h,x,y+h,r);
    ctx.arcTo(x,y+h,x,y,r); ctx.arcTo(x,y,x+w,y,r); ctx.closePath();
  }
  function project(x,y,z,cosY,sinY,cosP,sinP,cx,cy,zScale){
    const rx = x*cosY - z*sinY, rz = x*sinY + z*cosY;
    const ry = y*cosP - rz*sinP, fz = y*sinP + rz*cosP;
    if(state.proj === 'Isometrique'){
      const s = 0.78 * zScale;
      return { sx: cx + rx*s, sy: cy - ry*s, depth: fz, scale: s };
    }
    const denom = Math.max(140, 760 + fz);
    const s = (720 / denom) * zScale;
    return { sx: cx + rx*s, sy: cy - ry*s, depth: fz, scale: s };
  }
  function resize(){
    const dpr = window.devicePixelRatio || 1;
    const rect = canvas.getBoundingClientRect();
    canvas.width  = Math.max(300, Math.round(rect.width * dpr));
    canvas.height = Math.max(240, Math.round(rect.height * dpr));
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  }
  function renderInspector(n){
    if(!n){
      inspectorBody.innerHTML = 'Cliquez sur un n&oelig;ud 3D pour inspecter son IP, sa MAC, son fabricant OUI/DNS, ses ports et son statut.';
      return;
    }
    const ports = [];
    if(n.Port445) ports.push('445/SMB');
    if(n.Port3389) ports.push('3389/RDP');
    if(n.Port5985) ports.push('5985/WinRM');
    const fList = (n.Findings && n.Findings.length) ? ('<div style="margin-top:6px"><strong>Constats :</strong><ul style="margin:4px 0 0 16px;padding:0">' + n.Findings.map(f=>'<li>'+esc(f)+'</li>').join('') + '</ul></div>') : '';
    const scTxt = (typeof n.SecurityScore === 'number' && n.SecurityScore >= 0) ? ('<div><strong>Score :</strong> ' + n.SecurityScore + '/100</div>') : '';
    inspectorBody.innerHTML =
      '<div style="font-size:14px;font-weight:700;margin-bottom:4px">' + esc(n.HostName) + '</div>' +
      '<div style="margin-bottom:8px"><span class="badge" style="background:' + secColor(n.SecurityLevel) + '">' + esc(n.SecurityLabel) + '</span></div>' +
      '<div><strong>R&ocirc;le :</strong> ' + esc(n.Role) + '</div>' +
      '<div><strong>IP :</strong> <code>' + esc(n.IP) + '</code> (Anneau ' + n.Ring + ')</div>' +
      '<div><strong>MAC :</strong> <code>' + esc(n.Mac) + '</code></div>' +
      '<div><strong>Fabricant :</strong> ' + esc(n.Vendor) + '</div>' +
      (n.DnsName ? '<div><strong>DNS :</strong> ' + esc(n.DnsName) + '</div>' : '') +
      '<div><strong>Ports :</strong> <code>' + esc(ports.length ? ports.join(', ') : 'Aucun') + '</code></div>' +
      scTxt + fList;
  }
  function draw(){
    const rect = canvas.getBoundingClientRect();
    const w = rect.width, h = rect.height;
    const cx = w/2, cy = h/2 + 16;
    const zScale = Math.max(0.32, state.zoom * Math.min(w/920, h/490));
    const yawR = state.yaw * Math.PI / 180, pitchR = state.pitch * Math.PI / 180;
    const cosY = Math.cos(yawR), sinY = Math.sin(yawR), cosP = Math.cos(pitchR), sinP = Math.sin(pitchR);
    const focusId = state.hoveredId || state.selectedId || '';
    const hasFocus = !!focusId;

    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = cssVar('--bg');
    ctx.fillRect(0, 0, w, h);

    // 1. Grille de sol elargie
    ctx.strokeStyle = cssVar('--grid');
    ctx.lineWidth = 1;
    for(let g = -420; g <= 420; g += 84){
      const a = project(g,0,-420,cosY,sinY,cosP,sinP,cx,cy,zScale);
      const b = project(g,0, 420,cosY,sinY,cosP,sinP,cx,cy,zScale);
      ctx.beginPath(); ctx.moveTo(a.sx,a.sy); ctx.lineTo(b.sx,b.sy); ctx.stroke();
      const c = project(-420,0,g,cosY,sinY,cosP,sinP,cx,cy,zScale);
      const d = project( 420,0,g,cosY,sinY,cosP,sinP,cx,cy,zScale);
      ctx.beginPath(); ctx.moveTo(c.sx,c.sy); ctx.lineTo(d.sx,d.sy); ctx.stroke();
    }

    // 2. 3 anneaux concentriques sans libelles chevauchants
    ctx.save();
    ctx.setLineDash([4,4]);
    ctx.strokeStyle = cssVar('--ring');
    [138, 252, 368].forEach(rad => {
      ctx.beginPath();
      for(let s=0; s<=56; s++){
        const ang = (Math.PI*2*s)/56;
        const p = project(rad*Math.cos(ang),0,rad*Math.sin(ang),cosY,sinY,cosP,sinP,cx,cy,zScale);
        if(s===0) ctx.moveTo(p.sx,p.sy); else ctx.lineTo(p.sx,p.sy);
      }
      ctx.stroke();
    });
    ctx.restore();

    // 3. Projection noeuds visibles
    const nodes = (DATA.Nodes || []).filter(isVisible);
    const map = {};
    const projList = nodes.map(n => {
      const p = project(n.X, n.Y, n.Z, cosY, sinY, cosP, sinP, cx, cy, zScale);
      const g = project(n.X, 0,   n.Z, cosY, sinY, cosP, sinP, cx, cy, zScale);
      const o = { node:n, sx:p.sx, sy:p.sy, gx:g.sx, gy:g.sy, depth:p.depth, r:Math.max(6.5, Math.min(28, (n.Radius||13)*p.scale)) };
      map[n.Id] = o;
      return o;
    });

    // 4. Liaisons animees + Focus
    const links = (DATA.Links || []).filter(l => map[l.FromId] && map[l.ToId]).map(l => ({
      l, a:map[l.FromId], b:map[l.ToId], depth:(map[l.FromId].depth + map[l.ToId].depth)/2,
      isFocus: hasFocus && (l.ToId === focusId || l.FromId === focusId)
    })).sort((u,v) => (u.isFocus ? 1 : 0) - (v.isFocus ? 1 : 0) || (v.depth - u.depth));

    const accCol = cssVar('--accent');
    links.forEach(item => {
      const sCol = secColor(item.l.SecurityLevel);
      const col = item.isFocus ? ((item.l.SecurityLevel==='Critical'||item.l.SecurityLevel==='Warning') ? sCol : accCol)
                : ((item.l.SecurityLevel==='Critical'||item.l.SecurityLevel==='Warning') ? sCol : cssVar('--link'));
      ctx.strokeStyle = col;
      ctx.globalAlpha = item.isFocus ? 1.0 : (hasFocus ? 0.20 : (item.l.SecurityLevel==='Critical' ? 0.85 : 0.50));
      ctx.lineWidth   = item.isFocus ? 3.0 : (item.l.SecurityLevel==='Critical' ? 2.0 : 1.2);
      ctx.beginPath(); ctx.moveTo(item.a.sx,item.a.sy); ctx.lineTo(item.b.sx,item.b.sy); ctx.stroke();

      const t = (item.l.Phase + state.tick * item.l.Speed) % 1;
      const px = item.a.sx + (item.b.sx - item.a.sx)*t;
      const py = item.a.sy + (item.b.sy - item.a.sy)*t;
      ctx.globalAlpha = hasFocus && !item.isFocus ? 0.25 : 0.95;
      ctx.fillStyle = item.isFocus ? col : sCol;
      ctx.beginPath(); ctx.arc(px, py, item.isFocus ? 3.5 : 2.6, 0, Math.PI*2); ctx.fill();
    });
    ctx.globalAlpha = 1;

    // 5. Noeuds Z-sorted (attenuation hors Focus)
    projList.sort((u,v) => v.depth - u.depth);
    state.projected = projList;

    projList.forEach(pn => {
      const n = pn.node, col = secColor(n.SecurityLevel);
      const isSel = (state.selectedId === n.Id), isHov = (state.hoveredId === n.Id);
      const dimmed = hasFocus && !isSel && !isHov && n.Ring !== 0;
      ctx.globalAlpha = dimmed ? 0.36 : 1.0;

      ctx.fillStyle = 'rgba(0,0,0,0.28)';
      ctx.beginPath(); ctx.ellipse(pn.gx, pn.gy, pn.r*0.85, pn.r*0.32, 0, 0, Math.PI*2); ctx.fill();

      ctx.strokeStyle = col; ctx.lineWidth = 1.1;
      ctx.beginPath(); ctx.moveTo(pn.gx, pn.gy); ctx.lineTo(pn.sx, pn.sy); ctx.stroke();

      if(isSel || isHov || n.SecurityLevel==='Critical'){
        ctx.strokeStyle = (isSel || isHov) ? accCol : col;
        ctx.lineWidth = (isSel || isHov) ? 2.4 : 1.5;
        ctx.beginPath(); ctx.arc(pn.sx, pn.sy, pn.r*((isSel||isHov)?1.58:1.38), 0, Math.PI*2); ctx.stroke();
      }

      const grad = ctx.createRadialGradient(pn.sx - pn.r*0.3, pn.sy - pn.r*0.35, pn.r*0.1, pn.sx, pn.sy, pn.r);
      grad.addColorStop(0, '#ffffff');
      grad.addColorStop(0.28, col);
      grad.addColorStop(1, '#0b0e14');
      ctx.fillStyle = grad;
      ctx.beginPath(); ctx.arc(pn.sx, pn.sy, pn.r, 0, Math.PI*2); ctx.fill();
    });
    ctx.globalAlpha = 1;

    // 6. Etiquettes intelligentes en pilules semi-opaques + anti-collision 2D
    const cands = projList.filter(pn => shouldShowLabel(pn.node)).map(pn => {
      const n = pn.node;
      let prio = 10;
      if(n.Id === state.hoveredId) prio = 100;
      else if(n.Id === state.selectedId) prio = 95;
      else if(n.Ring === 0) prio = 85;
      else if(n.SecurityLevel === 'Critical') prio = 75;
      else if(n.SecurityLevel === 'Warning') prio = 65;
      else if(n.Ring === 1) prio = 55;
      return { pn, prio };
    }).sort((a,b) => b.prio - a.prio);

    const placed = [];
    const pillBg = cssVar('--pill'), pillBdr = cssVar('--pillb'), textCol = cssVar('--text'), subCol = cssVar('--sub');

    cands.forEach(item => {
      const pn = item.pn, n = pn.node, isTop = item.prio >= 90;
      const dimmed = hasFocus && n.Id !== focusId && n.Ring !== 0;
      const nameTxt = n.HostName.length > 18 ? n.HostName.slice(0,17) + '…' : n.HostName;
      const showIp  = !!(n.IP && n.HostName.toLowerCase() !== n.IP.toLowerCase());
      ctx.font = (isTop || n.Ring <= 1 ? '600 ' : '') + '10.5px Segoe UI, sans-serif';
      const wName = ctx.measureText(nameTxt).width;
      ctx.font = '9px Consolas, monospace';
      const wIp   = showIp ? ctx.measureText(n.IP).width : 0;
      const bw = Math.max(58, Math.ceil(Math.max(wName, wIp) + 14));
      const bh = showIp ? 29 : 19;

      const tries = [
        { x: pn.sx + pn.r + 6,       y: pn.sy - bh/2 },
        { x: pn.sx - bw/2,           y: pn.sy - pn.r - bh - 5 },
        { x: pn.sx - pn.r - bw - 6,  y: pn.sy - bh/2 },
        { x: pn.sx - bw/2,           y: pn.sy + pn.r + 5 },
        { x: pn.sx + pn.r + 6,       y: pn.sy - bh - 12 },
        { x: pn.sx + pn.r + 6,       y: pn.sy + 12 }
      ];
      let box = null;
      for(let t of tries){
        const lx = Math.max(4, Math.min(w - bw - 4, t.x));
        const ly = Math.max(4, Math.min(h - bh - 4, t.y));
        const hit = placed.some(p => lx < p.x + p.w + 4 && lx + bw + 4 > p.x && ly < p.y + p.h + 3 && ly + bh + 3 > p.y);
        if(!hit){ box = { x:lx, y:ly, w:bw, h:bh }; break; }
      }
      if(!box){
        if(!isTop && state.labelMode === 'Auto') return;
        box = { x: Math.max(4, Math.min(w - bw - 4, pn.sx + pn.r + 6)), y: Math.max(4, Math.min(h - bh - 4, pn.sy - bh/2)), w:bw, h:bh };
      }
      placed.push(box);

      ctx.globalAlpha = dimmed ? 0.42 : 0.96;
      roundRect(box.x, box.y, box.w, box.h, 7);
      ctx.fillStyle = pillBg; ctx.fill();
      ctx.strokeStyle = isTop ? accCol : ((n.SecurityLevel==='Critical'||n.SecurityLevel==='Warning') ? secColor(n.SecurityLevel) : pillBdr);
      ctx.lineWidth = isTop ? 1.4 : 1; ctx.stroke();

      ctx.fillStyle = textCol;
      ctx.font = (isTop || n.Ring <= 1 ? '600 ' : '') + '10.5px Segoe UI, sans-serif';
      ctx.fillText(nameTxt, box.x + 7, box.y + 13);
      if(showIp){
        ctx.fillStyle = subCol;
        ctx.font = '9px Consolas, monospace';
        ctx.fillText(n.IP, box.x + 7, box.y + 24);
      }
    });
    ctx.globalAlpha = 1;

    state.tick += 0.45;
    requestAnimationFrame(draw);
  }

  canvas.addEventListener('mousedown', e => { state.dragging=true; state.moved=0; state.lastX=e.clientX; state.lastY=e.clientY; });
  window.addEventListener('mousemove', e => {
    if(state.dragging){
      const dx = e.clientX - state.lastX, dy = e.clientY - state.lastY;
      state.moved += Math.abs(dx)+Math.abs(dy);
      state.lastX = e.clientX; state.lastY = e.clientY;
      state.yaw   = (state.yaw + dx*0.55) % 360;
      state.pitch = Math.max(15, Math.min(82, state.pitch + dy*0.42));
      return;
    }
    const rect = canvas.getBoundingClientRect();
    const mx = e.clientX - rect.left, my = e.clientY - rect.top;
    if(mx < 0 || my < 0 || mx > rect.width || my > rect.height){ state.hoveredId = ''; return; }
    let hov = '';
    for(let i = state.projected.length - 1; i >= 0; i--){
      const pn = state.projected[i];
      if(Math.hypot(mx - pn.sx, my - pn.sy) <= pn.r + 6){ hov = pn.node.Id; break; }
    }
    state.hoveredId = hov;
  });
  window.addEventListener('mouseup', e => {
    if(!state.dragging) return;
    state.dragging = false;
    if(state.moved < 6){
      const rect = canvas.getBoundingClientRect();
      const mx = e.clientX - rect.left, my = e.clientY - rect.top;
      let hit = null;
      for(let i = state.projected.length - 1; i >= 0; i--){
        const pn = state.projected[i];
        if(Math.hypot(mx - pn.sx, my - pn.sy) <= pn.r + 6){ hit = pn.node; break; }
      }
      state.selectedId = hit ? hit.Id : '';
      renderInspector(hit);
    }
  });
  canvas.addEventListener('dblclick', () => { state.yaw=32; state.pitch=48; state.zoom=0.88; });
  canvas.addEventListener('wheel', e => {
    e.preventDefault();
    state.zoom = Math.max(0.45, Math.min(2.5, state.zoom * (e.deltaY < 0 ? 1.1 : 0.91)));
  }, { passive:false });

  document.querySelectorAll('.flt').forEach(btn => btn.addEventListener('click', () => {
    document.querySelectorAll('.flt').forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    state.filter = btn.getAttribute('data-filter');
  }));
  document.getElementById('btnLabels').addEventListener('click', e => {
    state.labelMode = state.labelMode === 'Auto' ? 'Toutes' : 'Auto';
    e.target.textContent = 'Étiquettes : ' + state.labelMode;
  });
  document.getElementById('btnProj').addEventListener('click', e => {
    state.proj = state.proj === 'Perspective' ? 'Isometrique' : 'Perspective';
    e.target.textContent = 'Projection : ' + state.proj;
  });
  document.getElementById('btnReset').addEventListener('click', () => { state.yaw=32; state.pitch=48; state.zoom=0.88; });
  document.getElementById('btnTheme').addEventListener('click', () => {
    const cur = document.documentElement.getAttribute('data-theme');
    document.documentElement.setAttribute('data-theme', cur === 'dark' ? 'light' : 'dark');
  });

  window.addEventListener('resize', resize);
  resize();
  draw();
})();
</script>
</body>
</html>
'@

    $htmlFinal = $htmlTemplate.
        Replace("__THEME__", $themeLower).
        Replace("__TITLE__", $safeTitle).
        Replace("__SUBNET__", $safeSubnet).
        Replace("__DATE__", $safeDate).
        Replace("__JSON_PAYLOAD__", $jsonSafe)

    [System.IO.File]::WriteAllText($OutputPath, $htmlFinal, (New-Object System.Text.UTF8Encoding($true)))

    return [PSCustomObject]@{
        Ok = (Test-Path -LiteralPath $OutputPath); FilePath = $OutputPath; FileName = (Split-Path -Leaf $OutputPath)
        NodeCount = @($model.Nodes).Count; LinkCount = @($model.Links).Count; SubnetCidr = $model.SubnetCidr; Horodatage = $model.Horodatage
    }
}

# ------------------------------------------------------------------------------
# 7. MODE 3D ARCHITECTURE INTERNE DU PC (CARTE MERE / OS + 5 BLOCS INTERACTIFS)
#    New-DiagTramePcArch3DControl + Update-DiagTramePcArch3DData
# ------------------------------------------------------------------------------
function Get-DiagTramePcArchLocalTelemetry {
    $hostName = $env:COMPUTERNAME
    $osCap = "Windows"; $osBuild = ""; $uptimeTxt = "N/A"; $mbModel = "Carte Mère PC"
    $cpuName = "Processeur"; $cpuLoad = -1; $cpuCores = 0; $cpuThreads = 0; $cpuMhz = 0
    $ramTotalGb = 0.0; $ramUsedGb = 0.0; $ramFreeGb = 0.0; $ramPct = -1
    $cFreeGb = -1.0; $cTotalGb = -1.0; $cFreePct = -1; $smartStatus = "Sain"; $diskSummary = "Disque système"
    $bitLockerStat = "Inconnu"
    $localIp = "N/A"; $gwIp = "N/A"; $dnsServers = "N/A"; $netOk = $false
    $svcsList = New-Object System.Collections.Generic.List[object]

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop | Select-Object -First 1
        if ($os) {
            $osCap   = ([string]$os.Caption).Trim()
            $osBuild = [string]$os.BuildNumber
            if ($os.LastBootUpTime) {
                $ts = [DateTime]::Now - $os.LastBootUpTime
                $uptimeTxt = "{0}j {1}h" -f [int]$ts.TotalDays, $ts.Hours
            }
            if ($os.TotalVisibleMemorySize -gt 0) {
                $ramTotalGb = [Math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
                $ramFreeGb  = [Math]::Round($os.FreePhysicalMemory / 1MB, 1)
                $ramUsedGb  = [Math]::Round($ramTotalGb - $ramFreeGb, 1)
                $ramPct     = [int][Math]::Round(($ramUsedGb / $ramTotalGb) * 100.0)
            }
        }
    } catch {}

    try {
        $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        if ($bb -and (-not [string]::IsNullOrWhiteSpace([string]$bb.Product))) {
            $mbModel = ("$($bb.Manufacturer) $($bb.Product)").Trim()
        }
    } catch {}

    try {
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
        if ($cpu) {
            $cpuName    = ([string]$cpu.Name).Trim()
            $cpuCores   = [int]$cpu.NumberOfCores
            $cpuThreads = [int]$cpu.NumberOfLogicalProcessors
            $cpuMhz     = [int]$cpu.MaxClockSpeed
            if ($null -ne $cpu.LoadPercentage) { $cpuLoad = [int]$cpu.LoadPercentage }
        }
    } catch {}

    try {
        $di = New-Object System.IO.DriveInfo("C")
        if ($di.IsReady -and $di.TotalSize -gt 0) {
            $cTotalGb = [Math]::Round($di.TotalSize / 1GB, 1)
            $cFreeGb  = [Math]::Round($di.AvailableFreeSpace / 1GB, 1)
            $cFreePct = [int][Math]::Round(($di.AvailableFreeSpace / $di.TotalSize) * 100.0)
        }
    } catch {}

    try {
        $pDisks = @(Get-CimInstance -Namespace "root\Microsoft\Windows\Storage" -ClassName MSFT_PhysicalDisk -ErrorAction Stop)
        if ($pDisks.Count -gt 0) {
            $dNames = @($pDisks | Select-Object -First 2 | ForEach-Object { [string]$_.FriendlyName })
            $diskSummary = ($dNames -join ", ")
            if (@($pDisks | Where-Object { $_.HealthStatus -ne 0 -and $_.HealthStatus -ne "Healthy" }).Count -gt 0) {
                $smartStatus = "ALERTE"
            }
        }
    } catch {}

    $isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdm) {
        try {
            $wBl = Get-CimInstance -Namespace "root\CIMV2\Security\MicrosoftVolumeEncryption" -ClassName "Win32_EncryptableVolume" -ErrorAction Stop | Where-Object { $_.DriveLetter -ieq $env:SystemDrive } | Select-Object -First 1
            if ($wBl) { $bitLockerStat = if ([int]$wBl.ProtectionStatus -eq 1) { "Chiffré" } else { "Non chiffré" } }
        } catch {}
    } else {
        $bitLockerStat = "Droits admin requis"
    }

    try {
        $nics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
            $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
        })
        foreach ($nic in $nics) {
            $ipP = $nic.GetIPProperties()
            $u4  = @($ipP.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.Address.IPAddressToString } | Where-Object { $_ -notlike "169.254.*" -and $_ -notlike "127.*" }) | Select-Object -First 1
            if (-not $u4) { continue }
            $localIp = $u4
            $gw = @($ipP.GatewayAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.Address.IPAddressToString } | Where-Object { $_ -ne "0.0.0.0" }) | Select-Object -First 1
            if ($gw) { $gwIp = $gw; $netOk = $true }
            $dnsArr = @($ipP.DnsAddresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.IPAddressToString })
            if ($dnsArr.Count -gt 0) { $dnsServers = ($dnsArr | Select-Object -First 2) -join ", " }
            if ($netOk) { break }
        }
    } catch {}

    foreach ($sn in @("RpcSs", "Dhcp", "Dnscache", "WinDefend", "wuauserv", "bits", "Spooler")) {
        try {
            $sv = Get-Service -Name $sn -ErrorAction SilentlyContinue
            if ($sv) {
                $isManualNormal = ($sv.StartType -eq "Manual" -and $sv.Status -eq "Stopped" -and $sn -in @("wuauserv", "bits"))
                $st = if ($sv.Status -eq "Running") { "OK" } elseif ($isManualNormal) { "INFO" } elseif ($sv.StartType -eq "Automatic") { "ECHEC" } else { "ALERTE" }
                $svcsList.Add([PSCustomObject]@{ Nom = $sn; Etat = [string]$sv.Status; ModeDemarrage = [string]$sv.StartType; Statut = $st })
            }
        } catch {}
    }

    return [PSCustomObject]@{
        HostName      = $hostName
        OsCaption     = $osCap
        OsBuild       = $osBuild
        Uptime        = $uptimeTxt
        Motherboard   = $mbModel
        CpuName       = $cpuName
        CpuLoadPct    = $cpuLoad
        CpuCores      = $cpuCores
        CpuThreads    = $cpuThreads
        CpuMaxMhz     = $cpuMhz
        RamTotalGb    = $ramTotalGb
        RamUsedGb     = $ramUsedGb
        RamFreeGb     = $ramFreeGb
        RamUsedPct    = $ramPct
        DiskCFreeGb   = $cFreeGb
        DiskCTotalGb  = $cTotalGb
        DiskCFreePct  = $cFreePct
        DiskSummary   = $diskSummary
        SmartStatus   = $smartStatus
        BitLocker     = $bitLockerStat
        LocalIp       = $localIp
        GatewayIp     = $gwIp
        DnsServers    = $dnsServers
        NetOnline     = $netOk
        Services      = $svcsList.ToArray()
    }
}

function ConvertTo-DiagTramePcArch3DModel {
    param(
        $DiagnosticData = $null,
        $IntegrityData  = $null,
        $AuditData      = $null,
        [switch]$SkipLiveProbe
    )

    $tel = if ($SkipLiveProbe) {
        [PSCustomObject]@{
            HostName = $env:COMPUTERNAME; OsCaption = "Windows"; OsBuild = ""; Uptime = "N/A"; Motherboard = "Carte Mère"
            CpuName = "Processeur"; CpuLoadPct = 20; CpuCores = 4; CpuThreads = 8; CpuMaxMhz = 3200
            RamTotalGb = 16.0; RamUsedGb = 7.2; RamFreeGb = 8.8; RamUsedPct = 45
            DiskCFreeGb = 120.0; DiskCTotalGb = 256.0; DiskCFreePct = 47; DiskSummary = "NVMe SSD"; SmartStatus = "Sain"; BitLocker = "Inconnu"
            LocalIp = "127.0.0.1"; GatewayIp = "N/A"; DnsServers = "N/A"; NetOnline = $true; Services = @()
        }
    } else {
        Get-DiagTramePcArchLocalTelemetry
    }

    # Surcharge avec les données de Diagnostic Express / Intégrité / Audit déjà collectées en session
    $globalScore = -1
    if ($IntegrityData -and $IntegrityData.PSObject.Properties["ScoreGlobal"]) {
        $globalScore = [int]$IntegrityData.ScoreGlobal
    }

    $sys = if ($DiagnosticData -and $DiagnosticData.PSObject.Properties["Sys"]) { $DiagnosticData.Sys } else { $null }
    $net = if ($DiagnosticData -and $DiagnosticData.PSObject.Properties["Net"]) { $DiagnosticData.Net } else { $null }
    $svcs = if ($DiagnosticData -and $DiagnosticData.PSObject.Properties["Svcs"]) { @($DiagnosticData.Svcs) } else { @($tel.Services) }

    $hostName = if ($sys -and $sys.NomPC) { [string]$sys.NomPC } else { $tel.HostName }
    $osCap    = if ($sys -and $sys.VersionWindows) { [string]$sys.VersionWindows } else { $tel.OsCaption }
    $osBuild  = if ($sys -and $sys.BuildWindows)   { [string]$sys.BuildWindows }   else { $tel.OsBuild }
    $uptime   = if ($sys -and $sys.Uptime)         { [string]$sys.Uptime }         else { $tel.Uptime }
    $cpuName  = if ($sys -and $sys.Processeur)     { [string]$sys.Processeur }     else { $tel.CpuName }
    $ramTot   = if ($sys -and $sys.RamTotaleGo)    { [double]$sys.RamTotaleGo }    else { $tel.RamTotalGb }
    $ramUse   = if ($sys -and $sys.RamUtiliseeGo)  { [double]$sys.RamUtiliseeGo }  else { $tel.RamUsedGb }
    $ramPct   = if ($sys -and $null -ne $sys.RamPourcentUtil) { [int]$sys.RamPourcentUtil } else { $tel.RamUsedPct }
    $ramFree  = [Math]::Round([Math]::Max(0.0, ($ramTot - $ramUse)), 1)

    $cFreeGb = $tel.DiskCFreeGb; $cTotalGb = $tel.DiskCTotalGb; $cFreePct = $tel.DiskCFreePct
    $smartSt = $tel.SmartStatus; $diskNames = $tel.DiskSummary
    if ($sys) {
        $cPart = @($sys.Partitions | Where-Object { $_.Lettre -eq "C:" }) | Select-Object -First 1
        if ($cPart) {
            $cFreeGb  = [double]$cPart.LibreGo
            $cTotalGb = [double]$cPart.TotalGo
            $cFreePct = [int]$cPart.PourcentLibre
        }
        if ($sys.DisquesPhysiques -and @($sys.DisquesPhysiques).Count -gt 0) {
            $diskNames = (@($sys.DisquesPhysiques | Select-Object -First 2 | ForEach-Object { [string]$_.Modele }) -join ", ")
            if (@($sys.DisquesPhysiques | Where-Object { $_.Statut -eq "ECHEC" }).Count -gt 0) { $smartSt = "CRITIQUE" }
            elseif (@($sys.DisquesPhysiques | Where-Object { $_.Statut -eq "ALERTE" }).Count -gt 0) { $smartSt = "ALERTE" }
            else { $smartSt = "Sain" }
        }
    }

    # BitLocker issu de l'audit local s'il existe
    $blStat = $tel.BitLocker
    if ($AuditData -and $AuditData.PSObject.Properties["Hosts"] -and $AuditData.Hosts) {
        $locA = @($AuditData.Hosts | Where-Object { $_.HostName -ieq $hostName }) | Select-Object -First 1
        if ($locA -and $locA.PSObject.Properties["BitLockerOsStatus"] -and $locA.BitLockerOsStatus -ne "Inconnu") {
            $blStat = [string]$locA.BitLockerOsStatus
        }
    }

    $localIp = $tel.LocalIp; $gwIp = $tel.GatewayIp; $dnsTxt = $tel.DnsServers
    $netPingGw = $tel.NetOnline; $netPingWeb = $tel.NetOnline; $netDnsOk = $tel.NetOnline; $netApipa = $false
    if ($net) {
        if ($net.PSObject.Properties["IpLocale"] -and $net.IpLocale)         { $localIp = [string]$net.IpLocale }
        if ($net.PSObject.Properties["PasserelleIP"] -and $net.PasserelleIP) { $gwIp    = [string]$net.PasserelleIP }
        if ($net.PSObject.Properties["ServeursDns"] -and $net.ServeursDns)   { $dnsTxt  = (@($net.ServeursDns) -join ", ") }
        if ($net.PSObject.Properties["PingPasserelleOK"]) { $netPingGw  = [bool]$net.PingPasserelleOK }
        if ($net.PSObject.Properties["PingInternetOK"])   { $netPingWeb = [bool]$net.PingInternetOK }
        if ($net.PSObject.Properties["DnsOK"])            { $netDnsOk   = [bool]$net.DnsOK }
        if ($net.PSObject.Properties["APIPADetectee"])    { $netApipa   = [bool]$net.APIPADetectee }
    }

    # Calcul des niveaux de couleur (Vert = Healthy, Orange = Warning, Rouge = Critical, Bleu = Infra)
    # 1. CPU
    $cpuLoad = [int]$tel.CpuLoadPct
    $cpuLvl  = if ($cpuLoad -ge 90) { "Critical" } elseif ($cpuLoad -ge 75) { "Warning" } else { "Healthy" }
    $cpuFinds = New-Object System.Collections.Generic.List[string]
    if ($cpuLoad -ge 90) { $cpuFinds.Add("Charge CPU critique ($cpuLoad%) — risque de saturation système.") }
    elseif ($cpuLoad -ge 75) { $cpuFinds.Add("Charge CPU élevée ($cpuLoad%) — vérifier les processus actifs.") }
    $cpuShort = if ($cpuName.Length -gt 24) { $cpuName.Substring(0, 22) + "…" } else { $cpuName }
    $cpuLoadLbl = if ($cpuLoad -ge 0) { "$cpuLoad%" } else { "N/A" }

    # 2. RAM
    $ramLvl = if ($ramPct -ge 90) { "Critical" } elseif ($ramPct -ge 80) { "Warning" } else { "Healthy" }
    $ramFinds = New-Object System.Collections.Generic.List[string]
    if ($ramPct -ge 90) { $ramFinds.Add("Mémoire vive saturée ($ramPct% — $ramFree Go libres).") }
    elseif ($ramPct -ge 80) { $ramFinds.Add("Utilisation RAM élevée ($ramPct% — $ramUse / $ramTot Go).") }

    # 3. Stockage (Disques + SMART + BitLocker)
    $stFinds = New-Object System.Collections.Generic.List[string]
    $stLvl = "Healthy"
    if ($smartSt -eq "CRITIQUE") {
        $stLvl = "Critical"; $stFinds.Add("Défaillance SMART critique détectée sur un disque physique.")
    } elseif ($smartSt -eq "ALERTE") {
        $stLvl = "Warning"; $stFinds.Add("Alerte SMART relevée sur un disque physique.")
    }
    if ($cFreePct -ge 0 -and $cFreePct -lt 10) {
        $stLvl = "Critical"; $stFinds.Add("Espace libre critique sur C: ($cFreeGb Go / $cFreePct%).")
    } elseif ($cFreePct -ge 0 -and $cFreePct -lt 20) {
        if ($stLvl -eq "Healthy") { $stLvl = "Warning" }
        $stFinds.Add("Espace libre faible sur C: ($cFreeGb Go / $cFreePct%).")
    }
    if ($blStat -match '(?i)NonChiffre|Non chiffré|Suspendu') {
        if ($stLvl -eq "Healthy") { $stLvl = "Warning" }
        $stFinds.Add("BitLocker C: $blStat (chiffrement recommandé).")
    }

    # 4. Réseau (IP / Passerelle / DNS)
    $netFinds = New-Object System.Collections.Generic.List[string]
    $netLvl = "Healthy"
    if ($netApipa -or (-not $netPingGw) -or (-not $netPingWeb)) {
        $netLvl = "Critical"
        if ($netApipa) { $netFinds.Add("Adresse APIPA 169.254.x.x (DHCP défaillant).") }
        if (-not $netPingGw) { $netFinds.Add("Passerelle $gwIp injoignable.") }
        if (-not $netPingWeb) { $netFinds.Add("Connectivité Internet indisponible.") }
    } elseif (-not $netDnsOk) {
        $netLvl = "Warning"; $netFinds.Add("Résolution DNS en échec ($dnsTxt).")
    }

    # 5. Services Critiques (ne jamais marquer rouge les services Manual arrêtés normalement : wuauserv, bits)
    $svcFinds = New-Object System.Collections.Generic.List[string]
    $svcRun = 0; $svcCrit = 0; $svcWarn = 0; $svcTotal = @($svcs).Count
    foreach ($sv in @($svcs)) {
        $sName = [string]$sv.Nom
        $sEtat = [string]$sv.Etat
        $sMode = [string]$sv.ModeDemarrage
        $isManualNormal = ($sMode -eq "Manual" -and $sEtat -ne "Running" -and $sName -in @("wuauserv", "bits"))
        if ($sEtat -eq "Running") {
            $svcRun++
        } elseif ($isManualNormal) {
            # Normal en mode déclenchement manuel
        } elseif ($sv.Statut -eq "ECHEC" -or $sMode -eq "Automatic") {
            $svcCrit++
            $svcFinds.Add("Service critique arrêté : $sName ($sMode).")
        } else {
            $svcWarn++
            $svcFinds.Add("Service inactif à vérifier : $sName ($sMode).")
        }
    }
    $svcLvl = if ($svcCrit -gt 0) { "Critical" } elseif ($svcWarn -gt 0) { "Warning" } else { "Healthy" }

    # 0. Nœud central : Carte Mère / OS
    $critBlocks = @($cpuLvl, $ramLvl, $stLvl, $netLvl, $svcLvl | Where-Object { $_ -eq "Critical" }).Count
    $warnBlocks = @($cpuLvl, $ramLvl, $stLvl, $netLvl, $svcLvl | Where-Object { $_ -eq "Warning" }).Count
    $mbLvl = if ($critBlocks -gt 0 -or ($globalScore -ge 0 -and $globalScore -lt 55)) { "Critical" } elseif ($warnBlocks -ge 2 -or ($globalScore -ge 0 -and $globalScore -lt 80)) { "Warning" } else { "Infra" }
    $mbFinds = New-Object System.Collections.Generic.List[string]
    if ($critBlocks -gt 0) { $mbFinds.Add("$critBlocks sous-système(s) en état critique.") }
    if ($warnBlocks -gt 0) { $mbFinds.Add("$warnBlocks sous-système(s) en avertissement.") }

    $lvlFr = {
        param([string]$Lv)
        switch ($Lv) { "Critical" { "Critique" } "Warning" { "Alerte" } "Infra" { "Noyau PC" } default { "Sain" } }
    }

    $nodes = New-Object System.Collections.Generic.List[object]
    $links = New-Object System.Collections.Generic.List[object]

    $nodes.Add([PSCustomObject]@{
        Id            = "PC_MB_OS"
        Key           = "OS"
        HostName      = "$hostName (Carte Mère / OS)"
        SubLine       = if ($globalScore -ge 0) { "Score $globalScore/100 • Uptime $uptime" } else { "Build $osBuild • Uptime $uptime" }
        Role          = "Nœud central Carte Mère / Système"
        Category      = "Système"
        Ring          = 0
        X             = 0.0; Y = 0.0; Z = 0.0
        Width         = 72.0; Depth = 72.0; Height = 30.0
        SecurityLevel = $mbLvl
        SecurityLabel = (& $lvlFr $mbLvl)
        MetricValue   = if ($globalScore -ge 0) { "$globalScore/100" } else { "Build $osBuild" }
        Metrics       = @(
            [PSCustomObject]@{ K = "Poste";      V = $hostName },
            [PSCustomObject]@{ K = "OS";         V = "$osCap (Build $osBuild)" },
            [PSCustomObject]@{ K = "Carte mère"; V = $tel.Motherboard },
            [PSCustomObject]@{ K = "Uptime";     V = $uptime },
            [PSCustomObject]@{ K = "Score";      V = $(if ($globalScore -ge 0) { "$globalScore / 100" } else { "En attente de scan" }) }
        )
        Findings      = $mbFinds.ToArray()
        AiPromptHint  = "Poste $hostName ($osCap Build $osBuild, Uptime $uptime, Score $globalScore/100). $critBlocks critique(s), $warnBlocks alerte(s)."
    })

    # 5 blocs en anneau régulier (rayon 235, 72° d'intervalle)
    $ringR = 235.0
    $specs = @(
        @{
            Id = "PC_CPU"; Key = "CPU"; AngleDeg = -90.0; H = $(if ($cpuLoad -ge 0) { [Math]::Max(26.0, [Math]::Min(68.0, 24.0 + ($cpuLoad * 0.44))) } else { 36.0 })
            Name = "CPU ($cpuLoadLbl)"; Sub = "$($tel.CpuCores)c/$($tel.CpuThreads)t • $cpuShort"; Role = "Processeur (CPU)"; Lvl = $cpuLvl; Val = $cpuLoadLbl
            Metrics = @(
                [PSCustomObject]@{ K = "Modèle";  V = $cpuName },
                [PSCustomObject]@{ K = "Charge";  V = $cpuLoadLbl },
                [PSCustomObject]@{ K = "Cœurs";   V = "$($tel.CpuCores) cœurs / $($tel.CpuThreads) threads" },
                [PSCustomObject]@{ K = "Horloge"; V = $(if ($tel.CpuMaxMhz -gt 0) { "$($tel.CpuMaxMhz) MHz" } else { "N/A" }) }
            )
            Findings = $cpuFinds.ToArray()
            AiHint   = "Composant CPU sur $hostName : $cpuName, charge $cpuLoadLbl, $($tel.CpuCores) coeurs/$($tel.CpuThreads) threads."
        },
        @{
            Id = "PC_RAM"; Key = "RAM"; AngleDeg = -18.0; H = $(if ($ramPct -ge 0) { [Math]::Max(26.0, [Math]::Min(68.0, 24.0 + ($ramPct * 0.44))) } else { 36.0 })
            Name = "RAM ($ramPct%)"; Sub = "$ramUse / $ramTot Go"; Role = "Mémoire vive (RAM)"; Lvl = $ramLvl; Val = "$ramPct%"
            Metrics = @(
                [PSCustomObject]@{ K = "Utilisation"; V = "$ramPct%" },
                [PSCustomObject]@{ K = "Utilisée";    V = "$ramUse Go" },
                [PSCustomObject]@{ K = "Libre";       V = "$ramFree Go" },
                [PSCustomObject]@{ K = "Totale";      V = "$ramTot Go" }
            )
            Findings = $ramFinds.ToArray()
            AiHint   = "Composant RAM sur $hostName : utilisation $ramPct% ($ramUse Go / $ramTot Go, libre $ramFree Go)."
        },
        @{
            Id = "PC_STORAGE"; Key = "Stockage"; AngleDeg = 54.0; H = 42.0
            Name = "Stockage (C: $(if ($cFreePct -ge 0) { "$cFreePct% libre" } else { $smartSt }))"; Sub = "SMART $smartSt • BL: $blStat"; Role = "Disques, SMART & BitLocker"; Lvl = $stLvl; Val = "$cFreeGb Go libres"
            Metrics = @(
                [PSCustomObject]@{ K = "Volume C:"; V = $(if ($cTotalGb -gt 0) { "$cFreeGb Go libres / $cTotalGb Go ($cFreePct%)" } else { "N/A" }) },
                [PSCustomObject]@{ K = "Disques";   V = $diskNames },
                [PSCustomObject]@{ K = "SMART";     V = $smartSt },
                [PSCustomObject]@{ K = "BitLocker"; V = $blStat }
            )
            Findings = $stFinds.ToArray()
            AiHint   = "Composant Stockage sur $hostName : C: $cFreeGb/$cTotalGb Go libres ($cFreePct%), SMART=$smartSt, BitLocker=$blStat, Disques=$diskNames."
        },
        @{
            Id = "PC_NETWORK"; Key = "Reseau"; AngleDeg = 126.0; H = 38.0
            Name = "Réseau ($(if ($netLvl -eq 'Healthy') { 'OK' } elseif ($netLvl -eq 'Warning') { 'DNS' } else { 'KO' }))"; Sub = "$localIp • GW $gwIp"; Role = "Connectivité IP / Passerelle / DNS"; Lvl = $netLvl; Val = $localIp
            Metrics = @(
                [PSCustomObject]@{ K = "IP locale";  V = $localIp },
                [PSCustomObject]@{ K = "Passerelle"; V = "$gwIp ($(if ($netPingGw) { 'OK' } else { 'KO' }))" },
                [PSCustomObject]@{ K = "DNS";        V = "$dnsTxt ($(if ($netDnsOk) { 'OK' } else { 'KO' }))" },
                [PSCustomObject]@{ K = "Internet";   V = $(if ($netPingWeb) { "En ligne" } else { "Hors ligne" }) }
            )
            Findings = $netFinds.ToArray()
            AiHint   = "Composant Reseau sur $hostName : IP=$localIp, Passerelle=$gwIp (Ping=$netPingGw), DNS=$dnsTxt (OK=$netDnsOk), Internet=$netPingWeb."
        },
        @{
            Id = "PC_SERVICES"; Key = "Services"; AngleDeg = 198.0; H = 40.0
            Name = "Services ($svcRun/$svcTotal)"; Sub = $(if ($svcCrit -gt 0) { "$svcCrit arrêt critique" } else { "Chaîne critique OK" }); Role = "Services critiques Windows"; Lvl = $svcLvl; Val = "$svcRun / $svcTotal"
            Metrics = @(
                [PSCustomObject]@{ K = "Actifs";     V = "$svcRun / $svcTotal" },
                [PSCustomObject]@{ K = "Arrêts KO";  V = "$svcCrit critique(s)" },
                [PSCustomObject]@{ K = "Alertes";    V = "$svcWarn avertissement(s)" },
                [PSCustomObject]@{ K = "Services";   V = ((@($svcs | Select-Object -First 6 | ForEach-Object { "$($_.Nom)=$($_.Etat)" }) -join ", ")) }
            )
            Findings = $svcFinds.ToArray()
            AiHint   = "Composant Services Critiques sur $hostName : $svcRun/$svcTotal actifs, $svcCrit arret critique. Detail: " + ((@($svcs | ForEach-Object { "$($_.Nom)=$($_.Etat)/$($_.ModeDemarrage)" }) -join ", "))
        }
    )

    foreach ($sp in $specs) {
        $rad = $sp.AngleDeg * [Math]::PI / 180.0
        $nx  = [Math]::Round($ringR * [Math]::Cos($rad), 2)
        $nz  = [Math]::Round($ringR * [Math]::Sin($rad), 2)
        $nodes.Add([PSCustomObject]@{
            Id            = $sp.Id
            Key           = $sp.Key
            HostName      = $sp.Name
            SubLine       = $sp.Sub
            Role          = $sp.Role
            Category      = $sp.Key
            Ring          = 1
            X             = $nx; Y = 0.0; Z = $nz
            Width         = 50.0; Depth = 50.0; Height = [double]$sp.H
            SecurityLevel = $sp.Lvl
            SecurityLabel = (& $lvlFr $sp.Lvl)
            MetricValue   = $sp.Val
            Metrics       = $sp.Metrics
            Findings      = $sp.Findings
            AiPromptHint  = $sp.AiHint
        })
        $links.Add([PSCustomObject]@{ FromId = "PC_MB_OS"; ToId = $sp.Id; Level = $sp.Lvl })
    }

    return [PSCustomObject]@{
        Horodatage  = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        HostName    = $hostName
        OsCaption   = $osCap
        GlobalScore = $globalScore
        Nodes       = $nodes.ToArray()
        Links       = $links.ToArray()
        Stats       = [PSCustomObject]@{
            Total    = $nodes.Count
            Healthy  = @($nodes | Where-Object { $_.SecurityLevel -eq "Healthy" }).Count
            Warning  = @($nodes | Where-Object { $_.SecurityLevel -eq "Warning" }).Count
            Critical = @($nodes | Where-Object { $_.SecurityLevel -eq "Critical" }).Count
        }
    }
}

function Invoke-PcArch3DRenderScene {
    param($State)
    if ($null -eq $State -or $null -eq $State.Canvas) { return }

    $canvas = $State.Canvas
    $canvas.Children.Clear()
    $State.ProjectedNodes.Clear()
    $State.AnimatedPackets.Clear()

    $w = if ($canvas.ActualWidth  -gt 40) { [double]$canvas.ActualWidth }  elseif ($canvas.Width  -gt 40) { [double]$canvas.Width }  else { 840.0 }
    $h = if ($canvas.ActualHeight -gt 40) { [double]$canvas.ActualHeight } elseif ($canvas.Height -gt 40) { [double]$canvas.Height } else { 440.0 }

    $pal = Get-Topo3DPalette -Theme $State.Theme
    $canvas.Background = Get-Topo3DSolidBrush -Hex $pal.BgHex

    $cx   = $w / 2.0
    $cy   = ($h / 2.0) + 18.0
    $zoom = [double]$State.Zoom * ([Math]::Min($w / 840.0, $h / 450.0))
    $zoom = [Math]::Max(0.36, $zoom)

    $yawRad   = $State.YawDeg   * [Math]::PI / 180.0
    $pitchRad = $State.PitchDeg * [Math]::PI / 180.0
    $cosY = [Math]::Cos($yawRad);   $sinY = [Math]::Sin($yawRad)
    $cosP = [Math]::Cos($pitchRad); $sinP = [Math]::Sin($pitchRad)
    $projMode = [string]$State.ProjectionMode

    $focusId  = if (-not [string]::IsNullOrWhiteSpace($State.HoveredNodeId)) { $State.HoveredNodeId } elseif (-not [string]::IsNullOrWhiteSpace($State.SelectedNodeId)) { $State.SelectedNodeId } else { "" }
    $hasFocus = (-not [string]::IsNullOrWhiteSpace($focusId))

    # 1. Grille de sol 3D style PCB / Carte Mere
    $gridBrush = Get-Topo3DSolidBrush -Hex $pal.GridHex -Alpha 125
    $gridStep  = 70.0
    $gridHalf  = 350.0
    for ($g = -$gridHalf; $g -le $gridHalf; $g += $gridStep) {
        $pA = Invoke-Topo3DProjectPoint -X $g -Y 0 -Z (-$gridHalf) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $pB = Invoke-Topo3DProjectPoint -X $g -Y 0 -Z $gridHalf    -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $ln1 = New-Object System.Windows.Shapes.Line; $ln1.X1 = $pA.SX; $ln1.Y1 = $pA.SY; $ln1.X2 = $pB.SX; $ln1.Y2 = $pB.SY; $ln1.Stroke = $gridBrush; $ln1.StrokeThickness = 0.85; $ln1.IsHitTestVisible = $false
        [void]$canvas.Children.Add($ln1)

        $pC = Invoke-Topo3DProjectPoint -X (-$gridHalf) -Y 0 -Z $g -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $pD = Invoke-Topo3DProjectPoint -X $gridHalf    -Y 0 -Z $g -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $ln2 = New-Object System.Windows.Shapes.Line; $ln2.X1 = $pC.SX; $ln2.Y1 = $pC.SY; $ln2.X2 = $pD.SX; $ln2.Y2 = $pD.SY; $ln2.Stroke = $gridBrush; $ln2.StrokeThickness = 0.85; $ln2.IsHitTestVisible = $false
        [void]$canvas.Children.Add($ln2)
    }

    # Anneau de bus circulaire R = 235
    $ringPoly = New-Object System.Windows.Shapes.Polyline
    $ringPoly.Stroke = Get-Topo3DSolidBrush -Hex $pal.RingStrokeHex -Alpha 120
    $ringPoly.StrokeThickness = 1.15
    $ringPoly.StrokeDashArray = [System.Windows.Media.DoubleCollection]::Parse("4,4")
    $ringPoly.IsHitTestVisible = $false
    $pts = New-Object System.Windows.Media.PointCollection
    for ($s = 0; $s -le 56; $s++) {
        $ang = (2.0 * [Math]::PI * $s) / 56.0
        $pr = Invoke-Topo3DProjectPoint -X (235.0 * [Math]::Cos($ang)) -Y 0 -Z (235.0 * [Math]::Sin($ang)) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $pts.Add((New-Object System.Windows.Point($pr.SX, $pr.SY)))
    }
    $ringPoly.Points = $pts
    [void]$canvas.Children.Add($ringPoly)

    if ($null -eq $State.Model -or @($State.Model.Nodes).Count -eq 0) {
        $tbEmpty = New-Object System.Windows.Controls.TextBlock
        $tbEmpty.Text = "Cliquez sur « Actualiser 3D PC » ou « Lancer le Diagnostic » pour visualiser l'architecture interne en 3D."
        $tbEmpty.FontSize = 13
        $tbEmpty.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMutedHex
        $tbEmpty.IsHitTestVisible = $false
        [System.Windows.Controls.Canvas]::SetLeft($tbEmpty, [Math]::Max(20.0, ($w / 2.0) - 290.0))
        [System.Windows.Controls.Canvas]::SetTop($tbEmpty, ($h / 2.0) - 10.0)
        [void]$canvas.Children.Add($tbEmpty)
        return
    }

    $nodeById = @{}
    foreach ($n in @($State.Model.Nodes)) { $nodeById[$n.Id] = $n }

    # 2. Liaisons bus animes entre Carte Mere / OS et les 5 blocs
    foreach ($lnk in @($State.Model.Links)) {
        if (-not $nodeById.ContainsKey($lnk.FromId) -or (-not $nodeById.ContainsKey($lnk.ToId))) { continue }
        $a = $nodeById[$lnk.FromId]; $b = $nodeById[$lnk.ToId]
        $p1 = Invoke-Topo3DProjectPoint -X $a.X -Y 8.0 -Z $a.Z -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $p2 = Invoke-Topo3DProjectPoint -X $b.X -Y 8.0 -Z $b.Z -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode

        $isLinkFocused = ($hasFocus -and ($lnk.ToId -eq $focusId -or $lnk.FromId -eq $focusId))
        $lnkHex = Get-Topo3DSecurityHex -Level $lnk.Level -Palette $pal
        $lnkAlpha = if ($isLinkFocused) { 245 } elseif ($hasFocus) { 65 } else { 185 }

        $line = New-Object System.Windows.Shapes.Line
        $line.X1 = $p1.SX; $line.Y1 = $p1.SY; $line.X2 = $p2.SX; $line.Y2 = $p2.SY
        $line.Stroke = Get-Topo3DSolidBrush -Hex $lnkHex -Alpha $lnkAlpha
        $line.StrokeThickness = if ($isLinkFocused) { 2.8 } else { 1.8 }
        $line.IsHitTestVisible = $false
        [void]$canvas.Children.Add($line)

        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = if ($isLinkFocused) { 7.5 } else { 5.5 }
        $dot.Height = $dot.Width
        $dot.Fill = Get-Topo3DSolidBrush -Hex $lnkHex -Alpha $(if ($hasFocus -and (-not $isLinkFocused)) { 90 } else { 255 })
        $dot.IsHitTestVisible = $false
        $t0 = (([int]$State.AnimTick * 0.045) + ([Math]::Abs($b.X * 0.004))) % 1.0
        [System.Windows.Controls.Canvas]::SetLeft($dot, $p1.SX + (($p2.SX - $p1.SX) * $t0) - ($dot.Width / 2.0))
        [System.Windows.Controls.Canvas]::SetTop($dot,  $p1.SY + (($p2.SY - $p1.SY) * $t0) - ($dot.Height / 2.0))
        [void]$canvas.Children.Add($dot)
        $State.AnimatedPackets.Add([PSCustomObject]@{ Dot = $dot; X1 = $p1.SX; Y1 = $p1.SY; X2 = $p2.SX; Y2 = $p2.SY; Phase = ([Math]::Abs($b.X * 0.004) % 1.0) })
    }

    # 3. Z-Sorting des 6 blocs 3D (du plus eloigne au plus proche)
    $drawList = New-Object System.Collections.Generic.List[object]
    foreach ($n in @($State.Model.Nodes)) {
        $pc = Invoke-Topo3DProjectPoint -X $n.X -Y ($n.Height / 2.0) -Z $n.Z -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $drawList.Add([PSCustomObject]@{ Node = $n; Center = $pc; Depth = $pc.Depth })
    }
    $sortedDraw = @($drawList | Sort-Object Depth -Descending)
    $labelCandidates = New-Object System.Collections.Generic.List[object]

    foreach ($item in $sortedDraw) {
        $n   = $item.Node
        $hw  = $n.Width / 2.0
        $hd  = $n.Depth / 2.0
        $nh  = $n.Height
        $hex = Get-Topo3DSecurityHex -Level $n.SecurityLevel -Palette $pal

        $isSel   = ($State.SelectedNodeId -eq $n.Id)
        $isHover = ($State.HoveredNodeId  -eq $n.Id)
        $isDim   = ($hasFocus -and (-not $isSel) -and (-not $isHover) -and ($n.Id -ne "PC_MB_OS"))

        # 8 sommets du prisme 3D
        $b0 = Invoke-Topo3DProjectPoint -X ($n.X - $hw) -Y 0   -Z ($n.Z - $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $b1 = Invoke-Topo3DProjectPoint -X ($n.X + $hw) -Y 0   -Z ($n.Z - $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $b2 = Invoke-Topo3DProjectPoint -X ($n.X + $hw) -Y 0   -Z ($n.Z + $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $b3 = Invoke-Topo3DProjectPoint -X ($n.X - $hw) -Y 0   -Z ($n.Z + $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode

        $t0 = Invoke-Topo3DProjectPoint -X ($n.X - $hw) -Y $nh -Z ($n.Z - $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $t1 = Invoke-Topo3DProjectPoint -X ($n.X + $hw) -Y $nh -Z ($n.Z - $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $t2 = Invoke-Topo3DProjectPoint -X ($n.X + $hw) -Y $nh -Z ($n.Z + $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode
        $t3 = Invoke-Topo3DProjectPoint -X ($n.X - $hw) -Y $nh -Z ($n.Z + $hd) -CosY $cosY -SinY $sinY -CosP $cosP -SinP $sinP -CenterX $cx -CenterY $cy -Zoom $zoom -ProjectionMode $projMode

        # Ombre portee au sol
        $shPoly = New-Object System.Windows.Shapes.Polygon
        $shPts = New-Object System.Windows.Media.PointCollection
        $shPts.Add((New-Object System.Windows.Point($b0.SX, ($b0.SY + 3))))
        $shPts.Add((New-Object System.Windows.Point($b1.SX, ($b1.SY + 3))))
        $shPts.Add((New-Object System.Windows.Point($b2.SX, ($b2.SY + 3))))
        $shPts.Add((New-Object System.Windows.Point($b3.SX, ($b3.SY + 3))))
        $shPoly.Points = $shPts
        $shPoly.Fill = Get-Topo3DSolidBrush -Hex "#000000" -Alpha $(if ($State.Theme -eq "Light") { 28 } else { 72 })
        $shPoly.IsHitTestVisible = $false
        [void]$canvas.Children.Add($shPoly)

        $sideFaces = @(
            [PSCustomObject]@{ Pts = @($b0,$b1,$t1,$t0); Depth = (($b0.Depth+$b1.Depth)/2.0); Shade = 0.72 },
            [PSCustomObject]@{ Pts = @($b1,$b2,$t2,$t1); Depth = (($b1.Depth+$b2.Depth)/2.0); Shade = 0.58 },
            [PSCustomObject]@{ Pts = @($b2,$b3,$t3,$t2); Depth = (($b2.Depth+$b3.Depth)/2.0); Shade = 0.80 },
            [PSCustomObject]@{ Pts = @($b3,$b0,$t0,$t3); Depth = (($b3.Depth+$b0.Depth)/2.0); Shade = 0.65 }
        ) | Sort-Object Depth -Descending | Select-Object -Last 2

        $baseColor = ConvertFrom-Topo3DColorSafe -Hex $hex -Theme $State.Theme -FallbackHex $pal.LanHex
        $alphaFace = if ($isDim) { [byte]125 } else { [byte]245 }
        $edgeBrush = if ($isSel) { Get-Topo3DSolidBrush -Hex "#FFFFFF" -Alpha 255 } elseif ($isHover) { Get-Topo3DSolidBrush -Hex "#F8FAFC" -Alpha 220 } else { Get-Topo3DSolidBrush -Hex $pal.BorderHex -Alpha $(if ($isDim) { 80 } else { 155 }) }

        foreach ($sf in $sideFaces) {
            $cS = [System.Windows.Media.Color]::FromArgb($alphaFace, [byte]([Math]::Min(255, [int]($baseColor.R * $sf.Shade))), [byte]([Math]::Min(255, [int]($baseColor.G * $sf.Shade))), [byte]([Math]::Min(255, [int]($baseColor.B * $sf.Shade))))
            $brS = New-Object System.Windows.Media.SolidColorBrush($cS); $brS.Freeze()
            $poly = New-Object System.Windows.Shapes.Polygon
            $polyPts = New-Object System.Windows.Media.PointCollection
            $polyPts.Add((New-Object System.Windows.Point($sf.Pts[0].SX, $sf.Pts[0].SY)))
            $polyPts.Add((New-Object System.Windows.Point($sf.Pts[1].SX, $sf.Pts[1].SY)))
            $polyPts.Add((New-Object System.Windows.Point($sf.Pts[2].SX, $sf.Pts[2].SY)))
            $polyPts.Add((New-Object System.Windows.Point($sf.Pts[3].SX, $sf.Pts[3].SY)))
            $poly.Points = $polyPts
            $poly.Fill = $brS; $poly.Stroke = $edgeBrush; $poly.StrokeThickness = if ($isSel) { 1.7 } else { 0.8 }; $poly.IsHitTestVisible = $false
            [void]$canvas.Children.Add($poly)
        }

        # Face superieure eclairee
        $topCol = [System.Windows.Media.Color]::FromArgb($alphaFace, [byte]([Math]::Min(255, [int]($baseColor.R * 1.12 + 12))), [byte]([Math]::Min(255, [int]($baseColor.G * 1.12 + 12))), [byte]([Math]::Min(255, [int]($baseColor.B * 1.12 + 12))))
        $topBr  = New-Object System.Windows.Media.SolidColorBrush($topCol); $topBr.Freeze()
        $topPoly = New-Object System.Windows.Shapes.Polygon
        $topPts = New-Object System.Windows.Media.PointCollection
        $topPts.Add((New-Object System.Windows.Point($t0.SX, $t0.SY)))
        $topPts.Add((New-Object System.Windows.Point($t1.SX, $t1.SY)))
        $topPts.Add((New-Object System.Windows.Point($t2.SX, $t2.SY)))
        $topPts.Add((New-Object System.Windows.Point($t3.SX, $t3.SY)))
        $topPoly.Points = $topPts
        $topPoly.Fill = $topBr; $topPoly.Stroke = $edgeBrush; $topPoly.StrokeThickness = if ($isSel -or $isHover) { 2.0 } else { 0.95 }; $topPoly.IsHitTestVisible = $false
        [void]$canvas.Children.Add($topPoly)

        $allPts = @($b0,$b1,$b2,$b3,$t0,$t1,$t2,$t3)
        $minX = ($allPts | Measure-Object -Property SX -Minimum).Minimum
        $maxX = ($allPts | Measure-Object -Property SX -Maximum).Maximum
        $minY = ($allPts | Measure-Object -Property SY -Minimum).Minimum
        $maxY = ($allPts | Measure-Object -Property SY -Maximum).Maximum
        $State.ProjectedNodes.Add([PSCustomObject]@{ Node = $n; MinX = $minX; MaxX = $maxX; MinY = $minY; MaxY = $maxY; Depth = $item.Depth })

        $showLbl = ($State.LabelMode -eq "Toutes") -or ($State.Zoom -gt 1.25) -or $isSel -or $isHover -or ($n.Ring -eq 0) -or ($n.SecurityLevel -in @("Warning", "Critical"))
        if ($showLbl) {
            $prio = if ($isSel -or $isHover) { 0 } elseif ($n.Ring -eq 0) { 1 } elseif ($n.SecurityLevel -eq "Critical") { 2 } elseif ($n.SecurityLevel -eq "Warning") { 3 } else { 4 }
            $labelCandidates.Add([PSCustomObject]@{ Node = $n; AnchorX = (($minX + $maxX) / 2.0); AnchorY = ($minY - 8.0); Priority = $prio; Hex = $hex; IsFocus = ($isSel -or $isHover); IsDim = $isDim })
        }
    }

    # 4. Pilules semi-opaques avec anti-collision 2D
    $placedRects = New-Object System.Collections.Generic.List[object]
    foreach ($cand in @($labelCandidates | Sort-Object Priority, AnchorY)) {
        $n   = $cand.Node
        $l1  = [string]$n.HostName
        $l2  = [string]$n.SubLine
        $maxLen = [Math]::Max($l1.Length, $l2.Length)
        $pillW  = [Math]::Max(92.0, [Math]::Min(220.0, ($maxLen * 6.4) + 22.0))
        $pillH  = if ([string]::IsNullOrWhiteSpace($l2)) { 24.0 } else { 37.0 }

        $px = [Math]::Max(6.0, [Math]::Min(($w - $pillW - 6.0), ($cand.AnchorX - ($pillW / 2.0))))
        $py = [Math]::Max(6.0, ($cand.AnchorY - $pillH))

        $placed = $false
        foreach ($dy in @(0.0, -28.0, 28.0, -54.0, 54.0)) {
            $tryY = [Math]::Max(6.0, [Math]::Min(($h - $pillH - 6.0), ($py + $dy)))
            $hit  = $false
            foreach ($r in $placedRects) {
                if (($px -lt ($r.X + $r.W + 4.0)) -and (($px + $pillW + 4.0) -gt $r.X) -and ($tryY -lt ($r.Y + $r.H + 3.0)) -and (($tryY + $pillH + 3.0) -gt $r.Y)) {
                    $hit = $true; break
                }
            }
            if (-not $hit) { $py = $tryY; $placed = $true; break }
        }
        if (-not $placed -and (-not $cand.IsFocus)) { continue }
        $placedRects.Add([PSCustomObject]@{ X = $px; Y = $py; W = $pillW; H = $pillH })

        $pill = New-Object System.Windows.Controls.Border
        $pill.CornerRadius    = New-Object System.Windows.CornerRadius(8)
        $pill.BorderThickness = New-Object System.Windows.Thickness($(if ($cand.IsFocus) { 1.6 } else { 1.0 }))
        $pill.Padding         = New-Object System.Windows.Thickness(8, 3, 8, 3)
        $pill.Background      = Get-Topo3DSolidBrush -Hex $pal.PillBgHex -Alpha $(if ($cand.IsDim) { 155 } else { 225 })
        $pill.BorderBrush     = if ($cand.IsFocus) { Get-Topo3DSolidBrush -Hex $cand.Hex -Alpha 255 } else { Get-Topo3DSolidBrush -Hex $pal.PillBorderHex -Alpha 200 }
        $pill.IsHitTestVisible = $false

        $spL = New-Object System.Windows.Controls.StackPanel
        $spH = New-Object System.Windows.Controls.StackPanel; $spH.Orientation = "Horizontal"
        $dotL = New-Object System.Windows.Shapes.Ellipse; $dotL.Width = 7; $dotL.Height = 7; $dotL.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0); $dotL.VerticalAlignment = "Center"; $dotL.Fill = Get-Topo3DSolidBrush -Hex $cand.Hex
        $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = $l1; $t1.FontSize = 11; $t1.FontWeight = "SemiBold"; $t1.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMainHex
        [void]$spH.Children.Add($dotL); [void]$spH.Children.Add($t1)
        [void]$spL.Children.Add($spH)
        if (-not [string]::IsNullOrWhiteSpace($l2)) {
            $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $l2; $t2.FontSize = 9.5; $t2.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMutedHex
            [void]$spL.Children.Add($t2)
        }
        $pill.Child = $spL
        [System.Windows.Controls.Canvas]::SetLeft($pill, $px)
        [System.Windows.Controls.Canvas]::SetTop($pill, $py)
        [void]$canvas.Children.Add($pill)
    }
}

function Show-DiagTramePcArch3DExpandedWindow {
    param(
        $SourceState,
        [string]$WindowTitle = "DiagTrame Enterprise — Architecture Interne PC 3D (Vue Agrandie)"
    )
    if ($null -eq $SourceState) { return }
    $theme = if ($SourceState.Theme) { [string]$SourceState.Theme } else { "Dark" }
    $pal   = Get-Topo3DPalette -Theme $theme

    $win = New-Object System.Windows.Window
    $win.Title                 = $WindowTitle
    $win.Width                 = 1140
    $win.Height                = 740
    $win.MinWidth              = 760
    $win.MinHeight             = 500
    $win.ResizeMode            = "CanResize"
    $win.WindowStartupLocation = "CenterScreen"
    $win.Background            = Get-Topo3DSolidBrush -Hex $pal.BgHex

    $expCtrl = New-DiagTramePcArch3DControl -Theme $theme -ProjectionMode $SourceState.ProjectionMode -Height ([double]::NaN) -HideExpandButton -OnNodeSelected $SourceState.OnNodeSelected
    $expCtrl.State.Model     = $SourceState.Model
    $expCtrl.State.LabelMode = $SourceState.LabelMode
    $expCtrl.State.YawDeg    = $SourceState.YawDeg
    $expCtrl.State.PitchDeg  = $SourceState.PitchDeg
    $expCtrl.State.Zoom      = $SourceState.Zoom
    if ($expCtrl.State.LabelButton) { $expCtrl.State.LabelButton.Content = "Étiquettes : $($expCtrl.State.LabelMode)" }

    $wrap = New-Object System.Windows.Controls.Grid
    $wrap.Margin = New-Object System.Windows.Thickness(12)
    [void]$wrap.Children.Add($expCtrl.Control)
    $win.Content = $wrap

    $win.Tag = $expCtrl
    $win.Add_Loaded({ param($s, $e) if ($s.Tag) { $s.Tag.Refresh() } })
    $win.Add_Closed({ param($s, $e) if ($s.Tag) { $s.Tag.StopAnimation() } })
    $win.Show()
    return $win
}

function New-DiagTramePcArch3DControl {
    param(
        [ValidateSet("Dark", "Light")]
        [string]$Theme = "Dark",
        [ValidateSet("Perspective", "Isometrique")]
        [string]$ProjectionMode = "Perspective",
        [double]$Height = 430.0,
        [scriptblock]$OnNodeSelected = $null,
        [switch]$HideExpandButton
    )

    $pal = Get-Topo3DPalette -Theme $Theme

    $rootBorder = New-Object System.Windows.Controls.Border
    $rootBorder.CornerRadius    = New-Object System.Windows.CornerRadius(14)
    $rootBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $rootBorder.Background      = Get-Topo3DSolidBrush -Hex $pal.PanelBgHex
    $rootBorder.BorderBrush     = Get-Topo3DSolidBrush -Hex $pal.BorderHex
    $rootBorder.Padding         = New-Object System.Windows.Thickness(12)

    $outerGrid = New-Object System.Windows.Controls.Grid
    $r0 = New-Object System.Windows.Controls.RowDefinition; $r0.Height = [System.Windows.GridLength]::Auto
    $r1 = New-Object System.Windows.Controls.RowDefinition; $r1.Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $r2 = New-Object System.Windows.Controls.RowDefinition; $r2.Height = [System.Windows.GridLength]::Auto
    [void]$outerGrid.RowDefinitions.Add($r0); [void]$outerGrid.RowDefinitions.Add($r1); [void]$outerGrid.RowDefinitions.Add($r2)

    $topBar = New-Object System.Windows.Controls.DockPanel
    $topBar.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $topBar.LastChildFill = $false

    $titleLeft = New-Object System.Windows.Controls.TextBlock
    $titleLeft.Text = "Architecture PC 3D • Carte Mère / OS + 5 sous-systèmes"
    $titleLeft.FontSize = 12; $titleLeft.FontWeight = "SemiBold"; $titleLeft.VerticalAlignment = "Center"
    $titleLeft.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMainHex
    [System.Windows.Controls.DockPanel]::SetDock($titleLeft, [System.Windows.Controls.Dock]::Left)

    $ctrlPanel = New-Object System.Windows.Controls.WrapPanel
    [System.Windows.Controls.DockPanel]::SetDock($ctrlPanel, [System.Windows.Controls.Dock]::Right)
    [void]$topBar.Children.Add($titleLeft); [void]$topBar.Children.Add($ctrlPanel)
    [System.Windows.Controls.Grid]::SetRow($topBar, 0); [void]$outerGrid.Children.Add($topBar)

    $mkSmallBtn = {
        param([string]$Txt)
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $Txt; $b.FontSize = 11; $b.FontWeight = "SemiBold"; $b.Cursor = "Hand"
        $b.MinHeight = 26
        $b.HorizontalContentAlignment = "Center"
        $b.VerticalContentAlignment   = "Center"
        $b.Padding = New-Object System.Windows.Thickness(10, 4, 10, 4)
        $b.Margin  = New-Object System.Windows.Thickness(0, 0, 6, 4)
        $b.Background = Get-Topo3DSolidBrush -Hex $pal.ChipBgHex -Theme $Theme
        $b.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMainHex -Theme $Theme
        $b.BorderBrush = Get-Topo3DSolidBrush -Hex $pal.BorderHex -Theme $Theme
        $b.BorderThickness = New-Object System.Windows.Thickness(1)
        return $b
    }

    $btnLabels = & $mkSmallBtn "Étiquettes : Toutes"
    $btnProj   = & $mkSmallBtn "Projection : $ProjectionMode"
    $btnReset  = & $mkSmallBtn "Recentrer"
    [void]$ctrlPanel.Children.Add($btnLabels)
    [void]$ctrlPanel.Children.Add($btnProj)
    [void]$ctrlPanel.Children.Add($btnReset)
    $btnExpand = $null
    if (-not $HideExpandButton) {
        $btnExpand = & $mkSmallBtn "Agrandir"
        [void]$ctrlPanel.Children.Add($btnExpand)
    }

    $canvasBorder = New-Object System.Windows.Controls.Border
    $canvasBorder.CornerRadius    = New-Object System.Windows.CornerRadius(10)
    $canvasBorder.BorderThickness = New-Object System.Windows.Thickness(1)
    $canvasBorder.BorderBrush     = Get-Topo3DSolidBrush -Hex $pal.BorderHex
    $canvasBorder.ClipToBounds    = $true
    if (-not [double]::IsNaN($Height)) { $canvasBorder.Height = $Height }

    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.ClipToBounds = $true
    $canvas.Cursor       = "Hand"
    $canvas.Background   = Get-Topo3DSolidBrush -Hex $pal.BgHex
    $canvasBorder.Child  = $canvas
    [System.Windows.Controls.Grid]::SetRow($canvasBorder, 1); [void]$outerGrid.Children.Add($canvasBorder)

    $footerGrid = New-Object System.Windows.Controls.Grid; $footerGrid.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $fc0 = New-Object System.Windows.Controls.ColumnDefinition; $fc0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $fc1 = New-Object System.Windows.Controls.ColumnDefinition; $fc1.Width = [System.Windows.GridLength]::Auto
    [void]$footerGrid.ColumnDefinitions.Add($fc0); [void]$footerGrid.ColumnDefinitions.Add($fc1)

    $legendPanel = New-Object System.Windows.Controls.WrapPanel
    foreach ($lg in @(
        @{ Hex = $pal.InfraHex;    Lbl = "Carte Mère/OS" },
        @{ Hex = $pal.HealthyHex;  Lbl = "Sain" },
        @{ Hex = $pal.WarningHex;  Lbl = "Alerte" },
        @{ Hex = $pal.CriticalHex; Lbl = "Critique" }
    )) {
        $spLg = New-Object System.Windows.Controls.StackPanel; $spLg.Orientation = "Horizontal"; $spLg.Margin = New-Object System.Windows.Thickness(0, 0, 12, 0)
        $dot  = New-Object System.Windows.Shapes.Ellipse; $dot.Width = 8; $dot.Height = 8; $dot.Margin = New-Object System.Windows.Thickness(0, 0, 5, 0); $dot.VerticalAlignment = "Center"; $dot.Fill = Get-Topo3DSolidBrush -Hex $lg.Hex
        $tx   = New-Object System.Windows.Controls.TextBlock; $tx.Text = $lg.Lbl; $tx.FontSize = 10.5; $tx.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMutedHex
        [void]$spLg.Children.Add($dot); [void]$spLg.Children.Add($tx)
        [void]$legendPanel.Children.Add($spLg)
    }
    [System.Windows.Controls.Grid]::SetColumn($legendPanel, 0); [void]$footerGrid.Children.Add($legendPanel)

    $helpTxt = New-Object System.Windows.Controls.TextBlock
    $helpTxt.Text = "Glisser: 360° • Molette: zoom • Double-clic: centrer"
    $helpTxt.FontSize = 10.5; $helpTxt.Foreground = Get-Topo3DSolidBrush -Hex $pal.TextMutedHex; $helpTxt.VerticalAlignment = "Center"
    [System.Windows.Controls.Grid]::SetColumn($helpTxt, 1); [void]$footerGrid.Children.Add($helpTxt)
    [System.Windows.Controls.Grid]::SetRow($footerGrid, 2); [void]$outerGrid.Children.Add($footerGrid)

    $rootBorder.Child = $outerGrid

    $state = [PSCustomObject]@{
        SceneKind       = "PcArch"
        RootBorder      = $rootBorder
        CanvasBorder    = $canvasBorder
        Canvas          = $canvas
        TitleLabel      = $titleLeft
        HelpLabel       = $helpTxt
        LabelButton     = $btnLabels
        ProjButton      = $btnProj
        ResetButton     = $btnReset
        ExpandButton    = $btnExpand
        Theme           = $Theme
        ProjectionMode  = $ProjectionMode
        LabelMode       = "Toutes"
        ActiveFilter    = "Tout"
        YawDeg          = 28.0
        PitchDeg        = 48.0
        Zoom            = 1.0
        IsDragging      = $false
        DidDrag         = $false
        DragStart       = $null
        LastClickUtc    = [DateTime]::MinValue
        SelectedNodeId  = ""
        HoveredNodeId   = ""
        Model           = $null
        ProjectedNodes  = (New-Object System.Collections.Generic.List[object])
        AnimatedPackets = (New-Object System.Collections.Generic.List[object])
        AnimTick        = 0
        AnimTimer       = $null
        OnNodeSelected  = $OnNodeSelected
    }
    $canvas.Tag = $state

    $hitTestPc = {
        param($st, $pt)
        for ($i = ($st.ProjectedNodes.Count - 1); $i -ge 0; $i--) {
            $pn = $st.ProjectedNodes[$i]
            if ($pt.X -ge ($pn.MinX - 4) -and $pt.X -le ($pn.MaxX + 4) -and $pt.Y -ge ($pn.MinY - 4) -and $pt.Y -le ($pn.MaxY + 4)) {
                return $pn.Node
            }
        }
        return $null
    }

    $canvas.Add_SizeChanged({
        param($s, $e)
        if ($s.Tag) { Invoke-PcArch3DRenderScene -State $s.Tag }
    })

    $canvas.Add_MouseLeftButtonDown({
        param($s, $e)
        $st = $s.Tag; if ($null -eq $st) { return }
        $now = [DateTime]::UtcNow
        if (($now - $st.LastClickUtc).TotalMilliseconds -lt 320) {
            $st.YawDeg = 28.0; $st.PitchDeg = 48.0; $st.Zoom = 1.0; $st.LastClickUtc = [DateTime]::MinValue
            Invoke-PcArch3DRenderScene -State $st
            return
        }
        $st.LastClickUtc = $now
        $st.IsDragging   = $true
        $st.DidDrag      = $false
        $st.DragStart    = $e.GetPosition($s)
        [void]$s.CaptureMouse()
    })

    $canvas.Add_MouseMove({
        param($s, $e)
        $st = $s.Tag; if ($null -eq $st) { return }
        $pos = $e.GetPosition($s)
        if ($st.IsDragging -and $null -ne $st.DragStart) {
            $dx = $pos.X - $st.DragStart.X
            $dy = $pos.Y - $st.DragStart.Y
            if ([Math]::Abs($dx) -gt 2.0 -or [Math]::Abs($dy) -gt 2.0) { $st.DidDrag = $true }
            $st.YawDeg   = ($st.YawDeg + ($dx * 0.45)) % 360.0
            $st.PitchDeg = [Math]::Max(18.0, [Math]::Min(78.0, ($st.PitchDeg + ($dy * 0.35))))
            $st.DragStart = $pos
            Invoke-PcArch3DRenderScene -State $st
            return
        }
        $hit = & $hitTestPc $st $pos
        $newHov = if ($hit) { [string]$hit.Id } else { "" }
        if ($newHov -ne $st.HoveredNodeId) {
            $st.HoveredNodeId = $newHov
            Invoke-PcArch3DRenderScene -State $st
        }
    })

    $canvas.Add_MouseLeftButtonUp({
        param($s, $e)
        $st = $s.Tag; if ($null -eq $st) { return }
        $wasDrag = $st.DidDrag
        $st.IsDragging = $false
        $st.DidDrag    = $false
        try { $s.ReleaseMouseCapture() } catch {}
        if (-not $wasDrag) {
            $hit = & $hitTestPc $st ($e.GetPosition($s))
            $st.SelectedNodeId = if ($hit) { [string]$hit.Id } else { "" }
            Invoke-PcArch3DRenderScene -State $st
            if ($st.OnNodeSelected) {
                try { & $st.OnNodeSelected $hit } catch {}
            }
        }
    })

    $canvas.Add_MouseLeave({
        param($s, $e)
        $st = $s.Tag
        if ($st -and (-not $st.IsDragging) -and (-not [string]::IsNullOrWhiteSpace($st.HoveredNodeId))) {
            $st.HoveredNodeId = ""
            Invoke-PcArch3DRenderScene -State $st
        }
    })

    $canvas.Add_MouseWheel({
        param($s, $e)
        $st = $s.Tag; if ($null -eq $st) { return }
        $step = if ($e.Delta -gt 0) { 1.12 } else { 0.89 }
        $st.Zoom = [Math]::Max(0.45, [Math]::Min(2.4, ($st.Zoom * $step)))
        Invoke-PcArch3DRenderScene -State $st
        $e.Handled = $true
    })

    $btnLabels.Tag = $state
    $btnLabels.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.LabelMode = if ($st.LabelMode -eq "Toutes") { "Auto" } else { "Toutes" }
        $s.Content = "Étiquettes : $($st.LabelMode)"
        Invoke-PcArch3DRenderScene -State $st
    })
    $btnProj.Tag = $state
    $btnProj.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.ProjectionMode = if ($st.ProjectionMode -eq "Perspective") { "Isometrique" } else { "Perspective" }
        $s.Content = "Projection : $($st.ProjectionMode)"
        Invoke-PcArch3DRenderScene -State $st
    })
    $btnReset.Tag = $state
    $btnReset.Add_Click({
        param($s, $e)
        $st = $s.Tag
        $st.YawDeg = 28.0; $st.PitchDeg = 48.0; $st.Zoom = 1.0
        Invoke-PcArch3DRenderScene -State $st
    })
    if ($btnExpand) {
        $btnExpand.Tag = $state
        $btnExpand.Add_Click({ param($s, $e) $null = Show-DiagTramePcArch3DExpandedWindow -SourceState $s.Tag })
    }

    # Animation legere des paquets sur les bus internes (55ms)
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(55)
    $timer.Tag = $state
    $timer.Add_Tick({
        param($s, $e)
        $st = $s.Tag
        if ($null -eq $st -or $st.IsDragging -or $st.AnimatedPackets.Count -eq 0) { return }
        if ($st.Canvas.Visibility -ne "Visible" -or (-not $st.Canvas.IsVisible)) { return }
        $st.AnimTick = ($st.AnimTick + 1) % 10000
        foreach ($pk in $st.AnimatedPackets) {
            $t = (($st.AnimTick * 0.032) + $pk.Phase) % 1.0
            $x = $pk.X1 + (($pk.X2 - $pk.X1) * $t)
            $y = $pk.Y1 + (($pk.Y2 - $pk.Y1) * $t)
            [System.Windows.Controls.Canvas]::SetLeft($pk.Dot, $x - ($pk.Dot.Width / 2.0))
            [System.Windows.Controls.Canvas]::SetTop($pk.Dot,  $y - ($pk.Dot.Height / 2.0))
        }
    })
    $state.AnimTimer = $timer
    $timer.Start()

    $controller = [PSCustomObject]@{
        Control = $rootBorder
        Canvas  = $canvas
        State   = $state
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "Refresh" -Value {
        Invoke-PcArch3DRenderScene -State $this.State
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "StopAnimation" -Value {
        if ($this.State.AnimTimer) { try { $this.State.AnimTimer.Stop() } catch {} }
    }
    $controller | Add-Member -MemberType ScriptMethod -Name "SetTheme" -Value {
        param([ValidateSet("Dark", "Light")][string]$NewTheme)
        $this.State.Theme = $NewTheme
        $p = Get-Topo3DPalette -Theme $NewTheme
        $this.State.RootBorder.Background   = Get-Topo3DSolidBrush -Hex $p.PanelBgHex
        $this.State.RootBorder.BorderBrush  = Get-Topo3DSolidBrush -Hex $p.BorderHex
        $this.State.CanvasBorder.BorderBrush = Get-Topo3DSolidBrush -Hex $p.BorderHex
        if ($this.State.TitleLabel) { $this.State.TitleLabel.Foreground = Get-Topo3DSolidBrush -Hex $p.TextMainHex }
        if ($this.State.HelpLabel)  { $this.State.HelpLabel.Foreground  = Get-Topo3DSolidBrush -Hex $p.TextMutedHex }
        foreach ($btn in @($this.State.LabelButton, $this.State.ProjButton, $this.State.ResetButton, $this.State.ExpandButton)) {
            if ($btn) {
                $btn.Background  = Get-Topo3DSolidBrush -Hex $p.ChipBgHex
                $btn.Foreground  = Get-Topo3DSolidBrush -Hex $p.TextMainHex
                $btn.BorderBrush = Get-Topo3DSolidBrush -Hex $p.BorderHex
            }
        }
        Invoke-PcArch3DRenderScene -State $this.State
    }

    Invoke-PcArch3DRenderScene -State $state
    return $controller
}

function Update-DiagTramePcArch3DData {
    param(
        [Parameter(Mandatory = $true)]$Controller,
        $DiagnosticData = $null,
        $IntegrityData  = $null,
        $AuditData      = $null,
        [switch]$SkipLiveProbe
    )
    if ($null -eq $Controller -or (-not $Controller.PSObject.Properties["State"])) {
        throw "Update-DiagTramePcArch3DData : controleur PcArch3D invalide."
    }
    $model = ConvertTo-DiagTramePcArch3DModel -DiagnosticData $DiagnosticData -IntegrityData $IntegrityData -AuditData $AuditData -SkipLiveProbe:$SkipLiveProbe
    $Controller.State.Model          = $model
    $Controller.State.SelectedNodeId = ""
    $Controller.State.HoveredNodeId  = ""
    Invoke-PcArch3DRenderScene -State $Controller.State
    return $model
}
