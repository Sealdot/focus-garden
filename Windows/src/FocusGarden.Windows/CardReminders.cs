using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private RoundId? selectedRound;
    private int listRevision = -1;
    private ReminderBook? clearPreview;
    private bool listEnglish;
    private ReminderCenter Center => garden.Reminders;

    private void BindReminders(Action<CheckBox,Action> watch)
    {
        BindNotices();
        watch(QuotaEnabled, () => Center.Change(Center.Book.WithQuota(QuotaEnabled.IsChecked == true)));
        ReminderLink.Click += (_,_) => { RecentRounds.IsExpanded=false; Go(Sheet.Reminders,ReminderLink); };
        Sources.Click += (_,_) => Go(Sheet.Sources,Sources);
        watch(EveryRound, () => Center.Change(Center.Book.Mode(EveryRound.IsChecked == true)));
        watch(CodexEnabled, () => Center.Change(Center.Book.Enable(TaskSource.Codex,CodexEnabled.IsChecked == true)));
        watch(ScriptEnabled, () => Center.Change(Center.Book.Enable(TaskSource.Script,ScriptEnabled.IsChecked == true)));
        ReadAll.Click += (_,_) => Center.Change(Center.Book.Read());
        ClearReadTurns.Click += (_,_) =>
        {
            clearPreview=Center.Book;
            ClearTurnsPrompt.Visibility=Visibility.Visible;
            KeepTurns.Focus();
        };
        KeepTurns.Click += (_,_) => CancelClearTurns();
        RecentRounds.Collapsed += (_,e) => { if (e.OriginalSource==RecentRounds) CancelClearTurns(); };
        ConfirmClearTurns.Click += (_,_) =>
        {
            var snapshot=clearPreview;
            CancelClearTurns();
            if (Page==Sheet.Reminders && RecentRounds.IsExpanded && ReferenceEquals(snapshot,Center.Book))
                Center.Change(Center.Book.ClearReadTurns());
        };
        RetryReminders.Click += (_,_) =>
        {
            if (Center.Unreadable) Center.Load(); else Center.Change(Center.Book);
        };
        SaveWatch.Click += (_,_) =>
        {
            if (selectedRound is not { } id || !Center.Book.Open.Any(r => r.Signal.Id == id)) return;
            if (Center.Change(Center.Book.Subscribe(id,NotifyOnce.IsChecked == true,CheckItem.Text))) GoBack();
        };
    }

    private void CancelClearTurns()
    {
        clearPreview=null;
        ClearTurnsPrompt.Visibility=Visibility.Collapsed;
    }

    private string SourceName(TaskSource source) => source == TaskSource.Codex ? "Codex" : L("本机脚本","Local script");
    private string PhaseName(TurnPhase phase) => phase switch
    {
        TurnPhase.Waiting => L("待确认","Needs input"),
        TurnPhase.Failed => L("失败","Failed"),
        TurnPhase.Interrupted => L("中断","Interrupted"),
        TurnPhase.Completed => L("完成","Completed"),
        TurnPhase.Running => L("进行中","Running"),
        _ => L("状态待核实","Status unknown")
    };

    private string NameOf(Reminder row)
    {
        var s = row.Signal;
        var time = DateTimeOffset.FromUnixTimeMilliseconds(s.Started).ToLocalTime();
        return $"{SourceName(s.Id.Source)} · {time:MM/dd HH:mm} · {s.Id.Session.ToString("N")[^6..]}";
    }

    private void ShowReminders()
    {
        var book = Center.Book;
        if (clearPreview!=null && (Page!=Sheet.Reminders || !ReferenceEquals(clearPreview,book))) CancelClearTurns();
        int n = book.Unread;
        string count = n == 0 ? "" : $" · {n}";
        string more = L("更多","More") + count;
        More.Content = more+"  ›";
        Label(More,more);
        ReminderLink.Content = L("任务提醒","Task alerts")+count;
        ShowNotices();
        ReminderPage.Visibility = ShowIf(Page == Sheet.Reminders);
        SourcePage.Visibility = ShowIf(Page == Sheet.Sources);
        WatchPage.Visibility = ShowIf(Page == Sheet.Watch);
        bool config = Page is Sheet.Reminders or Sheet.Sources or Sheet.Watch or Sheet.Notice or Sheet.Care or Sheet.Gate or Sheet.Tips;
        ReminderWarnings.Visibility = ShowIf(config && (Center.Unreadable || Center.WriteFailed));
        if (!config) return;
        ReminderWarning.Text = Center.Unreadable ? L("无法读取提醒，已停止检查并保留原文件。","Cannot read alerts. Polling stopped. The file was preserved.")
            : L("更改未保存。退出前请检查写入权限并重试。","Changes not saved. Check write access before quitting.");
        RetryReminders.Content = Center.Unreadable ? L("重新读取提醒","Reload alerts") : L("再存一次","Save again");
        if (Page is Sheet.Care or Sheet.Gate or Sheet.Tips) return;
        EveryRound.IsEnabled = CodexEnabled.IsEnabled = QuotaEnabled.IsEnabled = ScriptEnabled.IsEnabled = !Center.Unreadable;
        EveryRound.IsChecked = book.Every;
        CodexEnabled.IsChecked = book.Codex;
        QuotaEnabled.IsChecked = book.Quota;
        if (Page == Sheet.Notice) return;
        ScriptEnabled.IsChecked = book.Script;
        if (Page == Sheet.Watch)
        {
            var current = book.Open.FirstOrDefault(r => r.Signal.Id == selectedRound);
            bool open = current != null;
            WatchName.Text = current == null ? L("这一轮已结束或来源已关闭。","Turn closed or source disabled.") : NameOf(current);
            NotifyOnce.Content = L("完成时提醒","Notify when done");
            CheckTitle.Text = L("验收项（选填）","What to check (optional)");
            Label(CheckItem,CheckTitle.Text);
            CheckHint.Text = L("写下验收项也会在完成时提醒。只对这一轮有效，内容仅留在本机。",
                "Adding a check also requests an alert. Only for this turn. Your note stays here.");
            SaveWatch.Content = L("保存本轮设置","Save for this turn");
            SaveWatch.IsEnabled = NotifyOnce.IsEnabled = CheckItem.IsEnabled = open;
            return;
        }
        string warning = (Center.CodexUnavailable ? L("暂时无法读取 Codex 轮次。请检查本机版本和来源。","Codex turns unavailable. Check the local app and source.") : "") +
            (Center.ScriptUnavailable ? L(" 无法读取本机脚本状态。"," Script status unavailable.") : "");
        if (book.Quota && Center.QuotaUnavailable)
            warning += L(" 暂时读不到 Codex 额度，请检查本机 Codex 版本、登录状态和网络。"," Codex limits unavailable. Check the local app, sign-in and network.");
        SignalWarning.Text = SourceHealth.Text = warning.Trim();
        SignalWarning.Visibility = SourceHealth.Visibility = ShowIf(warning.Length != 0);
        if (Page == Sheet.Sources)
        {
            CheckSources.Content=Center.Checking ? L("正在检查…","Checking…") : L("检查连接","Check connections");
            CheckSources.IsEnabled=!Center.Unreadable && Center.CanCheck;
            SourceResult.Text=Center.CheckedAt is DateTime time ?
                L("手动检查结束 · ","Check finished · ")+time.ToString("HH:mm:ss") :
                L("只复查已开启的任务来源和查询失败的额度。","Rechecks selected task sources and retries failed limit queries only.");
            SourcePolicy.Text = L("关闭任务来源会停止检查，普通未读移入记录，待确认和验收项保留。不会终止或批准原任务。",
                "Disabling a task source stops checks and archives ordinary alerts. Pending decisions and reviews stay. No job is stopped or approved.");
            CodexEnabled.Content = L("本机 Codex","Local Codex");
            CodexHint.Text = L("在后台启动本机 Codex 查询近期轮次的编号、时间和状态。时景不请求消息、标题或密钥。此接口不提供待确认信号。",
                "Starts local Codex in the background for recent turn IDs, times and status. No messages, titles or keys requested. Approval signals are unavailable.");
            QuotaEnabled.Content = L("Codex 额度提醒","Codex limit alerts");
            QuotaHint.Text = L("单独开启。由本机 Codex 使用已有登录，每 5 分钟联网查询额度。剩余 15%、用尽和确认重置时提醒。关闭后清除此项。",
                "Separate opt-in. Local Codex uses its own sign-in to check online every 5 min. Alerts at 15% or less, at zero and on reset. Turning off clears these alerts.");
            ScriptEnabled.Content = L("本机脚本","Local scripts");
            ScriptHint.Text = L("只识别 Data/TaskSignals 里的状态文件名，支持待确认。接入示例见包内 README.txt。",
                "Uses status filenames in Data/TaskSignals, including pending input. See README.txt for an example.");
            return;
        }

        if (listRevision == Center.Revision && listEnglish == garden.Prefs.English) return;
        listRevision = Center.Revision;
        listEnglish = garden.Prefs.English;
        ModeTitle.Text = book.Every ? L("每轮都提醒","Every completion") : L("只提醒重要事项","Important only");
        ModeHint.Text = book.Every ? L("所有完成的轮次都会提醒。关闭后，普通完成会移入记录。",
            "Turn off to move routine completions to history.") :
            L("待确认、失败和中断会提醒。普通完成只记在下方，除非你单独选了这一轮。",
            "Alerts for input, failures and interruptions. Other completions stay in history unless requested.");
        EveryRound.Content = L("每轮完成都提醒","Notify on every completion");
        Sources.Content = L("选择来源  ›","Sources  ›");
        SourceSummary.Text = (book.Codex,book.Script) switch
        {
            (true,true) => "Codex · "+SourceName(TaskSource.Script),
            (true,false) => SourceName(TaskSource.Codex),
            (false,true) => SourceName(TaskSource.Script),
            _ => L("尚未开启来源","No sources enabled")
        };
        if (book.Quota)
            SourceSummary.Text = (book.Codex || book.Script ? SourceSummary.Text+" · " : "") +
                L("Codex 额度","Codex limits");
        ShowBalances();
        InboxBlock.Visibility = ShowIf(n > 0);
        bool guarded = book.Notices.Any(note => note.Protected);
        ReadAll.Content = guarded ? L("其余标为已读","Read others") : L("全部已读","Mark all read");
        ReadAll.Visibility = ShowIf(book.Notices.Any(note => !note.Protected));
        InboxTitle.Text = L($"待查看 · {n}",$"Unread · {n}");
        InboxList.Children.Clear();
        foreach (var note in book.Notices)
        {
            var button = note.Task is { } row ? Tile(row,PhaseName(row.Signal.Phase),L("看详情","Details"))
                : LimitButton(note);
            if (note.Task is { } task)
                AutomationProperties.SetAutomationId(button,"Notice"+task.Signal.Id.Turn.ToString("N"));
            button.Click += (_,_) => ViewNotice(note,button);
            if (note.CanAcknowledge)
            {
                var line = new DockPanel();
                var ack = AcknowledgeButton(note,false);
                DockPanel.SetDock(ack,Dock.Right);
                line.Children.Add(ack);
                line.Children.Add(button);
                InboxList.Children.Add(line);
            }
            else InboxList.Children.Add(button);
        }

        OpenList.Children.Clear();
        foreach (var row in book.Open)
        {
            var button = Tile(row,PhaseName(row.Signal.Phase),row.Requested ? L("已选提醒","Watching") : L("未设本轮提醒","No turn alert"));
            button.Click += (_,_) =>
            {
                selectedRound = row.Signal.Id;
                NotifyOnce.IsChecked = row.Watch;
                CheckItem.Text = row.Check;
                Go(Sheet.Watch,button);
            };
            OpenList.Children.Add(button);
        }
        OpenTitle.Text = OpenList.Children.Count > 0 ? L("选择要提醒的轮次","Choose a turn") :
            book.Codex || book.Script ? L("暂时没有进行中的轮次","No active turns yet") :
            L("开启来源后，可以为单轮设置提醒。","Enable a source to watch individual turns.");
        var groups = book.Recent.ToArray();
        ClearReadTurns.Visibility=ShowIf(groups.SelectMany(g=>g).Any(r=>!r.Protected && !r.Unread));
        ClearReadTurns.Content=L("清理已读记录…","Clear read turns…");
        ClearTurnsImpact.Text=L("从列表移除已读且已结束的轮次，保留未读、待确认和验收项。防重复所需的编号、时间和状态暂留本机。不会关闭来源。",
            "Remove read, finished turns from this list. Keep unread alerts, pending input and checks. IDs, times and status stay locally to prevent repeats. Sources stay on.");
        KeepTurns.Content=L("取消","Cancel");
        ConfirmClearTurns.Content=L("从列表移除","Remove");
        int total = groups.Sum(g => g.Count());
        RecentRounds.Header = L($"最近记录 · {total} / 30 轮",$"Recent turns · {total} / 30");
        RoundList.Children.Clear();
        if (groups.Length == 0) RoundList.Children.Add(Detail(L("还没有完成记录。","No recent turns.")));
        foreach (var group in groups)
        {
            string summary = string.Join("  ·  ",group.GroupBy(r => r.Signal.Phase)
                .Select(g => $"{PhaseName(g.Key)} {g.Count()}"));
            var display = new StackPanel();
            display.Children.Add(Detail(NameOf(group.First()),true));
            display.Children.Add(Detail(summary));
            var turns = new StackPanel { Margin=new Thickness(24,6,0,0) };
            foreach (var row in group)
            {
                var end = DateTimeOffset.FromUnixTimeMilliseconds(row.Signal.Changed).ToLocalTime();
                turns.Children.Add(Detail($"{end:MM/dd HH:mm:ss}   ·   {PhaseName(row.Signal.Phase)}"));
                if (row.Check.Length > 0) turns.Children.Add(Detail(L("验收 · ","Check · ")+row.Check));
            }
            var history = new Expander { Header=display, Content=turns, Foreground=(Brush)FindResource("Ink") };
            RoundList.Children.Add(new Border { Child=history, Background=(Brush)FindResource("Field"),
                CornerRadius=new(10), Padding=new(11,8,11,8), Margin=new(0,2,0,3) });
        }
    }

    private TextBlock Detail(string text,bool bold=false) => new()
    {
        Text=text, FontSize=13, TextWrapping=TextWrapping.Wrap, Margin=new(0,2,0,2),
        Foreground=(Brush)FindResource(bold ? "Ink" : "Muted"),
        FontWeight=bold ? FontWeights.SemiBold : FontWeights.Normal
    };

    private Button Tile(Reminder row,string phase,string action)
    {
        var column = new StackPanel();
        column.Children.Add(Detail(NameOf(row)));
        column.Children.Add(Detail(phase+"   ·   "+action+"  ›",true));
        if (row.Check.Length > 0) column.Children.Add(Detail(row.Check));
        var button = new Button { Content=column, HorizontalContentAlignment=HorizontalAlignment.Stretch,
            Margin=new(0,2,0,3), Background=(Brush)FindResource("Field") };
        Label(button,$"{NameOf(row)}, {phase}, {action}");
        AutomationProperties.SetAutomationId(button,(row.Signal.Finished ? "Result" : "Turn")+row.Signal.Id.Turn.ToString("N"));
        return button;
    }
}
