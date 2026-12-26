namespace FocusGarden.Core;

/// The footer counts saved whole seconds. A session's pauses and the local date
/// boundary both matter, including when a machine slept past the deadline.
public static class DailyFocus
{
    public static long SavedSeconds(Library library, DateTimeOffset now, TimeZoneInfo zone)
    {
        DateTime day = TimeZoneInfo.ConvertTime(now,zone).Date;
        long Boundary(DateTime local)
        {
            local = DateTime.SpecifyKind(local,DateTimeKind.Unspecified);
            while (zone.IsInvalidTime(local)) local = local.AddMinutes(1);
            var offset = zone.IsAmbiguousTime(local) ? zone.GetAmbiguousTimeOffsets(local).Max()
                : zone.GetUtcOffset(local);
            return new DateTimeOffset(local,offset).UtcTicks;
        }

        long start = Boundary(day), end = Boundary(day.AddDays(1));
        long total = 0;
        foreach (var s in library.History)
        {
            if (s.Ended == null || s.Ended.Value.UtcTicks <= start || s.Started.UtcTicks >= end) continue;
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
            total += Before(end) - Before(start);
        }
        return total;
    }
}
