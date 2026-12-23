using System.IO;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Qingyue.Core;
using Qingyue.Windows;
using Path = System.IO.Path;

internal static class SvgRegressionChecks
{
    private const string Sample = "<svg width=\"1100\" height=\"500\" viewbox=\"0 0 1100 500\">\n" +
        "  <title>合成多行流程图</title>\n\n" +
        "          <rect class=\"diagram-boundary\" x=\"25\" y=\"35\" width=\"180\" height=\"48\"/>\n" +
        "          <text x=\"115\" y=\"65\" text-anchor=\"middle\">开始</text>\n\n" +
        "          <rect class=\"diagram-note\" x=\"740\" y=\"135\" width=\"250\" height=\"58\"/>\n" +
        "          <text x=\"865\" y=\"160\" text-anchor=\"middle\">完成</text>\n" +
        "</svg>";

    public static void CfFixture()
    {
        string path = Path.Combine(AppContext.BaseDirectory, "Fixtures", "cf.md");
        byte[] original = File.ReadAllBytes(path);
        Check(Convert.ToHexString(SHA256.HashData(original)).Equals("0178d5e5e4f7ac97747137c11f15aa04571a42d35a12d36e4ab86ef7f20bb3d4", StringComparison.OrdinalIgnoreCase), "cf fixture is byte-identical to reported document");
        string source = File.ReadAllText(path);
        var model = ReadingModel.Build(source, TextKind.Markdown);
        var svg = model.Blocks.Single(b => b.Text.Contains("<svg", StringComparison.OrdinalIgnoreCase));
        string raw = source.Substring(svg.SourceStart, svg.SourceLength);
        Check(raw.Contains("</svg>") && raw.Contains("</div>"), "one Core block contains the entire wrapped SVG");
        Check(SvgDiagram.TryParse(raw, out var diagram), "actual cf SVG parses");
        Check(diagram.Width == 1100 && diagram.Height == 500, "cf SVG natural size 1100×500");
        var shapes = Descendants(diagram.Canvas).ToArray();
        Check(shapes.OfType<Rectangle>().Count() == 11, "all 11 cf rectangles render");
        Check(shapes.OfType<TextBlock>().Count() == 18, "all 18 cf labels render");
        Check(shapes.OfType<System.Windows.Shapes.Path>().Count() == 22, "11 connectors and 11 marker paths render");
        Check(shapes.OfType<TextBlock>().Any(t => t.Text == "保存成功后刷新明细"), "last cf label survives blank lines");
        Check(shapes.OfType<Rectangle>().All(r => r.Stroke is SolidColorBrush b && b.Color == Color.FromRgb(0x52, 0x6b, 0x8b)), "cf outlines match Mac color #526B8B");
        var preview = new MarkdownPreview(source, 16, 680);
        var image = preview.Document.Blocks.OfType<BlockUIContainer>().Select(c => c.Child).OfType<Image>().Single();
        Check(image.Source is BitmapImage { IsFrozen: true, PixelWidth: 2200, PixelHeight: 1000 }, "cf image has decoded frozen 2× pixels");
        Check(AutomationProperties.GetName(image) == "新增查询配置明细与重复范围提示流程", "cf image has correct accessible title");
        Check(!Visible(preview).Contains("<svg") && !Visible(preview).Contains("diagram-call"), "SVG source does not leak as text");
        Check(Visible(preview).Contains("用户打开配置明细") && Visible(preview).Contains("3 重复范围提示与删除校验"), "surrounding cf paragraphs and headings remain visible");
        Check(File.ReadAllBytes(path).SequenceEqual(original), "rendering never rewrites the fixture");
    }

    public static void BlocksAndMapping()
    {
        foreach (string content in new[] { Sample, "<div class=\"flow-wrap\">\n\n" + Sample + "\n\n</div>" })
        foreach (string newline in new[] { "\n", "\r\n" })
        {
            string source = ("之前😀\n" + content + "\n\n## 之后\n正文。").Replace("\n", newline);
            var model = ReadingModel.Build(source, TextKind.Markdown);
            var svg = model.Blocks.Single(b => b.Text.Contains("<svg"));
            Check(source.Substring(svg.SourceStart, svg.SourceLength).Contains("</svg>"), "SVG block includes closing tag for LF/CRLF");
            Check(model.Blocks.Count == 4, "text before SVG, whole SVG, heading and body are separate blocks");
            int previous = -1;
            for (int offset = 0; offset <= source.Length; offset++)
            {
                int display = model.SourceToDisplay(offset);
                Check(display >= previous, "SVG source mapping remains monotone"); previous = display;
            }
            var preview = new MarkdownPreview(source, 16, 680);
            Check(preview.Document.Blocks.OfType<BlockUIContainer>().Count() == 1, "multiline bare/wrapped SVG materializes exactly once");
            var rendered = RenderedReading.Markdown(model, source, null, 16, 680);
            Check(rendered.OffsetAt(rendered.PointerAt(svg.DisplayStart)) == svg.DisplayStart, "SVG block participates in source navigation");
        }
    }

    public static void LiteralCode()
    {
        foreach (string source in new[] { "```html\n" + Sample + "\n```", string.Join("\n", Sample.Split('\n').Select(l => "    " + l)) })
        {
            var preview = new MarkdownPreview(source, 16, 680);
            Check(!preview.Document.Blocks.OfType<BlockUIContainer>().Any(), "fenced/indented SVG stays literal");
            Check(Visible(preview).Contains("<svg"), "literal SVG source is retained");
        }
        var incomplete = new MarkdownPreview("<svg width=\"1100\" height=\"500\">\n\n之后", 16, 680);
        Check(!incomplete.Document.Blocks.OfType<BlockUIContainer>().Any() && Visible(incomplete).Contains("之后"), "incomplete SVG does not swallow later text");
    }

    public static void LimitsAndFallback()
    {
        foreach (string source in new[]
        {
            Sample.Replace("<title>", "<script>bad()</script><title>"),
            Sample.Replace("<title>", "<image href=\"https://invalid.test/a.png\"/><title>"),
            Sample.Replace("width=\"1100\"", "width=\"100000\""),
            Sample.Replace("height=\"500\"", "height=\"4000\""),
            Sample.Replace("<title>", "<!DOCTYPE svg><title>"),
            Sample.Replace("<title>", "<![CDATA[bad]]><title>"),
            Sample.Replace("<title>", "<!--unclosed comment<title>"),
            Sample.Replace("<title>", "<style>@import url(https://invalid.test/a.css);</style><title>"),
            Sample.Replace("<title>", "<style>.a { fill: url(https://invalid.test/a); }</style><title>"),
            Sample.Replace("<title>", "<style><rect/></style><title>"),
            Sample.Replace("<title>", "<g onload=\"bad()\"/><title>"),
            Sample.Replace("<title>", "<g fill=\"url(https://invalid.test/a)\"/><title>")
        })
        {
            Check(!SvgDiagram.TryParse(source, out _), "unsafe, oversized or unsupported SVG is rejected");
            var preview = new MarkdownPreview(source, 16, 680);
            Check(!preview.Document.Blocks.OfType<BlockUIContainer>().Any() && Visible(preview).Contains("以下保留源码") && Visible(preview).Contains("<svg"), "rejected SVG preserves source with visible notice");
        }
        string small = Sample.Replace("1100", "110").Replace("500", "50");
        var countLimited = new MarkdownPreview(string.Join("\n\n", Enumerable.Repeat(small, 13)), 16, 680);
        Check(countLimited.Document.Blocks.OfType<BlockUIContainer>().Count() == 12 && Visible(countLimited).Contains("以下保留源码"), "document limit is 12 SVGs with source fallback");
        var pixelLimited = new MarkdownPreview(string.Join("\n\n", Enumerable.Repeat(Sample, 8)), 16, 680);
        Check(pixelLimited.Document.Blocks.OfType<BlockUIContainer>().Count() == 7 && Visible(pixelLimited).Contains("以下保留源码"), "document limit is 16 million decoded SVG pixels");
        string nodes = "<svg width=\"10\" height=\"10\">" + string.Concat(Enumerable.Repeat("<rect width=\"1\" height=\"1\"/>", 2001)) + "</svg>";
        Check(!SvgDiagram.TryParse(nodes, out _), "SVG node count is bounded");
        Check(!SvgDiagram.TryParse(Sample.Replace("<title>", new string(' ', 256_000) + "<title>"), out _), "SVG source bytes are bounded");
    }

    public static void StyledCommentsAndTallDiagram()
    {
        const string styled = """
            <svg width="1170" height="1130" viewBox="0 0 1170 1130" xmlns="http://www.w3.org/2000/svg" role="img" aria-labelledby="t1">
              <title id="t1">纵向流程图样式与注释回归</title>
              <style>
                text { fill: #dce0df; font: 14px "Microsoft YaHei", "PingFang SC", sans-serif; }
                .diagram-box { fill: #242a2b; stroke: #424b4c; stroke-width: 1; }
                .diagram-dash { fill: none; stroke: #d5c39d; stroke-width: 1; stroke-dasharray: 5 4; }
                .diagram-arrow { fill: #b0b9b8; stroke: none; }
                .diagram-label { fill: #d5c39d; font-size: 13px; font-weight: 700; paint-order: stroke; stroke: #1c2122; stroke-width: 3px; stroke-linejoin: round; }
              </style>
              <rect x="0" y="0" width="1170" height="1130" fill="#1c2122"/>
              <defs>
                <marker id="q-arrow" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
                  <path d="M 0 1 L 10 5 L 0 9 z" class="diagram-arrow"/>
                </marker>
              </defs>

              <!-- 分区注释：不应阻断解析，也不应出现在正文中 -->
              <rect class="diagram-box" x="100" y="40" width="320" height="60" rx="4"/>
              <text x="260" y="75" text-anchor="middle">入口校验</text>

              <path class="diagram-dash" d="M 260 100 L 260 220" marker-end="url(#q-arrow)"/>
              <text x="276" y="165" class="diagram-label">虚线分支</text>
            </svg>
            """;
        Check(SvgDiagram.TryParse(styled, out var diagram), "styled tall SVG with XML comments parses");
        Check(diagram.Width == 1170 && diagram.Height == 1130, "tall SVG preserves natural size 1170x1130");
        Check(diagram.Visual is Image { Source: BitmapImage bm } && bm.IsFrozen &&
            bm.PixelWidth > 1500 && (long)bm.PixelWidth * bm.PixelHeight <= 4_000_000,
            "tall SVG scales smoothly within 4M pixel cap");
        var nodes = Descendants(diagram.Canvas).ToArray();
        var rects = nodes.OfType<Rectangle>().ToArray();
        Check(rects.Length == 2, "background and diagram box render");
        Check(rects[1].Fill is SolidColorBrush fill && fill.Color == Color.FromRgb(0x24, 0x2a, 0x2b), "CSS class fill applies to rect");
        Check(rects[1].Stroke is SolidColorBrush stroke && stroke.Color == Color.FromRgb(0x42, 0x4b, 0x4c), "CSS class stroke applies to rect");
        var paths = nodes.OfType<System.Windows.Shapes.Path>().ToArray();
        Check(paths.Length == 2, "connector and marker arrow render");
        Check(paths[0].StrokeDashArray is { Count: 2 }, "CSS stroke-dasharray applies to path");
        Check(paths[1].Fill is SolidColorBrush arrowFill && arrowFill.Color == Color.FromRgb(0xb0, 0xb9, 0xb8),
            "explicit <style> .diagram-arrow overrides built-in fallback color");
        var texts = nodes.OfType<TextBlock>().ToArray();
        Check(texts.Length == 2, "both SVG labels render without comment leakage");
        Check(texts[0].Foreground is SolidColorBrush tf0 && tf0.Color == Color.FromRgb(0xdc, 0xe0, 0xdf) && Math.Abs(texts[0].FontSize - 14) < .01,
            "CSS text tag rule applies font shorthand and fill");
        Check(texts[1].Foreground is SolidColorBrush tf1 && tf1.Color == Color.FromRgb(0xd5, 0xc3, 0x9d) &&
            Math.Abs(texts[1].FontSize - 13) < .01 && texts[1].FontWeight == FontWeights.Bold,
            "CSS .diagram-label class overrides text fill, px font-size and numeric weight");
        var preview = new MarkdownPreview(styled, 16, 680);
        Check(preview.Document.Blocks.OfType<BlockUIContainer>().Count() == 1 && !Visible(preview).Contains("分区注释"),
            "MarkdownPreview renders styled SVG cleanly without leaking comments");
    }

    public static void ResponsiveLayout()
    {
        var preview = new MarkdownPreview(Sample, 16, 680);
        var window = new Window { Width = 940, Height = 700, Content = preview, ShowInTaskbar = false, WindowStartupLocation = WindowStartupLocation.Manual, Left = 0, Top = 0 };
        try
        {
            window.Show(); Pump();
            var image = (Image)preview.Document.Blocks.OfType<BlockUIContainer>().Single().Child;
            Check(image.ActualWidth > 500 && image.ActualWidth <= 680, "wide preview fits reading width");
            Check(Math.Abs(image.ActualHeight / image.ActualWidth - 500.0 / 1100) < .01, "wide SVG keeps aspect ratio");
            var source = image.Source;
            window.Width = 440; Pump();
            double narrow = image.ActualWidth;
            Check(narrow > 100 && narrow <= 392, "narrow preview shrinks SVG to viewport");
            Check(Math.Abs(image.ActualHeight / image.ActualWidth - 500.0 / 1100) < .01, "narrow SVG keeps aspect ratio");
            var bounds = image.TransformToAncestor(preview).TransformBounds(new Rect(0, 0, image.ActualWidth, image.ActualHeight));
            Check(bounds.Left >= 0 && bounds.Right <= preview.ActualWidth, "narrow SVG right and left edges stay inside viewport");
            window.Width = 1000; Pump();
            Check(image.ActualWidth > narrow && image.ActualWidth <= 680 && ReferenceEquals(source, image.Source), "resize restores size without decoding pixels again");
        }
        finally { window.Close(); Pump(); }
    }

    public static void Audit(string sourcePath, string outputDirectory)
    {
        Directory.CreateDirectory(outputDirectory);
        string source = File.ReadAllText(sourcePath);
        var model = ReadingModel.Build(source, TextKind.Markdown);
        var block = model.Blocks.Single(b => b.Text.Contains("<svg"));
        Check(SvgDiagram.TryParse(source.Substring(block.SourceStart, block.SourceLength), out var diagram), "audit SVG parse");
        Save((BitmapSource)((Image)diagram.Visual).Source, Path.Combine(outputDirectory, "cf-svg-natural.png"));
        var preview = new MarkdownPreview(source, 16, 680);
        var window = new Window { Width = 1000, Height = 800, Content = preview, Title = "轻阅 · cf.md SVG 验证", ShowInTaskbar = false };
        try
        {
            window.Show(); Pump();
            var host = preview.Document.Blocks.OfType<BlockUIContainer>().Single();
            host.BringIntoView(); Pump();
            SaveVisual(window, Path.Combine(outputDirectory, "cf-preview-wide.png"));
            window.Width = 500; Pump(); host.BringIntoView(); Pump();
            SaveVisual(window, Path.Combine(outputDirectory, "cf-preview-narrow.png"));
            var image = (Image)host.Child;
            Console.WriteLine($"SVG_AUDIT natural={diagram.Width}x{diagram.Height}; labels={Descendants(diagram.Canvas).OfType<TextBlock>().Count()}; rectangles={Descendants(diagram.Canvas).OfType<Rectangle>().Count()}; image={image.ActualWidth:0.##}x{image.ActualHeight:0.##}; sourceTag={host.Tag is ReadingBlock}");
        }
        finally { window.Close(); Pump(); }
    }

    private static void SaveVisual(FrameworkElement element, string path)
    {
        var bitmap = new RenderTargetBitmap((int)element.ActualWidth, (int)element.ActualHeight, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(element); Save(bitmap, path);
    }
    private static void Save(BitmapSource bitmap, string path)
    {
        var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using var output = File.Create(path); encoder.Save(output);
    }
    private static void Pump()
    {
        var frame = new DispatcherFrame();
        Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.ApplicationIdle, new Action(() => frame.Continue = false));
        Dispatcher.PushFrame(frame);
    }
    private static IEnumerable<UIElement> Descendants(Canvas canvas)
    {
        foreach (UIElement child in canvas.Children)
        { yield return child; if (child is Canvas nested) foreach (var descendant in Descendants(nested)) yield return descendant; }
    }
    private static string Visible(MarkdownPreview preview) => new TextRange(preview.Document.ContentStart, preview.Document.ContentEnd).Text;
    private static void Check(bool valid, string message) { if (!valid) throw new InvalidOperationException(message); }
}
