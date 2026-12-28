using ModernFlyouts.Core.Display;
using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Lets EdgeSwipe, running on the same PC, use this app's brightness pop-up and Meeting mode.
    /// It is a hidden window that only answers the two messages below.
    /// </summary>
    internal static class EdgeSwipeLink
    {
        // Must match the Flyouts class in EdgeSwipe
        private const string WindowName = "TQ Flyouts link";
        private const string MessageName = "TQFlyouts.Link";
        private const int ShowBrightness = 1; // answers 1 if this app is showing it, 0 if EdgeSwipe should
        private const int ToggleMeeting = 2;  // answers 2 if Meeting mode is now on, 1 if it is now off
        private const int IsMeeting = 3;      // the same answers, without changing it

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int RegisterWindowMessage(string name);

        private static HwndSource source;
        private static int message;

        public static void Initialize()
        {
            message = RegisterWindowMessage(MessageName);
            source = new HwndSource(new HwndSourceParameters(WindowName)
            {
                WindowStyle = 0,
                Width = 0,
                Height = 0,
                ParentWindow = new IntPtr(-3) // message-only: never on screen or in Alt+Tab
            });
            source.AddHook(OnMessage);
        }

        private static IntPtr OnMessage(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (message == 0 || msg != message) return IntPtr.Zero;
            handled = true;

            // Answer straight away and do the work afterwards, so EdgeSwipe never waits
            switch (wParam.ToInt64())
            {
                case ShowBrightness:
                    var app = FlyoutHandler.Instance;
                    if (app.DefaultFlyout != DefaultFlyout.ModernFlyouts
                        || !app.BrightnessFlyoutHelper.IsEnabled
                        || BrightnessManager.Instance?.BrightnessControllers.Count is null or 0)
                    {
                        return IntPtr.Zero;
                    }
                    Later(() => app.ProcessFlyoutTrigger(new FlyoutTriggerData { TriggerType = FlyoutTriggerType.Brightness }));
                    return new IntPtr(1);

                case ToggleMeeting:
                    bool on = !MeetingMode.Instance.IsOn;
                    Later(() => MeetingMode.Instance.IsOn = on);
                    return new IntPtr(on ? 2 : 1);

                case IsMeeting:
                    return new IntPtr(MeetingMode.Instance.IsOn ? 2 : 1);

                default:
                    return IntPtr.Zero;
            }
        }

        private static void Later(Action action) =>
            Application.Current.Dispatcher.BeginInvoke(DispatcherPriority.Normal, action);
    }
}
