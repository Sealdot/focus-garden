using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal sealed partial class Garden
{
    internal GateHost Gate { get; }
    internal Bubble? GateTip { get; private set; }
    internal Bubble? Suggestion { get; private set; }
    private Guid? lastProposed;
    private readonly bool automaticTips;
    private readonly DispatcherTimer suggestionTimer = new() { Interval=TimeSpan.FromMinutes(1) };
    private long tipsSince;
    private Feature? suggested;

    private void UpdateExtras()
    {
        UpdateNewsTimer();
        var book = Reminders.Book;
        Gate.Enable(book.Coordinate && Care.Running && !suspended && !Quitting);
        bool enabled = book.Suggestions.Enabled && !suspended;
        if (enabled && !suggestionTimer.IsEnabled) tipsSince = PcReadings.Now;
        suggestionTimer.IsEnabled = automaticTips && enabled;
        if (!enabled || book.Unread != 0 || Reminders.WriteFailed || suggested is { } tip &&
            (book.Suggestions.Hidden(tip) || !Choices(1200).Contains(tip))) Suggestion?.Dismiss();
    }

    private long mutedUntil;
    internal bool AlertsPaused
    {
        get
        {
            if (PcReadings.Now>=mutedUntil) mutedUntil=0;
            return mutedUntil!=0;
        }
    }

    internal void ToggleQuiet()
    {
        mutedUntil=AlertsPaused ? 0 : PcReadings.Now+30*60_000;
        CancelInvite();
        HideReminder();
        Refresh();
    }

    private bool Quiet => Quitting || suspended || Muted || Prefs.Hidden || Prefs.Through || !Companion.Visible ||
        card?.IsVisible == true || bubble.IsVisible || ReminderVisible || CareTip?.IsVisible == true ||
        Engine.View().Active != null || Reminders.Book.Unread != 0 || Reminders.Unreadable || Reminders.WriteFailed;

    private void OnGate()
    {
        if (Quitting) return;
        var plan = Gate.Plan;
        if (!plan.Enabled || !plan.NeedsDecision) GateTip?.Dismiss();
        if (plan.NeedsDecision) { Suggestion?.Dismiss(); NewsTip?.Dismiss(); }
        var view = Engine.View();
        tray?.Update(TrayCaption(view),view);
        if (card?.IsVisible == true) card.Refresh(view);
        var next = plan.Jobs.FirstOrDefault(j => j.Waiting && !plan.Allowed(j));
        if (next == null || lastProposed == next.Id || Quiet || GateTip?.IsVisible == true ||
            Care.State.Busy || !canNotify()) return;
        lastProposed = next.Id;
        GateTip ??= new Bubble(() => Card.Open(Sheet.Gate,Companion.Bounds,tray!=null),() => {})
            { Title="时景 · Work queue" };
        GateTip.Say(L("有重任务在等你查看","A job is waiting for review"),Companion.Bounds,6,
            L("收起，继续等待","Dismiss and keep waiting"));
    }

    private IEnumerable<Feature> Choices(long uptime)
    {
        var book = Reminders.Book;
        bool waiting = book.Open.Any();
        if (!book.ComputerCare && (waiting || uptime >= 1200)) yield return Feature.Care;
        if (!book.Codex && !book.Script && Engine.Data.History.Length >= 2) yield return Feature.Alerts;
        if (book.ComputerCare && !book.Coordinate && book.Script && waiting) yield return Feature.Gate;
    }

    private void ConsiderTip()
    {
        long uptime = (PcReadings.Now-tipsSince)/1000;
        if (uptime < 180 || Quiet || !Choices(uptime).Any()) return;
        Suggest(DateTimeOffset.UtcNow.ToUnixTimeSeconds(),uptime,PcReadings.IdleMilliseconds());
    }

    internal void Suggest(long now,long uptime,uint idle)
    {
        var book = Reminders.Book;
        bool quiet = Quiet || Gate.Plan.Jobs.Any(j => j.Waiting || j.Uncertain ||
            j.Phase is WorkPhase.Issued or WorkPhase.Running) || Care.State.Busy ||
            GateTip?.IsVisible == true || Suggestion?.IsVisible == true || NewsTip?.IsVisible == true;
        if (book.Suggestions.Choose(now,uptime,idle,quiet,Choices(uptime)) is not { } tip || !canNotify()) return;
        var schedule = book.Suggestions.Seen(tip,now);
        if (!Reminders.Change(book with { Tips=schedule })) return;
        suggested = tip;
        void Explore()
        {
            Suggestion!.Dismiss();
            var page = tip switch { Feature.Care => Sheet.Care, Feature.Alerts => Sheet.Reminders, _ => Sheet.Gate };
            Card.Open(page,Companion.Bounds,tray!=null);
        }
        var b = new Bubble(Explore,() => {}) { Title="时景 · Feature tips" };
        Suggestion?.Close();
        Suggestion = b;
        b.TipOptions.Visibility = Visibility.Visible;
        b.TipOptions.Width = 274;
        b.ExploreTip.Content = L("去看看","Take a look");
        b.LaterTip.Content = L("稍后","Later");
        b.HideTip.Content = L("不再提","Don’t suggest");
        b.ExploreTip.Click += (_,_) => Explore();
        void Save(bool later)
        {
            b.Dismiss();
            var current = Reminders.Book;
            Reminders.Change(current with { Tips=later ? current.Suggestions.Seen(tip,now,true) :
                current.Suggestions.Hide(tip) });
        }
        b.LaterTip.Click += (_,_) => Save(true);
        b.HideTip.Click += (_,_) => Save(false);
        string text = tip switch
        {
            Feature.Care => L("要我照看电脑吗？持续繁忙时我会减少动画。","Want me to reduce motion when your PC gets busy?"),
            Feature.Alerts => L("等任务时，想让我在需要确认时提醒你吗？","Want a heads-up when a task needs your input?"),
            _ => L("想让接入的重任务错开忙碌时段吗？","Want connected jobs to wait for a quieter moment?")
        };
        b.Say(text,Companion.Bounds,16,L("收起建议","Dismiss suggestion"));
    }
}
