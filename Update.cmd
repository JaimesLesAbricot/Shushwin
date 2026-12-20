@echo off
rem Met a jour WinOptimize depuis GitHub (le dossier backups est conserve). Tout tient sur une ligne :
rem ce fichier est remplace pendant la mise a jour.
copy /y "%~dp0install.ps1" "%TEMP%\WinOptimize-install.ps1" >nul & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\WinOptimize-install.ps1" -Dest "%~dp0." & exit /b
