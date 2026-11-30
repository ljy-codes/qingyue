using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

internal sealed class DuplicateHighlightAdorner : Adorner
{
    internal const int MaximumRenderedMatches = 3000;
    private readonly FrameworkElement element;
    private readonly Func<SearchMatch, IReadOnlyList<Rect>> rectangles;
    private IReadOnlyList<SearchMatch> matches = [];

    internal DuplicateHighlightAdorner(FrameworkElement adornedElement,
        Func<SearchMatch, IReadOnlyList<Rect>> rectangles)
        : base(adornedElement)
    {
        element = adornedElement ?? throw new ArgumentNullException(nameof(adornedElement));
        this.rectangles = rectangles ?? throw new ArgumentNullException(nameof(rectangles));
        IsHitTestVisible = false;
        SnapsToDevicePixels = true;
        adornedElement.SizeChanged += AdornedElementChanged;
        adornedElement.AddHandler(ScrollViewer.ScrollChangedEvent,
            new ScrollChangedEventHandler(AdornedElementScrolled));
    }

    internal void Update(IReadOnlyList<SearchMatch> value)
    {
        ArgumentNullException.ThrowIfNull(value);
        matches = value.Count <= MaximumRenderedMatches
            ? value
            : value.Take(MaximumRenderedMatches).ToArray();
        InvalidateVisual();
    }

    internal void Detach()
    {
        element.SizeChanged -= AdornedElementChanged;
        element.RemoveHandler(ScrollViewer.ScrollChangedEvent,
            new ScrollChangedEventHandler(AdornedElementScrolled));
    }

    protected override void OnRender(DrawingContext drawingContext)
    {
        base.OnRender(drawingContext);
        if (matches.Count == 0) return;

        var fill = element.TryFindResource("DuplicateHighlightBrush") as Brush
            ?? new SolidColorBrush(Color.FromArgb(96, 89, 196, 180));
        var border = element.TryFindResource("DuplicateHighlightBorderBrush") as Brush ?? fill;
        var pen = new Pen(border, 1);
        if (pen.CanFreeze) pen.Freeze();
        var clip = new Rect(new Point(), element.RenderSize);
        drawingContext.PushClip(new RectangleGeometry(clip));
        foreach (var match in matches)
            foreach (var rect in rectangles(match))
            {
                if (rect.IsEmpty || rect.Width <= 0 || rect.Height <= 0) continue;
                var visible = rect;
                visible.Intersect(clip);
                if (!visible.IsEmpty)
                    drawingContext.DrawRoundedRectangle(fill, pen, visible, 2, 2);
            }
        drawingContext.Pop();
    }

    private void AdornedElementChanged(object sender, SizeChangedEventArgs e) => InvalidateVisual();
    private void AdornedElementScrolled(object sender, ScrollChangedEventArgs e) => InvalidateVisual();
}
