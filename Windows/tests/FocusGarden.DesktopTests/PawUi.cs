using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static void CheckPaws(Garden g,string data)
    {
        var c=g.Card;
        var disk=new DiskLibrary(data);
        void Click(Button b)
        {
            c.UpdateLayout();
            if (!b.IsVisible || !b.IsEnabled) throw new InvalidOperationException("Unavailable "+b.Name);
            b.Focus();
            b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            c.UpdateLayout();
        }
        void Home()=>c.Open(Sheet.Home,null,false);
        void Advance(int seconds) { demo.Seconds+=seconds; g.Refresh(); }
        Button Date(string id)=>ActionButton(c.PawGrid,"Paw"+id);
        Button? Result(DependencyObject root,Guid id)
        {
            if (root is Button b && AutomationProperties.GetAutomationId(b)=="Result"+id.ToString("N")) return b;
            for (int i=0;i<VisualTreeHelper.GetChildrenCount(root);i++)
                if (Result(VisualTreeHelper.GetChild(root,i),id) is {} match) return match;
            return null;
        }
        Home(); Click(c.TodayLink); Click(c.PawTab);
        Check(!c.EarlierRecord.IsEnabled && !c.LaterRecord.IsEnabled && c.StudioFocus.IsVisible &&
            !File.Exists(Path.Combine(data,"focus.json")),"empty paw calendar reads only");
        Click(c.StudioFocus);
        void BeginDay(int day)
        {
            var local=new DateTime(2026,1,day,9,0,0,DateTimeKind.Local);
            Advance((int)(new DateTimeOffset(local)-demo.Read().Wall).TotalSeconds);
        }
        void Save(int seconds,string task)
        {
            if (!g.Engine.Start(task:task,kind:TimerKind.CountUp)) throw new IOException("start");
            Advance(seconds);
            g.Engine.EndEarly();
            g.Refresh();
        }
        BeginDay(26); Save(1198,"核对插图"); Save(423,"整理配色");
        var original=disk.Load().History.Last();
        BeginDay(27); Save(299,"小结");
        BeginDay(28); Save(300,"草稿");
        BeginDay(29); Save(3000,"访谈");
        BeginDay(30); Save(4500,"整理笔记");
        BeginDay(31); Save(6000,"选片");
        Advance(86400-6000); Save(7500,"修订");
        Check(g.CupText(g.Engine.View()).Contains("125 分钟 · 5 枚整印"),"idle cup includes today's saved time and print count");
        Click(c.More); Click(c.Records); Click(c.PawTab);
        Check(c.PawGrid.FirstColumn==6 && c.PawGrid.Children.Count==28 && c.PrintStatus.Text.Contains("5 枚") &&
            g.TodayMinutes==125 && !c.NextPeriod.IsEnabled,"February begins Sunday, today goes beyond four prints");
        Click(c.PrevPeriod); Click(Date("20260126"));
        Check(c.PawGrid.FirstColumn==3 && c.PawGrid.Children.Count==31 && c.PeriodTotal.Text=="27:01" &&
            c.PrintStatus.Text.Contains("23 分钟") && c.Entries.Items.Count==2,"calendar merges exact seconds before display");
        Check(AutomationProperties.GetName(Date("20260127")).Contains("04:59") &&
            AutomationProperties.GetName(Date("20260128")).Contains("浅印"),"accessible short day dot and faint print");
        Capture(c,"month-zh");
        Click(c.WeekView);
        Check(c.PawGrid.Children.Count==7 && c.PawGrid.FirstColumn==0 && c.PawTotals.Text.Contains("15 枚") &&
            c.PawRange.Text.Contains("01.26") && c.PawRange.Text.Contains("02.01"),"weekly chart sums whole prints across months");
        Click(Date("20260201"));
        Check(c.PeriodTotal.Text=="2:05:00" && !c.LaterRecord.IsEnabled,"Sunday selection opens exact detail");
        Capture(c,"week-zh");
        Click(c.PrevPeriod); Check(c.Entries.Items.Count==0 && c.LaterRecord.IsEnabled,"previous empty week");
        Click(c.LaterRecord);
        Check(!c.EarlierRecord.IsEnabled && c.Entries.Items.Count==2 && c.PeriodTotal.Text=="27:01","nearest saved day");
        g.Change(g.Prefs with { English=true,ReducedMotion=true });
        Capture(c,"week-en");
        Click(c.OpenPawDay);
        Check(!c.PawPanel.IsVisible && c.PeriodTotal.Text=="27:01","open filtered studio without losing selected date");
        Click(Result(c.Entries,original.Id)!);
        Check(c.OutcomeSummary.Text.EndsWith("07:03"),"selected row opens the original ID");
        c.OutcomeText.Text="colour checked"; Click(c.SaveResult); Click(c.Back); Click(c.PawTab);
        Click(c.MonthView); Click(c.NextPeriod); Click(c.EarlierRecord); Click(c.PawToday);
        Check(c.Entries.Items.Count==1 && c.PeriodTotal.Text=="2:05:00" &&
            disk.Load().History.Count(s=>s.Result=="colour checked" && s.Id==original.Id)==1 &&
            g.Calendar.Day(new DateOnly(2026,1,26)).Seconds==1621,"feedback updates the original without changing totals");
        Capture(c,"month-en");
        Home(); Click(c.Options);
        c.Minutes.Text="1441"; Click(c.SavePersonal);
        Check(c.MinuteError.IsVisible && g.SelectedMinutes==25,"invalid default rejected");
        c.Minutes.Text="37";
        var block=Directory.CreateDirectory(Path.Combine(data,"desktop.json.tmp"));
        Click(c.SavePersonal);
        Check(c.MinuteError.IsVisible && g.SelectedMinutes==25,"failed preference write does not change effective length");
        block.Delete(); Click(c.SavePersonal);
        Check(g.SelectedMinutes==37 && AtomicFile.Load(Path.Combine(data,"desktop.json"),new Preferences()) is
            { ReducedMotion:true, English:true, FocusMinutes:37 },"personal default saved without replacing unrelated choices");
        var list=TodoList.Empty.Add("Same").Add("Same");
        Check(g.Todos.Change(list),"same-name to-dos");
        var a=list.Items[0]; var b=list.Items[1];
        void Use(Todo item) { Click(c.TodoLink); Click(ActionButton(c.TodoRows,"Use"+item.Id.ToString("N"))); }
        Use(a); Click(c.LinkProject); c.TopicName.Text="Orchard"; Click(c.AddProject); Click(c.AssignTodo);
        Click(c.Back); Click(c.Back); Click(c.Options); c.Minutes.Text="42";
        Check(c.SaveProject.IsVisible && c.DefaultDetails.Text.Contains("Orchard"),"project scope displayed only on explicit link");
        Capture(c,"defaults-en");
        string topics=Path.Combine(data,"topics.json");
        using (var locked=File.Open(topics,FileMode.Open,FileAccess.Read,FileShare.Read))
        {
            Click(c.SaveProject);
            Check(c.MinuteError.IsVisible && g.SelectedMinutes==37,"failed project write preserves old scope");
        }
        Click(c.SaveProject);
        Check(g.SelectedMinutes==42 && Topics.Load(topics).FocusProject(a.Id)?.FocusMinutes==42 &&
            !g.Personal.Invites && g.Prefs.PersonalMinutes==37,"explicit project override persisted without consent changes");
        Use(b); Click(c.Options);
        Check(g.SelectedMinutes==37 && !c.SaveProject.IsVisible,"same title never selects a project");
        Click(c.Back); Use(a); Click(c.Options); c.Minutes.Text="19"; Click(c.ApplyMinutes);
        Check(g.SelectedMinutes==19 && g.Prefs.PersonalMinutes==37 && g.Personal.FocusProject(a.Id)?.FocusMinutes==42,
            "one-time custom choice preserves both defaults");
        Click(c.BreakMode); Click(c.Options);
        Check(!c.FocusDefaults.IsVisible && g.BreakMinutes==5,"break has no persistent focus controls");
        Click(c.Back); Click(c.CountdownMode); Click(c.Start);
        var active=disk.Load().Active!;
        Check(active is { Seconds:1140, Task:"" } && active.TodoId==a.Id && g.OnceMinutes==null &&
            !g.SavePersonalMinutes(6) && !g.SaveProjectMinutes(a.Id,g.Personal.Items.Single().Id,6),
            "timer fixes duration and consumes one-time choice only on successful countdown");
        Click(c.AddTitle);
        Check(c.SessionTitle.Text=="" && !c.SaveTitle.IsEnabled,"no title copied from private to-do");
        c.SessionTitle.Text="discard me"; Click(c.CancelTitle); Click(c.AddTitle);
        Check(c.SessionTitle.Text=="","discard clears title input");
        Advance(62); Click(c.Pause); c.SessionTitle.Text="New heading";
        Capture(c,"title-en");
        block=Directory.CreateDirectory(Path.Combine(data,"focus.json.tmp"));
        Click(c.SaveTitle);
        Check(c.TitleError.IsVisible && disk.Load().Active!.Task=="" && c.SessionTitle.Text=="New heading" &&
            !g.Engine.View().SaveFailed,"title write error is recoverable and independent of timer");
        block.Delete(); Click(c.SaveTitle);
        Check(disk.Load().Active is { Task:"New heading",Paused:true } && c.CurrentTask.Text=="New heading" &&
            !c.AddTitle.IsVisible && !c.TitleEditor.IsVisible,"only the new title is saved for this active ID");
        Click(c.End); Click(c.ConfirmEnd);
        Check(disk.Load().History.Last() is { Task:"New heading",Recorded:62 } && new TodoStore(data).List.ById(a.Id)?.Title=="Same" &&
            disk.Load().History[1].Task=="整理配色" && g.SelectedMinutes==37,"prior history, to-do and personal default unchanged");
        Use(a); Click(c.Options); Click(c.InheritPersonal);
        Check(g.SelectedMinutes==37 && Topics.Load(topics).FocusProject(a.Id)?.FocusMinutes==null,"restore personal inheritance");
        Click(c.Options); Click((Button)c.Presets.Children[1]); Click(c.Options); Click(c.UseDefault);
        Check(g.OnceMinutes==null && g.SelectedMinutes==37 && disk.Load().Active==null,
            "cancel a one-time override without starting");
        Click(c.Options); c.Minutes.Text="1"; Click(c.ApplyMinutes); Click(c.Start); Click(c.AddTitle);
        c.SessionTitle.Text="not sent"; Advance(61);
        Check(c.SessionTitle.Text=="" && disk.Load().History.Last().Task=="","unsaved title expires with the timer");
        Use(a); c.KeepTitle.IsChecked=true; Click(c.Start);
        Check(!c.AddTitle.IsVisible && disk.Load().Active is { Task:"Same",Seconds:2220 },"explicit include respected and no draft leak");
        Click(c.End); Click(c.ConfirmEnd);
        Check(!File.Exists(Path.Combine(data,"reminders.json")) && !File.Exists(Path.Combine(data,"frontier.json")),
            "no automatic service or reminder opt-in");
        g.Quit();
    }
}
