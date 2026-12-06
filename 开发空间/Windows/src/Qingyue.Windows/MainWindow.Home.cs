using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using Qingyue.Core;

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
        var root = new Grid();
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(64) });
        root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        root.Children.Add(BuildRail());

        var content = new Grid { Margin = new Thickness(40, 26, 40, 20) };
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        content.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetColumn(content, 1);
        root.Children.Add(content);

        // header: brand + search
        var header = new Grid();
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var brand = new StackPanel();
        brand.Children.Add(new TextBlock { Text = "轻阅 / 浮光书房", FontSize = 22, FontWeight = FontWeights.SemiBold });
        var bsub = new TextBlock { Text = "READING CONSTELLATION", FontSize = 10, Margin = new Thickness(0, 3, 0, 0) };
        bsub.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        brand.Children.Add(bsub);
        header.Children.Add(brand);
        var search = new Border
        {
            Height = 36, CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1),
            Margin = new Thickness(40, 2, 0, 0), VerticalAlignment = VerticalAlignment.Center,
            Padding = new Thickness(14, 0, 14, 0), Cursor = System.Windows.Input.Cursors.IBeam
        };
        search.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        search.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        Grid.SetColumn(search, 1);
        var searchText = new TextBlock { Text = "Ctrl+K   搜索文档或执行命令…", VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
        searchText.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        search.Child = searchText;
        search.MouseLeftButtonUp += (_, _) => { HideHome(); QuickOpenFromHome(); };
        header.Children.Add(search);
        Grid.SetRow(header, 0);
        content.Children.Add(header);

        // quote
        var quoteBlock = new StackPanel { Margin = new Thickness(0, 26, 0, 6) };
        quoteBlock.Children.Add(new TextBlock { Text = "把今天留给一页好文字。", FontSize = 34, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        var hint = new TextBlock { Text = "继续上次阅读，或打开一份本机文档。", Margin = new Thickness(0, 6, 0, 0) };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        quoteBlock.Children.Add(hint);
        Grid.SetRow(quoteBlock, 1);
        content.Children.Add(quoteBlock);

        // body two columns
        var body = new Grid { Margin = new Thickness(0, 20, 0, 0) };
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(2, GridUnitType.Star) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(22) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetRow(body, 2);
        content.Children.Add(body);

        var left = new StackPanel();
        Grid.SetColumn(left, 0); body.Children.Add(left);
        var right = new StackPanel();
        Grid.SetColumn(right, 2); body.Children.Add(right);

        var items = readingList.Items.OrderByDescending(i => i.IsPinned).ThenByDescending(i => i.LastOpenedAt).ToArray();
        var top = items.FirstOrDefault();
        left.Children.Add(BuildContinueCard(top));

        var headings = top is null ? new List<string>() : StarMapHeadings(top.Path);
        left.Children.Add(BuildStarCard(headings, top));

        right.Children.Add(BuildRhythmCard());
        right.Children.Add(BuildRecentCard(items));

        var footer = new TextBlock { Text = "本地数据 · 阅读清单与摘录保存在本机", Margin = new Thickness(0, 8, 0, 0) };
        footer.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        Grid.SetRow(footer, 3);
        content.Children.Add(footer);

        host.Children.Add(root);
    }

    private UIElement BuildRail()
    {
        var rail = new Border { BorderThickness = new Thickness(0, 0, 1, 0) };
        rail.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        rail.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        var stack = new StackPanel { Margin = new Thickness(0, 18, 0, 0) };
        stack.Children.Add(RailButton("\uE80F", "书房", active: true, null));
        stack.Children.Add(RailButton("\uE8B7", "打开文件", false, () => { HideHome(); _ = ChooseOpenAsync(); }));
        stack.Children.Add(RailButton("\uE90A", "摘录", false, null));
        stack.Children.Add(RailButton("\uE718", "书签", false, null));
        stack.Children.Add(RailButton("\uE713", "设置", false, () => { HideHome(); ShowReadingAppearance(); }));
        rail.Child = stack;
        return rail;
    }

    private Button RailButton(string glyph, string tip, bool active, Action? action)
    {
        var button = new Button
        {
            Content = new TextBlock { Text = glyph, FontFamily = new FontFamily("Segoe MDL2 Assets"), FontSize = 17, HorizontalAlignment = HorizontalAlignment.Center },
            Width = 38, Height = 38, Margin = new Thickness(0, 0, 0, 10), ToolTip = tip,
            HorizontalAlignment = HorizontalAlignment.Center, Padding = new Thickness(0), BorderThickness = new Thickness(0)
        };
        if (active)
        {
            button.SetResourceReference(Control.BackgroundProperty, "AccentBrush");
            button.Foreground = Brushes.White;
        }
        else
        {
            button.SetResourceReference(Control.BackgroundProperty, "WindowBrush");
            button.SetResourceReference(Control.ForegroundProperty, "MutedBrush");
        }
        if (action is not null) button.Click += (_, _) => action();
        return button;
    }

    private Border Card(string title, UIElement content)
    {
        var border = new Border { Padding = new Thickness(20), Margin = new Thickness(0, 0, 0, 16), CornerRadius = new CornerRadius(16), BorderThickness = new Thickness(1) };
        border.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        border.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        var stack = new StackPanel();
        var t = new TextBlock { Text = title, FontSize = 13, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 12) };
        t.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        stack.Children.Add(t);
        stack.Children.Add(content);
        border.Child = stack;
        return border;
    }

    private UIElement BuildContinueCard(ReadingListEntry? top)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var left = new StackPanel();
        if (top is null)
        {
            left.Children.Add(new TextBlock { Text = "还没有阅读记录", FontSize = 20, FontWeight = FontWeights.SemiBold });
            var sub = new TextBlock { Text = "打开一份文档，开始你的第一段阅读。", Margin = new Thickness(0, 10, 0, 16) };
            sub.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            left.Children.Add(sub);
            left.Children.Add(ActionButton("打开文件…", () => { HideHome(); _ = ChooseOpenAsync(); }, primary: true));
        }
        else
        {
            string name = System.IO.Path.GetFileNameWithoutExtension(top.Path);
            left.Children.Add(new TextBlock { Text = string.IsNullOrWhiteSpace(name) ? System.IO.Path.GetFileName(top.Path) : name, FontSize = 30, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
            var meta = new TextBlock { Text = "本机文档 · " + System.IO.Path.GetExtension(top.Path), Margin = new Thickness(0, 6, 0, 0) };
            meta.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            left.Children.Add(meta);
            var snippet = new TextBlock { Text = Snippet(top.Path), Margin = new Thickness(0, 14, 0, 0), TextWrapping = TextWrapping.Wrap, MaxHeight = 96, TextTrimming = TextTrimming.CharacterEllipsis };
            snippet.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            left.Children.Add(snippet);
            var actions = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 18, 0, 0) };
            actions.Children.Add(ActionButton("继续阅读", () => OpenFromHome(top.Path), primary: true));
            actions.Children.Add(ActionButton("打开文件", () => { HideHome(); _ = ChooseOpenAsync(); }));
            left.Children.Add(actions);
            var foot = new TextBlock { Text = $"整本进度 {top.ProgressPercent}%" + (top.IsRead ? " · 已读" : "") + " · 上次位置已保存", Margin = new Thickness(0, 16, 0, 0) };
            foot.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            left.Children.Add(foot);
        }
        Grid.SetColumn(left, 0); grid.Children.Add(left);
        if (top is not null)
        {
            var ring = ProgressRing(top.ProgressPercent);
            ring.VerticalAlignment = VerticalAlignment.Center; ring.Margin = new Thickness(24, 0, 4, 0);
            Grid.SetColumn(ring, 1); grid.Children.Add(ring);
        }
        return Card("继续阅读", grid);
    }

    private UIElement BuildStarCard(List<string> headings, ReadingListEntry? top)
    {
        var wrap = new WrapPanel();
        if (top is null) wrap.Children.Add(Muted("继续阅读后会显示章节节点。"));
        else if (headings.Count == 0) wrap.Children.Add(Muted("此文档没有章节标题；继续阅读会恢复上次位置。"));
        else { int i = 1; foreach (var h in headings) { string label = $"{i:00}. {Truncate(h, 14)}"; string path = top.Path; wrap.Children.Add(Chip(label, () => OpenFromHome(path))); i++; } }
        return Card("阅读星图", wrap);
    }

    private UIElement BuildRhythmCard()
    {
        var stack = new StackPanel();
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(RhythmButton("静读", "quiet", active: true));
        row.Children.Add(RhythmButton("编织", "weave", false));
        row.Children.Add(RhythmButton("纸感", "paper", false));
        stack.Children.Add(row);
        var hint = new TextBlock { Text = "静读隐藏摘录，编织展开上下文。", Margin = new Thickness(0, 12, 0, 0), TextWrapping = TextWrapping.Wrap };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        stack.Children.Add(hint);
        return Card("阅读节奏", stack);
    }

    private UIElement BuildRecentCard(ReadingListEntry[] items)
    {
        var stack = new StackPanel();
        var paths = items.Select(i => i.Path).Concat(settings.Recent).Where(System.IO.File.Exists).Distinct(StringComparer.OrdinalIgnoreCase).Take(6).ToArray();
        if (paths.Length == 0) { stack.Children.Add(Muted("暂无最近阅读。")); return Card("最近阅读", stack); }
        foreach (var path in paths)
        {
            var btn = new Button { Content = System.IO.Path.GetFileName(path), HorizontalContentAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 8), Height = 34, BorderThickness = new Thickness(1) };
            btn.SetResourceReference(Control.BackgroundProperty, "WindowBrush");
            btn.SetResourceReference(Control.BorderBrushProperty, "BorderBrush");
            btn.Click += (_, _) => OpenFromHome(path);
            stack.Children.Add(btn);
        }
        return Card("最近阅读", stack);
    }

    private FrameworkElement ProgressRing(double percent)
    {
        double size = 128, p = Math.Clamp(percent, 0, 100);
        var grid = new Grid { Width = size, Height = size };
        var bg = new Ellipse { Stroke = ResourceBrush("BorderBrush"), StrokeThickness = 8 };
        grid.Children.Add(bg);
        if (p >= 99.9)
            grid.Children.Add(new Ellipse { Stroke = ResourceBrush("AccentBrush"), StrokeThickness = 8 });
        else if (p > 0)
        {
            double r = (size - 8) / 2, cx = size / 2, cy = size / 2;
            double start = -Math.PI / 2, end = start + p / 100 * 2 * Math.PI;
            var geo = new StreamGeometry();
            using (var ctx = geo.Open())
            {
                ctx.BeginFigure(new Point(cx + r * Math.Cos(start), cy + r * Math.Sin(start)), false, false);
                ctx.ArcTo(new Point(cx + r * Math.Cos(end), cy + r * Math.Sin(end)), new Size(r, r), 0, p > 50, SweepDirection.Clockwise, true, false);
            }
            grid.Children.Add(new System.Windows.Shapes.Path { Data = geo, Stroke = ResourceBrush("AccentBrush"), StrokeThickness = 8, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round });
        }
        var center = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        center.Children.Add(new TextBlock { Text = $"{p:0}%", FontSize = 22, FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center });
        var lbl = new TextBlock { Text = "整本进度", FontSize = 10, HorizontalAlignment = HorizontalAlignment.Center };
        lbl.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        center.Children.Add(lbl);
        grid.Children.Add(center);
        return grid;
    }

    private Button RhythmButton(string label, string mode, bool active)
    {
        var b = new Button { Content = label, Margin = new Thickness(0, 0, 8, 0), MinWidth = 74, Height = 32 };
        if (active) { b.SetResourceReference(Control.BackgroundProperty, "AccentBrush"); b.Foreground = Brushes.White; }
        b.Click += (_, _) => SetRhythm(mode);
        return b;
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
        if (homeVisible && Content is Grid root && homeOverlay is not null) BuildHomeContent(homeOverlay);
    }

    private void ConfigureReadingRhythm(string font, double lineHeight)
    {
        settings.FontFamily = font; settings.LineHeight = lineHeight; ApplySidebar();
        if (CurrentTab is { } tab && tab.IsReading) { tab.ReleaseReadingResources(); EnterReading(tab, CurrentSourceAnchor(tab)); RefreshCurrent(); }
    }

    private void QuickOpenFromHome()
    {
        // Reuse the document quick-open surface if available; otherwise fall back to the file picker.
        try { var m = GetType().GetMethod("QuickOpen", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.NonPublic); if (m is not null) { m.Invoke(this, null); return; } } catch { }
        _ = ChooseOpenAsync();
    }

    private string Snippet(string path)
    {
        try
        {
            var info = new System.IO.FileInfo(path);
            if (!info.Exists || info.Length > 2 * 1024 * 1024) return "";
            string text = System.IO.File.ReadAllText(path).ReplaceLineEndings("\n").Trim();
            return text.Length <= 140 ? text : text[..140] + "…";
        }
        catch { return ""; }
    }

    private List<string> StarMapHeadings(string path)
    {
        try
        {
            var info = new System.IO.FileInfo(path);
            if (!info.Exists || info.Length > 2 * 1024 * 1024) return [];
            string text = System.IO.File.ReadAllText(path);
            var model = ReadingModel.Build(text, TextServices.DetectKind(path, text));
            return model.Headings.Select(h => h.Title).Where(t => !string.IsNullOrWhiteSpace(t)).Take(8).ToList();
        }
        catch { return []; }
    }

    private TextBlock Muted(string text)
    {
        var t = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap };
        t.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        return t;
    }

    private Button ActionButton(string content, Action action, bool primary = false)
    {
        var button = new Button { Content = content, Margin = new Thickness(0, 0, 10, 0), MinWidth = 96, Height = 34 };
        if (primary) { button.SetResourceReference(Control.BackgroundProperty, "AccentBrush"); button.Foreground = Brushes.White; }
        button.Click += (_, _) => action();
        return button;
    }

    private Border Chip(string text, Action action)
    {
        var border = new Border { Padding = new Thickness(12, 7, 12, 7), Margin = new Thickness(0, 0, 8, 8), CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1), Cursor = System.Windows.Input.Cursors.Hand };
        border.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        border.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        border.Child = new TextBlock { Text = text, TextTrimming = TextTrimming.CharacterEllipsis, MaxWidth = 200 };
        border.MouseLeftButtonUp += (_, _) => action();
        return border;
    }

    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max] + "…";
}
