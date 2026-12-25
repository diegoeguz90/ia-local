---
name: windows-installer-release
description: Flujo completo para actualizar el ícono multi-resolución, compilar IALocal.exe (.NET 8 self-contained), generar el instalador Inno Setup 6 y publicar una Release en GitHub.
---

# Skill: Empaquetado de Instalador Windows y GitHub Release

Usa esta skill cuando necesites compilar una nueva versión de **`IA-Local-Setup-<version>.exe`** o publicarla en `https://github.com/diegoeguz90/ia-local/releases`.

## 1. Prerrequisitos Locales
- `.NET 8 SDK` (`dotnet --list-sdks`).
- `Inno Setup 6` (`ISCC.exe` en `%LOCALAPPDATA%\Programs\Inno Setup 6\` o `Program Files (x86)\Inno Setup 6\`).
- `gh` CLI autenticado (`gh auth status`) solo para publicar Releases.

## 2. Reglas de Consistencia Antes de Compilar
1. Si modificaste la UI, recuerda que `panel/index.html` se embebe automáticamente en `IALocal.exe` al compilar (`EmbeddedResource LogicalName="IALocal.index.html"`).
2. Si modificaste lógica de API en `panel/server.py`, replica el cambio en `src/IALocal/Program.cs` (y viceversa).
3. **No modifiques `AppId`** en `installer/IA-Local.iss` (`{{8E4C7A21-9F3B-4D15-A6E2-1B5C8F40D912}}`) para garantizar actualizaciones in-place sin duplicar entradas en *Aplicaciones instaladas*.

## 3. Actualizar Ícono (`assets/AppIcon.ico`)
- Debe contener PNGs embebidos de `16, 32, 48, 64, 256` px con fondo transparente y esquinas redondeadas.
- Está enlazado en:
  1. `src/IALocal/IALocal.csproj` (`<ApplicationIcon>`)
  2. `installer/IA-Local.iss` (`SetupIconFile` y `UninstallDisplayIcon`)

## 4. Compilar Instalador
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\build-installer.ps1 -Version 1.0.1
```
Esto realiza automáticamente:
1. Cierre de cualquier instancia previa de `IALocal.exe` (evita bloqueo de archivo).
2. `dotnet publish` en `Release`, `win-x64`, `--self-contained true`, `PublishSingleFile=true` → `publish/IALocal.exe`.
3. `ISCC.exe /DAppVersion=1.0.1 installer\IA-Local.iss` → `dist\IA-Local-Setup-1.0.1.exe`.

## 5. Verificación Smoke Test del Ejecutable
Antes de publicar una Release, probar siempre `publish/IALocal.exe` en un puerto temporal:
```powershell
$p = Start-Process .\publish\IALocal.exe -ArgumentList @("8799", "--no-browser") -PassThru
Start-Sleep -Seconds 2
Invoke-RestMethod http://127.0.0.1:8799/api/preflight
Invoke-RestMethod http://127.0.0.1:8799/api/status
Stop-Process -Id $p.Id -Force
```
Verificar que `preflight.ready` sea `False` en carpeta limpia (sin `bin/` ni `models/`) y que `gpu` y `system` devuelvan telemetría válida.

## 6. Publicación en GitHub (Solo con Autorización Explícita del Usuario)
1. Revisar `git status -s` y comprobar que no haya binarios (`bin/`, `models/`, `dist/`, `publish/`) ni secretos.
2. Hacer `git add` + `git commit` (Conventional Commits) + `git push origin main`.
3. Publicar Release con el instalador adjunto:
   ```powershell
   gh release create v1.0.1 "dist\IA-Local-Setup-1.0.1.exe" --repo diegoeguz90/ia-local --title "IA Local v1.0.1" --notes "..."
   ```
