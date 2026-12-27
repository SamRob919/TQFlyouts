using ModernWpf;
using System;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace ModernFlyouts.Helpers
{
    /// <summary>
    /// Tints the app's accent colour (sliders, play button) to match the current album art.
    /// Falls back to the Windows accent colour for grey/black-and-white art or when nothing is playing.
    /// </summary>
    internal static class AlbumAccent
    {
        private static ImageSource lastSource;
        private static ImageSource requestedSource;

        public static void Apply(ImageSource source)
        {
            requestedSource = source;
            if (!ExtrasSettings.Instance.AlbumColours) return;
            if (ReferenceEquals(source, lastSource)) return;
            lastSource = source;

            Color? color = source is BitmapSource bitmap ? Extract(bitmap) : null;
            try { ThemeManager.Current.AccentColor = color; } catch { }
        }

        public static void OnSettingChanged()
        {
            if (ExtrasSettings.Instance.AlbumColours)
            {
                lastSource = null;
                if (requestedSource != null) Apply(requestedSource);
            }
            else
            {
                lastSource = null;
                try { ThemeManager.Current.AccentColor = null; } catch { }
            }
        }

        public static void Reset()
        {
            requestedSource = null;
            lastSource = null;
            try { ThemeManager.Current.AccentColor = null; } catch { }
        }

        private static Color? Extract(BitmapSource source)
        {
            try
            {
                BitmapSource small = source;
                int longest = Math.Max(source.PixelWidth, source.PixelHeight);
                if (longest <= 0) return null;
                if (longest > 32)
                {
                    double scale = 32.0 / longest;
                    small = new TransformedBitmap(source, new ScaleTransform(scale, scale));
                }
                small = new FormatConvertedBitmap(small, PixelFormats.Bgra32, null, 0);

                int width = small.PixelWidth, height = small.PixelHeight, stride = width * 4;
                var pixels = new byte[stride * height];
                small.CopyPixels(pixels, stride, 0);

                // Group colourful pixels by hue and pick the strongest hue band.
                const int bins = 36;
                var weight = new double[bins];
                var sumR = new double[bins];
                var sumG = new double[bins];
                var sumB = new double[bins];
                double total = 0;

                for (int i = 0; i < pixels.Length; i += 4)
                {
                    if (pixels[i + 3] < 128) continue;
                    double b = pixels[i] / 255.0, g = pixels[i + 1] / 255.0, r = pixels[i + 2] / 255.0;
                    ToHsv(r, g, b, out double h, out double s, out double v);
                    if (v < 0.15 || s < 0.2) continue;

                    double w = s * s * v;
                    int bin = (int)(h / (360.0 / bins)) % bins;
                    weight[bin] += w;
                    sumR[bin] += r * w;
                    sumG[bin] += g * w;
                    sumB[bin] += b * w;
                    total += w;
                }

                if (total < 0.5) return null; // mostly grey/black/white art

                int best = 0;
                double bestScore = -1;
                for (int i = 0; i < bins; i++)
                {
                    double score = weight[(i + bins - 1) % bins] + weight[i] + weight[(i + 1) % bins];
                    if (score > bestScore)
                    {
                        bestScore = score;
                        best = i;
                    }
                }

                if (weight[best] <= 0) return null;

                double avgR = sumR[best] / weight[best], avgG = sumG[best] / weight[best], avgB = sumB[best] / weight[best];
                ToHsv(avgR, avgG, avgB, out double hue, out double sat, out double val);

                // Keep it readable: vivid but not neon, bright but not washed out.
                sat = Math.Clamp(sat, 0.45, 0.9);
                val = Math.Clamp(val, 0.6, 0.9);

                FromHsv(hue, sat, val, out double outR, out double outG, out double outB);
                return Color.FromRgb((byte)Math.Round(outR * 255), (byte)Math.Round(outG * 255), (byte)Math.Round(outB * 255));
            }
            catch
            {
                return null;
            }
        }

        private static void ToHsv(double r, double g, double b, out double h, out double s, out double v)
        {
            double max = Math.Max(r, Math.Max(g, b));
            double min = Math.Min(r, Math.Min(g, b));
            double d = max - min;
            v = max;
            s = max <= 0 ? 0 : d / max;
            if (d <= 0) { h = 0; return; }
            if (max == r) h = 60 * (((g - b) / d) % 6);
            else if (max == g) h = 60 * (((b - r) / d) + 2);
            else h = 60 * (((r - g) / d) + 4);
            if (h < 0) h += 360;
        }

        private static void FromHsv(double h, double s, double v, out double r, out double g, out double b)
        {
            double c = v * s;
            double x = c * (1 - Math.Abs((h / 60) % 2 - 1));
            double m = v - c;
            (r, g, b) = h switch
            {
                < 60 => (c, x, 0.0),
                < 120 => (x, c, 0.0),
                < 180 => (0.0, c, x),
                < 240 => (0.0, x, c),
                < 300 => (x, 0.0, c),
                _ => (c, 0.0, x)
            };
            r += m; g += m; b += m;
        }
    }
}
