import ctypes
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.request
import zipfile
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN_DIR = ROOT / "bin" / "llama-cpp"
SERVER_EXE = BIN_DIR / "llama-server.exe"
MODELS_DIR = ROOT / "models"
STATE_FILE = ROOT / ".server-state.json"
LOG_DIR = ROOT / "logs"
LOG_OUT = LOG_DIR / "server.out.log"
LOG_ERR = LOG_DIR / "server.err.log"
TMP_DIR = ROOT / "tmp"
INDEX_HTML = Path(__file__).resolve().parent / "index.html"
WIZARD_HTML = ROOT / "installer" / "wizard.html"

PANEL_PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8787

CATALOG = {
    "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS": {
        "id": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS",
        "label": "Qwen4 35B-A3B · ISTA GSQ-RCO IQ3_XXS",
        "bits": "3.25-bit GSQ-RCO",
        "size_gb": 14.47,
        "engram_gb": 20.27,
        "min_ram_gb": 28,
        "recommended": True,
        "hint": "100.2% calidad del original BF16 (14.5 GB); recomendado para 8–16 GB VRAM y 32 GB RAM",
        "file1": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf",
        "file2": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf",
        "url1": "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf",
        "url2": "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf",
        "engram_family": "ista-ngram",
    },
    "Qwen4-35B-A3B-GSQ-RCO-Q3_K": {
        "id": "Qwen4-35B-A3B-GSQ-RCO-Q3_K",
        "label": "Qwen4 35B-A3B · ISTA GSQ-RCO Q3_K",
        "bits": "3.50-bit GSQ-RCO (K)",
        "size_gb": 15.47,
        "engram_gb": 20.27,
        "min_ram_gb": 28,
        "recommended": True,
        "hint": "Escalar K puro (99.8% calidad): excelente en CPU AVX-512 (8 GB VRAM) y óptimo en 16–24 GB VRAM",
        "file1": "Qwen4-35B-A3B-GSQ-RCO-Q3_K-00001-of-00002.gguf",
        "file2": "Qwen4-35B-A3B-GSQ-RCO-Q3_K-00002-of-00002.gguf",
        "url1": "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/Qwen4-35B-A3B-GSQ-RCO-Q3_K-00001-of-00002.gguf",
        "url2": "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf",
        "engram_family": "ista-ngram",
    },
    "Qwen4-35B-A3B-UD-IQ3_XXS": {
        "id": "Qwen4-35B-A3B-UD-IQ3_XXS",
        "label": "Qwen4 35B-A3B · Unsloth UD-IQ3_XXS",
        "bits": "3-bit dinámico",
        "size_gb": 16.03,
        "engram_gb": 10.73,
        "min_ram_gb": 28,
        "recommended": False,
        "hint": "Alta precisión con descarga total más compacta (Engram IQ4_NL 10.7 GB)",
        "file1": "Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
        "file2": "Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf",
        "url1": "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
        "url2": "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf",
        "engram_family": "unsloth-iq4nl",
    },
    "Qwen4-35B-A3B-UD-IQ2_XS": {
        "id": "Qwen4-35B-A3B-UD-IQ2_XS",
        "label": "Qwen4 35B-A3B · Unsloth UD-IQ2_XS",
        "bits": "2-bit dinámico",
        "size_gb": 12.06,
        "engram_gb": 10.73,
        "min_ram_gb": 15,
        "recommended": False,
        "hint": "Solo para equipos con 16 GB RAM o consultas cortas (evitar en sesiones agénticas largas)",
        "file1": "Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf",
        "file2": "Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf",
        "url1": "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf",
        "url2": "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf",
        "engram_family": "unsloth-iq4nl",
    },
}

_last_sys = {"ts": 0.0, "data": {}}
_install_lock = threading.Lock()
_install_state = {
    "active": False,
    "task": "",
    "target": "",
    "stage": "",
    "progress_pct": 0.0,
    "detail": "",
    "error": "",
    "done": False,
    "cancel_requested": False,
}
_install_proc = {"proc": None}


def _run_hidden(cmd, timeout=5):
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 0
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
        startupinfo=si,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )


def _set_install(**kwargs):
    with _install_lock:
        _install_state.update(kwargs)


def _get_install():
    with _install_lock:
        return dict(_install_state)


def list_models():
    models = []
    if not MODELS_DIR.exists():
        return models
    for sub in sorted(MODELS_DIR.iterdir()):
        if not sub.is_dir():
            continue
        main_files = sorted(sub.glob("*-00001-of-*.gguf"))
        if not main_files:
            main_files = sorted(sub.glob("*.gguf"))
        if not main_files:
            continue
        mf = main_files[0]
        size_gb = round(mf.stat().st_size / (1024 ** 3), 2)
        name = sub.name
        cat = CATALOG.get(name)
        # Verificar si la descarga esta completa (al menos 95% del tamaño esperado si esta en catalogo)
        if cat and size_gb < (cat["size_gb"] * 0.95):
            continue
        is_2bit = "IQ2" in name.upper() or "Q2" in name.upper()
        models.append({
            "id": name,
            "label": cat["label"] if cat else name.replace("Qwen4-35B-A3B-", "Qwen4 35B-A3B · "),
            "path": str(mf),
            "size_gb": size_gb,
            "bits": cat["bits"] if cat else ("2-bit dinámico" if is_2bit else "3-bit dinámico"),
            "hint": cat["hint"] if cat else ("Más ligero en RAM" if is_2bit else "Mayor precisión"),
            "recommended_for_hw": False,
            "hw_reason": "",
        })
    if models:
        ram_tot = (get_system_telemetry() or {}).get("ram_total_gb", 32.0) or 32.0
        pref = (
            ["Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-GSQ-RCO-Q3_K", "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ2_XS"]
            if ram_tot >= 26.0 else
            ["Qwen4-35B-A3B-UD-IQ2_XS", "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4-35B-A3B-GSQ-RCO-Q3_K"]
        )
        best = None
        for pid in pref:
            best = next((m for m in models if m["id"].lower() == pid.lower()), None)
            if best:
                break
        best = best or models[0]
        best["recommended_for_hw"] = True
        best["hw_reason"] = (
            "Mejor equilibrio calidad/velocidad/RAM para tu hardware (agentes largos y uso diario)"
            if ram_tot >= 26.0 else
            "Recomendado para equipos con 16 GB RAM"
        )
        models.sort(key=lambda m: not m["recommended_for_hw"])
    return models


def get_catalog_status():
    installed_ids = {m["id"] for m in list_models()}
    items = []
    for mid, info in CATALOG.items():
        d = dict(info)
        has_engram = find_existing_engram(info.get("engram_family", "unsloth-iq4nl")) is not None
        d["installed"] = mid in installed_ids
        d["download_gb"] = info["size_gb"] if has_engram else round(info["size_gb"] + info["engram_gb"], 2)
        d["engram_shared"] = has_engram and not d["installed"]
        items.append(d)
    return items


def find_existing_engram(family="unsloth-iq4nl"):
    if not MODELS_DIR.exists():
        return None
    for f in MODELS_DIR.rglob("*-00002-of-00002.gguf"):
        sz = f.stat().st_size
        if family == "ista-ngram" and sz >= 20_000_000_000:
            return f
        if family == "unsloth-iq4nl" and 10_000_000_000 <= sz < 16_000_000_000:
            return f
    return None


def parse_context(val):
    s = str(val).strip().lower()
    m = re.match(r"^(\d+)\s*k$", s)
    if m:
        return int(m.group(1)) * 1024
    m = re.match(r"^(\d+)\s*m$", s)
    if m:
        return int(m.group(1)) * 1048576
    return int(s)


def compute_offload(model_id, ctx_tokens, kv_selected, vram_gb=8.0):
    kv_eff = kv_selected
    if kv_eff == "auto":
        kv_eff = "q4_0" if (ctx_tokens >= 196608 and vram_gb <= 10.0) else "q8_0"

    is_2bit = "IQ2" in model_id.upper() or "Q2" in model_id.upper()
    is_ista_compact = "GSQ-RCO-IQ3_XXS" in model_id.upper()
    if vram_gb >= 22.0:
        ncmoe = 0 if is_2bit else (8 if ctx_tokens >= 196608 else 0)
    elif vram_gb >= 15.0:
        if is_2bit:
            ncmoe = 6 if ctx_tokens >= 196608 else 0
        elif is_ista_compact:
            ncmoe = 10 if ctx_tokens >= 262144 else (6 if ctx_tokens >= 131072 else 3)
        else:
            ncmoe = 14 if ctx_tokens >= 262144 else (10 if ctx_tokens >= 131072 else 6)
    elif vram_gb >= 11.0:
        ncmoe = 24 if is_2bit else (26 if is_ista_compact else 28)
    else:
        # Calibrado para 8 GB VRAM (RTX 4060 / 3060 Ti / 2070S) sin spill WDDM
        if is_2bit:
            if ctx_tokens >= 393216:
                ncmoe = 40
            elif ctx_tokens >= 196608:
                ncmoe = 39 if kv_eff == "q4_0" else 40
            elif ctx_tokens >= 131072:
                ncmoe = 36 if kv_eff == "q4_0" else 37
            else:
                ncmoe = 34
        else:
            if ctx_tokens >= 393216:
                ncmoe = 40
            elif ctx_tokens >= 196608:
                ncmoe = (39 if is_ista_compact else 40) if kv_eff == "q4_0" else 40
            elif ctx_tokens >= 131072:
                ncmoe = 36 if kv_eff == "q4_0" else (37 if is_ista_compact else 38)
            else:
                ncmoe = 35 if is_ista_compact else 36
    return kv_eff, ncmoe


def resolve_ram_limit_gb(selected="auto"):
    s = str(selected if selected is not None else "auto").strip().lower()
    if s in ("0", "none", "off", "unlimited"):
        return 0
    if s.isdigit():
        val = int(s)
        if 6 <= val <= 256:
            return val
    ram_tot = (get_system_telemetry() or {}).get("ram_total_gb", 32.0) or 32.0
    if ram_tot >= 56.0:
        return min(42, int(ram_tot - 16.0))
    if ram_tot >= 26.0:
        return max(14, int(ram_tot * 0.52))
    return max(8, int(ram_tot - 5.0))


def apply_process_ram_limit(pid, limit_gb):
    try:
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        k32.OpenProcess.argtypes = [ctypes.c_uint32, ctypes.c_int, ctypes.c_uint32]
        k32.OpenProcess.restype = ctypes.c_void_p
        k32.SetProcessWorkingSetSizeEx.argtypes = [
            ctypes.c_void_p,
            ctypes.c_size_t,
            ctypes.c_size_t,
            ctypes.c_uint32,
        ]
        k32.SetProcessWorkingSetSizeEx.restype = ctypes.c_int
        k32.CloseHandle.argtypes = [ctypes.c_void_p]
        k32.CloseHandle.restype = ctypes.c_int

        h_proc = k32.OpenProcess(0x0100 | 0x0400, 0, int(pid))
        if not h_proc:
            return False, ctypes.get_last_error()
        try:
            min_bytes = 64 * 1024 * 1024
            if limit_gb > 0:
                max_bytes = int(limit_gb) * 1024 * 1024 * 1024
                flags = 0x00000004 | 0x00000002  # HARDWS_MAX_ENABLE | HARDWS_MIN_DISABLE
            else:
                max_bytes = 1024 * 1024 * 1024
                flags = 0x00000008 | 0x00000002  # HARDWS_MAX_DISABLE | HARDWS_MIN_DISABLE
            ok = bool(k32.SetProcessWorkingSetSizeEx(h_proc, min_bytes, max_bytes, flags))
            return ok, 0 if ok else ctypes.get_last_error()
        finally:
            k32.CloseHandle(h_proc)
    except Exception:
        return False, -1


def apply_ram_limit_to_running_server(selected="auto"):
    procs = get_llama_pids()
    if not procs:
        return {"ok": False, "error": "El servidor está detenido."}
    limit_gb = resolve_ram_limit_gb(selected)
    ok, err = apply_process_ram_limit(procs[0]["pid"], limit_gb)
    if not ok:
        return {"ok": False, "error": f"No se pudo aplicar el límite de RAM (Win32 error {err})."}
    state = get_saved_state() or {"pid": procs[0]["pid"]}
    state["ram_limit_gb"] = limit_gb
    state["ram_limit_selected"] = str(selected or "auto").strip()
    try:
        STATE_FILE.write_text(json.dumps(state, indent=2), encoding="utf-8")
    except Exception:
        pass
    return {
        "ok": True,
        "pid": procs[0]["pid"],
        "ram_limit_gb": limit_gb,
        "ram_limit_selected": state["ram_limit_selected"],
    }


def get_saved_state():
    if STATE_FILE.exists():
        try:
            return json.loads(STATE_FILE.read_text(encoding="utf-8"))
        except Exception:
            return None
    return None


def get_llama_pids():
    try:
        ps = (
            "Get-CimInstance Win32_Process -Filter \"Name='llama-server.exe'\" | "
            "Select-Object ProcessId, ExecutablePath, WorkingSetSize | ConvertTo-Json -Compress"
        )
        r = _run_hidden(["powershell", "-NoProfile", "-Command", ps], timeout=5)
        txt = r.stdout.strip()
        if not txt:
            return []
        data = json.loads(txt)
        if isinstance(data, dict):
            data = [data]
        expected = str(SERVER_EXE).lower()
        exact = []
        any_srv = []
        for p in data:
            ep = (p.get("ExecutablePath") or "").lower()
            item = {
                "pid": int(p["ProcessId"]),
                "ram_gb": round((p.get("WorkingSetSize") or 0) / (1024 ** 3), 2),
            }
            if ep == expected:
                exact.append(item)
            else:
                any_srv.append(item)
        return exact or any_srv
    except Exception:
        return []


def get_cuda_version():
    try:
        r = _run_hidden(["nvidia-smi"], timeout=3)
        m = re.search(r"CUDA\s+(?:UMD\s+)?Version:\s*(\d+\.\d+)", r.stdout)
        if m:
            return m.group(1)
    except Exception:
        pass
    return None


def get_gpu_telemetry():
    try:
        r = _run_hidden([
            "nvidia-smi",
            "--query-gpu=name,temperature.gpu,fan.speed,clocks.current.graphics,utilization.gpu,memory.used,memory.total,power.draw,power.limit",
            "--format=csv,noheader,nounits",
        ], timeout=3)
        line = (r.stdout.strip().splitlines() or [""])[0]
        parts = [p.strip() for p in line.split(",")]
        if len(parts) >= 7:
            def _f(v):
                try:
                    return float(v)
                except Exception:
                    return None
            return {
                "name": parts[0],
                "temp_c": _f(parts[1]),
                "fan_pct": _f(parts[2]),
                "clock_mhz": _f(parts[3]),
                "util_pct": _f(parts[4]),
                "vram_used_mb": _f(parts[5]),
                "vram_total_mb": _f(parts[6]),
                "power_w": _f(parts[7]) if len(parts) > 7 else None,
                "power_limit_w": _f(parts[8]) if len(parts) > 8 else None,
            }
    except Exception:
        pass
    return None


def get_system_telemetry():
    now = time.time()
    if now - _last_sys["ts"] < 1.2 and _last_sys["data"]:
        return _last_sys["data"]
    try:
        ps = (
            "$os = Get-CimInstance Win32_OperatingSystem; "
            "$cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1); "
            "$tot = [math]::Round($os.TotalVisibleMemorySize/1MB, 2); "
            "$free = [math]::Round($os.FreePhysicalMemory/1MB, 2); "
            "$used = [math]::Round($tot - $free, 2); "
            "$cpuTemp = $null; "
            "foreach ($ns in @('root/LibreHardwareMonitor','root/OpenHardwareMonitor')) { "
            "  $s = Get-CimInstance -Namespace $ns -ClassName Sensor -ErrorAction SilentlyContinue | Where-Object { $_.SensorType -eq 'Temperature' -and $_.Name -match 'Package|Tctl|Tdie|CPU' } | Select-Object -First 1; "
            "  if ($s -and $s.Value) { $cpuTemp = [math]::Round([double]$s.Value, 1); break } "
            "}; "
            "if ($null -eq $cpuTemp) { "
            "  $tz = Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue | Select-Object -First 1; "
            "  if ($tz -and $tz.CurrentTemperature -gt 2732) { $cpuTemp = [math]::Round(($tz.CurrentTemperature - 2732)/10, 1) } "
            "}; "
            "[PSCustomObject]@{ "
            "cpu_name = $cpu.Name.Trim(); "
            "cpu_cores = [int]$cpu.NumberOfCores; "
            "cpu_threads = [int]$cpu.NumberOfLogicalProcessors; "
            "cpu_pct = [int]($cpu.LoadPercentage); "
            "cpu_ghz = [math]::Round($cpu.CurrentClockSpeed/1000, 2); "
            "cpu_temp_c = $cpuTemp; "
            "ram_used_gb = $used; "
            "ram_free_gb = $free; "
            "ram_total_gb = $tot; "
            "ram_pct = [math]::Round(($used / $tot) * 100, 1) "
            "} | ConvertTo-Json -Compress"
        )
        r = _run_hidden(["powershell", "-NoProfile", "-Command", ps], timeout=5)
        data = json.loads(r.stdout.strip())
        _last_sys["ts"] = now
        _last_sys["data"] = data
        return data
    except Exception:
        return _last_sys["data"] or {}


def get_preflight():
    gpu = get_gpu_telemetry()
    sys_info = get_system_telemetry()
    cuda_ver = get_cuda_version()
    disk = shutil.disk_usage(str(ROOT))
    free_gb = round(disk.free / (1024 ** 3), 1)
    vram_gb = round((gpu["vram_total_mb"] / 1024.0), 1) if (gpu and gpu.get("vram_total_mb")) else 0.0
    ram_gb = sys_info.get("ram_total_gb", 0.0)
    llama_ok = SERVER_EXE.exists()
    models = list_models()
    opencode_cfg = Path.home() / ".config" / "opencode" / "opencode.json"
    opencode_ready = False
    if opencode_cfg.exists():
        try:
            opencode_ready = "llama-local" in opencode_cfg.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            pass

    return {
        "ready": llama_ok and len(models) > 0,
        "llama_installed": llama_ok,
        "models_count": len(models),
        "opencode_configured": opencode_ready,
        "cuda_version": cuda_ver,
        "disk_free_gb": free_gb,
        "checks": {
            "gpu": {
                "ok": vram_gb >= 7.5,
                "status": "ok" if vram_gb >= 7.5 else "fail",
                "detected": f"{gpu['name']} ({vram_gb} GB VRAM · CUDA {cuda_ver or '?'})" if gpu else "No se detectó GPU NVIDIA (nvidia-smi)",
                "required": "GPU NVIDIA ≥ 8 GB VRAM con driver CUDA 12.4+",
            },
            "ram": {
                "ok": ram_gb >= 28.0,
                "status": "ok" if ram_gb >= 28.0 else ("warn" if ram_gb >= 15.0 else "fail"),
                "detected": f"{ram_gb} GB RAM ({sys_info.get('cpu_name', 'CPU')})",
                "required": "32 GB RAM recomendados (16 GB mínimo con UD-IQ2_XS)",
            },
            "disk": {
                "ok": free_gb >= 30.0,
                "status": "ok" if free_gb >= 30.0 else "warn",
                "detected": f"{free_gb} GB libres en {ROOT.drive}\\",
                "required": "≥ 30 GB libres en SSD (NVMe/SATA)",
            },
        },
        "catalog": get_catalog_status(),
    }


def _download_with_progress(url, dest_path, label, base_pct=0.0, span_pct=100.0):
    dest_path.parent.mkdir(parents=True, exist_ok=True)
    # Obtener tamaño total con HEAD si es posible
    total_bytes = 0
    try:
        req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "ia-local-installer"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            total_bytes = int(resp.headers.get("Content-Length", "0") or 0)
    except Exception:
        pass

    cmd = ["curl.exe", "-L", "--fail", "-C", "-", "--retry", "5", "-s", "-S", "-o", str(dest_path), url]
    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 0
    proc = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        startupinfo=si,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    _install_proc["proc"] = proc

    last_size = dest_path.stat().st_size if dest_path.exists() else 0
    last_t = time.time()

    while proc.poll() is None:
        if _get_install().get("cancel_requested"):
            proc.terminate()
            _install_proc["proc"] = None
            raise RuntimeError("Instalación cancelada por el usuario.")
        time.sleep(0.6)
        cur = dest_path.stat().st_size if dest_path.exists() else 0
        now = time.time()
        dt = max(now - last_t, 0.1)
        speed_mb = max(0.0, (cur - last_size) / dt / (1024 * 1024))
        last_size, last_t = cur, now
        if total_bytes > 0:
            frac = min(1.0, cur / total_bytes)
            pct = base_pct + frac * span_pct
            detail = f"{label}: {cur / (1024**3):.2f} / {total_bytes / (1024**3):.2f} GB ({speed_mb:.1f} MB/s)"
        else:
            pct = base_pct + span_pct * 0.5
            detail = f"{label}: {cur / (1024**2):.0f} MB ({speed_mb:.1f} MB/s)"
        _set_install(progress_pct=round(pct, 1), detail=detail)

    _install_proc["proc"] = None
    if proc.returncode != 0:
        err = (proc.stderr.read() or b"").decode("utf-8", errors="ignore").strip()
        raise RuntimeError(f"Error descargando {label}: {err or f'curl exit {proc.returncode}'}")


def _worker_install_llama():
    try:
        _set_install(active=True, task="llama", target="llama.cpp", stage="Consultando última release de llama.cpp...", progress_pct=2.0, detail="", error="", done=False, cancel_requested=False)
        req = urllib.request.Request("https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=8", headers={"User-Agent": "ia-local-installer"})
        with urllib.request.urlopen(req, timeout=15) as resp:
            releases = json.loads(resp.read().decode("utf-8"))

        cuda_ver = get_cuda_version() or "12.4"
        try:
            prefer_13 = float(cuda_ver) >= 13.0
        except Exception:
            prefer_13 = False

        chosen_llama = None
        chosen_cudart = None
        chosen_tag = ""
        patterns = ["cuda-13.5-x64.zip", "cuda-12.4-x64.zip"] if prefer_13 else ["cuda-12.4-x64.zip", "cuda-13.5-x64.zip"]

        for rel in releases:
            assets = rel.get("assets") or []
            for pat in patterns:
                la = next((a for a in assets if a["name"].startswith("llama-") and a["name"].endswith(f"-bin-win-{pat}")), None)
                ca = next((a for a in assets if a["name"].startswith("cudart-llama-bin-win-") and a["name"].endswith(pat)), None)
                if la and ca:
                    chosen_llama, chosen_cudart, chosen_tag = la, ca, rel.get("tag_name", "")
                    break
            if chosen_llama:
                break

        if not chosen_llama:
            raise RuntimeError("No se encontraron binarios Windows CUDA en GitHub Releases de llama.cpp.")

        TMP_DIR.mkdir(parents=True, exist_ok=True)
        z1 = TMP_DIR / chosen_llama["name"]
        z2 = TMP_DIR / chosen_cudart["name"]

        _set_install(stage=f"Descargando llama.cpp ({chosen_tag})...")
        _download_with_progress(chosen_llama["browser_download_url"], z1, chosen_llama["name"], 5.0, 40.0)
        _download_with_progress(chosen_cudart["browser_download_url"], z2, chosen_cudart["name"], 45.0, 40.0)

        _set_install(stage="Extrayendo binarios CUDA...", progress_pct=88.0, detail=str(BIN_DIR))
        stop_server()
        BIN_DIR.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(z1, "r") as zf:
            zf.extractall(BIN_DIR)
        with zipfile.ZipFile(z2, "r") as zf:
            zf.extractall(BIN_DIR)

        shutil.rmtree(TMP_DIR, ignore_errors=True)
        _set_install(active=False, done=True, progress_pct=100.0, stage=f"llama.cpp {chosen_tag} instalado correctamente.", detail="Listo para cargar modelos.")
    except Exception as e:
        _set_install(active=False, done=False, error=str(e), stage="Error en instalación")


def _worker_install_model(model_id):
    try:
        cat = CATALOG.get(model_id)
        if not cat:
            raise RuntimeError(f"Modelo desconocido: {model_id}")

        _set_install(active=True, task="model", target=model_id, stage=f"Preparando {cat['label']}...", progress_pct=1.0, detail="", error="", done=False, cancel_requested=False)
        mdir = MODELS_DIR / model_id
        mdir.mkdir(parents=True, exist_ok=True)

        f1 = mdir / cat["file1"]
        f2 = mdir / cat["file2"]
        engram_family = cat.get("engram_family", "unsloth-iq4nl")
        min_engram_bytes = 20_000_000_000 if engram_family == "ista-ngram" else 10_000_000_000
        existing_engram = find_existing_engram(engram_family)

        need_engram = not (f2.exists() and f2.stat().st_size >= min_engram_bytes)
        if need_engram and existing_engram and existing_engram != f2:
            if f2.exists():
                f2.unlink()
            os.link(str(existing_engram), str(f2))
            need_engram = False
            _set_install(detail=f"Tabla n-gram/Engram compartida por HardLink (ahorra {cat['engram_gb']} GB).")

        span1 = 50.0 if need_engram else 95.0
        _set_install(stage=f"Descargando pesos principales ({cat['size_gb']} GB)...")
        _download_with_progress(cat["url1"], f1, cat["file1"], 2.0, span1)

        if need_engram:
            engram_label = "n-gram Q8_0" if engram_family == "ista-ngram" else "Engram IQ4_NL"
            _set_install(stage=f"Descargando tabla {engram_label} ({cat['engram_gb']} GB)...")
            _download_with_progress(cat["url2"], f2, cat["file2"], 52.0, 46.0)

        _set_install(active=False, done=True, progress_pct=100.0, stage=f"{cat['label']} instalado.", detail="Ya puedes seleccionarlo en el Panel de Control.")
    except Exception as e:
        _set_install(active=False, done=False, error=str(e), stage="Error en descarga")


def sync_opencode_if_configured(state):
    cfg_path = Path.home() / ".config" / "opencode" / "opencode.json"
    if not cfg_path.exists():
        return
    try:
        data = json.loads(cfg_path.read_text(encoding="utf-8"))
        prov = (data.get("providers") or {}).get("llama-local")
        if not prov:
            return
        port = int(state.get("port", 8080))
        alias = state.get("alias", "qwen4-35b-a3b")
        ctx_tokens = int(state.get("context", 262144))
        ctx_label = str(state.get("ctx_label", f"{ctx_tokens // 1024}K")).upper()
        quant = str(state.get("model_id", "")).replace("Qwen4-35B-A3B-", "") or "Local"
        out_lim = min(32768, ctx_tokens // 4)
        prov.setdefault("settings", {})["baseURL"] = f"http://127.0.0.1:{port}/v1"
        m = (prov.get("models") or {}).get(alias)
        if m is not None:
            m["name"] = f"Qwen4-35B-A3B · {quant} ({ctx_label})"
            m.setdefault("limit", {})["context"] = ctx_tokens
            m["limit"]["output"] = out_lim
        cfg_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    except Exception:
        pass


def configure_opencode(port=8080):
    cfg_dir = Path.home() / ".config" / "opencode"
    cfg_dir.mkdir(parents=True, exist_ok=True)
    cfg_path = cfg_dir / "opencode.json"
    if cfg_path.exists():
        backup = cfg_dir / f"opencode.backup-{int(time.time())}.json"
        shutil.copy2(cfg_path, backup)

    st = get_saved_state() or {}
    ctx_tokens = int(st.get("context", 262144))
    ctx_label = str(st.get("ctx_label", "256K")).upper()
    quant = str(st.get("model_id", "")).replace("Qwen4-35B-A3B-", "") or "Local"
    out_lim = min(32768, ctx_tokens // 4)

    data = {
        "$schema": "https://opencode.ai/config.json",
        "providers": {
            "llama-local": {
                "name": "Local Qwen4 (llama.cpp)",
                "package": "aisdk:@ai-sdk/openai-compatible",
                "settings": {
                    "baseURL": f"http://127.0.0.1:{port}/v1",
                    "apiKey": "local",
                },
                "models": {
                    "qwen4-35b-a3b": {
                        "name": f"Qwen4-35B-A3B · {quant} ({ctx_label})",
                        "reasoning": True,
                        "tool_call": True,
                        "limit": {
                            "context": ctx_tokens,
                            "output": out_lim,
                        },
                    }
                },
            }
        },
        "model": "llama-local/qwen4-35b-a3b",
    }
    cfg_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return {"ok": True, "path": str(cfg_path)}


def get_server_status():
    procs = get_llama_pids()
    state = get_saved_state()
    if not procs:
        return {"running": False, "health": "stopped", "pid": None, "ram_gb": 0, "state": state}

    p = procs[0]
    port = (state or {}).get("port", 8080)
    host = (state or {}).get("host", "127.0.0.1")
    h_host = "127.0.0.1" if host == "0.0.0.0" else host
    health = "starting"
    try:
        with urllib.request.urlopen(f"http://{h_host}:{port}/health", timeout=1.5) as resp:
            body = json.loads(resp.read().decode("utf-8"))
            health = body.get("status", "ok")
    except Exception:
        pass

    return {
        "running": True,
        "health": health,
        "pid": p["pid"],
        "ram_gb": p["ram_gb"],
        "url": f"http://{h_host}:{port}",
        "api_url": f"http://{h_host}:{port}/v1",
        "state": state,
    }


def stop_server():
    procs = get_llama_pids()
    state = get_saved_state()
    pids = {p["pid"] for p in procs}
    if state and state.get("pid"):
        pids.add(int(state["pid"]))

    for pid in pids:
        _run_hidden(["taskkill", "/F", "/PID", str(pid)], timeout=4)

    for _ in range(20):
        if not get_llama_pids():
            break
        time.sleep(0.25)

    if STATE_FILE.exists():
        try:
            STATE_FILE.unlink()
        except Exception:
            pass
    return {"ok": True, "running": False}


def start_server(cfg):
    if not SERVER_EXE.exists():
        return {"ok": False, "error": "llama.cpp no está instalado. Usa el Asistente de Instalación."}

    models = list_models()
    model_id = cfg.get("model_id") or (models[0]["id"] if models else "")
    chosen = next((m for m in models if m["id"] == model_id), None)
    if not chosen:
        return {"ok": False, "error": f"Modelo no encontrado: {model_id}"}

    stop_server()

    gpu = get_gpu_telemetry()
    vram_gb = (gpu["vram_total_mb"] / 1024.0) if (gpu and gpu.get("vram_total_mb")) else 8.0
    sys_info = get_system_telemetry()
    logical_threads = sys_info.get("cpu_threads") or os.cpu_count() or 8
    default_threads = max(4, logical_threads - 2)

    ctx_label = str(cfg.get("context", "256k"))
    ctx_tokens = parse_context(ctx_label)
    kv_sel = cfg.get("kv_quant", "auto")
    kv_eff, ncmoe = compute_offload(chosen["id"], ctx_tokens, kv_sel, vram_gb)
    if cfg.get("cpu_moe"):
        ncmoe = int(cfg["cpu_moe"])

    host = cfg.get("host", "127.0.0.1")
    port = int(cfg.get("port", 8080))
    mtp = bool(cfg.get("mtp", True))
    threads = int(cfg.get("threads", default_threads))
    alias = cfg.get("alias", "qwen4-35b-a3b")
    ram_limit_sel = str(cfg.get("ram_limit", "auto"))
    ram_limit_gb = resolve_ram_limit_gb(ram_limit_sel)

    args = [
        str(SERVER_EXE),
        "-m", chosen["path"],
        "--alias", alias,
        "-ngl", "99",
        "--n-cpu-moe", str(ncmoe),
        "-ot", "per_layer_token_embd=CPU",
        "--lazy-mode", "on",
        "-fa", "on",
        "-ctk", kv_eff,
        "-ctv", kv_eff,
        "-c", str(ctx_tokens),
        "-np", "1",
        "--cache-reuse", "256",
        "-t", str(threads),
        "--jinja",
        "--metrics",
        "--temp", "1.0",
        "--top-p", "0.95",
        "--top-k", "20",
        "--min-p", "0.0",
        "--host", host,
        "--port", str(port),
    ]
    if mtp:
        args += ["--spec-type", "draft-mtp", "--spec-draft-n-max", "2"]

    LOG_DIR.mkdir(parents=True, exist_ok=True)
    out_f = open(LOG_OUT, "wb")
    err_f = open(LOG_ERR, "wb")

    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 0
    proc = subprocess.Popen(
        args,
        stdout=out_f,
        stderr=err_f,
        startupinfo=si,
        creationflags=subprocess.CREATE_NO_WINDOW | subprocess.DETACHED_PROCESS,
    )
    if ram_limit_gb > 0:
        apply_process_ram_limit(proc.pid, ram_limit_gb)

    h_host = "127.0.0.1" if host == "0.0.0.0" else host
    ready = False
    for _ in range(60):
        time.sleep(0.5)
        if proc.poll() is not None:
            break
        try:
            with urllib.request.urlopen(f"http://{h_host}:{port}/health", timeout=1.5) as resp:
                if json.loads(resp.read().decode("utf-8")).get("status") == "ok":
                    ready = True
                    break
        except Exception:
            pass

    if not ready:
        stop_server()
        tail = read_logs(25)
        return {"ok": False, "error": "El servidor no pudo arrancar.", "logs": tail}

    state = {
        "pid": proc.pid,
        "model_id": chosen["id"],
        "model_label": chosen["label"],
        "alias": alias,
        "host": host,
        "port": port,
        "context": ctx_tokens,
        "ctx_label": ctx_label,
        "kv_quant": kv_eff,
        "kv_selected": kv_sel,
        "cpu_moe": ncmoe,
        "mtp": mtp,
        "ram_limit_gb": ram_limit_gb,
        "ram_limit_selected": ram_limit_sel,
        "started_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
    }
    STATE_FILE.write_text(json.dumps(state, indent=2), encoding="utf-8")
    sync_opencode_if_configured(state)
    return {"ok": True, "state": state}


def read_logs(lines=60):
    if not LOG_ERR.exists():
        return ""
    try:
        content = LOG_ERR.read_text(encoding="utf-8", errors="replace").splitlines()
        return "\n".join(content[-lines:])
    except Exception:
        return ""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def _send_json(self, obj, code=200):
        raw = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        if self.path == "/" or self.path.startswith("/?"):
            raw = INDEX_HTML.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
        elif self.path == "/wizard" or self.path.startswith("/wizard?"):
            raw = WIZARD_HTML.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
        elif self.path == "/api/status":
            self._send_json({
                "server": get_server_status(),
                "models": list_models(),
                "gpu": get_gpu_telemetry(),
                "system": get_system_telemetry(),
                "install": _get_install(),
            })
        elif self.path == "/api/preflight":
            self._send_json(get_preflight())
        elif self.path == "/api/install/progress":
            self._send_json(_get_install())
        elif self.path.startswith("/api/logs"):
            self._send_json({"logs": read_logs(60)})
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0") or 0)
        body = json.loads(self.rfile.read(length).decode("utf-8")) if length > 0 else {}
        if self.path == "/api/start":
            res = start_server(body)
            self._send_json(res, 200 if res.get("ok") else 500)
        elif self.path == "/api/stop":
            self._send_json(stop_server())
        elif self.path == "/api/ram-limit":
            res = apply_ram_limit_to_running_server(body.get("ram_limit", "auto"))
            self._send_json(res, 200 if res.get("ok") else 400)
        elif self.path == "/api/preview-offload":
            gpu = get_gpu_telemetry()
            vram_gb = (gpu["vram_total_mb"] / 1024.0) if (gpu and gpu.get("vram_total_mb")) else 8.0
            ctx_tokens = parse_context(body.get("context", "256k"))
            kv_eff, ncmoe = compute_offload(body.get("model_id", ""), ctx_tokens, body.get("kv_quant", "auto"), vram_gb)
            self._send_json({"ctx_tokens": ctx_tokens, "kv_eff": kv_eff, "cpu_moe": ncmoe})
        elif self.path == "/api/install/llama":
            if _get_install().get("active"):
                self._send_json({"ok": False, "error": "Ya hay una instalación en curso."}, 409)
            else:
                threading.Thread(target=_worker_install_llama, daemon=True).start()
                self._send_json({"ok": True})
        elif self.path == "/api/install/model":
            mid = body.get("model_id", "")
            if _get_install().get("active"):
                self._send_json({"ok": False, "error": "Ya hay una descarga en curso."}, 409)
            elif mid not in CATALOG:
                self._send_json({"ok": False, "error": "Modelo no válido."}, 400)
            else:
                threading.Thread(target=_worker_install_model, args=(mid,), daemon=True).start()
                self._send_json({"ok": True})
        elif self.path == "/api/install/cancel":
            _set_install(cancel_requested=True)
            p = _install_proc.get("proc")
            if p and p.poll() is None:
                try:
                    p.terminate()
                except Exception:
                    pass
            self._send_json({"ok": True})
        elif self.path == "/api/setup/opencode":
            port = int(body.get("port", 8080))
            self._send_json(configure_opencode(port))
        elif self.path == "/api/launch/cli":
            bat = ROOT / "qwen4.bat"
            if bat.exists():
                subprocess.Popen(["cmd.exe", "/c", "start", "", str(bat)], shell=False)
                self._send_json({"ok": True})
            else:
                self._send_json({"ok": False, "error": "No se encontró qwen4.bat"}, 404)
        elif self.path == "/api/test":
            st = get_server_status()
            if not st.get("running"):
                self._send_json({"ok": False, "error": "El servidor está detenido."}, 400)
            else:
                try:
                    payload = json.dumps({
                        "model": (st.get("state") or {}).get("alias", "qwen4-35b-a3b"),
                        "messages": [{"role": "user", "content": "Responde en 5 palabras: estoy operando en local."}],
                        "max_tokens": 32,
                        "chat_template_kwargs": {"enable_thinking": False},
                    }).encode("utf-8")
                    req = urllib.request.Request(
                        f"{st['url']}/v1/chat/completions",
                        data=payload,
                        headers={"Content-Type": "application/json"},
                        method="POST",
                    )
                    with urllib.request.urlopen(req, timeout=45) as resp:
                        r = json.loads(resp.read().decode("utf-8"))
                    tps = round((r.get("timings") or {}).get("predicted_per_second", 0), 1)
                    txt = (r["choices"][0]["message"]["content"] or "").strip()
                    self._send_json({"ok": True, "tps": tps, "reply": txt})
                except Exception as e:
                    self._send_json({"ok": False, "error": str(e)}, 500)
        else:
            self.send_response(404)
            self.end_headers()


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PANEL_PORT), Handler)
    if sys.stdout is not None:
        try:
            print(f"Qwen4 Panel escuchando en http://127.0.0.1:{PANEL_PORT}", flush=True)
        except Exception:
            pass
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
