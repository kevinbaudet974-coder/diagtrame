# ==============================================================================
# DIAGTRAME ENTERPRISE — Module Audit Active Directory Furtif & Tier 0 (v9.8)
# Fichier : _Sources\Modules\DiagTrame.AdAudit.ps1
# Architecture : .NET ADSI pur ([adsisearcher]), 0 RSAT, 0 dependance WPF,
#                compatible mode Standard (asInvoker), requetes ciblees/paginees
#                (PageSize = 200) + Mini-graphe ACL Tier 0 en memoire legere.
# ==============================================================================

# ------------------------------------------------------------------------------
# 1. DETECTION RAPIDE DE L'ENVIRONNEMENT AD VS WORKGROUP (< 1 SECONDE)
# ------------------------------------------------------------------------------
function Get-DiagTrameAdEnvironmentStatus {
    [CmdletBinding()]
    param(
        [switch]$SkipRootDse
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $partOfDomain = $false
    $domainOrWg   = [string]$env:USERDOMAIN
    $workgroup    = ""
    $domainRole   = 0
    $computerName = [string]$env:COMPUTERNAME

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop | Select-Object -First 1
        if ($null -ne $cs) {
            $partOfDomain = [bool]$cs.PartOfDomain
            if (-not [string]::IsNullOrWhiteSpace($cs.Name))      { $computerName = [string]$cs.Name }
            if (-not [string]::IsNullOrWhiteSpace($cs.Domain))    { $domainOrWg   = [string]$cs.Domain }
            if (-not [string]::IsNullOrWhiteSpace($cs.Workgroup)) { $workgroup    = [string]$cs.Workgroup }
            if ($null -ne $cs.DomainRole)                         { $domainRole   = [int]$cs.DomainRole }
        }
    } catch {
        # Repli leger sans timeout si CIM est indisponible
        try {
            $ipDomain = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().DomainName
            if (-not [string]::IsNullOrWhiteSpace($ipDomain)) {
                $partOfDomain = $true
                $domainOrWg   = [string]$ipDomain
            }
        } catch {
            $partOfDomain = $false
        }
    }

    if (-not $partOfDomain) {
        if (-not [string]::IsNullOrWhiteSpace($workgroup)) { $domainOrWg = $workgroup }
        $sw.Stop()
        return [PSCustomObject]@{
            InDomain            = $false
            IsWorkgroup         = $true
            DcReachable         = $false
            Mode                = "Workgroup"
            ModeLabel           = "Hors-domaine (Workgroup)"
            ComputerName        = $computerName
            DomainName          = $domainOrWg
            DomainRole          = $domainRole
            DomainDn            = ""
            ConfigurationDn     = ""
            RootDomainDn        = ""
            DomainController    = ""
            DomainFunctionality = -1
            ForestFunctionality = -1
            DomainSid           = ""
            DetectDurationMs    = [int]$sw.ElapsedMilliseconds
            Error               = ""
            Summary             = "Poste hors-domaine ($domainOrWg) détecté en $([int]$sw.ElapsedMilliseconds) ms — Mode Simulation ou Import JSON disponible."
        }
    }

    $dcReachable  = $false
    $domainDn     = ""
    $configDn     = ""
    $rootDomDn    = ""
    $dcHostName   = ""
    $domFunc      = -1
    $forFunc      = -1
    $domainSid    = ""
    $probeErr     = ""

    if (-not $SkipRootDse) {
        $rootDse = $null
        $domEntry = $null
        try {
            Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue
            $rootDse = New-Object System.DirectoryServices.DirectoryEntry("LDAP://RootDSE")
            $rootDse.RefreshCache(@("defaultNamingContext", "configurationNamingContext", "rootDomainNamingContext", "dnsHostName", "domainFunctionality", "forestFunctionality"))
            if ($rootDse.Properties["defaultNamingContext"] -and $rootDse.Properties["defaultNamingContext"].Count -gt 0) {
                $domainDn    = [string]$rootDse.Properties["defaultNamingContext"][0]
                $dcReachable = $true
            }
            if ($rootDse.Properties["configurationNamingContext"] -and $rootDse.Properties["configurationNamingContext"].Count -gt 0) {
                $configDn = [string]$rootDse.Properties["configurationNamingContext"][0]
            }
            if ($rootDse.Properties["rootDomainNamingContext"] -and $rootDse.Properties["rootDomainNamingContext"].Count -gt 0) {
                $rootDomDn = [string]$rootDse.Properties["rootDomainNamingContext"][0]
            }
            if ($rootDse.Properties["dnsHostName"] -and $rootDse.Properties["dnsHostName"].Count -gt 0) {
                $dcHostName = [string]$rootDse.Properties["dnsHostName"][0]
            }
            if ($rootDse.Properties["domainFunctionality"] -and $rootDse.Properties["domainFunctionality"].Count -gt 0) {
                $domFunc = [int]$rootDse.Properties["domainFunctionality"][0]
            }
            if ($rootDse.Properties["forestFunctionality"] -and $rootDse.Properties["forestFunctionality"].Count -gt 0) {
                $forFunc = [int]$rootDse.Properties["forestFunctionality"][0]
            }
            if ($dcReachable -and (-not [string]::IsNullOrWhiteSpace($domainDn))) {
                $domEntry = New-Object System.DirectoryServices.DirectoryEntry("LDAP://$domainDn")
                $domEntry.RefreshCache(@("objectSid"))
                if ($domEntry.Properties["objectSid"] -and $domEntry.Properties["objectSid"].Count -gt 0) {
                    $sidBytes  = [byte[]]$domEntry.Properties["objectSid"][0]
                    $domainSid = (New-Object System.Security.Principal.SecurityIdentifier($sidBytes, 0)).Value
                }
            }
        } catch {
            $probeErr = $_.Exception.Message
            $dcReachable = $false
        } finally {
            if ($null -ne $domEntry) { try { $domEntry.Dispose() } catch {} }
            if ($null -ne $rootDse)  { try { $rootDse.Dispose() }  catch {} }
        }
    }

    $sw.Stop()
    $mode      = if ($dcReachable -or $SkipRootDse) { "DomainAD" } else { "DomainOffline" }
    $modeLabel = if ($mode -eq "DomainAD") { "Domaine détecté ($domainOrWg)" } else { "Domaine hors-ligne ($domainOrWg)" }
    $summary   = if ($dcReachable) {
        "Domaine AD $domainOrWg joignable via $dcHostName ($domainDn) en $([int]$sw.ElapsedMilliseconds) ms."
    } elseif ($SkipRootDse) {
        "Poste membre du domaine AD $domainOrWg (sonde RootDSE ignorée)."
    } else {
        "Poste membre du domaine $domainOrWg mais contrôleur de domaine injoignable ($probeErr)."
    }

    return [PSCustomObject]@{
        InDomain            = $true
        IsWorkgroup         = $false
        DcReachable         = $dcReachable
        Mode                = $mode
        ModeLabel           = $modeLabel
        ComputerName        = $computerName
        DomainName          = $domainOrWg
        DomainRole          = $domainRole
        DomainDn            = $domainDn
        ConfigurationDn     = $configDn
        RootDomainDn        = $rootDomDn
        DomainController    = $dcHostName
        DomainFunctionality = $domFunc
        ForestFunctionality = $forFunc
        DomainSid           = $domainSid
        DetectDurationMs    = [int]$sw.ElapsedMilliseconds
        Error               = $probeErr
        Summary             = $summary
    }
}

# ------------------------------------------------------------------------------
# 2. MOTEUR LDAP FRUGAL & PAGINE ([adsisearcher], PageSize = 200)
# ------------------------------------------------------------------------------
function Invoke-DiagTrameAdLdapQuery {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$SearchBaseDn,
        [Parameter(Mandatory = $true)][string]$LdapFilter,
        [string[]]$PropertiesToLoad = @("distinguishedname", "samaccountname"),
        [int]$PageSize = 200,
        [int]$ServerTimeLimitSeconds = 15,
        [ValidateSet("Subtree", "OneLevel", "Base")]
        [string]$SearchScope = "Subtree"
    )

    Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue
    if ($PageSize -lt 20 -or $PageSize -gt 1000) { $PageSize = 200 }

    $de       = $null
    $searcher = $null
    $resCol   = $null
    $rows     = New-Object System.Collections.Generic.List[hashtable]

    try {
        $de = New-Object System.DirectoryServices.DirectoryEntry("LDAP://$SearchBaseDn")
        $searcher = New-Object System.DirectoryServices.DirectorySearcher($de)
        $searcher.Filter          = $LdapFilter
        $searcher.PageSize        = $PageSize
        $searcher.SizeLimit       = 0
        $searcher.CacheResults    = $false
        $searcher.ServerTimeLimit = [TimeSpan]::FromSeconds($ServerTimeLimitSeconds)
        $searcher.ClientTimeout   = [TimeSpan]::FromSeconds($ServerTimeLimitSeconds + 5)
        $searcher.SearchScope     = [System.DirectoryServices.SearchScope]::$SearchScope
        $searcher.PropertiesToLoad.Clear()
        foreach ($prop in @($PropertiesToLoad)) {
            if (-not [string]::IsNullOrWhiteSpace($prop)) {
                [void]$searcher.PropertiesToLoad.Add($prop.ToLowerInvariant())
            }
        }

        $resCol = $searcher.FindAll()
        foreach ($sr in $resCol) {
            $item = @{}
            foreach ($prop in @($PropertiesToLoad)) {
                $key = $prop.ToLowerInvariant()
                if ($sr.Properties.Contains($key) -and $sr.Properties[$key].Count -gt 0) {
                    if ($sr.Properties[$key].Count -eq 1) {
                        $item[$key] = $sr.Properties[$key][0]
                    } else {
                        $vals = New-Object System.Collections.Generic.List[object]
                        foreach ($v in $sr.Properties[$key]) { $vals.Add($v) }
                        $item[$key] = $vals.ToArray()
                    }
                }
            }
            $rows.Add($item)
        }
    } finally {
        if ($null -ne $resCol)   { try { $resCol.Dispose() }   catch {} }
        if ($null -ne $searcher) { try { $searcher.Dispose() } catch {} }
        if ($null -ne $de)       { try { $de.Dispose() }       catch {} }
    }

    return ,$rows.ToArray()
}

function ConvertFrom-DiagTrameAdFileTime {
    param($RawValue)
    if ($null -eq $RawValue) { return $null }
    try {
        $ft = [int64]$RawValue
        if ($ft -le 0 -or $ft -eq [int64]::MaxValue) { return $null }
        return [DateTime]::FromFileTimeUtc($ft)
    } catch {
        return $null
    }
}

function Resolve-DiagTrameAdSidToName {
    param(
        [string]$SidString,
        [hashtable]$SidCache = @{}
    )
    if ([string]::IsNullOrWhiteSpace($SidString)) { return "SID-Inconnu" }
    if ($SidCache.ContainsKey($SidString)) { return [string]$SidCache[$SidString] }

    $resolved = $SidString
    try {
        $sidObj = New-Object System.Security.Principal.SecurityIdentifier($SidString)
        $ntAcc  = $sidObj.Translate([System.Security.Principal.NTAccount])
        if ($null -ne $ntAcc -and (-not [string]::IsNullOrWhiteSpace($ntAcc.Value))) {
            $resolved = [string]$ntAcc.Value
        }
    } catch {
        $resolved = $SidString
    }
    $SidCache[$SidString] = $resolved
    return $resolved
}

# ------------------------------------------------------------------------------
# 3. MINI-GRAPHE ACL TIER 0 EN MEMOIRE LEGERE (0 NEO4J)
# ------------------------------------------------------------------------------
function Test-DiagTrameAdTier0Whitelist {
    [CmdletBinding()]
    param(
        [string]$PrincipalName = "",
        [string]$PrincipalSid  = "",
        [string]$DomainSid     = "",
        [string]$RootDomainSid = ""
    )

    $sidNorm = ([string]$PrincipalSid).Trim().ToUpperInvariant()
    $nameNorm = ([string]$PrincipalName).Trim().ToUpperInvariant()

    # Liste stricte de SIDs legitimes Tier 0 / Systeme uniquement
    $strictSafeSids = @(
        "S-1-5-18",
        "S-1-5-10",
        "S-1-5-9",
        "S-1-3-0",
        "S-1-5-32-544"
    )
    if (-not [string]::IsNullOrWhiteSpace($sidNorm)) {
        if ($strictSafeSids -contains $sidNorm) { return $true }
        foreach ($baseSid in @($DomainSid, $RootDomainSid)) {
            if (-not [string]::IsNullOrWhiteSpace($baseSid)) {
                $bUp = $baseSid.Trim().ToUpperInvariant()
                if ($sidNorm -eq "$bUp-512" -or $sidNorm -eq "$bUp-519" -or $sidNorm -eq "$bUp-518" -or $sidNorm -eq "$bUp-516" -or $sidNorm -eq "$bUp-500") {
                    return $true
                }
            }
        }
        # Repli sur RID bien connu si DomainSid non fourni (ex: S-1-5-21-...-512 / -519 / -518 / -516)
        if ($sidNorm -match '^S-1-5-21-\d+-\d+-\d+-(512|516|518|519)$') {
            return $true
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($nameNorm)) {
        $shortName = if ($nameNorm.Contains("\")) { ($nameNorm -split '\\', 2)[1] } else { $nameNorm }
        $safeNames = @(
            "SYSTEM",
            "AUTORITE NT\SYSTEM",
            "AUTORITE NT\SYSTÈME",
            "NT AUTHORITY\SYSTEM",
            "SELF",
            "CREATOR OWNER",
            "CREATEUR PROPRIETAIRE",
            "CRÉATEUR PROPRIÉTAIRE",
            "ADMINISTRATORS",
            "ADMINISTRATEURS",
            "DOMAIN ADMINS",
            "ADMINS DU DOMAINE",
            "ENTERPRISE ADMINS",
            "ADMINISTRATEURS DE L'ENTREPRISE",
            "ADMINISTRATEURS DE L’ENTREPRISE",
            "SCHEMA ADMINS",
            "ADMINISTRATEURS DU SCHEMA",
            "ADMINISTRATEURS DU SCHÉMA",
            "DOMAIN CONTROLLERS",
            "CONTROLEURS DE DOMAINE",
            "CONTRÔLEURS DE DOMAINE",
            "ENTERPRISE DOMAIN CONTROLLERS",
            "CONTROLEURS DE DOMAINE D'ENTREPRISE",
            "CONTRÔLEURS DE DOMAINE D’ENTREPRISE"
        )
        if (($safeNames -contains $nameNorm) -or ($safeNames -contains $shortName)) {
            return $true
        }
    }

    return $false
}

function Resolve-DiagTrameAdDangerousRight {
    param(
        [string]$RawRights,
        [string]$ObjectTypeGuid = ""
    )

    $rightsText = ([string]$RawRights).Trim()
    $guidNorm   = ([string]$ObjectTypeGuid).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($rightsText)) { return $null }

    # GUIDs critiques Active Directory
    $guidForceChangePwd = "00299570-246d-11d0-a768-00aa006e0529"
    $guidMemberProp     = "bf9679c0-0de6-11d0-a285-00aa003049e2"
    $guidDsReplAll      = "1131f6ad-9c07-11d1-f79f-00c04fc2dcd2"
    $guidDsReplInFilt   = "89e95b76-444d-4c62-991a-0facbeda640c"
    $guidAll            = "00000000-0000-0000-0000-000000000000"

    if ($rightsText -match '(?i)\bGenericAll\b') {
        return [PSCustomObject]@{ Right = "GenericAll"; MitreId = "T1222.001"; Recommendation = "Révoquer immédiatement GenericAll sur l'objet Tier 0 (ANSSI AD : ségrégation stricte des droits d'administration Tier 0)." }
    }
    if ($rightsText -match '(?i)\bWriteDacl\b') {
        return [PSCustomObject]@{ Right = "WriteDacl"; MitreId = "T1222.001"; Recommendation = "Révoquer WriteDacl sur l'objet Tier 0 : ce droit permet d'auto-attribuer GenericAll ou d'ajouter un membre au groupe." }
    }
    if ($rightsText -match '(?i)\bWriteOwner\b') {
        return [PSCustomObject]@{ Right = "WriteOwner"; MitreId = "T1222.001"; Recommendation = "Révoquer WriteOwner sur l'objet Tier 0 : le propriétaire peut modifier la DACL et prendre le contrôle total." }
    }
    if ($rightsText -match '(?i)\bGenericWrite\b') {
        return [PSCustomObject]@{ Right = "GenericWrite"; MitreId = "T1098"; Recommendation = "Révoquer GenericWrite sur l'objet Tier 0 (risque de modification d'attributs sensibles, membres ou scripts de logon)." }
    }
    if ($rightsText -match '(?i)\bForceChangePassword\b') {
        return [PSCustomObject]@{ Right = "ForceChangePassword"; MitreId = "T1098"; Recommendation = "Révoquer le droit étendu User-Force-Change-Password envers tout compte ou conteneur Tier 0." }
    }
    if ($rightsText -match '(?i)\bExtendedRight\b') {
        if ($guidNorm -eq $guidForceChangePwd) {
            return [PSCustomObject]@{ Right = "ForceChangePassword"; MitreId = "T1098"; Recommendation = "Révoquer le droit étendu User-Force-Change-Password envers les objets Tier 0." }
        }
        if ($guidNorm -eq $guidDsReplAll -or $guidNorm -eq $guidDsReplInFilt) {
            return [PSCustomObject]@{ Right = "ExtendedRight(DCSync)"; MitreId = "T1003.006"; Recommendation = "Révoquer le droit de réplication annuaire (DS-Replication-Get-Changes-All) pour tout compte hors Contrôleur de Domaine." }
        }
        if ([string]::IsNullOrWhiteSpace($guidNorm) -or $guidNorm -eq $guidAll) {
            return [PSCustomObject]@{ Right = "ExtendedRight(All)"; MitreId = "T1098"; Recommendation = "Révoquer AllExtendedRights sur l'objet Tier 0 (inclut ForceChangePassword et droits étendus critiques)." }
        }
    }
    if ($rightsText -match '(?i)\bWriteProperty\b') {
        if ($guidNorm -eq $guidMemberProp) {
            return [PSCustomObject]@{ Right = "GenericWrite(WriteMember)"; MitreId = "T1098"; Recommendation = "Révoquer WriteProperty sur l'attribut member : ce droit permet d'ajouter directement un compte au groupe Tier 0." }
        }
        if ([string]::IsNullOrWhiteSpace($guidNorm) -or $guidNorm -eq $guidAll) {
            return [PSCustomObject]@{ Right = "GenericWrite(AllProperties)"; MitreId = "T1098"; Recommendation = "Révoquer WriteProperty (tous attributs) sur l'objet Tier 0." }
        }
    }

    return $null
}

function Invoke-DiagTrameAdTier0AclGraph {
    [CmdletBinding()]
    param(
        [object[]]$AclEntries = @(),
        [object[]]$GroupMemberships = @(),
        [string]$DomainSid = "",
        [string]$RootDomainSid = "",
        [string[]]$TargetsInspected = @()
    )

    $nodesMap = @{}
    $edges    = New-Object System.Collections.Generic.List[object]
    $paths    = New-Object System.Collections.Generic.List[object]
    $seenKeys = @{}

    # Index leger des membres par groupe (pour resolution 2 sauts en memoire : User -> Groupe -> Droit -> Tier 0)
    $membersByGroup = @{}
    foreach ($gm in @($GroupMemberships)) {
        if ($null -eq $gm) { continue }
        $gName = if ($gm.PSObject.Properties["Group"] -and $gm.Group) { [string]$gm.Group } else { "" }
        $mName = if ($gm.PSObject.Properties["Member"] -and $gm.Member) { [string]$gm.Member } else { "" }
        $mSid  = if ($gm.PSObject.Properties["MemberSid"] -and $gm.MemberSid) { [string]$gm.MemberSid } else { "" }
        if ([string]::IsNullOrWhiteSpace($gName) -or [string]::IsNullOrWhiteSpace($mName)) { continue }
        $gKey = $gName.Trim().ToUpperInvariant()
        if (-not $membersByGroup.ContainsKey($gKey)) {
            $membersByGroup[$gKey] = New-Object System.Collections.Generic.List[object]
        }
        $membersByGroup[$gKey].Add([PSCustomObject]@{ Name = $mName.Trim(); Sid = $mSid.Trim() })
    }

    $pathSeq = 0
    foreach ($ace in @($AclEntries)) {
        if ($null -eq $ace) { continue }

        $accessType = if ($ace.PSObject.Properties["AccessControlType"] -and $ace.AccessControlType) { [string]$ace.AccessControlType } else { "Allow" }
        if ($accessType -ine "Allow") { continue }

        $srcName    = if ($ace.PSObject.Properties["Source"] -and $ace.Source) { [string]$ace.Source } else { "" }
        $srcSid     = if ($ace.PSObject.Properties["SourceSid"] -and $ace.SourceSid) { [string]$ace.SourceSid } else { "" }
        $rawRight   = if ($ace.PSObject.Properties["Right"] -and $ace.Right) { [string]$ace.Right } else { "" }
        $objGuid    = if ($ace.PSObject.Properties["ObjectTypeGuid"] -and $ace.ObjectTypeGuid) { [string]$ace.ObjectTypeGuid } else { "" }
        $targetLbl  = if ($ace.PSObject.Properties["Target"] -and $ace.Target) { [string]$ace.Target } else { "" }
        $targetDn   = if ($ace.PSObject.Properties["TargetDn"] -and $ace.TargetDn) { [string]$ace.TargetDn } else { "" }
        $targetType = if ($ace.PSObject.Properties["TargetType"] -and $ace.TargetType) { [string]$ace.TargetType } else { "Tier0Object" }

        if ([string]::IsNullOrWhiteSpace($srcName) -and (-not [string]::IsNullOrWhiteSpace($srcSid))) {
            $srcName = $srcSid
        }
        if ([string]::IsNullOrWhiteSpace($srcName) -or [string]::IsNullOrWhiteSpace($targetLbl)) { continue }

        # Filtrage strict des principaux Tier 0 / Systeme legitimes (zero faux positif)
        if (Test-DiagTrameAdTier0Whitelist -PrincipalName $srcName -PrincipalSid $srcSid -DomainSid $DomainSid -RootDomainSid $RootDomainSid) {
            continue
        }

        $matched = Resolve-DiagTrameAdDangerousRight -RawRights $rawRight -ObjectTypeGuid $objGuid
        if ($null -eq $matched) { continue }

        $dedupKey = ("{0}|{1}|{2}" -f $srcName.Trim().ToUpperInvariant(), $matched.Right.ToUpperInvariant(), $targetLbl.Trim().ToUpperInvariant())
        if ($seenKeys.ContainsKey($dedupKey)) { continue }
        $seenKeys[$dedupKey] = $true

        $nodesMap[$srcName]   = [PSCustomObject]@{ Id = $srcName; Kind = "Principal"; Sid = $srcSid }
        $nodesMap[$targetLbl] = [PSCustomObject]@{ Id = $targetLbl; Kind = "Tier0Target"; Dn = $targetDn }

        $edges.Add([PSCustomObject]@{
            Source     = $srcName
            Right      = $matched.Right
            Target     = $targetLbl
            TargetType = $targetType
        })

        $pathSeq++
        $paths.Add([PSCustomObject]@{
            Id             = ("AD-T0-{0:D3}" -f $pathSeq)
            Source         = $srcName
            SourceSid      = $srcSid
            Right          = $matched.Right
            Target         = $targetLbl
            TargetDn       = $targetDn
            TargetType     = $targetType
            PathDisplay    = "$srcName -> $($matched.Right) -> $targetLbl"
            Hops           = 1
            IsDirect       = $true
            Severite       = "Critique"
            MitreId        = $matched.MitreId
            Recommendation = $matched.Recommendation
        })

        # Propagation legere 2 sauts (si le principal source est un groupe non-Tier0 dont on connait les membres)
        $srcKeyFull  = $srcName.Trim().ToUpperInvariant()
        $srcKeyShort = if ($srcKeyFull.Contains("\")) { ($srcKeyFull -split '\\', 2)[1] } else { $srcKeyFull }
        $memberList  = $null
        if ($membersByGroup.ContainsKey($srcKeyFull)) { $memberList = $membersByGroup[$srcKeyFull] }
        elseif ($membersByGroup.ContainsKey($srcKeyShort)) { $memberList = $membersByGroup[$srcKeyShort] }

        if ($null -ne $memberList) {
            foreach ($mem in $memberList) {
                if (Test-DiagTrameAdTier0Whitelist -PrincipalName $mem.Name -PrincipalSid $mem.Sid -DomainSid $DomainSid -RootDomainSid $RootDomainSid) {
                    continue
                }
                $hopKey = ("{0}|MEMBEROF|{1}|{2}|{3}" -f $mem.Name.ToUpperInvariant(), $srcKeyFull, $matched.Right.ToUpperInvariant(), $targetLbl.ToUpperInvariant())
                if ($seenKeys.ContainsKey($hopKey)) { continue }
                $seenKeys[$hopKey] = $true

                $nodesMap[$mem.Name] = [PSCustomObject]@{ Id = $mem.Name; Kind = "Principal"; Sid = $mem.Sid }
                $edges.Add([PSCustomObject]@{
                    Source     = $mem.Name
                    Right      = "MemberOf"
                    Target     = $srcName
                    TargetType = "Group"
                })
                $pathSeq++
                $paths.Add([PSCustomObject]@{
                    Id             = ("AD-T0-{0:D3}" -f $pathSeq)
                    Source         = $mem.Name
                    SourceSid      = $mem.Sid
                    Right          = "MemberOf($srcName) + $($matched.Right)"
                    Target         = $targetLbl
                    TargetDn       = $targetDn
                    TargetType     = $targetType
                    PathDisplay    = "$($mem.Name) -> MemberOf($srcName) -> $($matched.Right) -> $targetLbl"
                    Hops           = 2
                    IsDirect       = $false
                    Severite       = "Critique"
                    MitreId        = $matched.MitreId
                    Recommendation = "Retirer '$($mem.Name)' du groupe '$srcName' ou révoquer '$($matched.Right)' sur '$targetLbl'."
                })
            }
        }
    }

    $directCount = @($paths | Where-Object { $_.IsDirect }).Count
    return [PSCustomObject]@{
        Nodes            = @($nodesMap.Values)
        Edges            = $edges.ToArray()
        Paths            = $paths.ToArray()
        DirectPathCount  = $directCount
        TotalPathCount   = $paths.Count
        TargetsInspected = @($TargetsInspected)
        HasTier0Exposure = ($paths.Count -gt 0)
    }
}

# ------------------------------------------------------------------------------
# 4. COLLECTE LIVE AD LECTURE SEULE (ADSI PUR, PAGE_SIZE = 200)
# ------------------------------------------------------------------------------
function Get-DiagTrameAdObjectAclEntries {
    param(
        [Parameter(Mandatory = $true)][string]$TargetLabel,
        [Parameter(Mandatory = $true)][string]$TargetDn,
        [string]$TargetType = "Tier0Object",
        [hashtable]$SidCache = @{}
    )

    $out = New-Object System.Collections.Generic.List[object]
    $de  = $null
    try {
        Add-Type -AssemblyName System.DirectoryServices -ErrorAction SilentlyContinue
        $de = New-Object System.DirectoryServices.DirectoryEntry("LDAP://$TargetDn")
        $sec = $de.ObjectSecurity
        if ($null -eq $sec) { return ,$out.ToArray() }

        # Verification du proprietaire (Owner) : un proprietaire non-Tier0 peut modifier la DACL
        try {
            $ownerSid = $sec.GetOwner([System.Security.Principal.SecurityIdentifier])
            if ($null -ne $ownerSid) {
                $ownerSidStr  = [string]$ownerSid.Value
                $ownerNameStr = Resolve-DiagTrameAdSidToName -SidString $ownerSidStr -SidCache $SidCache
                $out.Add([PSCustomObject]@{
                    Source            = $ownerNameStr
                    SourceSid         = $ownerSidStr
                    Right             = "WriteOwner"
                    ObjectTypeGuid    = ""
                    AccessControlType = "Allow"
                    Target            = $TargetLabel
                    TargetDn          = $TargetDn
                    TargetType        = $TargetType
                })
            }
        } catch {}

        # Inspection des ACE de la DACL
        $rules = $sec.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])
        foreach ($rule in $rules) {
            if ($null -eq $rule) { continue }
            if ([string]$rule.AccessControlType -ine "Allow") { continue }
            $sidStr   = [string]$rule.IdentityReference.Value
            $nameStr  = Resolve-DiagTrameAdSidToName -SidString $sidStr -SidCache $SidCache
            $rightStr = [string]$rule.ActiveDirectoryRights
            $objGuid  = if ($null -ne $rule.ObjectType) { [string]$rule.ObjectType.ToString() } else { "" }

            $out.Add([PSCustomObject]@{
                Source            = $nameStr
                SourceSid         = $sidStr
                Right             = $rightStr
                ObjectTypeGuid    = $objGuid
                AccessControlType = "Allow"
                Target            = $TargetLabel
                TargetDn          = $TargetDn
                TargetType        = $TargetType
            })
        }
    } catch {
        # Objet inaccessible en mode standard : ignore sans erreur bloquante
    } finally {
        if ($null -ne $de) { try { $de.Dispose() } catch {} }
    }

    return ,$out.ToArray()
}

function Get-DiagTrameAdLiveDataset {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$EnvStatus,
        [int]$InactiveDays = 90,
        [int]$PageSize = 200,
        [int]$MaxSample = 25
    )

    $domainDn  = [string]$EnvStatus.DomainDn
    $configDn  = [string]$EnvStatus.ConfigurationDn
    $rootDomDn = if (-not [string]::IsNullOrWhiteSpace($EnvStatus.RootDomainDn)) { [string]$EnvStatus.RootDomainDn } else { $domainDn }
    $domSid    = [string]$EnvStatus.DomainSid
    $nowUtc    = [DateTime]::UtcNow
    $cutoffUtc = $nowUtc.AddDays(-$InactiveDays)
    $cutoffFt  = $cutoffUtc.ToFileTimeUtc()

    # 1. Comptes utilisateurs/admins inactifs (> InactiveDays) via filtre LDAP cible
    $inactiveUsers  = New-Object System.Collections.Generic.List[object]
    $inactiveAdmins = New-Object System.Collections.Generic.List[object]
    $inactFilter    = "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(|(lastLogonTimestamp<=$cutoffFt)(!(lastLogonTimestamp=*))))"
    $inactRows      = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter $inactFilter -PropertiesToLoad @("samaccountname", "lastlogontimestamp", "whencreated", "admincount", "distinguishedname") -PageSize $PageSize
    $inactiveCount      = 0
    $inactiveAdminCount = 0
    foreach ($r in $inactRows) {
        $sam = [string]$r["samaccountname"]
        if ([string]::IsNullOrWhiteSpace($sam) -or $sam -ieq "krbtgt") { continue }
        $llUtc = ConvertFrom-DiagTrameAdFileTime -RawValue $r["lastlogontimestamp"]
        $crUtc = $null
        if ($r.ContainsKey("whencreated") -and $null -ne $r["whencreated"]) {
            try { $crUtc = ([DateTime]$r["whencreated"]).ToUniversalTime() } catch {}
        }
        $isInact = $false
        $days    = -1
        if ($null -ne $llUtc) {
            if ($llUtc -lt $cutoffUtc) {
                $isInact = $true
                $days    = [int][Math]::Floor(($nowUtc - $llUtc).TotalDays)
            }
        } elseif ($null -ne $crUtc -and $crUtc -lt $cutoffUtc) {
            $isInact = $true
            $days    = [int][Math]::Floor(($nowUtc - $crUtc).TotalDays)
        }
        if (-not $isInact) { continue }

        $isAdmin = ($r.ContainsKey("admincount") -and [int]$r["admincount"] -eq 1)
        $inactiveCount++
        if ($isAdmin) { $inactiveAdminCount++ }
        $entryObj = [PSCustomObject]@{ SamAccountName = $sam; DaysInactive = $days; AdminCount = $(if ($isAdmin) { 1 } else { 0 }) }
        if ($inactiveUsers.Count -lt $MaxSample) { $inactiveUsers.Add($entryObj) }
        if ($isAdmin -and $inactiveAdmins.Count -lt $MaxSample) { $inactiveAdmins.Add($entryObj) }
    }

    # 2. DONT_EXPIRE_PASSWORD (0x10000 = 65536)
    $pwdNoExpRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(userAccountControl:1.2.840.113556.1.4.803:=65536))" -PropertiesToLoad @("samaccountname", "admincount", "pwdlastset") -PageSize $PageSize
    $pwdNoExpList = New-Object System.Collections.Generic.List[string]
    foreach ($r in $pwdNoExpRows) {
        $sam = [string]$r["samaccountname"]
        if ([string]::IsNullOrWhiteSpace($sam) -or $sam -ieq "krbtgt") { continue }
        if ($pwdNoExpList.Count -lt $MaxSample) { $pwdNoExpList.Add($sam) }
    }

    # 3. PASSWD_NOTREQD (0x0020 = 32)
    $pwdNotReqRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(userAccountControl:1.2.840.113556.1.4.803:=32))" -PropertiesToLoad @("samaccountname", "admincount") -PageSize $PageSize
    $pwdNotReqList = New-Object System.Collections.Generic.List[string]
    foreach ($r in $pwdNotReqRows) {
        $sam = [string]$r["samaccountname"]
        if (-not [string]::IsNullOrWhiteSpace($sam) -and $pwdNotReqList.Count -lt $MaxSample) { $pwdNotReqList.Add($sam) }
    }

    # 4. Comptes privilegies (adminCount=1) non proteges (ni NOT_DELEGATED ni Protected Users)
    $privRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(adminCount=1))" -PropertiesToLoad @("samaccountname", "useraccountcontrol", "memberof") -PageSize $PageSize
    $unprotAdminList = New-Object System.Collections.Generic.List[object]
    $unprotAdminCount = 0
    foreach ($r in $privRows) {
        $sam = [string]$r["samaccountname"]
        if ([string]::IsNullOrWhiteSpace($sam) -or $sam -ieq "krbtgt") { continue }
        $uac = if ($r.ContainsKey("useraccountcontrol")) { [int64]$r["useraccountcontrol"] } else { 0 }
        $isNotDelegated = (($uac -band 0x100000) -ne 0)
        $memberOfArr = @($r["memberof"])
        $inProtectedUsers = $false
        foreach ($mo in $memberOfArr) {
            if (([string]$mo) -match '(?i)^CN=Protected Users,') { $inProtectedUsers = $true; break }
        }
        if (-not $isNotDelegated -and (-not $inProtectedUsers)) {
            $unprotAdminCount++
            if ($unprotAdminList.Count -lt $MaxSample) {
                $unprotAdminList.Add([PSCustomObject]@{ SamAccountName = $sam; NotDelegated = $isNotDelegated; InProtectedUsers = $inProtectedUsers })
            }
        }
    }

    # 5. Kerberoastables (utilisateurs actifs avec servicePrincipalName, hors krbtgt)
    $kerbRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(servicePrincipalName=*)(!(samAccountName=krbtgt)))" -PropertiesToLoad @("samaccountname", "serviceprincipalname", "admincount", "msds-supportedencryptiontypes") -PageSize $PageSize
    $kerbList = New-Object System.Collections.Generic.List[object]
    $kerbPrivCount = 0
    foreach ($r in $kerbRows) {
        $sam = [string]$r["samaccountname"]
        if ([string]::IsNullOrWhiteSpace($sam)) { continue }
        $isAdm = ($r.ContainsKey("admincount") -and [int]$r["admincount"] -eq 1)
        if ($isAdm) { $kerbPrivCount++ }
        $spns = @($r["serviceprincipalname"])
        if ($kerbList.Count -lt $MaxSample) {
            $kerbList.Add([PSCustomObject]@{ SamAccountName = $sam; AdminCount = $(if ($isAdm) { 1 } else { 0 }); SpnSample = [string]($spns | Select-Object -First 1) })
        }
    }

    # 6. AS-REP Roastables (DONT_REQ_PREAUTH = 0x400000 = 4194304)
    $asrepRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(userAccountControl:1.2.840.113556.1.4.803:=4194304))" -PropertiesToLoad @("samaccountname", "admincount") -PageSize $PageSize
    $asrepList = New-Object System.Collections.Generic.List[string]
    foreach ($r in $asrepRows) {
        $sam = [string]$r["samaccountname"]
        if (-not [string]::IsNullOrWhiteSpace($sam) -and $asrepList.Count -lt $MaxSample) { $asrepList.Add($sam) }
    }

    # 7. Delegation non contrainte hors DC (TRUSTED_FOR_DELEGATION = 524288, exclut DC = 8192 et desactives = 2)
    $unconstRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(userAccountControl:1.2.840.113556.1.4.803:=8192))(userAccountControl:1.2.840.113556.1.4.803:=524288))" -PropertiesToLoad @("samaccountname", "dnshostname") -PageSize $PageSize
    $unconstList = New-Object System.Collections.Generic.List[string]
    foreach ($r in $unconstRows) {
        $lbl = if ($r.ContainsKey("dnshostname") -and $r["dnshostname"]) { [string]$r["dnshostname"] } else { [string]$r["samaccountname"] }
        if (-not [string]::IsNullOrWhiteSpace($lbl) -and $unconstList.Count -lt $MaxSample) { $unconstList.Add($lbl) }
    }

    # 8. Delegation contrainte (msDS-AllowedToDelegateTo)
    $constRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(!(userAccountControl:1.2.840.113556.1.4.803:=2))(msDS-AllowedToDelegateTo=*))" -PropertiesToLoad @("samaccountname", "msds-allowedtodelegateto", "useraccountcontrol") -PageSize $PageSize
    $constList = New-Object System.Collections.Generic.List[object]
    $constProtoTransCount = 0
    foreach ($r in $constRows) {
        $sam = [string]$r["samaccountname"]
        if ([string]::IsNullOrWhiteSpace($sam)) { continue }
        $uac = if ($r.ContainsKey("useraccountcontrol")) { [int64]$r["useraccountcontrol"] } else { 0 }
        $hasProtoTrans = (($uac -band 0x1000000) -ne 0)
        if ($hasProtoTrans) { $constProtoTransCount++ }
        $targets = @($r["msds-allowedtodelegateto"])
        if ($constList.Count -lt $MaxSample) {
            $constList.Add([PSCustomObject]@{ SamAccountName = $sam; ProtocolTransition = $hasProtoTrans; Targets = @($targets | Select-Object -First 4) })
        }
    }

    # 9. Corbeille Active Directory (AD Recycle Bin)
    $recycleBinEnabled = $false
    if (-not [string]::IsNullOrWhiteSpace($configDn)) {
        try {
            $partRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn "CN=Partitions,$configDn" -LdapFilter "(objectClass=crossRefContainer)" -PropertiesToLoad @("msds-enabledfeature") -PageSize $PageSize -SearchScope Base
            foreach ($pr in $partRows) {
                foreach ($feat in @($pr["msds-enabledfeature"])) {
                    if (([string]$feat) -match '(?i)Recycle Bin Feature') { $recycleBinEnabled = $true }
                }
            }
        } catch {}
    }

    # 10. Age du compte KRBTGT (> 180 jours)
    $krbtgtAgeDays   = -1
    $krbtgtPwdSetStr = "Inconnu"
    try {
        $krbRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=person)(objectClass=user)(samAccountName=krbtgt))" -PropertiesToLoad @("pwdlastset") -PageSize 50
        if ($krbRows.Count -gt 0) {
            $krbDt = ConvertFrom-DiagTrameAdFileTime -RawValue $krbRows[0]["pwdlastset"]
            if ($null -ne $krbDt) {
                $krbtgtAgeDays   = [int][Math]::Floor(($nowUtc - $krbDt).TotalDays)
                $krbtgtPwdSetStr = $krbDt.ToLocalTime().ToString("yyyy-MM-dd")
            }
        }
    } catch {}

    # 11. Inventaire basique ADCS (CN=Enrollment Services)
    $adcsCas = New-Object System.Collections.Generic.List[object]
    if (-not [string]::IsNullOrWhiteSpace($configDn)) {
        try {
            $caRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn "CN=Enrollment Services,CN=Public Key Services,CN=Services,$configDn" -LdapFilter "(objectClass=pKIEnrollmentService)" -PropertiesToLoad @("cn", "dnshostname", "certificatetemplates") -PageSize 100
            foreach ($ca in $caRows) {
                $tpls = @($ca["certificatetemplates"])
                $adcsCas.Add([PSCustomObject]@{
                    Name          = [string]$ca["cn"]
                    DnsHostName   = [string]$ca["dnshostname"]
                    TemplateCount = $tpls.Count
                    RiskyFlags    = @()
                })
            }
        } catch {}
    }

    # 12. Collecte ACL des cibles critiques Tier 0
    $sidCache         = @{}
    $aclEntries       = New-Object System.Collections.Generic.List[object]
    $targetsInspected = New-Object System.Collections.Generic.List[string]

    $tier0Targets = New-Object System.Collections.Generic.List[object]

    # AdminSDHolder
    $tier0Targets.Add([PSCustomObject]@{ Label = "AdminSDHolder"; Dn = "CN=AdminSDHolder,CN=System,$domainDn"; Type = "Container" })

    # Domain Admins (par SID <DomainSid>-512 pour compatibilite FR/EN)
    if (-not [string]::IsNullOrWhiteSpace($domSid)) {
        try {
            $daRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(objectSid=$domSid-512)" -PropertiesToLoad @("distinguishedname", "cn") -PageSize 50
            if ($daRows.Count -gt 0 -and $daRows[0]["distinguishedname"]) {
                $tier0Targets.Add([PSCustomObject]@{ Label = "Domain Admins"; Dn = [string]$daRows[0]["distinguishedname"]; Type = "Group" })
            }
        } catch {}
    }

    # Administrators (S-1-5-32-544)
    try {
        $admRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(objectSid=S-1-5-32-544)" -PropertiesToLoad @("distinguishedname", "cn") -PageSize 50
        if ($admRows.Count -gt 0 -and $admRows[0]["distinguishedname"]) {
            $tier0Targets.Add([PSCustomObject]@{ Label = "Administrators"; Dn = [string]$admRows[0]["distinguishedname"]; Type = "Group" })
        }
    } catch {}

    # Enterprise Admins (dans le domaine racine de foret)
    try {
        $eaRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $rootDomDn -LdapFilter "(&(objectClass=group)(|(cn=Enterprise Admins)(cn=Administrateurs de l'entreprise)))" -PropertiesToLoad @("distinguishedname", "cn") -PageSize 50
        if ($eaRows.Count -gt 0 -and $eaRows[0]["distinguishedname"]) {
            $tier0Targets.Add([PSCustomObject]@{ Label = "Enterprise Admins"; Dn = [string]$eaRows[0]["distinguishedname"]; Type = "Group" })
        }
    } catch {}

    # Controleurs de domaine (OU + objets DC)
    try {
        $dcRows = Invoke-DiagTrameAdLdapQuery -SearchBaseDn $domainDn -LdapFilter "(&(objectCategory=computer)(userAccountControl:1.2.840.113556.1.4.803:=8192))" -PropertiesToLoad @("distinguishedname", "dnshostname", "samaccountname") -PageSize 100
        foreach ($dcr in $dcRows) {
            if ($dcr["distinguishedname"]) {
                $dcLbl = if ($dcr["dnshostname"]) { "DC:$($dcr['dnshostname'])" } else { "DC:$($dcr['samaccountname'])" }
                $tier0Targets.Add([PSCustomObject]@{ Label = $dcLbl; Dn = [string]$dcr["distinguishedname"]; Type = "DomainController" })
            }
        }
    } catch {}

    foreach ($t in $tier0Targets) {
        $targetsInspected.Add($t.Label)
        $aces = Get-DiagTrameAdObjectAclEntries -TargetLabel $t.Label -TargetDn $t.Dn -TargetType $t.Type -SidCache $sidCache
        foreach ($a in $aces) { $aclEntries.Add($a) }
    }

    return [PSCustomObject]@{
        SourceMode            = "LiveADSI"
        DomainName            = [string]$EnvStatus.DomainName
        DomainDn              = $domainDn
        DomainSid             = $domSid
        RootDomainSid         = $domSid
        InactiveThresholdDays = $InactiveDays
        InactiveUsersCount    = $inactiveCount
        InactiveAdminsCount   = $inactiveAdminCount
        InactiveUsers         = $inactiveUsers.ToArray()
        PwdNeverExpiresCount  = $pwdNoExpRows.Count
        PwdNeverExpiresUsers  = $pwdNoExpList.ToArray()
        PasswdNotReqdCount    = $pwdNotReqRows.Count
        PasswdNotReqdUsers    = $pwdNotReqList.ToArray()
        UnprotectedAdminCount = $unprotAdminCount
        UnprotectedAdmins     = $unprotAdminList.ToArray()
        KerberoastableCount   = $kerbRows.Count
        KerberoastablePriv    = $kerbPrivCount
        KerberoastableUsers   = $kerbList.ToArray()
        AsRepRoastableCount   = $asrepRows.Count
        AsRepRoastableUsers   = $asrepList.ToArray()
        UnconstrainedDelCount = $unconstRows.Count
        UnconstrainedDelHosts = $unconstList.ToArray()
        ConstrainedDelCount   = $constRows.Count
        ConstrainedProtoTrans = $constProtoTransCount
        ConstrainedDelObjects = $constList.ToArray()
        RecycleBinEnabled     = $recycleBinEnabled
        KrbtgtAgeDays         = $krbtgtAgeDays
        KrbtgtPwdLastSet      = $krbtgtPwdSetStr
        AdcsAuthorities       = $adcsCas.ToArray()
        Tier0TargetsInspected = $targetsInspected.ToArray()
        Tier0AclEntries       = $aclEntries.ToArray()
        GroupMemberships      = @()
    }
}

# ------------------------------------------------------------------------------
# 5. JEU DE DONNEES LABO / SIMULATION & IMPORT JSON (COMPATIBILITE WORKGROUP)
# ------------------------------------------------------------------------------
function Get-DiagTrameAdLabSimulationDataset {
    [CmdletBinding()]
    param(
        [switch]$CleanBaseline
    )

    if ($CleanBaseline) {
        return [PSCustomObject]@{
            SourceMode            = "Simulation"
            DomainName            = "clean.example.local"
            DomainDn              = "DC=clean,DC=example,DC=local"
            DomainSid             = "S-1-5-21-1000000001-2000000002-3000000003"
            RootDomainSid         = "S-1-5-21-1000000001-2000000002-3000000003"
            InactiveThresholdDays = 90
            InactiveUsersCount    = 0
            InactiveAdminsCount   = 0
            InactiveUsers         = @()
            PwdNeverExpiresCount  = 0
            PwdNeverExpiresUsers  = @()
            PasswdNotReqdCount    = 0
            PasswdNotReqdUsers    = @()
            UnprotectedAdminCount = 0
            UnprotectedAdmins     = @()
            KerberoastableCount   = 0
            KerberoastablePriv    = 0
            KerberoastableUsers   = @()
            AsRepRoastableCount   = 0
            AsRepRoastableUsers   = @()
            UnconstrainedDelCount = 0
            UnconstrainedDelHosts = @()
            ConstrainedDelCount   = 0
            ConstrainedProtoTrans = 0
            ConstrainedDelObjects = @()
            RecycleBinEnabled     = $true
            KrbtgtAgeDays         = 42
            KrbtgtPwdLastSet      = (Get-Date).AddDays(-42).ToString("yyyy-MM-dd")
            AdcsAuthorities       = @(
                [PSCustomObject]@{ Name = "LAB-CA01"; DnsHostName = "ca01.clean.example.local"; TemplateCount = 4; RiskyFlags = @() }
            )
            Tier0TargetsInspected = @("Domain Admins", "Enterprise Admins", "Administrators", "AdminSDHolder", "DC:dc01.clean.example.local")
            Tier0AclEntries       = @(
                [PSCustomObject]@{ Source = "NT AUTHORITY\SYSTEM"; SourceSid = "S-1-5-18"; Right = "GenericAll"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "Domain Admins"; TargetDn = "CN=Domain Admins,CN=Users,DC=clean,DC=example,DC=local"; TargetType = "Group" }
                [PSCustomObject]@{ Source = "CLEAN\Domain Admins"; SourceSid = "S-1-5-21-1000000001-2000000002-3000000003-512"; Right = "GenericAll"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "AdminSDHolder"; TargetDn = "CN=AdminSDHolder,CN=System,DC=clean,DC=example,DC=local"; TargetType = "Container" }
            )
            GroupMemberships      = @()
        }
    }

    return [PSCustomObject]@{
        SourceMode            = "Simulation"
        DomainName            = "lab.example.local"
        DomainDn              = "DC=lab,DC=example,DC=local"
        DomainSid             = "S-1-5-21-1122334455-2233445566-3344556677"
        RootDomainSid         = "S-1-5-21-1122334455-2233445566-3344556677"
        InactiveThresholdDays = 90
        InactiveUsersCount    = 4
        InactiveAdminsCount   = 1
        InactiveUsers         = @(
            [PSCustomObject]@{ SamAccountName = "adm_ancien"; DaysInactive = 148; AdminCount = 1 }
            [PSCustomObject]@{ SamAccountName = "j.martin"; DaysInactive = 112; AdminCount = 0 }
        )
        PwdNeverExpiresCount  = 3
        PwdNeverExpiresUsers  = @("svc_backup", "svc_erp", "adm_ancien")
        PasswdNotReqdCount    = 1
        PasswdNotReqdUsers    = @("compte_test_legacy")
        UnprotectedAdminCount = 2
        UnprotectedAdmins     = @(
            [PSCustomObject]@{ SamAccountName = "adm_t0_ops"; NotDelegated = $false; InProtectedUsers = $false }
            [PSCustomObject]@{ SamAccountName = "adm_ancien"; NotDelegated = $false; InProtectedUsers = $false }
        )
        KerberoastableCount   = 2
        KerberoastablePriv    = 1
        KerberoastableUsers   = @(
            [PSCustomObject]@{ SamAccountName = "svc_sql_prod"; AdminCount = 1; SpnSample = "MSSQLSvc/sql01.lab.example.local:1433" }
            [PSCustomObject]@{ SamAccountName = "svc_web_intranet"; AdminCount = 0; SpnSample = "HTTP/intranet.lab.example.local" }
        )
        AsRepRoastableCount   = 1
        AsRepRoastableUsers   = @("svc_scan_legacy")
        UnconstrainedDelCount = 1
        UnconstrainedDelHosts = @("APP-SRV01.lab.example.local")
        ConstrainedDelCount   = 1
        ConstrainedProtoTrans = 1
        ConstrainedDelObjects = @(
            [PSCustomObject]@{ SamAccountName = "SRV-WEB01$"; ProtocolTransition = $true; Targets = @("cifs/fs01.lab.example.local", "http/erp.lab.example.local") }
        )
        RecycleBinEnabled     = $false
        KrbtgtAgeDays         = 412
        KrbtgtPwdLastSet      = (Get-Date).AddDays(-412).ToString("yyyy-MM-dd")
        AdcsAuthorities       = @(
            [PSCustomObject]@{ Name = "DIAGTRAME-LAB-CA01"; DnsHostName = "ca01.lab.example.local"; TemplateCount = 14; RiskyFlags = @("Revue ESC1-ESC8 recommandée") }
        )
        Tier0TargetsInspected = @("Domain Admins", "Enterprise Admins", "Administrators", "AdminSDHolder", "DC:dc01.lab.example.local")
        Tier0AclEntries       = @(
            # ACE legitimes (doivent etre filtrees par la liste blanche)
            [PSCustomObject]@{ Source = "NT AUTHORITY\SYSTEM"; SourceSid = "S-1-5-18"; Right = "GenericAll"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "Domain Admins"; TargetDn = "CN=Domain Admins,CN=Users,DC=lab,DC=example,DC=local"; TargetType = "Group" }
            [PSCustomObject]@{ Source = "LAB\Domain Admins"; SourceSid = "S-1-5-21-1122334455-2233445566-3344556677-512"; Right = "GenericAll"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "AdminSDHolder"; TargetDn = "CN=AdminSDHolder,CN=System,DC=lab,DC=example,DC=local"; TargetType = "Container" }
            # Chemins d'escalade critiques vers Tier 0
            [PSCustomObject]@{ Source = "LAB\svc_helpdesk"; SourceSid = "S-1-5-21-1122334455-2233445566-3344556677-1604"; Right = "WriteDacl"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "Domain Admins"; TargetDn = "CN=Domain Admins,CN=Users,DC=lab,DC=example,DC=local"; TargetType = "Group" }
            [PSCustomObject]@{ Source = "LAB\GRP_Delegation_N1"; SourceSid = "S-1-5-21-1122334455-2233445566-3344556677-1610"; Right = "GenericWrite"; ObjectTypeGuid = ""; AccessControlType = "Allow"; Target = "AdminSDHolder"; TargetDn = "CN=AdminSDHolder,CN=System,DC=lab,DC=example,DC=local"; TargetType = "Container" }
        )
        GroupMemberships      = @(
            [PSCustomObject]@{ Group = "LAB\GRP_Delegation_N1"; Member = "LAB\t.dupont"; MemberSid = "S-1-5-21-1122334455-2233445566-3344556677-1622" }
        )
    }
}

function Import-DiagTrameAdAuditSnapshot {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or (-not (Test-Path -LiteralPath $Path -PathType Leaf))) {
        throw "Fichier JSON d'audit AD introuvable : $Path"
    }
    $ext = [System.IO.Path]::GetExtension($Path)
    if ($ext -ine ".json") {
        throw "Extension non prise en charge ($ext). Un fichier .json est requis."
    }

    $raw  = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $data = $raw | ConvertFrom-Json -ErrorAction Stop
    if ($null -eq $data) { throw "Fichier JSON vide ou invalide." }

    # Si c'est un export complet d'audit DiagTrame contenant .Dataset, on l'extrait automatiquement
    if ($data.PSObject.Properties["Dataset"] -and $null -ne $data.Dataset) {
        $data = $data.Dataset
    }
    if (-not $data.PSObject.Properties["SourceMode"]) {
        $data | Add-Member -NotePropertyName SourceMode -NotePropertyValue "ImportJSON" -Force
    } else {
        $data.SourceMode = "ImportJSON"
    }
    return $data
}

# ------------------------------------------------------------------------------
# 6. EVALUATION DES CONTROLES D'HYGIENE AD, RESILIENCE, ADCS & TIER 0
# ------------------------------------------------------------------------------
function ConvertTo-DiagTrameAdFindings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$Dataset,
        [Parameter(Mandatory = $true)]$Tier0Graph,
        [int]$InactiveDays = 90,
        [int]$KrbtgtMaxDays = 180
    )

    $findings = New-Object System.Collections.Generic.List[object]

    $addFinding = {
        param(
            [string]$Id,
            [string]$Domaine,
            [string]$Category,
            [string]$Titre,
            [string]$Referentiel,
            [string]$MitreId,
            [string]$Severite,
            [string]$Status,
            [string]$Detail,
            [string]$Recommendation,
            [int]$AffectedCount = 0,
            [bool]$IsTier0Path = $false
        )
        $findings.Add([PSCustomObject]@{
            Id             = $Id
            Domaine        = $Domaine
            Category       = $Category
            Titre          = $Titre
            Referentiel    = $Referentiel
            MitreId        = $MitreId
            Severite       = $Severite
            Status         = $Status
            Detail         = $Detail
            Recommendation = $Recommendation
            AffectedCount  = $AffectedCount
            IsTier0Path    = $IsTier0Path
        })
    }

    # 1. Comptes utilisateurs / admins inactifs (> InactiveDays)
    $inactCnt    = if ($Dataset.PSObject.Properties["InactiveUsersCount"]) { [int]$Dataset.InactiveUsersCount } else { 0 }
    $inactAdmCnt = if ($Dataset.PSObject.Properties["InactiveAdminsCount"]) { [int]$Dataset.InactiveAdminsCount } else { 0 }
    $inactSample = @($Dataset.InactiveUsers | Select-Object -First 6 | ForEach-Object { if ($_.PSObject.Properties["SamAccountName"]) { $_.SamAccountName } else { [string]$_ } }) -join ", "
    $inactSev    = if ($inactAdmCnt -gt 0) { "Elevee" } elseif ($inactCnt -ge 10) { "Elevee" } else { "Moyenne" }
    & $addFinding "AD-HYG-01" "Identite" "HygieneAD" `
        "Comptes utilisateurs/admins inactifs (> $InactiveDays jours)" "ANSSI AD / PingCastle" "T1078.002" $inactSev `
        $(if ($inactCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($inactCnt -gt 0) { "$inactCnt compte(s) actif(s) inactif(s) dont $inactAdmCnt privilégié(s). Échantillon : $inactSample" } else { "Aucun compte actif inactif depuis plus de $InactiveDays jours." }) `
        "Désactiver puis supprimer les comptes inactifs > $InactiveDays j (priorité absolue sur les comptes adminCount=1)." $inactCnt $false

    # 2. DONT_EXPIRE_PASSWORD
    $pneCnt    = if ($Dataset.PSObject.Properties["PwdNeverExpiresCount"]) { [int]$Dataset.PwdNeverExpiresCount } else { 0 }
    $pneSample = (@($Dataset.PwdNeverExpiresUsers | Select-Object -First 6) -join ", ")
    & $addFinding "AD-HYG-02" "Identite" "HygieneAD" `
        "Mots de passe n'expirant jamais (DONT_EXPIRE_PASSWORD)" "ANSSI AD / PingCastle" "T1078.002" "Moyenne" `
        $(if ($pneCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($pneCnt -gt 0) { "$pneCnt compte(s) avec flag DONT_EXPIRE_PASSWORD. Échantillon : $pneSample" } else { "Aucun compte utilisateur actif avec mot de passe sans expiration." }) `
        "Retirer le flag DONT_EXPIRE_PASSWORD et migrer les comptes de service vers des gMSA." $pneCnt $false

    # 3. PASSWD_NOTREQD
    $pnrCnt    = if ($Dataset.PSObject.Properties["PasswdNotReqdCount"]) { [int]$Dataset.PasswdNotReqdCount } else { 0 }
    $pnrSample = (@($Dataset.PasswdNotReqdUsers | Select-Object -First 6) -join ", ")
    & $addFinding "AD-HYG-03" "Identite" "HygieneAD" `
        "Comptes autorisant un mot de passe vide (PASSWD_NOTREQD)" "ANSSI AD / PingCastle" "T1078.002" "Critique" `
        $(if ($pnrCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($pnrCnt -gt 0) { "$pnrCnt compte(s) avec PASSWD_NOTREQD contournant la politique de complexité : $pnrSample" } else { "Aucun compte actif avec le flag PASSWD_NOTREQD." }) `
        "Supprimer immédiatement le bit PASSWD_NOTREQD (0x0020) et imposer un changement de mot de passe." $pnrCnt $false

    # 4. Comptes privilegies (adminCount=1) non proteges
    $uaCnt    = if ($Dataset.PSObject.Properties["UnprotectedAdminCount"]) { [int]$Dataset.UnprotectedAdminCount } else { 0 }
    $uaSample = (@($Dataset.UnprotectedAdmins | Select-Object -First 6 | ForEach-Object { if ($_.PSObject.Properties["SamAccountName"]) { $_.SamAccountName } else { [string]$_ } }) -join ", ")
    & $addFinding "AD-HYG-04" "Identite" "HygieneAD" `
        "Comptes privilégiés (adminCount=1) non protégés" "ANSSI BP-028 / AD" "T1078.002" "Elevee" `
        $(if ($uaCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($uaCnt -gt 0) { "$uaCnt compte(s) privilégié(s) hors 'Protected Users' et sans flag NOT_DELEGATED : $uaSample" } else { "Tous les comptes adminCount=1 sont protégés (Protected Users ou NOT_DELEGATED)." }) `
        "Ajouter les comptes d'administration au groupe 'Protected Users' et activer 'Compte sensible et ne peut pas être délégué'." $uaCnt $false

    # 5. Kerberoastables (SPN sur comptes utilisateurs)
    $kerbCnt  = if ($Dataset.PSObject.Properties["KerberoastableCount"]) { [int]$Dataset.KerberoastableCount } else { 0 }
    $kerbPriv = if ($Dataset.PSObject.Properties["KerberoastablePriv"]) { [int]$Dataset.KerberoastablePriv } else { 0 }
    $kerbSmpl = (@($Dataset.KerberoastableUsers | Select-Object -First 5 | ForEach-Object { if ($_.PSObject.Properties["SamAccountName"]) { $_.SamAccountName } else { [string]$_ } }) -join ", ")
    $kerbSev  = if ($kerbPriv -gt 0) { "Critique" } else { "Elevee" }
    & $addFinding "AD-KERB-01" "Identite" "Kerberos" `
        "Comptes utilisateurs Kerberoastables (servicePrincipalName)" "ANSSI AD / PingCastle" "T1558.003" $kerbSev `
        $(if ($kerbCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($kerbCnt -gt 0) { "$kerbCnt compte(s) utilisateur(s) avec SPN (dont $kerbPriv privilégié(s) adminCount=1) : $kerbSmpl" } else { "Aucun compte utilisateur standard/privilégié exposé au Kerberoasting." }) `
        "Remplacer les comptes de service porteurs de SPN par des gMSA (AES-256) et retirer tout SPN des comptes privilégiés." $kerbCnt $false

    # 6. AS-REP Roastables (DONT_REQ_PREAUTH)
    $asrepCnt  = if ($Dataset.PSObject.Properties["AsRepRoastableCount"]) { [int]$Dataset.AsRepRoastableCount } else { 0 }
    $asrepSmpl = (@($Dataset.AsRepRoastableUsers | Select-Object -First 6) -join ", ")
    & $addFinding "AD-KERB-02" "Identite" "Kerberos" `
        "Comptes AS-REP Roastables (DONT_REQ_PREAUTH)" "ANSSI AD / PingCastle" "T1558.004" "Critique" `
        $(if ($asrepCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($asrepCnt -gt 0) { "$asrepCnt compte(s) sans préauthentification Kerberos : $asrepSmpl" } else { "Préauthentification Kerberos activée sur l'ensemble des comptes utilisateurs." }) `
        "Désactiver immédiatement le flag DONT_REQ_PREAUTH sur tous les comptes concernés." $asrepCnt $false

    # 7. Delegation Kerberos non contrainte hors DC
    $unconstCnt  = if ($Dataset.PSObject.Properties["UnconstrainedDelCount"]) { [int]$Dataset.UnconstrainedDelCount } else { 0 }
    $unconstSmpl = (@($Dataset.UnconstrainedDelHosts | Select-Object -First 6) -join ", ")
    & $addFinding "AD-DEL-01" "Identite" "Delegation" `
        "Délégation Kerberos non contrainte hors DC (TRUSTED_FOR_DELEGATION)" "ANSSI AD / PingCastle" "T1558" "Critique" `
        $(if ($unconstCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($unconstCnt -gt 0) { "$unconstCnt hôte(s)/compte(s) non-DC en délégation non contrainte : $unconstSmpl" } else { "Aucune délégation Kerberos non contrainte détectée hors Contrôleurs de Domaine." }) `
        "Supprimer TRUSTED_FOR_DELEGATION sur tout serveur membre et migrer vers la délégation contrainte (KCD/RBCD)." $unconstCnt $false

    # 8. Delegation Kerberos contrainte (msDS-AllowedToDelegateTo)
    $constCnt   = if ($Dataset.PSObject.Properties["ConstrainedDelCount"]) { [int]$Dataset.ConstrainedDelCount } else { 0 }
    $constPT    = if ($Dataset.PSObject.Properties["ConstrainedProtoTrans"]) { [int]$Dataset.ConstrainedProtoTrans } else { 0 }
    $constSmpl  = (@($Dataset.ConstrainedDelObjects | Select-Object -First 5 | ForEach-Object { if ($_.PSObject.Properties["SamAccountName"]) { $_.SamAccountName } else { [string]$_ } }) -join ", ")
    $constSev   = if ($constPT -gt 0) { "Elevee" } else { "Moyenne" }
    & $addFinding "AD-DEL-02" "Identite" "Delegation" `
        "Délégation Kerberos contrainte (msDS-AllowedToDelegateTo)" "ANSSI AD / PingCastle" "T1134" $constSev `
        $(if ($constCnt -gt 0) { "FAIL" } else { "PASS" }) `
        $(if ($constCnt -gt 0) { "$constCnt objet(s) avec délégation contrainte (dont $constPT avec Protocol Transition S4U2Self) : $constSmpl" } else { "Aucune délégation Kerberos contrainte configurée." }) `
        "Auditer les SPN cibles autorisés, désactiver Protocol Transition si inutile et exclure toute cible Tier 0." $constCnt $false

    # 9. Corbeille Active Directory
    $rbEnabled = if ($Dataset.PSObject.Properties["RecycleBinEnabled"]) { [bool]$Dataset.RecycleBinEnabled } else { $false }
    & $addFinding "AD-RES-01" "Resilience" "ResilienceAD" `
        "Activation de la Corbeille Active Directory (AD Recycle Bin)" "ANSSI AD / Résilience" "T1485" "Moyenne" `
        $(if ($rbEnabled) { "PASS" } else { "FAIL" }) `
        $(if ($rbEnabled) { "La Corbeille Active Directory est activée dans la forêt." } else { "La Corbeille Active Directory n'est pas activée (restauration d'objets supprimés complexifiée)." }) `
        "Activer la fonctionnalité optionnelle 'Recycle Bin Feature' via Enable-ADOptionalFeature (forêt >= 2008 R2)." $(if ($rbEnabled) { 0 } else { 1 }) $false

    # 10. Age KRBTGT (> KrbtgtMaxDays jours)
    $krbAge = if ($Dataset.PSObject.Properties["KrbtgtAgeDays"]) { [int]$Dataset.KrbtgtAgeDays } else { -1 }
    $krbDt  = if ($Dataset.PSObject.Properties["KrbtgtPwdLastSet"]) { [string]$Dataset.KrbtgtPwdLastSet } else { "Inconnu" }
    $krbSt  = if ($krbAge -lt 0) { "Non vérifiable (Mode Standard)" } elseif ($krbAge -gt $KrbtgtMaxDays) { "FAIL" } else { "PASS" }
    & $addFinding "AD-RES-02" "Resilience" "ResilienceAD" `
        "Rotation du mot de passe KRBTGT (<= $KrbtgtMaxDays jours)" "ANSSI AD / PingCastle" "T1558.001" "Elevee" $krbSt `
        $(if ($krbAge -lt 0) { "Attribut pwdLastSet du compte KRBTGT non lisible." } elseif ($krbAge -gt $KrbtgtMaxDays) { "Dernière rotation KRBTGT le $krbDt ($krbAge jours > seuil $KrbtgtMaxDays j — risque persistance Golden Ticket)." } else { "Mot de passe KRBTGT renouvelé récemment ($krbDt, $krbAge jours)." }) `
        "Exécuter une double rotation du mot de passe KRBTGT à plus de 10 heures d'intervalle au moins tous les 180 jours." $(if ($krbSt -eq "FAIL") { 1 } else { 0 }) $false

    # 11. Inventaire ADCS (CN=Enrollment Services)
    $caArr   = @($Dataset.AdcsAuthorities)
    $caNames = (@($caArr | ForEach-Object { "$($_.Name) ($($_.DnsHostName), $($_.TemplateCount) modèles)" }) -join " ; ")
    $caRisky = @($caArr | Where-Object { $_.PSObject.Properties["RiskyFlags"] -and @($_.RiskyFlags).Count -gt 0 }).Count
    $caSt    = if ($caRisky -gt 0) { "FAIL" } else { "PASS" }
    & $addFinding "AD-ADCS-01" "Resilience" "ADCS" `
        "Inventaire des Autorités de Certification ADCS (Enrollment Services)" "ANSSI ADCS / PingCastle" "T1649" "Moyenne" $caSt `
        $(if ($caArr.Count -eq 0) { "Aucune autorité de certification ADCS publiée dans CN=Enrollment Services." } else { "$($caArr.Count) autorité(s) ADCS détectée(s) : $caNames" }) `
        "Auditer régulièrement les modèles de certificats publiés (ESC1 à ESC8), les permissions d'enrôlement et les endpoints HTTP/RPC." $caArr.Count $false

    # 12. Mini-graphe ACL Tier 0 (1 constat critique par chemin detecte, ou 1 PASS si aucun chemin)
    if ($Tier0Graph.Paths.Count -eq 0) {
        $tList = (@($Tier0Graph.TargetsInspected) -join ", ")
        & $addFinding "AD-T0-000" "Identite" "Tier0ACL" `
            "Intégrité des ACL Tier 0 (Domain Admins, Enterprise Admins, Administrators, AdminSDHolder, DC)" "ANSSI Tiering / PingCastle" "T1222.001" "Critique" "PASS" `
            "Aucun droit d'escalade dangereux non-Tier0 détecté sur les cibles inspectées ($tList)." `
            "Maintenir la revue périodique des ACL Tier 0 et la protection SDProp/AdminSDHolder." 0 $false
    } else {
        foreach ($p in @($Tier0Graph.Paths)) {
            $hopLbl = if ($p.IsDirect) { "Chemin direct Tier 0 (1 saut)" } else { "Chemin indirect Tier 0 ($($p.Hops) sauts)" }
            & $addFinding $p.Id "Identite" "Tier0ACL" `
                "Escalade ACL Tier 0 : $($p.PathDisplay)" "ANSSI Tiering / PingCastle" $p.MitreId "Critique" "FAIL" `
                "$hopLbl — Principal '$($p.Source)' détient '$($p.Right)' sur '$($p.Target)' ($($p.TargetDn))." `
                $p.Recommendation 1 ([bool]$p.IsDirect)
        }
    }

    return ,$findings.ToArray()
}

# ------------------------------------------------------------------------------
# 7. POINT D'ENTREE PRINCIPAL : INVOKE-DIAGTRAMEADAUDIT
# ------------------------------------------------------------------------------
function Invoke-DiagTrameAdAudit {
    [CmdletBinding()]
    param(
        [switch]$Simulation,
        [string]$ImportJsonPath = "",
        [object]$SimulatedData = $null,
        [int]$InactiveDays = 90,
        [int]$KrbtgtMaxDays = 180,
        [int]$PageSize = 200,
        [int]$MaxSample = 25
    )

    $sw   = [System.Diagnostics.Stopwatch]::StartNew()
    $horo = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    $useSynthetic = ($Simulation.IsPresent -or (-not [string]::IsNullOrWhiteSpace($ImportJsonPath)) -or ($null -ne $SimulatedData))
    $envStatus    = Get-DiagTrameAdEnvironmentStatus -SkipRootDse:$useSynthetic

    # Cas 1 : Poste hors-domaine (Workgroup) ou DC injoignable sans mode Simulation/Import
    if (-not $useSynthetic -and ((-not $envStatus.InDomain) -or (-not $envStatus.DcReachable))) {
        $sw.Stop()
        $msg = if (-not $envStatus.InDomain) {
            "Poste hors-domaine ($($envStatus.DomainName)) : aucune requête LDAP lancée. Utilisez le mode Simulation ou Import JSON de labo pour évaluer le moteur Tier 0."
        } else {
            "Poste joint au domaine $($envStatus.DomainName) mais contrôleur de domaine injoignable ($($envStatus.Error))."
        }
        return [PSCustomObject]@{
            Ok              = $true
            Skipped         = $true
            InDomain        = [bool]$envStatus.InDomain
            DcReachable     = [bool]$envStatus.DcReachable
            Mode            = [string]$envStatus.Mode
            ModeLabel       = [string]$envStatus.ModeLabel
            DomainName      = [string]$envStatus.DomainName
            DomainDn        = ""
            Timestamp       = $horo
            DurationMs      = [int]$sw.ElapsedMilliseconds
            PageSize        = $PageSize
            Environment     = $envStatus
            Dataset         = $null
            Tier0Graph      = [PSCustomObject]@{ Nodes = @(); Edges = @(); Paths = @(); DirectPathCount = 0; TotalPathCount = 0; TargetsInspected = @(); HasTier0Exposure = $false }
            Tier0Paths      = @()
            Findings        = @()
            Score           = $null
            IdentityScore   = $null
            GlobalScore     = $null
            Tier0CapActive  = $false
            Summary         = $msg
            Error           = ""
        }
    }

    try {
        # Chargement ou collecte du jeu de donnees
        $dataset = $null
        $modeTag = "LiveADSI"
        $modeLbl = "Domaine détecté ($($envStatus.DomainName))"

        if ($null -ne $SimulatedData) {
            $dataset = $SimulatedData
            $modeTag = "Simulation"
            $modeLbl = "Simulation Labo ($($dataset.DomainName))"
        } elseif (-not [string]::IsNullOrWhiteSpace($ImportJsonPath)) {
            $dataset = Import-DiagTrameAdAuditSnapshot -Path $ImportJsonPath
            $modeTag = "ImportJSON"
            $modeLbl = "Import JSON Labo ($($dataset.DomainName))"
        } elseif ($Simulation.IsPresent) {
            $dataset = Get-DiagTrameAdLabSimulationDataset
            $modeTag = "Simulation"
            $modeLbl = "Simulation Labo ($($dataset.DomainName))"
        } else {
            $dataset = Get-DiagTrameAdLiveDataset -EnvStatus $envStatus -InactiveDays $InactiveDays -PageSize $PageSize -MaxSample $MaxSample
        }

        $domSid     = if ($dataset.PSObject.Properties["DomainSid"]) { [string]$dataset.DomainSid } else { "" }
        $rootDomSid = if ($dataset.PSObject.Properties["RootDomainSid"] -and $dataset.RootDomainSid) { [string]$dataset.RootDomainSid } else { $domSid }
        $aclInput   = if ($dataset.PSObject.Properties["Tier0AclEntries"]) { @($dataset.Tier0AclEntries) } else { @() }
        $grpInput   = if ($dataset.PSObject.Properties["GroupMemberships"]) { @($dataset.GroupMemberships) } else { @() }
        $tInspected = if ($dataset.PSObject.Properties["Tier0TargetsInspected"]) { @($dataset.Tier0TargetsInspected) } else { @("Domain Admins", "Enterprise Admins", "Administrators", "AdminSDHolder", "Domain Controllers") }

        $tier0Graph = Invoke-DiagTrameAdTier0AclGraph -AclEntries $aclInput -GroupMemberships $grpInput -DomainSid $domSid -RootDomainSid $rootDomSid -TargetsInspected $tInspected
        $findings   = ConvertTo-DiagTrameAdFindings -Dataset $dataset -Tier0Graph $tier0Graph -InactiveDays $InactiveDays -KrbtgtMaxDays $KrbtgtMaxDays

        # Calcul du score via DiagTrame.Scoring.ps1 (avec plafonnement Tier 0)
        $scoreObj = $null
        if (Test-Path "Function:\Get-DiagTrameAdAuditScore") {
            $scoreObj = Get-DiagTrameAdAuditScore -Findings $findings -Tier0Paths $tier0Graph.Paths
        } elseif (Test-Path "Function:\Get-DiagTrameComplianceScore") {
            $scoreObj = Get-DiagTrameComplianceScore -Results $findings -Tier0Paths $tier0Graph.Paths
        } else {
            # Repli autonome minimal si DiagTrame.Scoring.ps1 n'est pas encore charge
            $passC = @($findings | Where-Object { $_.Status -eq "PASS" }).Count
            $failC = @($findings | Where-Object { $_.Status -eq "FAIL" }).Count
            $evalC = $passC + $failC
            $rawSc = if ($evalC -gt 0) { [int][Math]::Round(($passC / $evalC) * 100.0) } else { 0 }
            $t0Cap = ($tier0Graph.DirectPathCount -ge 1)
            $finSc = if ($t0Cap) { [Math]::Min($rawSc, 35) } else { $rawSc }
            $scoreObj = [PSCustomObject]@{
                GlobalScore       = $finSc
                RawGlobalScore    = $rawSc
                IsCapped          = ($finSc -lt $rawSc)
                CapActive         = $t0Cap
                Tier0CapActive    = $t0Cap
                Tier0PathCount    = $tier0Graph.DirectPathCount
                CapLimit          = $(if ($t0Cap) { 35 } else { 100 })
                CapLevel          = $(if ($t0Cap) { "Tier0Critique" } else { "Aucun" })
                CapReason         = $(if ($t0Cap) { "Plafonnement Tier 0 (35/100) : $($tier0Graph.DirectPathCount) chemin(s) direct(s) vers le Tier 0." } else { "" })
                PassCount         = $passC
                FailCount         = $failC
                UnverifiableCount = @($findings | Where-Object { $_.Status -ne "PASS" -and $_.Status -ne "FAIL" }).Count
                CriticalFailCount = @($findings | Where-Object { $_.Status -eq "FAIL" -and $_.Severite -eq "Critique" }).Count
                HighFailCount     = @($findings | Where-Object { $_.Status -eq "FAIL" -and $_.Severite -eq "Elevee" }).Count
                DomainScores      = @{ Identite = [PSCustomObject]@{ Score = $finSc; DisplayScore = "$finSc/100" } }
            }
        }

        $idScore = $scoreObj.GlobalScore
        if ($scoreObj.PSObject.Properties["DomainScores"] -and $null -ne $scoreObj.DomainScores) {
            if ($scoreObj.DomainScores -is [System.Collections.IDictionary] -and $scoreObj.DomainScores.Contains("Identite") -and $null -ne $scoreObj.DomainScores["Identite"].Score) {
                $idScore = [int]$scoreObj.DomainScores["Identite"].Score
            }
        }

        $sw.Stop()
        $domDisp = if ($dataset.PSObject.Properties["DomainName"] -and $dataset.DomainName) { [string]$dataset.DomainName } else { [string]$envStatus.DomainName }
        $t0Note  = if ($tier0Graph.TotalPathCount -gt 0) { " | ALERTE TIER 0 : $($tier0Graph.DirectPathCount) direct(s) / $($tier0Graph.TotalPathCount) total" } else { " | Tier 0 sain" }
        $capNote = if ($scoreObj.CapActive) { " (plafonné <= $($scoreObj.CapLimit)/100)" } else { "" }

        return [PSCustomObject]@{
            Ok              = $true
            Skipped         = $false
            InDomain        = ($modeTag -eq "LiveADSI")
            DcReachable     = ($modeTag -eq "LiveADSI")
            Mode            = $modeTag
            ModeLabel       = $modeLbl
            DomainName      = $domDisp
            DomainDn        = if ($dataset.PSObject.Properties["DomainDn"]) { [string]$dataset.DomainDn } else { "" }
            Timestamp       = $horo
            DurationMs      = [int]$sw.ElapsedMilliseconds
            PageSize        = $PageSize
            Environment     = $envStatus
            Dataset         = $dataset
            Tier0Graph      = $tier0Graph
            Tier0Paths      = $tier0Graph.Paths
            Findings        = $findings
            Score           = $scoreObj
            IdentityScore   = $idScore
            GlobalScore     = [int]$scoreObj.GlobalScore
            Tier0CapActive  = [bool]($scoreObj.PSObject.Properties["Tier0CapActive"] -and $scoreObj.Tier0CapActive)
            Summary         = "Audit AD ($modeTag - $domDisp) : Identité $idScore/100 | Global $($scoreObj.GlobalScore)/100$capNote$t0Note."
            Error           = ""
        }
    } catch {
        $sw.Stop()
        return [PSCustomObject]@{
            Ok              = $false
            Skipped         = $false
            InDomain        = [bool]$envStatus.InDomain
            DcReachable     = [bool]$envStatus.DcReachable
            Mode            = "Erreur"
            ModeLabel       = "Erreur Audit AD"
            DomainName      = [string]$envStatus.DomainName
            DomainDn        = ""
            Timestamp       = $horo
            DurationMs      = [int]$sw.ElapsedMilliseconds
            PageSize        = $PageSize
            Environment     = $envStatus
            Dataset         = $null
            Tier0Graph      = [PSCustomObject]@{ Nodes = @(); Edges = @(); Paths = @(); DirectPathCount = 0; TotalPathCount = 0; TargetsInspected = @(); HasTier0Exposure = $false }
            Tier0Paths      = @()
            Findings        = @()
            Score           = $null
            IdentityScore   = $null
            GlobalScore     = $null
            Tier0CapActive  = $false
            Summary         = "Erreur lors de l'audit AD : $($_.Exception.Message)"
            Error           = $_.Exception.Message
        }
    }
}
