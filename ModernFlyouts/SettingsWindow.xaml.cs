using ModernFlyouts.Controls;
using ModernFlyouts.Helpers;
using ModernFlyouts.Navigation;
using ModernWpf.Media.Animation;
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Windows;
using System.Windows.Interop;

namespace ModernFlyouts
{
    public partial class SettingsWindow : Window
    {
        // Below this width the side menu shows only its icons, the same as EdgeSwipe
        private const double CompactWidth = 620;

        private static readonly Dictionary<string, Type> pages = new()
        {
            ["home"] = typeof(HomePage),
            ["general"] = typeof(GeneralSettingsPage),
            ["personalization"] = typeof(PersonalizationPage),
            ["layout"] = typeof(LayoutPage),
            ["audio_module"] = typeof(AudioModulePage),
            ["brightness_module"] = typeof(BrightnessModulePage),
            ["airplane_mode_module"] = typeof(AirplaneModeModulePage),
            ["lock_keys_module"] = typeof(LockKeysModulePage),
            ["about"] = typeof(AboutPage)
        };

        private bool _isActive;
        private bool? isCompact;

        public SettingsWindow()
        {
            InitializeComponent();

            WindowPlacementHelper.SetPlacement(new WindowInteropHelper(this).EnsureHandle(), AppDataHelper.SettingsWindowPlacement);

            SizeChanged += (_, _) => UpdateMenu();
            UpdateMenu();

            ContentFrame.Navigated += OnNavigated;
            Items.First(i => i.Page == "home").IsChecked = true;
        }

        private IEnumerable<NavItem> Items => NavItems.Children.OfType<NavItem>().Append(AboutItem);

        private void UpdateMenu()
        {
            double width = ActualWidth > 0 ? ActualWidth : Width;
            bool compact = width < CompactWidth;
            if (compact == isCompact) return;

            isCompact = compact;
            Resources["NavTextVisibility"] = compact ? Visibility.Collapsed : Visibility.Visible;
            NavColumn.Width = new GridLength(compact ? 64 : 188);
            foreach (var item in Items)
            {
                item.ToolTip = compact ? item.Content : null;
            }
        }

        private void NavItem_Checked(object sender, RoutedEventArgs e)
        {
            if (e.OriginalSource is NavItem item
                && pages.TryGetValue(item.Page, out Type page)
                && ContentFrame.CurrentSourcePageType != page)
            {
                ContentFrame.Navigate(page, null, new EntranceNavigationTransitionInfo());
            }
        }

        private void OnNavigated(object sender, System.Windows.Navigation.NavigationEventArgs e)
        {
            var item = Items.FirstOrDefault(i => pages[i.Page] == ContentFrame.SourcePageType);
            if (item == null) return;

            item.IsChecked = true;
            HeaderBlock.Text = item.Content?.ToString();
        }

        protected override void OnActivated(EventArgs e)
        {
            if (!_isActive)
            {
                Workarounds.RenderLoopFix.ApplyFix();
                _isActive = true;
            }

            base.OnActivated(e);
        }

        protected override void OnDeactivated(EventArgs e)
        {
            _isActive = false;

            base.OnDeactivated(e);
        }

        protected override void OnClosing(CancelEventArgs e)
        {
            AppDataHelper.SettingsWindowPlacement = WindowPlacementHelper.GetPlacement(new WindowInteropHelper(this).Handle);
            base.OnClosing(e);
        }

        // Let the whole window go when it's closed. It is made again next time it's opened.
        protected override void OnClosed(EventArgs e)
        {
            base.OnClosed(e);
            ContentFrame.Content = null;
            FlyoutHandler.Instance.SettingsWindow = null;
            MemoryHelper.TidySoon();
        }
    }
}
