# LOGS.md — Bitácora Técnica, Decisiones e Incidentes (`ia-local`)

Registro cronológico de arquitectura, benchmarks reales, incidencias resueltas y releases del proyecto.

---

## 2026-12-24 — v1.0.0 (Lanzamiento inicial y arquitectura replicable)

### 1. Diagnóstico de Hardware de Referencia
- **CPU:** AMD Ryzen 5 7600 (6C/12T, Zen 4 con **AVX-512** → `llama.cpp` carga automáticamente `ggml-cpu-zen4.dll`).
- **RAM:** 32 GB DDR5-5600 Dual-Channel (2×16 GB Micron, 31.1 GB utilizables).
- **GPU:** NVIDIA GeForce RTX 4060 (8188 MiB VRAM, Ada Lovelace, Driver 621.47, **CUDA 13.5**).
- **Almacenamiento:** `C:` Kingston SNV3S1000G NVMe (930 GB) + `D:` Kingston SA400S37960G SATA SSD (894 GB).

### 2. Selección del Modelo y Motor
- **Decisión:** Usar **`unsloth/Qwen4-35B-A3B-GGUF`** sobre **`llama.cpp` b13705** (Windows x64 CUDA 13.5 + `cudart`).
- **Justificación:** Arquitectura MoE híbrida (40 capas: `10 × (3 × Gated DeltaNet + 1 × Qwen Sparse Attention)`), solo ~3B parámetros activos (8 enrutados + 1 compartido de 256) y solo 10 capas con KV cache → permite contextos de **128K–256K** en 8 GB VRAM.
- **Modelos instalados:**
  - `UD-IQ3_XXS` (3-bit dinámico, 16.03 GB) — recomendado para 32 GB RAM.
  - `UD-IQ2_XS` (2-bit dinámico, 12.06 GB) — opción ligera (~6.5 GB menos de RAM total) y viable en equipos de 16 GB RAM.
- **Optimización de disco:** La tabla Engram (`00002-of-00002.gguf`, `IQ4_NL`, 10.73 GB) es idéntica entre ambas cuantizaciones → compartida mediante **HardLink NTFS** (0 bytes extra).

### 3. Benchmarks Reales Medidos (Hardware de Referencia)
- **Sweep de hilos (`llama-bench`, `UD-IQ3_XXS`, `-ncmoe 35`, `-fa 1`):**
  - `-t 6`: `pp512 = 554.1 t/s` | `tg128 = 31.17 t/s`
  - `-t 8`: `pp512 = 614.2 t/s` | `tg128 = 34.08 t/s`
  - **`-t 10` (elegido):** `pp512 = 652.95 t/s` | `tg128 = 35.46 t/s` *(deja 2 hilos libres para fluidez del SO)*
  - `-t 12`: `pp512 = 649.5 t/s` | `tg128 = 35.99 t/s`
- **Pruebas en caliente vía `llama-server` con MTP (`--spec-type draft-mtp --spec-draft-n-max 2`), `-np 1`, `--jinja`:**
  - `UD-IQ3_XXS` · **128K** · `q8_0` · `-ncmoe 37` · MTP: **6.78 GB VRAM**, **13.0 GB RAM proc**, **37.53 tok/s** (81% aceptación MTP).
  - `UD-IQ3_XXS` · **256K** · `q4_0` · `-ncmoe 38` · MTP: **6.99 GB VRAM**, **12.7 GB RAM proc**, **37.15 tok/s** (82% aceptación MTP).
  - `UD-IQ3_XXS` · **256K** · `q8_0` · `-ncmoe 40` · MTP: **7.87 GB VRAM**, **12.9 GB RAM proc**, **34.11 tok/s**.
  - `UD-IQ2_XS` · **256K** · `q4_0` · `-ncmoe 34` · MTP: **7.86 GB VRAM** (leve spill WDDM → `26.84 t/s`), **10.55 GB RAM proc** (**20.5/31.1 GB RAM total**). **Corrección aplicada:** se ajustó el auto-offload de `UD-IQ2_XS` en 256K a `-ncmoe 37` para eliminar el spill WDDM.

### 4. Incidencias Resueltas (Lecciones Aprendidas)
1. **ExecutionPolicy de Windows bloqueaba `.ps1` directos:**
   - *Solución:* Se adoptó un patrón híbrido `.bat` + PowerShell (`qwen4.bat`) con `-ExecutionPolicy Bypass` y, para distribución final, un binario nativo `.NET 8` (`IALocal.exe`) sin dependencia de scripts PowerShell ni Python.
2. **Error en OpenCode v2.6.7: `UnsupportedPackageError: Unsupported package for llama-local/qwen4-35b-a3b:`:**
   - *Causa:* OpenCode v2 cambió las claves del proveedor personalizado respecto a v1 (`"npm"` / `"options"` → `"package": "aisdk:@ai-sdk/openai-compatible"` y `"settings"`).
   - *Solución:* Actualizado el generador de `opencode.json` en `Program.cs`, `panel/server.py` y `README.md`.
3. **Sobreescritura accidental de `%USERPROFILE%\.config\opencode\service.json`:**
   - *Causa:* `service.json` almacena el token interno del daemon en segundo plano de OpenCode (64 bytes), no la configuración de modelos.
   - *Solución:* Eliminar `service.json` dañado y ejecutar `opencode service restart`, lo cual regenera limpiamente los 64 bytes y restaura la comunicación con el daemon (`http://127.0.0.1:28894`). Verificado en vivo con OpenCode enviando 6,271 tokens de system prompt a `360.7 tok/s` y generando a `35.47 tok/s`.
4. **Sensores de temperatura de CPU en Windows sin UAC:**
   - *Hallazgo:* `nvidia-smi` entrega temperatura, reloj y ventilador de GPU NVIDIA sin permisos de administrador, pero WMI estándar de Windows no expone Tctl/Tdie de AMD Ryzen sin privilegios elevados.
   - *Solución:* El panel lee automáticamente `root/LibreHardwareMonitor`, `root/OpenHardwareMonitor` y `MSAcpi_ThermalZoneTemperature` si están disponibles; si no, muestra `Temp: N/D` con tooltip explicativo y muestra uso % + GHz.

### 5. Empaquetado y Release `v1.0.0`
- **Ícono:** Generado cerebro cibernético/robotizado estilo Windows 11 con esquinas redondeadas transparentes en `assets/AppIcon.ico` (111 KB, 5 resoluciones PNG: 16, 32, 48, 64, 256 px).
- **Host nativo:** `src/IALocal` (.NET 8 `WinExe` self-contained single-file, `panel/index.html` embebido).
- **Instalador:** Inno Setup 6 (`installer/IA-Local.iss`, `AppId={{8E4C7A21-9F3B-4D15-A6E2-1B5C8F40D912}}`) → `dist/IA-Local-Setup-1.0.0.exe` (**29.42 MB**).
- **Publicación:**
  - Commit inicial: `b5870db` en `https://github.com/diegoeguz90/ia-local` (rama `main`, 11 archivos fuente).
  - GitHub Release: `v1.0.0` (`https://github.com/diegoeguz90/ia-local/releases/tag/v1.0.0`) con `IA-Local-Setup-1.0.0.exe` adjunto.

---

## 2026-12-24 — v1.1.0 (Separación de Instalador Wizard y Panel + Selector Q2/Q3 en CLI)

- **Independización del Asistente de Instalación:** creado `installer/wizard.html` (`/wizard`, lanzado con `IALocal.exe --wizard` al terminar Inno Setup y desde el acceso directo de Menú Inicio) con stepper visual `1. Hardware -> 2. llama.cpp CUDA -> 3. Modelos GGUF -> 4. Conectar y Lanzar` (permite lanzar el Panel Visual o la consola `qwen4.bat`).
- **Panel de Control limpio (`panel/index.html`):** eliminadas las pestañas mezcladas; añadido banner de estado operativo visible (`● OPERATIVO` / `○ DETENIDO`), botón `⚡ Probar modelo` (`/api/test`) y accesos discretos a `⚙ Instalador / Modelos` y `⌨ Consola qwen4`.
- **Detección mejorada:** `IALocal.exe` resuelve automáticamente `RootDir` (propia carpeta, carpeta padre o CWD) y detecta procesos `llama-server.exe` lanzados desde `qwen4.bat`.
- **CLI `qwen4.bat`:** selector interactivo de modelos `Q2 (UD-IQ2_XS)` / `Q3 (UD-IQ3_XXS)` con auto-calibración `-ncmoe`, telemetría GPU/Temp/VRAM/CPU/RAM y prueba rápida de inferencia.
- **Actualización in-place (`v1.1.0` — Catálogo ISTA-DASLab, recomendación visual por hardware y benchmarks):**
  - Añadidos al catálogo con paridad C#/Python (`Program.cs`, `panel/server.py`, `installer/wizard.html`): **`ISTA-DASLab GSQ-RCO-IQ3_XXS`** (3.25 bpw, 14.47 GiB, 100.2% recuperación BF16) y **`ISTA-DASLab GSQ-RCO-Q3_K`** (3.50 bpw escalar K, 15.47 GiB), con separación de familias de tabla n-gram/Engram (`ngram-Q8_0.gguf` 20.27 GiB compartida por HardLink entre modelos ISTA vs `IQ4_NL` 10.73 GiB de Unsloth).
  - Indicador visual automático **`★ RECOMENDADO`** según hardware detectado (RAM/VRAM) en el Panel Visual (`panel/index.html`) y en la consola CLI (`qwen4.bat`), priorizando y preseleccionando `GSQ-RCO-IQ3_XXS` en equipos de 32 GB RAM.
  - Refinada la matriz `ComputeOffload` para 8 GB (anti-spill WDDM con ~1 GB VRAM de escritorio) y 16 GB VRAM (RTX 5060 Ti / 4060 Ti / 5070 Ti).
  - Benchmarks reales en vivo (`RTX 4060 8 GB + Ryzen 5 7600 + 32 GB DDR5`): `GSQ-RCO-IQ3_XXS` superó a `UD-IQ3_XXS` en velocidad (+15%–26%), RAM (−1.41 GB), VRAM y MTP (68.3%–70.6%), logrando `26.55 tok/s` en 128K `q8_0` (`6.45 GB VRAM`).
  - Correcciones de arranque: renombrada variable reservada `$pid` → `$prefId` en `qwen4.bat`; protegido `print()` bajo `pythonw.exe` en `panel/server.py` y polling rápido a `/` en `panel.bat`.
- **Instalador generado:** `dist/IA-Local-Setup-1.1.0.exe` (29.42 MB).

