using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Text.Json;

namespace TQWidgets;

// The widget's look (Adaptive Cards, which is how Windows draws widgets) and the data that fills it in.
public static class Cards
{
    // Small: the size the lock screen uses. Album art, song and artist, and play/pause.
    public static string Small() => """
    {
      "type": "AdaptiveCard",
      "$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
      "version": "1.5",
      "backgroundImage": { "url": "${bg}", "fillMode": "cover" },
      "body": [
        {
          "type": "ColumnSet",
          "columns": [
            { "type": "Column", "width": "auto", "items": [ { "type": "Image", "url": "${art}", "width": "44px", "height": "44px" } ] },
            { "type": "Column", "width": "stretch", "verticalContentAlignment": "Center", "items": [
              { "type": "TextBlock", "text": "${title}", "weight": "Bolder", "size": "Small", "maxLines": 1, "wrap": false },
              { "type": "TextBlock", "text": "${artist}", "isSubtle": true, "size": "Small", "spacing": "None", "maxLines": 1, "wrap": false }
            ] }
          ]
        },
        { "type": "ActionSet", "spacing": "Small", "$when": "${hasSong}", "actions": [
          { "type": "Action.Execute", "title": "${playLabel}", "verb": "playpause" }
        ] }
      ]
    }
    """;

    // Medium: bigger art, the app it's playing in, and back / play-pause / next.
    public static string Medium() => """
    {
      "type": "AdaptiveCard",
      "$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
      "version": "1.5",
      "backgroundImage": { "url": "${bg}", "fillMode": "cover" },
      "body": [
        { "type": "TextBlock", "text": "NOW PLAYING", "size": "Small", "weight": "Bolder", "color": "Accent", "spacing": "None" },
        {
          "type": "ColumnSet",
          "spacing": "Small",
          "columns": [
            { "type": "Column", "width": "auto", "items": [ { "type": "Image", "url": "${art}", "width": "84px", "height": "84px" } ] },
            { "type": "Column", "width": "stretch", "verticalContentAlignment": "Center", "items": [
              { "type": "TextBlock", "text": "${title}", "weight": "Bolder", "size": "Medium", "maxLines": 2, "wrap": true },
              { "type": "TextBlock", "text": "${artist}", "isSubtle": true, "spacing": "None", "maxLines": 1, "wrap": false },
              { "type": "TextBlock", "text": "${app}", "isSubtle": true, "size": "Small", "spacing": "Small", "maxLines": 1 }
            ] }
          ]
        },
        { "type": "ActionSet", "spacing": "Medium", "$when": "${hasSong}", "actions": [
          { "type": "Action.Execute", "title": "\u23EE", "verb": "prev" },
          { "type": "Action.Execute", "title": "${playLabel}", "verb": "playpause" },
          { "type": "Action.Execute", "title": "\u23ED", "verb": "next" }
        ] }
      ]
    }
    """;

    public static string Data(Song s, byte[] artPng)
    {
        bool has = s != null;
        var d = new Dictionary<string, object>
        {
            ["hasSong"] = has,
            ["title"] = has ? (s.Title == "" ? "Playing" : s.Title) : "Nothing playing",
            ["artist"] = has ? s.Artist : "TQ Marketing",
            ["app"] = has ? s.App : "",
            ["playLabel"] = has && s.Playing ? "\u23F8 Pause" : "\u25B6 Play",
            ["art"] = "data:image/png;base64," + Convert.ToBase64String(artPng ?? Logo()),
            ["bg"] = "data:image/png;base64," + Convert.ToBase64String(Backdrop(artPng)),
        };
        return JsonSerializer.Serialize(d);
    }

    public static byte[] SquareArt(byte[] raw)
    {
        using var ms = new MemoryStream(raw);
        using var img = Image.FromStream(ms);
        int n = Math.Min(img.Width, img.Height), size = 168;
        using var b = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(b))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using var clip = Round(0, 0, size, size, 18);
            g.SetClip(clip);
            g.DrawImage(img, new Rectangle(0, 0, size, size), new Rectangle((img.Width - n) / 2, (img.Height - n) / 2, n, n), GraphicsUnit.Pixel);
        }
        return Png(b);
    }

    // Behind the card: the album art blurred and darkened (or the TQ green glow when nothing's playing).
    static byte[] Backdrop(byte[] artPng)
    {
        using var b = new Bitmap(320, 200, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(b))
        {
            g.Clear(Color.FromArgb(0x0A, 0x0E, 0x0F));
            if (artPng != null)
            {
                using var ms = new MemoryStream(artPng);
                using var art = Image.FromStream(ms);
                using var tiny = new Bitmap(6, 6);
                using (var tg = Graphics.FromImage(tiny)) { tg.InterpolationMode = InterpolationMode.HighQualityBilinear; tg.DrawImage(art, 0, 0, 6, 6); }
                using var ia = new ImageAttributes();
                ia.SetWrapMode(WrapMode.TileFlipXY);
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                g.DrawImage(tiny, new Rectangle(-80, -50, 480, 300), 0.5f, 0.5f, 5f, 5f, GraphicsUnit.Pixel, ia);
                using var dark = new LinearGradientBrush(new Rectangle(0, 0, 320, 200), Color.FromArgb(150, 8, 12, 13), Color.FromArgb(215, 8, 12, 13), 90f);
                g.FillRectangle(dark, 0, 0, 320, 200);
            }
            else
            {
                using var glow = new GraphicsPath();
                glow.AddEllipse(120, -60, 320, 260);
                using var pb = new PathGradientBrush(glow) { CenterColor = Color.FromArgb(0x0F, 0x5F, 0x59), SurroundColors = new[] { Color.FromArgb(0x0A, 0x0E, 0x0F) } };
                g.FillPath(pb, glow);
            }
        }
        return Png(b);
    }

    static byte[] logo;
    static byte[] Logo()
    {
        if (logo != null) return logo;
        try { logo = File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "Assets", "Square150x150Logo.png")); }
        catch { using var b = new Bitmap(8, 8); logo = Png(b); }
        return logo;
    }
    static byte[] Png(Bitmap b) { using var m = new MemoryStream(); b.Save(m, ImageFormat.Png); return m.ToArray(); }
    static GraphicsPath Round(float x, float y, float w, float h, float r)
    {
        var p = new GraphicsPath(); float d = r * 2;
        p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90); p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90); p.CloseFigure();
        return p;
    }
}
