namespace FocusGarden.Core;

public readonly record struct FocusSlice(Session Session, long Seconds);

/// The footer counts saved whole seconds. A session's pauses and the local date
/// boundary both matter, including when a machine slept past the deadline.
public static class DailyFocus
{
    public static long SavedSeconds(Library library, DateTimeOffset now, TimeZoneInfo zone) =>
        OnDay(library,DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(now,zone).Date),zone).Sum(slice=>slice.Seconds);

    public static IEnumerable<FocusSlice> Recent(Library library) =>
        library.History.Reverse().Where(s => s.Ended!=null && s.Kind!=TimerKind.Break)
            .DistinctBy(s => s.Id).Select(s => new FocusSlice(s,s.Recorded ?? 0));

    public static IEnumerable<FocusSlice> OnDay(Library library, DateOnly date, TimeZoneInfo zone)
    {
        DateTime day = date.ToDateTime(TimeOnly.MinValue);
        long Boundary(DateTime local)
        {
            local = DateTime.SpecifyKind(local,DateTimeKind.Unspecified);
            while (zone.IsInvalidTime(local)) local = local.AddMinutes(1);
            var offset = zone.IsAmbiguousTime(local) ? zone.GetAmbiguousTimeOffsets(local).Max()
                : zone.GetUtcOffset(local);
            return local.Ticks-offset.Ticks;
        }

        long start = Boundary(day), end = date==DateOnly.MaxValue ? long.MaxValue : Boundary(day.AddDays(1));
        foreach (var row in Recent(library))
        {
            var s=row.Session;
            if (s.Ended!.Value.UtcTicks < start || s.Started.UtcTicks >= end) continue;
            // Difference of cumulative seconds avoids dropping a fractional second at midnight.
            long Before(long tick)
            {
                long t = Math.Clamp(tick - s.Started.UtcTicks,0,s.LogicalTicks);
                long active = t;
                foreach (var p in s.Pauses)
                {
                    if (p.From >= t) break;
                    active -= Math.Min(p.To ?? t,t) - p.From;
                }
                return Math.Min(s.Recorded ?? 0,active / TimeSpan.TicksPerSecond);
            }
            long seconds=Before(end)-Before(start);
            if (seconds>0 || row.Seconds==0 && s.Started.UtcTicks>=start)
                yield return row with { Seconds=seconds };
        }
    }
}
