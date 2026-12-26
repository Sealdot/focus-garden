using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Drawing = System.Drawing;
using Screen = System.Windows.Forms.Screen;
using static FocusGarden.Windows.Native;

namespace FocusGarden.Windows;

internal sealed class Bubble : Window
{
    private readonly TextBlock caption = new()
    {
        Foreground = Brushes.White, FontSize = 13, FontWeight = FontWeights.SemiBold,
        TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap
    };
    private readonly DispatcherTimer timer = new();
    private readonly nint handle;

    internal Bubble(Action open)
    {
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ShowInTaskbar = ShowActivated = Focusable = false;
        Topmost = true;
        SizeToContent = SizeToContent.WidthAndHeight;
        FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
        Content = new Border
        {
            Background = new SolidColorBrush(Color.FromRgb(50,85,72)), CornerRadius = new(13),
            Padding = new Thickness(15,7,15,8), Child = caption, MaxWidth = 265
        };
        MouseLeftButtonUp += (_,_) => { Dismiss(); open(); };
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

    internal void Say(string text, Drawing.Rectangle pet, int seconds)
    {
        timer.Stop();
        caption.Text = text;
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
