using System.Windows;
using System.Windows.Media;

namespace Qingyue.Windows;

public enum ReaderThemeKind
{
    Classic,
    Coffee,
    Celadon,
    SeaSalt,
    MistPurple,
    InkBlue,
    Paper
}

public sealed record ThemePalette(
    ReaderThemeKind Theme, bool Dark, string Id, string Name,
    string Window, string Panel, string Main, string Editor, string Reading, string ReadingPanel,
    string Text, string Muted, string Border, string Accent, string AccentText, string Selection, string Hover,
    string Button, string TabSelected,
    string Key, string StringColor, string Number, string Comment, string Saved, string Unsaved,
    string SearchHighlight, string SearchHighlightBorder,
    string AnnotationAmber, string AnnotationBlue, string AnnotationGreen, string AnnotationRose, string AnnotationViolet);

public static class ReaderTheme
{
    public sealed record ThemeOption(ReaderThemeKind Kind, string Id, string Name);

    public static IReadOnlyList<ThemeOption> Options { get; } =
    [
        new(ReaderThemeKind.Classic, "classic", "经典"),
        new(ReaderThemeKind.Coffee, "coffee", "咖色暖读"),
        new(ReaderThemeKind.Celadon, "celadon", "青瓷古色"),
        new(ReaderThemeKind.SeaSalt, "seaSalt", "海盐蓝"),
        new(ReaderThemeKind.MistPurple, "mistPurple", "烟雨紫"),
        new(ReaderThemeKind.InkBlue, "inkBlue", "墨蓝深色"),
        new(ReaderThemeKind.Paper, "paper", "纸白极简"),
    ];

    private static readonly IReadOnlyDictionary<(ReaderThemeKind Kind, bool Dark), ThemePalette> Palettes =
        new Dictionary<(ReaderThemeKind Kind, bool Dark), ThemePalette>
        {
            [(ReaderThemeKind.Classic, false)] = new(ReaderThemeKind.Classic, false, "classic", "经典", "#F6F4EF", "#EFEAE2", "#E6F0FA", "#F8FAFC", "#F8FAFC", "#EFEAE2", "#262A2F", "#6B6A66", "#D8D1C5", "#2F6FDB", "#175BB5", "#D7E5FA", "#F3EDE4", "#EFEAE2", "#EFEAE2", "#175BB5", "#A64A0A", "#087563", "#5C6D59", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.Classic, true)] = new(ReaderThemeKind.Classic, true, "classic", "经典", "#2B2D31", "#34363B", "#33353A", "#3C3C3C", "#3C3C3C", "#34363B", "#E8E2D8", "#BEB8AE", "#4B4D52", "#4F86F7", "#8DC5FF", "#355A91", "#3F4146", "#34363B", "#34363B", "#8DC5FF", "#FFD39A", "#82DFC9", "#C3C9BF", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.Coffee, false)] = new(ReaderThemeKind.Coffee, false, "coffee", "咖色暖读", "#EDE3D1", "#E5D6C0", "#E7EEF0", "#FFF8E9", "#FFF8E9", "#E5D6C0", "#3C3026", "#6A5C4D", "#CDB99C", "#A75832", "#A75832", "#E8D2B6", "#F1E4D1", "#E5D6C0", "#E5D6C0", "#A75832", "#A64A0A", "#087563", "#5C6D59", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A86524", "#4A7EA5", "#4E8860", "#B65C67", "#7860A5"),
            [(ReaderThemeKind.Coffee, true)] = new(ReaderThemeKind.Coffee, true, "coffee", "咖色暖读", "#1A1310", "#241A15", "#2A1F18", "#1E1612", "#1E1612", "#241A15", "#EFDFD2", "#A58F7E", "#3A2B23", "#E17A84", "#F0A0AA", "#4A2D31", "#2F231B", "#241A15", "#241A15", "#85B9EF", "#9FCB9B", "#D9A05B", "#8C7667", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.Celadon, false)] = new(ReaderThemeKind.Celadon, false, "celadon", "青瓷古色", "#EDF1E9", "#F6F8F4", "#F8F9F6", "#FBFCFB", "#FBFCFB", "#F6F8F4", "#2E3427", "#647267", "#DDE3D8", "#719847", "#5C7B3D", "#DFE8D7", "#EAECE8", "#F6F8F4", "#F6F8F4", "#3E7C86", "#5B8C43", "#A96A1E", "#8A968B", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.Celadon, true)] = new(ReaderThemeKind.Celadon, true, "celadon", "青瓷古色", "#101612", "#18201B", "#171E19", "#141A16", "#141A16", "#18201B", "#E4EEE5", "#94A799", "#2B3A31", "#8FBF6B", "#8FBF6B", "#31452F", "#242C27", "#18201B", "#18201B", "#85B9EF", "#9FCB9B", "#D9B26A", "#8C9E92", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.SeaSalt, false)] = new(ReaderThemeKind.SeaSalt, false, "seaSalt", "海盐蓝", "#EAF4F7", "#F5FAFB", "#F9FCFC", "#FFFFFF", "#FFFFFF", "#F5FAFB", "#1B2B33", "#62757E", "#D5E4E8", "#1477A8", "#1477A8", "#CDEAF7", "#E8EEEF", "#F5FAFB", "#F5FAFB", "#1660AB", "#2F7D64", "#A96A1E", "#7C929B", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.SeaSalt, true)] = new(ReaderThemeKind.SeaSalt, true, "seaSalt", "海盐蓝", "#0B1419", "#121D24", "#111B22", "#0F181E", "#0F181E", "#121D24", "#E3EEF4", "#8FA7B2", "#23343D", "#4FB3E8", "#4FB3E8", "#1E3E52", "#1F2A30", "#121D24", "#121D24", "#85B9EF", "#9FCB9B", "#D9B26A", "#8198A4", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.MistPurple, false)] = new(ReaderThemeKind.MistPurple, false, "mistPurple", "烟雨紫", "#EFF0F5", "#F7F7FA", "#F9F9FB", "#FCFCFE", "#FCFCFE", "#F7F7FA", "#2B2A35", "#706F86", "#DEDEE6", "#686F8F", "#686F8F", "#E4E2F2", "#EBEBEE", "#F7F7FA", "#F7F7FA", "#5B6FA8", "#5E7F6A", "#A96A1E", "#8B8AA0", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.MistPurple, true)] = new(ReaderThemeKind.MistPurple, true, "mistPurple", "烟雨紫", "#111118", "#191923", "#181821", "#15151E", "#15151E", "#191923", "#E8E7F0", "#9C9BB2", "#2D2D3D", "#9AA2D6", "#9AA2D6", "#35354F", "#25252F", "#191923", "#191923", "#9AB3FF", "#9FCB9B", "#D9B26A", "#8D8CA3", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.InkBlue, false)] = new(ReaderThemeKind.InkBlue, false, "inkBlue", "墨蓝深色", "#E9ECF1", "#F4F5F8", "#F6F7F9", "#FBFBFC", "#FBFBFC", "#F4F5F8", "#1E3B7A", "#626E87", "#D8DEE8", "#CA462F", "#CA462F", "#F1D7D3", "#E7EAF0", "#F4F5F8", "#F4F5F8", "#2A5FA8", "#5E7F6A", "#A96A1E", "#8A93A6", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.InkBlue, true)] = new(ReaderThemeKind.InkBlue, true, "inkBlue", "墨蓝深色", "#13151B", "#1C1F26", "#181A20", "#101114", "#101114", "#1C1F26", "#ECE9E9", "#9AA0AD", "#2B2F3A", "#CA462F", "#D2624F", "#642920", "#282B32", "#1C1F26", "#1C1F26", "#85B9EF", "#9FCB9B", "#D9B26A", "#8D93A0", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
            [(ReaderThemeKind.Paper, false)] = new(ReaderThemeKind.Paper, false, "paper", "纸白极简", "#F3F4F6", "#FFFFFF", "#FFFFFF", "#FFFFFF", "#FFFFFF", "#FFFFFF", "#1F2937", "#6B7280", "#E5E7EB", "#6D5BD0", "#6D5BD0", "#EDE9FE", "#F2F2F3", "#FFFFFF", "#FFFFFF", "#6D5BD0", "#0F9F8F", "#B45309", "#9CA3AF", "#19764E", "#A95A00", "#80F2C14D", "#D5E1A128", "#A9661F", "#3974B4", "#2E805D", "#B55461", "#7359A9"),
            [(ReaderThemeKind.Paper, true)] = new(ReaderThemeKind.Paper, true, "paper", "纸白极简", "#111318", "#171A21", "#161920", "#14171D", "#14171D", "#171A21", "#E7EAF0", "#9AA1AD", "#2A2F38", "#9B8BFF", "#9B8BFF", "#322B5A", "#23262D", "#171A21", "#171A21", "#B3A6FF", "#4FD1C5", "#E3A15A", "#8A919C", "#7BDEB3", "#FFC078", "#80F2C14D", "#D5E1A128", "#B8792E", "#4F8CC9", "#4C9B73", "#C56B78", "#8870C2"),
        };

    public static ThemePalette Get(ReaderThemeKind kind, bool dark) => Palettes[(kind, dark)];

    public static ThemePalette Apply(ResourceDictionary resources, ReaderThemeKind kind, bool dark)
    {
        ArgumentNullException.ThrowIfNull(resources);
        var palette = Palettes[(kind, dark)];
        var values = new Dictionary<string, string>
        {
            ["WindowBrush"] = palette.Window,
            ["PanelBrush"] = palette.Panel,
            ["MainBrush"] = palette.Main,
            ["EditorBrush"] = palette.Editor,
            ["ReadingBrush"] = palette.Reading,
            ["ReadingPanelBrush"] = palette.ReadingPanel,
            ["TextBrush"] = palette.Text,
            ["MutedBrush"] = palette.Muted,
            ["BorderBrush"] = palette.Border,
            ["AccentBrush"] = palette.Accent,
            ["AccentTextBrush"] = palette.AccentText,
            ["SelectionBrush"] = palette.Selection,
            ["HoverBrush"] = palette.Hover,
            ["SyntaxKeyBrush"] = palette.Key,
            ["SyntaxStringBrush"] = palette.StringColor,
            ["SyntaxValueBrush"] = palette.Number,
            ["SyntaxCommentBrush"] = palette.Comment,
            ["SavedBrush"] = palette.Saved,
            ["UnsavedBrush"] = palette.Unsaved,
            ["SearchHighlightBrush"] = palette.SearchHighlight,
            ["SearchHighlightBorderBrush"] = palette.SearchHighlightBorder,
            ["AnnotationAmberBrush"] = palette.AnnotationAmber,
            ["AnnotationBlueBrush"] = palette.AnnotationBlue,
            ["AnnotationGreenBrush"] = palette.AnnotationGreen,
            ["AnnotationRoseBrush"] = palette.AnnotationRose,
            ["AnnotationVioletBrush"] = palette.AnnotationViolet,
        };
        foreach (var (key, value) in values)
            resources[key] = new SolidColorBrush((Color)ColorConverter.ConvertFromString(value));
        var accentBrush = (Brush)resources["AccentBrush"];
        resources["AccentForegroundBrush"] = AccentForeground(accentBrush);
        resources["AccentHoverBrush"] = AccentHover(accentBrush);
        resources[SystemColors.MenuBrushKey] = resources["PanelBrush"];
        resources[SystemColors.MenuTextBrushKey] = resources["TextBrush"];
        resources[SystemColors.WindowBrushKey] = resources["PanelBrush"];
        resources[SystemColors.WindowTextBrushKey] = resources["TextBrush"];
        return palette;
    }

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

    public static ReaderThemeKind Parse(string? value, bool darkFallback = true) =>
        value?.Trim().ToLowerInvariant() switch
        {
            "coffee" or "咖色暖读" or "warmpaper" or "warm-paper" or "暖纸" => ReaderThemeKind.Coffee,
            "celadon" or "青瓷古色" => ReaderThemeKind.Celadon,
            "seasalt" or "海盐蓝" => ReaderThemeKind.SeaSalt,
            "mistpurple" or "烟雨紫" => ReaderThemeKind.MistPurple,
            "inkblue" or "墨蓝深色" => ReaderThemeKind.InkBlue,
            "paper" or "纸白极简" => ReaderThemeKind.Paper,
            _ => ReaderThemeKind.Classic
        };

    public static string NormalizeName(string? value, bool darkFallback = true)
    {
        var kind = Parse(value, darkFallback);
        return Options.First(item => item.Kind == kind).Id;
    }
}
