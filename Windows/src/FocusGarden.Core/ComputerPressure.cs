namespace FocusGarden.Core;

// Windows reports cumulative times. Kernel includes idle time.
public readonly record struct CpuTimes(ulong Idle, ulong Kernel, ulong User)
{
    public double? UsageSince(CpuTimes previous)
    {
        if (Idle < previous.Idle || Kernel < previous.Kernel || User < previous.User) return null;
        double total = (double)(Kernel - previous.Kernel) + (User - previous.User);
        ulong idle = Idle - previous.Idle;
        return total > 0 && idle <= total ? 100 * ((total - idle) / total) : null;
    }
}

public readonly record struct CareReading(CpuTimes? Cpu, double? MemoryPercent, double? DiskFreeGiB);
public enum CareMessage { None, Busy, Recovered }
public enum PressureReason { None, Memory, Processor, Disk }

public readonly record struct CareEvent(long Tick,DateTimeOffset At,PressureReason Reason);

// No raw readings, application identifiers or disk writes. Record only a
// change into sustained pressure or back to the recovered state.
public sealed class CareEvents
{
    private readonly List<CareEvent> events=[];
    public IReadOnlyList<CareEvent> All => events;
    public void Observe(long tick,DateTimeOffset wall,bool wasBusy,bool busy,PressureReason reason)
    {
        events.RemoveAll(e => tick < e.Tick || tick-e.Tick >= 86_400_000);
        if (wasBusy==busy) return;
        events.Insert(0,new CareEvent(tick,wall,busy ? reason : PressureReason.None));
        if (events.Count>20) events.RemoveAt(20);
    }

    public void Clear() => events.Clear();
}

/// One in-memory episode. All times are monotonic milliseconds. A disk value
/// cached between checks is for display only and cannot supply a second vote.
public sealed class ComputerPressure
{
    private const long Minute = 60_000;
    private const long MaxGap = 25_000;
    private CpuTimes? previous;
    private long? last, lastDisk, memorySince, diskSince, settlingSince, lastBubble, recoveredAt;
    private int cpuIntervals;
    private bool memoryBusy, cpuBusy, diskBusy, pending, dismissed;

    public double? CpuPercent { get; private set; }
    public double? MemoryPercent { get; private set; }
    public double? DiskFreeGiB { get; private set; }
    public bool Sampled => last != null;
    public bool Fresh(long now) => Sampled && !Gap(now);
    public bool Busy => memoryBusy || cpuBusy || diskBusy;
    public bool Settling => settlingSince != null;
    public bool Checking => memorySince != null || cpuIntervals > 0 || diskSince != null;
    public bool Incomplete => CpuPercent == null || MemoryPercent == null || DiskFreeGiB == null;
    public bool ShowOnHome => Busy && !dismissed;
    public bool NotifyOnRecovery { get; set; }
    private bool MemoryTight => memoryBusy && MemoryPercent > 85;
    private bool CpuTight => cpuBusy && CpuPercent >= 75;
    private bool DiskTight => diskBusy && DiskFreeGiB < 15;
    public PressureReason Reason => MemoryTight ? PressureReason.Memory :
        CpuTight ? PressureReason.Processor : DiskTight ? PressureReason.Disk : PressureReason.None;

    public IEnumerable<PressureReason> Symptoms()
    {
        if (MemoryTight) yield return PressureReason.Memory;
        if (CpuTight) yield return PressureReason.Processor;
        if (DiskTight) yield return PressureReason.Disk;
    }

    private bool Gap(long now) => last is long at && (now < at || now - at > MaxGap);
    public bool NeedsDisk(long now) => lastDisk == null || Gap(now) ||
        now - lastDisk >= (diskSince != null || diskBusy ? Minute : 5 * Minute);

    public void Observe(CareReading input, long now, bool checkedDisk)
    {
        if (Gap(now))
        {
            // Sleep, a stalled reader or a clock discontinuity is not recovery.
            previous = null;
            cpuIntervals = 0;
            last = lastDisk = memorySince = diskSince = settlingSince = recoveredAt = null;
            DiskFreeGiB = null;
            ClearEpisode();
        }
        if (last != null && now - last < 12_000) return;
        last = now;
        bool wasBusy = Busy;
        CpuPercent = previous is { } old ? input.Cpu?.UsageSince(old) : null;
        previous = input.Cpu;
        if (CpuPercent > 90) cpuIntervals = Math.Min(6,cpuIntervals+1);
        else cpuIntervals = 0;
        if (cpuIntervals == 6) cpuBusy = true;

        MemoryPercent = input.MemoryPercent is >= 0 and <= 100 ? input.MemoryPercent : null;
        if (MemoryPercent >= 90) memorySince ??= now;
        else memorySince = null;
        if (now - memorySince >= Minute) memoryBusy = true;

        if (checkedDisk)
        {
            lastDisk = now;
            DiskFreeGiB = input.DiskFreeGiB is >= 0 and < double.PositiveInfinity ? input.DiskFreeGiB : null;
            if (DiskFreeGiB < 10) diskSince ??= now;
            else diskSince = null;
            if (now - diskSince >= Minute) diskBusy = true;
        }

        if (Checking || Busy || now - recoveredAt > 2 * Minute) recoveredAt = null;
        if (!Busy) return;
        if (!wasBusy) pending = lastBubble == null || now - lastBubble >= 15 * Minute;

        // Latch every contributing metric. A rebound, a missing observation
        // or pressure on another resource breaks the whole settling minute.
        if (Checking || memoryBusy && !(MemoryPercent <= 85) ||
            cpuBusy && !(CpuPercent < 75) || diskBusy && !(DiskFreeGiB >= 15))
        {
            settlingSince = null;
            return;
        }
        settlingSince ??= now;
        if (now - settlingSince < Minute || diskBusy && lastDisk < settlingSince + Minute) return;
        if (NotifyOnRecovery) recoveredAt = now;
        ClearEpisode();
    }

    private void ClearEpisode()
    {
        memoryBusy = cpuBusy = diskBusy = pending = dismissed = NotifyOnRecovery = false;
        settlingSince = null;
    }

    public void Dismiss()
    {
        pending = false;
        dismissed = Busy;
        recoveredAt = null;
    }

    // Called only when a bubble can actually be shown. A blocked notification
    // never consumes the cooldown or outlives the condition it describes.
    public CareMessage Pending => pending && !Settling && Reason != PressureReason.None
        ? CareMessage.Busy : recoveredAt != null ? CareMessage.Recovered : CareMessage.None;

    public CareMessage TakeMessage()
    {
        var message = Pending;
        if (message == CareMessage.Busy) { pending = false; lastBubble = last; }
        if (message == CareMessage.Recovered) recoveredAt = null;
        return message;
    }
}
