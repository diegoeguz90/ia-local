---
name: llama-cpp-moe-tuning
description: Calibración y optimización de llama.cpp (CUDA + CPU AVX-512) para modelos MoE híbridos como Qwen4-35B-A3B con VRAM limitada (8 GB) y RAM del sistema (16–32 GB).
---

# Skill: Optimización de Modelos MoE en `llama.cpp`

Usa esta skill cuando necesites añadir un nuevo modelo MoE/denso al proyecto, ajustar el rendimiento en GPUs de 8–24 GB VRAM o diagnosticar caídas de velocidad (tok/s) o desbordamiento de memoria.

## 1. Principios de Arquitectura (`Qwen4-35B-A3B`)
- **40 capas MoE:** 30 capas lineales (*Gated DeltaNet*) + 10 capas de atención (*Qwen Sparse Attention*, 2 cabezas KV).
- **256 expertos** (8 enrutados + 1 compartido ≈ 3B activos por token).
- **Tabla Engram (`per_layer_token_embd.weight`):** 20.5B valores (~10.73 GB en `IQ4_NL`), almacenada en el archivo `00002-of-00002.gguf`.

## 2. Flags Obligatorias para Máxima Eficiencia
```text
-ngl 99
--n-cpu-moe <N>
-ot per_layer_token_embd=CPU
--lazy-mode on
-fa on
-ctk <q8_0|q4_0> -ctv <q8_0|q4_0>
-c <contexto>
-np 1
--cache-reuse 256
-t <hilos_logicos - 2>
--jinja
--spec-type draft-mtp --spec-draft-n-max 2
```

### Por qué importa cada flag
- `-ngl 99` + `--n-cpu-moe N`: mantiene atención, DeltaNet, KV cache y `(40 - N)` capas MoE en VRAM; el resto de expertos corre en RAM del sistema aprovechando `ggml-cpu-zen4.dll` (AVX-512) o AVX2.
- `-ot per_layer_token_embd=CPU` + `--lazy-mode on`: evita que la tabla Engram de 10.7 GB consuma VRAM o llene la RAM al arrancar (se lee bajo demanda vía `mmap`).
- `-fa on` + `-ctk/-ctv`: Flash Attention + cuantización de KV cache (`q8_0` hasta 128K; `q4_0` en 256K+ en 8 GB VRAM).
- `-np 1`: dedica el 100% de la ventana de contexto a la sesión agéntica activa.
- `--spec-type draft-mtp --spec-draft-n-max 2`: usa la cabeza MTP nativa de Qwen4 (~70–82% de aceptación, +10–15% tok/s reales).

## 3. Regla Anti-Spill WDDM (Windows)
1. Comprobar VRAM con `nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader`.
2. En una GPU de 8 GB (8188 MiB), **mantener `memory.used <= 7200 MiB`** en reposo tras cargar el modelo.
3. Si supera `7500 MiB`, Windows WDDM pagina silenciosamente a memoria compartida PCIe y la velocidad cae de ~37 tok/s a ~24–26 tok/s.
4. **Corrección:** subir `--n-cpu-moe` en +1 o +2, o cambiar KV cache de `q8_0` a `q4_0`.

## 4. Compartir Tabla Engram entre Cuantizaciones (0 bytes extra)
Todas las variantes `UD-IQ1_S` hasta `UD-Q4_K_XL` usan el mismo `00002-of-00002.gguf` (`IQ4_NL`).
- En C#: `CreateHardLinkW(destFile2, existingEngramPath, IntPtr.Zero)`.
- En Python: `os.link(existing_engram, dest_file2)`.
- En PowerShell: `New-Item -ItemType HardLink -Path $dest -Target $src`.

## 5. Cómo Hacer Benchmark Confiable
1. Usar `llama-bench.exe` para barrer `-ncmoe` y `-t`:
   ```powershell
   .\bin\llama-cpp\llama-bench.exe -m <modelo> -ngl 99 -ncmoe 35,37,38 -ot "per_layer_token_embd=CPU" -fa 1 -t 6,8,10 -p 512 -n 128 -r 2
   ```
2. Para medir MTP real en `llama-server.exe`, hacer siempre **1 petición de warmup** (calienta páginas `mmap`) y medir la **2ª petición** leyendo `response.timings.predicted_per_second` y `draft_n_accepted / draft_n`.
