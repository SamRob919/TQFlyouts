using Windows.Media.Control;
using Windows.Storage.Streams;

namespace TQWidgets;

public class Song
{
    public string Title = "", Artist = "", App = "", AppId = "";
    public bool Playing, CanNext, CanPrev;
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
            if (s == null) { Set(null); return; }
            var song = new Song { AppId = s.SourceAppUserModelId ?? "" };
            song.App = AppName(song.AppId);
            var info = s.GetPlaybackInfo();
            song.Playing = info?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
            song.CanNext = info?.Controls?.IsNextEnabled ?? false;
            song.CanPrev = info?.Controls?.IsPreviousEnabled ?? false;
            var p = await s.TryGetMediaPropertiesAsync();
            song.Title = p?.Title ?? "";
            song.Artist = string.IsNullOrEmpty(p?.Artist) ? p?.AlbumArtist ?? "" : p.Artist;
            if (song.Title == "" && !song.Playing) { Set(null); return; }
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
