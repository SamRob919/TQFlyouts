using ModernFlyouts.Helpers;
using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace ModernFlyouts.Navigation
{
    public partial class AboutPage : Page
    {
        public AboutPage()
        {
            InitializeComponent();

            var file = Application.GetResourceStream(PackUriHelper.GetAbsoluteUri("Assets/Licences.txt"));
            if (file != null)
            {
                using var reader = new StreamReader(file.Stream);
                LicenceText.Text = reader.ReadToEnd();
            }
        }

        private async void Update_Click(object sender, RoutedEventArgs e)
        {
            await UpdateService.Instance.RunAsync();
        }
    }
}
