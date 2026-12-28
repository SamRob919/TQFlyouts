using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;
using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace ModernFlyouts.Core.Utilities
{
    /// <summary>
    /// Windows tells us when anything under a registry key changes, so nothing has to keep checking it.
    /// <see cref="Changed"/> is raised on a background thread.
    /// </summary>
    public sealed class RegistryWatcher
    {
        private const int NameChanged = 0x1;
        private const int ValueChanged = 0x4;
        private const int ThreadAgnostic = 0x10000000;

        [DllImport("advapi32.dll")]
        private static extern int RegNotifyChangeKeyValue(SafeRegistryHandle key, bool subtree, int filter, SafeWaitHandle handle, bool async);

        private readonly RegistryKey root;
        private readonly string path;
        private readonly AutoResetEvent signal = new(false);
        private RegistryKey key;
        private RegisteredWaitHandle wait;

        public event EventHandler Changed;

        public RegistryWatcher(RegistryKey root, string path)
        {
            this.root = root;
            this.path = path;
        }

        /// <summary>False if the key can't be watched, for example because it doesn't exist.</summary>
        public bool Start()
        {
            if (key != null) return true;
            try
            {
                key = root.OpenSubKey(path);
                if (key != null && Listen())
                {
                    wait = ThreadPool.RegisterWaitForSingleObject(signal, (_, _) =>
                    {
                        Listen(); // each request covers one change, so ask again first
                        Changed?.Invoke(this, EventArgs.Empty);
                    }, null, Timeout.Infinite, false);
                    return true;
                }
            }
            catch { }
            key?.Dispose();
            key = null;
            return false;
        }

        public void Stop()
        {
            wait?.Unregister(null);
            wait = null;
            key?.Dispose();
            key = null;
        }

        private bool Listen()
        {
            try
            {
                return key is { } k && RegNotifyChangeKeyValue(k.Handle, true, NameChanged | ValueChanged | ThreadAgnostic, signal.SafeWaitHandle, true) == 0;
            }
            catch (ObjectDisposedException) { return false; }
        }
    }
}
