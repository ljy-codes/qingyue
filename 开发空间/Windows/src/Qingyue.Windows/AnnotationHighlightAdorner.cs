using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using Qingyue.Core;

namespace Qingyue.Windows;

public sealed class AnnotationHighlightAdorner : Adorner
{
    public const int MaximumRenderedAnnotations = 5000;

    private readonly FrameworkElement element;
    private readonly Func<DocumentAnnotation, IReadOnlyList<Rect>> rectangles;
    private IReadOnlyList<DocumentAnnotation> annotations = [];
    private readonly List<(Rect Bounds, DocumentAnnotation Annotation)> visibleRanges = [];
    private readonly ToolTip tip = new() { MaxWidth = 360, Placement = System.Windows.Controls.Primitives.PlacementMode.Mouse };
    private DocumentAnnotation? hovered;

    private void OnMouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        var position = e.GetPosition(element);
        var hit = visibleRanges.FirstOrDefault(item => item.Bounds.Contains(position)).Annotation;
        if (hit == hovered) return;
        HideTip();
        if (hit is null) return;
        hovered = hit;
        string text = string.IsNullOrWhiteSpace(hit.Note) ? hit.Quote : hit.Note;
        if (hit.Tags.Count > 0) text += "\n#" + string.Join("  #", hit.Tags);
        tip.Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, MaxHeight = 180 };
        tip.PlacementTarget = element;
        tip.IsOpen = true;
    }

    private void HideTip()
    {
        hovered = null;
        tip.IsOpen = false;
    }

    private void MouseExited(object sender, RoutedEventArgs e) => HideTip();

    public AnnotationHighlightAdorner(
        FrameworkElement adornedElement,
        Func<DocumentAnnotation, IReadOnlyList<Rect>> rectangles)
        : base(adornedElement)
    {
        element = adornedElement ?? throw new ArgumentNullException(nameof(adornedElement));
        this.rectangles = rectangles ?? throw new ArgumentNullException(nameof(rectangles));
        IsHitTestVisible = false;
        SnapsToDevicePixels = true;
        element.MouseMove += OnMouseMove;
        element.MouseLeave += MouseExited;
        element.Unloaded += MouseExited;
        adornedElement.SizeChanged += AdornedElementChanged;
        adornedElement.AddHandler(ScrollViewer.ScrollChangedEvent,
            new ScrollChangedEventHandler(AdornedElementScrolled));
    }

    public void Update(IReadOnlyList<DocumentAnnotation> value)
    {
        ArgumentNullException.ThrowIfNull(value);
        annotations = value
            .Where(item => item.AnchorState is AnnotationAnchorState.Exact or AnnotationAnchorState.Shifted)
            .Take(MaximumRenderedAnnotations)
            .ToArray();
        InvalidateVisual();
    }

    public void Detach()
    {
        HideTip();
        element.MouseMove -= OnMouseMove;
        element.MouseLeave -= MouseExited;
        element.Unloaded -= MouseExited;
        element.SizeChanged -= AdornedElementChanged;
        element.RemoveHandler(ScrollViewer.ScrollChangedEvent,
            new ScrollChangedEventHandler(AdornedElementScrolled));
    }

    public static bool TryGetReadingRange(
        ReadingModel model,
        DocumentAnnotation annotation,
        out int displayStart,
        out int displayLength)
    {
        ArgumentNullException.ThrowIfNull(model);
        ArgumentNullException.ThrowIfNull(annotation);
        displayStart = displayLength = 0;
        if (annotation.AnchorState is not (AnnotationAnchorState.Exact or AnnotationAnchorState.Shifted)
            || string.IsNullOrEmpty(annotation.Quote))
            return false;

        string visible = model.VisibleText;
        int hint = model.SourceToDisplay(annotation.SourceStart);
        hint = Math.Clamp(hint, 0, visible.Length);
        if (hint + annotation.Quote.Length <= visible.Length
            && visible.AsSpan(hint, annotation.Quote.Length).SequenceEqual(annotation.Quote))
        {
            displayStart = hint;
            displayLength = annotation.Quote.Length;
            return true;
        }

        int found = visible.IndexOf(annotation.Quote, hint, StringComparison.Ordinal);
        if (found < 0) found = visible.IndexOf(annotation.Quote, StringComparison.Ordinal);
        if (found < 0) return false;
        displayStart = found;
        displayLength = annotation.Quote.Length;
        return true;
    }

    internal static IReadOnlyList<Rect> RichTextBoxRects(
        RichTextBox preview,
        ReadingModel model,
        RenderedReading rendered,
        DocumentAnnotation annotation)
    {
        if (!TryGetReadingRange(model, annotation, out int start, out int length)) return [];
        return SearchHighlightAdorner.RichTextBoxRects(
            preview, rendered.PointerAt, start, length);
    }

    internal static IReadOnlyList<Rect> TextBoxRects(
        TextBox editor,
        TextPositionIndex positions,
        DocumentAnnotation annotation)
    {
        if (annotation.AnchorState is not (AnnotationAnchorState.Exact or AnnotationAnchorState.Shifted))
            return [];
        int start = positions.ToEditor(annotation.SourceStart);
        int end = positions.ToEditor(annotation.SourceEnd);
        return SearchHighlightAdorner.TextBoxRects(editor, start, Math.Max(0, end - start));
    }

    protected override void OnRender(DrawingContext drawingContext)
    {
        base.OnRender(drawingContext);
        HideTip();
        visibleRanges.Clear();
        bool dark = element.TryFindResource("ReaderIsDark") is true;
        if (annotations.Count == 0) return;

        var clip = new Rect(new Point(), element.RenderSize);
        drawingContext.PushClip(new RectangleGeometry(clip));
        foreach (var annotation in annotations)
        {
            Brush baseBrush = element.TryFindResource(ColorKey(annotation.Color)) as Brush
                ?? element.TryFindResource("AnnotationAmberBrush") as Brush
                ?? Brushes.Goldenrod;
            Color color = baseBrush is SolidColorBrush solid ? solid.Color : Colors.Goldenrod;
            var fill = new SolidColorBrush(Color.FromArgb(dark ? (byte)48 : (byte)36, color.R, color.G, color.B));
            var border = new SolidColorBrush(Color.FromArgb(170, color.R, color.G, color.B));
            if (fill.CanFreeze) fill.Freeze();
            if (border.CanFreeze) border.Freeze();
            var pen = new Pen(border, 1);
            if (pen.CanFreeze) pen.Freeze();
            foreach (var rect in rectangles(annotation))
            {
                if (rect.IsEmpty || rect.Width <= 0 || rect.Height <= 0) continue;
                var visible = rect;
                visible.Intersect(clip);
                if (visible.IsEmpty) continue;
                visibleRanges.Add((visible, annotation));
                drawingContext.DrawRoundedRectangle(fill, null, visible, 2, 2);
                drawingContext.DrawLine(pen, new Point(visible.Left, visible.Bottom - 1), new Point(visible.Right, visible.Bottom - 1));
            }
        }
        drawingContext.Pop();
    }

    internal static string ColorKey(AnnotationColor color) => color switch
    {
        AnnotationColor.Blue => "AnnotationBlueBrush",
        AnnotationColor.Green => "AnnotationGreenBrush",
        AnnotationColor.Rose => "AnnotationRoseBrush",
        AnnotationColor.Violet => "AnnotationVioletBrush",
        _ => "AnnotationAmberBrush"
    };

    private void AdornedElementChanged(object sender, SizeChangedEventArgs e) => InvalidateVisual();
    private void AdornedElementScrolled(object sender, ScrollChangedEventArgs e) => InvalidateVisual();
}
