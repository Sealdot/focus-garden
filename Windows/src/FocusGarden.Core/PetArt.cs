namespace FocusGarden.Core;

public enum Pose { Waiting, Working, Focus, Paused, Due, Finished, Growth, Pet }
public enum Target { Clear, Companion, Cup }
public readonly record struct Picture(Pose Pose, int Marks = 0, int Frame = 0, int Depth = 0);

/// One frame in Mac room coordinates. ARGB pixels double as the interaction mask.
public sealed class PetArt
{
    public const int Width = 125, Height = 72;
    public int[] Pixels { get; } = new int[Width * Height];

    public static (int X, int Y) Cell(double x, double y, double width, double height)
    {
        double s = Math.Min(width / Width, height / Height);
        if (s <= 0) return (-1, -1);
        return ((int)Math.Floor((x - (width - Width * s) / 2) / s),
                (int)Math.Floor((y - (height - Height * s) / 2) / s));
    }

    public Target Hit(double x, double y, double width, double height)
    {
        var (i, j) = Cell(x, y, width, height);
        if ((uint)i >= Width || (uint)j >= Height || Pixels[j * Width + i] == 0) return Target.Clear;
        int rx = i + 10, ry = j + 55;
        bool cup = ry switch
        {
            >= 95 and <= 99 => rx is >= 38 and <= 61,
            >= 100 and <= 114 => rx is >= 39 and <= 60 || (rx is >= 61 and <= 67 && ry is >= 101 and <= 112),
            >= 115 and <= 123 => rx is >= 34 and <= 66,
            _ => false
        };
        return cup ? Target.Cup : Target.Companion;
    }

    // Sample the same cell centres for layered-window alpha and for pointer input.
    public int[] Raster(int width, int height, int[]? buffer = null)
    {
        int[] result = buffer ?? new int[width * height];
        for (int y = 0; y < height; y++)
        for (int x = 0; x < width; x++)
        {
            var (i, j) = Cell(x + .5, y + .5, width, height);
            result[y * width + x] = (uint)i < Width && (uint)j < Height ? Pixels[j * Width + i] : 0;
        }
        return result;
    }

    private void Rect(int x, int y, int w, int h, int color)
    {
        for (int row = 0; row < h; row++)
            Array.Fill(Pixels, color | unchecked((int)0xff000000), (y + row - 55) * Width + x - 10, w);
    }

    private void Oval(int x, int y, int w, int h, int color)
    {
        for (int row = 0; row < h; row++)
        {
            double dy = (row + .5) / h * 2 - 1;
            int inset = (int)Math.Round(w * (1 - Math.Sqrt(1 - dy * dy)) / 2, MidpointRounding.AwayFromZero);
            Rect(x + inset, y + row, Math.Max(1, w - 2 * inset), 1, color);
        }
    }

    private void Polygon(int color, params ReadOnlySpan<(int X, int Y)> points)
    {
        int top = 127, bottom = 55;
        foreach (var p in points) { top = Math.Min(top, p.Y); bottom = Math.Max(bottom, p.Y); }
        Span<double> cuts = stackalloc double[points.Length];
        for (int y = top; y < bottom; y++)
        {
            int count = 0;
            var previous = points[^1];
            foreach (var p in points)
            {
                if ((previous.Y > y) != (p.Y > y))
                    cuts[count++] = p.X + (y + .5 - p.Y) * (previous.X - p.X) / (previous.Y - p.Y);
                previous = p;
            }
            cuts[..count].Sort();
            for (int i = 0; i < count; i += 2)
            {
                int start = (int)Math.Ceiling(cuts[i] - .5), end = (int)Math.Ceiling(cuts[i+1] - .5);
                Rect(start, y, end - start, 1, color);
            }
        }
    }

    public PetArt(Picture art)
    {
        Oval(50,113,78,10,0x8f7b60);
        Oval(54,114,70,8,0xb98f6b);
        Polygon(0x9a6248,(13,118),(29,118),(27,126),(15,126));
        Rect(12,116,19,3,0xb5765a);
        Cat(art);
        Coffee(art);
        int f = art.Frame;
        switch (art.Pose)
        {
            case Pose.Waiting:
                Rect(70,119,15,3,0x88523e);
                Rect(72,119,10,2,0xe4aa54);
                Rect(82,119,2,2,0xee9e8b);
                Rect(69,120,2,1,0x4e4438);
                break;
            case Pose.Paused:
                Oval(101,81,16,13,0x466052);
                Rect(105,84,3,7,0xfff4cc);
                Rect(110,84,3,7,0xfff4cc);
                break;
            case Pose.Due:
                Rect(105,85,2,4,0xf8e6b0);
                Rect(104,86,4,2,0xf8e6b0);
                break;
            case Pose.Focus:
                Rect(64,86,2,2,0xd9c9a0);
                Rect(59,91,2,2,0xd9c9a0);
                break;
            case Pose.Pet:
                int y = 80 - f % 3;
                Polygon(0xc96f52,(96,y),(98,y),(99,y+2),(100,y),(102,y),(102,y+3),(99,y+7),(96,y+3));
                break;
            case Pose.Growth:
                int k = f;
                foreach (var (x, row) in new[] { (63,83), (125,79), (90,72), (34,95) })
                {
                    if (k++ % 3 == 0) continue;
                    Rect(x-1,row,3,1,0xf8e6b0);
                    Rect(x,row-1,1,3,0xf8e6b0);
                }
                break;
        }
    }

    private void Cat(Picture art)
    {
        const int fur = 0xdeaa69, shade = 0xa77449, patch = 0xbc844e, dark = 0x66563f, cream = 0xf1ddb5;
        bool resting = art.Pose == Pose.Working, alert = art.Pose == Pose.Focus;
        bool pleased = art.Pose is Pose.Pet or Pose.Growth or Pose.Finished;
        int f = art.Frame;
        int y = resting ? (f % 4 == 1 ? 103 : 104) : 98;
        Oval(71,115,52,7,0xa77d5d);
        Oval(86,y,33,resting ? 15 : 21,dark);
        Oval(87,y,31,resting ? 14 : 20,fur);
        Oval(99,y+2,14,6,patch);
        Rect(106,y+6,5,3,patch);
        if (alert)
        {
            Rect(115,99,4,14,shade);
            Rect(116,98,4,8,patch);
        }
        else
        {
            Oval(104,113,18,7,shade);
            Oval(106,113,14,4,fur);
            Rect(118,f % 3 == 0 ? 111 : 112,4,5,patch);
        }
        int h = resting ? 104 : 96;
        Polygon(dark,(74,h+5),(73,h-5),(81,h),(87,h),(95,h-5),(94,h+7));
        Polygon(fur,(75,h+4),(75,h-3),(82,h+2),(86,h+2),(93,h-3),(93,h+7));
        Rect(76,h-1,2,3,0xc78f79);
        Rect(90,h,2,2,0xc78f79);
        Oval(73,h,23,15,dark);
        Oval(74,h,21,14,fur);
        Rect(82,h,2,3,patch);
        Rect(86,h,2,3,patch);
        Oval(78,h+8,13,5,cream);
        bool blink = (resting || pleased || f == 5) && !alert;
        foreach (int x in new[] { 78, 88 })
            Rect(x,h+6,blink ? 4 : alert ? 3 : 2,blink ? 1 : alert ? 4 : 3,dark);
        Rect(84,h+9,2,1,0xa36c5b);
        Rect(72,h+8,4,1,shade);
        Rect(93,h+9,4,1,shade);
        Oval(78,116,10,4,cream);
        Oval(91,116,11,4,cream);
        if (pleased)
        {
            int t = 89 - f % 3;
            Polygon(0xb7614c,(79,t),(82,t),(84,t+2),(86,t),(89,t),(89,t+4),(84,t+9),(79,t+4));
        }
    }

    private void Coffee(Picture art)
    {
        const int ink = 0x713e34, clay = 0xc46247, light = 0xf4ac7d;
        Oval(34,115,33,9,ink);
        Oval(35,115,31,7,clay);
        Oval(36,115,29,4,light);
        for (int i = 0; i < 4; i++)
        {
            int x = 39 + i * 6;
            Rect(x,119,5,3,i < art.Marks ? 0xffcc57 : ink);
            if (i < art.Marks) Rect(x,119,5,1,0xfff5be);
        }
        Rect(58,101,8,3,ink);
        Rect(64,103,4,8,ink);
        Rect(58,110,8,3,ink);
        Rect(59,102,6,2,clay);
        Rect(65,103,2,7,clay);
        Rect(60,110,5,2,clay);
        Rect(61,102,3,1,light);
        Rect(39,98,22,17,ink);
        Rect(40,115,20,2,ink);
        Rect(42,117,16,1,ink);
        Rect(40,100,20,14,clay);
        Rect(41,114,18,2,clay);
        Rect(43,116,14,1,light);
        Rect(38,97,24,3,ink);
        Rect(39,98,22,1,light);
        Rect(41,100,1,14,light);
        Rect(43,101,14,12,0xf9ebcf);
        Rect(55,101,2,12,0xe9d5ae);
        int depth = Math.Clamp(art.Depth, 0, 12);
        Oval(38,95,24,6,ink);
        Oval(39,96,22,4,light);
        Oval(41,97,18,2,depth >= 11 ? 0x71402d : 0xf9ebcf);
        if (depth == 0) return;
        // Static hot reference for the hit-test fixture. No brewing timer in M1.
        int top = 113 - depth;
        Rect(43,top,14,depth,0x633524);
        if (depth > 1) Rect(44,top,11,depth-1,0x8b4c30);
        Rect(43,top,14,1,0xe9a962);
        if (depth < 4) return;
        int curls = depth > 6 ? 2 : 1;
        for (int i = 0; i < curls; i++)
        {
            int x = curls == 1 ? 49 : 45 + 8 * i, y = 90 - (art.Frame + 2 * i) % 3;
            Rect(x,y,curls,4,0xcaaa8c);
            Rect(x-1,y-3,curls,4,0xe0bc97);
            if (depth > 6) Rect(x,y-6,curls,3,0xedcca7);
        }
    }
}
