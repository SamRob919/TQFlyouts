using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// File-based replacement for ApplicationData.Current.LocalSettings, so settings persist
    /// when the app runs as a plain .exe (not installed from the Microsoft Store).
    /// Stored in %LOCALAPPDATA%\ModernFlyouts\settings.json
    /// </summary>
    internal static class SettingsStore
    {
        private static readonly object _lock = new();
        private static readonly string _folder = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ModernFlyouts");
        private static readonly string _file = Path.Combine(_folder, "settings.json");
        private static Dictionary<string, string> _values;

        private static Dictionary<string, string> Values
        {
            get
            {
                if (_values != null) return _values;
                try
                {
                    if (File.Exists(_file))
                    {
                        _values = JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(_file));
                    }
                }
                catch { }
                return _values ??= new Dictionary<string, string>();
            }
        }

        public static bool ContainsKey(string key)
        {
            lock (_lock) return Values.ContainsKey(key);
        }

        public static string Get(string key)
        {
            lock (_lock) return Values.TryGetValue(key, out var v) ? v : null;
        }

        public static void Set(string key, string value)
        {
            lock (_lock)
            {
                Values[key] = value ?? string.Empty;
                Save();
            }
        }

        public static void Remove(string key)
        {
            lock (_lock)
            {
                if (Values.Remove(key)) Save();
            }
        }

        public static void Clear()
        {
            lock (_lock)
            {
                Values.Clear();
                Save();
            }
        }

        private static void Save()
        {
            try
            {
                Directory.CreateDirectory(_folder);
                string tmp = _file + ".tmp";
                File.WriteAllText(tmp, JsonSerializer.Serialize(_values, new JsonSerializerOptions { WriteIndented = true }));
                File.Move(tmp, _file, true);
            }
            catch { }
        }
    }
}
