using ModernFlyouts.Helpers;
using System.Windows;
using System.Windows.Controls;

namespace ModernFlyouts.Navigation
{
    public partial class HomePage : Page
    {
        public HomePage()
        {
            InitializeComponent();
        }

        private void ShowPopup_Click(object sender, RoutedEventArgs e)
        {
            FlyoutHandler.Instance.ProcessFlyoutTrigger(new FlyoutTriggerData { TriggerType = FlyoutTriggerType.Volume });
        }

        private async void Update_Click(object sender, RoutedEventArgs e)
        {
            await UpdateService.Instance.RunAsync();
        }
    }
}
