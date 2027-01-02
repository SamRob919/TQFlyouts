using System.Runtime.InteropServices;
using Windows.Media.Control;
using Windows.Storage.Streams;

namespace TQWidgets;

public class Song
{
    public string Title = "", Artist = "", App = "", AppId = "";
    public bool Playing, CanNext, CanPrev, FromFlyouts;
    public byte[] Art;   // the album art as it came
    public string Key => AppId + "|" + Title + "|" + Artist;
}

// What's playing, through Windows' own media controls (the same ones TQ Flyouts uses).
public class Media
{
    GlobalSystemMediaTransportControlsSessionManager manager;
    public Song Current { get; private set; }
    public byte[] ArtPng { get; private set; }   // the art, squared and shrunk for the card
    string artFor;
    public Action Changed;
    System.Threading.Timer timer;

    public void Start()
    {
        timer = new System.Threading.Timer(async _ => await Look(), null, 0, 2000);
    }

    async Task Look()
    {
        try
        {
            manager ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            var s = manager.GetCurrentSession();
            if (s == null) { foreach (var x in manager.GetSessions()) { s = x; break; } }
            if (s == null) { Set(FromFlyouts()); return; }
            var song = new Song { AppId = s.SourceAppUserModelId ?? "" };
            song.App = AppName(song.AppId);
            var info = s.GetPlaybackInfo();
            song.Playing = info?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            song.CanNext = info?.Controls?.IsNextEnabled ?? false;
            song.CanPrev = info?.Controls?.IsPreviousEnabled ?? false;
            var p = await s.TryGetMediaPropertiesAsync();
            song.Title = p?.Title ?? "";
            song.Artist = string.IsNullOrEmpty(p?.Artist) ? p?.AlbumArtist ?? "" : p.Artist;
            if (song.Title == "" && !song.Playing) { Set(FromFlyouts()); return; }
            if (!song.Playing) { var f = FromFlyouts(); if (f != null && f.Playing) { Set(f); return; } }
            if (song.Key != artFor)
            {
                artFor = song.Key;
                ArtPng = null;
                try
                {
                    if (p?.Thumbnail != null)
                    {
                        using IRandomAccessStreamWithContentType st = await p.Thumbnail.OpenReadAsync();
                        using var ms = new MemoryStream();
                        await st.AsStreamForRead().CopyToAsync(ms);
                        ArtPng = Cards.SquareArt(ms.ToArray());
                    }
                }
                catch { ArtPng = null; }
            }
            Set(song);
        }
        catch (Exception e) { Program.Note("media: " + e.Message); manager = null; }
    }
    // What TQ Flyouts found (it can ask Spotify directly when Windows doesn't know what's playing).
    static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TQFlyouts");
    string fileArtFor;
    Song FromFlyouts()
    {
        try
        {
            string txt = Path.Combine(Folder, "now-playing.txt");
            if (!File.Exists(txt)) return null;
            var d = new Dictionary<string, string>();
            foreach (var l in File.ReadAllLines(txt)) { int i = l.IndexOf('|'); if (i > 0) d[l[..i]] = l[(i + 1)..]; }
            if (!d.TryGetValue("TITLE", out var title) || title == "") return null;
            if (!d.TryGetValue("TIME", out var t) || !DateTime.TryParse(t, out var when) || (DateTime.Now - when).TotalMinutes > 3) return null;
            var song = new Song
            {
                Title = title, Artist = d.GetValueOrDefault("ARTIST", ""), App = d.GetValueOrDefault("APP", ""), AppId = "TQ Flyouts",
                Playing = d.GetValueOrDefault("PLAYING") == "1", CanNext = true, CanPrev = true, FromFlyouts = true
            };
            if (song.Key != fileArtFor)
            {
                fileArtFor = song.Key; artFor = song.Key;
                string png = Path.Combine(Folder, "now-playing.png");
                ArtPng = d.GetValueOrDefault("ART") == "1" && File.Exists(png) ? Cards.SquareArt(File.ReadAllBytes(png)) : null;
            }
            return song;
        }
        catch (Exception e) { Program.Note("reading TQ Flyouts: " + e.Message); return null; }
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int RegisterWindowMessage(string s);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, int m, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr result);
    // Pass a button press to TQ Flyouts: 4 play/pause, 5 next, 6 back.
    static bool AskFlyouts(int what)
    {
        IntPtr h = FindWindowEx(new IntPtr(-3), IntPtr.Zero, null, "TQ Flyouts link");
        if (h == IntPtr.Zero) return false;
        return SendMessageTimeout(h, RegisterWindowMessage("TQFlyouts.Link"), new IntPtr(what), IntPtr.Zero, 2, 1000, out var r) != IntPtr.Zero && r.ToInt32() == 1;
    }

    void Set(Song s)
    {
        var old = Current;
        Current = s;
        bool differ = (old == null) != (s == null) || (old != null && (old.Key != s.Key || old.Playing != s.Playing));
        if (differ) Changed?.Invoke();
    }

    public async Task Do(string verb)
    {
        try
        {
            if (Current != null && Current.FromFlyouts)
            {
                bool ok = AskFlyouts(verb == "playpause" ? 4 : verb == "next" ? 5 : 6);
                if (!ok) Program.Note("TQ Flyouts didn't answer the button");
                await Task.Delay(1500);   // TQ Flyouts asks Spotify, then saves what's playing
                await Look();
                return;
            }
            manager ??= await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            var s = manager.GetCurrentSession();
            if (s == null) return;
            if (verb == "playpause") await s.TryTogglePlayPauseAsync();
            else if (verb == "next") await s.TrySkipNextAsync();
            else if (verb == "prev") await s.TrySkipPreviousAsync();
            await Task.Delay(400);
            await Look();
        }
        catch (Exception e) { Program.Note("button failed: " + e.Message); }
    }

    public static string AppName(string id)
    {
        string low = (id ?? "").ToLowerInvariant();
        if (low.Contains("spotify")) return "Spotify";
        if (low.Contains("zunemusic") || low.Contains("mediaplayer")) return "Media Player";
        if (low.Contains("msedge")) return "Microsoft Edge";
        if (low.Contains("chrome")) return "Google Chrome";
        if (low.Contains("firefox") || low == "308046b0af4a39cb") return "Firefox";
        if (low.Contains("vlc")) return "VLC";
        string s = id ?? "";
        int bang = s.IndexOf('!'); if (bang > 0) s = s[(bang + 1)..];
        if (s.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) s = s[..^4];
        int dot = s.LastIndexOf('.'); if (dot >= 0 && dot < s.Length - 1) s = s[(dot + 1)..];
        return s.Length > 0 ? char.ToUpperInvariant(s[0]) + s[1..] : "";
    }
}
