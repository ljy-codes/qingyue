using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;
using Qingyue.Core;
using Qingyue.Windows;

internal static class Build10Checks
{
    // Same synthetic fixtures as mac 7142a27, capture-build39-screenshots.swift.
    private const string mdTypography = """
    # 轻阅构建 39：阅读视觉质感升级

    本次改版将 Markdown 定位为「排版精良的只读阅读器」。标题采用与正文协调的高对比墨色，靠字号与字重清晰区分层级，把强调色克制地留给链接与交互元素[^design]。

    ## 一、嵌套引用与段落节奏

    > 一级引用不再使用生硬的方块字符，而是用 2pt 主题强调色细线柔和标记，视觉上更轻盈耐看。
    >> 二级嵌套引用采用固定缩进间距，多层引用清晰对齐且不破坏行高节奏。

    ## 二、轻量化横线表格

    | 视觉维度 | 改造前现状 | 构建 39 新标准 |
    | :--- | :--- | :--- |
    | **标题配色** | 深色下高饱和亮蓝，较刺眼 | 接近正文的高对比色，字号字重分层 |
    | **嵌套引用** | `▎ ▎` 方块字符拼接 | 绘制 `2pt` 细线（主题强调色 40% 透明） |
    | **表格线条** | 全网格四边粗框 | 去竖线、细横线 + 浅表头与隔行底色 |
    | **默认版心** | 宽屏全宽（45+ 汉字） | 默认 `680pt`（约 36–40 汉字，可调） |

    ### 图表圆角卡片

    ```mermaid
    flowchart LR
    A[源文解析] --> B[后台排版与缓存] --> C((圆角卡片呈现))
    ```

    [^design]: 视觉升级参考《轻阅提升方案-2026-12-27》，Markdown 主打只读质感，TXT 主打写作舒适度。
    """;

    private const string mdSequence = """
    # 时序图防压线与只读语法补齐

    ## 一、时序图分组标签修复

    ```mermaid
    sequenceDiagram
    autonumber
    participant UI as 阅读窗口
    participant Cache as 源码缓存
    participant Engine as 排版引擎
    UI->>+Cache: 请求渲染文档
    alt 命中渲染缓存
        Cache-->>-UI: 直接复用缓存结果
    else 首次构建
        Cache->>+Engine: 后台解析并绘制
        Engine-->>-UI: 返回排版快照
    end
    ```

    ## 二、任务列表与脚注悬停

    - [x] 修复时序图生命线穿过 `[命中渲染缓存]` 与 `[else 首次构建]` 文字
    - [x] 代码块右上角显示语言标签与「复制」按钮[^copy]
    - [ ] Windows 端对照本套截图完成视觉与交互对齐

    ### 三、代码块语言标签与复制按钮

    ```swift
    // 点击右上角按钮一键复制纯源码
    struct ReadingColumn {
        let preferredWidth: CGFloat = 680
        let quoteBarWidth: CGFloat = 2
    }
    ```

    [^copy]: 悬停在正文上标即可直接查看脚注详情，点击上标可跳转至文末对应脚注定义。
    """;

    private const string mdShort = """
    # 雨夜读笔记

    窗外的雨淅淅沥沥落了半夜，案头只留一盏暖色台灯。对于只有一两个标题的短文档，左侧目录栏会自动收起，将全部横向空间让给正文。

    > 好的阅读工具应该像一张安静的纸：需要功能时触手可及，阅读时悄然隐退。

    ## 小结

    当文档包含 3 个及以上标题时，目录会自动按层级缩进展开，并随阅读进度实时高亮当前章节。
    """;

    private const string txtV1 = """
    序言

    这是最早保存的一版草稿，用来记录山中四季的细微变化。

    第一章 清晨的薄雾

    天刚蒙蒙亮的时候，山谷里浮着一层极轻的乳白色薄雾。推开木窗，松针上的露水顺着屋檐滴落下来，在青石台阶上敲出很慢的节拍。

    第二章 午后的书桌

    午后阳光斜斜穿过竹帘，在旧木桌上投下一排细长的亮条。泡一壶新茶，打开轻阅继续整理手头这几章文字，窗外偶有山雀掠过。
    """;

    private const string txtV2 = """
    序言

    入秋之后，搬到山脚的老院子里住了一段时间。这里没有城市的喧闹，很适合静下心来把积攒多年的随笔逐篇写完。

    第一章 清晨的薄雾

    天刚蒙蒙亮的时候，山谷里浮着一层极轻的乳白色薄雾。推开木窗，松针上的露水顺着屋檐滴落下来，在青石台阶上敲出很慢的节拍。

    远处的山脊还浸在微凉的蓝灰色里，只有东边云层边缘透出一点淡橘色的光。烧上一壶山泉水，听着水壶慢慢响起细密的松风声，整个人便彻底醒了过来。

    第二章 午后的书桌

    午后阳光斜斜穿过竹帘，在旧木桌上投下一排细长的亮条。改用正文字体与居中写作版心之后，长段中文写起来舒展了许多，眼睛也不容易疲劳。

    当前光标所在行会有极淡的底色与左侧细条提示，进入专注模式后，非当前段落会自动淡化，只把注意力留在眼下正在推敲的这一段话里。

    第三章 夜读与修订

    入夜后山风渐起，重读白日写下的段落，常常会删去多余的形容词，只留下最准确的那几个字。有了本地历史版本，每次保存和定时自动快照都能随时对比回溯，改稿时心里踏实得多。
    """;

    private static IEnumerable<T> Children<T>(DependencyObject root)
    {
        if (root is T item) yield return item;
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
            foreach (var child in Children<T>(VisualTreeHelper.GetChild(root,i))) yield return child;
    }

    internal static async Task Run(Action<bool,string> check, string root)
    {
        string dir = Path.Combine(root, "build10");
        Directory.CreateDirectory(dir);
        string shots = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../artifacts/build10/screens"));
        Directory.CreateDirectory(shots);
        var settings = new ReaderSettings { Width = 1240, Height = 810, Typewriter = true, TodayWords = 685, WritingDay = DateOnly.FromDateTime(DateTime.Now) };
        settings.Save(dir);
        var w = new MainWindow(dir, false, enableStartupUpdateCheck:false);
        async Task Idle()
        {
            await Task.Delay(320);
            await w.Dispatcher.InvokeAsync(() => w.UpdateLayout(), DispatcherPriority.ApplicationIdle);
        }
        async Task Capture(string name)
        {
            await Idle();
            Program.SaveScreenshot(w,Path.Combine(shots, name + ".png"));
        }
        async Task<EditorTab> Open(string name, string text)
        {
            var path = Path.Combine(dir, name);
            File.WriteAllText(path, text);
            await w.OpenPathsAsync([path]);
            await Idle();
            return w.CurrentTab!;
        }
        async Task Panel(string tag,string name)
        {
            Exception? failure = null;
            var menu = ((Button)w.FindName("EditorMore")).ContextMenu;
            var command = menu.Items.OfType<MenuItem>().Single(item => Equals(item.Tag,tag));
            var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(400) };
            int retries = 0;
            var done = new TaskCompletionSource();
            timer.Tick += (_,_) =>
            {
                var dialog = w.OwnedWindows.Cast<Window>().FirstOrDefault();
                if (dialog == null && ++retries < 8) return;
                timer.Stop();
                try
                {
                    if (dialog == null) throw new Exception("未出现面板 " + tag);
                    if (tag == "history") Children<ListBox>(dialog).First().SelectedIndex = 2;
                    dialog.UpdateLayout();
                    Program.SaveScreenshot(dialog, Path.Combine(shots, name + ".png"));
                    if (tag == "history")
                        Children<Button>(dialog).Single(b => Equals(b.Content,"恢复此版本")).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    else dialog.Close();
                }
                catch (Exception ex) { failure = ex; dialog?.Close(); }
                finally { done.TrySetResult(); }
            };
            timer.Start();
            command.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await done.Task;
            await Idle();
            if (failure != null) throw failure;
        }

        try
        {
            w.Show();
            await w.InitializeAsync();
            var md = await Open("视觉排版与阅读升级.md",mdTypography);
            await Capture("01-typography");
            check(md.IsReading && ((Border)w.FindName("Sidebar")).IsVisible, "长篇默认目录");
            check(md.Preview.Document.Blocks.OfType<Table>().Single().RowGroups.First().Rows.First().Cells.First().BorderThickness.Right == 0,"表格无竖线");
            var seq = await Open("时序修复与只读语法.md",mdSequence);
            w.ApplyTheme(ReaderThemeKind.Paper);
            await Capture("02-sequence");
            seq.Preview.ScrollToEnd();
            await Capture("11-tasks");
            check(seq.Preview.Document.Blocks.OfType<Paragraph>().Last().Inlines.OfType<Run>().Any(r=>r.Text.Contains("悬停在正文")), "脚注文末定义");
            var copy = Children<Button>(w).Single(b => Equals(b.Content,"复制") && b.IsVisible);
            var pos = copy.TranslatePoint(new Point(4,4), w);
            check(pos.Y > 0 && pos.Y < w.ActualHeight && copy.IsEnabled, "代码复制按钮位于可见区域");
            check(seq.Preview.Document.Blocks.OfType<System.Windows.Documents.List>().SelectMany(l => l.ListItems).SelectMany(i => i.Blocks).OfType<Paragraph>().Any(p => p.Inlines.OfType<Hyperlink>().Any(h => h.ToolTip != null)), "脚注上标与悬停提示");
            w.SelectTab(md);
            w.ApplyTheme(ReaderThemeKind.Coffee);
            w.ApplyTheme(false);
            await Capture("03-coffee");
            w.ApplyTheme(true);
            w.ApplyTheme(ReaderThemeKind.Classic);
            await Open("短篇随笔.md",mdShort);
            await Capture("04-short");
            check(!((Border)w.FindName("Sidebar")).IsVisible, "短 Markdown 自动收起");
            w.ToggleSidebar();
            check(((Border)w.FindName("Sidebar")).IsVisible, "短 Markdown 显式展开");
            var txt = await Open("长篇草稿-山居手记.txt",txtV2);
            txt.Editor.CaretIndex = txt.Editor.Text.IndexOf("当前光标",StringComparison.Ordinal) + 4;
            txt.Editor.Focus();
            txt.Editor.ScrollToVerticalOffset(225);
            await Capture("05-writing");
            check(txt.Editor.FontFamily.LineSpacing == 1.75, "TXT 行距");
            w.ApplyTheme(ReaderThemeKind.Coffee);
            w.ApplyTheme(false);
            w.ToggleFocus();
            await Capture("06-focus");
            var caret = txt.Editor.GetRectFromCharacterIndex(txt.Editor.CaretIndex);
            check(Math.Abs(txt.Editor.ActualWidth - txt.Editor.Padding.Left - txt.Editor.Padding.Right - 714) < 2, "专注模式维持写作版心");
            check(Math.Abs(caret.Top + caret.Height / 2 - txt.Editor.ActualHeight / 2) < 32, "打字机居中");
            w.ToggleFocus();
            w.ApplyTheme(true);
            w.ApplyTheme(ReaderThemeKind.Classic);
            var history = new WritingHistory(dir,txt.File.Path!);
            history.Save(txtV1,false);
            history.Save(txtV2.Replace("改稿时心里踏实得多。","改稿时可以放心大胆删改。"),true);
            w.SaveTabToPath(txt, txt.File.Path!);
            await Idle();
            await Panel("writingStats","07-stats");
            await Panel("history","08-history");
            check(txt.File.Text == txtV1 && File.ReadAllText(txt.File.Path!) == txtV2, "历史恢复不写原文件");
            txt.Editor.Undo();
            check(txt.File.Text == txtV2, "历史恢复一次撤销");
            w.SelectTab(md);
            w.ShowHome();
            await Capture("09-home");
            var appearance = ReadingAppearanceDialog.Create(w,settings);
            appearance.Show();
            await Idle();
            Program.SaveScreenshot(appearance,Path.Combine(shots,"10-preferences.png"));
            appearance.Close();
            for (int i=0;i<55;i++) history.Save(i.ToString(),true);
            history.Save("54",false);
            check(history.List().Count == 50 && history.Read(history.List()[0]) == "54" && history.List()[0].Auto,"快照去重与上限");
            check(ReadingModel.Build(new string('文',510000) + "\n第二章 远山",TextKind.Plain).Headings.Last().Title.Contains("远山"),"超过 50 万字符的尾部目录");
            check(Writing.Count("山中 A_B 2026！") == 4, "写作字数中英文混排");
        }
        finally { w.CloseForShutdown(); }
    }
}
