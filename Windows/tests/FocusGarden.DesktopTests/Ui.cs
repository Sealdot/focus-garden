using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private sealed class SampleClock : IClock
    {
        internal int Seconds;
        public Sample Read() => new(Guid.Empty, Seconds * TimeSpan.TicksPerSecond,
            new DateTimeOffset(2026,1,7,4,0,0,TimeSpan.Zero).AddSeconds(Seconds));
    }
    private static readonly SampleClock demo = new();

    private static void SeedRecovery(string data)
    {
        if (Directory.Exists(data)) throw new IOException("Choose a fresh test directory.");
        var store = new DiskLibrary(data);
        var engine = new Focus(new SystemClock(),store);
        engine.Start(1,"sample");
        engine.WriteNote("fixture");
        engine.TogglePause();
        var paused = store.Load().Active!;
        store.Write(new(paused with { Pauses = [null!] }, []));
    }

    private static void CheckRecovery(Garden garden, string data)
    {
        var path = Path.Combine(data, "focus.json");
        var original = File.ReadAllBytes(path);
        var backup = File.ReadAllBytes(path + ".bak");
        var card = garden.Card;
        card.Open(Sheet.Home,null,false);
        Check(!card.Start.IsVisible && card.Reload.IsVisible && !card.RetryStart.IsVisible,
            "damaged library blocks writes");
        card.Reload.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(original.SequenceEqual(File.ReadAllBytes(path)) &&
            backup.SequenceEqual(File.ReadAllBytes(path + ".bak")), "failed retry preserves both files");
        File.WriteAllBytes(path,backup);
        card.Reload.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(!card.Reload.IsVisible && garden.Engine.View().Pose == Pose.Paused &&
            card.Note.Text == "fixture", "retry restores session and note");
        garden.Quit();
    }

    private static void Capture(Window card, string label)
    {
        card.UpdateLayout();
        var root = (FrameworkElement)card.Content;
        Log($"{label} {root.ActualWidth}x{root.ActualHeight}");
        var image = new RenderTargetBitmap((int)Math.Ceiling(root.ActualWidth*2),
            (int)Math.Ceiling(root.ActualHeight*2),192,192,PixelFormats.Pbgra32);
        image.Render(root);
        PngBitmapEncoder encoder = new();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var stream = File.Create(Path.Combine(folder,label+".png"));
        encoder.Save(stream);
    }

    private static void RunUi(Garden garden)
    {
        try
        {
            using var reference = new System.Drawing.Bitmap(Path.Combine(AppContext.BaseDirectory,"idle.png"));
            var idle = new PetArt(new(Pose.Waiting));
            int compared = 0, differences = 0;
            for (int i = 0; i < idle.Pixels.Length; i++)
            {
                var rgb = reference.GetPixel(6*(i%125)+3,6*(i/125)+3);
                if (rgb.A == 0 && idle.Pixels[i] == 0) continue;
                compared++;
                if (rgb.ToArgb() != idle.Pixels[i]) differences++;
            }
            Log($"idle reference: {differences} mismatches in {compared} visible cells");
            Check(compared > 1000 && differences < compared * .02,"Mac idle center colors and silhouette");
            var c = garden.Card;
            void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            foreach (var screen in System.Windows.Forms.Screen.AllScreens)
                Log($"screen {screen.Bounds.Size} work {screen.WorkingArea.Size} DPI {Native.Dpi(screen)*96}");
            var pet = garden.Companion;
            Check(pet.Visible && !c.IsVisible && !garden.BubbleVisible,"passive launch");
            int flags = Native.GetWindowLong(pet.Handle,Native.ExStyle);
            Check((flags & Native.NoActivate) != 0 && (flags & Native.Layered) != 0 && (flags & Native.ToolWindow) != 0,
                "no activation, layered, tool window");
            Log("pet " + pet.Bounds);
            void Esc() => c.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(c),0,Key.Escape)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            void Home() => c.Open(Sheet.Home,null,false);
            void ExitPage() { Click(c.More); Click(c.Settings); Click(c.Quit); }
            Home();
            Check(c == garden.Card && c.Start.IsVisible && !c.RecoverPet.IsVisible &&
                !c.Quit.IsVisible && !c.Desktop.IsVisible && !c.Pause.IsVisible,"quiet home");
            Capture(c,"home-zh");
            Click(c.More);
            Check(!c.Start.IsVisible && c.Settings.IsVisible && !c.Quit.IsVisible,"more replaces home");
            Capture(c,"more-zh");
            Click(c.Desktop);
            c.Scale.Value = 2.3;
            c.Through.IsChecked = true;
            Check((Native.GetWindowLong(pet.Handle,Native.ExStyle) & Native.Transparent) != 0,"whole-window click through");
            c.ShowPet.IsChecked = false;
            Check(!pet.Visible && !garden.Animating,"hidden");
            Esc(); Esc();
            Click(c.RecoverPet);
            Check(pet.Visible && garden.Prefs is { Scale:2.3, Through:true } && c.RecoverPet.IsVisible,
                "show alone preserves size and clicks");
            Click(c.More); Click(c.Desktop);
            c.ShowPet.IsChecked = false;
            Click(c.ResetPosition);
            Check(pet.Visible && garden.Prefs is { Scale:2.3, Through:true },"find preserves size and clicks");
            Capture(c,"desktop-zh");
            Esc();
            Check(c.Page == Sheet.More,"Esc back to more");
            Esc();
            Check(c.Page == Sheet.Home && c.RecoverPet.IsVisible,"Esc back home");
            Click(c.RecoverPet);
            Check(!garden.Prefs.Through && garden.Prefs.Scale == 2.3 && !c.RecoverPet.IsVisible &&
                (Native.GetWindowLong(pet.Handle,Native.ExStyle) & Native.Transparent)==0,"restore clicks only");
            Esc();
            Check(!c.IsVisible,"Esc closes home");
            c.Open(Sheet.Shortcut,null,false);
            Capture(c,"shortcut-zh");
            Click(c.QuickPet);
            Home();
            Check(!pet.Visible && c.RecoverPet.IsVisible,"shortcut hides pet");
            Click(c.RecoverPet);
            Click(c.Options);
            c.Minutes.Text = "1441";
            Click(c.ApplyMinutes);
            Check(c.MinuteError.IsVisible && c.Minutes.Text == "1441" && garden.SelectedMinutes == 25 &&
                garden.Engine.Data.Active == null,"inline error keeps invalid duration without starting");
            Capture(c,"minutes-zh");
            Click((Button)c.Presets.Children[0]);
            Check(garden.CupText(garden.Engine.View()).Contains("1 分钟") && garden.Engine.Data.Active == null,
                "cup reflects one-minute preset");
            Click(c.Options);
            c.Minutes.Text = "25";
            Click(c.ApplyMinutes);
            c.TaskName.Text = "整理读书笔记";
            Click(c.Start);
            demo.Seconds += 433;
            garden.Refresh();
            Check(!c.Start.IsVisible && c.Time.Text == "17:47","running state");
            Capture(c,"focus-zh");
            c.Note.Text = "先梳理第一章";
            Click(c.CloseCard);
            demo.Seconds += 7;
            Check(!c.IsVisible && garden.Engine.View().Remaining == 1060,"hide does not pause");
            Home();
            Click(c.End);
            Check(c.Confirmation.IsVisible,"early end confirmation");
            Esc();
            Click(c.Pause);
            Check(garden.Engine.View().Pose == Pose.Paused,"pause");
            Capture(c,"paused-zh");
            demo.Seconds += 100;
            Click(c.Pause);
            ExitPage();
            Check(c.Page == Sheet.Exit && c.PauseQuit.IsVisible && !c.ExitRisk.IsVisible,"running exit guard");
            Capture(c,"exit-zh");
            Click(c.CancelQuit);
            Click(c.SwitchLanguage);
            c.Reduce.IsChecked = true;
            Check(!garden.Animating && garden.Prefs.English,"reduced motion and language");
            Esc(); Esc();
            Capture(c,"focus-en");
            Click(c.End);
            Capture(c,"confirm-en");
            Click(c.ConfirmEnd);
            Check(garden.Engine.Data.History.Single() is { Recorded:440, Note:"先梳理第一章" } &&
                garden.TodayMinutes == 7 && c.Start.Content.ToString()!.Contains("25"),"note, today, default duration");
            Click(c.More); Click(c.Records);
            Check(c.Entries.Items.Count == 1,"recent sessions");
            Capture(c,"records-en");
            Esc(); Esc();
            demo.Seconds += 8;
            garden.Refresh();
            Capture(c,"home-en");
            var data = Path.Combine(folder,role+"-data");
            var obstacle = Directory.CreateDirectory(Path.Combine(data,"desktop.json.tmp"));
            Click(c.More); Click(c.Settings); Click(c.SwitchLanguage);
            Check(c.RetryPreferences.IsVisible && !c.RetryStart.IsVisible,"only settings retry");
            obstacle.Delete();
            Click(c.RetryPreferences);
            Check(!garden.PreferencesFailed && garden.Engine.Data.Active == null,"retry settings never starts timer");
            Esc(); Esc();
            obstacle = Directory.CreateDirectory(Path.Combine(data,"focus.json.tmp"));
            Click(c.Options); Click((Button)c.Presets.Children[0]);
            Click(c.Start);
            Check(c.RetryStart.IsVisible && c.RetryStart.Content.ToString()!.Contains("1 分钟") &&
                !c.Start.IsVisible && !c.Retry.IsVisible && !c.Reload.IsVisible,"failed start retry");
            Capture(c,"retry-start-zh");
            obstacle.Delete();
            Click(c.Retry); Click(c.RetryPreferences); Click(c.Reload);
            Check(garden.Engine.Data.Active == null,"unrelated retries cannot start");
            Click(c.RetryStart);
            Check(garden.Engine.Data.Active?.Seconds == 60,"retry starts chosen duration");
            garden.Peek();
            Check(garden.BubbleVisible,"time bubble");
            garden.Pet();
            Check(garden.Current.Pose == Pose.Pet,"pet reaction");
            obstacle.Create();
            Click(c.End); Click(c.ConfirmEnd);
            Check(c.Retry.IsVisible && garden.Engine.View().Pose == Pose.Due &&
                garden.Engine.Data.History.Length == 1,"disk error and pending feedback");
            Capture(c,"pending-zh");
            ExitPage();
            Check(c.ExitRisk.IsVisible && !c.PauseQuit.IsVisible,"warn before discarding unsaved time");
            Click(c.CancelQuit); Esc(); Esc();
            obstacle.Delete();
            Click(c.Retry); Click(c.Retry);
            Check(garden.Engine.Data.History.Length == 2 && !c.Retry.IsVisible,"retry commits only once");
            Click(c.Options); Click((Button)c.Presets.Children[0]);
            c.Open(Sheet.Shortcut,null,false);
            Click(c.QuickFocus);
            Check(!c.IsVisible && garden.Engine.Data.Active?.Seconds == 60,"explicit shortcut start");
            c.Open(Sheet.Shortcut,null,false);
            demo.Seconds += 60;
            garden.Refresh();
            Click(c.QuickFocus);
            Check(c.Page == Sheet.Home && garden.Engine.Data.Active == null && garden.TodayMinutes == 8,
                "expired shortcut cannot start a new session");
            demo.Seconds += 86400;
            garden.Refresh();
            Check(garden.TodayMinutes == 0,"new local day resets footer");
            Click(c.Options);
            c.Minutes.Text = "1440";
            Click(c.ApplyMinutes);
            Click(c.Start);
            Check(garden.Engine.View().Active!.Seconds == 86400,"one-day maximum");
            Capture(c,"long-zh");
            ExitPage();
            Click(c.PauseQuit);
            Check(garden.Quitting && new DiskLibrary(data).Load().Active?.Paused == true,"pause persisted before quit");
            Log("PASS UI");
        }
        catch (Exception e)
        {
            Log(e.ToString());
            Application.Current.Shutdown(1);
        }
    }
}
