using System;
using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace ModernFlyouts.Core.Helpers
{
    public class BitmapHelper
    {
        // Album art is shown at 80px (and as a faded background up to the flyout width),
        // so there's no need to keep 1000px+ images in memory.
        private const int MaxImageSize = 400;

        public static bool TryCreateBitmapImageFromStream(Stream stream, out BitmapSource bitmap)
        {
            bitmap = null;

            if (stream != null && stream.Length > 0)
            {
                stream.Seek(0, SeekOrigin.Current);
                BitmapSource result = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);

                try
                {
                    int longest = Math.Max(result.PixelWidth, result.PixelHeight);
                    if (longest > MaxImageSize)
                    {
                        double scale = (double)MaxImageSize / longest;
                        var scaled = new TransformedBitmap(result, new ScaleTransform(scale, scale));
                        result = new CachedBitmap(scaled, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
                    }

                    if (result.CanFreeze)
                    {
                        result.Freeze();
                    }
                }
                catch { }

                bitmap = result;
                return true;
            }

            return false;
        }
    }
}
