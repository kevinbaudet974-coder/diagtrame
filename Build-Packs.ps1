# ==============================================================================
# DiagTrame — Build-Packs.ps1 (Assembleur de packs commerciaux Monorepo)
# ==============================================================================
# 1. Extrait et isole les composants 100% lecture seule du Pack 1 depuis Core/
#    et Modules/ (sans fonctions de remediation ni dependances superflues).
# 2. Execute un controle statique bloquant :
#    - 0 erreur de parsing PowerShell
#    - 0 mention residuelle de DiagBox
#    - 0 Invoke-Expression / iex
#    - 0 obfuscation Base64 (FromBase64String, ToBase64String, -EncodedCommand)
#    - 0 commande d'ecriture systeme (registre, services, pare-feu, GPO, etc.)
# 3. Assemble le ZIP dans .\Dist\ et genere .\Dist\SHA256SUMS.txt.
# ==============================================================================

[CmdletBinding()]
param(
    [ValidateSet('All', 'Pack1-Audit-Securite')]
    [string]$Pack = 'All',

    [string]$Version = '1.0.0',

    [string]$OutputDir = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'

$repoRoot = $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path -Path $repoRoot -ChildPath 'Dist'
}
if (-not (Test-Path -LiteralPath $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}

$utf8Bom   = New-Object System.Text.UTF8Encoding($true)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Invoke-Pack1StaticSecurityGate {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackDir
    )

    $forbiddenPatterns = @(
        @{ Name = 'Invoke-Expression / iex'; Pattern = 'Invoke-Expression|\biex\b' },
        @{ Name = 'Obfuscation Base64';      Pattern = 'FromBase64String|ToBase64String|-EncodedCommand|\s-enc(\s|$)' },
        @{ Name = 'Ecriture Registre';       Pattern = '\b(Set|New|Remove)-ItemProperty\b|\breg(\.exe)?\s+(add|delete)\b' },
        @{ Name = 'Modification Services';   Pattern = '\b(Set|Stop|Start|Restart|New)-Service\b|\bsc(\.exe)?\s+(config|create|delete|stop|start)\b' },
        @{ Name = 'Modification Securite';   Pattern = '\b(Set|New|Remove)-NetFirewall|\b(Enable|Disable)-BitLocker\b|\b(Set|Add|Remove)-MpPreference\b|\bnetsh\s+advfirewall\s+set\b|\bSet-ExecutionPolicy\b' },
        @{ Name = 'Reference DiagBox';       Pattern = 'diagbox' }
    )

    $violations = New-Object System.Collections.Generic.List[string]
    $filesToScan = Get-ChildItem -LiteralPath $PackDir -Recurse -File | Where-Object {
        $_.FullName -notmatch '\\Rapports\\' -and $_.Extension -in @('.ps1', '.cmd', '.bat', '.txt')
    }

    foreach ($file in $filesToScan) {
        if ($file.Extension -eq '.ps1') {
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors -and $parseErrors.Count -gt 0) {
                $violations.Add("SYNTAX [$($file.Name)] : $($parseErrors.Count) erreur(s) de parsing.")
            }
        }

        if ($file.Extension -in @('.ps1', '.cmd', '.bat')) {
            foreach ($rule in $forbiddenPatterns) {
                $hits = Select-String -LiteralPath $file.FullName -Pattern $rule.Pattern
                foreach ($h in $hits) {
                    $violations.Add("$($rule.Name) [$($file.Name):L$($h.LineNumber)] -> $($h.Line.Trim())")
                }
            }
        }
    }

    if ($violations.Count -gt 0) {
        $msg = "Controle securite Pack 1 ECHOUE ($($violations.Count) violation(s)) :`r`n - " + ($violations -join "`r`n - ")
        throw $msg
    }

    Write-Host "  [OK] Controle statique lecture seule / anti-obfuscation : 0 violation sur $($filesToScan.Count) fichier(s)." -ForegroundColor Green
}

function Build-Pack1AuditSecurite {
    param(
        [string]$RepoRoot,
        [string]$OutDir,
        [string]$Ver
    )

    Write-Host ''
    Write-Host '[Build-Packs] Assemblage de Pack1-Audit-Securite (100% Lecture Seule)...' -ForegroundColor Cyan

    $packDir    = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Packs') -ChildPath 'Pack1-Audit-Securite'
    $packCore   = Join-Path -Path $packDir -ChildPath 'Core'
    $packMods   = Join-Path -Path $packDir -ChildPath 'Modules'
    $packData   = Join-Path -Path $packDir -ChildPath 'Data'

    foreach ($d in @($packDir, $packCore, $packMods, $packData)) {
        if (-not (Test-Path -LiteralPath $d)) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
        }
    }

    # 1. Logger isole (Core\DiagTrame.Logging.ps1)
    $srcLogging = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Core') -ChildPath 'DiagTrame.Logging.ps1'
    $dstLogging = Join-Path -Path $packCore -ChildPath 'DiagTrame.Logging.ps1'
    $logTxt = [System.IO.File]::ReadAllText($srcLogging, [System.Text.Encoding]::UTF8)
    [System.IO.File]::WriteAllText($dstLogging, $logTxt, $utf8Bom)

    # 2. Scoring conformite pur (extrait depuis Core\DiagTrame.Scoring.ps1)
    $srcScoring = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Core') -ChildPath 'DiagTrame.Scoring.ps1'
    $scoringLines = [System.IO.File]::ReadAllLines($srcScoring, [System.Text.Encoding]::UTF8)
    $startIdx = -1
    $endIdx   = $scoringLines.Count - 1
    for ($i = 0; $i -lt $scoringLines.Count; $i++) {
        if ($startIdx -lt 0 -and $scoringLines[$i] -match '^function\s+ConvertTo-DiagTrameComplianceKey\b') {
            $startIdx = $i
        }
        if ($startIdx -ge 0 -and $scoringLines[$i] -match '^function\s+Get-DiagTrameAdAuditScore\b') {
            $endIdx = $i - 1
            break
        }
    }
    if ($startIdx -lt 0) {
        throw "Impossible de localiser ConvertTo-DiagTrameComplianceKey dans $srcScoring"
    }
    $scoringHeader = @(
        '# ==============================================================================',
        '# DiagTrame — Pack 1 : Scoring Conformite Plafonne (100% Lecture Seule)',
        '# Fichier : Core\DiagTrame.Scoring.ps1 (extrait automatiquement par Build-Packs)',
        '# ==============================================================================',
        ''
    )
    $scoringExtracted = $scoringHeader + $scoringLines[$startIdx..$endIdx]
    $dstScoring = Join-Path -Path $packCore -ChildPath 'DiagTrame.Scoring.ps1'
    [System.IO.File]::WriteAllText($dstScoring, ($scoringExtracted -join "`r`n") + "`r`n", $utf8Bom)

    # 3. Moteur Compliance pur lecture seule (extrait de Modules\DiagTrame.ComplianceEngine.ps1 sans remediation)
    $srcCompliance = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Modules') -ChildPath 'DiagTrame.ComplianceEngine.ps1'
    $compLines = [System.IO.File]::ReadAllLines($srcCompliance, [System.Text.Encoding]::UTF8)
    $cutIdx = $compLines.Count - 1
    for ($i = 0; $i -lt $compLines.Count; $i++) {
        if ($compLines[$i] -match '^function\s+ConvertTo-DiagTrameRollbackStatement\b') {
            $cutIdx = $i - 1
            break
        }
    }
    $compFiltered = $compLines[0..$cutIdx] | Where-Object { $_ -notmatch 'Export-DiagTrameRemediationBundle' }
    $dstCompliance = Join-Path -Path $packMods -ChildPath 'DiagTrame.ComplianceReadOnly.ps1'
    [System.IO.File]::WriteAllText($dstCompliance, ($compFiltered -join "`r`n") + "`r`n", $utf8Bom)

    # 4. Moteur chasse Sigma lecture seule (Modules\DiagTrame.EventHunt.ps1)
    $srcSigma = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Modules') -ChildPath 'DiagTrame.EventHunt.ps1'
    $dstSigma = Join-Path -Path $packMods -ChildPath 'DiagTrame.EventHunt.ps1'
    $sigmaTxt = [System.IO.File]::ReadAllText($srcSigma, [System.Text.Encoding]::UTF8)
    [System.IO.File]::WriteAllText($dstSigma, $sigmaTxt, $utf8Bom)

    # 5. Catalogues de regles JSON (CIS/ANSSI + Sigma)
    $srcDataDir = Join-Path -Path (Join-Path -Path $RepoRoot -ChildPath 'Core') -ChildPath 'Data'
    foreach ($jsonName in @('audit-rules-cis-anssi.json', 'sigma-rules-light.json')) {
        Copy-Item -LiteralPath (Join-Path -Path $srcDataDir -ChildPath $jsonName) -Destination (Join-Path -Path $packData -ChildPath $jsonName) -Force
    }

    # Garantir UTF-8 avec BOM unique sur les scripts du Pack 1
    foreach ($psFile in (Get-ChildItem -LiteralPath $packDir -Recurse -Filter '*.ps1' -File)) {
        $raw = [System.IO.File]::ReadAllText($psFile.FullName, [System.Text.Encoding]::UTF8)
        [System.IO.File]::WriteAllText($psFile.FullName, $raw, $utf8Bom)
    }

    # 6. Controle statique bloquant (lecture seule / 0 Base64 / 0 Invoke-Expression)
    Invoke-Pack1StaticSecurityGate -PackDir $packDir

    # 7. Staging propre sans dossier Rapports/ puis creation du ZIP
    $zipName = "DiagTrame-Pack1-Audit-Securite-v$Ver.zip"
    $zipPath = Join-Path -Path $OutDir -ChildPath $zipName
    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }

    $stagingDir = Join-Path -Path $OutDir -ChildPath "_stage_pack1_$Ver"
    if (Test-Path -LiteralPath $stagingDir) {
        Remove-Item -LiteralPath $stagingDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

    try {
        $packItems = Get-ChildItem -LiteralPath $packDir -Force | Where-Object { $_.Name -ne 'Rapports' }
        foreach ($item in $packItems) {
            Copy-Item -LiteralPath $item.FullName -Destination (Join-Path -Path $stagingDir -ChildPath $item.Name) -Recurse -Force
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::CreateFromDirectory(
            $stagingDir,
            $zipPath,
            [System.IO.Compression.CompressionLevel]::Optimal,
            $false
        )
    } finally {
        if (Test-Path -LiteralPath $stagingDir) {
            Remove-Item -LiteralPath $stagingDir -Recurse -Force
        }
    }

    Write-Host "  [OK] Archive creee : $zipPath" -ForegroundColor Green
    return $zipPath
}

$builtArchives = New-Object System.Collections.Generic.List[string]

if ($Pack -eq 'All' -or $Pack -eq 'Pack1-Audit-Securite') {
    $zip1 = Build-Pack1AuditSecurite -RepoRoot $repoRoot -OutDir $OutputDir -Ver $Version
    $builtArchives.Add($zip1)
}

# Generation du manifeste SHA256SUMS.txt
$sumsPath = Join-Path -Path $OutputDir -ChildPath 'SHA256SUMS.txt'
$sumLines = New-Object System.Collections.Generic.List[string]
foreach ($arch in $builtArchives) {
    $h = (Get-FileHash -LiteralPath $arch -Algorithm SHA256).Hash
    $sumLines.Add("$h  $(Split-Path -Leaf $arch)")
}
[System.IO.File]::WriteAllText($sumsPath, ($sumLines -join "`r`n") + "`r`n", $utf8NoBom)

Write-Host ''
Write-Host "[Build-Packs] SHA256SUMS.txt genere : $sumsPath" -ForegroundColor Cyan
foreach ($l in $sumLines) {
    Write-Host "  $l" -ForegroundColor Gray
}
