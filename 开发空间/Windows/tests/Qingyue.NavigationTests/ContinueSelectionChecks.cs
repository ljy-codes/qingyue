using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;
using Qingyue.Windows;

internal static class ContinueSelectionChecks
{
    private const BindingFlags Private = BindingFlags.Instance | BindingFlags.NonPublic;
    private static ReadingListStore List(MainWindow window) =>
        (ReadingListStore)typeof(MainWindow).GetField("readingList", Private)!.GetValue(window)!;
    private static async Task Idle(MainWindow window)
    {
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
    }
    private static IEnumerable<DependencyObject> Visuals(DependencyObject root)
    {
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var child = VisualTreeHelper.GetChild(root, i); yield return child;
            foreach (var nested in Visuals(child)) yield return nested;
        }
    }
    private static string Hero(MainWindow window) => Visuals(window).OfType<TextBlock>()
        .Single(item => item.Name == "HomeContinueTitle").Text;
    private static bool CloseTab(MainWindow window, EditorTab tab) =>
        (bool)typeof(MainWindow).GetMethod("CloseTab", Private)!.Invoke(window, [tab, true])!;

    internal static async Task Run(string root, Action<bool, string> check)
    {
        string fixtureRoot = Path.Combine(root, "continue-selection"); Directory.CreateDirectory(fixtureRoot);
        string profile = Path.Combine(fixtureRoot, "profile");
        string[] paths = Enumerable.Range(1, 5).Select(i => Path.Combine(fixtureRoot, $"合成文档{i}.md")).ToArray();
        foreach (string path in paths) File.WriteAllText(path, "# 合成标题\n\n这是独立验收文档，不含真实用户内容。");
        var expectedText = paths.ToDictionary(path => path, File.ReadAllText);
        var files = paths.Select(path => DocumentFile.Open(path)).ToArray();
        var session = new WorkspaceSession(1, files.Select(file =>
            new WorkspaceEntry(file.Id, file.Path, false, 0, 0, 0)).ToList(), files[1].Id);
        var sessionSave = await new WorkspaceStore(profile).SaveAsync(session, []);
        var history = new ReadingListStore(profile); history.Upsert(paths[0], 25, 5);
        var listSave = await history.SaveAsync();
        check(sessionSave.Errors.Count == 0 && listSave.Errors.Count == 0,
            "合成旧版会话含五个文件但阅读清单只有一个文件");
        MainWindow? window = null;
        try
        {
            window = new MainWindow(profile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            check(window.Tabs.Count == 5 && List(window).Items.Count == 1,
                "自动恢复旧会话不伪造明确选择或抢占历史顺序");
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[0]), "旧历史文档正确出现在真实首页主卡");
            window.HideHome();
            var strip = (TabControl)window.FindName("TabStrip");
            strip.UpdateLayout();
            var activeHeader = (TabItem)strip.ItemContainerGenerator.ContainerFromItem(window.CurrentTab)!;
            var press = typeof(MainWindow).GetMethod("HandleTabEditingPress", Private)!;
            press.Invoke(window, [activeHeader, 1, new Point(8, 8)]);
            check(List(window).Find(paths[1]) is not null && List(window).ResumeItems.First().Path == paths[1],
                "点击已经选中的真实标签头仍补记漏登文件并更新续读");
            DateTimeOffset beforeCloseButtonPress = List(window).Find(paths[1])!.LastOpenedAt;
            var closeButton = Visuals(activeHeader).OfType<Button>().Single();
            press.Invoke(window, [closeButton, 1, new Point(8, 8)]);
            check(List(window).Find(paths[1])!.LastOpenedAt == beforeCloseButtonPress,
                "标签关闭按钮不被当作阅读选择");
            var target = window.Tabs.Single(tab => tab.File.Path == paths[2]);
            window.SelectTab(target); await Idle(window);
            check(!window.HomeVisible && List(window).Find(paths[2]) is not null,
                "明确选择旧会话中漏登文件会补记清单并显示该文档");
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[2]),
                "首页主卡实际显示最后明确选择的漏登文档");

            window.SelectTab(window.Tabs.Single(tab => tab.File.Path == paths[0]));
            window.ShowHome(); await Idle(window);
            await window.OpenPathsAsync([paths[2]]); await Idle(window);
            check(!window.HomeVisible && window.CurrentTab?.File.Path == paths[2],
                "首页通过外部打开或打开文件命令选择已有标签时退出旧首页");
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[2]),
                "重新打开已有标签后首页与继续阅读目标同步");

            var direct = window.Tabs.Single(tab => tab.File.Path == paths[3]);
            ((TabControl)window.FindName("TabStrip")).SelectedItem = direct;
            await Idle(window);
            check(!window.HomeVisible && List(window).Find(paths[3]) is not null,
                "真实标签选择事件同样补记旧会话文件");
            var times = List(window).Items.ToDictionary(item => item.Path, item => item.LastOpenedAt);
            check(CloseTab(window, direct), "关闭干净的当前验收标签成功");
            await Idle(window);
            check(List(window).ResumeItems.First().Path == paths[3] &&
                times.All(pair => List(window).Find(pair.Key)!.LastOpenedAt == pair.Value),
                "关闭标签自动回退不把其他文件误记为最后明确阅读");
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[3]),
                "关闭最后阅读标签后真实首页仍可继续该文档");

            window.HideHome();
            var dirtyFallback = window.CurrentTab!;
            string dirtyPath = dirtyFallback.File.Path!;
            List(window).Remove(dirtyPath); // Reproduce another legacy tab absent from the list.
            dirtyFallback.Editor.AppendText("\n关闭提示中的明确保存");
            Exception? promptFailure = null;
            bool clickedSave = false;
            var savePrompt = window.Dispatcher.BeginInvoke(() =>
            {
                try
                {
                    var dialog = window.OwnedWindows.Cast<Window>().Single(item => item.Title == "处理未保存的修改");
                    Visuals(dialog).OfType<Button>().Single(item => Equals(item.Content, "保存"))
                        .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    clickedSave = true;
                }
                catch (Exception ex)
                {
                    promptFailure = ex;
                    foreach (Window dialog in window.OwnedWindows) dialog.Close();
                }
            }, DispatcherPriority.ApplicationIdle);
            bool dirtyClosed = CloseTab(window, dirtyFallback);
            await savePrompt;
            if (promptFailure is not null) throw new InvalidOperationException("未能操作真实关闭保存对话框", promptFailure);
            expectedText[dirtyPath] += "\n关闭提示中的明确保存";
            check(clickedSave && dirtyClosed && File.ReadAllText(dirtyPath) == expectedText[dirtyPath],
                "真实关闭提示的保存按钮将脏正文写入合成原件");
            check(List(window).Find(dirtyPath) is { LastOpenedAt: var registeredAt } && registeredAt == DateTimeOffset.MinValue &&
                List(window).ResumeItems.First().Path == paths[3],
                "关闭时保存漏登文件会补记清单，但不会把生命周期保存当作最新阅读选择");
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[3]),
                "关闭时保存后首页仍保留最后明确选择");
            await window.PersistWorkspaceAsync(); window.CloseForShutdown();
            window = new MainWindow(profile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            window.ShowHome(); await Idle(window);
            check(Hero(window) == Path.GetFileNameWithoutExtension(paths[3]),
                "退出并重启后自动恢复标签不覆盖最后明确选择");
            Visuals(window).OfType<Button>().Single(item => item.Name == "HomeContinueButton")
                .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            await Until(() => !window.HomeVisible && window.CurrentTab?.File.Path == paths[3]);
            await window.OpenPathsAsync(Array.Empty<string>()); await Idle(window);
            check(window.CurrentTab?.File.Path == paths[3] && !window.HomeVisible,
                "真实继续阅读按钮打开主卡文档而不是先前历史文档");

            var savedTabs = new List<EditorTab>();
            foreach (var (extension, text) in new[] { ("txt", "普通文本"), ("json", "{\"synthetic\":true}"), ("md", "# 新文档\n\n内容") })
            {
                var tab = window.NewDocument(text);
                string path = Path.Combine(fixtureRoot, "新保存." + extension);
                check(!tab.IsReading && window.SaveTabToPath(tab, path), extension + " 编辑状态保存成功");
                savedTabs.Add(tab);
                window.ShowHome(); await Idle(window);
                check(List(window).ResumeItems.First().Path == path && Hero(window) == "新保存",
                    extension + " 无需进入预览即可成为真实首页续读目标");
                window.HideHome();
            }
            string last = savedTabs[^1].File.Path!;
            var lastTime = List(window).Find(last)!.LastOpenedAt;
            window.SaveTabToPath(savedTabs[0], savedTabs[0].File.Path!);
            check(List(window).ResumeItems.First().Path == last && List(window).Find(last)!.LastOpenedAt == lastTime,
                "后台保存其他标签不抢占最后明确文档");
            check(paths.All(path => File.ReadAllText(path) == expectedText[path]),
                "所有合成原件仅发生关闭保存测试明确要求的变化");
        }
        finally { window?.CloseForShutdown(); }
    }

    private static async Task Until(Func<bool> condition)
    {
        for (int i = 0; i < 1000; i++) { if (condition()) return; await Task.Delay(5); }
        throw new TimeoutException("继续阅读未显示目标文档");
    }
}
