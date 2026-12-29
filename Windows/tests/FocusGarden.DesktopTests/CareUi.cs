using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static bool allowTips;

    private static async void CheckCare(Garden garden,string data)
    {
        var c = garden.Card;
        var care = garden.Care;
        var center = garden.Reminders;
        string file = Path.Combine(data,"reminders.json");
        void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Home() => c.Open(Sheet.Home,null,false);
        void Open() { Home(); Click(c.More); Click(c.CareLink); }
        long now = -15_000;
        void SamplePc(int count,double? memory)
        {
            for (int n=0;n<count;n++)
            {
                now += 15_000;
                bool disk = care.State.NeedsDisk(now);
                var ticks = (ulong)(now / 15_000);
                care.Observe(new(new CpuTimes(ticks*80,ticks*100,0),memory,disk ? 38.4 : null),now,disk);
            }
        }
        Open();
        Check(c.Page == Sheet.Care && !care.Running && !File.Exists(file) && c.CareEnabled.IsChecked == false &&
            !c.CareReadings.IsVisible,"opening care starts nothing");
        Capture(c,"care-off-zh");
        var block = Directory.CreateDirectory(file+".tmp");
        c.CareEnabled.IsChecked = true;
        Check(!care.Running && !center.Book.ComputerCare && c.CareEnabled.IsChecked == false &&
            c.ReminderWarnings.IsVisible,"failed opt-in stays off");
        block.Delete();
        c.CareEnabled.IsChecked = true;
        Check(care.Running && !center.WriteFailed && ReminderBook.Load(file) is
            { ComputerCare:true, Script:false, Codex:false, Quota:false },"independent persisted opt-in");
        byte[] consent = File.ReadAllBytes(file);
        SamplePc(1,null);
        Check(c.MemoryValue.Text=="—" && c.CpuValue.Text=="—" && c.DiskValue.Text.Contains("GiB"),
            "first interval and missing data shown honestly");
        SamplePc(4,95);
        Check(garden.Animating && !care.State.Busy && c.CpuValue.Text=="20%","short spike leaves motion alone");
        SamplePc(1,95);
        Check(!garden.Animating && garden.Current.Frame==0 && !garden.Prefs.ReducedMotion &&
            garden.TrayCaption(garden.Engine.View()).Contains("减轻动画"),"pressure pauses the loop without changing preference");
        Check(c.CareHeading.Text.Contains("内存") && c.DismissCare.IsVisible && garden.CareTip==null &&
            center.Book.Unread==0 && consent.SequenceEqual(File.ReadAllBytes(file)),"status without popup, unread or sample writes");
        Capture(c,"care-busy-zh");
        Check(c.CareRecent.Text.Contains("内存") && care.Events.All.Count==1,"only sustained pressure logged");
        Click(c.ClearCare);
        Check(care.Events.All.Count==0 && c.CareRecent.Text=="" && care.State.Busy,"clearing history does not change pressure");
        c.Dismiss();
        SamplePc(1,95);
        Check(garden.CareTip==null && care.State.Pending==CareMessage.Busy,"input or shell busy defers a tip");
        allowTips = true;
        Check(garden.Engine.Start(1),"focus can start under pressure");
        demo.Seconds += 12;
        garden.Refresh();
        SamplePc(2,95);
        Check(garden.CareTip==null && garden.Engine.View().Remaining==48 && !garden.Animating,
            "running timer defers care without losing time");
        garden.Engine.TogglePause();
        garden.Change(garden.Prefs with { Hidden=true });
        SamplePc(1,95);
        garden.Change(garden.Prefs with { Hidden=false,Through=true });
        SamplePc(1,95);
        Check(garden.CareTip==null && !garden.Animating,"hidden and click-through stay quiet");
        garden.Change(garden.Prefs with { Through=false });
        SamplePc(1,95);
        var tip = garden.CareTip!;
        Check(tip.IsVisible && !tip.IsActive && !c.IsVisible && tip.Caption.Text.Contains("内存"),
            "one deferred nonactivating care tip");
        Click(tip.OpenAlert);
        Check(c.Page==Sheet.Care && !tip.IsVisible && !care.State.ShowOnHome,"open the matching care panel");
        c.TellOnRecovery.IsChecked = true;
        c.Dismiss();
        SamplePc(3,98);
        Check(!tip.IsVisible && care.State.NotifyOnRecovery && !garden.Animating,"same episode never repeats");
        SamplePc(4,50);
        Check(care.State.Settling && !garden.Animating && !tip.IsVisible,"settling still reduces motion");
        SamplePc(1,50);
        Check(garden.Animating && !care.State.Busy && tip.IsVisible && tip.Caption.Text.Contains("缓过来"),
            "recovered after a full minute, one requested tip");
        Click(tip.CloseAlert);
        SamplePc(5,94);
        Check(!garden.Animating && !tip.IsVisible && care.State.ShowOnHome,"cooldown suppresses only the popup");
        Home();
        Check(c.HomeCare.IsVisible && !c.HomeTask.IsVisible,"care has its own home line");
        Click(c.HomeCare);
        garden.Change(garden.Prefs with { English=true,ReducedMotion=true });
        Check(c.CareHeading.Text.Contains("Memory") && c.DismissCare.Content.ToString()=="Got it",
            "English care panel");
        Capture(c,"care-busy-en");
        Click(c.DismissCare);
        Check(!c.HomeCare.IsVisible && care.Running && care.State.Busy,"ack hides care line without turning off checks");
        c.Dismiss();
        SamplePc(5,55);
        Check(!garden.Animating && !care.State.Busy && !tip.IsVisible,"manual motion preference and quiet recovery preserved");
        garden.Change(garden.Prefs with { English=false, ReducedMotion=false });
        garden.Engine.TogglePause();
        SamplePc(5,96);
        demo.Seconds += 48;
        garden.Refresh();
        Check(garden.BubbleVisible && !tip.IsVisible && garden.Engine.Data.History.Single().Recorded==60,
            "focus completion has priority and is saved once");
        SendMessage(garden.Companion.Handle,0x218,4,0);
        Check(!care.Running && !care.State.Sampled && garden.Animating && center.Book.ComputerCare,
            "synthetic suspend clears the sampling window");
        SendMessage(garden.Companion.Handle,0x218,0x12,0);
        Check(care.Running && !care.State.Sampled,"synthetic resume takes a new baseline");
        garden.Change(garden.Prefs);
        center.Change(center.Book.Enable(TaskSource.Script,true));
        long time = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()+1000;
        TurnSignal Signal(TurnPhase phase) => new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,time,time);
        center.Ingest([Signal(Waiting)]);
        SamplePc(5,96);
        Check(garden.ReminderVisible && !tip.IsVisible && care.State.Pending==CareMessage.Busy,
            "visible approval tip takes priority over new pressure");
        Click(garden.TaskBubble!.CloseAlert);
        SamplePc(1,96);
        Check(tip.IsVisible && center.Book.Unread==1,"deferred care tip leaves approval unread");
        center.Ingest([Signal(Interrupted)]);
        Check(!tip.IsVisible && garden.ReminderVisible && center.Book.Unread==2,
            "incoming interruption preempts a care bubble");
        Open();
        block=Directory.CreateDirectory(file+".tmp");
        c.CareEnabled.IsChecked = false;
        Check(c.StopCarePanel.IsVisible && c.StopCareImpact.Text.Length>0 && care.Running && center.Book.ComputerCare &&
            c.CareEnabled.IsChecked==true,"off impact appears before stopping or deleting events");
        Capture(c,"care-impact");
        Click(c.KeepCare);
        Check(care.Running && !c.StopCarePanel.IsVisible && !center.WriteFailed,"cancel leaves sampling and saved preference alone");
        c.CareEnabled.IsChecked=false;
        Click(c.StopCare);
        Check(care.Events.All.Count==0 && c.CareRecent.Text=="","turning off wipes event history");
        Check(center.WriteFailed && !care.Running && !care.State.Sampled && garden.Animating && c.ReminderWarnings.IsVisible,
            "failed off write still stops now");
        block.Delete();
        Click(c.RetryReminders);
        SamplePc(8,99);
        Check(!center.WriteFailed && !care.State.Sampled && ReminderBook.Load(file) is
            { ComputerCare:false, Script:true, Unread:2 } && c.MemoryValue.Text.Length==0,
            "retry saves off without altering other sources or notices and rejects later data");
        c.Dismiss();
        await CheckCareCancellation();
        garden.Quit();
    }

    private static async Task CheckCareCancellation()
    {
        var entered = new TaskCompletionSource<CancellationToken>(TaskCreationOptions.RunContinuationsAsynchronously);
        using var release = new ManualResetEventSlim();
        int reads = 0;
        using var monitor = new ComputerCare((disk,token) =>
        {
            if (Interlocked.Increment(ref reads)==1)
            {
                entered.TrySetResult(token);
                release.Wait(TimeSpan.FromSeconds(4));
                return new(null,99,1);
            }
            return new(null,30,40);
        });
        monitor.SetRunning(true);
        var first = await entered.Task.WaitAsync(TimeSpan.FromSeconds(4));
        monitor.SetRunning(false);
        monitor.SetRunning(true);
        for (int n=0;n<100 && !monitor.State.Sampled;n++) await Task.Delay(20);
        release.Set();
        await Task.Delay(100);
        Check(first.IsCancellationRequested && reads==2 && monitor.State.MemoryPercent==30,
            "late worker cannot overwrite a new opt-in");
        monitor.Dispose();
        Check(!monitor.Running && !monitor.State.Sampled,"dispose forgets readings");
    }

    private static void CheckIssues(Garden garden,string data)
    {
        var c = garden.Card;
        var center = garden.Reminders;
        center.Change(ReminderBook.Empty.Enable(TaskSource.Script,true).WithQuota(true).Mode(true));
        long now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()+1000;
        TurnSignal Event(TurnPhase phase,int delta) =>
            new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,now,now+delta);
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Home() => c.Open(Sheet.Home,null,false);
        var failure = Event(Failed,1);
        var stop = Event(Interrupted,2);
        center.Ingest([failure]);
        Home();
        var stale = (Button)c.HomeAcknowledge.Children[0];
        center.Ingest([stop]);
        Click(stale);
        Check(center.Book.Inbox.Single().Signal==stop && c.TaskBrief.Text.Contains("中断"),
            "late action targets the event, never its replacement");
        Click(stale);
        Check(center.Book.Unread==1 && c.Page==Sheet.Home,"double action is idempotent");
        var home = (Button)c.HomeAcknowledge.Children[0];
        Check(home.Content.ToString()=="知道了" && AutomationProperties.GetName(home).Contains("中断"),
            "localized home action has a spoken target");
        Capture(c,"issue-home-zh");
        Click(home);
        Check(!c.HomeTask.IsVisible && !c.HomeAcknowledge.IsVisible && center.Book.Unread==0,
            "inline interruption dismissed without navigation");
        var check = Event(Running,3);
        center.Ingest([check]);
        center.Change(center.Book.Subscribe(check.Id,true,"检查导出的封面"));
        var pending = Event(Waiting,4);
        var a = Event(Failed,5);
        var b = Event(Interrupted,6);
        center.Ingest([pending,a,b,Event(Completed,7),check with {Phase=Failed,Changed=now+8}]);
        center.IngestQuota([new(300,1,now/1000+500)],now/1000);
        Check(!c.HomeAcknowledge.IsVisible && center.Book.Unread==6 && c.HomeLimit.IsVisible,
            "input takes priority and has no shortcut");
        Click(c.More); Click(c.ReminderLink);
        Button[] Actions() => c.InboxList.Children.OfType<DockPanel>().Select(d => (Button)d.Children[0]).ToArray();
        Check(Actions().Length==2,"shortcuts only on unprotected failure and interruption");
        Capture(c,"issues-zh");
        Click(Actions().Single(x => AutomationProperties.GetAutomationId(x)=="GotIt"+a.Id.Turn.ToString("N")));
        Check(c.Page==Sheet.Reminders && center.Book.Unread==5 && !center.Book.Inbox.Any(x => x.Signal==a) &&
            garden.TrayCaption(garden.Engine.View()).Contains("5 条"),"one failure only across tray and list");
        garden.Change(garden.Prefs with { English=true });
        Check(Actions().Single().Content.ToString()=="Got it","English inline action");
        Capture(c,"issues-en");
        Click(Actions().Single());
        Check(center.Book.Unread==4 && center.Book.Inbox.Any(x => x.Signal==pending) &&
            center.Book.Inbox.Any(x => x.Check.Length>0) && center.Book.Limits!.Single().Unread,
            "approval, failed checklist, other completion and quota remain");
        using var restart = new ReminderCenter(data,false);
        restart.Ingest([a,b]);
        Check(restart.Book.Unread==4 && restart.Book.Recent.SelectMany(g => g).Count()==6,
            "restart keeps unrelated notices and issue history without replay");
        Click(c.ReadAll);
        Check(center.Book.Unread==2 && center.Book.Notices.All(x => x.Protected),"batch protections unchanged");
        Click((Button)c.InboxList.Children[1]);
        Check(c.ReviewNotice.IsVisible && c.NoticeBody.Text.Contains("检查导出的封面") && center.Book.Unread==2,
            "failed checklist still requires explicit review");
        garden.Quit();
    }
}
