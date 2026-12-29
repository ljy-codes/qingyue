using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

internal static class MermaidBlock
{
    internal static bool IsMermaid(ReadingBlock block) =>
        block.Kind == ReadingBlockKind.Code &&
        string.Equals(block.CodeLanguage, "mermaid", StringComparison.OrdinalIgnoreCase);

    private sealed record Parsed(SequenceDiagram? Sequence, MermaidFlowchart? Flowchart, string? Error);
    private static readonly Dictionary<string, Parsed> Cache = new();
    private static Parsed Prepare(string text)
    {
        string key = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(text)));
        lock (Cache) if (Cache.TryGetValue(key, out var hit)) return hit;
        var input = text.TrimStart('\ufeff', ' ', '\t', '\r', '\n');
        SequenceDiagram? sequence = null;
        MermaidFlowchart? flowchart = null;
        string? error;
        if (input.StartsWith("flowchart", StringComparison.OrdinalIgnoreCase) || input.StartsWith("graph", StringComparison.OrdinalIgnoreCase))
        {
            if (!MermaidFlowchart.TryParse(text, out flowchart, out error)) flowchart = null;
        }
        else if (!MermaidSequence.TryParse(text, out sequence, out error)) sequence = null;
        var result = new Parsed(sequence, flowchart, error);
        lock (Cache)
        {
            if (Cache.Count >= 32) Cache.Remove(Cache.Keys.First());
            Cache[key] = result;
        }
        return result;
    }

    internal static void Preload(ReadingModel model, CancellationToken token)
    {
        var budget = new Budget();
        foreach (var block in model.Blocks.Where(IsMermaid))
        {
            token.ThrowIfCancellationRequested();
            if (!budget.TakeBlock(block)) break;
            Prepare(block.Text);
        }
    }

    internal static FrameworkElement Create(ReadingBlock block, double fontSize, bool sourceBelow = false,
        Budget? budget = null)
    {
        var (sequence, flowchart, error) = Prepare(block.Text);
        bool parsed = sequence != null || flowchart != null;
        bool flowchartSource = flowchart != null || block.Text.TrimStart().StartsWith("graph", StringComparison.OrdinalIgnoreCase)
            || block.Text.TrimStart().StartsWith("flowchart", StringComparison.OrdinalIgnoreCase);
        int geometryCount = sequence?.Events.Count ?? flowchart?.Edges.Count ?? 0;
        if (parsed && budget is not null && !budget.TakeEvents(geometryCount))
        {
            parsed = false;
            error = "本篇图表事件总量超过 400，保留源码以保证阅读响应。";
        }
        var content = new StackPanel();
        var title = new TextBlock
        {
            Text = parsed ? flowchart is not null ? "MERMAID  /  流程图" : "MERMAID  /  时序图" : "MERMAID  /  源码",
            FontSize = Math.Max(11, fontSize * .75), FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0, 0, 0, 12)
        };
        title.SetResourceReference(TextBlock.ForegroundProperty, "AccentTextBrush");
        if (!parsed || flowchart != null) content.Children.Add(title);
        if (parsed)
        {
            FrameworkElement view = flowchart is not null
                ? new MermaidFlowchartView(flowchart, Math.Clamp(fontSize * .85, 11, 22))
                : new MermaidSequenceView(sequence!, Math.Clamp(fontSize * .85, 11, 22));
            view.HorizontalAlignment = HorizontalAlignment.Center;
            view.Cursor = System.Windows.Input.Cursors.Hand;
            view.ToolTip = "点击放大图表";
            view.MouseLeftButtonUp += (_, e) =>
            {
                if (e.OriginalSource is System.Windows.Controls.Primitives.Thumb) return;
                var bitmap = view is MermaidFlowchartView flow ? flow.Snapshot(2) : ((MermaidSequenceView)view).Snapshot(2);
                if (bitmap != null) new ReaderImageWindow(bitmap, "Mermaid", Window.GetWindow(view)).Show();
                e.Handled = true;
            };
            content.Children.Add(view);
        }
        else
        {
            var message = new TextBlock
            {
                Text = "图表暂未显示：" + (flowchartSource ? "流程图保留源码：" : "时序图保留源码：") + error + (sourceBelow ? " 原始代码保留在下方。" : " 可在下方查看原始代码。"),
                TextWrapping = TextWrapping.Wrap, FontSize = Math.Max(12, fontSize * .85),
                Margin = new Thickness(0, 0, 0, 8)
            };
            message.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            content.Children.Add(message);
        }

        // The standalone split preview has a built-in source expander. The mapped
        // reader inserts a selectable source paragraph only on failure or search.
        if (!sourceBelow)
        {
            var source = new TextBox
            {
                Text = block.Text, IsReadOnly = true, IsUndoEnabled = false,
                AcceptsReturn = true, TextWrapping = TextWrapping.NoWrap,
                FontFamily = new FontFamily("Cascadia Mono, Consolas, Microsoft YaHei UI"),
                FontSize = Math.Max(11, fontSize * .8), BorderThickness = new Thickness(0),
                Padding = new Thickness(10), MaxHeight = 280,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto
            };
            source.SetResourceReference(Control.BackgroundProperty, "EditorBrush");
            source.SetResourceReference(Control.ForegroundProperty, "TextBrush");
            AutomationProperties.SetName(source, "Mermaid 只读源码");
            var expander = new Expander
            {
                Header = "查看 / 复制 Mermaid 源码", Content = source, IsExpanded = !parsed,
                Margin = new Thickness(0, 12, 0, 0), FontSize = Math.Max(12, fontSize * .8)
            };
            expander.SetResourceReference(Control.ForegroundProperty, "MutedBrush");
            content.Children.Add(expander);
        }
        var panel = new Border
        {
            Child = content, Padding = new Thickness(parsed && sequence != null ? 0 : 16), BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8), HorizontalAlignment = HorizontalAlignment.Stretch
        };
        panel.Tag = parsed;
        var copy = new MenuItem { Header = "复制图表源码" };
        copy.Click += (_, _) =>
        {
            try { Clipboard.SetText(block.Text); }
            catch (System.Runtime.InteropServices.COMException)
            { MessageBox.Show("剪贴板正忙，请稍后重试。", "复制图表源码"); }
        };
        panel.ContextMenu = new ContextMenu { Items = { copy } };
        panel.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        panel.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        AutomationProperties.SetName(panel,
            parsed ? flowchart is not null ? "Mermaid 流程图" : "Mermaid 时序图" : "Mermaid 图表提示");
        return panel;
    }

    // Bound all interactive controls as well as total vector geometry. A fresh budget
    // belongs to each document build, so fixing/removing code always restores capacity.
    internal sealed class Budget
    {
        private int blocks, characters, events;
        private bool notified;

        internal bool TakeBlock(ReadingBlock block) =>
            ++blocks <= 12 && (characters += block.Text.Length) <= 64_000;

        internal bool TakeEvents(int count) => (events += count) <= 400;

        internal Paragraph? LimitNotice()
        {
            if (notified) return null;
            notified = true;
            var notice = new Paragraph(new Run(
                "本篇图表预览已达到 12 个代码块或 64,000 字符的上限，后续图表保留源码。"))
            {
                FontSize = 12, Margin = new Thickness(0, 8, 0, 12)
            };
            notice.SetResourceReference(TextElement.ForegroundProperty, "MutedBrush");
            return notice;
        }
    }
}
