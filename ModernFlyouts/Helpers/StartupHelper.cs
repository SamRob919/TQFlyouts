using Microsoft.Win32;
using System;
using System.Threading.Tasks;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Run-at-startup via the current user's Run registry key (works without Microsoft Store packaging).
    /// </summary>
    internal class StartupHelper
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string ValueName = "ModernFlyouts";

        public static Task<bool> GetRunAtStartupEnabled()
        {
            try
            {
                using var key = Registry.CurrentUser.OpenSubKey(RunKey, false);
                return Task.FromResult(key?.GetValue(ValueName) != null);
            }
            catch { return Task.FromResult(false); }
        }

        public static void SetRunAtStartupEnabled(bool value)
        {
            try
            {
                using var key = Registry.CurrentUser.CreateSubKey(RunKey, true);
                if (value)
                {
                    key.SetValue(ValueName, "\"" + Environment.ProcessPath + "\"");
                }
                else if (key.GetValue(ValueName) != null)
                {
                    key.DeleteValue(ValueName, false);
                }
            }
            catch { }
        }
    }
}
