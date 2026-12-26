using System.Diagnostics;
using System.Globalization;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace IALocal;

internal static class Program
{
    private static readonly string RootDir = ResolveRootDir();
    private static readonly string BinDir = Path.Combine(RootDir, "bin", "llama-cpp");
    private static readonly string ServerExe = Path.Combine(BinDir, "llama-server.exe");
    private static readonly string ModelsDir = Path.Combine(RootDir, "models");
    private static readonly string StateFile = Path.Combine(RootDir, ".server-state.json");
    private static readonly string LogDir = Path.Combine(RootDir, "logs");
    private static readonly string LogOut = Path.Combine(LogDir, "server.out.log");
    private static readonly string LogErr = Path.Combine(LogDir, "server.err.log");
    private static readonly string TmpDir = Path.Combine(RootDir, "tmp");

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(15) };
    private static readonly JsonSerializerOptions JsonOpts = new() { WriteIndented = false };
    private static readonly JsonSerializerOptions JsonPretty = new() { WriteIndented = true };

    private sealed record CatalogModel(
        string Id, string Label, string Bits, double SizeGb, double EngramGb,
        int MinRamGb, bool Recommended, string Hint, string File1, string File2,
        string Url1, string Url2, string EngramFamily);

    private static readonly Dictionary<string, CatalogModel> Catalog = new()
    {
        ["Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS"] = new(
            "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4 35B-A3B · ISTA GSQ-RCO IQ3_XXS", "3.25-bit GSQ-RCO",
            14.47, 20.27, 28, true,
            "100.2% calidad del original BF16 (14.5 GB); recomendado para 8–16 GB VRAM y 32 GB RAM",
            "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf",
            "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf",
            "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf",
            "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf",
            "ista-ngram"),
        ["Qwen4-35B-A3B-GSQ-RCO-Q3_K"] = new(
            "Qwen4-35B-A3B-GSQ-RCO-Q3_K", "Qwen4 35B-A3B · ISTA GSQ-RCO Q3_K", "3.50-bit GSQ-RCO (K)",
            15.47, 20.27, 28, true,
            "Escalar K puro (99.8% calidad): excelente en CPU AVX-512 (8 GB VRAM) y óptimo en 16–24 GB VRAM",
            "Qwen4-35B-A3B-GSQ-RCO-Q3_K-00001-of-00002.gguf",
            "Qwen4-35B-A3B-GSQ-RCO-Q3_K-00002-of-00002.gguf",
            "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/Qwen4-35B-A3B-GSQ-RCO-Q3_K-00001-of-00002.gguf",
            "https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf",
            "ista-ngram"),
        ["Qwen4-35B-A3B-UD-IQ3_XXS"] = new(
            "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4 35B-A3B · Unsloth UD-IQ3_XXS", "3-bit dinámico",
            16.03, 10.73, 28, false,
            "Alta precisión con descarga total más compacta (Engram IQ4_NL 10.7 GB)",
            "Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
            "Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf",
            "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00001-of-00002.gguf",
            "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ3_XXS/Qwen4-35B-A3B-UD-IQ3_XXS-00002-of-00002.gguf",
            "unsloth-iq4nl"),
        ["Qwen4-35B-A3B-UD-IQ2_XS"] = new(
            "Qwen4-35B-A3B-UD-IQ2_XS", "Qwen4 35B-A3B · Unsloth UD-IQ2_XS", "2-bit dinámico",
            12.06, 10.73, 15, false,
            "Solo para equipos con 16 GB RAM o consultas cortas (evitar en sesiones agénticas largas)",
            "Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf",
            "Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf",
            "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf",
            "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf",
            "unsloth-iq4nl")
    };

    private static readonly object InstallLock = new();
    private static bool _instActive;
    private static string _instTask = "";
    private static string _instTarget = "";
    private static string _instStage = "";
    private static double _instPct;
    private static string _instDetail = "";
    private static string _instError = "";
    private static bool _instDone;
    private static volatile bool _instCancel;
    private static Process? _instProc;

    private static DateTime _lastSysTs = DateTime.MinValue;
    private static JsonObject _lastSys = new();
    private static string _cachedCpuName = "";
    private static int _cachedCpuCores = Environment.ProcessorCount;
    private static double _cachedCpuGhz = 0;

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateHardLinkW(string lpFileName, string lpExistingFileName, IntPtr lpSecurityAttributes);

    [StructLayout(LayoutKind.Sequential)]
    private struct MEMORYSTATUSEX
    {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetProcessWorkingSetSizeEx(IntPtr hProcess, UIntPtr dwMinimumWorkingSetSize, UIntPtr dwMaximumWorkingSetSize, uint Flags);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    private const uint PROCESS_SET_QUOTA = 0x0100;
    private const uint PROCESS_QUERY_INFORMATION = 0x0400;
    private const uint QUOTA_LIMITS_HARDWS_MIN_DISABLE = 0x00000002;
    private const uint QUOTA_LIMITS_HARDWS_MAX_ENABLE = 0x00000004;
    private const uint QUOTA_LIMITS_HARDWS_MAX_DISABLE = 0x00000008;

    public static async Task Main(string[] args)
    {
        Http.DefaultRequestHeaders.UserAgent.ParseAdd("IA-Local-Panel/1.0");
        int port = 8787;
        bool noBrowser = args.Any(a => a.Equals("--no-browser", StringComparison.OrdinalIgnoreCase));
        bool wizardMode = args.Any(a => a.Equals("--wizard", StringComparison.OrdinalIgnoreCase));
        for (int i = 0; i < args.Length; i++)
        {
            if (int.TryParse(args[i], out int p) && p >= 1024 && p <= 65535) port = p;
        }

        string baseUrl = $"http://127.0.0.1:{port}";
        string targetUrl = wizardMode ? $"{baseUrl}/wizard" : baseUrl;
        string winSize = wizardMode ? "860,720" : "1040,780";

        // Si ya hay una instancia corriendo, solo abrimos la ventana del panel/wizard y salimos
        if (await IsPanelAliveAsync(baseUrl))
        {
            if (!noBrowser) OpenAppWindow(targetUrl, winSize);
            return;
        }

        using var listener = new HttpListener();
        listener.Prefixes.Add($"{baseUrl}/");
        listener.Start();

        if (!noBrowser) OpenAppWindow(targetUrl, winSize);

        while (listener.IsListening)
        {
            try
            {
                var ctx = await listener.GetContextAsync();
                _ = Task.Run(() => HandleRequestAsync(ctx));
            }
            catch { break; }
        }
    }

    private static async Task<bool> IsPanelAliveAsync(string url)
    {
        try
        {
            using var cts = new CancellationTokenSource(1000);
            using var resp = await Http.GetAsync($"{url}/api/status", cts.Token);
            return resp.IsSuccessStatusCode;
        }
        catch { return false; }
    }

    private static void OpenAppWindow(string url, string windowSize = "1040,780")
    {
        string[] edgePaths =
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"Microsoft\Edge\Application\msedge.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"Microsoft\Edge\Application\msedge.exe"),
        };
        var edge = edgePaths.FirstOrDefault(File.Exists);
        try
        {
            if (edge != null)
            {
                Process.Start(new ProcessStartInfo
                {
                    FileName = edge,
                    Arguments = $"--app={url} --window-size={windowSize}",
                    UseShellExecute = true
                });
            }
            else
            {
                Process.Start(new ProcessStartInfo { FileName = url, UseShellExecute = true });
            }
        }
        catch { }
    }

    private static async Task HandleRequestAsync(HttpListenerContext ctx)
    {
        var req = ctx.Request;
        var resp = ctx.Response;
        try
        {
            string path = req.Url?.AbsolutePath ?? "/";
            if (req.HttpMethod == "GET")
            {
                if (path == "/")
                {
                    byte[] html = LoadEmbeddedHtml("panel", "index.html", "IALocal.index.html");
                    resp.ContentType = "text/html; charset=utf-8";
                    resp.ContentLength64 = html.Length;
                    await resp.OutputStream.WriteAsync(html);
                }
                else if (path == "/wizard")
                {
                    byte[] html = LoadEmbeddedHtml("installer", "wizard.html", "IALocal.wizard.html");
                    resp.ContentType = "text/html; charset=utf-8";
                    resp.ContentLength64 = html.Length;
                    await resp.OutputStream.WriteAsync(html);
                }
                else if (path == "/api/status")
                {
                    var obj = new JsonObject
                    {
                        ["server"] = await GetServerStatusAsync(),
                        ["models"] = ListModelsJson(),
                        ["gpu"] = GetGpuTelemetry(),
                        ["system"] = GetSystemTelemetry(),
                        ["install"] = GetInstallJson()
                    };
                    await SendJsonAsync(resp, obj);
                }
                else if (path == "/api/preflight")
                {
                    await SendJsonAsync(resp, GetPreflightJson());
                }
                else if (path == "/api/install/progress")
                {
                    await SendJsonAsync(resp, GetInstallJson());
                }
                else if (path == "/api/logs")
                {
                    await SendJsonAsync(resp, new JsonObject { ["logs"] = ReadLogs(60) });
                }
                else
                {
                    resp.StatusCode = 404;
                }
            }
            else if (req.HttpMethod == "POST")
            {
                string rawBody;
                using (var sr = new StreamReader(req.InputStream, Encoding.UTF8))
                    rawBody = await sr.ReadToEndAsync();
                JsonObject body = string.IsNullOrWhiteSpace(rawBody)
                    ? new JsonObject()
                    : (JsonNode.Parse(rawBody) as JsonObject ?? new JsonObject());

                if (path == "/api/start")
                {
                    var res = await StartServerAsync(body);
                    resp.StatusCode = (res["ok"]?.GetValue<bool>() ?? false) ? 200 : 500;
                    await SendJsonAsync(resp, res);
                }
                else if (path == "/api/stop")
                {
                    await SendJsonAsync(resp, StopServer());
                }
                else if (path == "/api/ram-limit")
                {
                    string sel = body["ram_limit"]?.ToString() ?? "auto";
                    var res = ApplyRamLimitToRunningServer(sel);
                    resp.StatusCode = (res["ok"]?.GetValue<bool>() ?? false) ? 200 : 400;
                    await SendJsonAsync(resp, res);
                }
                else if (path == "/api/preview-offload")
                {
                    var gpu = GetGpuTelemetry();
                    double vramGb = gpu?["vram_total_mb"] != null ? gpu["vram_total_mb"]!.GetValue<double>() / 1024.0 : 8.0;
                    int ctxTokens = ParseContext(body["context"]?.GetValue<string>() ?? "256k");
                    var (kvEff, ncmoe) = ComputeOffload(
                        body["model_id"]?.GetValue<string>() ?? "",
                        ctxTokens,
                        body["kv_quant"]?.GetValue<string>() ?? "auto",
                        vramGb);
                    await SendJsonAsync(resp, new JsonObject
                    {
                        ["ctx_tokens"] = ctxTokens,
                        ["kv_eff"] = kvEff,
                        ["cpu_moe"] = ncmoe
                    });
                }
                else if (path == "/api/install/llama")
                {
                    bool busy;
                    lock (InstallLock) busy = _instActive;
                    if (busy)
                    {
                        resp.StatusCode = 409;
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = "Ya hay una instalación en curso." });
                    }
                    else
                    {
                        _ = Task.Run(WorkerInstallLlamaAsync);
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = true });
                    }
                }
                else if (path == "/api/install/model")
                {
                    string mid = body["model_id"]?.GetValue<string>() ?? "";
                    bool busy;
                    lock (InstallLock) busy = _instActive;
                    if (busy)
                    {
                        resp.StatusCode = 409;
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = "Ya hay una descarga en curso." });
                    }
                    else if (!Catalog.ContainsKey(mid))
                    {
                        resp.StatusCode = 400;
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = "Modelo no válido." });
                    }
                    else
                    {
                        _ = Task.Run(() => WorkerInstallModelAsync(mid));
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = true });
                    }
                }
                else if (path == "/api/install/cancel")
                {
                    _instCancel = true;
                    try { _instProc?.Kill(true); } catch { }
                    await SendJsonAsync(resp, new JsonObject { ["ok"] = true });
                }
                else if (path == "/api/setup/opencode")
                {
                    int p = body["port"]?.GetValue<int>() ?? 8080;
                    await SendJsonAsync(resp, ConfigureOpenCode(p));
                }
                else if (path == "/api/launch/cli")
                {
                    string bat = Path.Combine(RootDir, "qwen4.bat");
                    if (File.Exists(bat))
                    {
                        Process.Start(new ProcessStartInfo { FileName = "cmd.exe", Arguments = $"/c start \"\" \"{bat}\"", UseShellExecute = true });
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = true });
                    }
                    else
                    {
                        resp.StatusCode = 404;
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = "No se encontró qwen4.bat" });
                    }
                }
                else if (path == "/api/test")
                {
                    var st = await GetServerStatusAsync();
                    if (!(st["running"]?.GetValue<bool>() ?? false))
                    {
                        resp.StatusCode = 400;
                        await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = "El servidor está detenido." });
                    }
                    else
                    {
                        try
                        {
                            string alias = st["state"]?["alias"]?.GetValue<string>() ?? "qwen4-35b-a3b";
                            var payload = new JsonObject
                            {
                                ["model"] = alias,
                                ["messages"] = new JsonArray { new JsonObject { ["role"] = "user", ["content"] = "Responde en 5 palabras: estoy operando en local." } },
                                ["max_tokens"] = 32,
                                ["chat_template_kwargs"] = new JsonObject { ["enable_thinking"] = false }
                            };
                            using var cts = new CancellationTokenSource(45000);
                            using var content = new StringContent(payload.ToJsonString(), Encoding.UTF8, "application/json");
                            using var hr = await Http.PostAsync($"{st["url"]!.GetValue<string>()}/v1/chat/completions", content, cts.Token);
                            string rTxt = await hr.Content.ReadAsStringAsync(cts.Token);
                            var rJson = JsonNode.Parse(rTxt) as JsonObject;
                            double tps = Math.Round(rJson?["timings"]?["predicted_per_second"]?.GetValue<double>() ?? 0, 1);
                            string reply = rJson?["choices"]?[0]?["message"]?["content"]?.GetValue<string>()?.Trim() ?? "";
                            await SendJsonAsync(resp, new JsonObject { ["ok"] = true, ["tps"] = tps, ["reply"] = reply });
                        }
                        catch (Exception ex)
                        {
                            resp.StatusCode = 500;
                            await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = ex.Message });
                        }
                    }
                }
                else
                {
                    resp.StatusCode = 404;
                }
            }
        }
        catch (Exception ex)
        {
            try
            {
                resp.StatusCode = 500;
                await SendJsonAsync(resp, new JsonObject { ["ok"] = false, ["error"] = ex.Message });
            }
            catch { }
        }
        finally
        {
            try { resp.Close(); } catch { }
        }
    }

    private static byte[] LoadEmbeddedHtml(string folder, string fileName, string resourceName)
    {
        string localFile = Path.Combine(RootDir, folder, fileName);
        if (File.Exists(localFile)) return File.ReadAllBytes(localFile);
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(resourceName);
        if (stream == null) return Encoding.UTF8.GetBytes("<h1>UI no encontrada</h1>");
        using var ms = new MemoryStream();
        stream.CopyTo(ms);
        return ms.ToArray();
    }

    private static async Task SendJsonAsync(HttpListenerResponse resp, JsonNode obj)
    {
        byte[] data = Encoding.UTF8.GetBytes(obj.ToJsonString(JsonOpts));
        resp.ContentType = "application/json; charset=utf-8";
        resp.ContentLength64 = data.Length;
        await resp.OutputStream.WriteAsync(data);
    }

    private static (int code, string stdout, string stderr) RunHidden(string fileName, string arguments, int timeoutMs = 5000)
    {
        try
        {
            using var p = new Process();
            p.StartInfo = new ProcessStartInfo
            {
                FileName = fileName,
                Arguments = arguments,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            p.Start();
            var outTask = p.StandardOutput.ReadToEndAsync();
            var errTask = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(timeoutMs))
            {
                try { p.Kill(true); } catch { }
                return (-1, "", "timeout");
            }
            return (p.ExitCode, outTask.Result, errTask.Result);
        }
        catch (Exception ex) { return (-1, "", ex.Message); }
    }

    private static JsonArray ListModelsJson()
    {
        var rawList = new List<JsonObject>();
        if (!Directory.Exists(ModelsDir)) return new JsonArray();
        foreach (var dir in Directory.GetDirectories(ModelsDir).OrderBy(d => d))
        {
            string name = Path.GetFileName(dir);
            var files = Directory.GetFiles(dir, "*-00001-of-*.gguf").OrderBy(f => f).ToArray();
            if (files.Length == 0) files = Directory.GetFiles(dir, "*.gguf").OrderBy(f => f).ToArray();
            if (files.Length == 0) continue;

            var fi = new FileInfo(files[0]);
            double sizeGb = Math.Round(fi.Length / 1073741824.0, 2);
            Catalog.TryGetValue(name, out var cat);
            if (cat != null && sizeGb < cat.SizeGb * 0.95) continue;

            bool is2Bit = name.Contains("IQ2", StringComparison.OrdinalIgnoreCase) || name.Contains("Q2", StringComparison.OrdinalIgnoreCase);
            rawList.Add(new JsonObject
            {
                ["id"] = name,
                ["label"] = cat?.Label ?? name.Replace("Qwen4-35B-A3B-", "Qwen4 35B-A3B · "),
                ["path"] = files[0],
                ["size_gb"] = sizeGb,
                ["bits"] = cat?.Bits ?? (is2Bit ? "2-bit dinámico" : "3-bit dinámico"),
                ["hint"] = cat?.Hint ?? (is2Bit ? "Más ligero en RAM" : "Mayor precisión"),
                ["recommended_for_hw"] = false,
                ["hw_reason"] = ""
            });
        }

        if (rawList.Count > 0)
        {
            var mem = new MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<MEMORYSTATUSEX>() };
            GlobalMemoryStatusEx(ref mem);
            double ramTot = mem.ullTotalPhys / 1073741824.0;
            string[] pref = ramTot >= 26.0
                ? new[] { "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-GSQ-RCO-Q3_K", "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ2_XS" }
                : new[] { "Qwen4-35B-A3B-UD-IQ2_XS", "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS", "Qwen4-35B-A3B-UD-IQ3_XXS", "Qwen4-35B-A3B-GSQ-RCO-Q3_K" };
            JsonObject? best = null;
            foreach (var pid in pref)
            {
                best = rawList.FirstOrDefault(m => string.Equals(m["id"]?.GetValue<string>(), pid, StringComparison.OrdinalIgnoreCase));
                if (best != null) break;
            }
            best ??= rawList[0];
            best["recommended_for_hw"] = true;
            best["hw_reason"] = ramTot >= 26.0
                ? "Mejor equilibrio calidad/velocidad/RAM para tu hardware (agentes largos y uso diario)"
                : "Recomendado para equipos con 16 GB RAM";
            rawList = rawList.OrderByDescending(m => m["recommended_for_hw"]?.GetValue<bool>() == true).ToList();
        }

        var arr = new JsonArray();
        foreach (var item in rawList) arr.Add(item);
        return arr;
    }

    private static string? FindExistingEngram(string family = "unsloth-iq4nl")
    {
        if (!Directory.Exists(ModelsDir)) return null;
        foreach (var f in Directory.GetFiles(ModelsDir, "*-00002-of-00002.gguf", SearchOption.AllDirectories))
        {
            long len = new FileInfo(f).Length;
            if (family == "ista-ngram" && len >= 20_000_000_000L) return f;
            if (family == "unsloth-iq4nl" && len >= 10_000_000_000L && len < 16_000_000_000L) return f;
        }
        return null;
    }

    private static int ParseContext(string val)
    {
        string s = val.Trim().ToLowerInvariant();
        var mk = Regex.Match(s, @"^(\d+)\s*k$");
        if (mk.Success) return int.Parse(mk.Groups[1].Value) * 1024;
        var mm = Regex.Match(s, @"^(\d+)\s*m$");
        if (mm.Success) return int.Parse(mm.Groups[1].Value) * 1048576;
        return int.TryParse(s, out int n) ? n : 262144;
    }

    private static (string kvEff, int ncmoe) ComputeOffload(string modelId, int ctxTokens, string kvSelected, double vramGb)
    {
        string kvEff = kvSelected == "auto"
            ? (ctxTokens >= 196608 && vramGb <= 10.0 ? "q4_0" : "q8_0")
            : kvSelected;

        bool is2Bit = modelId.Contains("IQ2", StringComparison.OrdinalIgnoreCase) || modelId.Contains("Q2", StringComparison.OrdinalIgnoreCase);
        bool isIstaCompact = modelId.Contains("GSQ-RCO-IQ3_XXS", StringComparison.OrdinalIgnoreCase);
        int ncmoe;
        if (vramGb >= 22.0) ncmoe = is2Bit ? 0 : (ctxTokens >= 196608 ? 8 : 0);
        else if (vramGb >= 15.0)
        {
            if (is2Bit) ncmoe = ctxTokens >= 196608 ? 6 : 0;
            else if (isIstaCompact) ncmoe = ctxTokens >= 262144 ? 10 : (ctxTokens >= 131072 ? 6 : 3);
            else ncmoe = ctxTokens >= 262144 ? 14 : (ctxTokens >= 131072 ? 10 : 6);
        }
        else if (vramGb >= 11.0) ncmoe = is2Bit ? 24 : (isIstaCompact ? 26 : 28);
        else if (is2Bit)
        {
            if (ctxTokens >= 393216) ncmoe = 40;
            else if (ctxTokens >= 196608) ncmoe = kvEff == "q4_0" ? 39 : 40;
            else if (ctxTokens >= 131072) ncmoe = kvEff == "q4_0" ? 36 : 37;
            else ncmoe = 34;
        }
        else
        {
            if (ctxTokens >= 393216) ncmoe = 40;
            else if (ctxTokens >= 196608) ncmoe = kvEff == "q4_0" ? (isIstaCompact ? 39 : 40) : 40;
            else if (ctxTokens >= 131072) ncmoe = kvEff == "q4_0" ? 36 : (isIstaCompact ? 37 : 38);
            else ncmoe = isIstaCompact ? 35 : 36;
        }
        return (kvEff, ncmoe);
    }

    private static int ResolveRamLimitGb(string? selected)
    {
        string s = (selected ?? "auto").Trim().ToLowerInvariant();
        if (s == "0" || s == "none" || s == "off" || s == "unlimited") return 0;
        if (int.TryParse(s, out int parsed) && parsed >= 6 && parsed <= 256) return parsed;

        var mem = new MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<MEMORYSTATUSEX>() };
        GlobalMemoryStatusEx(ref mem);
        double totalGb = mem.ullTotalPhys / 1073741824.0;
        if (totalGb >= 56.0) return Math.Min(42, (int)Math.Floor(totalGb - 16.0));
        if (totalGb >= 26.0) return Math.Max(14, (int)Math.Floor(totalGb * 0.52));
        return Math.Max(8, (int)Math.Floor(totalGb - 5.0));
    }

    private static (bool ok, int err) ApplyProcessRamLimit(int pid, int limitGb)
    {
        IntPtr hProc = OpenProcess(PROCESS_SET_QUOTA | PROCESS_QUERY_INFORMATION, false, pid);
        if (hProc == IntPtr.Zero) return (false, Marshal.GetLastWin32Error());
        try
        {
            ulong minBytes = 64UL * 1024UL * 1024UL;
            bool ok;
            if (limitGb > 0)
            {
                ulong maxBytes = (ulong)limitGb * 1024UL * 1024UL * 1024UL;
                ok = SetProcessWorkingSetSizeEx(
                    hProc,
                    new UIntPtr(minBytes),
                    new UIntPtr(maxBytes),
                    QUOTA_LIMITS_HARDWS_MAX_ENABLE | QUOTA_LIMITS_HARDWS_MIN_DISABLE);
            }
            else
            {
                ulong dummyMax = 1024UL * 1024UL * 1024UL;
                ok = SetProcessWorkingSetSizeEx(
                    hProc,
                    new UIntPtr(minBytes),
                    new UIntPtr(dummyMax),
                    QUOTA_LIMITS_HARDWS_MAX_DISABLE | QUOTA_LIMITS_HARDWS_MIN_DISABLE);
            }
            return (ok, ok ? 0 : Marshal.GetLastWin32Error());
        }
        finally
        {
            CloseHandle(hProc);
        }
    }

    private static JsonObject ApplyRamLimitToRunningServer(string selected)
    {
        var procs = GetLlamaPids();
        if (procs.Count == 0)
            return new JsonObject { ["ok"] = false, ["error"] = "El servidor está detenido." };

        int limitGb = ResolveRamLimitGb(selected);
        var (ok, err) = ApplyProcessRamLimit(procs[0].pid, limitGb);
        if (!ok)
            return new JsonObject { ["ok"] = false, ["error"] = $"No se pudo aplicar el límite de RAM (Win32 error {err})." };

        var state = GetSavedState() ?? new JsonObject { ["pid"] = procs[0].pid };
        state["ram_limit_gb"] = limitGb;
        state["ram_limit_selected"] = string.IsNullOrWhiteSpace(selected) ? "auto" : selected.Trim();
        try { File.WriteAllText(StateFile, state.ToJsonString(JsonPretty), Encoding.UTF8); } catch { }

        return new JsonObject
        {
            ["ok"] = true,
            ["pid"] = procs[0].pid,
            ["ram_limit_gb"] = limitGb,
            ["ram_limit_selected"] = state["ram_limit_selected"]!.GetValue<string>()
        };
    }

    private static JsonObject? GetSavedState()
    {
        if (!File.Exists(StateFile)) return null;
        try { return JsonNode.Parse(File.ReadAllText(StateFile, Encoding.UTF8)) as JsonObject; }
        catch { return null; }
    }

    private static string ResolveRootDir()
    {
        string baseDir = AppContext.BaseDirectory.TrimEnd('\\', '/');
        if (Directory.Exists(Path.Combine(baseDir, "bin")) || Directory.Exists(Path.Combine(baseDir, "models")))
            return baseDir;
        string? parent = Directory.GetParent(baseDir)?.FullName;
        if (parent != null && (Directory.Exists(Path.Combine(parent, "bin")) || Directory.Exists(Path.Combine(parent, "models"))))
            return parent;
        string cwd = Directory.GetCurrentDirectory().TrimEnd('\\', '/');
        if (Directory.Exists(Path.Combine(cwd, "bin")) || Directory.Exists(Path.Combine(cwd, "models")))
            return cwd;
        return baseDir;
    }

    private static List<(int pid, double ramGb)> GetLlamaPids()
    {
        var exact = new List<(int, double)>();
        var anySrv = new List<(int, double)>();
        string expected = ServerExe.ToLowerInvariant();
        foreach (var p in Process.GetProcessesByName("llama-server"))
        {
            try
            {
                double ram = Math.Round(p.WorkingSet64 / 1073741824.0, 2);
                string? path = p.MainModule?.FileName;
                if (path != null && path.ToLowerInvariant() == expected) exact.Add((p.Id, ram));
                else anySrv.Add((p.Id, ram));
            }
            catch { }
            finally { p.Dispose(); }
        }
        return exact.Count > 0 ? exact : anySrv;
    }

    private static string? GetCudaVersion()
    {
        var (code, stdout, _) = RunHidden("nvidia-smi", "", 3000);
        if (code != 0) return null;
        var m = Regex.Match(stdout, @"CUDA\s+(?:UMD\s+)?Version:\s*(\d+\.\d+)");
        return m.Success ? m.Groups[1].Value : null;
    }

    private static JsonObject? GetGpuTelemetry()
    {
        var (code, stdout, _) = RunHidden(
            "nvidia-smi",
            "--query-gpu=name,temperature.gpu,fan.speed,clocks.current.graphics,utilization.gpu,memory.used,memory.total,power.draw,power.limit --format=csv,noheader,nounits",
            3000);
        if (code != 0 || string.IsNullOrWhiteSpace(stdout)) return null;
        var parts = stdout.Split('\n')[0].Split(',').Select(s => s.Trim()).ToArray();
        if (parts.Length < 7) return null;

        static double? F(string s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out double v) ? v : null;

        return new JsonObject
        {
            ["name"] = parts[0],
            ["temp_c"] = F(parts[1]),
            ["fan_pct"] = F(parts[2]),
            ["clock_mhz"] = F(parts[3]),
            ["util_pct"] = F(parts[4]),
            ["vram_used_mb"] = F(parts[5]),
            ["vram_total_mb"] = F(parts[6]),
            ["power_w"] = parts.Length > 7 ? F(parts[7]) : null,
            ["power_limit_w"] = parts.Length > 8 ? F(parts[8]) : null
        };
    }

    private static JsonObject GetSystemTelemetry()
    {
        if ((DateTime.UtcNow - _lastSysTs).TotalSeconds < 1.2 && _lastSys.Count > 0)
            return (JsonObject)_lastSys.DeepClone();

        var mem = new MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<MEMORYSTATUSEX>() };
        GlobalMemoryStatusEx(ref mem);
        double ramTot = Math.Round(mem.ullTotalPhys / 1073741824.0, 2);
        double ramFree = Math.Round(mem.ullAvailPhys / 1073741824.0, 2);
        double ramUsed = Math.Round(ramTot - ramFree, 2);
        double ramPct = ramTot > 0 ? Math.Round(ramUsed / ramTot * 100.0, 1) : 0;

        int cpuPct = 0;
        double? cpuTemp = null;
        string ps =
            "$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1; " +
            "$t = $null; " +
            "foreach ($ns in @('root/LibreHardwareMonitor','root/OpenHardwareMonitor')) { " +
            "  $s = Get-CimInstance -Namespace $ns -ClassName Sensor -ErrorAction SilentlyContinue | Where-Object { $_.SensorType -eq 'Temperature' -and $_.Name -match 'Package|Tctl|Tdie|CPU' } | Select-Object -First 1; " +
            "  if ($s -and $s.Value) { $t = [math]::Round([double]$s.Value, 1); break } " +
            "}; " +
            "[PSCustomObject]@{ n=$cpu.Name.Trim(); p=[int]$cpu.LoadPercentage; g=[math]::Round($cpu.CurrentClockSpeed/1000,2); c=[int]$cpu.NumberOfLogicalProcessors; t=$t } | ConvertTo-Json -Compress";
        var (code, stdout, _) = RunHidden("powershell", $"-NoProfile -Command \"{ps}\"", 4000);
        if (code == 0 && !string.IsNullOrWhiteSpace(stdout))
        {
            try
            {
                var node = JsonNode.Parse(stdout.Trim()) as JsonObject;
                if (node != null)
                {
                    _cachedCpuName = node["n"]?.GetValue<string>() ?? _cachedCpuName;
                    cpuPct = node["p"]?.GetValue<int>() ?? 0;
                    _cachedCpuGhz = node["g"]?.GetValue<double>() ?? _cachedCpuGhz;
                    _cachedCpuCores = node["c"]?.GetValue<int>() ?? _cachedCpuCores;
                    if (node["t"] != null) cpuTemp = node["t"]!.GetValue<double>();
                }
            }
            catch { }
        }

        _lastSys = new JsonObject
        {
            ["cpu_name"] = string.IsNullOrEmpty(_cachedCpuName) ? "CPU" : _cachedCpuName,
            ["cpu_threads"] = _cachedCpuCores,
            ["cpu_pct"] = cpuPct,
            ["cpu_ghz"] = _cachedCpuGhz,
            ["cpu_temp_c"] = cpuTemp,
            ["ram_used_gb"] = ramUsed,
            ["ram_free_gb"] = ramFree,
            ["ram_total_gb"] = ramTot,
            ["ram_pct"] = ramPct
        };
        _lastSysTs = DateTime.UtcNow;
        return (JsonObject)_lastSys.DeepClone();
    }

    private static JsonObject GetPreflightJson()
    {
        var gpu = GetGpuTelemetry();
        var sys = GetSystemTelemetry();
        string? cuda = GetCudaVersion();
        var di = new DriveInfo(Path.GetPathRoot(RootDir) ?? "C:\\");
        double freeGb = Math.Round(di.AvailableFreeSpace / 1073741824.0, 1);
        double vramGb = gpu?["vram_total_mb"] != null ? Math.Round(gpu["vram_total_mb"]!.GetValue<double>() / 1024.0, 1) : 0;
        double ramGb = sys["ram_total_gb"]?.GetValue<double>() ?? 0;
        bool llamaOk = File.Exists(ServerExe);
        var models = ListModelsJson();

        string ocPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "opencode", "opencode.json");
        bool ocReady = File.Exists(ocPath) && File.ReadAllText(ocPath).Contains("llama-local");

        var installedIds = models.Select(m => m?["id"]?.GetValue<string>() ?? "").ToHashSet();
        var catArr = new JsonArray();
        foreach (var c in Catalog.Values)
        {
            bool inst = installedIds.Contains(c.Id);
            bool hasEngram = FindExistingEngram(c.EngramFamily) != null;
            catArr.Add(new JsonObject
            {
                ["id"] = c.Id,
                ["label"] = c.Label,
                ["bits"] = c.Bits,
                ["size_gb"] = c.SizeGb,
                ["engram_gb"] = c.EngramGb,
                ["min_ram_gb"] = c.MinRamGb,
                ["recommended"] = c.Recommended,
                ["hint"] = c.Hint,
                ["installed"] = inst,
                ["download_gb"] = hasEngram ? c.SizeGb : Math.Round(c.SizeGb + c.EngramGb, 2),
                ["engram_shared"] = hasEngram && !inst
            });
        }

        return new JsonObject
        {
            ["ready"] = llamaOk && models.Count > 0,
            ["llama_installed"] = llamaOk,
            ["models_count"] = models.Count,
            ["opencode_configured"] = ocReady,
            ["cuda_version"] = cuda,
            ["disk_free_gb"] = freeGb,
            ["checks"] = new JsonObject
            {
                ["gpu"] = new JsonObject
                {
                    ["ok"] = vramGb >= 7.5,
                    ["status"] = vramGb >= 7.5 ? "ok" : "fail",
                    ["detected"] = gpu != null ? $"{gpu["name"]} ({vramGb} GB VRAM · CUDA {cuda ?? "?"})" : "No se detectó GPU NVIDIA (nvidia-smi)",
                    ["required"] = "GPU NVIDIA ≥ 8 GB VRAM con driver CUDA 12.4+"
                },
                ["ram"] = new JsonObject
                {
                    ["ok"] = ramGb >= 28.0,
                    ["status"] = ramGb >= 28.0 ? "ok" : (ramGb >= 15.0 ? "warn" : "fail"),
                    ["detected"] = $"{ramGb} GB RAM ({sys["cpu_name"]})",
                    ["required"] = "32 GB RAM recomendados (16 GB mínimo con UD-IQ2_XS)"
                },
                ["disk"] = new JsonObject
                {
                    ["ok"] = freeGb >= 30.0,
                    ["status"] = freeGb >= 30.0 ? "ok" : "warn",
                    ["detected"] = $"{freeGb} GB libres en {di.Name}",
                    ["required"] = "≥ 30 GB libres en SSD (NVMe/SATA)"
                }
            },
            ["catalog"] = catArr
        };
    }

    private static async Task<JsonObject> GetServerStatusAsync()
    {
        var procs = GetLlamaPids();
        var state = GetSavedState();
        if (procs.Count == 0)
        {
            return new JsonObject
            {
                ["running"] = false,
                ["health"] = "stopped",
                ["pid"] = null,
                ["ram_gb"] = 0,
                ["state"] = state
            };
        }

        var (pid, ramGb) = procs[0];
        int port = state?["port"]?.GetValue<int>() ?? 8080;
        string host = state?["host"]?.GetValue<string>() ?? "127.0.0.1";
        string hHost = host == "0.0.0.0" ? "127.0.0.1" : host;
        string health = "starting";
        try
        {
            using var cts = new CancellationTokenSource(1500);
            string txt = await Http.GetStringAsync($"http://{hHost}:{port}/health", cts.Token);
            var h = JsonNode.Parse(txt) as JsonObject;
            health = h?["status"]?.GetValue<string>() ?? "ok";
        }
        catch { }

        return new JsonObject
        {
            ["running"] = true,
            ["health"] = health,
            ["pid"] = pid,
            ["ram_gb"] = ramGb,
            ["url"] = $"http://{hHost}:{port}",
            ["api_url"] = $"http://{hHost}:{port}/v1",
            ["state"] = state
        };
    }

    private static JsonObject StopServer()
    {
        var pids = GetLlamaPids().Select(x => x.pid).ToHashSet();
        var state = GetSavedState();
        if (state?["pid"] != null) pids.Add(state["pid"]!.GetValue<int>());

        foreach (int pid in pids)
        {
            try { Process.GetProcessById(pid).Kill(true); } catch { }
        }
        for (int i = 0; i < 20; i++)
        {
            if (GetLlamaPids().Count == 0) break;
            Thread.Sleep(250);
        }
        try { if (File.Exists(StateFile)) File.Delete(StateFile); } catch { }
        return new JsonObject { ["ok"] = true, ["running"] = false };
    }

    private static async Task<JsonObject> StartServerAsync(JsonObject cfg)
    {
        if (!File.Exists(ServerExe))
            return new JsonObject { ["ok"] = false, ["error"] = "llama.cpp no está instalado. Usa el Asistente de Instalación." };

        var models = ListModelsJson();
        string modelId = cfg["model_id"]?.GetValue<string>() ?? (models.Count > 0 ? models[0]!["id"]!.GetValue<string>() : "");
        var chosen = models.FirstOrDefault(m => m?["id"]?.GetValue<string>() == modelId) as JsonObject;
        if (chosen == null)
            return new JsonObject { ["ok"] = false, ["error"] = $"Modelo no encontrado: {modelId}" };

        StopServer();

        var gpu = GetGpuTelemetry();
        double vramGb = gpu?["vram_total_mb"] != null ? gpu["vram_total_mb"]!.GetValue<double>() / 1024.0 : 8.0;
        int defaultThreads = Math.Max(4, Environment.ProcessorCount - 2);

        string ctxLabel = cfg["context"]?.GetValue<string>() ?? "256k";
        int ctxTokens = ParseContext(ctxLabel);
        string kvSel = cfg["kv_quant"]?.GetValue<string>() ?? "auto";
        var (kvEff, ncmoe) = ComputeOffload(modelId, ctxTokens, kvSel, vramGb);
        if (cfg["cpu_moe"] != null && cfg["cpu_moe"]!.GetValue<int>() > 0) ncmoe = cfg["cpu_moe"]!.GetValue<int>();

        string host = cfg["host"]?.GetValue<string>() ?? "127.0.0.1";
        int port = cfg["port"]?.GetValue<int>() ?? 8080;
        bool mtp = cfg["mtp"]?.GetValue<bool>() ?? true;
        int threads = cfg["threads"]?.GetValue<int>() ?? defaultThreads;
        string alias = cfg["alias"]?.GetValue<string>() ?? "qwen4-35b-a3b";
        string ramLimitSel = cfg["ram_limit"]?.ToString() ?? "auto";
        int ramLimitGb = ResolveRamLimitGb(ramLimitSel);

        var args = new List<string>
        {
            "-m", chosen["path"]!.GetValue<string>(),
            "--alias", alias,
            "-ngl", "99",
            "--n-cpu-moe", ncmoe.ToString(),
            "-ot", "per_layer_token_embd=CPU",
            "--lazy-mode", "on",
            "-fa", "on",
            "-ctk", kvEff,
            "-ctv", kvEff,
            "-c", ctxTokens.ToString(),
            "-np", "1",
            "--cache-reuse", "256",
            "-t", threads.ToString(),
            "--jinja",
            "--metrics",
            "--temp", "1.0",
            "--top-p", "0.95",
            "--top-k", "20",
            "--min-p", "0.0",
            "--host", host,
            "--port", port.ToString()
        };
        if (mtp) args.AddRange(new[] { "--spec-type", "draft-mtp", "--spec-draft-n-max", "2" });

        Directory.CreateDirectory(LogDir);
        var psi = new ProcessStartInfo
        {
            FileName = ServerExe,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true
        };
        foreach (var a in args) psi.ArgumentList.Add(a);

        var proc = Process.Start(psi);
        if (proc == null) return new JsonObject { ["ok"] = false, ["error"] = "No se pudo lanzar llama-server.exe" };
        if (ramLimitGb > 0) ApplyProcessRamLimit(proc.Id, ramLimitGb);

        // Redirigir salida a archivos en segundo plano
        _ = Task.Run(async () =>
        {
            using var fs = new FileStream(LogOut, FileMode.Create, FileAccess.Write, FileShare.ReadWrite);
            await proc.StandardOutput.BaseStream.CopyToAsync(fs);
        });
        _ = Task.Run(async () =>
        {
            using var fs = new FileStream(LogErr, FileMode.Create, FileAccess.Write, FileShare.ReadWrite);
            await proc.StandardError.BaseStream.CopyToAsync(fs);
        });

        string hHost = host == "0.0.0.0" ? "127.0.0.1" : host;
        bool ready = false;
        for (int i = 0; i < 60; i++)
        {
            await Task.Delay(500);
            if (proc.HasExited) break;
            try
            {
                using var cts = new CancellationTokenSource(1500);
                string txt = await Http.GetStringAsync($"http://{hHost}:{port}/health", cts.Token);
                if ((JsonNode.Parse(txt) as JsonObject)?["status"]?.GetValue<string>() == "ok")
                {
                    ready = true;
                    break;
                }
            }
            catch { }
        }

        if (!ready)
        {
            StopServer();
            return new JsonObject { ["ok"] = false, ["error"] = "El servidor no pudo arrancar.", ["logs"] = ReadLogs(25) };
        }

        var state = new JsonObject
        {
            ["pid"] = proc.Id,
            ["model_id"] = modelId,
            ["model_label"] = chosen["label"]!.GetValue<string>(),
            ["alias"] = alias,
            ["host"] = host,
            ["port"] = port,
            ["context"] = ctxTokens,
            ["ctx_label"] = ctxLabel,
            ["kv_quant"] = kvEff,
            ["kv_selected"] = kvSel,
            ["cpu_moe"] = ncmoe,
            ["mtp"] = mtp,
            ["ram_limit_gb"] = ramLimitGb,
            ["ram_limit_selected"] = ramLimitSel,
            ["started_at"] = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")
        };
        File.WriteAllText(StateFile, state.ToJsonString(JsonPretty), Encoding.UTF8);
        SyncOpenCodeIfConfigured(state);
        return new JsonObject { ["ok"] = true, ["state"] = state };
    }

    private static string ReadLogs(int lines)
    {
        if (!File.Exists(LogErr)) return "";
        try
        {
            using var fs = new FileStream(LogErr, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            using var sr = new StreamReader(fs, Encoding.UTF8);
            var all = sr.ReadToEnd().Split('\n');
            return string.Join("\n", all.TakeLast(lines));
        }
        catch { return ""; }
    }

    private static JsonObject GetInstallJson()
    {
        lock (InstallLock)
        {
            return new JsonObject
            {
                ["active"] = _instActive,
                ["task"] = _instTask,
                ["target"] = _instTarget,
                ["stage"] = _instStage,
                ["progress_pct"] = _instPct,
                ["detail"] = _instDetail,
                ["error"] = _instError,
                ["done"] = _instDone
            };
        }
    }

    private static void SetInstall(bool? active = null, string? task = null, string? target = null, string? stage = null, double? pct = null, string? detail = null, string? error = null, bool? done = null)
    {
        lock (InstallLock)
        {
            if (active.HasValue) _instActive = active.Value;
            if (task != null) _instTask = task;
            if (target != null) _instTarget = target;
            if (stage != null) _instStage = stage;
            if (pct.HasValue) _instPct = pct.Value;
            if (detail != null) _instDetail = detail;
            if (error != null) _instError = error;
            if (done.HasValue) _instDone = done.Value;
        }
    }

    private static async Task DownloadWithProgressAsync(string url, string destPath, string label, double basePct, double spanPct)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(destPath)!);
        long totalBytes = 0;
        try
        {
            using var headReq = new HttpRequestMessage(HttpMethod.Head, url);
            using var headResp = await Http.SendAsync(headReq);
            totalBytes = headResp.Content.Headers.ContentLength ?? 0;
        }
        catch { }

        var psi = new ProcessStartInfo
        {
            FileName = "curl.exe",
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardError = true
        };
        foreach (var a in new[] { "-L", "--fail", "-C", "-", "--retry", "5", "-s", "-S", "-o", destPath, url })
            psi.ArgumentList.Add(a);

        using var proc = Process.Start(psi) ?? throw new Exception("No se pudo iniciar curl.exe");
        _instProc = proc;

        long lastSize = File.Exists(destPath) ? new FileInfo(destPath).Length : 0;
        var lastTs = DateTime.UtcNow;

        while (!proc.HasExited)
        {
            if (_instCancel)
            {
                try { proc.Kill(true); } catch { }
                _instProc = null;
                throw new Exception("Instalación cancelada por el usuario.");
            }
            await Task.Delay(600);
            long cur = File.Exists(destPath) ? new FileInfo(destPath).Length : 0;
            var now = DateTime.UtcNow;
            double dt = Math.Max(0.1, (now - lastTs).TotalSeconds);
            double speedMb = Math.Max(0, (cur - lastSize) / dt / 1048576.0);
            lastSize = cur; lastTs = now;

            if (totalBytes > 0)
            {
                double frac = Math.Min(1.0, (double)cur / totalBytes);
                SetInstall(
                    pct: Math.Round(basePct + frac * spanPct, 1),
                    detail: $"{label}: {cur / 1073741824.0:F2} / {totalBytes / 1073741824.0:F2} GB ({speedMb:F1} MB/s)");
            }
            else
            {
                SetInstall(
                    pct: Math.Round(basePct + spanPct * 0.5, 1),
                    detail: $"{label}: {cur / 1048576.0:F0} MB ({speedMb:F1} MB/s)");
            }
        }
        _instProc = null;
        if (proc.ExitCode != 0)
        {
            string err = await proc.StandardError.ReadToEndAsync();
            throw new Exception($"Error descargando {label}: {(string.IsNullOrWhiteSpace(err) ? $"curl exit {proc.ExitCode}" : err.Trim())}");
        }
    }

    private static async Task WorkerInstallLlamaAsync()
    {
        try
        {
            _instCancel = false;
            SetInstall(active: true, task: "llama", target: "llama.cpp", stage: "Consultando última release de llama.cpp...", pct: 2, detail: "", error: "", done: false);
            string json = await Http.GetStringAsync("https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=8");
            var releases = JsonNode.Parse(json) as JsonArray ?? new JsonArray();

            string cudaVer = GetCudaVersion() ?? "12.4";
            bool prefer13 = double.TryParse(cudaVer, NumberStyles.Float, CultureInfo.InvariantCulture, out double cv) && cv >= 13.0;
            string[] patterns = prefer13
                ? new[] { "cuda-13.5-x64.zip", "cuda-12.4-x64.zip" }
                : new[] { "cuda-12.4-x64.zip", "cuda-13.5-x64.zip" };

            JsonObject? chosenLlama = null, chosenCudart = null;
            string chosenTag = "";
            foreach (var relNode in releases)
            {
                var rel = relNode as JsonObject;
                var assets = rel?["assets"] as JsonArray;
                if (assets == null) continue;
                foreach (var pat in patterns)
                {
                    var la = assets.FirstOrDefault(a =>
                    {
                        var n = a?["name"]?.GetValue<string>() ?? "";
                        return n.StartsWith("llama-") && n.EndsWith($"-bin-win-{pat}");
                    }) as JsonObject;
                    var ca = assets.FirstOrDefault(a =>
                    {
                        var n = a?["name"]?.GetValue<string>() ?? "";
                        return n.StartsWith("cudart-llama-bin-win-") && n.EndsWith(pat);
                    }) as JsonObject;
                    if (la != null && ca != null)
                    {
                        chosenLlama = la; chosenCudart = ca; chosenTag = rel?["tag_name"]?.GetValue<string>() ?? "";
                        break;
                    }
                }
                if (chosenLlama != null) break;
            }

            if (chosenLlama == null || chosenCudart == null)
                throw new Exception("No se encontraron binarios Windows CUDA en GitHub Releases de llama.cpp.");

            Directory.CreateDirectory(TmpDir);
            string z1 = Path.Combine(TmpDir, chosenLlama["name"]!.GetValue<string>());
            string z2 = Path.Combine(TmpDir, chosenCudart["name"]!.GetValue<string>());

            SetInstall(stage: $"Descargando llama.cpp ({chosenTag})...");
            await DownloadWithProgressAsync(chosenLlama["browser_download_url"]!.GetValue<string>(), z1, chosenLlama["name"]!.GetValue<string>(), 5, 40);
            await DownloadWithProgressAsync(chosenCudart["browser_download_url"]!.GetValue<string>(), z2, chosenCudart["name"]!.GetValue<string>(), 45, 40);

            SetInstall(stage: "Extrayendo binarios CUDA...", pct: 88, detail: BinDir);
            StopServer();
            Directory.CreateDirectory(BinDir);
            ZipFile.ExtractToDirectory(z1, BinDir, true);
            ZipFile.ExtractToDirectory(z2, BinDir, true);
            try { Directory.Delete(TmpDir, true); } catch { }

            SetInstall(active: false, done: true, pct: 100, stage: $"llama.cpp {chosenTag} instalado correctamente.", detail: "Listo para cargar modelos.");
        }
        catch (Exception ex)
        {
            SetInstall(active: false, done: false, error: ex.Message, stage: "Error en instalación");
        }
    }

    private static async Task WorkerInstallModelAsync(string modelId)
    {
        try
        {
            _instCancel = false;
            var cat = Catalog[modelId];
            SetInstall(active: true, task: "model", target: modelId, stage: $"Preparando {cat.Label}...", pct: 1, detail: "", error: "", done: false);

            string mdir = Path.Combine(ModelsDir, modelId);
            Directory.CreateDirectory(mdir);
            string f1 = Path.Combine(mdir, cat.File1);
            string f2 = Path.Combine(mdir, cat.File2);

            long minEngramBytes = cat.EngramFamily == "ista-ngram" ? 20_000_000_000L : 10_000_000_000L;
            string? existingEngram = FindExistingEngram(cat.EngramFamily);
            bool needEngram = !(File.Exists(f2) && new FileInfo(f2).Length >= minEngramBytes);
            if (needEngram && existingEngram != null && !string.Equals(existingEngram, f2, StringComparison.OrdinalIgnoreCase))
            {
                if (File.Exists(f2)) File.Delete(f2);
                if (CreateHardLinkW(f2, existingEngram, IntPtr.Zero))
                {
                    needEngram = false;
                    SetInstall(detail: $"Tabla n-gram/Engram compartida por HardLink (ahorra {cat.EngramGb} GB).");
                }
            }

            double span1 = needEngram ? 50.0 : 95.0;
            SetInstall(stage: $"Descargando pesos principales ({cat.SizeGb} GB)...");
            await DownloadWithProgressAsync(cat.Url1, f1, cat.File1, 2, span1);

            if (needEngram)
            {
                string engramLabel = cat.EngramFamily == "ista-ngram" ? "n-gram Q8_0" : "Engram IQ4_NL";
                SetInstall(stage: $"Descargando tabla {engramLabel} ({cat.EngramGb} GB)...");
                await DownloadWithProgressAsync(cat.Url2, f2, cat.File2, 52, 46);
            }

            SetInstall(active: false, done: true, pct: 100, stage: $"{cat.Label} instalado.", detail: "Ya puedes seleccionarlo en el Panel de Control.");
        }
        catch (Exception ex)
        {
            SetInstall(active: false, done: false, error: ex.Message, stage: "Error en descarga");
        }
    }

    private static void SyncOpenCodeIfConfigured(JsonObject state)
    {
        try
        {
            string cfgPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "opencode", "opencode.json");
            if (!File.Exists(cfgPath)) return;
            var root = JsonNode.Parse(File.ReadAllText(cfgPath, Encoding.UTF8)) as JsonObject;
            var prov = root?["providers"]?["llama-local"] as JsonObject;
            if (prov == null) return;

            int port = state["port"]?.GetValue<int>() ?? 8080;
            string alias = state["alias"]?.GetValue<string>() ?? "qwen4-35b-a3b";
            int ctxTokens = state["context"]?.GetValue<int>() ?? 262144;
            string ctxLabel = (state["ctx_label"]?.GetValue<string>() ?? $"{ctxTokens / 1024}K").ToUpperInvariant();
            string quant = (state["model_id"]?.GetValue<string>() ?? "").Replace("Qwen4-35B-A3B-", "");
            if (string.IsNullOrWhiteSpace(quant)) quant = "Local";
            int outLim = Math.Min(32768, ctxTokens / 4);

            if (prov["settings"] is JsonObject settings) settings["baseURL"] = $"http://127.0.0.1:{port}/v1";
            if (prov["models"]?[alias] is JsonObject m)
            {
                m["name"] = $"Qwen4-35B-A3B · {quant} ({ctxLabel})";
                if (m["limit"] is JsonObject lim)
                {
                    lim["context"] = ctxTokens;
                    lim["output"] = outLim;
                }
            }
            File.WriteAllText(cfgPath, root!.ToJsonString(JsonPretty) + "\n", Encoding.UTF8);
        }
        catch { }
    }

    private static JsonObject ConfigureOpenCode(int port)
    {
        string cfgDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config", "opencode");
        Directory.CreateDirectory(cfgDir);
        string cfgPath = Path.Combine(cfgDir, "opencode.json");
        if (File.Exists(cfgPath))
        {
            File.Copy(cfgPath, Path.Combine(cfgDir, $"opencode.backup-{DateTimeOffset.UtcNow.ToUnixTimeSeconds()}.json"), true);
        }

        var st = GetSavedState();
        int ctxTokens = st?["context"]?.GetValue<int>() ?? 262144;
        string ctxLabel = (st?["ctx_label"]?.GetValue<string>() ?? "256K").ToUpperInvariant();
        string quant = (st?["model_id"]?.GetValue<string>() ?? "").Replace("Qwen4-35B-A3B-", "");
        if (string.IsNullOrWhiteSpace(quant)) quant = "Local";
        int outLim = Math.Min(32768, ctxTokens / 4);

        var data = new JsonObject
        {
            ["$schema"] = "https://opencode.ai/config.json",
            ["providers"] = new JsonObject
            {
                ["llama-local"] = new JsonObject
                {
                    ["name"] = "Local Qwen4 (llama.cpp)",
                    ["package"] = "aisdk:@ai-sdk/openai-compatible",
                    ["settings"] = new JsonObject
                    {
                        ["baseURL"] = $"http://127.0.0.1:{port}/v1",
                        ["apiKey"] = "local"
                    },
                    ["models"] = new JsonObject
                    {
                        ["qwen4-35b-a3b"] = new JsonObject
                        {
                            ["name"] = $"Qwen4-35B-A3B · {quant} ({ctxLabel})",
                            ["reasoning"] = true,
                            ["tool_call"] = true,
                            ["limit"] = new JsonObject { ["context"] = ctxTokens, ["output"] = outLim }
                        }
                    }
                }
            },
            ["model"] = "llama-local/qwen4-35b-a3b"
        };
        File.WriteAllText(cfgPath, data.ToJsonString(JsonPretty) + "\n", Encoding.UTF8);
        return new JsonObject { ["ok"] = true, ["path"] = cfgPath };
    }
}
