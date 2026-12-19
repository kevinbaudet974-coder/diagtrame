# ==============================================================================
# DIAGTRAME ENTERPRISE — Journalisation Centralisee & Rotation (v8.7a)
# Fichier : Core\DiagTrame.Logging.ps1
# ==============================================================================
# Fournit une journalisation locale legere et thread-safe dans _Logs\diagtrame.log
# avec rotation automatique (.old) au-dela de 2 Mo afin de preserver les SSD WinToGo.
# ==============================================================================

$script:DiagTrameLogMaxBytesDefault = 2097152L # 2 Mo (2 * 1024 * 1024)

function Get-DiagTrameLogPath {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$LogPath = ""
    )

    if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
        return $LogPath
    }

    $root = ""
    if (-not [string]::IsNullOrWhiteSpace($script:LogsDir)) {
        return (Join-Path -Path $script:LogsDir -ChildPath "diagtrame.log")
    }
    if (-not [string]::IsNullOrWhiteSpace($script:AppRoot)) {
        $root = $script:AppRoot
    } elseif (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $leaf = Split-Path -Leaf $PSScriptRoot
        if ($leaf -ieq "Modules" -or $leaf -ieq "Core") {
            $root = Split-Path -Parent $PSScriptRoot
        } else {
            $root = $PSScriptRoot
        }
    } else {
        $root = ([System.AppDomain]::CurrentDomain.BaseDirectory).TrimEnd('\')
    }

    return (Join-Path -Path (Join-Path -Path $root.TrimEnd('\') -ChildPath "_Logs") -ChildPath "diagtrame.log")
}

function Write-DiagTrameLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [AllowEmptyString()]
        [string]$Message,

        [ValidateSet("INFO", "WARN", "ERROR")]
        [string]$Level = "INFO",

        [Alias("Source")]
        [string]$Module = "Core",

        [string]$LogPath = "",

        [long]$MaxBytes = 2097152L
    )

    $mutex = $null
    $acquired = $false
    try {
        $targetPath = Get-DiagTrameLogPath -LogPath $LogPath
        $targetDir  = Split-Path -Parent $targetPath
        if (-not [string]::IsNullOrWhiteSpace($targetDir) -and (-not (Test-Path -LiteralPath $targetDir))) {
            [void][System.IO.Directory]::CreateDirectory($targetDir)
        }

        $safeMod = if ([string]::IsNullOrWhiteSpace($Module)) { "Core" } else { ($Module -replace '[\r\n\t]+', ' ').Trim() }
        $safeMsg = if ($null -eq $Message) { "" } else { ($Message -replace '[\r\n]+', ' | ').Trim() }
        $ts      = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss.fff")
        $lvlPad  = $Level.ToUpperInvariant().PadRight(5)
        $line    = "[$ts] [$lvlPad] [$safeMod] $safeMsg" + [Environment]::NewLine

        $limit = if ($MaxBytes -gt 0) { $MaxBytes } else { $script:DiagTrameLogMaxBytesDefault }

        $mutexName = "Local\DiagTrame_Log_" + ($targetPath.ToLowerInvariant().GetHashCode().ToString("X8"))
        try {
            $mutex = New-Object System.Threading.Mutex($false, $mutexName)
            $acquired = $mutex.WaitOne(500)
        } catch [System.Threading.AbandonedMutexException] {
            $acquired = $true
        } catch {
            $acquired = $false
        }

        # Rotation automatique si le fichier depasse la limite (defaut : 2 Mo)
        if ([System.IO.File]::Exists($targetPath)) {
            $fi = New-Object System.IO.FileInfo($targetPath)
            if ($fi.Length -ge $limit) {
                $oldPath = "$targetPath.old"
                if ([System.IO.File]::Exists($oldPath)) {
                    [System.IO.File]::Delete($oldPath)
                }
                [System.IO.File]::Move($targetPath, $oldPath)
            }
        }

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($targetPath, $line, $utf8NoBom)
    } catch {
        # La journalisation ne doit jamais interrompre l'execution applicative
        [void]$_.Exception
    } finally {
        if ($acquired -and $null -ne $mutex) {
            try { $mutex.ReleaseMutex() } catch { [void]$_.Exception }
        }
        if ($null -ne $mutex) {
            try { $mutex.Dispose() } catch { [void]$_.Exception }
        }
    }
}
