using ModernFlyouts.Controls;
using NAudio.CoreAudioApi;
using NAudio.CoreAudioApi.Interfaces;
using System;
using System.Windows;

namespace ModernFlyouts
{
    /// <summary>
    /// Shows a flyout when the microphone is muted or unmuted
    /// (for example with the laptop's mic-mute key).
    /// </summary>
    public class MicFlyoutHelper : FlyoutHelperBase
    {
        private const string MicGlyph = "\uE720";
        private const string MicOffGlyph = "\uEC54";

        private LockKeysControl micControl;
        private MMDeviceEnumerator enumerator;
        private MMDevice mic;
        private CaptureNotificationClient client;
        private bool? lastMuted;

        public MicFlyoutHelper()
        {
            AlwaysHandleDefaultFlyout = false;

            micControl = new LockKeysControl();
            PrimaryContent = micControl;

            try
            {
                enumerator = new MMDeviceEnumerator();
                client = new CaptureNotificationClient();
                client.DefaultCaptureDeviceChanged += (_, _) => Application.Current?.Dispatcher.BeginInvoke(new Action(AttachDefaultMic));
                enumerator.RegisterEndpointNotificationCallback(client);
            }
            catch { }

            AttachDefaultMic();
        }

        private void AttachDefaultMic()
        {
            try
            {
                if (mic != null)
                {
                    mic.AudioEndpointVolume.OnVolumeNotification -= Mic_OnVolumeNotification;
                    mic = null;
                }

                if (enumerator != null && enumerator.HasDefaultAudioEndpoint(DataFlow.Capture, Role.Communications))
                {
                    mic = enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
                    lastMuted = mic.AudioEndpointVolume.Mute;
                    mic.AudioEndpointVolume.OnVolumeNotification += Mic_OnVolumeNotification;
                }
            }
            catch
            {
                mic = null;
            }
        }

        private void Mic_OnVolumeNotification(AudioVolumeNotificationData data)
        {
            bool muted = data.Muted;
            if (lastMuted == muted) return; // only react to mute changes, not level changes
            lastMuted = muted;

            Application.Current?.Dispatcher.BeginInvoke(new Action(() =>
            {
                if (!IsEnabled || !Helpers.ExtrasSettings.Instance.MicIndicator) return;

                micControl.LockGlyph.Glyph = muted ? MicOffGlyph : MicGlyph;
                micControl.txt.Text = muted ? "Microphone muted" : "Microphone on";
                RequestShowFlyout();
            }));
        }

        private class CaptureNotificationClient : IMMNotificationClient
        {
            public event EventHandler DefaultCaptureDeviceChanged;

            public void OnDefaultDeviceChanged(DataFlow flow, Role role, string defaultDeviceId)
            {
                if (flow == DataFlow.Capture && role == Role.Communications)
                {
                    DefaultCaptureDeviceChanged?.Invoke(this, EventArgs.Empty);
                }
            }

            public void OnDeviceAdded(string pwstrDeviceId) { }
            public void OnDeviceRemoved(string deviceId) { }
            public void OnDeviceStateChanged(string deviceId, DeviceState newState) { }
            public void OnPropertyValueChanged(string pwstrDeviceId, PropertyKey key) { }
        }
    }
}
