using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private void ViewOptionsOpened(object sender, RoutedEventArgs e)
    {
        AutoHeadingsMenu.IsChecked = settings.AutoHeadings;
        ShowCaretMenu.IsChecked = settings.ShowCaret;
    }

    private void ToggleDisplayOption(object sender, RoutedEventArgs e)
    {
        if (sender == AutoHeadingsMenu) settings.AutoHeadings = AutoHeadingsMenu.IsChecked;
        else settings.ShowCaret = ShowCaretMenu.IsChecked;
        ApplyEditorSettings();
    }

    private void ConfigureSearch(object sender, RoutedEventArgs e)
    {
        if (Modal(() => WebEngine.Configure(this, settings))) SchedulePersist();
    }

    private void AttachPreviewSearch(RichTextBox preview)
    {
        preview.PreviewMouseRightButtonDown += (_, e) =>
        {
            if (preview.Selection.IsEmpty) return;
            var point = preview.GetPositionFromPoint(e.GetPosition(preview), true);
            if (point != null && preview.Selection.Contains(point)) e.Handled = true;
        };
        AddSearch(preview.ContextMenu!, () => preview.Selection.Text);
    }

    private void AddSearch(ContextMenu menu, Func<string> selected)
    {
        var quick = new MenuItem();
        var more = new MenuItem { Header = "其他搜索引擎" };
        menu.Items.Add(new Separator());
        menu.Items.Add(quick);
        menu.Items.Add(more);
        void Open(WebEngine engine)
        {
            try
            {
                string text = selected();
                if (engine.Resolve(text) is not { } uri) return;
                if (engine.CopiesText) Clipboard.SetText(text);
                Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
                if (engine.CopiesText) StatusText.Text = "已复制完整选区，请在网页中粘贴。";
            }
            catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or System.Runtime.InteropServices.COMException or InvalidOperationException or ArgumentException)
            { Notify("无法复制或打开网页，请检查剪贴板及默认浏览器。"); }
        }
        quick.Click += (_, _) => Open(settings.Engines.First(x => x.Name == settings.DefaultEngine));
        menu.Opened += (_, _) =>
        {
            var primary = settings.Engines.First(x => x.Name == settings.DefaultEngine);
            quick.Header = (primary.CopiesText ? "复制并打开 " : "搜索选区 · ") + primary.Name;
            quick.IsEnabled = !string.IsNullOrWhiteSpace(selected());
            more.Items.Clear();
            foreach (var engine in settings.Engines.Where(x => x.Enabled && x != primary))
            {
                var item = new MenuItem { Header = engine.Name + (engine.CopiesText ? "（复制并打开）" : ""), IsEnabled = quick.IsEnabled };
                item.Click += (_, _) => Open(engine);
                more.Items.Add(item);
            }
            var config = new MenuItem { Header = "网页搜索设置…" };
            config.Click += ConfigureSearch;
            more.Items.Add(config);
        };
    }

    private void PickMarkdownColor(object sender, RoutedEventArgs e)
    {
        if (CurrentTab is { } tab) ChooseColor(tab);
    }

    private void ChooseColor(EditorTab tab)
    {
        if (!tab.MarkdownWriter.CanEdit || tab.Editor.SelectionLength == 0)
        { StatusText.Text = "请先选中 Markdown 文字。"; return; }
        var editor = tab.Editor;
        int start = editor.SelectionStart, length = editor.SelectionLength;
        string source = editor.Text;
        var dialog = Dialogs.Shell(this, "选区字体颜色", 400);
        var panel = new StackPanel();
        panel.SetResourceReference(Panel.BackgroundProperty, "PanelBrush");
        dialog.Content = panel;
        var colors = new WrapPanel { Margin = new Thickness(10,12,10,0) };
        panel.Children.Add(colors);
        string? choice = null;
        var confirm = new Button { Content = "应用", IsEnabled = false, IsDefault = true, Margin = new Thickness(12,10,12,12) };
        foreach (var (name, hex) in new (string, string?)[] { ("砖红", "#C0392B"), ("琥珀橙", "#C86D18"), ("森绿", "#217A4B"),
            ("靛蓝", "#2563EB"), ("绛紫", "#7C3AED"), ("青灰", "#52606D"), ("深棕", "#8D5524"), ("恢复默认", null) })
        {
            var option = new RadioButton { Content = hex == null ? new TextBlock { Text = name } : new Border { Width = 22, Height = 22,
                Background = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)) },
                ToolTip = name, Margin = new Thickness(3), VerticalContentAlignment = VerticalAlignment.Center };
            option.SetResourceReference(Control.ForegroundProperty, "TextBrush");
            option.Checked += (_, _) => { choice = hex; confirm.IsEnabled = true; };
            colors.Children.Add(option);
        }
        confirm.Click += (_, _) => dialog.DialogResult = true;
        panel.Children.Add(confirm);
        if (Modal(dialog.ShowDialog) != true || CurrentTab != tab || !tab.MarkdownWriter.CanEdit || source != editor.Text) return;
        var edit = MarkdownEditing.ColorSelection(source, start, length, choice);
        if (edit != null) tab.MarkdownWriter.ApplyExternal(edit);
        else StatusText.Text = "请选择完整的着色文字或颜色标签。";
    }
}
