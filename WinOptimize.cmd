@echo off
rem Lance WinOptimize sans modifier la strategie d'execution de Windows (Bypass pour ce lancement seulement).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Start.ps1" %*
