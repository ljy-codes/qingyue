using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

public sealed record AnnotationEditorResult(
    string? Note,
    IReadOnlyList<string> Tags,
    AnnotationColor Color);

public static class AnnotationEditorDialog
{
    public static IReadOnlyList<string> ParseTags(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return [];
        return value
            .Replace('，', ',')
            .Replace('；', ';')
            .Split([',', ';', '\r', '\n', '\t', ' '],
                StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(tag => tag.Length > 0)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    public static AnnotationEditorResult? Show(
        Window owner,
        string title,
        string? note = null,
        IReadOnlyList<string>? tags = null,
        AnnotationColor color = AnnotationColor.Amber,
        string? quote = null)
    {
        ArgumentNullException.ThrowIfNull(owner);
        var dialog = Dialogs.Shell(owner, title, 480);
        var panel = new StackPanel { Margin = new Thickness(24) };
        panel.Children.Add(new TextBlock
        {
            Text = "可填写备注、标签和高亮颜色。原文不会被修改。",
            TextWrapping = TextWrapping.Wrap,
            Foreground = owner.FindResource("MutedBrush") as Brush,
            Margin = new Thickness(0, 0, 0, 16)
        });

        if (!string.IsNullOrEmpty(quote))
        {
            panel.Children.Add(new TextBlock { Text = "摘录（只读）", Margin = new Thickness(0, 0, 0, 5) });
            panel.Children.Add(new TextBox { Text = quote, IsReadOnly = true, TextWrapping = TextWrapping.Wrap,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto, MaxHeight = 72, Margin = new Thickness(0, 0, 0, 10) });
        }

        panel.Children.Add(new TextBlock { Text = "备注", Margin = new Thickness(0, 0, 0, 5) });
        var noteInput = new TextBox
        {
            Text = note ?? "",
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            MinHeight = 86,
            MaxLength = 4000
        };
        panel.Children.Add(noteInput);

        panel.Children.Add(new TextBlock { Text = "标签", Margin = new Thickness(0, 14, 0, 5) });
        var tagsInput = new TextBox
        {
            Text = string.Join(", ", tags ?? []),
            ToolTip = "用逗号、分号或空格分隔，最多 10 个",
            MaxLength = 4000
        };
        panel.Children.Add(tagsInput);

        panel.Children.Add(new TextBlock { Text = "颜色", Margin = new Thickness(0, 14, 0, 5) });
        var colorInput = new System.Windows.Controls.Primitives.UniformGrid { Columns = 5 };
        foreach (var option in ColorOptions)
        {
            var swatch = new Border { Height = 5, CornerRadius = new CornerRadius(2), Margin = new Thickness(0, 0, 0, 3) };
            swatch.SetResourceReference(Border.BackgroundProperty, AnnotationHighlightAdorner.ColorKey(option.Value));
            var label = new StackPanel { MinWidth = 36 };
            label.Children.Add(swatch);
            label.Children.Add(new TextBlock { Text = option.Label, HorizontalAlignment = HorizontalAlignment.Center });
            var choice = new RadioButton { Content = label, IsChecked = color == option.Value,
                Margin = new Thickness(0, 3, 0, 3), VerticalContentAlignment = VerticalAlignment.Center };
            System.Windows.Automation.AutomationProperties.SetName(choice, option.Label);
            choice.SetResourceReference(Control.ForegroundProperty, "TextBrush");
            choice.Checked += (_, _) => color = option.Value;
            colorInput.Children.Add(choice);
        }
        panel.Children.Add(colorInput);

        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 20, 0, 0)
        };
        var cancel = new Button { Content = "取消", IsCancel = true, Margin = new Thickness(0, 0, 8, 0) };
        var confirm = new Button { Content = "保存", IsDefault = true };
        AnnotationEditorResult? result = null;
        confirm.Click += (_, _) =>
        {
            try
            {
                var parsed = ParseTags(tagsInput.Text);
                if (parsed.Count > 10 || parsed.Any(tag => tag.Length > 32))
                {
                    Dialogs.Message(dialog, "标签最多 10 个，每个最多 32 个字符。", "批注标签");
                    return;
                }
                result = new AnnotationEditorResult(
                    string.IsNullOrWhiteSpace(noteInput.Text) ? null : noteInput.Text.Trim(),
                    parsed,
                    color);
                dialog.DialogResult = true;
            }
            catch (Exception ex) { Dialogs.Message(dialog, ex.Message, "批注未保存"); }
        };
        buttons.Children.Add(cancel);
        buttons.Children.Add(confirm);
        panel.Children.Add(buttons);
        dialog.Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        dialog.PreviewKeyDown += (_, e) =>
        {
            if (e.Key != System.Windows.Input.Key.S || System.Windows.Input.Keyboard.Modifiers != System.Windows.Input.ModifierKeys.Control) return;
            e.Handled = true;
            confirm.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        };
        dialog.Loaded += (_, _) =>
        {
            noteInput.Focus();
            noteInput.CaretIndex = noteInput.Text.Length;
        };
        return dialog.ShowDialog() == true ? result : null;
    }

    private static IReadOnlyList<ColorOption> ColorOptions { get; } =
    [
        new(AnnotationColor.Amber, "琥珀"),
        new(AnnotationColor.Blue, "蓝色"),
        new(AnnotationColor.Green, "绿色"),
        new(AnnotationColor.Rose, "玫瑰"),
        new(AnnotationColor.Violet, "紫色")
    ];

    private sealed record ColorOption(AnnotationColor Value, string Label);
}
