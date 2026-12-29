using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Win32;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private string DisplayPath(EditorTab tab)
    {
        if (tab.File.Path is not { } path) return tab.File.Title;
        if (settings.WorkspaceRoot is { } root)
        {
            var relative = Path.GetRelativePath(root, path);
            if (!Path.IsPathRooted(relative) && !relative.StartsWith(@"..\")) return relative;
        }
        return Path.GetFileName(path);
    }

    private void ResetDay()
    {
        var today = DateOnly.FromDateTime(DateTime.Now);
        if (settings.WritingDay == today) return;
        settings.WritingDay = today;
        settings.TodayWords = 0;
    }

    private void RecordWriting(EditorTab tab)
    {
        if (tab.Kind != TextKind.Plain) return;
        ResetDay();
        int count = Writing.Count(tab.File.Text);
        if (tab.Editor.IsKeyboardFocusWithin && !restoringHistory)
            settings.TodayWords += Math.Max(0, count - tab.WordCount);
        tab.WordCount = count;
    }

    private void ConfigureWriting(EditorTab tab)
    {
        var editor = tab.Editor;
        bool prose = tab.Kind == TextKind.Plain && !tab.File.IsReadOnlyTail;
        editor.FontFamily = new FontFamily((prose ? settings.WritingFont : 3) switch
        {
            0 => "Microsoft YaHei UI", 1 => "SimSun", 2 => "LXGW WenKai, 霞鹜文楷, Microsoft YaHei UI",
            _ => "Cascadia Mono, Consolas, Microsoft YaHei UI"
        });
        if (prose)
        {
            // TextBox line-index APIs use FontFamily.LineSpacing, including on empty lines.
            var face = editor.FontFamily;
            var family = new FontFamily { LineSpacing = 1.75, Baseline = face.Baseline + (1.75 - face.LineSpacing) / 2 };
            family.FamilyMaps.Add(new FontFamilyMap { Target = face.Source });
            editor.FontFamily = family;
        }
        if (prose) tab.WordCount = Writing.Count(tab.File.Text);
        UpdateWritingView(tab, false);
    }

    private void UpdateWritingView(EditorTab tab, bool moved)
    {
        var editor = tab.Editor;
        bool prose = tab.Kind == TextKind.Plain && !tab.File.IsReadOnlyTail;
        bool center = prose && settings.Typewriter && focusMode;
        var inset = prose && settings.WritingWidth > 0 ? Math.Max(18, (editor.ActualWidth - settings.WritingWidth) / 2) : 18;
        var padding = new Thickness(inset, 20, inset + 6, 24);
        if (editor.Padding != padding) editor.Padding = padding;
        if (syntaxLayers.TryGetValue(tab, out var layer))
        {
            layer.HighlightLine = prose && settings.HighlightLine;
            layer.Dim = prose && focusMode && settings.DimParagraphs;
            layer.InvalidateVisual();
        }
        if (!center || !moved || tab.CenterPending || !editor.IsLoaded) return;
        tab.CenterPending = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () =>
        {
            tab.CenterPending = false;
            if (tab != CurrentTab || !editor.IsVisible || !focusMode || !settings.Typewriter) return;
            var r = editor.GetRectFromCharacterIndex(editor.CaretIndex);
            if (r.IsEmpty) return;
            var offset = Math.Max(0, editor.VerticalOffset + r.Top + r.Height / 2 - editor.ActualHeight / 2);
            // Only reserve the empty space beyond the last line, never cover text below the caret.
            double tail = Math.Max(24, offset + editor.ActualHeight - editor.Padding.Top - editor.ExtentHeight);
            editor.Padding = new Thickness(editor.Padding.Left, 20, editor.Padding.Right, Math.Min(editor.ActualHeight / 2, tail));
            editor.UpdateLayout();
            editor.ScrollToVerticalOffset(offset);
        });
    }

    private bool restoringHistory;
    private Task historyWrites = Task.CompletedTask;
    private void InitializeHistory()
    {
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMinutes(5) };
        timer.Tick += (_, _) =>
        {
            if (exitInProgress) return;
            foreach (var tab in tabs.Where(t => t.File.IsDirty)) SaveHistory(tab, true);
        };
        Closed += (_, _) => timer.Stop();
        timer.Start();
    }

    private void SaveHistory(EditorTab tab, bool auto)
    {
        if (tab.Kind != TextKind.Plain || tab.File.IsReadOnlyTail || tab.File.Path is not { } path) return;
        var text = tab.File.Text;
        historyWrites = historyWrites.ContinueWith(_ =>
        {
            try { new WritingHistory(dataDirectory, path).Save(text, auto); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
            { Dispatcher.BeginInvoke(() => StatusText.Text = "本地快照未保存：" + ex.Message); }
        }, TaskScheduler.Default);
    }

    private Window WritingPanel(string title, int width, int height, out DockPanel body)
    {
        var area = WindowWorkArea.Available(this);
        var dialog = new Window { Title = title, Width = Math.Min(area.Width - 24, width), Height = Math.Min(area.Height - 24, height),
            MinWidth = 360, MinHeight = 300, WindowStartupLocation = WindowStartupLocation.CenterOwner,
            Content = new Border { Padding = new Thickness(16), Child = body = new DockPanel() } };
        ((Border)dialog.Content).SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        ReaderWindowTheme.Apply(dialog, this);
        dialog.SetResourceReference(BackgroundProperty, "WindowBrush");
        dialog.SetResourceReference(ForegroundProperty, "TextBrush");
        dialog.SourceInitialized += (_, _) => NativeTitleBarTheme.Apply(dialog, settings.Dark);
        return dialog;
    }

    private static TextBlock PanelLabel(string text, double size = 14) => new()
    {
        Text = text, FontSize = size, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 4, 0, 10),
        TextTrimming = TextTrimming.CharacterEllipsis
    };

    private void ShowWritingStats(EditorTab tab)
    {
        ResetDay();
        var dialog = WritingPanel("写作统计", 480, 552, out var body);
        var top = new StackPanel();
        DockPanel.SetDock(top, Dock.Top);
        body.Children.Add(top);
        top.Children.Add(PanelLabel("写作统计 · " + tab.File.Title, 17));
        int total = tab.WordCount;
        top.Children.Add(PanelLabel($"全文 {total} 字 · 已选 {Writing.Count(tab.Editor.SelectedText)} 字 · 预计阅读 {(total + 379) / 380} 分钟", 13));
        var progress = PanelLabel("");
        var bar = new ProgressBar { Height = 8, Maximum = 100, Margin = new Thickness(0,0,0,12) };
        bar.SetResourceReference(ForegroundProperty, "AccentBrush");
        top.Children.Add(progress);
        top.Children.Add(bar);
        void Update()
        {
            double percent = 100d * settings.TodayWords / settings.WritingGoal;
            progress.Text = $"今日写作 {settings.TodayWords} / {settings.WritingGoal} 字（{percent:F0}%）";
            bar.Value = Math.Min(100, percent);
        }
        Update();
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0,0,0,12) };
        var goal = new TextBox { Text = settings.WritingGoal.ToString(), Width = 90, TextAlignment = TextAlignment.Right, Margin = new Thickness(8,0,8,0) };
        row.Children.Add(PanelLabel("今日目标（字）", 12));
        row.Children.Add(goal);
        row.Children.Add(PageButton("更新目标", () =>
        {
            if (!int.TryParse(goal.Text, out int n) || n is < 1 or > 10000000)
            { MessageBox.Show(dialog, "目标请输入 1 到 10000000 之间的整数。"); return; }
            settings.WritingGoal = n;
            Update(); RefreshLocation(); SchedulePersist();
        }));
        top.Children.Add(row);
        top.Children.Add(PanelLabel("章节字数分布（点击跳转）", 13));
        var chapters = new StackPanel();
        body.Children.Add(new ScrollViewer { Content = chapters, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        var text = tab.File.Text;
        var headings = ReadingModel.Build(text, TextKind.Plain).Headings.ToList();
        if (headings.Count == 0) headings.Add(new("全文", 0, 0));
        else if (headings[0].SourceStart > 0) headings.Insert(0, new("开头 / 前言", 0, 0));
        int? target = null;
        for (int i = 0; i < headings.Count; i++)
        {
            var h = headings[i];
            int end = i + 1 < headings.Count ? headings[i + 1].SourceStart : text.Length;
            int count = Writing.Count(text.AsSpan(h.SourceStart, end - h.SourceStart));
            var button = PageButton($"{h.Title}    （{count} 字）", () => { target = h.SourceStart; dialog.Close(); });
            button.HorizontalContentAlignment = HorizontalAlignment.Left;
            button.Margin = new Thickness(0,0,0,5);
            chapters.Children.Add(button);
        }
        Modal(() => dialog.ShowDialog());
        if (target is int offset) { tab.Editor.CaretIndex = EditorOffset(tab, offset); tab.Editor.Focus(); ScrollToCaret(tab); }
    }

    private async void ShowHistory(EditorTab tab)
    {
        if (tab.File.Path is not { } path) { StatusText.Text = "请先保存 TXT 文档。"; return; }
        await historyWrites;
        if (tab != CurrentTab || tab.IsReading || tab.File.Path != path || tab.File.IsReadOnlyTail || exitInProgress) return;
        var history = new WritingHistory(dataDirectory, path);
        var dialog = WritingPanel("本地历史版本 · " + tab.File.Title, 880, 612, out var body);
        var top = new DockPanel();
        var mode = new StackPanel { Orientation = Orientation.Horizontal };
        bool showFull = false;
        var compare = PageButton("与当前内容对比", () => { });
        var full = PageButton("快照全文", () => { });
        mode.Children.Add(compare);
        mode.Children.Add(full);
        DockPanel.SetDock(mode, Dock.Right);
        top.Children.Add(mode);
        top.Children.Add(PanelLabel(tab.File.Title, 16));
        DockPanel.SetDock(top, Dock.Top);
        body.Children.Add(top);
        var footer = new DockPanel { Margin = new Thickness(0,12,0,0) };
        DockPanel.SetDock(footer, Dock.Bottom);
        body.Children.Add(footer);
        var list = new ListBox { Width = 218, Margin = new Thickness(0,12,12,0) };
        body.Children.Add(list);
        var preview = new RichTextBox { IsReadOnly = true, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Margin = new Thickness(0,12,0,0), BorderThickness = new Thickness(0), FontSize = 13 };
        preview.SetResourceReference(BackgroundProperty, "EditorBrush");
        preview.SetResourceReference(ForegroundProperty, "TextBrush");
        body.Children.Add(preview);
        var info = PanelLabel("", 12);
        string? snapshot = null, restore = null;
        var apply = PageButton("恢复此版本", () => { if (snapshot != null) { restore = snapshot; dialog.Close(); } }, true);
        var copy = PageButton("另存为副本…", () =>
        {
            if (snapshot == null) return;
            var save = new SaveFileDialog { Filter = "文本|*.txt", FileName = Path.GetFileNameWithoutExtension(path) + "-副本.txt" };
            if (save.ShowDialog(dialog) != true) return;
            try
            {
                if (tabs.Any(t => string.Equals(t.File.Path, save.FileName, StringComparison.OrdinalIgnoreCase))) throw new IOException("不能覆盖已打开的文件。");
                new DocumentFile(snapshot).Save(save.FileName, true);
            }
            catch (Exception ex) { MessageBox.Show(dialog, ex.Message); }
        });
        var delete = PageButton("删除此快照", () => { });
        delete.Click += (_, _) =>
        {
            if (list.SelectedItem is not ListBoxItem { Tag: WritingHistory.Entry entry }) return;
            if (MessageBox.Show(dialog, "确定删除此快照？", "本地历史版本", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
            try { history.Delete(entry); Reload(); } catch (Exception ex) { MessageBox.Show(dialog, ex.Message); }
        };
        foreach (var button in new[] { apply, copy, delete })
        {
            button.Margin = new Thickness(6,0,0,0);
            DockPanel.SetDock(button, Dock.Right);
            footer.Children.Add(button);
        }
        footer.Children.Add(info);
        void Reload()
        {
            list.Items.Clear();
            var entries = history.List();
            for (int i = 0; i < entries.Count; i++)
            {
                var e = entries[i];
                int delta = e.Lines - (i + 1 < entries.Count ? entries[i + 1].Lines : 0);
                list.Items.Add(new ListBoxItem { Tag = e, Padding = new Thickness(8),
                    Content = $"{e.Time:MM-dd HH:mm:ss} · {(e.Auto ? "自动快照" : "手动保存")}\n{e.Words} 字 · {delta:+0;-0;±0} 行" });
            }
            list.SelectedIndex = entries.Count == 0 ? -1 : 0;
            if (entries.Count == 0) Render();
        }
        void Render()
        {
            compare.SetResourceReference(BackgroundProperty, showFull ? "PanelBrush" : "SelectionBrush");
            full.SetResourceReference(BackgroundProperty, showFull ? "SelectionBrush" : "PanelBrush");
            snapshot = null;
            apply.IsEnabled = copy.IsEnabled = delete.IsEnabled = false;
            var doc = preview.Document = new FlowDocument { PagePadding = new Thickness(16) };
            info.Text = "暂无历史版本，保存后生成快照。";
            if (list.SelectedItem is not ListBoxItem { Tag: WritingHistory.Entry entry }) return;
            delete.IsEnabled = true;
            try
            {
                snapshot = history.Read(entry);
                apply.IsEnabled = copy.IsEnabled = true;
                info.Text = "恢复后可用 Ctrl+Z 撤销";
                if (showFull) { doc.Blocks.Add(new Paragraph(new Run(snapshot))); return; }
                int added = 0, removed = 0;
                bool second = false;
                var p = new Paragraph { LineHeight = 20 };
                doc.Blocks.Add(p);
                foreach (var line in TextDiff.Build(snapshot, tab.File.Text))
                {
                    bool plus = line.Kind == TextDiffLineKind.Added || line.Kind == TextDiffLineKind.Changed && second;
                    bool minus = line.Kind == TextDiffLineKind.Removed || line.Kind == TextDiffLineKind.Changed && !second;
                    if (line.Kind == TextDiffLineKind.Changed) second = !second;
                    if (plus) added++;
                    if (minus) removed++;
                    var run = new Run((plus ? "+ " : minus ? "− " : "  ") + line.Text + "\n");
                    if (plus || minus) run.Background = new SolidColorBrush(plus ? Color.FromArgb(72,69,174,69) : Color.FromArgb(76,222,82,67));
                    p.Inlines.Add(run);
                }
                info.Text = $"与当前编辑对比 · −{removed} 行 / +{added} 行 · 恢复可撤销";
                preview.ScrollToHome();
            }
            catch (Exception ex) { info.Text = ex.Message; info.ToolTip = ex.Message; doc.Blocks.Add(new Paragraph(new Run(ex.Message + " 请切换快照全文。"))); }
        }
        list.SelectionChanged += (_, _) => Render();
        compare.Click += (_, _) => { showFull = false; Render(); };
        full.Click += (_, _) => { showFull = true; Render(); };
        try { Reload(); } catch (Exception ex) { StatusText.Text = ex.Message; return; }
        Modal(() => dialog.ShowDialog());
        if (restore == null || CurrentTab != tab || tab.File.Path != path || tab.Editor.IsReadOnly) return;
        restoringHistory = true;
        try { ApplySourceEdit(tab, new MarkdownEdit(0, tab.File.Text.Length, restore, 0, 0)); }
        finally { restoringHistory = false; }
        StatusText.Text = "已恢复快照 · Ctrl+Z 可撤销 · Ctrl+S 保存";
    }
}
