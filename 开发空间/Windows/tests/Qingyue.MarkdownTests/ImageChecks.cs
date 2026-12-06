using System.IO;
using System.Text;
using System.Windows.Controls;
using System.Windows.Documents;
using Qingyue.Windows;

internal static class ImageChecks
{
    private const string OnePixelPng =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

    // Regression: a long single-line data URI image after a table used to be
    // dropped from the reading document because the paragraph block did not
    // pass through the inline decorator. The image must still be materialized.
    public static void DataUriAfterTable()
    {
        string input = "| 名称 | 值 |\n| --- | --- |\n| 中文 | 1 |\n\n" +
            "以下为示意图。\n\n" +
            "![主要业务流转图](data:image/png;base64," + OnePixelPng + ")\n\n" +
            "结束。";
        var preview = new MarkdownPreview(input, 16, 680);
        int views = CountImageViews(preview.Document);
        Check(views == 1, "data URI image becomes an image block, got " + views);
        string visible = new TextRange(preview.Document.ContentStart, preview.Document.ContentEnd).Text;
        Check(visible.Contains("[图片：主要业务流转图]", StringComparison.Ordinal), "image alt caption is preserved");
        Check(!visible.Contains("iVBORw0KGgo", StringComparison.Ordinal), "base64 payload never leaks as text");
    }

    public static void LocalFileImage()
    {
        string root = Path.Combine(Path.GetTempPath(), "qy-img-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            string md = Path.Combine(root, "doc.md");
            File.WriteAllBytes(Path.Combine(root, "sample.png"), Convert.FromBase64String(OnePixelPng));
            string input = "本地图片：\n\n![示例图](sample.png)\n\n后续段落。";
            File.WriteAllText(md, input);
            var preview = new MarkdownPreview(input, 16, 680, md);
            int views = CountImageViews(preview.Document);
            Check(views == 1, "local image becomes an image block, got " + views);
            string visible = new TextRange(preview.Document.ContentStart, preview.Document.ContentEnd).Text;
            Check(visible.Contains("[图片：示例图]", StringComparison.Ordinal), "local image caption keeps alt text");
        }
        finally { try { Directory.Delete(root, true); } catch { } }
    }

    public static void FencedImageStaysLiteral()
    {
        string input = "```\n![不是图片](sample.png)\n```\n";
        var preview = new MarkdownPreview(input, 16, 680);
        int views = CountImageViews(preview.Document);
        Check(views == 0, "fenced image syntax stays literal");
    }


    private static int CountImageViews(FlowDocument document) =>
        document.Blocks.OfType<Paragraph>()
            .SelectMany(paragraph => paragraph.Inlines.OfType<InlineUIContainer>())
            .Count(container => container.Child is MarkdownImageView);

    private static void Check(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }
}
