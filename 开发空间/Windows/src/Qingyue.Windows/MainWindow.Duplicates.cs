using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private const int MaximumDuplicateQueryLength = 256;
    private long duplicateGeneration;
    private CancellationTokenSource? duplicateCancellation;
    private DuplicateHighlightAdorner? duplicateHighlightAdorner;
    private FrameworkElement? duplicateHighlightTarget;

    private async void QueueDuplicateHighlights(EditorTab tab)
    {
        duplicateCancellation?.Cancel();
        var cancellation = new CancellationTokenSource();
        duplicateCancellation = cancellation;
        ClearDuplicateHighlights();
        long generation = ++duplicateGeneration;

        try
        {
            if (CurrentTab != tab || approvedShutdown || exitInProgress)
                return;

            bool reading = tab.IsReading && tab.Rendered is not null && tab.Reading is not null;
            string selected = reading ? tab.Preview.Selection.Text : tab.Editor.SelectedText;
            selected = selected.Trim();
            if (selected.Length == 0 || selected.Length > MaximumDuplicateQueryLength ||
                selected.IndexOfAny(['\r', '\n']) >= 0)
                return;

            string text = reading ? tab.Reading!.VisibleText : tab.File.Text;
            int selectionStart = reading
                ? tab.Rendered!.OffsetAt(tab.Preview.Selection.Start)
                : SourceOffset(tab, tab.Editor.SelectionStart);
            int selectionEnd = reading
                ? tab.Rendered!.OffsetAt(tab.Preview.Selection.End)
                : SourceOffset(tab, tab.Editor.SelectionStart + tab.Editor.SelectionLength);
            selectionStart = Math.Clamp(selectionStart, 0, text.Length);
            selectionEnd = Math.Clamp(selectionEnd, selectionStart, text.Length);
            if (selectionEnd <= selectionStart) return;

            await Task.Delay(120, cancellation.Token);
            if (generation != duplicateGeneration || CurrentTab != tab) return;

            var matches = await Task.Run(() => SearchEngine.Find(
                text, selected, "", new SearchOptions(true, false, false)), cancellation.Token);
            var duplicates = matches
                .Where(match => match.Start + match.Length <= selectionStart ||
                    match.Start >= selectionEnd)
                .ToArray();
            if (generation != duplicateGeneration || CurrentTab != tab ||
                !SelectionStillMatches(tab, reading, selected, selectionStart, selectionEnd))
                return;
            UpdateDuplicateHighlights(tab, duplicates, reading, generation);
        }
        catch (OperationCanceledException) { }
        catch (ArgumentException) { }
        catch (InvalidOperationException) { }
        finally
        {
            if (ReferenceEquals(duplicateCancellation, cancellation))
                duplicateCancellation = null;
            cancellation.Dispose();
        }
    }

    private bool SelectionStillMatches(EditorTab tab, bool reading, string selected,
        int start, int end)
    {
        if (CurrentTab != tab) return false;
        if (reading != (tab.IsReading && tab.Rendered is not null && tab.Reading is not null))
            return false;
        string current = (reading ? tab.Preview.Selection.Text : tab.Editor.SelectedText).Trim();
        if (!string.Equals(current, selected, StringComparison.Ordinal)) return false;
        int currentStart = reading
            ? tab.Rendered!.OffsetAt(tab.Preview.Selection.Start)
            : SourceOffset(tab, tab.Editor.SelectionStart);
        int currentEnd = reading
            ? tab.Rendered!.OffsetAt(tab.Preview.Selection.End)
            : SourceOffset(tab, tab.Editor.SelectionStart + tab.Editor.SelectionLength);
        return currentStart == start && currentEnd == end;
    }

    private void UpdateDuplicateHighlights(EditorTab tab, IReadOnlyList<SearchMatch> matches,
        bool reading, long generation)
    {
        if (matches.Count == 0 || CurrentTab != tab)
        {
            ClearDuplicateHighlights();
            return;
        }

        FrameworkElement target = reading && tab.Rendered is not null ? tab.Preview : tab.Editor;
        if (!target.IsLoaded)
        {
            Dispatcher.BeginInvoke(() =>
            {
                if (generation == duplicateGeneration && CurrentTab == tab)
                    UpdateDuplicateHighlights(tab, matches, reading, generation);
            }, System.Windows.Threading.DispatcherPriority.Loaded);
            return;
        }

        if (!ReferenceEquals(duplicateHighlightTarget, target))
        {
            ClearDuplicateHighlights();
            var layer = AdornerLayer.GetAdornerLayer(target);
            if (layer is null) return;
            duplicateHighlightTarget = target;
            duplicateHighlightAdorner = new DuplicateHighlightAdorner(target, match =>
                reading && tab.Rendered is not null
                    ? SearchHighlightAdorner.RichTextBoxRects(tab.Preview,
                        offset => tab.Rendered.PointerAt(offset), match.Start, match.Length)
                    : SearchHighlightAdorner.TextBoxRects(tab.Editor,
                        EditorOffset(tab, match.Start),
                        EditorOffset(tab, match.Start + match.Length) - EditorOffset(tab, match.Start)));
            layer.Add(duplicateHighlightAdorner);
        }
        duplicateHighlightAdorner?.Update(matches);
    }

    private void ClearDuplicateHighlights()
    {
        duplicateGeneration++;
        if (duplicateHighlightAdorner is not null && duplicateHighlightTarget is not null)
        {
            AdornerLayer.GetAdornerLayer(duplicateHighlightTarget)?.Remove(duplicateHighlightAdorner);
            duplicateHighlightAdorner.Detach();
        }
        duplicateHighlightAdorner = null;
        duplicateHighlightTarget = null;
    }
}
