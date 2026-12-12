using System.IO;
using System.Reflection;
using System.Windows.Threading;
using Qingyue.Core;
using Qingyue.Windows;

internal static class ResumeUiChecks
{
    private static readonly BindingFlags Private = BindingFlags.Instance | BindingFlags.NonPublic;
    private static ReadingListStore List(MainWindow window) =>
        (ReadingListStore)typeof(MainWindow).GetField("readingList", Private)!.GetValue(window)!;
    private static async Task Idle(MainWindow window)
    {
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
    }

    internal static async Task Run(string root, Action<bool, string> check)
    {
        string profile = Path.Combine(root, "resume-profile");
        string a = Path.Combine(root, "resume-a.md"), b = Path.Combine(root, "resume-b.md");
        string source = string.Concat(Enumerable.Range(1, 160).Select(i => $"# Chapter {i}\n\nParagraph {i} 阅读位置。\n\n"));
        File.WriteAllText(a, source); File.WriteAllText(b, source.Replace("Chapter", "Section"));
        MainWindow? window = null;
        try
        {
            window = new MainWindow(profile, restoreSession: false, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync();
            await window.OpenPathsAsync([a]); await Idle(window);
            var first = window.CurrentTab!;
            first.Preview.ScrollToVerticalOffset(first.Preview.ExtentHeight * .46); await Idle(window);
            int before = List(window).Find(a)!.SourceAnchor;
            check(before > 100 && first.Preview.Selection.IsEmpty,
                "滚动将实际源位置写入续读清单，不能保存旧光标零点");
            window.ShowHome();
            var saved = await window.PersistWorkspaceAsync();
            var disk = new ReadingListStore(profile); await disk.LoadAsync();
            check(saved.Errors.Count == 0 && disk.Find(a)!.SourceAnchor > 100,
                "立即返回首页并持久化保留实际阅读位置");
            window.HideHome();
            await window.OpenPathsAsync([b]); await Idle(window);
            var second = window.CurrentTab!;
            List(window).SetPinned(a, true);
            check(List(window).Items.First().Path == a && List(window).ResumeItems.First().Path == b,
                "固定只改变清单排序，首页仍继续最后明确选择的文档");
            window.SelectTab(first); await Idle(window);
            check(List(window).ResumeItems.First().Path == a,
                "明确切换已有标签更新首页续读顺序");
            await window.PersistWorkspaceAsync();
            window.CloseForShutdown();
            string replacement = Path.Combine(root, "new-resume.tmp"); File.WriteAllText(replacement, source);
            File.Move(replacement, a, overwrite: true);
            window = new MainWindow(profile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            var replaced = window.Tabs.Single(t => t.File.Path == a);
            check(replaced.SourceAnchor == 0 && replaced.Preview.VerticalOffset < 80,
                "同路径重建后重启不使用旧会话与旧续读位置");
            await List(window).SaveAsync();
            window.CloseForShutdown();
            // Simulate a committed identity reset followed by an interrupted Session save.
            window = new MainWindow(profile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            replaced = window.Tabs.Single(t => t.File.Path == a);
            check(replaced.SourceAnchor == 0 && replaced.Preview.VerticalOffset < 80,
                "续读重置已提交而会话仍旧时，再次启动不能复活旧位置");
            window.SelectTab(window.Tabs.Single(t => t.File.Path == b)); await Idle(window);
            await window.PersistWorkspaceAsync();
            window.CloseForShutdown();
            File.Delete(b);
            window = new MainWindow(profile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            check(List(window).ResumeItems.First().Path == a,
                "最近文件消失后首页静默选择可用文档");
            check(File.ReadAllText(a) == source,
                "续读、首页、固定与恢复均不改写用户原件");
            window.CloseForShutdown();
            string caretProfile = Path.Combine(root, "inside-paragraph-profile");
            string caretPath = Path.Combine(root, "段内光标.md");
            const string caretText = "# 段内位置\n\n前缀😀这里保留光标，后面还有正文";
            File.WriteAllText(caretPath, caretText);
            window = new MainWindow(caretProfile, restoreSession: false, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync();
            await window.OpenPathsAsync([caretPath]); await Idle(window);
            var caretTab = window.CurrentTab!;
            int displayAnchor = caretTab.Reading!.VisibleText.IndexOf("😀", StringComparison.Ordinal) + 2;
            var caret = caretTab.Rendered!.PointerAt(displayAnchor);
            caretTab.Preview.Selection.Select(caret, caret);
            int expectedCaret = caretTab.Reading.DisplayToSource(displayAnchor);
            await window.PersistWorkspaceAsync();
            window.CloseForShutdown();
            window = new MainWindow(caretProfile, enableStartupUpdateCheck: false);
            window.Show(); await window.InitializeAsync(); await Idle(window);
            caretTab = window.CurrentTab!;
            int actualCaret = caretTab.IsReading ? caretTab.Reading!.DisplayToSource(
                caretTab.Rendered!.OffsetAt(caretTab.Preview.Selection.Start)) : -1;
            check(actualCaret == expectedCaret && caretTab.Preview.Selection.IsEmpty &&
                caretTab.Rendered!.OffsetAt(caretTab.Preview.Selection.Start) == displayAnchor,
                $"重启精确保留段内 emoji 后的 UTF16 光标而不吸附段首（expected={expectedCaret}, restored={actualCaret}）");
            check(File.ReadAllText(caretPath) == caretText, "段内光标恢复不改写原文");
        }
        finally { window?.CloseForShutdown(); }
    }
}
