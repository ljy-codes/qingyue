using System.Globalization;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Xml;
using System.Xml.Linq;

namespace Qingyue.Windows;

public sealed record SvgDiagramResult(UIElement Visual, Canvas Canvas, double Width, double Height, string Alt);

/// <summary>Local, bounded SVG subset. It never resolves a URI or runs page content.</summary>
public static class SvgDiagram
{
    private static readonly Regex SvgRegex = new(@"<svg\b[^>]*>.*?</svg\s*>",
        RegexOptions.IgnoreCase | RegexOptions.Singleline, TimeSpan.FromMilliseconds(350));
    private static readonly Regex NumberRegex = new(@"[-+]?(?:[0-9]*\.)?[0-9]+(?:[eE][-+]?[0-9]+)?",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);
    private static readonly HashSet<string> Elements = new("svg title desc defs marker g path rect circle ellipse line polyline polygon text tspan".Split(' '));
    private static readonly HashSet<string> Attributes = new(("width height viewbox preserveaspectratio role aria-labelledby id class " +
        "x y dx dy cx cy r rx ry x1 x2 y1 y2 d points fill stroke stroke-width stroke-linecap stroke-linejoin fill-rule opacity " +
        "fill-opacity stroke-opacity text-anchor transform marker-start marker-mid marker-end orient refx refy markerwidth markerheight " +
        "markerunits font-size font-family font-weight font-style dominant-baseline").Split(' '));
    private static readonly HashSet<string> Presentation = new(("fill stroke stroke-width stroke-linecap stroke-linejoin fill-rule opacity " +
        "fill-opacity stroke-opacity text-anchor font-size font-family font-weight font-style dominant-baseline").Split(' '));
    private static readonly HashSet<string> Numeric = new(("width height viewbox x y dx dy cx cy r rx ry x1 x2 y1 y2 d points transform " +
        "stroke-width font-size refx refy markerwidth markerheight opacity fill-opacity stroke-opacity").Split(' '));
    private const int MaximumBytes = 256_000, MaximumPixels = 4_000_000;

    public sealed class Budget
    {
        private int count, pixels;
        internal bool TakeBlock() => ++count <= 12;
        internal bool TakePixels(int value)
        {
            if (value > 16_000_000 - pixels) return false;
            pixels += value;
            return true;
        }
    }

    public static bool TryParse(string text, out SvgDiagramResult result, Budget? budget = null)
    {
        result = default!;
        if (string.IsNullOrWhiteSpace(text) || !text.Contains("<svg", StringComparison.OrdinalIgnoreCase)) return false;
        if (Encoding.UTF8.GetByteCount(text) > MaximumBytes || text.Contains("<!") || text.Contains("<?") || budget?.TakeBlock() == false) return false;
        try
        {
            var match = SvgRegex.Match(text);
            if (!match.Success) return false;
            string before = text[..match.Index].Trim(), after = text[(match.Index + match.Length)..].Trim();
            bool wrapped = Regex.IsMatch(before, @"^<div(?:[ \t]+class=(?:""[A-Za-z0-9_ -]*""|'[A-Za-z0-9_ -]*'))?[ \t]*>$", RegexOptions.IgnoreCase);
            if (!(before.Length == 0 && after.Length == 0) &&
                !(wrapped && after.Equals("</div>", StringComparison.OrdinalIgnoreCase))) return false;
            using var input = new StringReader(match.Value);
            using var reader = XmlReader.Create(input, new XmlReaderSettings
            {
                DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null,
                MaxCharactersInDocument = MaximumBytes, MaxCharactersFromEntities = 0
            });
            var root = XDocument.Load(reader).Root;
            if (root is null || root.Name.LocalName.ToLowerInvariant() != "svg") return false;
            int count = 0;
            var ids = new HashSet<string>();
            var nodes = new Dictionary<XElement, Dictionary<string, string>>();
            if (!Validate(root, 0, ref count, ids, nodes)) return false;
            var a = nodes[root];
            var vb = Numbers(a.GetValueOrDefault("viewbox", ""));
            if (vb.Count != 0 && vb.Count != 4) return false;
            double w = Dimension(a, "width", vb.Count == 4 ? vb[2] : 0);
            double h = Dimension(a, "height", vb.Count == 4 ? vb[3] : 0);
            if (!double.IsFinite(w) || !double.IsFinite(h) || w <= 0 || h <= 0 || w > 4096 || h > 4096 ||
                vb.Count == 4 && (vb[2] <= 0 || vb[3] <= 0)) return false;
            double vx = vb.Count == 4 ? vb[0] : 0, vy = vb.Count == 4 ? vb[1] : 0;
            double vw = vb.Count == 4 ? vb[2] : w, vh = vb.Count == 4 ? vb[3] : h;
            double scale = Math.Min(2, 4096 / Math.Max(w, h));
            int pw = (int)Math.Ceiling(w * scale), ph = (int)Math.Ceiling(h * scale);
            int pixels = checked(pw * ph);
            if (pixels > MaximumPixels || budget?.TakePixels(pixels) == false) return false;
            string alt = root.Descendants().FirstOrDefault(e => e.Name.LocalName.Equals("title", StringComparison.OrdinalIgnoreCase))?.Value.Trim() ?? "SVG 流程图";
            if (alt.Length == 0) alt = "SVG 流程图";
            if (alt.Length > 1024) alt = alt[..1024];
            var canvas = new Canvas { Width = w, Height = h, Background = Brushes.White, ClipToBounds = true };
            double sx = w / vw, sy = h / vh, offsetX = 0, offsetY = 0;
            string aspect = a.GetValueOrDefault("preserveaspectratio", "xMidYMid meet").Trim();
            if (!aspect.Equals("none", StringComparison.OrdinalIgnoreCase))
            {
                var alignment = aspect.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (alignment.Length is < 1 or > 2 || !Regex.IsMatch(alignment[0], @"^x(Min|Mid|Max)Y(Min|Mid|Max)$") ||
                    alignment.Length == 2 && alignment[1] is not ("meet" or "slice")) return false;
                double uniform = alignment.Length == 2 && alignment[1] == "slice" ? Math.Max(sx, sy) : Math.Min(sx, sy);
                sx = uniform; sy = uniform;
                offsetX = (w - vw * sx) * (alignment[0].StartsWith("xMin") ? 0 : alignment[0].StartsWith("xMax") ? 1 : .5);
                offsetY = (h - vh * sy) * (alignment[0].EndsWith("YMin") ? 0 : alignment[0].EndsWith("YMax") ? 1 : .5);
            }
            var drawing = new Canvas { RenderTransform = new MatrixTransform(sx, 0, 0, sy, offsetX - vx * sx, offsetY - vy * sy) };
            canvas.Children.Add(drawing);
            var defaults = new Dictionary<string, string> { ["fill"] = "#1e293b", ["font-size"] = "16", ["font-family"] = "Microsoft YaHei UI" };
            var markers = root.Descendants().Where(e => e.Name.LocalName.Equals("marker", StringComparison.OrdinalIgnoreCase))
                .Where(e => nodes[e].ContainsKey("id")).ToDictionary(e => nodes[e]["id"]);
            Draw(root, drawing, defaults, nodes, markers, skipRootTransform: false);
            canvas.Measure(new Size(w, h)); canvas.Arrange(new Rect(0, 0, w, h)); canvas.UpdateLayout();
            var bitmap = new RenderTargetBitmap(pw, ph, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(canvas);
            var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using var ms = new MemoryStream(); encoder.Save(ms); ms.Position = 0;
            var source = new BitmapImage(); source.BeginInit(); source.CacheOption = BitmapCacheOption.OnLoad;
            source.StreamSource = ms; source.EndInit(); source.Freeze();
            var image = new ResponsiveSvgImage(w, h) { Source = source, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left };
            AutomationProperties.SetName(image, alt);
            ReaderImageWindow.Attach(image, image, alt);
            result = new(image, canvas, w, h, alt);
            return true;
        }
        catch (Exception ex) when (ex is XmlException or ArgumentException or FormatException or OverflowException or InvalidOperationException or RegexMatchTimeoutException)
        { return false; }
    }

    private static bool Validate(XElement element, int depth, ref int count, HashSet<string> ids,
        Dictionary<XElement, Dictionary<string, string>> nodes)
    {
        string name = element.Name.LocalName.ToLowerInvariant();
        if (depth >= 32 || ++count > 2000 || !Elements.Contains(name) ||
            element.Name.NamespaceName is not ("" or "http://www.w3.org/2000/svg") ||
            depth > 0 && name == "svg" || element.Nodes().Any(n => n is XCData or XProcessingInstruction)) return false;
        var attrs = new Dictionary<string, string>();
        bool Set(string key, string value)
        {
            if (!Attributes.Contains(key) || value.Length > 32_000 ||
                !Regex.IsMatch(value, @"^[a-zA-Z0-9_#.,%+()' /:;=\-\s]*$", RegexOptions.CultureInvariant)) return false;
            if (key is "marker-start" or "marker-mid" or "marker-end")
            {
                if (value != "none" && !Regex.IsMatch(value, @"^url\(#[A-Za-z_][A-Za-z0-9_.-]*\)$")) return false;
            }
            else if (value.Contains("url", StringComparison.OrdinalIgnoreCase) || value.IndexOfAny([':', ';', '=']) >= 0) return false;
            if (Numeric.Contains(key) && Numbers(value).Any(n => !double.IsFinite(n) || Math.Abs(n) > 100_000)) return false;
            attrs[key] = value; return true;
        }
        foreach (var attr in element.Attributes())
        {
            if (attr.IsNamespaceDeclaration)
            {
                if (attr.Value != "http://www.w3.org/2000/svg") return false;
                continue;
            }
            if (attr.Name.NamespaceName.Length > 0) return false;
            string key = attr.Name.LocalName.ToLowerInvariant();
            if (key == "style")
            {
                foreach (var declaration in attr.Value.Split(';', StringSplitOptions.RemoveEmptyEntries))
                {
                    var pieces = declaration.Split(':', 2);
                    if (pieces.Length != 2 || !Presentation.Contains(pieces[0].Trim().ToLowerInvariant()) ||
                        !Set(pieces[0].Trim().ToLowerInvariant(), pieces[1].Trim())) return false;
                }
            }
            else if (!Set(key, attr.Value)) return false;
        }
        if (attrs.TryGetValue("id", out string? id) && !ids.Add(id)) return false;
        nodes[element] = attrs;
        foreach (var child in element.Elements()) if (!Validate(child, depth + 1, ref count, ids, nodes)) return false;
        return true;
    }

    private static void Draw(XElement element, Canvas parent, Dictionary<string, string> inherited,
        Dictionary<XElement, Dictionary<string, string>> nodes, Dictionary<string, XElement> markers, bool skipRootTransform)
    {
        string name = element.Name.LocalName.ToLowerInvariant();
        if (name is "defs" or "title" or "desc" or "marker") return;
        var own = nodes[element];
        var a = inherited.Where(pair => Presentation.Contains(pair.Key) && pair.Key != "opacity")
            .ToDictionary(pair => pair.Key, pair => pair.Value);
        // Classes are local defaults; explicit presentation wins over the class.
        var classes = own.GetValueOrDefault("class", "").Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (classes.Contains("diagram-boundary") || classes.Contains("diagram-note"))
        { a["fill"] = classes.Contains("diagram-note") ? "#fff5d6" : "#eff6ff"; a["stroke"] = "#526b8b"; a["stroke-width"] = "1.5"; }
        if (classes.Contains("diagram-call")) { a["fill"] = "none"; a["stroke"] = "#526b8b"; a["stroke-width"] = "1.6"; }
        if (classes.Contains("diagram-arrow")) a["fill"] = "#526b8b";
        foreach (var pair in own) a[pair.Key] = pair.Value;
        var container = parent;
        if (own.TryGetValue("transform", out string? transform) && !skipRootTransform || own.ContainsKey("opacity"))
        {
            container = new Canvas();
            if (transform is not null) container.RenderTransform = ParseTransform(transform);
            container.Opacity = Math.Clamp(Value(own, "opacity", 1), 0, 1);
            parent.Children.Add(container);
        }
        Shape? shape = null;
        switch (name)
        {
            case "svg": case "g":
                foreach (var child in element.Elements()) Draw(child, container, a, nodes, markers, false);
                return;
            case "rect":
                shape = new Rectangle { Width = Positive(a, "width"), Height = Positive(a, "height"), RadiusX = Positive(a, "rx"), RadiusY = Positive(a, "ry", Positive(a, "rx")) };
                Canvas.SetLeft(shape, Value(a, "x")); Canvas.SetTop(shape, Value(a, "y")); break;
            case "circle": case "ellipse":
                double rx = Positive(a, name == "circle" ? "r" : "rx"), ry = Positive(a, name == "circle" ? "r" : "ry");
                shape = new Ellipse { Width = rx * 2, Height = ry * 2 };
                Canvas.SetLeft(shape, Value(a, "cx") - rx); Canvas.SetTop(shape, Value(a, "cy") - ry); break;
            case "line":
                shape = new Line { X1 = Value(a, "x1"), X2 = Value(a, "x2"), Y1 = Value(a, "y1"), Y2 = Value(a, "y2") }; break;
            case "polygon": case "polyline":
                var points = Numbers(a.GetValueOrDefault("points", ""));
                if (points.Count % 2 != 0) throw new FormatException("Invalid SVG points");
                var collection = new PointCollection();
                for (int i = 0; i < points.Count; i += 2) collection.Add(new Point(points[i], points[i + 1]));
                shape = name == "polygon" ? new Polygon { Points = collection } : new Polyline { Points = collection }; break;
            case "path":
                // Geometry.Parse returns a frozen StreamGeometry; select the fill
                // rule in its mini-language instead of mutating the parsed object.
                var geometry = Geometry.Parse((a.GetValueOrDefault("fill-rule") == "evenodd" ? "F0 " : "F1 ") + a.GetValueOrDefault("d", ""));
                shape = new System.Windows.Shapes.Path { Data = geometry }; break;
            case "text":
                DrawText(element, container, a, nodes); return;
            case "tspan": return;
        }
        if (shape is null) return;
        shape.Fill = ColorBrush(a.GetValueOrDefault("fill", "#1e293b"), Value(a, "fill-opacity", 1));
        shape.Stroke = ColorBrush(a.GetValueOrDefault("stroke", "none"), Value(a, "stroke-opacity", 1));
        shape.StrokeThickness = Positive(a, "stroke-width", 1);
        shape.StrokeStartLineCap = shape.StrokeEndLineCap = a.GetValueOrDefault("stroke-linecap") switch { "round" => PenLineCap.Round, "square" => PenLineCap.Square, _ => PenLineCap.Flat };
        shape.StrokeLineJoin = a.GetValueOrDefault("stroke-linejoin") switch { "round" => PenLineJoin.Round, "bevel" => PenLineJoin.Bevel, _ => PenLineJoin.Miter };
        container.Children.Add(shape);
        if (name == "path" && own.GetValueOrDefault("marker-end") is { } marker &&
            Regex.Match(marker, @"^url\(#([A-Za-z_][A-Za-z0-9_.-]*)\)$") is { Success: true } match &&
            markers.TryGetValue(match.Groups[1].Value, out var definition) && Endpoint(a.GetValueOrDefault("d", "")) is { } end)
        {
            var ma = nodes[definition];
            double unit = ma.GetValueOrDefault("markerunits") == "userSpaceOnUse" ? 1 : Positive(a, "stroke-width", 1);
            var transforms = new TransformGroup();
            transforms.Children.Add(new TranslateTransform(-Value(ma, "refx"), -Value(ma, "refy")));
            transforms.Children.Add(new ScaleTransform(unit, unit));
            transforms.Children.Add(new RotateTransform(Math.Atan2(end.Dy, end.Dx) * 180 / Math.PI));
            transforms.Children.Add(new TranslateTransform(end.X, end.Y));
            var arrow = new Canvas { RenderTransform = transforms };
            container.Children.Add(arrow);
            foreach (var child in definition.Elements()) Draw(child, arrow, inherited, nodes, markers, false);
        }
    }

    private static void DrawText(XElement element, Canvas parent, Dictionary<string, string> a,
        Dictionary<XElement, Dictionary<string, string>> nodes)
    {
        double x = Value(a, "x") + Value(a, "dx"), y = Value(a, "y") + Value(a, "dy");
        var text = new TextBlock { FontSize = Math.Max(1, Positive(a, "font-size", 16)),
            FontFamily = new FontFamily(a.GetValueOrDefault("font-family", "Microsoft YaHei UI")),
            Foreground = ColorBrush(a.GetValueOrDefault("fill", "#1e293b"), Value(a, "fill-opacity", 1)),
            FontWeight = a.GetValueOrDefault("font-weight") is "bold" or "700" ? FontWeights.Bold : FontWeights.Normal,
            FontStyle = a.GetValueOrDefault("font-style") == "italic" ? FontStyles.Italic : FontStyles.Normal };
        // Preserve ordinary text and tspan labels without exposing XML tags.
        text.Text = element.Value;
        text.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        string anchor = a.GetValueOrDefault("text-anchor", "start");
        Canvas.SetLeft(text, x - (anchor == "middle" ? text.DesiredSize.Width / 2 : anchor == "end" ? text.DesiredSize.Width : 0));
        Canvas.SetTop(text, y - text.BaselineOffset);
        parent.Children.Add(text);
    }

    private static Transform ParseTransform(string value)
    {
        var group = new TransformGroup();
        var matches = Regex.Matches(value, @"([A-Za-z]+)\s*\(([^)]*)\)");
        if (Regex.Replace(value, @"([A-Za-z]+)\s*\(([^)]*)\)", "").Trim(' ', '\t', '\r', '\n', ',').Length > 0) throw new FormatException("Invalid SVG transform");
        // SVG transform lists apply the rightmost transform first.
        foreach (Match match in matches.Reverse())
        {
            var n = Numbers(match.Groups[2].Value);
            Transform next = match.Groups[1].Value switch
            {
                "translate" when n.Count is 1 or 2 => new TranslateTransform(n[0], n.Count == 2 ? n[1] : 0),
                "scale" when n.Count is 1 or 2 => new ScaleTransform(n[0], n.Count == 2 ? n[1] : n[0]),
                "rotate" when n.Count is 1 or 3 => new RotateTransform(n[0], n.Count == 3 ? n[1] : 0, n.Count == 3 ? n[2] : 0),
                "matrix" when n.Count == 6 => new MatrixTransform(n[0], n[1], n[2], n[3], n[4], n[5]),
                "skewX" when n.Count == 1 => new SkewTransform(n[0], 0),
                "skewY" when n.Count == 1 => new SkewTransform(0, n[0]),
                _ => throw new FormatException("Unsupported SVG transform")
            };
            group.Children.Add(next);
        }
        return group;
    }

    private sealed record End(double X, double Y, double Dx, double Dy);
    private static End? Endpoint(string path)
    {
        var tokens = Regex.Matches(path, @"[A-Za-z]|[-+]?(?:[0-9]*\.)?[0-9]+(?:[eE][-+]?[0-9]+)?").Select(m => m.Value).ToArray();
        int i = 0; char command = ' '; double x = 0, y = 0, dx = 0, dy = 0;
        while (i < tokens.Length)
        {
            if (char.IsLetter(tokens[i][0])) command = tokens[i++][0];
            double oldX = x, oldY = y;
            bool Take(out double value) { value = 0; return i < tokens.Length && double.TryParse(tokens[i++], NumberStyles.Float, CultureInfo.InvariantCulture, out value); }
            switch (command)
            {
                case 'M': case 'm': case 'L': case 'l':
                    if (!Take(out double a) || !Take(out double b)) return null;
                    x = char.IsLower(command) ? x + a : a; y = char.IsLower(command) ? y + b : b;
                    if (command == 'M') command = 'L'; if (command == 'm') command = 'l'; break;
                case 'H': case 'h': if (!Take(out double h)) return null; x = command == 'h' ? x + h : h; break;
                case 'V': case 'v': if (!Take(out double v)) return null; y = command == 'v' ? y + v : v; break;
                default: return null;
            }
            dx = x - oldX; dy = y - oldY;
        }
        return dx == 0 && dy == 0 ? null : new(x, y, dx, dy);
    }

    private static Brush? ColorBrush(string value, double opacity)
    {
        if (value.Equals("none", StringComparison.OrdinalIgnoreCase)) return null;
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(value)) { Opacity = Math.Clamp(opacity, 0, 1) };
        brush.Freeze(); return brush;
    }
    private static double Positive(Dictionary<string, string> a, string key, double fallback = 0)
    {
        double value = Value(a, key, fallback);
        if (value < 0) throw new FormatException("Negative SVG dimension");
        return value;
    }
    private static double Value(Dictionary<string, string> a, string key, double fallback = 0) =>
        a.TryGetValue(key, out string? value) ? double.Parse(value, NumberStyles.Float, CultureInfo.InvariantCulture) : fallback;
    private static double Dimension(Dictionary<string, string> a, string key, double fallback) =>
        a.TryGetValue(key, out string? value) ? double.Parse(value.EndsWith("px") ? value[..^2] : value, NumberStyles.Float, CultureInfo.InvariantCulture) : fallback;
    private static List<double> Numbers(string value) => NumberRegex.Matches(value).Select(m => double.Parse(m.Value, CultureInfo.InvariantCulture)).ToList();
}

// Keep a direct Image so existing cached-image clipboard/HTML export stays intact.
internal sealed class ResponsiveSvgImage : Image
{
    private readonly double naturalWidth, naturalHeight;
    private RichTextBox? host;
    internal ResponsiveSvgImage(double width, double height)
    {
        naturalWidth = width; naturalHeight = height;
        Loaded += (_, _) =>
        {
            for (DependencyObject? parent = host is null ? this : null; parent is not null;)
            {
                if (parent is RichTextBox box) { host = box; host.SizeChanged += OnHostSizeChanged; break; }
                parent = parent is FrameworkContentElement content ? content.Parent :
                    LogicalTreeHelper.GetParent(parent) ?? (parent is Visual ? VisualTreeHelper.GetParent(parent) : null);
            }
            InvalidateMeasure();
        };
        Unloaded += (_, _) => { if (host is not null) host.SizeChanged -= OnHostSizeChanged; host = null; };
    }
    private void OnHostSizeChanged(object sender, SizeChangedEventArgs args) => InvalidateMeasure();
    protected override Size MeasureOverride(Size constraint)
    {
        double width = Math.Min(naturalWidth, MaxWidth);
        if (host is null && !double.IsFinite(constraint.Width)) width = Math.Min(width, 760);
        if (double.IsFinite(constraint.Width)) width = Math.Min(width, Math.Max(1, constraint.Width));
        if (host is { ActualWidth: > 0 }) width = Math.Min(width,
            Math.Max(1, host.ActualWidth - host.Document.PagePadding.Left - host.Document.PagePadding.Right - 24));
        double height = width * naturalHeight / naturalWidth;
        base.MeasureOverride(new Size(width, height));
        return new Size(width, height);
    }
}
