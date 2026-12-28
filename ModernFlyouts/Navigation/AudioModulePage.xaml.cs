using ModernFlyouts.Helpers;
using NAudio.CoreAudioApi;
using System.Collections.Generic;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;

namespace ModernFlyouts.Navigation
{
    public partial class AudioModulePage : Page
    {
        public record DeviceChoice(string Name, string Id);

        public AudioModulePage()
        {
            InitializeComponent();
            Loaded += (_, _) => LoadMeetingDevices();
        }

        private void LoadMeetingDevices()
        {
            var choices = new List<DeviceChoice> { new DeviceChoice("Don't change", string.Empty) };
            try
            {
                using var enumerator = new MMDeviceEnumerator();
                foreach (var device in enumerator.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
                {
                    string name;
                    try { name = device.FriendlyName; } catch { name = "Unknown device"; }
                    choices.Add(new DeviceChoice(name, device.ID));
                    try { device.Dispose(); } catch { }
                }
            }
            catch { }

            MeetingDeviceBox.ItemsSource = choices;
            // Re-read the saved choice now the list is filled (keeps the two-way binding intact)
            System.Windows.Data.BindingOperations.GetBindingExpression(MeetingDeviceBox, System.Windows.Controls.Primitives.Selector.SelectedValueProperty)?.UpdateTarget();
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
