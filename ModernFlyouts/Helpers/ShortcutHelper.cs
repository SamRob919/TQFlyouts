using System.Runtime.InteropServices;
using System.Windows.Input;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Ctrl + Alt + M shows the volume and media flyout without changing the volume.
    /// Ctrl + Alt + L turns Meeting mode on or off.
    /// </summary>
    internal static class ShortcutHelper
    {
        private const int VK_SHIFT = 0x10;
        private const int VK_CONTROL = 0x11;
        private const int VK_MENU = 0x12; // Alt

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private static bool IsDown(int vk) => (GetAsyncKeyState(vk) & 0x8000) != 0;

        public static void Initialize(FlyoutHandler handler)
        {
            handler.KeyboardHook.KeyDown += (key, virtualKey) =>
            {
                if (key == Key.L && IsDown(VK_CONTROL) && IsDown(VK_MENU) && !IsDown(VK_SHIFT))
                {
                    MeetingMode.Instance.Toggle();
                    return;
                }

                if (!ExtrasSettings.Instance.Shortcut) return;

                if (key == Key.M && IsDown(VK_CONTROL) && IsDown(VK_MENU) && !IsDown(VK_SHIFT))
                {
                    handler.ProcessFlyoutTrigger(new FlyoutTriggerData { TriggerType = FlyoutTriggerType.Volume });
                }
            };
        }
    }
}
