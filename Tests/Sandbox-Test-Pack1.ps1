# ==============================================================================
# DiagTrame — Script de validation automatique dans Windows Sandbox
# Fichier : Tests\Sandbox-Test-Pack1.ps1
# ==============================================================================
# Execute automatiquement a l'ouverture de Test-Pack1-Sandbox.wsb :
#   1. Verifie l'empreinte SHA-256 du ZIP contre SHA256SUMS.txt
#   2. Extrait le ZIP sur le Bureau de la Sandbox (Windows vierge, hors-ligne)
#   3. Execute Lancer-Audit.cmd et affiche le resultat
# ==============================================================================

$ErrorActionPreference = 'Stop'

$distDir = 'C:\Users\WDAGUtilityAccount\Desktop\DiagTrame-Dist'
$workDir = 'C:\Users\WDAGUtilityAccount\Desktop\DiagTrame-Pack1-Test'
$sums    = Join-Path -Path $distDir -ChildPath 'SHA256SUMS.txt'

Write-Host '======================================================================' -ForegroundColor Cyan
Write-Host '  DiagTrame Pack 1 - Test de validation Windows Sandbox (Hors-Ligne)' -ForegroundColor Cyan
Write-Host '======================================================================' -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $sums -PathType Leaf)) {
    throw "Fichier SHA256SUMS.txt introuvable dans $distDir"
}

$zipFile = Get-ChildItem -LiteralPath $distDir -Filter 'DiagTrame-Pack1-Audit-Securite-*.zip' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $zipFile) {
    throw "Aucune archive ZIP DiagTrame Pack 1 trouvee dans $distDir"
}

# 1. Verification SHA-256
Write-Host "[1/3] Verification de l'integrite SHA-256 de $($zipFile.Name)..." -ForegroundColor Yellow
$actualHash = (Get-FileHash -LiteralPath $zipFile.FullName -Algorithm SHA256).Hash
$sumLines   = Get-Content -LiteralPath $sums
$expected   = $sumLines | Where-Object { $_ -match [regex]::Escape($zipFile.Name) } | Select-Object -First 1
if (-not $expected -or ($expected -notmatch "^$actualHash\s+")) {
    throw "ECHEC SHA-256 ! Attendu: $expected | Calcule: $actualHash"
}
Write-Host "      [OK] SHA-256 conforme : $actualHash" -ForegroundColor Green

# 2. Extraction du ZIP dans un dossier propre
Write-Host "[2/3] Extraction du ZIP vers $workDir..." -ForegroundColor Yellow
if (Test-Path -LiteralPath $workDir) {
    Remove-Item -LiteralPath $workDir -Recurse -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile.FullName, $workDir)
Write-Host '      [OK] Extraction terminee.' -ForegroundColor Green

# 3. Lancement transparent via Lancer-Audit.cmd
$launcher = Join-Path -Path $workDir -ChildPath 'Lancer-Audit.cmd'
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
    throw "Lanceur introuvable : $launcher"
}
Write-Host "[3/3] Execution de Lancer-Audit.cmd..." -ForegroundColor Yellow
& cmd.exe /c "`"$launcher`""
