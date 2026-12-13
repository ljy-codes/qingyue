using System.Text.Json;
using Qingyue.Core;

internal static class ResumeChecks
{
    private static void Require(bool value, string message)
    { if (!value) throw new InvalidOperationException(message); }

    internal static async Task Run()
    {
        string root = Path.Combine(Path.GetTempPath(), "qingyue-resume-" + Guid.NewGuid());
        Directory.CreateDirectory(root);
        try
        {
            string a = Path.Combine(root, "较早固定.md"), b = Path.Combine(root, "最近选择.txt"), missing = Path.Combine(root, "已移动.md");
            File.WriteAllText(a, "older document"); File.WriteAllText(b, "newer document"); File.WriteAllText(missing, "gone");
            var store = new ReadingListStore(root);
            store.Upsert(a, 31, 5);
            await Task.Delay(15);
            var selected = store.Upsert(b, 42, 7);
            store.SetPinned(a, true);
            store.MarkRead(a, true);
            store.UpdateProgress(a, 87, 10);
            store.Upsert(a, 88, 11, explicitSelection: false);
            Require(store.Items.First().Path == a, "固定仍应只影响阅读清单的排序");
            Require(store.ResumeItems.First().Path == b, "自动进度、固定、已读与保存不得覆盖最后明确选择");
            Require(store.Find(b)!.LastOpenedAt == selected.LastOpenedAt, "其他项目变化不得刷新最近选择时间");
            store.Upsert(missing, 52, 3); File.Delete(missing);
            Require(store.ResumeItems.First().Path == b && !store.ResumeItems.Any(i => i.Path == missing), "首页应静默跳过已删除的最近文档");
            store.MarkOpened(a);
            Require(store.ResumeItems.First().Path == a, "明确切换已打开的标签也应刷新续读顺序");
            var chosenAt = store.Find(a)!.LastOpenedAt;
            var before = store.Find(a)!.FileIdentity;
            long generation = store.Find(a)!.PositionGeneration;
            if (OperatingSystem.IsWindows()) Require(before is not null, "真实Windows文件必须取得持久文件身份");
            File.AppendAllText(a, " content edit");
            Require(!store.ReconcileIdentity(a) && store.Find(a)!.SourceAnchor == 11,
                "同一文件正常编辑不得丢失续读位置");
            string replacement = Path.Combine(root, "replacement.tmp"); File.WriteAllText(replacement, "replacement document");
            File.Move(replacement, a, overwrite: true);
            if (OperatingSystem.IsWindows())
            {
                Require(store.ReconcileIdentity(a), "同一路径重建必须识别身份变化");
                Require(store.Find(a)!.SourceAnchor == 0 && store.Find(a)!.FileIdentity != before &&
                    store.Find(a)!.PositionGeneration == generation + 1, "重建文件不得套用旧位置，并持久标记会话锚点失效");
                Require(store.Find(a)!.LastOpenedAt == chosenAt && store.Find(a)!.IsPinned,
                    "身份校准保留用户排序时间和固定状态");
                Require(store.ReconcileIdentity(a), "同一轮恢复重复校准仍需保持失效标记");
                store.AcknowledgeInvalidation(a);
                Require(!store.ReconcileIdentity(a), "明确打开消费旧位置后可记录新位置");
            }
            store.UpdateProgress(a, 41, 4);
            var saving = store.SaveAsync();
            store.UpdateProgress(a, 73, 8);
            await saving;
            Require(store.HasUnsavedChanges, "在途保存完成不得清除其快照之后产生的更新");
            var firstSave = store.SaveAsync();
            store.UpdateProgress(a, 81, 9);
            var finalSave = store.SaveAsync();
            var results = await Task.WhenAll(firstSave, finalSave);
            Require(results.All(r => r.Errors.Count == 0) && !store.HasUnsavedChanges, "串行保存必须完成全部更新");
            var loaded = new ReadingListStore(root); await loaded.LoadAsync();
            Require(loaded.Find(a)!.SourceAnchor == 9 && loaded.Find(a)!.LastOpenedAt == chosenAt,
                "重启必须恢复最新位置且不能把自动保存计为用户选择");
            if (OperatingSystem.IsWindows())
            {
                var document = DocumentFile.Open(a); document.Text += " own save"; document.Save();
                loaded.RefreshIdentityAfterSave(a);
                Require(!loaded.ReconcileIdentity(a) && loaded.Find(a)!.SourceAnchor == 9,
                    "轻阅自身原子保存后应采用新文件身份并保留位置");
            }
            string clockRoot = Path.Combine(root, "clock-correction"); Directory.CreateDirectory(clockRoot);
            DateTimeOffset future = DateTimeOffset.UtcNow.AddYears(1);
            var history = new[]
            {
                new ReadingListEntry(Guid.NewGuid(), a, false, false, 31, 5, future, future),
                new ReadingListEntry(Guid.NewGuid(), b, false, false, 42, 7, DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddDays(-1))
            };
            File.WriteAllText(Path.Combine(clockRoot, "ReadingList.json"), JsonSerializer.Serialize(history));
            var clock = new ReadingListStore(clockRoot); await clock.LoadAsync();
            clock.MarkOpened(b);
            Require(clock.ResumeItems.First().Path == b && clock.Find(b)!.LastOpenedAt > future,
                "明确选择必须排在旧未来时间戳之前，系统校时不得让旧文档锁住首页");
            clock.UpdateProgress(a, 80, 8); clock.SetPinned(a, true);
            Require(clock.ResumeItems.First().Path == b, "校时后的自动进度与固定仍不抢占明确选择");
            clock.Upsert(a, 81, 9);
            Require(clock.ResumeItems.First().Path == a && clock.Find(a)!.LastOpenedAt > clock.Find(b)!.LastOpenedAt,
                "重新打开已有记录使用相同的单调明确选择顺序");
            string background = Path.Combine(root, "后台登记.txt"); File.WriteAllText(background, "synthetic");
            clock.Upsert(background, 0, 0, explicitSelection: false);
            Require(clock.ResumeItems.First().Path == a && clock.Find(background)!.LastOpenedAt == DateTimeOffset.MinValue,
                "后台补登缺失记录不伪造新的用户选择时间");
        }
        finally { Directory.Delete(root, true); }
    }
}
