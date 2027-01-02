using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Text.Json;

namespace TQWidgets;

// The widget's look (Adaptive Cards, which is how Windows draws widgets) and the data that fills it in.
public static class Cards
{
    // Small: the size the lock screen uses. Album art, song and artist, and whether it's playing
    // (Windows doesn't pass on button presses from the lock screen, so it has no buttons).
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
        { "type": "TextBlock", "text": "${state}", "size": "Small", "color": "Accent", "spacing": "Small", "$when": "${hasSong}" }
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
            ["state"] = has && s.Playing ? "\u25B6 Playing" + (s.App != "" ? " on " + s.App : "") : "\u23F8 Paused",
            ["art"] = "data:image/jpeg;base64," + Convert.ToBase64String(artPng ?? Logo()),
            ["bg"] = "data:image/jpeg;base64," + Convert.ToBase64String(Backdrop(artPng)),
        };
        return JsonSerializer.Serialize(d);
    }

    public static byte[] SquareArt(byte[] raw)
    {
        using var ms = new MemoryStream(raw);
        using var img = Image.FromStream(ms);
        int n = Math.Min(img.Width, img.Height), size = 96;
        using var b = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(b))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.DrawImage(img, new Rectangle(0, 0, size, size), new Rectangle((img.Width - n) / 2, (img.Height - n) / 2, n, n), GraphicsUnit.Pixel);
        }
        return Jpeg(b, 80);
    }

    // Behind the card: the album art blurred and darkened (or the TQ green glow when nothing's playing).
    static byte[] Backdrop(byte[] artPng)
    {
        using var b = new Bitmap(32, 20, PixelFormat.Format24bppRgb);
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
                g.DrawImage(tiny, new Rectangle(-8, -5, 48, 30), 0.5f, 0.5f, 5f, 5f, GraphicsUnit.Pixel, ia);
                using var dark = new LinearGradientBrush(new Rectangle(0, 0, 32, 20), Color.FromArgb(150, 8, 12, 13), Color.FromArgb(215, 8, 12, 13), 90f);
                g.FillRectangle(dark, 0, 0, 32, 20);
            }
            else
            {
                using var glow = new GraphicsPath();
                glow.AddEllipse(12, -6, 32, 26);
                using var pb = new PathGradientBrush(glow) { CenterColor = Color.FromArgb(0x0F, 0x5F, 0x59), SurroundColors = new[] { Color.FromArgb(0x0A, 0x0E, 0x0F) } };
                g.FillPath(pb, glow);
            }
        }
        return Jpeg(b, 85);
    }

    static byte[] logo;
    static byte[] Logo()
    {
        if (logo != null) return logo;
        try { using var img = Image.FromFile(Path.Combine(AppContext.BaseDirectory, "Assets", "Square150x150Logo.png")); using var b = new Bitmap(96, 96, PixelFormat.Format24bppRgb); using (var g = Graphics.FromImage(b)) { g.Clear(Color.FromArgb(6, 9, 8)); g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(img, 0, 0, 96, 96); } logo = Jpeg(b, 85); }
        catch { using var b = new Bitmap(8, 8); logo = Jpeg(b, 80); }
        return logo;
    }
    static byte[] Jpeg(Bitmap b, long quality)
    {
        var codec = ImageCodecInfo.GetImageEncoders().First(c => c.MimeType == "image/jpeg");
        using var p = new EncoderParameters(1);
        p.Param[0] = new EncoderParameter(Encoder.Quality, quality);
        using var m = new MemoryStream();
        // JPEG has no see-through parts, so flatten onto the dark background first
        using var flat = new Bitmap(b.Width, b.Height, PixelFormat.Format24bppRgb);
        using (var g = Graphics.FromImage(flat)) { g.Clear(Color.FromArgb(10, 14, 15)); g.DrawImage(b, 0, 0, b.Width, b.Height); }
        flat.Save(m, codec, p);
        return m.ToArray();
    }
    static byte[] Png(Bitmap b) { using var m = new MemoryStream(); b.Save(m, ImageFormat.Png); return m.ToArray(); }
    static GraphicsPath Round(float x, float y, float w, float h, float r)
    {
        var p = new GraphicsPath(); float d = r * 2;
        p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90); p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90); p.CloseFigure();
        return p;
    }
}
