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
$ModelsDir = Join-Path $Root "models"
$StateFile = Join-Path $Root ".server-state.json"
$LogDir    = Join-Path $Root "logs"
$LogOut    = Join-Path $LogDir "server.out.log"
$LogErr    = Join-Path $LogDir "server.err.log"

function Get-InstalledModels {
    $list = @()
    if (-not (Test-Path $ModelsDir)) { return $list }
    $ramTot = 32.0
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $ramTot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    } catch {}
    foreach ($dir in (Get-ChildItem $ModelsDir -Directory | Sort-Object Name)) {
        $mf = Get-ChildItem $dir.FullName -Filter "*-00001-of-*.gguf" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $mf) {
            $mf = Get-ChildItem $dir.FullName -Filter "*.gguf" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        }
        if (-not $mf) { continue }
        $gb = [math]::Round($mf.Length / 1GB, 2)
        $is2Bit = ($dir.Name -match "IQ2|Q2")
        $isIstaCompact = ($dir.Name -match "GSQ-RCO-IQ3_XXS")
        $shortTag = if ($isIstaCompact) { "ISTA 3.25b, $gb GB" }
                    elseif ($dir.Name -match "GSQ-RCO-Q3_K") { "ISTA 3.5b K, $gb GB" }
                    elseif ($is2Bit) { "Q2 2-bit, $gb GB" }
                    else { "Q3 3-bit, $gb GB" }
        $label = $dir.Name -replace "^Qwen4-35B-A3B-", "Qwen4 35B · "
        $list += [PSCustomObject]@{
            Id            = $dir.Name
            Label         = $label
            ShortTag      = $shortTag
            Is2Bit        = $is2Bit
            IsIstaCompact = $isIstaCompact
            Recommended   = $false
            SizeGb        = $gb
            Path          = $mf.FullName
        }
    }
    if ($list.Count -gt 0) {
        $pref = if ($ramTot -ge 26) {
            @("Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-GSQ-RCO-Q3_K", "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ2_XS")
        } else {
            @("Qwen4-35B-A3B-UD-IQ2_XS", "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ3_XXS")
        }
        $best = $null
        foreach ($prefId in $pref) {
            $best = $list | Where-Object { $_.Id -eq $prefId } | Select-Object -First 1
            if ($best) { break }
        }
        if (-not $best) { $best = $list[0] }
        $best.Recommended = $true
        $best.ShortTag = "★ RECOMENDADO · $($best.ShortTag)"
        $list = @($list | Sort-Object { -not $_.Recommended })
    }
    return $list
}

$InstalledModels = @(Get-InstalledModels)

# Configuracion editable desde el menu (valores iniciales optimos para agentes)
$Cfg = [ordered]@{
    ModelIdx    = 0
    ContextList = @("64k", "128k", "192k", "256k", "384k", "512k")
    ContextIdx  = 3          # 256k por defecto
    CustomCtx   = ""
    KvList      = @("auto", "q8_0", "q4_0")
    KvIdx       = 0          # auto
    HostList    = @("127.0.0.1", "0.0.0.0")
    HostIdx     = 0          # localhost
    Port        = 8080
    Mtp         = $true
    Threads     = [math]::Max(4, [Environment]::ProcessorCount - 2)
    Parallel    = 1
    Alias       = "qwen4-35b-a3b"
}

# Preferir el modelo recomendado para el hardware por defecto
for ($mi = 0; $mi -lt $InstalledModels.Count; $mi++) {
    if ($InstalledModels[$mi].Recommended) { $Cfg.ModelIdx = $mi; break }
}

function Parse-ContextTokens([string]$val) {
    $v = $val.Trim().ToLowerInvariant()
    if ($v -match '^(\d+)\s*k$') { return ([int]$Matches[1]) * 1024 }
    if ($v -match '^(\d+)\s*m$') { return ([int]$Matches[1]) * 1048576 }
    if ($v -match '^\d+$')       { return [int]$v }
    throw "Contexto invalido: $val"
}

function Get-SelectedModel {
    if ($InstalledModels.Count -eq 0) { return $null }
    if ($Cfg.ModelIdx -ge $InstalledModels.Count) { $Cfg.ModelIdx = 0 }
    return $InstalledModels[$Cfg.ModelIdx]
}

function Get-SelectedContextLabel {
    if ($Cfg.CustomCtx -ne "") { return $Cfg.CustomCtx }
    return $Cfg.ContextList[$Cfg.ContextIdx]
}

function Resolve-EffectiveParams {
    $m = Get-SelectedModel
    $ctxLabel = Get-SelectedContextLabel
    $ctxTokens = Parse-ContextTokens $ctxLabel
    $kvSel = $Cfg.KvList[$Cfg.KvIdx]
    $kvEff = if ($kvSel -eq "auto") {
        if ($ctxTokens -ge 196608) { "q4_0" } else { "q8_0" }
    } else { $kvSel }

    $is2Bit = ($null -ne $m -and $m.Is2Bit)
    $isIstaCompact = ($null -ne $m -and $m.IsIstaCompact)
    if ($is2Bit) {
        $ncmoe = if ($ctxTokens -ge 393216) { 40 }
                 elseif ($ctxTokens -ge 196608) { if ($kvEff -eq "q4_0") { 39 } else { 40 } }
                 elseif ($ctxTokens -ge 131072) { if ($kvEff -eq "q4_0") { 36 } else { 37 } }
                 else { 34 }
    } else {
        $ncmoe = if ($ctxTokens -ge 393216) { 40 }
                 elseif ($ctxTokens -ge 196608) { if ($kvEff -eq "q4_0") { if ($isIstaCompact) { 39 } else { 40 } } else { 40 } }
                 elseif ($ctxTokens -ge 131072) { if ($kvEff -eq "q4_0") { 36 } else { if ($isIstaCompact) { 37 } else { 38 } } }
                 else { if ($isIstaCompact) { 35 } else { 36 } }
    }

    return [PSCustomObject]@{
        Model         = $m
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

function Get-HardwareTelemetry {
    $gpuStr = "N/D"
    $vramStr = "N/D"
    if (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
        $line = (nvidia-smi --query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
        if ($line) {
            $parts = $line.Split(",") | ForEach-Object { $_.Trim() }
            if ($parts.Count -ge 5) {
                $gName = $parts[0] -replace "^NVIDIA GeForce ", ""
                $temp  = [math]::Round([double]$parts[1], 0)
                $util  = [math]::Round([double]$parts[2], 0)
                $vUsed = [math]::Round([double]$parts[3] / 1024, 1)
                $vTot  = [math]::Round([double]$parts[4] / 1024, 1)
                $gpuStr  = "$gName | ${temp}C | Uso ${util}%"
                $vramStr = "${vUsed}/${vTot} GB ($($parts[3]) MiB)"
            }
        }
    }

    $cpuPct = 0; $ramUsed = 0; $ramTot = 0
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
        $cpuPct  = [int]$cpu.LoadPercentage
        $ramTot  = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
        $ramFree = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
        $ramUsed = [math]::Round($ramTot - $ramFree, 1)
    } catch {}

    return [PSCustomObject]@{
        Gpu     = $gpuStr
        Vram    = $vramStr
        CpuPct  = $cpuPct
        RamUsed = $ramUsed
        RamTot  = $ramTot
    }
}

function Get-LiveStatus {
    $procs = Get-ServerProcesses
    $state = Get-SavedState
    $hw    = Get-HardwareTelemetry

    if ($procs.Count -eq 0) {
        return [PSCustomObject]@{
            Running = $false
            Health  = "DETENIDO"
            Pid     = $null
            RamGb   = 0
            Hw      = $hw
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
        Hw      = $hw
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

    foreach ($id in $pids) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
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
        $hw = Get-HardwareTelemetry
        Write-Host "  Servidor detenido por completo. VRAM actual: $($hw.Vram)" -ForegroundColor Green
    }
    return $true
}

function Start-Server {
    if (-not (Test-Path $ServerExe)) { Write-Host "  ERROR: Falta $ServerExe" -ForegroundColor Red; return $false }
    $p = Resolve-EffectiveParams
    if (-not $p.Model) { Write-Host "  ERROR: No se encontraron modelos GGUF en $ModelsDir" -ForegroundColor Red; return $false }

    if ((Get-ServerProcesses).Count -gt 0) { Stop-Server -Quiet | Out-Null }

    $argsList = @(
        "-m", $p.Model.Path,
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
    if ($p.Mtp) { $argsList += @("--spec-type", "draft-mtp", "--spec-draft-n-max", "2") }

    New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
    Remove-Item $LogOut, $LogErr -Force -ErrorAction SilentlyContinue

    Write-Host ""
    Write-Host "  Iniciando $($p.Model.Label) [$($p.Model.ShortTag)]" -ForegroundColor Cyan
    Write-Host "  Contexto: $($p.ContextLabel) | KV $($p.KvEffective) | -ncmoe $($p.CpuMoe) | Hilos $($Cfg.Threads) | MTP: $($p.Mtp)..." -ForegroundColor DarkGray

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
        if (Test-Path $LogErr) { Get-Content $LogErr -Tail 15 | ForEach-Object { Write-Host "    $_" -ForegroundColor DarkYellow } }
        Stop-Server -Quiet | Out-Null
        return $false
    }

    [PSCustomObject]@{
        pid         = $proc.Id
        model_id    = $p.Model.Id
        model_label = $p.Model.Label
        host        = $p.Host
        port        = $p.Port
        alias       = $Cfg.Alias
        context     = $p.ContextTokens
        ctx_label   = $p.ContextLabel
        kv_quant    = $p.KvEffective
        kv_selected = $p.KvSelected
        cpu_moe     = $p.CpuMoe
        mtp         = $p.Mtp
        started_at  = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    } | ConvertTo-Json | Set-Content -Path $StateFile -Encoding UTF8

    Sync-OpenCodeConfig -ModelId $p.Model.Id -CtxLabel $p.ContextLabel -CtxTokens $p.ContextTokens -Port $p.Port -Alias $Cfg.Alias

    Write-Host "  LISTO! API OpenAI: http://${healthHost}:$($p.Port)/v1 | Modelo: $($p.Model.Label)" -ForegroundColor Green
    return $true
}

function Sync-OpenCodeConfig([string]$ModelId, [string]$CtxLabel, [int]$CtxTokens, [int]$Port, [string]$Alias) {
    $ocPath = Join-Path $env:USERPROFILE ".config\opencode\opencode.json"
    if (-not (Test-Path $ocPath)) { return }
    try {
        $json = Get-Content $ocPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not $json.providers -or -not $json.providers.'llama-local') { return }
        $prov = $json.providers.'llama-local'
        if ($prov.settings) { $prov.settings.baseURL = "http://127.0.0.1:$Port/v1" }
        $quant = ($ModelId -replace "^Qwen4-35B-A3B-", "")
        $ctxUpper = $CtxLabel.ToUpperInvariant()
        $outLim = [math]::Min(32768, [int][math]::Floor($CtxTokens / 4))
        $mObj = $prov.models.$Alias
        if ($mObj) {
            $mObj.name = "Qwen4-35B-A3B - $quant ($ctxUpper)"
            if ($mObj.limit) {
                $mObj.limit.context = $CtxTokens
                $mObj.limit.output  = $outLim
            }
        }
        $outTxt = ($json | ConvertTo-Json -Depth 10) + "`n"
        [System.IO.File]::WriteAllText($ocPath, $outTxt, (New-Object System.Text.UTF8Encoding($false)))
        Write-Host "  OpenCode sincronizado -> Qwen4-35B-A3B - $quant ($ctxUpper | $CtxTokens tok)" -ForegroundColor DarkCyan
    } catch {}
}

function Test-Inference([string]$baseUrl) {
    try {
        $body = @{
            model = $Cfg.Alias
            messages = @(@{ role = "user"; content = "Responde en una linea corta: funciona correctamente." })
            max_tokens = 32
            chat_template_kwargs = @{ enable_thinking = $false }
        } | ConvertTo-Json -Depth 5
        $r = Invoke-RestMethod -Uri "$baseUrl/v1/chat/completions" -Method Post -ContentType "application/json" -Body $body -TimeoutSec 45
        $tps = [math]::Round([double]$r.timings.predicted_per_second, 1)
        $txt = ($r.choices[0].message.content -replace "`r|`n", " ").Trim()
        if ($txt.Length -gt 55) { $txt = $txt.Substring(0, 55) + "..." }
        return "OK ($tps tok/s) -> `"$txt`""
    } catch {
        return "ERROR en prueba: $($_.Exception.Message)"
    }
}

# --- Modo CLI rapido: qwen4 start [256k] [q2|q3] | qwen4 stop | qwen4 status ---
if ($CliAction -ne "") {
    switch ($CliAction.ToLowerInvariant()) {
        "start" {
            foreach ($a in $ExtraArgs) {
                $al = $a.ToLowerInvariant()
                if ($al -match '^\d+[km]?$') { $Cfg.CustomCtx = $al }
                elseif ($al -match '^q?2|iq2') {
                    for ($i = 0; $i -lt $InstalledModels.Count; $i++) { if ($InstalledModels[$i].Is2Bit) { $Cfg.ModelIdx = $i; break } }
                }
                elseif ($al -match '^q?3|iq3') {
                    for ($i = 0; $i -lt $InstalledModels.Count; $i++) { if (-not $InstalledModels[$i].Is2Bit) { $Cfg.ModelIdx = $i; break } }
                }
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
                    Write-Host "  Modelo   : $($st.State.model_label) (alias: $($st.State.alias))"
                    Write-Host "  API      : $($st.Url)/v1"
                    Write-Host "  Contexto : $($st.State.context) ($($st.State.ctx_label)) | KV: $($st.State.kv_quant) | -ncmoe $($st.State.cpu_moe) | MTP: $($st.State.mtp)"
                }
                Write-Host "  GPU      : $($st.Hw.Gpu) | VRAM $($st.Hw.Vram)"
                Write-Host "  Sistema  : CPU $($st.Hw.CpuPct)% | RAM $($st.Hw.RamUsed)/$($st.Hw.RamTot) GB (Servidor: $($st.RamGb) GB)"
            } else {
                Write-Host "Estado: DETENIDO | GPU: $($st.Hw.Gpu) | VRAM: $($st.Hw.Vram)" -ForegroundColor Yellow
            }
            exit 0
        }
    }
}

# Sincronizar configuracion inicial del menu con el estado activo si ya esta corriendo
$initState = Get-SavedState
if ($initState -and (Get-ServerProcesses).Count -gt 0) {
    if ($initState.model_id) {
        for ($i = 0; $i -lt $InstalledModels.Count; $i++) {
            if ($InstalledModels[$i].Id -eq $initState.model_id) { $Cfg.ModelIdx = $i; break }
        }
    }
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
    $mSel = $eff.Model
    $mText = if ($mSel) { "$($mSel.Label) [$($mSel.ShortTag)]" } else { "(Sin modelos en models/)" }

    Write-Host "==========================================================================" -ForegroundColor DarkCyan
    Write-Host "  QWEN4-35B-A3B LOCAL  |  Controlador para OpenCode / Hermes Agent / IA" -ForegroundColor Cyan
    Write-Host "==========================================================================" -ForegroundColor DarkCyan

    if ($live.Running) {
        Write-Host -NoNewline "  Estado   : "
        Write-Host "● EN EJECUCION (Health: $($live.Health))  [PID $($live.Pid)]" -ForegroundColor Green
        $mActive = if ($live.State -and $live.State.model_label) { $live.State.model_label } else { "Qwen4-35B-A3B" }
        $ctxActive = if ($live.State) { "$($live.State.ctx_label) | KV $($live.State.kv_quant) | -ncmoe $($live.State.cpu_moe) | MTP $($live.State.mtp)" } else { "Activo" }
        Write-Host "  Activo   : $mActive  ($ctxActive)" -ForegroundColor White
        Write-Host "  Endpoint : $($live.Url)/v1   (alias: $($Cfg.Alias))" -ForegroundColor Gray
    } else {
        Write-Host -NoNewline "  Estado   : "
        Write-Host "○ DETENIDO" -ForegroundColor Yellow
    }
    Write-Host "  GPU      : $($live.Hw.Gpu)  |  VRAM $($live.Hw.Vram)" -ForegroundColor DarkGray
    Write-Host "  Sistema  : CPU $($live.Hw.CpuPct)%  |  RAM $($live.Hw.RamUsed)/$($live.Hw.RamTot) GB  |  Servidor: $($live.RamGb) GB" -ForegroundColor DarkGray
    Write-Host "--------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host "  [↑/↓] Mover   [←/→] Cambiar valor   [Enter] Ejecutar   [Q/Esc] Salir" -ForegroundColor DarkGray
    Write-Host "--------------------------------------------------------------------------" -ForegroundColor DarkGray
    Write-Host ""

    $startLabel = if ($live.Running) { "Reiniciar servidor con la configuracion actual" } else { "Iniciar servidor" }
    $kvDisplay  = if ($eff.KvSelected -eq "auto") { "auto -> $($eff.KvEffective)" } else { $eff.KvSelected }
    $hostDisplay = if ($eff.Host -eq "0.0.0.0") { "0.0.0.0 (WSL2 / LAN + localhost)" } else { "127.0.0.1 (solo este PC)" }
    $mtpDisplay = if ($eff.Mtp) { "Activado (~35-38 tok/s)" } else { "Desactivado (~33 tok/s)" }

    $items = @(
        @{ Text = "▶  $startLabel";                                                       Hint = "" }
        @{ Text = "■  Detener servidor por completo";                                     Hint = "" }
        @{ Text = "   Modelo           : ◄ $mText ►";                                     Hint = "$($InstalledModels.Count) disp." }
        @{ Text = "   Contexto         : ◄ $($eff.ContextLabel) ($($eff.ContextTokens) tok) ►"; Hint = "Enter=custom" }
        @{ Text = "   KV Cache         : ◄ $kvDisplay ►";                                 Hint = "-ncmoe $($eff.CpuMoe)" }
        @{ Text = "   Acceso red       : ◄ $hostDisplay ►";                               Hint = "" }
        @{ Text = "   Puerto           : ◄ $($eff.Port) ►";                               Hint = "Enter=editar" }
        @{ Text = "   Aceleracion MTP  : ◄ $mtpDisplay ►";                                Hint = "" }
        @{ Text = "⚡ Probar inferencia ahora (verificar respuesta y tok/s)";             Hint = "" }
        @{ Text = "   Abrir Chat Web en el navegador ($($live.Url))";                     Hint = "" }
        @{ Text = "   Ver ultimos logs del servidor";                                     Hint = "" }
        @{ Text = "   Actualizar estado / GPU / VRAM / RAM";                              Hint = "" }
        @{ Text = "   Salir del panel (el servidor sigue en segundo plano si corre)";     Hint = "" }
    )

    for ($i = 0; $i -lt $items.Count; $i++) {
        $line = $items[$i].Text
        if ($items[$i].Hint -ne "") { $line += "  [$($items[$i].Hint)]" }
        if ($i -eq $selected) {
            Write-Host ("  > " + $line.PadRight(70)) -BackgroundColor DarkCyan -ForegroundColor White
        } else {
            $fg = if ($i -eq 0) { "Green" } elseif ($i -eq 1) { "Red" } elseif ($i -eq 8) { "Cyan" } else { "Gray" }
            Write-Host ("    " + $line) -ForegroundColor $fg
        }
    }

    if ($lastMsg -ne "") {
        Write-Host ""
        Write-Host "  $lastMsg" -ForegroundColor $lastMsgColor
    }
}

$totalItems = 13
while ($true) {
    Draw-Menu
    $key = [Console]::ReadKey($true)

    switch ($key.Key) {
        "UpArrow"   { $selected = ($selected - 1 + $totalItems) % $totalItems; $lastMsg = "" }
        "DownArrow" { $selected = ($selected + 1) % $totalItems; $lastMsg = "" }
        "LeftArrow" {
            switch ($selected) {
                2 { if ($InstalledModels.Count -gt 0) { $Cfg.ModelIdx = ($Cfg.ModelIdx - 1 + $InstalledModels.Count) % $InstalledModels.Count } }
                3 { $Cfg.CustomCtx = ""; $Cfg.ContextIdx = ($Cfg.ContextIdx - 1 + $Cfg.ContextList.Count) % $Cfg.ContextList.Count }
                4 { $Cfg.KvIdx   = ($Cfg.KvIdx - 1 + $Cfg.KvList.Count) % $Cfg.KvList.Count }
                5 { $Cfg.HostIdx = ($Cfg.HostIdx - 1 + $Cfg.HostList.Count) % $Cfg.HostList.Count }
                6 { if ($Cfg.Port -gt 1024) { $Cfg.Port-- } }
                7 { $Cfg.Mtp = -not $Cfg.Mtp }
            }
        }
        "RightArrow" {
            switch ($selected) {
                2 { if ($InstalledModels.Count -gt 0) { $Cfg.ModelIdx = ($Cfg.ModelIdx + 1) % $InstalledModels.Count } }
                3 { $Cfg.CustomCtx = ""; $Cfg.ContextIdx = ($Cfg.ContextIdx + 1) % $Cfg.ContextList.Count }
                4 { $Cfg.KvIdx   = ($Cfg.KvIdx + 1) % $Cfg.KvList.Count }
                5 { $Cfg.HostIdx = ($Cfg.HostIdx + 1) % $Cfg.HostList.Count }
                6 { if ($Cfg.Port -lt 65535) { $Cfg.Port++ } }
                7 { $Cfg.Mtp = -not $Cfg.Mtp }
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
                    else     { $lastMsg = "Error al iniciar. Revisa los logs."; $lastMsgColor = "Red" }
                }
                1 {
                    $ok = Stop-Server
                    $live = Get-LiveStatus
                    $lastMsg = if ($ok) { "Servidor detenido por completo. VRAM: $($live.Hw.Vram)" } else { "Error al detener." }
                    $lastMsgColor = if ($ok) { "Green" } else { "Red" }
                }
                2 { if ($InstalledModels.Count -gt 0) { $Cfg.ModelIdx = ($Cfg.ModelIdx + 1) % $InstalledModels.Count } }
                3 {
                    Write-Host ""
                    $inp = Read-Host "  Escribe el contexto deseado (ej. 96k, 128k, 256k, 200000)"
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
                4 { $Cfg.KvIdx   = ($Cfg.KvIdx + 1) % $Cfg.KvList.Count }
                5 { $Cfg.HostIdx = ($Cfg.HostIdx + 1) % $Cfg.HostList.Count }
                6 {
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
                7 { $Cfg.Mtp = -not $Cfg.Mtp }
                8 {
                    if ($live.Running) {
                        Write-Host ""
                        Write-Host "  Enviando prueba de inferencia a $($live.Url)/v1..." -ForegroundColor Cyan
                        $res = Test-Inference $live.Url
                        $live = Get-LiveStatus
                        $lastMsg = "Prueba: $res"
                        $lastMsgColor = if ($res.StartsWith("OK")) { "Green" } else { "Red" }
                    } else {
                        $lastMsg = "Primero inicia el servidor (opcion 1)."
                        $lastMsgColor = "Yellow"
                    }
                }
                9 {
                    if ($live.Running) {
                        Start-Process $live.Url
                        $lastMsg = "Abriendo $($live.Url) en el navegador..."
                        $lastMsgColor = "Cyan"
                    } else {
                        $lastMsg = "Primero inicia el servidor (opcion 1)."
                        $lastMsgColor = "Yellow"
                    }
                }
                10 {
                    Clear-Host
                    Write-Host "=== ULTIMAS 40 LINEAS DE LOG ($LogErr) ===" -ForegroundColor Cyan
                    if (Test-Path $LogErr) { Get-Content $LogErr -Tail 40 } else { Write-Host "(Sin logs todavia)" -ForegroundColor Yellow }
                    Write-Host ""
                    Write-Host "Pulsa cualquier tecla para volver al menu..." -ForegroundColor DarkGray
                    [void][Console]::ReadKey($true)
                }
                11 {
                    $InstalledModels = @(Get-InstalledModels)
                    $live = Get-LiveStatus
                    $lastMsg = "Estado y telemetria actualizados."
                    $lastMsgColor = "DarkGray"
                }
                12 { return }
            }
        }
    }
    if ($key.Key -eq "Escape" -or $key.Key -eq "Q") { break }
}
