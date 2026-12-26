using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using FocusGarden.Core;

namespace FocusGarden.Windows;

/// One v4 notification icon. NIN_KEYSELECT is the Win+B / Enter path.
internal sealed class Tray : IDisposable
{
    private const int Callback = 0x8011;
    private readonly int recreated = Native.RegisterWindowMessage("TaskbarCreated");
    private readonly Companion owner;
    private bool installed, version4;
    private (Pose, int)? badge;
    internal event Action<bool>? Selected;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct IconData
    {
        public uint Size;
        public nint Window;
        public uint Id, Flags, Message;
        public nint Icon;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string Tip;
        public uint State, StateMask;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=256)] public string Info;
        public uint Version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=64)] public string Title;
        public uint InfoFlags;
        public Guid Guid;
        public nint Balloon;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct Identity { public uint Size; public nint Window; public uint Id; public Guid Guid; }

    [DllImport("shell32",CharSet=CharSet.Unicode)] private static extern bool Shell_NotifyIcon(int command, ref IconData data);
    [DllImport("shell32")] private static extern int Shell_NotifyIconGetRect(ref Identity id, out Native.Rect rect);
    [DllImport("user32")] private static extern bool DestroyIcon(nint icon);
    private IconData data;

    internal Tray(Companion companion)
    {
        owner = companion;
        data = new()
        {
            Size = (uint)Marshal.SizeOf<IconData>(), Window = companion.Handle, Id = 1,
            Flags = 1 | 2 | 4 | 128, Message = Callback, Tip = "", Title = "", Info = "", Version = 4
        };
        companion.ShellMessage += OnMessage;
    }

    private void OnMessage(int message, nint w, nint l)
    {
        if (message == recreated) { installed = false; Install(); return; }
        if (message != Callback) return;
        if (!version4)
        {
            if (l == 0x202 || l == 0x205) Selected?.Invoke(l == 0x205);
            return;
        }
        switch ((int)l & 0xffff)
        {
            case 0x400: // NIN_SELECT
            case 0x401: Selected?.Invoke(false); break;
            case 0x7b: Selected?.Invoke(true); break;
        }
    }

    internal Rectangle? Bounds()
    {
        var id = new Identity { Size = (uint)Marshal.SizeOf<Identity>(), Window = data.Window, Id = data.Id };
        return Shell_NotifyIconGetRect(ref id, out var rect) == 0 ? rect.Bounds : null;
    }

    private void Install()
    {
        if (data.Icon == 0) return;
        installed = Shell_NotifyIcon(0, ref data);
        version4 = installed && Shell_NotifyIcon(4, ref data);
    }

    internal void Update(string text, Snapshot view)
    {
        var key = (view.Pose,view.Marks);
        if (text == data.Tip && badge == key && installed) return;
        data.Tip = text;
        if (badge != key)
        {
            var old = data.Icon;
            data.Icon = Paw(key.Pose,key.Marks);
            badge = key;
            if (old != 0) DestroyIcon(old);
        }
        if (installed) installed = Shell_NotifyIcon(1,ref data);
        if (!installed) Install();
    }

    internal static nint Paw(Pose pose, int level)
    {
        using var bmp = new Bitmap(32,32);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using var fill = new SolidBrush(ColorTranslator.FromHtml(pose switch
        {
            Pose.Paused => "#A77449", Pose.Working or Pose.Focus => "#397967",
            Pose.Due => "#B04B38", _ => "#C46247"
        }));
        using var border = new Pen(Color.FromArgb(255,251,240), 1.6f);
        void Pad(int x, int y, int w, int h)
        {
            g.FillEllipse(fill,x,y,w,h);
            g.DrawEllipse(border,x,y,w,h);
        }
        Pad(1,9,6,8);
        Pad(8,2,7,10);
        Pad(17,2,7,10);
        Pad(25,9,6,8);
        Pad(6,13,20,15);
        for (int i = 0; i < level; i++) g.FillRectangle(Brushes.Gold,6+5*i,20,4,4);
        return bmp.GetHicon();
    }

    public void Dispose()
    {
        owner.ShellMessage -= OnMessage;
        if (installed) Shell_NotifyIcon(2,ref data);
        if (data.Icon != 0) DestroyIcon(data.Icon);
    }
}
