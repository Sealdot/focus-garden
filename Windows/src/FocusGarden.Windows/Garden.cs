using System;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal static class Program
{
    [STAThread]
    public static void Main()
    {
        using var single = new Mutex(true, @"Local\Sealdot.FocusGarden.Windows.M1", out bool first);
        if (!first) return;
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        using var garden = new Garden(Path.Combine(AppContext.BaseDirectory,"Data"));
        app.SessionEnding += (_,_) => garden.Engine.Tick(true);
        app.Run();
    }
}

internal sealed partial class Garden : IDisposable
{
    private readonly DispatcherTimer animation = new() { Interval = TimeSpan.FromMilliseconds(800) };
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly string directory, preferences;
    private readonly IClock clock;
    private readonly Tray? tray;
    private readonly Bubble bubble;
    private Bubble? reminderTip;
    private Notice? showing;
    internal Bubble? TaskBubble => reminderTip;
    internal void HideReminder()
    {
        NewsTip?.Dismiss();
        reminderTip?.Dismiss();
        CareTip?.Dismiss();
        Suggestion?.Dismiss();
        GateTip?.Dismiss();
    }
    internal ComputerCare Care { get; }
    internal TodoStore Todos { get; }
    internal Bubble? CareTip { get; private set; }
    private readonly Func<bool> canNotify;
    private bool suspended;
    private bool Still => Prefs.ReducedMotion || Care.State.Busy;
    private int lastUnread;
    internal ReminderCenter Reminders { get; }
    internal bool ReminderVisible => reminderTip?.IsVisible == true;
    internal int ReminderPopups { get; private set; }
    private Card? card;
    private int frame;
    private long petUntil;
    private Guid? announced;
    private bool wasFailed, prefsFailed, loadFailed;
    internal Companion Companion { get; } = new();
    internal Focus Engine { get; private set; }
    internal Preferences Prefs { get; private set; }
    internal Picture Current { get; private set; }
    internal bool Quitting { get; private set; }
    internal bool Animating => animation.IsEnabled;
    internal bool BubbleVisible => bubble.IsVisible;
    internal Card Card => card ??= new Card(this);
    internal int? OnceMinutes { get; set; }
    internal int SelectedMinutes => OnceMinutes ?? card?.DraftProject?.FocusMinutes ?? Prefs.PersonalMinutes;
    internal int BreakMinutes { get; set; } = 5;
    internal TimerKind NextKind { get; set; }
    internal DateOnly Today => DateOnly.FromDateTime(clock.Read().Wall.LocalDateTime);
    internal string StartLabel => NextKind switch
    {
        TimerKind.Break => L($"开始休息 {BreakMinutes} 分钟",$"Break for {BreakMinutes} min"),
        TimerKind.CountUp => L("开始正计时","Start counting up"),
        _ => L($"开始专注 {SelectedMinutes} 分钟",$"Focus for {SelectedMinutes} min")
    };
    internal bool PreferencesFailed => prefsFailed;
    private Session[]? countedHistory;
    private TimeZoneInfo? countedZone;
    private PawCalendar? calendar;
    internal PawCalendar Calendar
    {
        get
        {
            var zone=TimeZoneInfo.Local;
            if (calendar==null || countedHistory!=Engine.Data.History || countedZone!=zone)
            {
                countedHistory=Engine.Data.History;
                countedZone=zone;
                calendar=new PawCalendar(Engine.Data,zone);
            }
            return calendar;
        }
    }
    internal long TodayMinutes => Calendar.Day(Today).Seconds/60;

    internal bool SavePersonalMinutes(int minutes)
    {
        if (minutes is <1 or >1440 || prefsFailed || Engine.Data.Active!=null || NextKind!=TimerKind.Countdown)
            return false;
        var next=Prefs with { FocusMinutes=minutes };
        try { AtomicFile.Write(preferences,next); }
        catch (Exception ex) when (FileProblem(ex)) { return false; }
        Prefs=next;
        return true;
    }

    internal bool SaveProjectMinutes(Guid todo,Guid project,int? minutes)
    {
        if (TopicsFailed || TopicsUnreadable || Todos.Unreadable || Engine.Data.Active!=null ||
            NextKind!=TimerKind.Countdown || Todos.List.ById(todo) is not { Done:false }) return false;
        var next=Personal.SetFocusMinutes(todo,project,minutes);
        if (next==Personal) return false;
        try { next.Save(TopicsFile); }
        catch (Exception ex) when (FileProblem(ex)) { return false; }
        Personal=next;
        return true;
    }

    internal Garden(string directory, bool shell = true, IClock? clock = null, Func<bool>? canNotify = null,
        ComputerCare? care = null, Func<long,WorkHold>? gateCheck = null)
    {
        this.directory = directory;
        Todos = new TodoStore(directory);
        this.clock = clock ?? new SystemClock();
        preferences = Path.Combine(directory,"desktop.json");
        try { Prefs = AtomicFile.Load(preferences,new Preferences()); }
        catch (Exception ex) when (FileProblem(ex)) { Prefs = new(); prefsFailed = true; }
        try { Engine = new(this.clock,new DiskLibrary(directory)); }
        catch (Exception ex) when (FileProblem(ex))
        {
            // Keep a damaged library untouched. The tray can retry once the file is restored.
            loadFailed = true;
            Engine = new(this.clock,new Unavailable());
        }
        Prefs = Prefs with { Scale = Math.Clamp(Prefs.Scale,.5,3) };
        Companion.Apply(Prefs);
        if (shell)
        {
            tray = new Tray(Companion);
            tray.Selected += shortcut =>
            {
                if (card?.IsVisible == true && card.IsShortcut == shortcut) card.Dismiss(true);
                else Card.Open(shortcut ? Sheet.Shortcut : Sheet.Home,TrayBounds());
            };
        }
        bubble = new Bubble(() => Card.Open(Sheet.Home,Companion.Bounds));
        this.canNotify = canNotify ?? PcReadings.CanNotify;
        Care = care ?? new ComputerCare(shell ? PcReadings.Read : null);
        Reminders = new ReminderCenter(directory,shell);
        Gate = new GateHost(directory,gateCheck ?? (tick => WorkGate.Inspect(Care.State,tick,!PcReadings.AcceptsTips)));
        Gate.Changed += OnGate;
        automaticTips = shell;
        StartNews();
        meetingTimer.Tick+=(_,_)=>CheckMeeting();
        suggestionTimer.Tick += (_,_) => ConsiderTip();
        lastUnread = Reminders.Book.Unread;
        Reminders.Changed += OnReminders;
        Care.Changed += OnCare;
        Companion.Suspended += value =>
        {
            suspended = value;
            if (!Quitting)
            {
                if (suspended) UpdateExtras();
                Care.SetRunning(Reminders.Book.ComputerCare && !suspended);
                if (!suspended) UpdateExtras();
            }
        };
        Companion.Clicked += target => { if (target == Target.Cup) Peek(); else Pet(); };
        Companion.RightClicked += () => Card.Open(Sheet.Desktop,Companion.Bounds);
        Companion.Moved += position =>
        {
            Prefs = Prefs with { Position = position };
            SavePreferences();
            bubble.Dismiss();
            HideReminder();
            Refresh();
        };
        Companion.DisplayChange += () => Dispatcher.CurrentDispatcher.BeginInvoke(() =>
        {
            if (Quitting) return;
            Companion.Apply(Prefs);
            bubble.Dismiss();
            HideReminder();
            Refresh();
        });
        animation.Tick += (_,_) =>
        {
            frame = (frame + 1) % 6;
            Paint(Engine.View());
        };
        timer.Tick += (_,_) => Refresh();
        Care.SetRunning(Reminders.Book.ComputerCare);
        UpdateExtras();
        Refresh();
    }

    private sealed class Unavailable : ILibrary
    {
        public Library Load() => Library.Empty;
        public void Write(Library data) => throw new IOException();
    }

    private static bool FileProblem(Exception ex) => ex is IOException or UnauthorizedAccessException or JsonException;
    internal string L(string zh,string en) => Prefs.English ? en : zh;

    internal static string Duration(long s) => s >= 3600 ?
        $"{s/3600}:{s/60%60:00}:{s%60:00}" : $"{s/60:00}:{s%60:00}";

    internal string Label(Snapshot v)
    {
        if (loadFailed) return L("资料库不可用","Data unavailable");
        if (v.SaveFailed) return v.Active == null ? L("未能开始","Could not start") : L("等待保存","Pending save");
        if (v.Saved?.Kind==TimerKind.Break) return L("休息结束，准备好再专注","Break over. Focus when ready.");
        if (v.Saved?.Kind==TimerKind.CountUp) return L("正计时已保存","Count-up saved");
        if (v.Active?.Kind==TimerKind.Break) return v.Active.Paused ? L("休息已暂停","Break paused") : L("休息中","On a break");
        if (v.Active?.Kind==TimerKind.CountUp) return v.Active.Paused ? L("正计时已暂停","Count-up paused") : L("正计时 · 专注中","Focusing · Count up");
        return v.Pose switch
        {
            Pose.Paused => L("已暂停","Paused"),
            Pose.Growth => L("专注完成","Focus complete"),
            Pose.Finished => L("已结束","Finished"),
            Pose.Due => L("等待保存","Pending save"),
            Pose.Working or Pose.Focus => L("专注中","Focusing"),
            _ => L("准备专注","Ready")
        };
    }

    internal string Alert(Snapshot v)
    {
        if (loadFailed) return L("无法读取 Data/focus.json。已保留原文件，请修复后重试。",
            "Cannot read Data/focus.json. Restore the file, then retry.");
        if (v.SaveFailed && v.Active == null) return L("没能保存这一轮，计时还没开始。","Could not save this session. The timer has not started.");
        if (v.SaveFailed) return L("等待保存。请检查目录写入权限和空间，重试后再退出。",
            "Pending save. Check disk space and permissions, then retry before quitting.");
        if (v.Active?.CheckClock == true) return L("系统时钟已重置，已在上次可靠进度处暂停。",
            "Clock changed. Paused at the last verified time.");
        return "";
    }

    internal bool CanStart => !loadFailed;
    internal bool NeedsRetry(Snapshot v) => loadFailed || v.SaveFailed || prefsFailed;
    internal Rectangle? TrayBounds() => tray?.Bounds();

    internal void Reload()
    {
        if (!loadFailed) return;
        try { Engine = new(clock,new DiskLibrary(directory)); loadFailed = false; }
        catch (Exception ex) when (FileProblem(ex)) { return; }
        Refresh();
    }

    internal void RetryPreferences()
    {
        if (prefsFailed) SavePreferences();
        Refresh();
    }

    private string Caption(Snapshot v) => Label(v) + (v.DisplaySeconds is long s ? " · " + Duration(s) : "");

    internal string TrayCaption(Snapshot v)
    {
        int count = Reminders.Book.Unread;
        return L("时景","Focus Garden") + (Meeting ? L(" · 会议免扰"," · Meeting") : "") + " · " + Caption(v) +
            (count == 0 ? "" : L($" · {count} 条任务提醒",$" · {count} task alerts")) +
            (Care.State.Busy ? L(" · 已减轻动画"," · Motion reduced") : "") +
            (Gate.Plan.NeedsDecision ? L(" · 有重任务待确认"," · Review a job") : "");
    }

    internal string NoticeText(Notice note)
    {
        if (note.Limit is { } limit)
        {
            string name = WindowName(limit.Window);
            return limit.Kind switch
            {
                AllowanceKind.Reset => L($"Codex · {name}额度已重置",$"Codex · {name} limit reset"),
                AllowanceKind.Empty => L($"Codex · {name}额度已用尽",$"Codex · {name} limit reached"),
                _ => L($"Codex · {name}额度剩余 {limit.Window.Left}%",$"Codex · {name} · {limit.Window.Left}% left")
            };
        }
        var task = note.Task!;
        string source = task.Signal.Id.Source == TaskSource.Codex ? "Codex" : L("本机脚本","Local script");
        return source+" · "+(task.Signal.Phase switch
        {
            TurnPhase.Waiting => L("有任务等你确认","Needs your input"),
            TurnPhase.Failed => L("有任务失败了","Task failed"),
            TurnPhase.Interrupted => L("有任务中断了","Task interrupted"),
            _ when task.Check.Length > 0 => L("已完成，待验收","Ready to review"),
            _ => L("有任务完成了","Task completed")
        });
    }

    internal string WindowName(QuotaWindow window) => window.Key switch
    {
        0 => L("主要","Primary"),
        -1 => L("次要","Secondary"),
        int n when n % 1440 == 0 => L($"{n/1440} 天",$"{n/1440}d"),
        int n when n % 60 == 0 => L($"{n/60} 小时",$"{n/60}h"),
        int n => L($"{n} 分钟",$"{n}m")
    };

    private void ActOnBubble(bool open)
    {
        var note = Reminders.Book.Notices.FirstOrDefault(n => n.Matches(showing));
        showing = null;
        if (note == null) return;
        if (open) Card.OpenNotice(note,Companion.Bounds,tray != null);
        else Reminders.Read(note);
    }

    private void OnReminders(Notice? alert)
    {
        if (Quitting) return;
        if (alert!=null)
        {
            latestNotice=PcReadings.Now;
            NewsTip?.Dismiss();
        }
        var book = Reminders.Book;
        Care.SetRunning(book.ComputerCare && !suspended);
        UpdateExtras();
        if (lastUnread != book.Unread)
        {
            var view = Engine.View();
            tray?.Update(TrayCaption(view),view);
            lastUnread = book.Unread;
        }
        // A new alert may replace the old one without changing the count.
        if (card?.IsVisible == true) card.Refresh(Engine.View());
        if (showing != null)
        {
            showing = book.Notices.FirstOrDefault(n => n.Matches(showing));
            if (showing == null) reminderTip?.Dismiss();
            else if (ReminderVisible) reminderTip!.UpdateText(NoticeText(showing));
        }
        if (alert == null || Muted || Prefs.Hidden || Prefs.Through || bubble.IsVisible || card?.IsVisible == true ||
            !book.Notices.Any(alert.Matches)) return;
        if (ReminderVisible && showing != null && showing.Priority <= alert.Priority) return;
        CareTip?.Dismiss();
        Suggestion?.Dismiss();
        GateTip?.Dismiss();
        reminderTip ??= new Bubble(() => ActOnBubble(true),() => ActOnBubble(false)) { Title="时景 · Task alerts" };
        showing = alert;
        string close = alert.Protected ? L("关闭气泡，保留提醒","Close and keep unread")
            : L("关闭并标为已读","Close and mark read");
        reminderTip.Say(NoticeText(alert),Companion.Bounds,5,close);
        ReminderPopups++;
    }

    internal string CareStatus()
    {
        var state = Care.State;
        if (!state.Sampled) return L("正在读取本机状态…","Checking this PC…");
        if (state.Settling) return L("负载已下降，观察一分钟","Load has eased. Checking for a minute.");
        if (state.Busy) return state.Reason switch
        {
            PressureReason.Memory => L("可用内存持续偏少","Memory is running low"),
            PressureReason.Processor => L("处理器持续繁忙","The processor has been busy"),
            PressureReason.Disk => L("系统盘空间不足","System drive space is low"),
            _ => L("仍在确认是否恢复","Waiting to confirm recovery")
        };
        if (state.Checking) return L("负载有变化，正在确认","Checking if this persists");
        return state.Incomplete ? L("部分读数暂不可用","Some readings are unavailable")
            : L("电脑运行平稳","Your PC is running smoothly");
    }

    private void OnCare()
    {
        if (Quitting) return;
        if (!Care.Running) card?.ClearCareChat();
        var state = Care.State;
        if (Gate.Plan.Enabled) Gate.Update();
        if (state.Busy) { Suggestion?.Dismiss(); NewsTip?.Dismiss(); }
        var view = Engine.View();
        Paint(view);
        animation.IsEnabled = !Prefs.Hidden && !Still;
        tray?.Update(TrayCaption(view),view);
        if (card?.IsVisible == true) card.Refresh(view);
        if (!Care.Running || state.Settling) CareTip?.Dismiss();
        if (state.Pending == CareMessage.None || Muted || Prefs.Hidden || Prefs.Through || view.Active is { Paused:false } ||
            card?.IsVisible == true || bubble.IsVisible || ReminderVisible || GateTip?.IsVisible == true || !canNotify()) return;
        string text = state.TakeMessage() == CareMessage.Busy
            ? CareStatus()+L("，栗子先歇一会儿。"," · Motion reduced.")
            : L("电脑缓过来了。","Your PC has settled down.");
        CareTip ??= new Bubble(() =>
        {
            Care.State.Dismiss();
            Card.Open(Sheet.Care,Companion.Bounds,tray != null);
        },() => Care.State.Dismiss()) { Title="时景 · PC care" };
        CareTip.Say(text,Companion.Bounds,5,L("关闭电脑提示","Dismiss PC tip"));
    }

    private void Paint(Snapshot v)
    {
        var pose = Environment.TickCount64 < petUntil && v.Pose != Pose.Due ? Pose.Pet : v.Pose;
        Current = new Picture(pose,v.Marks,Still ? 0 : frame);
        Companion.Paint(Current);
    }

    internal void Refresh()
    {
        Engine.Tick();
        var v = Engine.View();
        if (v.Active != null) { Suggestion?.Dismiss(); NewsTip?.Dismiss(); }
        if (v.Saved is { } saved && announced != saved.Id)
        {
            petUntil = 0;
            announced = saved.Id;
            if (saved.Completed) Say(Label(v),6);
        }
        if (NeedsRetry(v) && !wasFailed) Say(prefsFailed ? L("设置未保存","Settings not saved") : Label(v),6);
        wasFailed = NeedsRetry(v);
        Paint(v);
        tray?.Update(TrayCaption(v),v);
        if (card?.IsVisible == true) card.Refresh(v);
        animation.IsEnabled = !Prefs.Hidden && !Still;
        timer.IsEnabled = (v.Active != null && !v.Active.Paused && !(v.Pose == Pose.Due && v.SaveFailed))
            || v.Saved != null || Environment.TickCount64 < petUntil || card is { IsVisible:true, Page:Sheet.Home or Sheet.Wait or Sheet.Records }
            || card is { IsVisible:true, Page:Sheet.Reminders } && mutedUntil!=0;
    }

    private void Say(string text,int seconds)
    {
        HideReminder();
        if (!Meeting && !Prefs.Hidden && !Prefs.Through) bubble.Say(text,Companion.Bounds,seconds);
    }

    internal void Pet()
    {
        petUntil = Environment.TickCount64 + 4000;
        Refresh();
    }

    internal void Peek()
    {
        Refresh();
        Say(CupText(Engine.View()),4);
    }

    internal string CupText(Snapshot v)
    {
        if (v.Active!=null || !CanStart || v.SaveFailed) return Caption(v);
        var day=Calendar.Day(Today);
        string prints=day.Stage==1 ? L("浅印","Faint print") :
            L($"{day.Prints} 枚整印",day.Prints==1 ? "1 full print" : $"{day.Prints} full prints");
        return StartLabel+"\n"+L($"今天 {day.Seconds/60} 分钟",$"Today · {day.Seconds/60} min")+" · "+prints;
    }

    private void SavePreferences()
    {
        try { AtomicFile.Write(preferences,Prefs); prefsFailed = false; }
        catch (Exception ex) when (FileProblem(ex)) { prefsFailed = true; }
    }

    internal void Change(Preferences next)
    {
        Prefs = next;
        SavePreferences();
        bubble.Dismiss();
        HideReminder();
        Companion.Apply(Prefs);
        Refresh();
    }

    internal void Quit()
    {
        Quitting = true;
        ClearStories();
        Application.Current.Shutdown();
    }

    public void Dispose()
    {
        Quitting = true;
        animation.Stop();
        timer.Stop();
        suggestionTimer.Stop();
        meetingTimer.Stop();
        card?.StopNews();
        EndNews();
        Gate.Dispose();
        Care.Dispose();
        Reminders.Dispose();
        Engine.Tick(true);
        tray?.Dispose();
        Companion.Dispose();
    }
}
