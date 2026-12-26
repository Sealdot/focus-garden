using System;
using System.Drawing;
using System.IO;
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

internal sealed class Garden : IDisposable
{
    private readonly DispatcherTimer animation = new() { Interval = TimeSpan.FromMilliseconds(800) };
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly string directory, preferences;
    private readonly IClock clock;
    private readonly Tray? tray;
    private readonly Bubble bubble;
    private Bubble? reminderTip;
    private Reminder? showing;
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
    internal int SelectedMinutes { get; set; } = 25;
    internal bool PreferencesFailed => prefsFailed;
    private Session[]? countedHistory;
    private DateTime countedDay;
    private TimeZoneInfo? countedZone;
    private long minutes;
    internal long TodayMinutes
    {
        get
        {
            var now = clock.Read().Wall;
            var zone = TimeZoneInfo.Local;
            var date = TimeZoneInfo.ConvertTime(now,zone).Date;
            if (countedHistory != Engine.Data.History || countedDay != date || countedZone != zone)
            {
                countedHistory = Engine.Data.History;
                countedDay = date;
                countedZone = zone;
                minutes = DailyFocus.SavedSeconds(Engine.Data,now,zone) / 60;
            }
            return minutes;
        }
    }

    internal Garden(string directory, bool shell = true, IClock? clock = null)
    {
        this.directory = directory;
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
                if (card?.IsVisible == true && card.IsShortcut == shortcut) card.Dismiss();
                else Card.Open(shortcut ? Sheet.Shortcut : Sheet.Home,TrayBounds());
            };
        }
        bubble = new Bubble(() => Card.Open(Sheet.Home,Companion.Bounds));
        Reminders = new ReminderCenter(directory,shell);
        lastUnread = Reminders.Book.Unread;
        Reminders.Changed += OnReminders;
        Companion.Clicked += target => { if (target == Target.Cup) Peek(); else Pet(); };
        Companion.RightClicked += () => Card.Open(Sheet.Desktop,Companion.Bounds);
        Companion.Moved += position =>
        {
            Prefs = Prefs with { Position = position };
            SavePreferences();
            bubble.Dismiss();
            reminderTip?.Dismiss();
            Refresh();
        };
        Companion.DisplayChange += () => Dispatcher.CurrentDispatcher.BeginInvoke(() =>
        {
            if (Quitting) return;
            Companion.Apply(Prefs);
            bubble.Dismiss();
            reminderTip?.Dismiss();
            Refresh();
        });
        animation.Tick += (_,_) =>
        {
            frame = (frame + 1) % 6;
            Paint(Engine.View());
        };
        timer.Tick += (_,_) => Refresh();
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

    private string Caption(Snapshot v) => Label(v) + (v.Remaining is int s ? " · " + Duration(s) : "");

    internal string TrayCaption(Snapshot v)
    {
        int count = Reminders.Book.Unread;
        return L("时景","Focus Garden") + " · " + Caption(v) +
            (count == 0 ? "" : L($" · {count} 条任务提醒",$" · {count} task alerts"));
    }

    private void OnReminders(Reminder? alert)
    {
        if (Quitting) return;
        int unread = Reminders.Book.Unread;
        if (lastUnread != unread)
        {
            var view = Engine.View();
            tray?.Update(TrayCaption(view),view);
        }
        if (card?.IsVisible == true && (lastUnread != unread ||
            card.Page is Sheet.Reminders or Sheet.Sources or Sheet.Watch)) card.Refresh(Engine.View());
        lastUnread = unread;
        if (showing != null && !Array.Exists(Reminders.Book.Rows,r => r.Unread && r.Signal == showing.Signal))
        {
            reminderTip?.Dismiss();
            showing = null;
        }
        if (alert == null || Prefs.Hidden || Prefs.Through || bubble.IsVisible || card?.IsVisible == true) return;
        if (ReminderVisible && showing != null && showing.Priority <= alert.Priority) return;
        var message = alert.Signal.Phase switch
        {
            TurnPhase.Waiting => L("有任务等你确认","A task needs your input"),
            TurnPhase.Failed => L("有任务失败了","A task failed"),
            TurnPhase.Interrupted => L("有任务中断了","A task was interrupted"),
            _ => L("有任务完成了","A task finished")
        };
        reminderTip ??= new Bubble(() => Card.Open(Sheet.Reminders,Companion.Bounds)) { Title="时景 · Task alerts" };
        showing = alert;
        reminderTip.Say(message,Companion.Bounds,5);
        ReminderPopups++;
    }

    private void Paint(Snapshot v)
    {
        var pose = Environment.TickCount64 < petUntil && v.Pose != Pose.Due ? Pose.Pet : v.Pose;
        Current = new Picture(pose,v.Marks,Prefs.ReducedMotion ? 0 : frame);
        Companion.Paint(Current);
    }

    internal void Refresh()
    {
        Engine.Tick();
        var v = Engine.View();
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
        animation.IsEnabled = !Prefs.Hidden && !Prefs.ReducedMotion;
        timer.IsEnabled = (v.Active != null && !v.Active.Paused && !(v.Pose == Pose.Due && v.SaveFailed))
            || v.Saved != null || Environment.TickCount64 < petUntil || card is { IsVisible:true, Page:Sheet.Home };
    }

    private void Say(string text,int seconds)
    {
        reminderTip?.Dismiss();
        if (!Prefs.Hidden && !Prefs.Through) bubble.Say(text,Companion.Bounds,seconds);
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

    internal string CupText(Snapshot v) => v.Active == null && CanStart && !v.SaveFailed
        ? L($"开始专注 {SelectedMinutes} 分钟",$"Focus for {SelectedMinutes} min") : Caption(v);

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
        reminderTip?.Dismiss();
        Companion.Apply(Prefs);
        Refresh();
    }

    internal void Quit()
    {
        Quitting = true;
        Application.Current.Shutdown();
    }

    public void Dispose()
    {
        Quitting = true;
        animation.Stop();
        timer.Stop();
        Reminders.Dispose();
        Engine.Tick(true);
        tray?.Dispose();
        Companion.Dispose();
    }
}
