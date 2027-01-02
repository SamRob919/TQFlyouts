/*
@echo off
cls
title TQ Flyouts Setup
set "DIR=%LOCALAPPDATA%\TQFlyouts"
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
set "OPT=/nologo /nowarn:0108,0649 /target:winexe /platform:x64 /optimize+ /r:System.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Core.dll /r:System.Management.dll /r:System.Security.dll /r:System.Web.Extensions.dll"
if not exist "%CSC%" goto nocsc
if not exist "%DIR%" mkdir "%DIR%"
echo.
echo   Installing TQ Flyouts...
taskkill /im TQFlyouts.exe /f >nul 2>&1
ping -n 2 127.0.0.1 >nul
copy /y "%~f0" "%DIR%\TQFlyouts.cs" >nul
"%CSC%" %OPT% /out:"%DIR%\TQFlyouts.exe" "%DIR%\TQFlyouts.cs"
if errorlevel 1 goto failed
rem The program draws its own icon, then is built once more with that icon inside it.
start "" /wait "%DIR%\TQFlyouts.exe" /icon
if not exist "%DIR%\TQFlyouts.ico" goto run
"%CSC%" %OPT% /win32icon:"%DIR%\TQFlyouts.ico" /out:"%DIR%\TQFlyouts2.exe" "%DIR%\TQFlyouts.cs" >nul 2>&1
if errorlevel 1 goto run
move /y "%DIR%\TQFlyouts2.exe" "%DIR%\TQFlyouts.exe" >nul
:run
start "" "%DIR%\TQFlyouts.exe" /setup
exit /b 0
:nocsc
echo  Could not find the .NET compiler that normally comes with Windows.
pause
exit /b 1
:failed
echo.
echo  Setup failed. Send Claude a photo of this window.
pause
exit /b 1
*/
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Management;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("TQ Flyouts")]
[assembly: AssemblyProduct("TQ Flyouts")]
[assembly: AssemblyCompany("TQ Marketing")]
[assembly: AssemblyCopyright("(c) 2027 TQ Marketing")]
[assembly: AssemblyDescription("Volume, music, brightness and battery pop-ups")]
[assembly: AssemblyVersion("2.3.0.0")]

static class Native
{
    public delegate IntPtr HookProc(int code, IntPtr w, IntPtr l);
    public delegate void WinEventProc(IntPtr hook, uint type, IntPtr hwnd, int obj, int child, uint thread, uint time);

    [DllImport("user32.dll", SetLastError = true)]
    public static extern IntPtr SetWindowsHookEx(int id, HookProc proc, IntPtr mod, uint thread);
    [DllImport("user32.dll")]
    public static extern bool UnhookWindowsHookEx(IntPtr h);
    [DllImport("user32.dll")]
    public static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr GetModuleHandle(string name);
    [DllImport("user32.dll")]
    public static extern IntPtr SetWinEventHook(uint min, uint max, IntPtr mod, WinEventProc proc, uint pid, uint thread, uint flags);
    [DllImport("user32.dll")]
    public static extern bool UnhookWinEvent(IntPtr h);
    [DllImport("user32.dll")]
    public static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint vk);
    [DllImport("user32.dll")]
    public static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")]
    public static extern short GetKeyState(int vk);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int RegisterWindowMessage(string s);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr h, StringBuilder s, int max);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr w, out int pid);
    [DllImport("user32.dll")]
    public static extern IntPtr GetShellWindow();
    [DllImport("user32.dll")]
    public static extern bool ShowWindowAsync(IntPtr h, int cmd);
    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")]
    static extern bool GetWindowBand(IntPtr h, out uint band);
    public static uint Band(IntPtr h)
    {
        uint b;
        try { return GetWindowBand(h, out b) ? b : 0; } catch (Exception) { return 0; }
    }
    [DllImport("user32.dll")]
    public static extern bool SetWindowDisplayAffinity(IntPtr h, uint affinity);
    [DllImport("shell32.dll")]
    static extern int SHQueryUserNotificationState(out int state);
    // Something full-screen (a game, a video, a presentation) is in front.
    public static bool FullScreen()
    {
        int s;
        try { return SHQueryUserNotificationState(out s) == 0 && (s == 2 || s == 3 || s == 4); } catch (Exception) { return false; }
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct POWER { public byte AC, Flag, Percent, Saver; public int Life, Full; }
    [DllImport("kernel32.dll")]
    public static extern bool GetSystemPowerStatus(out POWER p);
    [DllImport("user32.dll")]
    public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("gdi32.dll")]
    static extern IntPtr AddFontMemResourceEx(IntPtr data, int size, IntPtr reserved, out int count);
    public static void AddFont(IntPtr data, int size)
    {
        int n;
        AddFontMemResourceEx(data, size, IntPtr.Zero, out n);
    }
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")]
    public static extern bool AllowSetForegroundWindow(int pid);   // lets the copy already running come to the front
    [DllImport("user32.dll")]
    public static extern bool DestroyIcon(IntPtr h);
    [DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
    static extern int SetWindowTheme(IntPtr h, string app, string ids);
    public static void Theme(IntPtr h, string name)
    {
        try { SetWindowTheme(h, name, null); } catch (Exception) { }
    }
    public static void Dwm(IntPtr h, int attr, int value)
    {
        try { DwmSetWindowAttribute(h, attr, ref value, 4); } catch (Exception) { }
    }
    // Screen sharing and recordings leave the window out; you still see it.
    public static void HideFromCapture(IntPtr h, bool hide)
    {
        try { SetWindowDisplayAffinity(h, hide ? 0x11u : 0u); } catch (Exception) { }
    }
}

// Windows Core Audio: the speakers' volume, the microphone, each app's volume and which speakers are used.
[StructLayout(LayoutKind.Sequential)]
struct PropKey { public Guid Id; public int Pid; public PropKey(string g, int p) { Id = new Guid(g); Pid = p; } }
[StructLayout(LayoutKind.Sequential)]
struct PropValue { public ushort Type; public ushort A, B, C; public IntPtr Data; public IntPtr More; }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator
{
    [PreserveSig] int EnumAudioEndpoints(int flow, int mask, out IMMDeviceCollection devices);
    [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice device);
    [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
    [PreserveSig] int RegisterEndpointNotificationCallback(IMMNotificationClient client);
    [PreserveSig] int UnregisterEndpointNotificationCallback(IMMNotificationClient client);
}
[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceCollection
{
    [PreserveSig] int GetCount(out uint n);
    [PreserveSig] int Item(uint i, out IMMDevice device);
}
[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice
{
    [PreserveSig] int Activate(ref Guid iid, int context, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    [PreserveSig] int OpenPropertyStore(int access, out IPropertyStore store);
    [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetState(out int state);
}
[ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore
{
    [PreserveSig] int GetCount(out uint n);
    [PreserveSig] int GetAt(uint i, out PropKey key);
    [PreserveSig] int GetValue(ref PropKey key, out PropValue value);
}
[ComImport, Guid("7991EEC9-7E89-4D85-8390-6C703CEC60C0"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMNotificationClient
{
    void OnDeviceStateChanged([MarshalAs(UnmanagedType.LPWStr)] string id, int state);
    void OnDeviceAdded([MarshalAs(UnmanagedType.LPWStr)] string id);
    void OnDeviceRemoved([MarshalAs(UnmanagedType.LPWStr)] string id);
    void OnDefaultDeviceChanged(int flow, int role, [MarshalAs(UnmanagedType.LPWStr)] string id);
    void OnPropertyValueChanged([MarshalAs(UnmanagedType.LPWStr)] string id, PropKey key);
}
[ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume
{
    [PreserveSig] int RegisterControlChangeNotify(IAudioEndpointVolumeCallback c);
    [PreserveSig] int UnregisterControlChangeNotify(IAudioEndpointVolumeCallback c);
    [PreserveSig] int GetChannelCount(out uint n);
    [PreserveSig] int SetMasterVolumeLevel(float v, ref Guid g);
    [PreserveSig] int SetMasterVolumeLevelScalar(float v, ref Guid g);
    [PreserveSig] int GetMasterVolumeLevel(out float v);
    [PreserveSig] int GetMasterVolumeLevelScalar(out float v);
    [PreserveSig] int SetChannelVolumeLevel(uint c, float v, ref Guid g);
    [PreserveSig] int SetChannelVolumeLevelScalar(uint c, float v, ref Guid g);
    [PreserveSig] int GetChannelVolumeLevel(uint c, out float v);
    [PreserveSig] int GetChannelVolumeLevelScalar(uint c, out float v);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid g);
    [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}
[ComImport, Guid("657804FA-D6AD-4496-8A60-352752AF4F89"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolumeCallback
{
    [PreserveSig] int OnNotify(IntPtr data);
}
[ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionManager2
{
    [PreserveSig] int GetAudioSessionControl(IntPtr guid, int flags, out IntPtr control);
    [PreserveSig] int GetSimpleAudioVolume(IntPtr guid, int flags, out IntPtr volume);
    [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator list);
}
[ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionEnumerator
{
    [PreserveSig] int GetCount(out int n);
    [PreserveSig] int GetSession(int i, out IAudioSessionControl2 session);
}
[ComImport, Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioSessionControl2
{
    [PreserveSig] int GetState(out int state);
    [PreserveSig] int GetDisplayName([MarshalAs(UnmanagedType.LPWStr)] out string name);
    [PreserveSig] int SetDisplayName([MarshalAs(UnmanagedType.LPWStr)] string name, ref Guid g);
    [PreserveSig] int GetIconPath([MarshalAs(UnmanagedType.LPWStr)] out string path);
    [PreserveSig] int SetIconPath([MarshalAs(UnmanagedType.LPWStr)] string path, ref Guid g);
    [PreserveSig] int GetGroupingParam(out Guid g);
    [PreserveSig] int SetGroupingParam(ref Guid g, ref Guid c);
    [PreserveSig] int RegisterAudioSessionNotification(IntPtr n);
    [PreserveSig] int UnregisterAudioSessionNotification(IntPtr n);
    [PreserveSig] int GetSessionIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetSessionInstanceIdentifier([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetProcessId(out uint pid);
    [PreserveSig] int IsSystemSoundsSession();
}
[ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISimpleAudioVolume
{
    [PreserveSig] int SetMasterVolume(float v, ref Guid g);
    [PreserveSig] int GetMasterVolume(out float v);
    [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid g);
    [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
}
// Windows' own way of choosing the default speakers (used by the Sound settings page).
[ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPolicyConfig
{
    [PreserveSig] int GetMixFormat([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr f);
    [PreserveSig] int GetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id, int d, IntPtr f);
    [PreserveSig] int ResetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id);
    [PreserveSig] int SetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr a, IntPtr b);
    [PreserveSig] int GetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string id, int d, IntPtr a, IntPtr b);
    [PreserveSig] int SetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr a);
    [PreserveSig] int GetShareMode([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr m);
    [PreserveSig] int SetShareMode([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr m);
    [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr k, IntPtr v);
    [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr k, IntPtr v);
    [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role);
    [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string id, int visible);
}

class SoundDevice { public string Id, Name; public bool Default; }
class AppSound
{
    public string Name, Path;
    public int Pid;
    public float Volume;
    public bool Muted;
    public ISimpleAudioVolume Control;
    public void Set(float v) { Guid g = Guid.Empty; Volume = v; try { Control.SetMasterVolume(Math.Max(0, Math.Min(1, v)), ref g); } catch (Exception) { } }
    public void Mute(bool m) { Guid g = Guid.Empty; Muted = m; try { Control.SetMute(m, ref g); } catch (Exception) { } }
}

// Tells us when the volume or the chosen speakers change. Windows calls these from its own threads.
class SoundWatch : IAudioEndpointVolumeCallback, IMMNotificationClient
{
    public Action<float, bool> Volume;
    public Action Devices;
    public int OnNotify(IntPtr data)
    {
        try
        {
            bool muted = Marshal.ReadInt32(data, 16) != 0;
            float v = BitConverter.ToSingle(BitConverter.GetBytes(Marshal.ReadInt32(data, 20)), 0);
            if (Volume != null) Volume(v, muted);
        }
        catch (Exception) { }
        return 0;
    }
    public void OnDeviceStateChanged(string id, int state) { if (Devices != null) Devices(); }
    public void OnDeviceAdded(string id) { if (Devices != null) Devices(); }
    public void OnDeviceRemoved(string id) { if (Devices != null) Devices(); }
    public void OnDefaultDeviceChanged(int flow, int role, string id) { if (role == 0 && Devices != null) Devices(); }
    public void OnPropertyValueChanged(string id, PropKey key) { }
}

static class Sound
{
    static IMMDeviceEnumerator all;
    static IAudioEndpointVolume speakers, mic, micOther;
    static readonly SoundWatch speakerWatch = new SoundWatch(), micWatch = new SoundWatch(), deviceWatch = new SoundWatch();
    static Control ui;
    public static Action<bool> Changed;   // true: the volume or mute changed (not just the device)
    public static Action<bool> MicChanged; // the microphone was muted (true) or unmuted
    public static string DeviceName = "Speakers", DeviceId;
    static bool micMuted, micKnown;
    static readonly Guid me = new Guid("6c1f4b2e-9f7a-4d3b-8e51-2a7d0f3c9b11");   // marks our own changes

    [DllImport("ole32.dll")]
    static extern int PropVariantClear(ref PropValue v);

    public static void Start(Control owner)
    {
        ui = owner;
        try
        {
            all = (IMMDeviceEnumerator)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")));
            deviceWatch.Devices = delegate { Later(delegate { Open(); if (Changed != null) Changed(false); }); };
            all.RegisterEndpointNotificationCallback(deviceWatch);
        }
        catch (Exception) { }
        speakerWatch.Volume = delegate { Later(delegate { if (Changed != null) Changed(true); }); };
        micWatch.Volume = delegate(float v, bool muted) { Later(delegate { MicNow(muted); }); };
        Open();
    }
    static void Later(MethodInvoker m)
    {
        try { if (ui != null && ui.IsHandleCreated) ui.BeginInvoke(m); } catch (Exception) { }
    }
    static IAudioEndpointVolume Endpoint(int flow, int role, out IMMDevice d)
    {
        d = null;
        if (all == null || all.GetDefaultAudioEndpoint(flow, role, out d) != 0 || d == null) return null;
        Guid iid = typeof(IAudioEndpointVolume).GUID;
        object o;
        return d.Activate(ref iid, 23, IntPtr.Zero, out o) == 0 ? o as IAudioEndpointVolume : null;
    }
    // Looks again at which speakers and microphone Windows is using.
    static void Open()
    {
        try
        {
            if (speakers != null) speakers.UnregisterControlChangeNotify(speakerWatch);
            if (mic != null) mic.UnregisterControlChangeNotify(micWatch);
        }
        catch (Exception) { }
        IMMDevice d;
        speakers = Endpoint(0, 1, out d);
        DeviceName = d != null ? Name(d) : "No speakers";
        DeviceId = null;
        if (d != null) { string id; if (d.GetId(out id) == 0) DeviceId = id; }
        mic = Endpoint(1, 2, out d);
        micOther = Endpoint(1, 0, out d);
        try
        {
            if (speakers != null) speakers.RegisterControlChangeNotify(speakerWatch);
            if (mic != null) { mic.RegisterControlChangeNotify(micWatch); bool m; if (mic.GetMute(out m) == 0) { micMuted = m; micKnown = true; } }
        }
        catch (Exception) { }
    }
    static void MicNow(bool muted)
    {
        if (micKnown && muted == micMuted) return;   // only mute changes, not the level
        micMuted = muted; micKnown = true;
        if (MicChanged != null) MicChanged(muted);
    }
    static string Name(IMMDevice d)
    {
        try
        {
            IPropertyStore s;
            if (d.OpenPropertyStore(0, out s) != 0) return "Speakers";
            PropKey k = new PropKey("a45c254e-df1c-4efd-8020-67d146a850e0", 14);   // the friendly name
            PropValue v;
            if (s.GetValue(ref k, out v) != 0) return "Speakers";
            string n = v.Type == 31 ? Marshal.PtrToStringUni(v.Data) : null;
            PropVariantClear(ref v);
            return string.IsNullOrEmpty(n) ? "Speakers" : n;
        }
        catch (Exception) { return "Speakers"; }
    }

    public static bool HasSpeakers { get { return speakers != null; } }
    public static float Volume
    {
        get { float v; return speakers != null && speakers.GetMasterVolumeLevelScalar(out v) == 0 ? v : 0; }
        set { Guid g = me; if (speakers != null) speakers.SetMasterVolumeLevelScalar(Math.Max(0, Math.Min(1, value)), ref g); }
    }
    public static bool Muted
    {
        get { bool m; return speakers != null && speakers.GetMute(out m) == 0 && m; }
        set { Guid g = me; if (speakers != null) speakers.SetMute(value, ref g); }
    }
    public static bool HasMic { get { return mic != null; } }
    public static bool MicMuted
    {
        get { bool m; return mic != null && mic.GetMute(out m) == 0 && m; }
        set
        {
            Guid g = me;
            if (mic != null) mic.SetMute(value, ref g);
            if (micOther != null) micOther.SetMute(value, ref g);
        }
    }

    public static List<SoundDevice> Outputs()
    {
        List<SoundDevice> list = new List<SoundDevice>();
        try
        {
            IMMDeviceCollection c;
            if (all == null || all.EnumAudioEndpoints(0, 1, out c) != 0) return list;
            uint n;
            c.GetCount(out n);
            for (uint i = 0; i < n; i++)
            {
                IMMDevice d;
                if (c.Item(i, out d) != 0) continue;
                string id;
                d.GetId(out id);
                SoundDevice s = new SoundDevice();
                s.Id = id; s.Name = Name(d); s.Default = id == DeviceId;
                list.Add(s);
            }
        }
        catch (Exception) { }
        list.Sort(delegate(SoundDevice a, SoundDevice b) { return string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase); });
        return list;
    }
    public static bool Use(string id)
    {
        try
        {
            IPolicyConfig p = (IPolicyConfig)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")));
            bool ok = true;
            for (int role = 0; role < 3; role++) ok &= p.SetDefaultEndpoint(id, role) >= 0;
            Marshal.ReleaseComObject(p);
            return ok;
        }
        catch (Exception) { return false; }
    }

    // Apps playing sound right now, loudest first.
    public static List<AppSound> Apps()
    {
        List<AppSound> list = new List<AppSound>();
        try
        {
            IMMDevice d;
            if (all == null || all.GetDefaultAudioEndpoint(0, 1, out d) != 0) return list;
            Guid iid = typeof(IAudioSessionManager2).GUID;
            object o;
            if (d.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) return list;
            IAudioSessionManager2 m = (IAudioSessionManager2)o;
            IAudioSessionEnumerator e;
            if (m.GetSessionEnumerator(out e) != 0) return list;
            int n;
            e.GetCount(out n);
            Dictionary<string, bool> seen = new Dictionary<string, bool>();
            for (int i = 0; i < n; i++)
            {
                IAudioSessionControl2 s;
                if (e.GetSession(i, out s) != 0 || s == null) continue;
                int state;
                if (s.GetState(out state) != 0 || state == 2) continue;   // 2: expired
                AppSound a = new AppSound();
                a.Control = s as ISimpleAudioVolume;
                if (a.Control == null) continue;
                uint pid;
                s.GetProcessId(out pid);
                a.Pid = (int)pid;
                bool system = s.IsSystemSoundsSession() == 0;
                if (system) a.Name = "System sounds";
                else Describe(a, s);
                if (a.Name == null || seen.ContainsKey(a.Name)) continue;
                seen[a.Name] = true;
                float v; bool mute;
                a.Volume = a.Control.GetMasterVolume(out v) == 0 ? v : 1;
                a.Muted = a.Control.GetMute(out mute) == 0 && mute;
                list.Add(a);
            }
        }
        catch (Exception) { }
        list.Sort(delegate(AppSound a, AppSound b) { return (a.Name == "System sounds" ? 1 : 0) - (b.Name == "System sounds" ? 1 : 0); });
        return list;
    }
    static void Describe(AppSound a, IAudioSessionControl2 s)
    {
        try
        {
            using (Process p = Process.GetProcessById(a.Pid))
            {
                try
                {
                    a.Path = p.MainModule.FileName;
                    FileVersionInfo f = FileVersionInfo.GetVersionInfo(a.Path);
                    if (!string.IsNullOrEmpty(f.FileDescription) && f.FileDescription.Length < 40) a.Name = f.FileDescription;
                }
                catch (Exception) { }
                if (a.Name == null) a.Name = Nice(p.ProcessName);
            }
        }
        catch (Exception)
        {
            string n;
            if (s.GetDisplayName(out n) == 0 && !string.IsNullOrEmpty(n) && !n.StartsWith("@")) a.Name = n;
        }
    }
    public static string Nice(string process)
    {
        if (string.IsNullOrEmpty(process)) return "An app";
        switch (process.ToLowerInvariant())
        {
            case "msedge": return "Microsoft Edge";
            case "chrome": return "Google Chrome";
            case "firefox": return "Firefox";
            case "spotify": return "Spotify";
            case "ms-teams": case "teams": return "Microsoft Teams";
            case "zoom": return "Zoom";
            case "whatsapp": case "whatsapp.root": return "WhatsApp";
        }
        return char.ToUpperInvariant(process[0]) + process.Substring(1);
    }
}

// What's playing, through Windows' own media controls (the same ones the lock screen uses).
// All the talking to Windows happens on one background thread, so the pop-up never waits.
class Song
{
    public string Title = "", Artist = "", Album = "", App = "", AppId = "";
    public bool Playing, CanPrev, CanNext, CanSeek, CanPlay, CanShuffle, CanRepeat, Shuffle;
    public int Repeat;               // 0 off, 1 this song, 2 the whole list
    public TimeSpan Position, Length;
    public DateTime At;              // when Position was true
    public Bitmap Art;
    public Color Tint = Color.Empty; // the album art's main colour
    public string Key { get { return AppId + "|" + Title + "|" + Artist; } }
    public TimeSpan Now
    {
        get
        {
            TimeSpan p = Position;
            if (Playing) p += DateTime.UtcNow - At;
            if (Length > TimeSpan.Zero && p > Length) p = Length;
            return p < TimeSpan.Zero ? TimeSpan.Zero : p;
        }
    }
}

static class Media
{
    static Assembly rt;
    static object manager;
    static readonly Queue<Action> jobs = new Queue<Action>();
    static readonly AutoResetEvent wake = new AutoResetEvent(false);
    static volatile Song current;
    static volatile List<Song> all = new List<Song>();
    public static volatile bool Fast;
    public static volatile string Prefer;   // the app picked on the pop-up's tabs   // look more often while the pop-up is open
    public static Action Changed;       // called on the background thread
    public static bool Works = true;
    static string artFor;
    static Bitmap art;
    static Color tint = Color.Empty;

    public static Song Current { get { return current; } }
    public static List<Song> All { get { return all; } }

    public static void Start()
    {
        Thread t = new Thread(Run);
        t.IsBackground = true;
        t.Name = "Media";
        t.SetApartmentState(ApartmentState.MTA);
        t.Start();
    }
    public static void Poke() { wake.Set(); }
    static void Do(Action a) { lock (jobs) jobs.Enqueue(a); wake.Set(); }

    static void Run()
    {
        while (true)
        {
            wake.WaitOne(Fast ? 400 : 1500);
            while (true)
            {
                Action a = null;
                lock (jobs) if (jobs.Count > 0) a = jobs.Dequeue();
                if (a == null) break;
                try { a(); } catch (Exception) { }
                Thread.Sleep(60);
            }
            try { Look(); }
            catch (Exception) { manager = null; }
        }
    }

    static Type T(string n) { return Type.GetType(n + ", Windows.Media.Control, ContentType=WindowsRuntime", true); }
    static MethodInfo Find(Type t, string name, string param, bool generic)
    {
        foreach (MethodInfo m in t.GetMethods())
            if (m.Name == name && m.IsGenericMethod == generic && m.GetParameters().Length == 1 && m.GetParameters()[0].ParameterType.Name == param) return m;
        throw new MissingMethodException(name);
    }
    static object Wait(object op, Type result)
    {
        Type ext = rt.GetType("System.WindowsRuntimeSystemExtensions");
        if (result == null) { ((System.Threading.Tasks.Task)Find(ext, "AsTask", "IAsyncAction", false).Invoke(null, new object[] { op })).Wait(3000); return null; }
        System.Threading.Tasks.Task t = (System.Threading.Tasks.Task)Find(ext, "AsTask", "IAsyncOperation`1", true).MakeGenericMethod(result).Invoke(null, new object[] { op });
        if (!t.Wait(3000)) return null;
        return t.GetType().GetProperty("Result").GetValue(t, null);
    }
    static object Get(object o, string p) { return o == null ? null : o.GetType().GetProperty(p).GetValue(o, null); }
    static object Call(object o, string m) { return o.GetType().GetMethod(m, Type.EmptyTypes).Invoke(o, null); }

    static void Open()
    {
        if (rt == null) rt = Assembly.Load("System.Runtime.WindowsRuntime, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089");
        Type mt = T("Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager");
        manager = Wait(mt.GetMethod("RequestAsync").Invoke(null, null), mt);
    }

    static void Look()
    {
        if (manager == null)
        {
            try { Open(); Works = manager != null; }
            catch (Exception) { Works = false; manager = null; Thread.Sleep(10000); return; }
            if (manager == null) return;
        }
        List<Song> songs = new List<Song>();
        object chosen = Call(manager, "GetCurrentSession");
        Song pick = null;
        System.Collections.IEnumerable list = Call(manager, "GetSessions") as System.Collections.IEnumerable;
        if (list != null)
            foreach (object s in list)
            {
                Song x = Read(s, false);
                if (x == null) continue;
                songs.Add(x);
                if (chosen != null && Equals(Get(s, "SourceAppUserModelId"), Get(chosen, "SourceAppUserModelId"))) pick = x;
            }
        if (Prefer != null)
        {
            Song p = songs.Find(delegate(Song x) { return x.AppId == Prefer; });
            if (p != null) pick = p; else Prefer = null;   // that app has stopped
        }
        if (pick == null)
            foreach (Song x in songs) if (x.Playing) { pick = x; break; }
        if (pick == null && songs.Count > 0) pick = songs[0];
        if (pick != null) Art(pick);
        Song old = current;
        current = pick;
        all = songs;
        bool differ = (old == null) != (pick == null)
            || (old != null && pick != null && (old.Key != pick.Key || old.Playing != pick.Playing || old.Art != pick.Art || Math.Abs((old.Now - pick.Now).TotalSeconds) > 2));
        if (Changed != null && differ) Changed();
    }

    static Dictionary<string, object> sessions = new Dictionary<string, object>();
    static Song Read(object s, bool withArt)
    {
        Song x = new Song();
        x.AppId = (string)Get(s, "SourceAppUserModelId") ?? "";
        x.App = AppName(x.AppId);
        lock (sessions) sessions[x.AppId] = s;
        object info = Call(s, "GetPlaybackInfo");
        if (info != null)
        {
            x.Playing = Convert.ToInt32(Get(info, "PlaybackStatus")) == 4;
            object sh = Get(info, "IsShuffleActive"), rp = Get(info, "AutoRepeatMode");
            x.Shuffle = sh is bool && (bool)sh;
            x.Repeat = rp != null ? Convert.ToInt32(rp) : 0;
            object c = Get(info, "Controls");
            if (c != null)
            {
                x.CanNext = (bool)Get(c, "IsNextEnabled");
                x.CanPrev = (bool)Get(c, "IsPreviousEnabled");
                x.CanSeek = (bool)Get(c, "IsPlaybackPositionEnabled");
                x.CanPlay = (bool)Get(c, "IsPlayPauseToggleEnabled") || (bool)Get(c, "IsPlayEnabled") || (bool)Get(c, "IsPauseEnabled");
                x.CanShuffle = (bool)Get(c, "IsShuffleEnabled");
                x.CanRepeat = (bool)Get(c, "IsRepeatEnabled");
            }
        }
        object t = Call(s, "GetTimelineProperties");
        if (t != null)
        {
            TimeSpan start = (TimeSpan)Get(t, "StartTime"), end = (TimeSpan)Get(t, "EndTime"), pos = (TimeSpan)Get(t, "Position");
            DateTimeOffset when = (DateTimeOffset)Get(t, "LastUpdatedTime");
            x.Length = end - start;
            x.Position = pos - start;
            x.At = when.Year > 2000 ? when.UtcDateTime : DateTime.UtcNow;
            if (x.At > DateTime.UtcNow) x.At = DateTime.UtcNow;
        }
        else x.At = DateTime.UtcNow;
        Type pt = T("Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties");
        object p = Wait(s.GetType().GetMethod("TryGetMediaPropertiesAsync").Invoke(s, null), pt);
        if (p != null)
        {
            x.Title = (string)Get(p, "Title") ?? "";
            x.Artist = (string)Get(p, "Artist") ?? "";
            x.Album = (string)Get(p, "AlbumTitle") ?? "";
            if (x.Artist == "") x.Artist = (string)Get(p, "AlbumArtist") ?? "";
            if (x.Key == artFor && art != null) { x.Art = art; x.Tint = tint; }
            else if (x.Key != artFor) lock (pending) pending[x.Key] = p;
        }
        if (x.Title == "" && !x.Playing) return null;
        return x;
    }
    static readonly Dictionary<string, object> pending = new Dictionary<string, object>();

    // The album art, fetched once per song.
    static void Art(Song x)
    {
        if (x.Key == artFor) { x.Art = art; x.Tint = tint; return; }
        object p;
        lock (pending) { if (!pending.TryGetValue(x.Key, out p)) return; pending.Clear(); }
        Bitmap b = null;
        try
        {
            object r = Get(p, "Thumbnail");
            if (r != null)
            {
                Type st = Type.GetType("Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType=WindowsRuntime", true);
                object stream = Wait(r.GetType().GetMethod("OpenReadAsync").Invoke(r, null), st);
                MethodInfo asStream = Find(rt.GetType("System.IO.WindowsRuntimeStreamExtensions"), "AsStream", "IRandomAccessStream", false);
                using (Stream s = (Stream)asStream.Invoke(null, new object[] { stream }))
                using (MemoryStream m = new MemoryStream())
                {
                    s.CopyTo(m);
                    m.Position = 0;
                    using (Image i = Image.FromStream(m)) b = Crop(i);
                }
            }
        }
        catch (Exception) { b = null; }
        artFor = x.Key;
        art = b;
        tint = b != null ? Colours.Main(b) : Color.Empty;
        x.Art = art; x.Tint = tint;
    }
    // Some apps (Spotify, YouTube) add bars round the picture; keep the middle square.
    static Bitmap Crop(Image i)
    {
        int n = Math.Min(i.Width, i.Height), size = Math.Min(n, 240);
        Bitmap b = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(b))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(i, new Rectangle(0, 0, size, size), new Rectangle((i.Width - n) / 2, (i.Height - n) / 2, n, n), GraphicsUnit.Pixel);
        }
        return b;
    }

    public static string AppName(string id)
    {
        if (string.IsNullOrEmpty(id)) return "";
        string s = id;
        int bang = s.IndexOf('!');
        if (bang > 0) s = s.Substring(bang + 1);
        if (s.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) s = s.Substring(0, s.Length - 4);
        int u = s.IndexOf('_');
        if (u > 0) s = s.Substring(0, u);
        string low = s.ToLowerInvariant();
        if (low.Contains("spotify")) return "Spotify";
        if (low.Contains("zunemusic") || low.Contains("mediaplayer")) return "Media Player";
        if (low.Contains("zunevideo")) return "Films & TV";
        if (low.Contains("msedge")) return "Microsoft Edge";
        if (low.Contains("chrome")) return "Google Chrome";
        if (low.Contains("firefox") || low == "308046b0af4a39cb") return "Firefox";
        if (low.Contains("vlc")) return "VLC";
        if (low.Contains("applemusic")) return "Apple Music";
        int dot = s.LastIndexOf('.');
        if (dot >= 0 && dot < s.Length - 1) s = s.Substring(dot + 1);
        return Sound.Nice(s);
    }

    static object Session(Song x)
    {
        object s = null;
        if (x != null) lock (sessions) sessions.TryGetValue(x.AppId, out s);
        return s;
    }
    static void Act(Song x, string method, object[] args)
    {
        Do(delegate
        {
            object s = Session(x);
            if (s == null) return;
            MethodInfo m = args == null ? s.GetType().GetMethod(method, Type.EmptyTypes) : s.GetType().GetMethod(method);
            Wait(m.Invoke(s, args), typeof(bool));
        });
    }
    public static void PlayPause(Song x) { if (x != null) { x.Position = x.Now; x.At = DateTime.UtcNow; x.Playing = !x.Playing; } Act(x, "TryTogglePlayPauseAsync", null); }
    public static void Next(Song x) { Act(x, "TrySkipNextAsync", null); }
    public static void Previous(Song x) { Act(x, "TrySkipPreviousAsync", null); }
    public static void Seek(Song x, TimeSpan to)
    {
        if (x == null) return;
        x.Position = to; x.At = DateTime.UtcNow;
        Act(x, "TryChangePlaybackPositionAsync", new object[] { to.Ticks });
    }
    public static void Pause(Song x) { Act(x, "TryPauseAsync", null); }
    public static void Play(Song x) { Act(x, "TryPlayAsync", null); }
    public static void SetShuffle(Song x, bool on) { if (x != null) x.Shuffle = on; Act(x, "TryChangeShuffleActiveAsync", new object[] { on }); }
    public static void SetRepeat(Song x, int mode)
    {
        if (x == null) return;
        x.Repeat = mode;
        Do(delegate
        {
            object s = Session(x);
            if (s == null) return;
            MethodInfo m = s.GetType().GetMethod("TryChangeAutoRepeatModeAsync");
            object value = Enum.ToObject(m.GetParameters()[0].ParameterType, mode);
            Wait(m.Invoke(s, new object[] { value }), typeof(bool));
        });
    }
}

static class Colours
{
    // The most common strong colour in a picture, brightened enough to read on the dark pop-up.
    public static Color Main(Bitmap b)
    {
        int[] count = new int[36];
        float[] sat = new float[36], lum = new float[36];
        using (Bitmap small = new Bitmap(b, 24, 24))
            for (int y = 0; y < 24; y++)
                for (int x = 0; x < 24; x++)
                {
                    Color c = small.GetPixel(x, y);
                    float s = c.GetSaturation(), l = c.GetBrightness();
                    if (s < 0.25f || l < 0.15f || l > 0.9f) continue;
                    int h = (int)(c.GetHue() / 10) % 36;
                    count[h] += 1 + (int)(s * 3);
                    sat[h] += s; lum[h] += l;
                }
        int best = -1;
        for (int i = 0; i < 36; i++) if (count[i] > 8 && (best < 0 || count[i] > count[best])) best = i;
        if (best < 0) return Color.Empty;
        return FromHsl(best * 10 + 5, Math.Max(0.55f, Math.Min(0.9f, sat[best] / count[best] * 1.6f)), 0.62f);
    }
    public static Color FromHsl(float h, float s, float l)
    {
        float c = (1 - Math.Abs(2 * l - 1)) * s, x = c * (1 - Math.Abs(h / 60 % 2 - 1)), m = l - c / 2;
        float r = 0, g = 0, bl = 0;
        if (h < 60) { r = c; g = x; } else if (h < 120) { r = x; g = c; } else if (h < 180) { g = c; bl = x; }
        else if (h < 240) { g = x; bl = c; } else if (h < 300) { r = x; bl = c; } else { r = c; bl = x; }
        return Color.FromArgb((int)((r + m) * 255), (int)((g + m) * 255), (int)((bl + m) * 255));
    }
}

// The laptop screen's brightness, through Windows Management Instrumentation.
static class Bright
{
    static ManagementEventWatcher watch;
    public static Action<int> Changed;   // called on a background thread
    static int level = -1;
    static bool checkedScreen, has;

    public static bool Has
    {
        get
        {
            if (!checkedScreen) { checkedScreen = true; has = Read() >= 0; }
            return has;
        }
    }
    public static int Level { get { return level >= 0 ? level : Read(); } }
    public static void Start()
    {
        ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                if (!Has) return;
                level = Read();
                watch = new ManagementEventWatcher(new ManagementScope("root\\wmi"), new EventQuery("SELECT * FROM WmiMonitorBrightnessEvent"));
                watch.EventArrived += delegate(object s, EventArrivedEventArgs e)
                {
                    try
                    {
                        level = Convert.ToInt32(e.NewEvent["Brightness"]);
                        if (Changed != null) Changed(level);
                    }
                    catch (Exception) { }
                };
                watch.Start();
            }
            catch (Exception) { }
        });
    }
    public static int Read()
    {
        try
        {
            using (ManagementObject o = First("SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=TRUE"))
                return o == null ? -1 : Convert.ToInt32(o["CurrentBrightness"]);
        }
        catch (Exception) { return -1; }
    }
    static int wanted = -1;
    static int setting;
    // Dragging the slider sends many values; only the latest is passed on.
    public static void Set(int percent)
    {
        wanted = Math.Max(0, Math.Min(100, percent));
        level = wanted;
        if (Interlocked.Exchange(ref setting, 1) == 1) return;
        ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                int done = -1;
                while (wanted != done)
                {
                    done = wanted;
                    using (ManagementObject o = First("SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=TRUE"))
                        if (o != null) o.InvokeMethod("WmiSetBrightness", new object[] { (uint)0, (byte)done });
                }
            }
            catch (Exception) { }
            finally { setting = 0; }
        });
    }
    static ManagementObject First(string query)
    {
        using (ManagementObjectSearcher s = new ManagementObjectSearcher("root\\wmi", query))
        using (ManagementObjectCollection all = s.Get())
            foreach (ManagementObject o in all) return o;
        return null;
    }
}

// Keeps Windows' own volume and brightness pop-up out of the way while TQ Flyouts shows its own.
static class WindowsPopup
{
    static IntPtr hook, host, inner;
    static Native.WinEventProc proc;
    static int shell;
    public static bool Hide = true;
    public static Action Shown;   // Windows tried to show its pop-up (a volume or brightness key)

    public static void Start()
    {
        proc = OnEvent;
        Rehook();
    }
    static void Rehook()
    {
        if (hook != IntPtr.Zero) Native.UnhookWinEvent(hook);
        hook = IntPtr.Zero;
        int pid;
        Native.GetWindowThreadProcessId(Native.GetShellWindow(), out pid);
        shell = pid;
        if (pid == 0) return;
        hook = Native.SetWinEventHook(0x8000, 0x8002, IntPtr.Zero, proc, (uint)pid, 0, 0);   // created .. shown, out of context
        if (Find()) Tuck();
    }
    static string ClassOf(IntPtr h)
    {
        StringBuilder s = new StringBuilder(256);
        Native.GetClassName(h, s, 256);
        return s.ToString();
    }
    // Windows 11 22H2 and later draw the pop-up with XAML; before that it was a DirectUI window.
    static bool Find()
    {
        if (host != IntPtr.Zero && Native.IsWindow(host)) return true;
        host = inner = IntPtr.Zero;
        string[][] kinds = {
            new string[] { "XamlExplorerHostIslandWindow", "Windows.UI.Composition.DesktopWindowContentBridge", "DesktopWindowXamlSource" },
            new string[] { "NativeHWNDHost", "DirectUIHWND", null } };
        foreach (string[] k in kinds)
        {
            IntPtr h = IntPtr.Zero;
            while ((h = Native.FindWindowEx(IntPtr.Zero, h, k[0], k[0] == "NativeHWNDHost" ? "" : null)) != IntPtr.Zero)
            {
                IntPtr c = Native.FindWindowEx(h, IntPtr.Zero, k[1], k[2]);
                if (c == IntPtr.Zero) continue;
                int pid;
                Native.GetWindowThreadProcessId(h, out pid);
                if (pid != shell) continue;
                if (k[0] != "NativeHWNDHost" && Native.Band(h) != 18) continue;   // the band above the lock screen: only the pop-up lives there
                host = h; inner = c;
                return true;
            }
        }
        return false;
    }
    static void Tuck()
    {
        if (!Hide || host == IntPtr.Zero) return;
        Native.ShowWindowAsync(inner, 6);   // minimised: Windows leaves it alone after that
        Native.ShowWindowAsync(host, 0);
    }
    public static void Restore()
    {
        if (host != IntPtr.Zero && Native.IsWindow(host)) Native.ShowWindowAsync(inner, 9);
    }
    static void OnEvent(IntPtr h, uint type, IntPtr hwnd, int obj, int child, uint thread, uint time)
    {
        if (obj != 0 || child != 0 || hwnd == IntPtr.Zero) return;
        try
        {
            if (hwnd != host)
            {
                if (type == 0x8000) return;
                string c = ClassOf(hwnd);
                if (c != "XamlExplorerHostIslandWindow" && c != "NativeHWNDHost") return;
                IntPtr old = host;
                host = IntPtr.Zero;
                if (!Find() || host != hwnd) { if (host == IntPtr.Zero) host = old; return; }
            }
            if (type == 0x8002)
            {
                Tuck();
                if (Hide && Shown != null) Shown();
            }
        }
        catch (Exception) { }
    }
    public static void Check()
    {
        int pid;
        Native.GetWindowThreadProcessId(Native.GetShellWindow(), out pid);
        if (pid != shell) { host = IntPtr.Zero; Rehook(); }   // Explorer restarted
    }
    public static void Stop()
    {
        if (hook != IntPtr.Zero) Native.UnhookWinEvent(hook);
        hook = IntPtr.Zero;
        Restore();
    }
}

// Volume, media and lock keys. The keys still do their normal job: this only notices them.
class KeyWatch
{
    readonly Native.HookProc proc;
    IntPtr hook;
    public Action<int> Pressed;   // the virtual-key code
    public KeyWatch() { proc = OnKey; }
    public void Start()
    {
        using (Process p = Process.GetCurrentProcess()) using (ProcessModule m = p.MainModule)
            hook = Native.SetWindowsHookEx(13, proc, Native.GetModuleHandle(m.ModuleName), 0);   // WH_KEYBOARD_LL
    }
    public void Stop() { if (hook != IntPtr.Zero) Native.UnhookWindowsHookEx(hook); hook = IntPtr.Zero; }
    IntPtr OnKey(int code, IntPtr w, IntPtr l)
    {
        if (code >= 0 && (w.ToInt32() == 0x100 || w.ToInt32() == 0x104))
        {
            int vk = Marshal.ReadInt32(l);
            if ((vk >= 0xAD && vk <= 0xB3) || vk == 0x14 || vk == 0x90 || vk == 0x91)
                if (Pressed != null) try { Pressed(vk); } catch (Exception) { }
        }
        return Native.CallNextHookEx(hook, code, w, l);
    }
}

// Scrolling over the tray icon changes the volume. Windows doesn't tell a tray icon about the wheel,
// so the pointer's wheel is watched, and only used when it's over the icon.
class TrayWheel
{
    [StructLayout(LayoutKind.Sequential)]
    struct Id { public uint Size; public IntPtr Window; public uint Number; public Guid Item; }
    [StructLayout(LayoutKind.Sequential)]
    struct Box { public int Left, Top, Right, Bottom; }
    [DllImport("shell32.dll")]
    static extern int Shell_NotifyIconGetRect(ref Id id, out Box box);

    readonly Native.HookProc proc;
    IntPtr hook;
    readonly NotifyIcon icon;
    Rectangle where = Rectangle.Empty;
    public Action<int> Scrolled;   // +1 up, -1 down; called on the UI thread's hook
    public TrayWheel(NotifyIcon i) { icon = i; proc = OnMouse; }
    public void Start()
    {
        using (Process p = Process.GetCurrentProcess()) using (ProcessModule m = p.MainModule)
            hook = Native.SetWindowsHookEx(14, proc, Native.GetModuleHandle(m.ModuleName), 0);   // WH_MOUSE_LL
    }
    public void Stop() { if (hook != IntPtr.Zero) Native.UnhookWindowsHookEx(hook); hook = IntPtr.Zero; }
    // Where the icon is now (it moves when other icons come and go, or it's in the hidden icons).
    public void Look()
    {
        try
        {
            BindingFlags f = BindingFlags.NonPublic | BindingFlags.Instance;
            NativeWindow w = (NativeWindow)typeof(NotifyIcon).GetField("window", f).GetValue(icon);
            Id id = new Id();
            id.Size = (uint)Marshal.SizeOf(typeof(Id));
            id.Window = w.Handle;
            id.Number = (uint)(int)typeof(NotifyIcon).GetField("id", f).GetValue(icon);
            Box b;
            where = Shell_NotifyIconGetRect(ref id, out b) == 0 ? Rectangle.FromLTRB(b.Left, b.Top, b.Right, b.Bottom) : Rectangle.Empty;
        }
        catch (Exception) { where = Rectangle.Empty; }
    }
    IntPtr OnMouse(int code, IntPtr w, IntPtr l)
    {
        if (code >= 0 && w.ToInt32() == 0x20A && !where.IsEmpty)
        {
            Point p = new Point(Marshal.ReadInt32(l), Marshal.ReadInt32(l, 4));
            if (where.Contains(p))
            {
                short delta = (short)(Marshal.ReadInt32(l, 8) >> 16);
                if (Scrolled != null) try { Scrolled(delta > 0 ? 1 : -1); } catch (Exception) { }
                return new IntPtr(1);   // used here, so nothing else scrolls
            }
        }
        return Native.CallNextHookEx(hook, code, w, l);
    }
}

// Airplane mode and the battery.
static class Power
{
    public static bool Airplane
    {
        get
        {
            try
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\RadioManagement\SystemRadioState"))
                    return k != null && Convert.ToInt32(k.GetValue("", 0)) == 1;
            }
            catch (Exception) { return false; }
        }
    }
    public static bool HasBattery
    {
        get { Native.POWER p; return Native.GetSystemPowerStatus(out p) && (p.Flag & 128) == 0 && p.Percent <= 100; }
    }
    public static int Percent { get { Native.POWER p; return Native.GetSystemPowerStatus(out p) && p.Percent <= 100 ? p.Percent : -1; } }
    public static bool Plugged { get { Native.POWER p; return Native.GetSystemPowerStatus(out p) && p.AC == 1; } }
}

// Small helpers for talking to websites.
static class Web
{
    public static readonly System.Web.Script.Serialization.JavaScriptSerializer Json = new System.Web.Script.Serialization.JavaScriptSerializer();
    static Web() { Json.MaxJsonLength = 8 * 1024 * 1024; }
    public static HttpWebRequest Make(string method, string url)
    {
        HttpWebRequest r = (HttpWebRequest)WebRequest.Create(url);
        r.Method = method;
        r.UserAgent = "TQ Flyouts/" + About.Version + " (https://tq-marketing.co.uk)";
        r.Timeout = 10000;
        r.ReadWriteTimeout = 10000;
        return r;
    }
    // Returns the status code and the body, or -1 if the site couldn't be reached.
    public static int Send(HttpWebRequest r, string form, out string body, out WebHeaderCollection headers)
    {
        body = null; headers = null;
        try
        {
            if (form != null)
            {
                byte[] b = Encoding.UTF8.GetBytes(form);
                r.ContentType = "application/x-www-form-urlencoded";
                r.ContentLength = b.Length;
                using (Stream s = r.GetRequestStream()) s.Write(b, 0, b.Length);
            }
            else if (r.Method == "PUT" || r.Method == "DELETE" || r.Method == "POST") r.ContentLength = 0;
            using (HttpWebResponse res = (HttpWebResponse)r.GetResponse()) return Read(res, out body, out headers);
        }
        catch (WebException e)
        {
            HttpWebResponse res = e.Response as HttpWebResponse;
            if (res == null) return -1;
            using (res) return Read(res, out body, out headers);
        }
        catch (Exception) { return -1; }
    }
    static int Read(HttpWebResponse res, out string body, out WebHeaderCollection headers)
    {
        headers = res.Headers;
        using (StreamReader s = new StreamReader(res.GetResponseStream(), Encoding.UTF8)) body = s.ReadToEnd();
        return (int)res.StatusCode;
    }
    public static string Get(string url)
    {
        string body; WebHeaderCollection h;
        return Send(Make("GET", url), null, out body, out h) == 200 ? body : null;
    }
    public static object Parse(string json)
    {
        try { return json == null ? null : Json.DeserializeObject(json); } catch (Exception) { return null; }
    }
    public static object At(object o, string key)
    {
        Dictionary<string, object> d = o as Dictionary<string, object>;
        object v;
        return d != null && d.TryGetValue(key, out v) ? v : null;
    }
    public static string Text(object o, string key) { return At(o, key) as string; }
    public static string Form(params string[] pairs)
    {
        StringBuilder s = new StringBuilder();
        for (int i = 0; i + 1 < pairs.Length; i += 2)
        {
            if (s.Length > 0) s.Append('&');
            s.Append(Uri.EscapeDataString(pairs[i])).Append('=').Append(Uri.EscapeDataString(pairs[i + 1] ?? ""));
        }
        return s.ToString();
    }
}

class LyricLine { public TimeSpan At; public string Text; }
class Lyrics
{
    public List<LyricLine> Lines = new List<LyricLine>();
    public bool Timed, Instrumental;
    public int Index(TimeSpan now)
    {
        if (!Timed) return -1;
        int found = -1;
        for (int i = 0; i < Lines.Count; i++) if (Lines[i].At <= now + TimeSpan.FromMilliseconds(250)) found = i; else break;
        return found;
    }
}

// Song words from LRCLIB (lrclib.net), a free, open lyrics library. Looked up once per song.
static class LyricsLookup
{
    static readonly Dictionary<string, Lyrics> found = new Dictionary<string, Lyrics>();
    static readonly Dictionary<string, bool> asking = new Dictionary<string, bool>();
    public static Action Arrived;

    // null while it's still being looked up; an empty Lyrics if there are none.
    public static Lyrics For(Song x)
    {
        if (x == null || x.Title == "") return null;
        string key = x.Title + "|" + x.Artist;
        lock (found)
        {
            Lyrics l;
            if (found.TryGetValue(key, out l)) return l;
            if (asking.ContainsKey(key)) return null;
            asking[key] = true;
        }
        string title = x.Title, artist = x.Artist;
        double seconds = x.Length.TotalSeconds;
        ThreadPool.QueueUserWorkItem(delegate
        {
            Lyrics l = Look(title, artist, seconds);
            lock (found) { found[key] = l; asking.Remove(key); }
            if (Arrived != null) Arrived();
        });
        return null;
    }
    public static Lyrics Look(string title, string artist, double seconds)
    {
        string clean = Clean(title);
        string url = "https://lrclib.net/api/search?track_name=" + Uri.EscapeDataString(clean);
        if (artist != "") url += "&artist_name=" + Uri.EscapeDataString(FirstArtist(artist));
        Lyrics best = Best(Web.Get(url), clean, seconds);
        if (best == null) best = Best(Web.Get("https://lrclib.net/api/search?q=" + Uri.EscapeDataString(clean + " " + FirstArtist(artist))), clean, seconds);
        return best ?? new Lyrics();
    }
    static string FirstArtist(string a)
    {
        foreach (string cut in new string[] { ",", " & ", " feat", " ft.", " x " })
        {
            int i = a.IndexOf(cut, StringComparison.OrdinalIgnoreCase);
            if (i > 0) a = a.Substring(0, i);
        }
        return a.Trim();
    }
    // "Song (Remastered 2011) - Live" -> "Song"
    static string Clean(string t)
    {
        string s = System.Text.RegularExpressions.Regex.Replace(t, @"\s*[\(\[][^\)\]]*(remaster|version|edit|live|mono|stereo|feat|from|mix)[^\)\]]*[\)\]]", "", System.Text.RegularExpressions.RegexOptions.IgnoreCase);
        int dash = s.IndexOf(" - ");
        if (dash > 0) s = s.Substring(0, dash);
        return s.Trim().Length > 0 ? s.Trim() : t;
    }
    static Lyrics Best(string json, string title, double seconds)
    {
        object[] items = Web.Parse(json) as object[];
        if (items == null) return null;
        Lyrics best = null;
        double bestScore = double.MaxValue;
        foreach (object item in items)
        {
            string synced = Web.Text(item, "syncedLyrics"), plain = Web.Text(item, "plainLyrics");
            bool instrumental = Web.At(item, "instrumental") is bool && (bool)Web.At(item, "instrumental");
            if (string.IsNullOrWhiteSpace(synced) && string.IsNullOrWhiteSpace(plain) && !instrumental) continue;
            double score = 0;
            object d = Web.At(item, "duration");
            if (d != null && seconds > 0) score += Math.Abs(Convert.ToDouble(d) - seconds);
            else score += 20;
            if (string.IsNullOrWhiteSpace(synced)) score += 3;   // timed words are nicer
            string name = Web.Text(item, "trackName") ?? "";
            if (!name.Equals(title, StringComparison.OrdinalIgnoreCase)) score += 4;
            if (score < bestScore) { bestScore = score; best = Make(synced, plain, instrumental); }
        }
        return bestScore < 30 ? best : null;
    }
    public static Lyrics Make(string synced, string plain, bool instrumental)
    {
        Lyrics l = new Lyrics();
        l.Instrumental = instrumental;
        if (!string.IsNullOrWhiteSpace(synced))
        {
            l.Timed = true;
            foreach (string raw in synced.Split('\n'))
            {
                System.Text.RegularExpressions.Match m = System.Text.RegularExpressions.Regex.Match(raw.Trim(), @"^\[(\d+):(\d+)(?:[\.:](\d+))?\](.*)$");
                if (!m.Success) continue;
                LyricLine x = new LyricLine();
                double frac = m.Groups[3].Success ? double.Parse("0." + m.Groups[3].Value, System.Globalization.CultureInfo.InvariantCulture) : 0;
                x.At = TimeSpan.FromSeconds(int.Parse(m.Groups[1].Value) * 60 + int.Parse(m.Groups[2].Value) + frac);
                x.Text = m.Groups[4].Value.Trim();
                if (x.Text == "") x.Text = "\u266A";
                l.Lines.Add(x);
            }
        }
        else if (!string.IsNullOrWhiteSpace(plain))
            foreach (string raw in plain.Split('\n'))
            {
                LyricLine x = new LyricLine();
                x.Text = raw.Trim();
                l.Lines.Add(x);
            }
        return l;
    }
}

// Optional: the Like button and "Up next", using the person's own Spotify developer app (Spotify Premium needed).
static class Spotify
{
    public const string Redirect = "http://127.0.0.1:47823/callback";
    const int Port = 47823;
    const string Scopes = "user-library-read user-library-modify user-read-playback-state user-modify-playback-state";
    public static string ClientId = "", Status = "Not connected";
    static string refresh, access;
    static DateTime accessUntil, pausedUntil;
    public static bool Busy;
    public static Action Changed;
    public static bool Connected { get { return !string.IsNullOrEmpty(refresh); } }

    public static void Load(string id, string protectedToken)
    {
        ClientId = id ?? "";
        refresh = Unprotect(protectedToken);
        Status = Connected ? "Connected to Spotify" : "Not connected";
    }
    public static string SavedToken { get { return Protect(refresh); } }
    static void Say(string s) { Status = s; if (Changed != null) Changed(); }

    static string Protect(string text)
    {
        if (string.IsNullOrEmpty(text)) return "";
        try { return Convert.ToBase64String(System.Security.Cryptography.ProtectedData.Protect(Encoding.UTF8.GetBytes(text), null, System.Security.Cryptography.DataProtectionScope.CurrentUser)); }
        catch (Exception) { return ""; }
    }
    static string Unprotect(string stored)
    {
        if (string.IsNullOrEmpty(stored)) return null;
        try { return Encoding.UTF8.GetString(System.Security.Cryptography.ProtectedData.Unprotect(Convert.FromBase64String(stored), null, System.Security.Cryptography.DataProtectionScope.CurrentUser)); }
        catch (Exception) { return null; }
    }
    static string Random(int n)
    {
        const string chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
        byte[] b = new byte[n];
        using (System.Security.Cryptography.RandomNumberGenerator r = System.Security.Cryptography.RandomNumberGenerator.Create()) r.GetBytes(b);
        StringBuilder s = new StringBuilder();
        foreach (byte x in b) s.Append(chars[x % chars.Length]);
        return s.ToString();
    }
    static string Base64Url(byte[] b) { return Convert.ToBase64String(b).TrimEnd('=').Replace('+', '-').Replace('/', '_'); }

    // Opens Spotify's sign-in page and waits for it to send the person back to this computer.
    public static void Connect()
    {
        if (Busy) return;
        if (string.IsNullOrWhiteSpace(ClientId)) { Say("Paste your Client ID first."); return; }
        Busy = true;
        Say("Waiting for you to allow access in your browser...");
        ThreadPool.QueueUserWorkItem(delegate
        {
            System.Net.Sockets.TcpListener listener = null;
            try
            {
                string verifier = Random(64), state = Random(16), challenge;
                using (System.Security.Cryptography.SHA256 sha = System.Security.Cryptography.SHA256.Create())
                    challenge = Base64Url(sha.ComputeHash(Encoding.ASCII.GetBytes(verifier)));
                listener = new System.Net.Sockets.TcpListener(IPAddress.Loopback, Port);
                listener.Start();
                Process.Start("https://accounts.spotify.com/authorize?response_type=code&client_id=" + Uri.EscapeDataString(ClientId.Trim())
                    + "&scope=" + Uri.EscapeDataString(Scopes) + "&redirect_uri=" + Uri.EscapeDataString(Redirect)
                    + "&code_challenge_method=S256&code_challenge=" + challenge + "&state=" + state);
                DateTime until = DateTime.UtcNow.AddMinutes(3);
                Dictionary<string, string> q = null;
                while (q == null)
                {
                    while (!listener.Pending())
                    {
                        if (DateTime.UtcNow > until) { Say("Timed out. Click Connect to try again."); return; }
                        Thread.Sleep(100);
                    }
                    using (System.Net.Sockets.TcpClient c = listener.AcceptTcpClient())
                    {
                        c.ReceiveTimeout = 5000;
                        NetworkStream s = c.GetStream();
                        string line = new StreamReader(s, Encoding.ASCII).ReadLine();
                        if (line != null && line.StartsWith("GET /callback"))
                        {
                            q = Query(line);
                            string st;
                            bool ok = q.ContainsKey("code") && q.TryGetValue("state", out st) && st == state;
                            Reply(s, "200 OK", ok ? "Connected to Spotify. You can close this tab and go back to TQ Flyouts." : "Spotify didn't allow access. You can close this tab.");
                        }
                        else Reply(s, "404 Not Found", "");
                    }
                }
                string code, got;
                if (!q.TryGetValue("code", out code) || !q.TryGetValue("state", out got) || got != state)
                {
                    string err;
                    Say(q.TryGetValue("error", out err) ? "Spotify said: " + err : "Couldn't connect. Try again.");
                    return;
                }
                if (!Token(Web.Form("grant_type", "authorization_code", "code", code, "redirect_uri", Redirect, "client_id", ClientId.Trim(), "code_verifier", verifier)) || !Connected)
                {
                    Say("Couldn't finish connecting. Check the Client ID and the redirect URI in your Spotify app.");
                    return;
                }
                pausedUntil = DateTime.MinValue;
                Say("Connected to Spotify");
            }
            catch (System.Net.Sockets.SocketException) { Say("Couldn't start the sign-in (port 47823 is busy). Try again in a minute."); }
            catch (Exception e) { Say("Couldn't connect: " + e.Message); }
            finally
            {
                try { if (listener != null) listener.Stop(); } catch (Exception) { }
                Busy = false;
                if (Changed != null) Changed();
            }
        });
    }
    static Dictionary<string, string> Query(string requestLine)
    {
        Dictionary<string, string> d = new Dictionary<string, string>();
        string[] parts = requestLine.Split(' ');
        if (parts.Length < 2) return d;
        int q = parts[1].IndexOf('?');
        if (q < 0) return d;
        foreach (string pair in parts[1].Substring(q + 1).Split('&'))
        {
            int eq = pair.IndexOf('=');
            if (eq > 0) d[Uri.UnescapeDataString(pair.Substring(0, eq))] = Uri.UnescapeDataString(pair.Substring(eq + 1).Replace('+', ' '));
        }
        return d;
    }
    static void Reply(Stream s, string status, string text)
    {
        string html = "<!doctype html><meta charset=utf-8><title>TQ Flyouts</title><body style=\"font-family:sans-serif;background:#0a0e0f;color:#eef5f4;padding:40px\"><p>" + WebUtility.HtmlEncode(text) + "</p>";
        byte[] b = Encoding.UTF8.GetBytes(html);
        byte[] h = Encoding.ASCII.GetBytes("HTTP/1.1 " + status + "\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " + b.Length + "\r\nConnection: close\r\n\r\n");
        s.Write(h, 0, h.Length); s.Write(b, 0, b.Length);
    }
    public static void Disconnect()
    {
        refresh = access = null;
        accessUntil = DateTime.MinValue;
        liked.Clear();
        Say("Not connected");
    }

    static bool Token(string form)
    {
        string body; WebHeaderCollection h;
        int code = Web.Send(Web.Make("POST", "https://accounts.spotify.com/api/token"), form, out body, out h);
        if (code != 200)
        {
            if (body != null && body.Contains("invalid_grant") && form.Contains("refresh_token")) { Disconnect(); Say("Spotify signed you out. Click Connect to sign in again."); }
            return false;
        }
        object o = Web.Parse(body);
        access = Web.Text(o, "access_token");
        object secs = Web.At(o, "expires_in");
        accessUntil = DateTime.UtcNow.AddSeconds((secs != null ? Convert.ToInt32(secs) : 3600) - 60);
        string r = Web.Text(o, "refresh_token");
        if (!string.IsNullOrEmpty(r)) { refresh = r; if (Changed != null) Changed(); }
        return !string.IsNullOrEmpty(access);
    }
    static string Call(string method, string url)
    {
        if (!Connected || DateTime.UtcNow < pausedUntil) return null;
        if (access == null || DateTime.UtcNow > accessUntil)
            if (!Token(Web.Form("grant_type", "refresh_token", "refresh_token", refresh, "client_id", ClientId.Trim()))) return null;
        HttpWebRequest r = Web.Make(method, url);
        r.Headers["Authorization"] = "Bearer " + access;
        string body; WebHeaderCollection h;
        int code = Web.Send(r, null, out body, out h);
        if (code == 429)
        {
            int wait = 30;
            if (h != null && h["Retry-After"] != null) int.TryParse(h["Retry-After"], out wait);
            pausedUntil = DateTime.UtcNow.AddSeconds(Math.Max(5, wait));
            return null;
        }
        if ((code == 401 || code == 403) && (url.Contains("/player/shuffle") || url.Contains("/player/repeat")))
        {
            Say("For shuffle and repeat, click Disconnect, then Connect, once.");
            return null;
        }
        if (code == 403) { Say("Spotify refused access. Check the account has Premium and made the developer app."); pausedUntil = DateTime.UtcNow.AddMinutes(10); return null; }
        if (code == 401) { access = null; return null; }
        if (code == 204) return "";
        return code >= 200 && code < 300 ? (body ?? "") : null;
    }

    // What Spotify is playing now, and whether it's in your Liked Songs.
    public static string TrackUri, TrackName, UpNext;
    public static bool? Liked;
    public static bool Shuffle;
    public static int Repeat;
    public static void SetShuffle(bool on)
    {
        Shuffle = on;
        ThreadPool.QueueUserWorkItem(delegate { Call("PUT", "https://api.spotify.com/v1/me/player/shuffle?state=" + (on ? "true" : "false")); lastLook = DateTime.MinValue; if (Changed != null) Changed(); });
    }
    public static void SetRepeat(int mode)
    {
        Repeat = mode;
        ThreadPool.QueueUserWorkItem(delegate { Call("PUT", "https://api.spotify.com/v1/me/player/repeat?state=" + (mode == 1 ? "track" : mode == 2 ? "context" : "off")); lastLook = DateTime.MinValue; if (Changed != null) Changed(); });
    }
    static readonly Dictionary<string, bool> liked = new Dictionary<string, bool>();
    static DateTime lastLook;
    static int looking;
    public static void Refresh(bool soon)
    {
        if (!Connected || (DateTime.UtcNow - lastLook).TotalSeconds < (soon ? 1 : 5)) return;
        if (Interlocked.Exchange(ref looking, 1) == 1) return;
        lastLook = DateTime.UtcNow;
        ThreadPool.QueueUserWorkItem(delegate
        {
            try
            {
                object now = Web.Parse(Call("GET", "https://api.spotify.com/v1/me/player"));
                object sh = Web.At(now, "shuffle_state");
                string rp = Web.Text(now, "repeat_state");
                if (sh is bool) Shuffle = (bool)sh;
                if (rp != null) Repeat = rp == "track" ? 1 : rp == "context" ? 2 : 0;
                object item = Web.At(now, "item");
                string uri = Web.Text(item, "uri");
                string changedFrom = TrackUri;
                TrackUri = uri; TrackName = Web.Text(item, "name");
                if (uri == null) { Liked = null; UpNext = null; return; }
                bool l;
                if (liked.TryGetValue(uri, out l)) Liked = l;
                else
                {
                    object[] a = Web.Parse(Call("GET", "https://api.spotify.com/v1/me/library/contains?uris=" + Uri.EscapeDataString(uri))) as object[];
                    if (a != null && a.Length > 0 && a[0] is bool) { liked[uri] = (bool)a[0]; Liked = (bool)a[0]; } else Liked = null;
                }
                if (uri != changedFrom || UpNext == null)
                {
                    object q = Web.Parse(Call("GET", "https://api.spotify.com/v1/me/player/queue"));
                    object[] queue = Web.At(q, "queue") as object[];
                    UpNext = null;
                    if (queue != null && queue.Length > 0)
                    {
                        string name = Web.Text(queue[0], "name");
                        object[] artists = Web.At(queue[0], "artists") as object[];
                        string artist = artists != null && artists.Length > 0 ? Web.Text(artists[0], "name") : Web.Text(Web.At(queue[0], "show"), "name");
                        if (name != null) UpNext = artist != null ? name + " \u00B7 " + artist : name;
                    }
                }
            }
            catch (Exception) { }
            finally { looking = 0; if (Changed != null) Changed(); }
        });
    }
    public static void Like(bool on)
    {
        string uri = TrackUri;
        if (uri == null) return;
        Liked = on;
        ThreadPool.QueueUserWorkItem(delegate
        {
            if (Call(on ? "PUT" : "DELETE", "https://api.spotify.com/v1/me/library?uris=" + Uri.EscapeDataString(uri)) != null) liked[uri] = on;
            else { liked.Remove(uri); lastLook = DateTime.MinValue; Refresh(true); }
            if (Changed != null) Changed();
        });
    }
}

static class Settings
{
    const string Key = @"Software\TQFlyouts";
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool Volume = true, Brightness = true, Airplane = true, LockKeys = true, Battery = true, MicPopup = true;
    public static bool TopBar = true;
    public static int CustomX = -1, CustomY = -1;
    public static bool AlbumColours = true, Lyrics = true, LyricsOpen, LargeLyrics, HideFullScreen = true, Shortcut = true;
    public static bool MeetingAuto = true, HideInMeetings = true, MeetingBattery = true, MeetingShortcut = true;
    public static int Place = 0, Timeout = 3000, WindowW = 780, WindowH = 620;
    public static string MeetingOutput = "";
    public static readonly string[] PlaceNames = { "Top left", "Top middle", "Top right", "Bottom left", "Bottom middle", "Bottom right", "Where I dragged it" };
    public static readonly string[] TimeoutNames = { "2 seconds", "3 seconds", "5 seconds", "8 seconds" };
    public static readonly int[] Timeouts = { 2000, 3000, 5000, 8000 };

    public static void Load()
    {
        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Key))
        {
            if (k == null) { Import(); return; }
            Volume = B(k, "Volume", true); Brightness = B(k, "Brightness", true); Airplane = B(k, "Airplane", true);
            LockKeys = B(k, "LockKeys", true); Battery = B(k, "Battery", true); MicPopup = B(k, "MicPopup", true);
            AlbumColours = B(k, "AlbumColours", true); Lyrics = B(k, "Lyrics", true); LyricsOpen = B(k, "LyricsOpen", false);
            LargeLyrics = B(k, "LargeLyrics", false); HideFullScreen = B(k, "HideFullScreen", true); Shortcut = B(k, "Shortcut", true);
            MeetingAuto = B(k, "MeetingAuto", true); HideInMeetings = B(k, "HideInMeetings", true); MeetingBattery = B(k, "MeetingBattery", true);
            MeetingShortcut = B(k, "MeetingShortcut", true);
            Place = I(k, "Place", 0, 0, 6); TopBar = B(k, "TopBar", true);
            CustomX = I(k, "CustomX", -1, -100000, 100000); CustomY = I(k, "CustomY", -1, -100000, 100000); Timeout = I(k, "Timeout", 3000, 1000, 20000);
            WindowW = I(k, "AppW", 780, 400, 4000); WindowH = I(k, "AppH", 620, 420, 4000);
            MeetingOutput = k.GetValue("MeetingOutput") as string ?? "";
            Spotify.Load(k.GetValue("SpotifyId") as string, k.GetValue("SpotifyToken") as string);
        }
    }
    static bool B(RegistryKey k, string n, bool d) { return I(k, n, d ? 1 : 0, 0, 1) == 1; }
    static int I(RegistryKey k, string name, int def, int min, int max)
    {
        object v = k.GetValue(name);
        return v is int ? Math.Max(min, Math.Min(max, (int)v)) : def;
    }
    public static void Save()
    {
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(Key))
        {
            k.SetValue("Volume", Volume ? 1 : 0); k.SetValue("Brightness", Brightness ? 1 : 0); k.SetValue("Airplane", Airplane ? 1 : 0);
            k.SetValue("LockKeys", LockKeys ? 1 : 0); k.SetValue("Battery", Battery ? 1 : 0); k.SetValue("MicPopup", MicPopup ? 1 : 0);
            k.SetValue("AlbumColours", AlbumColours ? 1 : 0); k.SetValue("Lyrics", Lyrics ? 1 : 0); k.SetValue("LyricsOpen", LyricsOpen ? 1 : 0);
            k.SetValue("LargeLyrics", LargeLyrics ? 1 : 0); k.SetValue("HideFullScreen", HideFullScreen ? 1 : 0); k.SetValue("Shortcut", Shortcut ? 1 : 0);
            k.SetValue("MeetingAuto", MeetingAuto ? 1 : 0); k.SetValue("HideInMeetings", HideInMeetings ? 1 : 0); k.SetValue("MeetingBattery", MeetingBattery ? 1 : 0);
            k.SetValue("MeetingShortcut", MeetingShortcut ? 1 : 0);
            k.SetValue("Place", Place); k.SetValue("TopBar", TopBar ? 1 : 0); k.SetValue("CustomX", CustomX); k.SetValue("CustomY", CustomY); k.SetValue("Timeout", Timeout); k.SetValue("AppW", WindowW); k.SetValue("AppH", WindowH);
            k.SetValue("MeetingOutput", MeetingOutput ?? "");
            k.SetValue("SpotifyId", Spotify.ClientId ?? "");
            k.SetValue("SpotifyToken", Spotify.SavedToken);
        }
    }
    public static void Defaults()
    {
        Volume = Brightness = Airplane = LockKeys = Battery = MicPopup = true;
        AlbumColours = Lyrics = HideFullScreen = Shortcut = MeetingAuto = HideInMeetings = MeetingBattery = MeetingShortcut = true;
        LyricsOpen = LargeLyrics = false;
        Place = 0; Timeout = 3000; MeetingOutput = ""; TopBar = true; CustomX = CustomY = -1;
    }

    // The earlier TQ Flyouts (1.x) kept its settings in a different place. Bring them across the first time.
    public static string OldFolder { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ModernFlyouts"); } }
    public static bool Imported;
    static void Import()
    {
        try
        {
            string file = Path.Combine(OldFolder, "settings.json");
            if (!File.Exists(file)) return;
            Dictionary<string, object> d = Web.Parse(File.ReadAllText(file)) as Dictionary<string, object>;
            if (d == null) return;
            Func<string, bool, bool> b = delegate(string n, bool def)
            {
                object v;
                if (!d.TryGetValue(n, out v) || v == null) return def;
                string s = v.ToString();
                return s.Equals("True", StringComparison.OrdinalIgnoreCase) ? true : s.Equals("False", StringComparison.OrdinalIgnoreCase) ? false : def;
            };
            Func<string, string> t = delegate(string n) { object v; return d.TryGetValue(n, out v) && v != null ? v.ToString() : ""; };
            Volume = b("AudioModuleEnabled", true);
            Brightness = b("BrightnessModuleEnabled", true);
            Airplane = b("AirplaneModeModuleEnabled", true);
            LockKeys = b("LockKeysModuleEnabled", true);
            AlbumColours = b("Extras_AlbumColours", true);
            MicPopup = b("Extras_MicIndicator", true);
            HideFullScreen = b("Extras_HideInFullScreen", true);
            Lyrics = b("Extras_Lyrics", true);
            LyricsOpen = b("Extras_LyricsOpen", false);
            LargeLyrics = b("Extras_LargeLyrics", false);
            Battery = b("Extras_BatteryFlyout", true);
            MeetingAuto = b("Extras_MeetingAuto", true);
            HideInMeetings = b("Extras_HideFlyoutsInMeetings", true);
            MeetingBattery = b("Extras_MeetingBatteryWarning", true);
            Shortcut = b("Extras_Shortcut", true);
            MeetingOutput = t("Extras_MeetingOutputDeviceId");
            int ms;
            if (int.TryParse(t("FlyoutTimeout"), out ms) && ms >= 1000) Timeout = Math.Min(20000, ms);
            Spotify.Load(t("Extras_SpotifyClientId"), t("Extras_SpotifyToken"));
            Imported = true;
        }
        catch (Exception) { }
    }

    public static bool AutoStart
    {
        get { using (RegistryKey k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue("TQFlyouts") != null; }
        set
        {
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(RunKey))
            {
                if (value) k.SetValue("TQFlyouts", "\"" + Application.ExecutablePath + "\" /tray");
                else k.DeleteValue("TQFlyouts", false);
                k.DeleteValue("ModernFlyouts", false);   // the old version's entry
            }
        }
    }
    public static void Forget()
    {
        AutoStart = false;
        Registry.CurrentUser.DeleteSubKeyTree(Key, false);
    }
}

// Meeting mode: pauses music, unmutes the mic, can switch to a headset, and shows a Live light.
// Everything goes back afterwards. It can turn itself on when a call app starts using the microphone.
static class Meeting
{
    static readonly string[] callApps = { "zoom", "teams", "whatsapp", "slack", "discord", "webex", "skype", "facetime",
        "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe" };   // dictation apps such as Wispr Flow are left out on purpose
    const string Store = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";
    public static bool On;
    static bool auto, waitForRelease, micWasMuted;
    static string previousOutput;
    static readonly List<Song> paused = new List<Song>();
    static LiveLight light;
    static int quietSince;
    public static Action Changed;

    public static void Toggle() { if (On) Stop(true); else Begin(false); }
    public static void Begin(bool automatic)
    {
        if (On) return;
        On = true; auto = automatic;
        paused.Clear();
        foreach (Song s in Media.All) if (s.Playing) { Media.Pause(s); paused.Add(s); }
        micWasMuted = Sound.HasMic && Sound.MicMuted;
        if (micWasMuted) Sound.MicMuted = false;
        previousOutput = null;
        if (!string.IsNullOrEmpty(Settings.MeetingOutput) && Sound.DeviceId != Settings.MeetingOutput)
        {
            string was = Sound.DeviceId;
            if (Sound.Use(Settings.MeetingOutput)) previousOutput = was;
        }
        if (light == null) light = new LiveLight();
        light.Warn(null);
        light.ShowLight();
        CheckBattery();
        if (Changed != null) Changed();
    }
    public static void Stop(bool byHand)
    {
        if (!On) return;
        On = false;
        if (byHand && auto) waitForRelease = true;
        auto = false;
        if (light != null) light.Hide();
        if (!string.IsNullOrEmpty(previousOutput)) Sound.Use(previousOutput);
        previousOutput = null;
        if (micWasMuted && Sound.HasMic) Sound.MicMuted = true;
        micWasMuted = false;
        foreach (Song s in paused) Media.Play(s);
        paused.Clear();
        if (Changed != null) Changed();
    }

    // Called every couple of seconds.
    public static void Tick()
    {
        bool call = CallUsingMic();
        if (!call) waitForRelease = false;
        if (call && !On && !waitForRelease && Settings.MeetingAuto) Begin(true);
        if (On && auto && !call)
        {
            if (quietSince == 0) quietSince = Environment.TickCount;
            else if (unchecked(Environment.TickCount - quietSince) > 6000) { quietSince = 0; Stop(false); }   // a short mic drop doesn't end it
        }
        else quietSince = 0;
        if (On) CheckBattery();
    }
    static void CheckBattery()
    {
        if (light == null) return;
        if (!Settings.MeetingBattery || !Power.HasBattery || Power.Plugged) { light.Warn(null); return; }
        int p = Power.Percent;
        light.Warn(p >= 0 && p <= 20 ? "Battery " + p + "% \u00B7 plug in" : null);
    }
    // Windows notes in the registry which apps are using the microphone right now.
    static bool CallUsingMic()
    {
        try
        {
            using (RegistryKey store = Registry.CurrentUser.OpenSubKey(Store))
            {
                if (store == null) return false;
                foreach (string name in store.GetSubKeyNames())
                {
                    if (name == "NonPackaged")
                    {
                        using (RegistryKey apps = store.OpenSubKey(name))
                            if (apps != null) foreach (string app in apps.GetSubKeyNames()) if (IsCall(app) && InUse(apps, app)) return true;
                    }
                    else if (IsCall(name) && InUse(store, name)) return true;
                }
            }
        }
        catch (Exception) { }
        return false;
    }
    static bool IsCall(string key)
    {
        foreach (string a in callApps) if (key.IndexOf(a, StringComparison.OrdinalIgnoreCase) >= 0) return true;
        return false;
    }
    static bool InUse(RegistryKey parent, string name)
    {
        using (RegistryKey k = parent.OpenSubKey(name))
        {
            if (k == null) return false;
            object stop = k.GetValue("LastUsedTimeStop"), start = k.GetValue("LastUsedTimeStart");
            return stop is long && (long)stop == 0 && start is long && (long)start > 0;
        }
    }
}

// The small red "Live" light at the top of the screen. Click it to end Meeting mode.
class LiveLight : Form
{
    string text = "Live \u00B7 Meeting mode";
    bool warning;
    readonly Font font = Ui.Font(13, true);
    public LiveLight()
    {
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        DoubleBuffered = true;
        Cursor = Cursors.Hand;
        Text = "Meeting mode";
        Size2();
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80 | 0x8; return p; }   // no activate, tool window, topmost
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 33, 2);
        Native.HideFromCapture(Handle, true);
    }
    void Size2()
    {
        ClientSize = new Size(TextRenderer.MeasureText(text, font).Width + Ui.S(44), Ui.S(30));
        Rectangle a = Screen.PrimaryScreen.WorkingArea;
        Location = new Point(a.Left + (a.Width - Width) / 2, a.Top + Ui.S(8));
        Native.Dwm(Handle, 34, ColorTranslator.ToWin32(warning ? Color.FromArgb(0xB4, 0x53, 0x09) : Color.FromArgb(0x7F, 0x1D, 0x1D)));
        Invalidate();
    }
    public void Warn(string message)
    {
        string t = message ?? "Live \u00B7 Meeting mode";
        if (t == text) return;
        text = t; warning = message != null;
        Size2();
    }
    public void ShowLight() { Size2(); Show(); }
    protected override void OnClick(EventArgs e) { Meeting.Stop(true); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(warning ? Color.FromArgb(0x45, 0x2A, 0x05) : Color.FromArgb(0x3A, 0x0D, 0x0D));
        Ui.Smooth(g);
        using (SolidBrush b = new SolidBrush(warning ? Color.FromArgb(0xF5, 0x9E, 0x0B) : Color.FromArgb(0xEF, 0x44, 0x44)))
            g.FillEllipse(b, Ui.S(14), Height / 2f - Ui.S(4), Ui.S(8), Ui.S(8));
        Ui.Write(g, text, font, warning ? Color.FromArgb(0xFE, 0xF3, 0xC7) : Color.FromArgb(0xFE, 0xCA, 0xCA), new Rectangle(Ui.S(30), 0, Width - Ui.S(36), Height), TextFormatFlags.Left);
    }
}

// Colours, fonts and shapes shared by every window (the same as EdgeSwipe and TQ Shelf).
static class Ui
{
    public static Color Back, Card, Border, Hover, Text, Muted, Track, Accent, Solid, OnAccent;   // Accent: text and highlights. Solid: anything filled in (team app's --accent-fill).
    public static float Scale = 1;

    // TQ Marketing colours, matching the team app. Always dark.
    static Ui()
    {
        Back = Color.FromArgb(0x0A, 0x0E, 0x0F);
        Card = Color.FromArgb(0x11, 0x18, 0x19);
        Border = Color.FromArgb(0x1E, 0x2B, 0x2D);
        Hover = Color.FromArgb(0x1C, 0x29, 0x2B);
        Text = Color.FromArgb(0xEE, 0xF5, 0xF4);
        Muted = Color.FromArgb(0x93, 0xA8, 0xA7);
        Track = Color.FromArgb(0x3A, 0x4E, 0x50);
        Accent = Color.FromArgb(0x2D, 0xD4, 0xBF);
        Solid = Color.FromArgb(0x14, 0xB8, 0xA6);
        OnAccent = Color.FromArgb(0x03, 0x24, 0x21);
    }

    public static int S(double v) { return (int)Math.Round(v * Scale); }
    // DM Sans, the team app's font, is carried inside the program so nothing needs installing.
    static readonly System.Drawing.Text.PrivateFontCollection fonts = new System.Drawing.Text.PrivateFontCollection();
    static FontFamily body, strong;
    static FontFamily LoadFont(string data, string name, string fallback)
    {
        try
        {
            byte[] b = Convert.FromBase64String(data);
            IntPtr p = Marshal.AllocCoTaskMem(b.Length);   // must stay allocated while the font is in use
            Marshal.Copy(b, 0, p, b.Length);
            fonts.AddMemoryFont(p, b.Length);
            Native.AddFont(p, b.Length);
            foreach (FontFamily f in fonts.Families) if (f.Name == name) return f;
        }
        catch (Exception) { }
        try { return new FontFamily(fallback); } catch (ArgumentException) { return FontFamily.GenericSansSerif; }
    }
    public static Font Font(float px, bool bold)
    {
        if (body == null)
        {
            body = LoadFont(DmSans.Regular, "DM Sans", "Segoe UI");
            strong = LoadFont(DmSans.SemiBold, "DM Sans SemiBold", "Segoe UI Semibold");
        }
        return new Font(bold ? strong : body, px * Scale, FontStyle.Regular, GraphicsUnit.Pixel);
    }
    public static Color Mix(Color a, Color b, float t)
    {
        t = Math.Max(0, Math.Min(1, t));
        return Color.FromArgb((int)(a.R + (b.R - a.R) * t), (int)(a.G + (b.G - a.G) * t), (int)(a.B + (b.B - a.B) * t));
    }
    public static void Smooth(Graphics g)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
    }
    public static GraphicsPath Round(float x, float y, float w, float h, float r)
    {
        GraphicsPath p = new GraphicsPath();
        float d = Math.Min(r * 2, Math.Min(w, h));
        p.AddArc(x, y, d, d, 180, 90);
        p.AddArc(x + w - d, y, d, d, 270, 90);
        p.AddArc(x + w - d, y + h - d, d, d, 0, 90);
        p.AddArc(x, y + h - d, d, d, 90, 90);
        p.CloseFigure();
        return p;
    }
    public static void Fill(Graphics g, Color c, float x, float y, float w, float h, float r)
    {
        if (w <= 0 || h <= 0) return;
        using (GraphicsPath p = Round(x, y, w, h, r)) using (SolidBrush b = new SolidBrush(c)) g.FillPath(b, p);
    }
    public static void Panel(Graphics g, float w, float h, float r)
    {
        float t = Math.Max(1, (float)Math.Floor(Scale));
        Fill(g, Border, 0, 0, w, h, r);
        Fill(g, Card, t, t, w - 2 * t, h - 2 * t, r - t);
    }
    public static void Write(Graphics g, string s, Font f, Color c, Rectangle r, TextFormatFlags align)
    {
        TextRenderer.DrawText(g, s, f, r, c, align | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
    }

    // App icon: the metallic F on a dark green glow, the same family as EdgeSwipe's S and TQ Shelf's box.
    static readonly int[] logoSizes = { 16, 20, 24, 32, 40, 48, 64, 256 };
    static readonly string[] logoData = {
        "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" };
    static readonly Dictionary<int, Bitmap> logos = new Dictionary<int, Bitmap>();
    public static void Logo(Graphics g, float x, float y, float n)
    {
        int pick = logoSizes.Length - 1;
        for (int i = 0; i < logoSizes.Length; i++) if (logoSizes[i] >= n - 0.5f) { pick = i; break; }
        Bitmap b;
        if (!logos.TryGetValue(pick, out b))
        {
            using (MemoryStream m = new MemoryStream(Convert.FromBase64String(logoData[pick]))) using (Image i = Image.FromStream(m)) b = new Bitmap(i);
            logos[pick] = b;
        }
        GraphicsState st = g.Save();
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.DrawImage(b, x, y, n, n);
        g.Restore(st);
    }
    public static Bitmap LogoBitmap(int n)
    {
        Bitmap b = new Bitmap(n, n, PixelFormat.Format32bppArgb);
        using (Graphics g = Graphics.FromImage(b)) Logo(g, 0, 0, n);   // drawn fresh at each size, so small icons stay sharp
        return b;
    }
    public static Icon LogoIcon(int n)
    {
        using (Bitmap b = LogoBitmap(n))
        {
            IntPtr h = b.GetHicon();
            using (Icon i = Icon.FromHandle(h)) { Icon copy = (Icon)i.Clone(); return copy; }
        }
    }
    public static void SaveIco(string file)
    {
        int[] sizes = { 16, 20, 24, 32, 40, 48, 256 };
        List<byte[]> images = new List<byte[]>();
        foreach (int n in sizes)
            using (Bitmap b = LogoBitmap(n)) using (MemoryStream m = new MemoryStream())
            {
                if (n == 256) b.Save(m, ImageFormat.Png);
                else
                {
                    BinaryWriter w = new BinaryWriter(m);
                    int mask = (n + 31) / 32 * 4 * n;
                    w.Write(40); w.Write(n); w.Write(n * 2); w.Write((short)1); w.Write((short)32);
                    w.Write(0); w.Write(n * n * 4 + mask); w.Write(0); w.Write(0); w.Write(0); w.Write(0);
                    for (int y = n - 1; y >= 0; y--) for (int x = 0; x < n; x++) w.Write(b.GetPixel(x, y).ToArgb());
                    w.Write(new byte[mask]);
                    w.Flush();
                }
                images.Add(m.ToArray());
            }
        using (BinaryWriter w = new BinaryWriter(File.Create(file)))
        {
            w.Write((short)0); w.Write((short)1); w.Write((short)sizes.Length);
            int at = 6 + 16 * sizes.Length;
            for (int i = 0; i < sizes.Length; i++)
            {
                byte n = (byte)(sizes[i] == 256 ? 0 : sizes[i]);
                w.Write(n); w.Write(n); w.Write((short)0); w.Write((short)1); w.Write((short)32);
                w.Write(images[i].Length); w.Write(at);
                at += images[i].Length;
            }
            foreach (byte[] b in images) w.Write(b);
        }
    }
}

// DM Sans, SIL Open Font License 1.1, Copyright 2014 The DM Sans Project Authors (https://github.com/googlefonts/dm-fonts).
// Cut down to Western European letters. Licence: https://openfontlicense.org
static class DmSans
{
    public const string Regular =
        "AAEAAAAOAIAAAwBgR0RFRhFvDroAAFbYAAAAukdQT1MF07X3AABXlAAALmBHU1VCIrQm/gAAhfQAAABeT1MvMmEa9XEAAAFoAAAAYGNtYXBJpeq4AAAHUAAAAyhnYXNwAAAAEAAAVtAAAAAIZ2x5Zsw0M7UAAA1AAABFPGhlYWQqzd9dAAAA7AAAADZoaGVhB8YDLAAAASQAAAAkaG10eKw5OW0AAAHIAAAFiGxvY2GyNqEHAAAKeAAAAsZtYXhwAXEAtwAAAUgAAAAgbmFtZWM0itMAAFJ8AAAENHBvc3T/nwAyAABWsAAAACAAAQAAAAQBBhvf36hfDzz1AAMD6AAAAADgeSBwAAAAAOdXekH/wv78BCEDxwAAAAYAAgAAAAAAAAABAAAD4P7KAAAEWv/C/qUEIQABAAAAAAAAAAAAAAAAAAABYgABAAABYgBVAAYAYAAFAAEAAAAAAAAAAAAAAAAAAwABAAQCJwGQAAUAAAKKAlgAAABLAooCWAAAAV4AMgEvAAAAAAAAAAAAAAAAgAAABwAAAAoAAAAAAAAAAEdPT0cAwAAgISID4P7KAAAD9AE2AAAAkwAAAAAB+AK8AAAAIAAYAicASwKYAB4CmAAeApgAHgKYAB4CmAAeApgAHgKYAB4CmAAeApgAHgKYAB4DkAAeAlsASwLNADACzQAwAs0AMALNADACzQAwArAASwKwAEsCxQAIAsUACAI1AEsCNQBLAjUASwI1AEsCNQBLAjUASwI1AEsCNQBLAjUASwI1AEsCFwBLAvYAMAL2ADAC9gAwAvYAMAKpAEsC7QAoAOoASwK3AEsA6gAKAOr/6QDq/+wA6v/0AOoAQwDqAAoA6v/HAOr/4QDq/+gB9QAcAkgASwJIAEsCDwBLAg8AEAIPAEsCDwBLAg8ASwIpABQDSQBLArMASwKzAEsCswBLArMASwKzAEsCswBLAwYAMAMGADADBgAwAwYAMAMGADADBgAwAwYAMAMG" +
        "ADADCAAiAwYAMARaADACRABLAkQASwMGADACUgBLAlIASwJSAEsCUgBLAkQALQJEAC0CRAAtAkQALQIxAB4CMQAeAjEAHgKPAEQCjwBEAo8ARAKPAEQCjwBEAo8ARAKPAEQCjwBEAo8ARAKPAEQCjwBEAp0AFgPIABsDyAAbAlsAJgJEABQCRAAUAkQAFAJEABQCHQAtAh0ALQIdAC0CHQAtAiAAMwIgADMCIAAzAiAAMwIgADMCIAAzAiAAMwIgADMCIAAzAiAAMwOSADMCcgBGAjwAMQI8ADECPAAxAjwAMQI8ADECcwAxAsUAMQKjADECawAxAjgAMQI4ADECOAAxAjgAMQI4ADECOAAxAjgAMQI4ADECOAAxAjgAMQFUABUCLgAmAi4AJgIuACYCLgAmAj8ARgJuACgA8AA+AN8ARgDfAAUA3//kAN//5wDf/+8A3wAFAN//wgDf/9wA3//ZAb8APgDz/+UB+ABGAfgARgDfAEYA3wAFATIARgDfAEABZgBGAPsACQN7AEYCPgBGAj4ARgI+AEYCPgBGAj4ARgI+AEYCUQAxAlEAMQJRADECUQAxAlEAMQJRADECUQAxAlEAMQJVACgCUQAxA9MAMQJyAEYCcgBGAnMAMQFyAEYBcgBGAXIARgFyAEEB9gArAfYAKwH2ACsB9gArApMARwGIACIBiAAiAYgAIgI9AD0CPQA9Aj0APQI9AD0CPQA9Aj0APQI9AD0CPQA9Aj0APQI9AD0CPQA9Ag8AGAL7ABgC+wAYAfAAFAIsABUCLAAVAiwAFQIsABUBygAkAcoAJAHKACQBygAkAjMAFQIzABUB3gAzAcoAMQKsADABOAAgAkAAQAJPADMCXwAlAmIAQQJ0ADcCFgAbAmAAQAJ0AD8Br//oAukAHALCABwDLAAaAMwAHAFKACEBSgAaAUEAFQEKAAABCgAAAMYAKgC2AAQAygAqAOMAGAI2ACoA+gBEAPoARAIMACMCDAAt" +
        "AMYAKgFoADwB4AA+AyQALgGIABwBiAAcAh0ASAKdAEgDaQBIApQASAF1ADABdQAmAasAVAGrADQBOgBLAToAPAC8AAQBXAAEAW8AHgFvAB4A0gAeANIAHgHEACwBxAAyASMAJgCfACYD7QBMAt4AKgJLACUCSgAtAxoAMwH4ADQDBAAbAVcAJwDqAEsA6gBLAhMAKQIUACoCPAAxAhUAQQJEAC0DAwAXAlkALgJaAB8CJgAuAiYATQImAFoCJgBMAiYASwImAGMCJgBkAiYAJQImADoCJv/2Am4AJgJIAEYDEgApAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABMgAYANUAAADVAAABMwAQAX0AEADkAAAAwQAAAAAAAgAAAAMAAAAUAAMAAQAAABQABAMUAAAAKgAgAAQACgAvADkAfgCsAQcBGwEjATMBNwFIAVsBZQF+IBQgGiAeICIgJiCsISL//wAAACAAMAA6AKAArgEKAR4BJgE2ATkBSgFeAWggEyAYIBwgICAmIKwhIv//AAAAuAAAAAAAAAAAAAAAAAAAAAAAAAAAAADg+QAAAAAAAODa4ILgAwABACoAAABGAM4A5gGYAboBxAHeAeAB/gIgAi4AAAJYAlwCYAAAAAAAAAAAAPoBAQEdAQgBLQE9ASABHgEPARABBwExAP0BCwD8AQkA/gD/ATcBNQE2AQMBHwABAAwADQASABYAIAAhACUAJwAyADMANQA7ADwAQgBNAE8AUABUAFgAWwBmAGcAaQBqAG4BEwEKARQBOwEOAVwAcgB9AH4AgwCHAJEAkgCWAJgAowCkAKYArACtALMAvgDAAMEAxQDKAM0A2ADZANsA3ADgAREBJwESATkA+wEC" +
        "ASsBLwEsATABKAEiAVsBIwDmARsBOgEkAV8BJgE4APcA+AFdATwBIQEFAWAA9gDnARwA9ADzAPUBBAAGAAIABAAKAAUACQALABAAHQAXABoAGwAuACkAKwAsABUAQABHAEMARQBLAEYBMwBKAGAAXABeAF8AawBOAMkAdwBzAHUAewB2AHoAfACBAI4AiACLAIwAngCaAJwAnQCGALEAuAC0ALYAvAC3ATQAuwDSAM4A0ADRAN0AvwDfAAcAeAADAHQACAB5AA4AfwARAIIADwCAABMAhAAUAIUAHgCPABgAiQAcAI0AHwCQABkAigAiAJMAJACVACMAlAAmAJcAMQChAC8AnwAqAJsAMACgAC0AmQAoAKIANAClADYApwA4AKkANwCoADkAqgA6AKsAPQCuAD8AsAA+AK8AQQCyAEkAugBEALUASAC5AEwAvQBRAMIAUwDEAFIAwwBVAMYAVwDIAFYAxwBaAMwAWQDLAGUA1wBiANQAXQDPAGQA1gBhANMAYwDVAGgA2gBsAN4AbQBvAOEAcQDjAHAA4gEZARoBFQEXARgBFgEpASoBBgAAAAAAGwAnADMAPwBLAFcAYwBvAHsAhwCrAOIBEAEcASgBNAFAAWMBbwF3AaIBuAHEAdAB3AHoAfQCAAIMAhcCIwI3Am0CeQKFApECqwLMAtgC5ALvAvoDBQMQAxsDJgMxAzwDRwNmA4EDjQOcA6cDswO/A8sD4gP+BBUEIQQtBDkERQRoBJoEpgSyBL4EygTWBOIE7gUoBTQFdwWaBb4F+AYjBi8GOwZHBpAGnAaoBrQGxQbRBt0HAQcNBxkHJQcxBz0HSQdVB2EHbQd5B40Hqwe3B9MH6Qf1CAEIDQgjCC8IOwhHCIwImAikCLAIvAjICNMI3wjrCPYJYQmZCcoJ1gniCe4J+goyCj4KfQrCCvoLBgsSCx4LKgs2C0ILTgtZC2ULggvyC/4MCgwWDDoMZQyBDI0MmAyjDK4MuQzE" +
        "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" +
        "/9sAs//jALT/4wC1/+MAtv/jALf/4wC4/+MAuf/jALr/4wC8/+MAvf/jAMD/4wDs/8cA7f/vAPD/9AD8/7oA/f+tAQD/ugEJ/7EBDv+zARD/4gEf/9EBIP/ZATH/7wAYAAH/zwAC/88AA//PAAT/zwAF/88ABv/PAAf/zwAI/88ACf/PAAr/zwBY/7YAWf+2AFr/tgBm/88AZ//YAGj/2ABp/7oAav+7AGv/uwBs/7sAbf+7APz/xwEA/8cBEP/ZAAQA7P/jAO3/7ADw/+8BMf/vABgAMv+tALv/pgC+/84A2P/EANv/0QDo/9sA6v/tAOv/6gDs/8QA8P/eAPH/7wD9/7AA///NAQL/0QEDABQBBP+fAQn/wwEKAAQBDv/EARH/4gEf/58BIP/OATH/xQEz/8QAAgEJ/+IBDv/YABUAMv/EANj/7wDo/9kA6v/mAOv/7wDs/6oA7f/mAO7/3gDvABQA8P/dAPH/5AD9/7kA/v/iAQL/4QEJ/7EBCgAGAQ7/nQEf/6UBIP/EATH/xwEz/7sAFgAy/9gASv/sALv/zQDY/+8A6P/YAOr/5gDr/+oA7P/OAO3/3gDu/9gA8P/YAPH/4wD9/8QA///hAQL/4gEJ/8QBDv+6ARH/4gEf/7ABIP/OATH/xwEz/9UAYAAN/9EADv/RAA//0QAQ/9EAEf/RACH/0QAi/9EAJP/RAEL/0QBD/9EARP/RAEX/0QBG/9EAR//RAEj/0QBJ/9EAS//RAEz/0QBP/9EAcv/rAHP/6wB0/+sAdf/rAHb/6wB3/+sAeP/rAHn/6wB6/+sAe//rAHz/6wB+/+EAf//hAID/4QCB/+EAgv/hAIP/4QCE/+EAhf/hAIb/4QCH/+EAiP/hAIn/4QCK/+EAi//hAIz/4QCN/+EAjv/hAI//4QCQ/+EAkgAAAJMAAACUAAAAlQAAALP/4QC0/+EAtf/hALb/4QC3/+EAuP/hALn/4QC6/+EAvP/hAL3/4QDA" +
        "/+EAxf/vAMb/7wDH/+8AyP/vAM3/6QDO/+kAz//pAND/6QDR/+kA0v/pANP/6QDU/+kA1f/pANb/6QDX/+kA2P/iANn/4gDa/+IA3P/rAN3/6wDe/+sA3//rAOj/1wDr/+wA7P/OAO3/1wDu/9kA8P/YAPH/2AED/+sBH//mATP/2QAXADL/rwBK/88A2P/WAOj/2ADq/+YA6//RAOz/tgDt/9EA7v/PAPD/zwDx/9kA/f/AAP7/4QD//9wBAv/hAQT/pwEJ/8MBDv+6ARH/zgEf/5IBIP+6ATH/uQEz/8QABQB9AAAA2P/tAO//5gEH/98BCv/XAAYA2P/wAO//7wED/+IBB//pAQr/1QEQ//wANQBy/+wAc//sAHT/7AB1/+wAdv/sAHf/7AB4/+wAef/sAHr/7AB7/+wAfP/sAH7/7AB//+wAgP/sAIH/7ACC/+wAg//sAIT/7ACF/+wAhv/sAIf/7ACI/+wAif/sAIr/7ACL/+wAjP/sAI3/7ACO/+wAj//sAJD/7ACS/9gAk//YAJT/2ACV/9gAs//sALT/7AC1/+wAtv/sALf/7AC4/+wAuf/sALr/7AC8/+wAvf/sAMD/7ADF/+0Axv/tAMf/7QDI/+0A7P/sAPz/4gEA/+IBH//bAAMAowAUANgAAwEKAAAAHgB+AAAAfwAAAIAAAACBAAAAggAAAIMAAACEAAAAhQAAAIYAAACHAAAAiAAAAIkAAACKAAAAiwAAAIwAAACNAAAAjgAAAI8AAACQAAAAswAAALQAAAC1AAAAtgAAALcAAAC4AAAAuQAAALoAAAC8AAAAvQAAAMAAAAACAJgAAADF/+MAAQDF/+MAAwDY//YBB//pAQr/2AABANj/6gAGANj/7ADb/+kA7//ZAQP/7AEH/+kBCv/NAAsA2P/nANv/6wDp/9gA7/+7APH/7wED/+IBB//eAQn/9QEK/7EBEP/XARL/zgACAKMAGgEK/9kABgC7/+0AxQAA" +
        "AOoABwDrAAMA/f/hAP4AEQAMANj/5QDc/+sA3f/rAN7/6wDf/+sA6f/vAO//0QDx/+wBA//jAQf/2wEK/84BEP/9AAgA2P/lAOn/7wDv/9EA8f/sAQP/4wEH/9sBCv/OARD//QAlAH7/9AB///QAgP/0AIH/9ACC//QAg//0AIT/9ACF//QAhv/0AIf/9ACI//QAif/0AIr/9ACL//QAjP/0AI3/9ACO//QAj//0AJD/9ACz//QAtP/0ALX/9AC2//QAt//0ALj/9AC5//QAuv/0ALz/9AC9//QAwP/0ANj/zwDc/9IA3f/SAN7/0gDf/9IA7//ZAQf/xAACAOoAHgD9ADQAPgBy/+cAc//nAHT/5wB1/+cAdv/nAHf/5wB4/+cAef/nAHr/5wB7/+cAfP/nAH7/5wB//+cAgP/nAIH/5wCC/+cAg//nAIT/5wCF/+cAhv/nAIf/5wCI/+cAif/nAIr/5wCL/+cAjP/nAI3/5wCO/+cAj//nAJD/5wCRABQAkv/rAJP/6wCU/+sAlf/rALP/5wC0/+cAtf/nALb/5wC3/+cAuP/nALn/5wC6/+cAu//qALz/5wC9/+cAwP/nAMX/5gDG/+YAx//mAMj/5gDKAAMAywADAMwAAwDqAAMA7P/sAPz/2AD9/84BAP/YAQT/0QEf/88BIP/tAAUA7P/vAPD/7wD9/+IBBP/mAR//2AApAHL//QBz//0AdP/9AHX//QB2//0Ad//9AHj//QB5//0Aev/9AHv//QB8//0Afv/rAH//6wCA/+sAgf/rAIL/6wCD/+sAhP/rAIX/6wCG/+sAh//rAIj/6wCJ/+sAiv/rAIv/6wCM/+sAjf/rAI7/6wCP/+sAkP/rALP/6wC0/+sAtf/rALb/6wC3/+sAuP/rALn/6wC6/+sAvP/rAL3/6wDA/+sACQC7/9cA7P/iAO8ABAD9/8MBBP/FAQn/2AEf/8UBIP/9ATP/7wABAOz/5gAfAAH/2AAC" +
        "/9gAA//YAAT/2AAF/9gABv/YAAf/2AAI/9gACf/YAAr/2AAL/9IAWP/bAFn/2wBa/9sAZv/ZAGf/2ABo/9gAaf/XAGr/2ABr/9gAbP/YAG3/2ADq//YA7//yAPz/2AD9/+IBAP/YAQn/2AEK/9kBDv/EARD/2QBHAA3/9gAO//YAD//2ABD/9gAR//YAIf/2ACL/9gAk//YAQv/2AEP/9gBE//YARf/2AEb/9gBH//YASP/2AEn/9gBL//YATP/2AE//9gBY/+oAWf/qAFr/6gBm/94AZ//mAGj/5gBq/9UAa//VAGz/1QBt/9UAfv/vAH//7wCA/+8Agf/vAIL/7wCD/+8AhP/vAIX/7wCG/+8Ah//vAIj/7wCJ/+8Aiv/vAIv/7wCM/+8Ajf/vAI7/7wCP/+8AkP/vAJEAAwCz/+8AtP/vALX/7wC2/+8At//vALj/7wC5/+8Auv/vALz/7wC9/+8AwP/vANgAAwDbAAMA6P/2AOz/7wDv/+8A8P/vAPH/9gEIAAQBMf/mATP/7wE0/+YAHgAB/9gAAv/YAAP/2AAE/9gABf/YAAb/2AAH/9gACP/YAAn/2AAK/9gAC//jAFj/3gBZ/94AWv/eAGb/2wBn/+IAaP/iAGn/2ABq/88Aa//PAGz/zwBt/88A6f/vAO//7wDx/+MBB//sAQn/0QEK/9kBH//jAT3/7wARAFj/2ABZ/9gAWv/YAGb/2wBn/+sAaP/rAGr/4gBr/+IAbP/iAG3/4gDc/+sA3f/rAN7/6wDf/+sBB//VASAAJwE9//wALAAB/9UAAv/VAAP/1QAE/9UABf/VAAb/1QAH/9UACP/VAAn/1QAK/9UAC//eAFj/7wBZ/+8AWv/vAGb/3gBn/94AaP/eAGn/2ABq/9IAa//SAGz/0gBt/9IAkv/9AJP//QCU//0Alf/9ANn/7wDa/+8A3P/vAN3/7wDe/+8A3//vAOr/7wDv/+8A8f/jAQf/4QEIAAQBCf/i" +
        "AQ7/zwEY/+sBGv/rAR3/7wEe/+8BH//mACcAAf/ZAAL/2QAD/9kABP/ZAAX/2QAG/9kAB//ZAAj/2QAJ/9kACv/ZAAv/0QBY/94AWf/eAFr/3gBm/94AZ//YAGj/2ABp/9AAav/FAGv/xQBs/8UAbf/FAJL/7wCT/+8AlP/vAJX/7wDq/+YA7f/sAO//5gDx/+wA/P/ZAQD/2QEH/+EBCf/ZAQr/5QEO/9gBEP/iAR//5gE9/+8AfwAB/6kAAv+pAAP/qQAE/6kABf+pAAb/qQAH/6kACP+pAAn/qQAK/6kADf/mAA7/5gAP/+YAEP/mABH/5gAh/+YAIv/mACT/5gAy/9gAQv/mAEP/5gBE/+YARf/mAEb/5gBH/+YASP/mAEn/5gBK/+UAS//mAEz/5gBP/+YAZgAUAGcAAwBoAAMAcv/eAHP/3gB0/94Adf/eAHb/3gB3/94AeP/eAHn/3gB6/94Ae//eAHz/3gB+/8UAf//FAID/xQCB/8UAgv/FAIP/xQCE/8UAhf/FAIb/xQCH/8UAiP/FAIn/xQCK/8UAi//FAIz/xQCN/8UAjv/FAI//xQCQ/8UAkQADAJL/1ACT/9QAlP/UAJX/1ACZ/+YArP/mAK3/5gCu/+YAr//mALD/5gCx/+YAs//FALT/xQC1/8UAtv/FALf/xQC4/8UAuf/FALr/xQC8/8UAvf/FAL7/3gDA/8UAwf/mAML/5gDD/+YAxP/mAMX/wQDG/8EAx//BAMj/wQDo//IA6QAEAOr/5gDr/+YA7P/FAO3/4wDu/+YA8P/vAPH/5gD8/8QA/f/OAP//2wEA/8QBBP++AQn/qQEL/94BDP/eAQ3/3gEO/8cBFf/EARb/xAEb/88BHQAeAR4AHgEf/5kBIP/RASv/2QEx/+YBM//mATT/3gE3/9sAJAAB/+IAAv/iAAP/4gAE/+IABf/iAAb/4gAH/+IACP/iAAn/4gAK/+IAC//jAFj/3gBZ/94AWv/e" +
        "AGb/3QBn/9gAaP/YAGn/2ABq/88Aa//PAGz/zwBt/88A2f/vANr/7wDp/+wA6v/vAO//5gDx/+MBB//iAQn/3gEK/9kBDv/VARD/1wEY/+wBGv/sAR//5gAiAAH/0AAC/9AAA//QAAT/0AAF/9AABv/QAAf/0AAI/9AACf/QAAr/0AAL/88AOgAXAFj/3gBZ/94AWv/eAGb/4gBn/9kAaP/ZAGn/zQBq/84Aa//OAGz/zgBt/84A6f/vAOr/7wDr/+8A7//mAPD/7wD8/+IBAP/iAQn/zgEK/+IBDv/OARD/3wApAA3/7AAO/+wAD//sABD/7AAR/+wAIf/sACL/7AAk/+wAQv/sAEP/7ABE/+wARf/sAEb/7ABH/+wASP/sAEn/7ABL/+wATP/sAE//7ABY/7AAWf+wAFr/sABm/7kAZ//NAGj/zQBq/7YAa/+2AGz/tgBt/7YAyv/iAMv/4gDM/+IA2P/PANn/4gDa/+IA3P/NAN3/zQDe/80A3//NAQr/ywE9/9QABQBm/+IAav/hAGv/4QBs/+EAbf/hAAcAWP/PAFn/zwBa/88Aav/9AGv//QBs//0Abf/9AAoA2P/YAOj/2ADp/+kA7v/iAO//4gDx/+IBA//ZAQr/xAER/84BN//EAAEBB//6AAoAWP/RAFn/0QBa/9EAZv/hAGf/4gBo/+IAav/hAGv/4QBs/+EAbf/hABgAAf+6AAL/ugAD/7oABP+6AAX/ugAG/7oAB/+6AAj/ugAJ/7oACv+6AAv/nQAy/88Aaf/sAPz/pQD9/7oBAP+lAQT/kgEJ/7kBDv+mARD/ygEV/9gBFv/YARwAAAEf/8cAMgBY/8UAWf/FAFr/xQBq/8UAa//FAGz/xQBt/8UAfv/sAH//7ACA/+wAgf/sAIL/7ACD/+wAhP/sAIX/7ACG/+wAh//sAIj/7ACJ/+wAiv/sAIv/7ACM/+wAjf/sAI7/7ACP/+wAkP/sALP/7AC0/+wAtf/s" +
        "ALb/7AC3/+wAuP/sALn/7AC6/+wAvP/sAL3/7ADA/+wA2P/mAOAAFADhABQA4gAUAOMAFADu/9kA7//mAPH/5gED/9kBCv/hARUAJwEWACcBPf/oAEMAAf+lAAL/pQAD/6UABP+lAAX/pQAG/6UAB/+lAAj/pQAJ/6UACv+lAAv/jwAy/7sAcv/yAHP/8gB0//IAdf/yAHb/8gB3//IAeP/yAHn/8gB6//IAe//yAHz/8gB+/+kAf//pAID/6QCB/+kAgv/pAIP/6QCE/+kAhf/pAIb/6QCH/+kAiP/pAIn/6QCK/+kAi//pAIz/6QCN/+kAjv/pAI//6QCQ/+kAs//pALT/6QC1/+kAtv/pALf/6QC4/+kAuf/pALr/6QC8/+kAvf/pAMD/6QDF/+MAxv/jAMf/4wDI/+MA7P+cAO3/3wDu/+EA8P/iAQH/+gEE/6YBCf+YAQ7/oAEf/80BIP/XAJwADAA5AA3/4gAO/+IAD//iABD/4gAR/+IAEgA5ABMAOQAWADkAFwA5ABgAOQAZADkAGgA5ABsAOQAcADkAHQA5AB4AOQAfADkAIAA5ACH/4gAi/+IAJP/iACUAOQAnADkAKQA5ACoAOQArADwALAArAC0AOQAuADkALwA/ADEAOQAy/9gAMwA5ADQAOQA1ADkANgA5ADcAOQA4ADkAOQA5ADsAOQA8ADkAPQA5AD4AOQBAADkAQv/iAEP/4gBE/+IARf/iAEb/4gBH/+IASP/iAEn/4gBK/+IAS//iAEz/4gBNADkATgA5AE//4gBQADkAUQA5AFIAOQBYABQAWQAUAFoAFABmAB4AZwADAGgAAwBqABUAawAVAGwAFQBtABUAcv/NAHP/zQB0/80Adf/NAHb/zQB3/80AeP/NAHn/zQB6/80Ae//NAHz/zQB+/9EAf//RAID/0QCB/9EAgv/RAIP/0QCE/9EAhf/RAIb/0QCH/9EAiP/RAIn/0QCK/9EAi//RAIz/0QCN" +
        "/9EAjv/RAI//0QCQ/9EAkv/fAJP/3wCU/98Alf/fAJn/7gCs/+4Arf/uAK7/7gCv/+4AsP/uALH/7gCz/9EAtP/RALX/0QC2/9EAt//RALj/0QC5/9EAuv/RALz/0QC9/9EAwP/RAMH/7gDC/+4Aw//uAMT/7gDF/+IAxv/iAMf/4gDI/+IA6P/sAOv/2QDs/7sA7f/iAO7/4wDw/94A8f/ZAPz/igD9/8QBAP+KAQT/wwEH//oBCf+IAQv/wAEM/8ABDf/AAQ7/awEV/6cBFv+nAR//oAEg/84BJwA5ASgAOQEx/8cATwAN/+8ADv/vAA//7wAQ/+8AEf/vACH/7wAi/+8AJP/vAEL/7wBD/+8ARP/vAEX/7wBG/+8AR//vAEj/7wBJ/+8AS//vAEz/7wBP/+8AWP/5AFn/+QBa//kAZv/EAGf/xwBo/8cAav+6AGv/ugBs/7oAbf+6AH7/8gB///IAgP/yAIH/8gCC//IAg//yAIT/8gCF//IAhv/yAIf/8gCI//IAif/yAIr/8gCL//IAjP/yAI3/8gCO//IAj//yAJD/8gCz//IAtP/yALX/8gC2//IAt//yALj/8gC5//IAuv/yALz/8gC9//IAwP/yAOj/4wDu/+EA7//mAPD/2QDx/+IA/QA5AQP/4gEK/3cBC//iAQz/4gEN/+IBDgApARUALwEWAC8BF/+zARj/ugEZ/7MBGv+6AR3/pQEe/6UAAwDv/8UBCf/PAQr/zwA1AA3/1QAO/9UAD//VABD/1QAR/9UAIf/VACL/1QAk/9UAQv/VAEP/1QBE/9UARf/VAEb/1QBH/9UASP/VAEn/1QBL/9UATP/VAE//1QBY/8QAWf/EAFr/xABb/9gAXP/YAF3/2ABe/9gAX//YAGD/2ABh/9gAYv/YAGP/2ABk/9gAZf/YAGb/nQBn/7oAaP+6AGr/ugBr/7oAbP+6AG3/ugCjAAgA6P/EAOn/zQDs/80A7f/VAO7/sQDv" +
        "/94A8P/VAPH/ugED/88BB/+gAQr/WgEg/9gAVAAB/94AAv/eAAP/3gAE/94ABf/eAAb/3gAH/94ACP/eAAn/3gAK/94ADf+9AA7/vQAP/70AEP+9ABH/vQAh/70AIv+9ACT/vQBC/70AQ/+9AET/vQBF/70ARv+9AEf/vQBI/70ASf+9AEv/vQBM/70AT/+9AHL/1wBz/9cAdP/XAHX/1wB2/9cAd//XAHj/1wB5/9cAev/XAHv/1wB8/9cAfv/XAH//1wCA/9cAgf/XAIL/1wCD/9cAhP/XAIX/1wCG/9cAh//XAIj/1wCJ/9cAiv/XAIv/1wCM/9cAjf/XAI7/1wCP/9cAkP/XALP/1wC0/9cAtf/XALb/1wC3/9cAuP/XALn/1wC6/9cAvP/XAL3/1wDA/9cAxf/sAMb/7ADH/+wAyP/sAMr/7wDL/+8AzP/vAOj/2QDs/9kA7v/iAPD/1wDx/+EBH//ZASD/2AAxAA3/4QAO/+EAD//hABD/4QAR/+EAIf/hACL/4QAk/+EAQv/hAEP/4QBE/+EARf/hAEb/4QBH/+EASP/hAEn/4QBL/+EATP/hAE//4QB+/84Af//OAID/zgCB/84Agv/OAIP/zgCE/84Ahf/OAIb/zgCH/84AiP/OAIn/zgCK/84Ai//OAIz/zgCN/84Ajv/OAI//zgCQ/84As//OALT/zgC1/84Atv/OALf/zgC4/84Auf/OALr/zgC8/84Avf/OAMD/zgAXAAH/xwAC/8cAA//HAAT/xwAF/8cABv/HAAf/xwAI/8cACf/HAAr/xwAL/70AWP/iAFn/4gBa/+IAZ//iAGj/4gBq/84Aa//OAGz/zgBt/84A/P/OAP3/4QEA/84AAgED//0BCv+vAAcAMv+wAOz/ugDt/+EA8P/vAQT/rwEJ/5wBH/+nAAcAMv++AOz/3ADt/9cA8P/YAQn/iQEf/5wBIP/NAAEA7//ZAAUAMv+6AOz/ywDt/+IA7wAe" +
        "AR//sAAwAAH/0wAC/9MAA//TAAT/0wAF/9MABv/TAAf/0wAI/9MACf/TAAr/0wAL/8QAWP/HAFn/xwBa/8cAZv/EAGf/1wBo/9cAaf/HAGr/pwBr/6cAbP+nAG3/pwDZ/+8A2v/vANz/7ADd/+wA3v/sAN//7ADp//8A6v/bAOv/7ADs/+8A7//AAPD/5gD8/+IA/f/fAQD/4gED/+IBB//fAQn/zgEK/84BDv/EARD/uwEd/88BHv/PATb/zwE3/+IBPf/YAC8ADf/9AA7//QAP//0AEP/9ABH//QAh//0AIv/9ACT//QBC//0AQ//9AET//QBF//0ARv/9AEf//QBI//0ASf/9AEv//QBM//0AT//9AFj/1QBZ/9UAWv/VAGb/zQBn/+EAaP/hAGr/wwBr/8MAbP/DAG3/wwDY//0A2f/9ANr//QDc//0A3f/9AN7//QDf//0A7P/8AO//5gDx/+wBA//YAQf/2gEK/9UBGP/4ARr/+AEd/9IBHv/SAT3/6QACAGn/7AEQ/+IAAQDvABUAFgAB/9sAAv/bAAP/2wAE/9sABf/bAAb/2wAH/9sACP/bAAn/2wAK/9sAWP/FAFn/xQBa/8UAZv/HAGf/xwBo/8cAav+5AGv/uQBs/7kAbf+5AO//zAEJ/9EAGwAB/+sAAv/rAAP/6wAE/+sABf/rAAb/6wAH/+sACP/rAAn/6wAK/+sAC//MAFj/xABZ/8QAWv/EAGb/uwBn/9UAaP/VAGn/2QBq/8QAa//EAGz/xABt/8QA3P/vAN3/7wDe/+8A3//vAO//3gACAOn/5gDv/94ABQDv/9gA/P/EAQD/xAEQ/8UBH/+9AAIBEP/YAR//2AACCAgABAAACNIJ/AAiAB4AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/+wAAAAA" +
        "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";
    public const string SemiBold =
        "AAEAAAAOAIAAAwBgR0RFRhGaDroAAFbIAAAAukdQT1MG0r45AABXhAAALmBHU1VCIrQm/gAAheQAAABeT1MvMmHi9YoAAAFoAAAAYGNtYXBJpeq4AAAHUAAAAyhnYXNwAAAAEAAAVsAAAAAIZ2x5ZiK7j9AAAA1AAABFNGhlYWQqyN+SAAAA7AAAADZoaGVhB8EDCwAAASQAAAAkaG10eM0vN9kAAAHIAAAFiGxvY2Gv7p7BAAAKeAAAAsZtYXhwAXEAtwAAAUgAAAAgbmFtZWKziX8AAFJ0AAAELHBvc3T/nwAyAABWoAAAACAAAQAAAAQBBi6nIVhfDzz1AAMD6AAAAADgeSBwAAAAAOdXenf/xv70BBgDzgAAAAYAAgAAAAAAAAABAAAD4P7KAAAET//G/o8EGAABAAAAAAAAAAAAAAAAAAABYgABAAABYgBVAAYAYAAFAAEAAAAAAAAAAAAAAAAAAwABAAQCQAJYAAUAAAKKAlgAAABLAooCWAAAAV4AMgEvAAAAAAAAAAAAAAAAgAAABwAAAAoAAAAAAAAAAEdPT0cAwAAgISID4P7KAAAD9AE2AAAAkwAAAAAB+AK8AAAAIAAYAh4ARwK4ABkCuAAZArgAGQK4ABkCuAAZArgAGQK4ABkCuAAZArgAGQK4ABkDpwAZAnQARwLcAC4C3AAuAtwALgLcAC4C3AAuAr0ARwK9AEcCzAAGAswABgJCAEcCQgBHAkIARwJCAEcCQgBHAkIARwJCAEcCQgBHAkIARwJCAEcCJgBHAwQALgMEAC4DBAAuAwQALgLAAEcC/gAgAQUARwLxAEcBBQAQAQX/6gEF//IBBf/vAQUARwEFABABBf/KAQX/7AEF/90CEQAdAnkARwJ5AEcCJQBHAiUAFgIlAEcCJQBHAiUARwI+ABYDaQBHAs4ARwLOAEcCzgBHAs4ARwLOAEcCzgBHAw0ALgMNAC4DDQAuAw0ALgMNAC4DDQAuAw0ALgMN" +
        "AC4DCQAcAw0ALgRPAC4CXABHAlwARwMNAC4CbABHAmwARwJsAEcCbABHAlUALQJVAC0CVQAtAlUALQJLABwCSwAcAksAHAKkAEACpABAAqQAQAKkAEACpABAAqQAQAKkAEACpABAAqQAQAKkAEACpABAArcAEQPrABoD6wAaAooAIQJqABACagAQAmoAEAJqABACNwAwAjcAMAI3ADACNwAwAj4AMwI+ADMCPgAzAj4AMwI+ADMCPgAzAj4AMwI+ADMCPgAzAj4AMwOnADMChgBDAlQAMgJUADICVAAyAlQAMgJUADIChgAyAukAMgKqADICegAyAlAAMgJQADICUAAyAlAAMgJQADICUAAyAlAAMgJQADICUAAyAlAAMgFqABQCSQAqAkkAKgJJACoCSQAqAl0AQwKAAB0BCAA4AP4AQwD+AA0A/v/nAP7/7wD+/+wA/gANAP7/xgD+/+kA/v/UAe8AOAEJ/+MCLABDAiwAQwD+AEMA/gANAWAAQwD+AEMBrABDARoACgOeAEMCXABDAlwAQwJcAEMCXABDAlwAQwJWAEMCXQAyAl0AMgJdADICXQAyAl0AMgJdADICXQAyAl0AMgJTACACXQAyA9EAMgKGAEMChgBDAoYAMgGNAEMBjQBDAY0AQwGNAEMCCwAoAgsAKAILACgCCwAoArgARAGlACABpQAgAaUAIAJcADwCXAA8AlwAPAJcADwCXAA8AlwAPAJcADwCXAA8AlwAPAJcADwCXAA8AioAEwMjABMDIwATAiUAFAJOABQCTgAUAk4AFAJOABQB4QAiAeEAIgHhACIB4QAiAlQAFAJoABQB8gAzAd4AMgK6AC4BXAAfAkEANgJXADECfgArAmoAQQJ5ADMCGAAcAnEAPQJ5ADwB6f/2A0QAGQMfABkDewAVAOQAGQFgACEBXAAVAVUAGQD0AAAA9AAAAOwAKwDjABEA7wArAQcAHQKMACsBIwBGASMARgIWACECFgAq" +
        "AOwAKwF7ADkB9wBEA0kAJAGhABgBoQAYAjUASwKwAEwDiQBMAsIATAGLAC4BiwAhAcoAVgHKADwBZgBHAWYAOADrABEBpwARAawAHgGsAB4A8gAeAPIAHgHvACoB7wAyAVgAJwC6ACcECgBMAv8AKQJ5ACECYAAtAxQALgH8AC8DMgAbAWUAJgEFAEcBBQBHAkYALQJGAC0CVAAyAigAPwJVAC0DEAAWAmwAKgJ8ABkCOwAtAjsATgI7AFgCOwBKAjsASwI7AGACOwBgAjsAKAI7ACYCO//3ApUAJAJlAEMDZAAqAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABSQARAOQAAADkAAABOgANAYsADQD/AAAA1wAAAAAAAgAAAAMAAAAUAAMAAQAAABQABAMUAAAAKgAgAAQACgAvADkAfgCsAQcBGwEjATMBNwFIAVsBZQF+IBQgGiAeICIgJiCsISL//wAAACAAMAA6AKAArgEKAR4BJgE2ATkBSgFeAWggEyAYIBwgICAmIKwhIv//AAAAuAAAAAAAAAAAAAAAAAAAAAAAAAAAAADg+QAAAAAAAODa4ILgAwABACoAAABGAM4A5gGYAboBxAHeAeAB/gIgAi4AAAJYAlwCYAAAAAAAAAAAAPoBAQEdAQgBLQE9ASABHgEPARABBwExAP0BCwD8AQkA/gD/ATcBNQE2AQMBHwABAAwADQASABYAIAAhACUAJwAyADMANQA7ADwAQgBNAE8AUABUAFgAWwBmAGcAaQBqAG4BEwEKARQBOwEOAVwAcgB9AH4AgwCHAJEAkgCWAJgAowCkAKYArACtALMAvgDAAMEAxQDKAM0A2ADZANsA3ADgAREBJwESATkA+wEC" +
        "ASsBLwEsATABKAEiAVsBIwDmARsBOgEkAV8BJgE4APcA+AFdATwBIQEFAWAA9gDnARwA9ADzAPUBBAAGAAIABAAKAAUACQALABAAHQAXABoAGwAuACkAKwAsABUAQABHAEMARQBLAEYBMwBKAGAAXABeAF8AawBOAMkAdwBzAHUAewB2AHoAfACBAI4AiACLAIwAngCaAJwAnQCGALEAuAC0ALYAvAC3ATQAuwDSAM4A0ADRAN0AvwDfAAcAeAADAHQACAB5AA4AfwARAIIADwCAABMAhAAUAIUAHgCPABgAiQAcAI0AHwCQABkAigAiAJMAJACVACMAlAAmAJcAMQChAC8AnwAqAJsAMACgAC0AmQAoAKIANAClADYApwA4AKkANwCoADkAqgA6AKsAPQCuAD8AsAA+AK8AQQCyAEkAugBEALUASAC5AEwAvQBRAMIAUwDEAFIAwwBVAMYAVwDIAFYAxwBaAMwAWQDLAGUA1wBiANQAXQDPAGQA1gBhANMAYwDVAGgA2gBsAN4AbQBvAOEAcQDjAHAA4gEZARoBFQEXARgBFgEpASoBBgAAAAAAGwAnADMAPwBLAFcAYwBvAHsAhwCqAOIBEAEcASgBNAFAAWMBbwF3AaIBuAHEAdAB3AHoAfQCAAIMAhcCIwI3Am0CeQKFApECqwLMAtgC5ALvAvoDBQMQAxsDJgMxAzwDRwNmA4ADjAObA6YDsgO+A8oD4QP9BBQEIAQsBDgERARnBJkEpQSxBL0EyQTVBOEE7QUmBTIFdQWYBbwF9gYhBi0GOQZFBo8GmwanBrMGxAbQBtwHAAcMBxgHJAcwBzwHSAdUB2AHbAd4B4wHqge2B9AH5QfxB/0ICQgfCCsINwhDCIgIlAigCKwIuAjECM8I2wjnCPIJXQmVCcYJ0gneCeoJ9gouCjoKeQq+CvYLAgsOCxoLJgsyCz4LSgtVC2ELfgvuC/kMBQwRDDUMYQx9DIkMlAyfDKoMtQzA" +
        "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" +
        "AAwA2P/oANz/5wDd/+cA3v/nAN//5wDp//YA7//YAPH/7AED/+cBB//aAQr/zgEQ//YACADY/+gA6f/2AO//2ADx/+wBA//nAQf/2gEK/84BEP/2ACUAfv/5AH//+QCA//kAgf/5AIL/+QCD//kAhP/5AIX/+QCG//kAh//5AIj/+QCJ//kAiv/5AIv/+QCM//kAjf/5AI7/+QCP//kAkP/5ALP/+QC0//kAtf/5ALb/+QC3//kAuP/5ALn/+QC6//kAvP/5AL3/+QDA//kA2P/TANz/3QDd/90A3v/dAN//3QDv/90BB//EAAIA6gAeAP0AHgA+AHL/4wBz/+MAdP/jAHX/4wB2/+MAd//jAHj/4wB5/+MAev/jAHv/4wB8/+MAfv/oAH//6ACA/+gAgf/oAIL/6ACD/+gAhP/oAIX/6ACG/+gAh//oAIj/6ACJ/+gAiv/oAIv/6ACM/+gAjf/oAI7/6ACP/+gAkP/oAJEAFACS/+cAk//nAJT/5wCV/+cAs//oALT/6AC1/+gAtv/oALf/6AC4/+gAuf/oALr/6AC7//MAvP/oAL3/6ADA/+gAxf/sAMb/7ADH/+wAyP/sAMoACgDLAAoAzAAKAOoACgDs/+wA/P/YAP3/zgEA/9gBBP/YAR//0wEg/+8ABQDs//YA8P/2AP3/4gEE//EBH//YACkAcv/2AHP/9gB0//YAdf/2AHb/9gB3//YAeP/2AHn/9gB6//YAe//2AHz/9gB+/+cAf//nAID/5wCB/+cAgv/nAIP/5wCE/+cAhf/nAIb/5wCH/+cAiP/nAIn/5wCK/+cAi//nAIz/5wCN/+cAjv/nAI//5wCQ/+cAs//nALT/5wC1/+cAtv/nALf/5wC4/+cAuf/nALr/5wC8/+cAvf/nAMD/5wAJALv/6ADs/+IA7wAPAP3/vwEE/8kBCf/YAR//yQEg//YBM//2AAEA7P/xAB8AAf/YAAL/2AAD/9gABP/YAAX/2AAG" +
        "/9gAB//YAAj/2AAJ/9gACv/YAAv/3QBY/+IAWf/iAFr/4gBm/90AZ//YAGj/2ABp/9MAav/YAGv/2ABs/9gAbf/YAOr/+gDv//gA/P/YAP3/4gEA/9gBCf/YAQr/3QEO/8QBEP/dAEcADf/6AA7/+gAP//oAEP/6ABH/+gAh//oAIv/6ACT/+gBC//oAQ//6AET/+gBF//oARv/6AEf/+gBI//oASf/6AEv/+gBM//oAT//6AFj/8wBZ//MAWv/zAGb/7ABn//EAaP/xAGr/5wBr/+cAbP/nAG3/5wB+//YAf//2AID/9gCB//YAgv/2AIP/9gCE//YAhf/2AIb/9gCH//YAiP/2AIn/9gCK//YAi//2AIz/9gCN//YAjv/2AI//9gCQ//YAkQAKALP/9gC0//YAtf/2ALb/9gC3//YAuP/2ALn/9gC6//YAvP/2AL3/9gDA//YA2AAKANsACgDo//oA7P/2AO//9gDw//YA8f/6AQgADwEx//EBM//2ATT/8QAeAAH/3AAC/9wAA//cAAT/3AAF/9wABv/cAAf/3AAI/9wACf/cAAr/3AAL/+cAWP/sAFn/7ABa/+wAZv/iAGf/3gBo/94Aaf/YAGr/0wBr/9MAbP/TAG3/0wDp//YA7//2APH/5wEH/+wBCf/YAQr/3QEf/+cBPf/2ABEAWP/YAFn/2ABa/9gAZv/iAGf/5wBo/+cAav/iAGv/4gBs/+IAbf/iANz/5wDd/+cA3v/nAN//5wEH/84BIAAjAT3/8QAsAAH/1wAC/9cAA//XAAT/1wAF/9cABv/XAAf/1wAI/9cACf/XAAr/1wAL/+wAWP/2AFn/9gBa//YAZv/sAGf/7ABo/+wAaf/YAGr/3QBr/90AbP/dAG3/3QCS//YAk//2AJT/9gCV//YA2f/2ANr/9gDc//YA3f/2AN7/9gDf//YA6v/2AO//9gDx/+cBB//dAQgADwEJ/+IBDv/TARj/5wEa/+cBHf/2" +
        "AR7/9gEf//EAJwAB/90AAv/dAAP/3QAE/90ABf/dAAb/3QAH/90ACP/dAAn/3QAK/90AC//YAFj/7ABZ/+wAWv/sAGb/7ABn/9gAaP/YAGn/1ABq/8kAa//JAGz/yQBt/8kAkv/2AJP/9gCU//YAlf/2AOr/8QDt/+wA7//xAPH/7AD8/90BAP/dAQf/3QEJ/90BCv/sAQ7/2AEQ/+IBH//xAT3/9gB/AAH/sAAC/7AAA/+wAAT/sAAF/7AABv+wAAf/sAAI/7AACf+wAAr/sAAN//EADv/xAA//8QAQ//EAEf/xACH/8QAi//EAJP/xADL/2ABC//EAQ//xAET/8QBF//EARv/xAEf/8QBI//EASf/xAEr/7ABL//EATP/xAE//8QBmABQAZwAKAGgACgBy/+wAc//sAHT/7AB1/+wAdv/sAHf/7AB4/+wAef/sAHr/7AB7/+wAfP/sAH7/zQB//80AgP/NAIH/zQCC/80Ag//NAIT/zQCF/80Ahv/NAIf/zQCI/80Aif/NAIr/zQCL/80AjP/NAI3/zQCO/80Aj//NAJD/zQCRAAoAkv/JAJP/yQCU/8kAlf/JAJn/8QCs//EArf/xAK7/8QCv//EAsP/xALH/8QCz/80AtP/NALX/zQC2/80At//NALj/zQC5/80Auv/NALz/zQC9/80Avv/sAMD/zQDB//EAwv/xAMP/8QDE//EAxf/TAMb/0wDH/9MAyP/TAOj/+ADpAA8A6v/xAOv/8QDs/8kA7f/nAO7/8QDw//YA8f/xAPz/xAD9/84A///iAQD/xAEE/8kBCf+wAQv/7AEM/+wBDf/sAQ7/zgEV/8QBFv/EARv/0wEdAB4BHgAeAR//qwEg/9gBK//dATH/8QEz//EBNP/sATf/4gAkAAH/5gAC/+YAA//mAAT/5gAF/+YABv/mAAf/5gAI/+YACf/mAAr/5gAL/+cAWP/sAFn/7ABa/+wAZv/fAGf/2ABo/9gAaf/Y" +
        "AGr/0wBr/9MAbP/TAG3/0wDZ//YA2v/2AOn/7ADq//YA7//xAPH/5wEH/+IBCf/sAQr/3QEO/84BEP/TARj/7AEa/+wBH//xACIAAf/RAAL/0QAD/9EABP/RAAX/0QAG/9EAB//RAAj/0QAJ/9EACv/RAAv/0wA6AB4AWP/sAFn/7ABa/+wAZv/iAGf/2wBo/9sAaf/JAGr/zgBr/84AbP/OAG3/zgDp//YA6v/2AOv/9gDv//EA8P/2APz/4gEA/+IBCf/OAQr/4gEO/84BEP/YACkADf/sAA7/7AAP/+wAEP/sABH/7AAh/+wAIv/sACT/7ABC/+wAQ//sAET/7ABF/+wARv/sAEf/7ABI/+wASf/sAEv/7ABM/+wAT//sAFj/sABZ/7AAWv+wAGb/tQBn/8kAaP/JAGr/qwBr/6sAbP+rAG3/qwDK/+IAy//iAMz/4gDY/9MA2f/iANr/4gDc/8kA3f/JAN7/yQDf/8kBCv/EAT3/yQAFAGb/4gBq/90Aa//dAGz/3QBt/90ABwBY/9MAWf/TAFr/0wBq//YAa//2AGz/9gBt//YACgDY/9gA6P/YAOn/4gDu/+IA7//iAPH/4gED/90BCv/EARH/zgE3/8QAAQEH/+wACgBY/9gAWf/YAFr/2ABm/90AZ//iAGj/4gBq/90Aa//dAGz/3QBt/90AGAAB/7oAAv+6AAP/ugAE/7oABf+6AAb/ugAH/7oACP+6AAn/ugAK/7oAC/+hADL/0wBp/+wA/P+hAP3/ugEA/6EBBP+SAQn/tQEO/6YBEP+/ARX/2AEW/9gBHAAAAR//zgAyAFj/yQBZ/8kAWv/JAGr/yQBr/8kAbP/JAG3/yQB+/+wAf//sAID/7ACB/+wAgv/sAIP/7ACE/+wAhf/sAIb/7ACH/+wAiP/sAIn/7ACK/+wAi//sAIz/7ACN/+wAjv/sAI//7ACQ/+wAs//sALT/7AC1/+wAtv/sALf/7AC4/+wAuf/s" +
        "ALr/7AC8/+wAvf/sAMD/7ADY//EA4AAUAOEAFADiABQA4wAUAO7/3QDv//EA8f/xAQP/3QEK/90BFQAjARYAIwE9/+cAQwAB/6EAAv+hAAP/oQAE/6EABf+hAAb/oQAH/6EACP+hAAn/oQAK/6EAC/+IADL/vwBy/+cAc//nAHT/5wB1/+cAdv/nAHf/5wB4/+cAef/nAHr/5wB7/+cAfP/nAH7/4gB//+IAgP/iAIH/4gCC/+IAg//iAIT/4gCF/+IAhv/iAIf/4gCI/+IAif/iAIr/4gCL/+IAjP/iAI3/4gCO/+IAj//iAJD/4gCz/+IAtP/iALX/4gC2/+IAt//iALj/4gC5/+IAuv/iALz/4gC9/+IAwP/iAMX/5wDG/+cAx//nAMj/5wDs/5wA7f/YAO7/3QDw/+IBAf/sAQT/pgEJ/40BDv+rAR//yQEg/9MAnAAMADIADf/iAA7/4gAP/+IAEP/iABH/4gASADIAEwAyABYAMgAXADIAGAAyABkAMgAaADIAGwAyABwAMgAdADIAHgAyAB8AMgAgADIAIf/iACL/4gAk/+IAJQAyACcAMgApADIAKgAyACsAPAAsADIALQAyAC4AMgAvAEYAMQAyADL/2AAzADIANAAyADUAMgA2ADIANwAyADgAMgA5ADIAOwAyADwAMgA9ADIAPgAyAEAAMgBC/+IAQ//iAET/4gBF/+IARv/iAEf/4gBI/+IASf/iAEr/4gBL/+IATP/iAE0AMgBOADIAT//iAFAAMgBRADIAUgAyAFgAFABZABQAWgAUAGYAHgBnAAoAaAAKAGoAGQBrABkAbAAZAG0AGQBy/8kAc//JAHT/yQB1/8kAdv/JAHf/yQB4/8kAef/JAHr/yQB7/8kAfP/JAH7/zwB//88AgP/PAIH/zwCC/88Ag//PAIT/zwCF/88Ahv/PAIf/zwCI/88Aif/PAIr/zwCL/88AjP/PAI3/zwCO/88Aj//PAJD/zwCS" +
        "/9gAk//YAJT/2ACV/9gAmf/tAKz/7QCt/+0Arv/tAK//7QCw/+0Asf/tALP/zwC0/88Atf/PALb/zwC3/88AuP/PALn/zwC6/88AvP/PAL3/zwDA/88Awf/tAML/7QDD/+0AxP/tAMX/4gDG/+IAx//iAMj/4gDo/+wA6//dAOz/vwDt/+IA7v/nAPD/7ADx/90A/P+JAP3/xAEA/4kBBP+/AQf/7AEJ/4gBC//GAQz/xgEN/8YBDv9vARX/qwEW/6sBH/+rASD/zgEnADIBKAAyATH/zgBPAA3/9gAO//YAD//2ABD/9gAR//YAIf/2ACL/9gAk//YAQv/2AEP/9gBE//YARf/2AEb/9gBH//YASP/2AEn/9gBL//YATP/2AE//9gBY/+cAWf/nAFr/5wBm/8QAZ//OAGj/zgBq/7oAa/+6AGz/ugBt/7oAfv/nAH//5wCA/+cAgf/nAIL/5wCD/+cAhP/nAIX/5wCG/+cAh//nAIj/5wCJ/+cAiv/nAIv/5wCM/+cAjf/nAI7/5wCP/+cAkP/nALP/5wC0/+cAtf/nALb/5wC3/+cAuP/nALn/5wC6/+cAvP/nAL3/5wDA/+cA6P/nAO7/3QDv//EA8P/dAPH/4gD9ADIBA//iAQr/fgEL/+IBDP/iAQ3/4gEOAC0BFQAoARYAKAEX/7oBGP+6ARn/ugEa/7oBHf+hAR7/oQADAO//yQEJ/9MBCv/TADUADf/nAA7/5wAP/+cAEP/nABH/5wAh/+cAIv/nACT/5wBC/+cAQ//nAET/5wBF/+cARv/nAEf/5wBI/+cASf/nAEv/5wBM/+cAT//nAFj/xABZ/8QAWv/EAFv/2ABc/9gAXf/YAF7/2ABf/9gAYP/YAGH/2ABi/9gAY//YAGT/2ABl/9gAZv+hAGf/ugBo/7oAav+6AGv/ugBs/7oAbf+6AKMAHgDo/8QA6f/JAOz/yQDt/84A7v+1AO//7ADw/84A8f+6AQP/0wEH" +
        "/6sBCv9lASD/2ABUAAH/7AAC/+wAA//sAAT/7AAF/+wABv/sAAf/7AAI/+wACf/sAAr/7AAN/8QADv/EAA//xAAQ/8QAEf/EACH/xAAi/8QAJP/EAEL/xABD/8QARP/EAEX/xABG/8QAR//EAEj/xABJ/8QAS//EAEz/xABP/8QAcv/TAHP/0wB0/9MAdf/TAHb/0wB3/9MAeP/TAHn/0wB6/9MAe//TAHz/0wB+/9MAf//TAID/0wCB/9MAgv/TAIP/0wCE/9MAhf/TAIb/0wCH/9MAiP/TAIn/0wCK/9MAi//TAIz/0wCN/9MAjv/TAI//0wCQ/9MAs//TALT/0wC1/9MAtv/TALf/0wC4/9MAuf/TALr/0wC8/9MAvf/TAMD/0wDF/+wAxv/sAMf/7ADI/+wAyv/2AMv/9gDM//YA6P/dAOz/3QDu/+IA8P/TAPH/3QEf/90BIP/YADEADf/dAA7/3QAP/90AEP/dABH/3QAh/90AIv/dACT/3QBC/90AQ//dAET/3QBF/90ARv/dAEf/3QBI/90ASf/dAEv/3QBM/90AT//dAH7/zgB//84AgP/OAIH/zgCC/84Ag//OAIT/zgCF/84Ahv/OAIf/zgCI/84Aif/OAIr/zgCL/84AjP/OAI3/zgCO/84Aj//OAJD/zgCz/84AtP/OALX/zgC2/84At//OALj/zgC5/84Auv/OALz/zgC9/84AwP/OABcAAf/OAAL/zgAD/84ABP/OAAX/zgAG/84AB//OAAj/zgAJ/84ACv/OAAv/xABY/+IAWf/iAFr/4gBn/+IAaP/iAGr/zgBr/84AbP/OAG3/zgD8/84A/f/dAQD/zgACAQP/9gEK/6sABwAy/7AA7P+6AO3/3QDw//YBBP+rAQn/nAEf/6sABwAy/7AA7P/OAO3/0wDw/9gBCf+NAR//nAEg/8kAAQDv/90ABQAy/7oA7P/EAO3/4gDvAB4BH/+wADAAAf/VAAL/1QAD" +
        "/9UABP/VAAX/1QAG/9UAB//VAAj/1QAJ/9UACv/VAAv/xABY/84AWf/OAFr/zgBm/8QAZ//TAGj/0wBp/84Aav+rAGv/qwBs/6sAbf+rANn/9gDa//YA3P/sAN3/7ADe/+wA3//sAOn/+wDq/+IA6//sAOz/9gDv/84A8P/xAPz/4gD9/9gBAP/iAQP/4gEH/9gBCf/OAQr/zgEO/8QBEP+/AR3/0wEe/9MBNv/TATf/4gE9/9gALwAN//YADv/2AA//9gAQ//YAEf/2ACH/9gAi//YAJP/2AEL/9gBD//YARP/2AEX/9gBG//YAR//2AEj/9gBJ//YAS//2AEz/9gBP//YAWP/OAFn/zgBa/84AZv/JAGf/3QBo/90Aav+/AGv/vwBs/78Abf+/ANj/9gDZ//YA2v/2ANz/9gDd//YA3v/2AN//9gDs//EA7//xAPH/7AED/9gBB//EAQr/zgEY/+IBGv/iAR3/xAEe/8QBPf/iAAIAaf/sARD/4gABAO8AGQAWAAH/4gAC/+IAA//iAAT/4gAF/+IABv/iAAf/4gAI/+IACf/iAAr/4gBY/8kAWf/JAFr/yQBm/84AZ//OAGj/zgBq/7UAa/+1AGz/tQBt/7UA7//iAQn/2AAbAAH/5wAC/+cAA//nAAT/5wAF/+cABv/nAAf/5wAI/+cACf/nAAr/5wAL/+IAWP/EAFn/xABa/8QAZv+/AGf/5wBo/+cAaf/dAGr/xABr/8QAbP/EAG3/xADc//YA3f/2AN7/9gDf//YA7//sAAIA6f/xAO//7AAFAO//2AD8/8QBAP/EARD/yQEf/8QAAgEQ/9gBH//YAAIICAAEAAAI0gn8ACIAHgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/6QAAAAAAAP/sAAAAAP/2//YAAAAA" +
        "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";
}

// Icons from Microsoft's Fluent UI System Icons (MIT License, Copyright (c) 2020 Microsoft Corporation).
static class Icons
{
    public const string Sun = "M10 2c.28 0 .5.22.5.5v1a.5.5 0 0 1-1 0v-1c0-.28.22-.5.5-.5m0 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8m0-1a3 3 0 1 1 0-6 3 3 0 0 1 0 6m7.5-2.5a.5.5 0 0 0 0-1h-1a.5.5 0 0 0 0 1zM10 16c.28 0 .5.22.5.5v1a.5.5 0 0 1-1 0v-1c0-.28.22-.5.5-.5m-6.5-5.5a.5.5 0 0 0 0-1H2.46a.5.5 0 0 0 0 1zm.65-6.35c.2-.2.5-.2.7 0l1 1a.5.5 0 1 1-.7.7l-1-1a.5.5 0 0 1 0-.7m.7 11.7a.5.5 0 0 1-.7-.7l1-1a.5.5 0 0 1 .7.7zm11-11.7a.5.5 0 0 0-.7 0l-1 1a.5.5 0 0 0 .7.7l1-1a.5.5 0 0 0 0-.7m-.7 11.7a.5.5 0 0 0 .7-.7l-1-1a.5.5 0 0 0-.7.7z";
    public const string Speaker = "M12 3a1 1 0 0 0-1.68-.73l-3.88 3.6A.5.5 0 0 1 6.1 6H3.5C2.67 6 2 6.67 2 7.5v5c0 .83.67 1.5 1.5 1.5h2.6a.5.5 0 0 1 .34.13l3.88 3.6a1 1 0 0 0 1.68-.74zM7.12 6.6 11 3v14l-3.88-3.6A1.5 1.5 0 0 0 6.1 13H3.5a.5.5 0 0 1-.5-.5v-5c0-.28.22-.5.5-.5h2.6c.38 0 .75-.14 1.02-.4m8.14-1.97a.5.5 0 0 1 .7.04 8 8 0 0 1 0 10.66.5.5 0 0 1-.74-.66 7 7 0 0 0 0-9.34.5.5 0 0 1 .04-.7m-1.18 8.3a.5.5 0 0 1-.18-.68 4.5 4.5 0 0 0 0-4.5.5.5 0 1 1 .86-.5 5.5 5.5 0 0 1 0 5.5.5.5 0 0 1-.68.18";
    public const string Next = "M17 3.5a.5.5 0 0 0-1 0v13a.5.5 0 1 0 1 0zM3 4.25c0-1 1.12-1.6 1.95-1.04l8.5 5.71c.73.5.73 1.57 0 2.07l-8.5 5.8A1.25 1.25 0 0 1 3 15.75zm1.39-.2a.25.25 0 0 0-.39.2v11.5c0 .2.23.32.4.2l8.49-5.78a.25.25 0 0 0 0-.42z";
    public const string Swap = "M12.15 3.15c.2-.2.5-.2.7 0l3 3c.2.2.2.5 0 .7l-3 3a.5.5 0 0 1-.7-.7L14.29 7H4.5a.5.5 0 0 1 0-1h9.8l-2.15-2.15a.5.5 0 0 1 0-.7m-4.3 7c.2.2.2.5 0 .7L5.71 13h9.79a.5.5 0 0 1 0 1H5.7l2.15 2.15a.5.5 0 0 1-.7.7l-3-3a.5.5 0 0 1 0-.7l3-3c.2-.2.5-.2.7 0";
    public const string Power = "M10.5 2.5a.5.5 0 0 0-1 0v6a.5.5 0 0 0 1 0zM13.74 4a.5.5 0 1 0-.5.87 6.5 6.5 0 1 1-6.49 0 .5.5 0 1 0-.5-.87 7.5 7.5 0 1 0 7.5 0";
    public const string Screenshot = "M3 5.75A2.75 2.75 0 0 1 5.75 3h8.5A2.75 2.75 0 0 1 17 5.75v8.5A2.75 2.75 0 0 1 14.25 17h-8.5A2.75 2.75 0 0 1 3 14.25zM5.75 4C4.78 4 4 4.78 4 5.75v8.5c0 .97.78 1.75 1.75 1.75h8.5c.97 0 1.75-.78 1.75-1.75v-8.5C16 4.78 15.22 4 14.25 4zm.75 2a.5.5 0 0 0-.5.5v2a.5.5 0 0 1-1 0v-2C5 5.67 5.67 5 6.5 5h2a.5.5 0 0 1 0 1zM6 13.5c0 .28.22.5.5.5h2a.5.5 0 0 1 0 1h-2A1.5 1.5 0 0 1 5 13.5v-2a.5.5 0 0 1 1 0zM13.5 6c.28 0 .5.22.5.5v2a.5.5 0 0 0 1 0v-2c0-.83-.67-1.5-1.5-1.5h-2a.5.5 0 0 0 0 1zm.5 7.5a.5.5 0 0 1-.5.5h-2a.5.5 0 0 0 0 1h2c.83 0 1.5-.67 1.5-1.5v-2a.5.5 0 0 0-1 0z";
    public const string Play = "M17.22 8.69a1.5 1.5 0 0 1 0 2.62l-10 5.5A1.5 1.5 0 0 1 5 15.5v-11A1.5 1.5 0 0 1 7.22 3.2zm-.48 1.75a.5.5 0 0 0 0-.88l-10-5.5A.5.5 0 0 0 6 4.5v11c0 .38.4.62.74.44z";
    public const string MicOff = "M12 5v4.88l.9.9A3 3 0 0 0 13 10V5a3 3 0 0 0-6-.12l1 1V5a2 2 0 1 1 4 0M7 7.7 2.15 2.86a.5.5 0 1 1 .7-.7l15 15a.5.5 0 0 1-.7.7l-3.63-3.62a5.5 5.5 0 0 1-3.02 1.25v2.02a.5.5 0 0 1-1 0v-2.02a5.5 5.5 0 0 1-5-5.48.5.5 0 0 1 1 0 4.5 4.5 0 0 0 7.3 3.52l-1.06-1.07q-.76.53-1.74.55a3 3 0 0 1-3-3zm4.02 4.02L8 8.71V10a2 2 0 0 0 3.02 1.72m3.78.96-.74-.74q.43-.9.44-1.94a.5.5 0 0 1 1 0q-.01 1.48-.7 2.68";
    public const string Mic = "M10 13a3 3 0 0 0 3-3V5a3 3 0 1 0-6 0v5a3 3 0 0 0 3 3m0-1a2 2 0 0 1-2-2V5a2 2 0 1 1 4 0v5a2 2 0 0 1-2 2M5 9.5c.28 0 .5.22.5.5a4.5 4.5 0 1 0 9 0 .5.5 0 0 1 1 0 5.5 5.5 0 0 1-5 5.48v2.02a.5.5 0 0 1-1 0v-2.02a5.5 5.5 0 0 1-5-5.48c0-.28.22-.5.5-.5";
    public const string Lock = "M10 1a4 4 0 0 1 4 4v2.05a2.5 2.5 0 0 1 2 2.45v6a2.5 2.5 0 0 1-2.5 2.5h-7A2.5 2.5 0 0 1 4 15.5v-6c0-1.2.86-2.22 2-2.45V5a4 4 0 0 1 4-4M6.5 8C5.67 8 5 8.67 5 9.5v6c0 .83.67 1.5 1.5 1.5h7c.83 0 1.5-.67 1.5-1.5v-6c0-.83-.67-1.5-1.5-1.5zm3.5 3.5a1 1 0 1 1 0 2 1 1 0 0 1 0-2M10 2a3 3 0 0 0-3 3v2h6V5a3 3 0 0 0-3-3";
    public const string Scrub = "M10.02 5.49a1 1 0 0 1 1.59-.81l5.88 4.31c.68.5.68 1.52 0 2.02l-5.88 4.3a1 1 0 0 1-1.6-.8v-3.16l-5.4 3.97a1 1 0 0 1-1.6-.8V5.48a1 1 0 0 1 1.6-.81l5.4 3.97zm6.88 4.3-5.88-4.3v9.02l5.88-4.3c.13-.1.13-.31 0-.41m-7 0L4.02 5.5v9.02l5.88-4.3c.13-.1.13-.31 0-.41";
    public const string TapL = "M11.5 4a.5.5 0 0 0 0-1h-8a.5.5 0 0 0-.5.5v8a.5.5 0 0 0 1 0V4.7l12.15 12.15a.5.5 0 0 0 .7-.7L4.71 4z";
    public const string TapR = "M8.5 4a.5.5 0 1 1 0-1h8c.28 0 .5.22.5.5v8a.5.5 0 0 1-1 0V4.7L3.85 16.86a.5.5 0 0 1-.7-.7L15.29 4z";
    public const string Speed = "M10 2a8 8 0 0 1 5.44 13.87l-.08.06a.5.5 0 0 1-.6-.8l.25-.24a7 7 0 0 0 1.97-4.39h-1.5A.5.5 0 0 1 15 10c0-.27.2-.5.48-.5h1.5a7 7 0 0 0-6.48-6.48v1.5A.5.5 0 0 1 10 5c-.27 0-.5-.2-.5-.48v-1.5A7 7 0 0 0 5.42 4.7l1.06 1.06c.2.2.17.5-.02.7-.18.18-.5.2-.69.01L4.71 5.42A7 7 0 0 0 3.02 9.5h1.5c.27 0 .48.23.48.5s-.2.5-.48.5h-1.5c.12 1.7.85 3.24 1.97 4.39l.25.24.07.08a.5.5 0 0 1-.75.66A8 8 0 0 1 10 2m3.2 4.1a.5.5 0 0 1 .74.64l-.01.01-.02.04-.08.14a195 195 0 0 1-2.1 3.64l-.37.6q-.15.24-.3.39a1.5 1.5 0 0 1-2.12-2.12c.12-.12.46-.4.86-.72a153 153 0 0 1 3.23-2.5q.08-.05.12-.09l.04-.02";
    public const string Chevron = "M15.85 7.65c.2.2.2.5 0 .7l-5.46 5.49a.55.55 0 0 1-.78 0L4.15 8.35a.5.5 0 1 1 .7-.7L10 12.8l5.15-5.16c.2-.2.5-.2.7 0";
    public const string Width = "M18 4a.5.5 0 0 0-1 0v11a.5.5 0 0 0 1 0zM3 4a.5.5 0 0 0-1 0v11a.5.5 0 0 0 1 0zm11.85 5.15c.2.2.2.5 0 .7l-2 2a.5.5 0 0 1-.7-.7L13.29 10H6.71l1.14 1.15a.5.5 0 0 1-.7.7l-2-2a.5.5 0 0 1 0-.7l2-2a.5.5 0 1 1 .7.7L6.71 9h6.58l-1.14-1.15a.5.5 0 0 1 .7-.7z";
    public const string Off = "M18 10a8 8 0 1 1-16 0 8 8 0 0 1 16 0m-1 0c0-1.75-.64-3.36-1.7-4.58l-9.88 9.87A7 7 0 0 0 17 10M4.7 14.58l9.88-9.87a7 7 0 0 0-9.87 9.87";
    public const string Settings = "M1.91 7.38A8.5 8.5 0 0 1 3.7 4.3a.5.5 0 0 1 .54-.13l1.92.68a1 1 0 0 0 1.32-.76l.36-2a.5.5 0 0 1 .4-.4 9 9 0 0 1 3.55 0q.32.08.38.4l.37 2a1 1 0 0 0 1.32.76l1.92-.68a.5.5 0 0 1 .54.13 8.5 8.5 0 0 1 1.78 3.08q.08.31-.15.54l-1.56 1.32a1 1 0 0 0 0 1.52l1.56 1.32a.5.5 0 0 1 .15.54 8.5 8.5 0 0 1-1.78 3.08.5.5 0 0 1-.54.13l-1.92-.68a1 1 0 0 0-1.32.76l-.37 2a.5.5 0 0 1-.38.4 8.5 8.5 0 0 1-3.56 0 .5.5 0 0 1-.39-.4l-.36-2a1 1 0 0 0-1.32-.76l-1.92.68a.5.5 0 0 1-.54-.13 8.5 8.5 0 0 1-1.78-3.08.5.5 0 0 1 .15-.54l1.56-1.32a1 1 0 0 0 0-1.52L2.06 7.92a.5.5 0 0 1-.15-.54m1.06 0 1.3 1.1a2 2 0 0 1 0 3.04l-1.3 1.1q.45 1.19 1.25 2.16l1.6-.58a2 2 0 0 1 2.63 1.53l.3 1.67a8 8 0 0 0 2.5 0l.3-1.67a2 2 0 0 1 2.64-1.53l1.6.58a8 8 0 0 0 1.24-2.16l-1.3-1.1a2 2 0 0 1 0-3.04l1.3-1.1a8 8 0 0 0-1.25-2.16l-1.6.58a2 2 0 0 1-2.63-1.53l-.3-1.67a8 8 0 0 0-2.5 0l-.3 1.67A2 2 0 0 1 5.81 5.8l-1.6-.58a8 8 0 0 0-1.24 2.16M7.5 10a2.5 2.5 0 1 1 5 0 2.5 2.5 0 0 1-5 0m1 0a1.5 1.5 0 1 0 3 0 1.5 1.5 0 0 0-3 0";
    public const string Pause = "M5 2a2 2 0 0 0-2 2v12c0 1.1.9 2 2 2h2a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2zM4 4a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1zm9-2a2 2 0 0 0-2 2v12c0 1.1.9 2 2 2h2a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2zm-1 2a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-2a1 1 0 0 1-1-1z";
    public const string Rocket = "M10.76 6.43a2 2 0 1 1 2.82 2.82 2 2 0 0 1-2.82-2.82m2.11.7a1 1 0 1 0-1.4 1.42 1 1 0 0 0 1.4-1.42m-1.12 7.37a1.5 1.5 0 0 1-1.7-.3l-.61-.6-.74 1.22a.5.5 0 0 1-.78.1L5.1 12.09a.5.5 0 0 1 .1-.79l1.22-.73-.61-.6a1.5 1.5 0 0 1-.3-1.71L4.38 7.14a.5.5 0 0 1 0-.7l1.06-1.07a3 3 0 0 1 3.42-.59l.93-.93a6.3 6.3 0 0 1 6.33-1.56c.76.24 1.36.83 1.6 1.6a6.3 6.3 0 0 1-1.56 6.32l-.94.94a3 3 0 0 1-.58 3.41l-1.06 1.06a.5.5 0 0 1-.71 0zm4.08-11.26a5.3 5.3 0 0 0-5.33 1.31l-.81.82-.7.7h-.01L6.86 8.2l-.4.4a.5.5 0 0 0 .05.66l4.24 4.24c.18.18.46.2.66.05l.4-.4 2.12-2.12.7-.71.82-.81a5.3 5.3 0 0 0 1.31-5.33c-.14-.45-.49-.8-.93-.94m-3.31 10.62.7.7.7-.7a2 2 0 0 0 .53-1.93zm-4.44-8.3a2 2 0 0 0-1.93.52l-.7.7.7.71zm.63 7.31L7.14 11.3l-.89.53 1.93 1.93zm-2.9 2.04a.5.5 0 1 0-.71-.7l-1.77 1.76a.5.5 0 1 0 .7.71zM4.38 12.8c.2.2.2.51 0 .7l-.71.72a.5.5 0 0 1-.7-.71l.7-.71c.2-.2.51-.2.7 0m2.83 3.54a.5.5 0 0 0-.7-.71l-.72.7a.5.5 0 1 0 .7.72z";
    public const string Exit = "M10 2a8 8 0 1 1 0 16 8 8 0 0 1 0-16m0 1a7 7 0 1 0 0 14 7 7 0 0 0 0-14M7.8 7.11l.08.06L10 9.3l2.12-2.12a.5.5 0 0 1 .64-.06l.07.06c.17.18.2.44.06.64l-.06.07L10.7 10l2.12 2.12c.17.17.2.44.06.64l-.06.07a.5.5 0 0 1-.64.06l-.07-.06L10 10.7l-2.12 2.12a.5.5 0 0 1-.64.06l-.07-.06a.5.5 0 0 1-.06-.64l.06-.07L9.3 10 7.17 7.88a.5.5 0 0 1-.06-.64l.06-.07a.5.5 0 0 1 .64-.06";
    public const string Swipe = "M2 6c0-1.1.9-2 2-2h12a2 2 0 0 1 2 2v7a2 2 0 0 1-1.16 1.82 2 2 0 0 0-.28-.38l-.45-.45A1 1 0 0 0 17 13V6a1 1 0 0 0-1-1H4a1 1 0 0 0-1 1v7a1 1 0 0 0 1 1h5v1H4a2 2 0 0 1-2-2zm8.85 4.15a.5.5 0 0 0-.85.35v7a.5.5 0 0 0 .91.29l1.57-2.25 2.94.45a.5.5 0 0 0 .43-.84zM11 15.9v-4.2l3.07 3.06-1.74-.26a.5.5 0 0 0-.49.2z";
    public const string Tabs = "M4.5 2A2.5 2.5 0 0 0 2 4.5v8A2.5 2.5 0 0 0 4.5 15h8a2.5 2.5 0 0 0 2.5-2.5v-8A2.5 2.5 0 0 0 12.5 2zM14 4.5V5H7.5a.5.5 0 0 1-.5-.5V3h5.5c.83 0 1.5.67 1.5 1.5m-8 0C6 5.33 6.67 6 7.5 6H14v6.5c0 .83-.67 1.5-1.5 1.5h-8A1.5 1.5 0 0 1 3 12.5v-8C3 3.67 3.67 3 4.5 3H6zM7.5 18a2.5 2.5 0 0 1-2.45-2h1.04c.2.58.76 1 1.41 1H14a3 3 0 0 0 3-3V7.5c0-.65-.42-1.2-1-1.41V5.05a2.5 2.5 0 0 1 2 2.45V14a4 4 0 0 1-4 4z";
    public const string Desktops = "M4 2a2 2 0 0 0-2 2v9c0 1.1.9 2 2 2h3v2H5.5a.5.5 0 0 0 0 1h9a.5.5 0 0 0 0-1H13v-2h3a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2zm8 13v2H8v-2zM3 4a1 1 0 0 1 1-1h12a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z";
    public const string Open = "M6 4a2 2 0 0 0-2 2v8c0 1.1.9 2 2 2h8a2 2 0 0 0 2-2v-2.5a.5.5 0 0 1 1 0V14a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3h2.5a.5.5 0 0 1 0 1zm5-.5c0-.28.22-.5.5-.5h5c.28 0 .5.22.5.5v5a.5.5 0 0 1-1 0V4.7l-4.15 4.15a.5.5 0 0 1-.7-.7L15.29 4H11.5a.5.5 0 0 1-.5-.5";
    public const string App = "M4.5 17A1.5 1.5 0 0 1 3 15.65V4.5c0-.78.6-1.42 1.36-1.5H9c.78 0 1.42.6 1.5 1.36v.4l2.19-2.27a1.5 1.5 0 0 1 2-.14l.12.1 2.76 2.72c.55.55.6 1.42.11 2.02l-.1.11-2.31 2.2h.23c.78 0 1.42.6 1.5 1.36v4.64c0 .78-.6 1.42-1.36 1.5H4.5m5-6.5H4v5c0 .22.14.4.33.47l.08.02.09.01h5zm6 0h-5V16h5a.5.5 0 0 0 .5-.4V11a.5.5 0 0 0-.41-.5zm-5-2.79V9.5h1.79zM9 4.01H4.5a.5.5 0 0 0-.5.4v5.1h5.5v-5a.5.5 0 0 0-.33-.48l-.08-.02zm5.12-.84a.5.5 0 0 0-.64-.05l-.07.06-2.62 2.71a.5.5 0 0 0-.05.63l.06.07 2.61 2.62c.17.17.43.2.62.07l.08-.06 2.76-2.63a.5.5 0 0 0 .05-.64l-.05-.06z";
    public const string Add = "M10 2.5c.28 0 .5.22.5.5v6.5H17a.5.5 0 0 1 0 1h-6.5V17a.5.5 0 0 1-1 0v-6.5H3a.5.5 0 0 1 0-1h6.5V3c0-.28.22-.5.5-.5";
    public const string Keyboard = "M5 12.5c0-.28.22-.5.5-.5h9a.5.5 0 0 1 0 1h-9a.5.5 0 0 1-.5-.5M11.5 8a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5m3.75-.75a.75.75 0 1 1-1.5 0 .75.75 0 0 1 1.5 0M5.5 8a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5m2.25 1.75a.75.75 0 1 1-1.5 0 .75.75 0 0 1 1.5 0m2.25.75A.75.75 0 1 0 10 9a.75.75 0 0 0 0 1.5m3.76-.75a.75.75 0 1 1-1.5 0 .75.75 0 0 1 1.5 0M8.5 8a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5M2 5.5C2 4.67 2.67 4 3.5 4h13c.83 0 1.5.67 1.5 1.5v8c0 .83-.67 1.5-1.5 1.5h-13A1.5 1.5 0 0 1 2 13.5zM3.5 5a.5.5 0 0 0-.5.5v8c0 .28.22.5.5.5h13a.5.5 0 0 0 .5-.5v-8a.5.5 0 0 0-.5-.5z";
    public const string Folder = "M4.5 3A2.5 2.5 0 0 0 2 5.5v9A2.5 2.5 0 0 0 4.5 17h11a2.5 2.5 0 0 0 2.5-2.5v-7A2.5 2.5 0 0 0 15.5 5H9.7L8.23 3.51A1.8 1.8 0 0 0 6.98 3zM3 5.5C3 4.67 3.67 4 4.5 4h2.48q.32 0 .53.22L8.8 5.5 7.44 6.85a.5.5 0 0 1-.35.15H3zM3 8h4.09c.4 0 .78-.16 1.06-.44L9.7 6h5.79c.83 0 1.5.67 1.5 1.5v7c0 .83-.67 1.5-1.5 1.5h-11A1.5 1.5 0 0 1 3 14.5z";
    public const string File = "M6 2a2 2 0 0 0-2 2v12c0 1.1.9 2 2 2h8a2 2 0 0 0 2-2V7.41c0-.4-.16-.78-.44-1.06l-3.91-3.91A1.5 1.5 0 0 0 10.59 2zM5 4a1 1 0 0 1 1-1h4v3.5c0 .83.67 1.5 1.5 1.5H15v8a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1zm9.8 3h-3.3a.5.5 0 0 1-.5-.5V3.2z";
    public const string Globe = "M10 18a8 8 0 1 0 0-16 8 8 0 0 0 0 16m0-15c.66 0 1.4.59 2.02 1.9q.33.71.56 1.6H7.42q.23-.89.56-1.6C8.59 3.6 9.34 3 10 3M7.07 4.49q-.4.9-.68 2.01H3.94A7 7 0 0 1 7.7 3.38q-.36.5-.64 1.1M6.2 7.5a16 16 0 0 0 0 5H3.46a7 7 0 0 1 0-5zm.2 6q.26 1.12.68 2.01.28.61.64 1.1a7 7 0 0 1-3.77-3.11zm1.03 0h5.16a9 9 0 0 1-.56 1.6C11.41 16.4 10.66 17 10 17s-1.4-.59-2.02-1.9q-.33-.71-.56-1.6m5.37-1H7.21a15 15 0 0 1 0-5h5.58a15 15 0 0 1 0 5m.82 1h2.45a7 7 0 0 1-3.77 3.12q.36-.5.64-1.1.4-.9.68-2.02m2.93-1h-2.73a16 16 0 0 0 0-5h2.73a7 7 0 0 1 0 5m-4.25-9.12a7 7 0 0 1 3.77 3.12h-2.45a11 11 0 0 0-.68-2.01q-.28-.61-.64-1.1";
    public const string Meeting = "M4.5 4A2.5 2.5 0 0 0 2 6.5v7A2.5 2.5 0 0 0 4.5 16h6a2.5 2.5 0 0 0 2.5-2.5v-7A2.5 2.5 0 0 0 10.5 4h-6ZM4.5 5h6c.83 0 1.5.67 1.5 1.5v7c0 .83-.67 1.5-1.5 1.5h-6A1.5 1.5 0 0 1 3 13.5v-7C3 5.67 3.67 5 4.5 5ZM14 8.4l3.2-2.2c.33-.23.8 0 .8.41v6.78c0 .41-.47.64-.8.41L14 11.6V8.4Z";
    public const string Video = "M8.77 7.08A.5.5 0 0 0 8 7.5v5.15a.5.5 0 0 0 .78.42l4-2.65a.5.5 0 0 0-.01-.84zM4.5 3A2.5 2.5 0 0 0 2 5.5v9A2.5 2.5 0 0 0 4.5 17h11a2.5 2.5 0 0 0 2.5-2.5v-9A2.5 2.5 0 0 0 15.5 3zM3 5.5C3 4.67 3.67 4 4.5 4h11c.83 0 1.5.67 1.5 1.5v9c0 .83-.67 1.5-1.5 1.5h-11A1.5 1.5 0 0 1 3 14.5z";
    public const string Remove = "M8.5 4h3a1.5 1.5 0 0 0-3 0m-1 0a2.5 2.5 0 0 1 5 0h5a.5.5 0 0 1 0 1h-1.05l-1.2 10.34A3 3 0 0 1 12.27 18H7.73a3 3 0 0 1-2.98-2.66L3.55 5H2.5a.5.5 0 0 1 0-1zM5.74 15.23A2 2 0 0 0 7.73 17h4.54a2 2 0 0 0 1.99-1.77L15.44 5H4.56zM8.5 7.5c.28 0 .5.22.5.5v6a.5.5 0 0 1-1 0V8c0-.28.22-.5.5-.5M12 8a.5.5 0 0 0-1 0v6a.5.5 0 0 0 1 0z";
    public const string Home = "M9 2.39a1.5 1.5 0 0 1 2 0l5.5 4.94c.32.28.5.69.5 1.12v7.05c0 .83-.67 1.5-1.5 1.5H13a1.5 1.5 0 0 1-1.5-1.5V12a.5.5 0 0 0-.5-.5H9a.5.5 0 0 0-.5.5v3.5c0 .83-.67 1.5-1.5 1.5H4.5A1.5 1.5 0 0 1 3 15.5V8.45c0-.43.18-.84.5-1.12zm1.33.74a.5.5 0 0 0-.66 0l-5.5 4.94a.5.5 0 0 0-.17.38v7.05c0 .28.22.5.5.5H7a.5.5 0 0 0 .5-.5V12c0-.83.67-1.5 1.5-1.5h2c.83 0 1.5.67 1.5 1.5v3.5c0 .28.22.5.5.5h2.5a.5.5 0 0 0 .5-.5V8.45a.5.5 0 0 0-.17-.38z";
    public const string Info = "M10.5 8.91a.5.5 0 0 0-1 .09v4.6a.5.5 0 0 0 1-.1V8.91m.3-2.16a.75.75 0 1 0-1.5 0 .75.75 0 0 0 1.5 0M18 10a8 8 0 1 0-16 0 8 8 0 0 0 16 0M3 10a7 7 0 1 1 14 0 7 7 0 0 1-14 0";
    public const string Reset = "M5.85 2.65c.2.2.2.5 0 .7L4.21 5H11a6 6 0 1 1-6 6 .5.5 0 0 1 1 0 5 5 0 1 0 5-5H4.2l1.65 1.65a.5.5 0 1 1-.7.7l-2.5-2.5a.5.5 0 0 1 0-.7l2.5-2.5c.2-.2.5-.2.7 0";
    public const string Sparkle = "M7.4 12.8a1.04 1.04 0 0 0 1.59-.51l.45-1.37a2.3 2.3 0 0 1 1.47-1.48l1.4-.45A1.04 1.04 0 0 0 12.25 7l-1.37-.45A2.3 2.3 0 0 1 9.4 5.08L8.95 3.7a1 1 0 0 0-.82-.68 1.04 1.04 0 0 0-1.15.7l-.46 1.4a2.3 2.3 0 0 1-1.44 1.45L3.7 7a1.04 1.04 0 0 0 .02 1.97l1.37.45a2.3 2.3 0 0 1 1.48 1.48l.46 1.4q.1.3.38.5m.08-7.4.53-1.38.44 1.37a3.3 3.3 0 0 0 2.12 2.12l1.4.53-1.38.45a3.3 3.3 0 0 0-2.11 2.11l-.53 1.38-.45-1.38a3.3 3.3 0 0 0-2.1-2.12L4 7.96 5.4 7.5a3.4 3.4 0 0 0 2.08-2.12m6.06 11.45a.8.8 0 0 0 1.22-.4l.25-.76a1.1 1.1 0 0 1 .68-.68l.77-.25a.8.8 0 0 0-.02-1.52l-.77-.25a1.1 1.1 0 0 1-.68-.68l-.25-.77a.8.8 0 0 0-1.52.01l-.24.76a1.1 1.1 0 0 1-.67.68l-.77.25a.8.8 0 0 0 0 1.52l.77.25a1.1 1.1 0 0 1 .68.68l.25.77q.09.25.3.4m-.92-2.8-.18-.05.19-.06a2.1 2.1 0 0 0 1.3-1.32l.06-.18.05.18a2 2 0 0 0 1.32 1.32l.2.06-.18.06a2 2 0 0 0-1.32 1.32l-.06.18-.06-.18a2 2 0 0 0-1.32-1.32";
    static readonly Dictionary<string, GraphicsPath> cache = new Dictionary<string, GraphicsPath>();

    public static void Draw(Graphics g, string icon, Color c, float cx, float cy, float size)
    {
        GraphicsPath p;
        if (!cache.TryGetValue(icon, out p)) { p = Parse(icon); cache[icon] = p; }
        GraphicsState st = g.Save();
        Ui.Smooth(g);
        g.TranslateTransform(cx - size / 2, cy - size / 2);
        g.ScaleTransform(size / 20f, size / 20f);
        using (SolidBrush b = new SolidBrush(c)) g.FillPath(b, p);
        g.Restore(st);
    }

    // Small SVG path reader: M L H V C S Q T A Z, absolute and relative.
    static string d;
    static int at;
    static bool More()
    {
        while (at < d.Length && (d[at] == ' ' || d[at] == ',')) at++;
        return at < d.Length && !char.IsLetter(d[at]);
    }
    static double Num()
    {
        More();
        int s = at;
        if (d[at] == '-' || d[at] == '+') at++;
        bool dot = false;
        while (at < d.Length && (char.IsDigit(d[at]) || (d[at] == '.' && !dot))) { if (d[at] == '.') dot = true; at++; }
        return double.Parse(d.Substring(s, at - s), System.Globalization.CultureInfo.InvariantCulture);
    }
    static bool Flag() { More(); return d[at++] == '1'; }

    static GraphicsPath Parse(string text)
    {
        d = text; at = 0;
        GraphicsPath p = new GraphicsPath(FillMode.Winding);
        double x = 0, y = 0, sx = 0, sy = 0, cx = 0, cy = 0;
        char cmd = 'M', prev = ' ';
        while (true)
        {
            if (!More())
            {
                if (at >= d.Length) break;
                cmd = d[at++];
                if (cmd == 'z' || cmd == 'Z') { p.CloseFigure(); x = sx; y = sy; prev = 'Z'; continue; }
            }
            bool rel = char.IsLower(cmd);
            double ox = rel ? x : 0, oy = rel ? y : 0, nx = x, ny = y;
            char k = char.ToUpperInvariant(cmd);
            if (k == 'M')
            {
                x = sx = ox + Num(); y = sy = oy + Num();
                p.StartFigure();
                cmd = rel ? 'l' : 'L';
                prev = 'M';
                continue;
            }
            if (k == 'L') { nx = ox + Num(); ny = oy + Num(); p.AddLine((float)x, (float)y, (float)nx, (float)ny); }
            else if (k == 'H') { nx = ox + Num(); p.AddLine((float)x, (float)y, (float)nx, (float)y); }
            else if (k == 'V') { ny = oy + Num(); p.AddLine((float)x, (float)y, (float)x, (float)ny); }
            else if (k == 'C' || k == 'S')
            {
                double ax, ay;
                if (k == 'C') { ax = ox + Num(); ay = oy + Num(); }
                else if (prev == 'C' || prev == 'S') { ax = 2 * x - cx; ay = 2 * y - cy; }
                else { ax = x; ay = y; }
                cx = ox + Num(); cy = oy + Num(); nx = ox + Num(); ny = oy + Num();
                p.AddBezier((float)x, (float)y, (float)ax, (float)ay, (float)cx, (float)cy, (float)nx, (float)ny);
            }
            else if (k == 'Q' || k == 'T')
            {
                if (k == 'Q') { cx = ox + Num(); cy = oy + Num(); }
                else if (prev == 'Q' || prev == 'T') { cx = 2 * x - cx; cy = 2 * y - cy; }
                else { cx = x; cy = y; }
                nx = ox + Num(); ny = oy + Num();
                p.AddBezier((float)x, (float)y, (float)(x + (cx - x) * 2 / 3), (float)(y + (cy - y) * 2 / 3),
                    (float)(nx + (cx - nx) * 2 / 3), (float)(ny + (cy - ny) * 2 / 3), (float)nx, (float)ny);
            }
            else if (k == 'A')
            {
                double rx = Num(), ry = Num(); Num();
                bool large = Flag(), sweep = Flag();
                nx = ox + Num(); ny = oy + Num();
                Arc(p, x, y, rx, ry, large, sweep, nx, ny);
            }
            else break;
            x = nx; y = ny; prev = k;
        }
        return p;
    }
    static void Arc(GraphicsPath p, double x1, double y1, double rx, double ry, bool large, bool sweep, double x2, double y2)
    {
        double dx = (x1 - x2) / 2, dy = (y1 - y2) / 2;
        if ((dx == 0 && dy == 0) || rx == 0 || ry == 0) return;
        double l = dx * dx / (rx * rx) + dy * dy / (ry * ry);
        if (l > 1) { rx *= Math.Sqrt(l); ry *= Math.Sqrt(l); }
        double den = rx * rx * dy * dy + ry * ry * dx * dx;
        double q = Math.Sqrt(Math.Max(0, (rx * rx * ry * ry - den) / den)) * (large == sweep ? -1 : 1);
        double cx = q * rx * dy / ry, cy = -q * ry * dx / rx;
        double a = Math.Atan2((dy - cy) / ry, (dx - cx) / rx), b = Math.Atan2((-dy - cy) / ry, (-dx - cx) / rx) - a;
        if (sweep && b < 0) b += 2 * Math.PI;
        if (!sweep && b > 0) b -= 2 * Math.PI;
        cx += (x1 + x2) / 2; cy += (y1 + y2) / 2;
        p.AddArc((float)(cx - rx), (float)(cy - ry), (float)(2 * rx), (float)(2 * ry), (float)(a * 180 / Math.PI), (float)(b * 180 / Math.PI));
    }
}

// Moves a value smoothly towards a target.
class Tween
{
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    readonly Action<float> step;
    readonly int ms;
    Stopwatch clock;
    float from, to;
    public float Value;
    public Action Done;
    public Tween(float start, int ms, Action<float> step)
    {
        Value = to = start; this.ms = ms; this.step = step;
        timer.Interval = 15;
        timer.Tick += delegate
        {
            float t = Math.Min(1, clock.ElapsedMilliseconds / (float)this.ms), e = 1 - (1 - t) * (1 - t) * (1 - t);
            Value = t >= 1 ? to : from + (to - from) * e;
            if (t >= 1) timer.Stop();
            this.step(Value);
            if (t >= 1 && Done != null) Done();
        };
    }
    public void To(float target)
    {
        if (target == to && !timer.Enabled && Value == to) return;
        from = Value; to = target;
        if (!SystemInformation.UIEffectsEnabled) { Value = to; step(to); if (Done != null) Done(); return; }
        clock = Stopwatch.StartNew();
        timer.Start();
    }
    public void Jump(float v) { timer.Stop(); Value = from = to = v; }
}

// Rounded pop-up menu with a marker beside the current choice.
class FlyMenu : ContextMenuStrip
{
    class Look : ToolStripRenderer
    {
        protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) 
        {
            // Highlights are drawn here so they span the whole menu.
            Graphics g = e.Graphics;
            g.Clear(Ui.Card);
            Ui.Smooth(g);
            foreach (ToolStripItem item in e.ToolStrip.Items)
            {
                ToolStripMenuItem i = item as ToolStripMenuItem;
                if (i == null || !(i.Selected || i.Checked)) continue;
                Rectangle b = i.Bounds;
                Ui.Fill(g, Ui.Hover, Ui.S(4), b.Top + Ui.S(1), e.ToolStrip.Width - Ui.S(8), b.Height - Ui.S(2), Ui.S(4));
                if (i.Checked) Ui.Fill(g, Ui.Accent, Ui.S(4), b.Top + b.Height / 2f - Ui.S(8), Ui.S(3), Ui.S(16), Ui.S(2));
            }
        }
        protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) { }
        protected override void OnRenderImageMargin(ToolStripRenderEventArgs e) { }
        protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) { }
        protected override void OnRenderSeparator(ToolStripSeparatorRenderEventArgs e)
        {
            using (SolidBrush b = new SolidBrush(Ui.Border)) e.Graphics.FillRectangle(b, 0, e.Item.Height / 2, e.Item.Width, Math.Max(1, Ui.S(1)));
        }
        protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e) { }
        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            string icon = e.Item.Tag as string;
            if (icon != null) Icons.Draw(e.Graphics, icon, Ui.Text, Ui.S(26), e.Item.Height / 2f, Ui.S(18));
            int x = icon == null ? Ui.S(16) : Ui.S(46);
            Ui.Write(e.Graphics, e.Item.Text, e.TextFont, Ui.Text, new Rectangle(x, 0, e.Item.Width - x - Ui.S(8), e.Item.Height), TextFormatFlags.Left);
        }
    }
    public FlyMenu()
    {
        Renderer = new Look();
        Font = Ui.Font(14, false);
        ShowImageMargin = false;
        ShowCheckMargin = false;
        DropShadowEnabled = false;
        Padding = new Padding(0, Ui.S(4), 0, Ui.S(4));
    }
    public ToolStripMenuItem Add(string text, string icon, Action click)
    {
        ToolStripMenuItem i = new ToolStripMenuItem(text);
        i.Tag = icon;
        i.AutoSize = false;
        i.Size = new Size(Ui.S(220), Ui.S(36));
        i.Click += delegate { click(); };
        Items.Add(i);
        return i;
    }
    protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); Invalidate(); }
    protected override bool ProcessDialogKey(Keys k) { bool done = base.ProcessDialogKey(k); Invalidate(); return done; }
    public override Size GetPreferredSize(Size proposed)
    {
        // Windows reserves room for shortcut keys, which this menu doesn't have.
        int left = Items.Count > 0 ? Math.Max(0, Items[0].Bounds.Left) : 0;
        return new Size(Ui.S(220) + 2 * left, base.GetPreferredSize(proposed).Height);
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 33, 2);
    }
}

// Shared drawing for one line inside a card: icon, label, and room for something on the right.
static class Row
{
    public static readonly Font Label = Ui.Font(14, false);
    public static void Draw(Graphics g, Control c, string icon, bool hover, int right)
    {
        g.Clear(Ui.Card);
        Ui.Smooth(g);
        if (hover) Ui.Fill(g, Ui.Hover, 0, 0, c.Width, c.Height, Ui.S(5));
        Icons.Draw(g, icon, Ui.Text, Ui.S(22), c.Height / 2f, Ui.S(20));
        Ui.Write(g, c.Text, Label, Ui.Text, new Rectangle(Ui.S(46), 0, Math.Max(1, right - Ui.S(54)), c.Height), TextFormatFlags.Left);
    }
    public static void Focus(Graphics g, Control c)
    {
        using (GraphicsPath p = Ui.Round(Ui.S(1), Ui.S(1), c.Width - Ui.S(2) - 1, c.Height - Ui.S(2) - 1, Ui.S(5))) using (Pen n = new Pen(Ui.Text, Ui.Scale * 1.5f)) g.DrawPath(n, p);
    }
    public const ControlStyles Styles = ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable;
}

// Based on CheckBox so the keyboard and screen readers work.
class Toggle : CheckBox
{
    readonly string icon;
    readonly Tween knob;
    bool hover;
    public Toggle(string icon, string text, bool on)
    {
        this.icon = icon;
        Text = text;
        AutoSize = false;
        Checked = on;
        knob = new Tween(on ? 1 : 0, 160, delegate { Invalidate(); });
        SetStyle(Row.Styles, true);
    }
    protected override void OnCheckedChanged(EventArgs e) { if (knob != null) knob.To(Checked ? 1 : 0); base.OnCheckedChanged(e); }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        float w = Ui.S(40), h = Ui.S(20), x = Width - w - Ui.S(12), y = (Height - h) / 2, t = knob.Value;
        Row.Draw(g, this, icon, hover, (int)x);
        Color back = hover ? Ui.Hover : Ui.Card;
        Ui.Fill(g, Ui.Mix(Ui.Track, Ui.Solid, t), x, y, w, h, h / 2);
        float b = Ui.Scale * 1.2f;
        if (t < 1) Ui.Fill(g, Ui.Mix(back, Ui.Solid, t), x + b, y + b, w - 2 * b, h - 2 * b, h / 2);
        float d = Ui.S(hover ? 14 : 12), cx = x + h / 2 + (w - h) * t;
        using (SolidBrush k = new SolidBrush(Ui.Mix(Ui.Muted, Ui.OnAccent, t))) g.FillEllipse(k, cx - d / 2, y + h / 2 - d / 2, d, d);
        if (Focused && ShowFocusCues) Row.Focus(g, this);
    }
}

class Choice : Control
{
    readonly string icon;
    readonly string[] names;
    readonly FlyMenu menu = new FlyMenu();
    int index;
    bool hover, keys;
    public event Action<int> Picked;
    public Func<string> Display;
    public int Index { get { return index; } set { index = value; AccessibleName = Text + ": " + Shown; Invalidate(); } }
    string Shown { get { return Display == null ? names[index] : Display(); } }
    public Choice(string icon, string text, string[] names, string[] icons, int index)
    {
        this.icon = icon; this.names = names; this.index = index;
        Text = text;
        AccessibleRole = AccessibleRole.ComboBox;
        AccessibleName = text + ": " + names[index];
        TabStop = true;
        SetStyle(Row.Styles, true);
        for (int i = 0; i < names.Length; i++)
        {
            int n = i;
            menu.Add(names[i], icons[i], delegate { Pick(n); });
        }
    }
    void Pick(int n)
    {
        Index = n;
        if (Picked != null) Picked(n);
        AccessibleName = Text + ": " + Shown;
    }
    void Open()
    {
        for (int i = 0; i < names.Length; i++) ((ToolStripMenuItem)menu.Items[i]).Checked = i == index;
        menu.Show(this, new Point(Width - menu.PreferredSize.Width, Height));
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { keys = false; Focus(); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button == MouseButtons.Left && ClientRectangle.Contains(e.Location)) Open(); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Down || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter || e.KeyCode == Keys.Down) Open();
        base.OnKeyDown(e);
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Tab) keys = true; Invalidate(); base.OnKeyUp(e); }
    protected override void OnLostFocus(EventArgs e) { keys = false; Invalidate(); base.OnLostFocus(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        int need = TextRenderer.MeasureText(g, Shown, Row.Label, Size.Empty, TextFormatFlags.NoPadding).Width;
        int right = Width - Ui.S(36), x = Math.Max(right - need - Ui.S(2), Ui.S(150));
        Row.Draw(g, this, icon, hover, x);
        Ui.Write(g, Shown, Row.Label, Ui.Muted, new Rectangle(x, 0, right - x, Height), TextFormatFlags.Right);
        Icons.Draw(g, Icons.Chevron, Ui.Muted, Width - Ui.S(20), Height / 2f, Ui.S(14));
        if (Focused && keys) Row.Focus(g, this);
    }
}

// A row that does something when clicked.
class ActionRow : Control
{
    readonly string icon;
    bool hover, keys;
    public ActionRow(string icon, string text)
    {
        this.icon = icon;
        Text = text;
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = text;
        TabStop = true;
        SetStyle(Row.Styles, true);
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { keys = false; Focus(); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) OnClick(EventArgs.Empty);
        base.OnKeyDown(e);
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Tab) keys = true; Invalidate(); base.OnKeyUp(e); }
    protected override void OnLostFocus(EventArgs e) { keys = false; Invalidate(); base.OnLostFocus(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Row.Draw(e.Graphics, this, icon, hover, Width);
        if (Focused && keys) Row.Focus(e.Graphics, this);
    }
}

class Slider : Control
{
    readonly string icon, unit;
    readonly int min, max;
    readonly Tween grow;
    int value;
    bool keys, drag;
    public event EventHandler Changed;
    public int Value
    {
        get { return value; }
        set
        {
            int v = Math.Max(min, Math.Min(max, value));
            if (v == this.value) return;
            this.value = v;
            Invalidate();
            if (Changed != null) Changed(this, EventArgs.Empty);
        }
    }
    public Slider(string icon, string text, string unit, int min, int max, int value)
    {
        this.icon = icon; this.unit = unit; this.min = min; this.max = max; this.value = value;
        Text = text;
        AccessibleName = text;
        AccessibleRole = AccessibleRole.Slider;
        TabStop = true;
        grow = new Tween(0, 120, delegate { Invalidate(); });
        SetStyle(Row.Styles, true);
    }
    int Knob { get { return Ui.S(20); } }
    int Start { get { return Ui.S(138); } }
    int Span { get { return Math.Max(Ui.S(40), Width - Start - Ui.S(58)); } }
    void Set(int x) { Value = min + (int)Math.Round((double)(x - Start - Knob / 2) / (Span - Knob) * (max - min)); }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        keys = false; Focus();
        drag = e.Button == MouseButtons.Left && e.X >= Start - Ui.S(6);
        if (drag) Set(e.X);
    }
    protected override void OnMouseMove(MouseEventArgs e) { if (drag) Set(e.X); }
    protected override void OnMouseUp(MouseEventArgs e) { drag = false; }
    protected override void OnMouseEnter(EventArgs e) { grow.To(1); }
    protected override void OnMouseLeave(EventArgs e) { grow.To(0); }
    protected override bool IsInputKey(Keys k) { return k == Keys.Left || k == Keys.Right || k == Keys.Up || k == Keys.Down || base.IsInputKey(k); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Left || e.KeyCode == Keys.Down) Value--;
        else if (e.KeyCode == Keys.Right || e.KeyCode == Keys.Up) Value++;
        base.OnKeyDown(e);
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Tab) keys = true; Invalidate(); base.OnKeyUp(e); }
    protected override void OnLostFocus(EventArgs e) { keys = false; Invalidate(); base.OnLostFocus(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        Row.Draw(g, this, icon, false, Start);
        float t = Ui.S(4), y = Height / 2f, k = Knob, x = Start + (float)(value - min) / (max - min) * (Span - k);
        Ui.Fill(g, Ui.Track, Start, y - t / 2, Span, t, t / 2);
        Ui.Fill(g, Ui.Solid, Start, y - t / 2, x - Start + k / 2, t, t / 2);
        float d = k * (0.5f + 0.12f * grow.Value);
        Ui.Fill(g, Ui.Border, x, y - k / 2, k, k, k / 2);
        Ui.Fill(g, Ui.Hover, x + 1, y - k / 2 + 1, k - 2, k - 2, k / 2);
        Ui.Fill(g, Ui.Solid, x + k / 2 - d / 2, y - d / 2, d, d, d / 2);
        Ui.Write(g, value + unit, Row.Label, Ui.Muted, new Rectangle(Width - Ui.S(56), 0, Ui.S(42), Height), TextFormatFlags.Right);
        if (Focused && keys) Row.Focus(g, this);
    }
}

// A rounded card holding rows.
class Group : Panel
{
    public const int RowHeight = 44;
    public Group(params Control[] rows)
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Controls.AddRange(rows);
        for (int i = 0; i < rows.Length; i++) rows[i].TabIndex = i;
    }
    static readonly Font heading = Ui.Font(12, true);
    public string Title;
    int Head { get { return Title == null ? 0 : Ui.S(30); } }
    public int Needed { get { return Ui.S(RowHeight) * Controls.Count + Ui.S(8) + Head; } }
    public void Replace(List<Control> rows)
    {
        SuspendLayout();
        while (Controls.Count > 0) Controls[0].Dispose();
        Controls.AddRange(rows.ToArray());
        for (int i = 0; i < rows.Count; i++) rows[i].TabIndex = i;
        ResumeLayout(true);
        Invalidate();
    }
    protected override void OnLayout(LayoutEventArgs e)
    {
        for (int i = 0; i < Controls.Count; i++)
            Controls[i].SetBounds(Ui.S(4), Head + Ui.S(4) + i * Ui.S(RowHeight), Math.Max(1, Width - Ui.S(8)), Ui.S(RowHeight));
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(Ui.Back);
        Ui.Smooth(e.Graphics);
        Ui.Panel(e.Graphics, Width, Height, Ui.S(12));
        if (Title != null) Ui.Write(e.Graphics, Title, heading, Ui.Muted, new Rectangle(Ui.S(16), Ui.S(8), Width - Ui.S(32), Ui.S(24)), TextFormatFlags.Left);
    }
}

class Note : Control
{
    public Note(string text, float px, bool strong, bool quiet)
    {
        Text = text;
        Font = Ui.Font(px, strong);
        ForeColor = quiet ? Ui.Muted : Ui.Text;
        BackColor = Ui.Back;
        TabStop = false;
        AccessibleRole = AccessibleRole.StaticText;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false);
    }
    const TextFormatFlags Flags = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
    public int NeededFor(int width) { return TextRenderer.MeasureText(Text, Font, new Size(width, 10000), Flags).Height + Ui.S(4); }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(BackColor);
        TextRenderer.DrawText(e.Graphics, Text, Font, ClientRectangle, ForeColor, Flags);
    }
}

// A row that only gives information.
class InfoRow : Control
{
    readonly string icon, value;
    public InfoRow(string icon, string text, string value)
    {
        this.icon = icon; this.value = value;
        Text = text;
        AccessibleName = value == "" ? text : text + ": " + value;
        AccessibleRole = AccessibleRole.StaticText;
        TabStop = false;
        SetStyle(Row.Styles, true);
        SetStyle(ControlStyles.Selectable, false);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        int need = value == "" ? 0 : TextRenderer.MeasureText(e.Graphics, value, Row.Label, Size.Empty, TextFormatFlags.NoPadding).Width;
        int right = Width - Ui.S(14), x = value == "" ? right : Math.Max(right - need - Ui.S(2), Ui.S(150));
        Row.Draw(e.Graphics, this, icon, false, x);
        if (value != "") Ui.Write(e.Graphics, value, Row.Label, Ui.Muted, new Rectangle(x, 0, right - x, Height), TextFormatFlags.Right);
    }
}

// Top card on the About page, with the same teal glow as the team app's home card.
class Hero : Control
{
    readonly Font big = Ui.Font(24, true), small = Ui.Font(14, false);
    public Hero()
    {
        AccessibleName = "TQ Flyouts, version " + About.Version;
        TabStop = false;
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        SetStyle(ControlStyles.Selectable, false);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Ui.Back);
        Ui.Smooth(g);
        Ui.Panel(g, Width, Height, Ui.S(16));
        using (GraphicsPath p = Ui.Round(1, 1, Width - 2, Height - 2, Ui.S(16) - 1))
        using (LinearGradientBrush b = new LinearGradientBrush(new Rectangle(0, -1, Width + 1, Height + 2), Color.FromArgb(0, 0x0F, 0x76, 0x6E), Color.FromArgb(200, 0x0F, 0x76, 0x6E), 20f))
        {
            Blend k = new Blend();
            k.Positions = new float[] { 0, 0.45f, 1 };
            k.Factors = new float[] { 0, 0.08f, 1 };
            b.Blend = k;
            g.FillPath(b, p);
        }
        int s = Ui.S(72), x = Ui.S(20) + s + Ui.S(18), w = Math.Max(1, Width - x - Ui.S(12)), y = Height / 2;
        Ui.Logo(g, Ui.S(20), (Height - s) / 2f, s);
        Ui.Write(g, "TQ Flyouts", big, Ui.Text, new Rectangle(x, y - Ui.S(40), w, Ui.S(34)), TextFormatFlags.Left);
        Ui.Write(g, "Version " + About.Version, small, Ui.Accent, new Rectangle(x, y - Ui.S(4), w, Ui.S(20)), TextFormatFlags.Left);
        Ui.Write(g, "By TQ Marketing", small, Ui.Muted, new Rectangle(x, y + Ui.S(18), w, Ui.S(20)), TextFormatFlags.Left);
    }
}

class Pill : Button
{
    readonly bool main;
    bool hover;
    public Pill(string text, bool main, DialogResult result)
    {
        this.main = main;
        Text = text;
        DialogResult = result;
        Font = Ui.Font(14, main);
        Size = new Size(TextRenderer.MeasureText(text, Font).Width + Ui.S(36), Ui.S(36));
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Ui.Back);
        Ui.Smooth(g);
        Color c = main ? Ui.Solid : Ui.Hover;
        Ui.Fill(g, hover ? Ui.Mix(c, Color.White, 0.12f) : c, 0, 0, Width, Height, Ui.S(10));
        Ui.Write(g, Text, Font, main ? Ui.OnAccent : Ui.Text, ClientRectangle, TextFormatFlags.HorizontalCenter);
        if (Focused && ShowFocusCues) using (GraphicsPath p = Ui.Round(Ui.S(3), Ui.S(3), Width - Ui.S(6), Height - Ui.S(6), Ui.S(7))) using (Pen n = new Pen(main ? Ui.OnAccent : Ui.Text, Ui.Scale)) g.DrawPath(n, p);
    }
}

// Small message window in the app's own style. Pass no "no" text for a plain message.
class Ask : Form
{
    Ask(string title, string text, string yes, string no, Icon icon)
    {
        Text = title;
        if (icon != null) Icon = icon;
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        ShowInTaskbar = icon == null;
        StartPosition = icon == null ? FormStartPosition.CenterScreen : FormStartPosition.CenterParent;
        BackColor = Ui.Back;
        int m = Ui.S(22), w = Ui.S(380);
        Note head = new Note(title, 18, true, false), body = new Note(text, 14, false, true);
        head.SetBounds(m, m, w - 2 * m, head.NeededFor(w - 2 * m));
        body.SetBounds(m, head.Bottom + Ui.S(6), w - 2 * m, body.NeededFor(w - 2 * m));
        Pill ok = new Pill(yes, true, DialogResult.OK);
        ok.Location = new Point(w - m - ok.Width, body.Bottom + Ui.S(22));
        Controls.AddRange(new Control[] { head, body, ok });
        AcceptButton = CancelButton = ok;
        if (no != null)
        {
            Pill cancel = new Pill(no, false, DialogResult.Cancel);
            cancel.Location = new Point(ok.Left - cancel.Width - Ui.S(8), ok.Top);
            Controls.Add(cancel);
            CancelButton = cancel;
        }
        ClientSize = new Size(w, ok.Bottom + m);
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 20, 1);
        Native.Dwm(Handle, 35, ColorTranslator.ToWin32(Ui.Back));
    }
    public static bool Show(Form owner, string title, string text, string yes, string no)
    {
        using (Ask a = new Ask(title, text, yes, no, owner == null ? null : owner.Icon))
            return (owner == null ? a.ShowDialog() : a.ShowDialog(owner)) == DialogResult.OK;
    }
}

// Looks for a newer version on GitHub, downloads it, checks it and swaps it in.
// GitHub Actions builds the file (see .github/workflows/build.yml in the project).
static class Updates
{
    const string Base = "https://github.com/samrob919/TQFlyouts/releases/latest/download/";
    public static string Status = "Check for updates";
    public static Action<bool> Changed;      // true: a new version was just found by the automatic check
    static string version, file, hash, announced;
    static int busy;
    static string Exe { get { return Application.ExecutablePath; } }
    static readonly System.Threading.Timer timer = new System.Threading.Timer(delegate { if (version == null) Check(true); });

    public static void Start()
    {
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;   // TLS 1.2, which GitHub needs
        foreach (string x in new string[] { ".old", ".new" }) try { File.Delete(Exe + x); } catch (Exception) { }
        timer.Change(20000, 6 * 60 * 60 * 1000);
    }
    // What the button does: installs an update if there is one, otherwise looks for one.
    public static void Run()
    {
        ThreadPool.QueueUserWorkItem(delegate { if (version != null) Install(); else Check(false); });
    }
    static void Say(string text) { Status = text; if (Changed != null) Changed(false); }

    // One line per app: name|version|file|sha256
    public static string[] Find(string list)
    {
        foreach (string line in list.Split('\n'))
        {
            string[] p = line.Trim().Split('|');
            if (p.Length == 4 && p[0] == "flyouts") return p;
        }
        return null;
    }
    static void Check(bool quiet)
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;
        try
        {
            if (!quiet) Say("Checking...");
            string[] p;
            using (WebClient c = new WebClient()) p = Find(c.DownloadString(Base + "versions.txt"));
            if (p == null) throw new InvalidDataException();
            if (new Version(p[1]) > new Version(About.Version))
            {
                version = p[1]; file = p[2]; hash = p[3];
                Say("Update to version " + version);
                if (quiet && announced != version) { announced = version; if (Changed != null) Changed(true); }
            }
            else if (!quiet) Say("You're up to date");
        }
        catch (Exception) { if (!quiet) Say("Couldn't check. Try again"); }
        finally { busy = 0; }
    }
    static void Install()
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;
        string fresh = Exe + ".new", old = Exe + ".old";
        try
        {
            Say("Downloading version " + version + "...");
            using (WebClient c = new WebClient()) c.DownloadFile(Base + file, fresh);
            string actual;
            using (System.Security.Cryptography.SHA256 sha = System.Security.Cryptography.SHA256.Create())
            using (FileStream f = File.OpenRead(fresh)) actual = BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "");
            if (!actual.Equals(hash, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException();
            // Windows lets a running program be renamed, though not overwritten.
            File.Delete(old);
            File.Move(Exe, old);
            try { File.Move(fresh, Exe); } catch (Exception) { File.Move(old, Exe); throw; }
            Say("Restarting...");
            ProcessStartInfo p = new ProcessStartInfo("cmd.exe", "/c ping -n 4 127.0.0.1 >nul & start \"\" \"" + Exe + "\" /setup");
            p.CreateNoWindow = true;
            p.UseShellExecute = false;
            Process.Start(p);
            using (EventWaitHandle quit = new EventWaitHandle(false, EventResetMode.AutoReset, "TQFlyouts_Quit")) quit.Set();
        }
        catch (Exception)
        {
            try { File.Delete(fresh); } catch (Exception) { }
            Say("Update failed. Try again");
        }
        finally { busy = 0; }
    }
}

static class About
{
    public const string Version = "2.3.0", Website = "https://tq-marketing.co.uk";
    public const string Licences =
        "TQ Flyouts\r\n(c) 2027 TQ Marketing\r\n\r\n" +
        "It includes these open-source parts:\r\n\r\n" +
        "DM Sans (font)\r\nCopyright 2014 The DM Sans Project Authors (https://github.com/googlefonts/dm-fonts)\r\nSIL Open Font License, Version 1.1: https://openfontlicense.org\r\n\r\n" +
        "Song words come from LRCLIB (https://lrclib.net), a free lyrics library.\r\n\r\n" +
        "Fluent UI System Icons\r\nMIT License\r\nCopyright (c) 2020 Microsoft Corporation\r\n\r\n" +
        "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:\r\n\r\n" +
        "The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.\r\n\r\n" +
        "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.\r\n";
}

class LicenceForm : Form
{
    readonly TextBox box = new TextBox();
    public LicenceForm()
    {
        Text = "Licences";
        AutoScaleMode = AutoScaleMode.None;
        StartPosition = FormStartPosition.CenterParent;
        MaximizeBox = MinimizeBox = false;
        ShowInTaskbar = false;
        KeyPreview = true;
        BackColor = Ui.Back;
        ClientSize = new Size(Ui.S(520), Ui.S(440));
        Padding = new Padding(Ui.S(18), Ui.S(8), Ui.S(8), Ui.S(18));
        box.Multiline = true;
        box.ReadOnly = true;
        box.ScrollBars = ScrollBars.Vertical;
        box.BorderStyle = BorderStyle.None;
        box.BackColor = Ui.Back;
        box.ForeColor = Ui.Muted;
        box.Font = Ui.Font(13, false);
        box.Dock = DockStyle.Fill;
        box.Text = About.Licences;
        box.Select(0, 0);
        Controls.Add(box);
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 20, 1);
        Native.Dwm(Handle, 35, ColorTranslator.ToWin32(Ui.Back));
        Native.Theme(box.Handle, "DarkMode_Explorer");
    }
    protected override void OnKeyDown(KeyEventArgs e) { if (e.KeyCode == Keys.Escape) Close(); base.OnKeyDown(e); }
}

// One button in the side menu.
class NavItem : Control
{
    static readonly Font normal = Ui.Font(14, false), strong = Ui.Font(14, true);
    readonly string icon;
    bool hover, keys, selected;
    public bool Compact;
    public bool Selected { get { return selected; } set { selected = value; AccessibleDescription = value ? "Current page" : ""; Invalidate(); } }
    public NavItem(string icon, string text)
    {
        this.icon = icon;
        Text = text;
        AccessibleName = text;
        AccessibleRole = AccessibleRole.PushButton;
        TabStop = true;
        SetStyle(Row.Styles, true);
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { keys = false; Focus(); }
    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Space || e.KeyCode == Keys.Enter) OnClick(EventArgs.Empty);
        base.OnKeyDown(e);
    }
    protected override void OnKeyUp(KeyEventArgs e) { if (e.KeyCode == Keys.Tab) keys = true; Invalidate(); base.OnKeyUp(e); }
    protected override void OnLostFocus(EventArgs e) { keys = false; Invalidate(); base.OnLostFocus(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Ui.Back);
        Ui.Smooth(g);
        if (selected) Ui.Fill(g, Ui.Mix(Ui.Back, Ui.Accent, 0.16f), 0, 0, Width, Height, Ui.S(10));
        else if (hover) Ui.Fill(g, Ui.Card, 0, 0, Width, Height, Ui.S(10));
        Color c = selected ? Ui.Accent : Ui.Muted;
        Icons.Draw(g, icon, c, Compact ? Width / 2f : Ui.S(22), Height / 2f, Ui.S(20));
        if (!Compact) Ui.Write(g, Text, selected ? strong : normal, selected ? Ui.Accent : Ui.Text, new Rectangle(Ui.S(44), 0, Width - Ui.S(48), Height), TextFormatFlags.Left);
        if (Focused && keys) Row.Focus(g, this);
    }
}

// One page: a heading, then its cards from top to bottom. Scrolls when it doesn't fit.
class PageView : Panel
{
    public readonly NavItem Button;
    readonly Control[] items;
    public PageView(string icon, string title, params Control[] content)
    {
        Button = new NavItem(icon, title);
        Note head = new Note(title, 24, true, false);
        items = new Control[content.Length + 1];
        items[0] = head;
        content.CopyTo(items, 1);
        DoubleBuffered = true;
        AutoScroll = true;
        BackColor = Ui.Back;
        Visible = false;
        Controls.AddRange(items);
        for (int i = 0; i < items.Length; i++) items[i].TabIndex = i;
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Native.Theme(Handle, "DarkMode_Explorer"); }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Arrange(); }
    static int HeightOf(Control c, int w)
    {
        Group g = c as Group;
        if (g != null) return g.Needed;
        Note n = c as Note;
        if (n != null) return n.NeededFor(w);
        return c is Hero ? Ui.S(124) : 0;   // 0: takes the spare space
    }
    public void Arrange()
    {
        if (items == null || ClientSize.Width < Ui.S(60)) return;
        int m = Ui.S(20), gap = Ui.S(10), w = Math.Min(ClientSize.Width - 2 * m, Ui.S(720)), rest = 2 * m - gap;
        foreach (Control c in items) rest += HeightOf(c, w) + gap;
        int spare = Math.Max(Ui.S(170), Math.Min(Ui.S(340), ClientSize.Height - rest));
        SuspendLayout();
        Point o = AutoScrollPosition;
        int y = m;
        foreach (Control c in items)
        {
            int h = HeightOf(c, w);
            if (h == 0) h = spare;
            c.SetBounds(m + o.X, y + o.Y, w, h);
            y += h + gap;
        }
        AutoScrollMinSize = new Size(0, y - gap + m);
        ResumeLayout();
    }
}

// Extra icons for the pop-up, in the same 20 x 20 style as the rest.
static class Icons2
{
    public const string SpeakerBody = "M12 3a1 1 0 0 0-1.68-.73l-3.88 3.6A.5.5 0 0 1 6.1 6H3.5C2.67 6 2 6.67 2 7.5v5c0 .83.67 1.5 1.5 1.5h2.6a.5.5 0 0 1 .34.13l3.88 3.6a1 1 0 0 0 1.68-.74zM7.12 6.6 11 3v14l-3.88-3.6A1.5 1.5 0 0 0 6.1 13H3.5a.5.5 0 0 1-.5-.5v-5c0-.28.22-.5.5-.5h2.6c.38 0 .75-.14 1.02-.4";
    public const string SpeakerOff = SpeakerBody + "M14.15 7.65a.5.5 0 0 1 .7 0L16.5 9.29l1.65-1.64a.5.5 0 0 1 .7.7L17.21 10l1.64 1.65a.5.5 0 0 1-.7.7L16.5 10.71l-1.65 1.64a.5.5 0 0 1-.7-.7L15.79 10l-1.64-1.65a.5.5 0 0 1 0-.7";
    public const string PlayFill = "M5 4.5a1.5 1.5 0 0 1 2.22-1.31l10 5.5a1.5 1.5 0 0 1 0 2.62l-10 5.5A1.5 1.5 0 0 1 5 15.5z";
    public const string PauseFill = "M5 2h2a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zm8 0h2a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-2a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z";
    public const string NextFill = "M17 3.5a.5.5 0 0 0-1 0v13a.5.5 0 1 0 1 0zM3 4.25c0-1 1.12-1.6 1.95-1.04l8.5 5.71c.73.5.73 1.57 0 2.07l-8.5 5.8A1.25 1.25 0 0 1 3 15.75z";
    public const string Heart = "M10 17.5 8.9 16.5C4.9 12.9 2.5 10.7 2.5 7.9 2.5 5.6 4.3 3.8 6.6 3.8c1.3 0 2.5.6 3.4 1.6.9-1 2.1-1.6 3.4-1.6 2.3 0 4.1 1.8 4.1 4.1 0 2.8-2.4 5-6.4 8.6z";
    public const string Words = "M3 5.5a.5.5 0 0 1 .5-.5h13a.5.5 0 0 1 0 1h-13a.5.5 0 0 1-.5-.5m0 4a.5.5 0 0 1 .5-.5h13a.5.5 0 0 1 0 1h-13a.5.5 0 0 1-.5-.5m.5 3.5a.5.5 0 0 0 0 1h8a.5.5 0 0 0 0-1z";
    public const string Plane = "M17.5 10c0-.6-.5-1-1.2-1H12L8.5 3H7l2 6H5L3.8 7.5H2.5l.8 2.5-.8 2.5h1.3L5 11h4l-2 6h1.5l3.5-6h4.3c.7 0 1.2-.4 1.2-1z";
    public const string Check = "M15.85 5.65c.2.2.2.5 0 .7l-8 8a.5.5 0 0 1-.7 0l-3-3a.5.5 0 0 1 .7-.7L7.5 13.29l7.65-7.64c.2-.2.5-.2.7 0";
    public const string Apps = "M4.5 3A1.5 1.5 0 0 0 3 4.5v3A1.5 1.5 0 0 0 4.5 9h3A1.5 1.5 0 0 0 9 7.5v-3A1.5 1.5 0 0 0 7.5 3zM4 4.5c0-.28.22-.5.5-.5h3c.28 0 .5.22.5.5v3a.5.5 0 0 1-.5.5h-3a.5.5 0 0 1-.5-.5zM12.5 3A1.5 1.5 0 0 0 11 4.5v3A1.5 1.5 0 0 0 12.5 9h3A1.5 1.5 0 0 0 17 7.5v-3A1.5 1.5 0 0 0 15.5 3zM12 4.5c0-.28.22-.5.5-.5h3c.28 0 .5.22.5.5v3a.5.5 0 0 1-.5.5h-3a.5.5 0 0 1-.5-.5zM3 12.5A1.5 1.5 0 0 1 4.5 11h3A1.5 1.5 0 0 1 9 12.5v3A1.5 1.5 0 0 1 7.5 17h-3A1.5 1.5 0 0 1 3 15.5zm1.5-.5a.5.5 0 0 0-.5.5v3c0 .28.22.5.5.5h3a.5.5 0 0 0 .5-.5v-3a.5.5 0 0 0-.5-.5zm8-1a1.5 1.5 0 0 0-1.5 1.5v3a1.5 1.5 0 0 0 1.5 1.5h3a1.5 1.5 0 0 0 1.5-1.5v-3a1.5 1.5 0 0 0-1.5-1.5zm-.5 1.5c0-.28.22-.5.5-.5h3c.28 0 .5.22.5.5v3a.5.5 0 0 1-.5.5h-3a.5.5 0 0 1-.5-.5z";
    public const string Close = "M4.15 4.15a.5.5 0 0 1 .7 0L10 9.29l5.15-5.14a.5.5 0 0 1 .7.7L10.71 10l5.14 5.15a.5.5 0 0 1-.7.7L10 10.71l-5.15 5.14a.5.5 0 0 1-.7-.7L9.29 10 4.15 4.85a.5.5 0 0 1 0-.7";
    public const string Pin = "M13.3 2.3a1 1 0 0 1 1.4 0l3 3a1 1 0 0 1 0 1.4L14.6 9.8l.7 3.5a.5.5 0 0 1-.14.45l-1.5 1.5a.5.5 0 0 1-.7 0L9.5 11.7l-5.65 5.65a.5.5 0 0 1-.7-.7L8.8 11 5.35 7.56a.5.5 0 0 1 0-.7l1.5-1.5a.5.5 0 0 1 .45-.14l3.5.7zm.7.7L10.9 6.1a.5.5 0 0 1-.45.14l-3.36-.67-.99.99 7.33 7.33.99-.99-.67-3.36a.5.5 0 0 1 .14-.45L17 5.7z";
    public const string PinFill = "M13.3 2.3a1 1 0 0 1 1.4 0l3 3a1 1 0 0 1 0 1.4L14.6 9.8l.7 3.5a.5.5 0 0 1-.14.45l-1.5 1.5a.5.5 0 0 1-.7 0L9.5 11.7l-5.65 5.65a.5.5 0 0 1-.7-.7L8.8 11 5.35 7.56a.5.5 0 0 1 0-.7l1.5-1.5a.5.5 0 0 1 .45-.14l3.5.7z";
    public const string Move = "M3 7.5a.5.5 0 0 1 .5-.5h13a.5.5 0 0 1 0 1h-13a.5.5 0 0 1-.5-.5m0 5a.5.5 0 0 1 .5-.5h13a.5.5 0 0 1 0 1h-13a.5.5 0 0 1-.5-.5";
    public const string Bolt = "M11 2 5 11h4l-1 7 6-9h-4z";
}

// The pop-up: volume and music, brightness, or a short message (lock keys, airplane mode, battery, microphone).
class Popup : Form
{
    public enum Kinds { Volume, Brightness, Note }
    class Hit { public Rectangle R; public string Id; public Hit(Rectangle r, string id) { R = r; Id = id; } }

    Kinds kind;
    string noteIcon, noteText;
    int noteLevel = -1;
    bool noteCharging;
    bool devicesOpen, appsOpen;
    List<SoundDevice> devices = new List<SoundDevice>();
    List<AppSound> apps = new List<AppSound>();
    Song song;
    Lyrics lyrics;
    int lyricTop;            // for words without times: the first line shown
    readonly List<Hit> hits = new List<Hit>();
    readonly Dictionary<string, Rectangle> sliders = new Dictionary<string, Rectangle>();
    string drag, down, over;
    bool inside;
    int hideAt;
    readonly System.Windows.Forms.Timer tick = new System.Windows.Forms.Timer();
    readonly Tween fade;
    readonly Font title = Ui.Font(16, true), big = Ui.Font(14, true), body = Ui.Font(13, false), small = Ui.Font(12, false), tiny = Ui.Font(11, false), number = Ui.Font(14, false);
    Font lyricFont, lyricNow;
    public Action Opened, OpenSettings;
    bool pinned, moving;
    Point grab;

    public Popup()
    {
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        DoubleBuffered = true;
        BackColor = Ui.Card;
        Text = "TQ Flyouts";
        Opacity = 0.01;
        ClientSize = new Size(Ui.S(352), Ui.S(64));
        fade = new Tween(0, 150, delegate(float t) { Opacity = Math.Max(0.01, t); Place(t); });
        fade.Done = delegate { if (fade.Value == 0) { Hide(); Media.Fast = false; devicesOpen = appsOpen = false; pinned = false; } };
        tick.Interval = 200;
        tick.Tick += delegate { Tick(); };
        Fonts();
    }
    void Fonts()
    {
        lyricFont = Ui.Font(Settings.LargeLyrics ? 17 : 13, false);
        lyricNow = Ui.Font(Settings.LargeLyrics ? 17 : 13, true);
    }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x80 | 0x8; return p; }   // no activate, tool window, topmost
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 33, 2);   // rounded corners on Windows 11
        Native.Dwm(Handle, 34, ColorTranslator.ToWin32(Ui.Border));
    }
    public bool Showing { get { return Visible && fade.Value > 0.5f; } }
    public Kinds Kind { get { return kind; } }

    // --- Showing -------------------------------------------------------------------------------
    public void ShowVolume() { Open(Kinds.Volume); }
    public void ShowBrightness() { Open(Kinds.Brightness); }
    public void ShowNote(string icon, string text, int level, bool charging)
    {
        noteIcon = icon; noteText = text; noteLevel = level; noteCharging = charging;
        Open(Kinds.Note);
    }
    void Open(Kinds k)
    {
        if (k != kind) { devicesOpen = appsOpen = false; }
        kind = k;
        if (k == Kinds.Volume) { song = Media.Current; Media.Fast = true; Media.Poke(); }
        Fonts();
        Native.HideFromCapture(Handle, Meeting.On);
        Measure();
        hideAt = Environment.TickCount + Settings.Timeout;
        Place(fade.Value);
        if (!Visible) { fade.Jump(0); Opacity = 0.01; Show(); }
        fade.To(1);
        tick.Start();
        Invalidate();
        if (Opened != null) Opened();
    }
    public void Close2() { fade.To(0); }
    void Place(float t)
    {
        if (moving) return;
        if (Settings.Place == 6 && Settings.CustomX != -1)
        {
            Rectangle s = Screen.FromPoint(new Point(Settings.CustomX, Settings.CustomY)).WorkingArea;
            Location = new Point(Math.Max(s.Left, Math.Min(s.Right - Width, Settings.CustomX)), Math.Max(s.Top, Math.Min(s.Bottom - Height, Settings.CustomY - Ui.S(12 * (1 - t)))));
            return;
        }
        Rectangle a = Screen.PrimaryScreen.WorkingArea;
        int m = Ui.S(16), p = Settings.Place == 6 ? 0 : Settings.Place, x, y, slide = Ui.S(12 * (1 - t));
        x = p % 3 == 0 ? a.Left + m : p % 3 == 1 ? a.Left + (a.Width - Width) / 2 : a.Right - Width - m;
        y = p < 3 ? a.Top + m - slide : a.Bottom - Height - m + slide;
        Location = new Point(x, y);
    }
    void Measure()
    {
        int h = Layout(null);
        if (h != ClientSize.Height)
        {
            bool bottom = Settings.Place >= 3 && Settings.Place < 6;
            ClientSize = new Size(Ui.S(352), h);
            if (bottom || Visible) Place(fade.Value);
        }
    }

    void Tick()
    {
        if (!Visible) { tick.Stop(); return; }
        if (kind == Kinds.Volume)
        {
            Song now = Media.Current;
            if (now != song) { if (now == null || song == null || now.Key != song.Key) lyricTop = 0; song = now; }
            if (song != null && Settings.Lyrics && Settings.LyricsOpen) lyrics = LyricsLookup.For(song);
            if (song != null && song.App == "Spotify") Spotify.Refresh(false);
            Measure();
        }
        Invalidate();
        bool busy = inside || drag != null || pinned || moving;
        if (busy) hideAt = Math.Max(hideAt, Environment.TickCount + 1200);
        if (!busy && unchecked(Environment.TickCount - hideAt) > 0 && fade.Value == 1) fade.To(0);
    }

    // --- Layout (measures when g is null, otherwise also draws) -------------------------------------
    Color Accent
    {
        get
        {
            if (kind == Kinds.Volume && song != null && Settings.AlbumColours && song.Tint != Color.Empty) return song.Tint;
            return Ui.Solid;
        }
    }
    int Layout(Graphics g)
    {
        hits.Clear();
        sliders.Clear();
        int w = Ui.S(352), p = Ui.S(16), y = Ui.S(8);
        if (kind != Kinds.Note && Settings.TopBar) y = Bar(g, w);
        if (kind == Kinds.Brightness)
        {
            y = Row(g, y, Icons.Sun, "bright", Bright.Level / 100f, Bright.Level.ToString(), null);
            return y + Ui.S(8);
        }
        if (kind == Kinds.Note)
        {
            int h = Ui.S(56);
            if (g != null)
            {
                if (noteLevel >= 0) Battery(g, p + Ui.S(12), h / 2, noteLevel, noteCharging);
                else Icons.Draw(g, noteIcon, Ui.Text, p + Ui.S(12), h / 2f, Ui.S(22));
                Ui.Write(g, noteText, body, Ui.Text, new Rectangle(p + Ui.S(36), 0, w - p * 2 - Ui.S(36), h), TextFormatFlags.Left);
            }
            return h;
        }
        // Volume and music
        float v = Sound.Volume;
        bool muted = Sound.Muted;
        y = Row(g, y, muted ? Icons2.SpeakerOff : Icons.Speaker, "vol", v, !Sound.HasSpeakers ? "" : muted ? "Muted" : ((int)Math.Round(v * 100)).ToString(), "mute");
        // The speakers' name (click to switch) and the apps list.
        int rh = Ui.S(28);
        string name = Sound.DeviceName;
        Size ns = TextRenderer.MeasureText(name, small);
        int nameW = Math.Min(ns.Width, w - p * 2 - Ui.S(110));
        Rectangle dev = new Rectangle(p, y, nameW + Ui.S(24), rh), ap = new Rectangle(w - p - Ui.S(70), y, Ui.S(70), rh);
        hits.Add(new Hit(dev, "devices"));
        hits.Add(new Hit(ap, "apps"));
        if (g != null)
        {
            if (over == "devices") Ui.Fill(g, Ui.Hover, dev.X - Ui.S(6), dev.Y, dev.Width + Ui.S(6), dev.Height, Ui.S(6));
            if (over == "apps") Ui.Fill(g, Ui.Hover, ap.X, ap.Y, ap.Width + Ui.S(6), ap.Height, Ui.S(6));
            Ui.Write(g, name, small, Ui.Muted, new Rectangle(p, y, nameW, rh), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            Arrow(g, p + nameW + Ui.S(12), y + rh / 2f, devicesOpen);
            Ui.Write(g, "Apps", small, Ui.Muted, new Rectangle(ap.X, y, Ui.S(40), rh), TextFormatFlags.Right);
            Arrow(g, ap.X + Ui.S(52), y + rh / 2f, appsOpen);
        }
        y += rh + Ui.S(4);
        if (devicesOpen)
        {
            for (int i = 0; i < devices.Count; i++)
            {
                Rectangle r = new Rectangle(p - Ui.S(6), y, w - p * 2 + Ui.S(12), Ui.S(34));
                hits.Add(new Hit(r, "dev:" + i));
                if (g != null)
                {
                    if (over == "dev:" + i) Ui.Fill(g, Ui.Hover, r.X, r.Y, r.Width, r.Height, Ui.S(8));
                    if (devices[i].Default) Icons.Draw(g, Icons2.Check, Accent, p + Ui.S(8), y + Ui.S(17), Ui.S(16));
                    Ui.Write(g, devices[i].Name, body, devices[i].Default ? Ui.Text : Ui.Muted, new Rectangle(p + Ui.S(26), y, w - p * 2 - Ui.S(26), Ui.S(34)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
                }
                y += Ui.S(34);
            }
            if (devices.Count == 0) { if (g != null) Ui.Write(g, "No speakers found", small, Ui.Muted, new Rectangle(p, y, w - p * 2, Ui.S(30)), TextFormatFlags.Left); y += Ui.S(30); }
            y += Ui.S(6);
        }
        if (appsOpen)
        {
            for (int i = 0; i < apps.Count; i++)
            {
                if (g != null) Ui.Write(g, apps[i].Name, tiny, Ui.Muted, new Rectangle(p, y, w - p * 2, Ui.S(18)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
                y += Ui.S(16);
                y = Row(g, y - Ui.S(4), apps[i].Muted ? Icons2.SpeakerOff : Icons.Speaker, "app:" + i, apps[i].Volume, apps[i].Muted ? "Muted" : ((int)Math.Round(apps[i].Volume * 100)).ToString(), "amute:" + i) - Ui.S(4);
            }
            if (apps.Count == 0) { if (g != null) Ui.Write(g, "No apps are playing sound", small, Ui.Muted, new Rectangle(p, y, w - p * 2, Ui.S(30)), TextFormatFlags.Left); y += Ui.S(30); }
            y += Ui.S(6);
        }
        if (song != null && !(Meeting.On && Settings.HideInMeetings))
        {
            y = Tabs(g, y, w);
            y = Card(g, y + Ui.S(2), w);
        }
        return y + Ui.S(8);
    }
    // The bar along the top: settings and position on the left, a handle to drag it by, pin and close on the right.
    int Bar(Graphics g, int w)
    {
        int h = Ui.S(34), b = Ui.S(30), y = Ui.S(4);
        hits.Add(new Hit(new Rectangle(0, 0, w, h), "bar"));
        Color idle = inside ? Ui.Muted : Ui.Mix(Ui.Card, Ui.Muted, 0.55f);   // quiet until the pointer is over the pop-up
        TopButton(g, new Rectangle(Ui.S(8), y, b, b), "set", Icons.Settings, idle);
        TopButton(g, new Rectangle(Ui.S(8) + b, y, b, b), "align", Icons.Width, idle);
        TopButton(g, new Rectangle(w - Ui.S(8) - b, y, b, b), "close", Icons2.Close, idle);
        TopButton(g, new Rectangle(w - Ui.S(8) - b * 2, y, b, b), "pin", pinned ? Icons2.PinFill : Icons2.Pin, pinned ? Accent : idle);
        if (g != null)
        {
            float gw = Ui.S(32), gh = Ui.S(4);
            Ui.Fill(g, over == "bar" || moving ? Ui.Muted : Ui.Border, (w - gw) / 2, y + b / 2f - gh / 2, gw, gh, gh / 2);   // the handle
        }
        return h;
    }
    void TopButton(Graphics g, Rectangle r, string id, string icon, Color c)
    {
        hits.Add(new Hit(r, id));
        if (g == null) return;
        if (over == id) Ui.Fill(g, Ui.Hover, r.X + Ui.S(2), r.Y + Ui.S(2), r.Width - Ui.S(4), r.Height - Ui.S(4), Ui.S(8));
        Icons.Draw(g, icon, over == id ? Ui.Text : c, r.X + r.Width / 2f, r.Y + r.Height / 2f, Ui.S(15));
    }
    static void Arrow(Graphics g, float cx, float cy, bool open)
    {
        GraphicsState st = g.Save();
        g.TranslateTransform(cx, cy);
        if (open) g.RotateTransform(180);
        Icons.Draw(g, Icons.Chevron, Ui.Muted, 0, 0, Ui.S(14));
        g.Restore(st);
    }
    // An icon, a slider and its number.
    int Row(Graphics g, int y, string icon, string id, float value, string text, string iconId)
    {
        int w = Ui.S(352), p = Ui.S(16), h = Ui.S(44);
        Rectangle ir = new Rectangle(p - Ui.S(6), y + Ui.S(6), Ui.S(36), h - Ui.S(12));
        Rectangle track = new Rectangle(p + Ui.S(40), y, w - p * 2 - Ui.S(40) - Ui.S(44), h);
        if (iconId != null) hits.Add(new Hit(ir, iconId));
        hits.Add(new Hit(track, id));
        sliders[id] = track;
        if (g != null)
        {
            if (iconId != null && over == iconId) Ui.Fill(g, Ui.Hover, ir.X, ir.Y, ir.Width, ir.Height, Ui.S(8));
            Icons.Draw(g, icon, Ui.Text, p + Ui.S(12), y + h / 2f, Ui.S(20));
            bool off = text == "Muted";
            Color fill = off ? Ui.Muted : Accent;
            float t = Ui.S(6), ty = y + (h - t) / 2f, v = Math.Max(0, Math.Min(1, value));
            Ui.Fill(g, Ui.Mix(Ui.Card, Ui.Track, 0.7f), track.X, ty, track.Width, t, t / 2);
            Ui.Fill(g, off ? Ui.Mix(Ui.Track, Ui.Muted, 0.35f) : Accent, track.X, ty, Math.Max(t, track.Width * v), t, t / 2);
            float k = Ui.S(drag == id || over == id ? 18 : 16), kx = track.X + track.Width * v - k / 2, ky = y + h / 2f - k / 2;
            using (SolidBrush b = new SolidBrush(Color.FromArgb(70, 0, 0, 0))) g.FillEllipse(b, kx, ky + Ui.S(1.5), k, k);   // soft shadow
            using (SolidBrush b = new SolidBrush(off ? Ui.Muted : Ui.Text)) g.FillEllipse(b, kx, ky, k, k);
            using (SolidBrush b = new SolidBrush(fill)) g.FillEllipse(b, kx + k * 0.3f, ky + k * 0.3f, k * 0.4f, k * 0.4f);
            if (off) Ui.Write(g, text, small, Ui.Muted, new Rectangle(w - p - Ui.S(46), y, Ui.S(46), h), TextFormatFlags.Right);
            else Ui.Write(g, text, number, Ui.Text, new Rectangle(w - p - Ui.S(38), y, Ui.S(38), h), TextFormatFlags.Right);
        }
        return y + h;
    }

    // The music card: album art, song, buttons, the seek bar, Up next and the words.
    int Card(Graphics g, int y, int w)
    {
        int cx = Ui.S(8), cw = w - Ui.S(16), pad = Ui.S(14), art = Ui.S(76), top = y;
        bool spotify = song.App == "Spotify" && Spotify.Connected;
        bool heart = spotify && Spotify.TrackUri != null;
        int small2 = Ui.S(32), extras = (Settings.Lyrics ? 1 : 0) + (heart ? 1 : 0);
        int textX = cx + pad + art + Ui.S(14), textW = cx + cw - pad - textX - extras * small2;
        int h = pad + art + Ui.S(10) + Ui.S(48);
        bool seek = song.Length > TimeSpan.Zero;
        if (seek) h += Ui.S(28);
        string upNext = spotify ? Spotify.UpNext : null;
        if (upNext != null) h += Ui.S(22);
        bool words = Settings.Lyrics && Settings.LyricsOpen;
        int lineH = Ui.S(Settings.LargeLyrics ? 30 : 24), lines = 5;
        if (words) h += Ui.S(8) + lineH * lines;
        h += pad;
        if (g != null)
        {
            Backdrop(g, new Rectangle(cx, top, cw, h));
            int ax = cx + pad, ay = top + pad;
            if (song.Art != null)
            {
                using (SolidBrush sh = new SolidBrush(Color.FromArgb(90, 0, 0, 0)))
                using (GraphicsPath shadow = Ui.Round(ax, ay + Ui.S(3), art, art, Ui.S(10))) g.FillPath(sh, shadow);
                using (GraphicsPath clip = Ui.Round(ax, ay, art, art, Ui.S(10)))
                {
                    GraphicsState st = g.Save();
                    g.SetClip(clip);
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.DrawImage(song.Art, ax, ay, art, art);
                    g.Restore(st);
                }
            }
            else
            {
                Ui.Fill(g, Ui.Hover, ax, ay, art, art, Ui.S(10));
                Icons.Draw(g, Icons.Play, Ui.Muted, ax + art / 2f, ay + art / 2f, Ui.S(26));
            }
            int ty2 = ay + Ui.S(6);
            Ui.Write(g, song.Title == "" ? "Nothing playing" : song.Title, title, Ui.Text, new Rectangle(textX, ty2, textW, Ui.S(24)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            Ui.Write(g, song.Artist, body, Ui.Mix(Ui.Muted, Ui.Text, 0.35f), new Rectangle(textX, ty2 + Ui.S(25), textW, Ui.S(20)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            if (song.App != "")
            {
                int bw = Math.Min(textW, TextRenderer.MeasureText(song.App, tiny).Width + Ui.S(12));
                Ui.Fill(g, Color.FromArgb(50, 255, 255, 255), textX, ty2 + Ui.S(49), bw, Ui.S(18), Ui.S(9));
                Ui.Write(g, song.App, tiny, Ui.Mix(Ui.Muted, Ui.Text, 0.4f), new Rectangle(textX + Ui.S(6), ty2 + Ui.S(49), bw - Ui.S(10), Ui.S(18)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            }
        }
        // Buttons
        // Lyrics and Like sit in the top corner, next to the song's name.
        int rx = cx + cw - pad + Ui.S(4) - small2, ry = top + pad - Ui.S(2);
        if (Settings.Lyrics) { Button(g, new Rectangle(rx, ry, small2, small2), "words", Icons2.Words, true, false, Ui.S(18)); rx -= small2; }
        if (heart) HeartButton(g, new Rectangle(rx, ry, small2, small2));
        // Shuffle, back, play, next, repeat.
        int by = top + pad + art + Ui.S(10), bs = Ui.S(40), mid = cx + cw / 2, play = Ui.S(48), gap = Ui.S(6);
        bool viaSpotify = spotify && !song.CanShuffle && !song.CanRepeat;   // Spotify's own connection can do it when Windows can't
        bool shuffleOn = viaSpotify ? Spotify.Shuffle : song.Shuffle;
        int repeat = viaSpotify ? Spotify.Repeat : song.Repeat;
        int rowY = by + (play - bs) / 2;
        Toggle2(g, new Rectangle(mid - play / 2 - gap * 2 - bs * 2, rowY, bs, bs), "shuffle", song.CanShuffle || viaSpotify, shuffleOn, false, 0);
        Button(g, new Rectangle(mid - play / 2 - gap - bs, rowY, bs, bs), "prev", Icons2.NextFill, song.CanPrev, true, Ui.S(18));
        PlayButton(g, new Rectangle(mid - play / 2, by, play, play));
        Button(g, new Rectangle(mid + play / 2 + gap, rowY, bs, bs), "next", Icons2.NextFill, song.CanNext, false, Ui.S(18));
        Toggle2(g, new Rectangle(mid + play / 2 + gap * 2 + bs, rowY, bs, bs), "repeat", song.CanRepeat || viaSpotify, repeat != 0, true, repeat);
        y = by + play - Ui.S(4);
        if (seek)
        {
            TimeSpan now = song.Now;
            Rectangle track = new Rectangle(cx + pad, y + Ui.S(2), cw - pad * 2, Ui.S(14));
            if (song.CanSeek) { hits.Add(new Hit(track, "seek")); sliders["seek"] = track; }
            if (g != null)
            {
                float t = Ui.S(4), ty = track.Y + (track.Height - t) / 2f;
                float f = (float)Math.Max(0, Math.Min(1, now.TotalSeconds / song.Length.TotalSeconds));
                Ui.Fill(g, Color.FromArgb(60, 255, 255, 255), track.X, ty, track.Width, t, t / 2);
                Ui.Fill(g, Accent, track.X, ty, track.Width * f, t, t / 2);
                if (song.CanSeek && (over == "seek" || drag == "seek"))
                    using (SolidBrush b = new SolidBrush(Accent)) g.FillEllipse(b, track.X + track.Width * f - Ui.S(6), ty + t / 2 - Ui.S(6), Ui.S(12), Ui.S(12));
                Ui.Write(g, Clock(now), tiny, Ui.Muted, new Rectangle(track.X, y + Ui.S(14), Ui.S(60), Ui.S(14)), TextFormatFlags.Left);
                Ui.Write(g, Clock(song.Length), tiny, Ui.Muted, new Rectangle(track.Right - Ui.S(60), y + Ui.S(14), Ui.S(60), Ui.S(14)), TextFormatFlags.Right);
            }
            y += Ui.S(28);
        }
        if (upNext != null)
        {
            if (g != null) Ui.Write(g, "Up next: " + upNext, small, Ui.Muted, new Rectangle(cx + pad, y, cw - pad * 2, Ui.S(22)), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            y += Ui.S(22);
        }
        if (words)
        {
            y += Ui.S(8);
            Words(g, new Rectangle(cx + pad, y, cw - pad * 2, lineH * lines), lineH, lines);
            y += lineH * lines;
        }
        return top + h + Ui.S(2);
    }
    // When more than one app is playing, a tab for each, to choose which the card shows.
    List<Song> tabs = new List<Song>();
    public List<Song> DemoTabs;   // for the self-test pictures
    int Tabs(Graphics g, int y, int w)
    {
        tabs = DemoTabs ?? Media.All;
        if (tabs.Count < 2) return y;
        int x = Ui.S(10), h = Ui.S(28);
        Dictionary<string, int> seen = new Dictionary<string, int>();
        for (int i = 0; i < tabs.Count && i < 5; i++)
        {
            string name = tabs[i].App == "" ? "App" : tabs[i].App;
            int n;
            seen[name] = seen.TryGetValue(name, out n) ? n + 1 : 1;
            if (seen[name] > 1) name += " " + seen[name];
            int tw = Math.Min(Ui.S(130), TextRenderer.MeasureText(name, tiny).Width + Ui.S(26));
            if (x + tw > w - Ui.S(10)) break;
            Rectangle r = new Rectangle(x, y + Ui.S(2), tw, h - Ui.S(4));
            bool on = song != null && tabs[i].AppId == song.AppId;
            hits.Add(new Hit(r, "tab:" + i));
            if (g != null)
            {
                Ui.Fill(g, on ? Ui.Mix(Ui.Card, Accent, 0.25f) : over == "tab:" + i ? Ui.Hover : Ui.Back, r.X, r.Y, r.Width, r.Height, r.Height / 2f);
                if (tabs[i].Playing) using (SolidBrush b = new SolidBrush(on ? Accent : Ui.Muted)) g.FillEllipse(b, r.X + Ui.S(9), r.Y + r.Height / 2f - Ui.S(2.5), Ui.S(5), Ui.S(5));
                Ui.Write(g, name, tiny, on ? Ui.Text : Ui.Muted, new Rectangle(r.X + Ui.S(19), r.Y, r.Width - Ui.S(23), r.Height), TextFormatFlags.Left | TextFormatFlags.EndEllipsis);
            }
            x += tw + Ui.S(6);
        }
        return y + h + Ui.S(2);
    }
    // Shuffle and repeat: lit up in the album colour, with a dot underneath, when they're on.
    void Toggle2(Graphics g, Rectangle r, string id, bool enabled, bool on, bool isRepeat, int mode)
    {
        if (enabled) hits.Add(new Hit(r, id));
        if (g == null) return;
        if (enabled && over == id) Ui.Fill(g, Ui.Hover, r.X + Ui.S(2), r.Y + Ui.S(2), r.Width - Ui.S(4), r.Height - Ui.S(4), Ui.S(10));
        Color c = !enabled ? Color.FromArgb(70, 255, 255, 255) : on ? Accent : Ui.Mix(Ui.Muted, Ui.Text, 0.3f);
        float cx = r.X + r.Width / 2f, cy = r.Y + r.Height / 2f - Ui.S(1), s = Ui.S(18) / 20f;
        using (Pen p = new Pen(c, Math.Max(1.5f, Ui.S(1.7))))
        {
            p.StartCap = p.EndCap = LineCap.Round;
            GraphicsState st = g.Save();
            g.TranslateTransform(cx - 10 * s, cy - 10 * s);
            g.ScaleTransform(s, s);
            p.Width /= s;
            if (!isRepeat)
            {
                g.DrawBezier(p, 3, 6, 8, 6, 11, 14, 16, 14);    // the two crossing paths
                g.DrawBezier(p, 3, 14, 8, 14, 11, 6, 16, 6);
                g.DrawLines(p, new PointF[] { new PointF(13.5f, 3.5f), new PointF(16.5f, 6), new PointF(13.5f, 8.5f) });
                g.DrawLines(p, new PointF[] { new PointF(13.5f, 11.5f), new PointF(16.5f, 14), new PointF(13.5f, 16.5f) });
            }
            else
            {
                using (GraphicsPath loop = new GraphicsPath())
                {
                    // A rounded loop with an arrow on the top line, like a music app's repeat.
                    loop.AddArc(1.5f, 4.5f, 6, 11, 90, 180);
                    loop.AddLine(4.5f, 4.5f, 12.5f, 4.5f);
                    g.DrawPath(p, loop);
                }
                using (GraphicsPath loop = new GraphicsPath())
                {
                    loop.AddArc(12.5f, 4.5f, 6, 11, 270, 180);
                    loop.AddLine(15.5f, 15.5f, 7.5f, 15.5f);
                    g.DrawPath(p, loop);
                }
                g.DrawLines(p, new PointF[] { new PointF(10, 2), new PointF(12.5f, 4.5f), new PointF(10, 7) });
                g.DrawLines(p, new PointF[] { new PointF(10, 13), new PointF(7.5f, 15.5f), new PointF(10, 18) });
                if (mode == 1) g.DrawLines(p, new PointF[] { new PointF(9, 9), new PointF(10.3f, 8), new PointF(10.3f, 12.2f) });   // a small 1: repeat this song
            }
            g.Restore(st);
        }
        if (on) using (SolidBrush b = new SolidBrush(Accent)) g.FillEllipse(b, cx - Ui.S(2), r.Bottom - Ui.S(7), Ui.S(4), Ui.S(4));
    }
    void PlayButton(Graphics g, Rectangle r)
    {
        hits.Add(new Hit(r, "play"));
        if (g == null) return;
        Color c = over == "play" ? Ui.Mix(Accent, Color.White, 0.15f) : Accent;
        using (SolidBrush sh = new SolidBrush(Color.FromArgb(80, 0, 0, 0))) g.FillEllipse(sh, r.X, r.Y + Ui.S(2), r.Width, r.Height);
        using (SolidBrush b = new SolidBrush(c)) g.FillEllipse(b, r);
        float nudge = song.Playing ? 0 : Ui.S(1.5);   // a triangle looks centred a little to the right
        Icons.Draw(g, song.Playing ? Icons2.PauseFill : Icons2.PlayFill, Readable(c), r.X + r.Width / 2f + nudge, r.Y + r.Height / 2f, Ui.S(18));
    }
    // Dark icon on a light colour, light icon on a dark one.
    static Color Readable(Color c) { return c.R * 0.3 + c.G * 0.59 + c.B * 0.11 > 140 ? Ui.OnAccent : Color.White; }
    // Behind the music card: the album art, blurred and darkened, so each song has its own colour.
    Bitmap blurFor, blur;
    void Backdrop(Graphics g, Rectangle r)
    {
        using (GraphicsPath clip = Ui.Round(r.X, r.Y, r.Width, r.Height, Ui.S(16)))
        {
            GraphicsState st = g.Save();
            g.SetClip(clip);
            if (song.Art != null && Settings.AlbumColours)
            {
                if (blurFor != song.Art)
                {
                    if (blur != null) blur.Dispose();
                    blur = new Bitmap(6, 6);   // shrunk right down, then stretched back up: a cheap, smooth blur
                    using (Graphics b = Graphics.FromImage(blur)) { b.InterpolationMode = InterpolationMode.HighQualityBilinear; b.DrawImage(song.Art, 0, 0, 6, 6); }
                    blurFor = song.Art;
                }
                g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                using (ImageAttributes a = new ImageAttributes())
                {
                    a.SetWrapMode(WrapMode.TileFlipXY);
                    g.DrawImage(blur, new Rectangle(r.X - r.Width / 4, r.Y - r.Height / 4, r.Width * 3 / 2, r.Height * 3 / 2), 0.5f, 0.5f, 5, 5, GraphicsUnit.Pixel, a);
                }
                using (LinearGradientBrush dark = new LinearGradientBrush(r, Color.FromArgb(150, 8, 12, 13), Color.FromArgb(215, 8, 12, 13), 90f)) g.FillRectangle(dark, r);
            }
            else using (LinearGradientBrush b = new LinearGradientBrush(r, Ui.Mix(Ui.Back, Ui.Hover, 0.6f), Ui.Back, 90f)) g.FillRectangle(b, r);
            g.Restore(st);
        }
        using (GraphicsPath edge = Ui.Round(r.X + 0.5f, r.Y + 0.5f, r.Width - 1, r.Height - 1, Ui.S(16)))
        using (Pen p = new Pen(Color.FromArgb(28, 255, 255, 255), 1)) g.DrawPath(p, edge);
    }
    void Button(Graphics g, Rectangle r, string id, string icon, bool enabled, bool mirror, float size)
    {
        if (enabled) hits.Add(new Hit(r, id));
        if (g == null) return;
        if (enabled && over == id) Ui.Fill(g, Ui.Hover, r.X + Ui.S(2), r.Y + Ui.S(2), r.Width - Ui.S(4), r.Height - Ui.S(4), Ui.S(10));
        Color c = enabled ? (id == "words" && Settings.LyricsOpen ? Accent : Ui.Text) : Ui.Track;
        GraphicsState st = g.Save();
        g.TranslateTransform(r.X + r.Width / 2f, r.Y + r.Height / 2f);
        if (mirror) g.ScaleTransform(-1, 1);
        Icons.Draw(g, icon, c, 0, 0, size);
        g.Restore(st);
    }
    void HeartButton(Graphics g, Rectangle r)
    {
        hits.Add(new Hit(r, "like"));
        if (g == null) return;
        if (over == "like") Ui.Fill(g, Ui.Hover, r.X + Ui.S(2), r.Y + Ui.S(2), r.Width - Ui.S(4), r.Height - Ui.S(4), Ui.S(10));
        bool on = Spotify.Liked == true;
        Icons.Draw(g, Icons2.Heart, on ? Color.FromArgb(0x1E, 0xD7, 0x60) : Ui.Track, r.X + r.Width / 2f, r.Y + r.Height / 2f, Ui.S(20));
        if (!on) Icons.Draw(g, Icons2.Heart, Ui.Card, r.X + r.Width / 2f, r.Y + r.Height / 2f + Ui.S(0.5), Ui.S(15));
    }
    void Words(Graphics g, Rectangle box, int lineH, int lines)
    {
        hits.Add(new Hit(box, "words-box"));
        if (lyrics != null && lyrics.Lines.Count > 0)
            for (int i = 0; i < lines; i++) hits.Add(new Hit(new Rectangle(box.X, box.Y + i * lineH, box.Width, lineH), "line:" + i));
        if (g == null) return;
        if (lyrics == null) { Ui.Write(g, "Looking for the words...", small, Ui.Muted, box, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter); return; }
        if (lyrics.Instrumental && lyrics.Lines.Count == 0) { Ui.Write(g, "\u266A Instrumental", small, Ui.Muted, box, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter); return; }
        if (lyrics.Lines.Count == 0) { Ui.Write(g, "No words found for this song", small, Ui.Muted, box, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter); return; }
        int now = lyrics.Index(song.Now);
        int first = lyrics.Timed ? Math.Max(0, Math.Min(lyrics.Lines.Count - lines, now - 1)) : Math.Max(0, Math.Min(lyrics.Lines.Count - lines, lyricTop));
        if (first < 0) first = 0;
        firstLine = first;
        for (int i = 0; i < lines && first + i < lyrics.Lines.Count; i++)
        {
            int n = first + i;
            Rectangle r = new Rectangle(box.X, box.Y + i * lineH, box.Width, lineH);
            bool current = n == now;
            if (lyrics.Timed && over == "line:" + i) Ui.Fill(g, Ui.Hover, r.X - Ui.S(4), r.Y, r.Width + Ui.S(8), r.Height, Ui.S(6));
            Ui.Write(g, lyrics.Lines[n].Text, current ? lyricNow : lyricFont, current ? Ui.Text : (lyrics.Timed && n < now ? Ui.Mix(Ui.Muted, Ui.Card, 0.35f) : Ui.Muted), r,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        }
    }
    int firstLine;
    static string Clock(TimeSpan t)
    {
        return t.TotalHours >= 1 ? ((int)t.TotalHours) + ":" + t.Minutes.ToString("00") + ":" + t.Seconds.ToString("00") : ((int)t.TotalMinutes) + ":" + t.Seconds.ToString("00");
    }
    static void Battery(Graphics g, float cx, float cy, int percent, bool charging)
    {
        float w = Ui.S(24), h = Ui.S(13), x = cx - w / 2, y = cy - h / 2, t = Math.Max(1, Ui.S(1.5));
        Ui.Smooth(g);
        using (GraphicsPath p = Ui.Round(x, y, w, h, Ui.S(3)))
        using (Pen pen = new Pen(Ui.Text, t)) g.DrawPath(pen, p);
        Ui.Fill(g, Ui.Text, x + w + t, cy - Ui.S(3), Ui.S(2), Ui.S(6), Ui.S(1));
        Color fill = percent <= 15 && !charging ? Color.FromArgb(0xEF, 0x44, 0x44) : Ui.Solid;
        Ui.Fill(g, fill, x + t * 1.5f, y + t * 1.5f, (w - t * 3) * Math.Max(0.04f, percent / 100f), h - t * 3, Ui.S(1.5));
        if (charging) Icons.Draw(g, Icons2.Bolt, Ui.Text, cx, cy, Ui.S(14));
    }

    // --- Drawing and the mouse --------------------------------------------------------------------
    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        using (LinearGradientBrush b = new LinearGradientBrush(ClientRectangle, Ui.Mix(Ui.Card, Ui.Hover, 0.5f), Ui.Mix(Ui.Card, Ui.Back, 0.5f), 90f)) g.FillRectangle(b, ClientRectangle);
        Ui.Smooth(g);
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Layout(g);
    }
    string At(Point p)
    {
        for (int i = hits.Count - 1; i >= 0; i--) if (hits[i].R.Contains(p)) return hits[i].Id;
        return null;
    }
    protected override void OnMouseEnter(EventArgs e) { inside = true; base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { inside = false; over = null; Invalidate(); hideAt = Environment.TickCount + Settings.Timeout; base.OnMouseLeave(e); }
    protected override void OnMouseMove(MouseEventArgs e)
    {
        inside = true;
        if (moving) { Point c = Cursor.Position; Location = new Point(c.X - grab.X, c.Y - grab.Y); return; }
        if (drag != null) { Slide(drag, e.X); return; }
        string o = At(e.Location);
        if (o == "words-box") o = null;
        if (o != over) { over = o; Cursor = o == "bar" ? Cursors.SizeAll : o != null && !o.StartsWith("line") ? Cursors.Hand : (o != null && lyrics != null && lyrics.Timed ? Cursors.Hand : Cursors.Default); Invalidate(); }
    }
    protected override void OnMouseDown(MouseEventArgs e)
    {
        if (e.Button != MouseButtons.Left) return;
        down = At(e.Location);
        if (down == "bar") { moving = true; grab = e.Location; Capture = true; Cursor = Cursors.SizeAll; return; }
        if (down != null && sliders.ContainsKey(down)) { drag = down; Capture = true; Slide(drag, e.X); }
    }
    protected override void OnMouseUp(MouseEventArgs e)
    {
        if (e.Button == MouseButtons.Middle)
        {
            string at = At(e.Location);
            if (at != null && (at.StartsWith("app:") || at.StartsWith("amute:")))
            {
                int i = int.Parse(at.Substring(at.IndexOf(':') + 1));
                if (i < apps.Count) apps[i].Mute(!apps[i].Muted);
            }
            else if (kind == Kinds.Volume) Sound.Muted = !Sound.Muted;
            hideAt = Environment.TickCount + Settings.Timeout;
            Invalidate();
            return;
        }
        if (moving)
        {
            moving = false; Capture = false; Cursor = Cursors.Default;
            Settings.Place = 6; Settings.CustomX = Left; Settings.CustomY = Top;   // stays where you put it
            Settings.Save();
            return;
        }
        if (drag != null)
        {
            if (drag == "seek" && song != null) { Rectangle r = sliders["seek"]; Media.Seek(song, TimeSpan.FromSeconds(song.Length.TotalSeconds * Frac(r, e.X))); }
            drag = null; Capture = false; Invalidate();
            return;
        }
        string id = At(e.Location);
        if (id == null || id != down) return;
        Click2(id);
    }
    static float Frac(Rectangle r, int x) { return Math.Max(0, Math.Min(1, (x - r.X) / (float)r.Width)); }
    void Slide(string id, int x)
    {
        Rectangle r = sliders[id];
        float f = Frac(r, x);
        if (id == "vol") { Sound.Volume = f; if (Sound.Muted && f > 0) Sound.Muted = false; }
        else if (id == "bright") Bright.Set((int)Math.Round(f * 100));
        else if (id.StartsWith("app:")) { int i = int.Parse(id.Substring(4)); if (i < apps.Count) apps[i].Set(f); }
        else if (id == "seek" && song != null) { song.Position = TimeSpan.FromSeconds(song.Length.TotalSeconds * f); song.At = DateTime.UtcNow; }
        Invalidate();
    }
    void Click2(string id)
    {
        hideAt = Environment.TickCount + Settings.Timeout;
        if (id == "set") { if (OpenSettings != null) OpenSettings(); return; }
        if (id == "close") { pinned = false; fade.To(0); return; }
        if (id == "pin") { pinned = !pinned; Invalidate(); return; }
        if (id == "align")
        {
            FlyMenu m = new FlyMenu();
            for (int i = 0; i < Settings.PlaceNames.Length; i++)
            {
                int n = i;
                if (n == 6 && Settings.CustomX == -1) continue;
                ToolStripMenuItem item = m.Add(Settings.PlaceNames[i], Icons.Width, delegate { Settings.Place = n; Settings.Save(); Place(1); });
                item.Checked = i == Settings.Place;
            }
            m.Show(this, new Point(Ui.S(40), Ui.S(38)));
            return;
        }
        if (id == "shuffle" || id == "repeat")
        {
            bool viaSpotify = song.App == "Spotify" && Spotify.Connected && !song.CanShuffle && !song.CanRepeat;
            if (id == "shuffle")
            {
                bool on = !(viaSpotify ? Spotify.Shuffle : song.Shuffle);
                if (viaSpotify) Spotify.SetShuffle(on); else Media.SetShuffle(song, on);
            }
            else
            {
                int now = viaSpotify ? Spotify.Repeat : song.Repeat;
                int next = now == 0 ? 2 : now == 2 ? 1 : 0;   // off, then the whole list, then this song, then off
                if (viaSpotify) Spotify.SetRepeat(next); else Media.SetRepeat(song, next);
            }
        }
        if (id.StartsWith("tab:"))
        {
            int i = int.Parse(id.Substring(4));
            if (i < tabs.Count) { Media.Prefer = tabs[i].AppId; song = tabs[i]; lyricTop = 0; lyrics = null; Media.Poke(); }
        }
        if (id == "mute") Sound.Muted = !Sound.Muted;
        else if (id == "devices") { devicesOpen = !devicesOpen; appsOpen = false; if (devicesOpen) devices = Sound.Outputs(); }
        else if (id == "apps") { appsOpen = !appsOpen; devicesOpen = false; if (appsOpen) apps = Sound.Apps(); }
        else if (id.StartsWith("dev:")) { int i = int.Parse(id.Substring(4)); if (i < devices.Count && Sound.Use(devices[i].Id)) { devicesOpen = false; } }
        else if (id.StartsWith("amute:")) { int i = int.Parse(id.Substring(6)); if (i < apps.Count) apps[i].Mute(!apps[i].Muted); }
        else if (id == "play") Media.PlayPause(song);
        else if (id == "next") Media.Next(song);
        else if (id == "prev") Media.Previous(song);
        else if (id == "like") Spotify.Like(Spotify.Liked != true);
        else if (id == "words") { Settings.LyricsOpen = !Settings.LyricsOpen; Settings.Save(); if (Settings.LyricsOpen) lyrics = LyricsLookup.For(song); }
        else if (id.StartsWith("line:") && lyrics != null && lyrics.Timed && song != null && song.CanSeek)
        {
            int n = firstLine + int.Parse(id.Substring(5));
            if (n < lyrics.Lines.Count) Media.Seek(song, lyrics.Lines[n].At);   // jump to that line
        }
        Measure();
        Invalidate();
    }
    protected override void OnMouseWheel(MouseEventArgs e)
    {
        hideAt = Environment.TickCount + Settings.Timeout;
        string id = At(e.Location);
        int steps = e.Delta / 120;
        if (id == "words-box" || (id != null && id.StartsWith("line:")))
        {
            if (lyrics != null && !lyrics.Timed) { lyricTop = Math.Max(0, lyricTop - steps); Invalidate(); }
            return;
        }
        if (kind == Kinds.Brightness) { Bright.Set(Bright.Level + steps * 5); }
        else if (kind == Kinds.Volume) { Sound.Volume = (float)Math.Round(Sound.Volume * 50 + steps) / 50f; }
        Invalidate();
    }
    // For the self-test pictures.
    public void Demo(Kinds k, Song s, Lyrics l, List<SoundDevice> showDevices)
    {
        kind = k; song = s; lyrics = l;
        devicesOpen = showDevices != null;
        if (showDevices != null) devices = showDevices;
        Fonts();
        Measure();
    }
    public void Refresh2() { if (Visible) { Measure(); Invalidate(); } }
}

// A row with a box to type into (the Spotify Client ID).
class EntryRow : Control
{
    readonly string icon;
    public readonly TextBox Box = new TextBox();
    public EntryRow(string icon, string text, string value)
    {
        this.icon = icon;
        Text = text;
        SetStyle(Row.Styles, true);
        Box.BorderStyle = BorderStyle.None;
        Box.BackColor = Ui.Hover;
        Box.ForeColor = Ui.Text;
        Box.Font = Ui.Font(13, false);
        Box.Text = value ?? "";
        Box.AccessibleName = text;
        Controls.Add(Box);
    }
    protected override void OnLayout(LayoutEventArgs e)
    {
        int x = Math.Max(Ui.S(150), Width / 2 - Ui.S(20)), h = Box.PreferredHeight;
        Box.SetBounds(x + Ui.S(10), (Height - h) / 2, Math.Max(Ui.S(40), Width - x - Ui.S(24)), h);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        int x = Math.Max(Ui.S(150), Width / 2 - Ui.S(20));
        Row.Draw(e.Graphics, this, icon, false, x);
        Ui.Fill(e.Graphics, Ui.Hover, x, Ui.S(7), Width - x - Ui.S(8), Height - Ui.S(14), Ui.S(6));
    }
}

class SettingsForm : Form
{
    readonly List<PageView> pages = new List<PageView>();
    readonly Action refresh;
    public void ShowUpdateStatus() { refresh(); }
    readonly Tween intro;
    readonly Toggle meetingNow;
    readonly ActionRow spotifyState, connect, output;
    PageView current;
    int restTop;
    bool placed;
    public Action ShowPopup, Changed;

    public SettingsForm()
    {
        Text = "TQ Flyouts";
        AutoScaleMode = AutoScaleMode.None;
        StartPosition = FormStartPosition.Manual;
        BackColor = Ui.Back;
        DoubleBuffered = true;

        Action save = delegate { Settings.Save(); if (Changed != null) Changed(); };
        Func<string, string, bool, Action<bool>, Toggle> T = delegate(string icon, string text, bool on, Action<bool> set)
        {
            Toggle t = new Toggle(icon, text, on);
            t.CheckedChanged += delegate { set(t.Checked); save(); };
            return t;
        };
        Toggle auto = new Toggle(Icons.Rocket, "Start with Windows", Settings.AutoStart), auto2 = new Toggle(Icons.Rocket, "Start with Windows", Settings.AutoStart);
        auto.CheckedChanged += delegate { Settings.AutoStart = auto.Checked; auto2.Checked = auto.Checked; };
        auto2.CheckedChanged += delegate { Settings.AutoStart = auto2.Checked; auto.Checked = auto2.Checked; };
        meetingNow = new Toggle(Icons.Meeting, "Meeting mode", Meeting.On);
        meetingNow.CheckedChanged += delegate { if (meetingNow.Checked != Meeting.On) Meeting.Toggle(); };
        ActionRow show = new ActionRow(Icons.Open, "Show the pop-up now");
        show.Click += delegate { if (ShowPopup != null) ShowPopup(); };

        string[] placeIcons = new string[Settings.PlaceNames.Length], timeIcons = new string[Settings.TimeoutNames.Length];
        for (int i = 0; i < placeIcons.Length; i++) placeIcons[i] = Icons.Width;
        for (int i = 0; i < timeIcons.Length; i++) timeIcons[i] = Icons.Speed;
        Choice place = new Choice(Icons.Width, "Where pop-ups show", Settings.PlaceNames, placeIcons, Settings.Place);
        place.Picked += delegate(int n) { Settings.Place = n; save(); if (ShowPopup != null) ShowPopup(); };
        int ti = Array.IndexOf(Settings.Timeouts, Settings.Timeout);
        Choice time = new Choice(Icons.Speed, "How long they stay", Settings.TimeoutNames, timeIcons, ti < 0 ? 1 : ti);
        if (ti < 0) time.Display = delegate { return (Settings.Timeout / 1000.0).ToString("0.#") + " seconds"; };
        time.Picked += delegate(int n) { Settings.Timeout = Settings.Timeouts[n]; time.Display = null; save(); };

        // Spotify
        EntryRow id = new EntryRow(Icons.Keyboard, "Client ID", Spotify.ClientId);
        id.Box.TextChanged += delegate { Spotify.ClientId = id.Box.Text.Trim(); save(); };
        spotifyState = new ActionRow(Icons.Info, Spotify.Status);
        connect = new ActionRow(Icons.Globe, Spotify.Connected ? "Disconnect" : "Connect");
        connect.Click += delegate
        {
            if (Spotify.Connected) { Spotify.Disconnect(); save(); }
            else Spotify.Connect();
            SpotifyNow();
        };
        ActionRow dashboard = new ActionRow(Icons.Globe, "Open the Spotify developer dashboard");
        dashboard.Click += delegate { Run("https://developer.spotify.com/dashboard", ""); };
        ActionRow copy = new ActionRow(Icons.File, "Copy the redirect URI: " + Spotify.Redirect);
        copy.Click += delegate { try { Clipboard.SetText(Spotify.Redirect); copy.Text = "Copied: " + Spotify.Redirect; copy.Invalidate(); } catch (Exception) { } };

        // Meeting mode
        output = new ActionRow(Icons.Speaker, "");
        OutputText();
        output.Click += delegate
        {
            FlyMenu m = new FlyMenu();
            m.Add("Don't change", Icons.Off, delegate { Settings.MeetingOutput = ""; save(); OutputText(); });
            foreach (SoundDevice d in Sound.Outputs())
            {
                SoundDevice dd = d;
                ToolStripMenuItem item = m.Add(d.Name, Icons.Speaker, delegate { Settings.MeetingOutput = dd.Id; save(); OutputText(); });
                item.Checked = d.Id == Settings.MeetingOutput;
            }
            m.Show(output, new Point(output.Width - m.PreferredSize.Width, output.Height));
        };

        ActionRow reset = new ActionRow(Icons.Reset, "Put settings back to normal"), remove = new ActionRow(Icons.Remove, "Uninstall TQ Flyouts"),
            site = new ActionRow(Icons.Globe, "TQ Marketing website"), licences = new ActionRow(Icons.File, "Licences");
        reset.Click += delegate
        {
            if (!Ask.Show(this, "Put settings back to normal?", "The pop-ups, music and Meeting mode settings go back to how they were at the start. Your Spotify connection stays.", "Reset", "Cancel")) return;
            Settings.Defaults();
            save();
            Ask.Show(this, "Settings are back to normal", "Close and reopen this window to see them.", "OK", null);
        };
        remove.Click += delegate { Run(Application.ExecutablePath, "/uninstall"); };
        site.Click += delegate { Run(About.Website, ""); };
        licences.Click += delegate { using (LicenceForm f = new LicenceForm()) { f.Icon = Icon; f.ShowDialog(this); } };
        ActionRow update = new ActionRow(Icons.Reset, Updates.Status);
        update.Click += delegate { Updates.Run(); };
        refresh = delegate { update.Text = update.AccessibleName = Updates.Status; update.Invalidate(); };

        Add(new PageView(Icons.Home, "Home",
            new Note("Your volume, music, brightness and battery pop-ups, in the TQ Marketing style. Press a volume or brightness key to see them.", 14, false, true),
            Titled("Quick controls", show, auto, meetingNow),
            Titled("Shortcuts",
                new InfoRow(Icons.Keyboard, "Ctrl + Alt + M", "Show the volume and music pop-up"),
                new InfoRow(Icons.Keyboard, "Ctrl + Alt + L", "Meeting mode on or off"),
                new InfoRow(Icons.Speaker, "Scroll on the pop-up or the tray icon", "Changes the volume"),
                new InfoRow(Icons.Speaker, "Middle-click the pop-up", "Mute or unmute"),
                new InfoRow(Icons.Speaker, "Click the speakers' name", "Switch speakers or headphones"))));
        Add(new PageView(Icons.Screenshot, "Pop-ups",
            Titled("Show a pop-up for",
                T(Icons.Speaker, "Volume and music", Settings.Volume, delegate(bool b) { Settings.Volume = b; }),
                T(Icons.Sun, "Brightness", Settings.Brightness, delegate(bool b) { Settings.Brightness = b; }),
                T(Icons2.Plane, "Airplane mode", Settings.Airplane, delegate(bool b) { Settings.Airplane = b; }),
                T(Icons.Keyboard, "Caps Lock, Num Lock and Scroll Lock", Settings.LockKeys, delegate(bool b) { Settings.LockKeys = b; }),
                T(Icons.Power, "Plugging in and unplugging the charger", Settings.Battery, delegate(bool b) { Settings.Battery = b; }),
                T(Icons.MicOff, "Muting and unmuting the microphone", Settings.MicPopup, delegate(bool b) { Settings.MicPopup = b; })),
            Titled("How they look", place, time,
                T(Icons.Settings, "Bar along the top (settings, move, pin, close)", Settings.TopBar, delegate(bool b) { Settings.TopBar = b; }),
                T(Icons.Video, "Don't show over full-screen games and videos", Settings.HideFullScreen, delegate(bool b) { Settings.HideFullScreen = b; }),
                T(Icons.Keyboard, "Ctrl + Alt + M shows the pop-up", Settings.Shortcut, delegate(bool b) { Settings.Shortcut = b; }))));
        Add(new PageView(Icons.Play, "Music",
            Titled("The music card",
                T(Icons.Sparkle, "Album colours (sliders take the colour of the album art)", Settings.AlbumColours, delegate(bool b) { Settings.AlbumColours = b; }),
                T(Icons2.Words, "Lyrics button on the music card", Settings.Lyrics, delegate(bool b) { Settings.Lyrics = b; }),
                T(Icons2.Words, "Large lyrics", Settings.LargeLyrics, delegate(bool b) { Settings.LargeLyrics = b; })),
            new Note("Lyrics come from LRCLIB, a free lyrics library. Click a line to jump to it.", 12, false, true),
            Titled("Spotify: Like button and Up next", spotifyState, id, connect, dashboard, copy),
            new Note("Needs Spotify Premium. 1) Open the Spotify developer dashboard and create an app with the same Spotify account. 2) Add the redirect URI above. 3) Tick Web API. 4) Paste the app's Client ID here and click Connect.", 12, false, true)));
        Add(new PageView(Icons.Meeting, "Meeting mode",
            new Note("Pauses your music, unmutes your mic, can switch to your headset, and shows a Live light at the top of the screen. Everything goes back afterwards. Windows doesn't let apps turn on Do not disturb, so press Win + N to do that yourself.", 14, false, true),
            Titled("Meeting mode",
                T(Icons.Rocket, "Turn on by itself when Zoom, Teams, WhatsApp, Meet or similar uses the mic", Settings.MeetingAuto, delegate(bool b) { Settings.MeetingAuto = b; }),
                T(Icons.Screenshot, "Hide volume, battery and music pop-ups during meetings", Settings.HideInMeetings, delegate(bool b) { Settings.HideInMeetings = b; }),
                T(Icons.Power, "Warn me on the Live light if the battery drops below 20%", Settings.MeetingBattery, delegate(bool b) { Settings.MeetingBattery = b; }),
                T(Icons.Keyboard, "Ctrl + Alt + L turns it on or off", Settings.MeetingShortcut, delegate(bool b) { Settings.MeetingShortcut = b; }),
                output),
            new Note("The pop-ups and the Live light are left out of screen shares and recordings while Meeting mode is on.", 12, false, true)));
        Add(new PageView(Icons.Settings, "Settings",
            Titled("General", auto2),
            Titled("Reset and remove", reset, remove)));
        Add(new PageView(Icons.Info, "About",
            new Hero(),
            new Note("Volume, music, brightness, microphone and battery pop-ups for Windows, in the TQ Marketing style.", 14, false, true),
            Titled("What's new",
                new InfoRow(Icons.Play, "Shuffle and repeat on the music card", ""),
                new InfoRow(Icons.Speaker, "Scroll on the tray icon to change the volume", ""),
                new InfoRow(Icons.Play, "Tabs when more than one app is playing", ""),
                new InfoRow(Icons.Sparkle, "Rebuilt from scratch: lighter and quicker", ""),
                new InfoRow(Icons.Settings, "Same look as EdgeSwipe and TQ Shelf", ""),
                new InfoRow(Icons.Play, "Music card with album colours, lyrics and seek bar", ""),
                new InfoRow(Icons.Speaker, "Switch speakers and set each app's volume", ""),
                new InfoRow(Icons.Meeting, "Meeting mode with a Live light", "")),
            Titled("Updates", update),
            Titled("More", site, licences),
            new Note("\u00A9 2027 TQ Marketing", 12, false, true)));

        MinimumSize = new Size(Ui.S(400), Ui.S(420));
        Size = new Size(Ui.S(Settings.WindowW), Ui.S(Settings.WindowH));
        intro = new Tween(0, 200, delegate(float t) { Opacity = Math.Max(0.01, t); Top = restTop + Ui.S(14 * (1 - t)); });
        Go("Home");
    }
    void OutputText()
    {
        string name = "Don't change";
        if (!string.IsNullOrEmpty(Settings.MeetingOutput))
        {
            name = "A device that isn't plugged in";
            foreach (SoundDevice d in Sound.Outputs()) if (d.Id == Settings.MeetingOutput) name = d.Name;
        }
        output.Text = output.AccessibleName = "Switch speakers during meetings: " + name;
        output.Invalidate();
    }
    public void SpotifyNow()
    {
        spotifyState.Text = spotifyState.AccessibleName = Spotify.Status;
        connect.Text = connect.AccessibleName = Spotify.Busy ? "Connecting..." : Spotify.Connected ? "Disconnect" : "Connect";
        spotifyState.Invalidate(); connect.Invalidate();
    }
    public void MeetingNow() { meetingNow.Checked = Meeting.On; }
    static Group Titled(string title, params Control[] rows) { Group g = new Group(rows); g.Title = title; return g; }
    static void Run(string file, string args) { try { Process.Start(file, args); } catch (Exception) { } }

    void Add(PageView p)
    {
        pages.Add(p);
        p.Button.Click += delegate { Go(p.Button.Text); };
        p.Button.TabIndex = pages.Count;
        p.TabIndex = 100;
        Controls.Add(p.Button);
        Controls.Add(p);
    }
    public void Go(string page)
    {
        PageView next = pages.Find(delegate(PageView p) { return p.Button.Text == page; });
        if (next == null || next == current) return;
        PageView old = current;
        current = next;
        foreach (PageView p in pages) p.Button.Selected = p == next;
        Arrange();
        next.Visible = true;
        if (old != null) old.Visible = false;
    }
    void Arrange()
    {
        if (current == null || ClientSize.Width < Ui.S(100)) return;
        bool small = ClientSize.Width < Ui.S(620);
        int m = Ui.S(10), h = Ui.S(42), w = small ? Ui.S(44) : Ui.S(168), y = m;
        foreach (PageView p in pages)
        {
            p.Button.Compact = small;
            bool last = p == pages[pages.Count - 1];
            p.Button.SetBounds(m, last ? Math.Max(y, ClientSize.Height - m - h) : y, w, h);
            y += h + Ui.S(4);
        }
        int x = w + 2 * m + Math.Max(1, Ui.S(1));
        current.SetBounds(x, 0, ClientSize.Width - x, ClientSize.Height);
        Invalidate();
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Arrange(); }
    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        if (current == null) return;
        int t = Math.Max(1, Ui.S(1));
        using (SolidBrush b = new SolidBrush(Ui.Border)) e.Graphics.FillRectangle(b, current.Left - t, 0, t, Height);
    }
    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        Native.Dwm(Handle, 20, 1);
        Native.Dwm(Handle, 35, ColorTranslator.ToWin32(Ui.Back));
    }
    public void Open()
    {
        if (Visible)
        {
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        }
        else
        {
            if (!placed)
            {
                Rectangle a = Screen.PrimaryScreen.WorkingArea;
                Size = new Size(Math.Min(Width, a.Width), Math.Min(Height, a.Height));
                Location = new Point(a.Left + (a.Width - Width) / 2, a.Top + (a.Height - Height) / 2);
                placed = true;
            }
            restTop = Top;
            if (WindowState == FormWindowState.Normal)
            {
                intro.Jump(0);
                Opacity = 0.01;
                Show();
                intro.To(1);
            }
            else Show();
        }
        OutputText();
        SpotifyNow();
        // Windows only lets the app you clicked come to the front, so jump above everything for a moment.
        TopMost = true;
        TopMost = false;
        Activate();
        Native.SetForegroundWindow(Handle);
    }
    protected override void OnResizeEnd(EventArgs e)
    {
        if (WindowState == FormWindowState.Normal)
        {
            Settings.WindowW = (int)(Width / Ui.Scale); Settings.WindowH = (int)(Height / Ui.Scale);
            Settings.Save();
        }
        base.OnResizeEnd(e);
    }
    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing)
        {
            e.Cancel = true;
            if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            if (intro.Value < 1) { intro.Jump(1); Top = restTop; Opacity = 1; }
            Hide();
        }
        base.OnFormClosing(e);
    }
}

// Start menu shortcut, the entry in Windows' Installed apps list, and moving in from the earlier version.
static class Installer
{
    const string Entry = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\TQFlyouts";
    public static string Dir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TQFlyouts"); } }
    public static string Home { get { return Path.Combine(Dir, "TQFlyouts.exe"); } }
    static string Shortcut { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "TQ Flyouts.lnk"); } }

    static void Link(string file, string about)
    {
        try
        {
            Type t = Type.GetTypeFromProgID("WScript.Shell");
            object shell = Activator.CreateInstance(t);
            object link = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { file });
            Type lt = link.GetType();
            lt.InvokeMember("TargetPath", BindingFlags.SetProperty, null, link, new object[] { Application.ExecutablePath });
            lt.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, link, new object[] { Path.GetDirectoryName(Application.ExecutablePath) });
            lt.InvokeMember("Description", BindingFlags.SetProperty, null, link, new object[] { about });
            lt.InvokeMember("Save", BindingFlags.InvokeMethod, null, link, null);
        }
        catch (Exception) { }
    }
    public static bool Fresh { get { using (RegistryKey k = Registry.CurrentUser.OpenSubKey(Entry)) return k == null; } }
    public static void Register(bool first)
    {
        string exe = Application.ExecutablePath;
        try { File.Delete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "ModernFlyouts.lnk")); } catch (Exception) { }
        Link(Shortcut, "Volume, music, brightness and battery pop-ups");
        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(Entry))
        {
            k.SetValue("DisplayName", "TQ Flyouts");
            k.SetValue("DisplayVersion", About.Version);
            k.SetValue("DisplayIcon", exe);
            k.SetValue("Publisher", "TQ Marketing");
            k.SetValue("URLInfoAbout", About.Website);
            k.SetValue("InstallLocation", Path.GetDirectoryName(exe));
            k.SetValue("UninstallString", "\"" + exe + "\" /uninstall");
            k.SetValue("NoModify", 1);
            k.SetValue("NoRepair", 1);
        }
        bool wasOn;
        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run")) wasOn = k != null && k.GetValue("ModernFlyouts") != null;
        if (first || wasOn || Settings.AutoStart) Settings.AutoStart = true;   // on by default, like the other TQ apps
    }

    // The earlier version updates itself by replacing its own file with this one, wherever it was kept.
    // This copies itself to TQ Flyouts' own folder, starts from there and tidies up the old copy.
    public static bool MoveIn()
    {
        string me = Application.ExecutablePath;
        if (string.Equals(Path.GetFullPath(me), Path.GetFullPath(Home), StringComparison.OrdinalIgnoreCase)) return false;
        try
        {
            foreach (Process p in Process.GetProcessesByName("TQFlyouts")) using (p) try { if (p.Id != Process.GetCurrentProcess().Id) p.Kill(); } catch (Exception) { }
            Thread.Sleep(300);
            Directory.CreateDirectory(Dir);
            File.Copy(me, Home, true);
            Process.Start(Home, "/setup /moved \"" + me + "\"");
            return true;
        }
        catch (Exception) { return false; }
    }
    // Deletes the old program once it has closed (it is this file's old copy, still running for a moment).
    public static void Tidy(string old)
    {
        if (string.IsNullOrEmpty(old) || !File.Exists(old)) return;
        string folder = Path.GetDirectoryName(old);
        string oldInstall = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\ModernFlyouts");
        bool wholeFolder = string.Equals(Path.GetFullPath(folder), Path.GetFullPath(oldInstall), StringComparison.OrdinalIgnoreCase);
        string cmd = "/c ping -n 4 127.0.0.1 >nul & " + (wholeFolder
            ? "rmdir /s /q \"" + folder + "\""
            : "del /f /q \"" + old + "\" & del /f /q \"" + old + ".old\"");
        ProcessStartInfo p = new ProcessStartInfo("cmd.exe", cmd);
        p.CreateNoWindow = true;
        p.UseShellExecute = false;
        try { Process.Start(p); } catch (Exception) { }
    }
    public static void Remove()
    {
        if (!Ask.Show(null, "Uninstall TQ Flyouts?", "This removes the app and its settings, including your Spotify connection. Windows' own pop-ups come back.", "Uninstall", "Cancel")) return;
        using (EventWaitHandle quit = new EventWaitHandle(false, EventResetMode.AutoReset, "TQFlyouts_Quit")) { quit.Set(); Thread.Sleep(800); }
        Settings.Forget();
        try { File.Delete(Shortcut); } catch (Exception) { }
        Registry.CurrentUser.DeleteSubKeyTree(Entry, false);
        Ask.Show(null, "TQ Flyouts has been removed", "You can install it again at any time.", "Done", null);
        ProcessStartInfo p = new ProcessStartInfo("cmd.exe", "/c ping -n 3 127.0.0.1 >nul & cd /d \"%LOCALAPPDATA%\" & rmdir /s /q TQFlyouts");
        p.CreateNoWindow = true;
        p.UseShellExecute = false;
        Process.Start(p);
    }
}

// Lets EdgeSwipe use this app's brightness pop-up and Meeting mode. A hidden, message-only window.
class Link : NativeWindow
{
    public const int ShowBrightness = 1, ToggleMeeting = 2, IsMeeting = 3;
    readonly int message = Native.RegisterWindowMessage("TQFlyouts.Link");
    public Func<bool> Brightness;
    public Action Toggle;
    public Action<int> Hotkey;
    public Link()
    {
        CreateParams p = new CreateParams();
        p.Caption = "TQ Flyouts link";
        p.Parent = new IntPtr(-3);   // message-only: never on screen or in Alt+Tab
        CreateHandle(p);
    }
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == message && message != 0)
        {
            // Answer straight away and do the work afterwards, so EdgeSwipe never waits.
            long w = m.WParam.ToInt64();
            if (w == ShowBrightness) m.Result = new IntPtr(Brightness != null && Brightness() ? 1 : 0);
            else if (w == ToggleMeeting) { bool on = !Meeting.On; m.Result = new IntPtr(on ? 2 : 1); if (Toggle != null) Toggle(); }
            else if (w == IsMeeting) m.Result = new IntPtr(Meeting.On ? 2 : 1);
            else m.Result = IntPtr.Zero;
            return;
        }
        if (m.Msg == 0x312 && Hotkey != null) { Hotkey(m.WParam.ToInt32()); return; }   // WM_HOTKEY
        base.WndProc(ref m);
    }
}

class App
{
    readonly Control ui = new Control();
    readonly NotifyIcon tray = new NotifyIcon();
    readonly Popup popup = new Popup();
    readonly SettingsForm window;
    readonly KeyWatch keys = new KeyWatch();
    readonly Link link = new Link();
    readonly System.Windows.Forms.Timer slow = new System.Windows.Forms.Timer(), osdWait = new System.Windows.Forms.Timer();
    int lastVolumeKey = -100000, lastBright = -100000, lastOsd = -100000, lastEdge = -100000;
    bool airplane, plugged;
    readonly ToolStripMenuItem meetingItem;
    TrayWheel wheel;

    public App()
    {
        ui.CreateControl();
        IntPtr force = ui.Handle;
        WindowsPopup.Hide = Settings.Volume || Settings.Brightness;
        Sound.Start(ui);
        Media.Start();
        Bright.Start();
        window = new SettingsForm();
        window.Icon = Ui.LogoIcon(32);
        popup.OpenSettings = delegate { ShowWindow(); };
        window.ShowPopup = delegate { Show(Popup.Kinds.Volume, true); };
        window.Changed = delegate { WindowsPopup.Hide = Settings.Volume || Settings.Brightness; Hotkeys(); popup.Refresh2(); };

        Sound.Changed = delegate(bool level) { popup.Refresh2(); };
        Sound.MicChanged = delegate(bool muted)
        {
            if (Settings.MicPopup && unchecked(Environment.TickCount - lastEdge) > 1500)
                Show(Popup.Kinds.Note, false, muted ? Icons.MicOff : Icons.Mic, muted ? "Microphone muted" : "Microphone on", true);
        };
        Media.Changed = delegate { Later(popup.Refresh2); };
        LyricsLookup.Arrived = delegate { Later(popup.Refresh2); };
        Spotify.Changed = delegate { Later(delegate { popup.Refresh2(); window.SpotifyNow(); Settings.Save(); }); };
        Meeting.Changed = delegate { window.MeetingNow(); meetingItem.Checked = Meeting.On; };
        Bright.Changed = delegate(int level)
        {
            Later(delegate
            {
                lastBright = Environment.TickCount;
                if (unchecked(Environment.TickCount - lastOsd) < 1200) { osdWait.Stop(); Show(Popup.Kinds.Brightness, false); }
                else if (popup.Showing && popup.Kind == Popup.Kinds.Brightness) popup.Refresh2();
            });
        };
        keys.Pressed = OnKey;
        keys.Start();
        WindowsPopup.Shown = delegate
        {
            lastOsd = Environment.TickCount;
            if (unchecked(Environment.TickCount - lastBright) < 1200) { Show(Popup.Kinds.Brightness, false); return; }
            osdWait.Stop(); osdWait.Start();   // wait a moment to see whether it was the brightness
        };
        osdWait.Interval = 350;
        osdWait.Tick += delegate
        {
            osdWait.Stop();
            if (unchecked(Environment.TickCount - lastBright) < 1500) Show(Popup.Kinds.Brightness, false);
            else if (unchecked(Environment.TickCount - lastVolumeKey) > 1500) Show(Popup.Kinds.Volume, false);   // e.g. a volume wheel the keyboard hook can't see
        };
        WindowsPopup.Start();

        link.Brightness = delegate
        {
            if (!Settings.Brightness || !Bright.Has) return false;
            lastEdge = Environment.TickCount;
            Later(delegate { Show(Popup.Kinds.Brightness, false); });
            return true;
        };
        link.Toggle = delegate { Later(Meeting.Toggle); };
        link.Hotkey = delegate(int id)
        {
            if (id == 1) Show(Popup.Kinds.Volume, true);
            else if (id == 2) Meeting.Toggle();
        };
        Hotkeys();

        airplane = Power.Airplane;
        plugged = Power.Plugged;
        SystemEvents.PowerModeChanged += delegate(object s, PowerModeChangedEventArgs e) { if (e.Mode == PowerModes.StatusChange) Later(CheckPower); };
        int ticks = 0;
        slow.Interval = 1000;
        slow.Tick += delegate
        {
            ticks++;
            bool a = Power.Airplane;
            if (a != airplane) { airplane = a; if (Settings.Airplane) Show(Popup.Kinds.Note, false, Icons2.Plane, a ? "Airplane mode on" : "Airplane mode off", false); }
            if (ticks % 2 == 0) { Meeting.Tick(); if (wheel != null) wheel.Look(); }
            if (ticks % 5 == 0) { WindowsPopup.Check(); CheckPower(); }
        };
        slow.Start();

        FlyMenu menu = new FlyMenu();
        menu.Add("Show the pop-up", Icons.Speaker, delegate { Show(Popup.Kinds.Volume, true); });
        meetingItem = menu.Add("Meeting mode", Icons.Meeting, delegate { Meeting.Toggle(); });
        menu.Add("Settings", Icons.Settings, delegate { ShowWindow(); });
        menu.Add("About", Icons.Info, delegate { ShowWindow(); window.Go("About"); });
        menu.Add("Exit", Icons.Exit, Exit);
        tray.ContextMenuStrip = menu;
        tray.Icon = Ui.LogoIcon(Ui.S(16) >= 24 ? 24 : 16);
        tray.Text = "TQ Flyouts";
        tray.MouseClick += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) ShowWindow(); };
        tray.Visible = true;
        // Hover: the volume and what's playing. Scroll: change the volume.
        tray.MouseMove += delegate
        {
            string t = "TQ Flyouts · " + (Sound.Muted ? "Muted" : "Volume " + (int)Math.Round(Sound.Volume * 100) + "%");
            Song s = Media.Current;
            if (s != null && s.Title != "") t += "\n" + (s.Playing ? "▶ " : "") + s.Title + (s.Artist != "" ? " · " + s.Artist : "");
            tray.Text = t.Length > 63 ? t.Substring(0, 62) + "…" : t;
        };
        wheel = new TrayWheel(tray);
        wheel.Scrolled = delegate(int step)
        {
            Later(delegate
            {
                if (Sound.Muted && step > 0) Sound.Muted = false;
                Sound.Volume = (float)Math.Round(Sound.Volume * 50 + step) / 50f;
                Show(Popup.Kinds.Volume, true);
            });
        };
        wheel.Start();
        wheel.Look();

        Updates.Changed = delegate(bool found)
        {
            Later(delegate
            {
                window.ShowUpdateStatus();
                if (found) { tray.BalloonTipTitle = "TQ Flyouts"; tray.BalloonTipText = Updates.Status + ". Open About to install it."; tray.ShowBalloonTip(4000); }
            });
        };
        Updates.Start();
    }
    void Later(MethodInvoker m) { try { if (ui.IsHandleCreated) ui.BeginInvoke(m); } catch (Exception) { } }
    public void Post(MethodInvoker m) { Later(m); }

    void Hotkeys()
    {
        Native.UnregisterHotKey(link.Handle, 1);
        Native.UnregisterHotKey(link.Handle, 2);
        if (Settings.Shortcut) Native.RegisterHotKey(link.Handle, 1, 0x1 | 0x2 | 0x4000, 0x4D);          // Ctrl + Alt + M
        if (Settings.MeetingShortcut) Native.RegisterHotKey(link.Handle, 2, 0x1 | 0x2 | 0x4000, 0x4C);   // Ctrl + Alt + L
    }
    void OnKey(int vk)
    {
        if (vk >= 0xAD && vk <= 0xAF) { lastVolumeKey = Environment.TickCount; Later(delegate { Show(Popup.Kinds.Volume, false); }); }
        else if (vk >= 0xB0 && vk <= 0xB3) { lastVolumeKey = Environment.TickCount; Media.Poke(); Later(delegate { Show(Popup.Kinds.Volume, false); }); }
        else if (vk == 0x14 || vk == 0x90 || vk == 0x91)
        {
            System.Windows.Forms.Timer t = new System.Windows.Forms.Timer();
            t.Interval = 60;
            t.Tick += delegate
            {
                t.Stop(); t.Dispose();
                if (!Settings.LockKeys) return;
                bool on = (Native.GetKeyState(vk) & 1) != 0;
                string name = vk == 0x14 ? "Caps Lock" : vk == 0x90 ? "Num Lock" : "Scroll Lock";
                Show(Popup.Kinds.Note, false, Icons.Keyboard, name + (on ? " on" : " off"), false);
            };
            Later(t.Start);
        }
    }
    void CheckPower()
    {
        bool p = Power.Plugged;
        if (p == plugged) return;
        plugged = p;
        if (!Settings.Battery || !Power.HasBattery) return;
        int percent = Power.Percent;
        popup.ShowNote(null, (p ? "Charging" : "On battery") + " \u00B7 " + percent + "%", Math.Max(0, percent), p);
    }
    void Show(Popup.Kinds k, bool asked) { Show(k, asked, null, null, false); }
    void Show(Popup.Kinds k, bool asked, string icon, string text, bool mic)
    {
        if (!asked)
        {
            if (k == Popup.Kinds.Volume && !Settings.Volume) return;
            if (k == Popup.Kinds.Brightness && (!Settings.Brightness || !Bright.Has)) return;
            if (Settings.HideFullScreen && Native.FullScreen()) return;
            if (Meeting.On && Settings.HideInMeetings && !mic) return;
        }
        if (k == Popup.Kinds.Volume) popup.ShowVolume();
        else if (k == Popup.Kinds.Brightness) popup.ShowBrightness();
        else popup.ShowNote(icon, text, -1, false);
    }
    public void ShowWindow() { window.Open(); }
    public void Exit()
    {
        tray.Visible = false;
        keys.Stop();
        if (wheel != null) wheel.Stop();
        WindowsPopup.Stop();
        if (Meeting.On) Meeting.Stop(true);
        Settings.Save();
        Application.Exit();
    }

    [STAThread]
    static void Main(string[] args)
    {
        string arg = args.Length > 0 ? args[0] : "";
        if (arg == "/icon")
        {
            try { Ui.SaveIco(Path.Combine(Path.GetDirectoryName(Application.ExecutablePath), "TQFlyouts.ico")); } catch (Exception) { }
            return;
        }
        if (arg == "/selftest") { Environment.Exit(SelfTest.Run(args.Length > 1 ? args[1] : ".")); return; }
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += delegate(object s, ThreadExceptionEventArgs e) { Crash(e.Exception); };
        AppDomain.CurrentDomain.UnhandledException += delegate(object s, UnhandledExceptionEventArgs e) { Crash(e.ExceptionObject as Exception); };
        Native.SetProcessDPIAware();
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) Ui.Scale = g.DpiX / 96f;
        if (arg == "/uninstall") { Installer.Remove(); return; }
        if (arg != "/here" && Installer.MoveIn()) return;
        bool first;
        using (Mutex m = new Mutex(true, "TQFlyouts_SingleInstance", out first))
        using (EventWaitHandle show = new EventWaitHandle(false, EventResetMode.AutoReset, "TQFlyouts_Show"))
        using (EventWaitHandle quit = new EventWaitHandle(false, EventResetMode.AutoReset, "TQFlyouts_Quit"))
        {
            if (!first) { if (arg != "/tray") { Native.AllowSetForegroundWindow(-1); show.Set(); } return; }   // already running
            Settings.Load();
            bool fresh = Installer.Fresh;
            if (arg == "/setup" || fresh) Installer.Register(fresh);
            Settings.Save();
            if (args.Length > 2 && args[1] == "/moved") Installer.Tidy(args[2]);
            App app = new App();
            ThreadPool.RegisterWaitForSingleObject(show, delegate { app.Post(app.ShowWindow); }, null, -1, false);
            ThreadPool.RegisterWaitForSingleObject(quit, delegate { app.Post(app.Exit); }, null, -1, false);
            if (arg != "/tray") app.ShowWindow();
            Application.Run();
            GC.KeepAlive(app);
        }
    }
    static int crashes;
    static void Crash(Exception x)
    {
        try
        {
            Directory.CreateDirectory(Installer.Dir);
            File.AppendAllText(Path.Combine(Installer.Dir, "problems.txt"), DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " version " + About.Version + "\r\n" + x + "\r\n\r\n");
        }
        catch (Exception) { }
        if (++crashes > 20) Environment.Exit(1);
    }
}

// TQFlyouts.exe /selftest <folder>: checks the parts that don't need real speakers or a screen, and saves pictures.
static class SelfTest
{
    static StringBuilder report = new StringBuilder();
    static int failed;
    static string file;
    static void Line(string s) { report.AppendLine(s); try { File.AppendAllText(file, s + "\r\n"); } catch (Exception) { } }
    static void Check(string name, Func<string> test)
    {
        Line("... " + name);
        try
        {
            string r = test();
            Line("PASS " + name + (r != null ? " -> " + r : ""));
        }
        catch (Exception e)
        {
            failed++;
            Line("FAIL " + name + ": " + e.GetType().Name + ": " + e.Message);
        }
    }
    static void Must(bool ok, string why) { if (!ok) throw new Exception(why); }

    public static int Run(string folder)
    {
        Directory.CreateDirectory(folder);
        file = Path.Combine(folder, "report.txt");
        File.WriteAllText(file, "");
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += delegate(object o, ThreadExceptionEventArgs e) { failed++; Line("FAIL (window error) " + e.Exception); };
        // Never wait for ever: give up after three minutes.
        System.Threading.Timer stop = new System.Threading.Timer(delegate { Line("FAIL took too long"); Environment.Exit(2); }, null, 180000, -1);
        Native.SetProcessDPIAware();
        Application.EnableVisualStyles();
        ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;
        Ui.Scale = 1.25f;

        Check("timed lyrics are read", delegate
        {
            Lyrics l = LyricsLookup.Make("[00:01.50] First line\n[00:04.00] Second line\n[00:07.25]\n[01:02.10] Later", null, false);
            Must(l.Timed && l.Lines.Count == 4, "lines: " + l.Lines.Count);
            Must(l.Index(TimeSpan.FromSeconds(5)) == 1, "index at 5s: " + l.Index(TimeSpan.FromSeconds(5)));
            Must(l.Lines[3].At == TimeSpan.FromSeconds(62.1), "time: " + l.Lines[3].At);
            return l.Lines.Count + " lines";
        });
        Check("lyrics from LRCLIB (online)", delegate
        {
            Lyrics l = LyricsLookup.Look("Bohemian Rhapsody", "Queen", 354);
            Must(l.Lines.Count > 20, "lines: " + l.Lines.Count);
            return l.Lines.Count + " lines, timed: " + l.Timed;
        });
        Check("album colour", delegate
        {
            using (Bitmap b = new Bitmap(100, 100))
            {
                using (Graphics g = Graphics.FromImage(b)) { g.Clear(Color.FromArgb(20, 20, 20)); g.FillRectangle(Brushes.OrangeRed, 10, 10, 70, 70); }
                Color c = Colours.Main(b);
                Must(c != Color.Empty && (c.GetHue() < 40 || c.GetHue() > 340), "hue " + c.GetHue());
                return "#" + c.R.ToString("X2") + c.G.ToString("X2") + c.B.ToString("X2");
            }
        });
        Check("app names", delegate
        {
            Must(Media.AppName("Spotify.exe") == "Spotify", Media.AppName("Spotify.exe"));
            Must(Media.AppName("MSEdge") == "Microsoft Edge", Media.AppName("MSEdge"));
            Must(Media.AppName("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic") == "Media Player", Media.AppName("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic"));
            Must(Media.AppName("308046B0AF4A39CB") == "Firefox", "firefox");
            return "ok";
        });
        Check("settings and the Spotify link come across from version 1", delegate
        {
            Registry.CurrentUser.DeleteSubKeyTree(@"Software\TQFlyouts", false);
            Directory.CreateDirectory(Settings.OldFolder);
            string token = Convert.ToBase64String(System.Security.Cryptography.ProtectedData.Protect(Encoding.UTF8.GetBytes("test-refresh-token"), null, System.Security.Cryptography.DataProtectionScope.CurrentUser));
            File.WriteAllText(Path.Combine(Settings.OldFolder, "settings.json"),
                "{\"AudioModuleEnabled\":\"True\",\"BrightnessModuleEnabled\":\"False\",\"Extras_Lyrics\":\"True\",\"Extras_LargeLyrics\":\"True\",\"FlyoutTimeout\":\"2750\"," +
                "\"Extras_SpotifyClientId\":\"abc123\",\"Extras_SpotifyToken\":\"" + token + "\",\"Extras_MeetingAuto\":\"False\"}");
            Settings.Load();
            Must(Settings.Imported, "not imported");
            Must(Settings.Volume && !Settings.Brightness && Settings.LargeLyrics && !Settings.MeetingAuto && Settings.Timeout == 2750, "values");
            Must(Spotify.ClientId == "abc123" && Spotify.Connected, "spotify");
            Settings.Save();
            Settings.Load();
            Must(Spotify.Connected && !Settings.Brightness, "after saving");
            Settings.Defaults(); Settings.Save();
            Registry.CurrentUser.DeleteSubKeyTree(@"Software\TQFlyouts", false);
            Spotify.Disconnect();
            return "Spotify still connected";
        });
        Control ui = new Control();
        ui.CreateControl();
        Check("sound", delegate
        {
            Sound.Start(ui);
            List<SoundDevice> d = Sound.Outputs();
            return (Sound.HasSpeakers ? "speakers: " + Sound.DeviceName + ", volume " + (int)(Sound.Volume * 100) : "no speakers on this computer") + ", " + d.Count + " outputs, " + Sound.Apps().Count + " apps";
        });
        Check("brightness", delegate { return Bright.Has ? "level " + Bright.Level : "no built-in screen on this computer"; });
        Check("battery and airplane mode", delegate { return "battery: " + (Power.HasBattery ? Power.Percent + "%" : "none") + ", airplane: " + Power.Airplane; });
        Check("media controls", delegate
        {
            Media.Start();
            Thread.Sleep(2500);
            return Media.Works ? "working, " + Media.All.Count + " playing" : "not available";
        });
        Check("EdgeSwipe link", delegate
        {
            Link l = new Link();
            l.Brightness = delegate { return true; };
            IntPtr h = Native.FindWindowEx(new IntPtr(-3), IntPtr.Zero, null, "TQ Flyouts link");
            Must(h != IntPtr.Zero, "window not found");
            int msg = Native.RegisterWindowMessage("TQFlyouts.Link");
            Must(Send(h, msg, 3) == 1, "meeting status");
            Must(Send(h, msg, 1) == 1, "brightness");
            return "answers";
        });
        Check("Windows' own pop-up finder", delegate { WindowsPopup.Start(); WindowsPopup.Stop(); return "ok"; });

        // Pictures of the pop-up
        Song s = new Song();
        s.Title = "Golden Hour"; s.Artist = "The Leicester Lights"; s.App = "Spotify"; s.AppId = "Spotify.exe";
        s.Playing = true; s.CanNext = s.CanPrev = s.CanSeek = s.CanPlay = true; s.CanShuffle = s.CanRepeat = true; s.Shuffle = true; s.Repeat = 1;
        s.Length = TimeSpan.FromSeconds(214); s.Position = TimeSpan.FromSeconds(71); s.At = DateTime.UtcNow;
        s.Art = new Bitmap(240, 240);
        using (Graphics g = Graphics.FromImage(s.Art))
        using (LinearGradientBrush b = new LinearGradientBrush(new Rectangle(0, 0, 240, 240), Color.FromArgb(0xF5, 0x8A, 0x1F), Color.FromArgb(0x7A, 0x1F, 0x5C), 45f))
        {
            g.FillRectangle(b, 0, 0, 240, 240);
            g.FillEllipse(new SolidBrush(Color.FromArgb(0xFF, 0xD2, 0x6A)), 70, 50, 100, 100);
        }
        s.Tint = Colours.Main(s.Art);
        Lyrics words = LyricsLookup.Make("[01:05.00] We met where the clock tower stands\n[01:09.00] Golden hour in our hands\n[01:13.00] Every street light says your name\n[01:17.00] Nothing here will be the same\n[01:21.00] Hold on, hold on\n[01:25.00] Till the morning comes", null, false);
        List<SoundDevice> fake = new List<SoundDevice>();
        foreach (string n in new string[] { "Speakers (Realtek Audio)", "Headphones (Galaxy Buds2 Pro)", "LG TV (HDMI)" })
        {
            SoundDevice d = new SoundDevice(); d.Name = n; d.Id = n; d.Default = n.StartsWith("Headphones"); fake.Add(d);
        }
        Check("picture: volume and music", delegate { return Picture(folder, "popup-music", Popup.Kinds.Volume, s, null, false, null); });
        Check("picture: lyrics open", delegate { Settings.LyricsOpen = true; string r = Picture(folder, "popup-lyrics", Popup.Kinds.Volume, s, words, false, null); Settings.LyricsOpen = false; return r; });
        Check("picture: two apps playing", delegate
        {
            Song yt = new Song(); yt.Title = "Team talk: Saturday targets"; yt.Artist = "TQ Marketing"; yt.App = "Google Chrome"; yt.AppId = "Chrome"; yt.Playing = false;
            demoTabs = new List<Song>(new Song[] { s, yt });
            string r = Picture(folder, "popup-tabs", Popup.Kinds.Volume, s, null, false, null);
            demoTabs = null;
            return r;
        });
        Check("tray icon position", delegate
        {
            NotifyIcon n = new NotifyIcon();
            n.Icon = Ui.LogoIcon(16); n.Visible = true;
            TrayWheel t = new TrayWheel(n);
            t.Look();
            n.Visible = false; n.Dispose();
            return "ok";
        });
        Check("picture: switching speakers", delegate { return Picture(folder, "popup-speakers", Popup.Kinds.Volume, null, null, false, fake); });
        Check("picture: brightness", delegate { Bright.Set(70); return Picture(folder, "popup-brightness", Popup.Kinds.Brightness, null, null, false, null); });
        Check("picture: caps lock", delegate { return Picture(folder, "popup-capslock", Popup.Kinds.Note, null, null, false, null); });
        Check("picture: charging", delegate { return Picture(folder, "popup-charging", Popup.Kinds.Note, null, null, true, null); });

        // Pictures of the settings window
        Check("pictures: settings window", delegate
        {
            SettingsForm f = new SettingsForm();
            f.Icon = Ui.LogoIcon(32);
            f.StartPosition = FormStartPosition.Manual;
            f.Location = new Point(40, 40);
            f.Size = new Size(Ui.S(780), Ui.S(700));
            f.Show();
            int n = 0;
            foreach (string page in new string[] { "Home", "Pop-ups", "Music", "Meeting mode", "Settings", "About" })
            {
                f.Go(page);
                for (int i = 0; i < 10; i++) { Application.DoEvents(); Thread.Sleep(20); }
                using (Bitmap b = new Bitmap(f.Width, f.Height))
                {
                    f.DrawToBitmap(b, new Rectangle(0, 0, f.Width, f.Height));
                    b.Save(Path.Combine(folder, "window-" + page.Replace(" ", "-").ToLowerInvariant() + ".png"), ImageFormat.Png);
                }
                n++;
            }
            f.Dispose();
            return n + " pages";
        });
        Check("app icon", delegate
        {
            string ico = Path.Combine(folder, "TQFlyouts.ico");
            Ui.SaveIco(ico);
            Must(new FileInfo(ico).Length > 2000, "tiny icon");
            using (Bitmap b = Ui.LogoBitmap(128)) b.Save(Path.Combine(folder, "logo-128.png"), ImageFormat.Png);
            return new FileInfo(ico).Length / 1024 + " KB";
        });

        GC.KeepAlive(stop);
        return failed == 0 ? 0 : 1;
    }
    static int Send(IntPtr h, int msg, int what)
    {
        IntPtr r;
        SendMessageTimeout(h, msg, new IntPtr(what), IntPtr.Zero, 2, 1000, out r);
        return r.ToInt32();
    }
    [DllImport("user32.dll")]
    static extern IntPtr SendMessageTimeout(IntPtr h, int m, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr result);

    static List<Song> demoTabs;
    static string Picture(string folder, string name, Popup.Kinds k, Song s, Lyrics l, bool charging, List<SoundDevice> devices)
    {
        Popup p = new Popup();   // kept, not disposed: its fade may still be running
        {
            p.CreateControl();
            IntPtr h = p.Handle;
            if (k == Popup.Kinds.Note)
            {
                if (charging) p.ShowNote(null, "Charging \u00B7 64%", 64, true); else p.ShowNote(Icons.Keyboard, "Caps Lock on", -1, false);
                p.Hide();
            }
            p.DemoTabs = demoTabs;
            p.Demo(k, s, l, devices);
            using (Bitmap b = new Bitmap(p.Width, p.Height))
            {
                p.DrawToBitmap(b, new Rectangle(0, 0, p.Width, p.Height));
                b.Save(Path.Combine(folder, name + ".png"), ImageFormat.Png);
            }
            return p.Width + " x " + p.Height;
        }
    }
}

