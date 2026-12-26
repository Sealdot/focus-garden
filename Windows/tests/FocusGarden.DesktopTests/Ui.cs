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
        card.Open(false,null,false);
        Check(!card.Start.IsEnabled && card.Retry.IsVisible, "damaged library blocks writes");
        card.Retry.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(original.SequenceEqual(File.ReadAllBytes(path)) &&
            backup.SequenceEqual(File.ReadAllBytes(path + ".bak")), "failed retry preserves both files");
        File.WriteAllBytes(path,backup);
        card.Retry.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Check(!card.Retry.IsVisible && garden.Engine.View().Pose == Pose.Paused &&
            card.Note.Text == "fixture", "retry restores session and note");
        garden.Quit();
    }

    private static void Capture(Card card, string label)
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
            c.Open(false,null,false);
            Check(c == garden.Card,"single card");
            Capture(c,"idle-zh");
            Click(c.Options);
            Capture(c,"minutes-zh");
            Click((Button)c.Presets.Children[0]);
            Click(c.Start);
            Check(garden.Engine.View().Active?.Seconds == 60,"one-minute preset");
            c.Note.Text = "合成手记";
            Click(c.Pause);
            Check(garden.Engine.View().Pose == Pose.Paused,"pause");
            Capture(c,"paused-zh");
            Click(c.End);
            Check(c.Confirmation.IsVisible,"confirmation visible");
            Click(c.CancelEnd);
            Check(garden.Engine.View().Pose == Pose.Paused,"cancel while paused");
            Click(c.Pause);
            Click(c.SwitchLanguage);
            Click(c.Desktop);
            c.Scale.Value = 2.3;
            Check(garden.Prefs.English && Math.Abs(garden.Prefs.Scale - 2.3) < .01,"language and size");
            Capture(c,"focus-en");
            Click(c.End);
            Capture(c,"confirm-en");
            Click(c.ConfirmEnd);
            Check(garden.Engine.Data.History.Single().Note == "合成手记","early end retained note");
            Check(c.Start.Content.ToString()!.Contains("25"),"default reset");
            garden.Change(garden.Prefs with { Through = true });
            Check((Native.GetWindowLong(pet.Handle,Native.ExStyle) & Native.Transparent) != 0,"whole-window click through");
            garden.Change(garden.Prefs with { ReducedMotion = true, Through = false });
            Check(!garden.Animating && (Native.GetWindowLong(pet.Handle,Native.ExStyle) & Native.Transparent)==0,"reduced motion, interaction restored");
            c.RaiseEvent(new KeyEventArgs(Keyboard.PrimaryDevice,PresentationSource.FromVisual(c),0,Key.Escape)
                { RoutedEvent = Keyboard.PreviewKeyDownEvent });
            Check(!c.IsVisible,"Esc routed event hides the card");
            garden.Change(garden.Prefs with { Hidden = true });
            Check(!pet.Visible && !garden.Animating,"hidden");
            c.Open(true,null,false);
            Click(c.ResetPosition);
            Check(pet.Visible && garden.Prefs.Scale == 1.6 && !garden.Prefs.Through,"reset and recover");
            Click(c.Start);
            Click(c.CloseCard);
            Check(!c.IsVisible && garden.Engine.View().Remaining is >= 1490 and <= 1500,"timer continues when closed");
            garden.Peek();
            Check(garden.BubbleVisible,"time bubble");
            garden.Pet();
            Check(garden.Current.Pose == Pose.Pet, "pet reaction");
            var obstacle = Directory.CreateDirectory(Path.Combine(folder,role+"-data","focus.json.tmp"));
            garden.Engine.EndEarly();
            garden.Refresh();
            c.Open(false,null,false);
            Check(c.Retry.IsVisible && garden.Engine.View().Pose == Pose.Due &&
                garden.Engine.Data.History.Length == 1,"disk error and pending feedback");
            Capture(c,"pending-en");
            obstacle.Delete();
            Click(c.Retry);
            Click(c.Retry);
            Check(garden.Engine.Data.History.Length == 2 && !c.Retry.IsVisible,"retry commits only once");
            Click(c.Options);
            c.Minutes.Text = "1440";
            Click(c.ApplyMinutes);
            Click(c.Start);
            Check(garden.Engine.View().Active!.Seconds == 86400,"one-day maximum");
            Capture(c,"long-en");
            var handle = Tray.Paw(Pose.Waiting,0);
            using var icon = System.Drawing.Icon.FromHandle(handle);
            using var file = File.Create(Path.Combine(folder,"Paw.ico"));
            icon.Save(file);
            Log("PASS UI");
            garden.Quit();
        }
        catch (Exception e)
        {
            Log(e.ToString());
            Application.Current.Shutdown(1);
        }
    }
}
