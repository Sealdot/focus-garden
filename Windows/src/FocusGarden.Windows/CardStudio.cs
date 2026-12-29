using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private sealed record Entry(Session Saved, string When, string Duration, string Title, string Info,
        string Note, Visibility HasNote, string Outcome, Visibility HasResult, string Action, Visibility CanLeave,
        string Edit, string EditId, bool Editable, string Day, Visibility CanJump);

    private DateOnly? day;
    private int recordLimit=5;
    private (Session[] History,TodoList Todos,bool Unreadable,bool English,DateOnly Today,TimeZoneInfo Zone,
        DateOnly? Day,int Limit,Guid? Draft)? studioView;
    private Guid? outcomeId;
    private Session? outcome;
    private TodoList? linkList;
    private int linkLimit;
    private bool resultError,linkError;
    private FocusFeedback feedback;
    private bool ResultDraft => outcome!=null && (feedback!=outcome.Feedback || OutcomeText.Text!=(outcome.Result ?? ""));

    private string FeedbackLabel(FocusFeedback value) => value switch
    {
        FocusFeedback.Done => L("完成了","Done"),
        FocusFeedback.Progress => L("有进展","Made progress"),
        FocusFeedback.Interrupted => L("被打断","Interrupted"),
        _ => L("未反馈","No feedback")
    };

    private void PickFeedback(FocusFeedback value)
    {
        if (Page!=Sheet.Outcome) return;
        feedback=feedback==value ? FocusFeedback.None : value;
        resultError=false;
        ShowOutcome();
    }

    private void Choice(Button button,string label,bool selected)
    {
        button.Content=label;
        button.Background=selected ? (Brush)FindResource("Leaf") : Brushes.Transparent;
        button.FontWeight=selected ? FontWeights.SemiBold : FontWeights.Normal;
        Label(button,label+(selected ? L("，已选中",", selected") : ""));
    }

    private void BindStudio()
    {
        BindPaws();
        ChooseLink.Expanded += (_,_) => { linkLimit=12; ShowOutcome(); };
        ChooseLink.Collapsed += (_,_) =>
        {
            linkList=null;
            LinkChoices.Children.Clear();
            ToggleOutcomeTodo.Visibility=Visibility.Collapsed;
        };
        RoundDone.Click += (_,_) => PickFeedback(FocusFeedback.Done);
        RoundProgress.Click += (_,_) => PickFeedback(FocusFeedback.Progress);
        RoundInterrupted.Click += (_,_) => PickFeedback(FocusFeedback.Interrupted);
        StudioDraft.Click += (_,_) => { if (ResultDraft) OpenOutcome(StudioDraft,outcome!.Id); };
        Records.Click += (_,_) => OpenStudio(Records,null);
        TodayLink.Click += (_,_) => OpenStudio(TodayLink,garden.Today);
        RecentTab.Click += (_,_) => SelectDay(null);
        DailyTab.Click += (_,_) => SelectDay(day ?? garden.Today);
        DayToday.Click += (_,_) => SelectDay(garden.Today);
        DayEarlier.Click += (_,_) => { if (day is DateOnly d && d>DateOnly.MinValue) SelectDay(d.AddDays(-1)); };
        DayNext.Click += (_,_) => { if (day is DateOnly d && d<DateOnly.MaxValue) SelectDay(d.AddDays(1)); };
        MoreRecords.Click += (_,_) => { recordLimit+=5; garden.Refresh(); };
        StudioFocus.Click += (_,_) =>
        {
            if (garden.NextKind==TimerKind.Break && !garden.Engine.View().SaveFailed) SelectTimer(TimerKind.Countdown);
            HomePage();
        };
        HomeResult.Click += (_,_) =>
        {
            if (ResultDraft) OpenOutcome(HomeResult,outcome!.Id);
            else if (garden.Engine.Data.History.LastOrDefault() is { } last) OpenOutcome(HomeResult,last.Id);
        };
        OutcomeText.TextChanged += (_,_) =>
        {
            if (syncing || Page!=Sheet.Outcome) return;
            resultError=false;
            ShowOutcome();
        };
        ResetResult.Click += (_,_) =>
        {
            feedback=outcome?.Feedback ?? FocusFeedback.None;
            OutcomeText.Text=outcome?.Result ?? "";
            resultError=false;
            garden.Refresh();
        };
        SaveResult.Click += (_,_) =>
        {
            if (Page!=Sheet.Outcome || !ResultDraft) return;
            resultError=!garden.Engine.SetResult(outcome!.Id,OutcomeText.Text,feedback);
            if (!resultError)
            {
                outcome=FindRecord(outcome.Id);
                OutcomeText.Text=outcome?.Result ?? "";
            }
            garden.Refresh();
        };
        ToggleOutcomeTodo.Click += (_,_) =>
        {
            if (Page!=Sheet.Outcome || outcome==null || !ChooseLink.IsExpanded ||
                Todos.List.ForSession(outcome) is not { } item || Todos.Unreadable) return;
            linkError=!Todos.Change(Todos.List.Toggle(item.Id));
            if (!linkError && selectedTodo==item.Id) { selectedTodo=null; TaskName.Clear(); }
            garden.Refresh();
        };
    }

    private void OpenStudio(Button source,DateOnly? selected)
    {
        paws=weekly=false;
        studioView=null;
        day=selected;
        recordLimit=5;
        Go(Sheet.Records,source);
    }

    private void SelectDay(DateOnly? selected,bool calendar=false)
    {
        paws=calendar && selected!=null;
        studioView=null;
        day=selected;
        recordLimit=5;
        Scroller.ScrollToHome();
        garden.Refresh();
    }

    private void JumpToDay(object sender,RoutedEventArgs e)
    {
        if (sender is Button { DataContext:Entry entry }) SelectDay(DateOnly.FromDateTime(entry.Saved.Started.LocalDateTime));
    }

    private void ShowStudio(Snapshot view)
    {
        bool draft=ResultDraft;
        HomeResult.Visibility=ShowIf(Page==Sheet.Home && (draft || view.Active==null &&
            garden.Engine.Data.History.Length>0 && garden.NextKind!=TimerKind.Break));
        HomeResult.Content=draft ? L("继续填写结果草稿  ›","Resume outcome draft  ›") :
            L("回看上一轮 · 记录结果  ›","Last session · Add outcome  ›");
        OutcomePage.Visibility=ShowIf(Page==Sheet.Outcome);
        if (Page==Sheet.Outcome) ShowOutcome();
        if (Page!=Sheet.Records) return;
        StudioDraft.Visibility=ShowIf(draft);
        StudioDraft.Content=L("先处理未保存的本轮结果  ›","Finish the pending draft first  ›");
        StudioFocus.Content=view.Active!=null ? L("回到计时","Back to timer") : L("回到专注","Back to focus");
        var library=garden.Engine.Data;
        var today=garden.Today;
        var zone=TimeZoneInfo.Local;
        var state=(library.History,Todos.List,Todos.Unreadable,garden.Prefs.English,today,zone,day,recordLimit,draft ? outcomeId : null);
        if (studioView==state) return;
        studioView=state;
        bool daily=day.HasValue;
        Choice(RecentTab,L("最近记录","Recent"),!daily);
        Choice(DailyTab,L("按日回看","By day"),daily && !paws);
        ShowPaws(day,today);
        DayEarlier.Visibility=DayNext.Visibility=ShowIf(daily && !paws);
        DayToday.Visibility=ShowIf(daily && !paws && day!=today);
        DayEarlier.IsEnabled=day>DateOnly.MinValue;
        DayNext.IsEnabled=day<today;
        Label(DayEarlier,L("前一天","Previous day"));
        Label(DayNext,L("后一天","Next day"));
        DayToday.Content=L("回到今天","Today");
        Period.Text=day is DateOnly d ? (d==today ? L("今天 · ","Today · ") : "")+d.ToString("yyyy-MM-dd")
            : L("全部已保存的专注","All saved focus time");
        var rows=(day is DateOnly date ? garden.Calendar.Rows(date) : DailyFocus.Recent(library)).ToArray();
        PeriodTotal.Text=Garden.Duration(rows.Sum(x=>x.Seconds));
        var count=rows.Length==1 ? "1 session" : $"{rows.Length} sessions";
        HistoryLabel.Text=L($"{rows.Length} 轮 · 有效时长，不含暂停和休息",
            $"{count} · Excludes pauses and breaks");
        EmptyStudio.Visibility=StudioFocus.Visibility=ShowIf(rows.Length==0);
        EmptyStudio.Text=!garden.CanStart ? L("资料库不可用，请回首页重新读取。","Return home to reload your records.") :
            daily ? L("这一天没有已保存的专注。","No saved focus time on this day.") :
            L("还没有记录。保存一轮专注后，在这里回看。","Save a focus session to see it here.");
        Entries.ItemsSource=rows.Take(recordLimit).Select(row=>RecordRow(row,daily)).ToArray();
        MoreRecords.Visibility=ShowIf(rows.Length>recordLimit);
        MoreRecords.Content=L("再看五轮","Show five more");
        StudioHint.Text=daily ? L("跨日按本地日期分摊。结果和待办关联整轮。","Time splits at local midnight. Outcomes and links cover the whole session.") :
            L("仅存本机。点「看当天」回到开工日期。","Stored on this PC. View day shows the start date.");
    }

    private Entry RecordRow(FocusSlice row,bool daily)
    {
        var s=row.Session;
        var item=Todos.List.ForSession(s);
        bool missing=Todos.Unreadable || item==null && s.TodoId!=null;
        var info=s.Kind==TimerKind.CountUp ? L("正计时","Count up") :
            s.Completed ? L("到点完成","Timer finished") : L("提前结束","Ended early");
        info+=" · "+FeedbackLabel(s.Feedback);
        if (row.Seconds!=s.Recorded) info+=L(" · 整轮 "," · Full ")+Garden.Duration(s.Recorded ?? 0);
        if (missing) info+=L(" · 待办不可用"," · To-do unavailable");
        else if (item!=null) info+=item.Done ? L(" · 待办已完成"," · To-do done") : L(" · 已关联待办"," · To-do linked");
        string when=s.Started.ToLocalTime().ToString("yyyy-MM-dd HH:mm");
        return new(s,when,Garden.Duration(row.Seconds),string.IsNullOrWhiteSpace(s.Task) ? L("专注","Focus") : s.Task,
            info,s.Note,ShowIf(!string.IsNullOrWhiteSpace(s.Note)),L("结果 · ","Outcome · ")+s.Result,ShowIf(s.Result!=null),
            item?.Done==true ? L("已完成列表","Done list") : L("留到下次","Next step"), ShowIf(!missing),
            ResultDraft && outcomeId==s.Id ? L("继续填写","Resume draft") : L("本轮结果","Outcome"),
            "Result"+s.Id.ToString("N"),!ResultDraft || outcomeId==s.Id,L("看当天","View day"),ShowIf(!daily));
    }

    private Session? FindRecord(Guid id) => garden.Engine.Data.History.LastOrDefault(s=>s.Id==id);

    private void EditOutcome(object sender,RoutedEventArgs e)
    {
        if (sender is Button { DataContext:Entry row } button) OpenOutcome(button,row.Saved.Id);
    }

    private void OpenOutcome(Button source,Guid id)
    {
        if (ResultDraft && outcomeId!=id || FindRecord(id) is not { } saved) return;
        if (!ResultDraft)
        {
            outcomeId=id;
            outcome=saved;
            feedback=saved.Feedback;
            OutcomeText.Text=saved.Result ?? "";
            resultError=false;
        }
        linkList=null;
        linkError=false;
        ChooseLink.IsExpanded=false;
        Go(Sheet.Outcome,source);
    }

    private void ShowOutcome()
    {
        if (outcomeId is not Guid id || FindRecord(id) is not { } saved) return;
        OutcomeSummary.Text=$"{saved.Started.LocalDateTime:yyyy-MM-dd HH:mm}  ·  {Garden.Duration(saved.Recorded ?? 0)}";
        Choice(RoundDone,FeedbackLabel(FocusFeedback.Done),feedback==FocusFeedback.Done);
        Choice(RoundProgress,FeedbackLabel(FocusFeedback.Progress),feedback==FocusFeedback.Progress);
        Choice(RoundInterrupted,FeedbackLabel(FocusFeedback.Interrupted),feedback==FocusFeedback.Interrupted);
        ResultHint.Text=L("再点一次可取消选择。可补充进展，仅存本机。保存结果不会更改手记或完成待办。",
            "Tap again to deselect. Add an optional update. Saved locally, leaving notes and to-dos unchanged.");
        Label(OutcomeText,L("本轮结果，最多 320 字","Session outcome, up to 320 characters"));
        SaveResult.IsEnabled=ResetResult.IsEnabled=ResultDraft;
        SaveResult.Content=L("保存结果","Save outcome");
        ResetResult.Content=L("放弃修改","Discard edits");
        ResultStatus.Text=resultError ? L("未保存，草稿已保留。检查磁盘与计时保存状态后重试。","Not saved. Draft kept. Check disk and timer status, then retry.") :
            ResultDraft ? L("尚未保存 · 返回后可继续填写","Unsaved · Resume after going back") :
            saved.Result==null && saved.Feedback==FocusFeedback.None ? FeedbackLabel(FocusFeedback.None) : L("结果已保存","Outcome saved");
        var item=Todos.List.ForSession(saved);
        bool missing=Todos.Unreadable || item==null && saved.TodoId!=null;
        OutcomeTodo.Text=missing ? L("关联待办不可用，请检查本机待办。","Check local to-dos. Link unavailable.") :
            item==null ? L("可关联一件未完成的待办，只保存编号。","Link one open to-do by ID only.") :
            item.Done ? L("关联待办已完成","Linked to-do completed") : L("关联待办尚未完成","Linked to-do open");
        ChooseLink.Visibility=ShowIf(!missing);
        ChooseLink.Header=item==null ? L("选择已有待办","Choose a to-do") : L("查看关联待办","Show linked to-do");
        ToggleOutcomeTodo.Visibility=ShowIf(item!=null && !missing && ChooseLink.IsExpanded);
        ToggleOutcomeTodo.Content=item?.Done==true ? L("重新打开待办","Reopen to-do") : L("标记待办完成","Complete to-do");
        LinkStatus.Text=linkError ? L("待办更改未保存，请检查后重试。","To-do change not saved. Check and retry.") : "";
        if (linkList==Todos.List && outcome==saved) return;
        outcome=saved;
        if (!ChooseLink.IsExpanded) return;
        linkList=Todos.List;
        LinkChoices.Children.Clear();
        if (missing) return;
        if (item!=null)
        {
            LinkChoices.Children.Add(Detail(item.Title,true));
            LinkChoices.Children.Add(Detail(L("完成或重开待办不会保存或修改结果。","Changing the to-do does not save or edit the outcome.")));
            return;
        }
        foreach (var t in Todos.List.Items.Where(t=>!t.Done).Take(linkLimit+1))
        {
            if (LinkChoices.Children.Count==linkLimit)
            {
                LinkChoices.Children.Add(GateButton(L("再看一些","Show more"),"MoreLinks",_=>
                {
                    linkLimit+=12;
                    linkList=null;
                    ShowOutcome();
                }));
                break;
            }
            var choice=GateButton(t.Title,"Link"+t.Id.ToString("N"),_=>
            {
                if (Page!=Sheet.Outcome || outcomeId!=id || !ChooseLink.IsExpanded || Todos.Unreadable) return;
                linkError=!garden.Engine.Link(id,Todos.List,t.Id);
                garden.Refresh();
            });
            choice.Content=Detail(t.Title);
            Label(choice,L("关联 ","Link ")+t.Title);
            LinkChoices.Children.Add(choice);
        }
        if (LinkChoices.Children.Count==0) LinkChoices.Children.Add(Detail(L("还没有未完成的待办。可返回记录，选择「留到下次」。",
            "No open to-dos. Use Next step in Records to create one.")));
    }
}
