using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static async void CheckTopics(Garden g,string data)
    {
        var c=g.Card;
        void Click(Button b)=>b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Open(Sheet sheet)=>c.Open(sheet,null,false);
        string file=Path.Combine(data,"topics.json");
        string? sent=null;
        int calls=0;
        c.Ask=(text,prior,token)=>
        {
            calls++;
            sent=text;
            return Task.FromResult(new ChatReply(ChatError.Quota));
        };
        Open(Sheet.Home);
        c.TaskName.Text="Private task";
        Click(c.SaveTask);
        var task=g.Todos.List.Items.Single();
        Click(c.TodoLink);
        Click(ActionButton(c.TodoRows,"Use"+task.Id.ToString("N")));
        Check(c.LinkProject.IsVisible && c.CurrentTodo==task.Id,"to-do offers an explicit project link");
        Click(c.LinkProject);
        Check(!File.Exists(file) && c.TopicList.Children.Count==0 && !c.LocalInvite.IsEnabled,"view grants no permissions or default topics");
        c.TopicName.Text="Orchard";
        Click(c.AddProject);
        var project=g.Personal.Items.Single();
        Check(c.AssignTodo.IsVisible && project.Project && project.Todos==null && !g.Personal.Invites,"creation does not link or opt in");
        Click(c.AssignTodo);
        c.MemoryText.Text="检查离线模式";
        Click(c.SaveMemory);
        Check(Topics.Load(file).Linked(task.Id)?.Reminder=="检查离线模式" && !File.ReadAllText(file).Contains("Private task"),
            "save only selected project, check and ID");
        Check(!c.MemoryEditor.IsExpanded,"show existing check before offering a replacement");
        Capture(c,"project-zh");
        Click(c.Back); Click(c.Back);
        Check(c.Page==Sheet.Home && c.LinkProject.Content.ToString()!.Contains("提醒"),"linked project check offered at Home");
        c.TaskName.Clear();
        Click(c.TodoLink);
        Click(ActionButton(c.TodoRows,"Use"+task.Id.ToString("N")));
        Click(c.LinkProject);
        Check(c.Page==Sheet.Topic && c.RecallText.Text=="检查离线模式" && calls==0,"next use opens the same reminder locally");
        Click(c.AskTopic);
        Check(c.ReviewText.IsVisible && !c.ReviewText.Text.Contains("检查离线模式") && !c.ReviewText.Text.Contains("Orchard") &&
            !c.ReviewText.Text.Contains("Private task"),"generic exercise omits even the project alias and check");
        Click(c.ReviseChat); Click(c.Back); Click(c.AskReminder);
        Check(c.SwitchQuestion.IsVisible && calls==0,"separate switch confirmation before attaching a check");
        Click(c.ReplaceQuestion);
        Check(c.ReviewText.Text.Contains("检查离线模式") && !c.ReviewText.Text.Contains("Orchard") &&
            !c.ReviewText.Text.Contains("Private task") && calls==0,"selected check alone in review");
        Click(c.ReviseChat); Click(c.Back); Click(c.ForgetReminder);
        Check(!c.Recall.IsVisible && Topics.Load(file).Find(project.Id)?.Reminder=="" && c.DraftText.Text=="" &&
            !File.Exists(file+".bak"),"forget check also discards related preview and leaves no backup");
        Click(c.AssignTodo);
        Check(g.Personal.Linked(task.Id)==null,"unlink leaves original to-do alone");
        Open(Sheet.Wait); Click(c.BeginWait);
        c.WaitNote.Text="只在这次等待";
        Click(c.TopicLink); Click(ActionButton(c.TopicList,"Topic"+project.Id.ToString("N")));
        Check(c.MemoryText.Text=="" && c.UseNote.IsVisible,"wait note never auto-imported");
        Click(c.UseNote);
        Check(c.MemoryText.Text==c.WaitNote.Text && Topics.Load(file).Find(project.Id)?.Reminder=="","fill is not consent to save");
        Click(c.SaveMemory);
        Check(!c.UseCheck.IsVisible,"existing note cannot be overwritten");
        Click(c.Back); Click(c.Back);
        c.WaitNote.Clear();
        Click(c.TopicLink); Click(ActionButton(c.TopicList,"Topic"+project.Id.ToString("N")));
        Click(c.UseCheck);
        Check(c.Page==Sheet.Wait && c.WaitNote.Text=="只在这次等待" && calls==0,"explicit reuse in empty note without chat");
        Click(c.Back); Click(c.ForgetReminder);
        Check(c.WaitNote.Text=="只在这次等待" && c.RecallText.Text=="","forgetting preserves separately copied note");
        Click(c.AllTopics);
        c.TopicName.Text="英语";
        Click(c.AddInterest);
        var hobby=g.Personal.Items.Single(t=>!t.Project);
        var before=c.Exercise.Text;
        Click(c.NextExercise); Click(c.MoreTopic);
        Check(c.Exercise.Text!=before && g.Personal.Find(hobby.Id)!.Preference==Preference.More,"rotate local exercises and prefer a topic");
        Click(c.PauseTopic);
        Check(g.Personal.Find(hobby.Id)!.Preference==Preference.Paused && !g.Personal.Invites,"pause does not grant invitations");
        Click(c.PauseTopic);
        Check(g.Personal.Find(hobby.Id)!.Preference==Preference.Normal,"restore without implicit priority");
        Capture(c,"personal-zh");
        Click(c.AskTopic);
        Check(c.ReviewText.Text.Contains("英语") && !c.ReviewText.Text.Contains("Orchard") && calls==0,"one interest only, no automatic question");
        c.ReviewText.Text="edited privately";
        Click(c.CollapseChat);
        Open(Sheet.Care);
        Check(!c.CareAsk.IsVisible,"no question while PC care off");
        c.CareEnabled.IsChecked=true;
        Check(!c.CareAsk.IsVisible,"no fabricated symptom on empty sample");
        for (int i=0;i<7;i++) g.Care.Observe(new(new CpuTimes(0,(ulong)i*100,0),97.3,7.4),i*15000,true);
        Check(c.CareAsk.IsVisible,"sustained pressure enables question");
        Click(c.CareAsk); Click(c.KeepQuestion);
        Check(c.ReviewText.Text=="edited privately" && calls==0,"declining replacement keeps edited review");
        Open(Sheet.Care); Click(c.CareAsk); Click(c.ReplaceQuestion);
        string summary=c.ReviewText.Text;
        Check(c.ReviewText.IsVisible && summary.Contains("物理内存") && summary.Contains("处理器") && summary.Contains("系统盘") &&
            !new[] { "97","7.4","100","Private task","Orchard","英语","edited privately","检查离线模式","只在这次等待" }.Any(summary.Contains) && calls==0,
            "care preview contains only the symptom, no raw counters or earlier context");
        Capture(c,"care-question-zh");
        c.ReviewText.Text+=" 后续问题";
        Click(c.SendChat);
        await WaitFor(()=>c.ChatStatus.Text.Contains("额度"));
        Check(calls==1 && sent==summary+" 后续问题" && c.ReviewText.Text==sent,"only the edited preview goes to the quota-denying fixture");
        Click(c.CollapseChat);
        Open(Sheet.Home); Click(c.ContinueChat);
        Check(c.ReviewText.Text==sent && calls==1,"reopening failure never resends");
        Open(Sheet.Care); Click(c.ClearCare);
        Check(c.DraftText.Text=="" && c.ReviewText.Text=="" && g.Care.Running,"clear care history removes related chat only");
        Click(c.CareAsk);
        Open(Sheet.Care);
        c.CareEnabled.IsChecked=false;
        Click(c.StopCare);
        Check(!g.Care.Running && !c.CareAsk.IsVisible && c.DraftText.Text=="" && c.ReviewText.Text=="","switching off PC care revokes the preview");
        g.Change(g.Prefs with { English=true });
        Open(Sheet.Topics);
        Capture(c,"topics-en");
        Click(ActionButton(c.TopicList,"Topic"+hobby.Id.ToString("N")));
        Click(c.ForgetTopic);
        Check(g.Personal.Items.Length==2,"deletion requires confirmation");
        Click(c.ForgetTopic);
        Check(g.Personal.Items.Single().Id==project.Id && c.TopicList.Children.Count==1 && Topics.Load(file).Find(hobby.Id)==null,
            "delete one topic without changing others");
        Check(!g.News.Following && !g.Reminders.Book.Codex && !g.Reminders.Book.Script && !g.Reminders.Book.Quota &&
            !File.ReadAllText(file).Contains("edited privately") && calls==1,"no unrelated permissions or chat storage");
        g.Quit();
    }

    private static async void CheckInvitations(Garden g,string data)
    {
        var c=g.Card;
        void Click(Button b)=>b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        var feed=new TestFeeds();
        c.Feed=new Frontier(feed);
        int calls=0;
        c.Ask=(_,_,_)=>{ calls++; throw new InvalidOperationException(); };
        allowTips=true;
        long age=299999;
        uint idle=30000;
        string batch="local";
        Task Invite()=>g.CheckNews(()=>[new(NewsOptions.Digest(batch),age)],()=>idle);
        c.Open(Sheet.Topics,null,false);
        c.TopicName.Text="Private topic";
        Click(c.AddInterest);
        Click(c.Back);
        Click(c.LocalInvite);
        Check(g.Personal.CanInvite && !g.News.Following && feed.Reads==0,"private invitations never authorize network");
        c.Dismiss();
        await Invite();
        age=300000; idle=150001; await Invite();
        idle=30000; g.SetMeeting(30); await Invite(); g.SetMeeting(0);
        g.QuietToday(); await Invite();
        Check(g.NewsTip==null && calls==0 && feed.Reads==0,"wait, idle, meeting and quiet today suppress local invitation");
        c.Open(Sheet.Topics,null,false); Click(c.LocalQuiet); c.Dismiss();
        await Invite();
        var tip=g.NewsTip!;
        Check(tip is { IsVisible:true, IsActive:false } && !tip.Caption.Text.Contains("Private topic") &&
            calls==0 && feed.Reads==0 && g.News.Batch?.Length==1,"generic passive bubble, no model or network");
        Click(tip.ExploreTip);
        Check(c.Page==Sheet.Topic && c.TopicHeading.Text.Contains("Private topic") && !c.ReviewText.IsVisible && calls==0,
            "invitation opens the local exercise only");
        c.Dismiss();
        batch="other";
        await Invite();
        Check(!tip.IsVisible && g.NewsTip==tip,"new wait shares half-hour cooldown");
        g.StoreNews(g.News with { Following=true,Last=0 });
        await Invite();
        Check(g.News.Seen?.Length==1 && g.NewsTip!.IsVisible && feed.Reads==3 && calls==0,"separate opt-in gives unread news priority");
        g.NewsTip!.Dismiss();
        g.StoreNews(g.News with { Following=false,Seen=null,Last=0 });
        await Invite();
        Check(g.NewsTip?.IsVisible!=true,"switching off news does not replay local invitation in the same batch");
        batch="third";
        g.NewsUnavailable();
        await Invite();
        Check(g.NewsTip?.IsVisible==true && feed.Reads==3 && calls==0,"public feed backoff does not suppress local exercises");
        g.StoreTopics(g.Personal with { Invites=false });
        Check(g.NewsTip?.IsVisible!=true && !g.Personal.Invites,"revocation retracts the bubble immediately");
        string file=Path.Combine(data,"topics.json");
        File.Move(file,file+".fixture");
        Directory.CreateDirectory(file);
        Check(!g.StoreTopics(g.Personal with { Invites=true }) && !g.Personal.Invites && g.TopicsFailed,"write failure does not grant invitations");
        Directory.Delete(file);
        Check(g.StoreTopics(g.Personal) && !g.TopicsFailed && !Topics.Load(file).Invites,"retry persists safe choice");
        File.WriteAllText(file,"{broken");
        g.LoadTopics();
        Check(g.TopicsUnreadable && !g.Personal.CanInvite && !g.StoreTopics(Topics.Empty) && File.ReadAllText(file)=="{broken",
            "damaged settings neither authorize nor get overwritten");
        g.Quit();
    }

    private static void CheckMeeting(Garden g,string data)
    {
        var c=g.Card;
        void Click(Button b)=>b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        long now=100;
        g.MeetingClock=()=>now;
        allowTips=true;
        g.Peek();
        Check(g.BubbleVisible && !g.Meeting,"default off");
        c.Open(Sheet.Home,null,false); Click(c.More); Click(c.MeetingLink);
        Click(c.Meet60);
        Check(g.Meeting && g.Muted && !g.AlertsPaused && !g.BubbleVisible && g.MeetingMinutes==60,"meeting closes existing bubble");
        Capture(c,"meeting-zh");
        Click(c.Back); Click(c.Back);
        Check(c.MeetingStatus.IsVisible && g.TrayCaption(g.Engine.View()).Contains("会议"),"visible return path and tray cue");
        Click(c.MeetingStatus); Click(c.Meet120);
        Check(g.MeetingMinutes==120,"replace duration");
        g.ToggleQuiet();
        Click(c.EndMeeting);
        Check(!g.Meeting && g.AlertsPaused && g.Muted,"ending a meeting preserves alert mute");
        Click(c.Meet30); g.ToggleQuiet();
        Check(g.Meeting && !g.AlertsPaused && g.Muted,"resuming alerts cannot end a meeting");
        g.Change(g.Prefs with { English=true });
        Capture(c,"meeting-en");
        c.Dismiss();
        var center=g.Reminders;
        center.Change(center.Book.Enable(TaskSource.Script,true) with { ComputerCare=true });
        long time=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()+100;
        TurnSignal Make(TurnPhase phase)=>new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,time,time);
        center.Ingest([Make(TurnPhase.Waiting),Make(TurnPhase.Interrupted)]);
        for (int i=0;i<5;i++) g.Care.Observe(new(null,96,40),i*15000,true);
        Check(!g.ReminderVisible && center.Book.Unread==2 && g.CareTip?.IsVisible!=true && g.Care.State.Busy,"alerts remain unread and pressure is still sampled");
        Check(g.Engine.Start(1),"focus still starts");
        demo.Seconds+=61;
        g.Refresh();
        g.Peek();
        Check(!g.BubbleVisible && g.Engine.Data.History.Single().Recorded==60,"timer settles and cup and completion stay quiet");
        now+=1799999;
        Check(g.MeetingMinutes==1 && g.Muted,"last millisecond protected");
        now++;
        g.Refresh();
        Check(!g.Muted && !g.Meeting && center.Book.Unread==2 && !g.ReminderVisible,"automatic expiry leaves inbox intact without replay");
        center.Ingest([Make(TurnPhase.Failed)]);
        Check(g.ReminderVisible && center.Book.Unread==3,"new alerts work after expiry");
        g.Quit();
    }
}
