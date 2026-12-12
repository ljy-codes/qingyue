using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Automation;
using Qingyue.Core;

namespace Qingyue.Windows;

public sealed record ReadingAppearanceSelection(
    string FontFamily, double LineHeight, double ParagraphSpacing,
    ReaderThemeKind Theme, bool Dark, AppIconThemeKind IconTheme)
{
    public void ApplyTo(ReaderSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        settings.FontFamily = ReadingFontCatalog.Normalize(FontFamily);
        settings.LineHeight = double.IsFinite(LineHeight) ? Math.Clamp(LineHeight, 1.1, 3.2) : 1.75;
        settings.ParagraphSpacing = double.IsFinite(ParagraphSpacing) ? Math.Clamp(ParagraphSpacing, 0, 48) : 13;
        settings.Theme = ReaderTheme.NormalizeName(Theme.ToString(), Dark);
        settings.Dark = Dark;
        settings.IconTheme = AppIconTheme.NormalizeName(IconTheme.ToString());
    }
}

public static class ReadingAppearanceDialog
{
    private sealed record NumberChoice(double Value, string Label);
    private static readonly NumberChoice[] LineHeightChoices =
    [new(1.4, "1.4 倍（紧凑）"), new(1.6, "1.6 倍"), new(1.75, "1.75 倍（推荐）"),
     new(2, "2.0 倍"), new(2.25, "2.25 倍"), new(2.5, "2.5 倍（宽松）")];
    private static readonly NumberChoice[] ParagraphSpacingChoices =
    [new(0, "无段距"), new(8, "8 像素"), new(13, "13 像素（推荐）"),
     new(18, "18 像素"), new(24, "24 像素"), new(32, "32 像素")];

    public static ReadingAppearanceSelection? Show(Window owner, ReaderSettings settings)
    {
        ReadingAppearanceSelection? result = null;
        var dialog = Create(owner, settings, value => result = value);
        dialog.ShowDialog();
        return result;
    }

    // The same native view is used by the application and desktop regression checks.
    public static Window Create(Window owner, ReaderSettings settings, Action<ReadingAppearanceSelection>? applied = null)
    {
        ArgumentNullException.ThrowIfNull(owner);
        ArgumentNullException.ThrowIfNull(settings);
        var dialog = Dialogs.Shell(owner, "阅读外观", 1000);
        NameScope.SetNameScope(dialog, new NameScope());
        dialog.SizeToContent = SizeToContent.Manual;
        dialog.Height = Math.Min(760, SystemParameters.WorkArea.Height - 60);
        dialog.MinWidth = 820;
        dialog.MinHeight = 540;
        dialog.ResizeMode = ResizeMode.CanResize;
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition());
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 20) };
        header.Children.Add(Label("阅读外观", 24, FontWeights.SemiBold));
        var introduction = Label("挑选喜欢的纸面与色彩，右侧实时预览阅读和编辑效果。", 12);
        introduction.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        introduction.Margin = new Thickness(0, 8, 0, 0);
        header.Children.Add(introduction);
        root.Children.Add(header);
        var body = new Grid();
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(300) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
        body.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetRow(body, 1);
        root.Children.Add(body);
        var controls = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };
        body.Children.Add(new ScrollViewer { Content = controls, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled });

        T Named<T>(T element, string name, string accessible) where T : FrameworkElement
        {
            element.Name = name;
            dialog.RegisterName(name, element);
            AutomationProperties.SetName(element, accessible);
            return element;
        }
        void Field(string caption, Control control)
        {
            controls.Children.Add(Label(caption, 12, FontWeights.SemiBold));
            control.Margin = new Thickness(0, 7, 0, 17);
            control.HorizontalAlignment = HorizontalAlignment.Stretch;
            control.MinHeight = 32;
            controls.Children.Add(control);
        }
        var themes = Named(new ComboBox { ItemsSource = ReaderTheme.Options, DisplayMemberPath = "Name", SelectedValuePath = "Kind" }, "AppearanceTheme", "阅读主题");
        themes.SelectedValue = ReaderTheme.Parse(settings.Theme, settings.Dark);
        Field("阅读主题 · 7 套配色", themes);
        var themeNote = Named(Label("", 12), "AppearanceThemeNote", "主题说明");
        themeNote.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        themeNote.Margin = new Thickness(0, -10, 0, 14);
        controls.Children.Add(themeNote);
        var dark = Named(new CheckBox { Content = "深色外观", IsChecked = settings.Dark, Margin = new Thickness(0, 0, 0, 18) }, "AppearanceDark", "深色外观");
        controls.Children.Add(dark);
        var fonts = Named(new ComboBox { ItemsSource = FontChoices(settings), SelectedItem = ReadingFontCatalog.Normalize(settings.FontFamily) }, "AppearanceFont", "阅读字体");
        Field("阅读字体", fonts);
        var lineHeight = Named(new ComboBox { ItemsSource = LineHeightChoices, DisplayMemberPath = "Label", SelectedItem = Closest(LineHeightChoices, settings.LineHeight) }, "AppearanceLineHeight", "阅读行高");
        Field("行高", lineHeight);
        var spacing = Named(new ComboBox { ItemsSource = ParagraphSpacingChoices, DisplayMemberPath = "Label", SelectedItem = Closest(ParagraphSpacingChoices, settings.ParagraphSpacing) }, "AppearanceParagraphSpacing", "阅读段距");
        Field("段距", spacing);
        controls.Children.Add(Label("应用图标", 12, FontWeights.SemiBold));
        var icons = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2 };
        icons.Margin = new Thickness(0, 8, 0, 0);
        var iconChoices = new List<RadioButton>();
        foreach (var option in AppIconTheme.Options)
        {
            var image = new Image { Source = AppIconTheme.Load(option.Kind), Width = 44, Height = 44, Stretch = Stretch.Uniform };
            var content = new StackPanel();
            content.Children.Add(image);
            content.Children.Add(Label(option.Label, 10));
            var radio = Named(new RadioButton { Content = content, GroupName = "AppearanceIcons", Tag = option.Kind,
                IsChecked = option.Kind == AppIconTheme.Parse(settings.IconTheme), Margin = new Thickness(0, 0, 4, 8), ToolTip = option.Label },
                "AppearanceIcon" + option.Kind, option.Label);
            iconChoices.Add(radio);
            icons.Children.Add(radio);
        }
        controls.Children.Add(icons);
        var previews = new Grid();
        previews.RowDefinitions.Add(new RowDefinition { Height = new GridLength(3, GridUnitType.Star) });
        previews.RowDefinitions.Add(new RowDefinition { Height = new GridLength(16) });
        previews.RowDefinitions.Add(new RowDefinition { Height = new GridLength(2, GridUnitType.Star) });
        Grid.SetColumn(previews, 2);
        body.Children.Add(previews);
        var reading = Named(new RichTextBox { IsReadOnly = true, IsDocumentEnabled = true, IsUndoEnabled = false,
            BorderThickness = new Thickness(0), VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0), HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled }, "AppearanceReadingPreview", "阅读页面预览");
        reading.SetResourceReference(Control.BackgroundProperty, "EditorBrush");
        reading.SetResourceReference(Control.ForegroundProperty, "TextBrush");
        previews.Children.Add(BrowserCard("qingyue.local / reading", "阅读预览", reading));
        var codeTab = new EditorTab(new DocumentFile("{\n  \"title\": \"轻阅 · 本机阅读\",\n  \"offline\": true,\n  \"chapters\": 12,\n  \"tags\": [\"灵感\", \"随笔\"]\n}")) { Kind = TextKind.Json };
        codeTab.Editor.IsReadOnly = true;
        codeTab.Editor.IsUndoEnabled = false;
        codeTab.Editor.FontSize = settings.FontSize;
        codeTab.Editor.Padding = new Thickness(16, 14, 16, 18);
        Named(codeTab.Editor, "AppearanceEditorPreview", "JSON 编辑预览");
        // EditorTab already owns the TextBox inside its EditorSurface. Reuse that
        // surface so the production syntax overlay and editor share one parent.
        var code = codeTab.EditorSurface;
        code.Children[0].Visibility = Visibility.Collapsed;
        code.ColumnDefinitions[0].Width = new GridLength(0);
        var syntax = new JsonSyntaxLayer(codeTab);
        Grid.SetColumn(syntax, 1);
        code.Children.Add(syntax);
        var codeCard = BrowserCard("qingyue.local / notes.json", "编辑预览 · JSON", code);
        Grid.SetRow(codeCard, 2);
        previews.Children.Add(codeCard);
        var footer = new Grid { Margin = new Thickness(0, 20, 0, 0) };
        footer.ColumnDefinitions.Add(new ColumnDefinition());
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.Children.Add(Label("外观调整不会修改原文。", 11));
        var cancel = Named(new Button { Content = "取消", IsCancel = true, MinWidth = 84, Margin = new Thickness(0, 0, 10, 0) }, "AppearanceCancel", "取消阅读外观调整");
        Grid.SetColumn(cancel, 1); footer.Children.Add(cancel);
        var apply = Named(new Button { Content = "应用", IsDefault = true, MinWidth = 84, Style = dialog.TryFindResource("HomePrimaryButton") as Style }, "AppearanceApply", "应用阅读外观");
        Grid.SetColumn(apply, 2); footer.Children.Add(apply);
        Grid.SetRow(footer, 2); root.Children.Add(footer);
        var surface = Named(new Border { Padding = new Thickness(24), Child = root }, "AppearanceSurface", "阅读外观设置页面");
        surface.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        dialog.Content = surface;

        ReadingAppearanceSelection Selection() => new(fonts.SelectedItem as string ?? ReadingFontCatalog.Fallback,
            (lineHeight.SelectedItem as NumberChoice)?.Value ?? settings.LineHeight,
            (spacing.SelectedItem as NumberChoice)?.Value ?? settings.ParagraphSpacing,
            themes.SelectedValue is ReaderThemeKind selected ? selected : ReaderThemeKind.Classic,
            dark.IsChecked == true, iconChoices.FirstOrDefault(item => item.IsChecked == true)?.Tag is AppIconThemeKind icon ? icon : AppIconThemeKind.Sky);
        void UpdatePreview()
        {
            var selected = Selection();
            ReaderTheme.Apply(dialog.Resources, selected.Theme, selected.Dark);
            NativeTitleBarTheme.Apply(dialog, selected.Dark);
            themeNote.Text = selected.Theme == ReaderThemeKind.Classic ? "中性深灰" : ReaderTheme.Options.First(item => item.Kind == selected.Theme).Name;
            string sample = "# 把今天留给一页好文字\n\n让阅读慢下来，给灵感留一个位置。这里展示正文、**重点**与引文的真实排版。\n\n> 读完之后，留下引文、备注和下一步。\n\n## 在本机，安心阅读\n\n每一页文字，都值得细细读过。预览可滚动，原文始终保留。\n\n- 收集灵感\n- 回到上次阅读的位置\n\n第二段示例正文，用来检查行高、段距与主题的阅读效果。\n\n第三段示例正文，让长文章也有舒适的呼吸。";
            var presentation = new ReadingPresentation(selected.FontFamily, settings.FontSize + 1, selected.LineHeight, selected.ParagraphSpacing);
            var rendered = RenderedReading.Markdown(ReadingModel.Build(sample, TextKind.Markdown), sample, null, presentation, 600);
            rendered.Document.PagePadding = new Thickness(20, 4, 20, 24);
            var illustration = new Border { Height = 74, CornerRadius = new CornerRadius(10), Margin = new Thickness(0, 10, 0, 10), Child = Landscape(selected) };
            illustration.SetResourceReference(Border.BackgroundProperty, "SelectionBrush");
            rendered.Document.Blocks.InsertAfter(rendered.Document.Blocks.FirstBlock!, new BlockUIContainer(illustration));
            reading.Document = rendered.Document;
            reading.Document.SetResourceReference(FlowDocument.BackgroundProperty, "EditorBrush");
            syntax.Refresh();
            apply.SetResourceReference(Control.BackgroundProperty, "AccentBrush");
            apply.Foreground = ReaderTheme.AccentForeground((Brush)dialog.Resources["AccentBrush"]);
            dialog.Icon = AppIconTheme.Load(selected.IconTheme);
        }
        themes.SelectionChanged += (_, _) => UpdatePreview();
        fonts.SelectionChanged += (_, _) => UpdatePreview();
        lineHeight.SelectionChanged += (_, _) => UpdatePreview();
        spacing.SelectionChanged += (_, _) => UpdatePreview();
        dark.Checked += (_, _) => UpdatePreview();
        dark.Unchecked += (_, _) => UpdatePreview();
        foreach (var icon in iconChoices) icon.Checked += (_, _) => UpdatePreview();
        apply.Click += (_, _) => { applied?.Invoke(Selection()); dialog.DialogResult = true; };
        dialog.Loaded += (_, _) => { UpdatePreview(); themes.Focus(); };
        UpdatePreview();
        return dialog;
    }

    private static Border BrowserCard(string address, string title, UIElement content)
    {
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition());
        var header = new Border { Padding = new Thickness(12, 9, 12, 9), BorderThickness = new Thickness(0, 0, 0, 1) };
        header.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        header.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        var chrome = new StackPanel();
        chrome.Children.Add(Label("●  ●  ●   " + title, 11, FontWeights.SemiBold));
        var url = Label(address, 10);
        url.Margin = new Thickness(0, 7, 0, 0);
        url.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        chrome.Children.Add(url); header.Child = chrome; grid.Children.Add(header);
        Grid.SetRow(content, 1); grid.Children.Add(content);
        var card = new Border { BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(12), ClipToBounds = true, Child = grid };
        card.SetResourceReference(Border.BackgroundProperty, "EditorBrush");
        card.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        return card;
    }

    private static FrameworkElement Landscape(ReadingAppearanceSelection selection)
    {
        var palette = ReaderTheme.Get(selection.Theme, selection.Dark);
        var drawing = new DrawingGroup();
        using (var dc = drawing.Open())
        {
            var accent = new SolidColorBrush((Color)ColorConverter.ConvertFromString(palette.Accent));
            var text = new SolidColorBrush((Color)ColorConverter.ConvertFromString(palette.Text));
            dc.DrawEllipse(accent, null, new Point(240, 20), 14, 14);
            dc.DrawGeometry(accent, null, Geometry.Parse("M 0,80 L 75,20 L 145,80 Z"));
            dc.PushOpacity(.4);
            dc.DrawGeometry(text, null, Geometry.Parse("M 90,80 L 185,10 L 280,80 Z"));
            dc.Pop();
        }
        drawing.Freeze();
        var image = new Image { Source = new DrawingImage(drawing), Stretch = Stretch.Uniform, Margin = new Thickness(12, 4, 12, 0) };
        AutomationProperties.SetName(image, "离线山峦插图");
        return image;
    }

    private static TextBlock Label(string text, double size, FontWeight? weight = null)
    {
        var label = new TextBlock { Text = text, FontSize = size, FontWeight = weight ?? FontWeights.Normal, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
        label.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
        return label;
    }
    private static NumberChoice Closest(IEnumerable<NumberChoice> values, double value) => values.OrderBy(item => Math.Abs(item.Value - value)).First();
    private static IReadOnlyList<string> FontChoices(ReaderSettings settings)
    {
        var fonts = ReadingFontCatalog.Available.ToList();
        string current = ReadingFontCatalog.Normalize(settings.FontFamily);
        if (!fonts.Contains(current, StringComparer.OrdinalIgnoreCase)) fonts.Insert(0, current);
        return fonts.Count == 0 ? [ReadingFontCatalog.Fallback] : fonts;
    }
}
