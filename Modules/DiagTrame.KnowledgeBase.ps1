# ==============================================================================
# DIAGTRAME ENTERPRISE - Module Base de Connaissances (DiagTrame.KnowledgeBase.ps1)
# ==============================================================================
# Pattern Repository pur (0 dependance WPF) pour pannes-db.json :
#   - Chargement differe (Lazy Loading) + cache memoire pre-indexe (Unicode FormD)
#   - Get-DiagTrameKnowledgeItems   : Lecture et filtrage par categorie
#   - Search-DiagTrameKnowledge     : Recherche rapide symptome / mot-cle / codes erreur / RAG
#   - Add-DiagTrameKnowledgeItem    : Ajout securise avec validation (DiagTrame.Validation) & logs
# ==============================================================================

$script:DiagTrameKbCache      = $null
$script:DiagTrameKbNormIndex  = $null
$script:DiagTrameKbCachePath  = ""
$script:DiagTrameKbCacheMtime = [datetime]::MinValue

function Write-DiagTrameKbLog {
    param(
        [ValidateSet("INFO", "WARN", "ERROR")][string]$Level = "INFO",
        [string]$Message = ""
    )
    if (Test-Path "Function:\Write-DiagTrameLog") {
        try { Write-DiagTrameLog -Level $Level -Module "KnowledgeBase" -Message $Message } catch {}
    }
}

function Clear-DiagTrameKnowledgeCache {
    $script:DiagTrameKbCache      = $null
    $script:DiagTrameKbNormIndex  = $null
    $script:DiagTrameKbCachePath  = ""
    $script:DiagTrameKbCacheMtime = [datetime]::MinValue
}

function ConvertTo-DiagTrameKbNormalizedText {
    param([string]$Text = "")
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    try {
        $formD = $Text.Normalize([System.Text.NormalizationForm]::FormD)
        $sb = New-Object System.Text.StringBuilder($formD.Length)
        foreach ($ch in $formD.ToCharArray()) {
            $cat = [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch)
            if ($cat -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
                [void]$sb.Append($ch)
            }
        }
        return ($sb.ToString().ToLowerInvariant() -replace '\s+', ' ').Trim()
    } catch {
        return ($Text.ToLowerInvariant() -replace '\s+', ' ').Trim()
    }
}

function Resolve-DiagTrameKnowledgeDbPath {
    param([string]$DbPath = "")

    if (-not [string]::IsNullOrWhiteSpace($DbPath)) {
        return $DbPath.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($script:CheminDbPannes) -and (Test-Path -LiteralPath $script:CheminDbPannes)) {
        return $script:CheminDbPannes
    }
    if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
        $c1 = Join-Path -Path (Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "_Sources") -ChildPath "Data") -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c1) { return $c1 }
        $c2 = Join-Path -Path $script:AppRoot -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c2) { return $c2 }
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $srcDir = Split-Path -Parent $PSScriptRoot
        $c3 = Join-Path -Path (Join-Path -Path $srcDir -ChildPath "Data") -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c3) { return $c3 }
        $c4 = Join-Path -Path $srcDir -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c4) { return $c4 }
    }
    return ""
}

function Get-DiagTrameKnowledgeItems {
    param(
        [string]$DbPath = "",
        [string]$Category = "",
        [switch]$ForceReload
    )

    $resolvedPath = Resolve-DiagTrameKnowledgeDbPath -DbPath $DbPath
    if ([string]::IsNullOrWhiteSpace($resolvedPath) -or (-not (Test-Path -LiteralPath $resolvedPath))) {
        if (-not [string]::IsNullOrWhiteSpace($resolvedPath)) {
            Write-DiagTrameKbLog -Level WARN -Message "Base pannes-db.json introuvable : $resolvedPath"
        }
        return @()
    }

    $needLoad = $ForceReload -or ($null -eq $script:DiagTrameKbCache) -or ($script:DiagTrameKbCachePath -ne $resolvedPath)
    $mtime = [datetime]::MinValue
    try {
        $fi = Get-Item -LiteralPath $resolvedPath -ErrorAction Stop
        $mtime = $fi.LastWriteTimeUtc
        if (-not $needLoad -and $script:DiagTrameKbCacheMtime -ne $mtime) {
            $needLoad = $true
        }
    } catch {
        Write-DiagTrameKbLog -Level WARN -Message "Stat pannes-db.json echoue ($resolvedPath) : $($_.Exception.Message)"
    }

    if ($needLoad) {
        try {
            $raw    = [System.IO.File]::ReadAllText($resolvedPath, [System.Text.Encoding]::UTF8)
            $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
            $flat   = New-Object System.Collections.Generic.List[object]
            foreach ($item in @($parsed)) {
                if ($item -is [System.Array] -or $item -is [System.Collections.IList]) {
                    foreach ($sub in $item) {
                        if ($null -ne $sub -and $sub.PSObject.Properties["id"]) { $flat.Add($sub) }
                    }
                } elseif ($null -ne $item -and $item.PSObject.Properties["id"]) {
                    $flat.Add($item)
                }
            }
            $arrFlat = $flat.ToArray()
            $idxList = New-Object System.Collections.Generic.List[object]
            foreach ($fItem in $arrFlat) {
                $tN   = ConvertTo-DiagTrameKbNormalizedText -Text "$($fItem.id) $($fItem.categorie) $($fItem.titre)"
                $cN   = ConvertTo-DiagTrameKbNormalizedText -Text "$($fItem.symptomes) $($fItem.cause) $($fItem.explication_simple)"
                $sN   = ConvertTo-DiagTrameKbNormalizedText -Text "$($fItem.solution) $($fItem.commande_cle) $($fItem.verification)"
                $catN = ConvertTo-DiagTrameKbNormalizedText -Text ([string]$fItem.categorie)
                $idxList.Add([PSCustomObject]@{
                    Fiche  = $fItem
                    CatN   = $catN
                    TitleN = $tN
                    CauseN = $cN
                    SolN   = $sN
                    BlobN  = "$tN $cN $sN"
                })
            }
            $script:DiagTrameKbCache      = $arrFlat
            $script:DiagTrameKbNormIndex  = $idxList.ToArray()
            $script:DiagTrameKbCachePath  = $resolvedPath
            $script:DiagTrameKbCacheMtime = $mtime
            Write-DiagTrameKbLog -Level INFO -Message "Base de connaissances chargee en cache ($($arrFlat.Count) fiches, $resolvedPath)."
        } catch {
            Write-DiagTrameKbLog -Level ERROR -Message "Lecture/parsing pannes-db.json echoue ($resolvedPath) : $($_.Exception.Message)"
            return @()
        }
    }

    $items = @($script:DiagTrameKbCache)
    if (-not [string]::IsNullOrWhiteSpace($Category) -and $Category.Trim() -ine "Toutes") {
        $catFilterN = ConvertTo-DiagTrameKbNormalizedText -Text $Category
        $filtered = New-Object System.Collections.Generic.List[object]
        for ($i = 0; $i -lt $items.Count; $i++) {
            $cVal = if ($script:DiagTrameKbNormIndex -and $i -lt $script:DiagTrameKbNormIndex.Count) {
                $script:DiagTrameKbNormIndex[$i].CatN
            } else {
                ConvertTo-DiagTrameKbNormalizedText -Text ([string]$items[$i].categorie)
            }
            if ($cVal -eq $catFilterN -or $cVal.Contains($catFilterN)) {
                $filtered.Add($items[$i])
            }
        }
        return $filtered.ToArray()
    }
    return $items
}

function Search-DiagTrameKnowledge {
    param(
        [string]$Query = "",
        [string]$Category = "",
        [string[]]$ErrorCodes = @(),
        [int]$TopK = 5,
        [string]$DbPath = "",
        [switch]$Compact,
        [switch]$FallbackToFirst
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $db = @(Get-DiagTrameKnowledgeItems -DbPath $DbPath)
    if ($db.Count -eq 0) {
        $sw.Stop()
        return [PSCustomObject]@{
            TotalDbCount = 0
            MatchCount   = 0
            ElapsedMs    = [int]$sw.ElapsedMilliseconds
            Matches      = @()
            ContextText  = ""
        }
    }

    $catFilterN = if (-not [string]::IsNullOrWhiteSpace($Category) -and $Category.Trim() -ine "Toutes") {
        ConvertTo-DiagTrameKbNormalizedText -Text $Category
    } else { "" }

    $seedParts = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Query)) { $seedParts.Add($Query) }
    foreach ($ec in @($ErrorCodes)) {
        if (-not [string]::IsNullOrWhiteSpace($ec)) { $seedParts.Add($ec.Trim()) }
    }
    $fullQuery = ($seedParts -join " ").Trim()
    $qNorm     = ConvertTo-DiagTrameKbNormalizedText -Text $fullQuery

    # Cas requete vide : retourne les fiches (filtrees par categorie si precise)
    if ([string]::IsNullOrWhiteSpace($qNorm)) {
        $topN = [Math]::Max(1, [Math]::Min(100, $TopK))
        $pool = if (-not [string]::IsNullOrWhiteSpace($catFilterN)) {
            @(Get-DiagTrameKnowledgeItems -DbPath $DbPath -Category $Category)
        } else {
            $db
        }
        $pickedEmpty = @($pool | Select-Object -First $topN | ForEach-Object { [PSCustomObject]@{ Score = 0; Fiche = $_ } })
        $sw.Stop()
        return [PSCustomObject]@{
            TotalDbCount = $db.Count
            MatchCount   = $pool.Count
            ElapsedMs    = [int]$sw.ElapsedMilliseconds
            Matches      = $pickedEmpty
            ContextText  = ""
        }
    }

    # Table de synonymes terrain Entreprise / PME Workgroup / AD
    $synonymRules = @(
        @{ Pattern = 'imprimante|impression|imprimer|spouleur|print';                     Add = @("spooler","imprimante","impression","file","attente") },
        @{ Pattern = 'lent|lenteur|rame|fige|freeze|bloque|ralenti|lag';                  Add = @("cpu","ram","disque","tiworker","wmi","demarrage","processus","ost","lenteur") },
        @{ Pattern = 'ecran bleu|crash|plantage|bsod|bugcheck|redemarre|reboot';          Add = @("bsod","bugcheck","minidump","1001","41","kernel","crash") },
        @{ Pattern = 'wifi|wi-fi|internet|reseau|connexion|deconnexion|debit|apipa';      Add = @("dns","dhcp","passerelle","wlan","apipa","proxy","vlan","1014","445") },
        @{ Pattern = 'domaine|ad|active directory|gpo|kerberos|session|verrouille|login'; Add = @("ad","kerberos","4740","gpo","gpupdate","dc","ldap","lockout","netlogon") },
        @{ Pattern = 'workgroup|partage|smb|smbv1|rdp|bureau a distance|3389|445';        Add = @("smb","445","partage","rdp","3389","pare-feu","public","prive","workgroup") },
        @{ Pattern = 'defender|antivirus|bitlocker|chiffrement|pare-feu|firewall|tpm';    Add = @("defender","bitlocker","pare-feu","firewall","securite","tpm","chiffrement") },
        @{ Pattern = 'mail|mails|courrier|outlook|teams|office|onedrive|m365|365';        Add = @("m365","outlook","ost","wam","onedrive","auth","entra") },
        @{ Pattern = 'pilote|driver|peripherique|gpu|audio|usb|triangle|pnp';             Add = @("pilote","pnp","driver","peripherique","code","4101","43","28","10") },
        @{ Pattern = 'disque|espace|sature|smart|nvme|ssd|stockage|inodes';               Add = @("disque","smart","stockage","temp","winsxs","espace","7") },
        @{ Pattern = 'update|wsus|wuauserv|mise a jour|kb|patch';                         Add = @("update","wuauserv","wsus","kb","dism","sfc") },
        @{ Pattern = 'site|web|http|nginx|apache|php|ssl|certificat|502|503|403';         Add = @("nginx","apache","php","502","503","403","certificat","ssl") }
    )

    $stopWords = @("les","des","une","pour","avec","dans","sur","par","pas","plus","est","sont","que","qui","mon","mes","vos","mais","tout","tres","bien","fait","poste","windows","client","probleme","erreur","survenu","depuis")
    $tokens = New-Object System.Collections.Generic.List[string]
    foreach ($tk in ([regex]::Split($qNorm, '[^a-z0-9_\-]+'))) {
        if ($tk.Length -ge 2 -and ($stopWords -notcontains $tk) -and (-not $tokens.Contains($tk))) {
            $tokens.Add($tk)
        }
    }
    foreach ($rule in $synonymRules) {
        if ($qNorm -match $rule.Pattern) {
            foreach ($syn in $rule.Add) {
                if (-not $tokens.Contains($syn)) { $tokens.Add($syn) }
            }
        }
    }

    # Extraction codes d'erreur exacts : Event ID, Code PnP, Hex (0x...)
    $exactEventIds = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($qNorm, '(?:event\s*id|eventid|evtid|id)\s*[:=#]?\s*(\d{2,5})\b')) {
        $v = $m.Groups[1].Value
        if (-not $exactEventIds.Contains($v)) { $exactEventIds.Add($v) }
    }
    foreach ($knownId in @("41","7","1001","1014","4101","4740","4625","6008","1219","502","503","403","445","3389","5985")) {
        if ($qNorm -match "\b$knownId\b" -and (-not $exactEventIds.Contains($knownId))) {
            $exactEventIds.Add($knownId)
        }
    }

    $exactPnpCodes = New-Object System.Collections.Generic.List[string]
    foreach ($mP in [regex]::Matches($qNorm, 'code\s*[:=#]?\s*(\d{1,2})\b')) {
        $c = $mP.Groups[1].Value
        if ($c -in @("1","10","12","18","22","28","31","43","45") -and (-not $exactPnpCodes.Contains($c))) {
            $exactPnpCodes.Add($c)
        }
    }

    $exactHexCodes = New-Object System.Collections.Generic.List[string]
    foreach ($mH in [regex]::Matches($qNorm, '0x[0-9a-f]{4,8}')) {
        $hx = $mH.Value
        if (-not $exactHexCodes.Contains($hx)) { $exactHexCodes.Add($hx) }
    }

    $usePreIndex = ($null -ne $script:DiagTrameKbNormIndex -and
        $script:DiagTrameKbNormIndex.Count -eq $db.Count -and
        $null -ne $script:DiagTrameKbCache -and
        $script:DiagTrameKbCache.Count -eq $db.Count)

    $scored = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $db.Count; $i++) {
        $f = $db[$i]
        if ($usePreIndex) {
            $eIdx   = $script:DiagTrameKbNormIndex[$i]
            $catN   = $eIdx.CatN
            $titleN = $eIdx.TitleN
            $causeN = $eIdx.CauseN
            $solN   = $eIdx.SolN
            $blobN  = $eIdx.BlobN
        } else {
            $catN   = ConvertTo-DiagTrameKbNormalizedText -Text ([string]$f.categorie)
            $titleN = ConvertTo-DiagTrameKbNormalizedText -Text "$($f.id) $($f.categorie) $($f.titre)"
            $causeN = ConvertTo-DiagTrameKbNormalizedText -Text "$($f.symptomes) $($f.cause) $($f.explication_simple)"
            $solN   = ConvertTo-DiagTrameKbNormalizedText -Text "$($f.solution) $($f.commande_cle) $($f.verification)"
            $blobN  = "$titleN $causeN $solN"
        }

        if (-not [string]::IsNullOrWhiteSpace($catFilterN)) {
            if ($catN -ne $catFilterN -and (-not $catN.Contains($catFilterN))) { continue }
        }

        $score = 0
        $idN = ([string]$f.id).ToLowerInvariant()
        foreach ($tk in $tokens) {
            if ($idN -eq $tk)              { $score += 40 }
            elseif ($titleN.Contains($tk)) { $score += 5 }
            elseif ($causeN.Contains($tk)) { $score += 2 }
            elseif ($solN.Contains($tk))   { $score += 1 }
        }
        foreach ($evId in $exactEventIds) {
            if ($blobN -match "\b$([regex]::Escape($evId))\b") { $score += 30 }
        }
        foreach ($pCode in $exactPnpCodes) {
            if ($blobN -match "code\s*$([regex]::Escape($pCode))\b") { $score += 28 }
            elseif ($blobN -match 'pilote|pnp|win32_pnpentity|configmanagererrorcode') { $score += 16 }
        }
        foreach ($hx in $exactHexCodes) {
            if ($blobN.Contains($hx)) { $score += 30 }
        }
        if ($score -gt 0 -and ([string]$f.gravite -eq "CRITIQUE")) {
            $score += 1
        }
        if ($score -gt 0) {
            $scored.Add([PSCustomObject]@{ Score = $score; Fiche = $f })
        }
    }

    $topN = [Math]::Max(1, [Math]::Min(25, $TopK))
    $picked = if ($scored.Count -gt 0) {
        @($scored | Sort-Object Score -Descending | Select-Object -First $topN)
    } elseif ($FallbackToFirst) {
        @($db | Select-Object -First $topN | ForEach-Object { [PSCustomObject]@{ Score = 0; Fiche = $_ } })
    } else {
        @()
    }

    $lines = New-Object System.Collections.Generic.List[string]
    if ($picked.Count -gt 0) {
        $lines.Add("=== RAG LOCAL pannes-db.json ($($picked.Count)/$($db.Count) fiches) ===")
        foreach ($item in $picked) {
            $p      = $item.Fiche
            $actTxt = if ($p.action_auto) { [string]$p.action_auto } else { "Aucune" }
            $cauTxt = if ($p.PSObject.Properties["cause"] -and $p.cause) { [string]$p.cause } else { [string]$p.explication_simple }
            if ($Compact) {
                $cauShort = if ($cauTxt.Length -gt 130) { $cauTxt.Substring(0, 130) + "..." } else { $cauTxt }
                $solShort = if (([string]$p.solution).Length -gt 130) { ([string]$p.solution).Substring(0, 130) + "..." } else { [string]$p.solution }
                $lines.Add("- [$($p.id)][$($p.gravite)] $($p.titre) | Cause: $cauShort | Solution: $solShort | Cmd: $($p.commande_cle) | ActionAuto: $actTxt")
            } else {
                $lines.Add("- [$($p.id)] ($($p.categorie) | $($p.gravite)) $($p.titre)")
                $lines.Add("  Cause    : $cauTxt")
                $lines.Add("  Solution : $($p.solution)")
                if (-not [string]::IsNullOrWhiteSpace([string]$p.commande_cle)) {
                    $lines.Add("  Commande : $($p.commande_cle)")
                }
                if (-not [string]::IsNullOrWhiteSpace([string]$p.verification)) {
                    $lines.Add("  Verif    : $($p.verification)")
                }
                $lines.Add("  ActionAuto : $actTxt")
            }
        }
    }

    $sw.Stop()
    return [PSCustomObject]@{
        TotalDbCount = $db.Count
        MatchCount   = $scored.Count
        ElapsedMs    = [int]$sw.ElapsedMilliseconds
        Matches      = $picked
        ContextText  = ($lines -join "`r`n")
    }
}

function Add-DiagTrameKnowledgeItem {
    param(
        [string]$Titre,
        [string]$Categorie = "Système",
        [string]$Gravite = "ALERTE",
        [string]$Symptomes = "",
        [string]$Cause = "",
        [string]$Solution = "",
        [string]$CommandeCle = "",
        [string]$Verification = "",
        [string]$Id = "",
        [string]$DbPath = ""
    )

    $cleanTitre = if ($null -ne $Titre) { $Titre.Trim() } else { "" }
    $cleanSol   = if ($null -ne $Solution) { $Solution.Trim() } else { "" }
    $cleanCat   = if (-not [string]::IsNullOrWhiteSpace($Categorie)) { $Categorie.Trim() } else { "Système" }
    $cleanGrav  = if (-not [string]::IsNullOrWhiteSpace($Gravite)) { $Gravite.Trim().ToUpperInvariant() } else { "ALERTE" }
    $cleanSymp  = if (-not [string]::IsNullOrWhiteSpace($Symptomes)) { $Symptomes.Trim() } else { $cleanTitre }
    $cleanCause = if (-not [string]::IsNullOrWhiteSpace($Cause)) { $Cause.Trim() } else { $cleanSymp }
    $cleanCmd   = if ($null -ne $CommandeCle) { $CommandeCle.Trim() } else { "" }
    $cleanVerif = if ($null -ne $Verification) { $Verification.Trim() } else { "" }

    if ($cleanTitre.Length -lt 4) {
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "Le titre de la fiche est obligatoire (minimum 4 caracteres)." }
    }
    if ($cleanSol.Length -lt 4) {
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "La solution de la fiche est obligatoire (minimum 4 caracteres)." }
    }
    if ($cleanGrav -notin @("INFO", "ALERTE", "CRITIQUE")) {
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "Gravite invalide ($cleanGrav). Valeurs autorisees : INFO, ALERTE, CRITIQUE." }
    }

    # Validation securitaire via DiagTrame.Validation.ps1 si charge
    if (-not [string]::IsNullOrWhiteSpace($cleanCmd) -and (Test-Path "Function:\Test-DiagTrameCommandInput")) {
        $cmdCheck = Test-DiagTrameCommandInput -CommandText $cleanCmd
        if ($cmdCheck -and (-not $cmdCheck.IsSafe)) {
            Write-DiagTrameKbLog -Level WARN -Message "Ajout fiche refuse (commande dangereuse) : $($cmdCheck.Reason)"
            return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "Commande cle refusee : $($cmdCheck.Reason)" }
        }
    }
    if (Test-Path "Function:\ConvertTo-DiagTrameSafeAiQuery") {
        $qCheck = ConvertTo-DiagTrameSafeAiQuery -Query $cleanTitre
        if ($qCheck -and (-not $qCheck.IsValid)) {
            return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "Titre invalide : $($qCheck.Reason)" }
        }
    }

    $resolvedPath = Resolve-DiagTrameKnowledgeDbPath -DbPath $DbPath
    if ([string]::IsNullOrWhiteSpace($resolvedPath)) {
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = ""; Error = "Chemin pannes-db.json introuvable." }
    }
    if ($resolvedPath -match '\.\.' -or (-not $resolvedPath.EndsWith('.json', [System.StringComparison]::OrdinalIgnoreCase))) {
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = ""; DbPath = $resolvedPath; Error = "Chemin de base JSON non conforme : $resolvedPath" }
    }

    $existing = New-Object System.Collections.Generic.List[object]
    if (Test-Path -LiteralPath $resolvedPath) {
        foreach ($e in @(Get-DiagTrameKnowledgeItems -DbPath $resolvedPath -ForceReload)) {
            $existing.Add($e)
        }
    }

    # Generation / validation de l'ID unique
    $cleanId = if (-not [string]::IsNullOrWhiteSpace($Id)) {
        (([string]$Id).Trim().ToUpperInvariant() -replace '[^A-Z0-9_]', '_')
    } else {
        $normT = (ConvertTo-DiagTrameKbNormalizedText -Text $cleanTitre).ToUpperInvariant()
        $slug  = ($normT -replace '[^A-Z0-9]+', '_').Trim('_')
        if ($slug.Length -gt 24) { $slug = $slug.Substring(0, 24).TrimEnd('_') }
        if ([string]::IsNullOrWhiteSpace($slug)) { $slug = "CUSTOM_" + (Get-Date -Format "yyyyMMdd_HHmmss") }
        "KB_$slug"
    }

    $existingIds = @($existing | ForEach-Object { ([string]$_.id).ToUpperInvariant() })
    if ($existingIds -contains $cleanId) {
        if (-not [string]::IsNullOrWhiteSpace($Id)) {
            return [PSCustomObject]@{ Ok = $false; Item = $null; Id = $cleanId; DbPath = $resolvedPath; Error = "Une fiche avec l'ID '$cleanId' existe deja." }
        }
        $cleanId = "${cleanId}_" + (Get-Date -Format "HHmmss")
    }

    $newItem = [PSCustomObject]@{
        id                 = $cleanId
        categorie          = $cleanCat
        gravite            = $cleanGrav
        titre              = $cleanTitre
        symptomes          = $cleanSymp
        cause              = $cleanCause
        explication_simple = $cleanCause
        solution           = $cleanSol
        commande_cle       = $cleanCmd
        verification       = $cleanVerif
        action_auto        = $null
    }

    $existing.Add($newItem)
    try {
        $parentDir = Split-Path -Parent $resolvedPath
        if ($parentDir -and (-not (Test-Path -LiteralPath $parentDir))) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        $jsonOut = $existing.ToArray() | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText($resolvedPath, $jsonOut, (New-Object System.Text.UTF8Encoding($false)))
        Clear-DiagTrameKnowledgeCache
        $null = Get-DiagTrameKnowledgeItems -DbPath $resolvedPath -ForceReload
        Write-DiagTrameKbLog -Level INFO -Message "Fiche ajoutee dans pannes-db.json : $cleanId ($cleanCat / $cleanGrav)."
        return [PSCustomObject]@{ Ok = $true; Item = $newItem; Id = $cleanId; DbPath = $resolvedPath; Error = "" }
    } catch {
        Write-DiagTrameKbLog -Level ERROR -Message "Echec ecriture fiche $cleanId ($resolvedPath) : $($_.Exception.Message)"
        return [PSCustomObject]@{ Ok = $false; Item = $null; Id = $cleanId; DbPath = $resolvedPath; Error = $_.Exception.Message }
    }
}
