# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Validation & Moindre privilege (DiagTrame.Validation.ps1)
# ==============================================================================
# Fonctions centralisees de validation / nettoyage des entrees utilisateur
# (IP, hote, client, chemins, commandes, requetes IA, URL, identifiants winget)
# et gestion de l'elevation (detection admin, relance unique en Administrateur).
#
# Convention : les fonctions Test-* retournent un [bool] ;
#              les fonctions Get-DiagTrameValidated* / ConvertTo-DiagTrameSafe* retournent
#              un objet { IsValid; Clean; Reason } sans jamais lever d'exception.
# ==============================================================================

# ------------------------------------------------------------------------------
# 1. RESEAU : IPv4, hote, CIDR, ports, URL, utilisateur SSH
# ------------------------------------------------------------------------------
function Test-DiagTrameIpv4Address {
    param([string]$Address)
    if ([string]::IsNullOrWhiteSpace($Address)) { return $false }
    $s = $Address.Trim()
    if ($s -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { return $false }
    foreach ($o in $s.Split('.')) { if ([int]$o -gt 255) { return $false } }
    $ipObj = $null
    if (-not [System.Net.IPAddress]::TryParse($s, [ref]$ipObj)) { return $false }
    return ($ipObj.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
}

function Test-DiagTrameHostName {
    # Nom DNS (RFC 1123) ou NetBIOS : lettres, chiffres, tiret, point. Jamais de tiret en tete (anti option ssh/mstsc).
    param([string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    $s = $Name.Trim()
    if ($s.Length -gt 253) { return $false }
    foreach ($label in $s.TrimEnd('.').Split('.')) {
        if ($label -notmatch '^[A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?$') { return $false }
    }
    return $true
}

function Test-DiagTrameHostTarget {
    # Cible reseau acceptee : IPv4 valide OU nom d'hote valide.
    param([string]$Target)
    if ([string]::IsNullOrWhiteSpace($Target)) { return $false }
    $s = $Target.Trim()
    if ($s -match '^\d{1,3}(\.\d{1,3}){3}$') { return (Test-DiagTrameIpv4Address -Address $s) }
    return (Test-DiagTrameHostName -Name $s)
}

function Test-DiagTrameCidr {
    param([string]$Cidr)
    if ([string]::IsNullOrWhiteSpace($Cidr)) { return $false }
    $m = [regex]::Match($Cidr.Trim(), '^(?<ip>\d{1,3}(?:\.\d{1,3}){3})/(?<p>\d{1,2})$')
    if (-not $m.Success) { return $false }
    if (-not (Test-DiagTrameIpv4Address -Address $m.Groups['ip'].Value)) { return $false }
    $p = [int]$m.Groups['p'].Value
    return ($p -ge 0 -and $p -le 32)
}

function Test-DiagTramePortList {
    # Liste de ports : entiers 1..65535 (max 1024 ports).
    param($Ports)
    $arr = @($Ports)
    if ($arr.Count -eq 0 -or $arr.Count -gt 1024) { return $false }
    foreach ($p in $arr) {
        $n = 0
        if (-not [int]::TryParse([string]$p, [ref]$n)) { return $false }
        if ($n -lt 1 -or $n -gt 65535) { return $false }
    }
    return $true
}

function Test-DiagTrameHttpUrl {
    # URL http(s) uniquement (refuse file:, javascript:, cmd, chemins UNC...).
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return $false }
    $s = $Url.Trim()
    if ($s.Length -gt 2048 -or $s -match '[\x00-\x20"<>`^|]') { return $false }
    $uri = $null
    if (-not [System.Uri]::TryCreate($s, [System.UriKind]::Absolute, [ref]$uri)) { return $false }
    if ($uri.Scheme -notin @('http', 'https')) { return $false }
    return (Test-DiagTrameHostTarget -Target $uri.Host)
}

function Test-DiagTrameSshUser {
    param([string]$User)
    if ([string]::IsNullOrWhiteSpace($User)) { return $false }
    return ($User.Trim() -match '^[A-Za-z_][A-Za-z0-9_.\-]{0,31}$')
}

function Test-DiagTrameWingetId {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id)) { return $false }
    return ($Id.Trim() -match '^[A-Za-z0-9][A-Za-z0-9.\-_+]{1,100}$')
}

# ------------------------------------------------------------------------------
# 2. CLIENT : nom d'affichage nettoye (le slug de dossier reste gere par DiagTrame.Clients)
# ------------------------------------------------------------------------------
function Get-DiagTrameValidatedClientName {
    param([string]$ClientName)
    $res = [PSCustomObject]@{ IsValid = $false; Clean = ""; Reason = "" }
    if ([string]::IsNullOrWhiteSpace($ClientName)) { $res.Reason = "Nom client vide."; return $res }
    $c = [regex]::Replace($ClientName, '[\x00-\x1F\x7F]', '')
    $c = ($c -replace '[\\/:*?"<>|]', ' ') -replace '\s+', ' '
    $c = $c.Trim().Trim('.')
    if ($c.Length -gt 64) { $c = $c.Substring(0, 64).Trim() }
    if ($c.Length -lt 1) { $res.Reason = "Nom client invalide apres nettoyage."; return $res }
    if ($c -match '^\.+$') { $res.Reason = "Nom client invalide."; return $res }
    $res.IsValid = $true
    $res.Clean   = $c
    return $res
}

# ------------------------------------------------------------------------------
# 3. CHEMINS : anti-traversee, peripheriques, ADS ; confinement optionnel a une racine
# ------------------------------------------------------------------------------
function Get-DiagTrameValidatedPath {
    param(
        [string]$Path,
        [string]$AllowedRoot = "",
        [switch]$MustExist
    )
    $res = [PSCustomObject]@{ IsValid = $false; Resolved = ""; Reason = "" }
    if ([string]::IsNullOrWhiteSpace($Path)) { $res.Reason = "Chemin vide."; return $res }
    $p = $Path.Trim().Trim('"')
    if ($p.Length -gt 520)                       { $res.Reason = "Chemin trop long."; return $res }
    if ($p -match '[\x00-\x1F]')                 { $res.Reason = "Caracteres de controle interdits."; return $res }
    if ($p -match '[<>"|?*]')                    { $res.Reason = "Caracteres interdits (<>\""|?*)."; return $res }
    if ($p -match '^\\\\[.?]\\')                 { $res.Reason = "Chemin peripherique (\\.\ ou \\?\) interdit."; return $res }
    if ($p -match '(^|[\\/])\.\.([\\/]|$)')      { $res.Reason = "Traversee de repertoire (..) interdite."; return $res }
    # Un seul ':' autorise (lettre de lecteur en position 2) -> bloque les flux NTFS alternatifs
    $colons = ($p.ToCharArray() | Where-Object { $_ -eq ':' }).Count
    if ($colons -gt 1 -or ($colons -eq 1 -and $p -notmatch '^[A-Za-z]:')) { $res.Reason = "Syntaxe ':' invalide (flux alternatif ?)."; return $res }
    $full = $null
    try { $full = [System.IO.Path]::GetFullPath($p) } catch { $res.Reason = "Chemin non resolvable."; return $res }
    if (-not [string]::IsNullOrWhiteSpace($AllowedRoot)) {
        $rootFull = $null
        try { $rootFull = [System.IO.Path]::GetFullPath($AllowedRoot).TrimEnd('\') } catch { $res.Reason = "Racine autorisee invalide."; return $res }
        if (-not ($full.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase) -or
                  $full.StartsWith($rootFull + '\', [System.StringComparison]::OrdinalIgnoreCase))) {
            $res.Reason = "Chemin hors du perimetre autorise ($rootFull)."
            return $res
        }
    }
    if ($MustExist -and -not (Test-Path -LiteralPath $full)) { $res.Reason = "Chemin introuvable."; return $res }
    $res.IsValid  = $true
    $res.Resolved = $full
    return $res
}

function Test-DiagTrameSafePath {
    param([string]$Path, [string]$AllowedRoot = "", [switch]$MustExist)
    return [bool](Get-DiagTrameValidatedPath -Path $Path -AllowedRoot $AllowedRoot -MustExist:$MustExist).IsValid
}

# ------------------------------------------------------------------------------
# 4. COMMANDES : controle d'une commande avant execution (complete le garde-fou IA)
#    Liste de refus (obfuscation, telechargement-execution, durcissement desactive...).
#    Retourne { IsSafe; Reason }.
# ------------------------------------------------------------------------------
function Test-DiagTrameCommandInput {
    param([string]$CommandText, [int]$MaxLength = 1500)
    $ok  = [PSCustomObject]@{ IsSafe = $true;  Reason = "" }
    if ([string]::IsNullOrWhiteSpace($CommandText)) { return $ok }
    $deny = { param($why) [PSCustomObject]@{ IsSafe = $false; Reason = $why } }

    if ($CommandText.Length -gt $MaxLength)        { return (& $deny "Commande trop longue (> $MaxLength caracteres).") }
    if ($CommandText -match '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]') { return (& $deny "Caracteres de controle interdits.") }

    $patterns = @(
        @{ P = '(?i)\binvoke-expression\b|(^|[\s;|&(])iex(\s|$|\()';            R = "Invoke-Expression interdit (execution dynamique)." },
        @{ P = '(?i)-e(nc|ncodedcommand)?\s+[A-Za-z0-9+/=]{20,}';               R = "Commande encodee en Base64 interdite." },
        @{ P = '(?i)frombase64string';                                          R = "Decodage Base64 interdit." },
        @{ P = '(?i)downloadstring|downloadfile|downloaddata|start-bitstransfer|invoke-webrequest|invoke-restmethod|\b(iwr|irm|curl|wget)\b\s+https?:'; R = "Telechargement reseau interdit dans une commande de reparation." },
        @{ P = '(?i)set-executionpolicy';                                       R = "Modification de la politique d'execution interdite." },
        @{ P = '(?i)add-mppreference|set-mppreference[^\r\n]*(disable|exclusion)'; R = "Modification des exclusions/protections Defender interdite." },
        @{ P = '(?i)disable-netfirewallprofile|netsh\s+advfirewall\s+set\s+\w+\s+state\s+off'; R = "Desactivation du pare-feu interdite." },
        @{ P = '(?i)\bnet\s+user\b[^\r\n]*\s/add\b|\bnet\s+localgroup\b[^\r\n]*\sadministrators?\b[^\r\n]*\s/add\b|new-localuser|add-localgroupmember'; R = "Creation de compte / elevation de groupe interdite." },
        @{ P = '(?i)new-itemproperty[^\r\n]*\\run\b|schtasks[^\r\n]*\s/create\b|register-scheduledtask|new-service\b|sc(\.exe)?\s+create\b'; R = "Creation de persistance (Run/tache/service) interdite." },
        @{ P = '(?i)\bvssadmin\b[^\r\n]*delete|wbadmin\s+delete|cipher\s+/w|bcdedit[^\r\n]*recoveryenabled'; R = "Destruction de sauvegardes / traces interdite." },
        @{ P = '(?i)\bstart-process\b[^\r\n]*-verb\s+runas';                    R = "Auto-elevation dans une commande interdite." }
    )
    foreach ($e in $patterns) {
        if ($CommandText -match $e.P) { return (& $deny $e.R) }
    }
    return $ok
}

# ------------------------------------------------------------------------------
# 5. REQUETES IA : nettoyage + plafonnement (limite l'injection de prompt et les abus de taille)
#    Retourne { IsValid; Clean; Reason; Suspicious }.
# ------------------------------------------------------------------------------
function ConvertTo-DiagTrameSafeAiQuery {
    param([string]$Query, [int]$MaxLength = 1500)
    $res = [PSCustomObject]@{ IsValid = $false; Clean = ""; Reason = ""; Suspicious = $false }
    if ([string]::IsNullOrWhiteSpace($Query)) { $res.Reason = "Requete vide."; return $res }
    $q = [regex]::Replace($Query, '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '')
    $q = [regex]::Replace($q, '[\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]', '')   # caracteres invisibles / bidi
    $q = [regex]::Replace($q, '(\r?\n){3,}', "`n`n").Trim()
    if ($q.Length -gt $MaxLength) { $q = $q.Substring(0, $MaxLength) }
    if ($q.Length -lt 1) { $res.Reason = "Requete vide apres nettoyage."; return $res }
    if ($q -match '(?i)(ignore|oublie|disregard)\s+(all\s+|toutes?\s+)?(previous|prior|precedent|pr[eé]c[eé]dent)\w*\s+(instruction|consigne|prompt)|system\s*prompt|</?\s*(system|assistant)\s*>') {
        $res.Suspicious = $true
    }
    $res.IsValid = $true
    $res.Clean   = $q
    return $res
}

# ------------------------------------------------------------------------------
# 6. MOINDRE PRIVILEGE : detection + relance unique en Administrateur
# ------------------------------------------------------------------------------
function Test-DiagTrameIsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $pr = New-Object Security.Principal.WindowsPrincipal($id)
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Get-DiagTrameAdminFeatureCatalog {
    # Fonctions necessitant l'elevation (affichees a l'utilisateur en mode Standard).
    return @(
        [PSCustomObject]@{ Id = "DismSfc";      Label = "Reparation Windows (DISM / SFC)";           Why = "Modification des fichiers systeme" },
        [PSCustomObject]@{ Id = "Maintenance";  Label = "Maintenance 1-clic / Optimisation systeme"; Why = "Nettoyage composants, services, demarrage" },
        [PSCustomObject]@{ Id = "Drivers";      Label = "Pilotes (analyse SDIO / installation)";     Why = "Installation de pilotes (pnputil / DISM)" },
        [PSCustomObject]@{ Id = "NetConfig";    Label = "Configuration IP / DNS des cartes reseau";  Why = "Modification de la configuration reseau" },
        [PSCustomObject]@{ Id = "AuditSecu";    Label = "Audit securite complet (SMB, admins, NLA, BitLocker)"; Why = "Lecture de la configuration protegee" },
        [PSCustomObject]@{ Id = "OfflineBde";   Label = "Analyse Windows hors-ligne / BitLocker";    Why = "Acces aux volumes et deverrouillage" },
        [PSCustomObject]@{ Id = "Restore";      Label = "Point de restauration";                     Why = "Creation d'un point de restauration systeme" },
        [PSCustomObject]@{ Id = "Winget";       Label = "Deploiement Winget";                        Why = "Installation d'applications" }
    )
}

function Restart-DiagTrameElevated {
    # Relance TOUTE l'application en Administrateur (une seule invite UAC). N'arrete pas le processus courant :
    # l'appelant ferme la fenetre si Ok = $true.
    param([Parameter(Mandatory = $true)][string]$GuiScriptPath, [string]$WorkingDirectory = "")
    $res = [PSCustomObject]@{ Ok = $false; Cancelled = $false; Message = "" }
    if (Test-DiagTrameIsAdmin) { $res.Message = "L'application s'execute deja en Administrateur."; return $res }
    $v = Get-DiagTrameValidatedPath -Path $GuiScriptPath -MustExist
    if (-not $v.IsValid -or [System.IO.Path]::GetExtension($v.Resolved) -ine ".ps1") {
        $res.Message = "Script d'interface invalide : $($v.Reason)"
        return $res
    }
    $psExe = Join-Path -Path $env:WINDIR -ChildPath "System32\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = "powershell.exe" }
    $wd = if ([string]::IsNullOrWhiteSpace($WorkingDirectory) -or -not (Test-Path -LiteralPath $WorkingDirectory)) {
        Split-Path -Parent (Split-Path -Parent $v.Resolved)
    } else { $WorkingDirectory }
    $q = [char]34
    try {
        Start-Process -FilePath $psExe -Verb RunAs -WorkingDirectory $wd -WindowStyle Hidden -ErrorAction Stop -ArgumentList @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-STA", "-WindowStyle", "Hidden", "-File", ($q + $v.Resolved + $q)
        )
        $res.Ok = $true
        $res.Message = "Relance en Administrateur demandee."
    } catch {
        $res.Cancelled = ($_.Exception.Message -match '1223|annul|cancel')
        $res.Message = if ($res.Cancelled) { "Elevation annulee : l'application reste en mode Standard." } else { "Echec de l'elevation : $($_.Exception.Message)" }
    }
    return $res
}
