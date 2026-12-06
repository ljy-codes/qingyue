using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Qingyue.Core;
using IOFile = System.IO.File;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private Grid? homeOverlay;
    private bool homeVisible;
    private bool homeFocused;
    private string? homeSelectedPath;

    public bool HomeVisible => homeVisible;

    private static readonly SolidColorBrush MintBrush = Frozen(0x61, 0xC7, 0xB5);
    private static readonly SolidColorBrush MintInkBrush = Frozen(0x09, 0x20, 0x1D);
    private static readonly SolidColorBrush AccentInkBrush = Frozen(0x11, 0x14, 0x1A);

    private static SolidColorBrush Frozen(byte r, byte g, byte b)
    {
        var brush = new SolidColorBrush(Color.FromRgb(r, g, b));
        brush.Freeze();
        return brush;
    }

    private Brush Res(string key) => TryFindResource(key) as Brush ?? Brushes.Transparent;

    private static FontFamily SerifFamily { get; } = new("SimSun, NSimSun, Songti SC, Source Han Serif SC, Noto Serif CJK SC, Times New Roman");

    public void ShowHome()
    {
        if (Content is not Grid root) return;
        if (homeOverlay is null || !root.Children.Contains(homeOverlay))
        {
            homeOverlay = new Grid { Background = Res("WindowBrush"), Visibility = Visibility.Collapsed };
            Grid.SetRowSpan(homeOverlay, Math.Max(1, root.RowDefinitions.Count));
            Grid.SetColumnSpan(homeOverlay, Math.Max(1, root.ColumnDefinitions.Count));
            root.Children.Add(homeOverlay);
        }
        homeFocused = false;
        BuildHomeContent(homeOverlay);
        homeOverlay.Visibility = Visibility.Visible;
        Title = "轻阅";
        homeVisible = true;
    }

    public void HideHome()
    {
        homeVisible = false;
        homeFocused = false;
        if (homeOverlay is not null) homeOverlay.Visibility = Visibility.Collapsed;
    }

    private void RebuildHome()
    {
        if (homeVisible && homeOverlay is not null) BuildHomeContent(homeOverlay);
    }

    private void OpenFromHome(string path)
    {
        HideHome();
        _ = OpenPathsAsync([path]);
    }

    private void BuildHomeContent(Grid host)
    {
        host.Children.Clear();
        host.Background = Res("WindowBrush");

        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

        // ── 顶部：品牌 / 搜索 / 明暗 / 专注（对应 Mac header：高 50，上 18，左右 24）──
        var header = new Grid { Height = 50, Margin = new Thickness(24, 18, 24, 0) };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(210) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var brand = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        brand.Children.Add(new TextBlock { Text = "轻阅 / 浮光书房", FontSize = 17, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush") });
        brand.Children.Add(new TextBlock { Text = "旗舰版 · READING CONSTELLATION", FontSize = 10, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 3, 0, 0) });
        header.Children.Add(brand);

        var search = new Border
        {
            Height = 32, CornerRadius = new CornerRadius(9), BorderThickness = new Thickness(1),
            Background = Res("PanelBrush"), BorderBrush = Res("BorderBrush"),
            Margin = new Thickness(14, 0, 14, 0), VerticalAlignment = VerticalAlignment.Center,
            Cursor = Cursors.IBeam
        };
        var searchText = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        searchText.Children.Add(new TextBlock { Text = "Ctrl+K", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush") });
        searchText.Children.Add(new TextBlock { Text = "  搜索文档或执行命令…", FontSize = 12, Foreground = Res("MutedBrush") });
        search.Child = searchText;
        search.MouseLeftButtonUp += (_, _) => { HideHome(); _ = QuickOpenAsync(); };
        Grid.SetColumn(search, 1);
        header.Children.Add(search);

        var themeButton = HeaderIcon(ThemeIcon(), "切换明暗主题", ToggleHomeTheme);
        Grid.SetColumn(themeButton, 2);
        header.Children.Add(themeButton);
        var focusButton = HeaderIcon(FocusIcon(), homeFocused ? "退出专注模式" : "进入专注模式", ToggleHomeFocus);
        focusButton.Margin = new Thickness(8, 0, 0, 0);
        Grid.SetColumn(focusButton, 3);
        header.Children.Add(focusButton);

        root.Children.Add(header);

        // ── 身体：左图标栏（22 / 44 / 22）+ 滚动内容 + 右 24 ──
        var body = new Grid();
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(22) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(44) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(22) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
        Grid.SetRow(body, 1);
        root.Children.Add(body);

        var rail = BuildRail();
        rail.Margin = new Thickness(0, 24, 0, 0);
        rail.VerticalAlignment = VerticalAlignment.Top;
        rail.Visibility = homeFocused ? Visibility.Collapsed : Visibility.Visible;
        Grid.SetColumn(rail, 1);
        body.Children.Add(rail);

        var scroll = new ScrollViewer
        {
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Background = Brushes.Transparent, Focusable = false,
            Margin = new Thickness(0, 20, 0, 18)
        };
        Grid.SetColumn(scroll, 3);
        body.Children.Add(scroll);

        var content = new StackPanel();
        scroll.Content = content;

        var welcome = new StackPanel { Visibility = homeFocused ? Visibility.Collapsed : Visibility.Visible };
        welcome.Children.Add(new TextBlock { Text = "把今天留给一页好文字。", FontSize = 30, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush"), TextWrapping = TextWrapping.Wrap });
        welcome.Children.Add(new TextBlock { Text = "继续上次阅读，或打开一份本机文档。", FontSize = 12, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 8, 0, 0) });
        content.Children.Add(welcome);

        var items = readingList.Items
            .OrderByDescending(i => i.IsPinned)
            .ThenByDescending(i => i.LastOpenedAt)
            .ToArray();
        var top = items.FirstOrDefault(i => string.Equals(i.Path, homeSelectedPath, StringComparison.OrdinalIgnoreCase))
                  ?? items.FirstOrDefault();

        var dashboard = new Grid { Margin = new Thickness(0, 18, 0, 0) };
        dashboard.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        dashboard.ColumnDefinitions.Add(new ColumnDefinition { Width = homeFocused ? new GridLength(0) : new GridLength(18) });
        dashboard.ColumnDefinitions.Add(new ColumnDefinition { Width = homeFocused ? new GridLength(0) : new GridLength(256) });
        content.Children.Add(dashboard);

        // 左列：继续阅读 + 阅读星图
        var left = new Grid();
        left.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        left.RowDefinitions.Add(new RowDefinition { Height = new GridLength(18) });
        left.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetColumn(left, 0);
        dashboard.Children.Add(left);

        var hero = BuildContinueCard(top);
        Grid.SetRow(hero, 0);
        left.Children.Add(hero);

        var star = BuildStarCard(top);
        star.Visibility = homeFocused ? Visibility.Collapsed : Visibility.Visible;
        Grid.SetRow(star, 2);
        left.Children.Add(star);

        // 右列：阅读节奏（拉伸到与“继续阅读”同高）+ 最近阅读
        var right = new Grid { Visibility = homeFocused ? Visibility.Collapsed : Visibility.Visible };
        right.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        right.RowDefinitions.Add(new RowDefinition { Height = new GridLength(14) });
        right.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetColumn(right, 2);
        dashboard.Children.Add(right);

        var rhythm = BuildRhythmCard();
        rhythm.VerticalAlignment = VerticalAlignment.Top;
        rhythm.SetBinding(FrameworkElement.HeightProperty,
            new System.Windows.Data.Binding(nameof(FrameworkElement.ActualHeight)) { Source = hero });
        Grid.SetRow(rhythm, 0);
        right.Children.Add(rhythm);

        var recent = BuildRecentCard(items);
        Grid.SetRow(recent, 2);
        right.Children.Add(recent);

        var footer = new TextBlock
        {
            Text = "本地数据 · 阅读清单与摘录保存在本机",
            FontSize = 11, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 18, 0, 0),
            Visibility = homeFocused ? Visibility.Collapsed : Visibility.Visible
        };
        content.Children.Add(footer);

        host.Children.Add(root);
    }

    private Button HeaderIcon(UIElement icon, string tip, Action action)
    {
        var button = new Button
        {
            Style = (Style)FindResource("HomePillButton"),
            Content = icon,
            ToolTip = tip,
            VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(button, tip);
        button.Click += (_, _) => action();
        return button;
    }

    private FrameworkElement ThemeIcon()
    {
        var grid = new Grid { Width = 16, Height = 16 };
        grid.Children.Add(new Ellipse
        {
            Width = 13, Height = 13, StrokeThickness = 1.3, Stroke = Res("TextBrush"),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        });
        grid.Children.Add(new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 8,2.5 A 5.5,5.5 0 0 0 8,13.5 Z"),
            Fill = Res("TextBrush"), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        });
        return grid;
    }

    private FrameworkElement FocusIcon()
    {
        return new System.Windows.Shapes.Path
        {
            Data = Geometry.Parse("M 2,6 L 2,2 L 6,2 M 10,2 L 14,2 L 14,6 M 14,10 L 14,14 L 10,14 M 6,14 L 2,14 L 2,10"),
            Stroke = Res("TextBrush"), StrokeThickness = 1.3, StrokeStartLineCap = PenLineCap.Round,
            StrokeEndLineCap = PenLineCap.Round, Width = 16, Height = 16, Stretch = Stretch.None,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        };
    }

    private void ToggleHomeTheme()
    {
        ApplyTheme(!settings.Dark);
        RebuildHome();
    }

    private void ToggleHomeFocus()
    {
        homeFocused = !homeFocused;
        RebuildHome();
    }

    private FrameworkElement BuildRail()
    {
        var stack = new StackPanel();
        stack.Children.Add(RailButton("\uE80F", "书房", active: true, () => { homeSelectedPath = null; RebuildHome(); }));
        stack.Children.Add(RailButton("\uE8B7", "打开文件", false, () => { HideHome(); _ = ChooseOpenAsync(); }));
        stack.Children.Add(RailButton("\uE90A", "摘录", false, ShowAnnotationsFromHome));
        stack.Children.Add(RailButton("\uE718", "阅读清单", false, ShowReadingListFromHome));
        stack.Children.Add(RailButton("\uE713", "设置", false, () => { HideHome(); ShowReadingAppearance(); }));
        return stack;
    }

    private void ShowAnnotationsFromHome()
    {
        HideHome();
        settings.Sidebar = true;
        ApplySidebar();
        SidebarTabs.SelectedItem = AnnotationTab;
        if (CurrentTab is { } tab) FocusReadingRegion(tab);
    }

    private void ShowReadingListFromHome()
    {
        HideHome();
        settings.Sidebar = true;
        ApplySidebar();
        SidebarTabs.SelectedItem = ReadingListTab;
    }

    private static void FocusReadingRegion(EditorTab tab) => tab.Editor.Focus();

    private Button RailButton(string glyph, string tip, bool active, Action? action)
    {
        var label = new TextBlock
        {
            Text = glyph,
            FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"),
            FontSize = 18,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center
        };
        var button = new Button
        {
            Style = (Style)FindResource("HomeIconButton"),
            Content = label,
            ToolTip = tip,
            Margin = new Thickness(0, 0, 0, 10),
            HorizontalAlignment = HorizontalAlignment.Center
        };
        AutomationProperties.SetName(button, tip);
        if (active)
        {
            button.Background = Res("AccentBrush");
            label.Foreground = AccentInkBrush;
        }
        else
        {
            button.Background = Brushes.Transparent;
            label.Foreground = Res("MutedBrush");
        }
        if (action is not null) button.Click += (_, _) => action();
        return button;
    }

    private Border Card(UIElement content, double padding, bool hero = false)
    {
        return new Border
        {
            Padding = new Thickness(padding),
            CornerRadius = new CornerRadius(16),
            BorderThickness = new Thickness(1),
            Background = Res(hero ? "EditorBrush" : "PanelBrush"),
            BorderBrush = Res("BorderBrush"),
            Child = content
        };
    }

    private Border BuildContinueCard(ReadingListEntry? top)
    {
        var grid = new Grid { MinHeight = 294 };
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

        var documentLabel = new TextBlock
        {
            Text = top is null ? "欢迎来到浮光书房" : "继续阅读",
            FontSize = 11, Foreground = Res("TextBrush")
        };
        grid.Children.Add(documentLabel);

        var titleRow = new Grid { Margin = new Thickness(0, 14, 0, 0) };
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        titleRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetRow(titleRow, 1);
        grid.Children.Add(titleRow);

        var titleStack = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        string title = top is null
            ? "从一份好文字开始"
            : System.IO.Path.GetFileNameWithoutExtension(top.Path) is { Length: > 0 } name ? name : System.IO.Path.GetFileName(top.Path);
        titleStack.Children.Add(new TextBlock
        {
            Text = title, FontFamily = SerifFamily, FontSize = 36, Foreground = Res("TextBrush"),
            TextWrapping = TextWrapping.Wrap, MaxHeight = 100, TextTrimming = TextTrimming.CharacterEllipsis
        });
        var meta = new TextBlock
        {
            Text = top is null ? "本机文档 · TXT / Markdown / JSON / 配置文件" : "本机文档 · " + System.IO.Path.GetExtension(top.Path),
            FontSize = 11, Foreground = Res("TextBrush"), Margin = new Thickness(0, 10, 0, 0),
            TextTrimming = TextTrimming.CharacterEllipsis
        };
        titleStack.Children.Add(meta);
        titleRow.Children.Add(titleStack);

        var ring = ProgressRing(top?.ProgressPercent ?? 0);
        ring.Margin = new Thickness(16, 0, 0, 0);
        ring.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(ring, 1);
        titleRow.Children.Add(ring);

        bool paper = RhythmMode() == "paper";
        var excerpt = new TextBlock
        {
            Text = top is null
                ? "打开文档后，首页会显示你的阅读位置、整本进度和摘录。"
                : Snippet(top.Path) is { Length: > 0 } snippet ? snippet : "从上次保存的位置继续阅读。",
            FontFamily = SerifFamily, FontSize = paper ? 18 : 15, Foreground = Res("TextBrush"),
            TextWrapping = TextWrapping.Wrap, LineHeight = paper ? 27 : 22, LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
            MaxHeight = paper ? 81 : 66, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new Thickness(0, 14, 0, 0)
        };
        Grid.SetRow(excerpt, 2);
        grid.Children.Add(excerpt);

        bool exists = top is not null && IOFile.Exists(top.Path);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 14, 0, 0) };
        var continueButton = ActionButton(top?.IsRead == true ? "重新打开" : "继续阅读", () =>
        {
            if (top is not null) OpenFromHome(top.Path);
        }, primary: true);
        continueButton.IsEnabled = exists;
        continueButton.Margin = new Thickness(0, 0, 10, 0);
        actions.Children.Add(continueButton);
        actions.Children.Add(ActionButton("打开文件", () => { HideHome(); _ = ChooseOpenAsync(); }));
        Grid.SetRow(actions, 3);
        grid.Children.Add(actions);

        var status = new TextBlock
        {
            Text = top is null
                ? "还没有最近阅读记录"
                : !exists
                    ? "文件不存在或无法读取 · 请重新定位，或移除这条记录"
                    : top.IsRead
                        ? "整本已读完 · 可重新打开"
                        : $"整本进度 {top.ProgressPercent}% · 上次位置已保存",
            FontSize = 11, Foreground = Res("TextBrush"), Margin = new Thickness(0, 14, 0, 0),
            TextWrapping = TextWrapping.Wrap
        };
        if (!exists && top is not null) status.Foreground = Res("UnsavedBrush");
        Grid.SetRow(status, 5);
        grid.Children.Add(status);

        return Card(grid, 22, hero: true);
    }

    private Border BuildStarCard(ReadingListEntry? top)
    {
        var stack = new StackPanel();
        stack.Children.Add(new TextBlock { Text = "阅读星图", FontSize = 14, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush") });

        var headings = top is null ? new List<string>() : StarMapHeadings(top.Path);
        string note = top is null
            ? "打开一份文档后，这里会显示它的真实章节。"
            : headings.Count == 0 ? "此文档没有章节标题；继续阅读会恢复上次位置。"
            : $"{headings.Count} 个章节 · 点击可跳转";
        stack.Children.Add(new TextBlock { Text = note, FontSize = 11, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 12, 0, 0), TextWrapping = TextWrapping.Wrap });

        if (headings.Count > 0 && top is not null)
        {
            var wrap = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
            int index = 1;
            foreach (var heading in headings)
            {
                wrap.Children.Add(Chip($"{index:00} · {Truncate(heading, 14)}", () => OpenFromHome(top.Path)));
                index++;
            }
            stack.Children.Add(wrap);
        }
        return Card(stack, 18);
    }

    private Border BuildRhythmCard()
    {
        var stack = new StackPanel();
        stack.Children.Add(new TextBlock { Text = "阅读节奏", FontSize = 13, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush") });

        string mode = RhythmMode();
        var row = new Grid { Margin = new Thickness(0, 12, 0, 0) };
        for (int i = 0; i < 3; i++)
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var definitions = new (string Mode, string Label)[] { ("quiet", "静读"), ("weave", "编织"), ("paper", "纸感") };
        for (int i = 0; i < definitions.Length; i++)
        {
            var (value, label) = definitions[i];
            var button = new Button
            {
                Style = (Style)FindResource("HomeCardButton"),
                Content = label,
                Height = 32,
                Margin = new Thickness(0, 0, i < 2 ? 6 : 0, 0)
            };
            bool selected = value == mode;
            button.Background = selected ? Res("SelectionBrush") : Res("PanelBrush");
            button.BorderBrush = selected ? Res("AccentBrush") : Res("BorderBrush");
            button.Foreground = Res("TextBrush");
            AutomationProperties.SetName(button, label);
            AutomationProperties.SetHelpText(button, selected ? "已选中" : "未选中");
            button.Click += (_, _) => SetRhythm(value);
            Grid.SetColumn(button, i);
            row.Children.Add(button);
        }
        stack.Children.Add(row);
        stack.Children.Add(new TextBlock
        {
            Text = "静读隐藏摘录，编织展开上下文。",
            FontSize = 10, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 12, 0, 0),
            TextWrapping = TextWrapping.Wrap
        });
        return Card(stack, 16);
    }

    private Border BuildRecentCard(ReadingListEntry[] items)
    {
        var stack = new StackPanel();
        stack.Children.Add(new TextBlock { Text = "最近阅读", FontSize = 13, FontWeight = FontWeights.SemiBold, Foreground = Res("TextBrush") });

        var paths = items.Select(i => i.Path).Where(IOFile.Exists).Distinct(StringComparer.OrdinalIgnoreCase).Take(3).ToArray();
        var list = new StackPanel { Margin = new Thickness(0, 10, 0, 0) };
        if (paths.Length == 0)
        {
            list.Children.Add(new TextBlock { Text = "还没有阅读记录。打开文档，或先选择一个工作区。", FontSize = 11, Foreground = Res("MutedBrush"), TextWrapping = TextWrapping.Wrap });
            list.Children.Add(ActionButton("创建工作区", () => { HideHome(); _ = OpenWorkspaceAsync(); }, margin: new Thickness(0, 10, 0, 0)));
        }
        else
        {
            foreach (var path in paths)
            {
                var button = new Button
                {
                    Style = (Style)FindResource("HomeRowButton"),
                    Content = System.IO.Path.GetFileName(path),
                    ToolTip = path,
                    HorizontalContentAlignment = HorizontalAlignment.Center
                };
                button.Click += (_, _) => { homeSelectedPath = path; OpenFromHome(path); };
                list.Children.Add(button);
            }
        }
        stack.Children.Add(list);
        return Card(stack, 16);
    }

    private FrameworkElement ProgressRing(double percent)
    {
        const double size = 108, thickness = 9, inset = 7;
        double p = Math.Clamp(percent, 0, 100);
        var grid = new Grid { Width = size, Height = size };

        var trackColor = MixColor(((SolidColorBrush)Res("PanelBrush")).Color, ((SolidColorBrush)Res("TextBrush")).Color, 0.14);
        var track = new SolidColorBrush(trackColor);
        track.Freeze();

        double diameter = size - inset * 2;
        grid.Children.Add(new Ellipse
        {
            Width = diameter, Height = diameter, Stroke = track, StrokeThickness = thickness,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center
        });

        if (p > 0.05)
        {
            double radius = diameter / 2, cx = size / 2, cy = size / 2;
            double start = -Math.PI / 2, end = start + p / 100 * 2 * Math.PI;
            var geometry = new StreamGeometry();
            using (var context = geometry.Open())
            {
                context.BeginFigure(new Point(cx + radius * Math.Cos(start), cy + radius * Math.Sin(start)), false, false);
                context.ArcTo(new Point(cx + radius * Math.Cos(end), cy + radius * Math.Sin(end)),
                    new Size(radius, radius), 0, p > 50, SweepDirection.Clockwise, true, false);
            }
            geometry.Freeze();
            grid.Children.Add(new System.Windows.Shapes.Path
            {
                Data = geometry, Stroke = MintBrush, StrokeThickness = thickness,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
            });
        }

        var center = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        center.Children.Add(new TextBlock { Text = $"{p:0}%", FontSize = 23, FontWeight = FontWeights.Medium, Foreground = Res("TextBrush"), HorizontalAlignment = HorizontalAlignment.Center });
        center.Children.Add(new TextBlock { Text = "整本进度", FontSize = 10, Foreground = Res("TextBrush"), Opacity = 0.8, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, -2, 0, 0) });
        grid.Children.Add(center);
        return grid;
    }

    private void SetRhythm(string mode)
    {
        settings.ReadingRhythm = mode switch { "weave" => "weave", "paper" => "paper", _ => "quiet" };
        try { settings.Save(dataDirectory); } catch { }
        RebuildHome();
    }

    private Button ActionButton(string content, Action action, bool primary = false, Thickness? margin = null)
    {
        var button = new Button
        {
            Content = content,
            Style = (Style)FindResource(primary ? "HomePrimaryButton" : "HomeCardButton"),
            MinWidth = 0
        };
        if (primary)
        {
            button.Background = MintBrush;
            button.Foreground = MintInkBrush;
            button.BorderThickness = new Thickness(0);
        }
        if (margin is { } m) button.Margin = m;
        button.Click += (_, _) => action();
        return button;
    }

    private Border Chip(string text, Action action)
    {
        var border = new Border
        {
            Padding = new Thickness(12, 7, 12, 7), Margin = new Thickness(0, 0, 8, 8),
            CornerRadius = new CornerRadius(9), BorderThickness = new Thickness(1),
            Background = Res("PanelBrush"), BorderBrush = Res("BorderBrush"),
            Cursor = Cursors.Hand
        };
        border.Child = new TextBlock { Text = text, FontSize = 12, Foreground = Res("TextBrush"), TextTrimming = TextTrimming.CharacterEllipsis, MaxWidth = 200 };
        border.MouseLeftButtonUp += (_, _) => action();
        border.MouseEnter += (_, _) => border.BorderBrush = Res("AccentBrush");
        border.MouseLeave += (_, _) => border.BorderBrush = Res("BorderBrush");
        return border;
    }

    private string Snippet(string path)
    {
        try
        {
            var info = new System.IO.FileInfo(path);
            if (!info.Exists || info.Length > 2 * 1024 * 1024) return "";
            string text = IOFile.ReadAllText(path);
            // Excerpt comes from the visible reading text so embedded data URIs,
            // code fences and markdown punctuation never leak into the home card.
            var model = ReadingModel.Build(text, TextServices.DetectKind(path, text));
            var parts = model.Blocks
                .Where(b => b.Kind is ReadingBlockKind.Paragraph or ReadingBlockKind.Heading
                    or ReadingBlockKind.Quote or ReadingBlockKind.ListItem)
                .Select(b => b.Text.ReplaceLineEndings(" ").Trim())
                .Where(t => t.Length > 0)
                .Take(3);
            string visible = string.Join("  ", parts);
            if (visible.Length <= 160) return visible;
            return visible[..160] + "…";
        }
        catch { return ""; }
    }

    private List<string> StarMapHeadings(string path)
    {
        string extension = System.IO.Path.GetExtension(path).ToLowerInvariant();
        if (extension is not (".md" or ".markdown" or ".mdown" or ".mkd")) return [];
        try
        {
            var info = new System.IO.FileInfo(path);
            if (!info.Exists || info.Length > 2 * 1024 * 1024) return [];
            string text = IOFile.ReadAllText(path);
            var model = ReadingModel.Build(text, TextServices.DetectKind(path, text));
            return model.Headings.Select(h => h.Title).Where(t => !string.IsNullOrWhiteSpace(t)).Take(8).ToList();
        }
        catch { return []; }
    }

    private string RhythmMode() => settings.ReadingRhythm switch
    {
        "weave" => "weave",
        "paper" => "paper",
        _ => "quiet"
    };

    private static Color MixColor(Color background, Color foreground, double fraction)
    {
        byte Mix(byte a, byte b) => (byte)Math.Round(a + (b - a) * fraction);
        return Color.FromRgb(Mix(background.R, foreground.R), Mix(background.G, foreground.G), Mix(background.B, foreground.B));
    }

    private static string Truncate(string text, int max) => text.Length <= max ? text : text[..max] + "…";
}
