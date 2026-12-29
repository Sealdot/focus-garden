using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using FocusGarden.Core;
using FocusGarden.Windows;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static async void CheckAlertSync(Garden garden,string data)
    {
        var c = garden.Card;
        var center = garden.Reminders;
        long t = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        long now = t/1000;
        int index = 0;
        TurnSignal Signal(TurnPhase phase) =>
            new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,t,t+(++index));
        void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Home() => c.Open(Sheet.Home,null,false);
        void Limit(int left,int seconds=0,int reset=60)
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(new { id=2,
                result=new { rateLimits=new { primary=new { usedPercent=100-left,
                    windowDurationMins=300,resetsAt=now+reset } } } }));
            center.IngestQuota(QuotaWindow.Decode(json.RootElement),now+seconds);
        }
        string Tray() => garden.TrayCaption(garden.Engine.View());
        var baseline = Tray();
        Home();
        Click(c.More); Click(c.ReminderLink); Click(c.Sources);
        Check(!c.QuotaEnabled.IsChecked!.Value && !center.Book.Quota,"quota opt-in off before choice");
        c.QuotaEnabled.IsChecked = true;
        Check(center.Book.Quota && !center.Book.Codex && !center.Book.Script,"allowance independent of tasks");
        c.Dismiss();
        Limit(2);
        var tip = garden.TaskBubble!;
        int shown = garden.ReminderPopups;
        Check(shown==1 && garden.ReminderVisible && !tip.IsActive && Tray()!=baseline,"low alert without activation");
        Limit(1);
        Check(garden.ReminderPopups==shown && center.Book.Unread==1 && tip.Caption.Text.EndsWith(" 1%"),
            "2 to 1 updates same visible bubble");
        Click(tip.CloseAlert);
        Check(!garden.ReminderVisible && Tray()==baseline && center.Book.Unread==0 && !c.IsVisible,
            "close reads low on every surface");
        Limit(1);
        using (var restart = new ReminderCenter(data,false))
        {
            int fresh=0;
            restart.Changed += n => { if (n != null) fresh++; };
            restart.IngestQuota([new(300,1,now+60)],now);
            Check(restart.Book.Unread==0 && fresh==0,"no repeat after close or restart");
        }
        Limit(0);
        Check(garden.ReminderPopups==shown+1 && center.Book.Unread==1,"zero alerts separately");
        await Task.Delay(5400);
        Check(!garden.ReminderVisible && center.Book.Unread==1,"timeout is not a read");
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        Click(c.CloseCard);
        Check(center.Book.Unread==1,"home does not auto-read exhaustion");
        Home();
        Click(c.HomeLimit);
        Check(c.Page==Sheet.Notice && c.NoticeBody.Text.Contains("0%") && Tray()==baseline,"exhaustion opens read detail");
        c.Dismiss();
        Limit(98,61,400);
        Check(center.Book.Unread==1 && garden.ReminderVisible,"measured reset");
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        Check(c.HomeLimit.IsVisible && !c.HomeTask.IsVisible && c.LimitBrief.Text.Contains("已重置"),"single reset line");
        Capture(c,"reset-zh");
        Click(c.CloseCard);
        Check(Tray()==baseline && !garden.ReminderVisible,"deliberate hide reads reset");
        Limit(2,62,400);
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        Check(c.HomeLimit.ActualHeight <= 30 && !c.HomeTask.IsVisible,"compact low allowance under focus");
        Capture(c,"low-zh");
        c.Dismiss();
        Check(center.Book.Unread==1,"passive hide preserves unread");
        Home();
        Click(c.HomeLimit);
        Capture(c,"quota-detail-zh");
        Check(c.NoticeBody.Text.Contains("预计重置") && center.Book.Unread==0 && !c.ReviewNotice.IsVisible,
            "quota details remain without an acknowledgement step");
        c.Dismiss();
        Limit(1,63,400);
        Check(center.Book.Unread==0,"read low not replayed by poll");
        center.Change(center.Book.Enable(TaskSource.Script,true).Mode(true));
        t=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        var a=Signal(Completed);
        var b=Signal(Completed);
        center.Ingest([a,b]);
        Home();
        Click(c.CloseCard);
        Check(center.Book.Unread==2,"pre-render close reads nothing");
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        Capture(c,"routine-zh");
        Click(c.CloseCard);
        Check(center.Book.Unread==1 && center.Book.Inbox.Single().Signal==a && Tray().Contains("1 条"),
            "only the rendered routine is read");
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        var replacement=Signal(Completed);
        center.Ingest([replacement]);
        Click(c.CloseCard);
        Check(center.Book.Unread==2,"replacement not yet rendered stays unread");
        Home();
        Click(c.HomeTask);
        Check(c.Page==Sheet.Notice && center.Book.Inbox.Single().Signal==a && !c.ReviewNotice.IsVisible,
            "ordinary detail preserves unrelated unread");
        c.Dismiss();
        var failure=Signal(Failed);
        center.Ingest([failure]);
        Home();
        await Dispatcher.Yield(DispatcherPriority.ApplicationIdle);
        Click(c.CloseCard);
        Check(center.Book.Unread==2,"home close keeps failure and hidden ordinary");
        Home(); Click(c.More); Click(c.ReminderLink);
        var line = (DockPanel)c.InboxList.Children[0];
        Click((Button)line.Children[1]);
        Check(c.Page==Sheet.Notice && c.NoticeHeading.Text.Contains("失败") && center.Book.Unread==1,
            "inbox failure opens read detail");
        c.Dismiss();
        var stop=Signal(Interrupted);
        center.Ingest([stop]);
        Click(tip.OpenAlert);
        Check(c.Page==Sheet.Notice && c.NoticeHeading.Text.Contains("中断") && center.Book.Inbox.Single().Signal==a,
            "bubble click opens exactly its own detail");
        c.Dismiss();
        center.Ingest([Signal(Completed)]);
        var pending=Signal(Waiting);
        center.Ingest([pending]);
        Check(garden.ReminderVisible && tip.Caption.Text.Contains("确认") && center.Book.Unread==3,
            "priority replacement leaves earlier alert unread");
        Click(tip.CloseAlert);
        Check(center.Book.Unread==3 && !garden.ReminderVisible,"close does not resolve input");
        center.Ingest([Signal(Failed)]);
        Click(tip.CloseAlert);
        Check(center.Book.Unread==3 && center.Book.Inbox.First().Signal==pending,
            "explicit close clears only this failure");
        center.Ingest([Signal(Failed)]);
        garden.Change(garden.Prefs with { Hidden=true });
        Check(center.Book.Unread==4 && !garden.ReminderVisible,"hiding companion does not read");
        garden.Change(garden.Prefs with { Hidden=false, English=true });
        Limit(0,64,400);
        Home();
        Capture(c,"mixed-en");
        Check(c.LimitBrief.Text.Contains("limit reached") && c.TaskBrief.Text.Contains("input"),"English dual surface");
        Click(c.More); Click(c.ReminderLink); Click(c.Sources);
        Capture(c,"sources-en");
        c.QuotaEnabled.IsChecked=false;
        Check(!center.Book.Quota && center.Book.Limits==null && center.Book.Unread==4 && center.Book.Script,
            "off clears only quota");
        c.Dismiss();
        await CheckQuotaPoll(Path.Combine(data,"synthetic"));
        garden.Quit();
    }

    private static async Task CheckQuotaPoll(string data)
    {
        using var sink = new StringWriter();
        using var source = new StringReader("""
            {"method":"unrelated","params":{}}
            {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":98,"windowDurationMins":300}}}}
            """);
        var reply = await CodexReader.RequestQuota(sink,source,CancellationToken.None);
        Check(sink.ToString().Trim()==QuotaWindow.Request && reply.Single() == new QuotaWindow(300,2,null),
            "quota transport emits one request and decodes only the synthetic response");
        int calls=0;
        var started = new TaskCompletionSource<CancellationToken>(TaskCreationOptions.RunContinuationsAsynchronously);
        var finish = new TaskCompletionSource<QuotaWindow[]>(TaskCreationOptions.RunContinuationsAsynchronously);
        Task<QuotaWindow[]> Fixture(CancellationToken token)
        {
            if (Interlocked.Increment(ref calls)==1) throw new InvalidDataException();
            started.TrySetResult(token);
            return finish.Task;
        }
        using var center = new ReminderCenter(data,true,Fixture);
        center.CheckConnections();
        Check(calls==0,"no quota request before consent");
        var blocker=Directory.CreateDirectory(Path.Combine(data,"reminders.json.tmp"));
        Check(!center.Change(center.Book.WithQuota(true)) && !center.Book.Quota && calls==0,
            "write failure cannot start polling");
        blocker.Delete();
        center.Change(center.Book.WithQuota(true));
        for (int i=0;i<100 && !center.QuotaChecked;i++) await Task.Delay(25);
        Check(calls==1 && center.QuotaUnavailable && center.Book.Unread==0,"unavailable source invents nothing");
        center.CheckConnections();
        center.CheckConnections();
        var pending=await started.Task.WaitAsync(TimeSpan.FromSeconds(3));
        Check(calls==2 && center.Checking && !center.CanCheck,"manual retry coalesces and never starts other sources");
        center.Change(center.Book.WithQuota(false));
        finish.SetResult([new(300,0,null)]);
        await Task.Delay(100);
        Check(pending.IsCancellationRequested && center.Book.Unread==0 && center.Book.Limits==null &&
            !center.QuotaUnavailable && !center.Book.Quota && !center.Checking && !center.CanCheck,
            "opt-out cancels poll and rejects a late reply");
    }
}
