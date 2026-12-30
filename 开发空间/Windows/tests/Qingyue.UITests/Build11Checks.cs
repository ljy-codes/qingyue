using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Qingyue.Core;
using Qingyue.Windows;

internal static class Build11Checks
{
    internal static async Task Run(Action<bool, string> check, string root)
    {
        var defaults = WebEngine.Defaults();
        check(defaults.Count == 4 && defaults.All(e => e.Resolve("甲 & +?#/")!.AbsoluteUri.Contains("%26%20%2B%3F%23%2F")), "四引擎编码");
        var ai = new WebEngine("对话", "https://example.org/chat");
        check(ai.CopiesText && ai.Resolve("  段落\n    " + new string('字', 500))!.AbsoluteUri == ai.Template, "AI 无选区外传");
        check(new WebEngine("无效", "file:///C:/").Resolve("x") == null &&
            new WebEngine("模板", "https://example.org/?q=%s").Resolve(new string('a', 245))!.Query.Length == 243, "限制协议及查询长度");
        var edit = MarkdownEditing.ColorSelection("初夏", 0, 2, "#3978E6")!;
        var reset = MarkdownEditing.ColorSelection(edit.Text, edit.SelectionStart, 2, null)!;
        check(reset.Text == "初夏" && reset.Length == edit.Text.Length &&
            MarkdownEditing.ColorSelection("初夏", 0, 2, "red") == null, "字色恢复与安全校验");
        const string lines = "  甲 \r\n\r\n\t乙";
        var multi = MarkdownEditing.ColorSelection(lines, 0, lines.Length, "#217A4B")!;
        check(MarkdownEditing.ColorSelection(multi.Text, 0, multi.Text.Length, null)!.Text == lines, "多行字色保留缩进及空行");
        var bold = MarkdownEditing.Apply(lines, 0, lines.Length, MarkdownEditAction.Bold)!;
        check(bold.Text == "  **甲** \r\n\r\n\t**乙**" &&
            MarkdownEditing.Apply(bold.Text, 0, bold.Text.Length, MarkdownEditAction.Bold)!.Text == lines, "多行加粗和反向取消");
        check(ReadingModel.Build("<span style='color: #ABC;'>兼容</span>", TextKind.Markdown).Blocks.Single().Text == "兼容", "兼容短色值");
        string styled = edit.Text.Replace("初夏", "**初夏**");
        var model = ReadingModel.Build(styled + " " + edit.Text, TextKind.Markdown);
        check(model.Blocks.Single().Text == "初夏 初夏" && MarkdownSyntax.Tokens(edit.Text).Single().ResourceKey == "#3978E6", "连续色块与编辑高亮");
        var code = ReadingModel.Build("~~~~markdown\n" + styled + "\n~~~~~\n~~~mermaid-example\nA\n~~~", TextKind.Markdown);
        check(code.Blocks.Count == 2 && code.Blocks[0].Text == styled && code.Blocks[1].CodeLanguage == "mermaid-example", "围栏字面量、长闭合与严格语言名");
        var dir = Path.Combine(root,"build11");
        Directory.CreateDirectory(dir);
        var settings = new ReaderSettings { DefaultEngine = ai.Name, ShowCaret = false, AutoHeadings = false };
        settings.Engines.Add(ai);
        settings.Save(dir);
        var saved = ReaderSettings.Load(dir);
        check(saved.DefaultEngine == ai.Name && !saved.ShowCaret && !saved.AutoHeadings, "搜索与显示设置持久化");
        string shots = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../artifacts/build11/screens"));
        Directory.CreateDirectory(shots);
        var window = new MainWindow(dir, false, enableStartupUpdateCheck:false);
        try
        {
            window.Show();
            await window.InitializeAsync();
            string md = Path.Combine(dir,"阅读笔记.md");
            File.WriteAllText(md, "# 山中的一天\n\n清晨的山路，" + styled + " 的风吹过竹林。\n\n| 时间 | 记录 |\n|---|---|\n| 六点 | " + edit.Text + " |\n\n## 行程\n\n沿着溪水向北，穿过石桥，再回到村口。");
            await window.OpenPathsAsync([md]);
            await Task.Delay(450);
            var tab = window.CurrentTab!;
            var html = ReadingHtmlExport.CreateDocument(tab.Preview, "笔记")!.Html;
            check(html.Split("color:#3978E6").Length == 3 && html.Contains("<strong>初夏</strong>"), "正文、表格字色与加粗 HTML");
            var run = tab.Preview.Document.Blocks.OfType<Paragraph>().SelectMany(p => p.Inlines.OfType<Run>()).Single(r => r.Text == "初夏");
            tab.Preview.Selection.Select(run.ContentStart, run.ContentEnd);
            check(((TextBlock)window.FindName("LocationText")).Text.Contains("已选 2 字"), "阅读态按可见选区统计");
            tab.Preview.Selection.Select(run.ContentStart, run.ContentStart);
            Program.SaveScreenshot(window, Path.Combine(shots,"reading.png"));
            if (Environment.GetEnvironmentVariable("QINGYUE_TEST_PDF") == "1")
            {
                string pdf = Path.Combine(shots, "styled.pdf");
                await window.ExportPdfToPathAsync(tab, pdf, true);
                check(new FileInfo(pdf).Length > 1000, "Markdown 彩色表格导出 PDF");
            }
            void Dialog(string control, string shot, Action<StackPanel> interact)
            {
                Exception? failure = null;
                window.Dispatcher.InvokeAsync(() =>
                {
                    var dialog = window.OwnedWindows.Cast<Window>().Single();
                    try
                    {
                        dialog.UpdateLayout();
                        Program.SaveScreenshot(dialog, Path.Combine(shots, shot + ".png"));
                        interact((StackPanel)dialog.Content);
                    }
                    catch (Exception ex) { failure = ex; }
                    finally { if (dialog.IsVisible) dialog.Close(); }
                }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                var element = (Control)window.FindName(control);
                element.RaiseEvent(new RoutedEventArgs(element is Button ? Button.ClickEvent : MenuItem.ClickEvent));
                if (failure != null) throw failure;
            }
            Dialog("WebSearchMenu", "search", panel =>
                check(((StackPanel)panel.Children.OfType<ScrollViewer>().Single().Content).Children.Count == 5, "自定义与内置搜索设置面板"));
            window.ToggleReading();
            await Task.Delay(300);
            string before = tab.Editor.Text;
            tab.Editor.Select(before.IndexOf("清晨", StringComparison.Ordinal), 2);
            Dialog("MarkdownColorButton", "palette", panel =>
            {
                var options = panel.Children.OfType<WrapPanel>().Single().Children.OfType<RadioButton>().ToArray();
                check(options.Length == 8, "七种字色与恢复默认");
                options[0].IsChecked = true;
                panel.Children.OfType<Button>().Single().RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            });
            check(tab.Editor.Text.Contains("color:#C0392B\">清晨</span>"), "工具栏写入选区字色");
            tab.Editor.Undo();
            check(tab.Editor.Text == before, "字色一次撤销");
            string txt = Path.Combine(dir,"行记.txt");
            File.WriteAllText(txt,"第一章 山路\n清晨出发。\n\n第二章 竹林\n溪水清澈。");
            await window.OpenPathsAsync([txt]);
            tab = window.CurrentTab!;
            check(tab.Editor.CaretBrush == Brushes.Transparent, "隐藏输入光标");
            if (!tab.IsReading) window.ToggleReading();
            await Task.Delay(350);
            check(tab.Reading!.Headings.Count >= 2 && tab.Preview.Document.Blocks.OfType<Paragraph>().First().Inlines.Count == 1, "关闭标题化仍保留目录");
            check(ReadingModel.IsChapter("一、行程") && !ReadingModel.IsChapter("（一）今天出发。"), "中文短标题排除普通句子");
            var toggle = (MenuItem)window.FindName("AutoHeadingsMenu");
            toggle.IsChecked = true;
            toggle.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Task.Delay(350);
            check(tab.File.Text == File.ReadAllText(txt), "打开标题化不改原文");
            check(tab.Preview.Document.Blocks.OfType<Paragraph>().First().Inlines.Count > 1, "开启后章节样式即时更新");
            Program.SaveScreenshot(window, Path.Combine(shots,"headings.png"));
        }
        finally { window.CloseForShutdown(); }
    }
}
