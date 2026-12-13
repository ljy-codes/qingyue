using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Unicode;

namespace Qingyue.Core;

public sealed class ReadingListStore
{
    private const int MaximumItems = 500;
    private const long MaximumBytes = 2 * 1024 * 1024;
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.Create(UnicodeRanges.All),
        WriteIndented = false
    };
    private readonly string root;
    private readonly string path;
    private readonly object gate = new();
    private List<ReadingListEntry> items = [];
    private readonly SemaphoreSlim saveGate = new(1, 1);
    private readonly HashSet<string> invalidatedPaths = new(StringComparer.OrdinalIgnoreCase);
    private long revision, savedRevision;
    public bool HasUnsavedChanges { get { lock (gate) return revision != savedRevision; } }

    // The home page follows the last explicit choice. Pinning only orders the library.
    public IReadOnlyList<ReadingListEntry> ResumeItems
    {
        get
        {
            lock (gate)
            {
                return items.Where(item => File.Exists(item.Path))
                    .OrderByDescending(item => item.LastOpenedAt).ToArray();
            }
        }
    }

    public bool ReconcileIdentity(string path)
    {
        string normalized = NormalizePath(path);
        lock (gate)
        {
            int index = items.FindIndex(item => string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase));
            if (index < 0) return false;
            var item = items[index];
            try
            {
                var identity = LocalFileIdentity.Read(normalized);
                if (identity is not null)
                {
                    if (item.FileIdentity is not null && item.FileIdentity != identity)
                    {
                        item = item with { SourceAnchor = 0, PositionGeneration = checked(item.PositionGeneration + 1) };
                        invalidatedPaths.Add(normalized);
                    }
                    if (item.FileIdentity != identity)
                    {
                        items[index] = item with { FileIdentity = identity };
                        revision++;
                    }
                }
            }
            catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
            {
                if (item.FileIdentity is not null)
                {
                    if (invalidatedPaths.Add(normalized))
                    {
                        items[index] = item with { SourceAnchor = 0, PositionGeneration = checked(item.PositionGeneration + 1) };
                        revision++;
                    }
                }
            }
            // Permission/sharing errors are not evidence that the file was replaced.
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
            return invalidatedPaths.Contains(normalized);
        }
    }

    public void AcknowledgeInvalidation(string path)
    { lock (gate) invalidatedPaths.Remove(NormalizePath(path)); }

    public void RefreshIdentityAfterSave(string path)
    {
        string normalized = NormalizePath(path);
        LocalFileIdentity? identity;
        try { identity = LocalFileIdentity.Read(normalized); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return; }
        lock (gate) Update(normalized, item => item with { FileIdentity = identity });
    }

    public void MarkOpened(string path)
    {
        string normalized = NormalizePath(path);
        lock (gate)
        {
            Update(normalized, item => item with { LastOpenedAt = NextExplicitChoiceTime(), UpdatedAt = DateTimeOffset.UtcNow });
            MoveChosenToFront(normalized);
        }
    }

    // Explicit choices must outrank even an old future-dated record after a clock correction.
    // Automatic position/pin/save changes never call this method.
    private DateTimeOffset NextExplicitChoiceTime()
    {
        DateTimeOffset now = DateTimeOffset.UtcNow;
        DateTimeOffset latest = items.Count == 0 ? DateTimeOffset.MinValue : items.Max(item => item.LastOpenedAt).ToUniversalTime();
        return now > latest ? now : latest == DateTimeOffset.MaxValue ? latest : latest.AddTicks(1);
    }

    private void MoveChosenToFront(string normalized)
    {
        int index = items.FindIndex(item => string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase));
        if (index <= 0) return;
        var item = items[index]; items.RemoveAt(index); items.Insert(0, item);
        revision++;
        // Also makes saturated/tied timestamps deterministic without changing any other record.
    }

    public ReadingListStore(string root)
    {
        if (string.IsNullOrWhiteSpace(root)) throw new ArgumentException("阅读清单目录不能为空。", nameof(root));
        this.root = Path.GetFullPath(root);
        path = Path.Combine(this.root, "ReadingList.json");
    }

    public IReadOnlyList<ReadingListEntry> Items
    {
        get
        {
            lock (gate)
            {
                return items.OrderByDescending(item => item.IsPinned)
                    .ThenByDescending(item => item.LastOpenedAt)
                    .ToArray();
            }
        }
    }

    public string? LastWarning { get; private set; }

    public async Task LoadAsync()
    {
        var loaded = await Task.Run(Read).ConfigureAwait(false);
        lock (gate)
        {
            items = loaded.Items;
            revision = savedRevision = 0;
            invalidatedPaths.Clear();
            LastWarning = loaded.Warning;
        }
    }

    public ReadingListEntry? Find(string path)
    {
        string normalized = NormalizePath(path);
        lock (gate) return items.FirstOrDefault(item =>
            string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase));
    }

    public ReadingListEntry Upsert(string path, int progressPercent, int sourceAnchor, bool? isRead = null, bool explicitSelection = true)
    {
        string normalized = NormalizePath(path);
        lock (gate)
        {
            int index = items.FindIndex(item =>
                string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase));
            DateTimeOffset now = DateTimeOffset.UtcNow;
            DateTimeOffset openedAt = explicitSelection ? NextExplicitChoiceTime() :
                index >= 0 ? items[index].LastOpenedAt : DateTimeOffset.MinValue;
            if (index < 0)
            {
                var created = new ReadingListEntry(Guid.NewGuid(), normalized, false,
                    isRead ?? false, Math.Clamp(progressPercent, 0, 100), Math.Max(0, sourceAnchor), openedAt, now)
                {
                    FileIdentity = TryReadIdentity(normalized)
                };
                revision++;
                items.Insert(0, created);
                Trim();
                return created;
            }
            var current = items[index];
            var updated = current with
            {
                IsRead = isRead ?? current.IsRead,
                ProgressPercent = Math.Clamp(progressPercent, 0, 100),
                SourceAnchor = Math.Max(0, sourceAnchor),
                LastOpenedAt = openedAt,
                UpdatedAt = now
            };
            items[index] = updated;
            if (explicitSelection) MoveChosenToFront(normalized);
            revision++;
            return updated;
        }
    }

    public bool SetPinned(string path, bool pinned)
    {
        string normalized = NormalizePath(path);
        lock (gate) return Update(normalized, item => item with
        {
            IsPinned = pinned,
            UpdatedAt = DateTimeOffset.UtcNow
        });
    }

    public bool UpdateProgress(string path, int progressPercent, int sourceAnchor, bool? isRead = null)
    {
        string normalized = NormalizePath(path);
        lock (gate) return Update(normalized, item => item with
        {
            IsRead = isRead ?? item.IsRead,
            ProgressPercent = Math.Clamp(progressPercent, 0, 100),
            SourceAnchor = Math.Max(0, sourceAnchor),
            UpdatedAt = DateTimeOffset.UtcNow
        });
    }

    public bool MarkRead(string path, bool isRead)
    {
        string normalized = NormalizePath(path);
        lock (gate) return Update(normalized, item => item with
        {
            IsRead = isRead,
            UpdatedAt = DateTimeOffset.UtcNow
        });
    }

    public bool Remove(string path)
    {
        string normalized = NormalizePath(path);
        lock (gate)
        {
            bool removed = items.RemoveAll(item => string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase)) > 0;
            if (removed) { invalidatedPaths.Remove(normalized); revision++; }
            return removed;
        }
    }

    public async Task<ReadingListSaveResult> SaveAsync()
    {
        await saveGate.WaitAsync().ConfigureAwait(false);
        try
        {
            ReadingListEntry[] snapshot;
            long snapshotRevision;
            lock (gate) { snapshot = items.ToArray(); snapshotRevision = revision; }
            var result = await Task.Run(() => Save(snapshot)).ConfigureAwait(false);
            if (result.Errors.Count == 0) lock (gate) savedRevision = snapshotRevision;
            return result;
        }
        finally { saveGate.Release(); }
    }

    private ReadingListSaveResult Save(ReadingListEntry[] snapshot)
    {
        var errors = new List<string>();
        string? temporary = null;
        try
        {
            Directory.CreateDirectory(root);
            byte[] bytes = JsonSerializer.SerializeToUtf8Bytes(snapshot, JsonOptions);
            if (bytes.LongLength > MaximumBytes) throw new InvalidDataException("阅读清单超过 2 MiB 上限。");
            temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            File.WriteAllBytes(temporary, bytes);
            File.Move(temporary, path, overwrite: true);
            temporary = null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException or InvalidDataException)
        {
            errors.Add("阅读清单保存失败：" + ex.Message);
        }
        finally
        {
            if (temporary is not null)
            {
                try { File.Delete(temporary); } catch { }
            }
        }
        return new(DateTimeOffset.UtcNow, errors);
    }

    private (List<ReadingListEntry> Items, string? Warning) Read()
    {
        if (!File.Exists(path)) return ([], null);
        try
        {
            if (new FileInfo(path).Length > MaximumBytes)
                throw new InvalidDataException("阅读清单超过 2 MiB 上限。");
            var loaded = JsonSerializer.Deserialize<List<ReadingListEntry>>(File.ReadAllBytes(path), JsonOptions)
                ?? throw new InvalidDataException("阅读清单为空。");
            if (loaded.Count > MaximumItems) loaded = loaded.Take(MaximumItems).ToList();
            foreach (var item in loaded) Validate(item);
            return (loaded.GroupBy(item => item.Path, StringComparer.OrdinalIgnoreCase)
                .Select(group => group.OrderByDescending(item => item.UpdatedAt).First())
                .ToList(), null);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException or InvalidDataException)
        {
            string? quarantine = null;
            try
            {
                quarantine = path + ".corrupt-" + Guid.NewGuid().ToString("N");
                File.Move(path, quarantine, overwrite: false);
            }
            catch { }
            return ([], "阅读清单损坏，已忽略" + (quarantine is null ? "" : "并隔离") + "：" + ex.Message);
        }
    }

    private bool Update(string normalized, Func<ReadingListEntry, ReadingListEntry> transform)
    {
        int index = items.FindIndex(item =>
            string.Equals(item.Path, normalized, StringComparison.OrdinalIgnoreCase));
        if (index < 0) return false;
        var updated = transform(items[index]);
        if (items[index] == updated) return false;
        items[index] = updated;
        revision++;
        return true;
    }

    private void Trim()
    {
        if (items.Count <= MaximumItems) return;
        items = items.OrderByDescending(item => item.IsPinned)
            .ThenByDescending(item => item.LastOpenedAt)
            .Take(MaximumItems)
            .ToList();
    }

    private static void Validate(ReadingListEntry item)
    {
        if (item.Id == Guid.Empty || string.IsNullOrWhiteSpace(item.Path) ||
            !Path.IsPathFullyQualified(item.Path) || item.ProgressPercent is < 0 or > 100 ||
            item.SourceAnchor < 0 || item.PositionGeneration < 0 || item.PositionGeneration == long.MaxValue)
            throw new InvalidDataException("阅读清单字段无效。");
    }

    private static LocalFileIdentity? TryReadIdentity(string path)
    {
        try { return LocalFileIdentity.Read(path); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }

    private static string NormalizePath(string path)
    {
        if (string.IsNullOrWhiteSpace(path)) throw new ArgumentException("阅读清单路径不能为空。", nameof(path));
        return Path.GetFullPath(path);
    }
}
