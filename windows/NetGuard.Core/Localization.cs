using System.Globalization;

namespace NetGuard.Core;

public enum ResolvedLanguage
{
    Zh,
    En
}

public enum AppLanguage
{
    System,
    ZhHans,
    En
}

public static class LanguageExtensions
{
    public static ResolvedLanguage Resolve(this AppLanguage language)
    {
        return language switch
        {
            AppLanguage.ZhHans => ResolvedLanguage.Zh,
            AppLanguage.En => ResolvedLanguage.En,
            _ => CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase)
                ? ResolvedLanguage.Zh
                : ResolvedLanguage.En
        };
    }

    public static string PickerTitle(this AppLanguage language, ResolvedLanguage current)
    {
        return language switch
        {
            AppLanguage.System => current == ResolvedLanguage.Zh ? "跟随系统" : "System",
            AppLanguage.ZhHans => "简体中文",
            AppLanguage.En => "English",
            _ => "System"
        };
    }
}

public readonly struct L10n
{
    public ResolvedLanguage Lang { get; }
    public bool IsZh => Lang == ResolvedLanguage.Zh;

    public L10n(ResolvedLanguage lang)
    {
        Lang = lang;
    }

    public string T(string zh, string en) => Lang == ResolvedLanguage.Zh ? zh : en;
}
