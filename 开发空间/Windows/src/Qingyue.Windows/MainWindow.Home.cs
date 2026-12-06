using System.Windows;
using System.Windows.Controls;
using Qingyue.Core;
using System.Windows.Media;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private Grid? homeOverlay;
    private bool homeVisible;

    public bool HomeVisible => homeVisible;

    public void ShowHome()
    {
        if (Content is not Grid root) return;
        if (homeOverlay is null || !root.Children.Contains(homeOverlay))
        {
            homeOverlay = new Grid { Background = ResourceBrush("WindowBrush"), Visibility = Visibility.Collapsed };
            Grid.SetRowSpan(homeOverlay, Math.Max(1, root.RowDefinitions.Count));
            Grid.SetColumnSpan(homeOverlay, Math.Max(1, root.ColumnDefinitions.Count));
            root.Children.Add(homeOverlay);
        }
        BuildHomeContent(homeOverlay);
        homeOverlay.Visibility = Visibility.Visible;
        Title = "轻阅";
        homeVisible = true;
    }

    public void HideHome()
    {
        homeVisible = false;
        if (homeOverlay is not null) homeOverlay.Visibility = Visibility.Collapsed;
    }

    private Brush ResourceBrush(string key) => TryFindResource(key) as Brush ?? Brushes.Transparent;

    private void OpenFromHome(string path)
    {
        HideHome();
        _ = OpenPathsAsync([path]);
    }

    private void BuildHomeContent(Grid host)
    {
        host.Children.Clear();
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        var outer = new StackPanel { Margin = new Thickness(56, 40, 56, 40), MaxWidth = 1040, HorizontalAlignment = HorizontalAlignment.Center };

        var brand = new TextBlock { Text = "轻阅 / 浮光书房", FontSize = 24, FontWeight = FontWeights.SemiBold };
        var sub = new TextBlock { Text = "READING CONSTELLATION", FontSize = 10, Margin = new Thickness(0, 4, 0, 0) };
        sub.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        outer.Children.Add(brand);
        outer.Children.Add(sub);

        var quote = new TextBlock { Text = "把今天留给一页好文字。", FontSize = 32, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 26, 0, 4), TextWrapping = TextWrapping.Wrap };
        outer.Children.Add(quote);
        var hint = new TextBlock { Text = "继续上次阅读，或打开一份本机文档。", Margin = new Thickness(0, 2, 0, 22) };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        outer.Children.Add(hint);

        var items = readingList.Items.OrderByDescending(i => i.IsPinned).ThenByDescending(i => i.LastOpenedAt).ToArray();
        outer.Children.Add(Section("继续阅读"));
        var top = items.FirstOrDefault();
        if (top is not null)
        {
            var card = new Border { Padding = new Thickness(22), Margin = new Thickness(0, 8, 0, 18), CornerRadius = new CornerRadius(14), BorderThickness = new Thickness(1) };
            card.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
            card.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
            var stack = new StackPanel();
            stack.Children.Add(new TextBlock { Text = System.IO.Path.GetFileName(top.Path), FontSize = 22, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
            var dir = new TextBlock { Text = System.IO.Path.GetDirectoryName(top.Path) ?? "", Margin = new Thickness(0, 6, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis };
            dir.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            stack.Children.Add(dir);
            var progress = new TextBlock { Text = $"整本进度 {top.ProgressPercent}%" + (top.IsRead ? " · 已读" : ""), Margin = new Thickness(0, 14, 0, 10) };
            progress.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            stack.Children.Add(progress);
            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            actions.Children.Add(ActionButton("继续阅读", () => OpenFromHome(top.Path), primary: true));
            actions.Children.Add(ActionButton("打开文件…", () => { HideHome(); _ = ChooseOpenAsync(); }));
            stack.Children.Add(actions);
            card.Child = stack;
            outer.Children.Add(card);
        }
        else
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 8, 0, 18) };
            row.Children.Add(ActionButton("打开文件…", () => { HideHome(); _ = ChooseOpenAsync(); }, primary: true));
            outer.Children.Add(row);
        }

        outer.Children.Add(Section("阅读节奏"));
        var rhythm = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 8, 0, 8) };
        rhythm.Children.Add(RhythmButton("静读", "quiet"));
        rhythm.Children.Add(RhythmButton("编织", "weave"));
        rhythm.Children.Add(RhythmButton("纸感", "paper"));
        outer.Children.Add(rhythm);

        if (top is not null)
        {
            var headings = StarMapHeadings(top.Path);
            if (headings.Count > 0)
            {
                outer.Children.Add(Section("阅读星图"));
                var star = new WrapPanel { Margin = new Thickness(0, 8, 0, 8) };
                int index = 1;
                foreach (var heading in headings)
                {
                    string label = $"{index:00}. {Truncate(heading, 16)}";
                    star.Children.Add(Chip(label, () => OpenFromHome(top.Path)));
                    index++;
                }
                outer.Children.Add(star);
            }
        }

        var recent = settings.Recent.Where(p => System.IO.File.Exists(p)).Take(6).ToArray();
        if (recent.Length > 0)
        {
            outer.Children.Add(Section("最近阅读"));
            var wrap = new WrapPanel { Margin = new Thickness(0, 8, 0, 18) };
            foreach (var path in recent)
                wrap.Children.Add(Chip(System.IO.Path.GetFileName(path), () => OpenFromHome(path)));
            outer.Children.Add(wrap);
        }

        if (items.Length > 0)
        {
            outer.Children.Add(Section("阅读清单"));
            var list = new StackPanel { Margin = new Thickness(0, 8, 0, 18) };
            foreach (var entry in items.Take(8))
                list.Children.Add(ReadingRow(entry));
            outer.Children.Add(list);
        }

        outer.Children.Add(Section("摘录"));
        var excerpt = new TextBlock
        {
            Text = annotations.Items.Count > 0
                ? $"本机已保存 {annotations.Items.Count} 条摘录。打开文档后可在侧栏查看、跳回原文并导出阅读简报。"
                : "选中文字后点击“摘录”，可保存引文、备注、标签与颜色，全部保存在本机。",
            Margin = new Thickness(0, 8, 0, 8),
            TextWrapping = TextWrapping.Wrap
        };
        excerpt.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        outer.Children.Add(excerpt);

        scroll.Content = outer;
        host.Children.Add(scroll);
    }

    private static TextBlock Section(string text)
    {
        var block = new TextBlock { Text = text, FontSize = 16, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 18, 0, 0) };
        return block;
    }

    private Button ActionButton(string content, Action action, bool primary = false)
    {
        var button = new Button { Content = content, Margin = new Thickness(0, 0, 10, 0), MinWidth = 108, Padding = new Thickness(16, 8, 16, 8) };
        if (primary)
        {
            button.SetResourceReference(Control.BackgroundProperty, "AccentBrush");
            button.Foreground = Brushes.White;
        }
        button.Click += (_, _) => action();
        return button;
    }

    private Border Chip(string text, Action action)
    {
        var border = new Border { Padding = new Thickness(14, 8, 14, 8), Margin = new Thickness(0, 0, 10, 10), CornerRadius = new CornerRadius(9), BorderThickness = new Thickness(1), Cursor = System.Windows.Input.Cursors.Hand };
        border.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        border.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        var label = new TextBlock { Text = text, TextTrimming = TextTrimming.CharacterEllipsis, MaxWidth = 220 };
        border.Child = label;
        border.MouseLeftButtonUp += (_, _) => action();
        return border;
    }

    private Button RhythmButton(string label, string mode)
    {
        var button = new Button { Content = label, Margin = new Thickness(0, 0, 10, 0), MinWidth = 84 };
        button.Click += (_, _) => SetRhythm(mode);
        return button;
    }

    private void SetRhythm(string mode)
    {
        switch (mode)
        {
            case "quiet": settings.Sidebar = false; ConfigureReadingRhythm(ReadingFontCatalog.Normalize(settings.FontFamily), 1.75); break;
            case "paper": settings.Sidebar = true; ConfigureReadingRhythm("SimSun", 2.05); break;
            default: settings.Sidebar = true; ConfigureReadingRhythm(ReadingFontCatalog.Normalize(settings.FontFamily), 1.75); break;
        }
        try { settings.Save(dataDirectory); } catch { }
    }

    private void ConfigureReadingRhythm(string font, double lineHeight)
    {
        settings.FontFamily = font;
        settings.LineHeight = lineHeight;
        ApplySidebar();
        if (CurrentTab is { } tab && tab.IsReading) { tab.ReleaseReadingResources(); EnterReading(tab, CurrentSourceAnchor(tab)); RefreshCurrent(); }
    }

    private List<string> StarMapHeadings(string path)
    {
        try
        {
            var info = new System.IO.FileInfo(path);
            if (!info.Exists || info.Length > 2 * 1024 * 1024) return [];
            string text = System.IO.File.ReadAllText(path);
            var kind = TextServices.DetectKind(path, text);
            var model = ReadingModel.Build(text, kind);
            return model.Headings.Select(h => h.Title).Where(t => !string.IsNullOrWhiteSpace(t)).Take(6).ToList();
        }
        catch { return []; }
    }

    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max] + "…";

    private Border ReadingRow(ReadingListEntry entry)
    {
        var border = new Border { Padding = new Thickness(14, 9, 14, 9), Margin = new Thickness(0, 0, 0, 8), CornerRadius = new CornerRadius(9), BorderThickness = new Thickness(1), Cursor = System.Windows.Input.Cursors.Hand };
        border.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        border.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var name = new TextBlock { Text = System.IO.Path.GetFileName(entry.Path), TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        var pct = new TextBlock { Text = $"{(entry.IsRead ? "已读" : entry.ProgressPercent + "%")}", Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        pct.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        Grid.SetColumn(name, 0);
        Grid.SetColumn(pct, 1);
        grid.Children.Add(name);
        grid.Children.Add(pct);
        border.Child = grid;
        border.MouseLeftButtonUp += (_, _) => OpenFromHome(entry.Path);
        return border;
    }
}
