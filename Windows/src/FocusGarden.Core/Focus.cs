namespace FocusGarden.Core;

public readonly record struct Sample(Guid Boot, long Ticks, DateTimeOffset Wall);
public interface IClock { Sample Read(); }
public record Pause(long From, long? To);
public enum TimerKind { Countdown, CountUp, Break }
public enum FocusFeedback { None, Done, Progress, Interrupted }
public record Session(Guid Id, DateTimeOffset Started, int Seconds, string Task, string Note,
    Sample Anchor, long LogicalTicks, Pause[] Pauses, bool CheckClock = false,
    DateTimeOffset? Ended = null, int? Recorded = null, bool Completed = false, Guid? TodoId = null,
    TimerKind Kind = TimerKind.Countdown, string? Result = null, FocusFeedback Feedback = FocusFeedback.None)
{
    public bool Paused => Pauses.LastOrDefault() is { To: null };
    public long Duration => Seconds * TimeSpan.TicksPerSecond;
    public long ActiveTicks => LogicalTicks - Pauses.Sum(p => (p.To ?? LogicalTicks) - p.From);

    public Session At(Sample now)
    {
        // Wall time only labels the start. Never credit an unverifiable interval.
        if (now.Boot != Anchor.Boot || now.Ticks < Anchor.Ticks)
            return (Paused ? this : PauseHere()) with { Anchor = now, CheckClock = true };
        long delta = now.Ticks - Anchor.Ticks;
        if (!Paused) delta = Math.Min(delta, Duration - ActiveTicks);
        return this with { Anchor = now, LogicalTicks = LogicalTicks + delta };
    }

    public Session PauseHere() => this with { Pauses = [..Pauses, new Pause(LogicalTicks, null)] };
    public Session ClosePause() => !Paused ? this : this with
    {
        Pauses = [..Pauses[..^1], Pauses[^1] with { To = LogicalTicks }], CheckClock = false
    };
}

public record Library(Session? Active, Session[] History)
{
    public static Library Empty => new(null, []);
}
public interface ILibrary
{
    Library Load();
    void Write(Library data);
}

public record Snapshot(Pose Pose, int? Remaining, int Marks, Session? Active, Session? Saved, bool SaveFailed)
{
    public long? DisplaySeconds => Active is { Kind:TimerKind.CountUp } s
        ? s.ActiveTicks / TimeSpan.TicksPerSecond : Remaining;
}

/// Only the dispatcher mutates this object. Transient responses are never replayed on launch.
public sealed class Focus
{
    private readonly IClock clock;
    private readonly ILibrary store;
    private Library data;
    private Session? pendingEnd, response;
    private long responseUntil;
    private bool failed;
    public Library Data => data;

    public Focus(IClock clock, ILibrary store)
    {
        this.clock = clock;
        this.store = store;
        data = store.Load();
        Tick();
    }

    public Snapshot View()
    {
        var now = clock.Read();
        if (data.Active is not { } a)
        {
            var saved = now.Ticks < responseUntil ? response : null;
            bool growth = saved is { Completed:true, Kind:TimerKind.Countdown };
            return new(saved is null ? Pose.Waiting : growth ? Pose.Growth : Pose.Finished,
                null, growth ? 4 : 0, null, saved, failed);
        }
        var s = pendingEnd ?? a.At(now);
        long left = s.Duration - s.ActiveTicks;
        int remaining = (int)((left + TimeSpan.TicksPerSecond - 1) / TimeSpan.TicksPerSecond);
        var pose = left == 0 || pendingEnd != null ? Pose.Due : s.Paused ? Pose.Paused :
            left <= Math.Max(30 * TimeSpan.TicksPerSecond, s.Duration / 10) ? Pose.Focus : Pose.Working;
        return new(pose, s.Kind==TimerKind.CountUp ? null : remaining,
            s.Kind==TimerKind.Countdown ? (int)Math.Min(3, s.ActiveTicks * 4 / s.Duration) : 0, s, null, failed);
    }

    public bool Start(int minutes = 25, string task = "", Guid? todoId = null, TimerKind kind = TimerKind.Countdown)
    {
        if (data.Active != null || !Enum.IsDefined(kind) || minutes is < 1 or > 1440) return false;
        if (kind==TimerKind.CountUp) minutes=1440;
        if (kind==TimerKind.Break) { task=""; todoId=null; }
        var now = clock.Read();
        var s = new Session(Guid.NewGuid(), now.Wall, minutes * 60, task.Trim(), "", now, 0, [],TodoId:todoId,Kind:kind);
        response = null;
        return Save(data with { Active = s });
    }

    public void TogglePause()
    {
        if (data.Active is not { } a || pendingEnd != null) return;
        var s = a.At(clock.Read());
        if (s.ActiveTicks == s.Duration) { Finish(s); return; }
        var next = data with { Active = s.Paused ? s.ClosePause() : s.PauseHere() };
        // Keep the user's requested pause in memory even when the disk is full.
        if (!Save(next)) data = next;
    }

    public void DiscardFailedStart()
    {
        if (data.Active == null) failed = false;
    }

    // The title must be typed here. Never copy the linked to-do or edit a settled session.
    public bool AddTitle(Guid id,string text)
    {
        if (failed || pendingEnd!=null || data.Active is not { Task:"" } a || a.Id!=id ||
            a.Kind==TimerKind.Break || string.IsNullOrWhiteSpace(text) || text.Length>160 ||
            text.Any(char.IsControl) || Conversation.Bytes(text)<0) return false;
        var current=a.At(clock.Read());
        if (current.ActiveTicks>=current.Duration) return false;
        var next=data with { Active=current with { Task=text.Trim() } };
        try { store.Write(next); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
        data=next;
        return true;
    }

    public void WriteNote(string text)
    {
        if (data.Active is not { } a || a.Kind==TimerKind.Break || pendingEnd != null || a.Note == text) return;
        data = data with { Active = a with { Note = text } };
        if (!failed) Save(data with { Active = data.Active!.At(clock.Read()) });
    }

    // A failed manual save freezes the exact cut-off, even while the UI is hidden.
    public void EndEarly()
    {
        if (data.Active is { } a && pendingEnd == null) Finish(a.At(clock.Read()));
    }

    public void Tick(bool checkpoint = false)
    {
        if (data.Active is not { } a || failed) return;
        var s = a.At(clock.Read());
        if (s.ActiveTicks >= s.Duration) Finish(s);
        else if (checkpoint || s.CheckClock != a.CheckClock ||
            (!s.Paused && s.LogicalTicks - a.LogicalTicks >= 15 * TimeSpan.TicksPerSecond))
            Save(data with { Active = s });
    }

    public void Retry()
    {
        if (!failed) return;
        if (pendingEnd != null) { Finish(pendingEnd); return; }
        if (data.Active is not { } a) { failed = false; return; }
        var s = a.At(clock.Read());
        if (s.ActiveTicks == s.Duration) Finish(s);
        else Save(data with { Active = s });
    }

    private void Finish(Session s)
    {
        var end = s.ClosePause() with
        {
            Ended = s.Started.AddTicks(s.LogicalTicks),
            Completed = s.ActiveTicks == s.Duration,
            Recorded = (int)(s.ActiveTicks / TimeSpan.TicksPerSecond)
        };
        pendingEnd = s;
        var history = s.Kind==TimerKind.Break || data.History.Any(x => x.Id == s.Id)
            ? data.History : [..data.History, end];
        if (!Save(new Library(null, history))) return;
        pendingEnd = null;
        response = end;
        responseUntil = clock.Read().Ticks + 6 * TimeSpan.TicksPerSecond;
    }

    public bool SetResult(Guid id, string result, FocusFeedback? feedback=null)
    {
        if (result.Length>320 || feedback is { } f && !Enum.IsDefined(f)) return false;
        string? value = string.IsNullOrWhiteSpace(result) ? null : result.Trim();
        return EditRecord(id, s => s with { Result=value, Feedback=feedback ?? s.Feedback });
    }

    // Existing links can also originate in todos.json via "Next step".
    public bool Link(Guid id, TodoList list, Guid todo)
    {
        if (list.ById(todo) is not { Done:false }) return false;
        return EditRecord(id, s => s.TodoId==null && list.ForSession(s)==null ? s with { TodoId=todo } : null);
    }

    private bool EditRecord(Guid id, Func<Session,Session?> change)
    {
        // Never retry or settle an active timer as a side effect of editing history.
        if (failed || pendingEnd!=null) return false;
        var at=Array.FindIndex(data.History,s => s.Id==id);
        if (at<0 || change(data.History[at]) is not { } updated) return false;
        if (updated==data.History[at]) return true;
        var history=(Session[])data.History.Clone();
        history[at]=updated;
        var candidate=data with { History=history };
        try { store.Write(candidate); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
        data=candidate;
        if (response?.Id==id) response=updated;
        return true;
    }

    private bool Save(Library candidate)
    {
        try
        {
            store.Write(candidate);
            data = candidate;
            failed = false;
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            failed = true;
            return false;
        }
    }
}
