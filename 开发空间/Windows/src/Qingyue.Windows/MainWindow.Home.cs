using System.IO;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private Grid? homeOverlay;
    private bool homeVisible;
    private long homePreviewGeneration;
    public bool HomeVisible => homeVisible;

    private Brush Res(string key) => TryFindResource(key) as Brush ?? Brushes.Transparent;
    private static FontFamily SerifFamily { get; } = new("SimSun, NSimSun, Songti SC, Source Han Serif SC, Noto Serif CJK SC, Times New Roman");

    private T RegisterPageElement<T>(T element, string name) where T : FrameworkElement
    {
        element.Name = name;
        if (FindName(name) is not null) UnregisterName(name);
        RegisterName(name, element);
        return element;
    }

    public void ShowHome()
    {
        if (initialized)
        {
            CaptureResumePosition();
            _ = PersistWorkspaceAsync();
        }
        HideLibrarySurface();
        if (homeOverlay is null)
        {
            homeOverlay = RegisterPageElement(new Grid { Background = Res("WindowBrush") }, "HomeSurface");
            Grid.SetRowSpan(homeOverlay, Math.Max(1, PageContent.RowDefinitions.Count));
            Grid.SetColumnSpan(homeOverlay, Math.Max(1, PageContent.ColumnDefinitions.Count));
            Panel.SetZIndex(homeOverlay, 20);
            PageContent.Children.Add(homeOverlay);
        }
        BuildHomeContent(homeOverlay);
        homeOverlay.Visibility = Visibility.Visible;
        homeVisible = true;
        Title = "轻阅";
        RefreshShellNavigation();
    }

    // Every successful real file choice already comes through this build-3 hook.
    // Collapse either presentation page, without making navigation a reading choice.
    public void HideHome()
    {
        homeVisible = false;
        homePreviewGeneration++;
        if (homeOverlay is not null) homeOverlay.Visibility = Visibility.Collapsed;
        HideLibrarySurface();
        RefreshShellNavigation();
    }

    private void RebuildHome()
    {
        if (homeVisible && homeOverlay is not null) BuildHomeContent(homeOverlay);
    }

    private Grid CreatePageHeader(string title, string subtitle, string quickName, bool includeOpenFile = false)
    {
        var header = new Grid { Margin = new Thickness(24, 18, 24, 0), MinHeight = 46 };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition());
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        string navToggleName = quickName.StartsWith("Home", StringComparison.Ordinal)
            ? "HomeNavigationToggle" : "LibraryNavigationToggle";
        var navIcon = new System.Windows.Shapes.Path
        {
            Width = 14, Height = 14, Stretch = Stretch.Uniform, StrokeThickness = 1.4,
            Data = Geometry.Parse("M 1,1 L 15,1 15,15 1,15 Z M 5,1 L 5,15 M 2.5,5 L 3.8,5 M 2.5,8 L 3.8,8 M 2.5,11 L 3.8,11")
        };
        navIcon.SetResourceReference(System.Windows.Shapes.Shape.StrokeProperty, "TextBrush");
        var navToggle = RegisterPageElement(new Button
        {
            Content = navIcon,
            Style = (Style)FindResource("CompactButton"),
            Width = 32,
            MinHeight = 30,
            Padding = new Thickness(0),
            Margin = new Thickness(0, 0, 12, 0),
            VerticalAlignment = VerticalAlignment.Center,
            ToolTip = settings.NavigationVisible ? "收起页面导航" : "显示页面导航"
        }, navToggleName);
        AutomationProperties.SetName(navToggle, settings.NavigationVisible ? "收起页面导航" : "显示页面导航");
        navToggle.Click += (_, _) => ToggleNavigation();
        header.Children.Add(navToggle);

        var heading = new StackPanel { Margin = new Thickness(0, 0, 14, 0) };
        var titleText = new TextBlock { Text = title, FontSize = 23, FontWeight = FontWeights.SemiBold };
        titleText.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
        heading.Children.Add(titleText);
        var subtitleText = new TextBlock { Text = subtitle, FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) };
        subtitleText.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        heading.Children.Add(subtitleText);
        Grid.SetColumn(heading, 1);
        header.Children.Add(heading);

        var actions = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        var quick = RegisterPageElement(PageButton("快速打开 · Ctrl+K", () => _ = QuickOpenAsync()), quickName);
        quick.ToolTip = "搜索文件、> 命令、# 章节 · Ctrl+K / Ctrl+Shift+P";
        quick.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(quick, "快速打开");
        actions.Children.Add(quick);

        if (includeOpenFile)
        {
            var open = RegisterPageElement(PageButton("打开文件", () => _ = ChooseOpenAsync()), "HomeOpenFileButton");
            open.ToolTip = "打开本机文档 · Ctrl+O";
            open.Margin = new Thickness(8, 0, 0, 0);
            open.VerticalAlignment = VerticalAlignment.Center;
            actions.Children.Add(open);
        }

        Grid.SetColumn(actions, 2);
        header.Children.Add(actions);
        header.SizeChanged += (_, _) => quick.Content = header.ActualWidth < 520 ? "快速打开" : "快速打开 · Ctrl+K";
        return header;
    }

    private void BuildHomeContent(Grid host)
    {
        host.Children.Clear();
        host.Background = Res("WindowBrush");
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition());
        root.Children.Add(CreatePageHeader("书房", "从上次的位置，接着读。", "HomeQuickOpenButton", includeOpenFile: true));
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Padding = new Thickness(24, 14, 24, 18), Focusable = false };
        Grid.SetRow(scroll, 1);
        root.Children.Add(scroll);
        var content = new StackPanel();
        scroll.Content = content;
        var top = readingList.ResumeItems.FirstOrDefault();
        content.Children.Add(BuildContinueCard(top));

        // Wrap recent files in a dedicated card surface matching Mac ReadingHomeWindow.
        var recentBody = new StackPanel();
        var recentHeader = new Grid { Margin = new Thickness(0, 0, 0, 8) };
        recentHeader.ColumnDefinitions.Add(new ColumnDefinition());
        recentHeader.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        recentHeader.Children.Add(new TextBlock { Text = "最近阅读", FontSize = 14, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextBrush") });
        var all = PageButton("全部文件 →", ShowLibrary);
        all.Padding = new Thickness(10, 4, 10, 4);
        all.MinHeight = 30;
        Grid.SetColumn(all, 1);
        recentHeader.Children.Add(all);
        recentBody.Children.Add(recentHeader);

        var entries = RecentShelfEntries().Take(5).ToArray();
        var list = RegisterPageElement(CreateShelfList(home: true), "HomeRecentFilesList");
        list.ItemsSource = entries;
        list.BorderThickness = new Thickness(0);
        recentBody.Children.Add(list);
        if (entries.Length == 0)
            recentBody.Children.Add(new TextBlock { Text = "还没有阅读记录。打开文件，或选择一个工作区开始。", TextWrapping = TextWrapping.Wrap, FontSize = 12, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 8, 0, 2) });

        var recentCard = new Border
        {
            Child = recentBody,
            Margin = new Thickness(0, 14, 0, 0),
            Padding = new Thickness(16, 12, 16, 12),
            CornerRadius = new CornerRadius(12),
            BorderThickness = new Thickness(1),
            Background = Res("PanelBrush"),
            BorderBrush = Res("BorderBrush")
        };
        content.Children.Add(recentCard);
        content.Children.Add(new TextBlock { Text = "阅读记录与摘录保存在本机", FontSize = 11, Foreground = Res("MutedBrush"), Margin = new Thickness(2, 12, 0, 0) });
        host.Children.Add(root);
    }

    private Border BuildContinueCard(ReadingListEntry? record)
    {
        // Two-column hero card matching Mac ReadingHomeWindow (left metadata/actions, right live excerpt).
        var columns = new Grid();
        var leftColumn = new ColumnDefinition { Width = new GridLength(48, GridUnitType.Star) };
        var gapColumn = new ColumnDefinition { Width = new GridLength(22) };
        var rightColumn = new ColumnDefinition { Width = new GridLength(52, GridUnitType.Star) };
        columns.ColumnDefinitions.Add(leftColumn);
        columns.ColumnDefinitions.Add(gapColumn);
        columns.ColumnDefinitions.Add(rightColumn);

        var left = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        left.Children.Add(new TextBlock { Text = record is null ? "开始阅读" : "继续上次阅读", FontSize = 12, Foreground = Res("MutedBrush") });

        string title = record is null ? "打开下一份好文档" : Path.GetFileNameWithoutExtension(record.Path);
        if (title.Length == 0 && record is not null) title = Path.GetFileName(record.Path);
        var name = RegisterPageElement(new TextBlock
        {
            Text = title,
            FontFamily = SerifFamily,
            FontSize = 23,
            LineHeight = 30,
            MaxHeight = 60,
            TextWrapping = TextWrapping.Wrap,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = Res("TextBrush"),
            Margin = new Thickness(0, 5, 0, 0)
        }, "HomeContinueTitle");
        name.ToolTip = record?.Path ?? "打开本机文档";
        AutomationProperties.SetName(name, title);
        if (record is not null) AutomationProperties.SetHelpText(name, record.Path);
        left.Children.Add(name);

        left.Children.Add(new TextBlock
        {
            Text = record is null ? "本机文档 · TXT / Markdown / JSON / 配置文件" : Path.GetFileName(Path.GetDirectoryName(record.Path)),
            FontSize = 11,
            Foreground = Res("MutedBrush"),
            TextTrimming = TextTrimming.CharacterEllipsis,
            ToolTip = record?.Path,
            Margin = new Thickness(0, 3, 0, 0)
        });

        var progress = RegisterPageElement(new ProgressBar
        {
            Minimum = 0,
            Maximum = 100,
            Value = record?.ProgressPercent ?? 0,
            Height = 6,
            BorderThickness = new Thickness(0),
            Margin = new Thickness(0, 11, 0, 0),
            Visibility = record is null ? Visibility.Collapsed : Visibility.Visible
        }, "HomeReadingProgress");
        progress.SetResourceReference(Control.ForegroundProperty, "AccentBrush");
        progress.SetResourceReference(Control.BackgroundProperty, "BorderBrush");
        AutomationProperties.SetName(progress, "整本阅读进度");
        left.Children.Add(progress);

        var status = new TextBlock
        {
            Text = record is null ? "打开文档后，便可在这里恢复阅读位置。" : $"{(record.IsRead ? "已读完" : record.ProgressPercent == 0 ? "未开始" : $"整本进度 {record.ProgressPercent}%")} · 上次位置已保存",
            FontSize = 11,
            Foreground = Res("MutedBrush"),
            Margin = new Thickness(0, 6, 0, 0),
            TextWrapping = TextWrapping.Wrap
        };
        left.Children.Add(status);

        var actionRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 11, 0, 0) };
        var action = RegisterPageElement(PageButton(record is null ? "打开文件" : record.IsRead ? "重新打开" : "继续阅读", () =>
        {
            if (record is null) _ = ChooseOpenAsync();
            else _ = OpenPathsAsync([record.Path]);
        }, primary: true), "HomeContinueButton");
        action.MinHeight = 32;
        action.Padding = new Thickness(14, 5, 14, 5);
        actionRow.Children.Add(action);
        left.Children.Add(actionRow);
        columns.Children.Add(left);

        // Right column: Mac-aligned reading excerpt preview card.
        var previewStack = new StackPanel();
        previewStack.Children.Add(new TextBlock
        {
            Text = "上次读到这里",
            FontSize = 11,
            FontWeight = FontWeights.SemiBold,
            Foreground = Res("MutedBrush")
        });
        var excerptBlock = RegisterPageElement(new TextBlock
        {
            Text = record is null ? "打开文档后，这里会显示阅读片段。" : "正在读取片段…",
            FontSize = 12.5,
            LineHeight = 20,
            MaxHeight = 80,
            TextWrapping = TextWrapping.Wrap,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Foreground = Res("TextBrush"),
            Margin = new Thickness(0, 7, 0, 0)
        }, "HomeExcerpt");
        previewStack.Children.Add(excerptBlock);
        var lineBlock = new TextBlock
        {
            Text = "",
            FontSize = 10.5,
            Foreground = Res("MutedBrush"),
            Margin = new Thickness(0, 7, 0, 0)
        };
        previewStack.Children.Add(lineBlock);

        var previewSurface = RegisterPageElement(new Border
        {
            Child = previewStack,
            Padding = new Thickness(14, 12, 14, 12),
            CornerRadius = new CornerRadius(9),
            BorderThickness = new Thickness(1),
            Background = Res("Panel2Brush"),
            BorderBrush = Res("BorderBrush"),
            VerticalAlignment = VerticalAlignment.Stretch
        }, "HomePreview");
        Grid.SetColumn(previewSurface, 2);
        columns.Children.Add(previewSurface);

        if (record is not null)
            PopulateHomeExcerpt(record, excerptBlock, lineBlock, status);

        var card = RegisterPageElement(new Border
        {
            Child = columns,
            Padding = new Thickness(18, 16, 18, 16),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(12),
            Background = Res("EditorBrush"),
            BorderBrush = Res("BorderBrush")
        }, "HomeContinueCard");

        // Collapse the right excerpt column on narrow widths so the hero card stays compact (<= 250 DIP).
        card.SizeChanged += (_, _) =>
        {
            bool showPreview = card.ActualWidth >= 560;
            previewSurface.Visibility = showPreview ? Visibility.Visible : Visibility.Collapsed;
            leftColumn.Width = showPreview ? new GridLength(48, GridUnitType.Star) : new GridLength(1, GridUnitType.Star);
            gapColumn.Width = showPreview ? new GridLength(22) : new GridLength(0);
            rightColumn.Width = showPreview ? new GridLength(52, GridUnitType.Star) : new GridLength(0);
        };
        return card;
    }

    private void PopulateHomeExcerpt(ReadingListEntry record, TextBlock excerptBlock, TextBlock lineBlock, TextBlock statusBlock)
    {
        long generation = ++homePreviewGeneration;
        var openTab = tabs.FirstOrDefault(tab =>
            tab.File.Path is not null && string.Equals(tab.File.Path, record.Path, StringComparison.OrdinalIgnoreCase));
        if (openTab is not null)
        {
            ApplyHomeExcerpt(openTab.File.Text, record, excerptBlock, lineBlock, statusBlock);
            return;
        }

        string path = record.Path;
        _ = Task.Run(() =>
        {
            try
            {
                var info = new FileInfo(path);
                if (!info.Exists || info.Length > 4 * 1024 * 1024) return (string?)null;
                return DocumentFile.Open(path).Text;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException or ArgumentException)
            {
                return null;
            }
        }).ContinueWith(task =>
        {
            Dispatcher.BeginInvoke(() =>
            {
                if (generation != homePreviewGeneration || !homeVisible) return;
                if (task.Result is { } text)
                    ApplyHomeExcerpt(text, record, excerptBlock, lineBlock, statusBlock);
                else
                    excerptBlock.Text = "暂无可预览的正文。";
            }, DispatcherPriority.Background);
        }, TaskScheduler.Default);
    }

    private static void ApplyHomeExcerpt(string text, ReadingListEntry record, TextBlock excerptBlock, TextBlock lineBlock, TextBlock statusBlock)
    {
        var (excerpt, line) = BuildHomeExcerpt(text, record.SourceAnchor);
        excerptBlock.Text = string.IsNullOrEmpty(excerpt) ? "暂无可预览的正文。" : excerpt;
        lineBlock.Text = $"第 {line} 行";
        statusBlock.Text = $"{(record.IsRead ? "已读完" : record.ProgressPercent == 0 ? "未开始" : $"整本进度 {record.ProgressPercent}%")} · 上次读到第 {line} 行";
    }

    private static (string Excerpt, int Line) BuildHomeExcerpt(string source, int anchor)
    {
        if (string.IsNullOrEmpty(source)) return ("", 1);
        int point = Math.Clamp(anchor, 0, source.Length - 1);
        int line = 1;
        for (int i = 0; i < point; i++)
            if (source[i] == '\n') line++;

        int windowStart = Math.Max(0, point - 110);
        int prevNewLine = source.LastIndexOf('\n', point, point - windowStart);
        int offset = prevNewLine < 0 ? windowStart : Math.Min(source.Length, prevNewLine + 1);
        int length = Math.Min(460, source.Length - offset);
        string slice = source.Substring(offset, length);
        var parts = slice.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
            .Select(raw => Regex.Replace(raw.Trim(), @"^#{1,6}\s+", ""))
            .Where(raw => !Regex.IsMatch(raw, @"^[\s|:\-]+$"))
            .Select(raw => Regex.Replace(raw, @"!?\[([^\]]*)\]\([^)]*\)", "$1"))
            .Select(raw => Regex.Replace(raw, @"\*\*|__|~~|｀|[\x60|>]", " ").Trim())
            .Where(raw => !string.IsNullOrEmpty(raw))
            .ToArray();
        string joined = string.Join("  ", parts);
        if (joined.Length > 190) joined = joined[..190] + "…";
        return (joined, line);
    }

    private Button PageButton(string text, Action action, bool primary = false)
    {
        var button = new Button { Content = text, Style = (Style)FindResource(primary ? "HomePrimaryButton" : "HomeCardButton"), Padding = new Thickness(12, 5, 12, 5), MinHeight = 34, Height = double.NaN };
        if (primary)
        {
            button.Background = Res("AccentBrush");
            button.Foreground = ReaderTheme.AccentForeground(button.Background);
        }
        AutomationProperties.SetName(button, text);
        button.Click += (_, _) => action();
        return button;
    }

    public void ShowAnnotations()
    {
        HideHome();
        settings.Sidebar = true;
        SidebarTabs.SelectedItem = AnnotationTab;
        ApplySidebar();
        RefreshShellNavigation();
    }

    // Existing entry points retain their meanings while sharing the new shell.
    private void ShowAnnotationsFromHome() => ShowAnnotations();
    private void ShowReadingListFromHome() => ShowLibrary();
}
