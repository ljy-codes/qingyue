using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private sealed class ResumePosition { public int? ClickAnchor; }
    private readonly ConditionalWeakTable<EditorTab, ResumePosition> resumePositions = new();

    private int ResumeSourceAnchor(EditorTab tab) => Math.Clamp(
        resumePositions.GetOrCreateValue(tab).ClickAnchor ??
        (tab.IsReading ? tab.ViewportAnchor ?? tab.SourceAnchor : SourceOffset(tab, tab.Editor.CaretIndex)),
        0, tab.File.Text.Length);

    private void ClearResumeClick(EditorTab tab) => resumePositions.GetOrCreateValue(tab).ClickAnchor = null;

    private void CaptureResumePosition() { if (CurrentTab is { } tab) CaptureResumePosition(tab); }

    private void CaptureResumePosition(EditorTab tab)
    {
        if (!initialized || tab.IsEmpty || tab.File.Path is null) return;
        if (tab.IsReading) CaptureReadingViewport(tab);
        UpdateReadingListProgress(tab);
    }

    private void RecordExplicitReadingChoice(EditorTab tab)
    {
        if (!initialized || approvedShutdown || exitInProgress || tab.File.Path is not { } path) return;
        readingList.MarkOpened(path);
        readingListDirty |= readingList.HasUnsavedChanges;
        SchedulePersist();
    }

    private void AttachResumeTracking(EditorTab tab)
    {
        tab.Editor.SelectionChanged += (_, _) =>
        {
            if (CurrentTab != tab || tab.IsReading || !tab.Editor.IsKeyboardFocusWithin) return;
            resumePositions.GetOrCreateValue(tab).ClickAnchor = SourceOffset(tab, tab.Editor.CaretIndex);
            UpdateReadingListProgress(tab);
            SchedulePersist();
        };
        tab.Editor.AddHandler(ScrollViewer.ScrollChangedEvent, new ScrollChangedEventHandler((_, e) =>
        {
            if (CurrentTab != tab || tab.IsReading || e.VerticalChange == 0) return;
            resumePositions.GetOrCreateValue(tab).ClickAnchor = EditingViewportAnchor(tab);
            UpdateReadingListProgress(tab);
            SchedulePersist();
        }));
        tab.PreviewCreated += preview => preview.PreviewMouseLeftButtonUp += (_, e) =>
        {
            if (CurrentTab != tab || !tab.IsReading || tab.Rendered is null || tab.Reading is null) return;
            var pointer = preview.GetPositionFromPoint(e.GetPosition(preview), true);
            if (pointer is null) return;
            int anchor = tab.Reading.DisplayToSource(tab.Rendered.OffsetAt(pointer));
            resumePositions.GetOrCreateValue(tab).ClickAnchor = Math.Clamp(anchor, 0, tab.File.Text.Length);
            UpdateReadingListProgress(tab);
            SchedulePersist();
        };
    }
}
