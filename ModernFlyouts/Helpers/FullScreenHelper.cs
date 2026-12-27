using System.Runtime.InteropServices;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Tells whether a full-screen game, video or presentation is running,
    /// using the same check Windows uses to hold back notifications.
    /// </summary>
    internal static class FullScreenHelper
    {
        // QUERY_USER_NOTIFICATION_STATE
        private const int QUNS_BUSY = 2;                    // full-screen app (e.g. video in full screen)
        private const int QUNS_RUNNING_D3D_FULL_SCREEN = 3; // full-screen game
        private const int QUNS_PRESENTATION_MODE = 4;       // presentation mode

        [DllImport("shell32.dll")]
        private static extern int SHQueryUserNotificationState(out int state);

        public static bool IsFullScreenActive()
        {
            try
            {
                if (SHQueryUserNotificationState(out int state) == 0)
                {
                    return state == QUNS_BUSY || state == QUNS_RUNNING_D3D_FULL_SCREEN || state == QUNS_PRESENTATION_MODE;
                }
            }
            catch { }

            return false;
        }
    }
}
