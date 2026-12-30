using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Collections.ObjectModel;

namespace Qingyue.Core;

public sealed class ReadingModel
{
    private const int MaximumHeadings = 500;
    private readonly string source;
    private readonly bool identity;
    public string VisibleText { get; }
    public IReadOnlyList<string[]>? DelimitedRows { get; private init; }
    public IReadOnlyList<ReadingBlock> Blocks { get; }
    public IReadOnlyList<ReadingHeading> Headings { get; }
    public IReadOnlyDictionary<string, string> ReferenceDefinitions { get; }
    // Original block source start -> owning zero-based list depth. Heading Level
    // remains its outline level; paragraph/code Level retains its existing meaning.
    public IReadOnlyDictionary<int, int> ListContainerLevels { get; }

    private ReadingModel(string text, bool identity, List<ReadingBlock> blocks, List<ReadingHeading> headings,
        IReadOnlyDictionary<string, string>? referenceDefinitions = null,
        Dictionary<int, int>? listContainerLevels = null)
    {
        source = text;
        this.identity = identity;
        Blocks = blocks.AsReadOnly();
        Headings = headings.AsReadOnly();
        ReferenceDefinitions = referenceDefinitions ??
            new ReadOnlyDictionary<string, string>(new Dictionary<string, string>(StringComparer.Ordinal));
        ListContainerLevels = new ReadOnlyDictionary<int, int>(listContainerLevels ?? []);
        VisibleText = identity ? text : string.Join("\n", blocks.Select(block => block.Text));
    }

    public static ReadingModel Build(string text, TextKind kind)
    {
        ArgumentNullException.ThrowIfNull(text);
        if (!PreviewLimits.CanRender(text, kind))
            return Raw(text, kind == TextKind.Plain ? ExtractHeadings(text, kind) : []);
        if (kind == TextKind.Csv) return Delimited(text);
        if (kind != TextKind.Markdown)
            return Raw(text, ExtractHeadings(text, kind));
        return Markdown(text);
    }

    private static ReadingModel Delimited(string text)
    {
        // Ignore embedded delimiters and line endings in quoted fields.
        int tabs = 0, commas = 0, lines = 0;
        bool quoted = false;
        for (int i = 0; i < text.Length && lines < 10; i++)
        {
            char c = text[i];
            if (c == '"') quoted = !quoted;
            if (quoted) continue;
            if (c == '\t') tabs++;
            if (c == ',') commas++;
            if (c == '\n') lines++;
        }
        char separator = tabs > commas ? '\t' : ',';
        var rows = new List<(string[] Cells, int Start, int End)>();
        var field = new StringBuilder();
        var cells = new List<string>();
        quoted = false;
        int start = 0;
        for (int i = 0; i <= text.Length && rows.Count < 520 && start < text.Length; i++)
        {
            char c = i == text.Length ? '\n' : text[i];
            if (c == '"' && (quoted || field.Length == 0))
            {
                if (quoted && i + 1 < text.Length && text[i + 1] == '"') { field.Append('"'); i++; }
                else quoted = !quoted;
                continue;
            }
            if (quoted || c != separator && c is not ('\r' or '\n')) { field.Append(c); continue; }
            cells.Add(field.ToString());
            field.Clear();
            if (c == separator) continue;
            if (c == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
            int end = Math.Min(i + 1, text.Length);
            rows.Add((cells.ToArray(), start, end));
            cells.Clear();
            start = end;
        }
        if (quoted || rows.Count == 0) return Raw(text, []);
        int columns = Math.Min(32, rows.Take(20).Max(row => row.Cells.Length));
        var preview = new List<string[]>();
        var blocks = new List<ReadingBlock>();
        var headings = new List<ReadingHeading>();
        int display = 0, consumed = 0;
        foreach (var row in rows.Take(1024 / columns))
        {
            var values = new string[columns];
            for (int column = 0; column < columns; column++)
            {
                string value = column == columns - 1 && row.Cells.Length > columns
                    ? string.Join(" | ", row.Cells.Skip(column))
                    : row.Cells.ElementAtOrDefault(column) ?? "";
                values[column] = value.ReplaceLineEndings("\u2028");
                if (preview.Count == 0 && value.Length > 0)
                    headings.Add(new($"列 {column + 1}：{value}", row.Start, display));
            }
            preview.Add(values);
            string body = string.Join("\t", values);
            blocks.Add(new(ReadingBlockKind.Table, body, row.Start, row.End - row.Start, display));
            display += body.Length + 1;
            consumed = row.End;
        }
        if (consumed < text.Length)
            blocks.Add(new(ReadingBlockKind.Paragraph, text[consumed..], consumed, text.Length - consumed, display));
        return new(text, false, blocks, headings) { DelimitedRows = preview.AsReadOnly() };
    }

    private static ReadingModel Raw(string text, List<ReadingHeading> headings) =>
        new(text, true, [new(ReadingBlockKind.Paragraph, text, 0, text.Length, 0)], headings);

    // Block-level UTF-16 mapping, not an arbitrary-character source map.
    // Hidden syntax and whitespace are interpolated within their owning block.
    // Both directions clamp, remain monotone and snap to the start of a surrogate pair.
    public int SourceToDisplay(int offset)
    {
        offset = Snap(source, offset);
        if (identity) return offset;
        if (offset == 0 || Blocks.Count == 0) return 0;
        if (offset == source.Length) return VisibleText.Length;
        int index = FindBlock(offset, display: false);
        if (index < 0) return 0;
        var block = Blocks[index];
        int within = Math.Clamp(offset - block.SourceStart, 0, block.SourceLength);
        int mapped = block.DisplayStart + (block.SourceLength == 0 ? 0 :
            (int)((long)within * block.Text.Length / block.SourceLength));
        return Snap(VisibleText, mapped);
    }

    public int DisplayToSource(int offset)
    {
        offset = Snap(VisibleText, offset);
        if (identity) return offset;
        if (offset == 0) return 0;
        if (offset == VisibleText.Length) return source.Length;
        int index = FindBlock(offset, display: true);
        if (index < 0) return 0;
        var block = Blocks[index];
        int within = Math.Clamp(offset - block.DisplayStart, 0, block.Text.Length);
        int mapped = block.SourceStart + (block.Text.Length == 0 ? 0 :
            (int)((long)within * block.SourceLength / block.Text.Length));
        return Snap(source, mapped);
    }

    private int FindBlock(int offset, bool display)
    {
        int low = 0, high = Blocks.Count - 1;
        while (low <= high)
        {
            int middle = low + (high - low) / 2;
            int start = display ? Blocks[middle].DisplayStart : Blocks[middle].SourceStart;
            if (start <= offset) low = middle + 1;
            else high = middle - 1;
        }
        return high;
    }

    private static int Snap(string text, int offset)
    {
        offset = Math.Clamp(offset, 0, text.Length);
        return SearchEngine.IsBoundary(text, offset) ? offset : offset - 1;
    }

    private sealed record Line(string Text, int Start, int End);
    private static List<Line> Lines(string text)
    {
        var lines = new List<Line>();
        int start = 0;
        while (start < text.Length)
        {
            int end = start;
            while (end < text.Length && text[end] is not '\r' and not '\n') end++;
            int next = end;
            if (next < text.Length && text[next++] == '\r' && next < text.Length && text[next] == '\n') next++;
            lines.Add(new(text[start..end], start, next));
            start = next;
        }
        return lines;
    }

    // Non-backtracking internal syntax recognizers have linear worst-case scanning.
    private static Regex Pattern(string pattern) =>
        new(pattern, RegexOptions.CultureInvariant | RegexOptions.NonBacktracking, TimeSpan.FromMilliseconds(350));
    private static readonly Regex Atx = Pattern(@"^ {0,3}(#{1,6})(?:[ \t]+|$)(.*)$");
    private static readonly Regex Fence = Pattern(@"^ {0,3}(`{3,}|~{3,})(.*)$");
    private static readonly Regex List = Pattern(@"^(?<indent>[ \t]*)(?:[-+*]|[0-9]{1,9}[.)])[ \t]+(?<body>.*)$");
    private static readonly Regex Quote = Pattern(@"^ {0,3}((?:>[ \t]?)+)(.*)$");
    private static readonly Regex Task = Pattern(@"^\[([ xX])\][ \t]+(.*)$");
    private static readonly Regex TableSeparator = Pattern(@"^:?-+:?$");
    private static readonly Regex ShortTitle = Pattern(
        @"^(?:[一二三四五六七八九十百]+[、．]|（[一二三四五六七八九十百]+）|\([一二三四五六七八九十百]+\)|[1-9][0-9]{0,2}、)\s*\S");
    public static bool IsChapter(string line)
    {
        string title = line.Trim();
        return Chapter.IsMatch(title) || (title.Length is > 0 and <= 48 &&
            !"。！？!?；;，,".Contains(title[^1]) && ShortTitle.IsMatch(title));
    }
    private static readonly Regex Chapter = Pattern(@"^(?:第[零〇一二三四五六七八九十百千万两0-9０-９]+[章节卷部篇回](?:.*)|[序终尾]章(?:.*)|(?i:Chapter|Part)[ \t]+[0-9IVXLCDMivxlcdm]+(?:.*))$");
    private static readonly Regex IniSection = Pattern(@"^\[([^\]\r\n]+)\](?:[ \t]*[;#].*)?$");
    private static readonly Regex InlineToken = Pattern(
        @"\\[\\`*{}\[\]()#+\-.!_<>|~]|!\[([^\]\r\n]*)\]\([^)\r\n]*\)|\[([^\]\r\n]*)\]\([^)\r\n]*\)|`([^`\r\n]+)`|\*\*([^*\r\n]+)\*\*|__([^_\r\n]+)__|\*([^*\r\n]+)\*|_([^_\r\n]+)_|~~([^~\r\n]+)~~|<((?:https?://|mailto:)[^<>\s]+)>|\[([^\]\r\n]*)\]\[([^\]\r\n]*)\]|" + MarkdownEditing.ColorPattern + @"|(?<br>(?i:<br[ \t]*/?>))");
    private static readonly Regex FootnoteDefinition = Pattern(@"^ {0,3}\[\^([^\]\s]+)\]:\s*(.+)$");
    public IReadOnlyDictionary<string, string> Footnotes { get; private init; } = new Dictionary<string, string>();
    private static readonly Regex ReferenceDefinition = Pattern(
        @"^ {0,3}\[([^\]\r\n]+)\]:[ \t]*(?:<([^>\r\n]+)>|(\S+))(?:[ \t]+(?:""([^""\r\n]*)""|'([^'\r\n]*)'|\(([^)\r\n]*)\)))?[ \t]*$");

    private static ReadingModel Markdown(string text)
    {
        var lines = Lines(text);
        var references = CollectReferenceDefinitions(lines);
        var notes = new Dictionary<string, string>();
        var blocks = new List<ReadingBlock>();
        var headings = new List<ReadingHeading>();
        var listContainerLevels = new Dictionary<int, int>();
        var listParents = new List<(int Indent, int ContentIndent)>();
        bool afterBlank = false;
        int display = 0;
        void Add(ReadingBlockKind kind, string value, int first, int last, int level = 0,
            bool listContinuation = false, int listContainerLevel = -1)
        {
            if (blocks.Count > 0) display++;
            var block = new ReadingBlock(kind, value, lines[first].Start,
                lines[last].End - lines[first].Start, display, level) { ListContinuation = listContinuation };
            blocks.Add(block);
            if (listContinuation)
                listContainerLevels.Add(block.SourceStart, listContainerLevel < 0 ? level : listContainerLevel);
            if (kind == ReadingBlockKind.Heading && headings.Count < MaximumHeadings)
                headings.Add(new(value, block.SourceStart, display, level));
            display += value.Length;
        }

        for (int i = 0; i < lines.Count;)
        {
            string line = lines[i].Text;
            if (string.IsNullOrWhiteSpace(line)) { afterBlank = true; i++; continue; }
            bool separated = afterBlank;
            afterBlank = false;
            int first = i;
            int indent = Indentation(line);
            int owner = listParents.FindLastIndex(parent => indent >= parent.ContentIndent);
            int contentIndent = owner < 0 ? 0 : listParents[owner].ContentIndent;
            var fence = Fence.Match(StripIndent(line, contentIndent));
            if (fence.Success)
            {
                listParents.RemoveRange(owner + 1, listParents.Count - owner - 1);
                string marker = fence.Groups[1].Value;
                var content = new List<string>();
                i++;
                while (i < lines.Count && !ClosesFence(StripIndent(lines[i].Text, contentIndent), marker))
                    content.Add(StripIndent(lines[i++].Text, indent));
                if (i < lines.Count) i++;
                Add(ReadingBlockKind.Code, string.Join("\n", content), first, i - 1,
                    Math.Max(0, owner), listContinuation: owner >= 0);
                var info = fence.Groups[2].Value.AsSpan().Trim();
                int languageEnd = info.IndexOfAny(' ', '\t');
                blocks[^1] = blocks[^1] with
                {
                    CodeLanguage = (languageEnd < 0 ? info : info[..languageEnd]).ToString()
                };
                continue;
            }
            // SVG is one HTML block, including blank lines and indented children.
            // Recognize it before indented-code parsing; fences above stay literal.
            if (indent <= 3 && TrySvgBlock(lines, i, out int svgLast))
            {
                listParents.Clear();
                Add(ReadingBlockKind.Paragraph,
                    string.Join("\n", lines.Skip(i).Take(svgLast - i + 1).Select(l => l.Text)), i, svgLast);
                i = svgLast + 1;
                continue;
            }
            var list = List.Match(line);
            if (list.Success && !IsSeparator(line) && (indent <= 3 || listParents.Count > 0))
            {
                while (listParents.Count > 0 && indent < listParents[^1].Indent)
                    listParents.RemoveAt(listParents.Count - 1);
                if (listParents.Count > 0 && indent == listParents[^1].Indent)
                    listParents.RemoveAt(listParents.Count - 1);
                // Depth follows actual ancestors, so both two- and four-space
                // indentation (and tab stops) add one level, never phantom items.
                listParents.Add((indent, ColumnAt(line, list.Groups["body"].Index)));
                string value = list.Groups["body"].Value;
                var task = Task.Match(value);
                value = task.Success
                    ? (task.Groups[1].Value == " " ? "☐ " : "☑ ") + Inline(task.Groups[2].Value, references)
                    : Inline(value, references);
                Add(ReadingBlockKind.ListItem, value, i, i, listParents.Count - 1);
                i++;
                continue;
            }
            // A top-level line indented by four columns is literal code, matching
            // the macOS renderer. List markers are excluded so nested list editing
            // keeps its existing marker semantics.
            if (owner < 0 && IsIndentedCodeLine(line))
            {
                var content = new List<string>();
                while (i < lines.Count && IsIndentedCodeLine(lines[i].Text))
                    content.Add(StripIndent(lines[i++].Text, 4));
                Add(ReadingBlockKind.Code, string.Join("\n", content), first, i - 1);
                continue;
            }
            // Indentation selects the nearest owning ancestor, not necessarily
            // the most recent child. A nonblank lazy paragraph may continue it.
            if (owner < 0 && !separated && listParents.Count > 0 && !IsSpecial(line) &&
                !(i + 1 < lines.Count && LooksLikeTable(line, lines[i + 1].Text)))
                owner = listParents.Count - 1;
            listParents.RemoveRange(owner + 1, listParents.Count - owner - 1);
            contentIndent = owner < 0 ? 0 : listParents[owner].ContentIndent;
            string contentLine = StripIndent(line, contentIndent);
            if (FootnoteDefinition.Match(line) is { Success: true } note)
            {
                notes.TryAdd(note.Groups[1].Value, note.Groups[2].Value);
                i++;
                continue;
            }
            if (TryReferenceDefinition(line, out _, out _))
            {
                i++;
                continue;
            }
            var atx = Atx.Match(contentLine);
            if (atx.Success)
            {
                var title = atx.Groups[2].Value.TrimEnd();
                int trailing = title.Length;
                while (trailing > 0 && title[trailing - 1] == '#') trailing--;
                if (trailing == 0 || trailing < title.Length && char.IsWhiteSpace(title[trailing - 1]))
                    title = title[..trailing].TrimEnd();
                Add(ReadingBlockKind.Heading, Inline(title, references), i, i, atx.Groups[1].Length,
                    listContinuation: owner >= 0, listContainerLevel: owner);
                i++;
                continue;
            }
            if (owner < 0 && (separated || i == 0) && TryFragmentedParagraph(lines, i, out int end, out string prose))
            {
                Add(ReadingBlockKind.Paragraph, prose, i, end);
                i = end + 1;
                continue;
            }
            if (i + 1 < lines.Count && Indentation(lines[i + 1].Text) >= contentIndent &&
                SetextLevel(StripIndent(lines[i + 1].Text, contentIndent)) is int level && level > 0 &&
                !IsSpecial(contentLine))
            {
                Add(ReadingBlockKind.Heading, Inline(contentLine.Trim(), references), i, i + 1, level,
                    listContinuation: owner >= 0, listContainerLevel: owner);
                i += 2;
                continue;
            }
            if (IsSeparator(contentLine))
            {
                Add(ReadingBlockKind.Separator, "────────", i, i,
                    listContinuation: owner >= 0, listContainerLevel: owner);
                i++;
                continue;
            }
            if (TryTable(lines, i, references, out int last, out string table, contentIndent))
            {
                Add(ReadingBlockKind.Table, table, i, last,
                    listContinuation: owner >= 0, listContainerLevel: owner);
                i = last + 1;
                continue;
            }
            var quote = Quote.Match(contentLine);
            if (quote.Success)
            {
                int depth = quote.Groups[1].Value.Count(c => c == '>');
                var content = new List<string>();
                do
                {
                    content.Add(Inline(quote.Groups[2].Value, references));
                    i++;
                    quote = i < lines.Count && Indentation(lines[i].Text) >= contentIndent
                        ? Quote.Match(StripIndent(lines[i].Text, contentIndent)) : Match.Empty;
                } while (quote.Success && quote.Groups[1].Value.Count(c => c == '>') == depth);
                Add(ReadingBlockKind.Quote, string.Join("\n", content), first, i - 1, Math.Min(6, depth),
                    listContinuation: owner >= 0, listContainerLevel: owner);
                continue;
            }
            var paragraph = new List<string> { Inline(owner >= 0 ? line.TrimStart(' ', '\t') : line, references) };
            i++;
            while (i < lines.Count && !string.IsNullOrWhiteSpace(lines[i].Text))
            {
                string nextLine = owner >= 0 ? lines[i].Text.TrimStart(' ', '\t') : lines[i].Text;
                if (IsSpecial(nextLine) || FootnoteDefinition.IsMatch(nextLine)) break;
                if (owner >= 0)
                {
                    int nextIndent = Indentation(lines[i].Text);
                    int nextOwner = listParents.FindLastIndex(parent => nextIndent >= parent.ContentIndent);
                    if (nextOwner >= 0 && nextOwner != owner) break;
                }
                if (i + 1 < lines.Count && SetextLevel(lines[i + 1].Text) > 0) break;
                if (i + 1 < lines.Count && LooksLikeTable(lines[i].Text, lines[i + 1].Text)) break;
                paragraph.Add(Inline(nextLine, references));
                i++;
            }
            Add(ReadingBlockKind.Paragraph, string.Join("\n", paragraph), first, i - 1,
                Math.Max(0, owner), listContinuation: owner >= 0);
        }
        return new(text, false, blocks, headings, references, listContainerLevels) { Footnotes = notes };
    }

    // Some exports put punctuation and even the two halves of an arrow on separate
    // lines. Recover only a whole plain-text paragraph, retaining its source range.
    private static bool TryFragmentedParagraph(List<Line> lines, int first, out int end, out string prose)
    {
        prose = "";
        end = first;
        if (first + 4 >= lines.Count || !(lines[first].Text.EndsWith('：') ||
            lines[first + 1].Text.TrimEnd().EndsWith('：'))) return false;
        int arrows = 0, identifiers = 0;
        bool punctuation = false, openParenthesis = false;
        var result = new StringBuilder();
        for (; end < lines.Count && !string.IsNullOrWhiteSpace(lines[end].Text); end++)
        {
            string raw = lines[end].Text;
            string part = raw.Trim();
            if (end - first >= 64 || raw.EndsWith("  ", StringComparison.Ordinal) ||
                Indentation(raw) >= 4 || part.Contains('|') || part.Contains('`') ||
                part.Contains('[') || part.Contains('<') || part.Contains("**")) return false;
            if (part.Length == 1 && char.IsPunctuation(part[0]) && end + 3 < lines.Count && lines[end + 1].Text.Trim() == "-" &&
                lines[end + 2].Text.Trim() == ">" && lines[end + 3].Text.Trim() == "\\" + part)
            {
                result.Append(raw).Append(" -> \\").Append(part);
                end += 3;
                arrows++;
                continue;
            }
            if (IsSpecial(raw) || SetextLevel(raw) != 0 || raw.EndsWith('\\')) return false;
            if (part is "）" or "、" or "。" or "；") punctuation = true;
            if (part.EndsWith('（')) openParenthesis = true;
            if (part.All(c => char.IsAsciiLetterOrDigit(c) || c == '_')) identifiers++;
            result.Append(raw);
        }
        if (arrows < 2 && !(punctuation && openParenthesis && identifiers >= 2)) return false;
        end--;
        prose = result.ToString();
        return true;
    }

    private static readonly Regex SvgOpen = Pattern(@"^ {0,3}(?i:<svg\b)");
    private static readonly Regex SvgWrapper = Pattern(@"(?i:^ {0,3}<div(?:[ \t]+class=(?:""[A-Za-z0-9_ -]*""|'[A-Za-z0-9_ -]*'))?[ \t]*>[ \t]*$)");
    private static readonly Regex SvgClose = Pattern(@"(?i:</svg[ \t]*>)[ \t]*$");

    private static bool IsSvgStart(string line) => SvgOpen.IsMatch(line) || SvgWrapper.IsMatch(line);

    private static bool TrySvgBlock(List<Line> lines, int first, out int last)
    {
        last = first;
        int start = first;
        bool wrapped = SvgWrapper.IsMatch(lines[first].Text);
        if (wrapped)
        {
            do { start++; } while (start < lines.Count && string.IsNullOrWhiteSpace(lines[start].Text));
        }
        if (start >= lines.Count || !SvgOpen.IsMatch(wrapped ? lines[start].Text.TrimStart(' ', '\t') : lines[start].Text)) return false;
        int characters = 0;
        for (int i = start; i < lines.Count && i - start < 2048; i++)
        {
            characters += lines[i].Text.Length + 1;
            if (characters > 256_000) return false;
            if (!SvgClose.IsMatch(lines[i].Text)) continue;
            last = i;
            if (wrapped)
            {
                int end = i + 1;
                while (end < lines.Count && string.IsNullOrWhiteSpace(lines[end].Text)) end++;
                if (end >= lines.Count || !lines[end].Text.Trim().Equals("</div>", StringComparison.OrdinalIgnoreCase)) return false;
                last = end;
            }
            return true;
        }
        return false;
    }

    private static bool IsIndentedCodeLine(string line) =>
        !string.IsNullOrWhiteSpace(line) && !List.IsMatch(line) &&
        (line.StartsWith("    ", StringComparison.Ordinal) || line[0] == '\t');

    private static int Indentation(string line)
    {
        int end = 0;
        while (end < line.Length && line[end] is ' ' or '\t') end++;
        return ColumnAt(line, end);
    }

    private static int ColumnAt(string line, int end)
    {
        int column = 0;
        for (int i = 0; i < end; i++)
            column = line[i] == '\t' ? column + 4 - column % 4 : column + 1;
        return column;
    }

    private static string StripIndent(string line, int columns)
    {
        int i = 0, column = 0;
        while (i < line.Length && column < columns && line[i] is ' ' or '\t')
        {
            column = line[i++] == '\t' ? column + 4 - column % 4 : column + 1;
        }
        return column > columns ? new string(' ', column - columns) + line[i..] : line[i..];
    }

    private static IReadOnlyDictionary<string, string> CollectReferenceDefinitions(List<Line> lines)
    {
        var references = new Dictionary<string, string>(StringComparer.Ordinal);
        string? marker = null;
        foreach (var line in lines)
        {
            // This pass has no list tree yet. Conservatively isolate indented
            // fences too, so definitions in a parent item's code cannot escape.
            string content = line.Text.TrimStart(' ', '\t');
            if (marker is not null)
            {
                if (ClosesFence(content, marker)) marker = null;
                continue;
            }
            var fence = Fence.Match(content);
            if (fence.Success)
            {
                marker = fence.Groups[1].Value;
                continue;
            }
            if (TryReferenceDefinition(line.Text, out string key, out string target))
                references[key] = target;
        }
        return new ReadOnlyDictionary<string, string>(references);
    }

    private static bool TryReferenceDefinition(string line, out string key, out string target)
    {
        key = "";
        target = "";
        var match = ReferenceDefinition.Match(line);
        if (!match.Success) return false;
        key = NormalizeReferenceKey(match.Groups[1].Value);
        target = match.Groups[2].Success ? match.Groups[2].Value : match.Groups[3].Value;
        if (key.Length == 0 || target.Length == 0 ||
            !Uri.TryCreate(target, UriKind.Absolute, out var uri) ||
            uri.Scheme is not ("http" or "https" or "mailto"))
        {
            key = "";
            target = "";
            return false;
        }
        return true;
    }

    private static string NormalizeReferenceKey(string value)
    {
        var builder = new StringBuilder(value.Length);
        bool whitespace = false;
        foreach (char character in value.Trim())
        {
            if (char.IsWhiteSpace(character))
            {
                whitespace = true;
                continue;
            }
            if (whitespace && builder.Length > 0) builder.Append(' ');
            whitespace = false;
            builder.Append(char.ToLowerInvariant(character));
        }
        return builder.ToString();
    }

    private static bool IsSpecial(string line) =>
        Fence.IsMatch(line) || Atx.IsMatch(line) || List.IsMatch(line) || Quote.IsMatch(line) ||
        IsSeparator(line) || TryReferenceDefinition(line, out _, out _) || IsSvgStart(line);

    private static bool ClosesFence(string line, string marker)
    {
        int indent = 0;
        while (indent < line.Length && line[indent] == ' ') indent++;
        if (indent > 3) return false;
        int end = indent;
        while (end < line.Length && line[end] == marker[0]) end++;
        return end - indent >= marker.Length && string.IsNullOrWhiteSpace(line[end..]);
    }

    private static int SetextLevel(string line)
    {
        var trimmed = line.Trim();
        if (trimmed.Length == 0) return 0;
        return trimmed.All(c => c == '=') ? 1 : trimmed.All(c => c == '-') ? 2 : 0;
    }

    private static bool IsSeparator(string line)
    {
        char marker = '\0';
        int count = 0;
        foreach (char value in line)
        {
            if (value is ' ' or '\t') continue;
            if (value is not '-' and not '*' and not '_') return false;
            if (marker != '\0' && marker != value) return false;
            marker = value;
            count++;
        }
        return count >= 3;
    }

    private static string Inline(string text, IReadOnlyDictionary<string, string> references, int depth = 0)
    {
        if (depth >= 8) return text;
        return InlineToken.Replace(text, match =>
        {
            if (MarkdownCodeSpan.Protects(text, match.Index, match.Length)) return match.Value;
            if (match.Value[0] == '\\') return match.Value[1..];
            if (match.Groups["ink"].Success) return Inline(match.Groups["colored"].Value, references, depth + 1);
            if (match.Groups["br"].Success) return "\u2028";
            if (match.Groups[9].Success) return match.Groups[9].Value;
            if (match.Groups[10].Success)
            {
                string referenceKey = match.Groups[11].Value;
                if (referenceKey.Length == 0) referenceKey = match.Groups[10].Value;
                return references.ContainsKey(NormalizeReferenceKey(referenceKey))
                    ? Inline(match.Groups[10].Value, references, depth + 1)
                    : match.Value;
            }
            if (match.Value.StartsWith("![")) return "[图片：" + Inline(match.Groups[1].Value, references, depth + 1) + "]";
            if (match.Value[0] == '[') return Inline(match.Groups[2].Value, references, depth + 1);
            if (match.Value[0] == '`') return match.Groups[3].Value;
            if (match.Value[0] == '_' &&
                ((match.Index > 0 && char.IsLetterOrDigit(text[match.Index - 1])) ||
                 (match.Index + match.Length < text.Length && char.IsLetterOrDigit(text[match.Index + match.Length]))))
                return match.Value;
            for (int group = 4; group <= 8; group++)
                if (match.Groups[group].Success) return Inline(match.Groups[group].Value, references, depth + 1);
            return match.Value;
        });
    }

    private static List<string>? Cells(string line)
    {
        var value = line.Trim();
        if (!value.Contains('|')) return null;
        int start = value.StartsWith('|') ? 1 : 0;
        int end = value.Length;
        if (end > start && value[end - 1] == '|')
        {
            int slashes = 0;
            for (int j = end - 2; j >= start && value[j] == '\\'; j--) slashes++;
            if (slashes % 2 == 0) end--;
        }
        var cells = new List<string>();
        int cellStart = start;
        ulong unmatchedShort = 0;
        HashSet<int>? unmatchedLong = null;
        for (int i = start; i < end; i++)
        {
            if (value[i] == '\\') { i++; continue; }
            if (value[i] == '`')
            {
                int run = 1;
                while (i + run < end && value[i + run] == '`') run++;
                bool knownUnmatched = run <= 64
                    ? (unmatchedShort & (1UL << (run - 1))) != 0
                    : unmatchedLong?.Contains(run) == true;
                int close = knownUnmatched ? -1 : MarkdownCodeSpan.FindClosing(value, i + run, end, run);
                if (close >= 0) i = close - 1;
                else
                {
                    if (run <= 64) unmatchedShort |= 1UL << (run - 1);
                    else (unmatchedLong ??= []).Add(run);
                    i += run - 1;
                }
            }
            else if (value[i] == '|')
            {
                cells.Add(value[cellStart..i].Trim());
                if (cells.Count >= 32) return null;
                cellStart = i + 1;
            }
        }
        cells.Add(value[cellStart..end].Trim());
        return cells;
    }

    private static bool LooksLikeTable(string first, string second)
    {
        var header = Cells(first);
        var separator = Cells(second);
        return header is not null && separator is not null && header.Count == separator.Count &&
            separator.All(cell => TableSeparator.IsMatch(cell));
    }

    private static bool TryTable(List<Line> lines, int first,
        IReadOnlyDictionary<string, string> references, out int last, out string text, int contentIndent = 0)
    {
        last = first;
        text = "";
        if (first + 1 >= lines.Count || Indentation(lines[first + 1].Text) < contentIndent ||
            !LooksLikeTable(lines[first].Text, lines[first + 1].Text)) return false;
        var rows = TableRows(lines, first, contentIndent, out last);
        if (rows is null) return false;
        text = string.Join("\n", rows.Select(row => string.Join("\t", row.Select(cell => Inline(cell, references)))));
        return true;
    }

    // WPF needs the same logical cells before inline markup is stripped.
    public static IReadOnlyList<List<string>> MarkdownTableRows(string source, out List<string> separators)
    {
        var lines = Lines(source);
        separators = lines.Count > 1 ? Cells(lines[1].Text) ?? [] : [];
        if (lines.Count < 2 || !LooksLikeTable(lines[0].Text, lines[1].Text)) return [];
        return TableRows(lines, 0, 0, out _) ?? [];
    }

    private static List<List<string>>? TableRows(List<Line> lines, int first, int contentIndent, out int last)
    {
        last = first;
        var header = Cells(lines[first].Text)!;
        var rows = new List<List<string>> { header };
        int next = first + 2;
        while (next < lines.Count && !string.IsNullOrWhiteSpace(lines[next].Text))
        {
            if (Indentation(lines[next].Text) < contentIndent ||
                IsSpecial(StripIndent(lines[next].Text, contentIndent))) break;
            var line = lines[next].Text.Trim();
            var row = Cells(line);
            if (row is null) break;
            if (row.Count <= header.Count && line.StartsWith('|') && !line.EndsWith('|') &&
                (row.Count < header.Count || line.Count(c => c == '`') % 2 == 1))
                row = JoinTableContinuation(lines, ref next, contentIndent, header.Count) ?? row;
            if (row.Count != header.Count)
            {
                if (!line.StartsWith('|')) break;
                while (row.Count < header.Count) row.Add("");
                if (row.Count > header.Count)
                {
                    row[header.Count - 1] = string.Join(" | ", row.Skip(header.Count - 1));
                    row.RemoveRange(header.Count, row.Count - header.Count);
                }
            }
            if ((rows.Count + 1) * header.Count > 1024) return null;
            rows.Add(row);
            next++;
        }
        last = next - 1;
        return rows;
    }

    // Advance the physical source range only after finding a complete logical row.
    private static List<string>? JoinTableContinuation(List<Line> lines, ref int next, int indent, int columns)
    {
        string joined = lines[next].Text.Trim();
        for (int i = next + 1; i < lines.Count && i <= next + 8; i++)
        {
            string part = lines[i].Text.Trim();
            if (part.Length == 0 || part.StartsWith('|') || Indentation(lines[i].Text) < indent ||
                (part != ">" && IsSpecial(part))) break;
            bool comparison = (joined.EndsWith('<') || joined.EndsWith('>')) && part.StartsWith('=');
            bool secondAmpersand = part == "&" && lines[i - 1].Text.Trim() == "&";
            bool operand = joined.EndsWith(" &&", StringComparison.Ordinal) && joined.Count(c => c == '`') % 2 == 1;
            if (!comparison && !operand && !part.Contains('|') && part is not ("<" or ">" or "&") && !part.Contains('`')) break;
            joined += comparison || secondAmpersand ? part : " " + part;
            if (!part.EndsWith('|')) continue;
            if (joined.Count(c => c == '`') % 2 != 0) break;
            if (Cells(joined) is not { } row || row.Count != columns) break;
            next = i;
            return row;
        }
        return null;
    }

    private static List<ReadingHeading> ExtractHeadings(string text, TextKind kind)
    {
        var headings = new List<ReadingHeading>();
        if (kind is TextKind.Json or TextKind.Jsonc)
        {
            try
            {
                var bytes = Encoding.UTF8.GetBytes(text);
                var reader = new Utf8JsonReader(bytes, new JsonReaderOptions
                {
                    AllowTrailingCommas = kind == TextKind.Jsonc,
                    CommentHandling = kind == TextKind.Jsonc ? JsonCommentHandling.Skip : JsonCommentHandling.Disallow,
                    MaxDepth = 256
                });
                int previousByte = 0, sourceOffset = 0;
                while (headings.Count < MaximumHeadings && reader.Read())
                {
                    if (reader.TokenType != JsonTokenType.PropertyName) continue;
                    int tokenByte = checked((int)reader.TokenStartIndex);
                    sourceOffset += Encoding.UTF8.GetCharCount(bytes.AsSpan(previousByte, tokenByte - previousByte));
                    previousByte = tokenByte;
                    headings.Add(new(reader.GetString() ?? "", sourceOffset, sourceOffset, Math.Max(1, reader.CurrentDepth)));
                }
            }
            catch (JsonException) { /* Invalid edited documents still display verbatim. */ }
            return headings;
        }
        if (kind == TextKind.Plain)
        {
            var plainLines = Lines(text);
            var outline = PlainHeading.Scan(plainLines.Select(line => line.Text).ToArray());
            for (int index = 0; index < plainLines.Count; index++)
            {
                if (outline.TryGetValue(index, out var heading))
                {
                    string display = heading.Title.Length == 0 ? heading.Number : $"{heading.Number}  {heading.Title}";
                    headings.Add(new(display, plainLines[index].Start, plainLines[index].Start, heading.Level));
                }
                else
                {
                    var trimmed = plainLines[index].Text.Trim();
                    if (IsChapter(trimmed))
                        headings.Add(new(trimmed, plainLines[index].Start, plainLines[index].Start));
                }
            }
            return headings;
        }
        foreach (var line in Lines(text))
        {
            if (headings.Count == MaximumHeadings) break;
            var trimmed = line.Text.Trim();
            if (kind == TextKind.Plain && Chapter.IsMatch(trimmed))
                headings.Add(new(trimmed, line.Start, line.Start));
            else if (kind == TextKind.Ini)
            {
                var section = IniSection.Match(trimmed);
                if (section.Success) headings.Add(new(section.Groups[1].Value, line.Start, line.Start));
            }
            else if (kind == TextKind.Yaml && line.Text.Length > 0 && !char.IsWhiteSpace(line.Text[0]) &&
                line.Text[0] is not '#' and not '-' and not '{' and not '[')
            {
                int colon = YamlKeyEnd(line.Text);
                if (colon > 0)
                {
                    string key = line.Text[..colon].Trim();
                    if (key.Length > 1 && (key[0] == '"' && key[^1] == '"' || key[0] == '\'' && key[^1] == '\''))
                        key = key[1..^1];
                    headings.Add(new(key, line.Start, line.Start));
                }
            }
        }
        return headings;
    }

    private static int YamlKeyEnd(string text)
    {
        char quote = '\0';
        for (int i = 0; i < text.Length; i++)
        {
            char value = text[i];
            if (value == '\\' && quote == '"') { i++; continue; }
            if (value is '\'' or '"')
            {
                if (quote == value) quote = '\0';
                else if (quote == '\0') quote = value;
            }
            if (quote == '\0' && value == ':' && (i + 1 == text.Length || char.IsWhiteSpace(text[i + 1]))) return i;
        }
        return -1;
    }
}
