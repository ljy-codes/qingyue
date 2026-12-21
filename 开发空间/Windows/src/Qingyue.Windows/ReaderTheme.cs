using System.Windows;
using System.Windows.Media;

namespace Qingyue.Windows;

// Dark/Light/WarmPaper remain as migration values. Named palettes are persistent
// IDs and use ReaderSettings.Dark for their light/dark mode.
public enum ReaderThemeKind
{
    Dark, Light, WarmPaper,
    Classic, Coffee, Celadon, SeaSalt, MistPurple, InkBlue, Paper
}

public sealed record ThemePalette(
    ReaderThemeKind Theme,
    string Window, string Panel, string Main, string Editor, string Reading, string ReadingPanel,
    string Text, string Muted, string Border, string Accent, string Selection, string Hover,
    string SearchHighlight, string SearchHighlightBorder,
    string AnnotationAmber, string AnnotationBlue, string AnnotationGreen,
    string AnnotationRose, string AnnotationViolet,
    string String = "#A64A0A", string Number = "#087563", string Key = "#175BB5", string Comment = "#5C6D59",
    string AccentText = "#175BB5", string AccentForeground = "#FFFFFF", string Unsaved = "#A95A00", string Saved = "#19764E",
    string Panel2 = "#F2F3EF")
{
    public bool Dark { get; init; }
}

public sealed record ThemeOption(string Id, ReaderThemeKind Kind, string Label, string Detail)
{
    public string Name => Label;
}

public static class ReaderTheme
{
    public static SolidColorBrush AccentForeground(Brush background)
    {
        var color = background is SolidColorBrush solid ? solid.Color : Colors.Black;
        static double Linear(byte value) => value / 255d <= .04045 ? value / 255d / 12.92 : Math.Pow((value / 255d + .055) / 1.055, 2.4);
        double luminance = .2126 * Linear(color.R) + .7152 * Linear(color.G) + .0722 * Linear(color.B);
        return (luminance + .05) / .05 >= 1.05 / (luminance + .05) ? Brushes.Black : Brushes.White;
    }

    public static SolidColorBrush AccentHover(Brush background)
    {
        var color = background is SolidColorBrush solid ? solid.Color : Colors.Black;
        bool whiteText = AccentForeground(background).Color == Colors.White;
        byte Shift(byte channel) => (byte)Math.Round(channel + ((whiteText ? 0 : 255) - channel) * .12);
        var hover = new SolidColorBrush(Color.FromRgb(Shift(color.R), Shift(color.G), Shift(color.B)));
        hover.Freeze();
        return hover;
    }
    private static ThemePalette Palette(ReaderThemeKind kind, bool dark, string window, string panel, string editor,
        string text, string muted, string border, string accent, string selection, string main, string hover,
        string syntaxString, string number, string key, string comment, string accentText, string accentForeground,
        string unsaved, string saved, string panel2) => new(kind, window, panel, main, editor, editor, panel, text,
        muted, border, accent, selection, hover, "#80F2C14D", "#D5E1A128",
        dark ? "#B8792E" : "#A9661F", dark ? "#4F8CC9" : "#3974B4", dark ? "#4C9B73" : "#2E805D",
        dark ? "#C56B78" : "#B55461", dark ? "#8870C2" : "#7359A9", syntaxString, number, key, comment,
        accentText, accentForeground, unsaved, saved, panel2) { Dark = dark };

    private static ThemePalette Build(ReaderThemeKind kind, bool dark)
    {
        if (kind is ReaderThemeKind.Dark or ReaderThemeKind.Light or ReaderThemeKind.Classic)
            return dark
                ? Palette(kind, true, "#2B2D31", "#34363B", "#3C3C3C", "#E8E2D8", "#BEB8AE", "#4B4D52", "#4F86F7", "#355A91", "#33353A", "#3F4146", "#FFD39A", "#82DFC9", "#8DC5FF", "#C3C9BF", "#8DC5FF", "#11141A", "#FFC078", "#7BDEB3", "#383B40")
                : Palette(kind, false, "#F6F4EF", "#EFEAE2", "#F8FAFC", "#262A2F", "#6B6A66", "#D8D1C5", "#2F6FDB", "#D7E5FA", "#E6F0FA", "#F3EDE4", "#A64A0A", "#087563", "#175BB5", "#5C6D59", "#175BB5", "#FFFFFF", "#A95A00", "#19764E", "#F2F3EF");
        if (kind is ReaderThemeKind.Coffee or ReaderThemeKind.WarmPaper)
            return dark
                ? Palette(kind, true, "#211D19", "#2B2520", "#29231E", "#EEE3D6", "#BBAA98", "#8D7967", "#D7A37C", "#554131", "#342B23", "#44372B", "#B6C992", "#E6B07A", "#ADC4DE", "#BBAA98", "#E1B28D", "#211D19", "#EDBD89", "#A8D1B2", "#382E26")
                : Palette(kind, false, "#F3EEE7", "#E9E1D6", "#FBF7F0", "#37302A", "#695A4D", "#8C7B69", "#955C36", "#E7D9C6", "#EDE6DB", "#E5DACE", "#756127", "#8D4C20", "#62518A", "#695A4D", "#844F2C", "#FFFFFF", "#8D4C20", "#2E6247", "#F2EBE1");
        return (kind, dark) switch
        {
            (ReaderThemeKind.Celadon, true) => Palette(kind, true, "#19211D", "#222D26", "#202922", "#E1EADF", "#A6BAAA", "#6F9279", "#94C3A0", "#354B3A", "#2C382F", "#344738", "#A8CD95", "#E2BA83", "#A8C1E4", "#A6BAAA", "#94C3A0", "#19211D", "#E2BA83", "#94C3A0", "#303D33"),
            (ReaderThemeKind.Celadon, false) => Palette(kind, false, "#F0F3EF", "#E4EBE2", "#FAFBF7", "#29372F", "#54665A", "#738673", "#35654B", "#D5E5D6", "#E9EFE6", "#DDE7DC", "#3D6B43", "#885A24", "#425F87", "#54665A", "#35654B", "#FFFFFF", "#885A24", "#35654B", "#EFF3EA"),
            (ReaderThemeKind.SeaSalt, true) => Palette(kind, true, "#19232C", "#22303B", "#202B35", "#DFE9EF", "#A5B8C6", "#7995A9", "#98C0DC", "#354D60", "#2B3B47", "#304655", "#9CCBB4", "#E1B78C", "#A9C8EC", "#A5B8C6", "#98C0DC", "#19232C", "#E9BD8B", "#A7D5BC", "#304250"),
            (ReaderThemeKind.SeaSalt, false) => Palette(kind, false, "#EDF2F5", "#E0E8EE", "#F8FBFC", "#253540", "#526575", "#738491", "#386783", "#D5E5EF", "#E6EDF2", "#DBE5EC", "#346B56", "#8C5928", "#386783", "#526575", "#386783", "#FFFFFF", "#8C5928", "#346B56", "#EDF3F6"),
            (ReaderThemeKind.MistPurple, true) => Palette(kind, true, "#231F29", "#2D2736", "#2A2432", "#EAE3F1", "#B9AAC8", "#9C84B2", "#C5ACDF", "#4E3E60", "#382E43", "#453552", "#C0D2A3", "#E6BA91", "#D1B7EB", "#B9AAC8", "#C5ACDF", "#231F29", "#E6BA91", "#AAD0B9", "#3D3349"),
            (ReaderThemeKind.MistPurple, false) => Palette(kind, false, "#F1EFF4", "#E6E0EC", "#FBF9FD", "#352F40", "#685C75", "#8B7999", "#72558D", "#E5DBEE", "#EBE5F0", "#E3D9EB", "#416D59", "#8D5729", "#72558D", "#685C75", "#72558D", "#FFFFFF", "#825023", "#36624E", "#F1ECF5"),
            (ReaderThemeKind.InkBlue, true) => Palette(kind, true, "#141E30", "#1D2A41", "#1A263B", "#E0E8F5", "#A6B6D0", "#7892B5", "#A6C2F1", "#344D73", "#263650", "#304563", "#A3CCB2", "#E2BB87", "#A6C2F1", "#A6B6D0", "#A6C2F1", "#141E30", "#E2BB87", "#A3CCB2", "#2B3C58"),
            (ReaderThemeKind.InkBlue, false) => Palette(kind, false, "#EEF2F7", "#E0E7F0", "#F8FAFE", "#25334B", "#52627B", "#74859E", "#375D9B", "#D9E4F5", "#E6ECF5", "#D4DFEE", "#356B54", "#875825", "#375D9B", "#52627B", "#375D9B", "#FFFFFF", "#875825", "#356B54", "#EDF2FA"),
            (ReaderThemeKind.Paper, true) => Palette(kind, true, "#202321", "#2B302D", "#272C29", "#E7ECE8", "#B3BEB6", "#899F91", "#AEC7B7", "#3E5045", "#343C37", "#3E4B42", "#B3D3BF", "#DDC198", "#C6BDD9", "#B3BEB6", "#AEC7B7", "#202321", "#DDC198", "#B3D3BF", "#39433D"),
            _ => Palette(kind, false, "#F2F3F2", "#E6E9E7", "#FCFDFC", "#2E3532", "#59655F", "#77877C", "#4D6659", "#DFE7E1", "#EBEFEC", "#DCE3DE", "#3A6B57", "#865B30", "#635B86", "#59655F", "#4D6659", "#FFFFFF", "#865B30", "#3A6B57", "#F2F5F2")
        };
    }

    public static IReadOnlyList<ThemeOption> Options { get; } =
    [ new("classic", ReaderThemeKind.Classic, "经典", "中性深灰"),
      new("coffee", ReaderThemeKind.Coffee, "燕麦暖纸", "燕麦纸底 · 铜棕"),
      new("celadon", ReaderThemeKind.Celadon, "松烟青瓷", "灰玉纸面 · 松烟绿"),
      new("seaSalt", ReaderThemeKind.SeaSalt, "雾港海盐", "冷雾灰蓝 · 钢蓝"),
      new("mistPurple", ReaderThemeKind.MistPurple, "暮藤烟紫", "灰紫纸面 · 藤紫"),
      new("inkBlue", ReaderThemeKind.InkBlue, "深海微光", "靛蓝墨色 · 冰蓝"),
      new("paper", ReaderThemeKind.Paper, "月白极简", "中性纸白 · 灰绿") ];

    public static IReadOnlyList<string> Swatches(ReaderThemeKind theme, bool dark)
    {
        var palette = Build(theme, dark);
        if (theme is ReaderThemeKind.Classic or ReaderThemeKind.Dark or ReaderThemeKind.Light && dark)
            return ["#2B2D31", "#34363B", "#3C3C3C", "#4F86F7", "#E8E2D8"];
        return [palette.Window, palette.Editor, palette.Accent, palette.Text, palette.String];
    }

    public static string Detail(ReaderThemeKind theme) =>
        Options.FirstOrDefault(item => item.Kind == theme)?.Detail ?? "中性深灰";

    public static ThemePalette Get(ReaderThemeKind theme, bool dark) => Build(theme, dark);

    public static ThemePalette Apply(ResourceDictionary resources, ReaderThemeKind theme) =>
        Apply(resources, theme is ReaderThemeKind.Light ? ReaderThemeKind.Classic :
            theme is ReaderThemeKind.WarmPaper ? ReaderThemeKind.Coffee : theme,
            theme is ReaderThemeKind.Dark ? true : theme is ReaderThemeKind.Light ? false : true);

    public static ThemePalette Apply(ResourceDictionary resources, ReaderThemeKind theme, bool dark)
    {
        ArgumentNullException.ThrowIfNull(resources);
        var palette = Build(theme, dark);
        var values = new Dictionary<string, string>
        {
            ["WindowBrush"] = palette.Window, ["PanelBrush"] = palette.Panel, ["MainBrush"] = palette.Main,
            ["EditorBrush"] = palette.Editor, ["ReadingBrush"] = palette.Reading, ["ReadingPanelBrush"] = palette.ReadingPanel,
            ["TextBrush"] = palette.Text, ["MutedBrush"] = palette.Muted, ["BorderBrush"] = palette.Border,
            ["AccentBrush"] = palette.Accent, ["SelectionBrush"] = palette.Selection, ["HoverBrush"] = palette.Hover,
            ["AccentPressedBrush"] = palette.Accent,
            ["SearchHighlightBrush"] = palette.SearchHighlight, ["SearchHighlightBorderBrush"] = palette.SearchHighlightBorder,
            ["AnnotationAmberBrush"] = palette.AnnotationAmber, ["AnnotationBlueBrush"] = palette.AnnotationBlue,
            ["AnnotationGreenBrush"] = palette.AnnotationGreen, ["AnnotationRoseBrush"] = palette.AnnotationRose,
            ["AnnotationVioletBrush"] = palette.AnnotationViolet, ["StringBrush"] = palette.String,
            ["NumberBrush"] = palette.Number, ["KeyBrush"] = palette.Key, ["CommentBrush"] = palette.Comment,
            ["SyntaxStringBrush"] = palette.String, ["SyntaxNumberBrush"] = palette.Number,
            ["SyntaxKeyBrush"] = palette.Key, ["SyntaxCommentBrush"] = palette.Comment,
            ["SyntaxValueBrush"] = palette.Number,
            ["AccentTextBrush"] = palette.AccentText, ["SavedBrush"] = palette.Saved, ["UnsavedBrush"] = palette.Unsaved,
            ["Panel2Brush"] = palette.Panel2
        };
        foreach (var (key, value) in values) resources[key] = new SolidColorBrush((Color)ColorConverter.ConvertFromString(value));
        var accentBrush = (Brush)resources["AccentBrush"];
        resources["AccentForegroundBrush"] = AccentForeground(accentBrush);
        resources["AccentHoverBrush"] = AccentHover(accentBrush);
        resources[SystemColors.MenuBrushKey] = resources["PanelBrush"];
        resources[SystemColors.MenuTextBrushKey] = resources["TextBrush"];
        resources[SystemColors.WindowBrushKey] = resources["PanelBrush"];
        resources[SystemColors.WindowTextBrushKey] = resources["TextBrush"];
        return palette;
    }

    public static ReaderThemeKind Parse(string? value, bool darkFallback = true) => value?.Trim().ToLowerInvariant() switch
    {
        "classic" or "经典" or "dark" or "light" => ReaderThemeKind.Classic,
        "coffee" or "燕麦暖纸" or "咖色暖读" or "warmpaper" or "warm-paper" or "暖纸" => ReaderThemeKind.Coffee,
        "celadon" or "松烟青瓷" or "青瓷古色" => ReaderThemeKind.Celadon,
        "seasalt" or "sea-salt" or "雾港海盐" or "海盐蓝" => ReaderThemeKind.SeaSalt,
        "mistpurple" or "mist-purple" or "暮藤烟紫" or "烟雨紫" => ReaderThemeKind.MistPurple,
        "inkblue" or "ink-blue" or "深海微光" or "墨蓝深色" => ReaderThemeKind.InkBlue,
        "paper" or "月白极简" or "纸白极简" => ReaderThemeKind.Paper,
        _ => ReaderThemeKind.Classic
    };

    public static string NormalizeName(string? value, bool darkFallback = true)
    {
        var kind = Parse(value, darkFallback);
        return Options.First(item => item.Kind == kind).Id;
    }
}
