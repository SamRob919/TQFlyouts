using Microsoft.Win32;
using ModernFlyouts.Controls;
using ModernFlyouts.Helpers;
using System;
using System.Runtime.InteropServices;
using System.Windows.Threading;

namespace ModernFlyouts
{
    /// <summary>
    /// Shows a flyout with the battery level when the charger is plugged in or unplugged.
    /// </summary>
    public class BatteryFlyoutHelper : FlyoutHelperBase
    {
        private readonly LockKeysControl batteryControl;
        private readonly DispatcherTimer timer;
        private byte? lastAcStatus;

        public BatteryFlyoutHelper()
        {
            AlwaysHandleDefaultFlyout = false;

            batteryControl = new LockKeysControl();
            PrimaryContent = batteryControl;

            // Windows says when the power changes. Look once more just after, in case the reading was a moment behind.
            timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(1.5) };
            timer.Tick += (_, _) => { timer.Stop(); Check(); };
            SystemEvents.PowerModeChanged += (_, _) => timer.Dispatcher.BeginInvoke(new Action(() =>
            {
                Check();
                timer.Stop();
                timer.Start();
            }));
            Check();
        }

        private void Check()
        {
            if (!GetSystemPowerStatus(out var status)) return;
            if ((status.BatteryFlag & 128) != 0) return; // no battery (desktop PC)
            if (status.ACLineStatus > 1) return;         // unknown

            if (lastAcStatus == null)
            {
                lastAcStatus = status.ACLineStatus;
                return;
            }

            if (status.ACLineStatus == lastAcStatus) return;
            lastAcStatus = status.ACLineStatus;

            if (!IsEnabled || !ExtrasSettings.Instance.BatteryFlyout) return;

            bool charging = status.ACLineStatus == 1;
            int percent = status.BatteryLifePercent <= 100 ? status.BatteryLifePercent : -1;

            batteryControl.LockGlyph.Glyph = GetGlyph(charging, percent);
            batteryControl.txt.Text = percent >= 0
                ? (charging ? $"Charging · {percent}%" : $"On battery · {percent}%")
                : (charging ? "Charging" : "On battery");

            RequestShowFlyout();
        }

        private static string GetGlyph(bool charging, int percent)
        {
            if (percent < 0) percent = 100;
            if (percent >= 95) return charging ? "\uE83E" : "\uE83F";
            int step = Math.Clamp(percent / 10, 0, 9);
            return ((char)((charging ? 0xE85A : 0xE850) + step)).ToString();
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct SYSTEM_POWER_STATUS
        {
            public byte ACLineStatus;
            public byte BatteryFlag;
            public byte BatteryLifePercent;
            public byte SystemStatusFlag;
            public int BatteryLifeTime;
            public int BatteryFullLifeTime;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetSystemPowerStatus(out SYSTEM_POWER_STATUS status);
    }
}
