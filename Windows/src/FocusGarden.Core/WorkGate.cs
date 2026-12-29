using System.Globalization;
using System.Text.RegularExpressions;

namespace FocusGarden.Core;

// Only a label and a directory fingerprint cross the local connection.
// No command, arguments, executable path, environment or working path.
public sealed record WorkScope(string Project,string Tool,string Operation,string Platform,string Configuration,string DirectoryId)
{
    public static WorkScope? Parse(string request,out int seconds)
    {
        seconds = 0;
        var f = request.Split('|');
        if (f.Length != 8 || f[0] != "FG1" ||
            !Regex.IsMatch(f[1],@"\A[A-Za-z0-9\u3400-\u9fff][A-Za-z0-9\u3400-\u9fff ._()-]{0,39}\z") ||
            f[1].Trim() != f[1] ||
            f[2] is not ("Codex" or "Devin" or "Antigravity" or "Terminal" or "PowerShell" or "VisualStudio" or "MSBuild") ||
            f[3] is not ("build" or "test" or "publish" or "pack" or "analyze") ||
            f[4] is not ("win-x64" or "win-arm64" or "win-x86" or "AnyCPU") ||
            f[5] is not ("Debug" or "Release") ||
            !Regex.IsMatch(f[6],@"\A[0-9a-f]{64}\z") ||
            !int.TryParse(f[7],NumberStyles.None,CultureInfo.InvariantCulture,out seconds) ||
            seconds is < 1 or > 3600) return null;
        return new(f[1],f[2],f[3],f[4],f[5],f[6]);
    }
}

public enum WorkPhase { Waiting, Issued, Running, Done, Failed, Returned, Expired, Lost, Checked }
public enum WorkHold { Clear, Approval, Reserved, System, Unknown, Memory, Cpu, Disk, Settling, Other, Earlier, Verify }

public sealed class WorkRequest
{
    internal WorkRequest(WorkScope scope,long now,int seconds)
    {
        Scope = scope;
        Last = now;
        Deadline = now + seconds * 1000L;
    }

    public Guid Id { get; } = Guid.NewGuid();
    public WorkScope Scope { get; }
    public WorkPhase Phase { get; internal set; }
    public bool Once { get; internal set; }
    public bool Waiting => Phase == WorkPhase.Waiting;
    public bool Uncertain { get; internal set; }
    public long Deadline { get; }
    internal long Last, OfferUntil, StartBy;
}

// The dispatcher owns this queue. A connection holds exactly one object,
// even when a different caller supplies identical metadata. Nothing is replayed.
public sealed class WorkGate
{
    private readonly List<WorkRequest> jobs = [];
    private readonly HashSet<WorkScope> today = [];
    private DateTime day;
    private long now, safeAfter;
    private DateTime local;
    public IReadOnlyList<WorkRequest> Jobs => jobs;
    public IReadOnlyCollection<WorkScope> Today => today;
    public long ReservedUntil { get; private set; }
    public WorkHold Pressure { get; private set; } = WorkHold.Unknown;
    public bool Enabled { get; private set; }
    public int Revision { get; private set; }
    public bool NeedsDecision => jobs.Any(j => j.Waiting && !Allowed(j));
    public bool Allowed(WorkRequest job) => job.Once || today.Contains(job.Scope);

    public void Enable(bool on)
    {
        if (Enabled == on) return;
        Enabled = on;
        today.Clear();
        ReservedUntil = 0;
        safeAfter = 0;
        Pressure = WorkHold.Unknown;
        foreach (var job in jobs)
        {
            if (job.Waiting) Set(job,WorkPhase.Returned);
            else if (job.Phase is WorkPhase.Issued or WorkPhase.Running) Disconnect(job);
        }
        Revision++;
    }

    public static WorkHold Inspect(ComputerPressure state,long tick,bool quiet)
    {
        if (!state.Fresh(tick)) return WorkHold.Unknown;
        if (state.Settling) return WorkHold.Settling;
        if (state.MemoryPercent >= 90 || state.Reason == PressureReason.Memory) return WorkHold.Memory;
        if (state.CpuPercent >= 90 || state.Reason == PressureReason.Processor) return WorkHold.Cpu;
        if (state.DiskFreeGiB < 10 || state.Reason == PressureReason.Disk) return WorkHold.Disk;
        if (state.Incomplete || state.Busy) return WorkHold.Unknown;
        return quiet ? WorkHold.System : WorkHold.Clear;
    }

    public void Advance(long tick,DateTime localNow,WorkHold pressure)
    {
        now = tick;
        local = localNow;
        if (pressure is WorkHold.Cpu or WorkHold.Disk or WorkHold.Memory) safeAfter = now+60_000;
        else if (pressure == WorkHold.Clear && now < safeAfter) pressure = WorkHold.Settling;
        if (day != local.Date || !Enabled)
        {
            today.Clear();
            day = local.Date;
            InvalidateOffers();
        }
        if (ReservedUntil != 0 && now >= ReservedUntil) { ReservedUntil=0; Revision++; }
        if (Pressure != pressure)
        {
            Pressure = pressure;
            InvalidateOffers();
        }
        foreach (var job in jobs)
        {
            if (job.Waiting && now >= job.Deadline) Set(job,WorkPhase.Expired);
            else if (job.Phase == WorkPhase.Issued && now >= job.StartBy ||
                (job.Waiting || job.Phase == WorkPhase.Running) && now - job.Last > 20_000)
                Disconnect(job);
        }
        if (jobs.RemoveAll(j => !j.Waiting && j.Phase is not (WorkPhase.Issued or WorkPhase.Running)
            && !j.Uncertain && now - j.Last >= 120_000) != 0) Revision++;
    }

    private void InvalidateOffers()
    {
        foreach (var job in jobs) job.OfferUntil = 0;
        Revision++;
    }

    public WorkRequest? Open(string request)
    {
        if (!Enabled || jobs.Count >= 64 || WorkScope.Parse(request,out int seconds) is not { } scope) return null;
        var job = new WorkRequest(scope,now,seconds);
        jobs.Add(job);
        Revision++;
        return job;
    }

    public bool Approve(WorkRequest job,bool forDay)
    {
        if (!Enabled || !jobs.Contains(job) || !job.Waiting || Allowed(job)) return false;
        if (forDay) today.Add(job.Scope); else job.Once = true;
        InvalidateOffers();
        return true;
    }

    public void Revoke(WorkScope scope)
    {
        if (today.Remove(scope)) InvalidateOffers();
    }

    public void Reserve(bool reserve)
    {
        if (!Enabled) return;
        ReservedUntil = reserve ? now+600_000 : 0;
        InvalidateOffers();
    }

    public void Cancel(WorkRequest job)
    {
        if (jobs.Contains(job) && job.Waiting) Set(job,WorkPhase.Returned);
    }

    public void Checked(WorkRequest job)
    {
        if (!jobs.Contains(job) || !job.Uncertain) return;
        job.Uncertain = false;
        Set(job,WorkPhase.Checked);
    }

    public WorkHold Hold(WorkRequest job)
    {
        if (!Allowed(job)) return WorkHold.Approval;
        if (ReservedUntil > now) return WorkHold.Reserved;
        if (Pressure != WorkHold.Clear) return Pressure;
        if (jobs.Any(j => j.Uncertain)) return WorkHold.Verify;
        if (jobs.Any(j => j.Phase is WorkPhase.Issued or WorkPhase.Running)) return WorkHold.Other;
        return jobs.FirstOrDefault(j => j.Waiting && Allowed(j)) == job ? WorkHold.Clear : WorkHold.Earlier;
    }

    private void Set(WorkRequest job,WorkPhase phase)
    {
        job.Phase = phase;
        job.OfferUntil = 0;
        job.Last = now;
        Revision++;
    }

    public void Disconnect(WorkRequest job)
    {
        if (!jobs.Contains(job) || !(job.Waiting || job.Phase is WorkPhase.Issued or WorkPhase.Running)) return;
        job.Uncertain = !job.Waiting;
        Revoke(job.Scope);
        Set(job,WorkPhase.Lost);
    }

    // A ready response is only an invitation to recheck. A single short
    // handoff is consumed by claim. The caller alone reports actual startup.
    public string Exchange(WorkRequest job,string action)
    {
        if (!jobs.Contains(job)) return "lost";
        if (job.Phase == WorkPhase.Returned) return "returned";
        if (job.Phase == WorkPhase.Expired) return "expired";
        if (!Enabled || job.Phase is WorkPhase.Lost or WorkPhase.Checked) return "lost";
        if (job.Waiting && action is "poll" or "claim")
        {
            job.Last = now;
            var reason = Hold(job);
            if (reason != WorkHold.Clear) { job.OfferUntil = 0; return "wait|"+reason; }
            if (action == "poll")
            {
                job.OfferUntil = now+7_000;
                return "ready";
            }
            if (now >= job.OfferUntil) return "wait|Recheck";
            long lease = Math.Min(7000,job.Deadline-now);
            if (!job.Once) lease = Math.Min(lease,(long)(day.AddDays(1)-local).TotalMilliseconds);
            if (lease <= 0) return "wait|Recheck";
            Set(job,WorkPhase.Issued);
            job.StartBy = now+lease;
            return "go|"+lease.ToString(CultureInfo.InvariantCulture);
        }
        if (action == "return" && (job.Waiting || job.Phase == WorkPhase.Issued))
            Set(job,WorkPhase.Returned);
        else if (action == "started" && job.Phase == WorkPhase.Issued)
            Set(job,WorkPhase.Running);
        else if (job.Phase == WorkPhase.Running && action == "pulse") job.Last = now;
        else if (job.Phase == WorkPhase.Running && action is "done" or "failed")
            Set(job,action=="done" ? WorkPhase.Done : WorkPhase.Failed);
        else return "invalid";
        return job.Phase.ToString().ToLowerInvariant();
    }
}
