using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private static bool IsTailWrite(string action) => action is "reading" or "replace" or "replaceAll"
        or "replaceOne" or "save" or "saveAs" or "rename" or "format" or "formatSelection"
        or "MoveUp" or "MoveDown" or "Duplicate" or "Delete" or "markdownPreview" or "structure";

    private void ConfigureTail(EditorTab tab)
    {
        tab.Kind = Core.TextKind.Plain;
        tab.IsReading = tab.Editor.IsReadOnly = true;
        tab.Editor.IsUndoEnabled = false;
        var menu = new ContextMenu();
        foreach (var command in new[] { ApplicationCommands.Copy, ApplicationCommands.SelectAll })
            menu.Items.Add(new MenuItem { Command = command, CommandTarget = tab.Editor });
        var copy = new MenuItem { Header = "复制为可编辑副本", Tag = "tailCopy" };
        copy.Click += MenuAction;
        menu.Items.Add(copy);
        AddSearch(menu, () => tab.Editor.SelectedText);
        tab.Editor.ContextMenu = menu;
    }

    private bool? lastTail;
    private void RefreshTailControls(EditorTab tab)
    {
        bool tail = tab.File.IsReadOnlyTail;
        if (lastTail == tail) return;
        lastTail = tail;
        TailCopyMenu.Visibility = TailCopyButton.Visibility = tail ? Visibility.Visible : Visibility.Collapsed;
        SaveButton.Visibility = ReadingButton.Visibility = tail ? Visibility.Collapsed : Visibility.Visible;
        KindCombo.IsEnabled = CodecCombo.IsEnabled = EndingCombo.IsEnabled = !tail;
        foreach (var group in MainMenu.Items.OfType<MenuItem>())
            foreach (var item in group.Items.OfType<MenuItem>())
                if (item.Tag is string action && IsTailWrite(action)) item.IsEnabled = !tail;
        ShellFormatMenu.IsEnabled = !tail;
    }

    private string? statisticsSource;
    private string statisticsLabel = "";
    private string ReadingStatistics(string text)
    {
        if (ReferenceEquals(text, statisticsSource)) return statisticsLabel;
        statisticsSource = text;
        bool approximate = text.Length > 500_000;
        int words = approximate ? text.Length : Core.Writing.Count(text);
        statisticsLabel = approximate ? $"约 {words / 1000}k 字" : $"{words:N0} 字";
        if (words > 0) statisticsLabel += $" · 约 {(words + 379) / 380} 分钟";
        return statisticsLabel;
    }
}
