using System.Runtime.InteropServices;
using Microsoft.Windows.Widgets;
using Microsoft.Windows.Widgets.Providers;

namespace TQWidgets;

// Keeps track of the TQ widgets that are placed, and sends each one its card whenever the music changes.
[ComVisible(true)]
[ComDefaultInterface(typeof(IWidgetProvider))]
[Guid("6e07df38-8ffa-4f37-ac14-e686656d1c1a")]
public sealed class Provider : IWidgetProvider
{
    public static readonly Provider Instance = new();
    class Placed { public string Id, Kind; public WidgetSize Size; public bool Active; }
    readonly Dictionary<string, Placed> widgets = new();
    readonly object gate = new();
    readonly Media media = new();
    string lastKey;
    System.Threading.Timer idle;

    Provider()
    {
        try
        {
            foreach (WidgetInfo info in WidgetManager.GetDefault().GetWidgetInfos() ?? Array.Empty<WidgetInfo>())
            {
                var c = info.WidgetContext;
                widgets[c.Id] = new Placed { Id = c.Id, Kind = c.DefinitionId, Size = c.Size, Active = c.IsActive };
            }
        }
        catch (Exception e) { Program.Note("couldn't list widgets: " + e.Message); }
        media.Changed = () => SendAll(false);
        media.Start();
        SendAll(true);
    }

    public void CreateWidget(WidgetContext c)
    {
        lock (gate) widgets[c.Id] = new Placed { Id = c.Id, Kind = c.DefinitionId, Size = c.Size, Active = true };
        Program.Note("widget added: " + c.DefinitionId + " " + c.Size);
        Send(c.Id);
        KeepAlive();
    }
    public void DeleteWidget(string id, string state)
    {
        lock (gate) widgets.Remove(id);
        Program.Note("widget removed");
        KeepAlive();
    }
    public void OnActionInvoked(WidgetActionInvokedArgs a)
    {
        string verb = a.Verb;
        Program.Note("button: " + verb);
        _ = media.Do(verb).ContinueWith(_ => SendAll(true));
    }
    public void OnWidgetContextChanged(WidgetContextChangedArgs a)
    {
        var c = a.WidgetContext;
        lock (gate) if (widgets.TryGetValue(c.Id, out var p)) p.Size = c.Size;
        Send(c.Id);
    }
    public void Activate(WidgetContext c)
    {
        lock (gate) { if (widgets.TryGetValue(c.Id, out var p)) p.Active = true; else widgets[c.Id] = new Placed { Id = c.Id, Kind = c.DefinitionId, Size = c.Size, Active = true }; }
        Send(c.Id);
    }
    public void Deactivate(string id)
    {
        lock (gate) if (widgets.TryGetValue(id, out var p)) p.Active = false;
    }

    // When no TQ widgets are left, close after a minute.
    void KeepAlive()
    {
        int n; lock (gate) n = widgets.Count;
        idle?.Dispose();
        if (n == 0) idle = new System.Threading.Timer(_ => { int m; lock (gate) m = widgets.Count; if (m == 0) Program.Done.Set(); }, null, 60_000, Timeout.Infinite);
    }

    void SendAll(bool force)
    {
        var s = media.Current;
        string key = s == null ? "" : s.Key + "|" + s.Playing + "|" + (s.Art != null);
        if (!force && key == lastKey) return;
        lastKey = key;
        List<string> ids; lock (gate) ids = widgets.Keys.ToList();
        foreach (var id in ids) Send(id);
    }
    void Send(string id)
    {
        Placed p;
        lock (gate) if (!widgets.TryGetValue(id, out p)) return;
        try
        {
            var o = new WidgetUpdateRequestOptions(id)
            {
                Template = p.Size == WidgetSize.Small ? Cards.Small() : Cards.Medium(),
                Data = Cards.Data(media.Current, media.ArtPng),
                CustomState = ""
            };
            WidgetManager.GetDefault().UpdateWidget(o);
            Program.Note("sent " + p.Size + " card, " + (o.Template.Length + o.Data.Length) / 1024 + " KB" + (media.Current != null ? ": " + media.Current.Title : ": nothing playing"));
        }
        catch (Exception e) { Program.Note("couldn't update: " + e.Message); }
    }
}
