@echo off
setlocal
title IA Local - Lanzador
set "PORT=8787"
set "URL=http://127.0.0.1:%PORT%"

where python >nul 2>nul
if %ERRORLEVEL% NEQ 0 (
    echo [IA Local] No se encontro Python 3 en el sistema.
    where winget >nul 2>nul
    if %ERRORLEVEL% EQU 0 (
        echo Instalando Python 3.12 automaticamente con winget...
        winget install -e --id Python.Python.3.12 --accept-package-agreements --accept-source-agreements
        echo.
        echo Python instalado. Cierra esta ventana y vuelve a ejecutar panel.bat.
        pause
        exit /b 0
    ) else (
        echo Instala Python 3.12 desde https://www.python.org/downloads/ y vuelve a ejecutar panel.bat.
        pause
        exit /b 1
    )
)

powershell -NoProfile -Command "try { Invoke-WebRequest -Uri '%URL%/api/status' -TimeoutSec 1 -UseBasicParsing | Out-Null; exit 0 } catch { exit 1 }"
if %ERRORLEVEL% NEQ 0 (
    where pythonw >nul 2>nul
    if %ERRORLEVEL% EQU 0 (
        start "" /B pythonw "%~dp0panel\server.py" %PORT%
    ) else (
        start "" /B python "%~dp0panel\server.py" %PORT%
    )
    powershell -NoProfile -Command "for ($i=0; $i -lt 25; $i++) { Start-Sleep -Milliseconds 200; try { Invoke-WebRequest -Uri '%URL%/api/status' -TimeoutSec 1 -UseBasicParsing | Out-Null; break } catch {} }"
)

if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" (
    start "" "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" --app=%URL% --window-size=1020,760
) else if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" (
    start "" "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" --app=%URL% --window-size=1020,760
) else (
    start "" "%URL%"
)
