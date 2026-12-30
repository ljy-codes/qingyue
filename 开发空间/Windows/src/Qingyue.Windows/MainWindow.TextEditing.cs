using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private void AttachTextEditing(EditorTab tab)
    {
        var overlay = new EditingOverlay(tab);
        Grid.SetColumn(overlay, 1);
        Panel.SetZIndex(overlay, 2);
        tab.EditorSurface.Children.Add(overlay);
        tab.Editor.Loaded += (_, _) => RefreshEditingOverlay(tab);
        tab.Editor.TextChanged += (_, e) =>
        {
            CheckScopeBoundary(tab, e);
            overlay.InvalidateVisual();
        };
        tab.Editor.AddHandler(ScrollViewer.ScrollChangedEvent,
            new ScrollChangedEventHandler((_, _) => overlay.InvalidateVisual()));
        if (tab.File.IsReadOnlyTail) return;
        tab.Editor.ContextMenuOpening += (_, _) =>
        {
            var menu = new ContextMenu { PlacementTarget = tab.Editor };
            foreach (var command in new[] { ApplicationCommands.Undo, ApplicationCommands.Redo,
                ApplicationCommands.Cut, ApplicationCommands.Copy, ApplicationCommands.Paste, ApplicationCommands.SelectAll })
                menu.Items.Add(new MenuItem { Command = command, CommandTarget = tab.Editor });
            if (!tab.IsReading && !tab.Editor.IsReadOnly)
            {
                menu.Items.Add(new Separator());
                PopulateFormatMenu(menu, tab);
            }
            AddSearch(menu, () => tab.Editor.SelectedText);
            tab.Editor.ContextMenu = menu;
        };
        tab.Editor.ContextMenu = new ContextMenu();
    }

    private void RefreshEditingOverlay(EditorTab tab)
    {
        var overlay = tab.EditorSurface.Children.OfType<EditingOverlay>().FirstOrDefault();
        if (overlay == null) return;
        overlay.Whitespace = WhitespaceMenu.IsChecked && !tab.IsReading && !tab.Editor.IsReadOnly;
        overlay.Scope = replacementScope?.Tab == tab && !scopeInvalid && !tab.IsReading
            ? (replacementScope.Start, replacementScope.End) : null;
        overlay.InvalidateVisual();
    }

    private void OpenFormatMenu(object sender, RoutedEventArgs e)
    {
        if (CurrentTab is not { IsReading: false } tab || tab.Editor.IsReadOnly) return;
        var menu = new ContextMenu { PlacementTarget = FormatMenuButton, Placement = PlacementMode.Bottom };
        PopulateFormatMenu(menu, tab);
        menu.IsOpen = true;
    }

    private void PopulateFormatMenu(ContextMenu menu, EditorTab tab)
    {
        bool selected = tab.Editor.SelectionLength > 0;
        void Item(string name, Action action, bool enabled = true)
        {
            var item = new MenuItem { Header = name, IsEnabled = enabled };
            item.Click += (_, _) =>
            {
                if (CurrentTab != tab || tab.IsReading || tab.Editor.IsReadOnly) return;
                try { action(); } catch (Exception ex) { Notify(ex.Message, "整理未完成"); }
            };
            menu.Items.Add(item);
        }
        if (tab.Kind == TextKind.Markdown)
        {
            Item("加粗 / 取消加粗", () => tab.MarkdownWriter.Execute(MarkdownEditAction.Bold), selected);
            Item("字体颜色…", () => ChooseColor(tab), selected);
            menu.Items.Add(new Separator());
        }
        Item("格式化全文", () => FormatRange(tab, false));
        Item("格式化选区", () => FormatRange(tab, true), selected);
        Item("预览更改…", () => FormatRange(tab, selected, preview: true));
        if (tab.Kind == TextKind.Plain)
        {
            menu.Items.Add(new Separator());
            menu.Items.Add(new MenuItem { Header = selected ? "快捷整理 · 选区" : "快捷整理 · 全文", IsEnabled = false });
            var only = new TextFormattingOptions { Outline = false, HeadingGap = false,
                TrimTrailingWhitespace = false, CollapseBlankLines = false, ExpandLeadingTabs = false };
            Item("只清行尾空格", () => FormatRange(tab, selected, only with { TrimTrailingWhitespace = true }));
            Item("合并复制断行", () => FormatRange(tab, selected, only with { JoinWrappedLines = true }));
            Item("段首缩进", () => FormatRange(tab, selected, only with { IndentParagraphs = true }));
            var numbering = only with { Outline = true, Renumber = true };
            Item("整理编号", () => FormatRange(tab, selected, numbering));
            Item("整理编号（从 1 开始）", () => FormatRange(tab, true, numbering, restart: true), selected);
        }
        menu.Items.Add(new Separator());
        Item("格式化选项…", ShowFormattingOptions);
    }

    private static (int Start, int End) EditorSelection(EditorTab tab)
    {
        int start = tab.Editor.SelectionStart;
        return (SourceOffset(tab, start), SourceOffset(tab, start + tab.Editor.SelectionLength));
    }

    private static void EditLines(EditorTab tab, LineAction action)
    {
        if (tab.IsReading || tab.Editor.IsReadOnly || tab.File.IsReadOnlyTail) return;
        var (start, end) = EditorSelection(tab);
        if (LogicalLines.Edit(tab.File.Text, start, end - start, action) is { } edit)
            ApplySourceEdit(tab, edit);
    }

    private static void ApplySourceEdit(EditorTab tab, MarkdownEdit edit)
    {
        var editor = tab.Editor;
        int start = EditorOffset(tab, edit.Start);
        editor.BeginChange();
        try
        {
            editor.Select(start, EditorOffset(tab, edit.Start + edit.Length) - start);
            editor.SelectedText = edit.Text;
        }
        finally { editor.EndChange(); }
        int selection = EditorOffset(tab, edit.SelectionStart);
        editor.Select(selection, EditorOffset(tab, edit.SelectionStart + edit.SelectionLength) - selection);
        editor.Focus();
    }
}

// A sibling of the TextBox: never inserts markers into the text store, clipboard or export.
internal sealed class EditingOverlay : FrameworkElement
{
    private readonly EditorTab tab;
    internal bool Whitespace { get; set; }
    internal (int Start, int End)? Scope { get; set; }

    internal EditingOverlay(EditorTab tab)
    {
        this.tab = tab;
        IsHitTestVisible = false;
        ClipToBounds = true;
    }

    protected override void OnRender(DrawingContext dc)
    {
        var editor = tab.Editor;
        if ((!Whitespace && Scope == null) || !editor.IsLoaded || !editor.IsArrangeValid || tab.IsReading) return;
        int first = editor.GetFirstVisibleLineIndex(), last = editor.GetLastVisibleLineIndex();
        if (first < 0 || last < first) return;
        var tint = new SolidColorBrush(Color.FromArgb(45, 74, 154, 235));
        var typeface = new Typeface(editor.FontFamily, editor.FontStyle, editor.FontWeight, editor.FontStretch);
        var symbols = new Dictionary<char, FormattedText>();
        var ink = TryFindResource("MutedBrush") as Brush ?? Brushes.Gray;
        double dpi = VisualTreeHelper.GetDpi(editor).PixelsPerDip;
        string text = editor.Text;
        int left = Scope is { } range ? tab.Positions.ToEditor(range.Start) : 0;
        int right = Scope is { } span ? tab.Positions.ToEditor(span.End) : 0;
        for (int line = first; line <= last; line++)
        {
            int a = editor.GetCharacterIndexFromLineIndex(line);
            if (a < 0) continue;
            int b = Math.Min(text.Length, a + editor.GetLineLength(line));
            if (left < b && right > a)
            {
                var from = editor.GetRectFromCharacterIndex(Math.Max(left, a));
                var to = editor.GetRectFromCharacterIndex(Math.Min(right, b) - 1, true);
                if (!from.IsEmpty && !to.IsEmpty)
                    dc.DrawRectangle(tint, null, new Rect(from.Left, from.Top, Math.Max(3, to.Left - from.Left), from.Height));
            }
            if (!Whitespace) continue;
            var lineStart = editor.GetRectFromCharacterIndex(a);
            if (lineStart.IsEmpty) continue;
            int visible = editor.GetCharacterIndexFromPoint(new Point(0, lineStart.Top + 1), true);
            if (visible >= a && visible < b) a = visible;
            for (int i = a; i < b && i - a < 4096; i++)
            {
                char mark = text[i] switch { ' ' => '·', '　' => '□', '\t' => '→', '\n' => '↵', _ => '\0' };
                if (mark == '\0') continue;
                var rect = editor.GetRectFromCharacterIndex(i > 0 && text[i - 1] == '\r' ? i - 1 : i);
                if (rect.IsEmpty || rect.Left > ActualWidth) continue;
                if (!symbols.TryGetValue(mark, out var symbol))
                    symbols[mark] = symbol = new FormattedText(mark.ToString(), CultureInfo.CurrentCulture,
                        FlowDirection.LeftToRight, typeface, editor.FontSize * .8, ink, dpi);
                dc.DrawText(symbol, new Point(rect.Left, rect.Top + (rect.Height - symbol.Height) / 2));
            }
        }
    }
}
