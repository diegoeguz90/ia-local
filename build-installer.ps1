param(
    [string]$Version = "1.0.0"
)

$ErrorActionPreference = "Stop"
$Root = $PSScriptRoot
$Proj = Join-Path $Root "src\IALocal\IALocal.csproj"
$Pub  = Join-Path $Root "publish"
$Iss  = Join-Path $Root "installer\IA-Local.iss"

# Cerrar cualquier instancia previa de IALocal.exe para evitar bloqueo de archivo
Stop-Process -Name "IALocal" -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 300

if (Test-Path $Pub) { Remove-Item $Pub -Recurse -Force }

Write-Host "1/2 Publicando IALocal.exe v$Version (win-x64 self-contained single-file)..." -ForegroundColor Cyan
dotnet publish $Proj `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=true `
    -p:Version=$Version `
    -o $Pub
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$iscc = @(
    "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
    "C:\Program Files\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $iscc) {
    throw "No se encontró Inno Setup 6 (ISCC.exe). Instálalo con: winget install JRSoftware.InnoSetup"
}

Write-Host "2/2 Compilando instalador Inno Setup 6 (IA-Local-Setup-$Version.exe)..." -ForegroundColor Cyan
& $iscc "/DAppVersion=$Version" $Iss
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

$outFile = Join-Path $Root "dist\IA-Local-Setup-$Version.exe"
$mb = [math]::Round((Get-Item $outFile).Length / 1MB, 2)
Write-Host ""
Write-Host "LISTO! Instalador generado: $outFile ($mb MB)" -ForegroundColor Green
