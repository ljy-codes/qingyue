using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace Qingyue.Windows;

internal static class NativeTitleBarTheme
{
    private const int DwmBorderColorAttribute = 34;
    private const int DwmCaptionColorAttribute = 35;
    private const int DwmTextColorAttribute = 36;
    private const int DwmUseImmersiveDarkModeAttribute = 20;
    private const int DwmUseImmersiveDarkModeLegacyAttribute = 19;

    public static void Apply(Window window, bool dark)
    {
        var handle = new WindowInteropHelper(window).Handle;
        if (handle == IntPtr.Zero) return;

        try
        {
            int captionColor = ToColorRef((window.TryFindResource("PanelBrush") as SolidColorBrush)?.Color
                ?? (dark ? Color.FromRgb(0x34, 0x36, 0x3B) : Color.FromRgb(0xEF, 0xEA, 0xE2)));
            int textColor = ToColorRef((window.TryFindResource("TextBrush") as SolidColorBrush)?.Color
                ?? (dark ? Color.FromRgb(0xE8, 0xE2, 0xD8) : Color.FromRgb(0x26, 0x2A, 0x2F)));

            int immersiveDarkMode = dark ? 1 : 0;
            SetDwmColor(handle, DwmUseImmersiveDarkModeAttribute, immersiveDarkMode);
            SetDwmColor(handle, DwmUseImmersiveDarkModeLegacyAttribute, immersiveDarkMode);
            SetDwmColor(handle, DwmCaptionColorAttribute, captionColor);
            SetDwmColor(handle, DwmTextColorAttribute, textColor);
            SetDwmColor(handle, DwmBorderColorAttribute, captionColor);
        }
        catch (DllNotFoundException)
        {
            // Keep the native default when DWM is unavailable.
        }
        catch (EntryPointNotFoundException)
        {
            // Keep the native default when the attribute is unavailable.
        }
    }

    private static void SetDwmColor(IntPtr handle, int attribute, int color)
    {
        _ = DwmSetWindowAttribute(handle, attribute, ref color, sizeof(int));
    }

    private static int ToColorRef(Color color) =>
        color.R | (color.G << 8) | (color.B << 16);

    [DllImport("dwmapi.dll", ExactSpelling = true)]
    private static extern int DwmSetWindowAttribute(
        IntPtr hwnd,
        int attribute,
        ref int attributeValue,
        int attributeValueSize);
}

public partial class MainWindow
{
    private void ApplyNativeTitleBarTheme(bool dark) => NativeTitleBarTheme.Apply(this, dark);
}
