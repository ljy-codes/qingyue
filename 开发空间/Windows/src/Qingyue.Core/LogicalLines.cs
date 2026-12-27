namespace Qingyue.Core;

public enum LineAction { MoveUp, MoveDown, Duplicate, Delete }

public static class LogicalLines
{
    // All offsets refer to the LF-normalized document, independent of WPF soft wrapping.
    public static MarkdownEdit? Edit(string source, int start, int length, LineAction action)
    {
        if (start < 0 || start > source.Length || length < 0 || length > source.Length - start) return null;
        int LineStart(int pos) => pos == 0 ? 0 : source.LastIndexOf('\n', pos - 1) + 1;
        int LineEnd(int pos)
        {
            int index = source.IndexOf('\n', pos);
            return index < 0 ? source.Length : index;
        }
        int a = LineStart(start), b = LineEnd(start + Math.Max(0, length - 1));
        string block = source[a..b];
        int relative = start - a;
        switch (action)
        {
            case LineAction.MoveUp when a > 0:
                int previous = LineStart(a - 1);
                return new(previous, b - previous, block + "\n" + source[previous..(a - 1)], previous + relative, length);
            case LineAction.MoveDown when b < source.Length:
                int next = LineEnd(b + 1);
                return new(a, next - a, source[(b + 1)..next] + "\n" + block, start + next - b, length);
            case LineAction.Duplicate:
                return new(b, 0, "\n" + block, start + block.Length + 1, length);
            case LineAction.Delete:
                if (b < source.Length) b++;
                else if (a > 0) a--;
                return new(a, b - a, "", a, 0);
            default: return null;
        }
    }
}
