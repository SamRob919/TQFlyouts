using ModernWpf.Controls;
using System.Windows;
using System.Windows.Input;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Makes the whole row of a switch clickable. Used by the switch style in App.xaml, which has no draggable knob.
    /// </summary>
    public static class SwitchHelper
    {
        public static readonly DependencyProperty ClickRowProperty =
            DependencyProperty.RegisterAttached("ClickRow", typeof(bool), typeof(SwitchHelper), new PropertyMetadata(false, OnChanged));

        public static bool GetClickRow(DependencyObject d) => (bool)d.GetValue(ClickRowProperty);

        public static void SetClickRow(DependencyObject d, bool value) => d.SetValue(ClickRowProperty, value);

        private static void OnChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
        {
            if (d is not ToggleSwitch toggle) return;
            toggle.MouseLeftButtonUp -= OnClick;
            if ((bool)e.NewValue) toggle.MouseLeftButtonUp += OnClick;
        }

        private static void OnClick(object sender, MouseButtonEventArgs e)
        {
            var toggle = (ToggleSwitch)sender;
            toggle.SetCurrentValue(ToggleSwitch.IsOnProperty, !toggle.IsOn);
            e.Handled = true;
        }
    }
}
