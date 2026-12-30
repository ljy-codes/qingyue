using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;
using DocumentList = System.Windows.Documents.List;

namespace Qingyue.Windows;

/// <summary>
/// An independent, read-only Markdown pane. Creates only local document/control state:
/// no navigation, remote media, preferences, source edits, timers, or application events.
/// Construct and Update on the WPF UI thread; the host owns update debouncing.
/// Source/display navigation continues to use the separate, unmodified RenderedReading map.
/// </summary>
public sealed class MarkdownPreview : RichTextBox
{
    private const int SynchronousPreviewCharacterLimit = 32_000;
    private double readingWidth;
    private ReadingPresentation presentation;
    private readonly string? sourcePath;
    private readonly bool includeDiagramSource;
    private string? renderedText;

    public MarkdownPreview(string text, double fontSize, double readingWidth, string? sourcePath = null,
        bool includeDiagramSource = false)
        : this(new ReadingPresentation("Microsoft YaHei UI", fontSize, 1.75, 13),
            readingWidth, sourcePath, includeDiagramSource)
    {
        Update(text);
    }

    public MarkdownPreview(string text, ReadingPresentation presentation, double readingWidth,
        string? sourcePath = null, bool includeDiagramSource = false)
        : this(presentation, readingWidth, sourcePath, includeDiagramSource)
    {
        Update(text);
    }

    /// <summary>
    /// Small text-only Markdown is cheap enough to build before the split pane is
    /// shown. Documents with images or more text stay on the cancellable async path
    /// so opening a large file never blocks the dispatcher.
    /// </summary>
    internal static bool CanBuildSynchronously(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        return text.Length <= SynchronousPreviewCharacterLimit &&
            MarkdownImages.Extract(text).References.Count == 0;
    }

    private MarkdownPreview(ReadingPresentation value, double readingWidth, string? sourcePath,
        bool includeDiagramSource)
    {
        presentation = value.Normalize();
        double fontSize = presentation.FontSize;
        if (!double.IsFinite(fontSize) || fontSize <= 0) throw new ArgumentOutOfRangeException(nameof(fontSize));
        if (!double.IsFinite(readingWidth) || readingWidth <= 0) throw new ArgumentOutOfRangeException(nameof(readingWidth));
        this.readingWidth = readingWidth;
        this.sourcePath = sourcePath;
        this.includeDiagramSource = includeDiagramSource;
        FontSize = fontSize;
        FontFamily = new FontFamily(presentation.FontFamily);
        IsReadOnly = true;
        IsUndoEnabled = false;
        IsDocumentEnabled = false;
        BorderThickness = new Thickness(0);
        // The RichTextBox template also applies control Padding outside PagePadding.
        // Keep the gutter in the document once, including after WPF's load transfer.
        Padding = new Thickness(0);
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled;
        SetResourceReference(BackgroundProperty, "EditorBrush");
        SetResourceReference(ForegroundProperty, "TextBrush");
        AutomationProperties.SetName(this, "Markdown 格式预览");
        SizeChanged += (_, _) => UpdatePadding();
        Loaded += (_, _) => UpdatePadding();
    }

    /// <summary>
    /// Synchronously replaces the preview; recoverable parsing/formatting failures show the
    /// original text. Null arguments and calls outside the UI thread remain contract errors.
    /// </summary>
    public void Update(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        VerifyAccess();
        if (string.Equals(text, renderedText, StringComparison.Ordinal)) return;
        Update(text, BuildDocument);
    }

    /// <summary>
    /// Reflow the existing document and synchronize local type styles without
    /// rebuilding text, images or selection. Later Update(text) uses these settings.
    /// </summary>
    public void UpdatePresentation(double fontSize, double readingWidth)
        => UpdatePresentation(new ReadingPresentation(
            "Microsoft YaHei UI", fontSize, 1.75, 13), readingWidth);

    public void UpdatePresentation(ReadingPresentation value, double readingWidth)
    {
        VerifyAccess();
        if (!double.IsFinite(value.FontSize) || value.FontSize <= 0)
            throw new ArgumentOutOfRangeException(nameof(value));
        if (!double.IsFinite(readingWidth) || readingWidth <= 0)
            throw new ArgumentOutOfRangeException(nameof(readingWidth));
        this.readingWidth = readingWidth;
        presentation = value.Normalize();
        RenderedReading.ApplyPresentation(this, presentation, readingWidth);
    }

    // Keep failure handling at the document-building boundary; the delegate also lets the
    // independent harness reproduce parser timeouts without mutating shared parser state.
    internal void Update(string text, Func<string, FlowDocument> buildDocument)
    {
        ArgumentNullException.ThrowIfNull(text);
        ArgumentNullException.ThrowIfNull(buildDocument);
        VerifyAccess();
        FlowDocument document;
        bool formatted = false;
        try { document = buildDocument(text); formatted = true; }
        catch (Exception error) when (error is RegexMatchTimeoutException or ArgumentException or
            FormatException or OverflowException or InvalidOperationException or IndexOutOfRangeException)
        {
            // Keep the current edit readable even if formatting fails. Image destinations,
            // especially long data URIs, must never become hundreds of thousands of glyphs.
            string safeText = MarkdownImages.Extract(text).FallbackText(text);
            document = new FlowDocument(new Paragraph(new Run(safeText)) { Margin = new Thickness(0) })
            {
                FontFamily = FontFamily, FontSize = FontSize, LineHeight = FontSize * presentation.LineHeight,
                ColumnWidth = double.PositiveInfinity, TextAlignment = TextAlignment.Left
            };
            document.SetResourceReference(FlowDocument.ForegroundProperty, "TextBrush");
        }
        Document = document;
        // Do not cache a transient parser fallback: a later identical update can recover.
        renderedText = formatted ? text : null;
        IsDocumentEnabled = document.Blocks.OfType<BlockUIContainer>().Any() || HasImages(document)
            || document.Blocks.OfType<Paragraph>().Any(p => p.Inlines.OfType<Hyperlink>().Any());
        UpdatePadding();
    }

    private FlowDocument BuildDocument(string text)
    {
        var prepared = Prepare(text, null, CancellationToken.None);
        var document = CreateDocument();
        foreach (var _ in BuildBlocks(document, prepared, CancellationToken.None)) { }
        return document;
    }

    internal static async Task<FlowDocument> BuildDocumentAsync(ReadingModel model, string text,
        string? sourcePath, double fontSize, double readingWidth, CancellationToken token)
        => await BuildDocumentAsync(model, text, sourcePath,
            new ReadingPresentation("Microsoft YaHei UI", fontSize, 1.75, 13), readingWidth, token);

    internal static async Task<FlowDocument> BuildDocumentAsync(ReadingModel model, string text,
        string? sourcePath, ReadingPresentation presentation, double readingWidth, CancellationToken token)
    {
        var builder = new MarkdownPreview(presentation, readingWidth, sourcePath, includeDiagramSource: true);
        // No WPF object escapes to the worker. Only the image projection and pure
        // ReadingModel parsing run there; the original model is supplied by the host.
        await Dispatcher.Yield(DispatcherPriority.Background);
        token.ThrowIfCancellationRequested();
        var prepared = await Task.Run(() => Prepare(text, model, token), token);
        token.ThrowIfCancellationRequested();
        var document = builder.CreateDocument();
        var elapsed = System.Diagnostics.Stopwatch.StartNew();
        int blocks = 0;
        foreach (var _ in builder.BuildBlocks(document, prepared, token))
        {
            if (++blocks % 16 != 0 && elapsed.ElapsedMilliseconds < 8) continue;
            await Dispatcher.Yield(DispatcherPriority.Background);
            token.ThrowIfCancellationRequested();
            elapsed.Restart();
        }
        token.ThrowIfCancellationRequested();
        return document;
    }

    private sealed record PreparedMarkdown(MarkdownImages Images, ReadingModel Model,
        IReadOnlyDictionary<int, ReadingBlock>? SourceBlocks);

    private static PreparedMarkdown Prepare(string text, ReadingModel? originalModel, CancellationToken token)
    {
        // Extract destinations before Core's length fallback, so a long embedded PNG is
        // represented by a short private token, never by hundreds of thousands of text glyphs.
        var images = MarkdownImages.Extract(text, token);
        token.ThrowIfCancellationRequested();
        var model = images.References.Count == 0 && originalModel is not null
            ? originalModel : ReadingModel.Build(images.Text, TextKind.Markdown);
        token.ThrowIfCancellationRequested();
        // Navigation belongs to the host's original model, whose image labels have the
        // real alt length. Private image tokens are only used to construct the document.
        IReadOnlyDictionary<int, ReadingBlock>? sourceBlocks = null;
        if (images.References.Count > 0)
        {
            try { sourceBlocks = (originalModel ?? ReadingModel.Build(text, TextKind.Markdown)).Blocks.ToDictionary(b => b.SourceStart); }
            catch (RegexMatchTimeoutException) { /* Keep the safe projected rendering. */ }
        }
        token.ThrowIfCancellationRequested();
        MermaidBlock.Preload(model, token);
        return new(images, model, sourceBlocks);
    }

    private FlowDocument CreateDocument()
    {
        var document = new FlowDocument
        {
            FontFamily = FontFamily, FontSize = FontSize, LineHeight = FontSize * presentation.LineHeight,
            ColumnWidth = double.PositiveInfinity, TextAlignment = TextAlignment.Left,
            PagePadding = new Thickness(36, 28, 36, 60)
        };
        document.SetResourceReference(FlowDocument.ForegroundProperty, "TextBrush");
        return document;
    }

    private IEnumerable<int> BuildBlocks(FlowDocument document, PreparedMarkdown prepared, CancellationToken token)
    {
        var (images, model, sourceBlocks) = prepared;
        string projected = images.Text;
        var diagramBudget = new MermaidBlock.Budget();
        var svgBudget = new SvgDiagram.Budget();
        var lists = new List<DocumentList>();
        int displayStart = 0;
        var notes = new Dictionary<string, Paragraph>();
        int highlightBudget = 8_000;
        for (int i = 0; i < model.Blocks.Count; i++)
        {
            token.ThrowIfCancellationRequested();
            var parsedBlock = model.Blocks[i];
            var block = images.OriginalRange(parsedBlock) with
            {
                Text = images.RestoreLabels(parsedBlock.Text), DisplayStart = displayStart
            };
            if (sourceBlocks?.TryGetValue(block.SourceStart, out var original) == true &&
                original.Kind == block.Kind && original.SourceLength == block.SourceLength)
                block = original;
            displayStart = block.DisplayStart + block.Text.Length + 1;
            string source = projected.Substring(parsedBlock.SourceStart, parsedBlock.SourceLength).TrimEnd('\r', '\n').ReplaceLineEndings("\n");
            BlockCollection container = document.Blocks;
            string? literalPrefix = null;
            bool svgBlock = block.Kind == ReadingBlockKind.Paragraph &&
                (source.TrimStart().StartsWith("<svg", StringComparison.OrdinalIgnoreCase) ||
                 source.TrimStart().StartsWith("<div", StringComparison.OrdinalIgnoreCase)) &&
                source.Contains("</svg", StringComparison.OrdinalIgnoreCase);
            if (svgBlock)
            {
                if (SvgDiagram.TryParse(source, out var svgDiagram, svgBudget))
                {
                    var host = new BlockUIContainer(svgDiagram.Visual) { Tag = block, Margin = new Thickness(0, 10, 0, 10) };
                    AutomationProperties.SetName(host, svgDiagram.Alt);
                    container.Add(host);
                }
                else
                {
                    // A rejected or over-budget diagram keeps its original source.
                    // Do not let the inline Markdown parser rewrite SVG syntax.
                    container.Add(new Paragraph(new Run("〔SVG 图表不支持、损坏或超限；以下保留源码〕\n" + source))
                    {
                        Tag = block, FontFamily = new FontFamily("Consolas, Microsoft YaHei UI"),
                        FontSize = Math.Max(11, FontSize * .9), Margin = new Thickness(0, 10, 0, 10)
                    });
                }
                lists.Clear();
                continue;
            }
            if (block.Kind == ReadingBlockKind.ListItem)
            {
                int depth = Math.Clamp(block.Level, 0, lists.Count);
                if (lists.Count > depth + 1) lists.RemoveRange(depth + 1, lists.Count - depth - 1);
                var marker = MarkdownSyntax.ListPattern.Match(source);
                var body = source[marker.Length..];
                bool task = TaskPattern.IsMatch(body);
                var markerText = marker.ValueSpan.TrimStart();
                bool ordered = markerText.Length > 0 && char.IsAsciiDigit(markerText[0]);
                int number = 1;
                int digitEnd = ordered ? markerText.IndexOfAny('.', ')') : -1;
                bool literalNumber = ordered && (digitEnd <= 0 ||
                    !int.TryParse(markerText[..digitEnd], NumberStyles.None, CultureInfo.InvariantCulture, out number) ||
                    number < 1);
                // WPF StartIndex requires a positive int. Preserve zero literally.
                if (literalNumber) literalPrefix = marker.Value.TrimStart();
                var style = task || literalNumber ? TextMarkerStyle.None : ordered ? TextMarkerStyle.Decimal :
                    (depth % 3) switch { 0 => TextMarkerStyle.Disc, 1 => TextMarkerStyle.Circle, _ => TextMarkerStyle.Box };
                DocumentList? list = depth < lists.Count ? lists[depth] : null;
                if (list is null || list.MarkerStyle != style || literalNumber ||
                    ordered && number != (long)list.StartIndex + list.ListItems.Count)
                {
                    list = new DocumentList
                    {
                        MarkerStyle = style, StartIndex = literalNumber ? 1 : number, MarkerOffset = 6,
                        Margin = new Thickness(24, 0, 0, 8), Padding = new Thickness(0)
                    };
                    var parent = depth == 0 ? document.Blocks : lists[depth - 1].ListItems.LastListItem!.Blocks;
                    parent.Add(list);
                    if (depth < lists.Count) lists[depth] = list;
                    else lists.Add(list);
                }
                var item = new ListItem();
                list.ListItems.Add(item);
                container = item.Blocks;
            }
            else if (model.ListContainerLevels.TryGetValue(parsedBlock.SourceStart, out int containerLevel) &&
                containerLevel < lists.Count)
            {
                if (lists.Count > containerLevel + 1)
                    lists.RemoveRange(containerLevel + 1, lists.Count - containerLevel - 1);
                container = lists[containerLevel].ListItems.LastListItem!.Blocks;
            }
            else lists.Clear();
            var paragraph = new Paragraph(new Run(block.Text))
            { Tag = block, Margin = new Thickness(0, 0, 0, 13) };
            container.Add(paragraph);
            RenderedReading.StyleBlock(paragraph, block, presentation);
            if (MermaidBlock.IsMermaid(block))
            {
                if (diagramBudget.TakeBlock(block))
                {
                    var diagram = MermaidBlock.Create(block, FontSize, sourceBelow: includeDiagramSource, budget: diagramBudget);
                    container.InsertBefore(paragraph, new BlockUIContainer(diagram)
                    {
                        Tag = block,
                        Margin = new Thickness(0, 8, 0, 18)
                    });
                    if (!includeDiagramSource || diagram.Tag is true) container.Remove(paragraph);
                }
                else if (diagramBudget.LimitNotice() is { } notice)
                    container.InsertBefore(paragraph, notice);
            }
            else if (block.Kind == ReadingBlockKind.Code && block.CodeLanguage is not null && highlightBudget > 0)
            {
                var tokens = CodeSyntax.Tokens(block.Text, CodeSyntax.Language(block.CodeLanguage))
                    .Take(highlightBudget + 1).ToArray();
                if (tokens.Length > 0 && tokens.Length <= highlightBudget)
                {
                    highlightBudget -= tokens.Length;
                    paragraph.Inlines.Clear();
                    int start = 0;
                    foreach (var color in tokens)
                    {
                        if (color.Start > start) paragraph.Inlines.Add(new Run(block.Text[start..color.Start]));
                        var run = new Run(block.Text.Substring(color.Start, color.Length));
                        run.SetResourceReference(Run.ForegroundProperty, color.ResourceKey);
                        paragraph.Inlines.Add(run);
                        start = color.Start + color.Length;
                    }
                    if (start < block.Text.Length) paragraph.Inlines.Add(new Run(block.Text[start..]));
                }
            }
            else if (block.Kind == ReadingBlockKind.Table)
            {
                var table = TablePreview(parsedBlock.Text, InlineSource(source, block), images, model.ReferenceDefinitions);
                table.Tag = block;
                container.InsertBefore(paragraph, table);
                container.Remove(paragraph);
            }
            else if (block.Kind is not ReadingBlockKind.Code and not ReadingBlockKind.Separator)
                DecorateInline(paragraph, InlineSource(source, block), parsedBlock.Text, images,
                    model.ReferenceDefinitions);
            if (block.Kind == ReadingBlockKind.Code && images.References.Count > 0)
            {
                // Core can classify a single very long data URI line as literal
                // code; inline decoration never runs there, so materialize the
                // image in its own paragraph instead of showing only a caption.
                string codeStart = source.TrimStart();
                bool fenced = codeStart.StartsWith("```", StringComparison.Ordinal) || codeStart.StartsWith("~~~", StringComparison.Ordinal);
                if (!fenced)
                {
                    var imagesHere = images.InSourceRange(block.SourceStart, block.SourceLength)
                        .Where(reference => !reference.IsRemote).Take(8).ToArray();
                    if (imagesHere.Length > 0)
                    {
                        var imageParagraph = new Paragraph { Tag = block, Margin = new Thickness(0, 10, 0, 10) };
                        foreach (var imageReference in imagesHere)
                        {
                            if (MarkdownImageView.Create(imageReference, sourcePath, images.Budget) is { } view)
                                imageParagraph.Inlines.Add(new InlineUIContainer(view) { BaselineAlignment = BaselineAlignment.Center });
                            else if (images.Budget.TakeLimitNotice())
                                imageParagraph.Inlines.Add(new Run("图片未显示：本篇图片超过 32 张"));
                            var caption = new Run(images.Caption(imageReference));
                            RenderedReading.StyleImageCaption(caption, FontSize);
                            caption.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
                            imageParagraph.Inlines.Add(new LineBreak());
                            imageParagraph.Inlines.Add(caption);
                        }
                        container.InsertBefore(paragraph, imageParagraph);
                        if (string.Equals(block.Text.Trim(), string.Concat(imagesHere.Select(images.Caption)).Trim(), StringComparison.Ordinal))
                            container.Remove(paragraph);
                    }
                }
            }

            if (block.Kind == ReadingBlockKind.ListItem)
            {
                if (literalPrefix is not null)
                {
                    var prefix = new Run(literalPrefix);
                    if (paragraph.Inlines.FirstInline is Inline first) paragraph.Inlines.InsertBefore(first, prefix);
                    else paragraph.Inlines.Add(prefix);
                }
                paragraph.Margin = new Thickness(0, 0, 0, 5);
                // WPF already hangs native bullets and decimal markers. Task boxes
                // and literal zero-based numbers live inside the paragraph.
                if (literalPrefix is not null || block.Text.StartsWith("☐ ") || block.Text.StartsWith("☑ "))
                {
                    double inset = FontSize * (literalPrefix is null ? 1.45 : Math.Max(1.5, literalPrefix.Length * .6));
                    paragraph.Margin = new Thickness(inset, 0, 0, 5);
                    paragraph.TextIndent = -inset;
                }
            }
            if (block.Kind == ReadingBlockKind.Code && !MermaidBlock.IsMermaid(block) && block.CodeLanguage != null)
                CodeCard.Attach(paragraph, block);
            else if (block.Kind != ReadingBlockKind.Code && paragraph.Parent != null)
            {
                if (block.Text.StartsWith("☑ ") || block.Text.StartsWith("☐ "))
                {
                    if (block.Text[0] == '☑') paragraph.SetResourceReference(ForegroundProperty, "MutedBrush");
                    if (paragraph.Inlines.FirstInline is Run firstRun && firstRun.Text.Length > 0)
                    {
                        var mark = new Run(firstRun.Text[..1]) { FontFamily = new FontFamily("Segoe UI Symbol") };
                        mark.SetResourceReference(TextElement.ForegroundProperty, "AccentTextBrush");
                        firstRun.Text = firstRun.Text[1..];
                        paragraph.Inlines.InsertBefore(firstRun, mark);
                    }
                }
                if (model.Footnotes.Count > 0)
                    LinkFootnotes(paragraph, model.Footnotes, notes);
            }
            yield return i;
        }
        foreach (var note in notes.Values)
        {
            if (note == notes.Values.First())
            {
                note.BorderThickness = new Thickness(0, 1, 0, 0);
                note.SetResourceReference(Block.BorderBrushProperty, "BorderBrush");
                note.Padding = new Thickness(0, 24, 0, 0);
            }
            document.Blocks.Add(note);
        }
        if (document.Blocks.Count == 0) document.Blocks.Add(new Paragraph(new Run("")));
    }

    private void UpdatePadding() => RenderedReading.ApplyPageLayout(this, readingWidth);

    private static readonly Regex TaskPattern = new(@"^\[([ xX])\][ \t]+",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    private static void LinkFootnotes(Paragraph paragraph, IReadOnlyDictionary<string, string> definitions,
        Dictionary<string, Paragraph> notes)
    {
        foreach (var run in paragraph.Inlines.OfType<Run>().ToArray())
        {
            if (run.ReadLocalValue(TextElement.FontFamilyProperty) != DependencyProperty.UnsetValue) continue;
            string text = run.Text;
            int start = 0;
            foreach (Match match in Regex.Matches(text, @"\[\^([^\]\s]+)\]"))
            {
                string id = match.Groups[1].Value;
                if (!definitions.TryGetValue(id, out var content)) continue;
                if (!notes.TryGetValue(id, out var target))
                {
                    var label = new Run($"[{notes.Count + 1}] ");
                    label.SetResourceReference(TextElement.ForegroundProperty, "AccentTextBrush");
                    target = new Paragraph(label) { FontSize = 13, Margin = new Thickness(0,12,0,4) };
                    target.Inlines.Add(new Run(content));
                    target.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
                    notes.Add(id, target);
                }
                if (match.Index > start) paragraph.Inlines.InsertBefore(run, new Run(text[start..match.Index]) { FontWeight = run.FontWeight });
                var link = new Hyperlink(new Run(((Run)target.Inlines.FirstInline!).Text.Trim()) { Tag = match.Value })
                {
                    BaselineAlignment = BaselineAlignment.Superscript, ToolTip = content, FontSize = 11,
                    TextDecorations = null, Cursor = System.Windows.Input.Cursors.Hand
                };
                link.SetResourceReference(TextElement.ForegroundProperty, "AccentTextBrush");
                link.Click += (_, _) => target.BringIntoView();
                paragraph.Inlines.InsertBefore(run, link);
                start = match.Index + match.Length;
            }
            if (start > 0) run.Text = text[start..];
        }
    }

    private static string InlineSource(string source, ReadingBlock block)
    {
        var kind = block.Kind;
        // Container indentation is syntax for non-code blocks. Remove it before
        // detecting ATX/quote prefixes; fenced code never takes this path.
        if (block.ListContinuation && kind != ReadingBlockKind.Code)
            source = string.Join("\n", source.Split('\n').Select(line => line.TrimStart(' ', '\t')));
        if (kind == ReadingBlockKind.Heading)
        {
            var heading = MarkdownSyntax.HeadingPattern.Match(source.Split('\n')[0]);
            if (!heading.Success) return source.Split('\n')[0].Trim(); // Setext.
            string title = heading.Groups[2].Value.TrimEnd();
            int end = title.Length;
            while (end > 0 && title[end - 1] == '#') end--;
            return end == 0 || end < title.Length && char.IsWhiteSpace(title[end - 1]) ? title[..end].TrimEnd() : title;
        }
        if (kind == ReadingBlockKind.Quote)
            return string.Join("\n", source.Split('\n').Select(line => MarkdownSyntax.QuotePattern.Replace(line, "", 1)));
        if (kind == ReadingBlockKind.ListItem)
        {
            string body = MarkdownSyntax.ListPattern.Replace(source, "", 1);
            var task = TaskPattern.Match(body);
            return task.Success ? (task.Groups[1].Value == " " ? "☐ " : "☑ ") + body[task.Length..] : body;
        }
        return source;
    }

    [Flags]
    private enum InlineFormat { None = 0, Code = 1, Strong = 2, Emphasis = 4, Strike = 8, Link = 16, Image = 32 }
    private readonly record struct Fragment(string Text, InlineFormat Format, string? ImageKey = null, string? Ink = null);

    private void DecorateInline(Paragraph paragraph, string source, string expected, MarkdownImages images,
        IReadOnlyDictionary<string, string> references)
    {
        var fragments = new List<Fragment>();
        ParseInline(source, fragments, references);
        // ReadingModel is authoritative. If its grammar changes or falls back to raw text,
        // keep its original Run rather than risk dropping, adding or moving visible text.
        if (!string.Equals(string.Concat(fragments.Select(f => f.Text)), expected, StringComparison.Ordinal)) return;
        paragraph.Inlines.Clear();
        foreach (var fragment in fragments)
        {
            if (fragment.ImageKey is { } key && images.TryGet(key, out var reference))
            {
                AppendImage(paragraph, reference, images);
                continue;
            }
            var run = new Run(fragment.Text);
            var format = fragment.Format;
            if (format.HasFlag(InlineFormat.Strong)) run.FontWeight = FontWeights.Bold;
            if (format.HasFlag(InlineFormat.Emphasis)) run.FontStyle = FontStyles.Italic;
            var decorations = new TextDecorationCollection();
            if (format.HasFlag(InlineFormat.Strike)) decorations.Add(TextDecorations.Strikethrough);
            if (format.HasFlag(InlineFormat.Link)) decorations.Add(TextDecorations.Underline);
            if (decorations.Count > 0) run.TextDecorations = decorations;
            if (format.HasFlag(InlineFormat.Image)) run.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
            if (format.HasFlag(InlineFormat.Link)) run.SetResourceReference(TextElement.ForegroundProperty, "SyntaxKeyBrush");
            if (format.HasFlag(InlineFormat.Code))
            {
                run.FontFamily = new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI");
                run.SetResourceReference(TextElement.BackgroundProperty, "PanelBrush");
                run.SetResourceReference(TextElement.ForegroundProperty, "SyntaxStringBrush");
            }
            if (fragment.Ink is { } ink)
            {
                run.Foreground = new SolidColorBrush((Color)ColorConverter.ConvertFromString(ink));
                run.Tag = new MarkdownInk(ink);
            }
            paragraph.Inlines.Add(run);
        }
    }

    internal sealed record MarkdownInk(string Hex);

    private static void ParseInline(string text, List<Fragment> output,
        IReadOnlyDictionary<string, string> references,
        InlineFormat format = InlineFormat.None, int depth = 0)
    {
        if (depth >= 8) { output.Add(new(text, format)); return; }
        int cursor = 0;
        foreach (Match match in MarkdownSyntax.InlinePattern.Matches(text))
        {
            if (match.Index > cursor) output.Add(new(text[cursor..match.Index], format));
            cursor = match.Index + match.Length;
            if (MarkdownCodeSpan.Protects(text, match.Index, match.Length))
                output.Add(new(match.Value, format));
            else if (match.Value[0] == '\\') output.Add(new(match.Value[1..], format));
            else if (match.Groups["ink"].Success)
            {
                int first = output.Count;
                ParseInline(match.Groups["colored"].Value, output, references, format, depth + 1);
                for (int i = first; i < output.Count; i++)
                    output[i] = output[i] with { Ink = match.Groups["ink"].Value };
            }
            else if (match.Groups["br"].Success) output.Add(new("\u2028", format));
            else if (match.Groups[9].Success)
                output.Add(new(match.Groups[9].Value, format | InlineFormat.Link));
            else if (match.Groups[10].Success)
            {
                string referenceKey = match.Groups[11].Value;
                if (referenceKey.Length == 0) referenceKey = match.Groups[10].Value;
                if (references.ContainsKey(NormalizeReferenceKey(referenceKey)))
                    ParseInline(match.Groups[10].Value, output, references, format | InlineFormat.Link, depth + 1);
                else
                    output.Add(new(match.Value, format));
            }
            else if (match.Value.StartsWith("![", StringComparison.Ordinal))
            {
                var title = new List<Fragment>();
                ParseInline(match.Groups[1].Value, title, references, format | InlineFormat.Image, depth + 1);
                output.Add(new("[图片：" + string.Concat(title.Select(f => f.Text)) + "]", format | InlineFormat.Image,
                    match.Groups[1].Value));
            }
            else if (match.Value[0] == '[')
                ParseInline(match.Groups[2].Value, output, references, format | InlineFormat.Link, depth + 1);
            else if (match.Value[0] == '`') output.Add(new(match.Groups[3].Value, format | InlineFormat.Code));
            else if (MarkdownSyntax.IsIntrawordUnderscore(text, match)) output.Add(new(match.Value, format));
            else
            {
                for (int group = 4; group < match.Groups.Count; group++)
                {
                    if (!match.Groups[group].Success) continue;
                    var decoration = group <= 5 ? InlineFormat.Strong : group <= 7 ? InlineFormat.Emphasis : InlineFormat.Strike;
                    ParseInline(match.Groups[group].Value, output, references, format | decoration, depth + 1);
                    break;
                }
            }
        }
        if (cursor < text.Length) output.Add(new(text[cursor..], format));
    }

    private static string NormalizeReferenceKey(string value)
    {
        var builder = new StringBuilder(value.Length);
        bool whitespace = false;
        foreach (char character in value.Trim())
        {
            if (char.IsWhiteSpace(character))
            {
                whitespace = true;
                continue;
            }
            if (whitespace && builder.Length > 0) builder.Append(' ');
            whitespace = false;
            builder.Append(char.ToLowerInvariant(character));
        }
        return builder.ToString();
    }

    private void AppendImage(Paragraph paragraph, MarkdownImageReference reference, MarkdownImages images)
    {
        if (reference.IsRemote)
        {
            var label = new Run(images.Caption(reference)) { ToolTip = "网络图片未加载" };
            label.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
            paragraph.Inlines.Add(label);
        }
        else
        {
            if (MarkdownImageView.Create(reference, sourcePath, images.Budget) is { } view)
                paragraph.Inlines.Add(new InlineUIContainer(view) { BaselineAlignment = BaselineAlignment.Center });
            else if (images.Budget.TakeLimitNotice())
                paragraph.Inlines.Add(new InlineUIContainer(new TextBlock
                {
                    Text = "图片未显示：本篇图片超过 32 张", FontSize = 13
                }));
            // Keep a real selectable label for the authoritative model's [图片：alt]
            // text, including table cells and list items.
            paragraph.Inlines.Add(new LineBreak());
            var label = new Run(images.Caption(reference));
            RenderedReading.StyleImageCaption(label, FontSize);
            label.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
            paragraph.Inlines.Add(label);
        }
    }

    private static bool HasImages(FlowDocument document) =>
        document.Blocks.Any(ContainsImages);

    private static bool ContainsImages(Block block) => block switch
    {
        Paragraph paragraph => paragraph.Inlines.Any(inline => inline is InlineUIContainer),
        DocumentList list => list.ListItems.Any(item => item.Blocks.Any(ContainsImages)),
        Table table => table.RowGroups.Any(group => group.Rows.Any(row => row.Cells.Any(cell => cell.Blocks.Any(ContainsImages)))),
        _ => false
    };

    private Table TablePreview(string text, string source, MarkdownImages images,
        IReadOnlyDictionary<string, string> references)
    {
        var rows = text.Split('\n').Select(line => line.Split('\t')).ToArray();
        var sourceLines = source.Split('\n');
        var sourceRows = sourceLines.Where((_, index) => index != 1).Select(TableCells).ToArray();
        var separators = sourceLines.Length > 1 ? TableCells(sourceLines[1]) : [];
        var table = new Table { CellSpacing = 0, Margin = new Thickness(0, 8, 0, 18), FontSize = FontSize * .9 };
        table.SetResourceReference(Block.BorderBrushProperty, "BorderBrush");
        table.BorderThickness = new Thickness(1, 1, 0, 0);
        int columnCount = rows[0].Length;
        bool wideTable = columnCount >= 5;
        double minWeight = wideTable ? WideMinTableColumnWeight : MinTableColumnWeight;
        double maxWeight = wideTable ? WideMaxTableColumnWeight : MaxTableColumnWeight;
        double cellHorizontalPadding = wideTable ? 10 : 12;
        var weights = Enumerable.Repeat(minWeight, columnCount).ToArray();
        var preferredUnits = Enumerable.Repeat(4d, columnCount).ToArray();
        var group = new TableRowGroup();
        table.RowGroups.Add(group);
        for (int index = 0; index < rows.Length; index++)
        {
            var row = new TableRow();
            row.SetResourceReference(TextElement.BackgroundProperty, index % 2 == 0 ? "PanelBrush" : "EditorBrush");
            if (index == 0)
            {
                row.FontWeight = FontWeights.SemiBold;
                row.SetResourceReference(TextElement.ForegroundProperty, "TextBrush");
            }
            int column = 0;
            foreach (string value in rows[index])
            {
                var paragraph = new Paragraph(new Run(images.RestoreLabels(value))) { Margin = new Thickness(0) };
                if (index < sourceRows.Length && sourceRows[index].Length == rows[index].Length)
                    DecorateInline(paragraph, sourceRows[index][column], value, images, references);
                string separator = column < separators.Length ? separators[column] : "";
                paragraph.TextAlignment = separator.EndsWith(':')
                    ? separator.StartsWith(':') ? TextAlignment.Center : TextAlignment.Right : TextAlignment.Left;
                var cell = new TableCell(paragraph)
                {
                    Padding = new Thickness(cellHorizontalPadding, 8, cellHorizontalPadding, 8),
                    BorderThickness = new Thickness(0, 0, 0, index == 0 ? 1 : .5)
                };
                cell.SetResourceReference(TableCell.BorderBrushProperty, "BorderBrush");
                row.Cells.Add(cell);
                if (column < weights.Length)
                {
                    var (weight, preferred) = TableCellMetrics(paragraph, minWeight, maxWeight);
                    weights[column] = Math.Max(weights[column], weight);
                    preferredUnits[column] = Math.Max(preferredUnits[column], preferred);
                }
                column++;
            }
            group.Rows.Add(row);
        }
        // WPF FlowDocument.Table treats Star column weights cumulatively against 100%,
        // starving trailing columns whenever raw weights sum above 100. Normalize to 100*
        // while preserving exact relative proportions across all columns.
        double totalWeight = weights.Sum();
        foreach (double weight in weights)
        {
            double normalized = totalWeight > 0 ? weight * 100d / totalWeight : 100d / Math.Max(1, weights.Length);
            table.Columns.Add(new TableColumn { Width = new GridLength(normalized, GridUnitType.Star) });
        }
        double desiredWidthAt16 = preferredUnits.Sum(units =>
            Math.Max(56, units * 8.6 + cellHorizontalPadding * 2 + 8));
        RenderedReading.SetDesiredTableWidth(table, desiredWidthAt16);
        ReaderTableWindow.Attach(table);
        return table;
    }

    // Match Core's cell boundaries (escaped pipes and backtick runs), then decorate
    // only when the resulting visible text agrees with the authoritative TSV cell.
    private static string[] TableCells(string line)
    {
        string value = line.Trim();
        int start = value.StartsWith('|') ? 1 : 0, end = value.Length;
        if (end > start && value[end - 1] == '|')
        {
            int slashes = 0;
            for (int j = end - 2; j >= start && value[j] == '\\'; j--) slashes++;
            if (slashes % 2 == 0) end--;
        }
        var cells = new List<string>();
        int cellStart = start;
        ulong unmatchedShort = 0;
        HashSet<int>? unmatchedLong = null;
        for (int i = start; i < end; i++)
        {
            if (value[i] == '\\') { i++; continue; }
            if (value[i] == '`')
            {
                int run = 1;
                while (i + run < end && value[i + run] == '`') run++;
                bool knownUnmatched = run <= 64
                    ? (unmatchedShort & (1UL << (run - 1))) != 0
                    : unmatchedLong?.Contains(run) == true;
                int close = knownUnmatched ? -1 : MarkdownCodeSpan.FindClosing(value, i + run, end, run);
                if (close >= 0) i = close - 1;
                else
                {
                    if (run <= 64) unmatchedShort |= 1UL << (run - 1);
                    else (unmatchedLong ??= []).Add(run);
                    i += run - 1;
                }
            }
            else if (value[i] == '|')
            {
                cells.Add(value[cellStart..i].Trim());
                cellStart = i + 1;
            }
        }
        cells.Add(value[cellStart..end].Trim());
        return cells.ToArray();
    }

    private const double MinTableColumnWeight = 10;
    private const double MaxTableColumnWeight = 40;
    private const double WideMinTableColumnWeight = 14;
    private const double WideMaxTableColumnWeight = 44;
    private const double MaxPreferredColumnUnits = 52;

    private static (double Weight, double PreferredUnits) TableCellMetrics(
        Paragraph paragraph, double minWeight, double maxWeight)
    {
        // Approximate displayed width without measuring every glyph. Include room for
        // cell padding; cap the scan as well as the weight so huge paths stay cheap.
        // Star units retain narrow-screen reflow instead of imposing fixed pixel minima.
        double weight = 4;
        double units = 0;
        int scanned = 0;
        foreach (Inline inline in paragraph.Inlines)
        {
            if (inline is InlineUIContainer) return (maxWeight, MaxPreferredColumnUnits);
            if (inline is not Run run) continue;
            foreach (var rune in run.Text.EnumerateRunes())
            {
                if (++scanned > 128)
                    return (Math.Clamp(weight, minWeight, maxWeight), Math.Min(MaxPreferredColumnUnits, units));
                if (Rune.GetUnicodeCategory(rune) is UnicodeCategory.NonSpacingMark or
                    UnicodeCategory.EnclosingMark or UnicodeCategory.Format) continue;
                double advance = rune.Value >= 0x2e80 ? 2 : 1;
                weight += advance;
                units += advance;
                if (units >= MaxPreferredColumnUnits)
                    return (maxWeight, MaxPreferredColumnUnits);
            }
        }
        return (Math.Clamp(weight, minWeight, maxWeight), Math.Min(MaxPreferredColumnUnits, units));
    }
}
