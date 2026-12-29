namespace FocusGarden.Core;

public readonly record struct Sample(Guid Boot, long Ticks, DateTimeOffset Wall);
public interface IClock { Sample Read(); }
public record Pause(long From, long? To);
public record Session(Guid Id, DateTimeOffset Started, int Seconds, string Task, string Note,
    Sample Anchor, long LogicalTicks, Pause[] Pauses, bool CheckClock = false,
    DateTimeOffset? Ended = null, int? Recorded = null, bool Completed = false, Guid? TodoId = null)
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

public record Snapshot(Pose Pose, int? Remaining, int Marks, Session? Active, Session? Saved, bool SaveFailed);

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
            return new(saved is null ? Pose.Waiting : saved.Completed ? Pose.Growth : Pose.Finished,
                null, saved?.Completed == true ? 4 : 0, null, saved, failed);
        }
        var s = pendingEnd ?? a.At(now);
        long left = s.Duration - s.ActiveTicks;
        int remaining = (int)((left + TimeSpan.TicksPerSecond - 1) / TimeSpan.TicksPerSecond);
        var pose = left == 0 || pendingEnd != null ? Pose.Due : s.Paused ? Pose.Paused :
            left <= Math.Max(30 * TimeSpan.TicksPerSecond, s.Duration / 10) ? Pose.Focus : Pose.Working;
        return new(pose, remaining, (int)Math.Min(3, s.ActiveTicks * 4 / s.Duration), s, null, failed);
    }

    public bool Start(int minutes = 25, string task = "", Guid? todoId = null)
    {
        if (data.Active != null || minutes is < 1 or > 1440) return false;
        var now = clock.Read();
        var s = new Session(Guid.NewGuid(), now.Wall, minutes * 60, task.Trim(), "", now, 0, [],TodoId:todoId);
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

    public void WriteNote(string text)
    {
        if (data.Active is not { } a || pendingEnd != null || a.Note == text) return;
        data = data with { Active = a with { Note = text } };
        if (!failed) Save(data with { Active = data.Active!.At(clock.Read()) });
    }

    // The UI calls this only after confirmation. A failed attempt freezes the exact cut-off.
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
        var history = data.History.Any(x => x.Id == s.Id) ? data.History : [..data.History, end];
        if (!Save(new Library(null, history))) return;
        pendingEnd = null;
        response = end;
        responseUntil = clock.Read().Ticks + 6 * TimeSpan.TicksPerSecond;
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
