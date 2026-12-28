using Microsoft.Win32;
using System;

namespace ModernFlyouts.Core.Utilities
{
    public class AirplaneModeWatcher
    {
        private const string KeyPath = @"SYSTEM\CurrentControlSet\Control\RadioManagement\SystemRadioState";

        private readonly RegistryWatcher watcher = new(Registry.LocalMachine, KeyPath);
        private bool last;

        public event EventHandler<AirplaneModeChangedEventArgs> Changed;

        public AirplaneModeWatcher()
        {
            watcher.Changed += (_, _) =>
            {
                bool now = GetIsAirplaneModeEnabled();
                if (now == last) return;
                last = now;
                Changed?.Invoke(this, new AirplaneModeChangedEventArgs(now));
            };
        }

        public void Start()
        {
            last = GetIsAirplaneModeEnabled();
            watcher.Start();
        }

        public void Stop() => watcher.Stop();

        public static bool GetIsAirplaneModeEnabled()
        {
            using var key = Registry.LocalMachine.OpenSubKey(KeyPath, false);
            return key?.GetValue("") is int state && state == 1;
        }
    }

    public class AirplaneModeChangedEventArgs : EventArgs
    {
        public AirplaneModeChangedEventArgs(bool isEnabled)
        {
            IsEnabled = isEnabled;
        }

        public bool IsEnabled { get; }
    }
}
