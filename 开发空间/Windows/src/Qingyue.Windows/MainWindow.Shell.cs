using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Interop;
using System.Runtime.InteropServices;
using Qingyue.Core;

namespace Qingyue.Windows;

public partial class MainWindow
{
    private void InitializeShell()
    {
        SidebarSelector.ItemsSource = SidebarTabs.Items.OfType<TabItem>().Select(item => item.Header?.ToString() ?? "").ToArray();
        SidebarTabs.SelectedItem = OutlineTab;
        ConstrainShellToWorkArea();
        SourceInitialized += (_, _) => ConstrainShellToWorkArea();
        SizeChanged += (_, _) => RefreshShellNavigation();
        DpiChanged += (_, _) => { ConstrainShellToWorkArea(); RefreshShellNavigation(); };
        RefreshShellNavigation();
    }

    private void ConstrainShellToWorkArea()
    {
        var area = WindowWorkArea.Available(this);
        MinWidth = Math.Min(720, Math.Max(320, area.Width - 24));
        MinHeight = Math.Min(480, Math.Max(180, area.Height - 24));
        if (Width > area.Width) Width = area.Width;
        if (Height > area.Height) Height = area.Height;
    }

    private async void ShellNavigate(object sender, RoutedEventArgs e)
    {
        if (exitInProgress || modalDepth > 0 || sender is not FrameworkElement { Tag: string action }) return;
        switch (action)
        {
            case "home": ShowHome(); break;
            case "files": ShowLibrary(); break;
            case "annotations": ShowAnnotations(); break;
            case "settings": ShowReadingAppearance(); break;
            case "quick": await QuickOpenAsync(); break;
            case "information": ShowFileInformation(); break;
            case "toggleNavigation": ToggleNavigation(); break;
            case "outline":
                if (CurrentTab is { } activeTab) activeTab.ExplicitSidebar = true;
                settings.Sidebar = !(Sidebar.Visibility == Visibility.Visible && SidebarTabs.SelectedItem == OutlineTab);
                ApplySidebar();
                if (settings.Sidebar) { SidebarTabs.SelectedItem = OutlineTab; OutlineList.Focus(); }
                SchedulePersist();
                break;
            case "document":
                HideHome();
                if (CurrentTab is { } tab) SelectTab(tab);
                else NewDocument();
                FocusDocument();
                break;
        }
        RefreshShellNavigation();
        e.Handled = true;
    }

    public void ToggleNavigation()
    {
        if (focusMode && !HomeVisible && !LibraryVisible) return;
        settings.NavigationVisible = !settings.NavigationVisible;
        if (!settings.NavigationVisible && ShellNavigation.IsKeyboardFocusWithin)
            FocusDocument();
        RefreshShellNavigation();
        UpdateReadingWidths();
        SchedulePersist();
    }

    private void RefreshShellNavigation()
    {
        if (ShellNavigation is null) return;
        bool navVisible = settings.NavigationVisible && !focusMode;
        bool compact = (!HomeVisible && !LibraryVisible) || (ActualWidth > 0 ? ActualWidth : Width) < 1100 || focusMode;
        ShellNavigation.Visibility = navVisible ? Visibility.Visible : Visibility.Collapsed;
        ShellNavigationColumn.Width = new GridLength(navVisible ? (compact ? 60 : 148) : 0);
        if (ShellNavigationCloseButton is not null)
            ShellNavigationCloseButton.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
        foreach (var label in new[] { ShellBrandLabel, ShellQuickLabel, ShellHomeLabel, ShellFilesLabel,
            ShellAnnotationsLabel, ShellCurrentLabel, ShellDocumentLabel, ShellSettingsLabel })
            label.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
        string navTip = focusMode ? "退出专注后可显示页面导航" : (settings.NavigationVisible ? "收起页面导航" : "显示页面导航");
        string navName = settings.NavigationVisible ? "收起页面导航" : "显示页面导航";
        foreach (var toggle in new[] { NavigationToggle, ReadingNavigationToggle,
            FindName("HomeNavigationToggle") as Button, FindName("LibraryNavigationToggle") as Button })
        {
            if (toggle is null) continue;
            toggle.IsEnabled = !focusMode || HomeVisible || LibraryVisible;
            toggle.ToolTip = navTip;
            System.Windows.Automation.AutomationProperties.SetName(toggle, navName);
        }
        string sideTip = (Sidebar.Visibility == Visibility.Visible && !focusMode ? "收起侧栏" : "展开侧栏") + " · Ctrl+B";
        foreach (var toggle in new[] { SidebarToggle, ReadingSidebarToggle })
        {
            if (toggle is null) continue;
            toggle.ToolTip = sideTip;
        }
        string selected = HomeVisible ? "home" : LibraryVisible ? "files"
            : SidebarTabs.SelectedItem == AnnotationTab && Sidebar.Visibility == Visibility.Visible ? "annotations" : "document";
        foreach (var button in new[] { ShellHomeButton, ShellFilesButton, ShellAnnotationsButton, ShellDocumentButton })
        {
            bool active = Equals(button.Tag, selected);
            button.SetResourceReference(Control.ForegroundProperty, active ? "TextBrush" : "MutedBrush");
            if (active)
            {
                button.SetResourceReference(Control.BackgroundProperty, "SelectionBrush");
                button.SetResourceReference(Control.BorderBrushProperty, "AccentBrush");
            }
            else { button.Background = Brushes.Transparent; button.BorderBrush = Brushes.Transparent; }
        }
        var current = CurrentTab;
        ShellDocumentLabel.Text = current?.File.Title ?? "新文件";
        ShellDocumentButton.ToolTip = current?.File.Path ?? "返回当前文档";
        ShellDocumentTitle.Text = current?.File.Title ?? "轻阅";
        ShellDocumentTitle.ToolTip = current?.File.Path;
        RefreshShellChrome(current);
    }

    private void ShowMoreMenu(object sender, RoutedEventArgs e)
    {
        if (sender is not Button { ContextMenu: { } menu } button) return;
        menu.PlacementTarget = button;
        menu.Placement = PlacementMode.Bottom;
        menu.IsOpen = true;
    }

    private void RefreshShellChrome(EditorTab? tab)
    {
        bool reading = tab is { IsReading: true, Rendered: not null };
        MainMenu.Visibility = focusMode ? Visibility.Collapsed : Visibility.Visible;
        BrandHeader.Visibility = reading ? Visibility.Collapsed : Visibility.Visible;
        ReadingToolbar.Visibility = reading ? Visibility.Visible : Visibility.Collapsed;
        ReaderMore.Visibility = reading ? Visibility.Visible : Visibility.Collapsed;
        EditorMore.Visibility = reading ? Visibility.Collapsed : Visibility.Visible;
        EditOnlyTools.Visibility = Visibility.Collapsed;
        EditorStatusControls.Visibility = !reading && ActualWidth >= 1080 ? Visibility.Visible : Visibility.Collapsed;
        StatusText.Visibility = Visibility.Visible;
        LocationText.Visibility = reading ? Visibility.Collapsed : Visibility.Visible;
        ReadingStatus.Visibility = reading ? Visibility.Visible : Visibility.Collapsed;
        FocusButton.Visibility = focusMode ? Visibility.Visible : Visibility.Collapsed;
        ShellExitFocusButton.Visibility = focusMode ? Visibility.Visible : Visibility.Collapsed;
        WritingStatsMenu.Visibility = HistoryMenu.Visibility = tab is { Kind: TextKind.Plain, File.IsReadOnlyTail: false } ? Visibility.Visible : Visibility.Collapsed;
        ShellStructureMenu.Visibility = tab?.Kind is TextKind.Json or TextKind.Jsonc ? Visibility.Visible : Visibility.Collapsed;
        ShellMarkdownMenu.Visibility = tab?.Kind == TextKind.Markdown ? Visibility.Visible : Visibility.Collapsed;
    }

    private void SidebarResizeCompleted(object sender, DragCompletedEventArgs e)
    {
        if (Sidebar.Visibility != Visibility.Visible) return;
        settings.SidebarWidth = Math.Clamp(SidebarColumn.ActualWidth, 160, 360);
        SchedulePersist();
        UpdateReadingWidths();
    }

    private void ShowFileInformation()
    {
        if (CurrentTab is not { } tab) return;
        var dialog = Dialogs.Shell(this, "文件信息与编码", Math.Min(510, SystemParameters.WorkArea.Width - 32));
        var panel = new StackPanel { Margin = new Thickness(22) };
        panel.Children.Add(new TextBlock { Text = tab.File.Title, FontSize = 18, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        panel.Children.Add(new TextBox { Text = tab.File.Path ?? "未命名文档", IsReadOnly = true, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 12, 0, 16) });
        ComboBox Field(string label, Array values, object selected)
        {
            panel.Children.Add(new TextBlock { Text = label, Margin = new Thickness(0, 10, 0, 6) });
            var box = new ComboBox { ItemsSource = values, SelectedItem = selected,
                ItemTemplate = (DataTemplate)FindResource("DocumentLabelTemplate") };
            panel.Children.Add(box); return box;
        }
        var kind = Field("文档类型", Enum.GetValues<TextKind>(), tab.Kind);
        var codec = Field("保存编码", Enum.GetValues<TextCodec>(), tab.File.Codec);
        var ending = Field("文件换行", Enum.GetValues<LineEnding>(), tab.File.LineEnding);
        kind.IsEnabled = codec.IsEnabled = ending.IsEnabled = !tab.File.IsReadOnlyTail;
        var actions = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 20, 0, 0) };
        var cancel = new Button { Content = "取消", IsCancel = true, Margin = new Thickness(0, 0, 8, 0) };
        var apply = new Button { Content = "应用", IsDefault = true, Style = (Style)FindResource("ShellPrimaryButton") };
        apply.SetResourceReference(Control.BackgroundProperty, "AccentBrush");
        apply.SetResourceReference(Control.ForegroundProperty, "AccentForegroundBrush");
        apply.Click += (_, _) => dialog.DialogResult = true;
        actions.Children.Add(cancel); actions.Children.Add(apply); panel.Children.Add(actions);
        dialog.Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        if (Modal(() => dialog.ShowDialog()) != true || CurrentTab != tab) return;
        KindCombo.SelectedItem = kind.SelectedItem;
        CodecCombo.SelectedItem = codec.SelectedItem;
        EndingCombo.SelectedItem = ending.SelectedItem;
    }
}
