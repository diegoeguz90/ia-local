# AGENTS.md — Guía Maestra para Agentes de IA (`ia-local`)

Este documento es el punto de entrada obligatorio para cualquier agente de IA que lea, modifique, compile, pruebe o publique cambios en el repositorio **`diegoeguz90/ia-local`**.

---

## 1. Propósito del Repositorio

**`ia-local`** empaqueta y automatiza el despliegue local en Windows (x64) de modelos MoE de clase 35B (**`Qwen4-35B-A3B`**, Unsloth Dynamic GGUF) sobre hardware de consumo (**GPU NVIDIA ≥ 8 GB VRAM + 32 GB RAM recomendados**, mínimo 16 GB RAM con 2-bit), exponiendo una API OpenAI-compatible (`http://127.0.0.1:8080/v1`) lista para **OpenCode v2**, **Hermes Agent** y cualquier agente/IDE compatible.

El producto principal es un **instalador nativo autocontenido de Windows** (`IA-Local-Setup-<version>.exe`, ~29 MB) que **no requiere `git clone`, ni Python, ni .NET instalados** en el equipo destino. Al finalizar, lanza un **Asistente Visual paso a paso** y un **Panel de Control en vivo** con telemetría de hardware.

---

## 2. Mapa Completo del Repositorio

```text
d:\antigravity\ia-local\
├── Agents.md                         # Esta guía maestra para agentes
├── Logs.md                           # Bitácora técnica, decisiones, incidentes y benchmarks
├── README.md                         # Documentación pública de GitHub
├── .gitignore                        # Excluye bin/, models/, logs/, tmp/, publish/, dist/, workspace/
├── assets/
│   └── AppIcon.ico                   # Ícono multi-resolución (16, 32, 48, 64, 256 px PNG embebido)
├── src/
│   └── IALocal/
│       ├── IALocal.csproj            # Proyecto .NET 8 WinExe (embebe panel/index.html + AppIcon.ico)
│       └── Program.cs                # Host HTTP nativo (127.0.0.1:8787), telemetría, instalador y gestor de llama-server
├── panel/
│   ├── index.html                    # UI pura del Panel de Control (embebida en IALocal.exe)
│   └── server.py                     # Backend equivalente en Python 3 stdlib (para desarrollo/uso sin compilar)
├── installer/
│   ├── IA-Local.iss                  # Script Inno Setup 6 (AppId GUID fijo, actualización in-place, sin UAC)
│   └── wizard.html                   # UI independiente del Asistente paso a paso 1->2->3->4 (--wizard / /wizard)
├── build-installer.ps1               # Pipeline: dotnet publish single-file -> ISCC.exe -> dist/IA-Local-Setup-x.y.z.exe
├── panel.bat                         # Lanzador rápido vía Python (entorno de desarrollo)
├── qwen4.bat                         # Controlador CLI/TUI híbrido BAT+PowerShell navegable con teclado
├── Skills/                           # Habilidades operativas reutilizables (SKILL.md)
│   ├── llama-cpp-moe-tuning/SKILL.md
│   ├── windows-installer-release/SKILL.md
│   └── agent-client-integration/SKILL.md
└── Artefactos/                       # Especificaciones, arquitectura y benchmarks verificados
    ├── arquitectura.md
    ├── benchmarks-y-calibracion.md
    └── guia-despliegue-replicable.md
```

### Directorios generados en tiempo de ejecución (ignorados en Git)
- `bin/llama-cpp/` — Binarios oficiales `llama.cpp` Windows CUDA + `cudart` (~600 MB).
- `models/` — Modelos GGUF descargados (`Qwen4-35B-A3B-UD-IQ3_XXS/` y/o `Qwen4-35B-A3B-UD-IQ2_XS/`).
- `logs/` — `server.out.log` y `server.err.log` de `llama-server.exe`.
- `.server-state.json` — Estado persistido del proceso activo (`pid`, `model_id`, `context`, `kv_quant`, `cpu_moe`, `port`, `host`, `mtp`).
- `publish/` y `dist/` — Artefactos de compilación `.NET 8` e instalador `IA-Local-Setup-x.y.z.exe`.

---

## 3. Reglas de Arquitectura y Consistencia (Obligatorias)

1. **Paridad estricta entre backends (`Program.cs` y `panel/server.py`):**
   - `panel/index.html` es la **única fuente de verdad de la UI** (se embebe en `IALocal.exe` como `EmbeddedResource` con nombre lógico `IALocal.index.html` y también es servida directamente por `panel/server.py`).
   - Si agregas o modificas un endpoint `/api/*` o una regla de calibración (`ComputeOffload`, `Catalog`, `ConfigureOpenCode`), **debes actualizar ambos backends** (`src/IALocal/Program.cs` y `panel/server.py`) para no romper paridad.
2. **Cero dependencias externas en runtime:**
   - `src/IALocal/IALocal.csproj` no debe añadir paquetes NuGet innecesarios; usa .NET 8 BCL (`HttpListener`, `System.Text.Json`, `ZipFile`, P/Invoke `GlobalMemoryStatusEx` y `CreateHardLinkW`).
   - `panel/server.py` usa únicamente la biblioteca estándar de Python 3.
3. **Ahorro de disco con Engram compartido:**
   - Todas las variantes `UD-IQ1_S` a `UD-Q4_K_XL` de `unsloth/Qwen4-35B-A3B-GGUF` comparten exactamente el mismo archivo `00002-of-00002.gguf` (tabla Engram `IQ4_NL`, 10.73 GB).
   - Antes de descargar `00002-of-00002.gguf`, buscar una copia ya existente (`> 10 GB`) y crear un **HardLink NTFS** (`CreateHardLinkW` / `os.link`) para ocupar **0 bytes extra**.
4. **Calibración anti-spill WDDM (Windows):**
   - En GPUs de 8 GB VRAM bajo Windows WDDM, el escritorio consume ~600–900 MiB. Superar ~7.2–7.4 GiB provoca paginación silenciosa a memoria compartida PCIe y desploma los tok/s.
   - Mantener siempre la matriz de `ComputeOffload` calibrada (ver [Artefactos/benchmarks-y-calibracion.md](Artefactos/benchmarks-y-calibracion.md)).
5. **Instalador actualizable:**
   - **NUNCA** cambiar el `AppId={{8E4C7A21-9F3B-4D15-A6E2-1B5C8F40D912}}` en `installer/IA-Local.iss`; rompería las actualizaciones in-place.
   - Mantener `PrivilegesRequired=lowest`, `DefaultDirName={localappdata}\Programs\IA-Local`, `CloseApplications=yes` y `RestartApplications=yes`.
6. **Seguridad y Git:**
   - Nunca subir binarios (`bin/`, `dist/`, `publish/`), modelos (`models/*.gguf`), logs, `workspace/` ni secretos (`.env`, tokens).
   - Nunca ejecutar `git commit`, `git push` ni `gh release create` sin autorización explícita del usuario.

---

## 4. Comandos Clave de Desarrollo y Validación

```powershell
# 1. Compilar IALocal.exe + generar dist\IA-Local-Setup-<ver>.exe
powershell -NoProfile -ExecutionPolicy Bypass -File .\build-installer.ps1 -Version 1.0.0

# 2. Probar IALocal.exe en puerto temporal sin abrir navegador
.\publish\IALocal.exe 8799 --no-browser
Invoke-RestMethod http://127.0.0.1:8799/api/preflight
Invoke-RestMethod http://127.0.0.1:8799/api/status

# 3. Control rápido por CLI sin UI gráfica
.\qwen4.bat start 256k
.\qwen4.bat status
.\qwen4.bat stop

# 4. Verificar OpenCode v2 contra el servidor local
opencode models
opencode service status
```

---

## 5. Cuándo Consultar Cada Skill y Artefacto

- **Ajustar flags de `llama.cpp`, contexto, KV cache o añadir otro modelo MoE:** leer `Skills/llama-cpp-moe-tuning/SKILL.md` y `Artefactos/benchmarks-y-calibracion.md`.
- **Cambiar ícono, subir versión, compilar instalador o publicar Release en GitHub:** leer `Skills/windows-installer-release/SKILL.md`.
- **Conectar o depurar OpenCode v2, Hermes Agent u otros clientes:** leer `Skills/agent-client-integration/SKILL.md`.
- **Entender el contrato de endpoints HTTP y el flujo del instalador:** leer `Artefactos/arquitectura.md` y `Artefactos/guia-despliegue-replicable.md`.
- **Revisar historial de decisiones y problemas ya resueltos:** leer `Logs.md`.
