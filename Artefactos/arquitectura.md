# Artefacto: Arquitectura del Sistema (`ia-local`)

## 1. Diagrama de Componentes

```mermaid
flowchart TB
    User["Usuario / Escritorio Windows"] --> Setup["IA-Local-Setup-x.y.z.exe (Inno Setup 6)"]
    Setup --> AppExe["IALocal.exe (.NET 8 WinExe Single-File)"]
    AppExe -->|"Abre ventana --app"| UI["UI Web Minimalista (panel/index.html embebido)"]
    UI <-->|"HTTP REST localhost:8787"| API["Backend Local (Program.cs / panel/server.py)"]

    API -->|"Preflight & Telemetría"| HW["nvidia-smi + GlobalMemoryStatusEx + WMI"]
    API -->|"Instalador (curl.exe + ZipFile)"| GH["GitHub Releases (ggml-org/llama.cpp)"]
    API -->|"Descarga + HardLink Engram"| HF["Hugging Face (unsloth/Qwen4-35B-A3B-GGUF)"]
    API -->|"Start / Stop / Logs"| Llama["bin/llama-cpp/llama-server.exe (CUDA + Zen4)"]
    API -->|"1-clic config"| OCJson["%USERPROFILE%/.config/opencode/opencode.json"]

    Llama <-->|"OpenAI API :8080/v1"| Clients["OpenCode v2 · Hermes Agent · OpenAI SDK · Chat Web"]
```

---

## 2. Flujo de Arranque e Instalación Automática

```mermaid
flowchart LR
    A["Abrir IALocal.exe"] --> B{"¿Ya corre en :8787?"}
    B -->|"Sí"| C["Abrir ventana Edge --app y salir"]
    B -->|"No"| D["Iniciar HttpListener :8787 + abrir ventana"]
    D --> E["UI llama GET /api/preflight"]
    E --> F{"ready == true?\n(llama.cpp + >=1 modelo)"}
    F -->|"No"| G["Mostrar Asistente 4 Pasos"]
    F -->|"Sí"| H["Mostrar Panel de Control en vivo"]
```

---

## 3. Contrato HTTP de la API del Panel (`http://127.0.0.1:8787`)

| Método | Ruta | Propósito |
|---|---|---|
| `GET` | `/` | Sirve `panel/index.html` (desde archivo local si existe, si no desde recurso embebido `IALocal.index.html`). |
| `GET` | `/api/status` | Devuelve `{ server, models, gpu, system, install }` para polling cada 1.8 s. |
| `GET` | `/api/preflight` | Evalúa requisitos de hardware (`gpu`, `ram`, `disk`), `llama_installed`, `models_count`, `opencode_configured` y `catalog`. |
| `GET` | `/api/install/progress` | Estado actual del worker de descarga/extracción (`active`, `task`, `stage`, `progress_pct`, `detail`, `error`, `done`). |
| `GET` | `/api/logs` | Últimas 60 líneas de `logs/server.err.log`. |
| `POST` | `/api/start` | Detiene instancia previa e inicia `llama-server.exe` con `{ model_id, context, kv_quant, host, port, mtp }`. Espera `/health == ok` hasta 30 s. |
| `POST` | `/api/stop` | Mata todos los procesos `llama-server.exe` de este directorio y borra `.server-state.json`. |
| `POST` | `/api/preview-offload` | Calcula sin arrancar `{ ctx_tokens, kv_eff, cpu_moe }` para la combinación elegida y la VRAM real. |
| `POST` | `/api/install/llama` | Descarga en segundo plano la última release Windows CUDA (13.5 o 12.4 según driver) y extrae en `bin/llama-cpp/`. |
| `POST` | `/api/install/model` | Descarga `{ model_id }` (`UD-IQ3_XXS` o `UD-IQ2_XS`) con `curl.exe -C -` y reutiliza Engram por HardLink NTFS si ya existe. |
| `POST` | `/api/install/cancel` | Cancela limpiamente la descarga activa terminando `curl.exe`. |
| `POST` | `/api/setup/opencode` | Genera `%USERPROFILE%\.config\opencode\opencode.json` (con backup previo si existía). |

---

## 4. Esquema de `.server-state.json`

```json
{
  "pid": 11720,
  "model_id": "Qwen4-35B-A3B-UD-IQ3_XXS",
  "model_label": "Qwen4 35B-A3B · UD-IQ3_XXS",
  "alias": "qwen4-35b-a3b",
  "host": "127.0.0.1",
  "port": 8080,
  "context": 262144,
  "ctx_label": "256k",
  "kv_quant": "q4_0",
  "kv_selected": "auto",
  "cpu_moe": 38,
  "mtp": true,
  "started_at": "2026-12-24 17:19:17"
}
```

---

## 5. Layout en Equipo Instalado (`%LOCALAPPDATA%\Programs\IA-Local\`)

```text
%LOCALAPPDATA%\Programs\IA-Local\
├── IALocal.exe                  # Host nativo .NET 8 (29 MB instalado)
├── qwen4.bat                    # Alternativa CLI de teclado
├── README.md                    # Guía rápida
├── bin\llama-cpp\               # Descargado en Paso 2 del Asistente
├── models\                      # Descargado en Paso 3 del Asistente
│   ├── Qwen4-35B-A3B-UD-IQ3_XXS\
│   └── Qwen4-35B-A3B-UD-IQ2_XS\ # Comparte 00002-of-00002.gguf por HardLink
├── logs\                        # server.out.log / server.err.log
└── .server-state.json           # Creado mientras el servidor está activo
```
