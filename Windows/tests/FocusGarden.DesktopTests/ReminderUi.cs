using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static void CheckReminders(Garden garden,string data)
    {
        var c = garden.Card;
        var center = garden.Reminders;
        string file = Path.Combine(data,"reminders.json");
        void Click(Button button) => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Set(CheckBox button,bool value) => button.IsChecked=value;
        void Open()
        {
            c.Open(Sheet.Home,null,false);
            Click(c.More);
            Click(c.ReminderLink);
        }
        Open();
        Check(!center.Book.Codex && !center.Book.Script && !center.Book.Quota && !File.Exists(file),"all sources off until chosen");
        Capture(c,"alerts-off");
        Click(c.Sources);
        Capture(c,"sources-zh");
        // This driver uses automatic=false. No real profiles are consulted.
        Set(c.ScriptEnabled,true);
        Set(c.CodexEnabled,true);
        Click(c.Back);
        Check(c.Page == Sheet.Reminders && !c.EveryRound.IsChecked!.Value,"important only by default");
        c.Dismiss();
        long t = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
        var session = Guid.Parse("10000000-0000-0000-0000-0000000037a1");
        TurnSignal Event(TurnPhase phase,int n,TaskSource source = TaskSource.Codex) =>
            new(new(source,session,Guid.NewGuid()),phase,t,t+n);
        string before = garden.TrayCaption(garden.Engine.View());
        var picture = garden.Current;
        for (int i=0;i<12;i++)
        {
            center.Ingest([Event(Completed,i)]);
            Check(center.Book.Unread == 0 && garden.ReminderPopups == 0 && !garden.ReminderVisible &&
                !garden.BubbleVisible && !c.IsVisible && garden.Current == picture &&
                garden.TrayCaption(garden.Engine.View()) == before,$"quiet completion {i+1}");
        }
        Open();
        Check(!c.RecentRounds.IsExpanded && c.RoundList.Children.Count == 1,"12 turns, one collapsed session");
        c.RecentRounds.IsExpanded = true;
        Capture(c,"quiet-12");
        var active = Event(Running,15);
        center.Ingest([active]);
        Click((Button)c.OpenList.Children[0]);
        Check(c.Page == Sheet.Watch,"one-turn settings");
        c.CheckItem.Text = "检查导出图片的配色";
        Set(c.NotifyOnce,true);
        Capture(c,"one-turn");
        Click(c.SaveWatch);
        c.Dismiss();
        var success = active with { Phase=Completed, Changed=t+21 };
        center.Ingest([success,success]);
        center.Ingest([success,active]);
        Check(garden.ReminderPopups == 1 && center.Book.Unread == 1 && garden.ReminderVisible,
            "one turn, one non-activating bubble");
        var approval = Event(Waiting,30,TaskSource.Script);
        var failure = Event(Failed,32);
        var interruption = Event(Interrupted,34);
        center.Ingest([failure,approval,interruption,Event(Completed,33)]);
        Check(garden.ReminderPopups == 2 && center.Book.Unread == 4 && center.Book.Inbox.First().Signal == approval,
            "one priority alert for mixed batch");
        center.Ingest([Event(Completed,35)]);
        Check(garden.ReminderVisible && garden.ReminderPopups == 2,"routine success cannot dismiss a priority bubble");
        Open();
        Capture(c,"mixed-zh");
        Set(c.EveryRound,true);
        var ordinary = Event(Completed,40);
        center.Ingest([ordinary]);
        Check(center.Book.Unread == 5,"all mode adds ordinary unread");
        Set(c.EveryRound,false);
        Check(center.Book.Unread == 4 && center.Book.Rows.Any(r => r.Signal == ordinary && !r.Unread),
            "important mode moves ordinary unread to recent");
        Click(c.ReadAll);
        Check(!garden.ReminderVisible && center.Book.Unread == 2 && center.Book.Notices.All(n => n.Protected),
            "batch read keeps input and check");
        c.RecentRounds.IsExpanded=true;
        Click(c.ClearReadTurns);
        Check(c.ClearTurnsPrompt.IsVisible && center.Book.Recent.SelectMany(g=>g).Count()>1,"clearing read turns is a separate preview");
        Click(c.KeepTurns);
        Check(!c.ClearTurnsPrompt.IsVisible && center.Book.Recent.SelectMany(g=>g).Count()>1,"cancel does not clear history");
        Click(c.ClearReadTurns); Click(c.ConfirmClearTurns);
        Check(center.Book.Recent.SelectMany(g=>g).Single().Signal==success && center.Book.Unread==2 &&
            center.Book is { Codex:true, Script:true } && center.Book.Open.Any(r=>r.Signal==approval),
            "clean list preserves checks, badge, pending input and sources");
        c.RecentRounds.IsExpanded=false;
        for (int i=0;i<2;i++)
        {
            Click((Button)c.InboxList.Children[0]);
            Check(c.Page == Sheet.Notice && c.ReviewNotice.IsVisible && center.Book.Unread == 2-i,
                "opening a protected detail does not dismiss it");
            Check(c.LaterNotice.IsVisible && c.NoticeInfo.Text.Contains(i==0 ? "本机脚本" : "Codex") &&
                c.NoticeBody.Text.Contains(i==0 ? "待确认" : "完成"),"correct source and type on pending detail");
            if (i==0) Capture(c,"pending-later");
            Click(c.LaterNotice);
            Check(c.Page==Sheet.Reminders && center.Book.Unread==2-i && ReminderBook.Load(file).Unread==2-i &&
                c.More.Content.ToString()!.Contains((2-i).ToString()),"later keeps badge and stored pending items");
            Click((Button)c.InboxList.Children[0]);
            Click(c.ReviewNotice);
        }
        Check(center.Book.Unread == 0 && center.Book.Open.Any(r => r.Signal == approval),
            "explicit read leaves pending request in source");
        c.Dismiss();
        using (var reopened = new ReminderCenter(data,false))
        {
            int alerts = 0;
            reopened.Changed += item => { if (item != null) alerts++; };
            reopened.Ingest([success,failure,approval,interruption,ordinary]);
            Check(alerts == 0 && reopened.Book.Unread == 0 && !reopened.Book.Every,"no replay on reopening");
        }
        garden.Change(garden.Prefs with { English=true });
        Open();
        c.RecentRounds.IsExpanded = true;
        Capture(c,"alerts-en");
        Click(c.Sources);
        Capture(c,"sources-en");
        Set(c.CodexEnabled,false);
        Set(c.ScriptEnabled,false);
        c.Dismiss();
        center.Ingest([Event(Failed,50)]);
        Check(center.Book.Unread == 0,"disabled sources do not ingest");
        Check(garden.Engine.Start(1),"focus timer unaffected");
        demo.Seconds += 60;
        garden.Refresh();
        Check(garden.BubbleVisible && garden.Engine.Data.History.Single().Recorded == 60,
            "focus deadline bubble and persistence retained");
        var obstacle = Directory.CreateDirectory(file+".tmp");
        Check(!center.Change(center.Book.Mode(true)) && center.WriteFailed,"failure remains local to reminders");
        obstacle.Delete();
        Check(center.Change(center.Book) && !center.WriteFailed,"retry persisted alert choice");
        File.WriteAllText(file,"{");
        center.Load();
        Check(center.Unreadable && !center.Book.Script && !center.Book.Codex && File.ReadAllText(file) == "{",
            "corrupt reminder file fails closed and original is preserved");
        garden.Quit();
    }
}
