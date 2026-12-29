using System.IO;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Qingyue.Windows;

internal static class ThemeParityChecks
{
    public static async Task Run(Action<bool, string> check, MainWindow owner, string root)
    {
        var expectedIcons = new Dictionary<AppIconThemeKind, string>
        {
            [AppIconThemeKind.Sky] = "2a29ab6b522702366ea1bc049207827b79b20e3ccc5abe1443a0c47b4a157475",
            [AppIconThemeKind.Sakura] = "439fe4cb1d13b941ab1fa66fe903b5dab4186745aa138b0b824d21e9e62f1d0e",
            [AppIconThemeKind.Mint] = "407f1c6aad8e9547471ef4ed2c784d94a79e3cf29450b5add58bfeed081b3f6c",
            [AppIconThemeKind.Peach] = "e2fc73e7fc02a0ca237951ca8d0f7e20b6b84a8b5e17320f0268d46a4d1bdbf0"
        };
        foreach (var option in AppIconTheme.Options)
        {
            var uri = new Uri("pack://application:,,,/Qingyue;component/Assets/" + option.FileName);
            using var resource = Application.GetResourceStream(uri).Stream;
            check(Convert.ToHexString(SHA256.HashData(resource)).Equals(expectedIcons[option.Kind], StringComparison.OrdinalIgnoreCase),
                option.Label + "打包资源与当前 Mac 1024px 原图逐字节一致");
            var bitmap = AppIconTheme.Load(option.Kind);
            check(bitmap.PixelWidth == 1024 && bitmap.PixelHeight == 1024 && bitmap.IsFrozen,
                option.Label + "图标以冻结的完整分辨率加载");
        }
        using (var resource = Application.GetResourceStream(new Uri("pack://application:,,,/Qingyue;component/Assets/Qingyue.ico")).Stream)
        {
            var decoder = new IconBitmapDecoder(resource, BitmapCreateOptions.PreservePixelFormat, BitmapCacheOption.OnLoad);
            check(decoder.Frames.Select(frame => frame.PixelWidth).Order().SequenceEqual(new[] { 16, 32, 48, 64, 128, 256 }),
                "安装器与程序共用的 ICO 含 16 至 256px 六种尺寸");
        }
        var classic = ReaderTheme.Get(ReaderThemeKind.Classic, true);
        check(classic.Window == "#202125" && classic.Panel == "#27292D" && classic.Editor == "#2E2E2E"
            && classic.Main == "#26282C" && classic.Hover == "#37393D", "经典深色匹配构建39截图取色");
        var artifacts = System.IO.Path.GetFullPath(System.IO.Path.Combine(AppContext.BaseDirectory, "../../../../../artifacts/theme-parity"));
        Directory.CreateDirectory(artifacts);
        var home = new MainWindow(System.IO.Path.Combine(root, "theme-profile"), restoreSession: false, enableStartupUpdateCheck: false);
        Window? appearance = null;
        try
        {
            // Keep the hover target visible when Windows denies foreground activation.
            home.Topmost = true;
            home.Show();
            await home.InitializeAsync();
            string fixture = System.IO.Path.Combine(root, "配色验收.md");
            File.WriteAllText(fixture, "# 配色验收\n\n这是一份本机合成文档。\n\n> 检查主题中的正文和引文。\n");
            await home.OpenPathsAsync([fixture]);
            var settings = new ReaderSettings { FontSize = 16 };
            appearance = ReadingAppearanceDialog.Create(owner, settings);
            appearance.Show();
            var theme = (ComboBox)appearance.FindName("AppearanceTheme");
            var dark = (CheckBox)appearance.FindName("AppearanceDark");
            var reading = (RichTextBox)appearance.FindName("AppearanceReadingPreview");
            var editor = (TextBox)appearance.FindName("AppearanceEditorPreview");
            var settingsSurface = (Border)appearance.FindName("AppearanceSurface");
            var previewMode = (ComboBox)appearance.FindName("AppearancePreviewMode");
            var apply = (Button)appearance.FindName("AppearanceApply");
            var cancel = (Button)appearance.FindName("AppearanceCancel");
            foreach (var option in ReaderTheme.Options)
            foreach (bool isDark in new[] { true, false, true })
            {
                home.ApplyTheme(isDark);
                home.ApplyTheme(option.Kind);
                home.ShowHome();
                theme.SelectedValue = option.Kind;
                dark.IsChecked = isDark;
                await appearance.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                home.UpdateLayout(); appearance.UpdateLayout();
                string description = option.Id + (isDark ? "-dark" : "-light");
                var palette = ReaderTheme.Get(option.Kind, isDark);
                var surface = Visuals(home).OfType<Grid>().Single(item => item.Name == "HomeSurface");
                var card = Visuals(home).OfType<Border>().Single(item => item.Name == "HomeContinueCard");
                var button = Visuals(home).OfType<Button>().Single(item => item.Name == "HomeContinueButton");
                check(ColorOf(card.Background) == palette.Editor && ColorOf(surface.Background) == palette.Window,
                    description + $"首页主卡与外围同步当前明暗（主卡 {ColorOf(card.Background)} / 预期 {palette.Editor}，首页表面 {ColorOf(surface.Background)} / 预期 {palette.Window}，窗口底层 {ColorOf(home.Background)}）");
                check(ColorOf(button.Background) == palette.Accent && Contrast(button.Background, button.Foreground) >= 4.5,
                    description + "继续阅读使用当前强调色且文字对比度达到4.5");
                bool activated = home.Activate();
                var homeHandle = new WindowInteropHelper(home).Handle;
                bool foregroundRequested = SetForegroundWindow(homeHandle);
                var neutral = home.PointToScreen(new Point(home.ActualWidth - 35, home.ActualHeight - 35));
                var target = button.PointToScreen(new Point(button.ActualWidth / 2, button.ActualHeight / 2));
                var frame = (Border)button.Template.FindName("Frame", button);
                string expectedHover = ColorOf((Brush)home.Resources["AccentHoverBrush"]);
                bool moved = false;
                int hoverAttempt;
                for (hoverAttempt = 0; hoverAttempt < 5; hoverAttempt++)
                {
                    SetCursorPos((int)neutral.X, (int)neutral.Y);
                    await Task.Delay(80);
                    await home.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.Input);
                    moved = SetCursorPos((int)target.X, (int)target.Y);
                    await Task.Delay(90);
                    await home.Dispatcher.InvokeAsync(() => home.UpdateLayout(), System.Windows.Threading.DispatcherPriority.Render);
                    await home.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                    if (button.IsMouseOver && ColorOf(frame.Background) == expectedHover) break;
                }
                GetCursorPos(out var pointer);
                IntPtr foreground = GetForegroundWindow();
                check(button.IsMouseOver && ColorOf(frame.Background) == expectedHover
                    && Contrast(frame.Background, button.Foreground) >= 4.5,
                    description + $"真实鼠标悬停仍保持强调色与4.5文字对比度（over={button.IsMouseOver}, frame={ColorOf(frame.Background)}, expected={expectedHover}, fg={ColorOf(button.Foreground)}, contrast={Contrast(frame.Background, button.Foreground):0.000}, target={target.X:0},{target.Y:0}, pointer={pointer.X},{pointer.Y}, activate={activated}, foregroundRequested={foregroundRequested}, moved={moved}, attempts={hoverAttempt + 1}, foreground=0x{foreground.ToInt64():X}, home=0x{homeHandle.ToInt64():X}, settings=0x{new WindowInteropHelper(appearance).Handle.ToInt64():X}）");
                var progress = Visuals(home).OfType<ProgressBar>().Single(item => item.Name == "HomeReadingProgress");
                check(progress.IsVisible && progress.Minimum == 0 && progress.Maximum == 100
                    && progress.Value is >= 0 and <= 100 && ColorOf(progress.Foreground) == palette.Accent,
                    description + "续读进度使用当前强调色的线性进度条");
                check(card.ActualHeight <= 250 && card.ActualHeight >= 100 && progress.ActualHeight <= 10,
                    description + $"续读卡与细进度条保持紧凑（卡片{card.ActualHeight:0}DIP，进度{progress.ActualHeight:0}DIP）");
                previewMode.SelectedIndex = 0;
                await appearance.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                appearance.UpdateLayout();
                check(reading.IsVisible && !editor.IsVisible && reading.IsReadOnly && reading.ViewportHeight > 70
                    && ColorOf(reading.Background) == palette.Editor && ColorOf(reading.Foreground) == palette.Text,
                    description + "设置默认只显示当前主题的真实只读阅读预览");
                check(new TextRange(reading.Document.ContentStart, reading.Document.ContentEnd).Text.Contains("在山中喝茶")
                    && reading.Document.Blocks.OfType<BlockUIContainer>().Any() && reading.VerticalScrollBarVisibility == ScrollBarVisibility.Auto,
                    description + "阅读示例包含四周柱图并支持自动滚动条");
                Program.SaveScreenshot(appearance, System.IO.Path.Combine(artifacts, description + "-settings-reading.png"));
                previewMode.SelectedIndex = 1;
                await appearance.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
                appearance.UpdateLayout();
                check(editor.IsVisible && !reading.IsVisible && editor.IsReadOnly && editor.ViewportHeight > 40
                    && editor.ActualWidth > 200 && ColorOf(editor.Background) == palette.Editor,
                    description + "切换 JSON 后仅显示足够大的当前主题编辑预览");
                check(editor.Text.Contains("\"offline\": true"), description + "JSON 预览使用真实只读编辑器");
                check(settingsSurface.Background is SolidColorBrush settingsBackground && settingsBackground.Color.A == 255
                    && ColorOf(settingsSurface.Background) == palette.Window,
                    description + $"设置页面完整根表面为当前不透明背景（实际 {ColorOf(settingsSurface.Background)}，预期 {palette.Window}）");
                var applyBounds = new Rect(apply.TranslatePoint(new Point(), settingsSurface), apply.RenderSize);
                var cancelBounds = new Rect(cancel.TranslatePoint(new Point(), settingsSurface), cancel.RenderSize);
                var contentBounds = new Rect(20, 20, Math.Max(0, settingsSurface.ActualWidth - 40), Math.Max(0, settingsSurface.ActualHeight - 40));
                check(contentBounds.Contains(applyBounds) && contentBounds.Contains(cancelBounds),
                    description + $"应用与取消按钮完整位于设置页截图边界内（页面 {settingsSurface.ActualWidth:0}×{settingsSurface.ActualHeight:0}，应用 {applyBounds}，取消 {cancelBounds}）");
                check(RenderedCornersAreOpaque(settingsSurface, (Color)ColorConverter.ConvertFromString(palette.Window)),
                    description + "设置页实际导出位图四角均为不透明主题底色，包含完整外边距");
                Program.SaveScreenshot(home, System.IO.Path.Combine(artifacts, description + "-home.png"));
                Program.SaveScreenshot(appearance, System.IO.Path.Combine(artifacts, description + "-settings-json.png"));
            }
            ((RadioButton)appearance.FindName("AppearanceIconPeach")).IsChecked = true;
            check(appearance.Icon is BitmapImage icon && icon.UriSource.AbsolutePath.EndsWith("Qingyue-peach.png"), "设置中切换图标即时预览");
            previewMode.SelectedIndex = 0;
            ((ComboBox)appearance.FindName("AppearanceLineHeight")).SelectedIndex = 0;
            await appearance.Dispatcher.InvokeAsync(() => { }, System.Windows.Threading.DispatcherPriority.ApplicationIdle);
            check(Math.Abs(reading.Document.LineHeight / reading.Document.FontSize - 1.4) < .01,
                "设置行高控件改变真实阅读文档几何");
            check(settings.Dark && settings.Theme == "classic" && settings.IconTheme == "Sky", "预览过程不写入原设置，取消可完整保留");
        }
        finally
        {
            appearance?.Close();
            home.CloseForShutdown();
        }
    }
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetCursorPos(int x, int y);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();
    [StructLayout(LayoutKind.Sequential)]
    private struct NativePoint { public int X; public int Y; }
    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetCursorPos(out NativePoint point);

    private static bool RenderedCornersAreOpaque(FrameworkElement surface, Color expected)
    {
        int width = (int)surface.ActualWidth, height = (int)surface.ActualHeight;
        if (width < 2 || height < 2) return false;
        var bitmap = new RenderTargetBitmap(width, height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(surface);
        foreach (var (x, y) in new[] { (0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1) })
        {
            var pixel = new byte[4];
            bitmap.CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
            if (pixel[3] != 255 || pixel[2] != expected.R || pixel[1] != expected.G || pixel[0] != expected.B) return false;
        }
        return true;
    }

    private static IEnumerable<DependencyObject> Visuals(DependencyObject root)
    {
        for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var child = VisualTreeHelper.GetChild(root, i); yield return child;
            foreach (var nested in Visuals(child)) yield return nested;
        }
    }
    private static string ColorOf(Brush? brush) => brush is SolidColorBrush color ? "#" + color.Color.R.ToString("X2") + color.Color.G.ToString("X2") + color.Color.B.ToString("X2") : "";
    private static double Contrast(Brush a, Brush b)
    {
        double L(Brush brush)
        {
            var c = ((SolidColorBrush)brush).Color;
            double Channel(byte value) => value / 255d <= .04045 ? value / 255d / 12.92 : Math.Pow((value / 255d + .055) / 1.055, 2.4);
            return .2126 * Channel(c.R) + .7152 * Channel(c.G) + .0722 * Channel(c.B);
        }
        double x = L(a), y = L(b); return (Math.Max(x, y) + .05) / (Math.Min(x, y) + .05);
    }
}
