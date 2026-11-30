using System.IO;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Xml;

namespace Qingyue.Windows;

internal sealed record SafeSvgRenderResult(BitmapImage Bitmap, byte[] Png, int Width, int Height);

/// <summary>
/// Parses and rasterizes a small, deliberately limited SVG subset. The parser
/// constructs its own drawing model, so WPF never receives untrusted markup,
/// URI references, stylesheets, scripts or external resources.
/// </summary>
internal static class SafeSvgRenderer
{
    internal const int MaximumBytes = 2 * 1024 * 1024;
    internal const int MaximumNodes = 4096;
    internal const int MaximumDimension = 4096;
    internal const long MaximumPixels = 16_000_000;
    private const int MaximumDepth = 32;
    private const string SvgNamespace = "http://www.w3.org/2000/svg";
    private static readonly Regex PathCharacters = new(
        @"^[0-9a-zA-Z,\.\+\-\s]+$", RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    internal static SafeSvgRenderResult Render(ReadOnlySpan<byte> source)
    {
        if (source.Length == 0 || source.Length > MaximumBytes)
            throw new SafeSvgException("SVG 超过 2 MiB 上限");

        SvgNode root = Parse(source);
        (int width, int height, Rect viewBox) = Canvas(root);
        var visual = new DrawingVisual();
        using (DrawingContext context = visual.RenderOpen())
        {
            var clip = new RectangleGeometry(new Rect(0, 0, width, height));
            context.PushClip(clip);
            double scaleX = width / viewBox.Width;
            double scaleY = height / viewBox.Height;
            var transform = new MatrixTransform(
                scaleX, 0, 0, scaleY, -viewBox.X * scaleX, -viewBox.Y * scaleY);
            transform.Freeze();
            context.PushTransform(transform);
            DrawNode(root, context, SvgStyle.Default);
            context.Pop();
            context.Pop();
        }

        var rendered = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        rendered.Render(visual);
        rendered.Freeze();
        byte[] png = EncodePng(rendered);
        var bitmap = LoadBitmap(png);
        return new(bitmap, png, width, height);
    }

    private static SvgNode Parse(ReadOnlySpan<byte> source)
    {
        var settings = new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Prohibit,
            XmlResolver = null,
            IgnoreComments = true,
            IgnoreWhitespace = false,
            MaxCharactersInDocument = MaximumBytes,
            MaxCharactersFromEntities = 0
        };
        using var stream = new MemoryStream(source.ToArray(), writable: false);
        using var reader = XmlReader.Create(stream, settings);
        if (!reader.Read() || reader.NodeType != XmlNodeType.Element ||
            !reader.LocalName.Equals("svg", StringComparison.OrdinalIgnoreCase))
            throw new SafeSvgException("SVG 根元素必须是 svg");
        if (!string.IsNullOrEmpty(reader.NamespaceURI) &&
            !reader.NamespaceURI.Equals(SvgNamespace, StringComparison.Ordinal))
            throw new SafeSvgException("SVG 命名空间不受支持");

        int nodes = 0;
        return ReadNode(reader, 0, ref nodes);
    }

    private static SvgNode ReadNode(XmlReader reader, int depth, ref int nodes)
    {
        if (++nodes > MaximumNodes || depth > MaximumDepth)
            throw new SafeSvgException("SVG 节点数量或嵌套深度超过上限");

        string name = reader.LocalName.ToLowerInvariant();
        if (name is not ("svg" or "g" or "rect" or "circle" or "ellipse" or "line"
            or "polyline" or "polygon" or "path"))
            throw new SafeSvgException("SVG 包含不支持的元素：" + name);

        var attributes = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (reader.HasAttributes)
        {
            while (reader.MoveToNextAttribute())
            {
                if (reader.Prefix == "xmlns" || reader.Name == "xmlns")
                {
                    if (name != "svg" || reader.Value != SvgNamespace)
                        throw new SafeSvgException("SVG 命名空间不受支持");
                    continue;
                }
                if (!string.IsNullOrEmpty(reader.NamespaceURI))
                    throw new SafeSvgException("SVG 外部命名空间属性不受支持");
                string attribute = reader.LocalName.ToLowerInvariant();
                if (attribute.StartsWith("on", StringComparison.Ordinal) ||
                    attribute is "href" or "xlink:href" or "style" or "transform" or
                    "filter" or "mask" or "clip-path")
                    throw new SafeSvgException("SVG 属性不受支持：" + attribute);
                if (attribute is not ("width" or "height" or "viewbox" or "fill" or "stroke"
                    or "stroke-width" or "opacity" or "fill-opacity" or "stroke-opacity"
                    or "x" or "y" or "cx" or "cy" or "rx" or "ry" or "r"
                    or "x1" or "y1" or "x2" or "y2" or "points" or "d"))
                    throw new SafeSvgException("SVG 属性不受支持：" + attribute);
                if (!attributes.TryAdd(attribute, reader.Value))
                    throw new SafeSvgException("SVG 属性重复：" + attribute);
            }
            reader.MoveToElement();
        }

        var children = new List<SvgNode>();
        if (!reader.IsEmptyElement)
        {
            while (reader.Read())
            {
                if (reader.NodeType == XmlNodeType.EndElement) break;
                if (reader.NodeType == XmlNodeType.Element)
                    children.Add(ReadNode(reader, depth + 1, ref nodes));
                else if (reader.NodeType == XmlNodeType.Text &&
                    !string.IsNullOrWhiteSpace(reader.Value))
                    throw new SafeSvgException("SVG 不支持文本节点");
                else if (reader.NodeType is XmlNodeType.Entity or XmlNodeType.CDATA)
                    throw new SafeSvgException("SVG 文本节点不受支持");
            }
        }
        return new SvgNode(name, attributes, children);
    }

    private static (int Width, int Height, Rect ViewBox) Canvas(SvgNode root)
    {
        double width = Number(root, "width", 300);
        double height = Number(root, "height", 150);
        Rect viewBox;
        if (root.Attributes.TryGetValue("viewbox", out string? value))
        {
            double[] values = Numbers(value, 4);
            if (values.Length != 4 || values[2] <= 0 || values[3] <= 0)
                throw new SafeSvgException("SVG viewBox 无效");
            viewBox = new Rect(values[0], values[1], values[2], values[3]);
            if (!root.Attributes.ContainsKey("width")) width = values[2];
            if (!root.Attributes.ContainsKey("height")) height = values[3];
        }
        else viewBox = new Rect(0, 0, width, height);

        int pixelWidth = Dimension(width);
        int pixelHeight = Dimension(height);
        if ((long)pixelWidth * pixelHeight > MaximumPixels)
            throw new SafeSvgException("SVG 像素超过 1600 万上限");
        return (pixelWidth, pixelHeight, viewBox);
    }

    private static int Dimension(double value)
    {
        if (!double.IsFinite(value) || value <= 0 || value > MaximumDimension)
            throw new SafeSvgException("SVG 尺寸超过 4096 像素上限");
        return Math.Clamp((int)Math.Ceiling(value), 1, MaximumDimension);
    }

    private static void DrawNode(SvgNode node, DrawingContext context, SvgStyle inherited)
    {
        SvgStyle style = inherited.Apply(node.Attributes);
        switch (node.Name)
        {
            case "svg":
            case "g":
                foreach (SvgNode child in node.Children) DrawNode(child, context, style);
                return;
            case "rect":
                context.DrawRoundedRectangle(style.Fill, style.Pen,
                    new Rect(Number(node, "x"), Number(node, "y"),
                        Positive(node, "width"), Positive(node, "height")),
                    Math.Max(0, Number(node, "rx")), Math.Max(0, Number(node, "ry")));
                return;
            case "circle":
                double radius = Positive(node, "r");
                context.DrawEllipse(style.Fill, style.Pen,
                    new Point(Number(node, "cx"), Number(node, "cy")), radius, radius);
                return;
            case "ellipse":
                context.DrawEllipse(style.Fill, style.Pen,
                    new Point(Number(node, "cx"), Number(node, "cy")),
                    Positive(node, "rx"), Positive(node, "ry"));
                return;
            case "line":
                context.DrawLine(style.Pen ?? new Pen(Brushes.Transparent, 0),
                    new Point(Number(node, "x1"), Number(node, "y1")),
                    new Point(Number(node, "x2"), Number(node, "y2")));
                return;
            case "polyline":
            case "polygon":
                context.DrawGeometry(style.Fill,
                    style.Pen, Polyline(node, node.Name == "polygon"));
                return;
            case "path":
                context.DrawGeometry(style.Fill, style.Pen, Path(node));
                return;
        }
    }

    private static Geometry Polyline(SvgNode node, bool close)
    {
        double[] values = Numbers(Required(node, "points"), -1);
        if (values.Length < 4 || values.Length % 2 != 0)
            throw new SafeSvgException("SVG points 无效");
        var geometry = new StreamGeometry();
        using (StreamGeometryContext context = geometry.Open())
        {
            context.BeginFigure(new Point(values[0], values[1]), true, close);
            for (int i = 2; i < values.Length; i += 2)
                context.LineTo(new Point(values[i], values[i + 1]), true, false);
        }
        geometry.Freeze();
        return geometry;
    }

    private static Geometry Path(SvgNode node)
    {
        string value = Required(node, "d");
        if (value.Length > 16_384 || !PathCharacters.IsMatch(value))
            throw new SafeSvgException("SVG path 无效或过长");
        try
        {
            Geometry geometry = Geometry.Parse(value);
            geometry.Freeze();
            return geometry;
        }
        catch (FormatException error) { throw new SafeSvgException("SVG path 无效", error); }
    }

    private static double Number(SvgNode node, string name, double fallback = 0)
    {
        if (!node.Attributes.TryGetValue(name, out string? value)) return fallback;
        return ParseNumber(value);
    }

    private static double Positive(SvgNode node, string name)
    {
        double value = Number(node, name);
        if (!double.IsFinite(value) || value <= 0) throw new SafeSvgException("SVG 尺寸无效");
        return value;
    }

    private static string Required(SvgNode node, string name) =>
        node.Attributes.TryGetValue(name, out string? value) && value.Length > 0
            ? value : throw new SafeSvgException("SVG 缺少属性：" + name);

    private static double ParseNumber(string value)
    {
        value = value.Trim();
        if (value.EndsWith("px", StringComparison.OrdinalIgnoreCase)) value = value[..^2];
        if (!double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out double result) ||
            !double.IsFinite(result))
            throw new SafeSvgException("SVG 数值无效");
        return result;
    }

    private static double[] Numbers(string value, int required)
    {
        var output = new List<double>();
        int cursor = 0;
        while (cursor < value.Length)
        {
            while (cursor < value.Length && (char.IsWhiteSpace(value[cursor]) || value[cursor] == ',')) cursor++;
            if (cursor >= value.Length) break;
            int start = cursor;
            if (value[cursor] is '+' or '-') cursor++;
            while (cursor < value.Length && char.IsDigit(value[cursor])) cursor++;
            if (cursor < value.Length && value[cursor] == '.')
            {
                cursor++;
                while (cursor < value.Length && char.IsDigit(value[cursor])) cursor++;
            }
            if (cursor < value.Length && value[cursor] is 'e' or 'E')
            {
                cursor++;
                if (cursor < value.Length && value[cursor] is '+' or '-') cursor++;
                while (cursor < value.Length && char.IsDigit(value[cursor])) cursor++;
            }
            if (start == cursor) throw new SafeSvgException("SVG 数值列表无效");
            output.Add(ParseNumber(value[start..cursor]));
            if (output.Count > 2048) throw new SafeSvgException("SVG 坐标数量超过上限");
        }
        if (required > 0 && output.Count != required) throw new SafeSvgException("SVG 数值数量不正确");
        return output.ToArray();
    }

    private sealed record SvgNode(string Name, Dictionary<string, string> Attributes,
        List<SvgNode> Children);

    private sealed record SvgStyle(Brush? Fill, Pen? Pen, double Opacity,
        double FillOpacity, double StrokeOpacity)
    {
        internal static SvgStyle Default => new(Brushes.Black, null, 1, 1, 1);

        internal SvgStyle Apply(IReadOnlyDictionary<string, string> attributes)
        {
            double opacity = Factor(attributes, "opacity", Opacity);
            double fillOpacity = Factor(attributes, "fill-opacity", FillOpacity);
            double strokeOpacity = Factor(attributes, "stroke-opacity", StrokeOpacity);
            Brush? fill = attributes.TryGetValue("fill", out string? fillValue)
                ? Brush(fillValue, opacity * fillOpacity) : Fill;
            string strokeValue = attributes.TryGetValue("stroke", out string? value) ? value : "";
            Brush? stroke = attributes.ContainsKey("stroke")
                ? Brush(strokeValue, opacity * strokeOpacity) : Pen?.Brush;
            Pen? pen = stroke is null ? null : new Pen(stroke, Number(attributes, "stroke-width", 1));
            pen?.Freeze();
            return new(fill, pen, opacity, fillOpacity, strokeOpacity);
        }

        private static double Factor(IReadOnlyDictionary<string, string> attributes, string name, double fallback)
        {
            if (!attributes.TryGetValue(name, out string? value)) return fallback;
            double result = ParseNumber(value);
            if (result < 0 || result > 1) throw new SafeSvgException("SVG 透明度无效");
            return result;
        }

        private static Brush? Brush(string value, double opacity)
        {
            if (value.Trim().Equals("none", StringComparison.OrdinalIgnoreCase)) return null;
            if (value.Contains("url(", StringComparison.OrdinalIgnoreCase) ||
                value.Length > 64) throw new SafeSvgException("SVG 画刷不受支持");
            Color color;
            try
            {
                color = (Color)new ColorConverter().ConvertFromInvariantString(value.Trim())!;
            }
            catch (Exception error) when (error is FormatException or InvalidOperationException)
            {
                throw new SafeSvgException("SVG 颜色无效", error);
            }
            color.A = (byte)Math.Clamp((int)Math.Round(color.A * opacity), 0, 255);
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            return brush;
        }

        private static double Number(IReadOnlyDictionary<string, string> attributes,
            string name, double fallback)
        {
            return attributes.TryGetValue(name, out string? value) ? ParseNumber(value) : fallback;
        }
    }

    internal sealed class SafeSvgException(string message, Exception? inner = null) : Exception(message, inner);

    private static byte[] EncodePng(BitmapSource bitmap)
    {
        using var stream = new MemoryStream();
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        encoder.Save(stream);
        return stream.ToArray();
    }

    private static BitmapImage LoadBitmap(byte[] png)
    {
        using var stream = new MemoryStream(png, writable: false);
        var bitmap = new BitmapImage();
        bitmap.BeginInit();
        bitmap.CacheOption = BitmapCacheOption.OnLoad;
        bitmap.StreamSource = stream;
        bitmap.EndInit();
        bitmap.Freeze();
        return bitmap;
    }
}
