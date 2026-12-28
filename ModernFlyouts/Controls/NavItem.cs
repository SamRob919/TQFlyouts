using System.Windows;
using System.Windows.Controls;

namespace ModernFlyouts.Controls
{
    /// <summary>
    /// One page in the side menu. A radio button, so the keyboard and screen readers treat the menu as one choice.
    /// </summary>
    public class NavItem : RadioButton
    {
        public static readonly DependencyProperty GlyphProperty =
            DependencyProperty.Register(nameof(Glyph), typeof(string), typeof(NavItem), new PropertyMetadata(string.Empty));

        public string Glyph
        {
            get => (string)GetValue(GlyphProperty);
            set => SetValue(GlyphProperty, value);
        }

        public string Page { get; set; }
    }
}
