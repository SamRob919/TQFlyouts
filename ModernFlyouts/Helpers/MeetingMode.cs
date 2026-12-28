using CommunityToolkit.Mvvm.ComponentModel;
using Microsoft.Win32;
using ModernFlyouts.Core.Media.Control;
using ModernFlyouts.Core.Utilities;
using NAudio.CoreAudioApi;
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Interop;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using Windows.Media.Control;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Meeting mode: pauses music, unmutes the mic, optionally switches to your headset,
    /// and shows a "Live" light. Everything goes back when it ends.
    /// Can turn itself on when a call app (Zoom, Teams, WhatsApp, Meet in a browser...) starts using the microphone.
    /// </summary>
    public class MeetingMode : ObservableObject
    {
        public static MeetingMode Instance { get; } = new();

        // Apps whose microphone use counts as "a call". Dictation apps such as Wispr Flow are deliberately not listed.
        private static readonly string[] callApps =
        {
            "zoom", "teams", "whatsapp", "slack", "discord", "webex", "skype", "facetime",
            "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe"
        };

        private readonly List<MediaSession> pausedSessions = new();
        private readonly List<GlobalSystemMediaTransportControlsSession> pausedWindowsSessions = new();
        private bool? micWasMuted;
        private string previousOutputId;
        private bool autoStarted;
        private bool waitForMicRelease; // you turned it off during a call: don't switch straight back on
        private RegistryWatcher micWatcher;
        private DispatcherTimer quietTimer;   // runs only when a call seems to have ended
        private DispatcherTimer meetingTimer; // runs only during Meeting mode
        private LiveLightWindow light;
        private int batteryWarnedAt = 101; // lowest level we've already warned about this meeting

        private bool isOn;
        public bool IsOn
        {
            get => isOn;
            set
            {
                if (value) TurnOn(false);
                else TurnOff(true);
            }
        }

        public void Initialize()
        {
            var dispatcher = Dispatcher.CurrentDispatcher;
            void Later(Action action) => dispatcher.BeginInvoke(DispatcherPriority.Background, action);

            // Wait 6 seconds of no call before ending, so a brief mic drop doesn't end it
            quietTimer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(6) };
            quietTimer.Tick += (_, _) =>
            {
                quietTimer.Stop();
                if (isOn && autoStarted && !CallAppUsingMic()) TurnOff(false);
            };

            meetingTimer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(30) };
            meetingTimer.Tick += (_, _) => { CheckBattery(); CheckCalls(); };

            SystemEvents.PowerModeChanged += (_, _) => Later(CheckBattery);
            ExtrasSettings.Instance.PropertyChanged += (_, e) =>
            {
                if (e.PropertyName == nameof(ExtrasSettings.MeetingAuto)) Later(CheckCalls);
            };

            // Windows notes in the registry which apps are using the microphone, and tells us when that changes
            micWatcher = new RegistryWatcher(Registry.CurrentUser, MicStore);
            micWatcher.Changed += (_, _) => Later(CheckCalls);
            if (!micWatcher.Start())
            {
                var fallback = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(10) };
                fallback.Tick += (_, _) =>
                {
                    if (micWatcher.Start()) fallback.Stop();
                    CheckCalls();
                };
                fallback.Start();
            }
            Later(CheckCalls);
        }

        public void Toggle() => IsOn = !IsOn;

        #region On / off

        private void TurnOn(bool automatic)
        {
            if (isOn) return;
            isOn = true;
            meetingTimer?.Start();
            autoStarted = automatic;
            OnPropertyChanged(nameof(IsOn));

            // 1. Pause whatever is playing (remember it, to resume later)
            pausedSessions.Clear();
            try
            {
                foreach (var session in FlyoutHandler.Instance.AudioFlyoutHelper.GetMediaSessions())
                {
                    // Don't ask "is Pause available?" first: apps like Spotify report play/pause as one
                    // combined button, so that check says no even though pausing works.
                    if (session.IsPlaying && session.PauseCommand != null)
                    {
                        session.PauseCommand.Execute(null);
                        pausedSessions.Add(session);
                    }
                }
            }
            catch { }

            // 1b. Also pause through Windows' own media controls (what the Windows volume pop-up uses)
            PauseWithWindowsMediaControls();

            // 2. Make sure the microphone isn't muted
            micWasMuted = null;
            try
            {
                using var enumerator = new MMDeviceEnumerator();
                if (enumerator.HasDefaultAudioEndpoint(DataFlow.Capture, Role.Communications))
                {
                    using var mic = enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
                    micWasMuted = mic.AudioEndpointVolume.Mute;
                    if (micWasMuted == true) mic.AudioEndpointVolume.Mute = false;
                }
            }
            catch { }

            // 3. Switch to the meeting audio device, if one is chosen in settings
            previousOutputId = null;
            string target = ExtrasSettings.Instance.MeetingOutputDeviceId;
            if (!string.IsNullOrEmpty(target))
            {
                try
                {
                    using var enumerator = new MMDeviceEnumerator();
                    string current = null;
                    if (enumerator.HasDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia))
                    {
                        using var device = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                        current = device.ID;
                    }

                    if (current != target && AudioOutputSwitcher.SetDefaultDevice(target))
                    {
                        previousOutputId = current;
                    }
                }
                catch { }
            }

            // 4. Live light
            batteryWarnedAt = 101;
            try
            {
                light ??= new LiveLightWindow();
                light.SetNormal();
                light.ShowLight();
            }
            catch { }
            CheckBattery();

            // 5. Keep the flyout (e.g. the mic indicator) out of screen sharing and recordings
            SetFlyoutHiddenFromCapture(true);
        }

        private void TurnOff(bool byHand)
        {
            if (!isOn) return;
            isOn = false;
            meetingTimer?.Stop();
            quietTimer?.Stop();
            if (byHand && autoStarted) waitForMicRelease = true;
            autoStarted = false;
            OnPropertyChanged(nameof(IsOn));

            try { light?.Hide(); } catch { }
            SetFlyoutHiddenFromCapture(false);

            // Put the audio device back
            if (!string.IsNullOrEmpty(previousOutputId))
            {
                AudioOutputSwitcher.SetDefaultDevice(previousOutputId);
                previousOutputId = null;
            }

            // Mute the mic again if it was muted before
            if (micWasMuted == true)
            {
                try
                {
                    using var enumerator = new MMDeviceEnumerator();
                    if (enumerator.HasDefaultAudioEndpoint(DataFlow.Capture, Role.Communications))
                    {
                        using var mic = enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
                        mic.AudioEndpointVolume.Mute = true;
                    }
                }
                catch { }
            }
            micWasMuted = null;

            // Resume the music that was playing
            foreach (var session in pausedSessions)
            {
                try
                {
                    if (!session.IsPlaying) session.PlayCommand?.Execute(null);
                }
                catch { }
            }
            pausedSessions.Clear();

            ResumeWithWindowsMediaControls();
        }

        private async void PauseWithWindowsMediaControls()
        {
            pausedWindowsSessions.Clear();
            try
            {
                var manager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
                foreach (var session in manager.GetSessions())
                {
                    try
                    {
                        var info = session.GetPlaybackInfo();
                        if (info != null && info.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
                        {
                            await session.TryPauseAsync();
                            pausedWindowsSessions.Add(session);
                        }
                    }
                    catch { }
                }
            }
            catch { }
        }

        private async void ResumeWithWindowsMediaControls()
        {
            var sessions = new List<GlobalSystemMediaTransportControlsSession>(pausedWindowsSessions);
            pausedWindowsSessions.Clear();
            foreach (var session in sessions)
            {
                try
                {
                    var info = session.GetPlaybackInfo();
                    if (info == null || info.PlaybackStatus != GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing)
                    {
                        await session.TryPlayAsync();
                    }
                }
                catch { }
            }
        }

        #endregion

        #region Battery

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

        /// <summary>During a call on battery: warn on the Live light at 20% and again at 10%. Clears when plugged in.</summary>
        private void CheckBattery()
        {
            if (!isOn || light == null) return;

            if (!ExtrasSettings.Instance.MeetingBatteryWarning || !GetSystemPowerStatus(out var status)
                || (status.BatteryFlag & 128) != 0 || status.BatteryLifePercent > 100)
            {
                light.SetNormal();
                return;
            }

            if (status.ACLineStatus == 1)
            {
                // Plugged in: back to normal, and warn again if it runs low later
                batteryWarnedAt = 101;
                light.SetNormal();
                return;
            }

            int percent = status.BatteryLifePercent;
            if (percent <= 20)
            {
                int threshold = percent <= 10 ? 10 : 20;
                if (threshold < batteryWarnedAt) batteryWarnedAt = threshold;
                light.SetWarning($"Battery {percent}% · plug in");
            }
        }

        #endregion

        #region Screen sharing

        private const uint WDA_NONE = 0x00;
        private const uint WDA_EXCLUDEFROMCAPTURE = 0x11; // Windows 10 2004 and later

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint affinity);

        /// <summary>You still see the window, but screen sharing and recordings don't.</summary>
        internal static void HideFromCapture(IntPtr hwnd, bool hide)
        {
            if (hwnd == IntPtr.Zero) return;
            try { SetWindowDisplayAffinity(hwnd, hide ? WDA_EXCLUDEFROMCAPTURE : WDA_NONE); } catch { }
        }

        private static void SetFlyoutHiddenFromCapture(bool hide)
        {
            try { HideFromCapture(FlyoutHandler.Instance.OnScreenFlyoutWindow.Handle, hide); } catch { }
        }

        #endregion

        #region Automatic start

        private void CheckCalls()
        {
            bool inCall = CallAppUsingMic();

            if (!inCall)
            {
                waitForMicRelease = false;
            }

            if (inCall && !isOn && !waitForMicRelease && ExtrasSettings.Instance.MeetingAuto)
            {
                TurnOn(true);
            }

            if (!inCall && isOn && autoStarted) quietTimer.Start(); // no effect if it's already counting
            else quietTimer.Stop();
        }

        private const string MicStore = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";

        private static bool CallAppUsingMic()
        {
            try
            {
                using var store = Registry.CurrentUser.OpenSubKey(MicStore);
                if (store == null) return false;

                foreach (var name in store.GetSubKeyNames())
                {
                    if (name == "NonPackaged")
                    {
                        using var desktopApps = store.OpenSubKey(name);
                        if (desktopApps == null) continue;
                        foreach (var app in desktopApps.GetSubKeyNames())
                        {
                            if (IsCallApp(app) && IsInUse(desktopApps, app)) return true;
                        }
                    }
                    else if (IsCallApp(name) && IsInUse(store, name))
                    {
                        return true;
                    }
                }
            }
            catch { }

            return false;
        }

        private static bool IsCallApp(string keyName)
        {
            foreach (var app in callApps)
            {
                if (keyName.IndexOf(app, StringComparison.OrdinalIgnoreCase) >= 0) return true;
            }
            return false;
        }

        private static bool IsInUse(RegistryKey parent, string name)
        {
            using var key = parent.OpenSubKey(name);
            if (key == null) return false;
            return key.GetValue("LastUsedTimeStop") is long stop && stop == 0
                && key.GetValue("LastUsedTimeStart") is long start && start > 0;
        }

        #endregion

        /// <summary>The small red "Live" light at the top of the screen. Click it to end Meeting mode.</summary>
        private class LiveLightWindow : Window
        {
            public LiveLightWindow()
            {
                WindowStyle = WindowStyle.None;
                AllowsTransparency = true;
                Background = Brushes.Transparent;
                Topmost = true;
                ShowInTaskbar = false;
                ShowActivated = false;
                ResizeMode = ResizeMode.NoResize;
                SizeToContent = SizeToContent.WidthAndHeight;
                Focusable = false;
                Title = "Meeting mode";

                var dot = new Ellipse
                {
                    Width = 8,
                    Height = 8,
                    Fill = new SolidColorBrush(Color.FromRgb(0xEF, 0x44, 0x44)),
                    Margin = new Thickness(0, 0, 8, 0),
                    VerticalAlignment = VerticalAlignment.Center
                };
                text = new TextBlock
                {
                    Text = "Live · Meeting mode",
                    Foreground = new SolidColorBrush(Color.FromRgb(0xFE, 0xCA, 0xCA)),
                    FontSize = 13,
                    FontWeight = FontWeights.SemiBold,
                    VerticalAlignment = VerticalAlignment.Center
                };
                this.dot = dot;
                var panel = new StackPanel { Orientation = Orientation.Horizontal };
                panel.Children.Add(dot);
                panel.Children.Add(text);

                border = new Border
                {
                    Background = new SolidColorBrush(Color.FromArgb(235, 0x3A, 0x0D, 0x0D)),
                    BorderBrush = new SolidColorBrush(Color.FromRgb(0x7F, 0x1D, 0x1D)),
                    BorderThickness = new Thickness(1),
                    CornerRadius = new CornerRadius(14),
                    Padding = new Thickness(14, 6, 14, 6),
                    Child = panel,
                    ToolTip = "Click to end Meeting mode",
                    Cursor = Cursors.Hand
                };
                Content = border;

                MouseLeftButtonUp += (_, _) => Instance.IsOn = false;
                SourceInitialized += (_, _) => HideFromCapture(new WindowInteropHelper(this).Handle, true);
                SizeChanged += (_, _) => Reposition();
            }

            private readonly Border border;
            private readonly TextBlock text;
            private readonly Ellipse dot;
            private bool warning;

            public void SetNormal()
            {
                if (!warning && text.Text == "Live · Meeting mode") return;
                warning = false;
                text.Text = "Live · Meeting mode";
                text.Foreground = new SolidColorBrush(Color.FromRgb(0xFE, 0xCA, 0xCA));
                dot.Fill = new SolidColorBrush(Color.FromRgb(0xEF, 0x44, 0x44));
                border.Background = new SolidColorBrush(Color.FromArgb(235, 0x3A, 0x0D, 0x0D));
                border.BorderBrush = new SolidColorBrush(Color.FromRgb(0x7F, 0x1D, 0x1D));
            }

            public void SetWarning(string message)
            {
                if (warning && text.Text == message) return;
                warning = true;
                text.Text = message;
                text.Foreground = new SolidColorBrush(Color.FromRgb(0xFE, 0xF3, 0xC7));
                dot.Fill = new SolidColorBrush(Color.FromRgb(0xF5, 0x9E, 0x0B));
                border.Background = new SolidColorBrush(Color.FromArgb(240, 0x45, 0x2A, 0x05));
                border.BorderBrush = new SolidColorBrush(Color.FromRgb(0xB4, 0x53, 0x09));
            }

            public void ShowLight()
            {
                Show();
                Reposition();
            }

            private void Reposition()
            {
                var area = SystemParameters.WorkArea;
                Left = area.Left + (area.Width - ActualWidth) / 2;
                Top = area.Top + 8;
            }
        }
    }
}
