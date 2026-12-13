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
    // Optional additions preserve callers that use the original six-field contract.
    public double? FontSize { get; init; }
    public double? ReadingWidth { get; init; }
    public string? ReadingRhythm { get; init; }

    public void ApplyTo(ReaderSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        settings.FontFamily = ReadingFontCatalog.Normalize(FontFamily);
        settings.LineHeight = double.IsFinite(LineHeight) ? Math.Clamp(LineHeight, 1.1, 3.2) : 1.75;
        settings.ParagraphSpacing = double.IsFinite(ParagraphSpacing) ? Math.Clamp(ParagraphSpacing, 0, 48) : 13;
        settings.Theme = ReaderTheme.NormalizeName(Theme.ToString(), Dark);
        settings.Dark = Dark;
        settings.IconTheme = AppIconTheme.NormalizeName(IconTheme.ToString());
        if (FontSize is { } size && double.IsFinite(size)) settings.FontSize = Math.Clamp(size, 10, 30);
        if (ReadingWidth is { } width && double.IsFinite(width)) settings.ReadingWidth = Math.Clamp(width, 400, 5000);
        if (ReadingRhythm is not null) settings.ReadingRhythm = ReadingRhythm switch
        {
            "weave" => "weave", "paper" => "paper", _ => "quiet"
        };
    }
}

public static class ReadingAppearanceDialog
{
    private sealed record NumberChoice(double Value, string Label);
    private sealed record RhythmChoice(string Id, string Label);
    private static readonly NumberChoice[] LineHeightChoices =
    [new(1.4, "1.4 倍（紧凑）"), new(1.6, "1.6 倍"), new(1.75, "1.75 倍（推荐）"),
     new(2, "2.0 倍"), new(2.25, "2.25 倍"), new(2.5, "2.5 倍（宽松）")];
    private static readonly NumberChoice[] ParagraphSpacingChoices =
    [new(0, "无段距"), new(8, "8 像素"), new(13, "13 像素（推荐）"),
     new(18, "18 像素"), new(24, "24 像素"), new(32, "32 像素")];
    private static readonly RhythmChoice[] RhythmChoices =
    [new("quiet", "静读 · 收起辅助信息"), new("weave", "编织 · 展开章节线索"), new("paper", "纸感 · 宽松呈现")];
    private const string ReadingSample = "# 把今天留给一页好文字\n\n让阅读慢下来，给灵感留一个位置。这里展示正文、**重点**与引文的真实排版。\n\n> 读完之后，留下引文、备注和下一步。\n\n## 在本机，安心阅读\n\n每一页文字，都值得细细读过。预览可滚动，原文始终保留。\n\n- 收集灵感\n- 回到上次阅读的位置\n\n第二段示例正文，用来检查行高、段距与主题的阅读效果。\n\n第三段示例正文，让长文章也有舒适的呼吸。\n\n| 内容 | 查看方式 |\n| --- | --- |\n| 图片 | 按正文宽度显示 |\n| 表格 | 保留字段与层次 |\n\n```json\n{ \"offline\": true, \"chapters\": 12 }\n```";

    public static ReadingAppearanceSelection? Show(Window owner, ReaderSettings settings)
    {
        ReadingAppearanceSelection? result = null;
        var dialog = Create(owner, settings, value => result = value);
        dialog.ShowDialog();
        return result;
    }

    // The application and desktop regressions use the same native view.
    public static Window Create(Window owner, ReaderSettings settings, Action<ReadingAppearanceSelection>? applied = null)
    {
        ArgumentNullException.ThrowIfNull(owner);
        ArgumentNullException.ThrowIfNull(settings);
        double availableWidth = Math.Max(320, WindowWorkArea.Available(owner).Width - 32);
        double availableHeight = Math.Max(180, WindowWorkArea.Available(owner).Height - 32);
        var dialog = Dialogs.Shell(owner, "阅读外观", Math.Min(1000, availableWidth));
        NameScope.SetNameScope(dialog, new NameScope());
        dialog.SizeToContent = SizeToContent.Manual;
        dialog.Height = Math.Min(740, availableHeight);
        dialog.MaxHeight = availableHeight;
        dialog.MinWidth = Math.Min(640, availableWidth);
        dialog.MinHeight = Math.Min(440, availableHeight);
        dialog.ResizeMode = ResizeMode.CanResize;
        dialog.UseLayoutRounding = true;
        dialog.SnapsToDevicePixels = true;
        dialog.SetResourceReference(Control.BackgroundProperty, "WindowBrush");
        dialog.SetResourceReference(Control.ForegroundProperty, "TextBrush");

        T Named<T>(T element, string name, string accessible) where T : FrameworkElement
        {
            element.Name = name;
            dialog.RegisterName(name, element);
            AutomationProperties.SetName(element, accessible);
            return element;
        }
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition());
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 18) };
        header.Children.Add(Label("阅读外观", 24, FontWeights.SemiBold));
        var introduction = Label("分组调整，预览阅读与编辑的真实效果。", 13);
        introduction.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        introduction.Margin = new Thickness(0, 6, 0, 0);
        header.Children.Add(introduction);
        var compactSelector = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0), Visibility = Visibility.Collapsed };
        var layoutControls = Named(new RadioButton { Content = "调整参数", GroupName = "AppearanceLayout", IsChecked = true, Margin = new Thickness(0, 0, 20, 0) }, "AppearanceLayoutControls", "查看外观调整参数");
        var layoutPreview = Named(new RadioButton { Content = "查看预览", GroupName = "AppearanceLayout" }, "AppearanceLayoutPreview", "查看外观预览");
        compactSelector.Children.Add(layoutControls); compactSelector.Children.Add(layoutPreview);
        header.Children.Add(compactSelector);
        root.Children.Add(header);

        var body = new Grid();
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(280) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
        body.ColumnDefinitions.Add(new ColumnDefinition());
        Grid.SetRow(body, 1); root.Children.Add(body);
        var controls = new StackPanel { Margin = new Thickness(0, 0, 8, 8) };
        var controlsScroll = Named(new ScrollViewer { Content = controls, VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Padding = new Thickness(0, 0, 6, 0) }, "AppearanceControls", "外观参数");
        body.Children.Add(controlsScroll);
        void Group(string text, bool first = false)
        {
            var heading = Label(text, 15, FontWeights.SemiBold);
            heading.Margin = new Thickness(0, first ? 0 : 22, 0, 12);
            controls.Children.Add(heading);
        }
        void Field(string caption, Control control)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 12) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(72) });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            var label = Label(caption, 13); label.Margin = new Thickness(0, 0, 10, 0); row.Children.Add(label);
            control.MinHeight = 32; control.HorizontalAlignment = HorizontalAlignment.Stretch;
            Grid.SetColumn(control, 1); row.Children.Add(control); controls.Children.Add(row);
        }
        ComboBox Numbers(IEnumerable<NumberChoice> choices, double value) => new()
        { ItemsSource = choices, DisplayMemberPath = "Label", SelectedItem = Closest(choices, value) };
        Group("阅读排版", first: true);
        var fonts = Named(new ComboBox { ItemsSource = FontChoices(settings), SelectedItem = ReadingFontCatalog.Normalize(settings.FontFamily) }, "AppearanceFont", "阅读字体");
        Field("字体", fonts);
        var sizeChoices = SizeChoices(settings.FontSize);
        var size = Named(Numbers(sizeChoices, settings.FontSize), "AppearanceFontSize", "阅读字号");
        Field("字号", size);
        var lineHeight = Named(Numbers(LineHeightChoices, settings.LineHeight), "AppearanceLineHeight", "阅读行高");
        Field("行距", lineHeight);
        var spacing = Named(Numbers(ParagraphSpacingChoices, settings.ParagraphSpacing), "AppearanceParagraphSpacing", "阅读段距");
        Field("段距", spacing);
        var widthChoices = WidthChoices(settings.ReadingWidth);
        var width = Named(Numbers(widthChoices, settings.ReadingWidth), "AppearanceReadingWidth", "阅读栏宽");
        Field("栏宽", width);
        var rhythm = Named(new ComboBox { ItemsSource = RhythmChoices, DisplayMemberPath = "Label", SelectedValuePath = "Id",
            SelectedValue = settings.ReadingRhythm is "weave" or "paper" ? settings.ReadingRhythm : "quiet" }, "AppearanceRhythm", "阅读节奏");
        Field("节奏", rhythm);

        Group("主题外观");
        var themes = Named(new ComboBox { ItemsSource = ReaderTheme.Options, DisplayMemberPath = "Name", SelectedValuePath = "Kind",
            SelectedValue = ReaderTheme.Parse(settings.Theme, settings.Dark) }, "AppearanceTheme", "阅读主题");
        Field("配色", themes);
        var themeNote = Named(Label("", 12), "AppearanceThemeNote", "主题说明");
        themeNote.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        themeNote.Margin = new Thickness(72, -5, 0, 12); controls.Children.Add(themeNote);
        var dark = Named(new CheckBox { Content = "深色外观", IsChecked = settings.Dark, Margin = new Thickness(72, 0, 0, 0) }, "AppearanceDark", "深色外观");
        controls.Children.Add(dark);

        Group("应用图标");
        var icons = new System.Windows.Controls.Primitives.UniformGrid { Columns = 2 };
        var iconChoices = new List<RadioButton>();
        foreach (var option in AppIconTheme.Options)
        {
            var content = new StackPanel { Orientation = Orientation.Horizontal };
            content.Children.Add(new Image { Source = AppIconTheme.Load(option.Kind), Width = 36, Height = 36,
                Stretch = Stretch.Uniform, Margin = new Thickness(0, 0, 7, 0) });
            content.Children.Add(Label(option.Label, 12));
            var radio = Named(new RadioButton { Content = content, GroupName = "AppearanceIcons", Tag = option.Kind,
                IsChecked = option.Kind == AppIconTheme.Parse(settings.IconTheme), Margin = new Thickness(0, 0, 8, 12),
                VerticalContentAlignment = VerticalAlignment.Center, ToolTip = option.Label }, "AppearanceIcon" + option.Kind, option.Label);
            iconChoices.Add(radio); icons.Children.Add(radio);
        }
        controls.Children.Add(icons);

        var previewRoot = new Grid();
        previewRoot.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        previewRoot.RowDefinitions.Add(new RowDefinition());
        var previewHeader = new Grid { Margin = new Thickness(0, 0, 0, 12) };
        previewHeader.ColumnDefinitions.Add(new ColumnDefinition());
        previewHeader.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        previewHeader.Children.Add(Label("效果预览", 15, FontWeights.SemiBold));
        var previewMode = Named(new ComboBox { ItemsSource = new[] { "阅读预览", "JSON 预览" }, SelectedIndex = 0, MinWidth = 132, MinHeight = 32 }, "AppearancePreviewMode", "预览内容");
        Grid.SetColumn(previewMode, 1); previewHeader.Children.Add(previewMode);
        previewRoot.Children.Add(previewHeader);
        var previewBodies = new Grid();
        var reading = Named(new RichTextBox { IsReadOnly = true, IsDocumentEnabled = true, IsUndoEnabled = false,
            BorderThickness = new Thickness(0), VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0), HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled }, "AppearanceReadingPreview", "阅读页面预览");
        reading.SetResourceReference(Control.BackgroundProperty, "EditorBrush");
        reading.SetResourceReference(Control.ForegroundProperty, "TextBrush");
        previewBodies.Children.Add(reading);
        var codeTab = new EditorTab(new DocumentFile("{\n  \"title\": \"轻阅 · 本机阅读\",\n  \"offline\": true,\n  \"chapters\": 12,\n  \"tags\": [\"灵感\", \"随笔\"]\n}")) { Kind = TextKind.Json };
        codeTab.Editor.IsReadOnly = true; codeTab.Editor.IsUndoEnabled = false;
        codeTab.Editor.FontSize = settings.FontSize; codeTab.Editor.Padding = new Thickness(20, 16, 20, 24);
        Named(codeTab.Editor, "AppearanceEditorPreview", "JSON 编辑预览");
        // The TextBox already belongs to this surface. Never attach it twice.
        var code = codeTab.EditorSurface;
        code.Children[0].Visibility = Visibility.Collapsed; code.ColumnDefinitions[0].Width = new GridLength(0);
        var syntax = new JsonSyntaxLayer(codeTab); Grid.SetColumn(syntax, 1); code.Children.Add(syntax);
        previewBodies.Children.Add(code);
        var previewCard = Named(new Border { BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(10),
            ClipToBounds = true, Child = previewBodies }, "AppearancePreviewSurface", "单一内容预览");
        previewCard.SetResourceReference(Border.BackgroundProperty, "EditorBrush");
        previewCard.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        Grid.SetRow(previewCard, 1); previewRoot.Children.Add(previewCard);
        Grid.SetColumn(previewRoot, 2); body.Children.Add(previewRoot);

        var footer = new Grid { Margin = new Thickness(0, 16, 0, 0) };
        footer.ColumnDefinitions.Add(new ColumnDefinition());
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var footerNote = Label("调整仅在应用后保存。", 12);
        footerNote.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        footerNote.Margin = new Thickness(0, 0, 12, 0); footer.Children.Add(footerNote);
        var cancel = Named(new Button { Content = "取消", IsCancel = true, MinWidth = 80,
            MinHeight = 34, Margin = new Thickness(0, 0, 10, 0) }, "AppearanceCancel", "取消阅读外观调整");
        Grid.SetColumn(cancel, 1); footer.Children.Add(cancel);
        var apply = Named(new Button { Content = "应用", IsDefault = true, MinWidth = 80, MinHeight = 34,
            Style = dialog.TryFindResource("ShellPrimaryButton") as Style ?? dialog.TryFindResource("HomePrimaryButton") as Style }, "AppearanceApply", "应用阅读外观");
        Grid.SetColumn(apply, 2); footer.Children.Add(apply);
        Grid.SetRow(footer, 2); root.Children.Add(footer);
        var surface = Named(new Border { Padding = new Thickness(24), Child = root }, "AppearanceSurface", "阅读外观设置页面");
        surface.SetResourceReference(Border.BackgroundProperty, "WindowBrush"); dialog.Content = surface;

        ReadingAppearanceSelection Selection() => new(fonts.SelectedItem as string ?? ReadingFontCatalog.Fallback,
            (lineHeight.SelectedItem as NumberChoice)?.Value ?? settings.LineHeight,
            (spacing.SelectedItem as NumberChoice)?.Value ?? settings.ParagraphSpacing,
            themes.SelectedValue is ReaderThemeKind selected ? selected : ReaderThemeKind.Classic,
            dark.IsChecked == true, iconChoices.FirstOrDefault(item => item.IsChecked == true)?.Tag is AppIconThemeKind icon ? icon : AppIconThemeKind.Sky)
        {
            FontSize = (size.SelectedItem as NumberChoice)?.Value ?? settings.FontSize,
            ReadingWidth = (width.SelectedItem as NumberChoice)?.Value ?? settings.ReadingWidth,
            ReadingRhythm = rhythm.SelectedValue as string ?? "quiet"
        };
        void UpdateReadingPreviewWidth()
        {
            double available = reading.ActualWidth;
            double desired = (width.SelectedItem as NumberChoice)?.Value ?? settings.ReadingWidth;
            double margin = available > 0 ? Math.Max(20, (available - desired) / 2) : 20;
            reading.Document.PagePadding = new Thickness(margin, 8, margin, 24);
        }
        void UpdatePreview()
        {
            var selected = Selection();
            ReaderTheme.Apply(dialog.Resources, selected.Theme, selected.Dark);
            NativeTitleBarTheme.Apply(dialog, selected.Dark);
            themeNote.Text = selected.Theme == ReaderThemeKind.Classic ? "中性深灰" : ReaderTheme.Options.First(item => item.Kind == selected.Theme).Name;
            double selectedSize = selected.FontSize ?? settings.FontSize;
            var presentation = new ReadingPresentation(selected.FontFamily, selectedSize + 1, selected.LineHeight, selected.ParagraphSpacing);
            var rendered = RenderedReading.Markdown(ReadingModel.Build(ReadingSample, TextKind.Markdown), ReadingSample, null,
                presentation, Math.Min(600, selected.ReadingWidth ?? settings.ReadingWidth));
            rendered.Document.PagePadding = new Thickness(20, 8, 20, 24);
            var illustration = new Border { Height = 74, CornerRadius = new CornerRadius(8), Margin = new Thickness(0, 10, 0, 10), Child = Landscape(selected) };
            illustration.SetResourceReference(Border.BackgroundProperty, "SelectionBrush");
            rendered.Document.Blocks.InsertAfter(rendered.Document.Blocks.FirstBlock!, new BlockUIContainer(illustration));
            reading.Document = rendered.Document;
            reading.Document.SetResourceReference(FlowDocument.BackgroundProperty, "EditorBrush");
            UpdateReadingPreviewWidth();
            codeTab.Editor.FontSize = selectedSize;
            syntax.Refresh();
            apply.SetResourceReference(Control.BackgroundProperty, "AccentBrush");
            apply.Foreground = ReaderTheme.AccentForeground((Brush)dialog.Resources["AccentBrush"]);
            dialog.Icon = AppIconTheme.Load(selected.IconTheme);
        }
        void UpdatePreviewMode()
        {
            bool read = previewMode.SelectedIndex != 1;
            reading.Visibility = read ? Visibility.Visible : Visibility.Collapsed;
            code.Visibility = read ? Visibility.Collapsed : Visibility.Visible;
            codeTab.Editor.Visibility = read ? Visibility.Collapsed : Visibility.Visible;
            UpdateReadingPreviewWidth();
        }
        void Adapt()
        {
            // Use window width: changing inner padding must not oscillate this breakpoint.
            bool compact = dialog.ActualWidth > 0 && dialog.ActualWidth < 840;
            compactSelector.Visibility = compact ? Visibility.Visible : Visibility.Collapsed;
            surface.Padding = new Thickness(compact ? 16 : 24);
            if (compact)
            {
                body.ColumnDefinitions[0].Width = new GridLength(1, GridUnitType.Star);
                body.ColumnDefinitions[1].Width = new GridLength(0); body.ColumnDefinitions[2].Width = new GridLength(0);
                Grid.SetColumn(controlsScroll, 0); Grid.SetColumnSpan(controlsScroll, 3);
                Grid.SetColumn(previewRoot, 0); Grid.SetColumnSpan(previewRoot, 3);
                controlsScroll.Visibility = layoutPreview.IsChecked == true ? Visibility.Collapsed : Visibility.Visible;
                previewRoot.Visibility = layoutPreview.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
            }
            else
            {
                body.ColumnDefinitions[0].Width = new GridLength(280);
                body.ColumnDefinitions[1].Width = new GridLength(24); body.ColumnDefinitions[2].Width = new GridLength(1, GridUnitType.Star);
                Grid.SetColumn(controlsScroll, 0); Grid.SetColumnSpan(controlsScroll, 1);
                Grid.SetColumn(previewRoot, 2); Grid.SetColumnSpan(previewRoot, 1);
                controlsScroll.Visibility = Visibility.Visible; previewRoot.Visibility = Visibility.Visible;
            }
        }
        foreach (var combo in new[] { themes, fonts, size, lineHeight, spacing, width, rhythm }) combo.SelectionChanged += (_, _) => UpdatePreview();
        previewMode.SelectionChanged += (_, _) => UpdatePreviewMode();
        dark.Checked += (_, _) => UpdatePreview(); dark.Unchecked += (_, _) => UpdatePreview();
        foreach (var icon in iconChoices) icon.Checked += (_, _) => UpdatePreview();
        layoutControls.Checked += (_, _) => Adapt(); layoutPreview.Checked += (_, _) => Adapt();
        body.SizeChanged += (_, _) => Adapt();
        reading.SizeChanged += (_, _) => UpdateReadingPreviewWidth();
        cancel.Click += (_, _) => dialog.Close();
        apply.Click += (_, _) =>
        {
            applied?.Invoke(Selection());
            try { dialog.DialogResult = true; }
            catch (InvalidOperationException) { dialog.Close(); } // Modeless desktop harness uses the same production view.
        };
        dialog.Loaded += (_, _) => { Adapt(); UpdatePreview(); fonts.Focus(); };
        UpdatePreviewMode(); UpdatePreview();
        return dialog;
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
        var label = new TextBlock { Text = text, FontSize = size, FontWeight = weight ?? FontWeights.Normal,
            TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
        label.SetResourceReference(TextBlock.ForegroundProperty, "TextBrush");
        return label;
    }
    private static NumberChoice Closest(IEnumerable<NumberChoice> values, double value) => values.OrderBy(item => Math.Abs(item.Value - value)).First();
    private static IReadOnlyList<NumberChoice> SizeChoices(double size)
    {
        double current = double.IsFinite(size) ? Math.Clamp(size, 10, 30) : 15;
        return new[] { 10d, 12, 14, 15, 16, 17, 18, 20, 22, 24, 26, 28, 30, current }
            .Distinct().Order().Select(value => new NumberChoice(value, $"{value:0.#} 像素")).ToArray();
    }
    private static IReadOnlyList<NumberChoice> WidthChoices(double width)
    {
        double current = double.IsFinite(width) ? Math.Clamp(width, 400, 5000) : 720;
        var values = new List<NumberChoice> { new(560, "窄 · 560"), new(720, "适中 · 720"), new(900, "宽 · 900"), new(5000, "铺满窗口") };
        if (!values.Any(item => item.Value == current)) values.Insert(0, new(current, $"当前 · {current:0}"));
        return values;
    }
    private static IReadOnlyList<string> FontChoices(ReaderSettings settings)
    {
        var fonts = ReadingFontCatalog.Available.ToList();
        string current = ReadingFontCatalog.Normalize(settings.FontFamily);
        if (!fonts.Contains(current, StringComparer.OrdinalIgnoreCase)) fonts.Insert(0, current);
        return fonts.Count == 0 ? [ReadingFontCatalog.Fallback] : fonts;
    }
}
