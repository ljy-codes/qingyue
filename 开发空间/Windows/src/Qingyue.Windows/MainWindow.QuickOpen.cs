using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private sealed record QuickItem(string Name, string Detail, string Badge, Action Activate);

    private static IEnumerable<QuickItem> FilterQuickItems(IEnumerable<QuickItem> items, string query)
    {
        string text = query.Trim();
        bool commands = text.StartsWith('>') || text.StartsWith('＞');
        bool headings = text.StartsWith('#') || text.StartsWith('＃');
        if (commands || headings) text = text[1..].Trim();
        string[] terms = text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        var compare = CultureInfo.InvariantCulture.CompareInfo;
        const CompareOptions flags = CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace | CompareOptions.IgnoreWidth;
        bool Contains(string value, string term) => compare.IndexOf(value, term, flags) >= 0;
        int Rank(QuickItem item)
        {
            if (terms.Length == 0) return !commands && item.Badge == "命令" ? 5 : 0;
            if (compare.Compare(item.Name, text, flags) == 0) return 0;
            if (compare.IsPrefix(item.Name, text, flags)) return 1;
            if (Contains(item.Name, text)) return 2;
            return terms.All(term => Contains(item.Name, term)) ? 3 : 4;
        }
        return items.Where(item => (item.Badge == "章节") == headings && (!commands || item.Badge == "命令")
                && terms.All(term => Contains(item.Name, term) || Contains(item.Detail, term)))
            .OrderByDescending(item => item.Badge == "已打开").ThenBy(Rank);
    }

    private IEnumerable<QuickItem> QuickCommands()
    {
        QuickItem Command(string label, string detail, string action) => new(label, detail, "命令", () => ExecuteAction(action));
        yield return Command(settings.Dark ? "切换为浅色外观" : "切换为深色外观", "明暗外观", "theme");
        foreach (var option in ReaderTheme.Options)
            yield return new("主题：" + option.Label, option.Detail, "命令", () => ApplyTheme(option.Kind));
        yield return Command("打开阅读与外观设置", "偏好设置", "appearance");
        if (HomeVisible || LibraryVisible || CurrentTab is not { } tab) yield break;
        if (tab.File.IsReadOnlyTail) yield return Command("复制为可编辑副本", "只读尾部", "tailCopy");
        else
            yield return Command(tab.IsReading ? "编辑原文" : "切换至阅读预览", "阅读 / 编辑 · Ctrl+R", "reading");
        yield return Command(focusMode ? "退出专注模式" : "进入专注阅读", "视图 · Ctrl+Shift+F", "focus");
        if (!tab.File.IsReadOnlyTail && tab.Kind == TextKind.Markdown)
            yield return Command(markdownTab == tab ? "关闭 Markdown 分屏" : "开启 Markdown 分屏编辑", "左右同步滚动", "markdownPreview");
        if (!tab.IsReading && !tab.Editor.IsReadOnly)
        {
            yield return Command("格式化 / 整理当前文档", "编辑 · Ctrl+Alt+F", "format");
            if (tab.Editor.SelectionLength > 0)
                yield return Command("格式化当前选区", "局部排版 · Ctrl+Shift+Alt+F", "formatSelection");
        }
        yield return new("查看当前文档批注", "摘录与备注", "命令", ShowAnnotations);
        yield return Command("导出 PDF…", "矢量分页文档", "pdf");
        yield return Command("导出自包含 HTML…", "图文单文件", "exportHtml");
        yield return new("返回书房首页", "书房", "命令", ShowHome);
    }

    private Task QuickOpenAsync()
    {
        var dialog = Dialogs.Shell(this, "快速打开", 660);
        var panel = new DockPanel { Margin = new Thickness(20) };
        var hint = new TextBlock { Text = "搜索已打开、最近与工作区文件 · 输入 > 执行命令 · 输入 # 跳转章节",
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 12) };
        var query = new TextBox { Name = "QuickQuery" };
        var list = new ListBox
        {
            Name = "QuickResults", Height = Math.Clamp(dialog.MaxHeight - 188, 110, 380),
            Margin = new Thickness(0, 12, 0, 12), HorizontalContentAlignment = HorizontalAlignment.Stretch,
            ItemTemplate = (DataTemplate)FindResource("QuickItemTemplate")
        };
        ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
        query.ToolTip = "输入文件名、路径，或输入 > 命令、# 章节";
        System.Windows.Automation.AutomationProperties.SetName(query, "搜索文件、命令和章节");
        var status = new TextBlock { VerticalAlignment = VerticalAlignment.Center };
        var open = new Button { Name = "QuickConfirm", Content = "打开所选", IsDefault = true, HorizontalAlignment = HorizontalAlignment.Right };
        var actions = new DockPanel();
        DockPanel.SetDock(open, Dock.Right); actions.Children.Add(open); actions.Children.Add(status);
        DockPanel.SetDock(hint, Dock.Top); DockPanel.SetDock(query, Dock.Top); DockPanel.SetDock(actions, Dock.Bottom);
        panel.Children.Add(hint); panel.Children.Add(query); panel.Children.Add(actions); panel.Children.Add(list);

        var candidates = new List<QuickItem>();
        var paths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var tab in tabs)
        {
            if (tab.File.Path is { } path) paths.Add(path);
            candidates.Add(new(tab.File.Title, tab.File.Path ?? "未保存文档", "已打开", () => { HideHome(); SelectTab(tab); }));
        }
        Task activation = Task.CompletedTask;
        void AddPath(string path, string badge)
        {
            if (paths.Add(path)) candidates.Add(new(Path.GetFileName(path), path, badge, () => activation = OpenPathsAsync([path])));
        }
        foreach (var path in settings.Recent) AddPath(path, "最近");
        candidates.AddRange(QuickCommands());
        bool loading = settings.WorkspaceRoot is not null;
        string warning = "";
        void Filter()
        {
            var previous = list.SelectedItem as QuickItem;
            var results = FilterQuickItems(candidates, query.Text).ToArray();
            list.ItemsSource = results;
            list.SelectedItem = previous is not null && results.Contains(previous) ? previous : results.FirstOrDefault();
            open.IsEnabled = results.Length > 0;
            status.Text = (results.Length == 0 ? "没有匹配的结果" : $"{results.Length:N0} 个结果") +
                (loading ? " · 正在索引工作区…" : warning);
        }
        QuickItem? selected = null;
        void Choose() { if (list.SelectedItem is QuickItem item) { selected = item; dialog.DialogResult = true; } }
        query.TextChanged += (_, _) => { list.SelectedItem = null; Filter(); };
        dialog.PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { dialog.DialogResult = false; e.Handled = true; }
            else if (e.Key == Key.Enter) { Choose(); e.Handled = true; }
            else if (e.Key is Key.Up or Key.Down && list.Items.Count > 0)
            {
                list.SelectedIndex = Math.Clamp(list.SelectedIndex + (e.Key == Key.Down ? 1 : -1), 0, list.Items.Count - 1);
                list.ScrollIntoView(list.SelectedItem); e.Handled = true;
            }
        };
        list.SelectionChanged += (_, _) => open.Content = list.SelectedItem switch
        {
            QuickItem { Badge: "命令" } => "执行命令",
            QuickItem { Badge: "章节" } => "跳转章节",
            _ => "打开所选"
        };
        open.Click += (_, _) => Choose();
        list.MouseDoubleClick += (_, e) =>
        {
            if (e.OriginalSource is DependencyObject source && ItemsControl.ContainerFromElement(list, source) is ListBoxItem) Choose();
        };
        dialog.Content = panel;
        using var cancellation = new CancellationTokenSource();
        dialog.Closed += (_, _) => cancellation.Cancel();
        dialog.Loaded += async (_, _) =>
        {
            query.Focus();
            if (settings.WorkspaceRoot is not { } root) return;
            try
            {
                var scan = await workspaceScanner.ScanAsync(root, new WorkspaceScanOptions(), cancellation.Token);
                if (cancellation.IsCancellationRequested) return;
                foreach (var entry in scan.Entries)
                    if (!entry.IsDirectory) AddPath(entry.Path, "工作区");
                if (scan.Warnings.Count > 0) warning = " · 工作区部分条目未载入";
            }
            catch (OperationCanceledException) { return; }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException)
            { warning = " · 工作区不可用"; }
            if (cancellation.IsCancellationRequested) return;
            loading = false; Filter();
        };
        void ReadHeadings()
        {
            if (HomeVisible || LibraryVisible || CurrentTab is not { } active) return;
            foreach (var item in OutlineList.Items)
            {
                if (!TryGetOutlineLocation(item, out int source, out int display)) continue;
                var title = item is ReadingHeading heading ? heading.Title : ((MarkdownOutlineEntry)item).Title;
                candidates.Add(new(title, $"第 {active.Positions.LogicalLineAt(EditorOffset(active, source))} 行", "章节",
                    () => { if (CurrentTab == active) JumpToOutline(active, source, display); }));
            }
        }
        void OutlineChanged(object? sender, System.Collections.Specialized.NotifyCollectionChangedEventArgs e)
        {
            candidates.RemoveAll(item => item.Badge == "章节");
            ReadHeadings(); Filter();
        }
        ReadHeadings(); Filter();
        var outline = (System.Collections.Specialized.INotifyCollectionChanged)OutlineList.Items;
        outline.CollectionChanged += OutlineChanged;
        try { Modal(() => dialog.ShowDialog()); }
        finally { outline.CollectionChanged -= OutlineChanged; }
        selected?.Activate();
        return activation;
    }
}
