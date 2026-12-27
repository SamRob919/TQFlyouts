using CommunityToolkit.Mvvm.ComponentModel;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace ModernFlyouts.Helpers
{
    public record SpotifyTrack(string Uri, string Name);

    /// <summary>
    /// Connects to your Spotify account (Spotify Web API, Personal tier) for the Like button and "Up next".
    /// Uses the PKCE sign-in flow, so no client secret is stored. The sign-in token is encrypted for your Windows account.
    /// </summary>
    public class SpotifyConnector : ObservableObject
    {
        public static SpotifyConnector Instance { get; } = new();

        private const int Port = 47823;
        public const string RedirectUri = "http://127.0.0.1:47823/callback";
        public const string DashboardUrl = "https://developer.spotify.com/dashboard";
        // Only what we need: read/save Liked Songs, read what's playing and the queue
        private const string Scopes = "user-library-read user-library-modify user-read-playback-state";

        private static readonly HttpClient http = new() { Timeout = TimeSpan.FromSeconds(10) };

        private readonly SemaphoreSlim tokenLock = new(1, 1);
        private string accessToken;
        private DateTime accessTokenExpiry = DateTime.MinValue;
        private string refreshToken;

        // Rate limits: pause on 429, stop entirely if the daily quota is used up
        private bool quotaExceeded;
        private DateTime pausedUntil = DateTime.MinValue;

        // Small caches so we ask Spotify as little as possible
        private SpotifyTrack cachedTrack;
        private DateTime cachedTrackTime = DateTime.MinValue;
        private readonly Dictionary<string, (bool Liked, DateTime At)> likedCache = new();
        private string cachedUpNextFor;
        private string cachedUpNext;
        private DateTime cachedUpNextTime = DateTime.MinValue;

        private SpotifyConnector()
        {
            clientId = AppDataHelper.GetValue(string.Empty, "Extras_SpotifyClientId");
            refreshToken = Unprotect(AppDataHelper.GetValue(string.Empty, "Extras_SpotifyToken"));
            status = IsConnected ? "Connected to Spotify" : "Not connected";
        }

        #region Properties

        private string clientId;
        public string ClientId
        {
            get => clientId;
            set
            {
                if (SetProperty(ref clientId, value?.Trim() ?? string.Empty))
                {
                    AppDataHelper.SetValue(clientId, "Extras_SpotifyClientId");
                }
            }
        }

        public bool IsConnected => !string.IsNullOrEmpty(refreshToken);

        public string RedirectUriText => RedirectUri;

        private string status;
        public string Status
        {
            get => status;
            private set => SetProperty(ref status, value);
        }

        private bool isBusy;
        public bool IsBusy
        {
            get => isBusy;
            private set => SetProperty(ref isBusy, value);
        }

        #endregion

        #region Connect / disconnect

        public async Task ConnectAsync()
        {
            if (IsBusy) return;
            if (string.IsNullOrWhiteSpace(clientId))
            {
                Status = "Paste your Client ID first.";
                return;
            }

            IsBusy = true;
            TcpListener listener = null;

            try
            {
                string verifier = RandomString(64);
                string challenge = Base64Url(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
                string state = RandomString(16);

                listener = new TcpListener(IPAddress.Loopback, Port);
                listener.Start();

                string url = "https://accounts.spotify.com/authorize?response_type=code"
                    + "&client_id=" + Uri.EscapeDataString(clientId)
                    + "&scope=" + Uri.EscapeDataString(Scopes)
                    + "&redirect_uri=" + Uri.EscapeDataString(RedirectUri)
                    + "&code_challenge_method=S256&code_challenge=" + challenge
                    + "&state=" + state;

                Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
                Status = "Waiting for you to allow access in your browser…";

                var deadline = DateTime.UtcNow.AddMinutes(3);
                Dictionary<string, string> query = null;

                // Browsers sometimes open spare connections first, so wait for the real /callback request.
                while (query == null)
                {
                    var remaining = deadline - DateTime.UtcNow;
                    if (remaining <= TimeSpan.Zero)
                    {
                        Status = "Timed out. Click Connect to try again.";
                        return;
                    }

                    var acceptTask = listener.AcceptTcpClientAsync();
                    if (await Task.WhenAny(acceptTask, Task.Delay(remaining)) != acceptTask)
                    {
                        Status = "Timed out. Click Connect to try again.";
                        return;
                    }

                    using var client = await acceptTask;
                    var stream = client.GetStream();
                    string requestLine = await ReadRequestLineAsync(stream);

                    if (requestLine != null && requestLine.StartsWith("GET /callback", StringComparison.Ordinal))
                    {
                        query = ParseQuery(requestLine);
                        bool allowed = query.ContainsKey("code") && query.TryGetValue("state", out var returnedState) && returnedState == state;
                        await WriteResponseAsync(stream, allowed
                            ? "Connected to Spotify. You can close this tab and go back to ModernFlyouts."
                            : "Spotify didn't allow access. You can close this tab.");
                    }
                    else
                    {
                        await WriteResponseAsync(stream, string.Empty, "404 Not Found");
                    }
                }

                if (!query.TryGetValue("code", out var code) || !query.TryGetValue("state", out var gotState) || gotState != state)
                {
                    Status = query.TryGetValue("error", out var error) ? "Spotify said: " + error : "Couldn't connect. Try again.";
                    return;
                }

                bool ok = await PostTokenAsync(new Dictionary<string, string>
                {
                    ["grant_type"] = "authorization_code",
                    ["code"] = code,
                    ["redirect_uri"] = RedirectUri,
                    ["client_id"] = clientId,
                    ["code_verifier"] = verifier
                });

                if (!ok || string.IsNullOrEmpty(refreshToken))
                {
                    Status = "Couldn't finish connecting. Check the Client ID and the redirect URI in your Spotify app.";
                    return;
                }

                Status = "Connected to Spotify";
                quotaExceeded = false;
                pausedUntil = DateTime.MinValue;
                OnPropertyChanged(nameof(IsConnected));
            }
            catch (SocketException)
            {
                Status = "Couldn't start the sign-in (port 47823 is busy). Try again in a minute.";
            }
            catch (Exception ex)
            {
                Status = "Couldn't connect: " + ex.Message;
            }
            finally
            {
                try { listener?.Stop(); } catch { }
                IsBusy = false;
            }
        }

        public void Disconnect()
        {
            ForgetTokens();
            Status = "Not connected";
        }

        private void ForgetTokens()
        {
            refreshToken = null;
            accessToken = null;
            accessTokenExpiry = DateTime.MinValue;
            cachedTrack = null;
            cachedUpNext = null;
            cachedUpNextFor = null;
            likedCache.Clear();
            AppDataHelper.SetValue(string.Empty, "Extras_SpotifyToken");
            OnPropertyChanged(nameof(IsConnected));
        }

        #endregion

        #region Spotify calls

        public async Task<SpotifyTrack> GetCurrentTrackAsync()
        {
            if (cachedTrack != null && DateTime.UtcNow - cachedTrackTime < TimeSpan.FromSeconds(5)) return cachedTrack;

            var track = await FetchCurrentTrackAsync();
            cachedTrack = track;
            cachedTrackTime = DateTime.UtcNow;
            return track;
        }

        private async Task<SpotifyTrack> FetchCurrentTrackAsync()
        {
            using var response = await SendAsync(HttpMethod.Get, "https://api.spotify.com/v1/me/player/currently-playing");
            if (response == null || response.StatusCode == HttpStatusCode.NoContent || !response.IsSuccessStatusCode) return null;

            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (!doc.RootElement.TryGetProperty("item", out var item) || item.ValueKind != JsonValueKind.Object) return null;

            string uri = GetString(item, "uri");
            string name = GetString(item, "name");
            return string.IsNullOrEmpty(uri) ? null : new SpotifyTrack(uri, name);
        }

        public async Task<bool?> IsSavedAsync(string uri)
        {
            // Remember for a minute, so a like made inside Spotify shows up soon after
            if (likedCache.TryGetValue(uri, out var known) && DateTime.UtcNow - known.At < TimeSpan.FromSeconds(60)) return known.Liked;

            var result = await FetchIsSavedAsync(uri);
            if (result.HasValue) likedCache[uri] = (result.Value, DateTime.UtcNow);
            return result;
        }

        private async Task<bool?> FetchIsSavedAsync(string uri)
        {
            using var response = await SendAsync(HttpMethod.Get, "https://api.spotify.com/v1/me/library/contains?uris=" + Uri.EscapeDataString(uri));
            if (response == null || !response.IsSuccessStatusCode) return null;

            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (doc.RootElement.ValueKind == JsonValueKind.Array && doc.RootElement.GetArrayLength() > 0)
            {
                var first = doc.RootElement[0];
                if (first.ValueKind == JsonValueKind.True) return true;
                if (first.ValueKind == JsonValueKind.False) return false;
            }
            return null;
        }

        public async Task<bool> SetSavedAsync(string uri, bool save)
        {
            using var response = await SendAsync(save ? HttpMethod.Put : HttpMethod.Delete,
                "https://api.spotify.com/v1/me/library?uris=" + Uri.EscapeDataString(uri));
            bool ok = response != null && response.IsSuccessStatusCode;
            if (ok) likedCache[uri] = (save, DateTime.UtcNow);
            return ok;
        }

        public async Task<string> GetUpNextAsync(string currentUri)
        {
            if (currentUri != null && currentUri == cachedUpNextFor && DateTime.UtcNow - cachedUpNextTime < TimeSpan.FromSeconds(30))
            {
                return cachedUpNext;
            }

            var next = await FetchUpNextAsync();
            cachedUpNextFor = currentUri;
            cachedUpNext = next;
            cachedUpNextTime = DateTime.UtcNow;
            return next;
        }

        private async Task<string> FetchUpNextAsync()
        {
            using var response = await SendAsync(HttpMethod.Get, "https://api.spotify.com/v1/me/player/queue");
            if (response == null || !response.IsSuccessStatusCode) return null;

            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (!doc.RootElement.TryGetProperty("queue", out var queue) || queue.ValueKind != JsonValueKind.Array || queue.GetArrayLength() == 0) return null;

            var next = queue[0];
            string name = GetString(next, "name");
            string artist = null;
            if (next.TryGetProperty("artists", out var artists) && artists.ValueKind == JsonValueKind.Array && artists.GetArrayLength() > 0)
            {
                artist = GetString(artists[0], "name");
            }
            else if (next.TryGetProperty("show", out var show) && show.ValueKind == JsonValueKind.Object)
            {
                artist = GetString(show, "name");
            }

            if (string.IsNullOrEmpty(name)) return null;
            return string.IsNullOrEmpty(artist) ? name : name + " · " + artist;
        }

        #endregion

        #region Plumbing

        private async Task<HttpResponseMessage> SendAsync(HttpMethod method, string url)
        {
            if (quotaExceeded || DateTime.UtcNow < pausedUntil) return null;

            try
            {
                int rateLimitRetries = 0;

                for (int attempt = 0; attempt < 4; attempt++)
                {
                    var token = await GetAccessTokenAsync();
                    if (token == null) return null;

                    using var request = new HttpRequestMessage(method, url);
                    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
                    var response = await http.SendAsync(request);

                    switch (response.StatusCode)
                    {
                        case HttpStatusCode.Unauthorized when attempt == 0:
                            // Token expired early: refresh once and retry
                            response.Dispose();
                            accessToken = null;
                            continue;

                        case HttpStatusCode.Unauthorized:
                            response.Dispose();
                            Status = "Spotify sign-in stopped working. Click Disconnect, then Connect again.";
                            return null;

                        case HttpStatusCode.Forbidden:
                            response.Dispose();
                            Status = "Spotify refused access (403). Check that your Spotify account has Premium, that you created the app with this same account "
                                   + "(or are added under User Management), then Disconnect and Connect again.";
                            return null;

                        case (HttpStatusCode)429:
                            string body = string.Empty;
                            try { body = await response.Content.ReadAsStringAsync(); } catch { }
                            var retryAfter = response.Headers.RetryAfter?.Delta ?? TimeSpan.FromSeconds(30);
                            response.Dispose();

                            if (body.Contains("QUOTA_EXCEEDED"))
                            {
                                // Don't retry: stop asking Spotify until ModernFlyouts is restarted
                                quotaExceeded = true;
                                Status = "Spotify's request limit for your app has been reached. Like and Up next are paused until ModernFlyouts restarts.";
                                return null;
                            }

                            if (retryAfter <= TimeSpan.FromSeconds(5) && rateLimitRetries < 2)
                            {
                                rateLimitRetries++;
                                await Task.Delay(retryAfter);
                                continue;
                            }

                            pausedUntil = DateTime.UtcNow + retryAfter;
                            return null;

                        default:
                            if ((int)response.StatusCode >= 500)
                            {
                                Status = "Spotify is having problems right now. Like and Up next will try again later.";
                            }
                            return response;
                    }
                }
            }
            catch
            {
                // Offline or timed out: just skip this time
            }

            return null;
        }

        private async Task<string> GetAccessTokenAsync()
        {
            if (!IsConnected) return null;
            if (accessToken != null && DateTime.UtcNow < accessTokenExpiry) return accessToken;

            await tokenLock.WaitAsync();
            try
            {
                if (accessToken != null && DateTime.UtcNow < accessTokenExpiry) return accessToken;
                if (!IsConnected) return null;

                bool ok = await PostTokenAsync(new Dictionary<string, string>
                {
                    ["grant_type"] = "refresh_token",
                    ["refresh_token"] = refreshToken,
                    ["client_id"] = clientId
                });
                return ok ? accessToken : null;
            }
            catch
            {
                return null;
            }
            finally
            {
                tokenLock.Release();
            }
        }

        private async Task<bool> PostTokenAsync(Dictionary<string, string> form)
        {
            using var response = await http.PostAsync("https://accounts.spotify.com/api/token", new FormUrlEncodedContent(form));
            string json = await response.Content.ReadAsStringAsync();

            if (!response.IsSuccessStatusCode)
            {
                if (form.TryGetValue("grant_type", out var grant) && grant == "refresh_token" && json.Contains("invalid_grant"))
                {
                    // Access was removed in Spotify: sign out so the user can reconnect.
                    ForgetTokens();
                    Status = "Spotify sign-in expired. Click Connect again.";
                }
                return false;
            }

            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            accessToken = GetString(root, "access_token");
            int expires = root.TryGetProperty("expires_in", out var e) && e.ValueKind == JsonValueKind.Number ? e.GetInt32() : 3600;
            accessTokenExpiry = DateTime.UtcNow.AddSeconds(Math.Max(60, expires - 60));

            string newRefresh = GetString(root, "refresh_token");
            if (!string.IsNullOrEmpty(newRefresh))
            {
                refreshToken = newRefresh;
                AppDataHelper.SetValue(Protect(refreshToken), "Extras_SpotifyToken");
            }

            return !string.IsNullOrEmpty(accessToken);
        }

        private static async Task<string> ReadRequestLineAsync(System.IO.Stream stream)
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(5));
            var buffer = new byte[8192];
            var sb = new StringBuilder();
            try
            {
                while (sb.Length < 8192)
                {
                    int read = await stream.ReadAsync(buffer.AsMemory(0, buffer.Length), cts.Token);
                    if (read <= 0) break;
                    sb.Append(Encoding.ASCII.GetString(buffer, 0, read));
                    int end = sb.ToString().IndexOf("\r\n", StringComparison.Ordinal);
                    if (end >= 0) return sb.ToString(0, end);
                }
            }
            catch { }
            return null;
        }

        private static Dictionary<string, string> ParseQuery(string requestLine)
        {
            var result = new Dictionary<string, string>();
            int q = requestLine.IndexOf('?');
            if (q < 0) return result;
            int end = requestLine.IndexOf(' ', q);
            string query = end > q ? requestLine.Substring(q + 1, end - q - 1) : requestLine.Substring(q + 1);

            foreach (var part in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                int eq = part.IndexOf('=');
                string key = Uri.UnescapeDataString(eq >= 0 ? part.Substring(0, eq) : part);
                string value = eq >= 0 ? Uri.UnescapeDataString(part.Substring(eq + 1).Replace('+', ' ')) : string.Empty;
                result[key] = value;
            }
            return result;
        }

        private static async Task WriteResponseAsync(System.IO.Stream stream, string message, string statusLine = "200 OK")
        {
            try
            {
                string html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>ModernFlyouts</title></head>"
                    + "<body style=\"font-family:Segoe UI,sans-serif;background:#202020;color:#fff;display:flex;align-items:center;justify-content:center;height:100vh;margin:0\">"
                    + "<p style=\"font-size:18px\">" + WebUtility.HtmlEncode(message) + "</p></body></html>";
                byte[] body = Encoding.UTF8.GetBytes(html);
                string header = "HTTP/1.1 " + statusLine + "\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " + body.Length + "\r\nConnection: close\r\n\r\n";
                byte[] head = Encoding.ASCII.GetBytes(header);
                await stream.WriteAsync(head.AsMemory(0, head.Length));
                await stream.WriteAsync(body.AsMemory(0, body.Length));
                await stream.FlushAsync();
            }
            catch { }
        }

        private static string GetString(JsonElement element, string name) =>
            element.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

        private static string RandomString(int length) => Base64Url(RandomNumberGenerator.GetBytes(length)).Substring(0, length);

        private static string Base64Url(byte[] bytes) => Convert.ToBase64String(bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_');

        private static string Protect(string text)
        {
            try
            {
                return Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(text), null, DataProtectionScope.CurrentUser));
            }
            catch
            {
                return string.Empty;
            }
        }

        private static string Unprotect(string stored)
        {
            if (string.IsNullOrEmpty(stored)) return null;
            try
            {
                return Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(stored), null, DataProtectionScope.CurrentUser));
            }
            catch
            {
                return null;
            }
        }

        #endregion
    }
}
