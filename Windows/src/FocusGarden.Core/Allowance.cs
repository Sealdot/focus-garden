using System.Text.Json;
using System.Text.Json.Serialization;

namespace FocusGarden.Core;

public enum AllowanceKind { None, Low, Empty, Reset }

// Positive keys are window lengths in minutes. Keep anonymous slots distinct
// when Codex omits a duration. Reset instants use Unix seconds, not turn ms.
public sealed record QuotaWindow(int Key, int Left, long? ResetsAt)
{
    public bool Valid => Key >= -1 && Left is >= 0 and <= 100 &&
        (ResetsAt is null or > 0 and <= 253402300799);

    public const string Request =
        """{"id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}""";

    public static QuotaWindow[] Decode(JsonElement response)
    {
        if (response.ValueKind != JsonValueKind.Object || response.TryGetProperty("error",out _) ||
            !response.TryGetProperty("result",out var result) || result.ValueKind != JsonValueKind.Object ||
            !result.TryGetProperty("rateLimits",out var limits) || limits.ValueKind != JsonValueKind.Object)
            throw new JsonException("No rate limits");
        var windows = new List<QuotaWindow>();
        foreach (var (name,slot) in new[] { ("primary",0), ("secondary",-1) })
        {
            if (!limits.TryGetProperty(name,out var item) || item.ValueKind == JsonValueKind.Null) continue;
            if (item.ValueKind != JsonValueKind.Object || !item.TryGetProperty("usedPercent",out var used) ||
                used.ValueKind != JsonValueKind.Number || !used.TryGetInt32(out var percent) || percent is < 0 or > 100)
                throw new JsonException("Invalid percentage");
            int key = slot;
            if (item.TryGetProperty("windowDurationMins",out var duration) && duration.ValueKind != JsonValueKind.Null &&
                (duration.ValueKind != JsonValueKind.Number || !duration.TryGetInt32(out key) || key < 1))
                throw new JsonException("Invalid duration");
            long? resets = null;
            if (item.TryGetProperty("resetsAt",out var time) && time.ValueKind != JsonValueKind.Null)
            {
                if (time.ValueKind != JsonValueKind.Number || !time.TryGetInt64(out long epoch))
                    throw new JsonException("Invalid reset");
                resets = epoch;
            }
            var sample = new QuotaWindow(key,100-percent,resets);
            if (!sample.Valid || windows.Any(w => w.Key == key)) throw new JsonException("Invalid window");
            windows.Add(sample);
        }
        return windows.Count > 0 ? windows.ToArray() : throw new JsonException("No windows");
    }
}

public sealed record Allowance(QuotaWindow Window, AllowanceKind Kind, Guid Id, bool Unread, bool Spent, bool Missing = false)
{
    public bool Valid => Window is { Valid:true } && Enum.IsDefined(Kind) &&
        (Kind == AllowanceKind.None ? !Unread && Id == Guid.Empty : Id != Guid.Empty);

    public static Allowance Observe(Allowance? old, QuotaWindow next, long now)
    {
        // A predicted time passing is insufficient. Require a later window
        // and a measured increase before announcing a reset.
        bool rollover = old?.Window.ResetsAt is long was && was <= now &&
            next.ResetsAt is long future && future > now && next.Left > old.Window.Left;
        bool low = next.Left <= 15;
        bool newLow = low && (old == null || old.Window.Left > 15 || rollover);
        bool spent = !newLow && low && old?.Spent == true;
        var kind = next.Left == 0 ? AllowanceKind.Empty :
            low ? AllowanceKind.Low : rollover || old?.Kind == AllowanceKind.Reset
                ? AllowanceKind.Reset : AllowanceKind.None;
        bool changed = newLow || rollover || (next.Left == 0 && !spent);
        if (changed) return new(next,kind,Guid.NewGuid(),true,next.Left == 0);
        if (old != null && old.Kind == kind) return old with { Window=next, Missing=false };
        // A correction such as 0 → 1 → 0 is not a second exhaustion.
        return new(next,AllowanceKind.None,Guid.Empty,false,spent);
    }
}

// Compare the event, not its current text, list position or unread count.
// A waiting turn may finish and a quota slot may roll over during a click.
public sealed record Notice(Reminder? Task, Allowance? Limit)
{
    public bool Protected => Task?.Protected == true;
    public bool CanAcknowledge => !Protected && Task?.Signal.Phase is TurnPhase.Failed or TurnPhase.Interrupted;
    public bool ReadOnHide => Task?.Ordinary == true || Limit?.Kind is AllowanceKind.Low or AllowanceKind.Reset;
    public int Priority => Task?.Priority switch
    {
        0 => 0, 1 => 1, 2 => Task.Ordinary ? 4 : 3,
        _ => Limit?.Kind == AllowanceKind.Empty ? 2 : 5
    };
    public bool Matches(Notice? other) => other != null && (Task != null ?
        Task.Signal == other.Task?.Signal : Limit != null && Limit.Id == other.Limit?.Id);
}

public sealed partial record ReminderBook
{
    [JsonIgnore]
    public IEnumerable<Notice> Notices => Inbox.Select(r => new Notice(r,null))
        .Concat((Limits ?? []).Where(q => q.Unread).Select(q => new Notice(null,q)))
        .OrderBy(n => n.Priority);

    public ReminderBook WithQuota(bool enabled) => this with { Quota=enabled, Limits=enabled ? Limits : null };

    public ReminderBook ObserveQuota(QuotaWindow[] windows,long now)
    {
        if (!Quota) return this;
        if (windows.Length is < 1 or > 2 || windows.Any(w => !w.Valid) ||
            windows.DistinctBy(w => w.Key).Count() != windows.Length) throw new JsonException("Invalid quota");
        var previous = Limits ?? [];
        var states = windows.Select(w => Allowance.Observe(previous.FirstOrDefault(q => q.Window.Key == w.Key),w,now))
            .ToArray();
        // A temporarily omitted second window is not a reset or a reason to
        // forget an acknowledgement. Retain the last reading, labelled stale.
        if (states.Length == 1 && previous.Length == 2 && previous.Any(q => q.Window.Key == states[0].Window.Key))
        {
            var absent = previous.Single(q => q.Window.Key != states[0].Window.Key);
            states = [states[0], absent with { Missing=true }];
        }
        return previous.SequenceEqual(states) ? this : this with { Limits=states };
    }

    public ReminderBook MarkRead(Notice note,bool explicitAction = false)
    {
        var current = Notices.FirstOrDefault(n => n.Matches(note));
        if (current == null || current.Protected && !explicitAction) return this;
        if (current.Task != null) return Read(current.Task.Signal.Id);
        return this with { Limits=Limits!.Select(q => q.Id == current.Limit!.Id ? q with { Unread=false } : q).ToArray() };
    }

    public ReminderBook ReadVisible(IEnumerable<Notice> displayed)
    {
        var book = this;
        foreach (var note in displayed.Where(n => n.ReadOnHide)) book = book.MarkRead(note);
        return book;
    }
}
