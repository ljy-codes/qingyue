using System.Text.RegularExpressions;
using Qingyue.Core;

namespace Qingyue.Windows;

/// <summary>A foreground-only UTF-16 range within the original editor line.</summary>
public readonly record struct MarkdownColorToken(int Start, int Length, string ResourceKey);

public static class MarkdownSyntax
{
    // Kept compatible with ReadingModel's lightweight inline grammar. No backtracking,
    // document parsing, font changes, or editor mutations on the keystroke path.
    internal static readonly Regex InlinePattern = Pattern(
        @"\\[\\`*{}\[\]()#+\-.!_<>|~]|!\[([^\]\r\n]*)\]\([^)\r\n]*\)|\[([^\]\r\n]*)\]\([^)\r\n]*\)|`([^`\r\n]+)`|\*\*([^*\r\n]+)\*\*|__([^_\r\n]+)__|\*([^*\r\n]+)\*|_([^_\r\n]+)_|~~([^~\r\n]+)~~|<((?:https?://|mailto:)[^<>\s]+)>|\[([^\]\r\n]*)\]\[([^\]\r\n]*)\]|" + MarkdownEditing.ColorPattern + @"|(?<br>(?i:<br[ \t]*/?>))");
    internal static readonly Regex HeadingPattern = Pattern(@"^ {0,3}(#{1,6})(?:[ \t]+|$)(.*)$");
    internal static readonly Regex ListPattern = Pattern(@"^[ \t]*(?:[-+*]|[0-9]{1,9}[.)])[ \t]+");
    internal static readonly Regex QuotePattern = Pattern(@"^ {0,3}(?:>[ \t]?)+");
    private static readonly Regex FencePattern = Pattern(@"^ {0,3}(`{3,}|~{3,}).*$");

    private static Regex Pattern(string pattern) =>
        new(pattern, RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);

    /// <summary>
    /// Returns sorted, non-overlapping color ranges, including Markdown delimiters.
    /// This is stateless: fence markers are colored; fenced body state belongs to the caller.
    /// Use ResourceKey with FormattedText.SetForegroundBrush only, keeping TextBox metrics.
    /// </summary>
    public static IEnumerable<MarkdownColorToken> Tokens(string line)
    {
        ArgumentNullException.ThrowIfNull(line);
        if (line.Length == 0) yield break;
        if (FencePattern.IsMatch(line))
        {
            yield return new(0, line.Length, "SyntaxStringBrush");
            yield break;
        }

        string? baseKey = null;
        int baseEnd = 0, contentStart = 0;
        var heading = HeadingPattern.Match(line);
        if (heading.Success)
        {
            baseKey = "AccentTextBrush";
            baseEnd = line.Length;
            contentStart = heading.Groups[2].Index;
        }
        else
        {
            var marker = QuotePattern.Match(line);
            if (!marker.Success) marker = ListPattern.Match(line);
            if (marker.Success)
            {
                baseKey = "SyntaxKeyBrush";
                baseEnd = contentStart = marker.Length;
            }
        }

        int cursor = 0;
        foreach (Match match in InlinePattern.Matches(line, contentStart))
        {
            if (MarkdownCodeSpan.Protects(line, match.Index, match.Length)) continue;
            if (match.Value[0] == '\\' || IsIntrawordUnderscore(line, match)) continue;
            if (baseKey is not null && cursor < Math.Min(match.Index, baseEnd))
                yield return new(cursor, Math.Min(match.Index, baseEnd) - cursor, baseKey);
            string key = match.Groups["ink"].Success ? match.Groups["ink"].Value :
                match.Value[0] == '`' ? "SyntaxStringBrush" :
                match.Value[0] == '[' || match.Value.StartsWith("![", StringComparison.Ordinal) ? "SyntaxKeyBrush" : "SyntaxValueBrush";
            yield return new(match.Index, match.Length, key);
            cursor = match.Index + match.Length;
        }
        if (baseKey is not null && cursor < baseEnd)
            yield return new(cursor, baseEnd - cursor, baseKey);
    }

    internal static bool IsIntrawordUnderscore(string text, Match match) =>
        match.Value[0] == '_' &&
        ((match.Index > 0 && char.IsLetterOrDigit(text[match.Index - 1])) ||
         (match.Index + match.Length < text.Length && char.IsLetterOrDigit(text[match.Index + match.Length])));
}

public enum JsonTokenColor { Key, String, Value, Comment }
public readonly record struct JsonColorToken(int Start, int Length, JsonTokenColor Kind);

public static class JsonSyntax
{
    // Tolerant lexer: incomplete JSON remains editable and never invokes a parser on a keystroke.
    public static IEnumerable<JsonColorToken> Tokens(string text)
    {
        for (int i = 0; i < text.Length;)
        {
            int start = i;
            if (text[i] == '"')
            {
                i++;
                while (i < text.Length)
                {
                    char character = text[i++];
                    if (character == '\\' && i < text.Length) i++;
                    else if (character == '"') break;
                }
                int following = SkipTrivia(text, i);
                yield return new(start, i - start, following < text.Length && text[following] == ':'
                    ? JsonTokenColor.Key : JsonTokenColor.String);
            }
            else if (text[i] == '/' && i + 1 < text.Length && text[i + 1] == '/')
            {
                i += 2;
                while (i < text.Length && text[i] is not '\r' and not '\n') i++;
                yield return new(start, i - start, JsonTokenColor.Comment);
            }
            else if (text[i] == '/' && i + 1 < text.Length && text[i + 1] == '*')
            {
                i += 2;
                while (i < text.Length && !(text[i] == '*' && i + 1 < text.Length && text[i + 1] == '/')) i++;
                i = Math.Min(text.Length, i + 2);
                yield return new(start, i - start, JsonTokenColor.Comment);
            }
            else if (char.IsAsciiDigit(text[i]) || text[i] == '-' || char.IsAsciiLetter(text[i]))
            {
                i++;
                while (i < text.Length && (char.IsAsciiLetterOrDigit(text[i]) || text[i] is '.' or '-' or '+')) i++;
                yield return new(start, i - start, JsonTokenColor.Value);
            }
            else i++;
        }
    }

    private static int SkipTrivia(string text, int i)
    {
        while (i < text.Length)
        {
            if (char.IsWhiteSpace(text[i])) { i++; continue; }
            if (text[i] != '/' || i + 1 == text.Length) break;
            if (text[i + 1] == '/')
            {
                i += 2;
                while (i < text.Length && text[i] is not '\r' and not '\n') i++;
            }
            else if (text[i + 1] == '*')
            {
                i += 2;
                while (i < text.Length && !(text[i] == '*' && i + 1 < text.Length && text[i + 1] == '/')) i++;
                i = Math.Min(text.Length, i + 2);
            }
            else break;
        }
        return i;
    }
}

/// <summary>A foreground range measured in UTF-16 code units, never normalized source text.</summary>
public readonly record struct SyntaxColorToken(int Start, int Length, string ResourceKey, bool Bold = false);

public static class CodeSyntax
{
    private static HashSet<string> Words(string list) => new(list.Split(' '), StringComparer.OrdinalIgnoreCase);
    private static readonly HashSet<string> General = Words("async await break case catch class const continue default defer do else enum export extends false final finally fn for from func function go guard if impl implements import in interface let loop match mod mut namespace new nil null override package private protected pub public readonly return select self static struct super switch this throw throws trait true try type typealias typeof undefined use using var void where while yield int string bool double char float long");
    private static readonly HashSet<string> Python = Words("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return self try while with yield");
    private static readonly HashSet<string> Shell = Words("case do done elif else esac export fi for function if in local readonly return select set then until while foreach param");
    private static readonly HashSet<string> Sql = Words("add all alter and as asc between by case constraint count create cross database default delete desc distinct drop else end exists false foreign from full group having if in index inner insert into is join key left like limit not null offset on or order outer primary references returning right select set sum table then true union unique update values view when where with");

    public static TextKind Language(string? language)
    {
        string name = (language ?? "").Trim().Split(' ', '\t')[0].ToLowerInvariant();
        return name switch
        {
            "c#" => TextKind.CSharp, "bash" or "zsh" => TextKind.Shell,
            "yml" => TextKind.Yaml, "ps1" => TextKind.PowerShell,
            _ => LanguageCatalog.All.FirstOrDefault(d => d.Extensions.Contains("." + name) ||
                d.Kind.ToString().Equals(name, StringComparison.OrdinalIgnoreCase))?.Kind ?? TextKind.Plain
        };
    }

    public static IEnumerable<SyntaxColorToken> Tokens(string text, TextKind kind)
    {
        if (kind is TextKind.Json or TextKind.Jsonc)
        {
            foreach (var t in JsonSyntax.Tokens(text))
                yield return new(t.Start, t.Length, t.Kind switch
                {
                    JsonTokenColor.Key => "SyntaxKeyBrush", JsonTokenColor.String => "SyntaxStringBrush",
                    JsonTokenColor.Value => "SyntaxValueBrush", _ => "SyntaxCommentBrush"
                });
            yield break;
        }
        if (kind is TextKind.Plain or TextKind.Markdown) yield break;
        bool markup = kind is TextKind.Xml or TextKind.Html;
        bool hash = kind is TextKind.Python or TextKind.Shell or TextKind.PowerShell or TextKind.Toml or TextKind.Yaml or TextKind.Ini;
        bool slash = kind is TextKind.JavaScript or TextKind.TypeScript or TextKind.CSharp or TextKind.Java or TextKind.Go or TextKind.Rust;
        bool config = kind is TextKind.Toml or TextKind.Ini or TextKind.Yaml or TextKind.Css;
        var keywords = kind switch { TextKind.Python => Python, TextKind.Sql => Sql,
            TextKind.Shell or TextKind.PowerShell => Shell, _ => General };
        for (int i = 0; i < text.Length;)
        {
            int start = i;
            char c = text[i++], next = i < text.Length ? text[i] : '\0';
            string color;
            if (hash && c == '#' || slash && c == '/' && next == '/' ||
                kind == TextKind.Sql && c == '-' && next == '-' || kind == TextKind.Ini && c == ';')
            {
                while (i < text.Length && text[i] is not '\r' and not '\n') i++;
                color = "SyntaxCommentBrush";
            }
            else if (markup && c == '<' && text.AsSpan(i).StartsWith("!--") ||
                (slash || kind is TextKind.Css or TextKind.Sql) && c == '/' && next == '*')
            {
                string end = markup ? "-->" : "*/";
                int close = text.IndexOf(end, i + (markup ? 3 : 1), StringComparison.Ordinal);
                i = close < 0 ? text.Length : close + end.Length;
                color = "SyntaxCommentBrush";
            }
            else if (c is '"' or '\'' or '\u0060')
            {
                while (i < text.Length && text[i] is not '\n' and not '\r')
                {
                    char current = text[i++];
                    if (current == c) break;
                    if (current == '\\' && i < text.Length) i++;
                }
                color = "SyntaxStringBrush";
            }
            else if (char.IsAsciiDigit(c))
            {
                while (i < text.Length && (char.IsAsciiDigit(text[i]) || text[i] is '.' or '_')) i++;
                color = "SyntaxValueBrush";
            }
            else if (char.IsLetter(c) || c == '_' || c == '$')
            {
                while (i < text.Length && (char.IsLetterOrDigit(text[i]) || text[i] == '_' || config && text[i] == '-')) i++;
                int after = i;
                while (after < text.Length && text[after] is ' ' or '\t') after++;
                if (markup && start > 0 && text[start - 1] is '<' or '/' ||
                    (config || markup) && after < text.Length && text[after] is ':' or '=' ||
                    keywords.Contains(text[start..i]) || c == '$') color = "SyntaxKeyBrush";
                else continue;
            }
            else if (kind == TextKind.Csv && c is ',' or '\t') color = "SyntaxKeyBrush";
            else continue;
            yield return new(start, i - start, color);
        }
    }
}
