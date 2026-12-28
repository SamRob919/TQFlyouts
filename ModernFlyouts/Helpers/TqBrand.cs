using ModernWpf;
using System.Windows;
using System.Windows.Media;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// TQ Marketing branding, matching the team app. The app is always turquoise; album art only colours the music pop-up.
    /// </summary>
    internal static class TqBrand
    {
        // The team app's colours: turquoise for text and highlights, a slightly deeper teal for anything filled in.
        public static readonly Color Turquoise = Color.FromRgb(0x2D, 0xD4, 0xBF);
        public static readonly Color Fill = Color.FromRgb(0x14, 0xB8, 0xA6);
        private static readonly Color DarkInk = Color.FromRgb(0x03, 0x24, 0x21);

        private static readonly string[] accentKeys =
        {
            "TqAccentBrush",
            "SliderTrackValueFill", "SliderTrackValueFillPointerOver", "SliderTrackValueFillPressed",
            "SliderThumbBackground", "SliderThumbBackgroundPointerOver", "SliderThumbBackgroundPressed"
        };
        private const string InkKey = "TqAccentInkBrush";

        /// <summary>Sets the turquoise accent for the whole app.</summary>
        public static void Apply()
        {
            try { ThemeManager.Current.AccentColor = Fill; } catch { }
        }

        /// <summary>Colours the pop-up only. Null goes back to turquoise.</summary>
        public static void SetAccent(Color? albumColour)
        {
            try
            {
                FrameworkElement view = FlyoutHandler.Instance?.OnScreenFlyoutView;
                if (view == null) return;

                if (albumColour is not Color colour)
                {
                    foreach (var key in accentKeys) view.Resources.Remove(key);
                    view.Resources.Remove(InkKey);
                    return;
                }

                bool light = (colour.R * 299 + colour.G * 587 + colour.B * 114) / 1000 > 120;
                var accent = Frozen(colour);
                foreach (var key in accentKeys) view.Resources[key] = accent;
                view.Resources[InkKey] = Frozen(light ? DarkInk : Colors.White);
            }
            catch { }
        }

        private static SolidColorBrush Frozen(Color color)
        {
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            return brush;
        }
    }
}
