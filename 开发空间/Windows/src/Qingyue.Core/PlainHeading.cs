using System.Text.RegularExpressions;

namespace Qingyue.Core;

/// <summary>Source-preserving TXT formatting controls shared by the Windows UI and tests.</summary>
public sealed record TextFormattingOptions
{
    public bool Outline { get; init; } = true;
    public int OutlineWidth { get; init; } = 2;
    public bool HeadingGap { get; init; } = true;
    public bool Renumber { get; init; }
    public bool ContinueNumbers { get; init; } = true;
    public bool TrimTrailingWhitespace { get; init; } = true;
    public bool CollapseBlankLines { get; init; } = true;
    public bool ExpandLeadingTabs { get; init; } = true;
    public bool IndentParagraphs { get; init; }
    public bool JoinWrappedLines { get; init; }
}

public sealed record PlainHeading(IReadOnlyList<int> Parts, string Title)
{
    private static readonly Regex Pattern = new(
        @"^([1-9][0-9]{0,2}(?:\.[1-9][0-9]{0,2}){0,5})(?:[ \t　]+(.+))?$",
        RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);
    public int Level => Parts.Count;
    public string Number => string.Join(".", Parts);
    public string Format(int width, IReadOnlyList<int>? numbers = null) =>
        new string(' ', Math.Max(0, Level - 1) * Math.Max(0, width)) +
        string.Join(".", numbers ?? Parts) + (Title.Length == 0 ? string.Empty : "  " + Title);

    public static PlainHeading? Parse(string line)
    {
        string body = line.Trim();
        if (body.Length > 160 || body.Contains('|')) return null;
        var match = Pattern.Match(body);
        if (!match.Success) return null;
        var parts = match.Groups[1].Value.Split('.').Select(int.Parse).ToArray();
        string title = match.Groups[2].Success ? match.Groups[2].Value : string.Empty;
        return new(parts, title);
    }

    public static IReadOnlyDictionary<int, PlainHeading> Scan(IReadOnlyList<string> lines,
        char initialFence = '\0', bool explicitTitles = false, PlainHeading? preceding = null)
    {
        var result = new Dictionary<int, PlainHeading>();
        var parents = new Dictionary<string, int>(StringComparer.Ordinal);
        (int Index, PlainHeading Heading)? previous = null;
        string? fence = initialFence == '\0' ? null : new string(initialFence, 3);
        for (int i = 0; i < lines.Count; i++)
        {
            string body = lines[i].Trim();
            if (body.StartsWith("```", StringComparison.Ordinal) || body.StartsWith("~~~", StringComparison.Ordinal))
            {
                string marker = body[..3];
                fence = fence is null ? marker : fence == marker ? null : fence;
                continue;
            }
            var heading = Parse(body);
            if (fence is not null || heading is null) continue;
            string parent = string.Join(".", heading.Parts.Take(Math.Max(0, heading.Parts.Count - 1)));
            if (preceding != null && (parent == preceding.Number ||
                preceding.Level == heading.Level && preceding.Parts[^1] + 1 == heading.Parts[^1] &&
                preceding.Parts.Take(heading.Level - 1).SequenceEqual(heading.Parts.Take(heading.Level - 1))))
                result[i] = heading;
            if (explicitTitles && heading.Title.Length > 0 &&
                (body[heading.Number.Length..].StartsWith("  ") || body[heading.Number.Length] is '\t' or '　'))
                result[i] = heading;
            if (parents.TryGetValue(parent, out int parentIndex))
            {
                result[parentIndex] = Parse(lines[parentIndex])!;
                result[i] = heading;
            }
            if (previous is { } prior)
            {
                var priorParent = prior.Heading.Parts.Take(Math.Max(0, prior.Heading.Parts.Count - 1));
                bool sibling = priorParent.SequenceEqual(heading.Parts.Take(Math.Max(0, heading.Parts.Count - 1))) &&
                    prior.Heading.Parts[^1] + 1 == heading.Parts[^1];
                bool nextRoot = heading.Level == 1 && heading.Parts[0] == prior.Heading.Parts[0] + 1 && result.ContainsKey(prior.Index);
                if (nextRoot || (sibling && ((!string.IsNullOrEmpty(prior.Heading.Title) && !string.IsNullOrEmpty(heading.Title)) || result.ContainsKey(prior.Index))))
                {
                    result[prior.Index] = prior.Heading; result[i] = heading;
                }
            }
            parents[string.Join(".", heading.Parts)] = i;
            previous = (i, heading);
        }
        return result;
    }

    public static MarkdownEdit? Edit(string text, int start, int length, MarkdownEditAction action, int width = 2, bool outlineMode = false)
    {
        if (length != 0 || start < 0 || start > text.Length || !SearchEngine.IsBoundary(text, start)) return null;
        int lineStart = start == 0 ? 0 : text.LastIndexOf('\n', start - 1) + 1;
        int lineEnd = text.IndexOfAny(['\r', '\n'], start);
        if (lineEnd < 0) lineEnd = text.Length;
        string line = text[lineStart..lineEnd];
        var heading = Parse(line);
        if (heading is null) return null;
        var context = Before(text.AsSpan(0, lineStart));
        if (context.Fence != '\0') return null;
        var parent = context.Previous;
        bool sibling = parent != null && parent.Level == heading.Level &&
            parent.Parts[^1] + 1 == heading.Parts[^1] &&
            parent.Parts.Take(parent.Level - 1).SequenceEqual(heading.Parts.Take(heading.Level - 1));
        bool nextRoot = heading.Level == 1 && parent is { Level: > 1 } && parent.Parts[0] + 1 == heading.Parts[0];
        bool child = heading.Level > 1 && context.Parents.Contains(string.Join('.', heading.Parts.Take(heading.Level - 1)));
        string replacement;
        switch (action)
        {
            case MarkdownEditAction.Enter:
                if (!outlineMode && !sibling && !nextRoot && !child) return null;
                if (start != lineEnd || heading.Parts[^1] >= 999) return null;
                var next = heading.Parts.ToArray(); next[^1]++;
                replacement = string.IsNullOrEmpty(heading.Title) && line.EndsWith("  ", StringComparison.Ordinal)
                    ? string.Empty : line + "\n" + new string(' ', Math.Max(0, width * (heading.Level - 1))) + string.Join('.', next) + "  ";
                break;
            case MarkdownEditAction.Indent:
            case MarkdownEditAction.Outdent:
                int depth = heading.Level + (action == MarkdownEditAction.Indent ? 1 : -1);
                if (depth is < 1 or > 6) return null;
                if (parent is null || parent.Level < depth - 1) return null;
                var parts = parent.Parts.Take(Math.Max(0, depth - 1)).ToList();
                parts.Add(parent.Level >= depth ? parent.Parts[depth - 1] + 1 : 1);
                replacement = new string(' ', Math.Max(0, (depth - 1) * width)) + string.Join('.', parts) +
                    (heading.Title.Length == 0 ? "  " : "  " + heading.Title);
                break;
            default: return null;
        }
        return new(lineStart, lineEnd - lineStart, replacement, lineStart + replacement.Length, 0);
    }

    // Avoid allocating an array of every line or running the regex on ordinary prose on Enter.
    internal static (PlainHeading? Previous, HashSet<string> Parents, char Fence) Before(ReadOnlySpan<char> prefix)
    {
        PlainHeading? previous = null;
        var parents = new HashSet<string>();
        char fence = '\0';
        foreach (var raw in prefix.EnumerateLines())
        {
            var body = raw.Trim();
            if (body.IsEmpty) continue;
            if (body.StartsWith("```") || body.StartsWith("~~~"))
            {
                fence = fence == '\0' ? body[0] : fence == body[0] ? '\0' : fence;
                continue;
            }
            if (fence != '\0' || body.Length > 160 || body[0] is < '1' or > '9') continue;
            if (Parse(body.ToString()) is not { } heading) continue;
            parents.Add(heading.Number);
            previous = heading;
        }
        return (previous, parents, fence);
    }
}
