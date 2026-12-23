namespace Qingyue.Core;

/// <summary>Finds inline code spans so literal backtick content is never parsed as markup.</summary>
public static class MarkdownCodeSpan
{
    /// <summary>
    /// Returns true when a token overlaps a code span without covering that span as a
    /// whole. The whole-span exception lets the existing code alternative render its
    /// content, while tokens inside or crossing only one code boundary stay literal.
    /// </summary>
    public static bool Protects(string text, int start, int length)
    {
        ArgumentNullException.ThrowIfNull(text);
        int end = start + length;
        int index = 0;
        while (index < text.Length)
        {
            if (text[index] != '`' || Escaped(text, index))
            {
                index++;
                continue;
            }

            int opening = index;
            while (index < text.Length && text[index] == '`') index++;
            int delimiter = index - opening;
            int closing = FindClosing(text, index, text.Length, delimiter);
            if (closing < 0) continue;
            if (start < closing && end > opening && !(start <= opening && end >= closing))
                return true;
            index = closing;
        }
        return false;
    }

    /// <summary>
    /// Finds the exclusive end index of the matching closing backtick run of length
    /// <paramref name="delimiter"/> within [<paramref name="start"/>, <paramref name="end"/>),
    /// or -1 when unmatched. Per CommonMark, backslashes inside code spans are literal and
    /// never escape closing backticks.
    /// </summary>
    public static int FindClosing(string text, int start, int end, int delimiter)
    {
        ArgumentNullException.ThrowIfNull(text);
        int probe = start;
        while (probe < end)
        {
            if (text[probe] != '`')
            {
                probe++;
                continue;
            }

            int runStart = probe;
            while (probe < end && text[probe] == '`') probe++;
            if (probe - runStart == delimiter)
                return probe;
        }
        return -1;
    }

    private static bool Escaped(string text, int index)
    {
        int slashes = 0;
        while (index > 0 && text[--index] == '\\') slashes++;
        return slashes % 2 == 1;
    }
}
