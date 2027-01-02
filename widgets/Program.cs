// TQ Widgets: runs only when Windows' Widgets board asks for it, and supplies the TQ Now playing widget.
using System.Runtime.InteropServices;
using Microsoft.Windows.Widgets.Providers;
using WinRT;

namespace TQWidgets;

// How Windows creates our widget provider (a standard COM class factory).
[ComImport, ComVisible(false), InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("00000001-0000-0000-C000-000000000046")]
internal interface IClassFactory
{
    [PreserveSig] int CreateInstance(IntPtr outer, ref Guid riid, out IntPtr ppv);
    [PreserveSig] int LockServer(bool fLock);
}

internal class ProviderFactory : IClassFactory
{
    const int NoAggregation = unchecked((int)0x80040110), NoInterface = unchecked((int)0x80004002);
    static readonly Guid IUnknown = new("00000000-0000-0000-C000-000000000046");
    public int CreateInstance(IntPtr outer, ref Guid riid, out IntPtr ppv)
    {
        ppv = IntPtr.Zero;
        if (outer != IntPtr.Zero) return NoAggregation;
        if (riid == typeof(Provider).GUID || riid == IUnknown || riid == typeof(IWidgetProvider).GUID)
        {
            ppv = MarshalInspectable<IWidgetProvider>.FromManaged(Provider.Instance);
            return 0;
        }
        return NoInterface;
    }
    public int LockServer(bool fLock) => 0;
}

public static class Program
{
    [DllImport("ole32.dll")]
    static extern int CoRegisterClassObject([MarshalAs(UnmanagedType.LPStruct)] Guid clsid, [MarshalAs(UnmanagedType.IUnknown)] object unk, uint context, uint flags, out uint cookie);
    [DllImport("ole32.dll")]
    static extern int CoRevokeClassObject(uint cookie);

    public static readonly ManualResetEvent Done = new(false);
    public static string Log => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TQWidgets-log.txt");
    public static void Note(string s)
    {
        try
        {
            if (File.Exists(Log) && new FileInfo(Log).Length > 200_000) File.Delete(Log);
            File.AppendAllText(Log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + s + Environment.NewLine);
        }
        catch { }
    }

    [MTAThread]
    public static void Main(string[] args)
    {
        ComWrappersSupport.InitializeComWrappers();
        AppDomain.CurrentDomain.UnhandledException += (s, e) => Note("CRASH " + e.ExceptionObject);
        if (args.Length > 0 && args[0] == "-card")
        {
            // For checking the look without Windows: writes the card's JSON next to the program.
            var song = new Song { Title = "Golden Hour", Artist = "The Leicester Lights", App = "Spotify", Playing = true };
            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "small.json"), Cards.Small());
            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "medium.json"), Cards.Medium());
            File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "data.json"), Cards.Data(song, null));
            return;
        }
        if (args.Length == 0 || args[0] != "-RegisterProcessAsComServer") return;
        Note("started by Windows");
        int hr = CoRegisterClassObject(typeof(Provider).GUID, new ProviderFactory(), 0x4, 0x1, out uint cookie);   // local server, many uses
        if (hr != 0) { Note("couldn't register: 0x" + hr.ToString("X8")); return; }
        Done.WaitOne();
        CoRevokeClassObject(cookie);
        Note("stopped");
    }
}
