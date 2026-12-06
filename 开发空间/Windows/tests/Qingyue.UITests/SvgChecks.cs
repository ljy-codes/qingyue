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
        check(Math.Abs(d.Width - 640) < .01 && Math.Abs(d.Height - 180) < .01, "SVG 逻辑尺寸 640×180");
        check(d.Alt == "合成流程图", "SVG alt 取自 title");
        check(d.Visual is Image { Source: BitmapImage bm } && bm.IsFrozen && bm.CacheOption == BitmapCacheOption.OnLoad && bm.UriSource is null && !bm.IsDownloading, "SVG Image 为可内嵌导出的冻结 BitmapImage");
        var canvas = d.Canvas;
        var rects = canvas.Children.OfType<Rectangle>().ToArray();
        check(rects.Length == 2, "SVG 渲染两个矩形");
        check(rects[0].Fill is SolidColorBrush b1 && b1.Color.ToString().Contains("EFF6FF"), "边界填充 #EFF6FF");
        check(rects[1].Fill is SolidColorBrush b2 && b2.Color.ToString().Contains("FFF5D6"), "注记填充 #FFF5D6");
        var texts = canvas.Children.OfType<TextBlock>().ToArray();
        check(texts.Length == 2 && texts[0].Text == "开始" && texts[1].Text == "完成", "SVG 文本标签开始/完成");
        var polys = canvas.Children.OfType<Polygon>().ToArray();
        check(polys.Any(p => p.Points.Any(pt => Math.Abs(pt.X - 425) < 2 && Math.Abs(pt.Y - 80) < 2)), "箭头端点≈(425,80)");
    }
}
