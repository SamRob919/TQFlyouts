using CommunityToolkit.Mvvm.ComponentModel;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// On/off switches for the extra features added to this copy of ModernFlyouts.
    /// Saved with the rest of the settings.
    /// </summary>
    public class ExtrasSettings : ObservableObject
    {
        public static ExtrasSettings Instance { get; } = new();

        private bool albumColours = AppDataHelper.GetValue(true, "Extras_AlbumColours");
        public bool AlbumColours
        {
            get => albumColours;
            set
            {
                if (SetProperty(ref albumColours, value))
                {
                    AppDataHelper.SetValue(value, "Extras_AlbumColours");
                    AlbumAccent.OnSettingChanged();
                }
            }
        }

        private bool micIndicator = AppDataHelper.GetValue(true, "Extras_MicIndicator");
        public bool MicIndicator
        {
            get => micIndicator;
            set { if (SetProperty(ref micIndicator, value)) AppDataHelper.SetValue(value, "Extras_MicIndicator"); }
        }

        private bool hideInFullScreen = AppDataHelper.GetValue(true, "Extras_HideInFullScreen");
        public bool HideInFullScreen
        {
            get => hideInFullScreen;
            set { if (SetProperty(ref hideInFullScreen, value)) AppDataHelper.SetValue(value, "Extras_HideInFullScreen"); }
        }

        private bool lyrics = AppDataHelper.GetValue(true, "Extras_Lyrics");
        public bool Lyrics
        {
            get => lyrics;
            set
            {
                if (SetProperty(ref lyrics, value))
                {
                    AppDataHelper.SetValue(value, "Extras_Lyrics");
                    if (!value) LyricsOpen = false;
                }
            }
        }

        // Remembers whether the lyrics view was left open
        private bool lyricsOpen = AppDataHelper.GetValue(false, "Extras_LyricsOpen");
        public bool LyricsOpen
        {
            get => lyricsOpen;
            set { if (SetProperty(ref lyricsOpen, value)) AppDataHelper.SetValue(value, "Extras_LyricsOpen"); }
        }

        private bool largeLyrics = AppDataHelper.GetValue(false, "Extras_LargeLyrics");
        public bool LargeLyrics
        {
            get => largeLyrics;
            set { if (SetProperty(ref largeLyrics, value)) AppDataHelper.SetValue(value, "Extras_LargeLyrics"); }
        }

        private bool batteryFlyout = AppDataHelper.GetValue(true, "Extras_BatteryFlyout");
        public bool BatteryFlyout
        {
            get => batteryFlyout;
            set { if (SetProperty(ref batteryFlyout, value)) AppDataHelper.SetValue(value, "Extras_BatteryFlyout"); }
        }

        private bool shortcut = AppDataHelper.GetValue(true, "Extras_Shortcut");
        public bool Shortcut
        {
            get => shortcut;
            set { if (SetProperty(ref shortcut, value)) AppDataHelper.SetValue(value, "Extras_Shortcut"); }
        }
    }
}
