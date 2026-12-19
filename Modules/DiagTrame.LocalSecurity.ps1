# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Securite Locale (DiagTrame.LocalSecurity.ps1)
# ==============================================================================
# Audit rapide, LECTURE SEULE, de la configuration sensible du poste local :
#   - SMB : SMBv1 + signature SMB      - Administrateurs locaux + compte Invite
#   - RDP : etat + NLA (+ profil reseau Public)
#
# Retour structure par controle : Id, Name, Status, Severity, Detail, Recommendation, RequiresAdmin
#   Status   : Conforme | NonConforme | Inconnu | NecessiteAdmin
#   Severity : CRITIQUE | ALERTE | INFO | OK
# Les constats (Findings) reprennent les codes de DiagTrame.Audit.ps1 (SMB1_ACTIVE, ...) afin
# d'etre compatibles avec les snapshots clients (DiagTrame.Clients.ps1).
#
# NB : la sonde embarquee de DiagTrame.Audit.ps1 reste autonome car elle est serialisee vers des
# postes distants (Invoke-Command) ; ce module est la reference pour le poste LOCAL.
# ==============================================================================

function Get-DiagTrameLsIsAdmin {
    if (Test-Path "Function:\Test-DiagTrameIsAdmin") { return [bool](Test-DiagTrameIsAdmin) }
    try {
        $pr = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function New-DiagTrameLsCheck {
    param(
        [string]$Id, [string]$Name, [string]$Status, [string]$Severity,
        [string]$Detail, [string]$Recommendation, [bool]$RequiresAdmin = $false,
        [string]$Code = "", [string]$Category = "Securite"
    )
    return [PSCustomObject]@{
        Id = $Id; Name = $Name; Status = $Status; Severity = $Severity
        Detail = $Detail; Recommendation = $Recommendation; RequiresAdmin = $RequiresAdmin
        Code = $Code; Category = $Category
    }
}

# ------------------------------------------------------------------------------
# SMB : SMBv1 + signature
# ------------------------------------------------------------------------------
function Get-DiagTrameSmbStatus {
    $isAdmin = Get-DiagTrameLsIsAdmin
    $smb1Server = $null; $smb1Reg = $null; $smb1Drv = "Absent"
    $signReq = $null; $cliSignReq = $null
    $needAdminHint = $false

    try {
        $cfg = Get-SmbServerConfiguration -ErrorAction Stop
        $smb1Server = [bool]$cfg.EnableSMB1Protocol
        $signReq    = [bool]$cfg.RequireSecuritySignature
    } catch { $needAdminHint = $true }
    try {
        $cli = Get-SmbClientConfiguration -ErrorAction Stop
        $cliSignReq = [bool]$cli.RequireSecuritySignature
    } catch { $needAdminHint = $true }
    # Secours registre (lisible sans elevation)
    try {
        $p = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters" -ErrorAction Stop
        if ($null -ne $p.PSObject.Properties["SMB1"] -and $null -ne $p.SMB1) { $smb1Reg = [int]$p.SMB1 }
        if ($null -eq $signReq -and $null -ne $p.PSObject.Properties["RequireSecuritySignature"]) { $signReq = ([int]$p.RequireSecuritySignature -eq 1) }
    } catch { $null = $_ }
    try {
        $pc = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters" -ErrorAction Stop
        if ($null -eq $cliSignReq -and $null -ne $pc.PSObject.Properties["RequireSecuritySignature"]) { $cliSignReq = ([int]$pc.RequireSecuritySignature -eq 1) }
    } catch { $null = $_ }
    try {
        $svc = Get-Service -Name "mrxsmb10" -ErrorAction SilentlyContinue
        if ($svc) { $smb1Drv = "$($svc.Status)/$($svc.StartType)" }
    } catch { $null = $_ }

    $checks = New-Object System.Collections.Generic.List[object]

    $smb1Known  = ($null -ne $smb1Server) -or ($null -ne $smb1Reg) -or ($smb1Drv -ne "Absent")
    $smb1Active = (($smb1Server -eq $true) -or ($smb1Reg -eq 1) -or ($smb1Drv -match '^Running'))
    $d1 = "Serveur=$smb1Server, Registre=$smb1Reg, Pilote=$smb1Drv"
    if ($smb1Active) {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMB1" -Name "Protocole SMBv1" -Status "NonConforme" -Severity "CRITIQUE" -Detail $d1 `
            -Recommendation "Desactiver SMBv1 : Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol (admin) puis redemarrer." `
            -RequiresAdmin $false -Code "SMB1_ACTIVE" -Category "Reseau"))
    } elseif (-not $smb1Known -and -not $isAdmin) {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMB1" -Name "Protocole SMBv1" -Status "NecessiteAdmin" -Severity "INFO" `
            -Detail "Etat non lisible en mode Standard." -Recommendation "Relancer DiagTrame en Admin pour verifier SMBv1." -RequiresAdmin $true -Category "Reseau"))
    } else {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMB1" -Name "Protocole SMBv1" -Status "Conforme" -Severity "OK" -Detail $d1 `
            -Recommendation "Aucune action." -Category "Reseau"))
    }

    $d2 = "Serveur exige=$signReq, Client exige=$cliSignReq"
    if ($null -eq $signReq -and $null -eq $cliSignReq) {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMBSIGN" -Name "Signature SMB" -Status $(if ($isAdmin) { "Inconnu" } else { "NecessiteAdmin" }) -Severity "INFO" `
            -Detail "Configuration non lisible." -Recommendation "Relancer en Admin pour lire la signature SMB." -RequiresAdmin (-not $isAdmin) -Category "Reseau"))
    } elseif (($signReq -eq $true) -and ($cliSignReq -eq $true)) {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMBSIGN" -Name "Signature SMB" -Status "Conforme" -Severity "OK" -Detail $d2 -Recommendation "Aucune action." -Category "Reseau"))
    } else {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-SMBSIGN" -Name "Signature SMB" -Status "NonConforme" -Severity "ALERTE" -Detail $d2 `
            -Recommendation "Exiger la signature : Set-SmbServerConfiguration -RequireSecuritySignature `$true (et cote client)." `
            -Code "SMB_SIGNING_NOT_REQUIRED" -Category "Reseau"))
    }
    return $checks.ToArray()
}

# ------------------------------------------------------------------------------
# Administrateurs locaux + compte Invite
# ------------------------------------------------------------------------------
function Get-DiagTrameLocalAdminStatus {
    $stdRegex = '(?i)^(Administrator|Administrateur|Domain Admins|Admins du domaine|Enterprise Admins|Administrateurs de l''entreprise|SYSTEM)$'
    $groupName = "Administrators"
    try {
        $sid = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
        $groupName = (($sid.Translate([System.Security.Principal.NTAccount]).Value) -split '\\')[-1]
    } catch { $null = $_ }

    $members = New-Object System.Collections.Generic.List[string]
    $unexpected = New-Object System.Collections.Generic.List[string]
    $ok = $false
    try {
        foreach ($m in @(Get-LocalGroupMember -Name $groupName -ErrorAction Stop)) {
            $raw = [string]$m.Name
            $short = ($raw -split '\\')[-1]
            $sidStr = if ($m.SID) { [string]$m.SID.Value } else { "" }
            $lbl = if ($m.PrincipalSource) { "$raw [$($m.PrincipalSource)]" } else { $raw }
            $members.Add($lbl)
            if (-not (($sidStr -match '-(500|512|519)$') -or ($short -match $stdRegex))) { $unexpected.Add($lbl) }
        }
        $ok = $true
    } catch { $null = $_ }
    if (-not $ok) {
        try {
            $grp = [ADSI]"WinNT://./$groupName,group"
            foreach ($ma in @($grp.Invoke("Members"))) {
                $path = ""
                try { $path = [string]$ma.GetType().InvokeMember("AdsPath", 'GetProperty', $null, $ma, $null) } catch { $null = $_ }
                if ($path -match 'WinNT://([^/]+)/([^/]+)$') {
                    $lbl = "$($Matches[1])\$($Matches[2])"
                    $members.Add($lbl)
                    if (($Matches[2]) -notmatch $stdRegex) { $unexpected.Add($lbl) }
                }
            }
            $ok = $true
        } catch { $null = $_ }
    }

    $checks = New-Object System.Collections.Generic.List[object]
    if (-not $ok) {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-ADMINS" -Name "Administrateurs locaux" -Status "Inconnu" -Severity "INFO" `
            -Detail "Membres du groupe Administrateurs non lisibles." -Recommendation "Verifier manuellement : net localgroup Administrateurs" -Category "Identite"))
    } else {
        $partOfDomain = $false
        try { $partOfDomain = [bool](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch { $null = $_ }
        $excess = (($members.Count -gt 3) -or ((-not $partOfDomain) -and ($members.Count -gt 2)))
        $detail = "$($members.Count) membre(s) : " + ($members -join "; ")
        if ($unexpected.Count -gt 0) {
            $checks.Add((New-DiagTrameLsCheck -Id "LS-ADMINS" -Name "Administrateurs locaux" -Status "NonConforme" -Severity "ALERTE" `
                -Detail ("Hors standard : " + ($unexpected -join "; ")) `
                -Recommendation "Retirer les comptes non necessaires du groupe Administrateurs (moindre privilege)." -Code "LOCAL_ADMINS_UNEXPECTED" -Category "Identite"))
        } elseif ($excess) {
            $checks.Add((New-DiagTrameLsCheck -Id "LS-ADMINS" -Name "Administrateurs locaux" -Status "NonConforme" -Severity "ALERTE" -Detail $detail `
                -Recommendation "Reduire le nombre d'administrateurs locaux au strict necessaire." -Code "LOCAL_ADMINS_EXCESS" -Category "Identite"))
        } else {
            $checks.Add((New-DiagTrameLsCheck -Id "LS-ADMINS" -Name "Administrateurs locaux" -Status "Conforme" -Severity "OK" -Detail $detail -Recommendation "Aucune action." -Category "Identite"))
        }
    }

    # Compte Invite (RID 501)
    try {
        $g = Get-LocalUser -ErrorAction Stop | Where-Object { $_.SID -and $_.SID.Value -like '*-501' } | Select-Object -First 1
        if ($g -and $g.Enabled) {
            $checks.Add((New-DiagTrameLsCheck -Id "LS-GUEST" -Name "Compte Invite" -Status "NonConforme" -Severity "CRITIQUE" -Detail "Le compte '$($g.Name)' est active." `
                -Recommendation "Desactiver : Disable-LocalUser -Name '$($g.Name)'" -Code "GUEST_ACCOUNT_ENABLED" -Category "Identite"))
        } elseif ($g) {
            $checks.Add((New-DiagTrameLsCheck -Id "LS-GUEST" -Name "Compte Invite" -Status "Conforme" -Severity "OK" -Detail "Desactive." -Recommendation "Aucune action." -Category "Identite"))
        }
    } catch {
        $checks.Add((New-DiagTrameLsCheck -Id "LS-GUEST" -Name "Compte Invite" -Status "Inconnu" -Severity "INFO" -Detail "Etat non lisible." -Recommendation "Verifier : Get-LocalUser" -Category "Identite"))
    }
    return $checks.ToArray()
}

# ------------------------------------------------------------------------------
# RDP / NLA
# ------------------------------------------------------------------------------
function Get-DiagTrameRdpNlaStatus {
    $enabled = $null; $nla = $null; $port = 3389
    try {
        $ts = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server" -Name "fDenyTSConnections" -ErrorAction Stop
        $enabled = ([int]$ts.fDenyTSConnections -eq 0)
    } catch { $null = $_ }
    try {
        $rt = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -ErrorAction Stop
        if ($null -ne $rt.UserAuthentication) { $nla = ([int]$rt.UserAuthentication -eq 1) }
        if ($null -ne $rt.PortNumber) { $port = [int]$rt.PortNumber }
    } catch { $null = $_ }
    $public = $false
    try { $public = [bool](@(Get-NetConnectionProfile -ErrorAction Stop | Where-Object { [string]$_.NetworkCategory -ieq "Public" }).Count -gt 0) } catch { $null = $_ }
    $partOfDomain = $false
    try { $partOfDomain = [bool](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch { $null = $_ }

    $detail = "RDP active=$enabled, NLA=$nla, Port=$port, ProfilPublic=$public"
    if ($null -eq $enabled) {
        return @(New-DiagTrameLsCheck -Id "LS-RDP" -Name "Bureau a distance / NLA" -Status "Inconnu" -Severity "INFO" -Detail "Etat RDP non lisible." `
            -Recommendation "Verifier : Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'" -Category "AccesDistant")
    }
    if (-not $enabled) {
        return @(New-DiagTrameLsCheck -Id "LS-RDP" -Name "Bureau a distance / NLA" -Status "Conforme" -Severity "OK" -Detail "RDP desactive." -Recommendation "Aucune action." -Category "AccesDistant")
    }
    if (($nla -eq $false) -or $public) {
        return @(New-DiagTrameLsCheck -Id "LS-RDP" -Name "Bureau a distance / NLA" -Status "NonConforme" -Severity "CRITIQUE" -Detail $detail `
            -Recommendation "Activer NLA (Proprietes systeme > Utilisation a distance) et ne pas exposer RDP sur un profil Public." -Code "RDP_EXPOSED_NO_NLA" -Category "AccesDistant")
    }
    if (-not $partOfDomain) {
        return @(New-DiagTrameLsCheck -Id "LS-RDP" -Name "Bureau a distance / NLA" -Status "NonConforme" -Severity "ALERTE" -Detail $detail `
            -Recommendation "RDP actif sur poste Workgroup : restreindre par pare-feu (IP/VPN) ou desactiver si inutile." -Code "RDP_EXPOSED_WG" -Category "AccesDistant")
    }
    return @(New-DiagTrameLsCheck -Id "LS-RDP" -Name "Bureau a distance / NLA" -Status "Conforme" -Severity "INFO" -Detail $detail -Recommendation "RDP actif avec NLA : verifier la necessite metier." -Category "AccesDistant")
}

# ------------------------------------------------------------------------------
# Agregation
# ------------------------------------------------------------------------------
function Invoke-DiagTrameLocalSecurityAudit {
    $isAdmin = Get-DiagTrameLsIsAdmin
    $all = New-Object System.Collections.Generic.List[object]
    foreach ($probe in @("Get-DiagTrameSmbStatus", "Get-DiagTrameLocalAdminStatus", "Get-DiagTrameRdpNlaStatus")) {
        try { foreach ($c in @(& $probe)) { $all.Add($c) } }
        catch {
            $all.Add((New-DiagTrameLsCheck -Id "LS-ERR" -Name $probe -Status "Inconnu" -Severity "INFO" -Detail $_.Exception.Message -Recommendation "Relancer le controle."))
        }
    }
    $checks = $all.ToArray()
    $nc = @($checks | Where-Object { $_.Status -eq "NonConforme" })
    $findings = @($nc | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Code) } | ForEach-Object {
        [PSCustomObject]@{ Code = $_.Code; Severity = $_.Severity; Category = $_.Category; Title = $_.Name; Detail = $_.Detail; Recommendation = $_.Recommendation; WorkgroupSpecific = $false }
    })
    $crit = @($nc | Where-Object { $_.Severity -eq "CRITIQUE" }).Count
    $warn = @($nc | Where-Object { $_.Severity -eq "ALERTE" }).Count
    $needAdmin = @($checks | Where-Object { $_.Status -eq "NecessiteAdmin" }).Count
    $mode = if ($isAdmin) { "Admin" } else { "Standard" }
    $summary = "Securite locale ($mode) : $($checks.Count) controle(s), $crit critique(s), $warn alerte(s)"
    if ($needAdmin -gt 0) { $summary += ", $needAdmin controle(s) necessitant les droits Admin" }
    return [PSCustomObject]@{
        Computer = $env:COMPUTERNAME; Mode = $mode; IsAdmin = $isAdmin
        Timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Checks = $checks; Findings = $findings
        CriticalCount = $crit; WarningCount = $warn; NeedsAdminCount = $needAdmin
        Summary = $summary
    }
}
