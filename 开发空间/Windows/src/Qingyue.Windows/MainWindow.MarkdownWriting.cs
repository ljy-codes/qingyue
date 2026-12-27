using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;
using DocumentList = System.Windows.Documents.List;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private bool markdownLocating;
    private readonly DispatcherTimer markdownLocateTimer = new() { Interval = TimeSpan.FromMilliseconds(32) };
    private FlowDocument? markdownNavigationDocument;
    private Block[] markdownNavigationBlocks = [];
    private bool markdownLocateFromEditor;
    private bool markdownLocateEditorViewport;
    private bool markdownLastSyncFromEditor;
    private long markdownSuppressScrollUntil;

    private void InitializeMarkdownWriting()
    {
        markdownLocateTimer.Tick += (_, _) =>
        {
            markdownLocateTimer.Stop();
            if (markdownLocateFromEditor)
            {
                int? source = null;
                if (markdownLocateEditorViewport && CurrentTab is { } tab)
                {
                    int row = tab.Editor.GetFirstVisibleLineIndex();
                    if (row >= 0) source = SourceOffset(tab, tab.Editor.GetCharacterIndexFromLineIndex(row));
                }
                LocateMarkdownPreviewAt(source);
            }
            else LocateMarkdownEditorViewport();
        };
        Closed += (_, _) => markdownLocateTimer.Stop();
    }

    private void MarkdownWritingClick(object sender, RoutedEventArgs e)
    {
        if (exitInProgress || modalDepth > 0) return;
        if (sender is FrameworkElement { Tag: string action } &&
            Enum.TryParse<MarkdownEditAction>(action, out var command))
            CurrentTab?.MarkdownWriter.Execute(command);
        RefreshMarkdownWriting();
        e.Handled = true;
    }

    private void MarkdownTableClick(object sender, RoutedEventArgs e)
    {
        e.Handled = true;
        if (exitInProgress || modalDepth > 0 || CurrentTab is not { } tab) return;
        if (sender is FrameworkElement { Tag: "GridTable" }) { OpenGridTableEditor(); return; }
        try
        {
            bool changed = false;
            if (sender is FrameworkElement { Tag: string action })
            {
                if (action == "PasteTable") changed = tab.MarkdownWriter.PasteTable(Clipboard.GetText());
                else if (action == "NormalizeTable")
                {
                    var edit = MarkdownTableEditing.Normalize(tab.Editor.Text, tab.Editor.SelectionStart, tab.Editor.SelectionLength);
                    if (edit is not null) { tab.MarkdownWriter.ApplyExternal(edit); changed = true; }
                }
                else if (Enum.TryParse<MarkdownTableAction>(action, out var command))
                    changed = tab.MarkdownWriter.ExecuteTable(command);
            }
            if (!changed) StatusText.Text = "表格操作未执行：请将光标置于表格内；粘贴表格需包含制表符，最多 32 列、1024 单元格。";
            RefreshMarkdownWriting();
        }
        catch (Exception ex) when (SharingFailure(ex))
        { StatusText.Text = "表格操作未完成：" + ex.Message; }
    }

    private void OpenGridTableEditor()
    {
        if (CurrentTab is not { Kind: TextKind.Markdown } tab || !tab.MarkdownWriter.CanEdit) return;
        var snapshot = MarkdownTableEditing.Snapshot(tab.Editor.Text, tab.Editor.SelectionStart);
        if (snapshot is null) { StatusText.Text = "请把光标置于有效 Markdown 表格内。"; return; }
        var dialog = Dialogs.Shell(this, "网格编辑表格", 820);
        dialog.MinWidth = 520; dialog.MinHeight = 320; dialog.ResizeMode = ResizeMode.CanResize;
        var host = new DockPanel { Margin = new Thickness(16) };
        var hint = new TextBlock { Text = "第 1 行为表头；应用后写回 Markdown 源文，Ctrl+Z 可撤销。",
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 10) };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush"); DockPanel.SetDock(hint, Dock.Top); host.Children.Add(hint);
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto };
        var grid = new Grid();
        int rows = snapshot.Rows.Count, columns = Math.Max(1, snapshot.Rows.Max(row => row.Count));
        for (int column = 0; column < columns; column++) grid.ColumnDefinitions.Add(new ColumnDefinition { MinWidth = 100, Width = new GridLength(1, GridUnitType.Star) });
        var fields = new TextBox[rows, columns];
        for (int row = 0; row < rows; row++)
        {
            grid.RowDefinitions.Add(new RowDefinition { MinHeight = 32, Height = GridLength.Auto });
            for (int column = 0; column < columns; column++)
            {
                var field = new TextBox { Text = column < snapshot.Rows[row].Count ? snapshot.Rows[row][column] : string.Empty,
                    Margin = new Thickness(1), AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, Padding = new Thickness(6, 4, 6, 4) };
                if (row == 0) { field.FontWeight = FontWeights.SemiBold; field.SetResourceReference(Control.BackgroundProperty, "SelectionBrush"); }
                Grid.SetRow(field, row); Grid.SetColumn(field, column); grid.Children.Add(field); fields[row, column] = field;
            }
        }
        scroll.Content = grid; host.Children.Add(scroll);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 12, 0, 0) };
        actions.Children.Add(new Button { Content = "取消", IsCancel = true, MinWidth = 82, Margin = new Thickness(0, 0, 10, 0) });
        var apply = new Button { Content = "应用表格", IsDefault = true, MinWidth = 92 };
        apply.SetResourceReference(Control.BackgroundProperty, "AccentBrush"); apply.Foreground = Brushes.White;
        apply.Click += (_, _) =>
        {
            var values = Enumerable.Range(0, rows).Select(row => (IReadOnlyList<string>)Enumerable.Range(0, columns)
                .Select(column => EscapeTableCell(fields[row, column].Text)).ToArray()).ToArray();
            string replacement = MarkdownTableEditing.AlignedTableText(values, snapshot.Alignments, false, snapshot.LineEnding);
            var edit = new MarkdownEdit(snapshot.Start, snapshot.Length, replacement, snapshot.Start + 2, 0);
            tab.MarkdownWriter.ApplyExternal(edit); dialog.DialogResult = true;
            StatusText.Text = "已应用网格表格 · Ctrl+Z 可撤销";
        };
        actions.Children.Add(apply); DockPanel.SetDock(actions, Dock.Bottom); host.Children.Add(actions);
        dialog.Content = host; dialog.ShowDialog();
    }

    private static string EscapeTableCell(string value)
    {
        var output = new System.Text.StringBuilder(); bool slash = false;
        foreach (char character in value.Replace("\r\n", " ", StringComparison.Ordinal).Replace('\n', ' ').Replace('\r', ' '))
        {
            if (character == '|' && !slash) output.Append("\\|"); else output.Append(character);
            slash = character == '\\' && !slash;
            if (character != '\\') slash = false;
        }
        return output.ToString().Trim();
    }

    private void MarkdownLocateClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: "preview" }) LocateMarkdownPreview();
        else LocateMarkdownEditor();
        e.Handled = true;
    }

    private void RefreshMarkdownWriting()
    {
        bool writing = CurrentTab is { Kind: TextKind.Markdown, IsReading: false };
        MarkdownWritingToolbar.Visibility = writing ? Visibility.Visible : Visibility.Collapsed;
        MarkdownLocateMenu.IsEnabled = writing && CurrentTab == markdownTab && markdownPreview is not null;
        if (!writing || CurrentTab is not { } tab) return;
        string text = tab.Editor.Text;
        int caret = Math.Clamp(tab.Editor.CaretIndex, 0, text.Length);
        int lineStart = caret == 0 ? 0 : text.LastIndexOf('\n', caret - 1) + 1;
        var marker = tab.MarkdownWriter.Markers.FirstOrDefault(m => m.Start == lineStart);
        if (marker is not null)
            MarkdownWritingState.Text = $"{(marker.Task ? "任务" : marker.Ordered ? "有序列表" : "无序列表")} · 第 {marker.Level + 1} 层";
        else
        {
            int end = text.IndexOfAny(['\r', '\n'], lineStart);
            string line = text[lineStart..(end < 0 ? text.Length : end)];
            var heading = MarkdownSyntax.HeadingPattern.Match(line);
            MarkdownWritingState.Text = heading.Success ? $"H{heading.Groups[1].Length} 标题"
                : MarkdownSyntax.QuotePattern.IsMatch(line) ? "引用" : "正文";
        }
        if (tab.Editor.SelectionLength > 0) MarkdownWritingState.Text += $" · 已选 {tab.Editor.SelectionLength} 字符";
    }

    private void QueueMarkdownLocate(EditorTab tab, bool fromEditor, bool viewport = false)
    {
        if (markdownLocating || markdownTab != tab || CurrentTab != tab || tab.IsReading) return;
        if (viewport && fromEditor != markdownLastSyncFromEditor && Environment.TickCount64 < markdownSuppressScrollUntil) return;
        markdownLocateFromEditor = fromEditor;
        markdownLocateEditorViewport = viewport;
        if (!markdownLocateTimer.IsEnabled) markdownLocateTimer.Start();
    }

    private bool CanLocateMarkdown(out EditorTab tab)
    {
        tab = CurrentTab!;
        return !markdownLocating && tab is { IsReading: false, Kind: TextKind.Markdown } &&
            markdownTab == tab && markdownPreview is not null && markdownText == tab.File.Text &&
            ReferenceEquals(DocumentHost.Content, markdownSplit);
    }

    private Block[] MarkdownNavigationBlocks()
    {
        if (ReferenceEquals(markdownNavigationDocument, markdownPreview!.Document)) return markdownNavigationBlocks;
        markdownNavigationDocument = markdownPreview.Document;
        static IEnumerable<Block> SourceBlocks(BlockCollection blocks)
        {
            foreach (var block in blocks)
            {
                if (block.Tag is ReadingBlock) yield return block;
                if (block is DocumentList list)
                    foreach (var item in list.ListItems)
                        foreach (var child in SourceBlocks(item.Blocks)) yield return child;
                else if (block is Section section)
                    foreach (var child in SourceBlocks(section.Blocks)) yield return child;
                else if (block is Table table)
                    foreach (var group in table.RowGroups)
                        foreach (var row in group.Rows)
                            foreach (var cell in row.Cells)
                                foreach (var child in SourceBlocks(cell.Blocks)) yield return child;
            }
        }
        markdownNavigationBlocks = SourceBlocks(markdownPreview.Document.Blocks).ToArray();
        return markdownNavigationBlocks;
    }

    // Locating a source block does not modify the user's source or preview selection.
    private bool LocateMarkdownPreview() => LocateMarkdownPreviewAt(null);

    private bool LocateMarkdownPreviewAt(int? sourceOffset)
    {
        if (!CanLocateMarkdown(out var tab)) return false;
        int source = sourceOffset ?? SourceOffset(tab, tab.Editor.CaretIndex);
        var blocks = MarkdownNavigationBlocks();
        var target = blocks.LastOrDefault(b => ((ReadingBlock)b.Tag).SourceStart <= source)
            ?? blocks.FirstOrDefault();
        if (target is null) return false;
        markdownLocating = true;
        markdownLastSyncFromEditor = true;
        markdownSuppressScrollUntil = Environment.TickCount64 + 80;
        try
        {
            if (sourceOffset is null) target.BringIntoView();
            else
            {
                var preview = markdownPreview!;
                var bounds = target.ContentStart.GetCharacterRect(LogicalDirection.Forward);
                if (bounds.IsEmpty) target.BringIntoView();
                else if (tab.Editor.VerticalOffset <= 0) preview.ScrollToHome();
                else if (tab.Editor.VerticalOffset + tab.Editor.ViewportHeight >= tab.Editor.ExtentHeight - 1)
                    preview.ScrollToEnd();
                else preview.ScrollToVerticalOffset(Math.Max(0, preview.VerticalOffset + bounds.Top - preview.Padding.Top));
            }
        }
        finally { markdownLocating = false; }
        return true;
    }

    private ReadingBlock? MarkdownBlockAt(TextPointer pointer)
    {
        for (var element = pointer.Parent as FrameworkContentElement; element is not null;
            element = element.Parent as FrameworkContentElement)
            if (element.Tag is ReadingBlock block) return block;
        return MarkdownNavigationBlocks().FirstOrDefault(b => pointer.CompareTo(b.ContentEnd) <= 0)?.Tag as ReadingBlock;
    }

    private bool LocateMarkdownEditor()
    {
        if (!CanLocateMarkdown(out var tab)) return false;
        var block = MarkdownBlockAt(markdownPreview!.Selection.Start);
        if (block is null) return false;
        markdownLocating = true;
        markdownLastSyncFromEditor = false;
        markdownSuppressScrollUntil = Environment.TickCount64 + 80;
        try
        {
            int offset = EditorOffset(tab, block.SourceStart);
            tab.Editor.Select(offset, 0);
            tab.Editor.ScrollToLine(Math.Max(0, tab.Editor.GetLineIndexFromCharacterIndex(offset)));
            tab.Editor.Focus();
        }
        finally { markdownLocating = false; }
        return true;
    }

    private void LocateMarkdownEditorViewport()
    {
        if (!CanLocateMarkdown(out var tab)) return;
        var pointer = markdownPreview!.GetPositionFromPoint(new Point(40, 8), true);
        var block = pointer is null ? null : MarkdownBlockAt(pointer);
        if (block is null) return;
        markdownLocating = true;
        markdownLastSyncFromEditor = false;
        markdownSuppressScrollUntil = Environment.TickCount64 + 80;
        try
        {
            var editor = tab.Editor;
            var bounds = editor.GetRectFromCharacterIndex(EditorOffset(tab, block.SourceStart));
            if (markdownPreview.VerticalOffset <= 0) editor.ScrollToVerticalOffset(0);
            else if (markdownPreview.VerticalOffset + markdownPreview.ViewportHeight >= markdownPreview.ExtentHeight - 1)
                editor.ScrollToVerticalOffset(editor.ExtentHeight);
            else if (!bounds.IsEmpty) editor.ScrollToVerticalOffset(Math.Max(0, editor.VerticalOffset + bounds.Top - editor.Padding.Top));
        }
        finally { markdownLocating = false; }
    }

    private void AttachMarkdownPreviewNavigation(MarkdownPreview preview)
    {
        preview.PreviewMouseDoubleClick += (_, e) =>
        {
            if (Keyboard.Modifiers != ModifierKeys.Control) return;
            if (LocateMarkdownEditor()) e.Handled = true;
        };
        preview.AddHandler(ScrollViewer.ScrollChangedEvent, new ScrollChangedEventHandler((_, e) =>
        {
            if (e.VerticalChange != 0 && (preview.IsMouseOver || preview.IsKeyboardFocusWithin) && CurrentTab is { } tab)
                QueueMarkdownLocate(tab, false, viewport: true);
        }));
    }
}
