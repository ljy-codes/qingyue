using System.IO;
using System.Reflection;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;
using Qingyue.Windows;

internal static class ShellLayoutChecks
{
    private const BindingFlags Private = BindingFlags.Instance | BindingFlags.NonPublic;
    private static ReadingListStore History(MainWindow window) =>
        (ReadingListStore)typeof(MainWindow).GetField("readingList", Private)!.GetValue(window)!;
    private static ReaderSettings Settings(MainWindow window) =>
        (ReaderSettings)typeof(MainWindow).GetField("settings", Private)!.GetValue(window)!;

    public static async Task Run(Action<bool, string> check, string root)
    {
        string fixture = Path.Combine(root, "shell-layout");
        Directory.CreateDirectory(fixture);
        string markdownPath = Path.Combine(fixture, "长标题阅读笔记😀与布局验收.md");
        string plainPath = Path.Combine(fixture, "清单.txt");
        string jsonPath = Path.Combine(fixture, "配置.json");
        string markdown = "# 合成布局验收\n\n" + string.Join("\n\n", Enumerable.Range(1, 80).Select(i => $"## 第 {i} 节\n\n第 {i} 段正文与中文😀。"));
        File.WriteAllText(markdownPath, markdown);
        File.WriteAllText(plainPath, "首行\n\n  保留空白与缩进\n末行");
        File.WriteAllText(jsonPath, "{\"synthetic\":true,\"count\":12}");
        var window = new MainWindow(Path.Combine(fixture, "profile"), restoreSession: false, enableStartupUpdateCheck: false);
        var artifacts = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../artifacts/shell-layout"));
        Directory.CreateDirectory(artifacts);
        try
        {
            window.Show();
            await window.InitializeAsync();
            await window.OpenPathsAsync([plainPath, jsonPath, markdownPath]);
            await Idle(window);
            var current = window.CurrentTab!;
            check(current.File.Path == markdownPath && current.IsReading, "布局验收使用真实磁盘 Markdown 阅读视图");
            await CheckQuickOpenAndAnnotations(window, fixture, artifacts, check);
            current.Preview.ScrollToVerticalOffset(current.Preview.ExtentHeight * .45);
            await Idle(window);
            var choices = History(window).Items.ToDictionary(item => item.Path, item => item.LastOpenedAt);

            void ChoicesUnchanged(string action) => check(choices.All(pair => History(window).Find(pair.Key)?.LastOpenedAt == pair.Value),
                action + "不改写最后明确阅读顺序");

            foreach (var (width, height) in new[] { (1180d, 760d), (860d, 620d), (860d, 520d) })
            {
                window.Width = width; window.Height = height;
                await Idle(window);
                Click(window, "ShellHomeButton");
                await Idle(window);
                check(window.HomeVisible && Named<TextBlock>(window, "HomeContinueTitle").Text == Path.GetFileNameWithoutExtension(markdownPath),
                    $"{width}×{height}DIP 书房入口呈现真实最后阅读文档");
                foreach (string name in new[] { "ShellHomeButton", "ShellFilesButton", "ShellAnnotationsButton", "ShellSettingsButton" })
                {
                    var button = Named<Button>(window, name);
                    check(button.Focusable && !string.IsNullOrWhiteSpace(AutomationProperties.GetName(button)) && Inside(window, button),
                        $"{width}×{height}DIP 持久导航 {name} 可见、可聚焦且有辅助名称");
                }
                var continueButton = Named<Button>(window, "HomeContinueButton");
                var quick = Named<Button>(window, "HomeQuickOpenButton");
                var card = Named<Border>(window, "HomeContinueCard");
                var progress = Named<ProgressBar>(window, "HomeReadingProgress");
                check(Inside(window, continueButton) && Inside(window, quick) && quick.Focusable &&
                    quick.ToolTip?.ToString()?.Contains("Ctrl+Shift+P", StringComparison.Ordinal) == true,
                    $"{width}×{height}DIP 首页主操作与真实快捷键入口完整可见");
                check(card.ActualHeight is >= 100 and <= 250 && progress.Value == History(window).Find(markdownPath)!.ProgressPercent && progress.Value > 0,
                    $"{width}×{height}DIP 紧凑续读卡绑定实际滚动进度（{card.ActualHeight:0}DIP，{progress.Value:0}%）");
                if (width >= 1000)
                {
                    var preview = Named<Border>(window, "HomePreview");
                    var excerpt = Named<TextBlock>(window, "HomeExcerpt");
                    check(preview.IsVisible && Inside(window, preview) && !string.IsNullOrWhiteSpace(excerpt.Text) && !excerpt.Text.Contains("正在读取"),
                        $"{width}×{height}DIP 书房宽窗呈现右侧正文摘录卡");
                }
                var recent = Named<ListBox>(window, "HomeRecentFilesList");
                check(recent.Items.Count >= 3, $"{width}×{height}DIP 首页可访问至少三份真实最近记录");
                if (height >= 620)
                    check(Enumerable.Range(0, 3).All(index => recent.ItemContainerGenerator.ContainerFromIndex(index) is FrameworkElement item && Inside(window, item)),
                        $"{width}×{height}DIP 常用窗口首屏实际显示前三条最近记录");
                ChoicesUnchanged("进入书房");
                Program.SaveScreenshot(window, Path.Combine(artifacts, $"home-{width:0}x{height:0}.png"));

                Click(window, "ShellFilesButton");
                await Idle(window);
                check(window.LibraryVisible && !window.HomeVisible, "文件导航显示文件页并退出旧首页");
                var query = Named<TextBox>(window, "LibraryQuery");
                var scope = Named<ComboBox>(window, "LibraryScope");
                var type = Named<ComboBox>(window, "LibraryTypeFilter");
                var list = Named<ListBox>(window, "LibraryFilesList");
                check(scope.Items.Cast<string>().SequenceEqual(["全部", "最近打开", "已固定", "工作区"]), "文件库提供四个范围");
                scope.SelectedIndex = 1; type.SelectedIndex = 0; query.Text = "";
                await Idle(window);
                check(list.Items.Count == 3 && Inside(window, query) && Inside(window, scope) && Inside(window, type),
                    $"{width}×{height}DIP 最近文件列表和三个筛选入口完整显示");
                query.Text = "配置"; await Idle(window);
                check(list.Items.Count == 1, "文件名搜索只显示匹配的配置文件");
                if (width == 1180)
                {
                    Click(window, "ShellHomeButton"); await Idle(window);
                    Click(window, "ShellFilesButton"); await Idle(window);
                    query = Named<TextBox>(window, "LibraryQuery");
                    scope = Named<ComboBox>(window, "LibraryScope");
                    type = Named<ComboBox>(window, "LibraryTypeFilter");
                    list = Named<ListBox>(window, "LibraryFilesList");
                    check(query.Text == "配置" && list.Items.Count == 1, "离开并返回文件页保留搜索条件与结果");
                }
                query.Text = "没有这种合成文件"; await Idle(window);
                check(list.Items.Count == 0 && !string.IsNullOrWhiteSpace(Named<TextBlock>(window, "LibraryStatus").Text),
                    "零匹配保留搜索条件并呈现明确状态");
                query.Text = "";
                History(window).SetPinned(plainPath, true);
                scope.SelectedIndex = 2; await Idle(window);
                check(list.Items.Count == 1 && History(window).ResumeItems.First().Path == markdownPath,
                    "固定筛选独立于最后阅读顺序");
                scope.SelectedIndex = 0; await Idle(window);
                ChoicesUnchanged("进入和筛选文件页");
                Program.SaveScreenshot(window, Path.Combine(artifacts, $"library-{width:0}x{height:0}.png"));

                Click(window, "ShellDocumentButton");
                await Idle(window);
                check(!window.HomeVisible && !window.LibraryVisible && ReferenceEquals(window.CurrentTab, current),
                    "真实当前文档入口回到同一个文档与阅读控件");
                check(History(window).ResumeItems.First().Path == markdownPath &&
                    choices.Where(pair => pair.Key != markdownPath).All(pair => History(window).Find(pair.Key)?.LastOpenedAt == pair.Value),
                    "明确返回当前文档只登记该文档，不改写其他文件的选择时间");
                // Returning to an actual document is an explicit visit; the next
                // navigation-only assertions start from that new legitimate choice.
                choices = History(window).Items.ToDictionary(item => item.Path, item => item.LastOpenedAt);
                var selector = Named<ComboBox>(window, "SidebarSelector");
                check(selector.IsVisible && selector.Items.Count >= 3 && selector.Text == "文档目录", "阅读侧栏有单一可见上下文选择器");
                var sidebarTabs = Named<TabControl>(window, "SidebarTabs");
                var selectedContext = sidebarTabs.SelectedItem as TabItem;
                var outline = Named<ListBox>(window, "OutlineList");
                check(selector.SelectedItem is not null && selectedContext is not null &&
                    selectedContext.Content is FrameworkElement { IsVisible: true },
                    $"{width}×{height}DIP 上下文选择器有实际选中项且对应内容已显示");
                check(ReferenceEquals(selectedContext, window.FindName("OutlineTab")) && outline.IsVisible && outline.Items.Count > 0,
                    $"{width}×{height}DIP Markdown 默认目录实际显示章节，而不是空白侧栏");
                var directoryButton = Visuals(window).OfType<Button>().Single(button => button.IsVisible && Equals(button.Tag, "outline"));
                directoryButton.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
                check(!selector.IsVisible, "再次点击目录可用鼠标收起侧栏");
                directoryButton.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
                check(selector.IsVisible && Named<ListBox>(window, "OutlineList").IsVisible, "再次点击目录恢复真实章节内容");
                var toolbar = Named<FrameworkElement>(window, "ReadingToolbar");
                check(toolbar.IsVisible && toolbar.ActualHeight <= 64 && Inside(window, toolbar),
                    $"{width}×{height}DIP 阅读工具条保持单行可用高度（{toolbar.ActualHeight:0}DIP）");
                var actions = Visuals(window).OfType<Button>().Where(button => button.IsVisible &&
                    button.Tag is string tag && tag is "outline" or "find" or "appearance" or "reading").ToArray();
                check(actions.Length >= 4 && actions.All(button => Inside(window, button)) && NoOverlap(window, actions),
                    $"{width}×{height}DIP 目录、查找、排版与编辑入口均可见且不重叠");
                check(current.Preview.IsVisible && current.Preview.ActualWidth > 240 && current.Preview.ActualHeight > 180,
                    $"{width}×{height}DIP 正文保有足够阅读区域");
                Program.SaveScreenshot(window, Path.Combine(artifacts, $"reader-{width:0}x{height:0}.png"));
            }

            window.Width = 1180; window.Height = 760;
            await Idle(window);
            var source = current.File.Text;
            var baselineSettings = Settings(window);
            string themeBefore = baselineSettings.Theme;
            bool darkBefore = baselineSettings.Dark;
            await OpenSettingsAndChoose(window, apply: false, artifacts, check);
            check(Settings(window).Theme == themeBefore && Settings(window).Dark == darkBefore,
                "通过真实设置导航打开、修改并取消后保持原外观");
            ChoicesUnchanged("取消外观设置");
            await OpenSettingsAndChoose(window, apply: true, artifacts, check);
            check(ReaderTheme.Parse(Settings(window).Theme, Settings(window).Dark) == ReaderThemeKind.Coffee && !Settings(window).Dark,
                "通过真实应用按钮提交新的主题与明暗设置");
            check(current.File.Text == source && !current.File.IsDirty && File.ReadAllText(markdownPath) == markdown,
                "页面、主题、筛选和设置均不更改文档原文");
            ChoicesUnchanged("应用外观设置");
            await CheckShortSettings(window, artifacts, check);
            await CheckDualCollapseAndPlainHeadings(window, fixture, artifacts, check);
            await CheckLibraryReturn(root, artifacts, check);
        }
        finally { window.CloseForShutdown(); }
    }

    private static async Task CheckQuickOpenAndAnnotations(MainWindow window, string fixture, string artifacts, Action<bool, string> check)
    {
        var settings = Settings(window);
        var current = window.CurrentTab!;
        var root = Path.Combine(fixture, "工作区");
        Directory.CreateDirectory(root);
        File.WriteAllText(Path.Combine(root, "Café-未打开.log"), "仅用于快速打开测试");
        settings.WorkspaceRoot = root;
        Exception? failure = null;
        var interaction = window.Dispatcher.InvokeAsync(async () =>
        {
            var dialog = window.OwnedWindows.Cast<Window>().Single(item => item.Title == "快速打开");
            try
            {
                var query = Named<TextBox>(dialog, "QuickQuery");
                var results = Named<ListBox>(dialog, "QuickResults");
                query.Text = "ＣＡＦＥ 未打开";
                for (int i = 0; i < 50 && results.Items.Count == 0; i++) await Task.Delay(40);
                check(results.Items.Count == 1, "快速打开按全半角、重音和多个关键词匹配工作区未打开文件");
                query.Text = "＞主题";
                check(results.Items.Count == 4, "命令面板只列四套主题切换命令");
                query.Text = "";
                await Idle(dialog);
                Program.SaveScreenshot(dialog, Path.Combine(artifacts, "quick-open-workspace.png"));
                query.Text = "＃第 50 节";
                check(results.Items.Count == 1, "章节面板只列当前文档的匹配标题");
                Click(dialog, "QuickConfirm");
            }
            catch (Exception ex) { failure = ex; dialog.Close(); }
        }, DispatcherPriority.ApplicationIdle);
        Click(window, "ShellQuickButton");
        await interaction.Task.Unwrap();
        settings.WorkspaceRoot = null;
        if (failure is not null) throw new InvalidOperationException("快速打开实机交互失败", failure);
        await Idle(window);
        int start = current.Reading!.VisibleText.IndexOf("第 50 节", StringComparison.Ordinal);
        check(current.Rendered!.OffsetAt(current.Preview.Selection.Start) == start, "快速打开按章节锚点跳转");
        var store = (AnnotationStore)typeof(MainWindow).GetField("annotations", Private)!.GetValue(window)!;
        var entry = store.Add(current.File, AnnotationSelection.FromReading(current.File.Id, current.File.Path, current.Reading, start, 6));
        store.Update(entry.Id, "重点回顾", ["章节"], AnnotationColor.Blue);
        window.ShowAnnotations();
        window.RefreshAnnotations();
        var filter = Named<ComboBox>(window, "AnnotationColorFilter");
        var search = Named<TextBox>(window, "AnnotationQuery");
        var list = Named<ListBox>(window, "AnnotationList");
        search.Text = "#章节";
        filter.SelectedIndex = 1;
        check(list.Items.Count == 0, "颜色筛选排除不匹配批注");
        filter.SelectedIndex = 2;
        check(list.Items.Count == 1, "按标签与颜色同时匹配批注");
        await Idle(window);
        Program.SaveScreenshot(window, Path.Combine(artifacts, "annotation-filter.png"));
        search.Clear(); filter.SelectedIndex = 0;
        store.Remove(entry.Id);
        window.RefreshAnnotations();
        Named<TabControl>(window, "SidebarTabs").SelectedItem = window.FindName("OutlineTab");
        await Idle(window);
    }

    private static async Task CheckDualCollapseAndPlainHeadings(MainWindow window, string fixture, string artifacts, Action<bool, string> check)
    {
        window.Width = 1180; window.Height = 760;
        await Idle(window);
        // 1. Verify dual left collapse toggles (navigation rail + document sidebar) work independently.
        var navPanel = Named<FrameworkElement>(window, "ShellNavigation");
        var sidebar = Named<FrameworkElement>(window, "Sidebar");
        var navToggle = Named<Button>(window, "ReadingNavigationToggle");
        var sideToggle = Named<Button>(window, "ReadingSidebarToggle");
        check(navToggle.IsVisible && sideToggle.IsVisible && Inside(window, navToggle) && Inside(window, sideToggle),
            "阅读顶栏并排展示页面导航与文档侧栏两个收缩框");
        navToggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
        check(!navPanel.IsVisible && sidebar.IsVisible, "收起页面导航仅隐藏最左侧导航栏，不影响文档侧栏");
        sideToggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
        check(!navPanel.IsVisible && !sidebar.IsVisible, "收起文档侧栏后双左侧栏均可完全隐藏");
        navToggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
        sideToggle.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); await Idle(window);
        check(navPanel.IsVisible && sidebar.IsVisible, "双收缩框可各自恢复显示");

        // 2. Verify TXT multi-level numeric headings (1 / 1.1 / 1.2): outline, edit continuation, and reading visual hierarchy.
        string txtPath = Path.Combine(fixture, "多级数字标题.txt");
        const string txtSource = "1  总体方案\n本段介绍整体背景与目标。\n\n  1.1  结构拆分\n说明核心模块。\n\n  1.2  交互对齐\n    1.2.1  细节验证\n确认视觉层级与目录跳转。\n";
        File.WriteAllText(txtPath, txtSource);
        await window.OpenPathsAsync([txtPath]);
        await Idle(window);
        var tab = window.CurrentTab!;
        check(tab.Kind == TextKind.Plain && !tab.IsReading, "多级数字标题 TXT 默认以纯文本编辑模式打开");
        var syntaxCache = new DocumentSyntaxCache();
        check(syntaxCache.Update(txtSource, TextKind.Plain) && syntaxCache.Tokens.Count == 4 && syntaxCache.Tokens[0].Bold,
            "TXT 多级数字标题在编辑高亮层生成加粗标题令牌");

        // Verify Enter continuation & Tab indent in TXT editor (previously dead code).
        var liveTab = window.NewDocument();
        liveTab.Kind = TextKind.Plain;
        var outlineSettings = Settings(window);
        outlineSettings.OutlineWritingMode = true;
        liveTab.Editor.Text = "1  起始章节";
        liveTab.Editor.CaretIndex = liveTab.Editor.Text.Length;
        var enterArgs = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window), 0, Key.Enter)
        { RoutedEvent = UIElement.PreviewKeyDownEvent };
        liveTab.Editor.RaiseEvent(enterArgs);
        check(enterArgs.Handled && liveTab.Editor.Text == "1  起始章节\n2  ", "TXT 大纲写作模式一级数字标题按回车自动续号为 2");
        var tabArgs = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window), 0, Key.Tab)
        { RoutedEvent = UIElement.PreviewKeyDownEvent };
        liveTab.Editor.RaiseEvent(tabArgs);
        check(tabArgs.Handled && liveTab.Editor.Text == "1  起始章节\n  1.1  ", "TXT 续号行按 Tab 自动降级为 1.1");

        outlineSettings.OutlineWritingMode = false;
        // Switch back to txtPath and verify outline + reading visual hierarchy.
        window.SelectTab(tab);
        window.ToggleReading();
        await Idle(window);
        var outlineTitles = Named<ListBox>(window, "OutlineList").Items.Cast<object>()
            .Select(item => item.GetType().GetProperty("Title")?.GetValue(item)?.ToString() ?? "").ToArray();
        check(outlineTitles.Contains("1  总体方案") && outlineTitles.Contains("1.1  结构拆分") && outlineTitles.Contains("1.2.1  细节验证"),
            "TXT 文档目录完整保留 1 / 1.1 / 1.2.1 编号与层级");
        var runs = tab.Preview.Document.Blocks.OfType<System.Windows.Documents.Paragraph>().Single()
            .Inlines.OfType<System.Windows.Documents.Run>().ToArray();
        var h1 = runs.Single(r => r.Text == "1  总体方案");
        var h2 = runs.Single(r => r.Text == "  1.1  结构拆分");
        check(h1.FontSize > tab.Preview.Document.FontSize + 4 && h1.FontWeight == FontWeights.Bold
            && h2.FontSize > tab.Preview.Document.FontSize + 2 && h2.FontWeight == FontWeights.SemiBold,
            "TXT 阅读预览按 Mac 规范放大加粗 1 / 1.1 多级数字标题");
        check(string.Concat(runs.Select(r => r.Text)) == txtSource, "TXT 标题拆分渲染保持原文逐字符一致");
        Program.SaveScreenshot(window, Path.Combine(artifacts, "txt-headings-reading.png"));
    }

    private static async Task OpenSettingsAndChoose(MainWindow owner, bool apply, string artifacts, Action<bool, string> check)
    {
        Exception? failure = null;
        bool invoked = false;
        var interaction = owner.Dispatcher.BeginInvoke(() =>
        {
            try
            {
                var dialog = owner.OwnedWindows.Cast<Window>().Single(item => item.Title == "阅读外观");
                var themeTab = Named<Button>(dialog, "AppearanceSectionTheme");
                themeTab.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                dialog.UpdateLayout();
                var coffeeCard = Named<Button>(dialog, "AppearanceThemeCardCoffee");
                check(coffeeCard.IsVisible && Inside(dialog, coffeeCard), "主题外观分类展示色卡卡片网格");
                coffeeCard.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                Named<CheckBox>(dialog, "AppearanceDark").IsChecked = false;
                dialog.UpdateLayout();
                check(Equals(Named<ComboBox>(dialog, "AppearanceTheme").SelectedValue, ReaderThemeKind.Coffee),
                    "点击主题色卡实时同步主题选择");
                var button = Named<Button>(dialog, apply ? "AppearanceApply" : "AppearanceCancel");
                check(Inside(dialog, button), "真实模态设置操作按钮完整可见");
                Program.SaveScreenshot(dialog, Path.Combine(artifacts, apply ? "settings-modal-apply.png" : "settings-modal-cancel.png"));
                if (apply)
                {
                    Named<Button>(dialog, "AppearanceSectionIcon").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    dialog.UpdateLayout();
                    Program.SaveScreenshot(dialog, Path.Combine(artifacts, "settings-modal-icons.png"));
                    Named<Button>(dialog, "AppearanceSectionReading").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    dialog.UpdateLayout();
                    Program.SaveScreenshot(dialog, Path.Combine(artifacts, "settings-modal-reading.png"));
                }
                Invoke(button);
                invoked = true;
            }
            catch (Exception ex)
            {
                failure = ex;
                foreach (Window dialog in owner.OwnedWindows) dialog.Close();
            }
        }, DispatcherPriority.ApplicationIdle);
        Click(owner, "ShellSettingsButton");
        await interaction;
        if (failure is not null) throw new InvalidOperationException("无法操作真实设置对话框", failure);
        await Idle(owner);
        check(invoked && owner.OwnedWindows.Count == 0, apply ? "真实应用操作返回原页面" : "真实取消操作返回原页面");
    }

    private static async Task CheckLibraryReturn(string root, string artifacts, Action<bool, string> check)
    {
        string fixture = Path.Combine(root, "library-scroll-return");
        Directory.CreateDirectory(fixture);
        var paths = Enumerable.Range(1, 30).Select(index => Path.Combine(fixture, $"列表验收{index:00}.txt")).ToArray();
        foreach (string path in paths) File.WriteAllText(path, "这是一份列表位置回归的独立合成文档。");
        var window = new MainWindow(Path.Combine(fixture, "profile"), restoreSession: false, enableStartupUpdateCheck: false);
        try
        {
            window.Width = 1000; window.Height = 620;
            window.Show(); await window.InitializeAsync();
            await window.OpenPathsAsync(paths); await Idle(window);
            var choices = History(window).Items.ToDictionary(item => item.Path, item => item.LastOpenedAt);
            Click(window, "ShellFilesButton"); await Idle(window);
            var query = Named<TextBox>(window, "LibraryQuery");
            var scope = Named<ComboBox>(window, "LibraryScope");
            var type = Named<ComboBox>(window, "LibraryTypeFilter");
            query.Text = "列表验收"; scope.SelectedIndex = 0; type.SelectedIndex = 0;
            await Idle(window);
            var list = Named<ListBox>(window, "LibraryFilesList");
            check(list.Items.Count == 30, "文件位置回归使用三十份真实合成文件");
            list.SelectedIndex = 15;
            list.ScrollIntoView(list.SelectedItem); await Idle(window);
            var scroll = Visuals(list).OfType<ScrollViewer>().First();
            scroll.ScrollToVerticalOffset(Math.Min(scroll.ScrollableHeight, scroll.VerticalOffset + 1));
            await Idle(window);
            string selectedPath = ItemPath(list.SelectedItem);
            double offset = scroll.VerticalOffset;
            check(offset > 0 && !string.IsNullOrEmpty(selectedPath), "文件列表已实际选择中间条目并滚动离开顶部");
            Program.SaveScreenshot(window, Path.Combine(artifacts, "library-selected-before-home.png"));
            Click(window, "ShellHomeButton"); await Idle(window);
            Click(window, "ShellFilesButton"); await Idle(window);
            list = Named<ListBox>(window, "LibraryFilesList");
            scroll = Visuals(list).OfType<ScrollViewer>().First();
            check(Named<TextBox>(window, "LibraryQuery").Text == "列表验收" &&
                Named<ComboBox>(window, "LibraryScope").SelectedIndex == 0 &&
                Named<ComboBox>(window, "LibraryTypeFilter").SelectedIndex == 0,
                "从书房返回文件页保留同一组搜索与筛选");
            check(ItemPath(list.SelectedItem) == selectedPath && Math.Abs(scroll.VerticalOffset - offset) < .5,
                $"从书房返回文件页恢复原选择和滚动位置（before={offset:0.##}, after={scroll.VerticalOffset:0.##}）");
            check(choices.All(pair => History(window).Find(pair.Key)?.LastOpenedAt == pair.Value) &&
                History(window).ResumeItems.First().Path == paths[^1],
                "浏览和恢复列表视图不把仅选中的行误记为最后阅读");
            History(window).SetPinned(paths[4], true);
            Named<ComboBox>(window, "LibraryScope").SelectedIndex = 2; await Idle(window);
            check(list.Items.Count == 1 && ItemPath(list.Items[0]) == paths[4],
                "切换已固定范围从当前记录取值，列表不会保留过期固定状态");
            Program.SaveScreenshot(window, Path.Combine(artifacts, "library-restored-and-pinned.png"));
            check(paths.All(path => File.ReadAllText(path) == "这是一份列表位置回归的独立合成文档。"),
                "文件列表回归保持全部三十份合成原件不变");
        }
        finally { window.CloseForShutdown(); }
    }

    private static string ItemPath(object? item) => item?.GetType().GetProperty("Path")?.GetValue(item) as string ?? "";

    private static async Task CheckShortSettings(MainWindow owner, string artifacts, Action<bool, string> check)
    {
        var dialog = ReadingAppearanceDialog.Create(owner, new ReaderSettings());
        try
        {
            dialog.Width = 760; dialog.Height = 520;
            dialog.Show(); await Idle(dialog);
            var controlView = Named<RadioButton>(dialog, "AppearanceLayoutControls");
            var previewView = Named<RadioButton>(dialog, "AppearanceLayoutPreview");
            check(controlView.IsVisible && previewView.IsVisible && Inside(dialog, controlView) && Inside(dialog, previewView),
                "窄设置页提供可见的参数与预览切换入口");
            previewView.IsChecked = true; await Idle(dialog);
            var mode = Named<ComboBox>(dialog, "AppearancePreviewMode");
            mode.SelectedIndex = 0; await Idle(dialog);
            var reading = Named<RichTextBox>(dialog, "AppearanceReadingPreview");
            check(reading.IsVisible && reading.ViewportHeight > 70 && Inside(dialog, mode), "短设置页仍可操作单一阅读预览");
            mode.SelectedIndex = 1; await Idle(dialog);
            var code = Named<TextBox>(dialog, "AppearanceEditorPreview");
            check(code.IsVisible && !reading.IsVisible && code.ViewportHeight > 40, "短设置页 JSON 预览有实际可读区域");
            check(Inside(dialog, Named<Button>(dialog, "AppearanceApply")) && Inside(dialog, Named<Button>(dialog, "AppearanceCancel")),
                "760×520DIP 设置页的应用与取消不被裁切");
            Program.SaveScreenshot(dialog, Path.Combine(artifacts, "settings-760x520-json.png"));
        }
        finally { dialog.Close(); }
    }

    private static void Click(Window window, string name) => Named<Button>(window, name).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
    private static void Invoke(Button button)
    {
        var peer = UIElementAutomationPeer.CreatePeerForElement(button) ?? new ButtonAutomationPeer(button);
        if (peer.GetPattern(PatternInterface.Invoke) is not IInvokeProvider invoke) throw new InvalidOperationException("按钮缺少真实 Invoke 模式。");
        invoke.Invoke();
    }
    private static bool Inside(Window window, FrameworkElement element)
    {
        if (!element.IsVisible || element.ActualWidth <= 1 || element.ActualHeight <= 1 || window.Content is not FrameworkElement root) return false;
        var bounds = element.TransformToAncestor(root).TransformBounds(new Rect(element.RenderSize));
        return new Rect(-1, -1, root.ActualWidth + 2, root.ActualHeight + 2).Contains(bounds);
    }
    private static bool NoOverlap(Window window, IEnumerable<FrameworkElement> elements)
    {
        var root = (FrameworkElement)window.Content;
        var bounds = elements.Select(element => element.TransformToAncestor(root).TransformBounds(new Rect(element.RenderSize))).ToArray();
        return !bounds.SelectMany((first, index) => bounds.Skip(index + 1).Select(second => Rect.Intersect(first, second)))
            .Any(intersection => !intersection.IsEmpty && intersection.Width > 1 && intersection.Height > 1);
    }
    private static T Named<T>(Window window, string name) where T : FrameworkElement =>
        window.FindName(name) as T ?? Visuals(window).OfType<T>().Single(element => element.Name == name);
    private static IEnumerable<DependencyObject> Visuals(DependencyObject root)
    {
        for (int index = 0; index < VisualTreeHelper.GetChildrenCount(root); index++)
        {
            var child = VisualTreeHelper.GetChild(root, index); yield return child;
            foreach (var descendant in Visuals(child)) yield return descendant;
        }
    }
    private static async Task Idle(Window window)
    {
        window.UpdateLayout();
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
        window.UpdateLayout();
    }
}
