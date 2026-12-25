---
name: agent-client-integration
description: Configuración y diagnóstico de clientes agénticos (OpenCode v2, Hermes Agent, Cline, Roo Code, OpenAI SDK) contra el servidor local Qwen4-35B-A3B de llama.cpp.
---

# Skill: Integración de Clientes Agénticos con `ia-local`

Usa esta skill cuando necesites conectar, validar o depurar herramientas externas contra el endpoint local `http://127.0.0.1:8080/v1`.

## 1. Contrato del Endpoint Local
- **Base URL:** `http://127.0.0.1:8080/v1` (o `http://<IP-Windows>:8080/v1` si se inició con host `0.0.0.0`).
- **Model ID (alias fijo):** `qwen4-35b-a3b` *(independiente de si corre `UD-IQ3_XXS` o `UD-IQ2_XS`)*.
- **API Key:** `local` (cualquier valor no vacío salvo que se configure `--api-key`).
- **Capacidades activas:** Tool calling nativo (`--jinja`), razonamiento (`reasoning_effort`: `off | low | high | xhigh`), contexto hasta 256K–384K (`-np 1`).

## 2. OpenCode v2 (`v2.6.x+`)
- **Ruta global en Windows:** `%USERPROFILE%\.config\opencode\opencode.json`.
- **IMPORTANTE (Breaking Change v2):** Usar `"providers"`, `"package": "aisdk:@ai-sdk/openai-compatible"` y `"settings"` (NO `"npm"` ni `"options"`, que provocan `UnsupportedPackageError: Unsupported package for ...:`).
- **NUNCA editar `%USERPROFILE%\.config\opencode\service.json`:** contiene el token interno de 64 bytes del daemon de OpenCode. Si se daña, eliminarlo y ejecutar:
  ```powershell
  opencode service restart
  ```
- **Verificación rápida:**
  ```powershell
  opencode models | Select-String "llama-local"
  ```
- **Diagnóstico de logs:** revisar `%USERPROFILE%\.local\share\opencode\log\opencode.log` y `logs\server.err.log` del servidor local.

## 3. Hermes Agent
- **En Windows nativo:**
  ```yaml
  model:
    provider: custom
    default: qwen4-35b-a3b
    base_url: http://127.0.0.1:8080/v1
    api_key: local
  ```
- **En WSL2:**
  1. En el Panel Visual de IA Local cambiar **Acceso de red** a `WSL2 / LAN (0.0.0.0)` y reiniciar el servidor.
  2. Desde WSL2, usar `http://127.0.0.1:8080/v1` (si WSL2 usa *mirrored networking*) o la IP del gateway Windows (`ip route show | awk '/default/ {print $3}'`).

## 4. Verificación Directa del Servidor Local
```powershell
Invoke-RestMethod http://127.0.0.1:8080/health
(Invoke-RestMethod http://127.0.0.1:8080/v1/models).data
```
Si `/health` responde `{"status":"ok"}` pero el cliente no conecta, verificar firewall de Windows (para `0.0.0.0`) o discrepancias de puerto/modelo en la configuración del cliente.
