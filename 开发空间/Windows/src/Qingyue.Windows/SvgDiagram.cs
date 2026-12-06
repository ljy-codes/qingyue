using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace Qingyue.Windows;

public sealed record SvgDiagramResult(UIElement Visual, Canvas Canvas, double Width, double Height, string Alt);

public static class SvgDiagram
{
    private static readonly Regex SvgRegex = new(@"<svg\b[^>]*>.*?</svg>", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    private static readonly Regex ElementRegex = new(@"<(rect|line|circle|ellipse|polygon|polyline|path|text)\b([^>]*?)(/>|>(.*?)</\1>)", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    private static readonly Regex TitleRegex = new(@"<title\b[^>]*>(.*?)</title>", RegexOptions.IgnoreCase | RegexOptions.Singleline);
    private static readonly Regex NumRegex = new(@"-?\d+(?:\.\d+)?", RegexOptions.Compiled);

    public static bool TryParse(string text, out SvgDiagramResult result)
    {
        result = default!;
        if (string.IsNullOrWhiteSpace(text) || !text.Contains("<svg", StringComparison.OrdinalIgnoreCase)) return false;
        var m = SvgRegex.Match(text);
        if (!m.Success) return false;
        int openEnd = m.Value.IndexOf('>');
        if (openEnd < 0) return false;
        string openTag = m.Value[..openEnd];
        double w = Num(Attr(openTag, "width")) ?? 0, h = Num(Attr(openTag, "height")) ?? 0;
        var vb = Attr(openTag, "viewbox") ?? Attr(openTag, "viewBox");
        double vx = 0, vy = 0, vw = w, vh = h;
        if (vb is not null)
        {
            var n = Numbers(vb);
            if (n.Count >= 4) { vx = n[0]; vy = n[1]; vw = n[2]; vh = n[3]; }
        }
        if (vw <= 0) vw = 640;
        if (vh <= 0) vh = 180;
        if (w <= 0) w = vw;
        if (h <= 0) h = vh;
        string alt = m.Value;
        var tm = TitleRegex.Match(m.Value);
        if (tm.Success) alt = tm.Groups[1].Value.Trim();
        else alt = "图形";

        var canvas = new Canvas { Width = w, Height = h, Background = Brushes.Transparent };
        double sx = w / vw, sy = h / vh;
        string body = Regex.Replace(m.Value, @"<defs\b.*?</defs>", "", RegexOptions.IgnoreCase | RegexOptions.Singleline);
        foreach (Match e in ElementRegex.Matches(body))
        {
            string tag = e.Groups[1].Value.ToLowerInvariant();
            string attrs = e.Groups[2].Value;
            string inner = e.Groups[4].Success ? e.Groups[4].Value : "";
            switch (tag)
            {
                case "rect": AddRect(canvas, attrs, vx, vy, sx, sy); break;
                case "text": AddText(canvas, attrs, inner, vx, vy, sx, sy); break;
                case "line": AddLine(canvas, attrs, vx, vy, sx, sy); break;
                case "circle": case "ellipse": AddEllipse(canvas, attrs, vx, vy, sx, sy); break;
                case "path": AddPath(canvas, attrs, vx, vy, sx, sy); break;
                case "polygon": case "polyline": AddPoly(canvas, attrs, vx, vy, sx, sy, tag == "polygon"); break;
            }
        }
        canvas.Measure(new Size(w, h));
        canvas.Arrange(new Rect(0, 0, w, h));
        canvas.UpdateLayout();
        const double scale = 2;
        var bitmap = new RenderTargetBitmap((int)Math.Ceiling(w * scale), (int)Math.Ceiling(h * scale),
            96 * scale, 96 * scale, PixelFormats.Pbgra32);
        bitmap.Render(canvas);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var ms = new MemoryStream();
        encoder.Save(ms);
        ms.Position = 0;
        var source = new BitmapImage();
        source.BeginInit();
        source.CacheOption = BitmapCacheOption.OnLoad;
        source.StreamSource = ms;
        source.EndInit();
        source.Freeze();
        var image = new Image { Source = source, Width = w, Height = h, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(image, alt);
        result = new SvgDiagramResult(image, canvas, w, h, alt);
        return true;
    }

    private static void AddRect(Canvas c, string a, double vx, double vy, double sx, double sy)
    {
        double x = Num(Attr(a, "x")) ?? 0, y = Num(Attr(a, "y")) ?? 0, w = Num(Attr(a, "width")) ?? 0, h = Num(Attr(a, "height")) ?? 0;
        var r = new Rectangle { Width = Math.Max(0, w * sx), Height = Math.Max(0, h * sy), RadiusX = (Num(Attr(a, "rx")) ?? 0) * sx, RadiusY = (Num(Attr(a, "ry")) ?? 0) * sy };
        ApplyFill(r, a, "#FFFFFF"); ApplyStroke(r, a, null);
        Canvas.SetLeft(r, (x - vx) * sx); Canvas.SetTop(r, (y - vy) * sy); c.Children.Add(r);
    }

    private static void AddText(Canvas c, string a, string inner, double vx, double vy, double sx, double sy)
    {
        double x = Num(Attr(a, "x")) ?? 0, y = Num(Attr(a, "y")) ?? 0;
        double fs = (Num(Attr(a, "font-size")) ?? 15) * sy;
        var tb = new TextBlock { Text = System.Net.WebUtility.HtmlDecode(inner.Trim()), FontSize = fs, Foreground = Brush(ColorOf(a, "fill", "#1E293B")) };
        tb.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        double left = (x - vx) * sx;
        string anchor = (Attr(a, "text-anchor") ?? "start").ToLowerInvariant();
        if (anchor == "middle") left -= tb.DesiredSize.Width / 2;
        else if (anchor == "end") left -= tb.DesiredSize.Width;
        Canvas.SetLeft(tb, left);
        Canvas.SetTop(tb, (y - vy) * sy - fs * 0.86);
        c.Children.Add(tb);
    }

    private static void AddLine(Canvas c, string a, double vx, double vy, double sx, double sy)
    {
        var ln = new Line
        {
            X1 = ((Num(Attr(a, "x1")) ?? 0) - vx) * sx, Y1 = ((Num(Attr(a, "y1")) ?? 0) - vy) * sy,
            X2 = ((Num(Attr(a, "x2")) ?? 0) - vx) * sx, Y2 = ((Num(Attr(a, "y2")) ?? 0) - vy) * sy,
            StrokeThickness = (Num(Attr(a, "stroke-width")) ?? 2) * Math.Max(sx, sy)
        };
        ln.Stroke = Brush(ColorOf(a, "stroke", "#526B8B"));
        c.Children.Add(ln);
    }

    private static void AddEllipse(Canvas c, string a, double vx, double vy, double sx, double sy)
    {
        double x = Num(Attr(a, "cx")) ?? 0, y = Num(Attr(a, "cy")) ?? 0;
        double rx = Num(Attr(a, "r")) ?? Num(Attr(a, "rx")) ?? 0, ry = Num(Attr(a, "r")) ?? Num(Attr(a, "ry")) ?? 0;
        var el = new Ellipse { Width = rx * 2 * sx, Height = ry * 2 * sy };
        ApplyFill(el, a, "#FFFFFF"); ApplyStroke(el, a, null);
        Canvas.SetLeft(el, (x - vx) * sx - rx * sx); Canvas.SetTop(el, (y - vy) * sy - ry * sy); c.Children.Add(el);
    }

    private static void AddPoly(Canvas c, string a, double vx, double vy, double sx, double sy, bool close)
    {
        var nums = Numbers(Attr(a, "points") ?? "");
        var pg = new Polygon { StrokeThickness = 0 };
        for (int i = 0; i + 1 < nums.Count; i += 2) pg.Points.Add(new Point((nums[i] - vx) * sx, (nums[i + 1] - vy) * sy));
        ApplyFill(pg, a, "#526B8B");
        if (close) ApplyStroke(pg, a, "#526B8B"); else pg.Stroke = null;
        c.Children.Add(pg);
    }

    private static void AddPath(Canvas c, string a, double vx, double vy, double sx, double sy)
    {
        var d = Attr(a, "d") ?? "";
        var pts = PathPoints(d, vx, vy, sx, sy, out bool closed);
        if (pts.Count < 2) return;
        bool isArrow = ClassOf(a).Contains("diagram-arrow", StringComparison.OrdinalIgnoreCase);
        if (isArrow)
        {
            var poly = new Polygon { Fill = Brush(ColorOf(a, "fill", "#526B8B")), Stroke = null };
            foreach (var p in pts) poly.Points.Add(p);
            c.Children.Add(poly);
            return;
        }
        var pl = new Polyline { Stroke = Brush(ColorOf(a, "stroke", "#526B8B")), StrokeThickness = (Num(Attr(a, "stroke-width")) ?? 2) * Math.Max(sx, sy) };
        foreach (var p in pts) pl.Points.Add(p);
        c.Children.Add(pl);
        if (Attr(a, "marker-end") is { Length: > 0 })
        {
            var tip = pts[^1]; var prev = pts[^2];
            var ang = Math.Atan2(tip.Y - prev.Y, tip.X - prev.X);
            double size = 8 * Math.Max(sx, sy);
            Point P(double dist, double off) => new(tip.X - Math.Cos(ang) * dist + Math.Cos(ang + Math.PI / 2) * off,
                tip.Y - Math.Sin(ang) * dist + Math.Sin(ang + Math.PI / 2) * off);
            var arrow = new Polygon { Fill = Brush(ColorOf(a, "stroke", "#526B8B")), Stroke = null };
            arrow.Points.Add(tip); arrow.Points.Add(P(size, size * 0.5)); arrow.Points.Add(P(size, -size * 0.5));
            c.Children.Add(arrow);
        }
    }

    private static List<Point> PathPoints(string d, double vx, double vy, double sx, double sy, out bool closed)
    {
        closed = false;
        var pts = new List<Point>();
        var tokens = Regex.Matches(d, @"[MLHVZmlhvz]|-?\d+(?:\.\d+)?");
        double cx = 0, cy = 0; int i = 0; char cmd = 'M';
        while (i < tokens.Count)
        {
            string t = tokens[i].Value;
            if (char.IsLetter(t[0])) { cmd = t[0]; i++; if (char.ToUpperInvariant(cmd) == 'Z') { closed = true; continue; } continue; }
            if (cmd is 'M' or 'L' or 'm' or 'l')
            {
                if (i + 1 >= tokens.Count) break;
                double x = double.Parse(tokens[i].Value, CultureInfo.InvariantCulture), y = double.Parse(tokens[i + 1].Value, CultureInfo.InvariantCulture);
                i += 2; if (char.IsLower(cmd)) { x += cx; y += cy; }
                cx = x; cy = y; pts.Add(new Point((x - vx) * sx, (y - vy) * sy));
            }
            else if (cmd is 'H' or 'h')
            {
                double x = double.Parse(t, CultureInfo.InvariantCulture); i++; if (char.IsLower(cmd)) x += cx; cx = x;
                pts.Add(new Point((cx - vx) * sx, (cy - vy) * sy));
            }
            else if (cmd is 'V' or 'v')
            {
                double y = double.Parse(t, CultureInfo.InvariantCulture); i++; if (char.IsLower(cmd)) y += cy; cy = y;
                pts.Add(new Point((cx - vx) * sx, (cy - vy) * sy));
            }
            else i++;
        }
        return pts;
    }

    private static void ApplyFill(Shape shape, string a, string fallback)
    {
        var fill = Attr(a, "fill") ?? ClassFill(a) ?? fallback;
        shape.Fill = fill.Equals("none", StringComparison.OrdinalIgnoreCase) ? null : Brush(fill);
    }
    private static void ApplyStroke(Shape shape, string a, string? fallback)
    {
        var stroke = Attr(a, "stroke") ?? ClassStroke(a) ?? fallback;
        shape.Stroke = stroke is null ? null : Brush(stroke);
        if (shape.Stroke is not null && shape is Rectangle or Ellipse) shape.StrokeThickness = 1.5;
    }

    private static string? ClassFill(string a)
    {
        var c = ClassOf(a);
        if (c.Contains("diagram-boundary")) return "#EFF6FF";
        if (c.Contains("diagram-note")) return "#FFF5D6";
        if (c.Contains("diagram-arrow")) return "#526B8B";
        return null;
    }
    private static string? ClassStroke(string a)
    {
        var c = ClassOf(a);
        if (c.Contains("diagram-boundary") || c.Contains("diagram-note")) return "#93A7C4";
        if (c.Contains("diagram-call") || c.Contains("diagram-arrow")) return "#526B8B";
        return null;
    }
    private static string ClassOf(string a) => Attr(a, "class") ?? "";
    private static string ColorOf(string a, string name, string fallback)
    {
        var v = Attr(a, name);
        if (v is null && name == "fill") v = ClassFill(a);
        if (v is null && name == "stroke") v = ClassStroke(a);
        return string.IsNullOrWhiteSpace(v) || v.Equals("none", StringComparison.OrdinalIgnoreCase) ? fallback : v;
    }
    private static Brush Brush(string color)
    {
        try { return new SolidColorBrush((Color)ColorConverter.ConvertFromString(color)); }
        catch { return Brushes.Black; }
    }
    private static string? Attr(string tag, string name)
    {
        var m = Regex.Match(tag, @"\b" + Regex.Escape(name) + @"\s*=\s*(?:""([^""]*)""|'([^']*)')", RegexOptions.IgnoreCase);
        return m.Success ? (m.Groups[1].Success ? m.Groups[1].Value : m.Groups[2].Value) : null;
    }
    private static double? Num(string? s) => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) ? v : null;
    private static List<double> Numbers(string s) => NumRegex.Matches(s).Select(m => double.Parse(m.Value, CultureInfo.InvariantCulture)).ToList();
}
