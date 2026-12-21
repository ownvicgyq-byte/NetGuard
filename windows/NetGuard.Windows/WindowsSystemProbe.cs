using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.Win32;
using NetGuard.Core;

namespace NetGuard.Windows;

public static class WindowsSystemProbe
{
    private const string RunRegPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string InternetSettingsRegPath = @"Software\Microsoft\Windows\CurrentVersion\Internet Settings";
    private const string AppRunKeyName = "NetGuard";

    // MARK: - Launch at Login (HKCU Run Registry)

    public static bool IsLaunchAtLoginEnabled()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegPath, writable: false);
            var val = key?.GetValue(AppRunKeyName) as string;
            return !string.IsNullOrWhiteSpace(val);
        }
        catch
        {
            return false;
        }
    }

    public static void SetLaunchAtLogin(bool enabled)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunRegPath, writable: true);
            if (key is null) return;
            if (enabled)
            {
                var exePath = Environment.ProcessPath;
                if (!string.IsNullOrWhiteSpace(exePath))
                    key.SetValue(AppRunKeyName, $"\"{exePath}\"");
            }
            else
            {
                key.DeleteValue(AppRunKeyName, throwOnMissingValue: false);
            }
        }
        catch { }
    }

    // MARK: - Local Proxy & TUN Detection

    public static LocalProxyState DetectLocalProxy()
    {
        bool httpEnabled = false;
        string httpHost = "127.0.0.1";
        int httpPort = 0;
        bool socksEnabled = false;
        int socksPort = 0;

        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(InternetSettingsRegPath, writable: false);
            if (key is not null)
            {
                var enableVal = key.GetValue("ProxyEnable");
                var enabled = enableVal is int i && i == 1;
                var serverRaw = (key.GetValue("ProxyServer") as string ?? "").Trim();

                if (enabled && !string.IsNullOrEmpty(serverRaw))
                {
                    if (serverRaw.Contains('='))
                    {
                        foreach (var part in serverRaw.Split(';', StringSplitOptions.RemoveEmptyEntries))
                        {
                            var kv = part.Split('=', 2);
                            if (kv.Length != 2) continue;
                            var scheme = kv[0].Trim().ToLowerInvariant();
                            var (h, p) = ParseHostPort(kv[1].Trim());
                            if (scheme is "http" or "https" && p > 0)
                            {
                                httpEnabled = true;
                                httpHost = h;
                                httpPort = p;
                            }
                            else if (scheme is "socks" or "socks5" && p > 0)
                            {
                                socksEnabled = true;
                                socksPort = p;
                            }
                        }
                    }
                    else
                    {
                        var (h, p) = ParseHostPort(serverRaw);
                        if (p > 0)
                        {
                            httpEnabled = true;
                            httpHost = h;
                            httpPort = p;
                        }
                    }
                }
            }
        }
        catch { }

        bool tunActive = false;
        string? tunInterface = null;

        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                var nameDesc = $"{nic.Name} {nic.Description}".ToLowerInvariant();
                var props = nic.GetIPProperties();
                var hasFakeIp = props.UnicastAddresses.Any(u =>
                    u.Address.AddressFamily == AddressFamily.InterNetwork &&
                    u.Address.ToString().StartsWith("198.18.", StringComparison.Ordinal));

                var looksLikeTun = nameDesc.Contains("wintun")
                    || nameDesc.Contains("mihomo")
                    || nameDesc.Contains("clash")
                    || nameDesc.Contains("meta")
                    || nameDesc.Contains("sing-box")
                    || nameDesc.Contains("wireguard")
                    || nameDesc.Contains("utun");

                if (hasFakeIp || (looksLikeTun && nic.NetworkInterfaceType != NetworkInterfaceType.Loopback))
                {
                    tunActive = true;
                    tunInterface = nic.Name;
                    if (hasFakeIp) break;
                }
            }
        }
        catch { }

        return new LocalProxyState(httpEnabled, httpHost, httpPort, socksEnabled, socksPort, tunActive, tunInterface);
    }

    private static (string Host, int Port) ParseHostPort(string raw)
    {
        var cleaned = raw.Replace("http://", "").Replace("https://", "").Replace("socks5://", "").Trim();
        var idx = cleaned.LastIndexOf(':');
        if (idx <= 0) return ("127.0.0.1", 0);
        var host = cleaned[..idx].Trim();
        int.TryParse(cleaned[(idx + 1)..].Trim(), out var port);
        return (string.IsNullOrEmpty(host) ? "127.0.0.1" : host, port);
    }

    // MARK: - System DNS Health Detection

    public static DNSHealthState DetectDnsHealth()
    {
        var servers = new List<string>();
        try
        {
            var nics = NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.OperationalStatus == OperationalStatus.Up &&
                            n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
                .OrderByDescending(n =>
                {
                    var nd = $"{n.Name} {n.Description}".ToLowerInvariant();
                    return nd.Contains("wintun") || nd.Contains("meta") || nd.Contains("clash") ? 1 : 0;
                });

            foreach (var nic in nics)
            {
                var props = nic.GetIPProperties();
                foreach (var dns in props.DnsAddresses)
                {
                    if (dns.AddressFamily != AddressFamily.InterNetwork) continue;
                    var ip = dns.ToString();
                    if (!string.IsNullOrEmpty(ip) && !servers.Contains(ip))
                        servers.Add(ip);
                }
                if (servers.Count > 0) break;
            }
        }
        catch { }

        var isFakeIp = servers.Any(s => s.StartsWith("198.18.", StringComparison.Ordinal) || s == "127.0.0.1" || s == "::1");
        var hasDomestic = servers.Any(s => RiskEngine.DomesticDnsServers.Contains(s));
        return new DNSHealthState(servers, isFakeIp, hasDomestic);
    }

    // MARK: - Managed .NET 8 Network Probes (Zero External Dependencies)

    private static HttpClient CreateProbeClient(string? proxyAddress, TimeSpan timeout, Action<double, double>? onDirectTiming = null)
    {
        var handler = new SocketsHttpHandler
        {
            PooledConnectionLifetime = TimeSpan.Zero,
            ConnectTimeout = TimeSpan.FromSeconds(7),
            AutomaticDecompression = DecompressionMethods.All
        };

        if (!string.IsNullOrWhiteSpace(proxyAddress))
        {
            handler.UseProxy = true;
            handler.Proxy = new WebProxy(proxyAddress);
        }
        else
        {
            handler.UseProxy = false;
            if (onDirectTiming is not null)
            {
                handler.ConnectCallback = async (ctx, ct) =>
                {
                    var sw = Stopwatch.StartNew();
                    var addresses = await Dns.GetHostAddressesAsync(ctx.DnsEndPoint.Host, ct);
                    var dnsSec = sw.Elapsed.TotalSeconds;
                    var socket = new Socket(SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
                    try
                    {
                        await socket.ConnectAsync(addresses, ctx.DnsEndPoint.Port, ct);
                        var connSec = sw.Elapsed.TotalSeconds;
                        onDirectTiming(dnsSec, connSec);
                        return new NetworkStream(socket, ownsSocket: true);
                    }
                    catch
                    {
                        socket.Dispose();
                        throw;
                    }
                };
            }
        }

        var client = new HttpClient(handler) { Timeout = timeout };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("NetGuard/2.0");
        return client;
    }

    public static async Task<TraceProbe> ProbeTraceAsync(string url, string? proxyAddress)
    {
        double dnsSec = 0, connSec = 0;
        var sw = Stopwatch.StartNew();
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(8), (d, c) =>
            {
                dnsSec = d;
                connSec = c;
            });
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead);
            var ttfbSec = sw.Elapsed.TotalSeconds;
            var body = await resp.Content.ReadAsStringAsync();
            var totalSec = sw.Elapsed.TotalSeconds;

            var kv = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var line in body.Split('\n'))
            {
                var idx = line.IndexOf('=');
                if (idx <= 0) continue;
                kv[line[..idx].Trim()] = line[(idx + 1)..].Trim();
            }

            if (!kv.TryGetValue("ip", out var ip) || string.IsNullOrWhiteSpace(ip))
            {
                return new TraceProbe(false, "", "", "", "", dnsSec, connSec, 0, ttfbSec, totalSec, "No IP parsed");
            }

            // Estimate TLS stage cleanly when behind proxy (where ConnectCallback sees proxy handshake)
            var tlsSec = connSec > 0 ? Math.Max(connSec, ttfbSec * 0.72) : ttfbSec * 0.70;
            if (dnsSec == 0 && !string.IsNullOrWhiteSpace(proxyAddress))
            {
                dnsSec = Math.Min(0.03, ttfbSec * 0.05);
                connSec = Math.Min(tlsSec * 0.4, ttfbSec * 0.25);
            }

            return new TraceProbe(
                true,
                ip,
                kv.GetValueOrDefault("loc", ""),
                kv.GetValueOrDefault("colo", ""),
                kv.GetValueOrDefault("http", $"http/{resp.Version}"),
                dnsSec,
                connSec,
                tlsSec,
                ttfbSec,
                totalSec,
                null
            );
        }
        catch (TaskCanceledException)
        {
            return new TraceProbe(false, "", "", "", "", 0, 0, 0, 0, sw.Elapsed.TotalSeconds, "Timeout (>8s)");
        }
        catch (Exception ex)
        {
            return new TraceProbe(false, "", "", "", "", 0, 0, 0, 0, sw.Elapsed.TotalSeconds, ex.Message);
        }
    }

    public static async Task<EndpointProbe> ProbeEndpointAsync(string url, string? proxyAddress)
    {
        var sw = Stopwatch.StartNew();
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(7));
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            using var resp = await client.SendAsync(req, HttpCompletionOption.ResponseHeadersRead);
            var ttfb = sw.Elapsed.TotalSeconds;
            var code = (int)resp.StatusCode;
            return new EndpointProbe(code > 0, code, ttfb * 0.7, ttfb, sw.Elapsed.TotalSeconds, code > 0 ? null : "No response");
        }
        catch (TaskCanceledException)
        {
            return new EndpointProbe(false, 0, 0, 0, sw.Elapsed.TotalSeconds, "Timeout");
        }
        catch (Exception ex)
        {
            return new EndpointProbe(false, 0, 0, 0, sw.Elapsed.TotalSeconds, ex.Message);
        }
    }

    public static async Task<OpenAIStatusProbe> ProbeOpenAIStatusAsync(string? proxyAddress)
    {
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(6));
            var body = await client.GetStringAsync("https://status.openai.com/api/v2/status.json");
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.TryGetProperty("status", out var st))
            {
                var indicator = st.TryGetProperty("indicator", out var i) ? i.GetString() ?? "unknown" : "unknown";
                var desc = st.TryGetProperty("description", out var d) ? d.GetString() ?? "Unknown" : "Unknown";
                return new OpenAIStatusProbe(true, indicator, desc);
            }
        }
        catch { }
        return new OpenAIStatusProbe(false, "unknown", "Unreachable");
    }

    public static async Task<IPIntelligence> ProbeIPIntelligenceAsync(string ip, string? proxyAddress)
    {
        // Primary: ip-api.com
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(6));
            var url = $"http://ip-api.com/json/{ip}?fields=status,countryCode,regionName,city,timezone,isp,org,as,asname,hosting,proxy,mobile";
            var body = await client.GetStringAsync(url);
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;
            if (root.TryGetProperty("status", out var st) && st.GetString() == "success")
            {
                var asField = root.TryGetProperty("as", out var ap) ? ap.GetString() ?? "" : "";
                var parts = asField.Split(' ', 2, StringSplitOptions.RemoveEmptyEntries);
                var asn = parts.Length > 0 ? parts[0] : "";
                var asOrg = parts.Length > 1 ? parts[1] : (root.TryGetProperty("org", out var op) ? op.GetString() ?? "" : "");
                var isp = root.TryGetProperty("isp", out var ipP) ? ipP.GetString() ?? "" : "";
                var city = root.TryGetProperty("city", out var cp) ? cp.GetString() ?? "" : "";
                var region = root.TryGetProperty("regionName", out var rp) ? rp.GetString() ?? "" : "";
                var cc = root.TryGetProperty("countryCode", out var ccp) ? ccp.GetString() ?? "" : "";
                var tz = root.TryGetProperty("timezone", out var tzp) ? tzp.GetString() ?? "" : "";
                var isHosting = root.TryGetProperty("hosting", out var hp) && hp.ValueKind == JsonValueKind.True;
                var isProxy = root.TryGetProperty("proxy", out var pp) && pp.ValueKind == JsonValueKind.True;
                var isMobile = root.TryGetProperty("mobile", out var mp) && mp.ValueKind == JsonValueKind.True;
                var combined = $"{asField} {isp} {(root.TryGetProperty("org", out var o2) ? o2.GetString() : "")}";
                var cat = RiskEngine.ClassifyIPCategory(isHosting, isProxy, isMobile, combined);
                return new IPIntelligence(true, ip, asn, asOrg, isp, city, region, cc, tz, isHosting, isProxy, isMobile, cat);
            }
        }
        catch { }

        // Fallback: ipinfo.io
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(6));
            var body = await client.GetStringAsync($"https://ipinfo.io/{ip}/json");
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;
            var orgField = root.TryGetProperty("org", out var op) ? op.GetString() ?? "" : "";
            var parts = orgField.Split(' ', 2, StringSplitOptions.RemoveEmptyEntries);
            var asn = parts.Length > 0 ? parts[0] : "";
            var asOrg = parts.Length > 1 ? parts[1] : orgField;
            var city = root.TryGetProperty("city", out var cp) ? cp.GetString() ?? "" : "";
            var region = root.TryGetProperty("region", out var rp) ? rp.GetString() ?? "" : "";
            var cc = root.TryGetProperty("country", out var ccp) ? ccp.GetString() ?? "" : "";
            var tz = root.TryGetProperty("timezone", out var tzp) ? tzp.GetString() ?? "" : "";
            var cat = RiskEngine.ClassifyIPCategory(false, false, false, orgField);
            return new IPIntelligence(
                !string.IsNullOrEmpty(orgField), ip, asn, asOrg, asOrg, city, region, cc, tz,
                cat == IPNetworkCategory.Hosting, cat == IPNetworkCategory.Proxy, false,
                string.IsNullOrEmpty(orgField) ? IPNetworkCategory.Unknown : cat
            );
        }
        catch { }

        return IPIntelligence.Empty;
    }

    public static async Task<UpdateCheckResult> CheckForUpdatesAsync(string currentVersion, string? proxyAddress, ResolvedLanguage lang)
    {
        try
        {
            using var client = CreateProbeClient(proxyAddress, TimeSpan.FromSeconds(8));
            client.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
            var body = await client.GetStringAsync("https://api.github.com/repos/ownvicgyq-byte/NetGuard/releases/latest");
            using var doc = JsonDocument.Parse(body);
            var root = doc.RootElement;
            var tagName = root.TryGetProperty("tag_name", out var tp) ? tp.GetString() ?? "" : "";
            var htmlUrl = root.TryGetProperty("html_url", out var up) ? up.GetString() ?? "https://github.com/ownvicgyq-byte/NetGuard/releases/latest" : "https://github.com/ownvicgyq-byte/NetGuard/releases/latest";

            if (string.IsNullOrEmpty(tagName))
                return new UpdateCheckResult(UpdateCheckStatus.Failed, currentVersion, ErrorMessage: lang == ResolvedLanguage.Zh ? "返回格式异常" : "Invalid release response");

            if (RiskEngine.IsNewerVersion(tagName, currentVersion))
                return new UpdateCheckResult(UpdateCheckStatus.UpdateAvailable, currentVersion, tagName, htmlUrl);

            return new UpdateCheckResult(UpdateCheckStatus.UpToDate, currentVersion, tagName, htmlUrl);
        }
        catch
        {
            return new UpdateCheckResult(
                UpdateCheckStatus.Failed,
                currentVersion,
                ErrorMessage: lang == ResolvedLanguage.Zh ? "无法连接 GitHub Releases，请检查网络" : "Failed to reach GitHub Releases"
            );
        }
    }

    // MARK: - Safe Quit ChatGPT / Codex (STRICTLY MANUAL — NEVER CALLED BY ALERTS)

    public static List<Process> FindCodexProcesses()
    {
        var myPid = Environment.ProcessId;
        var found = new List<Process>();
        try
        {
            foreach (var p in Process.GetProcesses())
            {
                if (p.Id == myPid) continue;
                try
                {
                    var name = p.ProcessName;
                    bool match = name.Equals("ChatGPT", StringComparison.OrdinalIgnoreCase)
                        || name.Equals("Codex", StringComparison.OrdinalIgnoreCase)
                        || name.StartsWith("OpenAI.ChatGPT", StringComparison.OrdinalIgnoreCase);
                    if (!match)
                    {
                        string? path = null;
                        try { path = p.MainModule?.FileName; } catch { }
                        if (!string.IsNullOrEmpty(path) &&
                            (path.Contains("OpenAI.ChatGPT", StringComparison.OrdinalIgnoreCase) ||
                             path.Contains(@"\.codex\computer-use", StringComparison.OrdinalIgnoreCase)))
                        {
                            match = true;
                        }
                    }
                    if (match) found.Add(p);
                    else p.Dispose();
                }
                catch
                {
                    p.Dispose();
                }
            }
        }
        catch { }
        return found;
    }

    public static int CountCodexProcesses()
    {
        var list = FindCodexProcesses();
        var count = list.Count;
        foreach (var p in list) p.Dispose();
        return count;
    }

    public static void CleanupStaleCodexLocks()
    {
        var dirs = new[]
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Codex"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OpenAI", "ChatGPT")
        };
        foreach (var dir in dirs)
        {
            if (!Directory.Exists(dir)) continue;
            foreach (var name in new[] { "SingletonLock", "SingletonCookie", "SingletonSocket" })
            {
                try
                {
                    var path = Path.Combine(dir, name);
                    if (File.Exists(path)) File.Delete(path);
                }
                catch { }
            }
        }
    }

    // MARK: - Windows Fallback Traffic Sampler (Active TCP PIDs + NIC Totals, Zero Admin Required)

    [StructLayout(LayoutKind.Sequential)]
    private struct MIB_TCPROW_OWNER_PID
    {
        public uint State;
        public uint LocalAddr;
        public uint LocalPort;
        public uint RemoteAddr;
        public uint RemotePort;
        public uint OwningPid;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IO_COUNTERS
    {
        public ulong ReadOperationCount;
        public ulong WriteOperationCount;
        public ulong OtherOperationCount;
        public ulong ReadTransferCount;
        public ulong WriteTransferCount;
        public ulong OtherTransferCount;
    }

    [DllImport("iphlpapi.dll", SetLastError = true)]
    private static extern uint GetExtendedTcpTable(
        IntPtr pTcpTable,
        ref int pdwSize,
        bool bOrder,
        int ulAf,
        int tableClass,
        uint reserved);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetProcessIoCounters(IntPtr hProcess, out IO_COUNTERS ioCounters);

    private static long _prevNicIn;
    private static long _prevNicOut;
    private static bool _hasNicBaseline;

    public static void ResetNicBaseline()
    {
        _prevNicIn = 0;
        _prevNicOut = 0;
        _hasNicBaseline = false;
    }

    public static (List<FallbackProcessSample> Processes, long NicDeltaDown, long NicDeltaUp) SampleWindowsFallbackTraffic()
    {
        // 1. System-wide NIC delta (accurate total throughput on Windows)
        long totalIn = 0, totalOut = 0;
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up) continue;
                if (nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                var nd = $"{nic.Name} {nic.Description}".ToLowerInvariant();
                if (nd.Contains("wintun") || nd.Contains("meta") || nd.Contains("clash")) continue;
                var stats = nic.GetIPv4Statistics();
                totalIn += stats.BytesReceived;
                totalOut += stats.BytesSent;
            }
        }
        catch { }

        long nicDeltaDown = 0, nicDeltaUp = 0;
        if (_hasNicBaseline)
        {
            nicDeltaDown = Math.Max(0, totalIn - _prevNicIn);
            nicDeltaUp = Math.Max(0, totalOut - _prevNicOut);
        }
        _prevNicIn = totalIn;
        _prevNicOut = totalOut;
        _hasNicBaseline = true;

        // 2. Active outbound TCP connections grouped by PID via iphlpapi.dll
        var pidConnCounts = new Dictionary<int, int>();
        try
        {
            const int AF_INET = 2;
            const int TCP_TABLE_OWNER_PID_ALL = 5;
            int buffSize = 0;
            _ = GetExtendedTcpTable(IntPtr.Zero, ref buffSize, false, AF_INET, TCP_TABLE_OWNER_PID_ALL, 0);
            if (buffSize > 0)
            {
                var buffer = Marshal.AllocHGlobal(buffSize);
                try
                {
                    if (GetExtendedTcpTable(buffer, ref buffSize, false, AF_INET, TCP_TABLE_OWNER_PID_ALL, 0) == 0)
                    {
                        var rowCount = Marshal.ReadInt32(buffer);
                        var rowPtr = IntPtr.Add(buffer, 4);
                        var rowSize = Marshal.SizeOf<MIB_TCPROW_OWNER_PID>();
                        for (int i = 0; i < rowCount; i++)
                        {
                            var row = Marshal.PtrToStructure<MIB_TCPROW_OWNER_PID>(rowPtr);
                            rowPtr = IntPtr.Add(rowPtr, rowSize);
                            // State 5 = ESTABLISHED, ignore 0.0.0.0 and 127.0.0.1 remote
                            if (row.State == 5 && row.RemoteAddr != 0 && (row.RemoteAddr & 0xFF) != 127)
                            {
                                var pid = (int)row.OwningPid;
                                if (pid > 4)
                                {
                                    pidConnCounts[pid] = pidConnCounts.GetValueOrDefault(pid) + 1;
                                }
                            }
                        }
                    }
                }
                finally
                {
                    Marshal.FreeHGlobal(buffer);
                }
            }
        }
        catch { }

        var samples = new List<FallbackProcessSample>();
        foreach (var (pid, connCount) in pidConnCounts)
        {
            try
            {
                using var proc = Process.GetProcessById(pid);
                long ioRead = 0, ioWrite = 0;
                try
                {
                    if (GetProcessIoCounters(proc.Handle, out var counters))
                    {
                        ioRead = (long)Math.Min(counters.ReadTransferCount, (ulong)long.MaxValue);
                        ioWrite = (long)Math.Min(counters.WriteTransferCount, (ulong)long.MaxValue);
                    }
                }
                catch { }
                samples.Add(new FallbackProcessSample($"{proc.ProcessName}.{pid}", $"{proc.ProcessName}.exe", ioRead, ioWrite, connCount));
            }
            catch { }
        }

        return (samples, nicDeltaDown, nicDeltaUp);
    }
}
