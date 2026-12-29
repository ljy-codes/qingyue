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
    internal static bool SystemDark(bool fallback)
    {
        try
        {
            return Microsoft.Win32.Registry.GetValue(
                @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme", null) is int light ? light == 0 : fallback;
        }
        catch (Exception ex) when (ex is System.IO.IOException or UnauthorizedAccessException or System.Security.SecurityException)
        { return fallback; }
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
                ? Palette(kind, true, "#202125", "#27292D", "#2E2E2E", "#E2DBCF", "#B0AA9E", "#3A3C41", "#3F6DF4", "#28467E", "#26282C", "#37393D", "#FFD39A", "#82DFC9", "#8DC5FF", "#C3C9BF", "#8DC5FF", "#11141A", "#FFC078", "#7BDEB3", "#383B40")
                : Palette(kind, false, "#F6F4EF", "#EFEAE2", "#F8FAFC", "#262A2F", "#6B6A66", "#D8D1C5", "#2F6FDB", "#D7E5FA", "#E6F0FA", "#F3EDE4", "#A64A0A", "#087563", "#175BB5", "#5C6D59", "#175BB5", "#FFFFFF", "#A95A00", "#19764E", "#F2F3EF");
        var migrated = kind switch
        {
            ReaderThemeKind.WarmPaper or ReaderThemeKind.MistPurple => ReaderThemeKind.Coffee,
            ReaderThemeKind.SeaSalt or ReaderThemeKind.InkBlue => ReaderThemeKind.Paper,
            _ => kind
        };
        return (migrated, dark) switch
        {
            (ReaderThemeKind.Coffee, true) => Palette(kind, true, "#22201E", "#2A2724", "#2F2C28", "#E6DFD3", "#A49B8F", "#443F39", "#D68C60", "#524438", "#292623", "#36322E", "#A9C88E", "#E4AF78", "#9BC0E3", "#A09689", "#E4A884", "#1F1C19", "#E4AF78", "#8EC8A6", "#2D2A27"),
            (ReaderThemeKind.Coffee, false) => Palette(kind, false, "#F2EDE3", "#E4DECD", "#F9F5ED", "#221F1B", "#534C43", "#C8C0AF", "#A3522D", "#EAE0CE", "#EDE6DA", "#E2DACB", "#3E6B47", "#8F4E1F", "#385E8A", "#766D63", "#964926", "#FFFFFF", "#8F4E1F", "#2E6A4F", "#EFE9DE"),
            (ReaderThemeKind.Celadon, true) => Palette(kind, true, "#1E2320", "#252C28", "#2B332E", "#DDE5DF", "#98A89D", "#3D4841", "#76B597", "#394E43", "#242B27", "#313B35", "#9FD0A2", "#DFB882", "#96BCE0", "#94A599", "#8DC6AA", "#1A201D", "#DFB882", "#84C4A4", "#28302B"),
            (ReaderThemeKind.Celadon, false) => Palette(kind, false, "#ECF1EC", "#E4EBE4", "#F5F8F4", "#243028", "#57675C", "#C8D3C8", "#2E6D53", "#D8E7DC", "#E7EEE7", "#DAE4DA", "#356B45", "#8D5624", "#345E85", "#637468", "#286149", "#FFFFFF", "#8D5624", "#2E6D53", "#EAF0EA"),
            (ReaderThemeKind.Paper, true) => Palette(kind, true, "#151617", "#1A1B1D", "#1C1E20", "#E0E2E6", "#828792", "#36393E", "#7BA4D9", "#263347", "#212326", "#2E3136", "#9AC79E", "#E0B680", "#8CB3E4", "#90959E", "#8CB3E4", "#181A1D", "#E0B680", "#83C2A3", "#242629"),
            (ReaderThemeKind.Paper, false) => Palette(kind, false, "#F4F4F5", "#ECECEE", "#FFFFFF", "#222428", "#61656D", "#D1D1D5", "#2E5C9A", "#E3ECF7", "#EFEFF1", "#E4E4E7", "#2E6E52", "#9A521E", "#2E5C9A", "#6B7078", "#28528A", "#FFFFFF", "#9A521E", "#266B4F", "#F0F0F2"),
            _ => Build(ReaderThemeKind.Classic, dark)
        };
    }

    public static IReadOnlyList<ThemeOption> Options { get; } =
    [ new("classic", ReaderThemeKind.Classic, "经典", "中性深灰"),
      new("coffee", ReaderThemeKind.Coffee, "暖纸书页", "温润米纸 · 低蓝光"),
      new("celadon", ReaderThemeKind.Celadon, "竹影柔绿", "微绿纸面 · 舒缓护眼"),
      new("paper", ReaderThemeKind.Paper, "素墨极简", "纯净纸白 · 印刷质感") ];

    public static IReadOnlyList<string> Swatches(ReaderThemeKind theme, bool dark)
    {
        var palette = Build(theme, dark);
        if (theme is ReaderThemeKind.Classic or ReaderThemeKind.Dark or ReaderThemeKind.Light && dark)
            return ["#202125", "#27292D", "#2E2E2E", "#3F6DF4", "#E2DBCF"];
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
        resources["ReaderIsDark"] = dark;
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
        for (int depth = 1; depth <= 6; depth++)
        {
            var stripes = new DrawingGroup();
            for (int i = 0; i < depth; i++)
                stripes.Children.Add(new GeometryDrawing((Brush)resources["AccentTextBrush"], null,
                    new RectangleGeometry(new System.Windows.Rect(i * 16, 0, 2, 1))));
            resources[$"QuoteStripe{depth}"] = new DrawingBrush(stripes) { Opacity = .4 };
        }
        resources["AccentForegroundBrush"] = AccentForeground(accentBrush);
        resources["CodeSurfaceBrush"] = new SolidColorBrush((Color)ColorConverter.ConvertFromString(
            palette.Dark && palette.Theme == ReaderThemeKind.Paper ? "#28292D" : palette.Panel2));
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
        "coffee" or "暖纸书页" or "燕麦暖纸" or "咖色暖读" or "warmpaper" or "warm-paper" or "暖纸" => ReaderThemeKind.Coffee,
        "celadon" or "竹影柔绿" or "松烟青瓷" or "青瓷古色" => ReaderThemeKind.Celadon,
        "seasalt" or "sea-salt" or "雾港海盐" or "海盐蓝" => ReaderThemeKind.Paper,
        "mistpurple" or "mist-purple" or "暮藤烟紫" or "烟雨紫" => ReaderThemeKind.Coffee,
        "inkblue" or "ink-blue" or "深海微光" or "墨蓝深色" => ReaderThemeKind.Paper,
        "paper" or "素墨极简" or "月白极简" or "纸白极简" => ReaderThemeKind.Paper,
        _ => ReaderThemeKind.Classic
    };

    public static string NormalizeName(string? value, bool darkFallback = true)
    {
        var kind = Parse(value, darkFallback);
        return Options.First(item => item.Kind == kind).Id;
    }
}
