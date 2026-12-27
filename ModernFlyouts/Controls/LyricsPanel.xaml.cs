using ModernFlyouts.Core.Media.Control;
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace ModernFlyouts.Controls
{
    /// <summary>
    /// Shows lyrics for the current song, fetched from LRCLIB (lrclib.net).
    /// Timed lyrics follow the song; untimed lyrics are shown as scrollable text.
    /// Only fetches while the lyrics view is open, and caches results per song.
    /// </summary>
    public partial class LyricsPanel : UserControl
    {
        private static readonly HttpClient http = CreateHttpClient();
        private static readonly Dictionary<string, LyricsResult> cache = new();
        private static readonly Regex timeTag = new(@"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]", RegexOptions.Compiled);
        private static readonly Regex bracketed = new(@"\s*[\(\[].*?[\)\]]", RegexOptions.Compiled);

        private readonly DispatcherTimer timer;
        private MediaSession session;
        private TimeSpan anchorPosition;
        private DateTime anchorTime = DateTime.UtcNow;
        private bool playing;
        private string currentKey;
        private LyricsResult current;
        private int currentIndex = -2;
        private int requestVersion;

        public LyricsPanel()
        {
            InitializeComponent();
            timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(250) };
            timer.Tick += (_, _) => UpdateLine();
            DataContextChanged += OnDataContextChanged;
            IsVisibleChanged += OnIsVisibleChanged;

            ApplySize();
            Helpers.ExtrasSettings.Instance.PropertyChanged += (_, e) =>
            {
                if (e.PropertyName == nameof(Helpers.ExtrasSettings.LargeLyrics))
                {
                    Dispatcher.BeginInvoke(new Action(ApplySize));
                }
            };
        }

        // Large lyrics: an extra line above, bigger text, tighter spacing
        private void ApplySize()
        {
            bool large = Helpers.ExtrasSettings.Instance.LargeLyrics;
            PrevLine2.Visibility = large ? Visibility.Visible : Visibility.Collapsed;
            CurrentLine.FontSize = large ? 20 : 17;
            CurrentLine.MaxHeight = large ? 56 : 48;
            double small = large ? 14 : 13;
            PrevLine2.FontSize = small;
            PrevLine.FontSize = small;
            NextLine.FontSize = small;
            NextLine2.FontSize = small;
            PlainText.FontSize = large ? 15 : 13;
            PrevLine.Margin = new Thickness(0, 0, 0, large ? 4 : 6);
            NextLine.Margin = new Thickness(0, large ? 4 : 6, 0, 0);
            NextLine2.Margin = new Thickness(0, large ? 2 : 4, 0, 0);
            Margin = large ? new Thickness(-6, -6, -6, 0) : new Thickness(0);
        }

        private static HttpClient CreateHttpClient()
        {
            var client = new HttpClient { Timeout = TimeSpan.FromSeconds(10) };
            client.DefaultRequestHeaders.UserAgent.ParseAdd("ModernFlyouts-Personal/1.0");
            return client;
        }

        #region Session tracking

        private void OnDataContextChanged(object sender, DependencyPropertyChangedEventArgs e)
        {
            if (session != null)
            {
                session.PropertyChanged -= Session_PropertyChanged;
            }

            session = DataContext as MediaSession;

            if (session != null)
            {
                session.PropertyChanged += Session_PropertyChanged;
                ResetAnchor();
                if (IsVisible) LoadLyrics();
            }
        }

        private void Session_PropertyChanged(object sender, PropertyChangedEventArgs e)
        {
            Dispatcher.BeginInvoke(new Action(() =>
            {
                if (session == null) return;

                switch (e.PropertyName)
                {
                    case nameof(MediaSession.Title):
                    case nameof(MediaSession.Artist):
                        ResetAnchor();
                        if (IsVisible) LoadLyrics();
                        break;
                    case nameof(MediaSession.PlaybackPosition):
                        anchorPosition = session.PlaybackPosition;
                        anchorTime = DateTime.UtcNow;
                        UpdateLine();
                        break;
                    case nameof(MediaSession.IsPlaying):
                        anchorPosition = EstimatedPosition();
                        anchorTime = DateTime.UtcNow;
                        playing = session.IsPlaying;
                        break;
                }
            }));
        }

        private void ResetAnchor()
        {
            if (session == null) return;
            anchorPosition = session.PlaybackPosition;
            anchorTime = DateTime.UtcNow;
            playing = session.IsPlaying;
        }

        // The music app only reports its position now and then, so we count forward ourselves while it plays.
        private TimeSpan EstimatedPosition() => playing ? anchorPosition + (DateTime.UtcNow - anchorTime) : anchorPosition;

        private void OnIsVisibleChanged(object sender, DependencyPropertyChangedEventArgs e)
        {
            if (IsVisible)
            {
                ResetAnchor();
                LoadLyrics();
                timer.Start();
            }
            else
            {
                timer.Stop();
            }
        }

        #endregion

        #region Loading

        private async void LoadLyrics()
        {
            if (session == null) return;

            string title = session.Title?.Trim();
            string artist = session.Artist?.Trim();

            if (string.IsNullOrEmpty(title))
            {
                ShowMessage("Nothing playing");
                return;
            }

            string key = (artist ?? string.Empty) + "\u0001" + title;
            if (key == currentKey && current != null)
            {
                Render();
                return;
            }

            currentKey = key;
            current = null;
            currentIndex = -2;
            int version = ++requestVersion;

            if (!cache.TryGetValue(key, out var result))
            {
                ShowMessage("Looking for lyrics…");
                double duration = (session.TimelineEndTime - session.TimelineStartTime).TotalSeconds;
                result = await FetchAsync(title, artist, duration);
                if (result != null) cache[key] = result;
            }

            if (version != requestVersion) return; // song changed while we were fetching

            current = result;
            Render();
        }

        private static async Task<LyricsResult> FetchAsync(string title, string artist, double duration)
        {
            try
            {
                string url = "https://lrclib.net/api/search?track_name=" + Uri.EscapeDataString(title);
                if (!string.IsNullOrEmpty(artist)) url += "&artist_name=" + Uri.EscapeDataString(artist);

                var result = await SearchAsync(url, duration);

                // Fallback for titles like "Artist - Song (Official Video)" from YouTube
                if (result == null || !result.Found)
                {
                    string cleaned = bracketed.Replace(title, string.Empty).Trim();
                    if (!string.IsNullOrEmpty(cleaned))
                    {
                        string q = cleaned.Contains(" - ") || string.IsNullOrEmpty(artist) ? cleaned : artist + " " + cleaned;
                        var fallback = await SearchAsync("https://lrclib.net/api/search?q=" + Uri.EscapeDataString(q), duration);
                        if (fallback != null && (fallback.Found || result == null)) result = fallback;
                    }
                }

                return result;
            }
            catch
            {
                return null;
            }
        }

        private static async Task<LyricsResult> SearchAsync(string url, double duration)
        {
            using var response = await http.GetAsync(url);
            if (!response.IsSuccessStatusCode) return null;

            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (doc.RootElement.ValueKind != JsonValueKind.Array) return LyricsResult.NotFound;

            LyricsResult best = null;
            double bestScore = double.MaxValue;

            foreach (var item in doc.RootElement.EnumerateArray())
            {
                string synced = GetString(item, "syncedLyrics");
                string plain = GetString(item, "plainLyrics");
                bool instrumental = item.TryGetProperty("instrumental", out var ins) && ins.ValueKind == JsonValueKind.True;

                if (string.IsNullOrWhiteSpace(synced) && string.IsNullOrWhiteSpace(plain) && !instrumental) continue;

                double d = item.TryGetProperty("duration", out var dur) && dur.ValueKind == JsonValueKind.Number ? dur.GetDouble() : 0;
                bool knowBoth = duration > 1 && d > 0;
                if (knowBoth && Math.Abs(d - duration) > 10) continue; // a different version of the song

                double score = knowBoth ? Math.Abs(d - duration) : 5;
                if (string.IsNullOrWhiteSpace(synced)) score += 3; // prefer timed lyrics

                if (score < bestScore)
                {
                    bestScore = score;
                    best = LyricsResult.Create(synced, plain, instrumental);
                }
            }

            return best ?? LyricsResult.NotFound;
        }

        private static string GetString(JsonElement item, string name) =>
            item.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

        #endregion

        #region Display

        private void ShowMessage(string message)
        {
            MessageText.Text = message;
            MessageText.Visibility = Visibility.Visible;
            SyncedView.Visibility = Visibility.Collapsed;
            PlainView.Visibility = Visibility.Collapsed;
        }

        private void Render()
        {
            if (current == null)
            {
                ShowMessage("Couldn't reach the lyrics service.\nCheck your internet connection.");
            }
            else if (current.Instrumental)
            {
                ShowMessage("♪  Instrumental  ♪");
            }
            else if (current.Lines.Count > 0)
            {
                MessageText.Visibility = Visibility.Collapsed;
                PlainView.Visibility = Visibility.Collapsed;
                SyncedView.Visibility = Visibility.Visible;
                currentIndex = -2;
                UpdateLine();
            }
            else if (!string.IsNullOrWhiteSpace(current.Plain))
            {
                MessageText.Visibility = Visibility.Collapsed;
                SyncedView.Visibility = Visibility.Collapsed;
                PlainView.Visibility = Visibility.Visible;
                PlainText.Text = current.Plain;
                PlainView.ScrollToTop();
            }
            else
            {
                ShowMessage("No lyrics found for this song.");
            }
        }

        private void UpdateLine()
        {
            if (!IsVisible || current == null || current.Lines.Count == 0) return;

            var lines = current.Lines;
            var pos = EstimatedPosition() + TimeSpan.FromMilliseconds(300);

            int index = -1;
            for (int i = 0; i < lines.Count; i++)
            {
                if (lines[i].Time <= pos) index = i;
                else break;
            }

            if (index == currentIndex) return;
            currentIndex = index;

            SetLine(PrevLine2, index - 2, lines);
            SetLine(PrevLine, index - 1, lines);
            SetLine(CurrentLine, index, lines);
            if (index < 0) CurrentLine.Text = "♪";
            SetLine(NextLine, index + 1, lines);
            SetLine(NextLine2, index + 2, lines);
        }

        private static void SetLine(TextBlock block, int i, List<(TimeSpan Time, string Text)> lines)
        {
            bool valid = i >= 0 && i < lines.Count;
            block.Text = valid ? Show(lines[i].Text) : string.Empty;
            block.Tag = valid ? (object)lines[i].Time : null;
        }

        // Click a line to jump the song to that point
        private void Line_Click(object sender, System.Windows.Input.MouseButtonEventArgs e)
        {
            if (session == null || !session.IsPlaybackPositionEnabled) return;
            if (sender is TextBlock block && block.Tag is TimeSpan time)
            {
                session.PlaybackPosition = time;
                anchorPosition = time;
                anchorTime = DateTime.UtcNow;
                currentIndex = -2;
                UpdateLine();
                e.Handled = true;
            }
        }

        private static string Show(string text) => string.IsNullOrWhiteSpace(text) ? "♪" : text;

        #endregion

        private class LyricsResult
        {
            public static readonly LyricsResult NotFound = new() { Found = false };

            public bool Found { get; private init; } = true;
            public bool Instrumental { get; private init; }
            public string Plain { get; private init; }
            public List<(TimeSpan Time, string Text)> Lines { get; } = new();

            public static LyricsResult Create(string synced, string plain, bool instrumental)
            {
                var result = new LyricsResult { Plain = plain, Instrumental = instrumental && string.IsNullOrWhiteSpace(synced) && string.IsNullOrWhiteSpace(plain) };

                if (!string.IsNullOrWhiteSpace(synced))
                {
                    foreach (var rawLine in synced.Split('\n'))
                    {
                        var line = rawLine.TrimEnd('\r');
                        var matches = timeTag.Matches(line);
                        if (matches.Count == 0) continue;

                        var last = matches[matches.Count - 1];
                        string text = line.Substring(last.Index + last.Length).Trim();

                        foreach (Match m in matches)
                        {
                            if (int.TryParse(m.Groups[1].Value, out int minutes) &&
                                double.TryParse(m.Groups[2].Value.Replace(':', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out double seconds))
                            {
                                result.Lines.Add((TimeSpan.FromMinutes(minutes) + TimeSpan.FromSeconds(seconds), text));
                            }
                        }
                    }

                    result.Lines.Sort((a, b) => a.Time.CompareTo(b.Time));
                }

                return result;
            }
        }
    }
}
