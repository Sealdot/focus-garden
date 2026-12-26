using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal sealed class SystemClock : IClock
{
    [DllImport("KernelBase.dll")] private static extern void QueryInterruptTimePrecise(out ulong ticks);
    [DllImport("ntdll.dll")] private static extern int NtQuerySystemInformation(
        int informationClass, out BootEnvironment result, int size, out int returned);

    [StructLayout(LayoutKind.Sequential)]
    private struct BootEnvironment { public Guid Id; public int Firmware; public ulong Flags; }

    // The boot UUID is stable across process launches. If unavailable, trust this process only.
    private static readonly Guid Boot = NtQuerySystemInformation(90, out var info,
        Marshal.SizeOf<BootEnvironment>(), out _) == 0 && info.Id != Guid.Empty ? info.Id : Guid.NewGuid();

    public Sample Read()
    {
        QueryInterruptTimePrecise(out ulong ticks);
        return new(Boot, (long)ticks, DateTimeOffset.UtcNow);
    }
}

internal static class Native
{
    internal const int ExStyle = -20, Transparent = 0x20, Layered = 0x80000,
        ToolWindow = 0x80, NoActivate = 0x08000000, Topmost = 8;
    internal const int MouseActivate = 0x21, DpiChanged = 0x2e0, DisplayChanged = 0x7e;
    internal const int NoActivation = 0x10, NoSize = 1, KeepZ = 4;
    [StructLayout(LayoutKind.Sequential)]
    internal struct Rect
    {
        public int Left, Top, Right, Bottom;
        public readonly Rectangle Bounds => Rectangle.FromLTRB(Left, Top, Right, Bottom);
    }

    [DllImport("user32")] internal static extern int GetWindowLong(nint h, int index);
    [DllImport("user32")] internal static extern int SetWindowLong(nint h, int index, int value);
    [DllImport("user32")] internal static extern bool GetWindowRect(nint h, out Rect rect);
    [DllImport("user32")] internal static extern bool SetWindowPos(nint h, nint after, int x, int y, int w, int height, int flags);
    [DllImport("user32")] internal static extern bool ShowWindow(nint h, int how);
    [DllImport("user32")] internal static extern nint SetCapture(nint h);
    [DllImport("user32")] internal static extern bool ReleaseCapture();
    [DllImport("user32")] internal static extern nint GetCapture();
    [DllImport("user32")] internal static extern bool SetForegroundWindow(nint h);
    [DllImport("user32")] internal static extern bool SetProcessDpiAwarenessContext(nint context);
    [DllImport("user32")] internal static extern nint MonitorFromPoint(Point p, int flags);
    [DllImport("shcore")] internal static extern int GetDpiForMonitor(nint monitor, int type, out uint x, out uint y);
    [DllImport("user32",CharSet = CharSet.Unicode)] internal static extern int RegisterWindowMessage(string name);

    internal static double Dpi(Screen screen)
    {
        var p = screen.Bounds.Location;
        return GetDpiForMonitor(MonitorFromPoint(p, 2), 0, out uint x, out _) == 0 && x > 0 ? x / 96d : 1;
    }

    internal static Point Fit(Rectangle area, Point point, Size size) =>
        new(Math.Clamp(point.X, area.Left, Math.Max(area.Left, area.Right - size.Width)),
            Math.Clamp(point.Y, area.Top, Math.Max(area.Top, area.Bottom - size.Height)));

    internal static int Round(double value) => (int)Math.Round(value, MidpointRounding.AwayFromZero);
}

/// A 32-bit top-down DIB. Zero alpha is handled by the window manager across processes.
internal sealed class Layer : IDisposable
{
    [StructLayout(LayoutKind.Sequential)]
    private struct Header
    {
        public uint Size;
        public int Width, Height;
        public ushort Planes, BitCount;
        public uint Compression, ImageSize;
        public int X, Y;
        public uint Colors, Important;
    }

    [DllImport("gdi32")] private static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32")] private static extern bool DeleteDC(nint dc);
    [DllImport("gdi32")] private static extern nint CreateDIBSection(nint dc, ref Header header, uint usage, out nint bits, nint mapping, uint offset);
    [DllImport("gdi32")] private static extern nint SelectObject(nint dc, nint obj);
    [DllImport("gdi32")] private static extern bool DeleteObject(nint obj);
    [DllImport("user32",SetLastError = true)] private static extern bool UpdateLayeredWindow(
        nint window, nint screen, ref Point dst, ref Size size, nint dc, ref Point src, uint key, ref uint blend, uint flags);

    private readonly nint dc = CreateCompatibleDC(0);
    private readonly nint dib, bits, old;
    private readonly int[] pixels;
    public Size Size { get; }

    internal Layer(Size size)
    {
        Size = size;
        pixels = new int[size.Width * size.Height];
        var header = new Header { Size = 40, Width = size.Width, Height = -size.Height, Planes = 1, BitCount = 32 };
        dib = CreateDIBSection(dc, ref header, 0, out bits, 0, 0);
        if (dib == 0) { DeleteDC(dc); throw new System.ComponentModel.Win32Exception(); }
        old = SelectObject(dc, dib);
    }

    internal void Draw(nint window, Point origin, PetArt art)
    {
        var size = Size;
        art.Raster(size.Width, size.Height, pixels);
        Marshal.Copy(pixels, 0, bits, pixels.Length);
        Point src = default;
        uint blend = 0x01ff0000; // AC_SRC_ALPHA and 100% constant opacity.
        if (!UpdateLayeredWindow(window, 0, ref origin, ref size, dc, ref src, 0, ref blend, 2))
            throw new System.ComponentModel.Win32Exception();
    }

    public void Dispose()
    {
        SelectObject(dc, old);
        DeleteObject(dib);
        DeleteDC(dc);
    }
}
