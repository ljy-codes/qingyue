using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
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
    public bool? AutoHeadings { get; init; }
    public bool? ShowCaret { get; init; }
    public List<WebEngine>? Engines { get; init; }
    public string? DefaultEngine { get; init; }
    public bool? LineNumbers { get; init; }
    public int? WritingWidth { get; init; }
    public int? WritingFont { get; init; }
    public bool? HighlightLine { get; init; }
    public bool? DimParagraphs { get; init; }
    public bool? Typewriter { get; init; }
    public bool? Wrap { get; init; }
    public bool? FollowSystemAppearance { get; init; }

    public void ApplyTo(ReaderSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        settings.AutoHeadings = AutoHeadings ?? settings.AutoHeadings;
        settings.ShowCaret = ShowCaret ?? settings.ShowCaret;
        settings.Engines = Engines ?? settings.Engines;
        settings.DefaultEngine = DefaultEngine ?? settings.DefaultEngine;
        settings.FontFamily = ReadingFontCatalog.Normalize(FontFamily);
        settings.LineHeight = double.IsFinite(LineHeight) ? Math.Clamp(LineHeight, 1.1, 3.2) : 1.75;
        settings.ParagraphSpacing = double.IsFinite(ParagraphSpacing) ? Math.Clamp(ParagraphSpacing, 0, 48) : 13;
        settings.Theme = ReaderTheme.NormalizeName(Theme.ToString(), Dark);
        if (FollowSystemAppearance is { } follow) settings.FollowSystemAppearance = follow;
        settings.Dark = settings.FollowSystemAppearance ? ReaderTheme.SystemDark(Dark) : Dark;
        settings.IconTheme = AppIconTheme.NormalizeName(IconTheme.ToString());
        if (FontSize is { } size && double.IsFinite(size)) settings.FontSize = Math.Clamp(size, 10, 30);
        if (ReadingWidth is { } width && double.IsFinite(width)) settings.ReadingWidth = Math.Clamp(width, 400, 5000);
        if (ReadingRhythm is not null) settings.ReadingRhythm = ReadingRhythm switch
        {
            "weave" => "weave", "paper" => "paper", _ => "quiet"
        };
        if (LineNumbers is { } lineNumbers) settings.LineNumbers = lineNumbers;
        settings.WritingWidth = WritingWidth ?? settings.WritingWidth;
        settings.WritingFont = WritingFont ?? settings.WritingFont;
        settings.HighlightLine = HighlightLine ?? settings.HighlightLine;
        settings.DimParagraphs = DimParagraphs ?? settings.DimParagraphs;
        settings.Typewriter = Typewriter ?? settings.Typewriter;
        if (Wrap is { } wrap) settings.Wrap = wrap;
    }
}

public static class ReadingAppearanceDialog
{
    private sealed record NumberChoice(double Value, string Label);
    private sealed record RhythmChoice(string Id, string Label);
    private sealed record SectionMeta(string Id, string Title, string Subtitle, string HeaderTitle, string HeaderSubtitle);

    private static readonly SectionMeta[] Sections =
    [
        new("reading", "阅读排版", "字体与阅读节奏", "阅读排版", "调整阅读习惯，在右侧查看效果。"),
        new("theme", "主题外观", "四套明暗主题", "主题外观", "选择明暗配色，右侧实时预览正文与代码。"),
        new("icon", "应用图标", "四款原始图标", "应用图标", "选择窗口与任务栏图标，应用后生效。")
    ];

    private static readonly NumberChoice[] LineHeightChoices =
    [new(1.4, "1.4 倍（紧凑）"), new(1.6, "1.6 倍"), new(1.75, "1.75 倍（推荐）"),
     new(2, "2.0 倍"), new(2.25, "2.25 倍"), new(2.5, "2.5 倍（宽松）")];
    private static readonly NumberChoice[] ParagraphSpacingChoices =
    [new(0, "无段距"), new(8, "8 像素"), new(13, "13 像素（推荐）"),
     new(18, "18 像素"), new(24, "24 像素"), new(32, "32 像素")];
    private static readonly RhythmChoice[] RhythmChoices =
    [new("quiet", "静读 · 收起辅助信息"), new("weave", "编织 · 展开章节线索"), new("paper", "纸感 · 宽松呈现")];

    private const string ReadingSample = "# 在山中喝茶\n\n清晨的雾还未散，竹叶在窗外轻轻翻动。\n\n> 阅读不是逃离，而是把注意力还给当下。\n\n`let focus = true`\n\n把喜欢的句子留下，也为新的想法留一点空白。";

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
        var dialog = Dialogs.Shell(owner, "阅读外观", Math.Min(1020, availableWidth));
        NameScope.SetNameScope(dialog, new NameScope());
        dialog.SizeToContent = SizeToContent.Manual;
        dialog.Height = Math.Min(732, availableHeight);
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

        // Outer shell matches Mac PreferencesWindow: category column + middle parameters + right live preview + footer.
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

        var mainGrid = new Grid();
        var categoryCol = new ColumnDefinition { Width = new GridLength(136) };
        var categoryGapCol = new ColumnDefinition { Width = new GridLength(20) };
        var workCol = new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) };
        mainGrid.ColumnDefinitions.Add(categoryCol);
        mainGrid.ColumnDefinitions.Add(categoryGapCol);
        mainGrid.ColumnDefinitions.Add(workCol);
        root.Children.Add(mainGrid);

        // Left category rail (Mac PreferencesWindow three-column layout).
        var categoryStack = new StackPanel();
        var railTitle = Label("设置", 16, FontWeights.SemiBold);
        railTitle.Margin = new Thickness(8, 2, 0, 14);
        categoryStack.Children.Add(railTitle);
        var sectionButtons = new List<Button>();
        var sectionCards = new List<Border>();
        var sectionTitles = new List<TextBlock>();
        var sectionSubs = new List<TextBlock>();
        int selectedSection = 0;

        for (int i = 0; i < Sections.Length; i++)
        {
            int index = i;
            var meta = Sections[i];
            var inner = new StackPanel();
            var title = Label(meta.Title, 13, FontWeights.Medium);
            var sub = Label(meta.Subtitle, 10.5);
            sub.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
            sub.Margin = new Thickness(0, 3, 0, 0);
            inner.Children.Add(title);
            inner.Children.Add(sub);
            sectionTitles.Add(title);
            sectionSubs.Add(sub);

            var card = new Border
            {
                CornerRadius = new CornerRadius(8),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 9, 10, 9),
                Child = inner
            };
            sectionCards.Add(card);

            var btn = Named(new Button
            {
                Content = card,
                Margin = new Thickness(0, 0, 0, 8),
                Padding = new Thickness(0),
                BorderThickness = new Thickness(0),
                Background = Brushes.Transparent,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Cursor = Cursors.Hand,
                Template = CreateFramelessButtonTemplate()
            }, "AppearanceSection" + char.ToUpperInvariant(meta.Id[0]) + meta.Id[1..], meta.Title);
            sectionButtons.Add(btn);
            categoryStack.Children.Add(btn);
        }

        var categorySurface = new Border
        {
            Child = categoryStack,
            CornerRadius = new CornerRadius(10),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(8, 12, 8, 12)
        };
        categorySurface.SetResourceReference(Border.BackgroundProperty, "PanelBrush");
        categorySurface.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        mainGrid.Children.Add(categorySurface);

        // Work area (header + compact selectors + parameters / preview split).
        var workArea = new Grid();
        workArea.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        workArea.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        Grid.SetColumn(workArea, 2);
        mainGrid.Children.Add(workArea);

        var header = new StackPanel { Margin = new Thickness(0, 0, 0, 14) };
        var headerTitle = Label(Sections[0].HeaderTitle, 22, FontWeights.SemiBold);
        header.Children.Add(headerTitle);
        var introduction = Label(Sections[0].HeaderSubtitle, 12);
        introduction.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        introduction.Margin = new Thickness(0, 4, 0, 0);
        header.Children.Add(introduction);

        // Compact section bar shown when width < 840 DIP.
        var compactSectionBar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 10, 0, 0), Visibility = Visibility.Collapsed };
        var compactSectionButtons = new List<Button>();
        for (int i = 0; i < Sections.Length; i++)
        {
            var tabBtn = new Button
            {
                Content = Sections[i].Title,
                Padding = new Thickness(12, 4, 12, 4),
                MinHeight = 28,
                Margin = new Thickness(0, 0, 8, 0),
                FontSize = 12
            };
            compactSectionButtons.Add(tabBtn);
            compactSectionBar.Children.Add(tabBtn);
        }
        header.Children.Add(compactSectionBar);

        var compactSelector = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 10, 0, 0), Visibility = Visibility.Collapsed };
        var layoutControls = Named(new RadioButton { Content = "调整参数", GroupName = "AppearanceLayout", IsChecked = true, Margin = new Thickness(0, 0, 20, 0) }, "AppearanceLayoutControls", "查看外观调整参数");
        var layoutPreview = Named(new RadioButton { Content = "查看预览", GroupName = "AppearanceLayout" }, "AppearanceLayoutPreview", "查看外观预览");
        compactSelector.Children.Add(layoutControls);
        compactSelector.Children.Add(layoutPreview);
        header.Children.Add(compactSelector);
        workArea.Children.Add(header);

        var body = new Grid();
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(304) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(20) });
        body.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        Grid.SetRow(body, 1);
        workArea.Children.Add(body);

        var controlsHost = new StackPanel { Margin = new Thickness(0, 0, 6, 8) };
        var controlsScroll = Named(new ScrollViewer
        {
            Content = controlsHost,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
            Padding = new Thickness(0, 0, 4, 0)
        }, "AppearanceControls", "外观参数");
        body.Children.Add(controlsScroll);

        void Field(StackPanel target, string caption, Control control)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(68) });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            var label = Label(caption, 12.5);
            label.Margin = new Thickness(0, 0, 8, 0);
            row.Children.Add(label);
            control.MinHeight = 27;
            control.HorizontalAlignment = HorizontalAlignment.Stretch;
            Grid.SetColumn(control, 1);
            row.Children.Add(control);
            target.Children.Add(row);
        }

        ComboBox Numbers(IEnumerable<NumberChoice> choices, double value) => new()
        { ItemsSource = choices, DisplayMemberPath = "Label", SelectedItem = Closest(choices, value) };

        // --- Section 0: Reading Typography ---
        var readingGroup = new StackPanel();
        var fonts = Named(new ComboBox { ItemsSource = FontChoices(settings), SelectedItem = ReadingFontCatalog.Normalize(settings.FontFamily) }, "AppearanceFont", "阅读字体");
        Field(readingGroup, "字体", fonts);
        var sizeChoices = SizeChoices(settings.FontSize);
        var size = Named(Numbers(sizeChoices, settings.FontSize), "AppearanceFontSize", "阅读字号");
        Field(readingGroup, "字号", size);
        var lineHeight = Named(Numbers(LineHeightChoices, settings.LineHeight), "AppearanceLineHeight", "阅读行高");
        Field(readingGroup, "行距", lineHeight);
        var spacing = Named(Numbers(ParagraphSpacingChoices, settings.ParagraphSpacing), "AppearanceParagraphSpacing", "阅读段距");
        Field(readingGroup, "段距", spacing);
        var widthChoices = WidthChoices(settings.ReadingWidth);
        var width = Named(Numbers(widthChoices, settings.ReadingWidth), "AppearanceReadingWidth", "阅读栏宽");
        Field(readingGroup, "栏宽", width);
        var rhythm = Named(new ComboBox
        {
            ItemsSource = RhythmChoices,
            DisplayMemberPath = "Label",
            SelectedValuePath = "Id",
            SelectedValue = settings.ReadingRhythm is "weave" or "paper" ? settings.ReadingRhythm : "quiet"
        }, "AppearanceRhythm", "阅读节奏");
        Field(readingGroup, "节奏", rhythm);

        var editorToggleDivider = new Border { Height = 1, Margin = new Thickness(0, 6, 0, 12) };
        editorToggleDivider.SetResourceReference(Border.BackgroundProperty, "BorderBrush");
        readingGroup.Children.Add(editorToggleDivider);

        var lineNumbers = Named(new CheckBox { Content = "编辑模式显示行号", IsChecked = settings.LineNumbers, Margin = new Thickness(0, 0, 0, 10) }, "AppearanceLineNumbers", "显示行号");
        var wrapping = Named(new CheckBox { Content = "编辑模式自动换行", IsChecked = settings.Wrap, Margin = new Thickness(0, 0, 0, 4) }, "AppearanceWrap", "自动换行");
        readingGroup.Children.Add(new TextBlock { Text = "TXT 写作与编辑显示", FontWeight = FontWeights.SemiBold, Margin = new Thickness(0,0,0,10) });
        var writingFont = new ComboBox { ItemsSource = new[] { "微软雅黑（正文）", "宋体", "霞鹜文楷", "等宽" }, SelectedIndex = settings.WritingFont };
        Field(readingGroup, "TXT 字体", writingFont);
        var writingWidth = Numbers([new(600,"窄 · 600"), new(720,"标准 · 720"), new(860,"宽 · 860"), new(0,"全宽")], settings.WritingWidth);
        Field(readingGroup, "写作版心", writingWidth);
        CheckBox Option(string label, bool value) => new() { Content = label, IsChecked = value, Margin = new Thickness(0,6,0,2) };
        var headings = Option("TXT 自动标题化显示", settings.AutoHeadings);
        var caret = Option("显示输入光标（竖线）", settings.ShowCaret);
        readingGroup.Children.Add(headings);
        readingGroup.Children.Add(caret);
        var draft = new ReaderSettings { Engines = settings.Engines, DefaultEngine = settings.DefaultEngine };
        var search = new Button { Content = "网页搜索与 AI 入口…", Margin = new Thickness(0,8,0,8) };
        search.Click += (_, _) => WebEngine.Configure(Window.GetWindow(search), draft);
        readingGroup.Children.Add(search);
        var highlight = Option("当前行高亮提示", settings.HighlightLine);
        var dim = Option("专注时淡化非当前段落", settings.DimParagraphs);
        var typewriter = Option("打字机滚动（光标行居中）", settings.Typewriter);
        readingGroup.Children.Add(lineNumbers);
        readingGroup.Children.Add(wrapping);
        readingGroup.Children.Add(highlight);
        readingGroup.Children.Add(dim);
        readingGroup.Children.Add(typewriter);
        controlsHost.Children.Add(readingGroup);

        // --- Section 1: Theme Appearance (Mac-style 2-column 5-swatch cards + synchronized ComboBox) ---
        var themeGroup = new StackPanel();
        var dark = Named(new CheckBox { Content = "深色外观", IsChecked = settings.Dark, Margin = new Thickness(0, 0, 0, 12) }, "AppearanceDark", "深色外观");
        var follow = Named(new CheckBox { Content = "跟随系统外观", IsChecked = settings.FollowSystemAppearance,
            Margin = new Thickness(0, 0, 0, 8) }, "AppearanceFollowSystem", "跟随系统外观");
        dark.IsEnabled = follow.IsChecked != true;
        themeGroup.Children.Add(follow);
        themeGroup.Children.Add(dark);

        // Keep AppearanceTheme ComboBox registered & synchronized for existing UI automation and keyboard users.
        var themes = Named(new ComboBox
        {
            ItemsSource = ReaderTheme.Options,
            DisplayMemberPath = "Name",
            SelectedValuePath = "Kind",
            SelectedValue = ReaderTheme.Parse(settings.Theme, settings.Dark),
            Margin = new Thickness(0, 0, 0, 10)
        }, "AppearanceTheme", "阅读主题");
        themeGroup.Children.Add(themes);

        var themeCardsGrid = Named(new UniformGrid { Columns = 2, Margin = new Thickness(0, 0, 0, 8) }, "AppearanceThemeCards", "主题色卡");
        var themeCardVisuals = new List<(ReaderThemeKind Kind, Border Frame, TextBlock Title, TextBlock Detail, UniformGrid SwatchBar, Button Button)>();
        foreach (var option in ReaderTheme.Options)
        {
            var kind = option.Kind;
            var cardStack = new StackPanel();
            var swatchBar = new UniformGrid { Columns = 5, Margin = new Thickness(0, 5, 0, 0) };
            var cardTitle = new TextBlock { Text = option.Label, FontSize = 12.5, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
            var cardDetail = new TextBlock { Text = option.Detail, FontSize = 10, TextTrimming = TextTrimming.CharacterEllipsis, Margin = new Thickness(0, 2, 0, 0) };
            cardStack.Children.Add(cardDetail);
            cardStack.Children.Add(cardTitle);
            cardStack.Children.Add(swatchBar);

            var frame = new Border
            {
                Child = cardStack,
                CornerRadius = new CornerRadius(8),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 9, 10, 9),
                Margin = new Thickness(0, 0, 8, 8)
            };

            var cardButton = Named(new Button
            {
                Content = frame,
                Padding = new Thickness(0),
                BorderThickness = new Thickness(0),
                Background = Brushes.Transparent,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Cursor = Cursors.Hand,
                ToolTip = option.Detail,
                Template = CreateFramelessButtonTemplate()
            }, "AppearanceThemeCard" + kind, option.Label);

            cardButton.Click += (_, _) => { themes.SelectedValue = kind; };
            themeCardVisuals.Add((kind, frame, cardTitle, cardDetail, swatchBar, cardButton));
            themeCardsGrid.Children.Add(cardButton);
        }
        themeGroup.Children.Add(themeCardsGrid);

        var themeNote = Named(Label("", 11.5), "AppearanceThemeNote", "主题说明");
        themeNote.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        themeNote.Margin = new Thickness(2, 2, 0, 4);
        themeGroup.Children.Add(themeNote);
        controlsHost.Children.Add(themeGroup);

        // --- Section 2: App Icons (Mac-style 2x2 large icon cards backed by RadioButton for compatibility) ---
        var iconGroup = new StackPanel();
        var icons = new UniformGrid { Columns = 2 };
        var iconChoices = new List<RadioButton>();
        var iconCardTemplate = CreateIconCardRadioTemplate();
        foreach (var option in AppIconTheme.Options)
        {
            var cardInner = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
            cardInner.Children.Add(new Image
            {
                Source = AppIconTheme.Load(option.Kind),
                Width = 56,
                Height = 56,
                Stretch = Stretch.Uniform,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 2, 0, 8)
            });
            var iconLabel = Label(option.Label, 12, FontWeights.Medium);
            iconLabel.HorizontalAlignment = HorizontalAlignment.Center;
            cardInner.Children.Add(iconLabel);

            var radio = Named(new RadioButton
            {
                Content = cardInner,
                GroupName = "AppearanceIcons",
                Tag = option.Kind,
                IsChecked = option.Kind == AppIconTheme.Parse(settings.IconTheme),
                Margin = new Thickness(0, 0, 10, 10),
                Cursor = Cursors.Hand,
                ToolTip = option.Label,
                Template = iconCardTemplate
            }, "AppearanceIcon" + option.Kind, option.Label);
            iconChoices.Add(radio);
            icons.Children.Add(radio);
        }
        iconGroup.Children.Add(icons);
        controlsHost.Children.Add(iconGroup);

        // --- Right Column: Unified Preview Panel ---
        var previewRoot = new Grid();
        previewRoot.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        previewRoot.RowDefinitions.Add(new RowDefinition());
        var previewHeader = new Grid { Margin = new Thickness(0, 0, 0, 10) };
        previewHeader.ColumnDefinitions.Add(new ColumnDefinition());
        previewHeader.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        previewHeader.Children.Add(Label("效果预览", 14, FontWeights.SemiBold));
        var previewMode = Named(new ComboBox { ItemsSource = new[] { "阅读预览", "JSON 预览" }, SelectedIndex = 0, MinWidth = 128, MinHeight = 30 }, "AppearancePreviewMode", "预览内容");
        Grid.SetColumn(previewMode, 1);
        previewHeader.Children.Add(previewMode);
        previewRoot.Children.Add(previewHeader);

        var previewBodies = new Grid();
        var reading = Named(new RichTextBox
        {
            IsReadOnly = true,
            IsDocumentEnabled = true,
            IsUndoEnabled = false,
            BorderThickness = new Thickness(0),
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(0),
            HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
        }, "AppearanceReadingPreview", "阅读页面预览");
        reading.SetResourceReference(Control.BackgroundProperty, "EditorBrush");
        reading.SetResourceReference(Control.ForegroundProperty, "TextBrush");
        previewBodies.Children.Add(reading);

        var codeTab = new EditorTab(new DocumentFile("{\n  \"title\": \"轻阅 · 本机阅读\",\n  \"offline\": true,\n  \"chapters\": 12,\n  \"tags\": [\"灵感\", \"随笔\"]\n}")) { Kind = TextKind.Json };
        codeTab.Editor.IsReadOnly = true;
        codeTab.Editor.IsUndoEnabled = false;
        codeTab.Editor.FontSize = settings.FontSize;
        codeTab.Editor.Padding = new Thickness(20, 16, 20, 24);
        Named(codeTab.Editor, "AppearanceEditorPreview", "JSON 编辑预览");
        var code = codeTab.EditorSurface;
        code.Children[0].Visibility = Visibility.Collapsed;
        code.ColumnDefinitions[0].Width = new GridLength(0);
        var syntax = new JsonSyntaxLayer(codeTab);
        Grid.SetColumn(syntax, 1);
        code.Children.Add(syntax);
        previewBodies.Children.Add(code);

        var previewCard = Named(new Border
        {
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(10),
            Margin = new Thickness(0, 0, 0, 1),
            ClipToBounds = true,
            Child = previewBodies
        }, "AppearancePreviewSurface", "单一内容预览");
        previewCard.SetResourceReference(Border.BackgroundProperty, "EditorBrush");
        previewCard.SetResourceReference(Border.BorderBrushProperty, "BorderBrush");
        Grid.SetRow(previewCard, 1);
        previewRoot.Children.Add(previewCard);
        Grid.SetColumn(previewRoot, 2);
        body.Children.Add(previewRoot);

        // --- Footer Bar (Reset Defaults + hint + Cancel + Apply, matching Mac PreferencesWindow) ---
        var footerWrap = new StackPanel { Margin = new Thickness(0, 14, 0, 0) };
        var footerRule = new Border { Height = 1, Margin = new Thickness(0, 0, 0, 12) };
        footerRule.SetResourceReference(Border.BackgroundProperty, "BorderBrush");
        footerWrap.Children.Add(footerRule);

        var footer = new Grid();
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.ColumnDefinitions.Add(new ColumnDefinition());
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var reset = Named(new Button { Content = "恢复默认", MinWidth = 84, MinHeight = 34, Margin = new Thickness(0, 0, 12, 0) }, "AppearanceReset", "恢复默认阅读外观");
        footer.Children.Add(reset);

        var footerNote = Label("更改仅在点击应用后保存。", 12);
        footerNote.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        footerNote.Margin = new Thickness(0, 0, 12, 0);
        Grid.SetColumn(footerNote, 1);
        footer.Children.Add(footerNote);

        var cancel = Named(new Button { Content = "取消", IsCancel = true, MinWidth = 80, MinHeight = 34, Margin = new Thickness(0, 0, 10, 0) }, "AppearanceCancel", "取消阅读外观调整");
        Grid.SetColumn(cancel, 2);
        footer.Children.Add(cancel);

        var apply = Named(new Button
        {
            Content = "应用",
            IsDefault = true,
            MinWidth = 80,
            MinHeight = 34,
            Style = dialog.TryFindResource("ShellPrimaryButton") as Style ?? dialog.TryFindResource("HomePrimaryButton") as Style
        }, "AppearanceApply", "应用阅读外观");
        Grid.SetColumn(apply, 3);
        footer.Children.Add(apply);

        footerWrap.Children.Add(footer);
        Grid.SetRow(footerWrap, 1);
        root.Children.Add(footerWrap);

        var surface = Named(new Border { Padding = new Thickness(24), Child = root }, "AppearanceSurface", "阅读外观设置页面");
        surface.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        dialog.Content = surface;

        ReadingAppearanceSelection Selection() => new(
            fonts.SelectedItem as string ?? ReadingFontCatalog.Fallback,
            (lineHeight.SelectedItem as NumberChoice)?.Value ?? settings.LineHeight,
            (spacing.SelectedItem as NumberChoice)?.Value ?? settings.ParagraphSpacing,
            themes.SelectedValue is ReaderThemeKind selected ? selected : ReaderThemeKind.Classic,
            dark.IsChecked == true,
            iconChoices.FirstOrDefault(item => item.IsChecked == true)?.Tag is AppIconThemeKind icon ? icon : AppIconThemeKind.Sky)
        {
            FontSize = (size.SelectedItem as NumberChoice)?.Value ?? settings.FontSize,
            ReadingWidth = (width.SelectedItem as NumberChoice)?.Value ?? settings.ReadingWidth,
            ReadingRhythm = rhythm.SelectedValue as string ?? "quiet",
            AutoHeadings = headings.IsChecked == true, ShowCaret = caret.IsChecked == true,
            Engines = draft.Engines, DefaultEngine = draft.DefaultEngine,
            LineNumbers = lineNumbers.IsChecked == true,
            FollowSystemAppearance = follow.IsChecked == true,
            WritingWidth = (int)((writingWidth.SelectedItem as NumberChoice)?.Value ?? 720),
            WritingFont = writingFont.SelectedIndex, HighlightLine = highlight.IsChecked == true,
            DimParagraphs = dim.IsChecked == true, Typewriter = typewriter.IsChecked == true,
            Wrap = wrapping.IsChecked == true
        };

        void SelectSection(int index)
        {
            selectedSection = Math.Clamp(index, 0, Sections.Length - 1);
            headerTitle.Text = Sections[selectedSection].HeaderTitle;
            introduction.Text = Sections[selectedSection].HeaderSubtitle;
            readingGroup.Visibility = selectedSection == 0 ? Visibility.Visible : Visibility.Collapsed;
            themeGroup.Visibility = selectedSection == 1 ? Visibility.Visible : Visibility.Collapsed;
            iconGroup.Visibility = selectedSection == 2 ? Visibility.Visible : Visibility.Collapsed;
            for (int i = 0; i < Sections.Length; i++)
            {
                bool active = i == selectedSection;
                sectionCards[i].SetResourceReference(Border.BackgroundProperty, active ? "SelectionBrush" : "PanelBrush");
                sectionCards[i].SetResourceReference(Border.BorderBrushProperty, active ? "AccentBrush" : "PanelBrush");
                sectionTitles[i].SetResourceReference(TextBlock.ForegroundProperty, active ? "TextBrush" : "MutedBrush");
                compactSectionButtons[i].SetResourceReference(Control.BackgroundProperty, active ? "SelectionBrush" : "PanelBrush");
                compactSectionButtons[i].SetResourceReference(Control.BorderBrushProperty, active ? "AccentBrush" : "BorderBrush");
            }
            controlsScroll.ScrollToTop();
        }

        void RefreshThemeCards(ReaderThemeKind activeKind, bool isDark)
        {
            foreach (var (kind, frame, cardTitle, cardDetail, swatchBar, button) in themeCardVisuals)
            {
                var palette = ReaderTheme.Get(kind, isDark);
                bool active = kind == activeKind;
                var bg = BrushFromHex(active ? palette.Selection : palette.Panel);
                var border = BrushFromHex(active ? palette.Accent : palette.Border);
                var textBrush = BrushFromHex(palette.Text);
                var mutedBrush = BrushFromHex(palette.Muted);
                frame.Background = bg;
                frame.BorderBrush = border;
                frame.BorderThickness = new Thickness(active ? 2 : 1);
                cardTitle.Foreground = textBrush;
                cardDetail.Foreground = mutedBrush;
                swatchBar.Children.Clear();
                foreach (string hex in ReaderTheme.Swatches(kind, isDark))
                {
                    swatchBar.Children.Add(new Border
                    {
                        Height = 11,
                        CornerRadius = new CornerRadius(3),
                        Margin = new Thickness(0, 0, 3, 0),
                        Background = BrushFromHex(hex)
                    });
                }
                AutomationProperties.SetHelpText(button, $"{ReaderTheme.Detail(kind)} · {(isDark ? "深色" : "浅色")}{(active ? " · 已选中" : "")}");
            }
        }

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
            RefreshThemeCards(selected.Theme, selected.Dark);
            themeNote.Text = $"{ReaderTheme.Options.First(item => item.Kind == selected.Theme).Name} · {ReaderTheme.Detail(selected.Theme)}";
            double selectedSize = selected.FontSize ?? settings.FontSize;
            var presentation = new ReadingPresentation(selected.FontFamily, selectedSize + 1, selected.LineHeight, selected.ParagraphSpacing);
            var rendered = RenderedReading.Markdown(ReadingModel.Build(ReadingSample, TextKind.Markdown), ReadingSample, null,
                presentation, Math.Min(600, selected.ReadingWidth ?? settings.ReadingWidth));
            rendered.Document.PagePadding = new Thickness(20, 8, 20, 24);
            var illustration = new Border { Height = 148, CornerRadius = new CornerRadius(8), Margin = new Thickness(0, 10, 0, 10), Child = WeeklyChart() };
            illustration.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
            rendered.Document.Blocks.Add(new BlockUIContainer(illustration));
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
            categorySurface.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
            categoryCol.Width = compact ? new GridLength(0) : new GridLength(136);
            categoryGapCol.Width = compact ? new GridLength(0) : new GridLength(20);
            compactSectionBar.Visibility = compact && layoutPreview.IsChecked != true ? Visibility.Visible : Visibility.Collapsed;
            compactSelector.Visibility = compact ? Visibility.Visible : Visibility.Collapsed;
            surface.Padding = new Thickness(compact ? 16 : 24);
            if (compact)
            {
                body.ColumnDefinitions[0].Width = new GridLength(1, GridUnitType.Star);
                body.ColumnDefinitions[1].Width = new GridLength(0);
                body.ColumnDefinitions[2].Width = new GridLength(0);
                Grid.SetColumn(controlsScroll, 0); Grid.SetColumnSpan(controlsScroll, 3);
                Grid.SetColumn(previewRoot, 0); Grid.SetColumnSpan(previewRoot, 3);
                controlsScroll.Visibility = layoutPreview.IsChecked == true ? Visibility.Collapsed : Visibility.Visible;
                previewRoot.Visibility = layoutPreview.IsChecked == true ? Visibility.Visible : Visibility.Collapsed;
            }
            else
            {
                body.ColumnDefinitions[0].Width = new GridLength(304);
                body.ColumnDefinitions[1].Width = new GridLength(20);
                body.ColumnDefinitions[2].Width = new GridLength(1, GridUnitType.Star);
                Grid.SetColumn(controlsScroll, 0); Grid.SetColumnSpan(controlsScroll, 1);
                Grid.SetColumn(previewRoot, 2); Grid.SetColumnSpan(previewRoot, 1);
                controlsScroll.Visibility = Visibility.Visible;
                previewRoot.Visibility = Visibility.Visible;
            }
        }

        for (int i = 0; i < Sections.Length; i++)
        {
            int index = i;
            sectionButtons[i].Click += (_, _) => SelectSection(index);
            compactSectionButtons[i].Click += (_, _) => SelectSection(index);
        }

        foreach (var combo in new[] { themes, fonts, size, lineHeight, spacing, width, rhythm })
            combo.SelectionChanged += (_, _) => UpdatePreview();
        previewMode.SelectionChanged += (_, _) => UpdatePreviewMode();
        follow.Checked += (_, _) =>
        {
            dark.IsEnabled = false;
            dark.IsChecked = ReaderTheme.SystemDark(settings.Dark);
        };
        follow.Unchecked += (_, _) => dark.IsEnabled = true;
        dark.Checked += (_, _) => UpdatePreview();
        dark.Unchecked += (_, _) => UpdatePreview();
        foreach (var icon in iconChoices) icon.Checked += (_, _) => UpdatePreview();
        layoutControls.Checked += (_, _) => Adapt();
        layoutPreview.Checked += (_, _) => Adapt();
        body.SizeChanged += (_, _) => Adapt();
        reading.SizeChanged += (_, _) => UpdateReadingPreviewWidth();
        reset.Click += (_, _) =>
        {
            var defaults = new ReaderSettings();
            fonts.SelectedItem = ReadingFontCatalog.Normalize(defaults.FontFamily);
            size.SelectedItem = Closest(sizeChoices, defaults.FontSize);
            lineHeight.SelectedItem = Closest(LineHeightChoices, defaults.LineHeight);
            spacing.SelectedItem = Closest(ParagraphSpacingChoices, defaults.ParagraphSpacing);
            width.SelectedItem = Closest(widthChoices, defaults.ReadingWidth);
            rhythm.SelectedValue = defaults.ReadingRhythm;
            lineNumbers.IsChecked = defaults.LineNumbers;
            wrapping.IsChecked = defaults.Wrap;
            writingWidth.SelectedIndex = 1;
            writingFont.SelectedIndex = 0;
            highlight.IsChecked = dim.IsChecked = true;
            typewriter.IsChecked = false;
            themes.SelectedValue = ReaderThemeKind.Classic;
            follow.IsChecked = defaults.FollowSystemAppearance;
            dark.IsChecked = defaults.Dark;
            foreach (var icon in iconChoices)
                icon.IsChecked = Equals(icon.Tag, AppIconTheme.Default);
            UpdatePreview();
        };
        cancel.Click += (_, _) => dialog.Close();
        apply.Click += (_, _) =>
        {
            applied?.Invoke(Selection());
            try { dialog.DialogResult = true; }
            catch (InvalidOperationException) { dialog.Close(); } // Modeless desktop harness uses the same production view.
        };
        dialog.Loaded += (_, _) => { SelectSection(0); Adapt(); UpdatePreview(); fonts.Focus(); };
        SelectSection(0);
        UpdatePreviewMode();
        UpdatePreview();
        return dialog;
    }

    private static ControlTemplate CreateFramelessButtonTemplate()
    {
        var template = new ControlTemplate(typeof(Button));
        var border = new FrameworkElementFactory(typeof(Border));
        border.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        border.SetValue(Border.SnapsToDevicePixelsProperty, true);
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Stretch);
        presenter.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Stretch);
        border.AppendChild(presenter);
        template.VisualTree = border;
        return template;
    }

    private static ControlTemplate CreateIconCardRadioTemplate()
    {
        var template = new ControlTemplate(typeof(RadioButton));
        var frame = new FrameworkElementFactory(typeof(Border));
        frame.Name = "CardFrame";
        frame.SetValue(Border.CornerRadiusProperty, new CornerRadius(10));
        frame.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        frame.SetValue(Border.PaddingProperty, new Thickness(12, 12, 12, 12));
        frame.SetValue(Border.BackgroundProperty, new DynamicResourceExtension("PanelBrush"));
        frame.SetValue(Border.BorderBrushProperty, new DynamicResourceExtension("BorderBrush"));
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
        presenter.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
        frame.AppendChild(presenter);
        template.VisualTree = frame;

        var hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
        hover.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("HoverBrush"), "CardFrame"));
        template.Triggers.Add(hover);

        var selected = new Trigger { Property = ToggleButton.IsCheckedProperty, Value = true };
        selected.Setters.Add(new Setter(Border.BackgroundProperty, new DynamicResourceExtension("SelectionBrush"), "CardFrame"));
        selected.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("AccentBrush"), "CardFrame"));
        selected.Setters.Add(new Setter(Border.BorderThicknessProperty, new Thickness(2), "CardFrame"));
        template.Triggers.Add(selected);

        var focused = new Trigger { Property = UIElement.IsKeyboardFocusedProperty, Value = true };
        focused.Setters.Add(new Setter(Border.BorderBrushProperty, new DynamicResourceExtension("AccentBrush"), "CardFrame"));
        template.Triggers.Add(focused);

        return template;
    }

    private static SolidColorBrush BrushFromHex(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex));
        brush.Freeze();
        return brush;
    }

    private static FrameworkElement WeeklyChart()
    {
        var panel = new DockPanel { Margin = new Thickness(12) };
        var title = Label("四周阅读时间", 12, FontWeights.SemiBold);
        DockPanel.SetDock(title, Dock.Top);
        panel.Children.Add(title);
        var bars = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1 };
        int week = 0;
        foreach (int height in new[] { 36, 58, 80, 66 })
        {
            var stack = new StackPanel { VerticalAlignment = VerticalAlignment.Bottom };
            var bar = new Border { Height = height, CornerRadius = new CornerRadius(4), MaxWidth = 52, Margin = new Thickness(3) };
            bar.SetResourceReference(Border.BackgroundProperty, "AccentBrush");
            stack.Children.Add(bar);
            var label = Label($"第{++week}周", 10);
            label.HorizontalAlignment = HorizontalAlignment.Center;
            stack.Children.Add(label);
            bars.Children.Add(stack);
        }
        panel.Children.Add(bars);
        return panel;
    }

    private static TextBlock Label(string text, double size, FontWeight? weight = null)
    {
        var label = new TextBlock
        {
            Text = text,
            FontSize = size,
            FontWeight = weight ?? FontWeights.Normal,
            TextWrapping = TextWrapping.Wrap,
            VerticalAlignment = VerticalAlignment.Center
        };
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
        var values = new List<NumberChoice> { new(560, "窄 · 560"), new(680, "标准 · 680"), new(720, "适中 · 720"), new(900, "宽 · 900"), new(5000, "铺满窗口") };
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
