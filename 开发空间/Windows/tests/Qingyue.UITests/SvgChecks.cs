using System.IO;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using Qingyue.Windows;

internal static class SvgChecks
{
    public static void Run(Action<bool, string> check)
    {
        const string sample = "<div class=\"flow-wrap\"><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"640\" height=\"180\" viewbox=\"0 0 640 180\"><title>合成流程图</title><defs><marker id=\"arrow\" markerwidth=\"8\" markerheight=\"8\" refx=\"7\" refy=\"4\" orient=\"auto\"><path class=\"diagram-arrow\" d=\"M0,0 L8,4 L0,8 Z\"/></marker></defs><rect class=\"diagram-boundary\" x=\"20\" y=\"45\" width=\"200\" height=\"70\" rx=\"5\"/><text x=\"120\" y=\"85\" text-anchor=\"middle\">开始</text><path class=\"diagram-call\" d=\"M220 80 H425\" marker-end=\"url(#arrow)\"/><rect class=\"diagram-note\" x=\"440\" y=\"45\" width=\"180\" height=\"70\" rx=\"5\"/><text x=\"530\" y=\"85\" text-anchor=\"middle\">完成</text></svg></div>";
        check(SvgDiagram.TryParse(sample, out var d), "SVG 受限样本可解析");
        foreach (var background in new[] { "#1c2122", "#ffffff" })
        {
            string svg = $"<svg width='120' height='60'><rect width='120' height='60' fill='{background}'/><rect x='8' y='8' width='104' height='44' fill='#242a2b'/></svg>";
            check(SvgDiagram.TryParse(svg, out var diagram), $"SVG {background} 背景可解析");
            var image = (Image)diagram.Visual;
            image.Resources["ReaderIsDark"] = false;
            var original = image.Source;
            image.Resources["ReaderIsDark"] = true;
            check(ReferenceEquals(image.Source, original) == (background == "#1c2122"),
                $"SVG 深色主题保留暗底原图，仅转换亮底图 ({background})");
            image.Resources["ReaderIsDark"] = false;
            check(ReferenceEquals(image.Source, original), "SVG 切回浅色主题恢复原图");
        }
        check(Math.Abs(d.Width - 640) < .01 && Math.Abs(d.Height - 180) < .01, "SVG 逻辑尺寸 640×180");
        check(d.Alt == "合成流程图", "SVG alt 取自 title");
        check(d.Visual is Image { Source: BitmapImage bm } && bm.IsFrozen && bm.CacheOption == BitmapCacheOption.OnLoad && bm.UriSource is null && !bm.IsDownloading, "SVG Image 为可内嵌导出的冻结 BitmapImage");
        var canvas = d.Canvas;
        var children = Descendants(canvas).ToArray();
        var rects = children.OfType<Rectangle>().ToArray();
        check(rects.Length == 2, "SVG 渲染两个矩形");
        check(rects[0].Fill is SolidColorBrush b1 && b1.Color.ToString().Contains("EFF6FF"), "边界填充 #EFF6FF");
        check(rects[1].Fill is SolidColorBrush b2 && b2.Color.ToString().Contains("FFF5D6"), "注记填充 #FFF5D6");
        var texts = children.OfType<TextBlock>().ToArray();
        check(texts.Length == 2 && texts[0].Text == "开始" && texts[1].Text == "完成", "SVG 文本标签开始/完成");
        check(texts.All(t => t.FontSize == 16), "SVG 默认文字 16px 与 Mac 一致");
        check(rects.All(r => r.Stroke is SolidColorBrush stroke && stroke.Color == Color.FromRgb(0x52, 0x6b, 0x8b)), "SVG 轮廓 #526B8B 与 Mac 一致");
        var arrows = children.OfType<System.Windows.Shapes.Path>().Where(p => Math.Abs(p.Data.Bounds.Width - 8) < .01).ToArray();
        check(arrows.Any(p =>
        {
            var tip = p.TransformToAncestor(canvas).Transform(new Point(8, 4));
            return Math.Abs(tip.X - 425) < 2 && Math.Abs(tip.Y - 80) < 2;
        }), "箭头按 marker 引用、refX/refY 与线宽定位≈(425,80)");
        var preview = new MarkdownPreview(sample, 16, 680);
        var exported = ReadingHtmlExport.CreateDocument(preview, "SVG 合成测试");
        check(exported is { EmbeddedImages: 1, OmittedImages: 0 } &&
            exported.Html.Contains("data:image/png;base64,") && exported.Html.Contains("合成流程图"),
            "SVG 经真实 Markdown 与 HTML 导出管线内嵌为 PNG 并保留 alt");
        string fixture = System.IO.Path.Combine(AppContext.BaseDirectory, "Fixtures", "cf.md");
        byte[] before = File.ReadAllBytes(fixture);
        var cfPreview = new MarkdownPreview(File.ReadAllText(fixture), 16, 680);
        var cfExport = ReadingHtmlExport.CreateDocument(cfPreview, "cf.md");
        check(cfExport is { EmbeddedImages: 1, OmittedImages: 0 } &&
            cfExport.Html.Contains("data:image/png;base64,") &&
            cfExport.Html.Contains("新增查询配置明细与重复范围提示流程") &&
            !cfExport.Html.Contains("diagram-call") && !cfExport.Html.Contains("&lt;svg"),
            "真实 cf.md 经 HTML 导出恰好内嵌一张流程图且保留中文 alt");
        check(File.ReadAllBytes(fixture).SequenceEqual(before), "cf.md 渲染与导出不改写测试副本");
        var cfImage = cfPreview.Document.Blocks.OfType<System.Windows.Documents.BlockUIContainer>()
            .Select(block => block.Child).OfType<Image>().Single();
        var existingWindows = Application.Current.Windows.Cast<Window>().ToArray();
        cfImage.ContextMenu!.Items.OfType<MenuItem>().Single(item => Equals(item.Header, "放大图片"))
            .RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
        var viewer = Application.Current.Windows.Cast<Window>().Except(existingWindows).Single();
        try
        {
            check(viewer.IsVisible && viewer.Title == "新增查询配置明细与重复范围提示流程",
                "cf.md 流程图通过实际放大入口打开独立原图查看窗口");
        }
        finally { viewer.Close(); }
    }

    private static IEnumerable<UIElement> Descendants(Canvas canvas)
    {
        foreach (UIElement child in canvas.Children)
        {
            yield return child;
            if (child is Canvas nested)
                foreach (var descendant in Descendants(nested)) yield return descendant;
        }
    }
}
