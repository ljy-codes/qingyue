using System.Windows.Documents;
using System.Windows.Threading;
using Qingyue.Core;

namespace Qingyue.Windows;

public sealed partial class RenderedReading
{
    private RichDocumentMap? richMap;

    internal void RevealDiagramSource(ReadingModel model, int start, int length)
    {
        if (richMap is null) return;
        foreach (var host in DiagramHosts(Document.Blocks).ToArray())
        {
            if (host.Tag is not ReadingBlock code || !MermaidBlock.IsMermaid(code) ||
                ReferenceEquals(host.NextBlock?.Tag, code) || start + length <= code.DisplayStart ||
                start >= code.DisplayStart + code.Text.Length) continue;
            var paragraph = new Paragraph(new Run(code.Text)) { Tag = code };
            StyleBlock(paragraph, code, Document.FontSize);
            host.SiblingBlocks!.InsertAfter(host, paragraph);
            richMap = new RichDocumentMap(Document, model);
        }

        static IEnumerable<BlockUIContainer> DiagramHosts(BlockCollection blocks)
        {
            foreach (var block in blocks)
            {
                if (block is BlockUIContainer ui) yield return ui;
                if (block is System.Windows.Documents.List list)
                    foreach (var item in list.ListItems)
                        foreach (var child in DiagramHosts(item.Blocks)) yield return child;
            }
        }
    }

    private RenderedReading(ReadingModel model, FlowDocument document)
    {
        Document = document;
        richMap = new RichDocumentMap(document, model);
    }

    internal static RenderedReading Markdown(ReadingModel model, string text, string? sourcePath,
        double fontSize, double readingWidth)
    {
        return Markdown(model, text, sourcePath,
            new ReadingPresentation("Microsoft YaHei UI", fontSize, 1.75, 13), readingWidth);
    }

    internal static RenderedReading Markdown(ReadingModel model, string text, string? sourcePath,
        ReadingPresentation presentation, double readingWidth)
    {
        var preview = new MarkdownPreview(text, presentation, readingWidth, sourcePath, includeDiagramSource: true);
        var document = preview.Document;
        preview.Document = new FlowDocument();
        return new RenderedReading(model, document);
    }

    /// <summary>
    /// Call from the WPF UI thread after parsing the original ReadingModel on a worker.
    /// Builds detached document state in dispatcher batches. The host publishes only
    /// the successfully returned result and owns request identity/progress/cancellation.
    /// </summary>
    public static async Task<RenderedReading> MarkdownAsync(ReadingModel model, string original,
        string? sourcePath, double fontSize, double readingWidth, CancellationToken token)
        => await MarkdownAsync(model, original, sourcePath,
            new ReadingPresentation("Microsoft YaHei UI", fontSize, 1.75, 13), readingWidth, token);

    public static async Task<RenderedReading> MarkdownAsync(ReadingModel model, string original,
        string? sourcePath, ReadingPresentation presentation, double readingWidth, CancellationToken token)
    {
        ArgumentNullException.ThrowIfNull(model);
        ArgumentNullException.ThrowIfNull(original);
        token.ThrowIfCancellationRequested();
        if (Thread.CurrentThread.GetApartmentState() != ApartmentState.STA ||
            SynchronizationContext.Current is not DispatcherSynchronizationContext)
            throw new InvalidOperationException("MarkdownAsync must be called on the WPF UI dispatcher.");
        var document = await MarkdownPreview.BuildDocumentAsync(model, original, sourcePath,
            presentation, readingWidth, token);
        token.ThrowIfCancellationRequested();
        var map = await RichDocumentMap.CreateAsync(document, model, token);
        token.ThrowIfCancellationRequested();
        return new RenderedReading(document, map);
    }

    private RenderedReading(FlowDocument document, RichDocumentMap map)
    {
        Document = document;
        richMap = map;
    }
}
