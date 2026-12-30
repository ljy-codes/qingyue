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
    private static readonly Regex SimpleSelectorRegex = new(@"^(?:(?<tag>[a-zA-Z][a-zA-Z0-9_-]*))?(?:\.(?<class>[a-zA-Z_][a-zA-Z0-9_-]*)|#(?<id>[a-zA-Z_][a-zA-Z0-9_-]*))?$",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);
    private static readonly Regex FontSizeTokenRegex = new(@"^(?<size>[0-9]+(?:\.[0-9]+)?)(?<unit>px|pt)?(?:/[^\s]+)?$",
        RegexOptions.CultureInvariant | RegexOptions.IgnoreCase | RegexOptions.NonBacktracking);
    private static readonly HashSet<string> Elements = new("svg title desc defs style marker g path rect circle ellipse line polyline polygon text tspan".Split(' '));
    private static readonly HashSet<string> Attributes = new(("width height viewbox preserveaspectratio role aria-labelledby id class type " +
        "x y dx dy cx cy r rx ry x1 x2 y1 y2 d points fill stroke stroke-width stroke-dasharray stroke-linecap stroke-linejoin fill-rule opacity " +
        "fill-opacity stroke-opacity text-anchor transform marker-start marker-mid marker-end orient refx refy markerwidth markerheight " +
        "markerunits font-size font-family font-weight font-style dominant-baseline").Split(' '));
    private static readonly HashSet<string> Presentation = new(("fill stroke stroke-width stroke-dasharray stroke-linecap stroke-linejoin fill-rule opacity " +
        "fill-opacity stroke-opacity text-anchor font-size font-family font-weight font-style dominant-baseline").Split(' '));
    private static readonly HashSet<string> Numeric = new(("width height viewbox x y dx dy cx cy r rx ry x1 x2 y1 y2 d points transform " +
        "stroke-width stroke-dasharray font-size refx refy markerwidth markerheight opacity fill-opacity stroke-opacity").Split(' '));
    private static readonly HashSet<string> IgnoredCssProperties = new(("paint-order letter-spacing word-spacing line-height " +
        "text-rendering shape-rendering vector-effect cursor user-select pointer-events white-space font-variant box-sizing").Split(' '));
    private const int MaximumBytes = 256_000, MaximumPixels = 4_000_000, MaximumStyleBytes = 32_000, MaximumStyleRules = 256;

    private sealed record StyleRule(string? Tag, string? Class, string? Id, int Specificity, int Order, Dictionary<string, string> Declarations);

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
        if (Encoding.UTF8.GetByteCount(text) > MaximumBytes || HasDisallowedBang(text) || text.Contains("<?") || budget?.TakeBlock() == false) return false;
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
                DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null, IgnoreComments = true,
                MaxCharactersInDocument = MaximumBytes, MaxCharactersFromEntities = 0
            });
            var root = XDocument.Load(reader).Root;
            if (root is null || root.Name.LocalName.ToLowerInvariant() != "svg") return false;
            int count = 0;
            var ids = new HashSet<string>();
            var nodes = new Dictionary<XElement, Dictionary<string, string>>();
            var styleRules = new List<StyleRule>();
            if (!Validate(root, 0, ref count, ids, nodes, styleRules)) return false;
            var a = nodes[root];
            var vb = Numbers(a.GetValueOrDefault("viewbox", ""));
            if (vb.Count != 0 && vb.Count != 4) return false;
            double w = Dimension(a, "width", vb.Count == 4 ? vb[2] : 0);
            double h = Dimension(a, "height", vb.Count == 4 ? vb[3] : 0);
            if (!double.IsFinite(w) || !double.IsFinite(h) || w <= 0 || h <= 0 || w > 4096 || h > 4096 ||
                w * h > MaximumPixels || vb.Count == 4 && (vb[2] <= 0 || vb[3] <= 0)) return false;
            double vx = vb.Count == 4 ? vb[0] : 0, vy = vb.Count == 4 ? vb[1] : 0;
            double vw = vb.Count == 4 ? vb[2] : w, vh = vb.Count == 4 ? vb[3] : h;
            double scale = Math.Min(2, 4096 / Math.Max(w, h));
            double pixelCapScale = Math.Sqrt(MaximumPixels / (w * h));
            if (pixelCapScale < scale) scale = pixelCapScale;
            int pw = Math.Max(1, (int)Math.Ceiling(w * scale));
            int ph = Math.Max(1, (int)Math.Ceiling(h * scale));
            if ((long)pw * ph > MaximumPixels)
            {
                pw = Math.Max(1, (int)Math.Floor(w * scale));
                ph = Math.Max(1, (int)Math.Floor(h * scale));
            }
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
            var definedClasses = new HashSet<string>(styleRules.Where(r => r.Class is not null).Select(r => r.Class!), StringComparer.Ordinal);
            Draw(root, drawing, defaults, nodes, markers, styleRules, definedClasses, skipRootTransform: false);
            canvas.Measure(new Size(w, h)); canvas.Arrange(new Rect(0, 0, w, h)); canvas.UpdateLayout();
            var bitmap = new RenderTargetBitmap(pw, ph, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
            bitmap.Render(canvas);
            var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
            using var ms = new MemoryStream(); encoder.Save(ms); ms.Position = 0;
            var source = new BitmapImage(); source.BeginInit(); source.CacheOption = BitmapCacheOption.OnLoad;
            source.StreamSource = ms; source.EndInit(); source.Freeze();
            var image = new ResponsiveSvgImage(w, h, source) { Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Left };
            AutomationProperties.SetName(image, alt);
            ReaderImageWindow.Attach(image, image, alt);
            result = new(image, canvas, w, h, alt);
            return true;
        }
        catch (Exception ex) when (ex is XmlException or ArgumentException or FormatException or OverflowException or InvalidOperationException or RegexMatchTimeoutException)
        { return false; }
    }

    private static bool HasDisallowedBang(string text)
    {
        int index = 0;
        while ((index = text.IndexOf("<!", index, StringComparison.Ordinal)) >= 0)
        {
            if (!text.AsSpan(index).StartsWith("<!--", StringComparison.Ordinal))
                return true;
            int close = text.IndexOf("-->", index + 4, StringComparison.Ordinal);
            if (close < 0) return true;
            index = close + 3;
        }
        return false;
    }

    private static bool Validate(XElement element, int depth, ref int count, HashSet<string> ids,
        Dictionary<XElement, Dictionary<string, string>> nodes, List<StyleRule> styleRules)
    {
        string name = element.Name.LocalName.ToLowerInvariant();
        if (depth >= 32 || ++count > 2000 || !Elements.Contains(name) ||
            element.Name.NamespaceName is not ("" or "http://www.w3.org/2000/svg") ||
            depth > 0 && name == "svg" || element.Nodes().Any(n => n is XCData or XProcessingInstruction)) return false;
        var attrs = new Dictionary<string, string>();
        if (name == "style")
        {
            if (depth > 2 || element.Elements().Any()) return false;
            foreach (var attr in element.Attributes())
            {
                if (attr.IsNamespaceDeclaration)
                {
                    if (attr.Value != "http://www.w3.org/2000/svg") return false;
                    continue;
                }
                if (attr.Name.NamespaceName.Length > 0) return false;
                string key = attr.Name.LocalName.ToLowerInvariant();
                if (key == "type" && !attr.Value.Trim().Equals("text/css", StringComparison.OrdinalIgnoreCase)) return false;
                if (key is not ("type" or "id" or "class")) return false;
                if (key == "id" && !ids.Add(attr.Value)) return false;
            }
            if (!TryParseStyleBlock(element.Value, styleRules)) return false;
            nodes[element] = attrs;
            return true;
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
                if (!TryParseDeclarations(attr.Value, attrs)) return false;
            }
            else if (!SetValidatedAttribute(attrs, key, attr.Value)) return false;
        }
        if (attrs.TryGetValue("id", out string? id) && !ids.Add(id)) return false;
        nodes[element] = attrs;
        foreach (var child in element.Elements()) if (!Validate(child, depth + 1, ref count, ids, nodes, styleRules)) return false;
        return true;
    }

    private static bool SetValidatedAttribute(Dictionary<string, string> attrs, string key, string value)
    {
        if (key == "font-family") value = value.Replace("\"", "").Replace("'", "").Trim();
        else if (key is "font-size" or "stroke-width" && value.EndsWith("px", StringComparison.OrdinalIgnoreCase))
            value = value[..^2].Trim();
        if (!Attributes.Contains(key) || value.Length > 32_000 ||
            !Regex.IsMatch(value, @"^[a-zA-Z0-9_#.,%+()' /:;=\-\s]*$", RegexOptions.CultureInvariant)) return false;
        if (key is "marker-start" or "marker-mid" or "marker-end")
        {
            if (value != "none" && !Regex.IsMatch(value, @"^url\(#[A-Za-z_][A-Za-z0-9_.-]*\)$")) return false;
        }
        else if (value.Contains("url", StringComparison.OrdinalIgnoreCase) || value.IndexOfAny([':', ';', '=']) >= 0) return false;
        if (Numeric.Contains(key) && Numbers(value).Any(n => !double.IsFinite(n) || Math.Abs(n) > 100_000)) return false;
        attrs[key] = value;
        return true;
    }

    private static bool TryParseStyleBlock(string css, List<StyleRule> rules)
    {
        if (css.Length > MaximumStyleBytes) return false;
        if (css.Contains('<') || css.Contains('>') ||
            css.Contains("@import", StringComparison.OrdinalIgnoreCase) ||
            css.Contains("url(", StringComparison.OrdinalIgnoreCase) ||
            css.Contains("expression(", StringComparison.OrdinalIgnoreCase) ||
            css.Contains("javascript:", StringComparison.OrdinalIgnoreCase)) return false;
        var stripped = new StringBuilder(css.Length);
        for (int i = 0; i < css.Length; i++)
        {
            if (i + 1 < css.Length && css[i] == '/' && css[i + 1] == '*')
            {
                int end = css.IndexOf("*/", i + 2, StringComparison.Ordinal);
                if (end < 0) return false;
                i = end + 1;
                continue;
            }
            stripped.Append(css[i]);
        }
        string clean = stripped.ToString();
        int cursor = 0;
        while (cursor < clean.Length)
        {
            while (cursor < clean.Length && char.IsWhiteSpace(clean[cursor])) cursor++;
            if (cursor >= clean.Length) break;
            int open = clean.IndexOf('{', cursor);
            if (open < 0) return false;
            int close = clean.IndexOf('}', open + 1);
            if (close < 0) return false;
            string selectorList = clean[cursor..open].Trim();
            string body = clean[(open + 1)..close];
            cursor = close + 1;
            if (selectorList.Length == 0 || selectorList.Contains('{')) return false;
            var declarations = new Dictionary<string, string>(StringComparer.Ordinal);
            if (!TryParseDeclarations(body, declarations)) return false;
            if (declarations.Count == 0) continue;
            foreach (string rawSelector in selectorList.Split(',', StringSplitOptions.RemoveEmptyEntries))
            {
                string selector = rawSelector.Trim();
                var match = SimpleSelectorRegex.Match(selector);
                if (!match.Success) continue;
                string? tag = match.Groups["tag"].Success ? match.Groups["tag"].Value.ToLowerInvariant() : null;
                string? cls = match.Groups["class"].Success ? match.Groups["class"].Value : null;
                string? id = match.Groups["id"].Success ? match.Groups["id"].Value : null;
                if (tag is null && cls is null && id is null) continue;
                if (rules.Count >= MaximumStyleRules) return false;
                int specificity = (id is not null ? 100 : 0) + (cls is not null ? 10 : 0) + (tag is not null ? 1 : 0);
                rules.Add(new(tag, cls, id, specificity, rules.Count, declarations));
            }
        }
        return true;
    }

    private static bool TryParseDeclarations(string body, Dictionary<string, string> target)
    {
        foreach (string declaration in body.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            string trimmed = declaration.Trim();
            if (trimmed.Length == 0) continue;
            var pieces = trimmed.Split(':', 2);
            if (pieces.Length != 2) return false;
            string property = pieces[0].Trim().ToLowerInvariant();
            string value = pieces[1].Trim();
            if (value.Contains("url(", StringComparison.OrdinalIgnoreCase) ||
                value.Contains("expression(", StringComparison.OrdinalIgnoreCase) ||
                value.Contains("javascript:", StringComparison.OrdinalIgnoreCase)) return false;
            if (property == "font")
            {
                if (!TryExpandFontShorthand(value, target)) return false;
                continue;
            }
            if (Presentation.Contains(property))
            {
                if (!SetValidatedAttribute(target, property, value)) return false;
            }
            else if (!IgnoredCssProperties.Contains(property))
            {
                return false;
            }
        }
        return true;
    }

    private static bool TryExpandFontShorthand(string value, Dictionary<string, string> target)
    {
        int i = 0;
        while (i < value.Length)
        {
            while (i < value.Length && char.IsWhiteSpace(value[i])) i++;
            if (i >= value.Length) break;
            int tokenStart = i;
            while (i < value.Length && !char.IsWhiteSpace(value[i])) i++;
            string token = value[tokenStart..i];
            string lower = token.ToLowerInvariant();
            if (lower is "italic" or "oblique")
            {
                target["font-style"] = "italic";
                continue;
            }
            if (lower is "bold" or "bolder" or "lighter" or "100" or "200" or "300" or "400" or "500" or "600" or "700" or "800" or "900")
            {
                target["font-weight"] = lower;
                continue;
            }
            if (lower is "normal" or "small-caps") continue;
            var sizeMatch = FontSizeTokenRegex.Match(token);
            if (sizeMatch.Success)
            {
                double size = double.Parse(sizeMatch.Groups["size"].Value, NumberStyles.Float, CultureInfo.InvariantCulture);
                if (sizeMatch.Groups["unit"].Value.Equals("pt", StringComparison.OrdinalIgnoreCase)) size *= 4.0 / 3.0;
                if (!SetValidatedAttribute(target, "font-size", size.ToString(CultureInfo.InvariantCulture))) return false;
                string family = value[i..].Trim();
                if (family.Length > 0 && !SetValidatedAttribute(target, "font-family", family)) return false;
                return true;
            }
            return false;
        }
        return false;
    }

    private static void Draw(XElement element, Canvas parent, Dictionary<string, string> inherited,
        Dictionary<XElement, Dictionary<string, string>> nodes, Dictionary<string, XElement> markers,
        List<StyleRule> styleRules, HashSet<string> definedClasses, bool skipRootTransform)
    {
        string name = element.Name.LocalName.ToLowerInvariant();
        if (name is "defs" or "style" or "title" or "desc" or "marker") return;
        var own = nodes[element];
        var a = inherited.Where(pair => Presentation.Contains(pair.Key) && pair.Key != "opacity")
            .ToDictionary(pair => pair.Key, pair => pair.Value);
        // Built-in fallback classes apply only when no explicit <style> rule defines them.
        var classes = own.GetValueOrDefault("class", "").Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if ((classes.Contains("diagram-boundary") && !definedClasses.Contains("diagram-boundary")) ||
            (classes.Contains("diagram-note") && !definedClasses.Contains("diagram-note")))
        { a["fill"] = classes.Contains("diagram-note") ? "#fff5d6" : "#eff6ff"; a["stroke"] = "#526b8b"; a["stroke-width"] = "1.5"; }
        if (classes.Contains("diagram-call") && !definedClasses.Contains("diagram-call"))
        { a["fill"] = "none"; a["stroke"] = "#526b8b"; a["stroke-width"] = "1.6"; }
        if (classes.Contains("diagram-arrow") && !definedClasses.Contains("diagram-arrow"))
            a["fill"] = "#526b8b";
        if (styleRules.Count > 0)
        {
            string? elementId = own.GetValueOrDefault("id");
            foreach (var rule in styleRules
                .Where(r => (r.Tag is null || r.Tag == name) &&
                            (r.Class is null || classes.Contains(r.Class)) &&
                            (r.Id is null || r.Id == elementId))
                .OrderBy(r => r.Specificity)
                .ThenBy(r => r.Order))
            {
                foreach (var pair in rule.Declarations) a[pair.Key] = pair.Value;
            }
        }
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
                foreach (var child in element.Elements()) Draw(child, container, a, nodes, markers, styleRules, definedClasses, false);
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
        if (a.TryGetValue("stroke-dasharray", out string? dash) && !dash.Equals("none", StringComparison.OrdinalIgnoreCase))
        {
            var dashes = Numbers(dash);
            if (dashes.Count > 0 && dashes.All(d => d >= 0))
            {
                double unitThickness = Math.Max(0.1, shape.StrokeThickness);
                shape.StrokeDashArray = new DoubleCollection(dashes.Select(d => d / unitThickness));
            }
        }
        shape.StrokeStartLineCap = shape.StrokeEndLineCap = a.GetValueOrDefault("stroke-linecap") switch { "round" => PenLineCap.Round, "square" => PenLineCap.Square, _ => PenLineCap.Flat };
        shape.StrokeLineJoin = a.GetValueOrDefault("stroke-linejoin") switch { "round" => PenLineJoin.Round, "bevel" => PenLineJoin.Bevel, _ => PenLineJoin.Miter };
        container.Children.Add(shape);
        if (name == "path" && own.GetValueOrDefault("marker-end") is { } marker &&
            Regex.Match(marker, @"^url\(#([A-Za-z_][A-Za-z0-9_.-]*)\)$") is { Success: true } match &&
            markers.TryGetValue(match.Groups[1].Value, out var definition) && Endpoint(a.GetValueOrDefault("d", "")) is { } end)
        {
            var ma = nodes[definition];
            double unit = ma.GetValueOrDefault("markerunits") == "userSpaceOnUse" ? 1 : Positive(a, "stroke-width", 1);
            double markerScale = 1;
            var mvb = Numbers(ma.GetValueOrDefault("viewbox", ""));
            if (mvb.Count == 4 && mvb[2] > 0 && mvb[3] > 0)
            {
                double mw = Positive(ma, "markerwidth", mvb[2]);
                double mh = Positive(ma, "markerheight", mvb[3]);
                if (mw > 0 && mh > 0) markerScale = Math.Min(mw / mvb[2], mh / mvb[3]);
            }
            var transforms = new TransformGroup();
            transforms.Children.Add(new TranslateTransform(-Value(ma, "refx"), -Value(ma, "refy")));
            transforms.Children.Add(new ScaleTransform(unit * markerScale, unit * markerScale));
            transforms.Children.Add(new RotateTransform(Math.Atan2(end.Dy, end.Dx) * 180 / Math.PI));
            transforms.Children.Add(new TranslateTransform(end.X, end.Y));
            var arrow = new Canvas { RenderTransform = transforms };
            container.Children.Add(arrow);
            foreach (var child in definition.Elements()) Draw(child, arrow, inherited, nodes, markers, styleRules, definedClasses, false);
        }
    }

    private static void DrawText(XElement element, Canvas parent, Dictionary<string, string> a,
        Dictionary<XElement, Dictionary<string, string>> nodes)
    {
        double x = Value(a, "x") + Value(a, "dx"), y = Value(a, "y") + Value(a, "dy");
        var text = new TextBlock { FontSize = Math.Max(1, Positive(a, "font-size", 16)),
            FontFamily = new FontFamily(a.GetValueOrDefault("font-family", "Microsoft YaHei UI")),
            Foreground = ColorBrush(a.GetValueOrDefault("fill", "#1e293b"), Value(a, "fill-opacity", 1)),
            FontWeight = a.GetValueOrDefault("font-weight") switch
            {
                "bold" or "700" or "800" or "900" => FontWeights.Bold,
                "600" => FontWeights.SemiBold,
                "500" => FontWeights.Medium,
                _ => FontWeights.Normal
            },
            FontStyle = a.GetValueOrDefault("font-style") is "italic" or "oblique" ? FontStyles.Italic : FontStyles.Normal };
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
    private readonly BitmapImage lightSource;
    private static readonly DependencyProperty DarkCanvasProperty = DependencyProperty.Register(
        "DarkCanvas", typeof(bool), typeof(ResponsiveSvgImage), new PropertyMetadata(false, (sender, args) =>
        {
            var image = (ResponsiveSvgImage)sender;
            image.Source = args.NewValue is true ? DarkBitmap(image.lightSource) : image.lightSource;
        }));

    // Sample inside each edge so a thin frame or large central nodes don't decide the theme.
    private static bool HasDarkBackground(byte[] pixels, int width, int height)
    {
        bool IsDark(int x, int y)
        {
            int i = (y * width + x) * 4;
            return 299 * pixels[i + 2] + 587 * pixels[i + 1] + 114 * pixels[i] < 128_000;
        }

        const int samplesPerEdge = 16;
        int left = width / 50, top = height / 50, dark = 0;
        for (int n = 0; n < samplesPerEdge; n++)
        {
            int x = (2 * n + 1) * width / (2 * samplesPerEdge);
            int y = (2 * n + 1) * height / (2 * samplesPerEdge);
            if (IsDark(x, top)) dark++;
            if (IsDark(x, height - 1 - top)) dark++;
            if (IsDark(left, y)) dark++;
            if (IsDark(width - 1 - left, y)) dark++;
        }
        return dark >= 3 * samplesPerEdge;
    }

    // Adapt only cached pixels. Theme changes never read source files or reparse SVG.
    private static BitmapImage DarkBitmap(BitmapImage light)
    {
        var converted = new FormatConvertedBitmap(light, PixelFormats.Bgra32, null, 0);
        int stride = converted.PixelWidth * 4;
        byte[] pixels = new byte[stride * converted.PixelHeight];
        converted.CopyPixels(pixels, stride, 0);
        if (HasDarkBackground(pixels, converted.PixelWidth, converted.PixelHeight)) return light;
        for (int i = 0; i < pixels.Length; i += 4)
        {
            int b = pixels[i], g = pixels[i + 1], r = pixels[i + 2];
            // Reflect lightness while keeping channel ordering and hue.
            int sum = Math.Max(r, Math.Max(g, b)) + Math.Min(r, Math.Min(g, b));
            pixels[i] = (byte)(43 + (255 - sum + b) * 205 / 255);
            pixels[i + 1] = (byte)(33 + (255 - sum + g) * 204 / 255);
            pixels[i + 2] = (byte)(27 + (255 - sum + r) * 201 / 255);
        }
        var bitmap = BitmapSource.Create(light.PixelWidth, light.PixelHeight, light.DpiX, light.DpiY,
            PixelFormats.Bgra32, null, pixels, stride);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var stream = new MemoryStream();
        encoder.Save(stream);
        stream.Position = 0;
        var result = new BitmapImage();
        result.BeginInit();
        result.CacheOption = BitmapCacheOption.OnLoad;
        result.StreamSource = stream;
        result.EndInit();
        result.Freeze();
        return result;
    }

    internal ResponsiveSvgImage(double width, double height, BitmapImage source)
    {
        naturalWidth = width; naturalHeight = height;
        Source = lightSource = source;
        Cursor = System.Windows.Input.Cursors.Hand;
        MouseLeftButtonUp += (_, e) =>
        {
            if (Source is BitmapSource bitmap) new ReaderImageWindow(bitmap, "SVG", Window.GetWindow(this)).Show();
            e.Handled = true;
        };
        SetResourceReference(DarkCanvasProperty, "ReaderIsDark");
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
