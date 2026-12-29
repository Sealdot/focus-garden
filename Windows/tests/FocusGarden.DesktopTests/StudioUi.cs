using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static void CheckStudio(Garden g,string data)
    {
        var c=g.Card;
        var disk=new DiskLibrary(data);
        void Click(Button b)
        {
            c.UpdateLayout();
            if (!b.IsVisible || !b.IsEnabled) throw new InvalidOperationException("Unavailable action "+b.Name);
            b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            c.UpdateLayout();
        }
        void Advance(int seconds) { demo.Seconds+=seconds; g.Refresh(); }
        void Home()=>c.Open(Sheet.Home,null,false);
        Home();
        Click(c.More); Click(c.Records);
        Check(c.TitleText.Text=="记录与工作室" && c.Entries.Items.Count==0 && c.StudioFocus.IsVisible &&
            !File.Exists(Path.Combine(data,"focus.json")),"empty studio makes no record");
        Capture(c,"empty-zh");
        Click(c.StudioFocus);
        Check(c.Page==Sheet.Home && !c.Pause.IsVisible,"return to focus never starts it");
        c.TaskName.Text="私人待办";
        Click(c.SaveTask);
        var item=g.Todos.List.Items.Single();
        Click(c.TodoLink); Click(ActionButton(c.TodoRows,"Use"+item.Id.ToString("N")));
        Click(c.Options); Click((Button)c.Presets.Children[2]);
        Click(c.BreakMode);
        Check(!c.TaskInput.IsVisible && c.Start.Content.ToString()!.Contains("5 分钟") &&
            c.ModeHelp.Text.Contains("不计入") && g.Engine.Data.Active==null,"switch explains break before starting");
        Click(c.Options); Click((Button)c.Presets.Children[0]);
        Check(g.SelectedMinutes==10 && g.BreakMinutes==1,"independent durations");
        Click(c.Start);
        Check(disk.Load().Active is { Kind:TimerKind.Break, Task:"", Note:"", TodoId:null } && !c.Note.IsVisible,
            "rest takes no draft or to-do into focus.json");
        Advance(22); Click(c.Pause); Advance(70);
        Check(c.Time.Text=="00:38" && g.CupText(g.Engine.View()).Contains("休息"),"break pause and cup label");
        Capture(c,"break-zh");
        Click(c.Pause); Advance(38);
        Check(g.Engine.Data.Active==null && disk.Load().History.Length==0 && c.TaskName.Text==item.Title &&
            c.LinkedTodo.IsVisible && c.Start.Content.ToString()!.Contains("10 分钟"),"break finishes without adding time, restores draft and focus length");
        Click(c.BreakMode); Click(c.Start); Click(c.End);
        Check(c.Question.Text.Contains("休息"),"explicit break confirmation");
        Click(c.CancelEnd); Click(c.End); Click(c.ConfirmEnd);
        Check(disk.Load().History.Length==0 && g.TodayMinutes==0,"ending break early does not create a record");
        Click(c.CountUpMode);
        Check(c.ModeHelp.Text.Contains("24") && !c.Options.IsVisible,"count-up explains cap");
        Click(c.Start);
        Check(c.Time.Text=="00:00" && !c.Progress.IsVisible && c.End.Content.ToString()=="保存记录","count-up begins at zero");
        c.Note.Text="手记保留";
        Advance(126); Click(c.Pause); Advance(50);
        Check(c.Time.Text=="02:06" && g.TodayMinutes==0 && g.CupText(g.Engine.View()).Contains("02:06"),
            "paused count-up displays elapsed, footer counts saved only");
        Click(c.Pause); Advance(12);
        Capture(c,"count-up-zh");
        var block=Directory.CreateDirectory(Path.Combine(data,"focus.json.tmp"));
        Click(c.End); Advance(75);
        Check(c.Retry.IsVisible && c.Time.Text=="02:18" && !c.End.IsVisible && disk.Load().History.Length==0,
            "failed count-up save holds exact cut-off without reissuing");
        block.Delete(); Click(c.Retry);
        var saved=disk.Load().History.Single();
        Check(saved is { Recorded:138, Kind:TimerKind.CountUp, Task:"", Note:"手记保留" } &&
            saved.TodoId==item.Id && g.TodayMinutes==2 && !g.Todos.List.Items.Single().Done,
            "save once with private ID, note and exact time");
        Click(c.TodayLink);
        Check(c.Entries.Items.Count==1 && c.PeriodTotal.Text=="02:18" && !c.DayNext.IsEnabled,"footer opens today and exact total");
        Capture(c,"day-zh");
        Click(c.DayEarlier);
        Check(c.Entries.Items.Count==0 && c.StudioFocus.IsVisible && c.PeriodTotal.Text=="00:00","empty day");
        Click(c.DayToday); Click(c.Back); Click(c.HomeResult);
        Check(!c.ChooseLink.IsExpanded && !c.ToggleOutcomeTodo.IsVisible && c.LinkChoices.Children.Count==0,"linked title requires deliberate reveal");
        c.OutcomeText.Text="初稿已校对";
        Click(c.RoundProgress); Click(c.RoundProgress);
        Check(disk.Load().History.Single().Feedback==FocusFeedback.None,"optional feedback never auto-saves");
        Click(c.RoundDone);
        c.ChooseLink.IsExpanded=true;
        Click(c.ToggleOutcomeTodo);
        Check(g.Todos.List.ById(item.Id)!.Done && disk.Load().History.Single() is { Result:null, Feedback:FocusFeedback.None } && c.SaveResult.IsEnabled,
            "completing to-do never saves outcome draft");
        Click(c.ToggleOutcomeTodo);
        block=Directory.CreateDirectory(Path.Combine(data,"focus.json.tmp"));
        Click(c.SaveResult);
        Check(c.ResultStatus.Text.Contains("未保存") && !g.Engine.View().SaveFailed && disk.Load().History.Single().Result==null,
            "outcome write failure leaves timer and record intact");
        block.Delete();
        Click(c.Back); c.Dismiss(); Home(); Click(c.HomeResult);
        Check(c.OutcomeText.Text=="初稿已校对" && c.SaveResult.IsEnabled,"return to unsaved draft after hiding");
        Click(c.SaveResult);
        var result=disk.Load().History.Single();
        Check(result is { Result:"初稿已校对", Feedback:FocusFeedback.Done, Task:"", Recorded:138, Note:"手记保留" } &&
            result.Id==saved.Id && !g.Todos.List.Items.Single().Done,"outcome writes separately from note and completion");
        c.OutcomeText.Text="another edit"; Click(c.ResetResult);
        Check(!c.SaveResult.IsEnabled && c.OutcomeText.Text==result.Result,"discard restores saved outcome");
        Capture(c,"outcome-zh");
        Click(c.Back); Click(c.CountUpMode); Click(c.Start); Advance(15); Click(c.End);
        Click(c.HomeResult);
        c.OutcomeText.Text="第二轮";
        Click(c.RoundProgress);
        c.ChooseLink.IsExpanded=true;
        Click(ActionButton(c.LinkChoices,"Link"+item.Id.ToString("N")));
        Check(disk.Load().History.Length==2 && disk.Load().History.Last() is { Result:null, Task:"" } &&
            item.Seconds(disk.Load().History)==153 && c.OutcomeText.Text=="第二轮","post-link only by ID and preserve unsaved outcome");
        Click(c.SaveResult);
        Check(disk.Load().History.Last().Feedback==FocusFeedback.Progress,"feedback independent from to-do link");
        Check(item.Seconds(disk.Load().History)==153 && !new TodoStore(data).List.Items.Single().Done,
            "outcome save never duplicates linked time");
        Click(c.Back);
        g.Change(g.Prefs with { English=true });
        Click(c.HomeResult); Click(c.RoundInterrupted);
        Capture(c,"feedback-en");
        Click(c.SaveResult);
        Check(disk.Load().History.Last() is { Feedback:FocusFeedback.Interrupted, Result:"第二轮" } &&
            !new TodoStore(data).List.ById(item.Id)!.Done,"changing only feedback preserves progress and to-do");
        Click(c.Back);
        Click(c.More); Click(c.Records);
        Check(c.Entries.Items.Count==2 && c.PeriodTotal.Text=="02:33","all-saved total across linked sessions");
        Capture(c,"recent-en");
        Click(c.Back); Click(c.Back);
        for (int i=0;i<5;i++) { g.Engine.Start(1); Advance(60); }
        Click(c.More); Click(c.Records);
        Check(c.Entries.Items.Count==5 && c.MoreRecords.IsVisible && c.PeriodTotal.Text=="07:33","page size never limits totals");
        Click(c.MoreRecords);
        Check(c.Entries.Items.Count==7 && !c.MoreRecords.IsVisible,"sessions before the last five are accessible");
        Click(c.DailyTab);
        Check(c.Entries.Items.Count==5 && c.PeriodTotal.Text=="07:33","daily view paginates independently");
        Advance(86400);
        Check(c.DayToday.IsVisible && c.DayNext.IsEnabled && c.PeriodTotal.Text=="07:33","explicit day kept after local midnight");
        Click(c.DayNext);
        Check(c.Entries.Items.Count==0 && c.StudioFocus.IsVisible && !c.DayNext.IsEnabled,"next day is empty");
        Click(c.StudioFocus);
        Check(g.TodayMinutes==0 && g.Engine.Data.Active==null && g.Todos.List.Items.Length==1,"empty day returns home without duplicating reminders");
        var list=g.Todos.List;
        for (int i=0;i<12;i++) list=list.Add("项目 "+i);
        Check(g.Todos.Change(list),"create synthetic long list");
        Click(c.HomeResult);
        c.ChooseLink.IsExpanded=true;
        Check(c.LinkChoices.Children.Count==13,"initial choices bounded to twelve plus More");
        Click(ActionButton(c.LinkChoices,"MoreLinks"));
        Click(ActionButton(c.LinkChoices,"Link"+item.Id.ToString("N")));
        Check(disk.Load().History.Last().TodoId==item.Id && item.Seconds(disk.Load().History)==213,
            "an older to-do links once after expanding the list");
        c.ChooseLink.IsExpanded=false;
        Check(c.LinkChoices.Children.Count==0,"closing the picker removes private titles from the view");
        Click(c.Back);
        Check(!File.Exists(Path.Combine(data,"reminders.json")) && !File.Exists(Path.Combine(data,"frontier.json")),
            "studio never starts external sources");
        g.Quit();
    }
}
