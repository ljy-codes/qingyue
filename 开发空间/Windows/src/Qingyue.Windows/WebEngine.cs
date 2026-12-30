using System.Globalization;
using System.Windows;
using System.Windows.Controls;

namespace Qingyue.Windows;

public sealed record WebEngine(string Name, string Template, bool Enabled = true)
{
    public static List<WebEngine> Defaults() =>
    [
        new("谷歌", "https://www.google.com/search?q={query}"),
        new("维基百科", "https://zh.wikipedia.org/w/index.php?search={query}"),
        new("百度", "https://www.baidu.com/s?wd={query}"),
        new("夸克", "https://quark.sm.cn/s?q={query}")
    ];

    public bool CopiesText => !Template.Contains("{query}") && !Template.Contains("%s");

    public Uri? Resolve(string selection)
    {
        if (string.IsNullOrWhiteSpace(selection)) return null;
        var address = Template.Trim();
        if (!CopiesText)
        {
            string query = string.Join(" ", selection.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
            var elements = new StringInfo(query);
            if (elements.LengthInTextElements > 240) query = elements.SubstringByTextElements(0, 240);
            string encoded = Uri.EscapeDataString(query);
            address = address.Replace("{query}", encoded).Replace("%s", encoded);
        }
        return Uri.TryCreate(address, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https"
            && uri.Host.Length > 0 && uri.UserInfo.Length == 0 ? uri : null;
    }

    internal static void Normalize(ReaderSettings value)
    {
        var saved = (value.Engines ?? []).Where(e => e != null && !string.IsNullOrWhiteSpace(e.Name)
            && !string.IsNullOrWhiteSpace(e.Template) && e.Resolve("test") != null).DistinctBy(e => e.Name).ToList();
        var defaults = Defaults();
        value.Engines = defaults.Select(e => e with { Enabled = saved.FirstOrDefault(s => s.Name == e.Name)?.Enabled ?? true })
            .Concat(saved.Where(e => defaults.All(d => d.Name != e.Name))).ToList();
        if (!value.Engines.Any(e => e.Enabled)) value.Engines[0] = defaults[0];
        if (!value.Engines.Any(e => e.Enabled && e.Name == value.DefaultEngine))
            value.DefaultEngine = value.Engines.First(e => e.Enabled).Name;
    }

    internal static bool Configure(Window owner, ReaderSettings settings)
    {
        var dialog = Dialogs.Shell(owner, "网页搜索与 AI 入口", 680);
        var panel = new StackPanel();
        panel.SetResourceReference(Panel.BackgroundProperty, "PanelBrush");
        dialog.Content = panel;
        panel.Children.Add(new TextBlock { Text = "圆点选择默认引擎，勾选启用。含 {query} 或 %s 时发送前 240 个字符。\n不含占位符时，复制完整选区并打开网页，需自行粘贴。",
            TextWrapping = TextWrapping.Wrap, Margin = new Thickness(16,16,16,12) });
        var list = new StackPanel();
        panel.Children.Add(new ScrollViewer { Content = list, Margin = new Thickness(16,0,16,0), MaxHeight = Math.Max(100, Math.Min(300, dialog.MaxHeight - 200)), VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        var rows = new List<(RadioButton Primary, CheckBox Enabled, TextBox Name, TextBox Url)>();
        void Add(WebEngine engine, bool locked)
        {
            var row = new DockPanel { Margin = new Thickness(0,4,0,4) };
            var primary = new RadioButton { GroupName = "Default", IsChecked = engine.Name == settings.DefaultEngine,
                VerticalAlignment = VerticalAlignment.Center, ToolTip = "默认搜索", Width = 30 };
            var enabled = new CheckBox { IsChecked = engine.Enabled, VerticalAlignment = VerticalAlignment.Center, ToolTip = "启用", Width = 30 };
            primary.Checked += (_, _) => enabled.IsChecked = true;
            var name = new TextBox { Text = engine.Name, IsReadOnly = locked, Width = 108, MaxLength = 40, ToolTip = "名称" };
            var url = new TextBox { Text = engine.Template, IsReadOnly = locked, MaxLength = 2048, Margin = new Thickness(6,0,6,0), ToolTip = "HTTP 或 HTTPS 网址" };
            var remove = new Button { Content = "删除", Visibility = locked ? Visibility.Hidden : Visibility.Visible };
            remove.Click += (_, _) => { rows.Remove((primary, enabled, name, url)); list.Children.Remove(row); };
            DockPanel.SetDock(remove, Dock.Right);
            row.Children.Add(primary); row.Children.Add(enabled); row.Children.Add(name); row.Children.Add(remove); row.Children.Add(url);
            list.Children.Add(row);
            rows.Add((primary, enabled, name, url));
            if (!locked) name.Loaded += (_, _) => name.BringIntoView();
        }
        foreach (var engine in settings.Engines) Add(engine, Defaults().Any(d => d.Name == engine.Name));
        var error = new TextBlock { Margin = new Thickness(16,8,16,8), TextWrapping = TextWrapping.Wrap };
        panel.Children.Add(error);
        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(16,0,16,16) };
        panel.Children.Add(actions);
        var add = new Button { Content = "添加自定义入口", Margin = new Thickness(0,0,8,0) };
        add.Click += (_, _) => Add(new("", "https://"), false);
        var save = new Button { Content = "确定", IsDefault = true };
        save.Click += (_, _) =>
        {
            var engines = rows.Select(r => new WebEngine(r.Name.Text.Trim(), r.Url.Text.Trim(), r.Enabled.IsChecked == true)).ToList();
            if (engines.Any(e => e.Name.Length == 0 || e.Resolve("test") == null) || engines.DistinctBy(e => e.Name).Count() != engines.Count)
            { error.Text = "请填写不重复的名称和有效的 HTTP 或 HTTPS 网址。"; return; }
            int index = rows.FindIndex(r => r.Primary.IsChecked == true);
            if (index < 0 || !engines[index].Enabled) index = engines.FindIndex(e => e.Enabled);
            if (index < 0) { error.Text = "请至少启用一个引擎。"; return; }
            settings.Engines = engines;
            settings.DefaultEngine = engines[index].Name;
            dialog.DialogResult = true;
        };
        actions.Children.Add(add); actions.Children.Add(save);
        return dialog.ShowDialog() == true;
    }
}
