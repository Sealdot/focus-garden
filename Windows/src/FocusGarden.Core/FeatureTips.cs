namespace FocusGarden.Core;

public enum Feature { Care, Alerts, Gate }
public sealed record FeatureTips(bool Enabled=false, long? Last=null, long CareAfter=0, long AlertsAfter=0, long GateAfter=0)
{
    public long After(Feature tip) => tip switch { Feature.Care => CareAfter, Feature.Alerts => AlertsAfter, _ => GateAfter };
    public bool Hidden(Feature tip) => After(tip) == long.MaxValue;
    private FeatureTips Change(Feature tip,long value) => tip switch
    {
        Feature.Care => this with { CareAfter=value },
        Feature.Alerts => this with { AlertsAfter=value },
        _ => this with { GateAfter=value }
    };
    public FeatureTips Hide(Feature tip) => Change(tip,long.MaxValue);
    public FeatureTips Restore(Feature tip) => Change(tip,0);
    public FeatureTips Seen(Feature tip,long now,bool later=false) =>
        Change(tip,now+(later ? 7 : 21)*86400) with { Last=now };

    // Unix seconds survive app restarts. A clock rollback never shortens a cooldown.
    public Feature? Choose(long now,long uptimeSeconds,uint idleMs,bool quiet,IEnumerable<Feature> candidates)
    {
        if (!Enabled || quiet || uptimeSeconds < 180 || idleMs is < 8000 or > 120000 ||
            Last is long last && (last > now || now-last < 72*3600)) return null;
        foreach (var tip in candidates)
            if (now >= After(tip)) return tip;
        return null;
    }
}

public sealed partial record ReminderBook
{
    public FeatureTips Suggestions => Tips ?? new();

    public ReminderBook AdjustChoices(ReminderBook before)
    {
        var next = ComputerCare ? this : this with { Coordinate=false };
        var tips = next.Suggestions;
        if (before.ComputerCare && !ComputerCare) tips = tips.Hide(Feature.Care);
        if (before.Coordinate && !next.Coordinate) tips = tips.Hide(Feature.Gate);
        if (before.Codex && !Codex || before.Script && !Script) tips = tips.Hide(Feature.Alerts);
        return tips == next.Suggestions ? next : next with { Tips=tips };
    }
}
