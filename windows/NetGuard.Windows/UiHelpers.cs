using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using NetGuard.Core;

namespace NetGuard.Windows;

public static class UiHelpers
{
    public static readonly FontFamily UiFont = new("Segoe UI, Microsoft YaHei UI");
    public static readonly FontFamily MonoFont = new("Cascadia Mono, Consolas, Microsoft YaHei UI");

    public static SolidColorBrush BrushFromHex(string hex, byte alpha = 255)
    {
        var c = (Color)ColorConverter.ConvertFromString(hex);
        c.A = alpha;
        var b = new SolidColorBrush(c);
        b.Freeze();
        return b;
    }

    public static SolidColorBrush WhiteAlpha(double opacity)
    {
        var b = new SolidColorBrush(Color.FromArgb((byte)Math.Clamp(opacity * 255, 0, 255), 255, 255, 255));
        b.Freeze();
        return b;
    }

    public static SolidColorBrush DarkAlpha(byte r, byte g, byte b, double opacity = 1.0)
    {
        var br = new SolidColorBrush(Color.FromArgb((byte)Math.Clamp(opacity * 255, 0, 255), r, g, b));
        br.Freeze();
        return br;
    }

    public static Border CreatePill(string text, string hexColor, double fontSize = 9.5)
    {
        return new Border
        {
            Background = BrushFromHex(hexColor, 32),
            CornerRadius = new CornerRadius(5),
            Padding = new Thickness(6.5, 2, 6.5, 2),
            Child = new TextBlock
            {
                Text = text,
                Foreground = BrushFromHex(hexColor),
                FontSize = fontSize,
                FontWeight = FontWeights.SemiBold,
                FontFamily = MonoFont
            }
        };
    }

    public static Border CreateCard(UIElement child, double radius = 12, Thickness? padding = null, double bgAlpha = 0.038)
    {
        return new Border
        {
            Background = WhiteAlpha(bgAlpha),
            BorderBrush = WhiteAlpha(0.085),
            BorderThickness = new Thickness(0.8),
            CornerRadius = new CornerRadius(radius),
            Padding = padding ?? new Thickness(14),
            Child = child
        };
    }

    public static Border HairlineH(double marginY = 0) => new()
    {
        Height = 0.8,
        Background = WhiteAlpha(0.085),
        Margin = new Thickness(0, marginY, 0, marginY)
    };

    public static Border HairlineV() => new()
    {
        Width = 0.8,
        Background = WhiteAlpha(0.085)
    };

    public static Brush GlassRimBrush() => new LinearGradientBrush(
        Color.FromArgb(52, 255, 255, 255),
        Color.FromArgb(14, 255, 255, 255),
        90);

    public static Button CreateActionButton(
        string text,
        Action onClick,
        string? accentHex = null,
        bool solid = false,
        double fontSize = 11,
        Thickness? padding = null,
        bool isEnabled = true)
    {
        var fg = solid
            ? Brushes.White
            : (accentHex is not null ? BrushFromHex(accentHex) : WhiteAlpha(0.9));
        var bg = solid
            ? BrushFromHex(accentHex ?? "#2563EB", 225)
            : (accentHex is not null ? BrushFromHex(accentHex, 42) : WhiteAlpha(0.11));
        var border = accentHex is not null ? BrushFromHex(accentHex, 105) : WhiteAlpha(0.16);

        var btn = new Button
        {
            Content = text,
            Foreground = fg,
            Background = bg,
            BorderBrush = border,
            BorderThickness = new Thickness(0.8),
            FontSize = fontSize,
            FontWeight = FontWeights.SemiBold,
            FontFamily = UiFont,
            Padding = padding ?? new Thickness(10, 5, 10, 5),
            Cursor = System.Windows.Input.Cursors.Hand,
            IsEnabled = isEnabled
        };

        var template = new ControlTemplate(typeof(Button));
        var bdFactory = new FrameworkElementFactory(typeof(Border));
        bdFactory.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Button.BackgroundProperty));
        bdFactory.SetValue(Border.BorderBrushProperty, new TemplateBindingExtension(Button.BorderBrushProperty));
        bdFactory.SetValue(Border.BorderThicknessProperty, new TemplateBindingExtension(Button.BorderThicknessProperty));
        bdFactory.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
        bdFactory.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Button.PaddingProperty));

        var cpFactory = new FrameworkElementFactory(typeof(ContentPresenter));
        cpFactory.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        cpFactory.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
        bdFactory.AppendChild(cpFactory);
        template.VisualTree = bdFactory;
        btn.Template = template;

        btn.Click += (_, _) => onClick();
        return btn;
    }

    public static Canvas CreateSparkline(IReadOnlyList<LatencySample> samples, string accentHex, double width, double height)
    {
        var canvas = new Canvas
        {
            Width = width,
            Height = height,
            ClipToBounds = true,
            Background = Brushes.Transparent
        };
        if (samples.Count < 2) return canvas;

        var maxVal = Math.Max(samples.Where(s => s.Ok).Select(s => s.TtfbMs).DefaultIfEmpty(1000).Max(), 1200.0);
        var stepX = width / Math.Max(samples.Count - 1, 1);

        var linePts = new PointCollection();
        var fillPts = new PointCollection { new Point(0, height) };

        for (int i = 0; i < samples.Count; i++)
        {
            var s = samples[i];
            var x = i * stepX;
            var norm = s.Ok ? Math.Min(1.0, s.TtfbMs / maxVal) : 1.0;
            var y = height - norm * (height - 6) - 3;
            var pt = new Point(x, y);
            linePts.Add(pt);
            fillPts.Add(pt);
        }
        fillPts.Add(new Point(width, height));

        var accent = (Color)ColorConverter.ConvertFromString(accentHex);
        var grad = new LinearGradientBrush(
            Color.FromArgb(85, accent.R, accent.G, accent.B),
            Color.FromArgb(6, accent.R, accent.G, accent.B),
            90);

        canvas.Children.Add(new Polygon { Points = fillPts, Fill = grad });
        canvas.Children.Add(new Polyline
        {
            Points = linePts,
            Stroke = BrushFromHex(accentHex),
            StrokeThickness = 1.8,
            StrokeLineJoin = PenLineJoin.Round
        });
        return canvas;
    }

    public static UIElement CreateStatusDot(string hexColor, double size = 10)
    {
        var grid = new Grid { Width = size + 6, Height = size + 6 };
        grid.Children.Add(new Ellipse
        {
            Width = size + 6,
            Height = size + 6,
            Fill = BrushFromHex(hexColor, 65)
        });
        grid.Children.Add(new Ellipse
        {
            Width = size,
            Height = size,
            Fill = BrushFromHex(hexColor),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        });
        return grid;
    }

    public static TextBlock Txt(string text, double size = 12, FontWeight? weight = null, Brush? fg = null, bool mono = false)
    {
        return new TextBlock
        {
            Text = text,
            FontSize = size,
            FontWeight = weight ?? FontWeights.Normal,
            Foreground = fg ?? Brushes.White,
            FontFamily = mono ? MonoFont : UiFont,
            TextTrimming = TextTrimming.CharacterEllipsis
        };
    }
}
