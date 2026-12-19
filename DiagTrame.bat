@echo off
setlocal
title DiagTrame - par Kevin Baudet
REM ============================================================================
REM DiagTrame - par Kevin Baudet (Suite Diagnostic & Depannage Pro)
REM Lanceur USB 100 % compatible Windows 11 (sans blocage Smart App Control).
REM Moindre privilege : demarrage en mode Standard + lancement WPF sans fenetre noire.
REM ============================================================================

chcp 65001 >nul
cd /d "%~dp0"

set "PS_GUI=%~dp0Core\Trousse-Diag-GUI.ps1"

if not exist "%PS_GUI%" goto :ERR_MISSING

REM Lancement direct en mode Standard (elevation Admin a la demande depuis l'interface)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%PS_GUI%"
endlocal
exit /b 0

:ERR_MISSING
echo [ERREUR] Le script "Core\Trousse-Diag-GUI.ps1" est introuvable dans :
echo          %~dp0
echo Verifiez que le dossier "Core" est bien copie a cote de ce lanceur.
pause
exit /b 1
