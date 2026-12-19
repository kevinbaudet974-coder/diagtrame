# ==============================================================================
# DIAGTRAME ENTERPRISE — Moteur IA Transversal & RAG Local (v8.3)
# Fichier : _Sources\Modules\DiagTrame.AI.ps1
# ==============================================================================
# Moteur IA partage base sur Invoke-DiagTrameAi (passerelle JSON unifiee).
# Charge par dot-sourcing depuis Trousse-Diag-GUI.ps1 ou utilisable en autonome.
#
# Fonctions principales :
#   - Get-DiagTrameAiContext        : Construit un contexte synthetique compact de session
#   - Get-DiagTrameAiPannesDb       : Charge et met en cache pannes-db.json
#   - Search-DiagTrameRagPannes     : Filtrage RAG local rapide sur pannes-db.json (symptomes + codes erreur)
#   - Invoke-AiTroubleshooting    : Recherche de panne + causes probables + verifications
#   - Invoke-AiRepairPlan         : Etapes de reparation sures + commandes verifiees + rollback
#   - Invoke-AiDualReport         : Genere 2 blocs distincts :
#                                   1) Synthese Client / Direction vulgarisee avec score /100
#                                   2) Annexe Technique Admin N2/N3
# ==============================================================================

$script:DiagTrameAiPannesCache      = $null
$script:DiagTrameAiPannesCachePath  = ""
$script:DiagTrameAiPannesCacheMtime = [DateTime]::MinValue
$script:DiagTrameAiPannesNormIndex  = $null
$script:DiagTrameAiEngineCfgCache      = $null
$script:DiagTrameAiEngineCfgCachePath  = ""
$script:DiagTrameAiEngineCfgCacheMtime = [DateTime]::MinValue
$script:DiagTrameLlamaCapsCache        = @{}

# ------------------------------------------------------------------------------
# 0. EVOLUTIVITE MOTEUR IA LOCAL (_IA\ai-engine.json + AUTO-DETECTION TAILLE/RAM)
# ------------------------------------------------------------------------------
function Get-DiagTrameAiEngineDefaultConfig {
    return [PSCustomObject]@{
        schema_version = 1
        SourcePath     = "(embedded-default)"
        engine         = [PSCustomObject]@{
            binaries                  = @("llama-server.exe", "llama.exe")
            port                      = 11435
            min_free_ram_autostart_gb = 8.0
            max_threads               = 8
            ctx_by_ram_gb             = @(
                [PSCustomObject]@{ min_free_gb = 12.0; ctx_size = 4096 },
                [PSCustomObject]@{ min_free_gb = 0.0;  ctx_size = 2048 }
            )
            base_args                 = @("-np", "1", "--no-warmup", "--cache-prompt")
            optional_args             = @(
                [PSCustomObject]@{ flag = "--reasoning-budget";   args = @("--reasoning-budget", "0");   only_dialects = @("qwen3") },
                [PSCustomObject]@{ flag = "-ctk";                 args = @("-ctk", "q8_0", "-ctv", "q8_0"); only_dialects = @() },
                [PSCustomObject]@{ flag = "--prio";               args = @("--prio", "-1");              only_dialects = @() },
                [PSCustomObject]@{ flag = "--sleep-idle-seconds"; args = @("--sleep-idle-seconds", "300"); only_dialects = @() }
            )
        }
        lan            = [PSCustomObject]@{
            default_url   = "http://127.0.0.1:11434/v1/chat/completions"
            default_model = "local"
        }
        selection      = [PSCustomObject]@{
            preferred_model      = ""
            ram_overhead_factor  = 1.45
            ram_headroom_gb      = 2.0
            profiles_max_size_gb = [PSCustomObject]@{
                Fast     = 1.8
                Balanced = 4.2
                Precise  = 8.5
            }
        }
        dialects       = @(
            [PSCustomObject]@{ id = "qwen3";   match = "(?i)qwen\s*3"; append_no_think = $true;  enable_thinking_false = $true  },
            [PSCustomObject]@{ id = "default"; match = ".*";           append_no_think = $false; enable_thinking_false = $false }
        )
        task_budgets   = [PSCustomObject]@{
            summary     = 200
            guided_diag = 800
            correlation = 320
            dual_report = 420
            remediation = 600
        }
        catalog        = @(
            [PSCustomObject]@{
                id    = "compact"
                label = "Modele Compact 1.5B (~1,1 Go — Q4_K_M)"
                repo  = "Qwen/Qwen2.5-1.5B-Instruct-GGUF"
                file  = "qwen2.5-1.5b-instruct-q4_k_m.gguf"
                url   = "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"
            },
            [PSCustomObject]@{
                id    = "balanced"
                label = "Modele Equilibre 4B (~2,7 Go — Q4_K_M)"
                repo  = "unsloth/Qwen3.5-4B-GGUF"
                file  = "Qwen3.5-4B-Q4_K_M.gguf"
                url   = "https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/resolve/main/Qwen3.5-4B-Q4_K_M.gguf"
            },
            [PSCustomObject]@{
                id    = "precise"
                label = "Modele Precis 9B (~5,6 Go — Q4_K_M)"
                repo  = "Abiray/Qwen3.5-9B-abliterated-GGUF"
                file  = "Qwen3.5-9B-abliterated-Q4_K_M.gguf"
                url   = "https://huggingface.co/Abiray/Qwen3.5-9B-abliterated-GGUF/resolve/main/Qwen3.5-9B-abliterated-Q4_K_M.gguf"
            }
        )
    }
}

function Get-DiagTrameAiEngineConfig {
    param(
        [string]$IaDir = "",
        [string]$SourcesDir = "",
        [string]$ConfigPathOverride = "",
        [switch]$ForceReload
    )

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($ConfigPathOverride)) {
        $candidates.Add($ConfigPathOverride)
    }
    $effIaDir = if (-not [string]::IsNullOrWhiteSpace($IaDir)) {
        $IaDir
    } elseif ($script:IaDir) {
        [string]$script:IaDir
    } elseif ($script:AppRoot) {
        Join-Path -Path $script:AppRoot -ChildPath "_IA"
    } elseif ($PSScriptRoot) {
        Join-Path -Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) -ChildPath "_IA"
    } else { "" }

    $effSrcDir = if (-not [string]::IsNullOrWhiteSpace($SourcesDir)) {
        $SourcesDir
    } elseif ($script:SourcesDir) {
        [string]$script:SourcesDir
    } elseif ($script:AppRoot) {
        Join-Path -Path $script:AppRoot -ChildPath "_Sources"
    } elseif ($PSScriptRoot) {
        Split-Path -Parent $PSScriptRoot
    } else { "" }

    if (-not [string]::IsNullOrWhiteSpace($effIaDir))  { $candidates.Add((Join-Path -Path $effIaDir  -ChildPath "ai-engine.json")) }
    if (-not [string]::IsNullOrWhiteSpace($effSrcDir)) { $candidates.Add((Join-Path -Path (Join-Path -Path $effSrcDir -ChildPath "Data") -ChildPath "ai-engine.default.json")); $candidates.Add((Join-Path -Path $effSrcDir -ChildPath "ai-engine.default.json")) }

    $resolved = ""
    foreach ($c in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($c) -and (Test-Path -LiteralPath $c -PathType Leaf)) {
            $resolved = $c
            break
        }
    }

    if ([string]::IsNullOrWhiteSpace($resolved)) {
        return (Get-DiagTrameAiEngineDefaultConfig)
    }

    try {
        $fi = Get-Item -LiteralPath $resolved -ErrorAction Stop
        if (-not $ForceReload -and $null -ne $script:DiagTrameAiEngineCfgCache -and
            $script:DiagTrameAiEngineCfgCachePath -eq $resolved -and
            $script:DiagTrameAiEngineCfgCacheMtime -eq $fi.LastWriteTimeUtc) {
            return $script:DiagTrameAiEngineCfgCache
        }
        $raw    = [System.IO.File]::ReadAllText($resolved, [System.Text.Encoding]::UTF8)
        $parsed = $raw | ConvertFrom-Json -ErrorAction Stop
        $def    = Get-DiagTrameAiEngineDefaultConfig

        # Fusion defensive avec les valeurs par defaut pour qu'un JSON partiel reste 100 % valide
        if (-not $parsed.PSObject.Properties["engine"] -or $null -eq $parsed.engine) {
            $parsed | Add-Member -NotePropertyName "engine" -NotePropertyValue $def.engine -Force
        } else {
            foreach ($p in @("binaries","port","min_free_ram_autostart_gb","max_threads","ctx_by_ram_gb","base_args","optional_args")) {
                if (-not $parsed.engine.PSObject.Properties[$p] -or $null -eq $parsed.engine.$p) {
                    $parsed.engine | Add-Member -NotePropertyName $p -NotePropertyValue $def.engine.$p -Force
                }
            }
        }
        if (-not $parsed.PSObject.Properties["lan"] -or $null -eq $parsed.lan) {
            $parsed | Add-Member -NotePropertyName "lan" -NotePropertyValue $def.lan -Force
        }
        if (-not $parsed.PSObject.Properties["selection"] -or $null -eq $parsed.selection) {
            $parsed | Add-Member -NotePropertyName "selection" -NotePropertyValue $def.selection -Force
        } else {
            foreach ($p in @("preferred_model","ram_overhead_factor","ram_headroom_gb","profiles_max_size_gb")) {
                if (-not $parsed.selection.PSObject.Properties[$p] -or $null -eq $parsed.selection.$p) {
                    $parsed.selection | Add-Member -NotePropertyName $p -NotePropertyValue $def.selection.$p -Force
                }
            }
        }
        if (-not $parsed.PSObject.Properties["dialects"] -or $null -eq $parsed.dialects -or @($parsed.dialects).Count -eq 0) {
            $parsed | Add-Member -NotePropertyName "dialects" -NotePropertyValue $def.dialects -Force
        }
        if (-not $parsed.PSObject.Properties["task_budgets"] -or $null -eq $parsed.task_budgets) {
            $parsed | Add-Member -NotePropertyName "task_budgets" -NotePropertyValue $def.task_budgets -Force
        }
        if (-not $parsed.PSObject.Properties["catalog"] -or $null -eq $parsed.catalog) {
            $parsed | Add-Member -NotePropertyName "catalog" -NotePropertyValue $def.catalog -Force
        }
        $parsed | Add-Member -NotePropertyName "SourcePath" -NotePropertyValue $resolved -Force

        $script:DiagTrameAiEngineCfgCache      = $parsed
        $script:DiagTrameAiEngineCfgCachePath  = $resolved
        $script:DiagTrameAiEngineCfgCacheMtime = $fi.LastWriteTimeUtc
        return $parsed
    } catch {
        if (Test-Path "Function:\Write-DiagTrameLog") {
            Write-DiagTrameLog -Level WARN -Module "IA" -Message "Lecture config IA ($resolved) echouee — repli defaut : $($_.Exception.Message)"
        }
        return (Get-DiagTrameAiEngineDefaultConfig)
    }
}

function Resolve-DiagTrameAiDialect {
    param(
        [string]$ModelName = "",
        $EngineConfig = $null
    )
    $cfg = if ($null -ne $EngineConfig) { $EngineConfig } else { Get-DiagTrameAiEngineConfig }
    $nameClean = if ([string]::IsNullOrWhiteSpace($ModelName)) { "" } else { [System.IO.Path]::GetFileName($ModelName) }

    if ($cfg -and $cfg.PSObject.Properties["dialects"] -and $cfg.dialects) {
        foreach ($d in @($cfg.dialects)) {
            if ($null -eq $d -or [string]::IsNullOrWhiteSpace([string]$d.match)) { continue }
            $matched = $false
            try { $matched = ($nameClean -match [string]$d.match) } catch { $matched = $false }
            if ($matched) {
                return [PSCustomObject]@{
                    Id                  = if ($d.PSObject.Properties["id"] -and $d.id) { [string]$d.id } else { "default" }
                    AppendNoThink       = if ($d.PSObject.Properties["append_no_think"]) { [bool]$d.append_no_think } else { $false }
                    EnableThinkingFalse = if ($d.PSObject.Properties["enable_thinking_false"]) { [bool]$d.enable_thinking_false } else { $false }
                }
            }
        }
    }
    return [PSCustomObject]@{ Id = "default"; AppendNoThink = $false; EnableThinkingFalse = $false }
}

function Select-DiagTrameBestGgufModel {
    param(
        [string]$IaDir = "",
        [double]$FreeRamGb = 0.0,
        [object[]]$CandidateFiles = $null,
        [ValidateSet("", "Fast", "Balanced", "Precise")]
        [string]$ProfileName = "",
        $EngineConfig = $null
    )

    $cfg = if ($null -ne $EngineConfig) { $EngineConfig } else { Get-DiagTrameAiEngineConfig -IaDir $IaDir }
    $files = @()
    if ($null -ne $CandidateFiles) {
        $files = @($CandidateFiles | Where-Object { $null -ne $_ })
    } elseif (-not [string]::IsNullOrWhiteSpace($IaDir)) {
        $seen = @{}
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($d in @($IaDir, (Join-Path -Path $IaDir -ChildPath "models"))) {
            if (Test-Path -LiteralPath $d -ErrorAction SilentlyContinue) {
                foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter "*.gguf" -File -ErrorAction SilentlyContinue)) {
                    $k = $f.FullName.ToLowerInvariant()
                    if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $list.Add($f) }
                }
            }
        }
        $files = @($list.ToArray())
    }
    if ($files.Count -eq 0) { return $null }
    $sortedAsc = @($files | Sort-Object Length, Name)
    if ($sortedAsc.Count -eq 1) { return $sortedAsc[0] }

    $selCfg   = if ($cfg -and $cfg.PSObject.Properties["selection"]) { $cfg.selection } else { $null }
    $prefName = if ($selCfg -and $selCfg.PSObject.Properties["preferred_model"] -and (-not [string]::IsNullOrWhiteSpace([string]$selCfg.preferred_model))) { ([string]$selCfg.preferred_model).Trim() } else { "" }

    # 1. Override explicite via ai-engine.json (hors clic manuel sur un profil)
    if ([string]::IsNullOrWhiteSpace($ProfileName) -and (-not [string]::IsNullOrWhiteSpace($prefName))) {
        $prefHit = $sortedAsc | Where-Object { $_.Name -ieq $prefName -or ($_.PSObject.Properties["FullName"] -and $_.FullName -ieq $prefName) } | Select-Object -First 1
        if ($null -ne $prefHit) { return $prefHit }
    }

    $fastMax = 1.8; $balMax = 4.2; $precMax = 8.5
    if ($selCfg -and $selCfg.PSObject.Properties["profiles_max_size_gb"] -and $selCfg.profiles_max_size_gb) {
        $pm = $selCfg.profiles_max_size_gb
        if ($pm.PSObject.Properties["Fast"]     -and [double]$pm.Fast     -gt 0) { $fastMax = [double]$pm.Fast }
        if ($pm.PSObject.Properties["Balanced"] -and [double]$pm.Balanced -gt 0) { $balMax  = [double]$pm.Balanced }
        if ($pm.PSObject.Properties["Precise"]  -and [double]$pm.Precise  -gt 0) { $precMax = [double]$pm.Precise }
    }

    # 2. Selection par profil (taille disque en Go — independant du nom du modele)
    if (-not [string]::IsNullOrWhiteSpace($ProfileName)) {
        switch ($ProfileName) {
            "Fast" {
                $fit = @($sortedAsc | Where-Object { ([double]$_.Length / 1GB) -le $fastMax })
                if ($fit.Count -gt 0) { return $fit[$fit.Count - 1] }
                return $sortedAsc[0]
            }
            "Precise" {
                $fit = @($sortedAsc | Where-Object { ([double]$_.Length / 1GB) -le $precMax })
                if ($fit.Count -gt 0) { return $fit[$fit.Count - 1] }
                return $sortedAsc[$sortedAsc.Count - 1]
            }
            default {
                $fit = @($sortedAsc | Where-Object { ([double]$_.Length / 1GB) -le $balMax })
                if ($fit.Count -gt 0) { return $fit[$fit.Count - 1] }
                $midIdx = [int][Math]::Floor($sortedAsc.Count / 2)
                return $sortedAsc[$midIdx]
            }
        }
    }

    # 3. Selection automatique par RAM libre : plus gros modele qui tient confortablement en RAM (sans regex fragile sur le nom)
    $overhead = if ($selCfg -and $selCfg.PSObject.Properties["ram_overhead_factor"] -and [double]$selCfg.ram_overhead_factor -ge 1.0) { [double]$selCfg.ram_overhead_factor } else { 1.45 }
    $headroom = if ($selCfg -and $selCfg.PSObject.Properties["ram_headroom_gb"] -and [double]$selCfg.ram_headroom_gb -ge 0.0) { [double]$selCfg.ram_headroom_gb } else { 2.0 }

    if ($FreeRamGb -gt 0) {
        $maxFileGbForRam = ($FreeRamGb - $headroom) / $overhead
        # Sur CPU terrain : plafonne a Balanced par defaut sous 16 Go de RAM libre pour garder une latence rapide (< 8s), au-dela autorise Precise
        $tierCapGb = if ($FreeRamGb -ge 16.0) { $precMax } elseif ($FreeRamGb -ge 8.0) { $balMax } else { $fastMax }
        $effMaxGb  = [Math]::Min($maxFileGbForRam, $tierCapGb)
        $fitting   = @($sortedAsc | Where-Object { ([double]$_.Length / 1GB) -le $effMaxGb })
        if ($fitting.Count -gt 0) {
            return $fitting[$fitting.Count - 1]
        }
    }
    return $sortedAsc[0]
}

function Test-DiagTrameLlamaBinaryCapabilities {
    param(
        [string]$BinaryPath = "",
        [string]$BinaryKind = "llama-server",
        [string]$HelpTextOverride = ""
    )

    $helpText = ""
    if (-not [string]::IsNullOrWhiteSpace($HelpTextOverride)) {
        $helpText = $HelpTextOverride
    } elseif (-not [string]::IsNullOrWhiteSpace($BinaryPath) -and (Test-Path -LiteralPath $BinaryPath -PathType Leaf)) {
        try {
            $fi = Get-Item -LiteralPath $BinaryPath -ErrorAction Stop
            $cacheKey = "$($fi.FullName.ToLowerInvariant())|$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
            if ($script:DiagTrameLlamaCapsCache.ContainsKey($cacheKey)) {
                return $script:DiagTrameLlamaCapsCache[$cacheKey]
            }
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName               = $BinaryPath
            $psi.Arguments              = if ($BinaryKind -eq "llama-unified") { "serve --help" } else { "--help" }
            $psi.WorkingDirectory       = Split-Path -Parent $BinaryPath
            $psi.UseShellExecute        = $false
            $psi.CreateNoWindow         = $true
            $psi.RedirectStandardOutput = $true
            $psi.RedirectStandardError  = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            if ($null -ne $p) {
                $tOut = $p.StandardOutput.ReadToEndAsync()
                $tErr = $p.StandardError.ReadToEndAsync()
                if (-not $p.WaitForExit(2500)) {
                    try { $p.Kill() } catch {}
                }
                $sOut = if ($tOut.Wait(300)) { $tOut.Result } else { "" }
                $sErr = if ($tErr.Wait(300)) { $tErr.Result } else { "" }
                $helpText = "$sOut`n$sErr"
                try { $p.Dispose() } catch {}
            }
            $capsObj = [PSCustomObject]@{
                Probed      = (-not [string]::IsNullOrWhiteSpace($helpText))
                HelpLength  = $helpText.Length
                HelpText    = $helpText
            }
            $script:DiagTrameLlamaCapsCache[$cacheKey] = $capsObj
            return $capsObj
        } catch {}
    }

    return [PSCustomObject]@{
        Probed     = (-not [string]::IsNullOrWhiteSpace($helpText))
        HelpLength = $helpText.Length
        HelpText   = $helpText
    }
}

function Build-DiagTrameLlamaArguments {
    param(
        [Parameter(Mandatory = $true)][string]$ModelPath,
        [string]$BinaryPath = "",
        [string]$BinaryKind = "llama-server",
        [int]$Port = 0,
        [double]$FreeRamGb = 0.0,
        [int]$ThreadsOverride = 0,
        [string[]]$DisabledFlags = @(),
        $EngineConfig = $null,
        [string]$HelpTextOverride = ""
    )

    $cfg = if ($null -ne $EngineConfig) { $EngineConfig } else { Get-DiagTrameAiEngineConfig }
    $eng = $cfg.engine

    $effPort = if ($Port -gt 0) { $Port } elseif ($eng -and [int]$eng.port -gt 0) { [int]$eng.port } else { 11435 }
    $maxThr  = if ($eng -and [int]$eng.max_threads -ge 2) { [int]$eng.max_threads } else { 8 }
    $logical = [Math]::Max(1, [int][Environment]::ProcessorCount)
    $autoThr = [Math]::Max(2, [Math]::Min($maxThr, [int][Math]::Floor($logical / 2.0)))
    $threads = if ($ThreadsOverride -gt 0) { [Math]::Max(2, [Math]::Min($maxThr, [int]$ThreadsOverride)) } else { $autoThr }

    $ctxSize = 2048
    if ($eng -and $eng.ctx_by_ram_gb) {
        foreach ($rule in (@($eng.ctx_by_ram_gb) | Sort-Object { [double]$_.min_free_gb } -Descending)) {
            if ($FreeRamGb -ge [double]$rule.min_free_gb) {
                $ctxSize = [int]$rule.ctx_size
                break
            }
        }
    } elseif ($FreeRamGb -ge 12.0) {
        $ctxSize = 4096
    }

    $dialect = Resolve-DiagTrameAiDialect -ModelName $ModelPath -EngineConfig $cfg
    $caps    = Test-DiagTrameLlamaBinaryCapabilities -BinaryPath $BinaryPath -BinaryKind $BinaryKind -HelpTextOverride $HelpTextOverride
    $disSet  = @($DisabledFlags | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim().ToLowerInvariant() })

    $parts = New-Object System.Collections.Generic.List[string]
    if ($BinaryKind -eq "llama-unified") { $parts.Add("serve") }
    $parts.Add("-m")
    $parts.Add("`"$ModelPath`"")
    $parts.Add("--host"); $parts.Add("127.0.0.1")
    $parts.Add("--port"); $parts.Add([string]$effPort)
    $parts.Add("-t");     $parts.Add([string]$threads)
    $parts.Add("--ctx-size"); $parts.Add([string]$ctxSize)

    foreach ($ba in @($eng.base_args)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$ba)) { $parts.Add([string]$ba) }
    }

    $appliedOpt = New-Object System.Collections.Generic.List[string]
    foreach ($opt in @($eng.optional_args)) {
        if ($null -eq $opt -or [string]::IsNullOrWhiteSpace([string]$opt.flag)) { continue }
        $flagKey = ([string]$opt.flag).Trim()
        if ($disSet -contains $flagKey.ToLowerInvariant()) { continue }

        if ($opt.PSObject.Properties["only_dialects"] -and @($opt.only_dialects).Count -gt 0) {
            $allowedDialects = @($opt.only_dialects | ForEach-Object { ([string]$_).ToLowerInvariant() })
            if ($allowedDialects -notcontains $dialect.Id.ToLowerInvariant()) { continue }
        }
        if ($caps.Probed) {
            if ($caps.HelpText -notmatch ("(?i)(?:^|[\s,|/])" + [regex]::Escape($flagKey) + "(?:$|[\s,|=])")) {
                continue
            }
        }
        foreach ($a in @($opt.args)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$a)) { $parts.Add([string]$a) }
        }
        $appliedOpt.Add($flagKey)
    }

    return [PSCustomObject]@{
        Arguments     = ($parts -join " ")
        Port          = $effPort
        Threads       = $threads
        CtxSize       = $ctxSize
        Dialect       = $dialect
        AppliedFlags  = $appliedOpt.ToArray()
        CapabilitiesProbed = $caps.Probed
    }
}

# ------------------------------------------------------------------------------
# HELPERS INTERNES : NORMALISATION, RESOLUTION ENDPOINT & GARDE-FOUS SECURITE
# ------------------------------------------------------------------------------
function Resolve-DiagTrameAiDbPath {
    param([string]$OverrideDbPath = "")

    if (-not [string]::IsNullOrWhiteSpace($OverrideDbPath) -and (Test-Path -LiteralPath $OverrideDbPath)) {
        return $OverrideDbPath
    }
    if ($script:CheminDbPannes -and (Test-Path -LiteralPath $script:CheminDbPannes)) {
        return [string]$script:CheminDbPannes
    }
    if ($script:AppRoot) {
        $c1 = Join-Path -Path (Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "_Sources") -ChildPath "Data") -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c1) { return $c1 }
        $c2 = Join-Path -Path $script:AppRoot -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c2) { return $c2 }
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $p1 = Split-Path -Parent $PSScriptRoot
        $c3 = Join-Path -Path $p1 -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c3) { return $c3 }
        $c4 = Join-Path -Path $PSScriptRoot -ChildPath "pannes-db.json"
        if (Test-Path -LiteralPath $c4) { return $c4 }
    }
    return ""
}

function ConvertTo-DiagTrameNormalizedText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $norm = $Text.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $norm.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($ch)
        }
    }
    return $sb.ToString().ToLowerInvariant()
}

function Resolve-DiagTrameAiEndpoint {
    param(
        [int]$Port     = 0,
        [string]$Url   = "",
        [string]$Model = ""
    )

    $resPort  = if ($Port -gt 0) { $Port } elseif ($script:LlamaPort -and [int]$script:LlamaPort -gt 0) { [int]$script:LlamaPort } else { 0 }
    $resUrl   = $Url
    $resModel = $Model

    if ([string]::IsNullOrWhiteSpace($resUrl) -and (Test-Path "Function:\Get-IaEndpointConfig")) {
        try {
            $cfg = Get-IaEndpointConfig
            if ($cfg) {
                if ($cfg.PSObject.Properties["Url"]   -and (-not [string]::IsNullOrWhiteSpace([string]$cfg.Url)))   { $resUrl   = [string]$cfg.Url }
                if ($cfg.PSObject.Properties["Model"] -and [string]::IsNullOrWhiteSpace($resModel) -and (-not [string]::IsNullOrWhiteSpace([string]$cfg.Model))) { $resModel = [string]$cfg.Model }
            }
        } catch {}
    }

    if (-not [string]::IsNullOrWhiteSpace($resUrl) -and $resUrl -match ':(\d{2,5})(?:/|$)') { $uPort = [int]$Matches[1]; if ($uPort -gt 0 -and $resPort -le 0) { $resPort = $uPort } }; if ($resPort -le 0) { $detPort = 11435; try { $ls = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners(); foreach ($c in @(11435, 8080)) { if (@($ls | Where-Object { $_.Port -eq $c }).Count -gt 0) { $detPort = $c; break } } } catch {}; $resPort = $detPort }; if (-not [string]::IsNullOrWhiteSpace($resUrl) -and $resUrl -match '^https?://(?:127\.0\.0\.1|localhost):\d+') { $resUrl = "" }
    if ([string]::IsNullOrWhiteSpace($resModel)) {
        if ($script:IaMode -eq "LAN" -and (-not [string]::IsNullOrWhiteSpace($script:IaLanModel))) {
            $resModel = [string]$script:IaLanModel
        } else {
            $resModel = "local"
        }
    }

    return [PSCustomObject]@{
        Port  = $resPort
        Url   = $resUrl
        Model = $resModel
    }
}

function Get-DiagTrameAiTaskBudget {
    param(
        [ValidateSet("summary", "guided_diag", "correlation", "dual_report", "remediation")]
        [string]$TaskType = "summary",
        [int]$RequestedMaxTokens = 0,
        $Config = $null
    )

    $defaults = @{
        summary     = 200
        guided_diag = 800
        correlation = 320
        dual_report = 420
        remediation = 600
    }
    $budget = if ($defaults.ContainsKey($TaskType)) { [int]$defaults[$TaskType] } else { 200 }

    $cfg = if ($null -ne $Config) { $Config } else {
        try { Get-DiagTrameAiEngineConfig } catch { $null }
    }
    if ($cfg -and $cfg.PSObject.Properties["task_budgets"] -and $null -ne $cfg.task_budgets) {
        $tbProp = $cfg.task_budgets.PSObject.Properties[$TaskType]
        if ($tbProp -and $null -ne $tbProp.Value) {
            try {
                $cfgVal = [int]$tbProp.Value
                if ($cfgVal -ge 32) { $budget = $cfgVal }
            } catch {}
        }
    }

    # Plafond absolu securitaire CPU : 600 tokens max (200 max pour summary)
    $hardMax = if ($TaskType -eq "summary") { 200 } else { 800 }
    $taskCap = [Math]::Max(32, [Math]::Min($hardMax, $budget))
    if ($RequestedMaxTokens -gt 0) {
        return [Math]::Max(32, [Math]::Min($taskCap, $RequestedMaxTokens))
    }
    return $taskCap
}

function Invoke-DiagTrameAiGatewaySafe {
    param(
        [string]$SystemPrompt,
        [string]$UserPrompt,
        [string]$SessionContextJson = "",
        [int]$Port                  = 0,
        [string]$Url                = "",
        [string]$Model              = "",
        [ValidateSet("summary", "guided_diag", "correlation", "dual_report", "remediation")]
        [string]$TaskType           = "summary",
        [int]$MaxTokens        = 240,
        [double]$Temperature        = 0.1,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe
    )

    $ep = Resolve-DiagTrameAiEndpoint -Port $Port -Url $Url -Model $Model
    if ([string]::IsNullOrWhiteSpace($TaskType) -or $TaskType -eq "summary") {
        $boundedMaxTokens = [Math]::Max(32, [Math]::Min(200, [int]$MaxTokens))
    } else {
        $boundedMaxTokens = Get-DiagTrameAiTaskBudget -TaskType $TaskType -RequestedMaxTokens ([int]$MaxTokens)
    }
    $boundedTimeoutMs = [Math]::Max(1000, [Math]::Min(90000, [int]$TimeoutMs))

    $gwCmd = Get-Command -Name "Invoke-DiagTrameAi" -ErrorAction SilentlyContinue; if ($null -ne $gwCmd) {
        $invParams = @{
            SystemPrompt       = $SystemPrompt
            UserPrompt         = $UserPrompt
            SessionContextJson = $SessionContextJson
            Port               = $ep.Port
            Url                = $ep.Url
            Model              = $ep.Model
            TaskType           = $TaskType
            MaxTokens          = $boundedMaxTokens
            Temperature        = $Temperature
            TimeoutMs          = $boundedTimeoutMs
        }
        if ($SkipHealthProbe) { $invParams["SkipHealthProbe"] = $true }
        return (& $gwCmd @invParams)
    }

    return [PSCustomObject]@{
        Ok         = $false
        Offline    = $true
        Busy       = $false
        BlockCause = "Passerelle Invoke-DiagTrameAi non chargee"
        RawContent = ""
        Json       = $null
        Error      = "Invoke-DiagTrameAi indisponible dans cette session (bascule fallback local)."
    }
}

function Test-DiagTrameSafeRepairCommand {
    param([string]$CommandText)
    if ([string]::IsNullOrWhiteSpace($CommandText)) {
        return [PSCustomObject]@{ IsSafe = $true; Reason = "" }
    }
    # Validation d'entree centralisee (DiagTrame.Validation.ps1) : obfuscation, telechargement-execution, persistance...
    if (Test-Path "Function:\Test-DiagTrameCommandInput") {
        $inChk = Test-DiagTrameCommandInput -CommandText $CommandText
        if (-not $inChk.IsSafe) { return [PSCustomObject]@{ IsSafe = $false; Reason = $inChk.Reason } }
    }
    $dangerPatterns = @(
        @{ Pattern = '(?i)\bformat-volume\b|\bformat\s+[a-z]:';              Reason = "Formatage de volume interdit" },
        @{ Pattern = '(?i)\bclear-disk\b|\bdiskpart\b[^\r\n]*\bclean\b';     Reason = "Effacement de disque interdit" },
        @{ Pattern = '(?i)\bremove-item\b[^\r\n]*-recurse[^\r\n]*[a-z]:\\(?:\s|$|''|")'; Reason = "Suppression recursive racine interdite" },
        @{ Pattern = '(?i)\b(?:rd|rmdir|del)\s+/[sqf\s]+[a-z]:\\(?:\s|$)';   Reason = "Suppression recursive CMD racine interdite" },
        @{ Pattern = '(?i)\brm\s+-rf\s+/(?:\s|$)';                           Reason = "Suppression racine Linux interdite" },
        @{ Pattern = '(?i)\bbcdedit\b[^\r\n]*/delete\b';                     Reason = "Suppression d'entree BCD interdite" },
        @{ Pattern = '(?i)\breg\s+delete\s+hklm\\(?:system|software|sam)\b'; Reason = "Suppression de ruche registre critique interdite" },
        @{ Pattern = '(?i)\bremove-aduser\b|\bremove-adcomputer\b|\bremove-localuser\b'; Reason = "Suppression automatique de compte interdite" }
    )
    foreach ($dp in $dangerPatterns) {
        if ($CommandText -match $dp.Pattern) {
            return [PSCustomObject]@{ IsSafe = $false; Reason = $dp.Reason }
        }
    }
    return [PSCustomObject]@{ IsSafe = $true; Reason = "" }
}

# ------------------------------------------------------------------------------
# ------------------------------------------------------------------------------
# 1. CHARGEMENT CACHE & FILTRAGE RAG LOCAL (DELEGUE A DiagTrame.KnowledgeBase.ps1)
# ------------------------------------------------------------------------------
function Import-DiagTrameAiKnowledgeBase {
    if (-not (Test-Path "Function:\Search-DiagTrameKnowledge")) {
        $kbCandidates = @()
        if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
            $kbCandidates += (Join-Path -Path $PSScriptRoot -ChildPath "DiagTrame.KnowledgeBase.ps1")
        }
        if (-not [string]::IsNullOrWhiteSpace($script:ModulesDir)) {
            $kbCandidates += (Join-Path -Path $script:ModulesDir -ChildPath "DiagTrame.KnowledgeBase.ps1")
        }
        if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
            $kbCandidates += (Join-Path -Path (Join-Path -Path (Join-Path -Path $script:AppRoot -ChildPath "_Sources") -ChildPath "Modules") -ChildPath "DiagTrame.KnowledgeBase.ps1")
        }
        foreach ($kbP in $kbCandidates) {
            if ($kbP -and (Test-Path -LiteralPath $kbP)) {
                $beforeFns = @{}
                foreach ($fn in @(Get-ChildItem -Path "Function:\*" -ErrorAction SilentlyContinue)) { $beforeFns[$fn.Name] = $true }
                . $kbP
                foreach ($fn in @(Get-ChildItem -Path "Function:\*" -ErrorAction SilentlyContinue)) {
                    if (-not $beforeFns.ContainsKey($fn.Name)) {
                        Set-Item -Path ("Function:\script:" + $fn.Name) -Value $fn.ScriptBlock -Force
                    }
                }
                break
            }
        }
    }
}

function Get-DiagTrameAiPannesDb {
    param([string]$DbPath = "")

    Import-DiagTrameAiKnowledgeBase
    $resolvedPath = Resolve-DiagTrameAiDbPath -OverrideDbPath $DbPath
    if (Test-Path "Function:\Get-DiagTrameKnowledgeItems") {
        $items = @(Get-DiagTrameKnowledgeItems -DbPath $resolvedPath)
        if ($items.Count -gt 0) {
            $script:DiagTrameAiPannesCache      = $script:DiagTrameKbCache
            $script:DiagTrameAiPannesNormIndex  = $script:DiagTrameKbNormIndex
            $script:DiagTrameAiPannesCachePath  = $script:DiagTrameKbCachePath
            $script:DiagTrameAiPannesCacheMtime = $script:DiagTrameKbCacheMtime
            return $items
        }
    }
    if (Test-Path "Function:\Get-BaseDePannes") {
        try {
            $fallback = @(Get-BaseDePannes -CheminDb $resolvedPath)
            if ($fallback.Count -gt 0) { return $fallback }
        } catch {}
    }
    return @()
}

function Search-DiagTrameRagPannes {
    param(
        [string]$QueryText = "",
        [string[]]$ErrorCodes = @(),
        [int]$TopK = 3,
        [string]$DbPath = "",
        [switch]$Compact
    )

    Import-DiagTrameAiKnowledgeBase
    $resolvedPath = Resolve-DiagTrameAiDbPath -OverrideDbPath $DbPath
    if (-not (Test-Path "Function:\Search-DiagTrameKnowledge")) {
        return [PSCustomObject]@{
            TotalDbCount = 0
            MatchCount   = 0
            ElapsedMs    = 0
            Matches      = @()
            ContextText  = ""
        }
    }

    $kbRes = Search-DiagTrameKnowledge -Query $QueryText -ErrorCodes $ErrorCodes -TopK $TopK -DbPath $resolvedPath -Compact:$Compact -FallbackToFirst
    $script:DiagTrameAiPannesCache      = $script:DiagTrameKbCache
    $script:DiagTrameAiPannesNormIndex  = $script:DiagTrameKbNormIndex
    $script:DiagTrameAiPannesCachePath  = $script:DiagTrameKbCachePath
    $script:DiagTrameAiPannesCacheMtime = $script:DiagTrameKbCacheMtime
    $projected = @($kbRes.Matches | ForEach-Object {
        $f = $_.Fiche
        [PSCustomObject]@{
            Score        = $_.Score
            Id           = [string]$f.id
            Categorie    = [string]$f.categorie
            Gravite      = [string]$f.gravite
            Titre        = [string]$f.titre
            Symptomes    = [string]$f.symptomes
            Cause        = if ($f.PSObject.Properties["cause"] -and $f.cause) { [string]$f.cause } else { [string]$f.explication_simple }
            Solution     = [string]$f.solution
            CommandeCle  = [string]$f.commande_cle
            Verification = [string]$f.verification
            ActionAuto   = $f.action_auto
        }
    })

    return [PSCustomObject]@{
        TotalDbCount = $kbRes.TotalDbCount
        MatchCount   = $projected.Count
        ElapsedMs    = $kbRes.ElapsedMs
        Matches      = $projected
        ContextText  = $kbRes.ContextText
    }
}

# ------------------------------------------------------------------------------
# 2. CONSTRUCTION DU CONTEXTE SYNTHETIQUE COMPACT DE SESSION (Get-DiagTrameAiContext)
# ------------------------------------------------------------------------------
function Get-DiagTrameAiContext {
    param(
        $AuditData            = $null,
        [hashtable]$ExtraData = $null,
        [string]$Symptoms     = "",
        [int]$MaxLength       = 1800,
        [switch]$IncludeLiveSystemProbe
    )

    # 1. Detection environnement (Domaine AD vs Workgroup)
    $envMode = "Workgroup"
    $domOrWg = $env:USERDOMAIN
    if (Test-Path "Function:\Get-DiagTrameEnvironmentMode") {
        try {
            $em = Get-DiagTrameEnvironmentMode -SkipDomainProbe
            if ($em) {
                $envMode = [string]$em.Mode
                $domOrWg = [string]$em.DomainOrWorkgroup
            }
        } catch {}
    } else {
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -Property PartOfDomain, Domain, Workgroup -ErrorAction Stop | Select-Object -First 1
            if ($cs) {
                $envMode = if ($cs.PartOfDomain) { "DomainAD" } else { "Workgroup" }
                $domOrWg = if ($cs.PartOfDomain) { [string]$cs.Domain } elseif ($cs.Workgroup) { [string]$cs.Workgroup } else { [string]$cs.Domain }
            }
        } catch {}
    }

    $ctx = [ordered]@{
        poste         = $env:COMPUTERNAME
        mode          = $envMode
        domaine_ou_wg = $domOrWg
        maj_utc       = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    }

    $estimatedScore = 80
    $hasScoreSource = $false
    $critEventIds   = New-Object System.Collections.Generic.List[string]

    # 2. Donnees issues de la session GUI si disponibles
    if ($null -ne $script:LastIntegrityData) {
        $id = $script:LastIntegrityData
        if ($id.PSObject.Properties["ScoreGlobal"]) {
            $estimatedScore = [int]$id.ScoreGlobal
            $hasScoreSource = $true
        }
        $ctx["integrite"] = [ordered]@{
            score    = if ($id.PSObject.Properties["ScoreGlobal"]) { [int]$id.ScoreGlobal } else { $null }
            etat     = if ($id.PSObject.Properties["EtatLabel"])   { [string]$id.EtatLabel } else { "" }
            cpu_ram  = if ($id.BarCpuRam)   { [string]$id.BarCpuRam.Detail } else { "" }
            stockage = if ($id.BarStockage) { [string]$id.BarStockage.Detail } else { "" }
            reseau   = if ($id.BarReseau)   { [string]$id.BarReseau.Detail } else { "" }
            securite = if ($id.BarSecurite) { [string]$id.BarSecurite.Detail } else { "" }
        }
        if ($id.PSObject.Properties["DefautsMateriels"] -and @($id.DefautsMateriels).Count -gt 0) {
            $ctx["defauts_pnp"] = @($id.DefautsMateriels | Select-Object -First 4 | ForEach-Object { "$($_.Nom) (Code $($_.Code))" })
        }
        if ($id.PSObject.Properties["CriticalEvents"] -and @($id.CriticalEvents).Count -gt 0) {
            $evCompact = New-Object System.Collections.Generic.List[object]
            foreach ($ce in ($id.CriticalEvents | Select-Object -First 4)) {
                $evCompact.Add([ordered]@{ id = [int]$ce.id; type = [string]$ce.type; date = [string]$ce.date })
                $critEventIds.Add("Event ID $($ce.id)")
            }
            $ctx["critical_events"] = $evCompact.ToArray()
        }
    } elseif ($IncludeLiveSystemProbe) {
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption, BuildNumber, FreePhysicalMemory, TotalVisibleMemorySize -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($os) {
                $ramPct = if ([double]$os.TotalVisibleMemorySize -gt 0) {
                    [Math]::Round((([double]$os.TotalVisibleMemorySize - [double]$os.FreePhysicalMemory) / [double]$os.TotalVisibleMemorySize) * 100)
                } else { 0 }
                $ctx["systeme"] = [ordered]@{
                    os      = ([string]$os.Caption).Trim()
                    build   = [string]$os.BuildNumber
                    ram_pct = $ramPct
                }
            }
        } catch {}
    }

    if (-not [string]::IsNullOrWhiteSpace($script:LastDiagnosticSummary)) {
        $sDiag = ($script:LastDiagnosticSummary -replace "`r?`n", " | ").Trim()
        if ($sDiag.Length -gt 240) { $sDiag = $sDiag.Substring(0, 240) + "..." }
        $ctx["diagnostic"] = $sDiag
    }

    if ($null -ne $script:LastLiveNetTelemetry) {
        $lt = $script:LastLiveNetTelemetry
        $ctx["reseau_live"] = [ordered]@{
            gw_ok  = $lt.LiveGwOk
            dns_ok = $lt.LiveDnsOk
            nic    = [string]$lt.ActiveInterface
            dns    = [string]$lt.ActiveDns
        }
    }

    # 3. Audit parc (passe en parametre ou present dans $script:LastFleetAuditData)
    $fleetSrc = if ($null -ne $AuditData) { $AuditData } elseif ($null -ne $script:LastFleetAuditData) { $script:LastFleetAuditData } else { $null }
    if ($null -ne $fleetSrc -and $fleetSrc.PSObject.Properties["Hosts"] -and @($fleetSrc.Hosts).Count -gt 0) {
        $hostsArr  = @($fleetSrc.Hosts)
        $reachArr  = @($hostsArr | Where-Object { $_.Reachable })
        $fwOffCnt  = @($reachArr | Where-Object { $_.FirewallDisabled -and @($_.FirewallDisabled).Count -gt 0 }).Count
        $smb1Cnt   = @($reachArr | Where-Object { $_.Smb1Active }).Count
        $pubCnt    = @($reachArr | Where-Object { $_.PSObject.Properties["HasPublicProfile"] -and $_.HasPublicProfile }).Count
        $shareCnt  = @($reachArr | Where-Object { $_.PSObject.Properties["RiskyShareCount"] -and [int]$_.RiskyShareCount -gt 0 }).Count
        $rdpCrit   = @($reachArr | Where-Object { $_.PSObject.Properties["RdpExposedRisk"] -and $_.RdpExposedRisk -in @("CRITIQUE","ALERTE") }).Count
        $defBad    = @($reachArr | Where-Object { $_.PSObject.Properties["DefenderStatus"] -and $_.DefenderStatus -in @("CRITIQUE","ALERTE") }).Count
        $blOff     = @($reachArr | Where-Object { $_.PSObject.Properties["BitLockerOsStatus"] -and $_.BitLockerOsStatus -in @("NonChiffre","Suspendu") }).Count

        if ($fleetSrc.PSObject.Properties["AverageScore"] -and [int]$fleetSrc.AverageScore -gt 0) {
            $estimatedScore = if ($hasScoreSource) { [int][Math]::Round(($estimatedScore + [int]$fleetSrc.AverageScore) / 2) } else { [int]$fleetSrc.AverageScore }
            $hasScoreSource = $true
        }
        if ($fleetSrc.PSObject.Properties["EnvironmentMode"] -and (-not [string]::IsNullOrWhiteSpace([string]$fleetSrc.EnvironmentMode))) {
            $envMode = [string]$fleetSrc.EnvironmentMode
            $ctx["mode"] = $envMode
        }

        $ctx["audit_parc"] = [ordered]@{
            hotes_total      = $hostsArr.Count
            hotes_joignables = $reachArr.Count
            score_moyen      = if ($fleetSrc.PSObject.Properties["AverageScore"]) { [int]$fleetSrc.AverageScore } else { $estimatedScore }
            pare_feu_off     = $fwOffCnt
            smbv1_actifs     = $smb1Cnt
            profil_public    = $pubCnt
            partages_ouverts = $shareCnt
            rdp_expose       = $rdpCrit
            defender_alerte  = $defBad
            bitlocker_off    = $blOff
        }
    }

    if ($null -ne $script:LastAdTopologyData -and $script:LastAdTopologyData.InDomain) {
        $ctx["ad"] = [ordered]@{
            domaine = [string]$script:LastAdTopologyData.DomainName
            mode    = [string]$script:LastAdTopologyData.DomainMode
            nb_dc   = @($script:LastAdTopologyData.DomainControllers).Count
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($Symptoms)) {
        $sTrim = $Symptoms.Trim()
        if ($sTrim.Length -gt 240) { $sTrim = $sTrim.Substring(0, 240) + "..." }
        $ctx["symptomes_saisis"] = $sTrim
    }

    if ($null -ne $ExtraData -and $ExtraData.Count -gt 0) {
        $ctx["extra"] = $ExtraData
    }

    $json = "{}"
    try { $json = ($ctx | ConvertTo-Json -Depth 4 -Compress) } catch {}
    if ($MaxLength -gt 200 -and $json.Length -gt $MaxLength) {
        if ($ctx.Contains("diagnostic")) { $ctx.Remove("diagnostic") }
        try { $json = ($ctx | ConvertTo-Json -Depth 4 -Compress) } catch {}
    }
    if ($MaxLength -gt 200 -and $json.Length -gt $MaxLength) {
        $json = $json.Substring(0, $MaxLength)
    }

    return [PSCustomObject]@{
        Horodatage       = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        EnvironmentMode  = $envMode
        DomainOrWorkgroup = $domOrWg
        EstimatedScore   = [Math]::Max(0, [Math]::Min(100, $estimatedScore))
        CriticalEventSeed = ($critEventIds -join " ")
        Data             = $ctx
        ContextJson      = $json
    }
}

# ------------------------------------------------------------------------------
# 3. FONCTION IA 1 : Invoke-AiTroubleshooting (PANNE + CAUSES PROBABLES)
# ------------------------------------------------------------------------------
function Invoke-AiTroubleshooting {
    param(
        [Parameter(Mandatory = $true)][string]$Symptoms,
        [string[]]$ErrorCodes = @(),
        $Context              = $null,
        [int]$TopK            = 3,
        [string]$DbPath       = "",
        [int]$Port            = 0,
        [string]$Url          = "",
        [string]$Model        = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe
    )

    $ctxObj = if ($null -ne $Context -and $Context.PSObject.Properties["ContextJson"]) {
        $Context
    } elseif ($Context -is [string] -and (-not [string]::IsNullOrWhiteSpace($Context))) {
        [PSCustomObject]@{ ContextJson = $Context; EnvironmentMode = "Workgroup"; CriticalEventSeed = "" }
    } else {
        Get-DiagTrameAiContext -Symptoms $Symptoms
    }

    $ragSeed = ($Symptoms + " " + ($ErrorCodes -join " ") + " " + $ctxObj.CriticalEventSeed).Trim()
    $rag     = Search-DiagTrameRagPannes -QueryText $ragSeed -ErrorCodes $ErrorCodes -TopK $TopK -DbPath $DbPath -Compact

    $sysPrompt = @"
Role : Diagnostic de panne SysAdmin Windows Entreprise & PME Workgroup.
Reponds STRICTEMENT en JSON valide respectant ce schema exact :
{
  "panne_identifiee": "Titre concis de la panne la plus probable",
  "gravite": "CRITIQUE|ALERTE|INFO",
  "categorie": "Reseau|Systeme|Securite|AD|Workgroup|Stockage|Pilotes|Applications",
  "confiance_pct": 85,
  "causes_probables": ["Cause 1", "Cause 2", "Cause 3"],
  "verifications_rapides": ["Commande ou controle lecture seule 1", "Controle 2"],
  "fiches_rag": ["ID_FICHE_1"]
}
Appuie-toi prioritairement sur les fiches RAG et le contexte de session fourni.
"@

    $usrPrompt = "SYMPTOMES / CODES ERREUR : $Symptoms"
    if ($ErrorCodes -and $ErrorCodes.Count -gt 0) {
        $usrPrompt += "`nCODES EXPLICITES : $($ErrorCodes -join ', ')"
    }
    if (-not [string]::IsNullOrWhiteSpace($rag.ContextText)) {
        $usrPrompt += "`n`n$($rag.ContextText)"
    }

    $aiRes = Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -SessionContextJson $ctxObj.ContextJson -Port $Port -Url $Url -Model $Model -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe

    $j = if ($aiRes.Ok -and $null -ne $aiRes.Json) { $aiRes.Json } else { $null }; if ($null -eq $j -and $aiRes.Ok -and -not [string]::IsNullOrWhiteSpace([string]$aiRes.RawContent)) { $repJson = Repair-DiagTrameJsonText -RawText ([string]$aiRes.RawContent); if (-not [string]::IsNullOrWhiteSpace($repJson)) { try { $j = $repJson | ConvertFrom-Json -ErrorAction Stop } catch { $j = $null } } }; if ($aiRes.Ok -and $null -ne $j) {
        $panne = if ($j.PSObject.Properties["panne_identifiee"] -and $j.panne_identifiee) { [string]$j.panne_identifiee } else { "Anomalie detectee" }
        $grav  = if ($j.PSObject.Properties["gravite"] -and $j.gravite) { ([string]$j.gravite).ToUpperInvariant() } else { "ALERTE" }
        $cat   = if ($j.PSObject.Properties["categorie"] -and $j.categorie) { [string]$j.categorie } else { "Systeme" }
        $conf  = if ($j.PSObject.Properties["confiance_pct"] -and $null -ne $j.confiance_pct) { [Math]::Max(10, [Math]::Min(100, [int]$j.confiance_pct)) } else { 75 }
        $causes = if ($j.PSObject.Properties["causes_probables"] -and $j.causes_probables) { @($j.causes_probables | ForEach-Object { [string]$_ }) } else { @() }
        $verifs = if ($j.PSObject.Properties["verifications_rapides"] -and $j.verifications_rapides) { @($j.verifications_rapides | ForEach-Object { [string]$_ }) } else { @() }

        $sum = "[$grav][$cat] $panne (Confiance $conf%)`r`nCauses probables : " + ($causes -join " ; ") + "`r`nVerifications : " + ($verifs -join " ; ")
        return [PSCustomObject]@{
            Ok                   = $true
            Source               = "AI"
            Offline              = $false
            Busy                 = $false
            PanneIdentifiee      = $panne
            Gravite              = $grav
            Categorie            = $cat
            ConfiancePct         = $conf
            CausesProbables      = $causes
            VerificationsRapides = $verifs
            RagMatches           = $rag.Matches
            RagElapsedMs         = $rag.ElapsedMs
            RawJson              = $j
            Error                = ""
            SummaryText          = $sum
        }
    }

    # Repli local deterministe alimente par le RAG pannes-db.json
    $best = if (@($rag.Matches).Count -gt 0) { $rag.Matches[0] } else { $null }
    $fbPanne  = if ($best) { $best.Titre } else { "Symptome non reference : $Symptoms" }
    $fbGrav   = if ($best -and $best.Gravite) { $best.Gravite } else { "ALERTE" }
    $fbCat    = if ($best -and $best.Categorie) { $best.Categorie } else { "Diagnostic" }
    $fbConf   = if ($best -and $best.Score -ge 25) { 80 } elseif ($best -and $best.Score -gt 0) { 65 } else { 40 }
    $fbCauses = New-Object System.Collections.Generic.List[string]
    $fbVerifs = New-Object System.Collections.Generic.List[string]
    foreach ($rm in @($rag.Matches)) {
        if (-not [string]::IsNullOrWhiteSpace($rm.Cause))        { $fbCauses.Add("[$($rm.Id)] $($rm.Cause)") }
        if (-not [string]::IsNullOrWhiteSpace($rm.CommandeCle))  { $fbVerifs.Add($rm.CommandeCle) }
        elseif (-not [string]::IsNullOrWhiteSpace($rm.Verification)) { $fbVerifs.Add($rm.Verification) }
    }
    if ($fbCauses.Count -eq 0) { $fbCauses.Add("Verifier les journaux Systeme/Application (Event Viewer) et l'etat reseau/materiel.") }
    if ($fbVerifs.Count -eq 0) { $fbVerifs.Add("Get-WinEvent -LogName System -MaxEvents 20 | Where-Object { `$_.Level -le 2 }") }

    $fbSum = "[$fbGrav][$fbCat] $fbPanne (Mode RAG local, confiance $fbConf%)`r`nCauses probables : " + ($fbCauses -join " ; ")
    return [PSCustomObject]@{
        Ok                   = $true
        Source               = "FallbackLocal"
        Offline              = [bool]$aiRes.Offline
        Busy                 = [bool]$aiRes.Busy
        PanneIdentifiee      = $fbPanne
        Gravite              = $fbGrav
        Categorie            = $fbCat
        ConfiancePct         = $fbConf
        CausesProbables      = $fbCauses.ToArray()
        VerificationsRapides = $fbVerifs.ToArray()
        RagMatches           = $rag.Matches
        RagElapsedMs         = $rag.ElapsedMs
        RawJson              = $null
        Error                = [string]$aiRes.Error
        SummaryText          = $fbSum
    }
}

# ------------------------------------------------------------------------------
# 4. FONCTION IA 2 : Invoke-AiRepairPlan (ETAPES DE REPARATION SURES + COMMANDE)
# ------------------------------------------------------------------------------
function Invoke-AiRepairPlan {
    param(
        [Parameter(Mandatory = $true)]$Issue,
        $Context = $null,
        [ValidateSet("Auto", "DomainAD", "Workgroup")]
        [string]$EnvironmentMode = "Auto",
        [int]$TopK               = 3,
        [string]$DbPath          = "",
        [int]$Port               = 0,
        [string]$Url             = "",
        [string]$Model           = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe
    )

    $issueText = ""
    if ($Issue -is [string]) {
        $issueText = $Issue.Trim()
    } elseif ($Issue.PSObject.Properties["PanneIdentifiee"]) {
        $causesTxt = if ($Issue.PSObject.Properties["CausesProbables"]) { ($Issue.CausesProbables -join "; ") } else { "" }
        $issueText = "$($Issue.PanneIdentifiee) — $causesTxt"
    } else {
        $issueText = [string]$Issue
    }

    $ctxObj = if ($null -ne $Context -and $Context.PSObject.Properties["ContextJson"]) {
        $Context
    } elseif ($Context -is [string] -and (-not [string]::IsNullOrWhiteSpace($Context))) {
        [PSCustomObject]@{ ContextJson = $Context; EnvironmentMode = "Workgroup"; CriticalEventSeed = "" }
    } else {
        Get-DiagTrameAiContext -Symptoms $issueText
    }

    $modeEff = if ($EnvironmentMode -eq "Auto") { $ctxObj.EnvironmentMode } else { $EnvironmentMode }
    $rag     = Search-DiagTrameRagPannes -QueryText ($issueText + " " + $ctxObj.CriticalEventSeed) -TopK $TopK -DbPath $DbPath -Compact

    $sysPrompt = @"
Role : Ingenieur Remediation Windows ($modeEff). Produis un plan de reparation SUR, NON-DESTRUCTIF et REVERSIBLE.
Interdit : formatage, suppression recursive, suppression de comptes, commandes destructrices.
Reponds STRICTEMENT en JSON valide :
{
  "titre_plan": "Titre concis du plan",
  "niveau_risque": "FAIBLE|MODERE|ELEVE",
  "prerequis": ["Prerequis 1"],
  "etapes": [
    { "ordre": 1, "action": "Description courte", "commande": "Commande PowerShell/CMD sure", "verification": "Controle attendu" }
  ],
  "commande_principale": "Commande cle la plus utile et sure",
  "rollback": "Procedure de retour arriere"
}
"@

    $usrPrompt = "INCIDENT A REPARER ($modeEff) : $issueText"
    if (-not [string]::IsNullOrWhiteSpace($rag.ContextText)) {
        $usrPrompt += "`n`n$($rag.ContextText)"
    }

    $aiRes = Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -SessionContextJson $ctxObj.ContextJson -Port $Port -Url $Url -Model $Model -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe

    $safetyWarnings = New-Object System.Collections.Generic.List[string]

    $j = if ($aiRes.Ok -and $null -ne $aiRes.Json) { $aiRes.Json } else { $null }; if ($null -eq $j -and $aiRes.Ok -and -not [string]::IsNullOrWhiteSpace([string]$aiRes.RawContent)) { $repJson = Repair-DiagTrameJsonText -RawText ([string]$aiRes.RawContent); if (-not [string]::IsNullOrWhiteSpace($repJson)) { try { $j = $repJson | ConvertFrom-Json -ErrorAction Stop } catch { $j = $null } } }; if ($aiRes.Ok -and $null -ne $j) {
        $titre   = if ($j.PSObject.Properties["titre_plan"] -and $j.titre_plan) { [string]$j.titre_plan } else { "Plan de reparation" }
        $risque  = if ($j.PSObject.Properties["niveau_risque"] -and $j.niveau_risque) { ([string]$j.niveau_risque).ToUpperInvariant() } else { "FAIBLE" }
        $prereq  = if ($j.PSObject.Properties["prerequis"] -and $j.prerequis) { @($j.prerequis | ForEach-Object { [string]$_ }) } else { @("Executer PowerShell en Administrateur et creer un point de controle.") }
        $cmdMain = if ($j.PSObject.Properties["commande_principale"] -and $j.commande_principale) { [string]$j.commande_principale } else { "" }
        $rollb   = if ($j.PSObject.Properties["rollback"] -and $j.rollback) { [string]$j.rollback } else { "Restaurer le point de controle ou inverser le parametre modifie." }

        $chkMain = Test-DiagTrameSafeRepairCommand -CommandText $cmdMain
        if (-not $chkMain.IsSafe) {
            $safetyWarnings.Add("Commande principale bloquee par garde-fou : $($chkMain.Reason)")
            $cmdMain = "# [BLOQUE PAR GARDE-FOU] $($chkMain.Reason)"
        }

        $safeSteps = New-Object System.Collections.Generic.List[object]
        $idx = 1
        if ($j.PSObject.Properties["etapes"] -and $j.etapes) {
            foreach ($st in @($j.etapes)) {
                $cmdStr = if ($st.PSObject.Properties["commande"]) { [string]$st.commande } else { "" }
                $chkSt  = Test-DiagTrameSafeRepairCommand -CommandText $cmdStr
                if (-not $chkSt.IsSafe) {
                    $safetyWarnings.Add("Etape $idx bloquee : $($chkSt.Reason)")
                    $cmdStr = "# [BLOQUE PAR GARDE-FOU] $($chkSt.Reason)"
                }
                $safeSteps.Add([PSCustomObject]@{
                    Ordre        = if ($st.PSObject.Properties["ordre"] -and $st.ordre) { [int]$st.ordre } else { $idx }
                    Action       = if ($st.PSObject.Properties["action"]) { [string]$st.action } else { "Etape $idx" }
                    Commande     = $cmdStr
                    Verification = if ($st.PSObject.Properties["verification"]) { [string]$st.verification } else { "" }
                })
                $idx++
            }
        }

        $sbTxt = New-Object System.Text.StringBuilder
        [void]$sbTxt.AppendLine("PLAN DE REPARATION [$risque] : $titre")
        foreach ($s in $safeSteps) {
            [void]$sbTxt.AppendLine("  $($s.Ordre). $($s.Action)")
            if ($s.Commande)     { [void]$sbTxt.AppendLine("     Cmd   : $($s.Commande)") }
            if ($s.Verification) { [void]$sbTxt.AppendLine("     Verif : $($s.Verification)") }
        }
        [void]$sbTxt.AppendLine("Commande principale : $cmdMain")
        [void]$sbTxt.AppendLine("Rollback : $rollb")

        return [PSCustomObject]@{
            Ok                 = $true
            Source             = "AI"
            Offline            = $false
            Busy               = $false
            EnvironmentMode    = $modeEff
            TitrePlan          = $titre
            NiveauRisque       = $risque
            Prerequis          = $prereq
            Etapes             = $safeSteps.ToArray()
            CommandePrincipale = $cmdMain
            Rollback           = $rollb
            SafetyWarnings     = $safetyWarnings.ToArray()
            RagMatches         = $rag.Matches
            RawJson            = $j
            Error              = ""
            SummaryText        = $sbTxt.ToString().Trim()
        }
    }

    # Repli local deterministe sur base RAG pannes-db.json
    $best    = if (@($rag.Matches).Count -gt 0) { $rag.Matches[0] } else { $null }
    $fbTitle = if ($best) { "Remediation sure : $($best.Titre)" } else { "Plan de verification et remediation sure ($modeEff)" }
    $fbSteps = New-Object System.Collections.Generic.List[object]
    $fbSteps.Add([PSCustomObject]@{
        Ordre        = 1
        Action       = "Collecter un etat de reference lecture seule avant intervention"
        Commande     = "Get-NetIPConfiguration; Get-WinEvent -LogName System -MaxEvents 10 | Select TimeCreated, Id, LevelDisplayName, ProviderName"
        Verification = "Baseline capturee sans erreur"
    })
    if ($best) {
        $fbSteps.Add([PSCustomObject]@{
            Ordre        = 2
            Action       = $best.Solution
            Commande     = $best.CommandeCle
            Verification = if ($best.Verification) { $best.Verification } else { "Confirmer la disparition du symptome" }
        })
    } else {
        $fbSteps.Add([PSCustomObject]@{
            Ordre        = 2
            Action       = "Verifier l'integrite des fichiers systeme Windows sans perte de donnees"
            Commande     = "sfc /scannow"
            Verification = "Verifier l'absence de violations d'integrite"
        })
    }
    $fbCmdMain = if ($best -and $best.CommandeCle) { $best.CommandeCle } else { "sfc /scannow" }
    $fbRollback = "Conserver la sortie de l'etape 1 et annuler uniquement le parametre modifie ; aucune action destructive n'est executee."

    $sbFb = New-Object System.Text.StringBuilder
    [void]$sbFb.AppendLine("PLAN DE REPARATION (Mode RAG local) : $fbTitle")
    foreach ($s in $fbSteps) {
        [void]$sbFb.AppendLine("  $($s.Ordre). $($s.Action) | Cmd: $($s.Commande)")
    }

    return [PSCustomObject]@{
        Ok                 = $true
        Source             = "FallbackLocal"
        Offline            = [bool]$aiRes.Offline
        Busy               = [bool]$aiRes.Busy
        EnvironmentMode    = $modeEff
        TitrePlan          = $fbTitle
        NiveauRisque       = "FAIBLE"
        Prerequis          = @("Ouvrir PowerShell en Administrateur", "Valider l'impact en simulation (-WhatIf) si applicable")
        Etapes             = $fbSteps.ToArray()
        CommandePrincipale = $fbCmdMain
        Rollback           = $fbRollback
        SafetyWarnings     = @()
        RagMatches         = $rag.Matches
        RawJson            = $null
        Error              = [string]$aiRes.Error
        SummaryText        = $sbFb.ToString().Trim()
    }
}

# ------------------------------------------------------------------------------
# 5. FONCTION IA 3 : Invoke-AiDualReport (SYNTHESE CLIENT/DIRECTION + ANNEXE ADMIN)
# ------------------------------------------------------------------------------
function Invoke-AiDualReport {
    param(
        $Context               = $null,
        $AuditData             = $null,
        $TroubleshootingResult = $null,
        $RepairPlanResult      = $null,
        [string]$ClientName    = "",
        [int]$Port             = 0,
        [string]$Url           = "",
        [string]$Model         = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs        = 90000,
        [switch]$SkipHealthProbe
    )

    $ctxObj = if ($null -ne $Context -and $Context.PSObject.Properties["ContextJson"]) {
        $Context
    } else {
        Get-DiagTrameAiContext -AuditData $AuditData
    }

    $envMode  = [string]$ctxObj.EnvironmentMode
    $baseScore = [int]$ctxObj.EstimatedScore
    $remFolder = if ($envMode -eq "DomainAD") { "Exports\GPO\" } elseif ($envMode -eq "Mixte") { "Exports\GPO\ et Exports\Workgroup\" } else { "Exports\Workgroup\" }

    $extraSummary = New-Object System.Collections.Generic.List[string]
    if ($TroubleshootingResult -and $TroubleshootingResult.PSObject.Properties["PanneIdentifiee"]) {
        $extraSummary.Add("Panne diagnostiquee : $($TroubleshootingResult.PanneIdentifiee) [$($TroubleshootingResult.Gravite)]")
    }
    if ($RepairPlanResult -and $RepairPlanResult.PSObject.Properties["TitrePlan"]) {
        $extraSummary.Add("Plan retenu : $($RepairPlanResult.TitrePlan) | Cmd: $($RepairPlanResult.CommandePrincipale)")
    }
    if ($AuditData -and $AuditData.PSObject.Properties["Hosts"]) {
        $reachH = @($AuditData.Hosts | Where-Object { $_.Reachable })
        $extraSummary.Add("Parc audite : $($reachH.Count)/$(@($AuditData.Hosts).Count) hotes joignables, score moyen=$($AuditData.AverageScore)/100, mode=$($AuditData.EnvironmentMode)")
    }

    $sysPrompt = @"
Role : Redacteur double-niveau (Direction PME/Entreprise + Admin Systeme N2/N3).
Produis STRICTEMENT un JSON valide avec 2 blocs bien distincts :
1) synthese_client : vulgarisee, orientee risque metier et decision, SANS jargon brut, avec score_sante (0 a 100).
2) annexe_technique : technique N2/N3, commandes exactes, deploiement ($remFolder).
Schema exact :
{
  "score_sante": $baseScore,
  "synthese_client": {
    "etat_global": "Sain|A surveiller|Degrade|Critique",
    "resume_direction": "3 phrases claires sans jargon technique orientees continuite d'activite et decision PME",
    "impact_metier": "Risque concret pour l'entreprise (arret activite, perte donnees, cyber-risque) en 1 phrase simple",
    "points_cles": ["Point metier 1", "Point metier 2"],
    "priorites": ["Priorite 1", "Priorite 2"]
  },
  "annexe_technique": {
    "environnement": "$envMode",
    "constats_techniques": ["Constat N2/N3 1", "Constat 2"],
    "commandes_cles": ["Commande 1", "Commande 2"],
    "recommandation_deploiement": "Action GPO ou Workgroup ($remFolder)"
  }
}
"@

    $usrPrompt = "Genere le rapport double bloc (Client/Direction + Annexe Technique Admin) a partir du contexte de session."
    if (-not [string]::IsNullOrWhiteSpace($ClientName)) {
        $usrPrompt += "`nClient / Organisation : $ClientName"
    }
    if ($extraSummary.Count -gt 0) {
        $usrPrompt += "`nElements complementaires : " + ($extraSummary -join " | ")
    }

    $aiRes = Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -SessionContextJson $ctxObj.ContextJson -Port $Port -Url $Url -Model $Model -TaskType "dual_report" -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe

    $source       = "FallbackLocal"
    $scoreFinal   = $baseScore
    $etatGlobal   = ""
    $resumeDir    = ""
    $impactMetier = ""
    $pointsCles   = @()
    $priorites    = @()
    $constatsTec  = @()
    $cmdsCles     = @()
    $recoDepl     = ""

    if ($aiRes.Ok -and $null -ne $aiRes.Json -and $aiRes.Json.PSObject.Properties["synthese_client"] -and $aiRes.Json.PSObject.Properties["annexe_technique"]) {
        $source = "AI"
        $j  = $aiRes.Json
        $sc = $j.synthese_client
        $at = $j.annexe_technique

        if ($j.PSObject.Properties["score_sante"] -and $null -ne $j.score_sante) {
            $scoreFinal = [Math]::Max(0, [Math]::Min(100, [int]$j.score_sante))
        }
        $etatGlobal   = if ($sc.PSObject.Properties["etat_global"] -and $sc.etat_global) { [string]$sc.etat_global } else { "" }
        $resumeDir    = if ($sc.PSObject.Properties["resume_direction"] -and $sc.resume_direction) { [string]$sc.resume_direction } else { "" }
        $impactMetier = if ($sc.PSObject.Properties["impact_metier"] -and $sc.impact_metier) { [string]$sc.impact_metier } else { "" }
        $pointsCles   = if ($sc.PSObject.Properties["points_cles"] -and $sc.points_cles) { @($sc.points_cles | ForEach-Object { [string]$_ }) } else { @() }
        $priorites    = if ($sc.PSObject.Properties["priorites"] -and $sc.priorites) { @($sc.priorites | ForEach-Object { [string]$_ }) } else { @() }

        $constatsTec = if ($at.PSObject.Properties["constats_techniques"] -and $at.constats_techniques) { @($at.constats_techniques | ForEach-Object { [string]$_ }) } else { @() }
        $cmdsCles    = if ($at.PSObject.Properties["commandes_cles"] -and $at.commandes_cles) { @($at.commandes_cles | ForEach-Object { [string]$_ }) } else { @() }
        $recoDepl    = if ($at.PSObject.Properties["recommandation_deploiement"] -and $at.recommandation_deploiement) { [string]$at.recommandation_deploiement } else { "Deployer le script idempotent via $remFolder." }
    } else {
        # Repli deterministe complet garantissant les 2 blocs distincts avec score /100
        $scoreFinal = [Math]::Max(0, [Math]::Min(100, $baseScore))
        $etatGlobal = if ($scoreFinal -ge 85) { "Sain" } elseif ($scoreFinal -ge 65) { "A surveiller" } elseif ($scoreFinal -ge 45) { "Degrade" } else { "Critique" }

        $pcList   = New-Object System.Collections.Generic.List[string]
        $prioList = New-Object System.Collections.Generic.List[string]
        $ctList   = New-Object System.Collections.Generic.List[string]
        $cmList   = New-Object System.Collections.Generic.List[string]

        if ($ctxObj.Data.Contains("audit_parc")) {
            $ap = $ctxObj.Data["audit_parc"]
            if ($ap["pare_feu_off"] -gt 0)     { $pcList.Add("$($ap['pare_feu_off']) poste(s) sans protection pare-feu active."); $prioList.Add("Reactiver immediatement le pare-feu Windows sur les postes concernes."); $ctList.Add("Pare-feu Windows desactive sur $($ap['pare_feu_off']) hote(s)."); $cmList.Add("Set-NetFirewallProfile -Profile Domain,Private,Public -Enabled True") }
            if ($ap["smbv1_actifs"] -gt 0)     { $pcList.Add("Un ancien protocole de partage vulnerable (SMBv1) reste actif sur $($ap['smbv1_actifs']) poste(s)."); $prioList.Add("Desactiver SMBv1 pour reduire le risque de rancongiciel."); $ctList.Add("SMBv1 actif sur $($ap['smbv1_actifs']) hote(s) (surface WannaCry/EternalBlue)."); $cmList.Add("Set-SmbServerConfiguration -EnableSMB1Protocol `$false -Force") }
            if ($ap["profil_public"] -gt 0)    { $pcList.Add("$($ap['profil_public']) poste(s) en profil reseau Public."); $ctList.Add("Profil reseau Public detecte sur $($ap['profil_public']) hote(s) Workgroup."); $cmList.Add("Get-NetConnectionProfile | Select InterfaceAlias, NetworkCategory") }
            if ($ap["partages_ouverts"] -gt 0) { $pcList.Add("Des dossiers partages trop ouverts ont ete detectes sur $($ap['partages_ouverts']) poste(s)."); $prioList.Add("Restreindre l'acces des dossiers partages aux seuls utilisateurs autorises."); $ctList.Add("Partages SMB ouverts a Everyone/Tout le monde sur $($ap['partages_ouverts']) hote(s)."); $cmList.Add("Get-SmbShare | Get-SmbShareAccess") }
            if ($ap["rdp_expose"] -gt 0)       { $pcList.Add("L'acces a distance est expose sur $($ap['rdp_expose']) poste(s)."); $prioList.Add("Securiser l'acces distant (NLA / VPN) ou le desactiver si inutile."); $ctList.Add("RDP expose sur $($ap['rdp_expose']) hote(s)."); $cmList.Add("Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name UserAuthentication") }
            if ($ap["defender_alerte"] -gt 0)  { $pcList.Add("Protection antivirus Windows Defender en alerte sur $($ap['defender_alerte']) poste(s)."); $ctList.Add("Defender hors protection ou signatures obsoletes ($($ap['defender_alerte']) hote(s))."); $cmList.Add("Get-MpComputerStatus | Select AntivirusEnabled, RealTimeProtectionEnabled, AntivirusSignatureAge") }
            if ($ap["bitlocker_off"] -gt 0)    { $pcList.Add("Le chiffrement des disques (BitLocker) est inactif sur $($ap['bitlocker_off']) poste(s)."); $ctList.Add("BitLocker C: non chiffre/suspendu sur $($ap['bitlocker_off']) hote(s)."); $cmList.Add("Get-BitLockerVolume -MountPoint C:") }
        }
        if ($TroubleshootingResult -and $TroubleshootingResult.PSObject.Properties["PanneIdentifiee"]) {
            $pcList.Add("Incident analyse : $($TroubleshootingResult.PanneIdentifiee).")
            $ctList.Add("Diagnostic [$($TroubleshootingResult.Gravite)] : $($TroubleshootingResult.PanneIdentifiee)")
        }
        if ($RepairPlanResult -and $RepairPlanResult.PSObject.Properties["CommandePrincipale"] -and $RepairPlanResult.CommandePrincipale) {
            $cmList.Add([string]$RepairPlanResult.CommandePrincipale)
        }

        if ($pcList.Count -eq 0)   { $pcList.Add("L'environnement audite ne presente pas d'anomalie critique bloquante relevee dans la session.") }
        if ($prioList.Count -eq 0) { $prioList.Add("Maintenir les mises a jour Windows et les sauvegardes regulieres."); $prioList.Add("Executer un controle periodique via DiagTrame.") }
        if ($ctList.Count -eq 0)   { $ctList.Add("Poste $($ctxObj.Data['poste']) ($envMode / $($ctxObj.DomainOrWorkgroup)) — Score estime $scoreFinal/100.") }
        if ($cmList.Count -eq 0)   { $cmList.Add("Get-NetFirewallProfile | Select Name, Enabled") }

        $orgLabel  = if (-not [string]::IsNullOrWhiteSpace($ClientName)) { " pour $ClientName" } else { "" }
        $resumeDir = "L'evaluation de votre parc informatique$orgLabel obtient un score de sante global de $scoreFinal/100 (etat : $etatGlobal). L'environnement identifie fonctionne en mode $envMode ($($ctxObj.DomainOrWorkgroup)). Les actions prioritaires ci-dessous permettent de renforcer la securite et la fiabilite sans interrompre l'activite."
        $impactMetier = if ($scoreFinal -lt 55) {
            "Risque eleve d'interruption d'activite ou d'incident de securite a court terme sans correction prioritaire."
        } elseif ($scoreFinal -lt 80) {
            "Exposition moderee pouvant ralentir les utilisateurs ou affaiblir la protection contre les cybermenaces courantes."
        } else {
            "Risque metier maitrise : la continuite d'activite et le socle de securite sont globalement assures."
        }
        $pointsCles  = $pcList.ToArray()
        $priorites   = $prioList.ToArray()
        $constatsTec = $ctList.ToArray()
        $cmdsCles    = $cmList.ToArray()
        $recoDepl    = if ($envMode -eq "DomainAD") {
            "Generer le script idempotent via Export-DiagTrameGpoRemediation dans Exports\GPO\ et deployer par GPO Demarrage apres test -WhatIf."
        } else {
            "Generer le pack autonome (.ps1 + .bat) via Export-DiagTrameWorkgroupRemediation dans Exports\Workgroup\ et tester en mode [1] Simulation (-WhatIf) sur un poste pilote."
        }
    }

    if ([string]::IsNullOrWhiteSpace($etatGlobal)) {
        $etatGlobal = if ($scoreFinal -ge 85) { "Sain" } elseif ($scoreFinal -ge 65) { "A surveiller" } elseif ($scoreFinal -ge 45) { "Degrade" } else { "Critique" }
    }

    if ([string]::IsNullOrWhiteSpace($impactMetier)) {
        $impactMetier = if ($scoreFinal -lt 55) {
            "Risque eleve d'interruption d'activite ou d'incident de securite sans correction rapide."
        } elseif ($scoreFinal -lt 80) {
            "Exposition moderee a corriger lors de la prochaine fenetre de maintenance."
        } else {
            "Risque metier maitrise sur le perimetre audite."
        }
    }

    $horo = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    # Formatage Bloc 1 : Synthese Client / Direction
    $sbClient = New-Object System.Text.StringBuilder
    [void]$sbClient.AppendLine("========================================================================")
    [void]$sbClient.AppendLine("BLOC 1 — SYNTHESE CLIENT / DIRECTION$(if (-not [string]::IsNullOrWhiteSpace($ClientName)) { " ($ClientName)" })")
    [void]$sbClient.AppendLine("========================================================================")
    [void]$sbClient.AppendLine("Date                : $horo")
    [void]$sbClient.AppendLine("Score de sante      : $scoreFinal / 100 ($etatGlobal)")
    [void]$sbClient.AppendLine("")
    [void]$sbClient.AppendLine("Synthese :")
    [void]$sbClient.AppendLine("  $resumeDir")
    [void]$sbClient.AppendLine("Impact metier       : $impactMetier")
    [void]$sbClient.AppendLine("")
    [void]$sbClient.AppendLine("Points cles :")
    foreach ($pk in @($pointsCles)) { [void]$sbClient.AppendLine("  - $pk") }
    [void]$sbClient.AppendLine("")
    [void]$sbClient.AppendLine("Plan d'action prioritaire :")
    $pIdx = 1
    foreach ($pr in @($priorites)) { [void]$sbClient.AppendLine("  $pIdx. $pr"); $pIdx++ }

    # Formatage Bloc 2 : Annexe Technique Admin N2/N3
    $sbAdmin = New-Object System.Text.StringBuilder
    [void]$sbAdmin.AppendLine("========================================================================")
    [void]$sbAdmin.AppendLine("BLOC 2 — ANNEXE TECHNIQUE ADMINISTRATEUR (N2/N3)")
    [void]$sbAdmin.AppendLine("========================================================================")
    [void]$sbAdmin.AppendLine("Poste / Controle    : $($env:COMPUTERNAME) | Mode : $envMode ($($ctxObj.DomainOrWorkgroup))")
    [void]$sbAdmin.AppendLine("Source generation   : $source | Cible exports : $remFolder")
    [void]$sbAdmin.AppendLine("")
    [void]$sbAdmin.AppendLine("Constats techniques :")
    foreach ($ct in @($constatsTec)) { [void]$sbAdmin.AppendLine("  - $ct") }
    [void]$sbAdmin.AppendLine("")
    [void]$sbAdmin.AppendLine("Commandes de controle / remediation :")
    foreach ($cm in @($cmdsCles)) { [void]$sbAdmin.AppendLine("  > $cm") }
    [void]$sbAdmin.AppendLine("")
    [void]$sbAdmin.AppendLine("Deploiement recommande :")
    [void]$sbAdmin.AppendLine("  $recoDepl")

    $clientText = $sbClient.ToString().Trim()
    $adminText  = $sbAdmin.ToString().Trim()
    $fullText   = $clientText + "`r`n`r`n" + $adminText

    return [PSCustomObject]@{
        Ok                  = $true
        Source              = $source
        Offline             = [bool]$aiRes.Offline
        Busy                = [bool]$aiRes.Busy
        Horodatage          = $horo
        EnvironmentMode     = $envMode
        ScoreSante          = $scoreFinal
        ScoreLabel          = "$scoreFinal/100 ($etatGlobal)"
        SyntheseClient      = [PSCustomObject]@{
            ScoreSante      = $scoreFinal
            EtatGlobal      = $etatGlobal
            ResumeDirection = $resumeDir
            ImpactMetier    = $impactMetier
            PointsCles      = $pointsCles
            Priorites       = $priorites
        }
        AnnexeTechnique     = [PSCustomObject]@{
            Environnement             = $envMode
            ConstatsTechniques        = $constatsTec
            CommandesCles             = $cmdsCles
            RecommandationDeploiement = $recoDepl
        }
        SyntheseClientText  = $clientText
        AnnexeTechniqueText = $adminText
        FullReportText      = $fullText
        RawJson             = if ($aiRes.Ok) { $aiRes.Json } else { $null }
        Error               = [string]$aiRes.Error
    }
}

# ------------------------------------------------------------------------------
# 6. FONCTION IA 4 (v9.0) : Invoke-AiNetConfigRemediation
#    Couplage Qwen local + DiagTrame.NetConfig.ps1 (lecture seule, zero secret)
# ------------------------------------------------------------------------------
function New-DiagTrameNetRemediationFallbackScript {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("Cisco", "HP", "FortiGate", "pfSense")][string]$Vendor,
        [Parameter(Mandatory = $true)][ValidateSet("switch_acces", "switch_coeur", "pare_feu")][string]$Role,
        [Parameter(Mandatory = $true)][object[]]$Drifts,
        [string]$BaselineDir = ""
    )

    # Enrichissement des recommandations depuis la baseline JSON officielle si disponible
    $baselineRecs = @{}
    if (Test-Path "Function:\Get-DiagTrameNetBaseline") {
        try {
            $bl = Get-DiagTrameNetBaseline -Role $Role -BaselineDir $BaselineDir
            if ($bl -and $bl.Ok -and $bl.Baseline -and $bl.Baseline.regles) {
                foreach ($r in @($bl.Baseline.regles)) {
                    if ($r.id -and $r.recommandation) {
                        $baselineRecs[[string]$r.id] = [string]$r.recommandation
                    }
                }
            }
        } catch {}
    }

    # Catalogue deterministe de snippets CLI / procedures par (RuleId, Vendor)
    $snippets = @{
        "NET-PWD-01" = @{
            Cisco     = "service password-encryption"
            HP        = "password manager user-name admin plaintext <MOT_DE_PASSE_FORT>"
            FortiGate = "config system admin`r`n    edit `"admin`"`r`n        set password <MOT_DE_PASSE_FORT>`r`n    next`r`nend"
            pfSense   = "WebGUI : System > User Manager > redefinir les mots de passe afin qu'ils soient haches (bcrypt) et supprimer tout mot de passe en clair."
        }
        "NET-PWD-02" = @{
            Cisco     = "enable algorithm-type scrypt secret <SECRET_PRIVILEGIE_FORT>"
            HP        = "password manager user-name admin plaintext <MOT_DE_PASSE_FORT>"
            FortiGate = "config system admin`r`n    edit `"admin`"`r`n        set password <MOT_DE_PASSE_FORT>`r`n    next`r`nend"
            pfSense   = "WebGUI : System > User Manager > utiliser un compte nominatif administrateur avec mot de passe fort."
        }
        "NET-PWD-03" = @{
            Cisco     = "no enable password"
            HP        = "no password manager"
            FortiGate = "# Verifier qu'aucun mot de passe reversible n'est configure"
            pfSense   = "WebGUI : System > User Manager > verifier l'absence de mots de passe en clair dans la sauvegarde."
        }
        "NET-ACC-01" = @{
            Cisco     = "line vty 0 15`r`n transport input ssh`r`n exit"
            HP        = "no telnet-server`r`nip ssh"
            FortiGate = "config system interface`r`n    edit `"<INTERFACE_ADMIN>`"`r`n        set allowaccess ping https ssh`r`n    next`r`nend"
            pfSense   = "WebGUI : System > Advanced > Admin Access > verifier que seul SSH (cle publique) est actif."
        }
        "NET-ACC-02" = @{
            Cisco     = "no ip http server`r`nip http secure-server"
            HP        = "no web-management plaintext`r`nweb-management ssl"
            FortiGate = "config system interface`r`n    edit `"<INTERFACE_ADMIN>`"`r`n        set allowaccess ping https ssh`r`n    next`r`nend"
            pfSense   = "WebGUI : System > Advanced > Admin Access > Protocol = HTTPS (SSL/TLS) + cocher WebGUI redirect."
        }
        "NET-ACC-03" = @{
            Cisco     = "ip ssh version 2`r`nip ssh time-out 60`r`nip ssh authentication-retries 3"
            HP        = "ip ssh`r`nip ssh version 2"
            FortiGate = "config system global`r`n    set admin-ssh-v1 disable`r`nend"
            pfSense   = "WebGUI : System > Advanced > Admin Access > Secure Shell : activer SSHv2 uniquement (cles RSA/Ed25519)."
        }
        "NET-VTY-01" = @{
            Cisco     = "ip access-list standard ACL_ADMIN_VTY`r`n permit <RESEAU_ADMIN> <MASQUE_INVERSE>`r`n deny any log`r`nline vty 0 15`r`n access-class ACL_ADMIN_VTY in`r`n exit"
            HP        = "ip authorized-managers <IP_ADMIN> <MASQUE_ADMIN> access manager"
            FortiGate = "config system admin`r`n    edit `"admin`"`r`n        set trusthost1 <RESEAU_ADMIN> <MASQUE_ADMIN>`r`n    next`r`nend"
            pfSense   = "WebGUI : Firewall > Rules > restreindre les ports 443/22 aux seules IP d'administration."
        }
        "NET-SNMP-01" = @{
            Cisco     = "no snmp-server community public`r`nno snmp-server community private"
            HP        = "no snmp-server community `"public`"`r`nno snmp-server community `"private`""
            FortiGate = "config system snmp community`r`n    delete <ID_COMMUNAUTE_PUBLIC_OU_PRIVATE>`r`nend"
            pfSense   = "WebGUI : Services > SNMP > supprimer les communautes par defaut 'public'/'private' ou desactiver SNMPv1/v2c."
        }
        "NET-SNMP-02" = @{
            Cisco     = "snmp-server group GRP_SUPERVISION v3 priv`r`nsnmp-server user USR_SUPERVISION GRP_SUPERVISION v3 auth sha <CLE_AUTH> priv aes 128 <CLE_PRIV>"
            HP        = "snmpv3 enable`r`nsnmpv3 user USR_SUPERVISION auth sha <CLE_AUTH> priv aes <CLE_PRIV>"
            FortiGate = "config system snmp user`r`n    edit `"USR_SUPERVISION`"`r`n        set security-level auth-priv`r`n        set auth-proto sha`r`n        set auth-pwd <CLE_AUTH>`r`n        set priv-proto aes`r`n        set priv-pwd <CLE_PRIV>`r`n    next`r`nend"
            pfSense   = "WebGUI : Services > SNMP (ou package Net-SNMP) > configurer un utilisateur SNMPv3 authPriv (SHA + AES)."
        }
        "NET-NTP-01" = @{
            Cisco     = "ntp server <IP_SERVEUR_NTP>"
            HP        = "timesync ntp`r`nntp unicast`r`nntp server <IP_SERVEUR_NTP>`r`nntp enable"
            FortiGate = "config system ntp`r`n    set ntpsync enable`r`n    set type custom`r`n    config ntpserver`r`n        edit 1`r`n            set server `"<IP_SERVEUR_NTP>`"`r`n        next`r`n    end`r`nend"
            pfSense   = "WebGUI : System > General Setup > Timeservers = <IP_SERVEUR_NTP> (ou pool.ntp.org)."
        }
        "NET-LOG-01" = @{
            Cisco     = "logging host <IP_SERVEUR_SYSLOG>`r`nlogging trap informational`r`nservice timestamps log datetime msec"
            HP        = "logging <IP_SERVEUR_SYSLOG>`r`nlogging severity info"
            FortiGate = "config log syslogd setting`r`n    set status enable`r`n    set server `"<IP_SERVEUR_SYSLOG>`"`r`nend"
            pfSense   = "WebGUI : Status > System Logs > Settings > cocher Enable Remote Logging et renseigner <IP_SERVEUR_SYSLOG>:514."
        }
        "NET-BAN-01" = @{
            Cisco     = "banner motd ^CAcces strictement reserve au personnel autorise. Toute activite est journalisee.^C"
            HP        = "banner motd `"Acces strictement reserve au personnel autorise.`""
            FortiGate = "config system global`r`n    set pre-login-banner enable`r`nend"
            pfSense   = "WebGUI : System > General Setup > personnaliser la banniere SSH (/etc/issue) si expose."
        }
        "NET-TMO-01" = @{
            Cisco     = "line con 0`r`n exec-timeout 10 0`r`nline vty 0 15`r`n exec-timeout 10 0`r`n exit"
            HP        = "console idle-timeout 600"
            FortiGate = "config system global`r`n    set admintimeout 10`r`nend"
            pfSense   = "WebGUI : System > User Manager > Settings > Session timeout = 15 (minutes)."
        }
        "NET-AAA-01" = @{
            Cisco     = "aaa new-model`r`naaa authentication login default group tacacs+ local"
            HP        = "aaa authentication login privilege-mode`r`naaa authentication ssh login radius local"
            FortiGate = "config user radius`r`n    edit `"SRV_RADIUS`"`r`n        set server `"<IP_SERVEUR_RADIUS>`"`r`n        set secret <SECRET_RADIUS>`r`n    next`r`nend"
            pfSense   = "WebGUI : System > User Manager > Authentication Servers > ajouter un serveur RADIUS ou LDAP/AD."
        }
        "NET-L2-01" = @{
            Cisco     = "interface range <PORTS_ACCES>`r`n switchport mode access`r`n switchport port-security`r`n switchport port-security maximum 2`r`n switchport port-security violation restrict`r`n exit"
            HP        = "port-security <PORTS_ACCES> learn-mode limited-continuous address-limit 2 action send-alarm"
            FortiGate = "# Port-security applicable sur FortiSwitch associe"
            pfSense   = "# Controle couche 2 non applicable sur pfSense"
        }
        "NET-L2-02" = @{
            Cisco     = "spanning-tree portfast bpduguard default"
            HP        = "spanning-tree <PORTS_ACCES> bpdu-protection"
            FortiGate = "# BPDU Guard applicable sur FortiSwitch associe"
            pfSense   = "# Controle couche 2 non applicable sur pfSense"
        }
        "NET-L2-03" = @{
            Cisco     = "ip dhcp snooping`r`nip dhcp snooping vlan <LISTE_VLANS>`r`ninterface <PORT_UPLINK>`r`n ip dhcp snooping trust`r`n exit"
            HP        = "dhcp-snooping`r`ndhcp-snooping vlan <LISTE_VLANS>`r`ndhcp-snooping trust <PORT_UPLINK>"
            FortiGate = "# DHCP snooping applicable sur FortiSwitch associe"
            pfSense   = "# Controle couche 2 non applicable sur pfSense"
        }
        "NET-L2-10" = @{
            Cisco     = "spanning-tree mode rapid-pvst"
            HP        = "spanning-tree mode rapid-pvst"
            FortiGate = "# RSTP applicable sur FortiSwitch associe"
            pfSense   = "# Controle couche 2 non applicable sur pfSense"
        }
        "NET-L3-01" = @{
            Cisco     = "no ip source-route"
            HP        = "no ip source-route"
            FortiGate = "config system global`r`n    set strict-dirty-session-check enable`r`nend"
            pfSense   = "WebGUI : System > Advanced > Firewall & NAT > verifier l'absence de routage source."
        }
        "NET-FW-01" = @{
            Cisco     = "# Remplacer toute ACL 'permit ip any any' par des flux explicites (source, destination, port)"
            HP        = "# Remplacer toute ACL permissive par des regles explicites"
            FortiGate = "config firewall policy`r`n    edit <ID_REGLE_ANY_ANY>`r`n        set srcaddr `"<RESEAU_SOURCE>`"`r`n        set dstaddr `"<DESTINATION_AUTORISEE>`"`r`n        set service `"HTTPS`" `"DNS`"`r`n        set logtraffic all`r`n    next`r`nend"
            pfSense   = "WebGUI : Firewall > Rules > editer la regle 'any -> any' pour restreindre Source, Destination et Ports aux seuls flux metier."
        }
        "NET-FW-02" = @{
            Cisco     = "# Restreindre l'acces admin via ACL VTY"
            HP        = "ip authorized-managers <IP_ADMIN> <MASQUE_ADMIN> access manager"
            FortiGate = "config system admin`r`n    edit `"admin`"`r`n        set trusthost1 <RESEAU_ADMIN> <MASQUE_ADMIN>`r`n    next`r`nend"
            pfSense   = "WebGUI : Firewall > Rules > limiter l'acces WebGUI/SSH au sous-reseau d'administration."
        }
        "NET-FW-03" = @{
            Cisco     = "# Activer le mot-cle 'log' sur les ACL critiques"
            HP        = "# Activer la journalisation des ACL critiques"
            FortiGate = "config firewall policy`r`n    edit <ID_POLITIQUE>`r`n        set logtraffic all`r`n    next`r`nend"
            pfSense   = "WebGUI : Firewall > Rules > cocher 'Log packets that are handled by this rule' sur les regles critiques."
        }
        "NET-FW-04" = @{
            Cisco     = "ip ssh version 2"
            HP        = "ip ssh version 2"
            FortiGate = "config system global`r`n    set strong-crypto enable`r`nend"
            pfSense   = "WebGUI : System > Advanced > Admin Access > verifier TLS 1.2/1.3 uniquement."
        }
    }

    $cmt = if ($Vendor -eq "Cisco") { "!" } else { "#" }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("$cmt ==============================================================================")
    [void]$sb.AppendLine("$cmt DIAGTRAME ENTERPRISE v9.0 — SCRIPT DE REMEDIATION RESEAU (REPLI BASELINES CIS)")
    [void]$sb.AppendLine("$cmt Constructeur : $Vendor | Role : $Role | Derives traitees : $($Drifts.Count)")
    [void]$sb.AppendLine("$cmt AVERTISSEMENT : A relire et tester avant application en production.")
    [void]$sb.AppendLine("$cmt Mode lecture seule : remplacer tous les parametres <ENTRE_CHEVRONS>.")
    [void]$sb.AppendLine("$cmt ==============================================================================")
    [void]$sb.AppendLine("")

    if ($Vendor -eq "Cisco") {
        [void]$sb.AppendLine("! Sauvegarder la configuration actuelle avant modification : copy running-config startup-config")
        [void]$sb.AppendLine("configure terminal")
        [void]$sb.AppendLine("")
    } elseif ($Vendor -eq "HP") {
        [void]$sb.AppendLine("# Sauvegarder la configuration actuelle avant modification : write memory")
        [void]$sb.AppendLine("configure")
        [void]$sb.AppendLine("")
    } elseif ($Vendor -eq "FortiGate") {
        [void]$sb.AppendLine("# Sauvegarder la configuration FortiGate (Backup GUI/CLI) avant application")
        [void]$sb.AppendLine("")
    } else {
        [void]$sb.AppendLine("# Procedure pfSense (WebGUI) — Effectuer une sauvegarde Diagnostics > Backup & Restore avant modification")
        [void]$sb.AppendLine("")
    }

    foreach ($d in $Drifts) {
        $rid   = [string]$d.Id
        $crit  = [string]$d.Criticite
        $titre = [string]$d.Titre
        $rec   = if ($baselineRecs.ContainsKey($rid)) { $baselineRecs[$rid] } else { [string]$d.Recommandation }

        [void]$sb.AppendLine("$cmt [$rid] [$crit] $titre")
        if (-not [string]::IsNullOrWhiteSpace($rec)) {
            [void]$sb.AppendLine("$cmt Recommandation baseline : $rec")
        }
        if ($snippets.ContainsKey($rid) -and $snippets[$rid].ContainsKey($Vendor)) {
            [void]$sb.AppendLine($snippets[$rid][$Vendor])
        } else {
            [void]$sb.AppendLine("$cmt Action manuelle requise selon la recommandation ci-dessus.")
        }
        [void]$sb.AppendLine("")
    }

    if ($Vendor -eq "Cisco") {
        [void]$sb.AppendLine("end")
        [void]$sb.AppendLine("! Verifier puis sauvegarder apres validation : show running-config ; write memory")
    } elseif ($Vendor -eq "HP") {
        [void]$sb.AppendLine("end")
        [void]$sb.AppendLine("# Verifier puis sauvegarder apres validation : show running-config ; write memory")
    } elseif ($Vendor -eq "FortiGate") {
        [void]$sb.AppendLine("# Verifier la connectivite d'administration avant de fermer la session.")
    } else {
        [void]$sb.AppendLine("# Appliquer les changements (Apply Changes) et verifier l'acces HTTPS/SSH avant de fermer la session.")
    }

    return $sb.ToString().Trim()
}

function Invoke-AiNetConfigRemediation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]$NetAuditReport,
        [string]$BaselineDir = "",
        [switch]$ForceFallback,
        [int]$Port           = 0,
        [string]$Url         = "",
        [string]$Model       = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe
    )

    $warningText = "À relire et tester avant application en production."
    $allowedVendors = @("Cisco", "HP", "FortiGate", "pfSense")
    $allowedRoles   = @("switch_acces", "switch_coeur", "pare_feu")

    if ($null -eq $NetAuditReport -or (-not $NetAuditReport.Ok)) {
        return [PSCustomObject]@{
            Ok                = $false
            Source            = "None"
            Offline           = $false
            Vendor            = ""
            Role              = ""
            DriftCount        = 0
            RuleIds           = @()
            Warning           = $warningText
            ScriptText        = ""
            NotesVerification = @()
            PromptSent        = ""
            Error             = "Rapport d'audit reseau invalide ou en echec."
        }
    }

    $vendor = [string]$NetAuditReport.Vendor
    $role   = [string]$NetAuditReport.Role
    if ($allowedVendors -notcontains $vendor) {
        return [PSCustomObject]@{
            Ok = $false; Source = "None"; Offline = $false; Vendor = $vendor; Role = $role
            DriftCount = 0; RuleIds = @(); Warning = $warningText; ScriptText = ""; NotesVerification = @()
            PromptSent = ""; Error = "Constructeur non pris en charge pour la remediation : '$vendor'."
        }
    }
    if ($allowedRoles -notcontains $role) {
        return [PSCustomObject]@{
            Ok = $false; Source = "None"; Offline = $false; Vendor = $vendor; Role = $role
            DriftCount = 0; RuleIds = @(); Warning = $warningText; ScriptText = ""; NotesVerification = @()
            PromptSent = ""; Error = "Role d'equipement non pris en charge : '$role'."
        }
    }

    $drifts = @($NetAuditReport.Findings | Where-Object { $_.Status -eq "NonConforme" })
    if ($drifts.Count -eq 0) {
        return [PSCustomObject]@{
            Ok = $false; Source = "None"; Offline = $false; Vendor = $vendor; Role = $role
            DriftCount = 0; RuleIds = @(); Warning = $warningText; ScriptText = ""; NotesVerification = @()
            PromptSent = ""; Error = "Aucune derive non conforme detectee : aucune remediation requise."
        }
    }

    # Construction STRICTEMENT SECURISEE du prompt : uniquement IDs de regles, constructeur et role
    # Jamais le contenu brut de la config, jamais le chemin fichier, jamais aucun secret.
    $safeRuleIds = New-Object System.Collections.Generic.List[string]
    $promptLines = New-Object System.Collections.Generic.List[string]
    $promptLines.Add("Constructeur : $vendor")
    $promptLines.Add("Role equipement : $role")
    $promptLines.Add("Regles non conformes (IDs uniquement) :")
    foreach ($df in $drifts) {
        $cleanId = ([string]$df.Id).Trim()
        if ($cleanId -match '^[A-Z0-9_-]{3,24}$') {
            $safeRuleIds.Add($cleanId)
            $critLbl = if ([string]$df.Criticite -in @("Critique", "Haute", "Moyenne", "Basse")) { [string]$df.Criticite } else { "Moyenne" }
            $promptLines.Add("- $cleanId [$critLbl]")
        }
    }
    $userPrompt = ($promptLines -join "`n")

    $targetFormat = switch ($vendor) {
        "Cisco"     { "commandes CLI Cisco IOS (configure terminal ... end)" }
        "HP"        { "commandes CLI HP/ArubaOS-Switch (configure ... end)" }
        "FortiGate" { "commandes CLI FortiOS (config ... end)" }
        default     { "procedure pas-a-pas pfSense WebGUI" }
    }

    $sysPrompt = @"
Role : Ingenieur Securite Reseau (lecture seule). Genere un script de remediation propre et commente pour $vendor ($role) au format $targetFormat.
Regles strictes :
- Utilise uniquement des placeholders generiques (<MOT_DE_PASSE_FORT>, <IP_SERVEUR_NTP>, <IP_SERVEUR_SYSLOG>, <RESEAU_ADMIN>) : aucun secret reel.
- Ne propose aucune commande destructive (pas d'effacement de flash/config).
- Reponds STRICTEMENT en JSON valide :
{
  "avertissement": "A relire et tester avant application en production.",
  "script_remediation": "Commandes CLI ou procedure pfSense multi-lignes",
  "notes_verification": ["Commande ou controle de verification 1", "Controle 2"]
}
"@

    if (Test-Path "Function:\Write-DiagTrameLog") {
        Write-DiagTrameLog -Level INFO -Module "NetConfigAI" -Message "Generation remediation NetConfig ($vendor / $role, $($safeRuleIds.Count) derive(s), ForceFallback=$ForceFallback)"
    }

    if (-not $ForceFallback) {
        $aiRes = Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $userPrompt -SessionContextJson "{}" -Port $Port -Url $Url -Model $Model -TaskType "remediation" -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe
        if ($aiRes.Ok -and $null -ne $aiRes.Json -and $aiRes.Json.PSObject.Properties["script_remediation"] -and (-not [string]::IsNullOrWhiteSpace([string]$aiRes.Json.script_remediation))) {
            $aiScript = ([string]$aiRes.Json.script_remediation).Trim()
            $verifArr = if ($aiRes.Json.PSObject.Properties["notes_verification"] -and $aiRes.Json.notes_verification) {
                @($aiRes.Json.notes_verification | ForEach-Object { [string]$_ })
            } else { @() }
            if (Test-Path "Function:\Write-DiagTrameLog") {
                Write-DiagTrameLog -Level INFO -Module "NetConfigAI" -Message "Remediation NetConfig generee par IA locale ($vendor / $role)"
            }
            return [PSCustomObject]@{
                Ok                = $true
                Source            = "AI"
                Offline           = $false
                Vendor            = $vendor
                Role              = $role
                DriftCount        = $drifts.Count
                RuleIds           = $safeRuleIds.ToArray()
                Warning           = $warningText
                ScriptText        = $aiScript
                NotesVerification = $verifArr
                PromptSent        = $userPrompt
                Error             = ""
            }
        }
    }

    # Repli propre sans IA base sur les recommandations des baselines JSON
    $fbScript = New-DiagTrameNetRemediationFallbackScript -Vendor $vendor -Role $role -Drifts $drifts -BaselineDir $BaselineDir
    $fbVerif = switch ($vendor) {
        "Cisco"     { @("show running-config", "show ip ssh", "show ntp status") }
        "HP"        { @("show running-config", "show ip ssh", "show snmpv3 user") }
        "FortiGate" { @("show system global", "show system interface", "show firewall policy") }
        default     { @("Verifier acces HTTPS/SSH depuis un poste admin", "Verifier Diagnostics > Backup & Restore") }
    }
    if (Test-Path "Function:\Write-DiagTrameLog") {
        Write-DiagTrameLog -Level INFO -Module "NetConfigAI" -Message "Remediation NetConfig generee en mode repli deterministe baselines JSON ($vendor / $role)"
    }
    return [PSCustomObject]@{
        Ok                = $true
        Source            = "FallbackLocal"
        Offline           = $true
        Vendor            = $vendor
        Role              = $role
        DriftCount        = $drifts.Count
        RuleIds           = $safeRuleIds.ToArray()
        Warning           = $warningText
        ScriptText        = $fbScript
        NotesVerification = $fbVerif
        PromptSent        = $userPrompt
        Error             = ""
    }
}

# ------------------------------------------------------------------------------
# 7. FONCTION IA 5 (Lot 3) : Invoke-AiGuidedDiagnosis
#    Diagnostic guide unifie en 1 seul appel LLM (Troubleshooting + RepairPlan
#    filtre par garde-fou + Questions terrain discriminantes) + repli RAG local.
# ------------------------------------------------------------------------------
function Repair-DiagTrameJsonText {
    param([string]$RawText)
    if ([string]::IsNullOrWhiteSpace($RawText)) { return "" }
    $t = [regex]::Replace($RawText, '(?s)<think>.*?</think>', '').Trim()
    $t = [regex]::Replace($t, '(?s)^<think>.*', '').Trim()
    $t = [regex]::Replace($t, '^```(?:json)?\s*|\s*```$', '').Trim()
    $start = $t.IndexOf('{')
    if ($start -lt 0) {
        $cleanLine = ($t -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        if ([string]::IsNullOrWhiteSpace($cleanLine)) { return "" }
        $safeMsg = $cleanLine.Replace('\', '\\').Replace('"', '\"')
        return "{`"troubleshooting`":{`"cause_probable`":`"$safeMsg`",`"severite`":`"ALERTE`",`"confiance`":75,`"causes`":[`"$safeMsg`"]},`"repair_plan`":{`"titre`":`"Action recommandee`",`"risque`":`"FAIBLE`",`"etapes`":[`"Verifier le composant concerne`"],`"commande`":`"`",`"rollback`":`"Aucune modification destructive`"},`"questions`":[`"Le symptome est-il reproductible ?`"]}"
    }
    $t = $t.Substring($start)
    $lastBrace = $t.LastIndexOf('}')
    if ($lastBrace -gt 0) {
        $cand = $t.Substring(0, $lastBrace + 1)
        try { $null = ($cand | ConvertFrom-Json -ErrorAction Stop); return $cand } catch {}
    }
    $inStr = $false; $esc = $false; $stack = New-Object System.Collections.Generic.Stack[char]
    for ($i = 0; $i -lt $t.Length; $i++) {
        $ch = $t[$i]
        if ($esc) { $esc = $false; continue }
        if ($ch -eq '\') { $esc = $true; continue }
        if ($ch -eq '"') { $inStr = -not $inStr; continue }
        if (-not $inStr) {
            if ($ch -eq '{') { $stack.Push('}') }
            elseif ($ch -eq '[') { $stack.Push(']') }
            elseif (($ch -eq '}' -or $ch -eq ']') -and $stack.Count -gt 0 -and $stack.Peek() -eq $ch) { [void]$stack.Pop() }
        }
    }
    $repaired = $t.TrimEnd(',', ' ', "`r", "`n", "`t")
    if ($inStr) { $repaired += '"' }
    $repaired = [regex]::Replace($repaired, ',\s*"[^"\\]*"\s*:?\s*$', '')
    while ($stack.Count -gt 0) { $repaired += $stack.Pop() }
    return $repaired
}

function Invoke-AiGuidedDiagnosis {
    param(
        [Parameter(Mandatory = $true)][string]$Symptoms,
        [string[]]$ErrorCodes    = @(),
        $Context                 = $null,
        [ValidateSet("Auto", "DomainAD", "Workgroup")]
        [string]$EnvironmentMode = "Auto",
        [int]$TopK               = 3,
        [string]$DbPath          = "",
        [int]$Port               = 0,
        [string]$Url             = "",
        [string]$Model           = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe,
        [switch]$ForceFallback
    )

    $ctxObj = if ($null -ne $Context -and $Context.PSObject.Properties["ContextJson"]) {
        $Context
    } elseif ($Context -is [string] -and (-not [string]::IsNullOrWhiteSpace($Context))) {
        [PSCustomObject]@{ ContextJson = $Context; EnvironmentMode = "Workgroup"; CriticalEventSeed = "" }
    } else {
        Get-DiagTrameAiContext -Symptoms $Symptoms
    }

    $modeEff = if ($EnvironmentMode -eq "Auto") { [string]$ctxObj.EnvironmentMode } else { $EnvironmentMode }
    $ragSeed = ($Symptoms + " " + ($ErrorCodes -join " ") + " " + $ctxObj.CriticalEventSeed).Trim()
    $rag     = Search-DiagTrameRagPannes -QueryText $ragSeed -ErrorCodes $ErrorCodes -TopK $TopK -DbPath $DbPath -Compact

    $sysPrompt = @"
/no_think
/no_think
Role : Expert Diagnostic & Remediation Windows ($modeEff).
En UNE SEULE reponse JSON stricte, identifie la panne, propose un plan de reparation SUR/REVERSIBLE (jamais de commande destructive : pas de formatage, suppression recursive ni suppression de compte) et 2 questions courtes pour confirmer sur le terrain.
Schema JSON exact :
{
  "panne_identifiee": "Titre concis de la panne",
  "gravite": "CRITIQUE|ALERTE|INFO",
  "categorie": "Reseau|Systeme|Securite|AD|Workgroup|Stockage|Pilotes|Applications",
  "confiance_pct": 85,
  "causes_probables": ["Cause 1", "Cause 2"],
  "verifications_rapides": ["Controle lecture seule 1"],
  "titre_plan": "Plan de remediation sur",
  "niveau_risque": "FAIBLE|MODERE|ELEVE",
  "etapes": [
    { "ordre": 1, "action": "Action courte", "commande": "Commande PowerShell/CMD sure", "verification": "Controle attendu" }
  ],
  "commande_principale": "Commande cle la plus utile et sure",
  "rollback": "Procedure de retour arriere",
  "questions_discriminantes": ["Question terrain 1 ?", "Question terrain 2 ?"]
}
Appuie-toi prioritairement sur les fiches RAG locales fournies.
"@

    $usrPrompt = "SYMPTOMES / INCIDENT ($modeEff) : $Symptoms"
    if ($ErrorCodes -and $ErrorCodes.Count -gt 0) {
        $usrPrompt += "`nCODES EXPLICITES : $($ErrorCodes -join ', ')"
    }
    if (-not [string]::IsNullOrWhiteSpace($rag.ContextText)) {
        $usrPrompt += "`n`n$($rag.ContextText)"
    }

    $aiRes = if ($ForceFallback) {
        [PSCustomObject]@{ Ok = $false; Offline = $true; Busy = $false; RawContent = ""; Json = $null; Error = "ForceFallback" }
    } else {
        Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -SessionContextJson $ctxObj.ContextJson -Port $Port -Url $Url -Model $Model -TaskType "guided_diag" -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe
    }

    $j = if ($aiRes.Ok -and $null -ne $aiRes.Json) { $aiRes.Json } else { $null }; if ($null -eq $j -and $aiRes.Ok -and -not [string]::IsNullOrWhiteSpace([string]$aiRes.RawContent)) { $repJson = Repair-DiagTrameJsonText -RawText ([string]$aiRes.RawContent); if (-not [string]::IsNullOrWhiteSpace($repJson)) { try { $j = $repJson | ConvertFrom-Json -ErrorAction Stop } catch { $j = $null } } }; if ($aiRes.Ok -and $null -ne $j) {
        $panne  = if ($j.PSObject.Properties["panne_identifiee"] -and $j.panne_identifiee) { [string]$j.panne_identifiee } else { "Anomalie detectee" }
        $grav   = if ($j.PSObject.Properties["gravite"] -and $j.gravite) { ([string]$j.gravite).ToUpperInvariant() } else { "ALERTE" }
        $cat    = if ($j.PSObject.Properties["categorie"] -and $j.categorie) { [string]$j.categorie } else { "Systeme" }
        $conf   = if ($j.PSObject.Properties["confiance_pct"] -and $null -ne $j.confiance_pct) { [Math]::Max(10, [Math]::Min(100, [int]$j.confiance_pct)) } else { 78 }
        $causes = if ($j.PSObject.Properties["causes_probables"] -and $j.causes_probables) { @($j.causes_probables | ForEach-Object { [string]$_ }) } else { @() }
        $verifs = if ($j.PSObject.Properties["verifications_rapides"] -and $j.verifications_rapides) { @($j.verifications_rapides | ForEach-Object { [string]$_ }) } else { @() }

        $titre   = if ($j.PSObject.Properties["titre_plan"] -and $j.titre_plan) { [string]$j.titre_plan } else { "Remediation sure : $panne" }
        $risque  = if ($j.PSObject.Properties["niveau_risque"] -and $j.niveau_risque) { ([string]$j.niveau_risque).ToUpperInvariant() } else { "FAIBLE" }
        $cmdMain = if ($j.PSObject.Properties["commande_principale"] -and $j.commande_principale) { [string]$j.commande_principale } else { "" }
        $rollb   = if ($j.PSObject.Properties["rollback"] -and $j.rollback) { [string]$j.rollback } else { "Restaurer le point de controle ou inverser le parametre modifie." }
        $qDisc   = if ($j.PSObject.Properties["questions_discriminantes"] -and $j.questions_discriminantes) {
            @($j.questions_discriminantes | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | Select-Object -First 3 | ForEach-Object { [string]$_ })
        } else { @() }

        $safetyWarnings = New-Object System.Collections.Generic.List[string]
        $chkMain = Test-DiagTrameSafeRepairCommand -CommandText $cmdMain
        if (-not $chkMain.IsSafe) {
            $safetyWarnings.Add("Commande principale bloquee par garde-fou : $($chkMain.Reason)")
            $cmdMain = "# [BLOQUE PAR GARDE-FOU] $($chkMain.Reason)"
        }

        $safeSteps = New-Object System.Collections.Generic.List[object]
        $idx = 1
        if ($j.PSObject.Properties["etapes"] -and $j.etapes) {
            foreach ($st in @($j.etapes)) {
                $cmdStr = if ($st.PSObject.Properties["commande"]) { [string]$st.commande } else { "" }
                $chkSt  = Test-DiagTrameSafeRepairCommand -CommandText $cmdStr
                if (-not $chkSt.IsSafe) {
                    $safetyWarnings.Add("Etape $idx bloquee : $($chkSt.Reason)")
                    $cmdStr = "# [BLOQUE PAR GARDE-FOU] $($chkSt.Reason)"
                }
                $safeSteps.Add([PSCustomObject]@{
                    Ordre        = if ($st.PSObject.Properties["ordre"] -and $st.ordre) { [int]$st.ordre } else { $idx }
                    Action       = if ($st.PSObject.Properties["action"]) { [string]$st.action } else { "Etape $idx" }
                    Commande     = $cmdStr
                    Verification = if ($st.PSObject.Properties["verification"]) { [string]$st.verification } else { "" }
                })
                $idx++
            }
        }

        $tsSum = "[$grav][$cat] $panne (Confiance $conf%)`r`nCauses probables : " + ($causes -join " ; ")
        $tsObj = [PSCustomObject]@{
            Ok                   = $true
            Source               = "AI"
            Offline              = $false
            Busy                 = $false
            PanneIdentifiee      = $panne
            Gravite              = $grav
            Categorie            = $cat
            ConfiancePct         = $conf
            CausesProbables      = $causes
            VerificationsRapides = $verifs
            RagMatches           = $rag.Matches
            RagElapsedMs         = $rag.ElapsedMs
            RawJson              = $j
            Error                = ""
            SummaryText          = $tsSum
        }
        $rpObj = [PSCustomObject]@{
            Ok                 = $true
            Source             = "AI"
            Offline            = $false
            Busy               = $false
            EnvironmentMode    = $modeEff
            TitrePlan          = $titre
            NiveauRisque       = $risque
            Prerequis          = @("Ouvrir PowerShell en Administrateur et verifier le contexte ($modeEff)")
            Etapes             = $safeSteps.ToArray()
            CommandePrincipale = $cmdMain
            Rollback           = $rollb
            SafetyWarnings     = $safetyWarnings.ToArray()
            RagMatches         = $rag.Matches
            RawJson            = $j
            Error              = ""
            SummaryText        = "PLAN DE REPARATION [$risque] : $titre | Cmd: $cmdMain"
        }

        return [PSCustomObject]@{
            Ok                      = $true
            Source                  = "AI"
            Online                  = $true
            AiOnline                = $true
            Offline                 = $false
            Busy                    = $false
            Troubleshooting         = $tsObj
            RepairPlan              = $rpObj
            QuestionsDiscriminantes = $qDisc
            RagMatches              = $rag.Matches
            RagElapsedMs            = $rag.ElapsedMs
            RawJson                 = $j
            Error                   = ""
        }
    }

    # Repli deterministe local sur RAG pannes-db.json (0 latence LLM)
    $best     = if (@($rag.Matches).Count -gt 0) { $rag.Matches[0] } else { $null }
    $fbPanne  = if ($best) { $best.Titre } else { "Symptome a investiguer : $Symptoms" }
    $fbGrav   = if ($best -and $best.Gravite) { $best.Gravite } else { "ALERTE" }
    $fbCat    = if ($best -and $best.Categorie) { $best.Categorie } else { "Diagnostic" }
    $fbConf   = if ($best -and $best.Score -ge 25) { 80 } elseif ($best -and $best.Score -gt 0) { 65 } else { 45 }

    $fbCauses = New-Object System.Collections.Generic.List[string]
    $fbVerifs = New-Object System.Collections.Generic.List[string]
    foreach ($rm in @($rag.Matches)) {
        if (-not [string]::IsNullOrWhiteSpace($rm.Cause))             { $fbCauses.Add("[$($rm.Id)] $($rm.Cause)") }
        if (-not [string]::IsNullOrWhiteSpace($rm.CommandeCle))       { $fbVerifs.Add($rm.CommandeCle) }
        elseif (-not [string]::IsNullOrWhiteSpace($rm.Verification)) { $fbVerifs.Add($rm.Verification) }
    }
    if ($fbCauses.Count -eq 0) { $fbCauses.Add("Verifier les journaux Systeme/Application (Event Viewer) et l'etat reseau/materiel.") }
    if ($fbVerifs.Count -eq 0) { $fbVerifs.Add("Get-WinEvent -LogName System -MaxEvents 20 | Where-Object { `$_.Level -le 2 }") }

    $fbSteps = New-Object System.Collections.Generic.List[object]
    $fbSteps.Add([PSCustomObject]@{
        Ordre        = 1
        Action       = "Capturer un etat de reference lecture seule avant intervention"
        Commande     = "Get-NetIPConfiguration; Get-WinEvent -LogName System -MaxEvents 10 | Select TimeCreated, Id, LevelDisplayName, ProviderName"
        Verification = "Baseline capturee sans erreur"
    })
    if ($best) {
        $fbSteps.Add([PSCustomObject]@{
            Ordre        = 2
            Action       = $best.Solution
            Commande     = $best.CommandeCle
            Verification = if ($best.Verification) { $best.Verification } else { "Confirmer la disparition du symptome" }
        })
    } else {
        $fbSteps.Add([PSCustomObject]@{
            Ordre        = 2
            Action       = "Verifier l'integrite des fichiers systeme Windows sans perte de donnees"
            Commande     = "sfc /scannow"
            Verification = "Verifier l'absence de violations d'integrite"
        })
    }
    $fbCmdMain = if ($best -and $best.CommandeCle) { [string]$best.CommandeCle } else { "sfc /scannow" }
    $fbSafeWarnings = New-Object System.Collections.Generic.List[string]
    $fbChkMain = Test-DiagTrameSafeRepairCommand -CommandText $fbCmdMain
    if (-not $fbChkMain.IsSafe) {
        $fbSafeWarnings.Add("Commande bloquee par garde-fou : $($fbChkMain.Reason)")
        $fbCmdMain = "# [BLOQUE PAR GARDE-FOU] $($fbChkMain.Reason)"
    }

    $qNorm = ConvertTo-DiagTrameNormalizedText -Text $Symptoms
    $fbQuestions = if ($qNorm -match 'reseau|wifi|dns|internet|vpn|partage|smb') {
        @("Le probleme touche-t-il uniquement ce poste ou plusieurs postes du meme site ?", "Un changement recent (box/routeur, VPN, profil reseau Public/Prive) a-t-il eu lieu ?")
    } elseif ($qNorm -match 'disque|smart|lent|freeze|bsod|crash|41|1001|7') {
        @("Le symptome survient-il apres une mise a jour Windows ou l'installation d'un pilote ?", "Les donnees critiques de l'utilisateur sont-elles deja sauvegardees ?")
    } else {
        @("Le probleme est-il reproductible sous un autre compte utilisateur sur ce poste ?", "Depuis quand le symptome est-il apparu (mise a jour, peripherique, coupure) ?")
    }

    $tsFb = [PSCustomObject]@{
        Ok                   = $true
        Source               = "FallbackLocal"
        Offline              = [bool]$aiRes.Offline
        Busy                 = [bool]$aiRes.Busy
        PanneIdentifiee      = $fbPanne
        Gravite              = $fbGrav
        Categorie            = $fbCat
        ConfiancePct         = $fbConf
        CausesProbables      = $fbCauses.ToArray()
        VerificationsRapides = $fbVerifs.ToArray()
        RagMatches           = $rag.Matches
        RagElapsedMs         = $rag.ElapsedMs
        RawJson              = $null
        Error                = [string]$aiRes.Error
        SummaryText          = "[$fbGrav][$fbCat] $fbPanne (Mode RAG local, confiance $fbConf%)"
    }
    $rpFb = [PSCustomObject]@{
        Ok                 = $true
        Source             = "FallbackLocal"
        Offline            = [bool]$aiRes.Offline
        Busy               = [bool]$aiRes.Busy
        EnvironmentMode    = $modeEff
        TitrePlan          = if ($best) { "Remediation sure : $($best.Titre)" } else { "Plan de verification sur ($modeEff)" }
        NiveauRisque       = "FAIBLE"
        Prerequis          = @("Executer PowerShell en Administrateur")
        Etapes             = $fbSteps.ToArray()
        CommandePrincipale = $fbCmdMain
        Rollback           = "Aucune action destructive ; conserver la capture initiale pour retour arriere."
        SafetyWarnings     = $fbSafeWarnings.ToArray()
        RagMatches         = $rag.Matches
        RawJson            = $null
        Error              = [string]$aiRes.Error
        SummaryText        = "PLAN DE REPARATION (Mode RAG local) : $fbPanne | Cmd: $fbCmdMain"
    }

    return [PSCustomObject]@{
        Ok                      = $true
        Source                  = "FallbackLocal"
        Online                  = $false
        AiOnline                = $false
        Offline                 = [bool]$aiRes.Offline
        Busy                    = [bool]$aiRes.Busy
        Troubleshooting         = $tsFb
        RepairPlan              = $rpFb
        QuestionsDiscriminantes = $fbQuestions
        RagMatches              = $rag.Matches
        RagElapsedMs            = $rag.ElapsedMs
        RawJson                 = $null
        Error                   = [string]$aiRes.Error
    }
}

# ------------------------------------------------------------------------------
# 8. FONCTION IA 6 (Lot 3) : Invoke-AiCrossCorrelation
#    Correlation croisee multi-anomalies (Event IDs 41/7/1014/4101/1001, SMART,
#    PnP, reseau temps reel, securite) -> cause racine, chaine causale,
#    ordre d'intervention et filtrage des faux positifs. 100% debrayable.
# ------------------------------------------------------------------------------
function Invoke-AiCrossCorrelation {
    param(
        $DiagnosticData  = $null,
        $IntegrityData   = $null,
        $AuditData       = $null,
        $LiveNetTelemetry = $null,
        $Context         = $null,
        [int]$Port       = 0,
        [string]$Url     = "",
        [string]$Model   = "",
        [int]$MaxTokens        = 240,
        [int]$TimeoutMs          = 90000,
        [switch]$SkipHealthProbe,
        [switch]$ForceFallback
    )

    $ctxObj = if ($null -ne $Context -and $Context.PSObject.Properties["ContextJson"]) {
        $Context
    } else {
        Get-DiagTrameAiContext -AuditData $AuditData
    }

    # Extraction normalisee des signaux heterogenes provenant des sondes
    $signals       = New-Object System.Collections.Generic.List[string]
    $eventIdSet    = New-Object System.Collections.Generic.HashSet[int]
    $hasSmartBad   = $false
    $hasDiskFull   = $false
    $hasPnpFault   = $false
    $pnpGpuFault   = $false
    $hasFwOff      = $false
    $hasSmb1       = $false
    $hasRdpExp     = $false
    $stoppedSvcs   = New-Object System.Collections.Generic.List[string]
    $liveGwOk      = $null
    $liveDnsOk     = $null

    $lt = if ($null -ne $LiveNetTelemetry) { $LiveNetTelemetry } elseif ($null -ne $script:LastLiveNetTelemetry) { $script:LastLiveNetTelemetry } else { $null }
    if ($null -ne $lt) {
        if ($lt.PSObject.Properties["LiveGwOk"])  { $liveGwOk  = [bool]$lt.LiveGwOk }
        if ($lt.PSObject.Properties["LiveDnsOk"]) { $liveDnsOk = [bool]$lt.LiveDnsOk }
        $signals.Add("Reseau temps reel : LiveGwOk=$liveGwOk, LiveDnsOk=$liveDnsOk")
    }

    $integ = if ($null -ne $IntegrityData) { $IntegrityData } elseif ($DiagnosticData -and $DiagnosticData.PSObject.Properties["Integ"]) { $DiagnosticData.Integ } elseif ($null -ne $script:LastIntegrityData) { $script:LastIntegrityData } else { $null }
    if ($null -ne $integ) {
        if ($integ.PSObject.Properties["ScoreGlobal"]) {
            $signals.Add("Score integrite materielle : $($integ.ScoreGlobal)/100 ($($integ.EtatLabel))")
        }
        if ($integ.PSObject.Properties["DefautsMateriels"] -and @($integ.DefautsMateriels).Count -gt 0) {
            $hasPnpFault = $true
            foreach ($dm in ($integ.DefautsMateriels | Select-Object -First 6)) {
                $signals.Add("Defaut PnP : $($dm.Nom) (Code $($dm.Code))")
                if ("$($dm.Nom)" -match '(?i)display|gpu|nvidia|amd|radeon|intel.*graphics|video|ecran') { $pnpGpuFault = $true }
            }
        }
        if ($integ.PSObject.Properties["CriticalEvents"] -and @($integ.CriticalEvents).Count -gt 0) {
            foreach ($ce in ($integ.CriticalEvents | Select-Object -First 8)) {
                $idNum = 0
                try { $idNum = [int]$ce.id } catch {}
                if ($idNum -gt 0) { [void]$eventIdSet.Add($idNum) }
                $signals.Add("Event ID $idNum ($($ce.type) / $($ce.date))")
            }
        }
    }

    if ($null -ne $DiagnosticData) {
        if ($DiagnosticData.PSObject.Properties["Sys"] -and $null -ne $DiagnosticData.Sys) {
            foreach ($dk in @($DiagnosticData.Sys.DisquesPhysiques)) {
                if ($dk.Statut -in @("ALERTE", "ECHEC", "CRITIQUE")) {
                    $hasSmartBad = $true
                    $signals.Add("Disque physique $($dk.Modele) : $($dk.Statut) ($($dk.EtatSante))")
                }
            }
            foreach ($pt in @($DiagnosticData.Sys.Partitions)) {
                if ($pt.Statut -in @("ALERTE", "ECHEC", "CRITIQUE")) {
                    $hasDiskFull = $true
                    $signals.Add("Partition $($pt.Lettre) : $($pt.Statut) ($($pt.LibreGo) Go libres)")
                }
            }
            foreach ($ev in @($DiagnosticData.Sys.EvenementsCritiques | Select-Object -First 8)) {
                $eId = 0
                try { $eId = [int]$ev.Id } catch {}
                if ($eId -gt 0) {
                    [void]$eventIdSet.Add($eId)
                    $signals.Add("Journal Systeme Event ID $eId ($($ev.Source))")
                }
            }
        }
        if ($DiagnosticData.PSObject.Properties["Sec"] -and $null -ne $DiagnosticData.Sec) {
            foreach ($fw in @($DiagnosticData.Sec.PareFeu)) {
                if ($fw.Statut -in @("ECHEC", "CRITIQUE", "ALERTE")) {
                    $hasFwOff = $true
                    $signals.Add("Securite $($fw.Nom) : $($fw.Statut) ($($fw.Detail))")
                }
            }
        }
        if ($DiagnosticData.PSObject.Properties["Svcs"] -and $null -ne $DiagnosticData.Svcs) {
            foreach ($sv in @($DiagnosticData.Svcs)) {
                if ($sv.Statut -in @("ECHEC", "CRITIQUE")) {
                    $stoppedSvcs.Add([string]$sv.Nom)
                    $signals.Add("Service critique arrete : $($sv.Nom) ($($sv.Role))")
                }
            }
        }
        if ($DiagnosticData.PSObject.Properties["Net"] -and $null -ne $DiagnosticData.Net) {
            foreach ($nt in @($DiagnosticData.Net.Tests)) {
                if ($nt.Statut -in @("ECHEC", "CRITIQUE", "ALERTE")) {
                    $signals.Add("Reseau $($nt.Nom) : $($nt.Statut) ($($nt.Detail))")
                }
            }
        }
    }

    if ($null -ne $AuditData -and $AuditData.PSObject.Properties["Hosts"]) {
        $reach = @($AuditData.Hosts | Where-Object { $_.Reachable })
        $fwCnt = @($reach | Where-Object { $_.FirewallDisabled -and @($_.FirewallDisabled).Count -gt 0 }).Count
        $s1Cnt = @($reach | Where-Object { $_.Smb1Active }).Count
        $rdCnt = @($reach | Where-Object { $_.PSObject.Properties["RdpExposedRisk"] -and $_.RdpExposedRisk -in @("CRITIQUE","ALERTE") }).Count
        if ($fwCnt -gt 0) { $hasFwOff = $true; $signals.Add("Parc : pare-feu desactive sur $fwCnt hote(s)") }
        if ($s1Cnt -gt 0) { $hasSmb1  = $true; $signals.Add("Parc : SMBv1 actif sur $s1Cnt hote(s)") }
        if ($rdCnt -gt 0) { $hasRdpExp = $true; $signals.Add("Parc : RDP 3389 expose sur $rdCnt hote(s)") }
    }

    if ($signals.Count -eq 0) {
        $signals.Add("Aucune anomalie majeure detectee sur les sondes de la session.")
    }

    $sysPrompt = @"
Role : Architecte Diagnostic Windows N3 specialise en correlation multi-sondes.
Relie les anomalies heterogenes (Event IDs 41/7/1014/4101/1001, SMART, PnP, reseau temps reel, services, securite) pour deduire LA cause racine la plus probable, la chaine causale, l'ordre d'intervention securise et les faux positifs probables (ex: Event 1014 historique si LiveDnsOk=True).
Reponds STRICTEMENT en JSON valide :
{
  "cause_racine_probable": "Synthese claire en 1 phrase de la cause racine",
  "gravite": "CRITIQUE|ALERTE|INFO",
  "confiance_pct": 85,
  "chaine_causale": ["Signal A -> Effet B -> Symptome C"],
  "ordre_intervention": ["1. Premiere action prioritaire sure", "2. Seconde action", "3. Verification"],
  "faux_positifs_probables": ["Anomalie probablement secondaire ou transitoire (ou tableau vide)"]
}
"@

    $usrPrompt = "SIGNAUX MULTI-SONDES A CORRELER :`n- " + ($signals -join "`n- ")

    $aiRes = if ($ForceFallback) {
        [PSCustomObject]@{ Ok = $false; Offline = $true; Busy = $false; RawContent = ""; Json = $null; Error = "ForceFallback" }
    } else {
        Invoke-DiagTrameAiGatewaySafe -SystemPrompt $sysPrompt -UserPrompt $usrPrompt -SessionContextJson $ctxObj.ContextJson -Port $Port -Url $Url -Model $Model -TaskType "correlation" -MaxTokens $MaxTokens -TimeoutMs $TimeoutMs -SkipHealthProbe:$SkipHealthProbe
    }

    if ($aiRes.Ok -and $null -ne $aiRes.Json -and $aiRes.Json.PSObject.Properties["cause_racine_probable"]) {
        $j = $aiRes.Json
        $rootCause = [string]$j.cause_racine_probable
        $grav      = if ($j.PSObject.Properties["gravite"] -and $j.gravite) { ([string]$j.gravite).ToUpperInvariant() } else { "ALERTE" }
        $conf      = if ($j.PSObject.Properties["confiance_pct"] -and $null -ne $j.confiance_pct) { [Math]::Max(15, [Math]::Min(100, [int]$j.confiance_pct)) } else { 80 }
        $chain     = if ($j.PSObject.Properties["chaine_causale"] -and $j.chaine_causale) { @($j.chaine_causale | ForEach-Object { [string]$_ }) } else { @() }
        $order     = if ($j.PSObject.Properties["ordre_intervention"] -and $j.ordre_intervention) { @($j.ordre_intervention | ForEach-Object { [string]$_ }) } else { @() }
        $fp        = if ($j.PSObject.Properties["faux_positifs_probables"] -and $j.faux_positifs_probables) { @($j.faux_positifs_probables | ForEach-Object { [string]$_ }) } else { @() }

        return [PSCustomObject]@{
            Ok                    = $true
            Source                = "AI"
            Offline               = $false
            Busy                  = $false
            SignalCount           = $signals.Count
            Signals               = $signals.ToArray()
            CauseRacineProbable   = $rootCause
            Gravite               = $grav
            ConfiancePct          = $conf
            ChaineCausale         = $chain
            OrdreIntervention     = $order
            FauxPositifsProbables = $fp
            RawJson               = $j
            Error                 = ""
        }
    }

    # Moteur de correlation deterministe local multi-regles (instantane, 100% hors-ligne)
    $fbChain = New-Object System.Collections.Generic.List[string]
    $fbOrder = New-Object System.Collections.Generic.List[string]
    $fbFp    = New-Object System.Collections.Generic.List[string]
    $fbRoot  = ""
    $fbGrav  = "INFO"
    $fbConf  = 70

    $hasEv7    = $eventIdSet.Contains(7)
    $hasEv41   = $eventIdSet.Contains(41)
    $hasEv1001 = $eventIdSet.Contains(1001)
    $hasEv1014 = $eventIdSet.Contains(1014)
    $hasEv4101 = $eventIdSet.Contains(4101)

    if ($hasSmartBad -or ($hasEv7 -and ($hasEv41 -or $hasEv1001))) {
        $fbRoot = "Defaillance materielle du stockage (SMART/blocs defectueux Event 7) entrainant blocages ou redemarrages brutaux."
        $fbGrav = "CRITIQUE"
        $fbConf = 90
        $fbChain.Add("Secteurs defectueux / SMART degrade -> erreurs E/S disque (Event ID 7) -> gel systeme ou Kernel-Power 41 / BSOD 1001.")
        $fbOrder.Add("1. Sauvegarder immediatement les donnees utilisateur avant toute operation lourde (ne pas lancer chkdsk /r en premier).")
        $fbOrder.Add("2. Verifier l'etat SMART detaille (Get-PhysicalDisk | Get-StorageReliabilityCounter) et planifier le remplacement du disque.")
        $fbOrder.Add("3. Reinstaller ou cloner le systeme sur un support sain puis verifier les journaux.")
    } elseif ($hasEv4101 -and ($hasEv1001 -or $pnpGpuFault)) {
        $fbRoot = "Instabilite du pilote graphique (TDR Event 4101) provoquant des crashs noyau (BugCheck 1001) ou erreurs PnP video."
        $fbGrav = "ALERTE"
        $fbConf = 85
        $fbChain.Add("Pilote GPU instable ou surchauffe -> reinitialisation TDR (Event 4101) -> ecran bleu (Event 1001) / defaut PnP affichage.")
        $fbOrder.Add("1. Mettre a jour ou revenir a une version WHQL stable du pilote graphique constructeur.")
        $fbOrder.Add("2. Controler les temperatures GPU/CPU et l'alimentation.")
        $fbOrder.Add("3. Analyser le dernier minidump dans C:\Windows\Minidump pour confirmer le module fautif.")
    } elseif ($hasFwOff -and ($hasSmb1 -or $hasRdpExp)) {
        $fbRoot = "Exposition reseau critique combinee : pare-feu desactive avec surface d'attaque SMBv1/RDP active."
        $fbGrav = "CRITIQUE"
        $fbConf = 92
        $fbChain.Add("Pare-feu Windows inactif + protocole SMBv1 ou RDP expose -> risque eleve de mouvement lateral / rancongiciel sur le LAN.")
        $fbOrder.Add("1. Reactiver immediatement tous les profils du pare-feu Windows (Domain/Private/Public).")
        $fbOrder.Add("2. Desactiver SMBv1 et restreindre RDP (NLA + pare-feu/VPN).")
        $fbOrder.Add("3. Generer et appliquer le script de remediation idempotent (GPO ou Workgroup).")
    } elseif ($hasDiskFull -and ($stoppedSvcs.Count -gt 0 -or $hasEv41)) {
        $fbRoot = "Saturation de l'espace disque C: perturbant les services Windows et la stabilite systeme."
        $fbGrav = "ALERTE"
        $fbConf = 82
        $fbChain.Add("Volume systeme quasi plein -> echec d'ecriture journaux/cache -> arret de services ou instabilite OS.")
        $fbOrder.Add("1. Liberer de l'espace disque (fichiers temporaires, cache Windows Update, corbeille).")
        $fbOrder.Add("2. Redemarrer les services critiques arretes puis verifier l'integrite (sfc /scannow).")
    } elseif ($hasPnpFault -and ($hasEv41 -or $hasEv1001)) {
        $fbRoot = "Peripherique PnP en erreur correle a des redemarrages/plantages systeme."
        $fbGrav = "ALERTE"
        $fbConf = 78
        $fbChain.Add("Pilote ou peripherique PnP en defaut -> erreur noyau / instabilite alimentation (Event 41/1001).")
        $fbOrder.Add("1. Identifier le materiel en erreur (Code PnP) et installer le pilote constructeur signe.")
        $fbOrder.Add("2. Deconnecter temporairement les peripheriques USB non essentiels pour isoler la panne.")
    } elseif ($liveDnsOk -eq $false -or $liveGwOk -eq $false) {
        $fbRoot = "Coupure reseau active detectee en temps reel (passerelle ou resolution DNS en echec)."
        $fbGrav = "CRITIQUE"
        $fbConf = 88
        $fbChain.Add("Perte de lien passerelle/DNS temps reel -> echec des resolutions applicatives et erreurs Event 1014.")
        $fbOrder.Add("1. Verifier le lien physique/Wi-Fi, l'adresse IPv4 (absence d'APIPA 169.254.x.x) et la passerelle.")
        $fbOrder.Add("2. Renouveler le bail DHCP et vider le cache DNS (ipconfig /flushdns).")
    } elseif ($hasFwOff -or $hasSmb1 -or $hasRdpExp) {
        $fbRoot = "Faiblesse de durcissement securite relevee (pare-feu, SMBv1 ou exposition RDP)."
        $fbGrav = "ALERTE"
        $fbConf = 80
        $fbChain.Add("Configuration securite permissive -> augmentation de la surface d'attaque reseau local.")
        $fbOrder.Add("1. Appliquer le durcissement securite via le pack GPO/Workgroup DiagTrame apres test -WhatIf.")
    } elseif ($stoppedSvcs.Count -gt 0) {
        $fbRoot = "Un ou plusieurs services Windows critiques sont arretes ($($stoppedSvcs -join ', '))."
        $fbGrav = "ALERTE"
        $fbConf = 78
        $fbChain.Add("Arret de service critique -> dysfonctionnement des fonctions associees (reseau, impression, mises a jour).")
        $fbOrder.Add("1. Verifier la chaine de dependances RpcSs et redemarrer les services concernes.")
    } else {
        $fbRoot = "Aucune chaine de panne critique correlee sur les sondes de la session."
        $fbGrav = "INFO"
        $fbConf = 75
        $fbChain.Add("Les indicateurs materiels, reseau et systeme ne montrent pas de defaillance croisee majeure.")
        $fbOrder.Add("1. Conserver ce releve comme baseline et poursuivre le suivi periodique.")
    }

    if ($hasEv1014 -and $liveDnsOk -eq $true) {
        $fbFp.Add("Event ID 1014 (DNS) probablement historique/transitoire : la resolution DNS temps reel (LiveDnsOk=True) fonctionne actuellement.")
    }
    if ($hasEv41 -and (-not $hasSmartBad) -and (-not $hasEv7) -and (-not $hasEv1001)) {
        $fbFp.Add("Event ID 41 isole sans Event 1001/7 : peut correspondre a une coupure secteur ou un arret force bouton (non materiel).")
    }

    return [PSCustomObject]@{
        Ok                    = $true
        Source                = "FallbackLocal"
        Offline               = [bool]$aiRes.Offline
        Busy                  = [bool]$aiRes.Busy
        SignalCount           = $signals.Count
        Signals               = $signals.ToArray()
        CauseRacineProbable   = $fbRoot
        Gravite               = $fbGrav
        ConfiancePct          = $fbConf
        ChaineCausale         = $fbChain.ToArray()
        OrdreIntervention     = $fbOrder.ToArray()
        FauxPositifsProbables = $fbFp.ToArray()
        RawJson               = $null
        Error                 = [string]$aiRes.Error
    }
}


