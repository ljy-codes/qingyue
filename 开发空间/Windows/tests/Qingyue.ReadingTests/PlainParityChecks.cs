using System.IO;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Interop;
using Qingyue.Windows;

internal static class PlainParityChecks
{
    internal static async Task Run(Action<bool, string> check, string root)
    {
        var window = new MainWindow(Path.Combine(root, "literal-profile"), restoreSession: false, enableStartupUpdateCheck: false);
        window.Show();
        try
        {
            await window.InitializeAsync();
            const string source = "首行  \n\n\n\t原有Tab😀\n  两个空格\n末行\n";
            string path = Path.Combine(root, "字面排版.txt");
            File.WriteAllText(path, source);
            await window.OpenPathsAsync([path]);
            var tab = window.CurrentTab!;
            check(!tab.IsReading, "TXT 默认保留编辑模式");
            tab.Editor.CaretIndex = source.IndexOf('原');
            window.ToggleReading();
            window.UpdateLayout();
            var document = tab.Preview.Document;
            check(tab.IsReading && tab.Preview.IsReadOnly && document.FontFamily.Source == tab.Editor.FontFamily.FamilyMaps.Single().Target
                && document.FontSize == tab.Editor.FontSize, "TXT 预览为只读且使用编辑器正文字体和同字号");
            check(document.Blocks.OfType<Paragraph>().Single().Margin == new Thickness(0)
                && document.PagePadding == new Thickness(18, 20, 24, 24), "TXT 保留整页宽度且不额外增加段落空隙");
            check(tab.SourceAnchor > 0, "TXT 从中间进入预览不按整篇代码块归零");
            var run = document.Blocks.OfType<Paragraph>().Single().Inlines.OfType<Run>().Single();
            check(run.Text == source && tab.File.Text == source && !tab.File.IsDirty,
                "TXT 空行、行尾空格、Tab 和代理对原样保留");
            foreach (int offset in new[] { 0, 3, source.IndexOf('原'), source.IndexOf("😀", StringComparison.Ordinal), source.Length })
                check(tab.Rendered!.OffsetAt(tab.Rendered.PointerAt(offset)) == offset, "TXT UTF16 源位置往返 " + offset);
            typeof(MainWindow).GetMethod("FormatCurrentDocument", BindingFlags.Instance | BindingFlags.NonPublic)!.Invoke(window, [tab]);
            check(tab.IsReading && tab.File.Text == source && !tab.File.IsDirty,
                "TXT 预览调用整理命令保持只读且不改变原文");
            window.ToggleReading();
            tab.Editor.Focus();
            tab.Editor.Select(0, 2);
            var args = new KeyEventArgs(Keyboard.PrimaryDevice, PresentationSource.FromVisual(window), 0, Key.Tab)
            { RoutedEvent = Keyboard.PreviewKeyDownEvent };
            tab.Editor.RaiseEvent(args);
            check(args.Handled && tab.Editor.Text.StartsWith("  首行"), "普通编辑 Tab 用两个空格缩进选区且不删除原文");
            tab.Editor.Undo();
            check(tab.File.Text == source && !tab.File.IsDirty, "Tab 的一次撤销恢复原文与保存基线");
            tab.Editor.Text = "  甲\n  乙";
            tab.Editor.SelectAll();
            typeof(EditorTab).GetMethod("IndentOrdinary", BindingFlags.Instance | BindingFlags.NonPublic)!.Invoke(tab, [true]);
            check(tab.Editor.Text == "甲\n乙", "普通 Shift-Tab 对选中多行回退两空格");
            check(File.ReadAllText(path) == source, "全部预览与编辑测试保持磁盘原文不变");
        }
        finally { window.CloseForShutdown(); }
    }
}
