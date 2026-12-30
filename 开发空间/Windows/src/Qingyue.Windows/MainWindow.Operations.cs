using System.Diagnostics;
using System.Windows;
using System.Windows.Threading;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private readonly SemaphoreSlim openGate = new(1);
    private LoadingOperation? loading;
    private readonly Queue<string> operationDiagnostics = new();
    private CancellationTokenSource? markdownRenderCancellation;
    private long markdownRenderGeneration;

    public void CancelLoading()
    {
        loading?.Cancellation.Cancel();
        markdownRenderCancellation?.Cancel();
        CancelReadingSharing();
        markdownImageCancellation?.Cancel();
    }

    private LoadingOperation BeginLoading(string stage, EditorTab? tab = null)
    {
        CancelLoading();
        var operation = new LoadingOperation(this, stage, tab);
        loading = operation;
        OperationPanel.Visibility = Visibility.Visible;
        OperationProgress.IsIndeterminate = true;
        OperationLabel.Text = stage;
        return operation;
    }

    private void CancelInactiveLoading()
    {
        if (loading?.Tab is { } tab && CurrentTab != tab) CancelLoading();
    }

    private void ShowOperationDiagnostics()
    {
        Notify("以下仅记录本次运行的阶段和耗时，不包含文件名、路径、正文或图片。\n\n" +
            (operationDiagnostics.Count == 0 ? "暂无打开记录。" : string.Join("\n\n", operationDiagnostics)),
            "打开与阅读诊断");
    }

    private async Task ShareReadingWithProgressAsync(bool export)
    {
        using var operation = BeginLoading(export ? "正在准备 HTML 导出" : "正在准备全文复制", CurrentTab);
        if (export) await ExportReadingHtmlAsync(operation.Token);
        else await CopyReadingDocumentAsync(operation.Token);
    }

    private async Task<bool> EnterReadingAsync(EditorTab tab, int? sourceAnchor = null, bool focus = true,
        LoadingOperation? existingOperation = null, bool snapToBlockStart = true)
    {
        if (CanReuseReading(tab))
        {
            EnterReading(tab, sourceAnchor, focus, snapToBlockStart);
            return true;
        }
        using var ownedOperation = existingOperation is null ? BeginLoading("正在解析正文", tab) : null;
        var operation = existingOperation ?? ownedOperation!;
        operation.Tab = tab;
        string text = tab.File.Text;
        string? path = tab.File.Path;
        TextKind kind = tab.Kind;
        var expected = new ExternalFileRefresh(tab.File);
        int anchor = Math.Clamp(sourceAnchor ?? CurrentSourceAnchor(tab), 0, text.Length);
        var request = BeginMarkdownRenderRequest(tab, text, path, kind, operation.Token);
        try
        {
            operation.Stage("正在解析正文");
            var model = await Task.Run(() => ReadingModel.Build(request.Text, request.Kind), request.Token)
                .WaitAsync(request.Token);
            request.Token.ThrowIfCancellationRequested();
            if (snapToBlockStart && request.Kind == TextKind.Markdown) anchor = SnapToReadingBlockStart(model, anchor);
            operation.Stage("正在排版阅读内容");
            // WPF objects are created on their owning dispatcher, in bounded batches.
            await Dispatcher.Yield(DispatcherPriority.Background);
            RenderedReading? rendered = null;
            if (PreviewLimits.CanRender(request.Text, request.Kind))
                rendered = request.Kind == TextKind.Markdown
                    ? await RenderedReading.MarkdownAsync(model, request.Text, request.SourcePath,
                        request.Presentation, request.ReadingWidth, request.Token)
                    : new RenderedReading(model, sourcePath: path,
                        presentation: request.Presentation, literal: request.Kind == TextKind.Plain, autoHeadings: settings.AutoHeadings);
            request.Token.ThrowIfCancellationRequested();
            if (!IsCurrentMarkdownRenderRequest(request, expected)) return false;
            PublishReading(tab, model, rendered, request.Text, request.SourcePath,
                request.Kind, anchor, focus);
            operation.Stage("阅读已就绪");
            return true;
        }
        catch (OperationCanceledException)
        {
            if (CurrentTab == tab && !exitInProgress) StatusText.Text = "已取消预览，原文与编辑仍保留。";
            return false;
        }
        finally
        {
            EndMarkdownRenderRequest(request);
        }
    }

    private async Task ToggleReadingAsync()
    {
        if (CurrentTab is not { } tab || tab.File.IsReadOnlyTail) return;
        if (loading?.Tab == tab)
        {
            CancelLoading();
            return;
        }
        if (tab.IsReading) ToggleReading();
        else
        {
            int anchor = EditingViewportAnchor(tab);
            tab.ViewportAnchor = anchor;
            double delta = EditingDelta(tab, anchor);
            var selection = EditorSelection(tab);
            if (!await EnterReadingAsync(tab, anchor)) return;
            RestorePlainSelection(tab, selection);
            tab.ViewportDelta = delta;
            RefreshCurrent();
            if (tab.IsReading) RestoreReadingViewport(tab, anchor, tab.ViewportDelta);
        }
    }

    private sealed class LoadingOperation : IDisposable
    {
        private readonly MainWindow owner;
        private readonly Stopwatch clock = Stopwatch.StartNew();
        private readonly DispatcherTimer timer = new(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(250) };
        private readonly List<string> phases = [];
        private string stage;
        private long stageStart;
        public CancellationTokenSource Cancellation { get; } = new();
        public CancellationToken Token => Cancellation.Token;
        public EditorTab? Tab { get; set; }

        public LoadingOperation(MainWindow owner, string stage, EditorTab? tab)
        {
            this.owner = owner;
            this.stage = stage;
            Tab = tab;
            timer.Tick += Tick;
            timer.Start();
        }

        public void Stage(string next)
        {
            Token.ThrowIfCancellationRequested();
            phases.Add($"{stage} {clock.ElapsedMilliseconds - stageStart:N0} ms");
            stageStart = clock.ElapsedMilliseconds;
            stage = next;
            Tick(null, EventArgs.Empty);
        }

        private void Tick(object? sender, EventArgs e)
        {
            if (ReferenceEquals(owner.loading, this))
                owner.OperationLabel.Text = $"{stage} · 已用 {clock.Elapsed.TotalSeconds:F1} 秒";
        }

        public void Dispose()
        {
            timer.Stop();
            timer.Tick -= Tick;
            phases.Add($"{stage} {clock.ElapsedMilliseconds - stageStart:N0} ms");
            owner.operationDiagnostics.Enqueue(
                $"{(Cancellation.IsCancellationRequested ? "已取消" : "已结束")} · 总耗时 {clock.ElapsedMilliseconds:N0} ms\n" +
                string.Join(" → ", phases));
            while (owner.operationDiagnostics.Count > 12) owner.operationDiagnostics.Dequeue();
            if (ReferenceEquals(owner.loading, this))
            {
                owner.loading = null;
                owner.OperationPanel.Visibility = Visibility.Collapsed;
            }
            Cancellation.Dispose();
        }
    }

    private sealed class MarkdownRenderRequest : IDisposable
    {
        internal EditorTab Tab { get; }
        internal string Text { get; }
        internal string? SourcePath { get; }
        internal TextKind Kind { get; }
        internal double FontSize { get; }
        internal double ReadingWidth { get; }
        internal ReadingPresentation Presentation { get; set; }
        internal long Generation { get; }
        internal CancellationTokenSource Cancellation { get; }
        internal CancellationToken Token => Cancellation.Token;

        internal MarkdownRenderRequest(EditorTab tab, string text, string? sourcePath, TextKind kind,
            double fontSize, double readingWidth, long generation, CancellationTokenSource cancellation)
        {
            Tab = tab;
            Text = text;
            SourcePath = sourcePath;
            Kind = kind;
            FontSize = fontSize;
            ReadingWidth = readingWidth;
            Presentation = new ReadingPresentation("Microsoft YaHei UI", fontSize, 1.75, 13);
            Generation = generation;
            Cancellation = cancellation;
        }

        public void Dispose() => Cancellation.Dispose();
    }

    private MarkdownRenderRequest BeginMarkdownRenderRequest(EditorTab tab, string text,
        string? sourcePath, TextKind kind, CancellationToken operationToken)
    {
        markdownRenderCancellation?.Cancel();
        markdownRenderCancellation?.Dispose();
        var cancellation = CancellationTokenSource.CreateLinkedTokenSource(operationToken);
        markdownRenderCancellation = cancellation;
        return new MarkdownRenderRequest(tab, text, sourcePath, kind, settings.FontSize + 1,
            settings.ReadingWidth, ++markdownRenderGeneration, cancellation)
        {
            Presentation = ReadingPresentationFor(tab)
        };
    }

    private bool IsCurrentMarkdownRenderRequest(MarkdownRenderRequest request, ExternalFileRefresh expected) =>
        !request.Token.IsCancellationRequested
        && tabs.Contains(request.Tab)
        && CurrentTab == request.Tab
        && ReferenceEquals(markdownRenderCancellation, request.Cancellation)
        && request.Generation == markdownRenderGeneration
        && request.Tab.Kind == request.Kind
        && request.Tab.File.Text == request.Text
        && request.Tab.File.Path == request.SourcePath
        && expected.IsCurrent
        && !approvedShutdown
        && !exitInProgress;

    private void EndMarkdownRenderRequest(MarkdownRenderRequest request)
    {
        if (ReferenceEquals(markdownRenderCancellation, request.Cancellation))
        {
            markdownRenderCancellation = null;
            markdownRenderGeneration++;
        }
        request.Dispose();
    }
}
