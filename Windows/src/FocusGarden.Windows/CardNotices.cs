using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private Notice? detail, homeTask, homeLimit;
    private bool homeEnglish;
    private readonly List<Notice> exposed = new(2);
    private int exposureGeneration;

    private void BindNotices()
    {
        Scroller.ScrollChanged += (_,_) => QueueExposure();
        HomeTask.Click += (_,_) => { if (homeTask != null) ViewNotice(homeTask,HomeTask); };
        HomeLimit.Click += (_,_) => { if (homeLimit != null) ViewNotice(homeLimit,HomeLimit); };
        LaterNotice.Click += (_,_) =>
        {
            if (Page==Sheet.Notice && detail?.Protected==true) GoBack();
        };
        ReviewNotice.Click += (_,_) =>
        {
            if (detail is not { Protected:true } note) return;
            Center.Read(note,true);
            if (!Center.WriteFailed) GoBack();
        };
    }

    // Count only fully visible controls after WPF has rendered this page.
    // A replacement, navigation or hide invalidates callbacks already queued.
    private void ResetExposure()
    {
        ++exposureGeneration;
        exposed.Clear();
        homeTask = homeLimit = null;
        HomeAcknowledge.Children.Clear();
        HomeAcknowledge.Visibility = Visibility.Collapsed;
    }

    private void QueueExposure()
    {
        if (!IsVisible || Page != Sheet.Home || homeTask == null && homeLimit == null) return;
        int generation = exposureGeneration;
        Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle,() =>
        {
            if (generation != exposureGeneration || !IsVisible || Page != Sheet.Home) return;
            void Record(Button button,Notice? note)
            {
                if (note?.ReadOnHide != true || !button.IsVisible || !button.IsArrangeValid ||
                    button.ActualHeight <= 0 || exposed.Any(note.Matches)) return;
                var top = button.TranslatePoint(new Point(),Scroller).Y;
                if (top >= 0 && top+button.ActualHeight <= Scroller.ViewportHeight + .5)
                    exposed.Add(note);
            }
            Record(HomeTask,homeTask);
            Record(HomeLimit,homeLimit);
        });
    }

    internal void OpenNotice(Notice note,System.Drawing.Rectangle from,bool activate)
    {
        detail = note;
        Open(Sheet.Notice,from,activate);
        Center.Read(note);
    }

    private void ViewNotice(Notice note,Control source)
    {
        detail = note;
        Go(Sheet.Notice,source);
        Center.Read(note);
    }

    // Bind to the displayed event. A delayed click must never acknowledge
    // a replacement at the same position or a result with a review item.
    private Button AcknowledgeButton(Notice note,bool home)
    {
        var row = note.Task!;
        string action = L("知道了","Got it");
        var button = new Button { Content=action, Style=(Style)FindResource("Sub"),
            MinHeight=34, Padding=new Thickness(8,4,8,4), VerticalAlignment=VerticalAlignment.Center,
            Margin=new Thickness(6,0,0,0) };
        Label(button,$"{action} · {PhaseName(row.Signal.Phase)} · {NameOf(row)}");
        AutomationProperties.SetAutomationId(button,home ? "HomeGotIt" : "GotIt"+row.Signal.Id.Turn.ToString("N"));
        button.Click += (_,_) => Center.Read(note);
        return button;
    }

    private void ShowNotices()
    {
        NoticePage.Visibility = ShowIf(Page == Sheet.Notice);
        if (Page == Sheet.Home)
        {
            var notes = Center.Book.Notices;
            var task = notes.FirstOrDefault(n => n.Task != null);
            var quota = notes.FirstOrDefault(n => n.Limit != null);
            if (homeTask != task || homeEnglish != garden.Prefs.English)
            {
                homeEnglish = garden.Prefs.English;
                HomeAcknowledge.Children.Clear();
                HomeAcknowledge.Visibility = ShowIf(task?.CanAcknowledge == true);
                if (task?.CanAcknowledge == true) HomeAcknowledge.Children.Add(AcknowledgeButton(task,true));
            }
            if (homeTask != task || homeLimit != quota)
            {
                ++exposureGeneration;
                exposed.RemoveAll(n => !n.Matches(task) && !n.Matches(quota));
                homeTask = task;
                homeLimit = quota;
            }
            void Line(Button button,TextBlock text,Notice? note)
            {
                button.Visibility = ShowIf(note != null);
                if (note == null) return;
                string name = garden.NoticeText(note);
                if (note.Task is { } row)
                    name += " · "+DateTimeOffset.FromUnixTimeMilliseconds(row.Signal.Changed).ToLocalTime().ToString("HH:mm");
                else if (Stale(note.Limit!)) name = L("上次 · ","Last · ")+name;
                text.Text = name+"  ›";
                Label(button,name+L("，打开详情",", open details"));
            }
            Line(HomeTask,TaskBrief,task);
            Line(HomeLimit,LimitBrief,quota);
            QueueExposure();
        }
        if (Page != Sheet.Notice || detail == null) return;
        var current = Center.Book.Notices.FirstOrDefault(n => n.Matches(detail));
        var note = current ?? detail;
        NoticeHeading.Text = garden.NoticeText(note);
        ReviewNotice.Visibility = LaterNotice.Visibility = ShowIf(current?.Protected == true);
        LaterNotice.Content=L("稍后处理 · 保留未读","Later · Keep unread");
        if (note.Task is { } row)
        {
            var when = DateTimeOffset.FromUnixTimeMilliseconds(row.Signal.Changed).ToLocalTime();
            NoticeInfo.Text = L("来源 · ","Source · ")+NameOf(row);
            NoticeBody.Text = $"{PhaseName(row.Signal.Phase)} · {when:MM/dd HH:mm:ss}";
            if (row.Check.Length > 0) NoticeBody.Text += "\n\n"+L("验收项\n","Check\n")+row.Check;
            bool waiting = row.Signal.Phase == TurnPhase.Waiting;
            NoticeHelp.Text = waiting ? L("请在原工具中处理。标为已读不会批准或拒绝请求。",
                "Respond in the original tool. Marking this read does not approve or reject anything.") :
                row.Check.Length > 0 ? L("请在原工具中核对结果。","Review the result in the original tool.") :
                row.Signal.Phase == TurnPhase.Completed ? L("可在最近记录中回看。","Find this turn in recent history.") :
                L("请在原工具中查看原因。","Check the original tool for details.");
            if (!Center.Book.Enabled(row.Signal.Id.Source))
                NoticeHelp.Text=L("来源已关闭，以下为上次状态。","Source off. Last known status. ")+NoticeHelp.Text;
            ReviewNotice.Content = waiting ? L("仅标为已读","Mark read only") : L("已核对","Reviewed");
        }
        else if (note.Limit is { } saved)
        {
            var balance = Center.Book.Limits?.FirstOrDefault(q => q.Id == saved.Id && q.Window.Key == saved.Window.Key);
            var window = (balance ?? saved).Window;
            NoticeHeading.Text = (balance ?? saved).Kind switch
            {
                AllowanceKind.Reset => L("Codex 额度已重置","Codex limit reset"),
                AllowanceKind.Empty => L("Codex 额度已用尽","Codex limit reached"),
                AllowanceKind.Low => L("Codex 额度偏低","Codex limit running low"),
                _ => L("Codex 额度","Codex limits")
            };
            NoticeInfo.Text = L("Codex 最近一次回报","Last reported by Codex");
            NoticeBody.Text = Balance(window)+"\n"+(window.ResetsAt is long reset ?
                L("预计重置时间 ","Est. reset ")+DateTimeOffset.FromUnixTimeSeconds(reset).ToLocalTime().ToString("g") :
                L("未提供重置时间","Reset time unavailable"));
            NoticeHelp.Text = balance == null || Stale(balance) ?
                L("这是上次的记录，当前额度尚未核实。","Saved reading. Current limits are unverified.") :
                L("重置时间为本地时间，以 Codex 的实际回报为准。","Reset estimates use local time. Codex confirms each reset.");
        }
    }

    private bool Stale(Allowance state) => !Center.QuotaChecked || Center.QuotaUnavailable || state.Missing;

    private string Balance(QuotaWindow w) => garden.WindowName(w)+L($"额度剩余 {w.Left}%",$" · {w.Left}% left");

    private Button LimitButton(Notice note)
    {
        var text = note.Limit!.Unread ? garden.NoticeText(note) : "Codex · "+Balance(note.Limit.Window);
        if (Stale(note.Limit)) text = L("上次 · ","Last · ")+text;
        var button = new Button { Content=Detail(text+"  ›",true), Margin=new Thickness(0,2,0,3),
            HorizontalContentAlignment=HorizontalAlignment.Left };
        Label(button,text);
        AutomationProperties.SetAutomationId(button,"Limit"+note.Limit.Window.Key);
        return button;
    }

    private void ShowBalances()
    {
        BalanceList.Children.Clear();
        if (!Center.Book.Quota) return;
        if (!Center.QuotaChecked || Center.QuotaUnavailable)
            BalanceList.Children.Add(Detail(!Center.QuotaChecked ? L("正在查询额度…","Checking limits…") :
                L("已保存的额度可能过期。","Saved limits may be out of date.")));
        foreach (var state in Center.Book.Limits ?? [])
        {
            if (state.Unread) continue;
            var note = new Notice(null,state);
            var button = LimitButton(note);
            button.Click += (_,_) => ViewNotice(note,button);
            BalanceList.Children.Add(button);
        }
    }
}
