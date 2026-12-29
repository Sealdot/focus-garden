namespace FocusGarden.Core;

public readonly record struct FocusSlice(Session Session, long Seconds);

public readonly record struct PawDay(DateOnly Date, long Seconds, int Sessions)
{
    public long Prints => Seconds/1500;
    public int Stage => Seconds<300 ? 0 : Prints==0 ? 1 : (int)Math.Min(5,Prints+1);
    public int MinutesToNext => (int)((1500-Seconds%1500+59)/60);
    public bool HasRecords => Sessions>0;
}

/// Built once per saved history and local time zone. Rows retain the original session IDs.
public sealed class PawCalendar
{
    private readonly SortedList<DateOnly,List<FocusSlice>> days=new();

    public PawCalendar(Library library, TimeZoneInfo zone)
    {
        foreach (var row in DailyFocus.Recent(library))
        {
            foreach (var (date,seconds) in DailyFocus.Split(row,zone))
            {
                if (!days.TryGetValue(date,out var rows)) days.Add(date,rows=[]);
                rows.Add(row with { Seconds=seconds });
            }
        }
    }

    public IReadOnlyList<FocusSlice> Rows(DateOnly date) => days.TryGetValue(date,out var rows) ? rows : [];
    public PawDay Day(DateOnly date)
    {
        var rows=Rows(date);
        return new(date,rows.Sum(r=>r.Seconds),rows.Count);
    }

    public DateOnly? Adjacent(DateOnly date,bool forward)
    {
        int lo=0, hi=days.Count;
        while (lo<hi)
        {
            int mid=lo+(hi-lo)/2;
            var key=days.Keys[mid];
            if (key<date || forward && key==date) lo=mid+1;
            else hi=mid;
        }
        int at=forward ? lo : lo-1;
        return at>=0 && at<days.Count ? days.Keys[at] : null;
    }

    public static int Column(DateOnly date) => ((int)date.DayOfWeek+6)%7;
    public PawDay[] Week(DateOnly date)
    {
        var monday=date.AddDays(-Column(date));
        return Enumerable.Range(0,Math.Min(7,DateOnly.MaxValue.DayNumber-monday.DayNumber+1))
            .Select(i=>Day(monday.AddDays(i))).ToArray();
    }

    public PawDay[] Month(DateOnly date) => Enumerable.Range(1,DateTime.DaysInMonth(date.Year,date.Month))
        .Select(i=>Day(new DateOnly(date.Year,date.Month,i))).ToArray();
}

public static class DailyFocus
{
    public static long SavedSeconds(Library library, DateTimeOffset now, TimeZoneInfo zone) =>
        new PawCalendar(library,zone).Day(DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(now,zone).Date)).Seconds;

    public static IEnumerable<FocusSlice> Recent(Library library) =>
        library.History.Reverse().Where(s => s.Ended!=null && s.Recorded!=null && s.Kind!=TimerKind.Break)
            .DistinctBy(s => s.Id).Select(s => new FocusSlice(s,s.Recorded!.Value));

    public static IEnumerable<FocusSlice> OnDay(Library library, DateOnly date, TimeZoneInfo zone) =>
        new PawCalendar(library,zone).Rows(date);

    // Walk only active segments, so a multi-year pause costs no more than a short one.
    // Carry fractions across every pause and local midnight, never round a segment in isolation.
    internal static Dictionary<DateOnly,long> Split(FocusSlice row,TimeZoneInfo zone)
    {
        var s=row.Session;
        DateOnly Local(long ticks) => DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(s.Started.AddTicks(ticks),zone).Date);
        long EndOfDay(DateOnly date)
        {
            if (date==DateOnly.MaxValue) return s.LogicalTicks;
            var local=date.AddDays(1).ToDateTime(TimeOnly.MinValue);
            while (zone.IsInvalidTime(local)) local=local.AddMinutes(1);
            var offset=zone.IsAmbiguousTime(local) ? zone.GetAmbiguousTimeOffsets(local).Max()
                : zone.GetUtcOffset(local);
            return local.Ticks-offset.Ticks-s.Started.UtcTicks;
        }

        var totals=new Dictionary<DateOnly,long>();
        if (row.Seconds==0) totals.Add(Local(0),0);
        long cursor=0, active=0;
        void WorkUntil(long stop)
        {
            while (cursor<stop)
            {
                var date=Local(cursor);
                long end=Math.Min(stop,EndOfDay(date));
                if (end<=cursor) end=stop; // extreme date clamping at the limit of DateTime
                long before=active/TimeSpan.TicksPerSecond;
                active+=end-cursor;
                long seconds=Math.Min(row.Seconds,active/TimeSpan.TicksPerSecond)-before;
                if (seconds>0) totals[date]=totals.GetValueOrDefault(date)+seconds;
                cursor=end;
            }
        }
        foreach (var pause in s.Pauses)
        {
            WorkUntil(pause.From);
            cursor=pause.To ?? s.LogicalTicks;
        }
        WorkUntil(s.LogicalTicks);
        return totals;
    }
}
