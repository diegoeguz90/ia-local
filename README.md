# IA Local — Qwen4-35B-A3B con Panel Visual y Asistente de Despliegue

Despliega y controla **Qwen4-35B-A3B** (arquitectura MoE de 35B totales / ~3B activos, contexto hasta **256K–384K**) de forma 100% local en Windows con **`llama.cpp` CUDA**, aceleración **MTP** y una **interfaz visual minimalista** lista para conectar con **OpenCode**, **Hermes Agent** y cualquier cliente OpenAI-compatible.

---

## Requisitos de hardware

| Componente | Recomendado (óptimo) | Mínimo viable |
|---|---|---|
| **GPU** | **NVIDIA ≥ 8 GB VRAM** (RTX 3060 Ti / 4060 / 4070+, CUDA 12.4+) | NVIDIA 8 GB VRAM (RTX 2070 S+) |
| **RAM** | **32 GB RAM** (ideal DDR5 dual-channel) → corre **3-bit (`UD-IQ3_XXS`)** | 16 GB RAM → usar **2-bit (`UD-IQ2_XS`)** |
| **CPU** | 6+ núcleos modernos (AMD Zen 4 / Intel 12ª+ gen) | 6 núcleos x64 |
| **Almacenamiento** | **≥ 30 GB libres en SSD** (NVMe recomendado para tabla Engram) | 25 GB libres en SSD |
| **Sistema** | Windows 10 / 11 (x64) + Python 3.10+ *(se instala auto vía `winget` si falta)* | Windows 10 / 11 x64 |

> El panel detecta automáticamente tu VRAM real (8 GB, 12 GB, 16 GB o 24 GB) y núcleos de CPU para ajustar `--n-cpu-moe`, cuantización del KV cache y número de hilos sin que tengas que tocar flags manualmente.

---

## Instalación (sin clonar el repositorio)

1. Descarga **`IA-Local-Setup-1.0.0.exe`** desde la sección **[Releases](https://github.com/diegoeguz90/ia-local/releases)** de este repositorio.
2. Ejecuta el instalador (no requiere administrador, ni Python, ni .NET instalados).
3. Al finalizar, se abrirá automáticamente el **Asistente de Instalación paso a paso**:
   - **Paso 1 — Verificación de hardware:** comprueba tu GPU NVIDIA (VRAM + CUDA), RAM y espacio libre en SSD.
   - **Paso 2 — Motor `llama.cpp` CUDA:** descarga e instala automáticamente la última release oficial de `ggml-org/llama.cpp` compatible con tu driver CUDA.
   - **Paso 3 — Modelos `Qwen4-35B-A3B` (Unsloth Dynamic GGUF):** descarga con barra de progreso y reanudación `UD-IQ3_XXS` (3-bit, recomendado 32 GB RAM) y/o `UD-IQ2_XS` (2-bit, más ligero). Si instalas ambos, la tabla Engram de 10.7 GB se comparte por *HardLink* NTFS sin ocupar espacio doble.
   - **Paso 4 — Conectar agentes:** botón de 1 clic para configurar **OpenCode** + datos listos para **Hermes Agent** y cualquier cliente OpenAI-compatible.

### Compilar el instalador desde código fuente (desarrolladores)
Requiere `.NET 8 SDK` e `Inno Setup 6`:
```powershell
.\build-installer.ps1 -Version 1.0.0
# Genera dist\IA-Local-Setup-1.0.0.exe (~29 MB autocontenido)
```

---

## Panel de Control Visual (`panel.bat`)

Una vez instalado, `panel.bat` abre el panel de control con:
- **Telemetría en vivo separada:** GPU (temperatura °C, uso %, reloj MHz, ventilador %), VRAM dedicada, CPU (uso %, GHz, temperatura si hay sensor disponible) y RAM del sistema + proceso del servidor.
- **Selector de modelo:** cambia entre `UD-IQ3_XXS` (3-bit) y `UD-IQ2_XS` (2-bit) manteniendo el mismo alias `qwen4-35b-a3b`.
- **Control de contexto y caché:** `64K`, `128K`, `192K`, `256K`, `384K`, KV Cache (`auto`, `q8_0`, `q4_0`), acceso red (`127.0.0.1` o `0.0.0.0` para WSL2/LAN), puerto y aceleración MTP.
- **Control total del ciclo de vida:** Iniciar / Reiniciar, Detener por completo (liberando toda la VRAM), Chat Web integrado y visor de logs.

*(Alternativa de consola: `qwen4.bat` incluye menú de teclado y comandos rápidos `qwen4 start 256k`, `qwen4 status`, `qwen4 stop`).*

---

## Rendimiento de referencia (RTX 4060 8 GB + Ryzen 5 7600 + 32 GB DDR5-5600)

| Modelo | Contexto | KV Cache | VRAM | RAM sistema | Velocidad real (MTP) |
|---|---:|---|---:|---:|---:|
| **`UD-IQ3_XXS` (3-bit)** | **256K** | `q4_0` | ~7.0 GB | ~26–27 GB | **~37.2 tok/s** |
| **`UD-IQ3_XXS` (3-bit)** | **128K** | `q8_0` | ~6.8 GB | ~26 GB | **~37.5 tok/s** |
| **`UD-IQ2_XS` (2-bit)** | **256K** | `q4_0` | ~6.9 GB | **~20.5 GB** | **~35–40 tok/s** |

---

## Conexión con herramientas de IA

- **Base URL:** `http://127.0.0.1:8080/v1`
- **Model ID:** `qwen4-35b-a3b`
- **API Key:** `local`

### OpenCode v2 (`%USERPROFILE%\.config\opencode\opencode.json`)
*(También puedes generarlo con 1 clic desde el Paso 4 del Asistente).*
```json
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "llama-local": {
      "name": "Local Qwen4 (llama.cpp)",
      "package": "aisdk:@ai-sdk/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:8080/v1",
        "apiKey": "local"
      },
      "models": {
        "qwen4-35b-a3b": {
          "name": "Qwen4-35B-A3B (Local 256K)",
          "reasoning": true,
          "tool_call": true,
          "limit": {
            "context": 262144,
            "output": 32768
          }
        }
      }
    }
  },
  "model": "llama-local/qwen4-35b-a3b"
}
```

### Hermes Agent
```yaml
model:
  provider: custom
  default: qwen4-35b-a3b
  base_url: http://127.0.0.1:8080/v1
  api_key: local
```
*(Si corres Hermes Agent en **WSL2**, cambia "Acceso de red" a `0.0.0.0` en el panel y usa la IP del host Windows).*
