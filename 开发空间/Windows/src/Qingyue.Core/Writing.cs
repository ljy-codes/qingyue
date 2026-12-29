using System.Security.Cryptography;
using System.Text;

namespace Qingyue.Core;

public static class Writing
{
    public static int Count(ReadOnlySpan<char> text)
    {
        int count = 0;
        bool inWord = false;
        foreach (char c in text)
        {
            bool latin = char.IsAsciiLetterOrDigit(c) || c is '_' or '\'' or >= '\u00c0' and <= '\u024f';
            if (latin && !inWord || c is >= '\u3400' and <= '\u4dbf' or >= '\u4e00' and <= '\u9fff'
                or >= '\u3040' and <= '\u30ff' or >= '\uac00' and <= '\ud7af') count++;
            inWord = latin;
        }
        return count;
    }
}

public sealed class WritingHistory(string root, string path)
{
    private static string Hash(string value) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(value)));
    private readonly string folder = Path.Combine(root, "History", Hash(Path.GetFullPath(path).ToUpperInvariant()));
    public sealed record Entry(string Name, DateTime Time, bool Auto, int Words, int Lines, string Digest);
    public List<Entry> List()
    {
        if (!Directory.Exists(folder)) return [];
        var result = new List<Entry>();
        foreach (var file in Directory.EnumerateFiles(folder, "*.txt"))
        {
            var name = Path.GetFileName(file);
            var fields = Path.GetFileNameWithoutExtension(name).Split('_');
            if (fields.Length == 5 && long.TryParse(fields[0], out long ticks) && ticks >= 0 && ticks <= DateTime.MaxValue.Ticks
                && int.TryParse(fields[2], out int words) && int.TryParse(fields[3], out int lines))
                result.Add(new(name, new DateTime(ticks, DateTimeKind.Utc).ToLocalTime(), fields[1] == "auto", words, lines, fields[4]));
        }
        return result.OrderByDescending(e => e.Name, StringComparer.Ordinal).ToList();
    }

    public void Save(string text, bool auto)
    {
        var entries = List();
        var digest = Hash(text);
        if (entries.FirstOrDefault()?.Digest == digest) return;
        Directory.CreateDirectory(folder);
        var name = $"{DateTime.UtcNow.Ticks:D19}_{(auto ? "auto" : "manual")}_{Writing.Count(text)}_{text.AsSpan().Count('\n') + 1}_{digest}.txt";
        var temp = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            File.WriteAllText(temp, text, new UTF8Encoding(false, true));
            File.Move(temp, Path.Combine(folder, name));
        }
        finally { File.Delete(temp); }
        foreach (var old in entries.Skip(49)) Delete(old);
    }

    private string Resolve(Entry entry) => Path.Combine(folder, Path.GetFileName(entry.Name));
    public void Delete(Entry entry) => File.Delete(Resolve(entry));
    public string Read(Entry entry)
    {
        var file = new FileInfo(Resolve(entry));
        if (file.Length > 300L * 1024 * 1024) throw new IOException("快照超过大小限制。");
        string text = File.ReadAllText(file.FullName);
        if (Hash(text) != entry.Digest) throw new IOException("快照校验失败，未恢复。");
        return text;
    }
}
