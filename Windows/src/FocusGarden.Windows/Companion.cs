using System;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using FocusGarden.Core;
using static FocusGarden.Windows.Native;

namespace FocusGarden.Windows;

internal sealed class Companion : NativeWindow, IDisposable
{
    internal event Action<Target>? Clicked;
    internal event Action? RightClicked, DisplayChange;
    internal event Action<bool>? Suspended;
    internal event Action<Placement>? Moved;
    internal event Action<int, nint, nint>? ShellMessage;
    internal Rectangle Bounds { get; private set; }
    internal bool Visible { get; private set; }
    private Layer? layer;
    private PetArt? art;
    private Picture? drawn;
    private bool moving;
    private Target pressed;
    private Point down, start;
    private double dpi;
    private Preferences prefs = new();

    public Companion()
    {
        CreateHandle(new CreateParams
        {
            Caption = "时景 · 栗子", Style = unchecked((int)0x80000000),
            ExStyle = Layered | NoActivate | ToolWindow | Topmost
        });
    }

    internal void Apply(Preferences settings)
    {
        prefs = settings;
        int ex = GetWindowLong(Handle, ExStyle);
        SetWindowLong(Handle, ExStyle, settings.Through ? ex | Transparent : ex & ~Transparent);
        if (settings.Hidden)
        {
            ShowWindow(Handle, 0);
            Visible = false;
            drawn = null;
            return;
        }
        Screen screen = Screen.AllScreens.FirstOrDefault(s => s.DeviceName == settings.Position?.Device)
            ?? Screen.PrimaryScreen!;
        var area = screen.WorkingArea;
        var size = Dimensions(screen);
        var point = new Point(area.Right - size.Width - Round(28*dpi), area.Bottom - size.Height - Round(20*dpi));
        if (settings.Position is { } saved && screen.DeviceName == saved.Device)
        {
            var (x,y) = saved.Resolve(area.Left,area.Top,area.Width-size.Width,area.Height-size.Height);
            point = new(x,y);
        }
        Bounds = new(Fit(area, point, size), size);
        drawn = null;
    }

    private Size Dimensions(Screen screen)
    {
        dpi = Dpi(screen);
        double s = Math.Clamp(prefs.Scale,.5,3)*dpi;
        return new(Round(PetArt.Width*s), Round(PetArt.Height*s));
    }

    internal void Paint(Picture picture)
    {
        if (prefs.Hidden || drawn == picture) return;
        art = new PetArt(picture);
        drawn = picture;
        Render();
        if (!Visible) { ShowWindow(Handle, 4); Visible = true; } // SW_SHOWNOACTIVATE
    }

    private void Render()
    {
        if (layer?.Size != Bounds.Size)
        {
            layer?.Dispose();
            layer = new(Bounds.Size);
        }
        layer.Draw(Handle, Bounds.Location, art!);
    }

    private void Drag(Point local, bool release)
    {
        var point = new Point(Bounds.X + local.X, Bounds.Y + local.Y);
        int dx = point.X - down.X, dy = point.Y - down.Y;
        if (!moving && dx * (double)dx + dy * (double)dy < 16 * dpi * dpi) return;
        moving = true;
        var screen = Screen.FromPoint(point);
        var size = Dimensions(screen);
        var origin = new Point(start.X + dx, start.Y + dy);
        if (release) origin = Fit(screen.WorkingArea, origin, size);
        bool resized = Bounds.Size != size;
        Bounds = new(origin, size);
        if (resized) Render();
        else SetWindowPos(Handle, 0, origin.X, origin.Y, 0, 0, NoActivation | NoSize | KeepZ);
        if (release)
        {
            var a = screen.WorkingArea;
            Moved?.Invoke(Placement.In(screen.DeviceName,a.Left,a.Top,a.Width-size.Width,a.Height-size.Height,
                origin.X,origin.Y));
        }
    }

    protected override void WndProc(ref Message m)
    {
        var p = new Point(unchecked((short)(long)m.LParam), unchecked((short)((long)m.LParam >> 16)));
        switch (m.Msg)
        {
            case 0x218: // WM_POWERBROADCAST: suspend / automatic resume
                if (m.WParam == 4 || m.WParam == 0x12) Suspended?.Invoke(m.WParam == 4);
                break;
            case MouseActivate: m.Result = 3; return; // MA_NOACTIVATE, keep the click.
            case 0x201: // WM_LBUTTONDOWN
                if (prefs.Through || art == null) return;
                pressed = art.Hit(p.X+.5,p.Y+.5,Bounds.Width,Bounds.Height);
                if (pressed == Target.Clear) return;
                start = Bounds.Location;
                down = new Point(start.X+p.X,start.Y+p.Y);
                moving = false;
                SetCapture(Handle);
                return;
            case 0x200 when pressed != Target.Clear && GetCapture() == Handle:
                Drag(p,false);
                return;
            case 0x202 when pressed != Target.Clear:
                var target = pressed;
                Drag(p,true);
                bool dragged = moving || start != Bounds.Location;
                moving = false;
                pressed = Target.Clear;
                ReleaseCapture();
                if (!dragged) Clicked?.Invoke(target);
                return;
            case 0x215: moving = false; pressed = Target.Clear; break;
            case 0x205 when !prefs.Through: RightClicked?.Invoke(); return;
            case 0x1e: // WM_TIMECHANGE, including a new local time zone
                System.TimeZoneInfo.ClearCachedData();
                break;
            case DpiChanged:
            case DisplayChanged:
            case 0x1a: // WM_SETTINGCHANGE includes taskbar/work area changes.
                if (!moving) DisplayChange?.Invoke();
                break;
            default:
                if (m.Msg >= 0x400) ShellMessage?.Invoke(m.Msg,m.WParam,m.LParam);
                break;
        }
        base.WndProc(ref m);
    }

    public void Dispose()
    {
        if (GetCapture() == Handle) ReleaseCapture();
        DestroyHandle();
        layer?.Dispose();
    }
}
