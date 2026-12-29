using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Automation;
using System.Windows.Threading;
using Drawing = System.Drawing;
using Screen = System.Windows.Forms.Screen;
using static FocusGarden.Windows.Native;

namespace FocusGarden.Windows;

internal sealed partial class Bubble : Window
{
    private readonly DispatcherTimer timer = new();
    private readonly nint handle;

    internal Bubble(Action open,Action? close = null)
    {
        InitializeComponent();
        OpenAlert.Click += (_,_) => { if (IsVisible) { Dismiss(); open(); } };
        if (close != null)
        {
            CloseAlert.Visibility = Visibility.Visible;
            CloseAlert.Click += (_,_) => { Dismiss(); close(); };
        }
        handle = new WindowInteropHelper(this).EnsureHandle();
        SetWindowLong(handle, ExStyle, GetWindowLong(handle,ExStyle) | NoActivate | ToolWindow);
        HwndSource.FromHwnd(handle)!.AddHook(NonActivating);
        timer.Tick += (_,_) => Dismiss();
    }

    private static nint NonActivating(nint h, int msg, nint w, nint l, ref bool handled)
    {
        if (msg != MouseActivate) return 0;
        handled = true;
        return 3;
    }

    internal void UpdateText(string text)
    {
        Caption.Text = text;
        AutomationProperties.SetName(OpenAlert,text);
    }

    internal void Say(string text, Drawing.Rectangle pet, int seconds,string? closeLabel = null)
    {
        timer.Stop();
        UpdateText(text);
        if (closeLabel != null)
        {
            AutomationProperties.SetName(CloseAlert,closeLabel);
            CloseAlert.ToolTip = closeLabel;
        }
        var screen = Screen.FromRectangle(pet);
        var area = screen.WorkingArea;
        double dpi = Dpi(screen);
        ((Border)Content).Measure(new Size(double.PositiveInfinity,double.PositiveInfinity));
        var desired = ((Border)Content).DesiredSize;
        var size = new Drawing.Size(Round(desired.Width*dpi),Round(desired.Height*dpi));
        var anchor = new Drawing.Point(pet.Left + (pet.Width-size.Width)/2,
            pet.Top + pet.Height/4 - size.Height - Round(6*dpi));
        if (anchor.Y < area.Top) anchor.Y = pet.Bottom + Round(6*dpi);
        var p = Fit(area,anchor,size);
        SetWindowPos(handle,0,p.X,p.Y,0,0,NoSize | KeepZ | NoActivation);
        Show();
        timer.Interval = TimeSpan.FromSeconds(seconds);
        timer.Start();
    }

    internal void Dismiss()
    {
        timer.Stop();
        Hide();
    }
}
