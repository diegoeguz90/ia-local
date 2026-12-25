# Artefacto: Guía y Checklist de Despliegue Replicable

Este documento define los criterios de verificación para asegurar que cualquier equipo Windows compatible pueda desplegar `IA Local` desde GitHub Releases sin intervención manual ni dependencias previas.

---

## 1. Requisitos del Equipo Destino

| Requisito | Recomendado | Mínimo | Comportamiento del Asistente si no se cumple |
|---|---|---|---|
| **GPU NVIDIA** | ≥ 8 GB VRAM, CUDA 12.4+ | 8 GB VRAM, CUDA 12.4+ | Marca `Insuficiente` en Paso 1 si `nvidia-smi` falla o VRAM < 7.5 GB |
| **RAM** | **32 GB** (`UD-IQ3_XXS` 3-bit) | **16 GB** (`UD-IQ2_XS` 2-bit) | Marca `Atención` (16–27 GB) y sugiere `UD-IQ2_XS`; `Insuficiente` (< 15 GB) |
| **Almacenamiento** | ≥ 30 GB libres en SSD | 25 GB libres en SSD | Marca `Atención` si espacio libre < 30 GB |
| **Sistema Operativo** | Windows 11 x64 | Windows 10 x64 | Bloqueado por Inno Setup en arquitecturas no x64 |
| **Python / .NET** | **No requeridos** | **No requeridos** | `IALocal.exe` es `.NET 8` autocontenido single-file |

---

## 2. Checklist de Verificación en Equipo Limpio (QA)

1. **Instalación sin privilegios de administrador:**
   - [ ] Ejecutar `IA-Local-Setup-<version>.exe` con usuario estándar (sin UAC).
   - [ ] Confirmar instalación en `%LOCALAPPDATA%\Programs\IA-Local`.
   - [ ] Verificar ícono de cerebro robotizado en Escritorio, Menú Inicio y *Aplicaciones instaladas*.
2. **Primer arranque automático:**
   - [ ] Al finalizar el instalador, `IALocal.exe` abre la ventana minimalista (Edge `--app`) sin consola negra.
   - [ ] Como `bin/` y `models/` no existen aún, la UI abre automáticamente la pestaña **Asistente de Instalación**.
3. **Paso 1 (Hardware):**
   - [ ] Detecta GPU, VRAM, versión de CUDA, CPU, RAM y espacio libre en disco.
4. **Paso 2 (`llama.cpp` CUDA):**
   - [ ] Clic en *Descargar / Actualizar llama.cpp CUDA*.
   - [ ] Elige automáticamente `cuda-13.5-x64` si CUDA ≥ 13.0 o `cuda-12.4-x64` si CUDA 12.x.
   - [ ] Barra de progreso avanza hasta 100% y extrae `llama-server.exe` + DLLs en `bin/llama-cpp/`.
5. **Paso 3 (Modelos GGUF):**
   - [ ] Clic en descargar `UD-IQ3_XXS` (o `UD-IQ2_XS`).
   - [ ] Si se cancela y se vuelve a iniciar, `curl.exe -C -` reanuda sin perder lo descargado.
   - [ ] Al descargar el segundo modelo, reutiliza `00002-of-00002.gguf` por HardLink NTFS (ahorra 10.73 GB).
6. **Paso 4 (Clientes y Panel):**
   - [ ] Botón *Configurar OpenCode automáticamente* genera `%USERPROFILE%\.config\opencode\opencode.json` (con backup si ya existía).
   - [ ] En **Panel de Control**, las 4 tarjetas (GPU/Temp, VRAM, CPU, RAM) se actualizan en tiempo real.
   - [ ] **Iniciar servidor** pasa a estado verde (`Health: OK`) y **Detener por completo** libera la VRAM.
7. **Actualización in-place:**
   - [ ] Ejecutar una versión superior `IA-Local-Setup-<version+1>.exe` con `IALocal.exe` abierto → cierra automáticamente, actualiza binarios, conserva `bin/` y `models/`, y no duplica la entrada en *Aplicaciones instaladas*.

---

## 3. Troubleshooting Rápido

- **La descarga de `llama.cpp` falla por rate-limit de GitHub API:** esperar unos minutos o comprobar conexión a `api.github.com`.
- **VRAM supera 7.6 GB y la velocidad cae a <25 tok/s:** reducir contexto de `256k` a `128k` o activar KV Cache `q4_0`.
- **OpenCode dice `Unsupported package`:** verificar que `opencode.json` use `"package": "aisdk:@ai-sdk/openai-compatible"` y `"settings"` (no `"npm"`/`"options"`).
- **Hermes Agent en WSL2 no alcanza `127.0.0.1:8080`:** cambiar *Acceso de red* a `0.0.0.0` en el panel, reiniciar el servidor y permitir el puerto 8080 en Firewall de Windows si aplica.
