using ModernFlyouts.Helpers;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;

namespace ModernFlyouts.Navigation
{
    public partial class AudioModulePage : Page
    {
        public AudioModulePage()
        {
            InitializeComponent();
        }

        private void OpenSpotifyDashboard_Click(object sender, RoutedEventArgs e)
        {
            try { Process.Start(new ProcessStartInfo(SpotifyConnector.DashboardUrl) { UseShellExecute = true }); } catch { }
        }

        private void CopySpotifyRedirect_Click(object sender, RoutedEventArgs e)
        {
            try { Clipboard.SetText(SpotifyConnector.RedirectUri); } catch { }
        }

        private async void ConnectSpotify_Click(object sender, RoutedEventArgs e)
        {
            await SpotifyConnector.Instance.ConnectAsync();
        }

        private void DisconnectSpotify_Click(object sender, RoutedEventArgs e)
        {
            SpotifyConnector.Instance.Disconnect();
        }
    }
}
