using System.Text.Json;
using System.Text.Json.Serialization;

namespace FocusGarden.Core;

public enum TaskSource { Codex, Script }
public enum TurnPhase { Unconfirmed, Running, Waiting, Completed, Failed, Interrupted }

public readonly record struct RoundId(TaskSource Source, Guid Session, Guid Turn)
{
    public bool Valid => Enum.IsDefined(Source) && Session != Guid.Empty && Turn != Guid.Empty;
}

public sealed record TurnSignal(RoundId Id, TurnPhase Phase, long Started, long Changed)
{
    public bool Finished => Phase is TurnPhase.Completed or TurnPhase.Failed or TurnPhase.Interrupted;
    public bool Valid => Id.Valid && Enum.IsDefined(Phase) && Started > 0 && Changed >= Started &&
        Changed <= DateTimeOffset.MaxValue.ToUnixTimeMilliseconds();
}

public sealed record Reminder(TurnSignal Signal, bool Watch = false, string Check = "", bool Unread = false,
    [property: JsonIgnore(Condition=JsonIgnoreCondition.WhenWritingDefault)] bool RemovedFromRecent = false)
{
    public bool Protected => Check.Length > 0 || Signal.Phase == TurnPhase.Waiting;
    public bool Requested => Watch || Check.Length > 0;
    public bool Ordinary => Signal.Phase == TurnPhase.Completed && !Requested;
    public int Priority => Signal.Phase switch
    {
        TurnPhase.Waiting => 0,
        TurnPhase.Failed or TurnPhase.Interrupted => 1,
        _ => 2
    };
}

public sealed record ReminderChange(ReminderBook Book, Reminder? Alert = null);

/// One immutable row per source, session and turn. Times are UTC milliseconds.
/// A terminal result is absorbing, even if another poll delivers an older status.
public sealed partial record ReminderBook(Reminder[] Rows, bool Every = false, bool Codex = false, bool Script = false,
    long CodexFloor = 0, long ScriptFloor = 0, bool Quota = false, Allowance[]? Limits = null,
    bool ComputerCare = false, bool Coordinate = false, FeatureTips? Tips = null)
{
    public static ReminderBook Empty => new([]);
    public bool Enabled(TaskSource source) => source == TaskSource.Codex ? Codex : Script;
    public int Unread => Rows.Count(r => r.Unread) + (Limits?.Count(q => q.Unread) ?? 0);
    [JsonIgnore]
    public IEnumerable<Reminder> Inbox => Rows.Where(r => r.Unread)
        .OrderBy(r => r.Priority).ThenByDescending(r => r.Signal.Changed);
    [JsonIgnore]
    public IEnumerable<Reminder> Open => Rows.Where(r => !r.Signal.Finished && Enabled(r.Signal.Id.Source))
        .OrderBy(r => r.Priority).ThenByDescending(r => r.Signal.Changed);
    [JsonIgnore]
    public IEnumerable<IGrouping<(TaskSource Source, Guid Session),Reminder>> Recent =>
        Rows.Where(r => r.Signal.Finished && !r.RemovedFromRecent).OrderByDescending(r => r.Signal.Changed).Take(30)
            .GroupBy(r => (r.Signal.Id.Source,r.Signal.Id.Session));

    // Keep the same bounded terminal markers so a source snapshot cannot replay an old turn.
    // Never move the time floors just because a user cleared the visible list.
    public ReminderBook ClearReadTurns() => this with
    {
        Rows=Rows.Select(r=>r.Signal.Finished && !r.Unread && !r.Protected
            ? r with { RemovedFromRecent=true, Watch=false } : r).ToArray()
    };

    public static ReminderBook Load(string file)
    {
        var book = AtomicFile.Load(file,Empty);
        if (book.Rows == null || book.Rows.Any(r => r?.Signal is not { Valid:true } || r.Check == null ||
            r.Check.Length > 160 || r.RemovedFromRecent && (!r.Signal.Finished || r.Protected || r.Unread)) ||
            book.Rows.Select(r => r.Signal.Id).Distinct().Count() != book.Rows.Length)
            throw new JsonException("Invalid task reminders");
        if (book.Limits is { } limits && (!book.Quota || limits.Length > 2 || limits.Any(q => q is not { Valid:true }) ||
            limits.DistinctBy(q => q.Window.Key).Count() != limits.Length ||
            limits.Where(q => q.Unread).Select(q => q.Id).Distinct().Count() != limits.Count(q => q.Unread)))
            throw new JsonException("Invalid saved quota");
        if (book.Coordinate && !book.ComputerCare) throw new JsonException("PC care required for coordination");
        return book;
    }

    public ReminderBook Enable(TaskSource source, bool value)
    {
        var result = source == TaskSource.Codex ? this with { Codex=value } : this with { Script=value };
        if (value) return result;
        // Keep the watch for its specific turn. Stop exposing stale running states.
        return result with { Rows = Rows.Select(r => r.Signal.Id.Source == source && !r.Protected ? r with { Unread=false } : r).ToArray() };
    }

    public ReminderBook Mode(bool every) => this with
    {
        Every = every,
        Rows = every ? Rows : Rows.Select(r => r.Ordinary && r.Unread ? r with { Unread=false } : r).ToArray()
    };

    public ReminderBook Read(RoundId? id = null) => this with
    {
        Rows = Rows.Select(r => r.Unread && (id == null ? !r.Protected : r.Signal.Id == id)
            ? r with { Unread=false } : r).ToArray(),
        Limits = id != null ? Limits : Limits?.Select(q => q with { Unread=false }).ToArray()
    };

    public ReminderBook Subscribe(RoundId id, bool watch, string check)
    {
        if (!Open.Any(r => r.Signal.Id == id) || check.Length > 160) return this;
        return this with { Rows=Rows.Select(r => r.Signal.Id == id
            ? r with { Watch=watch, Check=check.Trim() } : r).ToArray() };
    }

    public ReminderChange Apply(IEnumerable<TurnSignal> events, long listenFrom)
    {
        var table = Rows.ToDictionary(r => r.Signal.Id);
        var notify = new HashSet<RoundId>();
        bool dirty = false;
        foreach (var signal in events.Where(e => e.Valid && Enabled(e.Id.Source))
            .OrderBy(e => e.Changed).ThenBy(e => e.Phase))
        {
            var id = signal.Id;
            table.TryGetValue(id,out var previous);
            long floor = id.Source == TaskSource.Codex ? CodexFloor : ScriptFloor;
            if (previous == null && signal.Changed <= floor) continue;
            if (previous != null)
            {
                var last = previous.Signal;
                if (last.Finished || last.Phase == signal.Phase || signal.Changed < last.Changed ||
                    signal.Phase == TurnPhase.Unconfirmed) continue;
                if (signal.Changed == last.Changed && !signal.Finished && last.Phase > signal.Phase) continue;
            }
            var row = (previous ?? new Reminder(signal)) with { Signal=signal };
            bool fresh = signal.Changed >= listenFrom;
            bool important = signal.Phase switch
            {
                TurnPhase.Waiting or TurnPhase.Interrupted or TurnPhase.Failed => true,
                TurnPhase.Completed => Every || row.Requested,
                _ => false
            };
            // Keep the first known start when a script submits a later state.
            if (previous != null && previous.Signal.Started < signal.Started)
                row = row with { Signal=signal with { Started=previous.Signal.Started } };
            row = row with { Unread=important && fresh };
            if (row.Unread) notify.Add(id); else notify.Remove(id);
            table[id] = row;
            dirty = true;
        }
        if (!dirty) return new(this);

        // A per-source cut-off prevents a repeated snapshot from reviving evicted rows.
        // Keep actionable unread issues even if a burst of routine jobs follows.
        long codex = CodexFloor, script = ScriptFloor;
        var retained = new List<Reminder>();
        int finished = 0;
        foreach (var row in table.Values.OrderByDescending(r => r.Signal.Changed))
        {
            if (!row.Signal.Finished || ++finished <= 30 || row.Unread && !row.Ordinary)
            {
                retained.Add(row);
                continue;
            }
            if (row.Signal.Id.Source == TaskSource.Codex) codex = Math.Max(codex,row.Signal.Changed);
            else script = Math.Max(script,row.Signal.Changed);
        }
        var book = this with { Rows=retained.ToArray(), CodexFloor=codex, ScriptFloor=script };
        return new(book,book.Inbox.FirstOrDefault(r => notify.Contains(r.Signal.Id)));
    }
}
