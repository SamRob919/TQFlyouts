using CommunityToolkit.Mvvm.ComponentModel;
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Looks for a newer version on GitHub, downloads it, checks it and swaps it in.
    /// GitHub Actions builds the files (see .github/workflows/build.yml).
    /// </summary>
    public class UpdateService : ObservableObject
    {
        private const string BaseUrl = "https://github.com/samrob919/modernflyouts/releases/latest/download/";
        private const string AppKey = "flyouts";

        public static UpdateService Instance { get; } = new();

        /// <summary>Raised once for each new version found by the automatic check.</summary>
        public event EventHandler UpdateFound;

        private readonly HttpClient client = new() { Timeout = TimeSpan.FromMinutes(20) };
        private DispatcherTimer timer;
        private string newVersion, fileName, hash, announced;

        private bool isAvailable;
        public bool IsAvailable
        {
            get => isAvailable;
            private set { if (SetProperty(ref isAvailable, value)) OnPropertyChanged(nameof(ButtonText)); }
        }

        private bool isIdle = true;
        public bool IsIdle
        {
            get => isIdle;
            private set => SetProperty(ref isIdle, value);
        }

        private string status = "You're on version " + Program.AppVersion + ".";
        public string Status
        {
            get => status;
            private set => SetProperty(ref status, value);
        }

        public string ButtonText => IsAvailable ? "Update now" : "Check for updates";

        private static string ExePath => Environment.ProcessPath;

        public void Initialize()
        {
            client.DefaultRequestHeaders.UserAgent.ParseAdd("TQ-Flyouts/" + Program.AppVersion);
            try { File.Delete(ExePath + ".old"); } catch { }
            try { File.Delete(ExePath + ".new"); } catch { }

            timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(20) };
            timer.Tick += async (_, _) =>
            {
                timer.Interval = TimeSpan.FromHours(6);
                if (IsIdle && !IsAvailable) await CheckAsync(true);
            };
            timer.Start();
        }

        /// <summary>What the button does: installs an update if there is one, otherwise looks for one.</summary>
        public Task RunAsync() => IsAvailable ? InstallAsync() : CheckAsync(false);

        private async Task CheckAsync(bool quiet)
        {
            if (!IsIdle) return;
            IsIdle = false;
            if (!quiet) Status = "Checking...";
            try
            {
                string text = await client.GetStringAsync(BaseUrl + "versions.txt");
                // One line per app: name|version|file|sha256
                var parts = text.Split('\n').Select(l => l.Trim().Split('|')).FirstOrDefault(p => p.Length == 4 && p[0] == AppKey);
                if (parts == null) throw new InvalidDataException();

                if (Version.Parse(parts[1]) > Version.Parse(Program.AppVersion))
                {
                    (newVersion, fileName, hash) = (parts[1], parts[2], parts[3]);
                    Status = "Version " + newVersion + " is ready to install.";
                    IsAvailable = true;
                    if (quiet && announced != newVersion)
                    {
                        announced = newVersion;
                        UpdateFound?.Invoke(this, EventArgs.Empty);
                    }
                }
                else
                {
                    Status = "You're up to date (version " + Program.AppVersion + ").";
                }
            }
            catch
            {
                if (!quiet) Status = "Couldn't check for updates. Check your internet connection and try again.";
            }
            finally { IsIdle = true; }
        }

        private async Task InstallAsync()
        {
            if (!IsIdle) return;
            IsIdle = false;
            string fresh = ExePath + ".new", old = ExePath + ".old";
            try
            {
                await DownloadAsync(BaseUrl + fileName, fresh);

                Status = "Checking the download...";
                string actual = await Task.Run(() =>
                {
                    using var file = File.OpenRead(fresh);
                    return Convert.ToHexString(SHA256.HashData(file));
                });
                if (!actual.Equals(hash, StringComparison.OrdinalIgnoreCase))
                {
                    File.Delete(fresh);
                    Status = "The download didn't arrive properly, so nothing was changed. Please try again.";
                    IsIdle = true;
                    return;
                }

                // Windows lets a running program be renamed, though not overwritten.
                File.Move(ExePath, old, true);
                try { File.Move(fresh, ExePath); }
                catch { File.Move(old, ExePath); throw; }

                Status = "Restarting...";
                Process.Start(new ProcessStartInfo("cmd.exe", $"/c ping -n 4 127.0.0.1 >nul & start \"\" \"{ExePath}\" /settings")
                {
                    CreateNoWindow = true,
                    UseShellExecute = false
                });
                FlyoutHandler.SafelyExitApplication();
            }
            catch
            {
                Status = "The update couldn't be installed, so nothing was changed. Please try again.";
                IsIdle = true;
            }
        }

        private async Task DownloadAsync(string url, string path)
        {
            using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
            response.EnsureSuccessStatusCode();
            long total = response.Content.Headers.ContentLength ?? 0, done = 0;
            int shown = -1;
            using var from = await response.Content.ReadAsStreamAsync();
            using var to = File.Create(path);
            var buffer = new byte[128 * 1024];
            int n;
            while ((n = await from.ReadAsync(buffer)) > 0)
            {
                await to.WriteAsync(buffer.AsMemory(0, n));
                done += n;
                int percent = total > 0 ? (int)(done * 100 / total) : 0;
                if (percent != shown) Status = "Downloading version " + newVersion + "... " + (shown = percent) + "%";
            }
        }
    }
}
