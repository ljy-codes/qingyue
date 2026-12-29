using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

internal sealed class CodeCard : Adorner
{
    internal static void Attach(Paragraph paragraph, ReadingBlock block)
    {
        var button = new Button
        {
            Content = "复制", FontSize = 11, Padding = new Thickness(6,1,6,1),
            MinHeight = 20, BorderThickness = new Thickness(0), Background = Brushes.Transparent
        };
        button.SetResourceReference(Control.ForegroundProperty, "AccentTextBrush");
        button.Click += async (_, e) =>
        {
            e.Handled = true;
            try { Clipboard.SetText(block.Text); button.Content = "已复制"; }
            catch (System.Runtime.InteropServices.COMException) { button.Content = "请重试"; }
            await Task.Delay(1300);
            button.Content = "复制";
        };
        var parts = new StackPanel { Orientation = Orientation.Horizontal };
        var label = new TextBlock { Text = block.CodeLanguage?.ToUpperInvariant() ?? "", FontSize = 10,
            MaxWidth = 80, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        label.SetResourceReference(TextBlock.ForegroundProperty, "MutedBrush");
        parts.Children.Add(label);
        parts.Children.Add(button);
        var card = new Border { Child = parts, CornerRadius = new CornerRadius(5), Padding = new Thickness(6,1,2,1) };
        card.SetResourceReference(Border.BackgroundProperty, "WindowBrush");
        CodeCard? overlay = null;
        paragraph.Loaded += (_, _) =>
        {
            DependencyObject? parent = paragraph;
            while (parent != null && parent is not RichTextBox)
                parent = LogicalTreeHelper.GetParent(parent);
            if (parent is not RichTextBox owner || AdornerLayer.GetAdornerLayer(owner) is not { } layer || overlay != null) return;
            overlay = new CodeCard(owner, paragraph, card);
            layer.Add(overlay);
        };
        paragraph.Unloaded += (_, _) =>
        {
            overlay?.Detach();
            overlay = null;
        };
    }

    private readonly RichTextBox owner;
    private readonly Paragraph paragraph;
    private readonly Border card;
    private CodeCard(RichTextBox owner, Paragraph paragraph, Border card) : base(owner)
    {
        this.owner = owner;
        this.paragraph = paragraph;
        this.card = card;
        ClipToBounds = true;
        AddVisualChild(card);
        owner.AddHandler(ScrollViewer.ScrollChangedEvent, new ScrollChangedEventHandler(OnScroll));
    }
    private void OnScroll(object sender, ScrollChangedEventArgs e) => InvalidateArrange();
    protected override HitTestResult? HitTestCore(PointHitTestParameters hitTestParameters) => null;
    private Rect bounds;
    protected override void OnRender(DrawingContext dc)
    {
        if (bounds.IsEmpty || bounds.Width < 16 || bounds.Height < 16) return;
        var rounded = new RectangleGeometry(bounds, 8, 8);
        var mask = new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(bounds), rounded);
        dc.DrawGeometry(owner.Background, null, mask);
        dc.DrawGeometry(null, new Pen(paragraph.BorderBrush, 1), rounded);
    }
    private void Detach()
    {
        owner.RemoveHandler(ScrollViewer.ScrollChangedEvent, new ScrollChangedEventHandler(OnScroll));
        (VisualTreeHelper.GetParent(this) as AdornerLayer)?.Remove(this);
        RemoveVisualChild(card);
    }
    protected override int VisualChildrenCount => VisualTreeHelper.GetParent(card) == this ? 1 : 0;
    protected override Visual GetVisualChild(int index) => card;
    protected override Size MeasureOverride(Size constraint)
    {
        card.Measure(constraint);
        return owner.RenderSize;
    }
    protected override Size ArrangeOverride(Size size)
    {
        var pos = paragraph.ContentStart.HasValidLayout
            ? paragraph.ContentStart.GetCharacterRect(LogicalDirection.Forward) : Rect.Empty;
        var d = card.DesiredSize;
        var end = pos.IsEmpty ? Rect.Empty : paragraph.ContentEnd.GetCharacterRect(LogicalDirection.Backward);
        var next = pos.IsEmpty || end.IsEmpty ? Rect.Empty : new Rect(pos.Left - 17, pos.Top - 13,
            Math.Max(0, size.Width - owner.Document.PagePadding.Right - pos.Left + 17 - SystemParameters.VerticalScrollBarWidth),
            Math.Max(0, end.Bottom - pos.Top + 26));
        if (next != bounds) { bounds = next; InvalidateVisual(); }
        card.Arrange(new Rect(Math.Max(0, size.Width - owner.Document.PagePadding.Right - d.Width - 24),
            pos.IsEmpty ? -d.Height : pos.Top - 8, d.Width, d.Height));
        return size;
    }
}
