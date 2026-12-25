# Artefacto: Benchmarks Reales y Matriz de Calibración

Todas las métricas de este documento fueron medidas directamente sobre el hardware de referencia del proyecto usando **`llama.cpp` b13705** (CUDA 13.5 + `ggml-cpu-zen4.dll` AVX-512).

## 1. Hardware de Referencia
- **GPU:** NVIDIA GeForce RTX 4060 (8188 MiB VRAM, Ada Lovelace, CUDA 13.5)
- **CPU:** AMD Ryzen 5 7600 (6 núcleos / 12 hilos, Zen 4 con AVX-512)
- **RAM:** 32 GB DDR5-5600 Dual-Channel (31.1 GB utilizables)
- **Disco:** SSD SATA (`D:`) + NVMe (`C:`)

---

## 2. Benchmarks `llama-bench` (`UD-IQ3_XXS`, `-fa 1`, `-ot per_layer_token_embd=CPU`)

### Sweep de `--n-cpu-moe` (`-t 6`, `pp512` / `tg128`)
| `-ncmoe` | Prompt (`pp512`) | Generación (`tg128`) | Observación |
|---:|---:|---:|---|
| `32` | 249.7 t/s | 29.89 t/s | Roza límite VRAM WDDM |
| `35` | 349.3 t/s | **30.16 t/s** | Punto óptimo 64K |
| `38` | 396.3 t/s | 29.11 t/s | Óptimo para 256K (`q4_0`) |
| `40` | 410.3 t/s | 27.99 t/s | Todos los expertos en CPU |

### Sweep de Hilos CPU (`-ncmoe 35`, caché caliente)
| Hilos (`-t`) | Prompt (`pp512`) | Generación (`tg128`) | Nota |
|---:|---:|---:|---|
| `6` | 554.1 t/s | 31.17 t/s | Solo núcleos físicos |
| `8` | 614.2 t/s | 34.08 t/s | Buen equilibrio |
| **`10` (default)** | **652.95 t/s** | **35.46 t/s** | **Mejor balance velocidad + fluidez Windows** |
| `12` | 649.5 t/s | 35.99 t/s | Satura 100% CPU |

---

## 3. Benchmarks Reales End-to-End (`llama-server`, `-np 1`, `--jinja`)

| Modelo | Contexto | KV Cache | `-ncmoe` | MTP | VRAM GPU | RAM Proceso | RAM Sistema Total | Generación Real | Aceptación MTP |
|---|---:|---|---:|:---:|---:|---:|---:|---:|---:|
| `UD-IQ3_XXS` (3-bit) | 64K | `q8_0` | 35 | Sí | 6.55 GB | 14.0 GB | ~25 GB | **34.87 tok/s** | 70% (`174/250`) |
| `UD-IQ3_XXS` (3-bit) | 64K | `q8_0` | 35 | No | 5.88 GB | 13.0 GB | ~24 GB | 33.12 tok/s | — |
| `UD-IQ3_XXS` (3-bit) | **128K** | `q8_0` | 37 | Sí | **6.78 GB** | 13.0 GB | ~26 GB | **37.53 tok/s** | **81%** (`123/151`) |
| `UD-IQ3_XXS` (3-bit) | **256K** | `q4_0` | 38 | Sí | **6.99 GB** | 12.7 GB | ~26–27 GB | **37.15 tok/s** | **82%** (`123/150`) |
| `UD-IQ3_XXS` (3-bit) | 256K | `q8_0` | 40 | Sí | 7.87 GB | 12.9 GB | ~26 GB | 34.11 tok/s | 80% (`122/152`) |
| `UD-IQ2_XS` (2-bit) | 256K | `q4_0` | 34* | Sí | 7.86 GB* | **10.55 GB** | **20.5 GB** | 26.84 tok/s* | — |
| OpenCode v2 real (6,271 tok prompt) | 256K | `q4_0` | 38 | Sí | 7.13 GB | ~13 GB | ~26 GB | **35.47 tok/s** (`360.7 t/s` prompt) | 71.4% (`30/42`) |

*\*Con `-ncmoe 34` en `UD-IQ2_XS` + 256K hubo leve spill WDDM (`7.86 GB`); en producción se ajustó a `-ncmoe 37` para mantener VRAM ≤ 7.0 GB.*

---

## 4. Matriz de Auto-Calibración Implementada (`ComputeOffload`)

Implementada de forma idéntica en `src/IALocal/Program.cs` y `panel/server.py`:

| VRAM Detectada | Modelo | 64K | 128K (`q8_0` / `q4_0`) | 256K (`q4_0` / `q8_0`) | 384K |
|---|---|---:|---:|---:|---:|
| **8 GB** (≤ 10 GB) | `UD-IQ3_XXS` (3-bit) | `-ncmoe 35` | `37` / `36` | `38` / `40` | `40` |
| **8 GB** (≤ 10 GB) | `UD-IQ2_XS` (2-bit) | `-ncmoe 33` | `36` / `35` | `37` / `39` | `39` |
| **12 GB** (11–14 GB) | 3-bit / 2-bit | `30` / `26` | `30` / `26` | `30` / `26` | `30` / `26` |
| **16 GB** (15–21 GB) | 3-bit / 2-bit | `22` / `16` | `22` / `16` | `22` / `16` | `22` / `16` |
| **24 GB+** (≥ 22 GB) | 3-bit / 2-bit | `0` / `0` | `0` / `0` | `8` / `0` | `8` / `0` |

- **KV Cache `auto`:** `q4_0` si `context >= 196608` y `VRAM <= 10 GB`; `q8_0` en el resto de casos.
- **Hilos CPU por defecto:** `max(4, logical_threads - 2)`.
