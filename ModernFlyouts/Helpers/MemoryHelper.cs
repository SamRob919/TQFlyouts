using System;
using System.Windows.Threading;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Gives memory back to Windows after the busy moments: starting up and closing the settings window.
    /// </summary>
    internal static class MemoryHelper
    {
        private static DispatcherTimer timer;

        public static void TidySoon()
        {
            if (timer == null)
            {
                timer = new DispatcherTimer(DispatcherPriority.ApplicationIdle) { Interval = TimeSpan.FromSeconds(5) };
                timer.Tick += (_, _) =>
                {
                    timer.Stop();
                    // Twice, because windows and pictures are only let go after their finalizers have run
                    GC.Collect();
                    GC.WaitForPendingFinalizers();
                    GC.Collect(GC.MaxGeneration, GCCollectionMode.Aggressive, true, true);
                };
            }
            timer.Stop();
            timer.Start();
        }
    }
}
