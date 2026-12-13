using System.IO;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private Grid? homeOverlay;
    private bool homeVisible;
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
        if (homeOverlay is not null) homeOverlay.Visibility = Visibility.Collapsed;
        HideLibrarySurface();
        RefreshShellNavigation();
    }

    private void RebuildHome()
    {
        if (homeVisible && homeOverlay is not null) BuildHomeContent(homeOverlay);
    }

    private Grid CreatePageHeader(string title, string subtitle, string quickName)
    {
        var header = new Grid { Margin = new Thickness(24, 18, 24, 0), MinHeight = 48 };
        header.ColumnDefinitions.Add(new ColumnDefinition());
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var heading = new StackPanel { Margin = new Thickness(0, 0, 14, 0) };
        var titleText = new TextBlock { Text = title, FontSize = 24, FontWeight = FontWeights.SemiBold };
        titleText.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
        heading.Children.Add(titleText);
        var subtitleText = new TextBlock { Text = subtitle, FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) };
        subtitleText.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        heading.Children.Add(subtitleText);
        header.Children.Add(heading);
        var quick = RegisterPageElement(PageButton("快速打开 · Ctrl+Shift+P", () => _ = QuickOpenAsync()), quickName);
        quick.ToolTip = "搜索已打开标签和最近文件 · Ctrl+Shift+P";
        quick.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(quick, "快速打开");
        Grid.SetColumn(quick, 1);
        header.Children.Add(quick);
        header.SizeChanged += (_, _) => quick.Content = header.ActualWidth < 460 ? "快速打开" : "快速打开 · Ctrl+Shift+P";
        return header;
    }

    private void BuildHomeContent(Grid host)
    {
        host.Children.Clear();
        host.Background = Res("WindowBrush");
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition());
        root.Children.Add(CreatePageHeader("书房", "从上次的位置，接着读。", "HomeQuickOpenButton"));
        var scroll = new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Padding = new Thickness(24, 16, 24, 20), Focusable = false };
        Grid.SetRow(scroll, 1);
        root.Children.Add(scroll);
        var content = new StackPanel();
        scroll.Content = content;
        var top = readingList.ResumeItems.FirstOrDefault();
        content.Children.Add(BuildContinueCard(top));
        var recentHeader = new Grid { Margin = new Thickness(0, 20, 0, 6) };
        recentHeader.ColumnDefinitions.Add(new ColumnDefinition());
        recentHeader.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        recentHeader.Children.Add(new TextBlock { Text = "最近文件", FontSize = 15, FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextBrush") });
        var all = PageButton("全部文件 →", ShowLibrary);
        all.Padding = new Thickness(10, 4, 10, 4);
        Grid.SetColumn(all, 1);
        recentHeader.Children.Add(all);
        content.Children.Add(recentHeader);
        var entries = RecentShelfEntries().Take(5).ToArray();
        var list = RegisterPageElement(CreateShelfList(), "HomeRecentFilesList");
        list.ItemsSource = entries;
        list.BorderThickness = new Thickness(0);
        content.Children.Add(list);
        if (entries.Length == 0)
            content.Children.Add(new TextBlock { Text = "打开一份本机文档后，最近文件会显示在这里。", TextWrapping = TextWrapping.Wrap, FontSize = 13, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 10, 0, 0) });
        content.Children.Add(new TextBlock { Text = "阅读清单与位置保存在本机", FontSize = 11, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 16, 0, 0) });
        host.Children.Add(root);
    }

    private Border BuildContinueCard(ReadingListEntry? record)
    {
        var body = new Grid();
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.Children.Add(new TextBlock { Text = record is null ? "开始阅读" : "继续阅读", FontSize = 12, Foreground = Res("MutedBrush") });
        var row = new Grid { Margin = new Thickness(0, 7, 0, 0) };
        row.ColumnDefinitions.Add(new ColumnDefinition());
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetRow(row, 1); body.Children.Add(row);
        var details = new StackPanel { Margin = new Thickness(0, 0, 18, 0), VerticalAlignment = VerticalAlignment.Center };
        string title = record is null ? "从一份好文字开始" : Path.GetFileNameWithoutExtension(record.Path);
        if (title.Length == 0 && record is not null) title = Path.GetFileName(record.Path);
        var name = RegisterPageElement(new TextBlock { Text = title, FontFamily = SerifFamily, FontSize = 24, LineHeight = 32, MaxHeight = 64, TextWrapping = TextWrapping.Wrap, TextTrimming = TextTrimming.CharacterEllipsis, Foreground = Res("TextBrush") }, "HomeContinueTitle");
        name.ToolTip = record?.Path ?? "打开本机文档";
        AutomationProperties.SetName(name, title);
        if (record is not null) AutomationProperties.SetHelpText(name, record.Path);
        details.Children.Add(name);
        details.Children.Add(new TextBlock { Text = record is null ? "TXT · Markdown · JSON · 配置文件" : Path.GetDirectoryName(record.Path), FontSize = 12, Foreground = Res("MutedBrush"), TextTrimming = TextTrimming.CharacterEllipsis, ToolTip = record?.Path, Margin = new Thickness(0, 4, 0, 0) });
        row.Children.Add(details);
        var action = RegisterPageElement(PageButton(record is null ? "打开文件" : record.IsRead ? "重新打开" : "继续阅读", () =>
        {
            if (record is null) _ = ChooseOpenAsync();
            else _ = OpenPathsAsync([record.Path]);
        }, primary: true), "HomeContinueButton");
        action.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(action, 1); row.Children.Add(action);
        var progress = RegisterPageElement(new ProgressBar { Minimum = 0, Maximum = 100, Value = record?.ProgressPercent ?? 0, Height = 5, BorderThickness = new Thickness(0), Margin = new Thickness(0, 16, 0, 0), Visibility = record is null ? Visibility.Collapsed : Visibility.Visible }, "HomeReadingProgress");
        progress.SetResourceReference(Control.ForegroundProperty, "AccentBrush");
        progress.SetResourceReference(Control.BackgroundProperty, "BorderBrush");
        AutomationProperties.SetName(progress, "整本阅读进度");
        Grid.SetRow(progress, 2); body.Children.Add(progress);
        var status = new TextBlock { Text = record is null ? "选择本机文件即可开始" : $"进度 {record.ProgressPercent}% · 上次位置已保存", FontSize = 12, Foreground = Res("MutedBrush"), Margin = new Thickness(0, 7, 0, 0), TextWrapping = TextWrapping.Wrap };
        Grid.SetRow(status, 3); body.Children.Add(status);
        var card = RegisterPageElement(new Border { Child = body, Padding = new Thickness(20), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(12), Background = Res("EditorBrush"), BorderBrush = Res("BorderBrush") }, "HomeContinueCard");
        // A compact layout also fits the reduced work area of high-DPI laptops.
        card.SizeChanged += (_, _) =>
        {
            bool narrow = card.ActualWidth < 420;
            if (narrow && row.ColumnDefinitions.Count == 2)
            {
                row.ColumnDefinitions[1].Width = new GridLength(0);
                if (row.RowDefinitions.Count == 0) { row.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); row.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); }
                Grid.SetColumn(action, 0); Grid.SetRow(action, 1);
                action.HorizontalAlignment = HorizontalAlignment.Left;
                action.Margin = new Thickness(0, 10, 0, 0);
            }
            else if (!narrow)
            {
                row.ColumnDefinitions[1].Width = GridLength.Auto;
                Grid.SetColumn(action, 1); Grid.SetRow(action, 0);
                action.HorizontalAlignment = HorizontalAlignment.Stretch;
                action.Margin = new Thickness(0);
            }
        };
        return card;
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
        ApplySidebar();
        SidebarTabs.SelectedItem = AnnotationTab;
        RefreshShellNavigation();
    }

    // Existing entry points retain their meanings while sharing the new shell.
    private void ShowAnnotationsFromHome() => ShowAnnotations();
    private void ShowReadingListFromHome() => ShowLibrary();
}
