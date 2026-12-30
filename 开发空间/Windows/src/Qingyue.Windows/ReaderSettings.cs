using System.IO;
using System.Text.Json;
using Qingyue.Core;

namespace Qingyue.Windows;

public sealed class ReaderSettings
{
    public bool AutoHeadings { get; set; } = true;
    public bool ShowCaret { get; set; } = true;
    public List<WebEngine> Engines { get; set; } = WebEngine.Defaults();
    public string DefaultEngine { get; set; } = "谷歌";
    public bool Dark { get; set; } = true;
    public bool FollowSystemAppearance { get; set; }
    public string Theme { get; set; } = "classic";
    public bool Wrap { get; set; } = true;
    public bool LineNumbers { get; set; } = true;
    public bool Sidebar { get; set; } = true;
    public bool NavigationVisible { get; set; } = true;
    public double SidebarWidth { get; set; } = 218;
    public bool RecoveryEnabled { get; set; } = true;
    public bool RestoreSession { get; set; } = true;
    public double FontSize { get; set; } = 15;
    public double ReadingWidth { get; set; } = 680;
    public int WritingWidth { get; set; } = 720;
    public int WritingFont { get; set; }
    public bool HighlightLine { get; set; } = true;
    public bool DimParagraphs { get; set; } = true;
    public bool Typewriter { get; set; }
    public int WritingGoal { get; set; } = 2000;
    public DateOnly WritingDay { get; set; }
    public long TodayWords { get; set; }
    public string FontFamily { get; set; } = ReadingFontCatalog.Fallback;
    public double LineHeight { get; set; } = 1.75;
    public double ParagraphSpacing { get; set; } = 13;
    public string IconTheme { get; set; } = AppIconTheme.Default.ToString();
    public string ReadingRhythm { get; set; } = "quiet";
    public bool OutlineWritingMode { get; set; }
    public bool FormattingOutline { get; set; } = true;
    public bool FormattingHeadingGap { get; set; } = true;
    public bool FormattingRenumber { get; set; }
    public bool FormattingContinueNumbers { get; set; } = true;
    public bool FormattingTrimTrailingWhitespace { get; set; } = true;
    public bool FormattingCollapseBlankLines { get; set; } = true;
    public bool FormattingExpandLeadingTabs { get; set; } = true;
    public bool FormattingIndentParagraphs { get; set; }
    public bool FormattingJoinWrappedLines { get; set; }
    public double Width { get; set; } = 1180;
    public double Height { get; set; } = 760;
    public DateTimeOffset? LastUpdateCheckUtc { get; set; }
    public List<string> Recent { get; set; } = [];
    public List<string> ExcludedDraftPaths { get; set; } = [];
    public string? WorkspaceRoot { get; set; }
    public List<string> FavoriteDirectories { get; set; } = [];

    public static ReaderSettings Load(string root)
    {
        var path = Path.Combine(root, "Settings.json");
        if (!System.IO.File.Exists(path)) return new();
        try
        {
            if (new FileInfo(path).Length > 1024 * 1024) return new();
            string json = System.IO.File.ReadAllText(path);
            var value = JsonSerializer.Deserialize<ReaderSettings>(json) ?? new();
            WebEngine.Normalize(value);
            using var document = JsonDocument.Parse(json);
            if (!document.RootElement.TryGetProperty(nameof(Theme), out _))
                value.Theme = value.Dark ? "Dark" : "Light";
            value.Theme = ReaderTheme.NormalizeName(value.Theme, value.Dark);
            value.FontSize = double.IsFinite(value.FontSize) ? Math.Clamp(value.FontSize, 10, 30) : 15;
            value.ReadingWidth = double.IsFinite(value.ReadingWidth) ? Math.Clamp(value.ReadingWidth, 400, 5000) : 680;
            if (value.WritingWidth is not (0 or 600 or 720 or 860)) value.WritingWidth = 720;
            value.WritingFont = Math.Clamp(value.WritingFont, 0, 3);
            value.WritingGoal = Math.Clamp(value.WritingGoal, 1, 10000000);
            value.FontFamily = ReadingFontCatalog.Normalize(value.FontFamily);
            value.LineHeight = double.IsFinite(value.LineHeight) ? Math.Clamp(value.LineHeight, 1.1, 3.2) : 1.75;
            value.ParagraphSpacing = double.IsFinite(value.ParagraphSpacing)
                ? Math.Clamp(value.ParagraphSpacing, 0, 48) : 13;
            value.IconTheme = AppIconTheme.NormalizeName(value.IconTheme);
            value.ReadingRhythm = value.ReadingRhythm?.Trim().ToLowerInvariant() switch
            {
                "weave" => "weave",
                "paper" => "paper",
                _ => "quiet"
            };
            value.SidebarWidth = double.IsFinite(value.SidebarWidth) ? Math.Clamp(value.SidebarWidth, 160, 360) : 218;
            value.Width = double.IsFinite(value.Width) ? Math.Clamp(value.Width, 720, 3200) : 1180;
            value.Height = double.IsFinite(value.Height) ? Math.Clamp(value.Height, 480, 2160) : 760;
            value.Recent = (value.Recent ?? []).Where(Path.IsPathFullyQualified).Distinct(StringComparer.OrdinalIgnoreCase).Take(30).ToList();
            value.ExcludedDraftPaths ??= [];
            value.WorkspaceRoot = string.IsNullOrWhiteSpace(value.WorkspaceRoot) ? null : Path.GetFullPath(value.WorkspaceRoot);
            value.FavoriteDirectories = (value.FavoriteDirectories ?? [])
                .Where(Path.IsPathFullyQualified).Distinct(StringComparer.OrdinalIgnoreCase).Take(100).ToList();
            return value;
        }
        catch (Exception ex) when (ex is IOException or JsonException or UnauthorizedAccessException) { return new(); }
    }

    public ReadingPresentation ToPresentation() =>
        new ReadingPresentation(ReadingFontCatalog.Normalize(FontFamily), FontSize, LineHeight, ParagraphSpacing).Normalize();

    public TextFormattingOptions ToFormattingOptions() => new()
    {
        Outline = FormattingOutline,
        HeadingGap = FormattingHeadingGap,
        Renumber = FormattingRenumber,
        ContinueNumbers = FormattingContinueNumbers,
        TrimTrailingWhitespace = FormattingTrimTrailingWhitespace,
        CollapseBlankLines = FormattingCollapseBlankLines,
        ExpandLeadingTabs = FormattingExpandLeadingTabs,
        IndentParagraphs = FormattingIndentParagraphs,
        JoinWrappedLines = FormattingJoinWrappedLines
    };

    public void Save(string root)
    {
        Directory.CreateDirectory(root);
        string destination = Path.Combine(root, "Settings.json");
        string temporary = Path.Combine(root, "Settings." + Guid.NewGuid() + ".tmp");
        try
        {
            IconTheme = AppIconTheme.NormalizeName(IconTheme);
            System.IO.File.WriteAllText(temporary, JsonSerializer.Serialize(this));
            if (System.IO.File.Exists(destination))
            {
                System.IO.File.Copy(destination, destination + ".bak", overwrite: true);
                System.IO.File.Move(temporary, destination, overwrite: true);
            }
            else System.IO.File.Move(temporary, destination);
        }
        finally { if (System.IO.File.Exists(temporary)) System.IO.File.Delete(temporary); }
    }
}
