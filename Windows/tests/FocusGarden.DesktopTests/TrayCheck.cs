using System;
using System.IO;
using System.Runtime.InteropServices;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    [DllImport("user32")] private static extern nint GetForegroundWindow();

    // Explicit opt-in only. Register our icon with Explorer without showing any windows,
    // injecting input or switching the desktop. Route synthetic events to our HWND only.
    private static int CheckShellIcon()
    {
        role = "tray";
        try
        {
            Native.SetProcessDpiAwarenessContext(-4);
            nint before = GetForegroundWindow();
            using var pet = new Companion();
            var tray = new Tray(pet);
            int selects = 0, menus = 0;
            using (tray)
            {
                tray.Selected += menu => { if (menu) menus++; else selects++; };
                tray.Update("时景 · M1", new Snapshot(Pose.Waiting,null,0,null,null,false));
                Until(() => tray.Bounds().HasValue,"Explorer registered icon",3);
                tray.Update("时景 · 12:30", new Snapshot(Pose.Working,750,2,null,null,false));
                Check(tray.Bounds().HasValue, "icon remains registered after update");
                const int callback = 0x8011;
                SendMessage(pet.Handle,callback,0,0x10400);
                SendMessage(pet.Handle,callback,0,0x10401);
                SendMessage(pet.Handle,callback,0,0x1007b);
                Check(selects == 2 && menus == 1, "v4 select, keyboard and context callbacks");
                Check(!IsWindowVisible(pet.Handle),"pet stayed hidden");
            }
            Until(() => tray.Bounds() == null,"icon removed",3);
            Check(before != 0 && GetForegroundWindow() == before,"foreground unchanged across tray check");
            return 0;
        }
        catch (Exception e) { Log(e.ToString()); return 1; }
        finally { Console.WriteLine(File.ReadAllText(Path.Combine(folder,role+".log"))); }
    }
}
