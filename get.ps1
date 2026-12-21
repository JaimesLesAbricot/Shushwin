# Shushwin - amorce pour l'installation en une commande :
#   irm https://github.com/JaimesLesAbricot/Shushwin/releases/latest/download/get.ps1 | iex
# Volontairement en ASCII sans BOM et sans "exit" : ce fichier est execute par Invoke-Expression.
# Il telecharge le vrai installateur (install.ps1, UTF-8) dans %TEMP% et le lance comme fichier.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $url = 'https://github.com/JaimesLesAbricot/Shushwin/releases/latest/download/install.ps1'
    $file = Join-Path $env:TEMP 'Shushwin-install.ps1'
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $file -Headers @{ 'User-Agent' = 'Shushwin-get' } }
    catch {
        Write-Host ''
        Write-Host '  Shushwin: download failed / telechargement impossible.' -ForegroundColor Red
        Write-Host '  Check the connection, or get Shushwin.zip from https://github.com/JaimesLesAbricot/Shushwin/releases' -ForegroundColor Yellow
        Write-Host ''
        return
    }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    & $ps -NoProfile -ExecutionPolicy Bypass -File $file
}
