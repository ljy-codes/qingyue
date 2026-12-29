using System.IO;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private Grid? libraryOverlay;
    private bool libraryVisible;
    private string libraryQuery = "";
    private int libraryScope;
    private bool IncludesWorkspace => libraryScope is 0 or 3;
    private WorkspaceFileFilter libraryType = WorkspaceFileFilter.All;
    private TextBox? libraryQueryBox;
    private ComboBox? libraryScopeBox, libraryTypeBox;
    private ListBox? libraryFilesList;
    private TextBlock? libraryStatus;
    private IReadOnlyList<ShelfFileEntry> libraryWorkspaceEntries = [];
    private IReadOnlyList<ShelfFileEntry> libraryRecentEntries = [];
    private string? libraryWorkspaceRoot;
    private CancellationTokenSource? libraryWorkspaceCancellation;
    private long libraryWorkspaceGeneration;
    private bool libraryWorkspaceLoading;
    private string? libraryWorkspaceWarning;
    private (string Query, int Scope, WorkspaceFileFilter Type, string Workspace)? libraryViewKey;
    private string? librarySelectedPath;
    private double libraryVerticalOffset;
    private long libraryRowsGeneration;
    private bool libraryApplyingRows;
    private bool libraryRestoreFromHidden = true;
    public bool LibraryVisible => libraryVisible;

    private sealed record ShelfFileEntry(string Path, string Title, string Folder, TextKind Kind,
        string Status, string OpenLabel, bool CanOpen, bool IsPinned, DateTimeOffset LastOpenedAt, int Progress = 0)
    {
        public string Date => LastOpenedAt == DateTimeOffset.MinValue ? "" : FriendlyDate(LastOpenedAt);
        public string Extension => System.IO.Path.GetExtension(Path).TrimStart('.').ToUpperInvariant();
        public string Completion => !CanOpen ? "已失效" : Progress >= 100 ? "已读完" : Progress == 0 ? "未开始" : $"{Progress}%";
        public string Caption => (IsPinned ? "★  " : "▤  ") + Title;
    }

    public void ShowLibrary()
    {
        if (initialized)
        {
            CaptureResumePosition();
            _ = PersistWorkspaceAsync();
        }
        homeVisible = false;
        if (homeOverlay is not null) homeOverlay.Visibility = Visibility.Collapsed;
        if (libraryOverlay is null)
        {
            libraryOverlay = RegisterPageElement(new Grid { Background = Res("WindowBrush") }, "LibrarySurface");
            Grid.SetRowSpan(libraryOverlay, Math.Max(1, PageContent.RowDefinitions.Count));
            Grid.SetColumnSpan(libraryOverlay, Math.Max(1, PageContent.ColumnDefinitions.Count));
            Panel.SetZIndex(libraryOverlay, 20);
            PageContent.Children.Add(libraryOverlay);
            BuildLibraryContent(libraryOverlay);
            Closed += (_, _) => libraryWorkspaceCancellation?.Cancel();
        }
        libraryRestoreFromHidden = !libraryVisible;
        libraryVisible = true;
        libraryOverlay.Visibility = Visibility.Visible;
        libraryOverlay.Background = Res("WindowBrush");
        Title = "文件 · 轻阅";
        RefreshLibraryPage();
        if (IncludesWorkspace) _ = EnsureLibraryWorkspaceAsync();
        RefreshShellNavigation();
    }

    private void HideLibrarySurface()
    {
        if (libraryVisible && !libraryApplyingRows) CaptureLibraryView();
        libraryRowsGeneration++;
        libraryApplyingRows = false;
        libraryRestoreFromHidden = true;
        libraryVisible = false;
        if (libraryOverlay is not null) libraryOverlay.Visibility = Visibility.Collapsed;
    }

    private void BuildLibraryContent(Grid host)
    {
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition());
        root.Children.Add(CreatePageHeader("文件", "最近打开、已固定与工作区，按文件名和目录查找。", "LibraryQuickOpenButton"));
        var body = new Grid { Margin = new Thickness(24, 18, 24, 20) };
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        body.RowDefinitions.Add(new RowDefinition());
        body.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetRow(body, 1); root.Children.Add(body);
        var queryRow = new DockPanel { LastChildFill = true };
        var open = PageButton("打开文件", () => _ = ChooseOpenAsync());
        open.Margin = new Thickness(10, 0, 0, 0); DockPanel.SetDock(open, Dock.Right); queryRow.Children.Add(open);
        libraryQueryBox = RegisterPageElement(new TextBox { Text = libraryQuery, MinHeight = 34, VerticalContentAlignment = VerticalAlignment.Center, ToolTip = "搜索文件名或所在目录" }, "LibraryQuery");
        AutomationProperties.SetName(libraryQueryBox, "搜索文件名或目录");
        libraryQueryBox.TextChanged += (_, _) => { libraryQuery = libraryQueryBox.Text; RefreshLibraryRows(); };
        queryRow.Children.Add(libraryQueryBox); body.Children.Add(queryRow);
        var filters = new WrapPanel { Margin = new Thickness(0, 12, 0, 12) };
        libraryScopeBox = RegisterPageElement(new ComboBox { ItemsSource = new[] { "全部", "最近打开", "已固定", "工作区" }, SelectedIndex = libraryScope, MinWidth = 120, MinHeight = 32, Margin = new Thickness(0, 0, 10, 6) }, "LibraryScope");
        AutomationProperties.SetName(libraryScopeBox, "文件范围");
        libraryScopeBox.SelectionChanged += (_, _) =>
        {
            libraryScope = libraryScopeBox.SelectedIndex;
            RefreshLibraryPage();
            if (IncludesWorkspace) _ = EnsureLibraryWorkspaceAsync();
        };
        filters.Children.Add(libraryScopeBox);
        libraryTypeBox = RegisterPageElement(new ComboBox { ItemsSource = WorkspaceTypeOption.All, DisplayMemberPath = "Name", SelectedIndex = 0, MinWidth = 120, MinHeight = 32, Margin = new Thickness(0, 0, 10, 6) }, "LibraryTypeFilter");
        AutomationProperties.SetName(libraryTypeBox, "文件类型");
        libraryTypeBox.SelectionChanged += (_, _) => { libraryType = (libraryTypeBox.SelectedItem as WorkspaceTypeOption)?.Filter ?? WorkspaceFileFilter.All; RefreshLibraryRows(); };
        filters.Children.Add(libraryTypeBox);
        var workspace = PageButton("选择工作区", async () => { await OpenWorkspaceAsync(); if (settings.WorkspaceRoot is not null) { if (libraryScopeBox.SelectedIndex != 3) libraryScopeBox.SelectedIndex = 3; else await EnsureLibraryWorkspaceAsync(force: true); } });
        workspace.Margin = new Thickness(0, 0, 10, 6); filters.Children.Add(workspace);
        var reload = PageButton("刷新", () => { RefreshLibraryPage(); if (IncludesWorkspace) _ = EnsureLibraryWorkspaceAsync(force: true); });
        reload.Margin = new Thickness(0, 0, 0, 6); filters.Children.Add(reload);
        Grid.SetRow(filters, 1); body.Children.Add(filters);
        libraryFilesList = RegisterPageElement(CreateShelfList(), "LibraryFilesList");
        libraryFilesList.BorderThickness = new Thickness(0);
        libraryFilesList.SelectionChanged += (_, _) =>
        {
            if (libraryVisible && !libraryApplyingRows) CaptureLibraryView();
        };
        libraryFilesList.AddHandler(ScrollViewer.ScrollChangedEvent, new ScrollChangedEventHandler((_, _) =>
        {
            if (libraryVisible && !libraryApplyingRows) CaptureLibraryView();
        }));
        libraryFilesList.PreviewMouseWheel += (_, _) => CancelLibraryViewRestore();
        libraryFilesList.PreviewMouseDown += (_, _) => CancelLibraryViewRestore();
        libraryFilesList.PreviewTouchDown += (_, _) => CancelLibraryViewRestore();
        libraryFilesList.PreviewKeyDown += (_, _) => CancelLibraryViewRestore();
        Grid.SetRow(libraryFilesList, 2); body.Children.Add(libraryFilesList);
        libraryStatus = RegisterPageElement(new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 10, 0, 0), Foreground = Res("MutedBrush") }, "LibraryStatus");
        libraryStatus.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        AutomationProperties.SetLiveSetting(libraryStatus, AutomationLiveSetting.Polite);
        Grid.SetRow(libraryStatus, 3); body.Children.Add(libraryStatus);
        host.Children.Add(root);
    }

    private void RefreshLibraryPage()
    {
        if (libraryOverlay is null) return;
        libraryOverlay.Background = Res("WindowBrush");
        libraryRecentEntries = RecentShelfEntries();
        if (libraryWorkspaceEntries.Count > 0)
        {
            var history = readingList.Items.ToDictionary(item => item.Path, StringComparer.OrdinalIgnoreCase);
            libraryWorkspaceEntries = libraryWorkspaceEntries.Select(item => CreateShelfEntry(item.Path, history.GetValueOrDefault(item.Path), item.Kind, diskExists: item.CanOpen)).ToArray();
        }
        RefreshLibraryRows();
    }

    private void RefreshLibraryRows()
    {
        if (libraryFilesList is null || libraryStatus is null) return;
        var key = (libraryQuery.Trim(), libraryScope, libraryType, IncludesWorkspace ? settings.WorkspaceRoot ?? "" : "");
        bool sameView = libraryViewKey == key;
        if (sameView && libraryVisible && !libraryApplyingRows && !libraryRestoreFromHidden)
            CaptureLibraryView();
        string? selected = sameView ? librarySelectedPath : (libraryFilesList.SelectedItem as ShelfFileEntry)?.Path;
        double restoreOffset = sameView ? libraryVerticalOffset : 0;
        libraryViewKey = key;
        libraryRestoreFromHidden = false;
        IEnumerable<ShelfFileEntry> source = libraryScope switch
        {
            0 => libraryRecentEntries.Concat(libraryWorkspaceEntries).DistinctBy(item => item.Path, StringComparer.OrdinalIgnoreCase),
            2 => libraryRecentEntries.Where(item => item.IsPinned),
            3 => libraryWorkspaceEntries,
            _ => libraryRecentEntries
        };
        string query = libraryQuery.Trim();
        var rows = source.Where(item => (query.Length == 0 || item.Title.Contains(query, StringComparison.OrdinalIgnoreCase)
                || item.Folder.Contains(query, StringComparison.OrdinalIgnoreCase)) && ShelfMatchesType(item.Kind, libraryType))
            .ToArray();
        long generation = ++libraryRowsGeneration;
        libraryApplyingRows = true;
        libraryFilesList.ItemsSource = rows;
        libraryFilesList.SelectedItem = rows.FirstOrDefault(item => string.Equals(item.Path, selected, StringComparison.OrdinalIgnoreCase));
        librarySelectedPath = (libraryFilesList.SelectedItem as ShelfFileEntry)?.Path;
        libraryVerticalOffset = restoreOffset;
        RestoreLibraryView(generation, restoreOffset);
        string state = IncludesWorkspace && libraryWorkspaceLoading ? "正在扫描工作区…"
            : libraryScope == 3 && settings.WorkspaceRoot is null ? "还没有工作区，选择一个本机文件夹即可开始。"
            : rows.Length == 0 && (query.Length > 0 || libraryType != WorkspaceFileFilter.All) ? "没有匹配文件，请调整名称或类型条件。"
            : rows.Length == 0 && libraryScope == 2 ? "还没有固定文件。在文件的右键菜单中选择“固定到顶部”。"
            : rows.Length == 0 && libraryScope == 3 ? "工作区还没有文件，可选择其他文件夹或刷新。"
            : rows.Length == 0 ? "还没有最近文件，打开一份本机文档即可开始。"
            : $"{rows.Length:N0} 个文件 · 双击或按 Enter 打开";
        if (IncludesWorkspace && libraryWorkspaceWarning is { Length: > 0 } warning) state += " · " + warning;
        libraryStatus.Text = state;
    }

    private ScrollViewer? LibraryScrollViewer()
    {
        if (libraryFilesList is null) return null;
        // Inspect only the bounded visual tree of this list, never the whole window.
        var pending = new Queue<DependencyObject>();
        pending.Enqueue(libraryFilesList);
        for (int visited = 0; pending.Count > 0 && visited < 256; visited++)
        {
            var current = pending.Dequeue();
            if (current is ScrollViewer viewer) return viewer;
            for (int i = 0; i < VisualTreeHelper.GetChildrenCount(current); i++)
                pending.Enqueue(VisualTreeHelper.GetChild(current, i));
        }
        return null;
    }

    private void CaptureLibraryView()
    {
        if (libraryFilesList is null) return;
        librarySelectedPath = (libraryFilesList.SelectedItem as ShelfFileEntry)?.Path;
        if (LibraryScrollViewer() is { } viewer && double.IsFinite(viewer.VerticalOffset))
            libraryVerticalOffset = Math.Max(0, viewer.VerticalOffset);
    }

    private void CancelLibraryViewRestore()
    {
        if (!libraryApplyingRows) return;
        libraryRowsGeneration++;
        libraryApplyingRows = false;
        CaptureLibraryView();
    }

    private void RestoreLibraryView(long generation, double offset)
    {
        // Source replacement and selection restoration trigger their own measure/scroll
        // work. Restore only after that work, unless a newer refresh or input wins.
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded, () =>
        {
            if (generation != libraryRowsGeneration) return;
            if (!libraryVisible) { libraryApplyingRows = false; return; }
            libraryFilesList?.UpdateLayout();
            LibraryScrollViewer()?.ScrollToVerticalOffset(offset);
            Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle, () =>
            {
                if (generation != libraryRowsGeneration) return;
                if (libraryVisible)
                {
                    LibraryScrollViewer()?.ScrollToVerticalOffset(offset);
                    libraryFilesList?.UpdateLayout();
                }
                libraryApplyingRows = false;
                if (libraryVisible) CaptureLibraryView();
            });
        });
    }

    private async Task EnsureLibraryWorkspaceAsync(bool force = false)
    {
        string? root = settings.WorkspaceRoot;
        if (root is null)
        {
            libraryWorkspaceCancellation?.Cancel();
            libraryWorkspaceRoot = null;
            libraryWorkspaceWarning = null;
            libraryWorkspaceEntries = [];
            RefreshLibraryRows();
            return;
        }
        if (!force && string.Equals(root, libraryWorkspaceRoot, StringComparison.OrdinalIgnoreCase)) return;
        libraryWorkspaceCancellation?.Cancel();
        libraryWorkspaceCancellation?.Dispose();
        var cancellation = new CancellationTokenSource();
        libraryWorkspaceCancellation = cancellation;
        long generation = ++libraryWorkspaceGeneration;
        if (!string.Equals(root, libraryWorkspaceRoot, StringComparison.OrdinalIgnoreCase)) libraryWorkspaceEntries = [];
        libraryWorkspaceRoot = root;
        libraryWorkspaceLoading = true;
        libraryWorkspaceWarning = null;
        RefreshLibraryRows();
        try
        {
            var result = await workspaceScanner.ScanAsync(root, new WorkspaceScanOptions(), cancellation.Token);
            if (generation != libraryWorkspaceGeneration || cancellation.IsCancellationRequested) return;
            var history = readingList.Items.ToDictionary(item => item.Path, StringComparer.OrdinalIgnoreCase);
            libraryWorkspaceEntries = result.Entries.Where(item => !item.IsDirectory)
                .Select(item => CreateShelfEntry(item.Path, history.GetValueOrDefault(item.Path), item.Kind, diskExists: true))
                .ToArray();
            libraryWorkspaceWarning = result.Warnings.FirstOrDefault();
        }
        catch (OperationCanceledException) { }
        catch (Exception ex)
        {
            if (generation == libraryWorkspaceGeneration)
            {
                libraryWorkspaceEntries = [];
                libraryWorkspaceWarning = "工作区不可用，请重新选择文件夹：" + ex.Message;
            }
        }
        finally
        {
            if (generation == libraryWorkspaceGeneration) { libraryWorkspaceLoading = false; RefreshLibraryRows(); }
        }
    }

    private IReadOnlyList<ShelfFileEntry> RecentShelfEntries()
    {
        var history = readingList.Items.OrderByDescending(item => item.LastOpenedAt).ToArray();
        var result = new List<ShelfFileEntry>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in history)
            if (seen.Add(item.Path)) result.Add(CreateShelfEntry(item.Path, item));
        foreach (var tab in tabs)
            if (tab.File.Path is { } openPath && seen.Add(openPath))
                result.Add(CreateShelfEntry(openPath, null, tab.Kind));
        foreach (var path in settings.Recent)
            if (seen.Add(path)) result.Add(CreateShelfEntry(path, null));
        return result;
    }

    private ShelfFileEntry CreateShelfEntry(string path, ReadingListEntry? reading, TextKind? kind = null, bool? diskExists = null)
    {
        bool exists = diskExists ?? File.Exists(path);
        bool open = tabs.Any(tab => string.Equals(tab.File.Path, path, StringComparison.OrdinalIgnoreCase));
        TextKind value = kind ?? TextServices.DetectKind(path, "");
        string status = LanguageCatalog.DisplayName(value) + (open ? " · 已打开" : "");
        if (!exists) status += open ? " · 磁盘文件不存在，保留已打开内容" : " · 文件已失效";
        else if (reading is not null) status += (reading.IsRead ? " · 已读完" : reading.ProgressPercent == 0 ? " · 未开始" : $" · {reading.ProgressPercent}%") + (reading.IsPinned ? " · 已固定" : "");
        if (reading is not null && reading.LastOpenedAt > DateTimeOffset.MinValue)
        {
            var opened = reading.LastOpenedAt.ToLocalTime();
            status += " · " + FriendlyDate(opened);
        }
        return new(path, Path.GetFileName(path), Path.GetDirectoryName(path) ?? "", value,
            status, "打开 " + Path.GetFileName(path), exists || open, reading?.IsPinned ?? false,
            reading?.LastOpenedAt ?? DateTimeOffset.MinValue, reading?.IsRead == true ? 100 : reading?.ProgressPercent ?? 0);
    }

    private static string FriendlyDate(DateTimeOffset opened) => (DateTime.Today - opened.LocalDateTime.Date).Days switch
    {
        0 => "今天", 1 => "昨天", 2 => "前天", _ => opened.ToLocalTime().ToString("M月d日")
    };

    private static bool ShelfMatchesType(TextKind kind, WorkspaceFileFilter filter) => filter switch
    {
        WorkspaceFileFilter.All => true,
        WorkspaceFileFilter.Text => kind is TextKind.Plain or TextKind.Markdown,
        WorkspaceFileFilter.Markdown => kind == TextKind.Markdown,
        WorkspaceFileFilter.Data => kind is TextKind.Json or TextKind.Jsonc or TextKind.Yaml or TextKind.Xml or TextKind.Toml or TextKind.Csv,
        WorkspaceFileFilter.Configuration => kind == TextKind.Ini,
        WorkspaceFileFilter.Code => kind is TextKind.JavaScript or TextKind.TypeScript or TextKind.Python or TextKind.Java or TextKind.CSharp or TextKind.Sql or TextKind.Html or TextKind.Css or TextKind.Go or TextKind.Rust or TextKind.Shell or TextKind.PowerShell,
        _ => true
    };

    private ListBox CreateShelfList(bool home = false)
    {
        var list = new ListBox { HorizontalContentAlignment = HorizontalAlignment.Stretch, Background = Brushes.Transparent, Padding = new Thickness(0) };
        ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
        VirtualizingStackPanel.SetIsVirtualizing(list, true);
        VirtualizingStackPanel.SetVirtualizationMode(list, VirtualizationMode.Recycling);
        list.SetResourceReference(Control.ForegroundProperty, "TextBrush");
        AutomationProperties.SetName(list, "文件列表");
        var style = new Style(typeof(ListBoxItem), TryFindResource(typeof(ListBoxItem)) as Style);
        style.Setters.Add(new Setter(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Stretch));
        style.Setters.Add(new Setter(Control.PaddingProperty, new Thickness(4, 8, 4, 8)));
        list.ItemContainerStyle = style;
        var dock = new FrameworkElementFactory(typeof(DockPanel));
        var open = new FrameworkElementFactory(typeof(Button));
        open.SetValue(DockPanel.DockProperty, Dock.Right);
        open.SetValue(FrameworkElement.MarginProperty, new Thickness(10, 0, 0, 0));
        open.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        open.SetValue(Control.PaddingProperty, new Thickness(12, 4, 12, 4));
        open.SetValue(FrameworkElement.MinHeightProperty, 32d);
        open.SetValue(ContentControl.ContentProperty, "打开");
        open.SetBinding(FrameworkElement.TagProperty, new Binding(nameof(ShelfFileEntry.Path)));
        open.SetBinding(UIElement.IsEnabledProperty, new Binding(nameof(ShelfFileEntry.CanOpen)));
        open.SetBinding(AutomationProperties.NameProperty, new Binding(nameof(ShelfFileEntry.OpenLabel)));
        open.SetResourceReference(FrameworkElement.StyleProperty, "HomeCardButton");
        open.AddHandler(Button.ClickEvent, new RoutedEventHandler((sender, e) =>
        {
            if (sender is Button { Tag: string path })
            {
                list.SelectedItem = list.Items.OfType<ShelfFileEntry>().FirstOrDefault(item => string.Equals(item.Path, path, StringComparison.OrdinalIgnoreCase));
                _ = OpenPathsAsync([path]);
            }
            e.Handled = true;
        }));
        if (home)
        {
            style.Setters.Add(new Setter(Control.PaddingProperty, new Thickness(4, 3, 4, 3)));
            void Column(string field, double width)
            {
                var label = new FrameworkElementFactory(typeof(TextBlock));
                label.SetValue(DockPanel.DockProperty, Dock.Right);
                label.SetValue(FrameworkElement.WidthProperty, width);
                label.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
                label.SetValue(TextBlock.TextAlignmentProperty, TextAlignment.Center);
                label.SetBinding(TextBlock.TextProperty, new Binding(field));
                label.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
                dock.AppendChild(label);
            }
            Column(nameof(ShelfFileEntry.Completion), 64);
            var bar = new FrameworkElementFactory(typeof(ProgressBar));
            bar.SetValue(DockPanel.DockProperty, Dock.Right);
            bar.SetValue(FrameworkElement.WidthProperty, ActualWidth >= 990 ? 260d : 80d);
            bar.SetValue(FrameworkElement.HeightProperty, 4d);
            bar.SetResourceReference(Control.ForegroundProperty, "AccentBrush");
            bar.SetBinding(ProgressBar.ValueProperty, new Binding(nameof(ShelfFileEntry.Progress)));
            dock.AppendChild(bar);
            Column(nameof(ShelfFileEntry.Extension), 56);
            Column(nameof(ShelfFileEntry.Date), 84);
            open.SetValue(Control.HorizontalContentAlignmentProperty, HorizontalAlignment.Left);
            open.SetBinding(ContentControl.ContentProperty, new Binding(nameof(ShelfFileEntry.Caption)));
            open.SetBinding(FrameworkElement.ToolTipProperty, new Binding(nameof(ShelfFileEntry.Path)));
        }
        dock.AppendChild(open);
        if (!home)
        {
        var text = new FrameworkElementFactory(typeof(StackPanel));
        var title = new FrameworkElementFactory(typeof(TextBlock));
        title.SetBinding(TextBlock.TextProperty, new Binding(nameof(ShelfFileEntry.Title)));
        title.SetValue(TextBlock.FontSizeProperty, 14d);
        title.SetValue(TextBlock.FontWeightProperty, FontWeights.Medium);
        title.SetValue(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis);
        title.SetBinding(FrameworkElement.ToolTipProperty, new Binding(nameof(ShelfFileEntry.Path)));
        text.AppendChild(title);
        foreach (string property in new[] { nameof(ShelfFileEntry.Folder), nameof(ShelfFileEntry.Status) })
        {
            var meta = new FrameworkElementFactory(typeof(TextBlock));
            meta.SetBinding(TextBlock.TextProperty, new Binding(property));
            meta.SetValue(TextBlock.FontSizeProperty, 12d);
            meta.SetValue(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis);
            meta.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            text.AppendChild(meta);
        }
        dock.AppendChild(text);
        }
        list.ItemTemplate = new DataTemplate { VisualTree = dock };
        list.PreviewMouseRightButtonDown += (_, e) =>
        {
            var current = e.OriginalSource as DependencyObject;
            while (current is Visual)
            {
                if (current is ListBoxItem row) { row.IsSelected = true; row.Focus(); break; }
                current = VisualTreeHelper.GetParent(current);
            }
        };
        list.MouseDoubleClick += (_, e) =>
        {
            var current = e.OriginalSource as DependencyObject;
            while (current is Visual)
            {
                if (current is Button) return;
                current = VisualTreeHelper.GetParent(current);
            }
            if (list.SelectedItem is ShelfFileEntry { CanOpen: true } item) { _ = OpenPathsAsync([item.Path]); e.Handled = true; }
        };
        list.KeyDown += (_, e) => { if (e.Key == Key.Enter && list.SelectedItem is ShelfFileEntry { CanOpen: true } item) { _ = OpenPathsAsync([item.Path]); e.Handled = true; } };
        list.ContextMenuOpening += (_, _) =>
        {
            if (list.SelectedItem is not ShelfFileEntry item) return;
            list.ContextMenu = CreateShelfContextMenu(item);
        };
        // A nonempty menu lets the opening event create actions for the current selection.
        list.ContextMenu = new ContextMenu { Items = { new MenuItem { Header = "文件" } } };
        return list;
    }

    private ContextMenu CreateShelfContextMenu(ShelfFileEntry item)
    {
        var menu = new ContextMenu();
        var open = new MenuItem { Header = "打开", IsEnabled = item.CanOpen };
        open.Click += (_, _) => _ = OpenPathsAsync([item.Path]); menu.Items.Add(open);
        var current = readingList.Find(item.Path);
        var pin = new MenuItem { Header = current?.IsPinned == true ? "取消固定" : "固定到顶部", IsEnabled = current is not null };
        if (current is null) pin.ToolTip = "打开一次文件后可固定";
        pin.Click += (_, _) => { readingList.SetPinned(item.Path, current?.IsPinned != true); readingListDirty = true; RefreshReadingList(); RefreshLibraryPage(); RebuildHome(); SchedulePersist(); };
        menu.Items.Add(pin);
        var remove = new MenuItem { Header = "移除阅读记录", IsEnabled = current is not null || settings.Recent.Contains(item.Path, StringComparer.OrdinalIgnoreCase) };
        remove.Click += (_, _) =>
        {
            readingList.Remove(item.Path); settings.Recent.RemoveAll(path => string.Equals(path, item.Path, StringComparison.OrdinalIgnoreCase));
            readingListDirty = true; RefreshReadingList(); RefreshRecent(); RefreshLibraryPage(); RebuildHome(); SchedulePersist();
        };
        menu.Items.Add(remove);
        if (!File.Exists(item.Path))
        {
            var locate = new MenuItem { Header = "重新打开文件…" };
            locate.Click += (_, _) => _ = ChooseOpenAsync(); menu.Items.Add(locate);
        }
        return menu;
    }
}
