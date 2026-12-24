<# :
@echo off
chcp 65001 >nul
title Qwen4-35B-A3B - Panel de Control Local
powershell -NoProfile -ExecutionPolicy Bypass -Command "$script = Get-Content -LiteralPath '%~f0' -Raw -Encoding UTF8; & ([ScriptBlock]::Create($script)) '%~dp0' %*"
exit /b %ERRORLEVEL%
#>
param(
    [Parameter(Position = 0)] [string]$RootDir,
    [Parameter(Position = 1)] [string]$CliAction = "",
    [Parameter(ValueFromRemainingArguments = $true)] [string[]]$ExtraArgs
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$Root      = $RootDir.TrimEnd('\', '/')
$ServerExe = Join-Path $Root "bin\llama-cpp\llama-server.exe"
$ModelPath = Join-Path $Root "models\Qwen4-35B-A3B-UD-IQ3_XXS\Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf"
$StateFile = Join-Path $Root ".server-state.json"
$LogDir    = Join-Path $Root "logs"
$LogOut    = Join-Path $LogDir "server.out.log"
$LogErr    = Join-Path $LogDir "server.err.log"

# Configuracion editable desde el menu (valores iniciales optimos para agentes)
$Cfg = [ordered]@{
    ContextList = @("64k", "128k", "192k", "256k", "384k", "512k")
    ContextIdx  = 3          # 256k por defecto
    CustomCtx   = ""
    KvList      = @("auto", "q8_0", "q4_0")
    KvIdx       = 0          # auto
    HostList    = @("127.0.0.1", "0.0.0.0")
    HostIdx     = 0          # localhost
    Port        = 8080
    Mtp         = $true
    Threads     = 10
    Parallel    = 1
    Alias       = "qwen4-35b-a3b"
}

function Parse-ContextTokens([string]$val) {
    $v = $val.Trim().ToLowerInvariant()
    if ($v -match '^(\d+)\s*k$') { return ([int]$Matches[1]) * 1024 }
    if ($v -match '^(\d+)\s*m$') { return ([int]$Matches[1]) * 1048576 }
    if ($v -match '^\d+$')       { return [int]$v }
    throw "Contexto invalido: $val"
}

function Get-SelectedContextLabel {
    if ($Cfg.CustomCtx -ne "") { return $Cfg.CustomCtx }
    return $Cfg.ContextList[$Cfg.ContextIdx]
}

function Resolve-EffectiveParams {
    $ctxLabel = Get-SelectedContextLabel
    $ctxTokens = Parse-ContextTokens $ctxLabel
    $kvSel = $Cfg.KvList[$Cfg.KvIdx]
    $kvEff = if ($kvSel -eq "auto") {
        if ($ctxTokens -ge 196608) { "q4_0" } else { "q8_0" }
    } else { $kvSel }

    $ncmoe = if ($ctxTokens -ge 393216) { 40 }
             elseif ($ctxTokens -ge 196608) { if ($kvEff -eq "q4_0") { 38 } else { 40 } }
             elseif ($ctxTokens -ge 131072) { if ($kvEff -eq "q4_0") { 36 } else { 37 } }
             else { 35 }

    return [PSCustomObject]@{
        ContextLabel  = $ctxLabel
        ContextTokens = $ctxTokens
        KvSelected    = $kvSel
        KvEffective   = $kvEff
        CpuMoe        = $ncmoe
        Host          = $Cfg.HostList[$Cfg.HostIdx]
        Port          = $Cfg.Port
        Mtp           = $Cfg.Mtp
    }
}

function Get-ServerProcesses {
    $expected = $ServerExe.ToLowerInvariant()
    $procs = Get-CimInstance Win32_Process -Filter "Name = 'llama-server.exe'" -ErrorAction SilentlyContinue
    $res = @()
    foreach ($p in $procs) {
        if ($p.ExecutablePath -and $p.ExecutablePath.ToLowerInvariant() -eq $expected) {
            $res += $p
        }
    }
    return $res
}

function Get-SavedState {
    if (Test-Path $StateFile) {
        try { return Get-Content $StateFile -Raw | ConvertFrom-Json } catch { return $null }
    }
    return $null
}

function Get-GpuVram {
    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
        $line = (nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader 2>$null | Select-Object -First 1)
        if ($line) { return $line.Trim() }
    }
    return "N/D"
}

function Get-LiveStatus {
    $procs = Get-ServerProcesses
    $state = Get-SavedState
    $vram  = Get-GpuVram

    if ($procs.Count -eq 0) {
        return [PSCustomObject]@{
            Running = $false
            Health  = "DETENIDO"
            Pid     = $null
            RamGb   = 0
            Vram    = $vram
            State   = $null
            Url     = "http://127.0.0.1:$($Cfg.Port)"
        }
    }

    $pidVal = [int]$procs[0].ProcessId
    $psProc = Get-Process -Id $pidVal -ErrorAction SilentlyContinue
    $ramGb  = if ($psProc) { [math]::Round($psProc.WorkingSet64 / 1GB, 2) } else { 0 }
    $port   = if ($state -and $state.port) { $state.port } else { $Cfg.Port }
    $hHost  = if ($state -and $state.host -and $state.host -ne "0.0.0.0") { $state.host } else { "127.0.0.1" }
    $health = "CARGANDO / SIN RESPUESTA"
    try {
        $h = Invoke-RestMethod "http://${hHost}:${port}/health" -TimeoutSec 2
        if ($h.status -eq "ok") { $health = "OK" } else { $health = "$($h.status)" }
    } catch {}

    return [PSCustomObject]@{
        Running = $true
        Health  = $health
        Pid     = $pidVal
        RamGb   = $ramGb
        Vram    = $vram
        State   = $state
        Url     = "http://${hHost}:${port}"
    }
}

function Stop-Server([switch]$Quiet) {
    $state = Get-SavedState
    $pids = New-Object System.Collections.Generic.HashSet[int]
    if ($state -and $state.pid) { [void]$pids.Add([int]$state.pid) }
    foreach ($p in (Get-ServerProcesses)) { [void]$pids.Add([int]$p.ProcessId) }

    if ($pids.Count -eq 0) {
        if (Test-Path $StateFile) { Remove-Item $StateFile -Force -ErrorAction SilentlyContinue }
        if (-not $Quiet) { Write-Host "  El servidor ya estaba detenido." -ForegroundColor Yellow }
        return $true
    }

    foreach ($id in $pids) {
        Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    }
    for ($i = 0; $i -lt 24; $i++) {
        if ((Get-ServerProcesses).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    if (Test-Path $StateFile) { Remove-Item $StateFile -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 350

    if ((Get-ServerProcesses).Count -gt 0) {
        if (-not $Quiet) { Write-Host "  ERROR: No se pudieron cerrar todos los procesos." -ForegroundColor Red }
        return $false
    }
    if (-not $Quiet) {
        Write-Host "  Servidor detenido por completo. VRAM actual: $(Get-GpuVram)" -ForegroundColor Green
    }
    return $true
}

function Start-Server {
    if (-not (Test-Path $ServerExe)) { Write-Host "  ERROR: Falta $ServerExe" -ForegroundColor Red; return $false }
    if (-not (Test-Path $ModelPath)) { Write-Host "  ERROR: Falta $ModelPath" -ForegroundColor Red; return $false }

    if ((Get-ServerProcesses).Count -gt 0) {
        Stop-Server -Quiet | Out-Null
    }

    $p = Resolve-EffectiveParams
    $argsList = @(
        "-m", $ModelPath,
        "--alias", $Cfg.Alias,
        "-ngl", "99",
        "--n-cpu-moe", "$($p.CpuMoe)",
        "-ot", "per_layer_token_embd=CPU",
        "--lazy-mode", "on",
        "-fa", "on",
        "-ctk", $p.KvEffective,
        "-ctv", $p.KvEffective,
        "-c", "$($p.ContextTokens)",
        "-np", "$($Cfg.Parallel)",
        "--cache-reuse", "256",
        "-t", "$($Cfg.Threads)",
        "--jinja",
        "--metrics",
        "--temp", "1.0",
        "--top-p", "0.95",
        "--top-k", "20",
        "--min-p", "0.0",
        "--host", $p.Host,
        "--port", "$($p.Port)"
    )
    if ($p.Mtp) {
        $argsList += @("--spec-type", "draft-mtp", "--spec-draft-n-max", "2")
    }

    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    Remove-Item $LogOut, $LogErr -Force -ErrorAction SilentlyContinue

    Write-Host ""
    Write-Host "  Iniciando Qwen4-35B-A3B ($($p.ContextLabel) | KV $($p.KvEffective) | -ncmoe $($p.CpuMoe) | MTP: $($p.Mtp))..." -ForegroundColor Cyan

    $proc = Start-Process -FilePath $ServerExe `
        -ArgumentList $argsList `
        -RedirectStandardOutput $LogOut `
        -RedirectStandardError $LogErr `
        -WindowStyle Hidden `
        -PassThru

    $healthHost = if ($p.Host -eq "0.0.0.0") { "127.0.0.1" } else { $p.Host }
    $ready = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if ($proc.HasExited) { break }
        try {
            $h = Invoke-RestMethod "http://${healthHost}:$($p.Port)/health" -TimeoutSec 2
            if ($h.status -eq "ok") { $ready = $true; break }
        } catch {}
    }

    if (-not $ready) {
        Write-Host "  ERROR: El servidor no logro arrancar." -ForegroundColor Red
        if (Test-Path $LogErr) {
            Get-Content $LogErr -Tail 15 | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkYellow }
        }
        Stop-Server -Quiet | Out-Null
        return $false
    }

    [PSCustomObject]@{
        pid        = $proc.Id
        host       = $p.Host
        port       = $p.Port
        alias      = $Cfg.Alias
        context    = $p.ContextTokens
        ctx_label  = $p.ContextLabel
        kv_quant   = $p.KvEffective
        cpu_moe    = $p.CpuMoe
        mtp        = $p.Mtp
        started_at = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    } | ConvertTo-Json | Set-Content -Path $StateFile -Encoding UTF8

    Write-Host "  LISTO! API OpenAI: http://${healthHost}:$($p.Port)/v1 | Modelo: $($Cfg.Alias)" -ForegroundColor Green
    return $true
}

# --- Modo CLI rapido (opcional): qwen4 start [256k] | qwen4 stop | qwen4 status ---
if ($CliAction -ne "") {
    switch ($CliAction.ToLowerInvariant()) {
        "start" {
            if ($ExtraArgs.Count -gt 0) {
                $arg0 = $ExtraArgs[0]
                if ($arg0 -match '^\d+[km]?$') { $Cfg.CustomCtx = $arg0 }
            }
            if (-not (Start-Server)) { exit 1 }
            exit 0
        }
        "stop" {
            if (-not (Stop-Server)) { exit 1 }
            exit 0
        }
        "status" {
            $st = Get-LiveStatus
            if ($st.Running) {
                Write-Host "Estado: EN EJECUCION (Health: $($st.Health)) | PID: $($st.Pid)" -ForegroundColor Green
                if ($st.State) {
                    Write-Host "  API      : $($st.Url)/v1 (Modelo: $($st.State.alias))"
                    Write-Host "  Contexto : $($st.State.context) ($($st.State.ctx_label)) | KV: $($st.State.kv_quant) | -ncmoe $($st.State.cpu_moe) | MTP: $($st.State.mtp)"
                }
                Write-Host "  Memoria  : VRAM $($st.Vram) | RAM $($st.RamGb) GB"
            } else {
                Write-Host "Estado: DETENIDO | VRAM actual: $($st.Vram)" -ForegroundColor Yellow
            }
            exit 0
        }
    }
}

# Sincronizar configuracion inicial del menu con el estado activo si ya esta corriendo
$initState = Get-SavedState
if ($initState -and (Get-ServerProcesses).Count -gt 0) {
    $idx = [Array]::IndexOf($Cfg.ContextList, "$($initState.ctx_label)")
    if ($idx -ge 0) { $Cfg.ContextIdx = $idx; $Cfg.CustomCtx = "" } elseif ($initState.context) { $Cfg.CustomCtx = "$($initState.context)" }
    if ($initState.port) { $Cfg.Port = [int]$initState.port }
    $hIdx = [Array]::IndexOf($Cfg.HostList, "$($initState.host)")
    if ($hIdx -ge 0) { $Cfg.HostIdx = $hIdx }
    $Cfg.Mtp = [bool]$initState.mtp
}

# --- Interfaz Interactiva (navegable con teclado) ---
$selected = 0
$lastMsg  = ""
$lastMsgColor = "DarkGray"
$live = Get-LiveStatus

function Draw-Menu {
    Clear-Host
    $eff = Resolve-EffectiveParams

    Write-Host "======================================================================" -ForegroundColor DarkCyan
    Write-Host "  QWEN4-35B-A3B LOCAL  |  Servidor para Hermes Agent / OpenCode / IA" -ForegroundColor Cyan
    Write-Host "======================================================================" -ForegroundColor DarkCyan

    if ($live.Running) {
        Write-Host -NoNewline "  Estado   : "
        Write-Host "● EN EJECUCION (Health: $($live.Health))  [PID $($live.Pid)]" -ForegroundColor Green
        $ctxActive = if ($live.State) { "$($live.State.ctx_label) ($($live.State.context) tok) | KV $($live.State.kv_quant) | MTP $($live.State.mtp)" } else { "Activo" }
        Write-Host "  Endpoint : $($live.Url)/v1   (Modelo: $($Cfg.Alias))" -ForegroundColor White
        Write-Host "  Activo   : $ctxActive" -ForegroundColor Gray
        Write-Host "  Memoria  : VRAM $($live.Vram)  |  RAM $($live.RamGb) GB" -ForegroundColor Gray
    } else {
        Write-Host -NoNewline "  Estado   : "
        Write-Host "○ DETENIDO" -ForegroundColor Yellow
        Write-Host "  Memoria  : VRAM $($live.Vram)" -ForegroundColor DarkGray
    }

    Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [↑/↓] Mover   [←/→] Cambiar valor   [Enter] Ejecutar   [Q/Esc] Salir" -ForegroundColor DarkGray
    Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host ""

    $startLabel = if ($live.Running) { "Reiniciar servidor con la configuracion actual" } else { "Iniciar servidor" }
    $kvDisplay  = if ($eff.KvSelected -eq "auto") { "auto -> $($eff.KvEffective)" } else { $eff.KvSelected }
    $hostDisplay = if ($eff.Host -eq "0.0.0.0") { "0.0.0.0 (WSL2 / LAN + localhost)" } else { "127.0.0.1 (solo este PC)" }
    $mtpDisplay = if ($eff.Mtp) { "Activado (~37 tok/s)" } else { "Desactivado (~33 tok/s)" }

    $items = @(
        @{ Text = "▶  $startLabel";                                                       Hint = "" }
        @{ Text = "■  Detener servidor por completo";                                     Hint = "" }
        @{ Text = "   Contexto         : ◄ $($eff.ContextLabel) ($($eff.ContextTokens) tok) ►"; Hint = "Enter = personalizado" }
        @{ Text = "   KV Cache         : ◄ $kvDisplay ►";                                 Hint = "-ncmoe $($eff.CpuMoe)" }
        @{ Text = "   Acceso red       : ◄ $hostDisplay ►";                               Hint = "" }
        @{ Text = "   Puerto           : ◄ $($eff.Port) ►";                               Hint = "Enter = editar" }
        @{ Text = "   Aceleracion MTP  : ◄ $mtpDisplay ►";                                Hint = "" }
        @{ Text = "   Abrir Chat Web en el navegador ($($live.Url))";                     Hint = "" }
        @{ Text = "   Ver ultimos logs del servidor";                                     Hint = "" }
        @{ Text = "   Actualizar estado / VRAM";                                          Hint = "" }
        @{ Text = "   Salir del panel (el servidor sigue en segundo plano si corre)";     Hint = "" }
    )

    for ($i = 0; $i -lt $items.Count; $i++) {
        $line = $items[$i].Text
        if ($items[$i].Hint -ne "") { $line += "  [$($items[$i].Hint)]" }
        if ($i -eq $selected) {
            Write-Host ("  > " + $line.PadRight(66)) -BackgroundColor DarkCyan -ForegroundColor White
        } else {
            $fg = if ($i -eq 0) { "Green" } elseif ($i -eq 1) { "Red" } else { "Gray" }
            Write-Host ("    " + $line) -ForegroundColor $fg
        }
    }

    if ($lastMsg -ne "") {
        Write-Host ""
        Write-Host "  $lastMsg" -ForegroundColor $lastMsgColor
    }
}

$totalItems = 11
while ($true) {
    Draw-Menu
    $key = [Console]::ReadKey($true)

    switch ($key.Key) {
        "UpArrow"   { $selected = ($selected - 1 + $totalItems) % $totalItems; $lastMsg = "" }
        "DownArrow" { $selected = ($selected + 1) % $totalItems; $lastMsg = "" }
        "LeftArrow" {
            switch ($selected) {
                2 { $Cfg.CustomCtx = ""; $Cfg.ContextIdx = ($Cfg.ContextIdx - 1 + $Cfg.ContextList.Count) % $Cfg.ContextList.Count }
                3 { $Cfg.KvIdx   = ($Cfg.KvIdx - 1 + $Cfg.KvList.Count) % $Cfg.KvList.Count }
                4 { $Cfg.HostIdx = ($Cfg.HostIdx - 1 + $Cfg.HostList.Count) % $Cfg.HostList.Count }
                5 { if ($Cfg.Port -gt 1024) { $Cfg.Port-- } }
                6 { $Cfg.Mtp = -not $Cfg.Mtp }
            }
        }
        "RightArrow" {
            switch ($selected) {
                2 { $Cfg.CustomCtx = ""; $Cfg.ContextIdx = ($Cfg.ContextIdx + 1) % $Cfg.ContextList.Count }
                3 { $Cfg.KvIdx   = ($Cfg.KvIdx + 1) % $Cfg.KvList.Count }
                4 { $Cfg.HostIdx = ($Cfg.HostIdx + 1) % $Cfg.HostList.Count }
                5 { if ($Cfg.Port -lt 65535) { $Cfg.Port++ } }
                6 { $Cfg.Mtp = -not $Cfg.Mtp }
            }
        }
        "Escape" { break }
        "Q"      { break }
        "Enter"  {
            switch ($selected) {
                0 {
                    $ok = Start-Server
                    $live = Get-LiveStatus
                    if ($ok) { $lastMsg = "Servidor listo en $($live.Url)/v1"; $lastMsgColor = "Green" }
                    else     { $lastMsg = "Error al iniciar. Revisa los logs (opcion 9)."; $lastMsgColor = "Red" }
                }
                1 {
                    $ok = Stop-Server
                    $live = Get-LiveStatus
                    $lastMsg = if ($ok) { "Servidor detenido por completo. VRAM liberada ($($live.Vram))." } else { "Error al detener." }
                    $lastMsgColor = if ($ok) { "Green" } else { "Red" }
                }
                2 {
                    Write-Host ""
                    $inp = Read-Host "  Escribe el contexto deseado (ej. 96k, 160k, 256k, 200000)"
                    if ($inp -and $inp.Trim() -ne "") {
                        try {
                            [void](Parse-ContextTokens $inp)
                            $Cfg.CustomCtx = $inp.Trim()
                            $lastMsg = "Contexto configurado a $($Cfg.CustomCtx). Inicia/Reinicia para aplicar."
                            $lastMsgColor = "Cyan"
                        } catch {
                            $lastMsg = "Valor invalido. Usa formato como 128k, 256k o 200000."
                            $lastMsgColor = "Red"
                        }
                    }
                }
                3 { $Cfg.KvIdx   = ($Cfg.KvIdx + 1) % $Cfg.KvList.Count }
                4 { $Cfg.HostIdx = ($Cfg.HostIdx + 1) % $Cfg.HostList.Count }
                5 {
                    Write-Host ""
                    $inp = Read-Host "  Nuevo puerto (1024-65535)"
                    $pNum = 0
                    if ([int]::TryParse($inp, [ref]$pNum) -and $pNum -ge 1024 -and $pNum -le 65535) {
                        $Cfg.Port = $pNum
                        $lastMsg = "Puerto cambiado a $pNum."
                        $lastMsgColor = "Cyan"
                    } else {
                        $lastMsg = "Puerto invalido."
                        $lastMsgColor = "Red"
                    }
                }
                6 { $Cfg.Mtp = -not $Cfg.Mtp }
                7 {
                    if ($live.Running) {
                        Start-Process $live.Url
                        $lastMsg = "Abriendo $($live.Url) en el navegador..."
                        $lastMsgColor = "Cyan"
                    } else {
                        $lastMsg = "Primero inicia el servidor (opcion 1)."
                        $lastMsgColor = "Yellow"
                    }
                }
                8 {
                    Clear-Host
                    Write-Host "=== ULTIMAS 40 LINEAS DE LOG ($LogErr) ===" -ForegroundColor Cyan
                    if (Test-Path $LogErr) { Get-Content $LogErr -Tail 40 } else { Write-Host "(Sin logs todavia)" -ForegroundColor Yellow }
                    Write-Host ""
                    Write-Host "Pulsa cualquier tecla para volver al menu..." -ForegroundColor DarkGray
                    [void][Console]::ReadKey($true)
                }
                9 {
                    $live = Get-LiveStatus
                    $lastMsg = "Estado actualizado."
                    $lastMsgColor = "DarkGray"
                }
                10 { return }
            }
        }
    }
    if ($key.Key -eq "Escape" -or $key.Key -eq "Q") { break }
}
