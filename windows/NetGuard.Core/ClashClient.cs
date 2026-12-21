using System.Net.Http.Headers;
using System.Text.Json;

namespace NetGuard.Core;

public static class ClashClient
{
    private static readonly HttpClient LocalHttp = new(new SocketsHttpHandler
    {
        UseProxy = false,
        ConnectTimeout = TimeSpan.FromSeconds(2)
    })
    {
        Timeout = TimeSpan.FromSeconds(3)
    };

    private static readonly string[] DefaultCandidateEndpoints =
    {
        "http://127.0.0.1:9097",
        "http://127.0.0.1:9090",
        "http://127.0.0.1:9099",
        "http://127.0.0.1:20123",
        "http://127.0.0.1:16990"
    };

    public static async Task<(int StatusCode, string Body)> RequestAsync(string endpoint, string path, string secret)
    {
        var trimmed = endpoint.Trim();
        if (string.IsNullOrEmpty(trimmed)) return (0, "");

        var baseUrl = trimmed.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                      trimmed.StartsWith("https://", StringComparison.OrdinalIgnoreCase)
            ? trimmed.TrimEnd('/')
            : "http://" + trimmed.TrimEnd('/');

        try
        {
            using var req = new HttpRequestMessage(HttpMethod.Get, $"{baseUrl}{path}");
            if (!string.IsNullOrEmpty(secret))
            {
                req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", secret);
            }
            using var resp = await LocalHttp.SendAsync(req);
            var body = await resp.Content.ReadAsStringAsync();
            return ((int)resp.StatusCode, body);
        }
        catch
        {
            return (0, "");
        }
    }

    public static async Task<(string? Endpoint, string Status)> AutoDetectAsync(string currentSecret)
    {
        foreach (var ep in DefaultCandidateEndpoints)
        {
            var (status, _) = await RequestAsync(ep, "/version", currentSecret);
            if (status == 200) return (ep, "ok");
            if (status == 401) return (ep, "auth");
        }
        return (null, "none");
    }

    public static (string Group, string Node, string NodeType) ResolveActiveNode(
        IReadOnlyDictionary<string, (string Type, string? Now)> proxies,
        string mode)
    {
        (string, string) Follow(string start)
        {
            var current = start;
            var visited = new HashSet<string>(StringComparer.Ordinal);
            var lastType = "";
            for (int step = 0; step < 8; step++)
            {
                if (!visited.Add(current) || !proxies.TryGetValue(current, out var entry))
                    break;
                if (!string.IsNullOrEmpty(entry.Type)) lastType = entry.Type;
                if (!string.IsNullOrEmpty(entry.Now) && entry.Now != current)
                    current = entry.Now;
                else
                    break;
            }
            return (current, lastType);
        }

        if (string.Equals(mode, "direct", StringComparison.OrdinalIgnoreCase))
            return ("DIRECT", "DIRECT", "Direct");

        if (string.Equals(mode, "global", StringComparison.OrdinalIgnoreCase) && proxies.ContainsKey("GLOBAL"))
        {
            var (leaf, kind) = Follow("GLOBAL");
            return ("GLOBAL", leaf, kind);
        }

        var priorityTokens = new[] { "openai", "chatgpt", "ai", "proxy", "节点选择", "代理", "选择节点", "select", "manual", "auto" };
        var selectableTypes = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "Selector", "URLTest", "Fallback", "LoadBalance"
        };

        var candidates = proxies
            .Where(kv => kv.Key != "GLOBAL" && selectableTypes.Contains(kv.Value.Type) && !string.IsNullOrEmpty(kv.Value.Now))
            .Select(kv => (Name: kv.Key, kv.Value.Type))
            .ToList();

        foreach (var token in priorityTokens)
        {
            var hit = candidates.FirstOrDefault(c => c.Name.Contains(token, StringComparison.OrdinalIgnoreCase));
            if (!string.IsNullOrEmpty(hit.Name))
            {
                var (leaf, kind) = Follow(hit.Name);
                return (hit.Name, leaf, kind);
            }
        }

        var first = candidates.FirstOrDefault(c => string.Equals(c.Type, "Selector", StringComparison.OrdinalIgnoreCase));
        if (string.IsNullOrEmpty(first.Name)) first = candidates.FirstOrDefault();
        if (!string.IsNullOrEmpty(first.Name))
        {
            var (leaf, kind) = Follow(first.Name);
            return (first.Name, leaf, kind);
        }

        return ("", "", "");
    }

    public static async Task<ClashProxyInfo> ProbeAsync(string endpoint, string secret, ResolvedLanguage lang)
    {
        var label = endpoint.Replace("http://", "").Replace("https://", "").TrimEnd('/');
        var (cfgStatus, cfgBody) = await RequestAsync(endpoint, "/configs", secret);
        if (cfgStatus == 401)
        {
            return new ClashProxyInfo(
                false, label, "", "", "", "", null, "",
                lang == ResolvedLanguage.Zh ? "认证失败 (需填写 Secret)" : "Unauthorized (Secret required)"
            );
        }
        if (cfgStatus != 200 || string.IsNullOrWhiteSpace(cfgBody))
        {
            return new ClashProxyInfo(
                false, label, "", "", "", "", null, "",
                lang == ResolvedLanguage.Zh ? "控制器未响应" : "Controller unreachable"
            );
        }

        string mode = "rule";
        bool? tunEnabled = null;
        string enhancedMode = "";

        try
        {
            using var doc = JsonDocument.Parse(cfgBody);
            var root = doc.RootElement;
            if (root.TryGetProperty("mode", out var mProp) && mProp.ValueKind == JsonValueKind.String)
                mode = mProp.GetString() ?? "rule";
            if (root.TryGetProperty("tun", out var tunProp) && tunProp.ValueKind == JsonValueKind.Object &&
                tunProp.TryGetProperty("enable", out var enProp) && (enProp.ValueKind == JsonValueKind.True || enProp.ValueKind == JsonValueKind.False))
                tunEnabled = enProp.GetBoolean();
            if (root.TryGetProperty("enhanced-mode", out var emProp) && emProp.ValueKind == JsonValueKind.String)
                enhancedMode = emProp.GetString() ?? "";
        }
        catch { }

        string group = "", node = "", nodeType = "";
        var (pxStatus, pxBody) = await RequestAsync(endpoint, "/proxies", secret);
        if (pxStatus == 200 && !string.IsNullOrWhiteSpace(pxBody))
        {
            try
            {
                using var doc = JsonDocument.Parse(pxBody);
                if (doc.RootElement.TryGetProperty("proxies", out var pxObj) && pxObj.ValueKind == JsonValueKind.Object)
                {
                    var map = new Dictionary<string, (string Type, string? Now)>(StringComparer.Ordinal);
                    foreach (var prop in pxObj.EnumerateObject())
                    {
                        if (prop.Value.ValueKind != JsonValueKind.Object) continue;
                        var t = prop.Value.TryGetProperty("type", out var tp) ? tp.GetString() ?? "" : "";
                        var n = prop.Value.TryGetProperty("now", out var np) ? np.GetString() : null;
                        map[prop.Name] = (t, n);
                    }
                    (group, node, nodeType) = ResolveActiveNode(map, mode);
                }
            }
            catch { }
        }

        return new ClashProxyInfo(true, label, mode, group, node, nodeType, tunEnabled, enhancedMode, null);
    }
}
