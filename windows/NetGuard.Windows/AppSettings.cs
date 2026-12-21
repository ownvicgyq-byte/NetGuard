using System.IO;
using System.Text.Json;
using NetGuard.Core;

namespace NetGuard.Windows;

public sealed class AppSettings
{
    public AppLanguage Language { get; set; } = AppLanguage.System;
    public int RefreshInterval { get; set; } = 300;
    public bool StealthMode { get; set; } = true;
    public string BaselineIP { get; set; } = "";
    public string BaselineLoc { get; set; } = "";
    public bool EnableSystemNotifications { get; set; } = true;
    public bool AlertSoundOnDanger { get; set; } = true;
    public double HudOpacity { get; set; } = 0.95;
    public bool HudAlwaysOnTop { get; set; } = true;
    public bool HudVisible { get; set; } = true;
    public bool HudExpanded { get; set; } = true;
    public double? HudLeft { get; set; }
    public double? HudTop { get; set; }
    public bool ClashEnabled { get; set; } = false;
    public string ClashEndpoint { get; set; } = "http://127.0.0.1:9097";
    public string ClashSecret { get; set; } = "";
    public bool TrafficMonitoringEnabled { get; set; } = true;
    public bool ShowHudTrafficStrip { get; set; } = true;
    public int TrafficAlertThresholdMB { get; set; } = 100;

    private static string SettingsPath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "NetGuard", "settings.json");

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(SettingsPath))
            {
                var json = File.ReadAllText(SettingsPath);
                var parsed = JsonSerializer.Deserialize<AppSettings>(json);
                if (parsed is not null)
                {
                    parsed.HudOpacity = Math.Clamp(parsed.HudOpacity, 0.5, 1.0);
                    return parsed;
                }
            }
        }
        catch { }
        return new AppSettings();
    }

    public void Save()
    {
        try
        {
            var dir = Path.GetDirectoryName(SettingsPath);
            if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
            var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(SettingsPath, json);
        }
        catch { }
    }
}
