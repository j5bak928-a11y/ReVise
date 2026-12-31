// ReVISE Desktop App — WPF matte dark Windows 11 UI (C# 5 compatible for built-in .NET Framework 4.8).
// Visual direction: calm matte charcoal surfaces, flat muted coral-rose accent (#D9536F), zero neon/gradients,
// paired with the geometric faceted "R" prism logo.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Shell;
using System.Windows.Threading;
using WinForms = System.Windows.Forms;
using Path = System.IO.Path;

namespace ReVISEApp
{
    public static class Program
    {
        [STAThread]
        public static int Main(string[] args)
        {
            Application app = new Application();
            app.ShutdownMode = ShutdownMode.OnMainWindowClose;
            ApplyDarkStyles(app);
            MainWindow win = new MainWindow(args);
            app.Run(win);
            return 0;
        }

        private static void ApplyDarkStyles(Application app)
        {
            const string xaml =
                "<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' " +
                "xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>" +
                "<Style x:Key='DarkScrollThumb' TargetType='Thumb'>" +
                "  <Setter Property='OverridesDefaultStyle' Value='True'/>" +
                "  <Setter Property='IsTabStop' Value='False'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='Thumb'>" +
                "        <Border x:Name='thumb' Background='#323646' CornerRadius='4' Margin='1'/>" +
                "        <ControlTemplate.Triggers>" +
                "          <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='thumb' Property='Background' Value='#4A5066'/></Trigger>" +
                "          <Trigger Property='IsDragging' Value='True'><Setter TargetName='thumb' Property='Background' Value='#5F6782'/></Trigger>" +
                "        </ControlTemplate.Triggers>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>" +
                "<Style x:Key='DarkScrollPageBtn' TargetType='RepeatButton'>" +
                "  <Setter Property='OverridesDefaultStyle' Value='True'/>" +
                "  <Setter Property='IsTabStop' Value='False'/>" +
                "  <Setter Property='Focusable' Value='False'/>" +
                "  <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate></Setter.Value></Setter>" +
                "</Style>" +
                "<Style TargetType='ScrollBar'>" +
                "  <Setter Property='Stylus.IsFlicksEnabled' Value='False'/>" +
                "  <Setter Property='Background' Value='Transparent'/>" +
                "  <Setter Property='Width' Value='8'/>" +
                "  <Setter Property='MinWidth' Value='8'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='ScrollBar'>" +
                "        <Grid x:Name='Bg' Background='Transparent' SnapsToDevicePixels='True'>" +
                "          <Track x:Name='PART_Track' IsDirectionReversed='True' IsEnabled='{TemplateBinding IsMouseOver}'>" +
                "            <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkScrollPageBtn}' Command='ScrollBar.PageUpCommand'/></Track.DecreaseRepeatButton>" +
                "            <Track.Thumb><Thumb Style='{StaticResource DarkScrollThumb}'/></Track.Thumb>" +
                "            <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkScrollPageBtn}' Command='ScrollBar.PageDownCommand'/></Track.IncreaseRepeatButton>" +
                "          </Track>" +
                "        </Grid>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "  <Style.Triggers>" +
                "    <Trigger Property='Orientation' Value='Horizontal'>" +
                "      <Setter Property='Width' Value='Auto'/>" +
                "      <Setter Property='MinWidth' Value='0'/>" +
                "      <Setter Property='Height' Value='8'/>" +
                "      <Setter Property='MinHeight' Value='8'/>" +
                "      <Setter Property='Template'>" +
                "        <Setter.Value>" +
                "          <ControlTemplate TargetType='ScrollBar'>" +
                "            <Grid Background='Transparent' SnapsToDevicePixels='True'>" +
                "              <Track x:Name='PART_Track' IsDirectionReversed='False'>" +
                "                <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkScrollPageBtn}' Command='ScrollBar.PageLeftCommand'/></Track.DecreaseRepeatButton>" +
                "                <Track.Thumb><Thumb Style='{StaticResource DarkScrollThumb}'/></Track.Thumb>" +
                "                <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkScrollPageBtn}' Command='ScrollBar.PageRightCommand'/></Track.IncreaseRepeatButton>" +
                "              </Track>" +
                "            </Grid>" +
                "          </ControlTemplate>" +
                "        </Setter.Value>" +
                "      </Setter>" +
                "    </Trigger>" +
                "  </Style.Triggers>" +
                "</Style>" +
                "<Style TargetType='ToolTip'>" +
                "  <Setter Property='Background' Value='#1F222C'/>" +
                "  <Setter Property='Foreground' Value='#ECEFF5'/>" +
                "  <Setter Property='BorderBrush' Value='#323646'/>" +
                "  <Setter Property='BorderThickness' Value='1'/>" +
                "  <Setter Property='Padding' Value='9,5'/>" +
                "  <Setter Property='FontSize' Value='12'/>" +
                "  <Setter Property='Template'>" +
                "    <Setter.Value>" +
                "      <ControlTemplate TargetType='ToolTip'>" +
                "        <Border Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='{TemplateBinding BorderThickness}' CornerRadius='6' Padding='{TemplateBinding Padding}'>" +
                "          <ContentPresenter/>" +
                "        </Border>" +
                "      </ControlTemplate>" +
                "    </Setter.Value>" +
                "  </Setter>" +
                "</Style>" +
                "</ResourceDictionary>";
            ResourceDictionary rd = (ResourceDictionary)XamlReader.Parse(xaml);
            app.Resources.MergedDictionaries.Add(rd);
        }
    }

    public sealed class MainWindow : Window
    {
        // Matte dark palette (strictly flat — zero neon glows, zero flashy gradients)
        private static readonly SolidColorBrush BgSidebar = Brush("#111216");
        private static readonly SolidColorBrush BgCanvas = Brush("#16181E");
        private static readonly SolidColorBrush BgCard = Brush("#1D1F27");
        private static readonly SolidColorBrush BgCardSubtle = Brush("#191B22");
        private static readonly SolidColorBrush BgHover = Brush("#242731");
        private static readonly SolidColorBrush BgInput = Brush("#181A21");
        private static readonly SolidColorBrush BgNavActive = Brush("#1E2029");
        private static readonly SolidColorBrush BorderSubtle = Brush("#272A35");
        private static readonly SolidColorBrush BorderCard = Brush("#2B2E3A");
        private static readonly SolidColorBrush BorderDash = Brush("#333746");
        private static readonly SolidColorBrush TextPrimary = Brush("#F1F3F7");
        private static readonly SolidColorBrush TextSecondary = Brush("#9BA2B2");
        private static readonly SolidColorBrush TextMuted = Brush("#6E7586");
        private static readonly SolidColorBrush AccentCoral = Brush("#D9536F");
        private static readonly SolidColorBrush AccentCoralHover = Brush("#E3627D");
        private static readonly SolidColorBrush PillGreenBg = Brush("#182D24");
        private static readonly SolidColorBrush PillGreenFg = Brush("#4CC38A");
        private static readonly SolidColorBrush PillAmberBg = Brush("#302819");
        private static readonly SolidColorBrush PillAmberFg = Brush("#E2B256");
        private static readonly SolidColorBrush PillRedBg = Brush("#311B21");
        private static readonly SolidColorBrush PillRedFg = Brush("#E06B7E");
        private static readonly SolidColorBrush PillNeutralBg = Brush("#252834");
        private static readonly SolidColorBrush PillNeutralFg = Brush("#B4BBC9");
        private static readonly SolidColorBrush ToggleOffTrack = Brush("#383C4A");

        private static SolidColorBrush Brush(string hex)
        {
            SolidColorBrush b = (SolidColorBrush)(new BrushConverter().ConvertFromString(hex));
            b.Freeze();
            return b;
        }

        [DllImport("dwmapi.dll")]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        private readonly string _appDir;
        private readonly string _bundledViseDir;
        private readonly string[] _startupArgs;

        private string _wingvinFolder;
        private WingVInStatus _status = new WingVInStatus();
        private LastRunSummary _lastRun = new LastRunSummary();
        private List<ModEntry> _mods = new List<ModEntry>();
        private CrashAnalysis _crash = new CrashAnalysis();
        private string _latestGitHubVersion;
        private ReleaseInfo _latestRelease;
        private string _latestRcVersion;
        private ReleaseInfo _latestRcRelease;
        private ReleaseInfo _modalRelease;
        private DateTime _lastUpdateCheckUtc = DateTime.MinValue;
        private bool _updateCheckInFlight = false;
        private bool _wasDeactivated = false;
        private string _dismissedUpdateVersion;
        private WindowState _lastWindowState = WindowState.Normal;
        private string _activeTab = "mods";
        private string _filterMode = "all"; // all, active, attention
        private string _searchQuery = "";
        private string _bannerText = "";
        private bool _bannerIsError = false;
        private string _actionLog = "";
        private string _lastBugZipPath = "";
        private bool _busy = false;

        // UI references
        private Grid _modalHost;
        private TextBlock _versionPillText;
        private TextBlock _navModsCount;
        private Border _navUpdatePill;
        private TextBlock _navUpdatePillText;
        private Ellipse _navLastRunDot;
        private Dictionary<string, Border> _navItems = new Dictionary<string, Border>();
        private Dictionary<string, Border> _navBars = new Dictionary<string, Border>();
        private Ellipse _wingvinDot;
        private TextBlock _wingvinTitle;
        private TextBlock _wingvinSub;
        private Button _launchBtn;
        private ContentControl _mainContent;
        private ScrollViewer _modsScroll;
        private double _modsScrollOffset = 0;
        private TextBlock _footerText;
        private DispatcherTimer _pollTimer;

        public MainWindow(string[] startupArgs)
        {
            _startupArgs = startupArgs ?? new string[0];
            _appDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
            _bundledViseDir = AppCore.GetBundledViseDir(_appDir);

            Title = "ReVISE";
            Width = 1080;
            Height = 700;
            MinWidth = 880;
            MinHeight = 580;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            Background = BgCanvas;
            Foreground = TextPrimary;
            FontFamily = new FontFamily("Segoe UI");
            UseLayoutRounding = true;
            SnapsToDevicePixels = true;

            WindowChrome chrome = new WindowChrome();
            chrome.CaptionHeight = 36;
            chrome.CornerRadius = new CornerRadius(10);
            chrome.GlassFrameThickness = new Thickness(0);
            chrome.ResizeBorderThickness = new Thickness(6);
            WindowChrome.SetWindowChrome(this, chrome);
            WindowStyle = WindowStyle.None;
            AllowsTransparency = false;

            SourceInitialized += OnSourceInitialized;
            Loaded += OnLoaded;
            Deactivated += delegate { _wasDeactivated = true; };
            Activated += OnWindowActivated;
            StateChanged += OnWindowStateChanged;
            PreviewKeyDown += OnWindowKeyDown;

            BuildShell();
        }

        private void OnWindowActivated(object sender, EventArgs e)
        {
            if (!_wasDeactivated) return;
            _wasDeactivated = false;
            TriggerUpdateCheck(true, false);
        }

        private void OnWindowStateChanged(object sender, EventArgs e)
        {
            if (_lastWindowState == WindowState.Minimized && WindowState != WindowState.Minimized)
            {
                TriggerUpdateCheck(true, false);
            }
            _lastWindowState = WindowState;
        }

        private void OnWindowKeyDown(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.Escape && _modalHost != null && _modalHost.Visibility == Visibility.Visible)
            {
                HideUpdateModal(true);
                e.Handled = true;
            }
        }

        private void OnSourceInitialized(object sender, EventArgs e)
        {
            try
            {
                IntPtr hwnd = new WindowInteropHelper(this).Handle;
                int dark = 1;
                DwmSetWindowAttribute(hwnd, 20, ref dark, sizeof(int)); // DWMWA_USE_IMMERSIVE_DARK_MODE
                int round = 2;
                DwmSetWindowAttribute(hwnd, 33, ref round, sizeof(int)); // DWMWA_WINDOW_CORNER_PREFERENCE = DWMWCP_ROUND
            }
            catch { }
        }

        private void OnLoaded(object sender, RoutedEventArgs e)
        {
            try { AppCore.CleanupOldSelfUpdateFiles(Process.GetCurrentProcess().MainModule.FileName); } catch { }

            // Auto-detect WingVIn
            List<string> found = AppCore.FindWingVInFolders(_appDir);
            string preferred = found.FirstOrDefault(f => AppCore.ReadModTomlVersion(Path.Combine(f, @"mods\vise")) != null)
                ?? found.FirstOrDefault();
            _wingvinFolder = preferred;
            RefreshAll();

            // If we just finished a self-update, show the Update Complete changelog modal right away!
            string updatedFrom;
            ReleaseInfo justInstalled = AppCore.ConsumeUpdateCompleteMarker(out updatedFrom);
            if (justInstalled != null)
            {
                SetBanner("ReVISE v" + justInstalled.Version + " installed!", false);
                ShowUpdateCompleteModal(justInstalled, updatedFrom);
            }
            else
            {
                // Background update check on open (never blocks UI; shows changelog modal if newer)
                TriggerUpdateCheck(true, false);
            }

            // Lightweight 3-second poll for WingVIn running state
            _pollTimer = new DispatcherTimer();
            _pollTimer.Interval = TimeSpan.FromSeconds(3);
            _pollTimer.Tick += delegate
            {
                if (_busy || string.IsNullOrEmpty(_wingvinFolder)) return;
                bool nowRunning = AppCore.FindRunningWingVInFolders().Any(x => string.Equals(x, _wingvinFolder, StringComparison.OrdinalIgnoreCase));
                if (nowRunning != _status.Running)
                {
                    RefreshAll();
                }
            };
            _pollTimer.Start();

            // Handle files passed on command line (dragged onto ReVISE.exe)
            string[] dropFiles = _startupArgs.Where(a => !string.IsNullOrEmpty(a) && (File.Exists(a) || Directory.Exists(a))).ToArray();
            if (dropFiles.Length > 0)
            {
                HandleDropItems(dropFiles);
            }
        }

        private void BuildShell()
        {
            Border rootFrame = new Border();
            rootFrame.Background = BgCanvas;
            rootFrame.BorderBrush = BorderSubtle;
            rootFrame.BorderThickness = new Thickness(1);

            Grid root = new Grid();
            root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(228) });
            root.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // Left sidebar
            Border sidebarBorder = new Border();
            sidebarBorder.Background = BgSidebar;
            sidebarBorder.BorderBrush = BorderSubtle;
            sidebarBorder.BorderThickness = new Thickness(0, 0, 1, 0);

            Grid sidebar = new Grid();
            sidebar.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Logo
            sidebar.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Nav
            sidebar.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Pinned WingVIn card

            // Brand header (geometric R prism from v2 + ReVISE + version pill)
            Grid brand = new Grid();
            brand.Margin = new Thickness(18, 22, 16, 22);
            brand.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            brand.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            brand.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            UIElement logo = CreatePrismLogo(30);
            Grid.SetColumn(logo, 0);
            brand.Children.Add(logo);

            TextBlock brandName = new TextBlock();
            brandName.Text = "ReVISE";
            brandName.FontSize = 16;
            brandName.FontWeight = FontWeights.SemiBold;
            brandName.Foreground = TextPrimary;
            brandName.VerticalAlignment = VerticalAlignment.Center;
            brandName.Margin = new Thickness(10, 0, 6, 0);
            Grid.SetColumn(brandName, 1);
            brand.Children.Add(brandName);

            Border verPill = new Border();
            verPill.Background = PillNeutralBg;
            verPill.CornerRadius = new CornerRadius(10);
            verPill.Padding = new Thickness(8, 2, 8, 2);
            verPill.VerticalAlignment = VerticalAlignment.Center;
            _versionPillText = new TextBlock();
            _versionPillText.Text = "v0.2.7";
            _versionPillText.FontSize = 11;
            _versionPillText.Foreground = TextSecondary;
            verPill.Child = _versionPillText;
            Grid.SetColumn(verPill, 2);
            brand.Children.Add(verPill);

            Grid.SetRow(brand, 0);
            sidebar.Children.Add(brand);

            // Navigation items
            StackPanel nav = new StackPanel();
            nav.Margin = new Thickness(0, 4, 0, 0);

            _navModsCount = new TextBlock { Text = "0", FontSize = 11, Foreground = TextSecondary };
            Border countPill = new Border { Background = PillNeutralBg, CornerRadius = new CornerRadius(9), Padding = new Thickness(7, 1, 7, 1), Child = _navModsCount, VerticalAlignment = VerticalAlignment.Center };
            nav.Children.Add(MakeNavItem("mods", "My Mods", "M3,5 L9,5 L11,7 L19,7 L19,17 L3,17 Z", countPill));

            _navUpdatePillText = new TextBlock { Text = "Checking", FontSize = 10.5, Foreground = TextSecondary };
            _navUpdatePill = new Border { Background = PillNeutralBg, CornerRadius = new CornerRadius(9), Padding = new Thickness(7, 2, 7, 2), Child = _navUpdatePillText, VerticalAlignment = VerticalAlignment.Center };
            nav.Children.Add(MakeNavItem("install", "Install & Update", "M11,3 L11,13 M7,9 L11,13 L15,9 M4,16 L18,16", _navUpdatePill));

            _navLastRunDot = new Ellipse { Width = 7, Height = 7, Fill = PillGreenFg, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 4, 0) };
            nav.Children.Add(MakeNavItem("lastrun", "Last Run", "M11,3 A8,8 0 1 1 10.99,3 Z M11,6 L11,11 L14.5,12.5", _navLastRunDot));

            nav.Children.Add(MakeNavItem("crash", "Crash Helper", "M11,3 L20,18 L2,18 Z M11,9 L11,13 M11,15.5 L11,16", null));
            nav.Children.Add(MakeNavItem("bug", "Bug Report", "M7,8 L15,8 L15,15 C15,17 13,18 11,18 C9,18 7,17 7,15 Z M8,8 L8,6 C8,4.5 9.5,4 11,4 C12.5,4 14,4.5 14,6 L14,8 M4,11 L7,11 M15,11 L18,11 M4.5,15 L7,14 M15,14 L17.5,15", null));

            Grid.SetRow(nav, 1);
            sidebar.Children.Add(nav);

            // Pinned bottom WingVIn card
            Border bottomCard = new Border();
            bottomCard.Background = BgCardSubtle;
            bottomCard.BorderBrush = BorderCard;
            bottomCard.BorderThickness = new Thickness(1);
            bottomCard.CornerRadius = new CornerRadius(10);
            bottomCard.Margin = new Thickness(14, 10, 14, 16);
            bottomCard.Padding = new Thickness(12, 12, 12, 12);

            StackPanel bcStack = new StackPanel();
            StackPanel statusRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            _wingvinDot = new Ellipse { Width = 7, Height = 7, Fill = PillGreenFg, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 7, 0) };
            _wingvinTitle = new TextBlock { Text = "WingVIn • Ready", FontSize = 12.5, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary, TextTrimming = TextTrimming.CharacterEllipsis };
            statusRow.Children.Add(_wingvinDot);
            statusRow.Children.Add(_wingvinTitle);
            bcStack.Children.Add(statusRow);

            _wingvinSub = new TextBlock { Text = "Closed", FontSize = 11, Foreground = TextSecondary, Margin = new Thickness(14, 3, 0, 10), TextTrimming = TextTrimming.CharacterEllipsis };
            bcStack.Children.Add(_wingvinSub);

            _launchBtn = MakePrimaryButton("Launch WingVIn", OnLaunchWingVIn);
            _launchBtn.HorizontalAlignment = HorizontalAlignment.Stretch;
            _launchBtn.Height = 34;
            bcStack.Children.Add(_launchBtn);

            bottomCard.Child = bcStack;
            Grid.SetRow(bottomCard, 2);
            sidebar.Children.Add(bottomCard);

            sidebarBorder.Child = sidebar;
            Grid.SetColumn(sidebarBorder, 0);
            root.Children.Add(sidebarBorder);

            // Right main pane
            Grid right = new Grid();
            right.RowDefinitions.Add(new RowDefinition { Height = new GridLength(36) }); // Caption bar
            right.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Tab content
            right.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Footer

            // Caption controls
            StackPanel captionBtns = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top };
            captionBtns.Children.Add(MakeCaptionButton("─", delegate { WindowState = WindowState.Minimized; }, false));
            captionBtns.Children.Add(MakeCaptionButton("□", delegate { WindowState = (WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized); }, false));
            captionBtns.Children.Add(MakeCaptionButton("✕", delegate { Close(); }, true));
            Grid.SetRow(captionBtns, 0);
            right.Children.Add(captionBtns);

            _mainContent = new ContentControl();
            _mainContent.Margin = new Thickness(28, 2, 28, 8);
            Grid.SetRow(_mainContent, 1);
            right.Children.Add(_mainContent);

            // Bottom status bar
            Border footer = new Border();
            footer.BorderBrush = BorderSubtle;
            footer.BorderThickness = new Thickness(0, 1, 0, 0);
            footer.Padding = new Thickness(28, 9, 28, 10);
            _footerText = new TextBlock { Text = "Ready", FontSize = 11.5, Foreground = TextMuted };
            footer.Child = _footerText;
            Grid.SetRow(footer, 2);
            right.Children.Add(footer);

            Grid.SetColumn(right, 1);
            root.Children.Add(right);

            Grid shellHost = new Grid();
            shellHost.Children.Add(root);

            _modalHost = new Grid();
            _modalHost.Background = new SolidColorBrush(Color.FromArgb(184, 9, 10, 14));
            _modalHost.Visibility = Visibility.Collapsed;
            Panel.SetZIndex(_modalHost, 100);
            shellHost.Children.Add(_modalHost);

            rootFrame.Child = shellHost;
            Content = rootFrame;
            SetActiveTab("mods");
        }

        // Geometric faceted "R" prism logo (matching v2 concept, clean flat matte facets)
        private static UIElement CreatePrismLogo(double size)
        {
            Border badge = new Border();
            badge.Width = size;
            badge.Height = size;
            badge.CornerRadius = new CornerRadius(7);
            badge.Background = Brush("#1B1921");
            badge.BorderBrush = Brush("#3E2E38");
            badge.BorderThickness = new Thickness(1);

            Canvas c = new Canvas { Width = 24, Height = 24 };
            Action<string, string> poly = delegate(string pts, string hex)
            {
                Polygon p = new Polygon();
                p.Fill = Brush(hex);
                p.Points = PointCollection.Parse(pts);
                c.Children.Add(p);
            };
            poly("6.5,4.8 9.8,4.8 9.8,19.2 6.5,19.2", "#CE4663");
            poly("9.8,4.8 16.0,4.8 18.0,7.8 14.0,9.8 9.8,7.8", "#F08E76");
            poly("18.0,7.8 17.2,11.6 13.5,13.4 9.8,12.4 14.0,9.8", "#E46278");
            poly("9.8,7.8 14.0,9.8 9.8,10.8", "#F6A88E");
            poly("10.8,12.4 14.4,12.6 18.0,19.2 14.4,19.2", "#EC7472");
            poly("9.8,12.4 10.8,12.4 14.4,19.2 11.6,15.8", "#B83856");

            Viewbox vb = new Viewbox { Child = c, Margin = new Thickness(2) };
            badge.Child = vb;
            return badge;
        }

        private Border MakeNavItem(string key, string label, string iconData, UIElement rightBadge)
        {
            Border row = new Border();
            row.Height = 40;
            row.Background = Brushes.Transparent;
            row.Cursor = Cursors.Hand;
            row.Margin = new Thickness(0, 1, 0, 1);

            Grid g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(3) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(36) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            Border bar = new Border { Width = 3, Background = Brushes.Transparent, CornerRadius = new CornerRadius(0, 2, 2, 0), Margin = new Thickness(0, 6, 0, 6) };
            Grid.SetColumn(bar, 0);
            g.Children.Add(bar);

            System.Windows.Shapes.Path icon = new System.Windows.Shapes.Path();
            icon.Data = Geometry.Parse(iconData);
            icon.Stroke = TextSecondary;
            icon.StrokeThickness = 1.4;
            icon.StrokeStartLineCap = PenLineCap.Round;
            icon.StrokeEndLineCap = PenLineCap.Round;
            icon.StrokeLineJoin = PenLineJoin.Round;
            icon.Width = 16;
            icon.Height = 16;
            icon.Stretch = Stretch.Uniform;
            icon.HorizontalAlignment = HorizontalAlignment.Center;
            icon.VerticalAlignment = VerticalAlignment.Center;
            icon.Margin = new Thickness(12, 0, 0, 0);
            Grid.SetColumn(icon, 1);
            g.Children.Add(icon);

            TextBlock tb = new TextBlock { Text = label, FontSize = 13, Foreground = TextSecondary, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(6, 0, 6, 0) };
            Grid.SetColumn(tb, 2);
            g.Children.Add(tb);

            if (rightBadge != null)
            {
                FrameworkElement fe = rightBadge as FrameworkElement;
                if (fe != null) fe.Margin = new Thickness(0, 0, 14, 0);
                Grid.SetColumn(rightBadge, 3);
                g.Children.Add(rightBadge);
            }

            row.Child = g;
            row.Tag = new object[] { tb, icon };
            row.MouseEnter += delegate { if (_activeTab != key) row.Background = Brush("#181A22"); };
            row.MouseLeave += delegate { if (_activeTab != key) row.Background = Brushes.Transparent; };
            row.MouseLeftButtonUp += delegate { SetActiveTab(key); };

            _navItems[key] = row;
            _navBars[key] = bar;
            return row;
        }

        private Button MakeCaptionButton(string symbol, RoutedEventHandler onClick, bool isClose)
        {
            Button btn = new Button();
            btn.Content = symbol;
            btn.Width = 44;
            btn.Height = 32;
            btn.FontSize = 11;
            btn.Foreground = TextSecondary;
            btn.Background = Brushes.Transparent;
            btn.BorderThickness = new Thickness(0);
            btn.Cursor = Cursors.Hand;
            WindowChrome.SetIsHitTestVisibleInChrome(btn, true);

            ControlTemplate tpl = new ControlTemplate(typeof(Button));
            FrameworkElementFactory bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            FrameworkElementFactory cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            Trigger hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            hover.Setters.Add(new Setter(Border.BackgroundProperty, isClose ? Brush("#C42B1C") : BgHover, "bd"));
            hover.Setters.Add(new Setter(Control.ForegroundProperty, TextPrimary));
            tpl.Triggers.Add(hover);

            btn.Template = tpl;
            btn.Click += onClick;
            return btn;
        }

        private Button MakePrimaryButton(string text, RoutedEventHandler onClick)
        {
            Button btn = new Button();
            btn.Content = text;
            btn.Height = 34;
            btn.Padding = new Thickness(16, 0, 16, 0);
            btn.FontSize = 13;
            btn.FontWeight = FontWeights.SemiBold;
            btn.Foreground = TextPrimary;
            btn.Background = AccentCoral;
            btn.BorderThickness = new Thickness(0);
            btn.Cursor = Cursors.Hand;

            ControlTemplate tpl = new ControlTemplate(typeof(Button));
            FrameworkElementFactory bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            bd.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
            FrameworkElementFactory cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            Trigger hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            hover.Setters.Add(new Setter(Border.BackgroundProperty, AccentCoralHover, "bd"));
            tpl.Triggers.Add(hover);
            Trigger dis = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
            dis.Setters.Add(new Setter(UIElement.OpacityProperty, 0.45));
            tpl.Triggers.Add(dis);

            btn.Template = tpl;
            btn.Click += onClick;
            return btn;
        }

        private Button MakeSecondaryButton(string text, RoutedEventHandler onClick)
        {
            Button btn = new Button();
            btn.Content = text;
            btn.Height = 32;
            btn.Padding = new Thickness(13, 0, 13, 0);
            btn.FontSize = 12.5;
            btn.Foreground = TextPrimary;
            btn.Background = BgCard;
            btn.BorderBrush = BorderCard;
            btn.BorderThickness = new Thickness(1);
            btn.Cursor = Cursors.Hand;

            ControlTemplate tpl = new ControlTemplate(typeof(Button));
            FrameworkElementFactory bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.BackgroundProperty, new TemplateBindingExtension(Control.BackgroundProperty));
            bd.SetValue(Border.BorderBrushProperty, new TemplateBindingExtension(Control.BorderBrushProperty));
            bd.SetValue(Border.BorderThicknessProperty, new TemplateBindingExtension(Control.BorderThicknessProperty));
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(7));
            bd.SetValue(Border.PaddingProperty, new TemplateBindingExtension(Control.PaddingProperty));
            FrameworkElementFactory cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            Trigger hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            hover.Setters.Add(new Setter(Border.BackgroundProperty, BgHover, "bd"));
            tpl.Triggers.Add(hover);
            Trigger dis = new Trigger { Property = UIElement.IsEnabledProperty, Value = false };
            dis.Setters.Add(new Setter(UIElement.OpacityProperty, 0.45));
            tpl.Triggers.Add(dis);

            btn.Template = tpl;
            btn.Click += onClick;
            return btn;
        }

        private Button MakeIconButton(string pathData, string tooltip, RoutedEventHandler onClick)
        {
            Button btn = new Button();
            btn.Width = 28;
            btn.Height = 28;
            btn.ToolTip = tooltip;
            btn.Background = Brushes.Transparent;
            btn.BorderThickness = new Thickness(0);
            btn.Cursor = Cursors.Hand;

            System.Windows.Shapes.Path p = new System.Windows.Shapes.Path();
            p.Data = Geometry.Parse(pathData);
            p.Stroke = TextSecondary;
            p.StrokeThickness = 1.4;
            p.StrokeStartLineCap = PenLineCap.Round;
            p.StrokeEndLineCap = PenLineCap.Round;
            p.StrokeLineJoin = PenLineJoin.Round;
            p.Width = 14;
            p.Height = 14;
            p.Stretch = Stretch.Uniform;
            btn.Content = p;

            ControlTemplate tpl = new ControlTemplate(typeof(Button));
            FrameworkElementFactory bd = new FrameworkElementFactory(typeof(Border));
            bd.Name = "bd";
            bd.SetValue(Border.BackgroundProperty, Brushes.Transparent);
            bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(6));
            FrameworkElementFactory cp = new FrameworkElementFactory(typeof(ContentPresenter));
            cp.SetValue(ContentPresenter.HorizontalAlignmentProperty, HorizontalAlignment.Center);
            cp.SetValue(ContentPresenter.VerticalAlignmentProperty, VerticalAlignment.Center);
            bd.AppendChild(cp);
            tpl.VisualTree = bd;

            Trigger hover = new Trigger { Property = UIElement.IsMouseOverProperty, Value = true };
            hover.Setters.Add(new Setter(Border.BackgroundProperty, BgHover, "bd"));
            tpl.Triggers.Add(hover);

            btn.Template = tpl;
            btn.Click += onClick;
            return btn;
        }

        private UIElement MakeToggleSwitch(bool isOn, bool enabled, Action<bool> onChanged)
        {
            Color onCol = (Color)ColorConverter.ConvertFromString("#D9536F");
            Color offCol = (Color)ColorConverter.ConvertFromString("#383C4A");
            SolidColorBrush trackBrush = new SolidColorBrush(isOn ? onCol : offCol);

            Border track = new Border();
            track.Width = 38;
            track.Height = 20;
            track.CornerRadius = new CornerRadius(10);
            track.Background = trackBrush;
            track.Opacity = enabled ? 1.0 : 0.45;
            track.Cursor = enabled ? Cursors.Hand : Cursors.Arrow;
            track.VerticalAlignment = VerticalAlignment.Center;
            track.Margin = new Thickness(8, 0, 6, 0);

            Canvas c = new Canvas { Width = 38, Height = 20 };
            TranslateTransform xform = new TranslateTransform(isOn ? 18.0 : 0.0, 0.0);
            Ellipse knob = new Ellipse();
            knob.Width = 14;
            knob.Height = 14;
            knob.Fill = TextPrimary;
            knob.RenderTransform = xform;
            Canvas.SetLeft(knob, 3);
            Canvas.SetTop(knob, 3);
            c.Children.Add(knob);
            track.Child = c;

            if (enabled)
            {
                bool current = isOn;
                bool animating = false;
                track.MouseLeftButtonUp += delegate
                {
                    if (animating) return;
                    animating = true;
                    bool next = !current;
                    current = next;
                    CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
                    DoubleAnimation slide = new DoubleAnimation(next ? 18.0 : 0.0, TimeSpan.FromMilliseconds(140)) { EasingFunction = ease };
                    ColorAnimation colorAnim = new ColorAnimation(next ? onCol : offCol, TimeSpan.FromMilliseconds(140));
                    slide.Completed += delegate
                    {
                        animating = false;
                        onChanged(next);
                    };
                    xform.BeginAnimation(TranslateTransform.XProperty, slide);
                    trackBrush.BeginAnimation(SolidColorBrush.ColorProperty, colorAnim);
                };
            }
            return track;
        }

        private void SetActiveTab(string tab)
        {
            bool changed = _activeTab != tab;
            _activeTab = tab;
            foreach (KeyValuePair<string, Border> kv in _navItems)
            {
                bool active = kv.Key == tab;
                kv.Value.Background = active ? BgNavActive : Brushes.Transparent;
                _navBars[kv.Key].Background = active ? AccentCoral : Brushes.Transparent;
                object[] parts = (object[])kv.Value.Tag;
                TextBlock tb = (TextBlock)parts[0];
                System.Windows.Shapes.Path ic = (System.Windows.Shapes.Path)parts[1];
                tb.Foreground = active ? TextPrimary : TextSecondary;
                tb.FontWeight = active ? FontWeights.Medium : FontWeights.Normal;
                ic.Stroke = active ? TextPrimary : TextSecondary;
            }
            RenderActiveTab(changed);
        }

        private void RefreshAll()
        {
            if (_modsScroll != null) _modsScrollOffset = _modsScroll.VerticalOffset;
            _status = AppCore.InspectWingVIn(_wingvinFolder, _appDir);
            _lastRun = _status.Found ? AppCore.ParseLastRun(_status.Folder) : new LastRunSummary();
            _mods = _status.Found ? AppCore.ScanMods(_status.Folder, _lastRun) : new List<ModEntry>();
            _crash = _status.Found ? AppCore.AnalyzeLatestCrash(_status.Folder, _mods, _lastRun) : new CrashAnalysis();
            UpdateChromeStatus();
            RenderActiveTab(false);
        }

        private void UpdateChromeStatus()
        {
            string displayVer = _status.InstalledReVISEVersion ?? _status.BundledReVISEVersion ?? "0.2.7";
            _versionPillText.Text = "v" + displayVer;
            _navModsCount.Text = _mods.Count.ToString();

            // Update pill
            if (!_status.Found || string.IsNullOrEmpty(_status.InstalledReVISEVersion))
            {
                _navUpdatePill.Background = PillAmberBg;
                _navUpdatePillText.Foreground = PillAmberFg;
                _navUpdatePillText.Text = "Install";
            }
            else if (AppCore.IsVersionNewer(_status.BundledReVISEVersion, _status.InstalledReVISEVersion) ||
                     AppCore.IsVersionNewer(_latestGitHubVersion, _status.InstalledReVISEVersion))
            {
                _navUpdatePill.Background = PillAmberBg;
                _navUpdatePillText.Foreground = PillAmberFg;
                _navUpdatePillText.Text = "Update";
            }
            else
            {
                _navUpdatePill.Background = PillNeutralBg;
                _navUpdatePillText.Foreground = TextSecondary;
                _navUpdatePillText.Text = "Up to date";
            }

            // Last run indicator dot
            if (!_lastRun.HasLog) _navLastRunDot.Fill = TextMuted;
            else if (_lastRun.FailedMods.Count > 0 || _lastRun.Clashes.Count > 0) _navLastRunDot.Fill = PillAmberFg;
            else _navLastRunDot.Fill = PillGreenFg;

            // WingVIn pinned card
            if (!_status.Found)
            {
                _wingvinDot.Fill = PillAmberFg;
                _wingvinTitle.Text = "WingVIn not found";
                _wingvinSub.Text = "Pick folder in Install & Update";
                _launchBtn.IsEnabled = false;
                _launchBtn.Content = "WingVIn Not Found";
            }
            else if (_status.Running)
            {
                _wingvinDot.Fill = PillGreenFg;
                _wingvinTitle.Text = string.IsNullOrEmpty(_status.WingVInVersion)
                    ? "WingVIn"
                    : "WingVIn " + _status.WingVInVersion;
                _wingvinSub.Text = "Running • " + _status.LastBackupText;
                _launchBtn.IsEnabled = false;
                _launchBtn.Content = "WingVIn Running";
            }
            else
            {
                _wingvinDot.Fill = PillGreenFg;
                _wingvinTitle.Text = string.IsNullOrEmpty(_status.WingVInVersion)
                    ? "WingVIn • Ready"
                    : "WingVIn " + _status.WingVInVersion + " • Ready";
                _wingvinSub.Text = _status.LastBackupText;
                _launchBtn.IsEnabled = true;
                _launchBtn.Content = "Launch WingVIn";
            }

            // Footer
            int totalLoaded = _lastRun.LoadedMods.Count;
            int totalFailed = _lastRun.FailedMods.Count;
            string runSummary = !_lastRun.HasLog
                ? "No game run logged yet"
                : string.Format("Last run: {0} of {1} mods started cleanly", totalLoaded, totalLoaded + totalFailed);
            string clashSummary = _lastRun.Clashes.Count == 1 ? "1 clash found" : (_lastRun.Clashes.Count + " clashes found");
            string verState = AppCore.IsVersionNewer(_latestGitHubVersion, displayVer)
                ? "v" + _latestGitHubVersion + " available"
                : "v" + displayVer + " Up to date";
            _footerText.Text = runSummary + "   •   " + clashSummary + "   •   " + verState;
        }

        private void RenderActiveTab()
        {
            RenderActiveTab(false);
        }

        private void RenderActiveTab(bool animate)
        {
            UIElement view = null;
            if (_activeTab == "mods") view = BuildModsView();
            else if (_activeTab == "install") view = BuildInstallView();
            else if (_activeTab == "lastrun") view = BuildLastRunView();
            else if (_activeTab == "crash") view = BuildCrashView();
            else if (_activeTab == "bug") view = BuildBugReportView();

            _mainContent.Content = view;
            if (animate && view != null)
            {
                TranslateTransform tt = new TranslateTransform(0, 7);
                view.RenderTransform = tt;
                view.Opacity = 0;
                CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
                view.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(150)) { EasingFunction = ease });
                tt.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(7, 0, TimeSpan.FromMilliseconds(160)) { EasingFunction = ease });
            }
            if (_activeTab == "mods" && _modsScroll != null && _modsScrollOffset > 0)
            {
                double target = _modsScrollOffset;
                Dispatcher.BeginInvoke((Action)delegate
                {
                    if (_modsScroll != null) _modsScroll.ScrollToVerticalOffset(target);
                }, DispatcherPriority.Loaded);
            }
        }

        private ScrollViewer MakeSmoothScrollViewer()
        {
            ScrollViewer sv = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
            };
            double target = 0.0;
            bool running = false;
            long lastTicks = 0L;
            EventHandler renderHandler = null;

            renderHandler = delegate
            {
                long now = Stopwatch.GetTimestamp();
                double dt = lastTicks > 0 ? (double)(now - lastTicks) / Stopwatch.Frequency : 0.016;
                if (dt > 0.05) dt = 0.05;
                lastTicks = now;

                double current = sv.VerticalOffset;
                double max = sv.ScrollableHeight;
                if (target < 0.0) target = 0.0;
                if (target > max) target = max;

                double diff = target - current;
                if (Math.Abs(diff) < 0.35)
                {
                    sv.ScrollToVerticalOffset(target);
                    CompositionTarget.Rendering -= renderHandler;
                    running = false;
                    return;
                }
                double alpha = 1.0 - Math.Exp(-14.0 * dt);
                sv.ScrollToVerticalOffset(current + diff * alpha);
            };

            sv.PreviewMouseWheel += delegate(object s, MouseWheelEventArgs ev)
            {
                if (sv.ScrollableHeight <= 0) return;
                ev.Handled = true;
                if (!running)
                {
                    target = sv.VerticalOffset;
                    lastTicks = Stopwatch.GetTimestamp();
                    running = true;
                    CompositionTarget.Rendering += renderHandler;
                }
                target -= ev.Delta * 0.9;
                if (target < 0.0) target = 0.0;
                if (target > sv.ScrollableHeight) target = sv.ScrollableHeight;
            };

            sv.Unloaded += delegate
            {
                if (running)
                {
                    CompositionTarget.Rendering -= renderHandler;
                    running = false;
                }
            };

            return sv;
        }

        // ==================== VIEW 1: MY MODS ====================
        private UIElement BuildModsView()
        {
            Grid g = new Grid();
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Header
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Banner (optional)
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Drop zone
            g.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Search + Filters
            g.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // List

            // Header row
            Grid hdr = new Grid { Margin = new Thickness(0, 0, 0, 16) };
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            StackPanel titleStack = new StackPanel();
            titleStack.Children.Add(new TextBlock { Text = "My Mods", FontSize = 22, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            titleStack.Children.Add(new TextBlock { Text = "Drop mods here — ReVISE places and loads each mod the right way", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 0) });
            Grid.SetColumn(titleStack, 0);
            hdr.Children.Add(titleStack);

            StackPanel topBtns = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            Button openFolderBtn = MakeSecondaryButton("Open Folder", OnOpenModsFolder);
            openFolderBtn.Margin = new Thickness(0, 0, 8, 0);
            Button bugBtn = MakeSecondaryButton("Make Bug Report", delegate { RunBugReportAction(); });
            topBtns.Children.Add(openFolderBtn);
            topBtns.Children.Add(bugBtn);
            Grid.SetColumn(topBtns, 1);
            hdr.Children.Add(topBtns);

            Grid.SetRow(hdr, 0);
            g.Children.Add(hdr);

            // Optional feedback banner
            if (!string.IsNullOrEmpty(_bannerText))
            {
                Border banner = new Border();
                banner.Background = _bannerIsError ? PillRedBg : BgCard;
                banner.BorderBrush = _bannerIsError ? PillRedFg : BorderCard;
                banner.BorderThickness = new Thickness(1);
                banner.CornerRadius = new CornerRadius(8);
                banner.Padding = new Thickness(12, 9, 12, 9);
                banner.Margin = new Thickness(0, 0, 0, 12);

                Grid bg = new Grid();
                bg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                bg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                TextBlock bt = new TextBlock { Text = _bannerText, FontSize = 12.5, Foreground = _bannerIsError ? PillRedFg : TextPrimary, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
                Grid.SetColumn(bt, 0);
                bg.Children.Add(bt);
                Button dismiss = MakeIconButton("M5,5 L15,15 M15,5 L5,15", "Dismiss", delegate { _bannerText = ""; RenderActiveTab(); });
                Grid.SetColumn(dismiss, 1);
                bg.Children.Add(dismiss);
                banner.Child = bg;
                Grid.SetRow(banner, 1);
                g.Children.Add(banner);
            }

            // Drag-and-drop zone (dashed flat border, zero gradient)
            Grid dropHost = new Grid { Margin = new Thickness(0, 0, 0, 14), AllowDrop = true };
            Rectangle dashRect = new Rectangle();
            dashRect.RadiusX = 9;
            dashRect.RadiusY = 9;
            dashRect.Fill = BgCardSubtle;
            dashRect.Stroke = BorderDash;
            dashRect.StrokeThickness = 1.2;
            dashRect.StrokeDashArray = new DoubleCollection(new double[] { 4, 3 });
            dropHost.Children.Add(dashRect);

            Grid dropInner = new Grid { Margin = new Thickness(18, 16, 18, 16) };
            dropInner.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            dropInner.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            dropInner.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            Border uploadBox = new Border { Width = 38, Height = 38, CornerRadius = new CornerRadius(8), Background = BgCard, BorderBrush = BorderCard, BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center };
            System.Windows.Shapes.Path upIcon = new System.Windows.Shapes.Path { Data = Geometry.Parse("M11,15 L11,5 M7,9 L11,5 L15,9 M4,17 L18,17"), Stroke = TextSecondary, StrokeThickness = 1.5, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, Width = 16, Height = 16, Stretch = Stretch.Uniform };
            uploadBox.Child = upIcon;
            Grid.SetColumn(uploadBox, 0);
            dropInner.Children.Add(uploadBox);

            StackPanel dropText = new StackPanel { Margin = new Thickness(14, 0, 14, 0), VerticalAlignment = VerticalAlignment.Center };
            dropText.Children.Add(new TextBlock { Text = "Drop any mod here to install", FontSize = 14, FontWeight = FontWeights.Medium, Foreground = TextPrimary });
            StackPanel chips = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 6, 0, 0) };
            foreach (string fmt in new string[] { "ZIP", "7Z", "ASI", "DLL", "LUAU", "FOLDER" })
            {
                Border chip = new Border { Background = BgCard, BorderBrush = BorderCard, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(5), Padding = new Thickness(7, 2, 7, 2), Margin = new Thickness(0, 0, 6, 0) };
                chip.Child = new TextBlock { Text = fmt, FontSize = 10.5, Foreground = TextSecondary };
                chips.Children.Add(chip);
            }
            dropText.Children.Add(chips);
            Grid.SetColumn(dropText, 1);
            dropInner.Children.Add(dropText);

            Button browseBtn = MakeSecondaryButton("Browse Files", OnBrowseModFiles);
            browseBtn.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(browseBtn, 2);
            dropInner.Children.Add(browseBtn);

            dropHost.Children.Add(dropInner);
            dropHost.DragEnter += delegate(object s, DragEventArgs ev)
            {
                if (ev.Data.GetDataPresent(DataFormats.FileDrop))
                {
                    ev.Effects = DragDropEffects.Copy;
                    dashRect.Stroke = AccentCoral;
                    dashRect.Fill = Brush("#1D1B22");
                }
                else ev.Effects = DragDropEffects.None;
                ev.Handled = true;
            };
            dropHost.DragLeave += delegate
            {
                dashRect.Stroke = BorderDash;
                dashRect.Fill = BgCardSubtle;
            };
            dropHost.Drop += delegate(object s, DragEventArgs ev)
            {
                dashRect.Stroke = BorderDash;
                dashRect.Fill = BgCardSubtle;
                if (ev.Data.GetDataPresent(DataFormats.FileDrop))
                {
                    string[] paths = (string[])ev.Data.GetData(DataFormats.FileDrop);
                    HandleDropItems(paths);
                }
                ev.Handled = true;
            };

            Grid.SetRow(dropHost, 2);
            g.Children.Add(dropHost);

            // Search + segmented filter tabs
            Grid barRow = new Grid { Margin = new Thickness(0, 0, 0, 12) };
            barRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(280) });
            barRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            barRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            Border searchBox = new Border { Background = BgInput, BorderBrush = BorderCard, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(7), Height = 32, Padding = new Thickness(10, 0, 10, 0) };
            Grid sg = new Grid();
            TextBox tb = new TextBox { Text = _searchQuery, Background = Brushes.Transparent, Foreground = TextPrimary, CaretBrush = TextPrimary, BorderThickness = new Thickness(0), VerticalContentAlignment = VerticalAlignment.Center, FontSize = 12.5 };
            TextBlock ph = new TextBlock { Text = string.Format("Search {0} mods...", _mods.Count), Foreground = TextMuted, VerticalAlignment = VerticalAlignment.Center, FontSize = 12.5, IsHitTestVisible = false, Visibility = string.IsNullOrEmpty(_searchQuery) ? Visibility.Visible : Visibility.Collapsed };
            tb.TextChanged += delegate
            {
                _searchQuery = tb.Text;
                ph.Visibility = string.IsNullOrEmpty(_searchQuery) ? Visibility.Visible : Visibility.Collapsed;
                RebuildModListPanel((StackPanel)g.Tag);
            };
            sg.Children.Add(ph);
            sg.Children.Add(tb);
            searchBox.Child = sg;
            Grid.SetColumn(searchBox, 0);
            barRow.Children.Add(searchBox);

            int activeCount = _mods.Count(m => m.Enabled);
            int attnCount = _mods.Count(m => m.Status != ModStatus.Ready);

            Border segBorder = new Border { Background = BgCardSubtle, BorderBrush = BorderCard, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(7), Padding = new Thickness(3) };
            StackPanel seg = new StackPanel { Orientation = Orientation.Horizontal };
            seg.Children.Add(MakeFilterChip("all", "All", _mods.Count));
            seg.Children.Add(MakeFilterChip("active", "Active", activeCount));
            seg.Children.Add(MakeFilterChip("attention", "Needs Attention", attnCount));
            segBorder.Child = seg;
            Grid.SetColumn(segBorder, 2);
            barRow.Children.Add(segBorder);

            Grid.SetRow(barRow, 3);
            g.Children.Add(barRow);

            // Mod cards list
            ScrollViewer sv = MakeSmoothScrollViewer();
            sv.ScrollChanged += delegate { _modsScrollOffset = sv.VerticalOffset; };
            _modsScroll = sv;
            StackPanel listPanel = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };
            g.Tag = listPanel;
            RebuildModListPanel(listPanel);
            sv.Content = listPanel;
            Grid.SetRow(sv, 4);
            g.Children.Add(sv);

            return g;
        }

        private UIElement MakeFilterChip(string mode, string label, int count)
        {
            bool selected = _filterMode == mode;
            Border b = new Border();
            b.Background = selected ? BgHover : Brushes.Transparent;
            b.CornerRadius = new CornerRadius(5);
            b.Padding = new Thickness(10, 4, 10, 4);
            b.Cursor = Cursors.Hand;

            StackPanel sp = new StackPanel { Orientation = Orientation.Horizontal };
            sp.Children.Add(new TextBlock { Text = label, FontSize = 12, Foreground = selected ? TextPrimary : TextSecondary, FontWeight = selected ? FontWeights.Medium : FontWeights.Normal });
            Border cPill = new Border { Background = selected ? PillNeutralBg : BgCard, CornerRadius = new CornerRadius(8), Padding = new Thickness(5, 0, 5, 0), Margin = new Thickness(6, 0, 0, 0) };
            cPill.Child = new TextBlock { Text = count.ToString(), FontSize = 10.5, Foreground = TextSecondary };
            sp.Children.Add(cPill);
            b.Child = sp;

            b.MouseLeftButtonUp += delegate { _filterMode = mode; RenderActiveTab(); };
            return b;
        }

        private void RebuildModListPanel(StackPanel panel)
        {
            if (panel == null) return;
            panel.Children.Clear();

            if (!_status.Found)
            {
                panel.Children.Add(MakeEmptyState("WingVIn folder not found yet", "Open Install & Update to choose your WingVIn folder."));
                return;
            }

            IEnumerable<ModEntry> items = _mods;
            if (_filterMode == "active") items = items.Where(m => m.Enabled);
            else if (_filterMode == "attention") items = items.Where(m => m.Status != ModStatus.Ready);

            if (!string.IsNullOrEmpty(_searchQuery))
            {
                string q = _searchQuery.Trim();
                items = items.Where(m =>
                    (m.Name != null && m.Name.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) ||
                    (m.CategoryLabel != null && m.CategoryLabel.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0));
            }

            List<ModEntry> shown = items.ToList();
            if (shown.Count == 0)
            {
                panel.Children.Add(MakeEmptyState(
                    _mods.Count == 0 ? "No mods installed yet" : "No mods match your filter",
                    _mods.Count == 0 ? "Drop a ZIP, .7z, .asi, .dll, or .luau file above to add your first mod." : "Try clearing your search or switching back to All."));
                return;
            }

            foreach (ModEntry mod in shown)
            {
                panel.Children.Add(MakeModCard(mod));
            }
        }

        private UIElement MakeEmptyState(string title, string sub)
        {
            Border b = new Border { Background = BgCardSubtle, BorderBrush = BorderCard, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(9), Padding = new Thickness(24, 28, 24, 28), Margin = new Thickness(0, 6, 0, 0) };
            StackPanel sp = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
            sp.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = FontWeights.Medium, Foreground = TextPrimary, HorizontalAlignment = HorizontalAlignment.Center });
            sp.Children.Add(new TextBlock { Text = sub, FontSize = 12, Foreground = TextSecondary, Margin = new Thickness(0, 5, 0, 0), HorizontalAlignment = HorizontalAlignment.Center });
            b.Child = sp;
            return b;
        }

        private UIElement MakeModCard(ModEntry mod)
        {
            Color baseBg = (Color)ColorConverter.ConvertFromString(mod.Enabled ? "#1D1F27" : "#181A21");
            Color hoverBg = (Color)ColorConverter.ConvertFromString(mod.Enabled ? "#222530" : "#1D1F27");
            Color baseBd = (Color)ColorConverter.ConvertFromString("#2B2E3A");
            Color hoverBd = (Color)ColorConverter.ConvertFromString("#3C4154");
            SolidColorBrush cardBg = new SolidColorBrush(baseBg);
            SolidColorBrush cardBd = new SolidColorBrush(baseBd);

            Border card = new Border();
            card.Background = cardBg;
            card.BorderBrush = cardBd;
            card.BorderThickness = new Thickness(1);
            card.CornerRadius = new CornerRadius(9);
            card.Padding = new Thickness(14, 11, 14, 11);
            card.Margin = new Thickness(0, 0, 0, 7);
            card.ToolTip = mod.Reason;

            card.MouseEnter += delegate
            {
                cardBg.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(hoverBg, TimeSpan.FromMilliseconds(110)));
                cardBd.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(hoverBd, TimeSpan.FromMilliseconds(110)));
            };
            card.MouseLeave += delegate
            {
                cardBg.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(baseBg, TimeSpan.FromMilliseconds(130)));
                cardBd.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(baseBd, TimeSpan.FromMilliseconds(130)));
            };

            Grid g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Icon
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) }); // Name/Sub
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Status pill
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Extra action
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Toggle
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Folder
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); // Trash

            // Distinct flat monochrome icon per mod category
            Border iconBox = new Border { Width = 36, Height = 36, CornerRadius = new CornerRadius(8), Background = BgCardSubtle, BorderBrush = BorderSubtle, BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center, Opacity = mod.Enabled ? 1.0 : 0.55 };
            string icPath;
            if (mod.Category == ModCategory.Script)
                icPath = "M6,4 L13,4 L17,8 L17,18 L6,18 Z M13,4 L13,8 L17,8 M9,12 L14,12 M9,15 L12,15";
            else if (mod.Category == ModCategory.Package)
                icPath = "M4,7 L11,3 L18,7 L18,15 L11,19 L4,15 Z M4,7 L11,11 L18,7 M11,11 L11,19";
            else if (mod.Category == ModCategory.Outfitters)
                icPath = "M7,4 L11,6 L15,4 L18,7 L16,10 L15,9 L15,18 L7,18 L7,9 L6,10 L4,7 Z";
            else if (mod.Category == ModCategory.Early)
                icPath = "M12,3 L5,12 L11,12 L10,19 L17,10 L11,10 Z";
            else if (mod.Category == ModCategory.Plugin)
                icPath = "M8,4 L8,9 M14,4 L14,9 M6,9 L16,9 L16,12 C16,14.5 14,16 11,16 C8,16 6,14.5 6,12 Z M11,16 L11,19";
            else
                icPath = "M4,7 L18,7 M4,12 L18,12 M4,17 L18,17 M8,5 L8,9 M14,10 L14,14 M10,15 L10,19";
            System.Windows.Shapes.Path ic = new System.Windows.Shapes.Path { Data = Geometry.Parse(icPath), Stroke = TextSecondary, StrokeThickness = 1.4, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, StrokeLineJoin = PenLineJoin.Round, Width = 16, Height = 16, Stretch = Stretch.Uniform };
            iconBox.Child = ic;
            Grid.SetColumn(iconBox, 0);
            g.Children.Add(iconBox);

            // Title & subtitle
            StackPanel info = new StackPanel { Margin = new Thickness(13, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
            StackPanel nameRow = new StackPanel { Orientation = Orientation.Horizontal };
            nameRow.Children.Add(new TextBlock { Text = mod.Name, FontSize = 13.5, FontWeight = FontWeights.Medium, Foreground = mod.Enabled ? TextPrimary : TextSecondary });
            if (!string.IsNullOrEmpty(mod.Version))
            {
                nameRow.Children.Add(new TextBlock { Text = "  v" + mod.Version, FontSize = 11.5, Foreground = TextMuted, VerticalAlignment = VerticalAlignment.Bottom, Margin = new Thickness(2, 0, 0, 1) });
            }
            info.Children.Add(nameRow);
            info.Children.Add(new TextBlock { Text = mod.CategoryLabel, FontSize = 11.5, Foreground = TextSecondary, Margin = new Thickness(0, 2, 0, 0), TextTrimming = TextTrimming.CharacterEllipsis });
            Grid.SetColumn(info, 1);
            g.Children.Add(info);

            // Flat status pill: muted "Off" when disabled (unless NeedsAttention/DoesNotWorkYet)
            SolidColorBrush pBg;
            SolidColorBrush pFg;
            string pillText;
            if (mod.Status == ModStatus.DoesNotWorkYet) { pBg = PillRedBg; pFg = PillRedFg; pillText = mod.StatusLabel; }
            else if (mod.Status == ModStatus.NeedsAttention) { pBg = PillAmberBg; pFg = PillAmberFg; pillText = mod.StatusLabel; }
            else if (!mod.Enabled) { pBg = PillNeutralBg; pFg = TextMuted; pillText = "Off"; }
            else { pBg = PillGreenBg; pFg = PillGreenFg; pillText = "Ready"; }

            Border statusPill = new Border { Background = pBg, CornerRadius = new CornerRadius(11), Padding = new Thickness(10, 4, 10, 4), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4, 0, 6, 0) };
            statusPill.Child = new TextBlock { Text = pillText, FontSize = 11.5, FontWeight = FontWeights.Medium, Foreground = pFg };
            Grid.SetColumn(statusPill, 2);
            g.Children.Add(statusPill);

            // Contextual action button (Run Setup or Fix Folder)
            if (mod.NeedsOutfittersSetup)
            {
                Button runSetup = MakeSecondaryButton("Run Setup", delegate { OnBrowseModFiles(null, null); });
                runSetup.Height = 26;
                runSetup.FontSize = 11.5;
                runSetup.Padding = new Thickness(10, 0, 10, 0);
                runSetup.Margin = new Thickness(0, 0, 4, 0);
                Grid.SetColumn(runSetup, 3);
                g.Children.Add(runSetup);
            }
            else if (mod.MisplacedInEarly)
            {
                Button fixBtn = MakeSecondaryButton("Fix Folder", delegate { OnFixMisplaced(mod); });
                fixBtn.Height = 26;
                fixBtn.FontSize = 11.5;
                fixBtn.Padding = new Thickness(10, 0, 10, 0);
                fixBtn.Margin = new Thickness(0, 0, 4, 0);
                Grid.SetColumn(fixBtn, 3);
                g.Children.Add(fixBtn);
            }

            // Toggle switch
            UIElement sw = MakeToggleSwitch(mod.Enabled, mod.CanToggle && !_status.Running, delegate(bool nextOn) { OnToggleMod(mod, nextOn); });
            Grid.SetColumn(sw, 4);
            g.Children.Add(sw);

            // Open folder icon
            Button folderBtn = MakeIconButton("M3,6 L9,6 L11,8 L19,8 L19,17 L3,17 Z", "Open mod folder", delegate { OpenInExplorer(mod.PrimaryPath); });
            folderBtn.Margin = new Thickness(2, 0, 0, 0);
            Grid.SetColumn(folderBtn, 5);
            g.Children.Add(folderBtn);

            // Remove to backup icon
            if (mod.CanRemove)
            {
                Button delBtn = MakeIconButton("M4,6 L18,6 M8,6 L8,4 L14,4 L14,6 M6,6 L7,18 L15,18 L16,6", "Remove mod (moves to backup)", delegate { OnRemoveMod(mod); });
                delBtn.Margin = new Thickness(2, 0, 0, 0);
                Grid.SetColumn(delBtn, 6);
                g.Children.Add(delBtn);
            }

            card.Child = g;
            return card;
        }

        // ==================== VIEW 2: INSTALL & UPDATE ====================
        private UIElement BuildInstallView()
        {
            ScrollViewer sv = MakeSmoothScrollViewer();
            StackPanel sp = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };

            sp.Children.Add(new TextBlock { Text = "Install & Update", FontSize = 22, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            sp.Children.Add(new TextBlock { Text = "Choose your WingVIn folder, install or update ReVISE, and back up your saves", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 18) });

            // WingVIn Folder Card
            Border folderCard = MakeSectionCard("WingVIn Folder");
            StackPanel fBody = (StackPanel)folderCard.Child;
            Grid fg = new Grid { Margin = new Thickness(0, 6, 0, 0) };
            fg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            fg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            TextBlock pathText = new TextBlock { Text = _status.Found ? _status.Folder : "Not selected", FontSize = 13, Foreground = _status.Found ? TextPrimary : PillAmberFg, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };
            Grid.SetColumn(pathText, 0);
            fg.Children.Add(pathText);
            Button changeBtn = MakeSecondaryButton("Choose Folder...", OnChooseWingVInFolder);
            Grid.SetColumn(changeBtn, 1);
            fg.Children.Add(changeBtn);
            fBody.Children.Add(fg);
            sp.Children.Add(folderCard);

            // ReVISE Version & Actions Card
            Border verCard = MakeSectionCard("ReVISE Installation");
            StackPanel vBody = (StackPanel)verCard.Child;
            vBody.Children.Add(new TextBlock { Text = "Installed in WingVIn: " + (_status.InstalledReVISEVersion ?? "Not installed"), FontSize = 13, Foreground = TextPrimary, Margin = new Thickness(0, 4, 0, 2) });
            vBody.Children.Add(new TextBlock { Text = "Bundled with this app: " + (_status.BundledReVISEVersion ?? "Not found beside ReVISE.exe"), FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 0, 0, 2) });
            vBody.Children.Add(new TextBlock { Text = "Latest on GitHub (stable): " + (_latestGitHubVersion ?? "Click Update from GitHub"), FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 0, 0, 12) });

            WrapPanel btnRow = new WrapPanel { Orientation = Orientation.Horizontal };
            bool installed = !string.IsNullOrEmpty(_status.InstalledReVISEVersion);
            bool bundledNewer = AppCore.IsVersionNewer(_status.BundledReVISEVersion, _status.InstalledReVISEVersion);

            string installLabel = !installed ? "Install ReVISE" : (bundledNewer ? ("Install v" + _status.BundledReVISEVersion + " (this folder)") : "Reinstall ReVISE");
            Button installBtn = !installed ? MakePrimaryButton(installLabel, OnInstallReVISE) : MakeSecondaryButton(installLabel, OnInstallReVISE);
            installBtn.IsEnabled = _status.Found && !_status.Running && !string.IsNullOrEmpty(_bundledViseDir);
            installBtn.Margin = new Thickness(0, 0, 8, 6);

            bool githubNewer = installed && AppCore.IsVersionNewer(_latestGitHubVersion, _status.InstalledReVISEVersion);
            string updateLabel = githubNewer ? ("Update to v" + _latestGitHubVersion) : "Update from GitHub";
            Button updateBtn = installed ? MakePrimaryButton(updateLabel, OnUpdateReVISE) : MakeSecondaryButton(updateLabel, OnUpdateReVISE);
            updateBtn.IsEnabled = _status.Found && !_status.Running && installed && !_busy;
            updateBtn.Margin = new Thickness(0, 0, 8, 6);

            Button backupBtn = MakeSecondaryButton("Backup Saves", OnBackupSaves);
            backupBtn.IsEnabled = _status.Found;
            backupBtn.Margin = new Thickness(0, 0, 8, 6);

            Button shortcutBtn = MakeSecondaryButton("Create Desktop Shortcut", OnCreateDesktopShortcut);
            shortcutBtn.Margin = new Thickness(0, 0, 0, 6);
            if (!installed)
            {
                btnRow.Children.Add(installBtn);
                btnRow.Children.Add(updateBtn);
            }
            else
            {
                btnRow.Children.Add(updateBtn);
                btnRow.Children.Add(installBtn);
            }
            btnRow.Children.Add(backupBtn);
            btnRow.Children.Add(shortcutBtn);
            vBody.Children.Add(btnRow);
            if (_status.Found && _status.Running)
            {
                vBody.Children.Add(new TextBlock
                {
                    Text = "Close WingVIn first to install, update, or reinstall ReVISE.",
                    FontSize = 12,
                    Foreground = PillAmberFg,
                    Margin = new Thickness(0, 10, 0, 0),
                    TextWrapping = TextWrapping.Wrap
                });
            }
            sp.Children.Add(verCard);

            // Dedicated RC / Pre-release card (separate from normal stable updates)
            Border rcCard = MakeSectionCard("RC / Beta Test Builds");
            StackPanel rcBody = (StackPanel)rcCard.Child;
            rcBody.Children.Add(new TextBlock
            {
                Text = "Optional test builds for trying new features early. Normal users can ignore this and stay on stable releases above.",
                FontSize = 12.5,
                Foreground = TextSecondary,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 2, 0, 6)
            });
            rcBody.Children.Add(new TextBlock
            {
                Text = "Latest RC / beta: " + (!string.IsNullOrEmpty(_latestRcVersion) ? ("v" + _latestRcVersion) : "Not checked yet"),
                FontSize = 12.5,
                Foreground = !string.IsNullOrEmpty(_latestRcVersion) ? PillAmberFg : TextMuted,
                Margin = new Thickness(0, 0, 0, 10)
            });
            bool rcNewer = installed && AppCore.IsVersionNewer(_latestRcVersion, _status.InstalledReVISEVersion);
            string rcLabel = rcNewer ? ("Update to RC v" + _latestRcVersion) : "Check RC Updates";
            Button rcBtn = MakeSecondaryButton(rcLabel, OnCheckRcUpdate);
            rcBtn.HorizontalAlignment = HorizontalAlignment.Left;
            rcBtn.IsEnabled = _status.Found && !_status.Running && installed && !_busy;
            rcBody.Children.Add(rcBtn);
            sp.Children.Add(rcCard);

            if (!string.IsNullOrEmpty(_actionLog))
            {
                Border logCard = MakeSectionCard("Last Action Output");
                StackPanel lBody = (StackPanel)logCard.Child;
                TextBox logBox = new TextBox
                {
                    Text = _actionLog,
                    IsReadOnly = true,
                    Background = BgInput,
                    Foreground = TextSecondary,
                    BorderBrush = BorderSubtle,
                    BorderThickness = new Thickness(1),
                    FontFamily = new FontFamily("Consolas"),
                    FontSize = 11.5,
                    Padding = new Thickness(10),
                    TextWrapping = TextWrapping.Wrap,
                    MinHeight = 90,
                    MaxHeight = 200,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    Margin = new Thickness(0, 6, 0, 0)
                };
                lBody.Children.Add(logBox);
                sp.Children.Add(logCard);
            }

            sv.Content = sp;
            return sv;
        }

        // ==================== VIEW 3: LAST RUN ====================
        private UIElement BuildLastRunView()
        {
            ScrollViewer sv = MakeSmoothScrollViewer();
            StackPanel sp = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };

            Grid hdr = new Grid { Margin = new Thickness(0, 0, 0, 16) };
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            StackPanel ts = new StackPanel();
            ts.Children.Add(new TextBlock { Text = "Last Run", FontSize = 22, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            ts.Children.Add(new TextBlock { Text = "What ReVISE loaded and any warnings from your last game session", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 0) });
            Grid.SetColumn(ts, 0);
            hdr.Children.Add(ts);
            if (_lastRun.HasLog)
            {
                Button openLog = MakeSecondaryButton("Open vise.log", delegate { OpenFile(_lastRun.LogPath); });
                Grid.SetColumn(openLog, 1);
                hdr.Children.Add(openLog);
            }
            sp.Children.Add(hdr);

            if (!_lastRun.HasLog)
            {
                sp.Children.Add(MakeEmptyState("No vise.log found yet", "Launch WingVIn once with ReVISE enabled to see which mods started cleanly."));
                sv.Content = sp;
                return sv;
            }

            if (_status.HasBuiltInViseConflict && !string.IsNullOrEmpty(_status.BuiltInViseNote))
            {
                Border conflictCard = MakeSectionCard("WingVIn Built-in VISE Warning");
                conflictCard.BorderBrush = PillAmberFg;
                StackPanel cc = (StackPanel)conflictCard.Child;
                cc.Children.Add(new TextBlock { Text = _status.BuiltInViseNote, FontSize = 12.5, Foreground = PillAmberFg, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) });
                sp.Children.Add(conflictCard);
            }

            if (_lastRun.Clashes.Count > 0)
            {
                Border clashCard = MakeSectionCard("Clashes Detected (" + _lastRun.Clashes.Count + ")");
                clashCard.BorderBrush = PillAmberFg;
                StackPanel cb = (StackPanel)clashCard.Child;
                foreach (string c in _lastRun.Clashes)
                    cb.Children.Add(new TextBlock { Text = "• " + c, FontSize = 12.5, Foreground = PillAmberFg, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) });
                sp.Children.Add(clashCard);
            }

            if (_lastRun.Hitches.Count > 0)
            {
                string hTitle = "Stutters & Hitches (" + _lastRun.TotalHitchCount +
                    (_lastRun.SevereHitchCount > 0 ? (", " + _lastRun.SevereHitchCount + " severe") : "") + ")";
                Border hitchCard = MakeSectionCard(hTitle);
                StackPanel hb = (StackPanel)hitchCard.Child;
                foreach (string h in _lastRun.Hitches)
                    hb.Children.Add(new TextBlock { Text = "• " + h, FontSize = 12, Foreground = TextSecondary, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 0) });
                sp.Children.Add(hitchCard);
            }

            if (_lastRun.FailedMods.Count > 0)
            {
                Border failCard = MakeSectionCard("Mods With Errors (" + _lastRun.FailedMods.Count + ")");
                StackPanel fb = (StackPanel)failCard.Child;
                foreach (string f in _lastRun.FailedMods)
                    fb.Children.Add(new TextBlock { Text = "• " + f, FontSize = 12.5, Foreground = PillRedFg, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) });
                sp.Children.Add(failCard);
            }

            Border okCard = MakeSectionCard("Loaded Cleanly (" + _lastRun.LoadedMods.Count + ")");
            StackPanel ob = (StackPanel)okCard.Child;
            if (_lastRun.LoadedMods.Count == 0)
            {
                ob.Children.Add(new TextBlock { Text = "No external plugins or early DLLs were logged in the last run.", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 4, 0, 0) });
            }
            else
            {
                foreach (string l in _lastRun.LoadedMods)
                {
                    int ms = 0;
                    string line = _lastRun.ModLoadTimesMs.TryGetValue(l, out ms) ? (l + "  •  " + ms + " ms") : l;
                    ob.Children.Add(new TextBlock { Text = "• " + line, FontSize = 12.5, Foreground = PillGreenFg, Margin = new Thickness(0, 2, 0, 0) });
                }
            }
            sp.Children.Add(okCard);

            sv.Content = sp;
            return sv;
        }

        // ==================== VIEW 4: CRASH HELPER ====================
        private UIElement BuildCrashView()
        {
            ScrollViewer sv = MakeSmoothScrollViewer();
            StackPanel sp = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };

            sp.Children.Add(new TextBlock { Text = "Crash Helper", FontSize = 22, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            sp.Children.Add(new TextBlock { Text = "Checks WingVIn's newest crash file and ReVISE's log to spot the likely cause", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 18) });

            if (!_crash.HasCrash)
            {
                Border ok = new Border { Background = PillGreenBg, BorderBrush = Brush("#254A3A"), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(9), Padding = new Thickness(18, 16, 18, 16) };
                StackPanel okSp = new StackPanel();
                okSp.Children.Add(new TextBlock { Text = "No recent crashes found", FontSize = 15, FontWeight = FontWeights.SemiBold, Foreground = PillGreenFg });
                okSp.Children.Add(new TextBlock { Text = "Everything looks clean in WingVIn's logs folder.", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 4, 0, 0) });
                ok.Child = okSp;
                sp.Children.Add(ok);
                sv.Content = sp;
                return sv;
            }

            Border card = MakeSectionCard("Latest Crash Report");
            StackPanel body = (StackPanel)card.Child;
            body.Children.Add(new TextBlock { Text = _crash.Summary, FontSize = 13.5, Foreground = TextPrimary, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 12) });

            StackPanel actions = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 12) };
            if (!string.IsNullOrEmpty(_crash.LikelyModPath))
            {
                ModEntry culprit = _mods.FirstOrDefault(m => string.Equals(m.PrimaryPath, _crash.LikelyModPath, StringComparison.OrdinalIgnoreCase) && m.Enabled && m.CanToggle);
                if (culprit != null)
                {
                    Button disBtn = MakePrimaryButton("Turn Off " + culprit.Name, delegate { OnToggleMod(culprit, false); });
                    disBtn.IsEnabled = !_status.Running;
                    disBtn.Margin = new Thickness(0, 0, 8, 0);
                    actions.Children.Add(disBtn);
                }
            }
            if (!string.IsNullOrEmpty(_crash.CrashFilePath))
            {
                Button openCrash = MakeSecondaryButton("Open Crash File", delegate { OpenFile(_crash.CrashFilePath); });
                openCrash.Margin = new Thickness(0, 0, 8, 0);
                actions.Children.Add(openCrash);
            }
            Button bugBtn = MakeSecondaryButton("Make Bug Report & Open GitHub", delegate { RunBugReportAction(); });
            actions.Children.Add(bugBtn);
            body.Children.Add(actions);

            if (!string.IsNullOrEmpty(_crash.Excerpt))
            {
                TextBox tb = new TextBox
                {
                    Text = _crash.Excerpt,
                    IsReadOnly = true,
                    Background = BgInput,
                    Foreground = TextSecondary,
                    BorderBrush = BorderSubtle,
                    BorderThickness = new Thickness(1),
                    FontFamily = new FontFamily("Consolas"),
                    FontSize = 11.5,
                    Padding = new Thickness(10),
                    TextWrapping = TextWrapping.Wrap,
                    MaxHeight = 260,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto
                };
                body.Children.Add(tb);
            }
            sp.Children.Add(card);
            sv.Content = sp;
            return sv;
        }

        // ==================== VIEW 5: BUG REPORT ====================
        private UIElement BuildBugReportView()
        {
            ScrollViewer sv = MakeSmoothScrollViewer();
            StackPanel sp = new StackPanel { Margin = new Thickness(0, 0, 8, 0) };

            sp.Children.Add(new TextBlock { Text = "Bug Report", FontSize = 22, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            sp.Children.Add(new TextBlock { Text = "Packs your logs into one private ZIP and opens the GitHub bug form automatically", FontSize = 12.5, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 18) });

            Border card = MakeSectionCard("One-Click Bug Report");
            StackPanel body = (StackPanel)card.Child;
            body.Children.Add(new TextBlock
            {
                Text = "What goes into the ZIP:\n" +
                       "• ReVISE and WingVIn versions plus your mod folder lists\n" +
                       "• The last run of vise.log, the newest WingVIn log, and any crash-*.txt\n" +
                       "• vise.ini (with any DevBridge token stripped) and small mod logs\n\n" +
                       "Privacy: your Windows user name and PC name are automatically removed from every file in the ZIP. " +
                       "When the ZIP is ready, ReVISE opens the folder and opens the GitHub bug form in your browser so you can drag the ZIP right in.",
                FontSize = 12.5,
                Foreground = TextSecondary,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 16)
            });

            StackPanel btns = new StackPanel { Orientation = Orientation.Horizontal };
            Button makeBtn = MakePrimaryButton("Make Bug Report & Open GitHub", delegate { RunBugReportAction(); });
            makeBtn.IsEnabled = _status.Found;
            makeBtn.Margin = new Thickness(0, 0, 8, 0);
            btns.Children.Add(makeBtn);

            if (!string.IsNullOrEmpty(_lastBugZipPath) && File.Exists(_lastBugZipPath))
            {
                Button showZip = MakeSecondaryButton("Show ZIP in Explorer", delegate { OpenInExplorer(_lastBugZipPath); });
                showZip.Margin = new Thickness(0, 0, 8, 0);
                btns.Children.Add(showZip);
            }

            Button formOnly = MakeSecondaryButton("Open GitHub Form Only", delegate { OpenUrl(AppCore.GitHubBugFormUrl); });
            btns.Children.Add(formOnly);
            body.Children.Add(btns);

            if (!string.IsNullOrEmpty(_lastBugZipPath))
            {
                body.Children.Add(new TextBlock { Text = "Last ZIP created: " + _lastBugZipPath, FontSize = 12, Foreground = PillGreenFg, Margin = new Thickness(0, 12, 0, 0), TextWrapping = TextWrapping.Wrap });
            }

            sp.Children.Add(card);
            sv.Content = sp;
            return sv;
        }

        private Border MakeSectionCard(string title)
        {
            Border card = new Border { Background = BgCard, BorderBrush = BorderCard, BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(9), Padding = new Thickness(16, 14, 16, 16), Margin = new Thickness(0, 0, 0, 12) };
            StackPanel body = new StackPanel();
            body.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary, Margin = new Thickness(0, 0, 0, 6) });
            card.Child = body;
            return card;
        }

        // ==================== ACTIONS ====================
        private string ResolveHelperScript(string name)
        {
            if (!string.IsNullOrEmpty(_bundledViseDir))
            {
                string p = Path.Combine(_bundledViseDir, name);
                if (File.Exists(p)) return p;
            }
            if (_status.Found)
            {
                string p2 = Path.Combine(_status.Folder, @"mods\vise", name);
                if (File.Exists(p2)) return p2;
            }
            string direct = Path.Combine(_appDir, name);
            return File.Exists(direct) ? direct : null;
        }

        private void OnLaunchWingVIn(object sender, RoutedEventArgs e)
        {
            if (!_status.Found || _status.Running) return;
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(_status.Folder, "WingVIn.exe");
                psi.WorkingDirectory = _status.Folder;
                psi.UseShellExecute = true;
                Process.Start(psi);
                SetBanner("Started WingVIn.", false);
                RefreshAll();
            }
            catch (Exception ex)
            {
                SetBanner("Could not launch WingVIn: " + ex.Message, true);
            }
        }

        private void OnOpenModsFolder(object sender, RoutedEventArgs e)
        {
            if (!_status.Found) return;
            string dataDir = Path.Combine(_status.Folder, @"mods\.pengvin\data\vise");
            if (!Directory.Exists(dataDir)) Directory.CreateDirectory(dataDir);
            Process.Start("explorer.exe", "\"" + dataDir + "\"");
        }

        private void OnBrowseModFiles(object sender, RoutedEventArgs e)
        {
            Microsoft.Win32.OpenFileDialog dlg = new Microsoft.Win32.OpenFileDialog();
            dlg.Title = "Choose mod files to add to ReVISE";
            dlg.Multiselect = true;
            dlg.Filter = "Mods (*.zip;*.7z;*.asi;*.dll;*.luau)|*.zip;*.7z;*.asi;*.dll;*.luau|All files (*.*)|*.*";
            if (dlg.ShowDialog(this) == true && dlg.FileNames.Length > 0)
            {
                HandleDropItems(dlg.FileNames);
            }
        }

        private void HandleDropItems(string[] paths)
        {
            if (paths == null || paths.Length == 0) return;
            if (!_status.Found)
            {
                SetBanner("Choose your WingVIn folder in Install & Update first.", true);
                return;
            }
            string script = ResolveHelperScript("add-mod.ps1");
            if (script == null)
            {
                SetBanner("add-mod.ps1 was not found beside ReVISE.exe.", true);
                return;
            }
            // Quote all paths cleanly for PowerShell -Items
            string itemsArg = "@(" + string.Join(",", paths.Select(p => AppCore.PsQuote(p))) + ")";
            string args = "-Folder " + AppCore.PsQuote(_status.Folder) + " -Items " + itemsArg;

            // Let add-mod.ps1 run its clean confirmation/Outfitters dialog when interactive, or quiet for direct add
            bool looksLikeOutfitters = paths.Any(p => p.IndexOf("outfit", StringComparison.OrdinalIgnoreCase) >= 0 || p.IndexOf("wardrobe", StringComparison.OrdinalIgnoreCase) >= 0);
            _busy = true;
            SetBanner("Inspecting and adding " + paths.Length + (paths.Length == 1 ? " item..." : " items..."), false);

            ThreadPool.QueueUserWorkItem(delegate
            {
                ScriptRunResult res;
                try
                {
                    if (looksLikeOutfitters)
                    {
                        res = AppCore.RunPowerShellScript(script, args, true);
                    }
                    else
                    {
                        res = AppCore.RunPowerShellScript(script, args + " -Quiet", false);
                    }
                }
                catch (Exception ex)
                {
                    res = new ScriptRunResult { ExitCode = 1, Output = ex.Message };
                }

                Dispatcher.BeginInvoke((Action)delegate
                {
                    _busy = false;
                    string summary = FormatAddModSummary(res.Output, res.ExitCode == 0);
                    SetBanner(summary, res.ExitCode != 0);
                    RefreshAll();
                });
            });
        }

        private static string FormatAddModSummary(string output, bool ok)
        {
            if (string.IsNullOrEmpty(output)) return ok ? "Mod installation finished." : "Could not add the selected mod.";
            List<string> lines = new List<string>();
            foreach (string raw in output.Split('\n'))
            {
                string l = raw.Trim();
                if (l.Length == 0) continue;
                if (l.StartsWith("ADDED ")) lines.Add("Added: " + l.Substring(6));
                else if (l.StartsWith("NOTE ")) lines.Add(l.Substring(5));
                else if (l.StartsWith("OUTFITTERS ")) lines.Add(l);
                else if (l.StartsWith("WARNING ")) lines.Add(l);
                else if (!ok) lines.Add(l);
            }
            if (lines.Count == 0) return ok ? "Done." : output.Split('\n')[0].Trim();
            return string.Join("  •  ", lines.Take(3));
        }

        private void OnToggleMod(ModEntry mod, bool enable)
        {
            if (_status.Running)
            {
                SetBanner("Close WingVIn before turning mods on or off.", true);
                return;
            }
            try
            {
                AppCore.ToggleMod(_status.Folder, mod, enable);
                SetBanner(mod.Name + (enable ? " turned on." : " turned off (settings kept)."), false);
                RefreshAll();
            }
            catch (Exception ex)
            {
                SetBanner("Could not change " + mod.Name + ": " + ex.Message, true);
            }
        }

        private void OnFixMisplaced(ModEntry mod)
        {
            if (_status.Running)
            {
                SetBanner("Close WingVIn before moving mods.", true);
                return;
            }
            try
            {
                AppCore.FixMisplacedPlugin(_status.Folder, mod);
                SetBanner("Moved " + mod.Name + " to user-plugins and kept its settings.", false);
                RefreshAll();
            }
            catch (Exception ex)
            {
                SetBanner("Could not move " + mod.Name + ": " + ex.Message, true);
            }
        }

        private void OnRemoveMod(ModEntry mod)
        {
            if (_status.Running)
            {
                SetBanner("Close WingVIn before removing mods.", true);
                return;
            }
            MessageBoxResult ans = MessageBox.Show(this,
                "Remove " + mod.Name + "?\n\nNothing is deleted permanently — it will be moved to ReVISE's backup folder (replaced).",
                "Remove Mod", MessageBoxButton.YesNo, MessageBoxImage.Question);
            if (ans != MessageBoxResult.Yes) return;
            try
            {
                string dst = AppCore.RemoveModToBackup(_status.Folder, mod);
                SetBanner("Removed " + mod.Name + " (backup saved in replaced folder).", false);
                RefreshAll();
            }
            catch (Exception ex)
            {
                SetBanner("Could not remove " + mod.Name + ": " + ex.Message, true);
            }
        }

        private void OnChooseWingVInFolder(object sender, RoutedEventArgs e)
        {
            using (WinForms.FolderBrowserDialog dlg = new WinForms.FolderBrowserDialog())
            {
                dlg.Description = "Choose the folder that has WingVIn.exe in it.";
                dlg.ShowNewFolderButton = false;
                if (!string.IsNullOrEmpty(_wingvinFolder) && Directory.Exists(_wingvinFolder))
                    dlg.SelectedPath = _wingvinFolder;
                if (dlg.ShowDialog() == WinForms.DialogResult.OK)
                {
                    if (AppCore.IsValidWingVInFolder(dlg.SelectedPath))
                    {
                        _wingvinFolder = dlg.SelectedPath;
                        SetBanner("Selected WingVIn folder: " + _wingvinFolder, false);
                        RefreshAll();
                    }
                    else
                    {
                        MessageBox.Show(this, "There is no WingVIn.exe in:\n" + dlg.SelectedPath, "WingVIn Not Found", MessageBoxButton.OK, MessageBoxImage.Warning);
                    }
                }
            }
        }

        private void OnInstallReVISE(object sender, RoutedEventArgs e)
        {
            string script = ResolveHelperScript("install.ps1");
            if (script == null) { _actionLog = "install.ps1 not found beside ReVISE.exe."; RenderActiveTab(); return; }
            RunInstallAction(script, "-Folder " + AppCore.PsQuote(_status.Folder) + " -Quiet", "Installing ReVISE...");
        }

        private void TriggerUpdateCheck(bool showModalIfNewer, bool userInitiated)
        {
            if (_updateCheckInFlight) return;
            if (!userInitiated && (DateTime.UtcNow - _lastUpdateCheckUtc).TotalSeconds < 20) return;

            _updateCheckInFlight = true;
            _lastUpdateCheckUtc = DateTime.UtcNow;
            string cur = _status.InstalledReVISEVersion ?? _status.BundledReVISEVersion ?? "0.2.7";

            if (userInitiated)
            {
                _actionLog = "Checking GitHub for the newest ReVISE...";
                SetBanner("Checking GitHub for updates...", false);
                if (_activeTab == "install") RenderActiveTab();
            }

            ThreadPool.QueueUserWorkItem(delegate
            {
                ReleaseInfo rel = null;
                string err = null;
                try
                {
                    rel = AppCore.FetchLatestGitHubRelease(cur);
                }
                catch (Exception ex)
                {
                    err = ex.Message;
                }

                Dispatcher.BeginInvoke((Action)delegate
                {
                    _updateCheckInFlight = false;
                    if (rel != null && !string.IsNullOrEmpty(rel.Version))
                    {
                        _latestRelease = rel;
                        _latestGitHubVersion = rel.Version;
                        UpdateChromeStatus();
                        if (_activeTab == "install") RenderActiveTab();

                        string installedVer = _status.InstalledReVISEVersion;
                        bool isInstalled = !string.IsNullOrEmpty(installedVer);
                        bool hasNewer = isInstalled && AppCore.IsVersionNewer(rel.Version, installedVer);

                        if (hasNewer)
                        {
                            bool canAutoPopup = showModalIfNewer && !_busy &&
                                (_modalHost == null || _modalHost.Visibility != Visibility.Visible) &&
                                !string.Equals(_dismissedUpdateVersion, rel.Version, StringComparison.OrdinalIgnoreCase);
                            if (userInitiated || canAutoPopup)
                            {
                                ShowUpdateModal(rel);
                            }
                        }
                        else if (userInitiated)
                        {
                            string msg = isInstalled
                                ? ("You already have the newest ReVISE: v" + installedVer + ".")
                                : ("Latest on GitHub is ReVISE v" + rel.Version + ". Install ReVISE first.");
                            _actionLog = msg;
                            SetBanner(msg, false);
                            if (_activeTab == "install") RenderActiveTab();
                        }
                    }
                    else if (userInitiated)
                    {
                        string msg = "Could not check GitHub for updates right now." + (string.IsNullOrEmpty(err) ? "" : (" " + err));
                        _actionLog = msg;
                        SetBanner(msg, true);
                        if (_activeTab == "install") RenderActiveTab();
                    }
                });
            });
        }

        private void ShowUpdateModal(ReleaseInfo rel)
        {
            if (_modalHost == null || rel == null) return;
            _modalRelease = rel;
            _modalHost.Children.Clear();

            Border card = new Border();
            card.Width = 560;
            card.MaxHeight = 540;
            card.Background = BgCard;
            card.BorderBrush = Brush("#383C4A");
            card.BorderThickness = new Thickness(1);
            card.CornerRadius = new CornerRadius(12);
            card.Padding = new Thickness(24, 20, 24, 20);
            card.HorizontalAlignment = HorizontalAlignment.Center;
            card.VerticalAlignment = VerticalAlignment.Center;

            Grid layout = new Grid();
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Header
            layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) }); // Changelog
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto }); // Note + Buttons

            // Header
            Grid hdr = new Grid { Margin = new Thickness(0, 0, 0, 14) };
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            hdr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            StackPanel titleStack = new StackPanel();
            Border badge = new Border
            {
                Background = PillAmberBg,
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(8, 2, 8, 2),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(0, 0, 0, 8),
                Child = new TextBlock { Text = rel.IsPrerelease ? "PRE-RELEASE (RC)" : "UPDATE AVAILABLE", FontSize = 10, FontWeight = FontWeights.SemiBold, Foreground = PillAmberFg }
            };
            titleStack.Children.Add(badge);

            string heading = string.IsNullOrWhiteSpace(rel.Title) ? ("ReVISE " + rel.Version) : rel.Title;
            titleStack.Children.Add(new TextBlock { Text = heading, FontSize = 20, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });

            string installedVer = _status.InstalledReVISEVersion ?? "unknown";
            string sub = "Installed: v" + installedVer + "   •   New: v" + rel.Version;
            if (rel.AssetSizeBytes > 0)
            {
                sub += string.Format(System.Globalization.CultureInfo.InvariantCulture, "   •   {0:0.0} MB", rel.AssetSizeBytes / (1024.0 * 1024.0));
            }
            titleStack.Children.Add(new TextBlock { Text = sub, FontSize = 12, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 0) });
            Grid.SetColumn(titleStack, 0);
            hdr.Children.Add(titleStack);

            Button closeBtn = MakeIconButton("M4,4 L12,12 M12,4 L4,12", "Close", delegate { HideUpdateModal(true); });
            closeBtn.VerticalAlignment = VerticalAlignment.Top;
            Grid.SetColumn(closeBtn, 1);
            hdr.Children.Add(closeBtn);

            Grid.SetRow(hdr, 0);
            layout.Children.Add(hdr);

            // Changelog box
            Grid logWrap = new Grid { Margin = new Thickness(0, 0, 0, 14) };
            logWrap.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            logWrap.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            logWrap.Children.Add(new TextBlock { Text = "What's new", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = TextSecondary, Margin = new Thickness(0, 0, 0, 6) });

            Border logFrame = new Border
            {
                Background = BgInput,
                BorderBrush = BorderSubtle,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(14, 12, 10, 12),
                MinHeight = 140,
                MaxHeight = 260
            };
            ScrollViewer sv = MakeSmoothScrollViewer();
            TextBlock logText = new TextBlock
            {
                Text = AppCore.FormatChangelogText(rel.Body),
                FontSize = 12.5,
                Foreground = TextPrimary,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 20,
                Margin = new Thickness(0, 0, 6, 0)
            };
            sv.Content = logText;
            logFrame.Child = sv;
            Grid.SetRow(logFrame, 1);
            logWrap.Children.Add(logFrame);

            Grid.SetRow(logWrap, 1);
            layout.Children.Add(logWrap);

            // Bottom reassurance + warning + buttons
            StackPanel bottom = new StackPanel();
            if (_status.Running)
            {
                bottom.Children.Add(new TextBlock
                {
                    Text = "WingVIn is open right now. Save your game and close WingVIn before updating.",
                    FontSize = 12,
                    Foreground = PillAmberFg,
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 8)
                });
            }
            bottom.Children.Add(new TextBlock
            {
                Text = "Your mods, scripts, settings and saves stay untouched. ReVISE backs up your old version, closes briefly, and reopens automatically when finished.",
                FontSize = 11.5,
                Foreground = TextMuted,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 0, 0, 16)
            });

            Grid btnBar = new Grid();
            btnBar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            btnBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            if (!string.IsNullOrEmpty(rel.HtmlUrl))
            {
                Button ghBtn = MakeSecondaryButton("View on GitHub", delegate { OpenUrl(rel.HtmlUrl); });
                ghBtn.HorizontalAlignment = HorizontalAlignment.Left;
                Grid.SetColumn(ghBtn, 0);
                btnBar.Children.Add(ghBtn);
            }

            StackPanel rightBtns = new StackPanel { Orientation = Orientation.Horizontal };
            Button laterBtn = MakeSecondaryButton("Later", delegate { HideUpdateModal(true); });
            laterBtn.Margin = new Thickness(0, 0, 8, 0);
            rightBtns.Children.Add(laterBtn);

            Button confirmBtn = MakePrimaryButton("Update Now", delegate
            {
                HideUpdateModal(false);
                StartConfirmedUpdate(rel);
            });
            confirmBtn.IsEnabled = _status.Found && !_status.Running && !_busy;
            rightBtns.Children.Add(confirmBtn);

            Grid.SetColumn(rightBtns, 1);
            btnBar.Children.Add(rightBtns);
            bottom.Children.Add(btnBar);

            Grid.SetRow(bottom, 2);
            layout.Children.Add(bottom);

            card.Child = layout;
            _modalHost.Children.Add(card);

            // Smooth fade + gentle lift animation
            TranslateTransform tt = new TranslateTransform(0, 10);
            card.RenderTransform = tt;
            _modalHost.Opacity = 0;
            _modalHost.Visibility = Visibility.Visible;

            CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            _modalHost.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(150)) { EasingFunction = ease });
            tt.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(10, 0, TimeSpan.FromMilliseconds(160)) { EasingFunction = ease });
        }

        private void ShowUpdateCompleteModal(ReleaseInfo rel, string fromVersion)
        {
            if (_modalHost == null || rel == null) return;
            _modalRelease = null;
            _modalHost.Children.Clear();

            Border card = new Border();
            card.Width = 540;
            card.MaxHeight = 500;
            card.Background = BgCard;
            card.BorderBrush = Brush("#2E5C45");
            card.BorderThickness = new Thickness(1);
            card.CornerRadius = new CornerRadius(12);
            card.Padding = new Thickness(24, 20, 24, 20);
            card.HorizontalAlignment = HorizontalAlignment.Center;
            card.VerticalAlignment = VerticalAlignment.Center;

            Grid layout = new Grid();
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            layout.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            layout.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

            StackPanel titleStack = new StackPanel { Margin = new Thickness(0, 0, 0, 14) };
            Border badge = new Border
            {
                Background = PillGreenBg,
                CornerRadius = new CornerRadius(6),
                Padding = new Thickness(8, 2, 8, 2),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(0, 0, 0, 8),
                Child = new TextBlock { Text = rel.IsPrerelease ? "UPDATE INSTALLED (RC)" : "UPDATE INSTALLED", FontSize = 10, FontWeight = FontWeights.SemiBold, Foreground = PillGreenFg }
            };
            titleStack.Children.Add(badge);
            titleStack.Children.Add(new TextBlock { Text = "ReVISE v" + rel.Version + " is installed!", FontSize = 20, FontWeight = FontWeights.SemiBold, Foreground = TextPrimary });
            string sub = !string.IsNullOrEmpty(fromVersion)
                ? ("Updated from v" + fromVersion + "  →  v" + rel.Version)
                : ("Now running ReVISE v" + rel.Version);
            titleStack.Children.Add(new TextBlock { Text = sub, FontSize = 12, Foreground = TextSecondary, Margin = new Thickness(0, 3, 0, 0) });
            Grid.SetRow(titleStack, 0);
            layout.Children.Add(titleStack);

            Grid logWrap = new Grid { Margin = new Thickness(0, 0, 0, 14) };
            logWrap.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            logWrap.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            logWrap.Children.Add(new TextBlock { Text = "What's new in this update", FontSize = 12, FontWeight = FontWeights.SemiBold, Foreground = TextSecondary, Margin = new Thickness(0, 0, 0, 6) });
            Border logFrame = new Border
            {
                Background = BgInput,
                BorderBrush = BorderSubtle,
                BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8),
                Padding = new Thickness(14, 12, 10, 12),
                MinHeight = 120,
                MaxHeight = 240
            };
            ScrollViewer sv = MakeSmoothScrollViewer();
            sv.Content = new TextBlock
            {
                Text = AppCore.FormatChangelogText(rel.Body),
                FontSize = 12.5,
                Foreground = TextPrimary,
                TextWrapping = TextWrapping.Wrap,
                LineHeight = 20,
                Margin = new Thickness(0, 0, 6, 0)
            };
            logFrame.Child = sv;
            Grid.SetRow(logFrame, 1);
            logWrap.Children.Add(logFrame);
            Grid.SetRow(logWrap, 1);
            layout.Children.Add(logWrap);

            StackPanel bottom = new StackPanel();
            bottom.Children.Add(new TextBlock
            {
                Text = "Both WingVIn and ReVISE.exe are up to date. Your mods, scripts, settings, and saves were kept.",
                FontSize = 11.5,
                Foreground = TextMuted,
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 0, 0, 14)
            });
            Button doneBtn = MakePrimaryButton("Done", delegate { HideUpdateModal(false); });
            doneBtn.HorizontalAlignment = HorizontalAlignment.Right;
            bottom.Children.Add(doneBtn);
            Grid.SetRow(bottom, 2);
            layout.Children.Add(bottom);

            card.Child = layout;
            _modalHost.Children.Add(card);
            TranslateTransform tt = new TranslateTransform(0, 10);
            card.RenderTransform = tt;
            _modalHost.Opacity = 0;
            _modalHost.Visibility = Visibility.Visible;
            CubicEase ease = new CubicEase { EasingMode = EasingMode.EaseOut };
            _modalHost.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(150)) { EasingFunction = ease });
            tt.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(10, 0, TimeSpan.FromMilliseconds(160)) { EasingFunction = ease });
        }

        private void HideUpdateModal(bool dismissed)
        {
            if (dismissed && _modalRelease != null)
            {
                _dismissedUpdateVersion = _modalRelease.Version;
            }
            _modalRelease = null;
            if (_modalHost != null)
            {
                _modalHost.Visibility = Visibility.Collapsed;
                _modalHost.Children.Clear();
            }
        }

        private void OnCheckRcUpdate(object sender, RoutedEventArgs e)
        {
            if (_busy) return;
            string currentVer = _status.InstalledReVISEVersion ?? _status.BundledReVISEVersion;
            SetBanner("Checking GitHub for RC / pre-release updates...", false);
            ThreadPool.QueueUserWorkItem(delegate
            {
                ReleaseInfo rel = null;
                string err = null;
                try { rel = AppCore.FetchLatestGitHubPrerelease(currentVer); }
                catch (Exception ex) { err = ex.Message; }
                Dispatcher.BeginInvoke((Action)delegate
                {
                    if (rel != null)
                    {
                        _latestRcRelease = rel;
                        _latestRcVersion = rel.Version;
                        if (_activeTab == "install") RenderActiveTab();
                        if (_status.Found && !string.IsNullOrEmpty(_status.InstalledReVISEVersion))
                        {
                            ShowUpdateModal(rel);
                        }
                    }
                    else
                    {
                        string msg = "No RC / pre-release build found on GitHub right now." + (string.IsNullOrEmpty(err) ? "" : (" " + err));
                        _actionLog = msg;
                        SetBanner(msg, !string.IsNullOrEmpty(err));
                        if (_activeTab == "install") RenderActiveTab();
                    }
                });
            });
        }

        private void StartConfirmedUpdate(ReleaseInfo rel)
        {
            if (_status.Running)
            {
                SetBanner("Close WingVIn before updating ReVISE.", true);
                return;
            }
            string script = ResolveHelperScript("update.ps1");
            if (script == null)
            {
                _actionLog = "update.ps1 not found.";
                SetBanner("update.ps1 was not found.", true);
                RenderActiveTab();
                return;
            }
            string previousVer = _status.InstalledReVISEVersion ?? _status.BundledReVISEVersion ?? "";
            string ver = rel != null ? rel.Version : "newest";
            string args = "-Folder " + AppCore.PsQuote(_status.Folder) + " -AppDir " + AppCore.PsQuote(_appDir) + " -Quiet";
            if (rel != null && !string.IsNullOrEmpty(rel.Tag))
            {
                args += " -Tag " + AppCore.PsQuote(rel.Tag);
            }
            if (rel != null && rel.IsPrerelease)
            {
                args += " -IncludePrerelease";
            }
            _busy = true;
            _actionLog = "Downloading and installing ReVISE v" + ver + "...";
            SetBanner("Downloading and installing ReVISE v" + ver + "...", false);
            RenderActiveTab();

            ThreadPool.QueueUserWorkItem(delegate
            {
                ScriptRunResult res;
                try { res = AppCore.RunPowerShellScript(script, args, false); }
                catch (Exception ex) { res = new ScriptRunResult { ExitCode = 1, Output = ex.Message }; }

                Dispatcher.BeginInvoke((Action)delegate
                {
                    _busy = false;
                    _actionLog = string.IsNullOrEmpty(res.Output) ? (res.ExitCode == 0 ? "Completed." : "Finished with code " + res.ExitCode) : res.Output;
                    if (res.ExitCode == 0)
                    {
                        string stagedExe = null;
                        foreach (string rawLine in (_actionLog ?? "").Split('\n'))
                        {
                            string t = rawLine.Trim();
                            if (t.StartsWith("APP_UPDATE ")) stagedExe = t.Substring(11).Trim();
                        }
                        string currentExe = null;
                        try { currentExe = Process.GetCurrentProcess().MainModule.FileName; } catch { }
                        if (!string.IsNullOrEmpty(stagedExe) && File.Exists(stagedExe) && !string.IsNullOrEmpty(currentExe))
                        {
                            SetBanner("ReVISE v" + ver + " installed! Restarting ReVISE.exe...", false);
                            try
                            {
                                AppCore.WriteUpdateCompleteMarker(previousVer, ver, rel != null && rel.IsPrerelease, rel != null ? rel.Body : "");
                                AppCore.LaunchSelfUpdateAndRestart(currentExe, stagedExe, Process.GetCurrentProcess().Id, true);
                                Application.Current.Shutdown();
                                return;
                            }
                            catch (Exception ex)
                            {
                                SetBanner("ReVISE v" + ver + " installed in WingVIn, but could not restart ReVISE.exe: " + ex.Message, true);
                            }
                        }
                        else
                        {
                            string firstLine = _actionLog.Split('\n')[0].Trim();
                            SetBanner(string.IsNullOrEmpty(firstLine) ? ("ReVISE v" + ver + " installed!") : firstLine, false);
                            ShowUpdateCompleteModal(new ReleaseInfo
                            {
                                Version = ver,
                                IsPrerelease = rel != null && rel.IsPrerelease,
                                Body = rel != null ? rel.Body : ""
                            }, previousVer);
                        }
                    }
                    else
                    {
                        string firstLine = _actionLog.Split('\n')[0].Trim();
                        SetBanner(string.IsNullOrEmpty(firstLine) ? ("Update failed (code " + res.ExitCode + ").") : firstLine, true);
                    }
                    RefreshAll();
                });
            });
        }

        private void OnUpdateReVISE(object sender, RoutedEventArgs e)
        {
            if (!_status.Found)
            {
                SetBanner("Choose your WingVIn folder first.", true);
                return;
            }
            if (string.IsNullOrEmpty(_status.InstalledReVISEVersion))
            {
                SetBanner("Install ReVISE first before updating.", true);
                return;
            }
            TriggerUpdateCheck(true, true);
        }

        private void RunInstallAction(string script, string args, string msg, bool interactive = false)
        {
            _busy = true;
            _actionLog = msg;
            RenderActiveTab();
            ThreadPool.QueueUserWorkItem(delegate
            {
                ScriptRunResult res;
                try { res = AppCore.RunPowerShellScript(script, args, interactive); }
                catch (Exception ex) { res = new ScriptRunResult { ExitCode = 1, Output = ex.Message }; }
                Dispatcher.BeginInvoke((Action)delegate
                {
                    _busy = false;
                    _actionLog = string.IsNullOrEmpty(res.Output) ? (res.ExitCode == 0 ? "Completed." : "Finished with code " + res.ExitCode) : res.Output;
                    if (res.ExitCode == 0)
                    {
                        string firstLine = _actionLog.Split('\n')[0].Trim();
                        SetBanner(string.IsNullOrEmpty(firstLine) ? "Done." : firstLine, false);
                    }
                    else
                    {
                        string firstLine = _actionLog.Split('\n')[0].Trim();
                        SetBanner(string.IsNullOrEmpty(firstLine) ? ("Failed (code " + res.ExitCode + ").") : firstLine, true);
                    }
                    RefreshAll();
                });
            });
        }

        private void OnBackupSaves(object sender, RoutedEventArgs e)
        {
            try
            {
                string dst = AppCore.BackupSaves(_status.Folder);
                if (dst == null)
                    _actionLog = "No WingVIn saves folder with files was found yet.";
                else
                    _actionLog = "Saves backed up cleanly to:\n" + dst;
                RefreshAll();
            }
            catch (Exception ex)
            {
                _actionLog = "Backup failed: " + ex.Message;
                RenderActiveTab();
            }
        }

        private void OnCreateDesktopShortcut(object sender, RoutedEventArgs e)
        {
            try
            {
                string exe = Process.GetCurrentProcess().MainModule.FileName;
                string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                string lnk = Path.Combine(desktop, "ReVISE.lnk");
                string psCmd = string.Format(
                    "$s = (New-Object -ComObject WScript.Shell).CreateShortcut({0}); $s.TargetPath = {1}; $s.WorkingDirectory = {2}; $s.Save()",
                    AppCore.PsQuote(lnk), AppCore.PsQuote(exe), AppCore.PsQuote(Path.GetDirectoryName(exe)));
                ScriptRunResult res = AppCore.RunPowerShellCommand(psCmd, false);
                if (res.ExitCode != 0) throw new InvalidOperationException(res.Output);
                _actionLog = "Desktop shortcut created: " + lnk;
                RenderActiveTab();
            }
            catch (Exception ex)
            {
                _actionLog = "Could not create shortcut: " + ex.Message;
                RenderActiveTab();
            }
        }

        private void RunBugReportAction()
        {
            if (!_status.Found)
            {
                SetBanner("Choose your WingVIn folder first.", true);
                return;
            }
            string script = ResolveHelperScript("bug-report.ps1");
            if (script == null)
            {
                SetBanner("bug-report.ps1 not found beside ReVISE.exe.", true);
                return;
            }
            _busy = true;
            SetBanner("Creating scrubbed bug report ZIP...", false);
            ThreadPool.QueueUserWorkItem(delegate
            {
                ScriptRunResult res;
                try
                {
                    res = AppCore.RunPowerShellScript(script, "-Folder " + AppCore.PsQuote(_status.Folder) + " -Quiet", false);
                }
                catch (Exception ex)
                {
                    res = new ScriptRunResult { ExitCode = 1, Output = ex.Message };
                }
                Dispatcher.BeginInvoke((Action)delegate
                {
                    _busy = false;
                    if (res.ExitCode == 0)
                    {
                        string zipPath = null;
                        foreach (string line in (res.Output ?? "").Split('\n'))
                        {
                            string t = line.Trim();
                            if (t.StartsWith("REPORT ")) zipPath = t.Substring(7).Trim();
                        }
                        if (!string.IsNullOrEmpty(zipPath))
                        {
                            _lastBugZipPath = zipPath;
                            OpenInExplorer(zipPath);
                        }
                        // Automatically open the GitHub issue maker in the user's browser!
                        OpenUrl(AppCore.GitHubBugFormUrl);
                        SetBanner("Bug report ZIP ready and GitHub bug form opened in your browser.", false);
                        RenderActiveTab();
                    }
                    else
                    {
                        SetBanner("Bug report failed: " + res.Output, true);
                    }
                });
            });
        }

        private void SetBanner(string text, bool isError)
        {
            _bannerText = text;
            _bannerIsError = isError;
            if (_activeTab == "mods") RenderActiveTab();
        }

        private static void OpenInExplorer(string path)
        {
            try
            {
                if (File.Exists(path)) Process.Start("explorer.exe", "/select,\"" + path + "\"");
                else if (Directory.Exists(path)) Process.Start("explorer.exe", "\"" + path + "\"");
            }
            catch { }
        }

        private static void OpenFile(string path)
        {
            try
            {
                if (File.Exists(path)) Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
            }
            catch { }
        }

        private static void OpenUrl(string url)
        {
            try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
            catch { }
        }
    }
}
