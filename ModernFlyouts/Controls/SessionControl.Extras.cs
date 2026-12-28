using ModernFlyouts.Core.Media;
using ModernFlyouts.Core.Media.Control;
using ModernFlyouts.Helpers;
using System;
using System.ComponentModel;
using System.Windows;

namespace ModernFlyouts.Controls
{
    /// <summary>
    /// Buttons that change with the app that's playing:
    /// Spotify gets Like + Up next, browser videos (YouTube etc.) get -10s / +10s.
    /// </summary>
    public partial class SessionControl
    {
        private static readonly string[] videoSources = { "Chrome", "Edge", "Firefox", "Opera", "Brave", "Vivaldi", "YouTube", "Arc", "VLC", "Films", "Movies", "Netflix", "Prime Video", "Disney" };

        private MediaSession extrasSession;
        private int extrasVersion;
        private string likeUri;
        private TimeSpan positionAnchor;
        private DateTime positionAnchorTime = DateTime.UtcNow;

        private bool flyoutOpenedHooked;

        private void InitializeExtras()
        {
            // Re-check Spotify every time the flyout pops up (e.g. if you liked a song inside Spotify)
            Loaded += (_, _) =>
            {
                var window = FlyoutHandler.Instance?.OnScreenFlyoutWindow;
                if (window != null && !flyoutOpenedHooked)
                {
                    window.Opened += (_, _) => RefreshExtras();
                    flyoutOpenedHooked = true;
                }
            };

            DataContextChanged += (_, _) => AttachExtras();
            IsVisibleChanged += (_, _) => { if (IsVisible) RefreshExtras(); };

            SpotifyConnector.Instance.PropertyChanged += (_, e) =>
            {
                if (e.PropertyName == nameof(SpotifyConnector.IsConnected))
                {
                    Dispatcher.BeginInvoke(new Action(RefreshExtras));
                }
            };

            LikeButton.Click += LikeButton_Click;
            Back10Button.Click += (_, _) => SeekBy(-10);
            Forward10Button.Click += (_, _) => SeekBy(10);
        }

        private void AttachExtras()
        {
            if (extrasSession != null)
            {
                extrasSession.PropertyChanged -= ExtrasSession_PropertyChanged;
            }

            extrasSession = DataContext as MediaSession;

            if (extrasSession != null)
            {
                extrasSession.PropertyChanged += ExtrasSession_PropertyChanged;
                positionAnchor = extrasSession.PlaybackPosition;
                positionAnchorTime = DateTime.UtcNow;
            }

            RefreshExtras();
        }

        private void ExtrasSession_PropertyChanged(object sender, PropertyChangedEventArgs e)
        {
            switch (e.PropertyName)
            {
                case nameof(MediaSession.PlaybackPosition):
                    var position = (sender as MediaSession)?.PlaybackPosition ?? TimeSpan.Zero;
                    Dispatcher.BeginInvoke(new Action(() =>
                    {
                        positionAnchor = position;
                        positionAnchorTime = DateTime.UtcNow;
                    }));
                    break;

                case nameof(MediaSession.IsPlaying):
                    Dispatcher.BeginInvoke(new Action(() =>
                    {
                        positionAnchor = EstimatedPosition(!(extrasSession?.IsPlaying ?? false));
                        positionAnchorTime = DateTime.UtcNow;
                    }));
                    break;

                case nameof(MediaSession.MediaSourceName):
                case nameof(MediaSession.PlaybackType):
                case nameof(MediaSession.IsPlaybackPositionEnabled):
                case nameof(MediaSession.Title):
                    Dispatcher.BeginInvoke(new Action(RefreshExtras));
                    break;
            }
        }

        private static bool IsSpotify(MediaSession session) =>
            session?.MediaSourceName?.IndexOf("Spotify", StringComparison.OrdinalIgnoreCase) >= 0;

        private static bool IsVideoSource(MediaSession session)
        {
            if (session == null) return false;
            if (session.PlaybackType == MediaPlaybackType.Video) return true;

            string name = session.MediaSourceName ?? string.Empty;
            foreach (var source in videoSources)
            {
                if (name.IndexOf(source, StringComparison.OrdinalIgnoreCase) >= 0) return true;
            }
            return false;
        }

        private async void RefreshExtras()
        {
            var session = extrasSession;
            int version = ++extrasVersion;

            // Videos and browsers: quick 10-second skips (only if the app allows seeking)
            bool showSkips = session != null && !IsSpotify(session) && IsVideoSource(session) && session.IsPlaybackPositionEnabled;
            Back10Button.Visibility = showSkips ? Visibility.Visible : Visibility.Collapsed;
            Forward10Button.Visibility = showSkips ? Visibility.Visible : Visibility.Collapsed;

            // Make room for the extra buttons: tighter spacing, and shift the row clear of the "..." button
            PlayPauseButton.Margin = showSkips ? new Thickness(12, 0, 12, 0) : new Thickness(26, 0, 26, 0);
            if (PreviousButton.Parent is FrameworkElement controlsRow)
            {
                controlsRow.Margin = showSkips ? new Thickness(48, 0, 0, 0) : new Thickness(0);
            }

            // Spotify: Like button + Up next (needs Spotify connected in settings)
            if (!IsSpotify(session) || !SpotifyConnector.Instance.IsConnected)
            {
                LikeButton.Visibility = Visibility.Collapsed;
                UpNextText.Visibility = Visibility.Collapsed;
                likeUri = null;
                return;
            }

            if (!IsVisible) return; // only ask Spotify while the flyout is showing

            try
            {
                var track = await SpotifyConnector.Instance.GetCurrentTrackAsync();
                if (version != extrasVersion) return;

                if (track != null && TitlesMatch(track.Name, session.Title))
                {
                    likeUri = track.Uri;
                    var saved = await SpotifyConnector.Instance.IsSavedAsync(track.Uri);
                    if (version != extrasVersion) return;

                    SetLiked(saved == true);
                    LikeButton.Visibility = Visibility.Visible;
                }
                else
                {
                    likeUri = null;
                    LikeButton.Visibility = Visibility.Collapsed;
                }

                var upNext = await SpotifyConnector.Instance.GetUpNextAsync(track?.Uri);
                if (version != extrasVersion) return;

                UpNextText.Text = string.IsNullOrEmpty(upNext) ? string.Empty : "Up next: " + upNext;
                UpNextText.ToolTip = UpNextText.Text;
                UpNextText.Visibility = string.IsNullOrEmpty(upNext) ? Visibility.Collapsed : Visibility.Visible;
            }
            catch { }
        }

        private static bool TitlesMatch(string a, string b)
        {
            if (string.IsNullOrWhiteSpace(a) || string.IsNullOrWhiteSpace(b)) return false;
            a = a.Trim().ToLowerInvariant();
            b = b.Trim().ToLowerInvariant();
            return a == b || a.Contains(b) || b.Contains(a);
        }

        private void SetLiked(bool liked)
        {
            LikeButton.IsChecked = liked;
            LikeGlyph.Glyph = liked ? "\uE00B" : "\uE006";
            LikeButton.ToolTip = liked ? "Remove from Liked Songs" : "Add to Liked Songs";
        }

        private async void LikeButton_Click(object sender, RoutedEventArgs e)
        {
            e.Handled = true;
            string uri = likeUri;
            if (string.IsNullOrEmpty(uri)) return;

            bool want = LikeButton.IsChecked == true;
            SetLiked(want);

            bool ok = await SpotifyConnector.Instance.SetSavedAsync(uri, want);
            if (!ok && uri == likeUri)
            {
                SetLiked(!want);
            }
        }

        private TimeSpan EstimatedPosition(bool playing) =>
            playing ? positionAnchor + (DateTime.UtcNow - positionAnchorTime) : positionAnchor;

        private void SeekBy(int seconds)
        {
            var session = extrasSession;
            if (session == null || !session.IsPlaybackPositionEnabled) return;

            var target = EstimatedPosition(session.IsPlaying) + TimeSpan.FromSeconds(seconds);
            if (target < session.TimelineStartTime) target = session.TimelineStartTime;
            if (session.TimelineEndTime > session.TimelineStartTime && target > session.TimelineEndTime) target = session.TimelineEndTime;

            session.PlaybackPosition = target;
            positionAnchor = target;
            positionAnchorTime = DateTime.UtcNow;
        }
    }
}
