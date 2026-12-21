using System.Runtime.InteropServices;
using NetGuard.Core;
using Drawing = System.Drawing;
using Drawing2D = System.Drawing.Drawing2D;

namespace NetGuard.Windows;

public static class IconGenerator
{
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool DestroyIcon(IntPtr hIcon);

    public static Drawing.Icon CreateTrayStatusIcon(RiskLevel? level)
    {
        using var bmp = new Drawing.Bitmap(32, 32);
        using var g = Drawing.Graphics.FromImage(bmp);
        g.SmoothingMode = Drawing2D.SmoothingMode.AntiAlias;
        g.Clear(Drawing.Color.Transparent);

        // Dark rounded shield badge
        using var bgBrush = new Drawing.SolidBrush(Drawing.Color.FromArgb(245, 16, 28, 38));
        g.FillEllipse(bgBrush, 1, 1, 30, 30);

        var accent = level switch
        {
            RiskLevel.Safe => Drawing.Color.FromArgb(255, 46, 209, 115),
            RiskLevel.Caution => Drawing.Color.FromArgb(255, 250, 184, 46),
            RiskLevel.Danger => Drawing.Color.FromArgb(255, 245, 71, 82),
            _ => Drawing.Color.FromArgb(255, 140, 155, 175)
        };

        using var ringPen = new Drawing.Pen(Drawing.Color.FromArgb(210, accent), 2.5f);
        g.DrawEllipse(ringPen, 3, 3, 26, 26);

        using var glowBrush = new Drawing.SolidBrush(Drawing.Color.FromArgb(85, accent));
        g.FillEllipse(glowBrush, 7, 7, 18, 18);

        using var coreBrush = new Drawing.SolidBrush(accent);
        g.FillEllipse(coreBrush, 10, 10, 12, 12);

        var hIcon = bmp.GetHicon();
        try
        {
            using var temp = Drawing.Icon.FromHandle(hIcon);
            return (Drawing.Icon)temp.Clone();
        }
        finally
        {
            DestroyIcon(hIcon);
        }
    }
}
