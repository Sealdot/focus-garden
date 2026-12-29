using FocusGarden.Core;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.Tests;

public class ComputerPressureTests
{
    [Fact]
    public void CareHistoryLimitsAndExpiryAreIndependentOfWallClock()
    {
        var log = new CareEvents();
        for (int i=0;i<26;i++)
            log.Observe(i*1000,DateTimeOffset.UnixEpoch,i%2!=0,i%2==0,PressureReason.Memory);
        Assert.Equal(20,log.All.Count);
        Assert.Equal(PressureReason.None,log.All[0].Reason);
        Assert.Equal(PressureReason.Memory,log.All[1].Reason);
        log.Observe(25_000+86_400_000,DateTimeOffset.UnixEpoch,false,false,PressureReason.None);
        Assert.Empty(log.All);
    }

    private readonly ComputerPressure state = new();
    private long now = -15_000;
    private ulong idle, kernel;

    private void Tick(int? cpu = 20, double? memory = 50, double? disk = 50, int step = 15_000)
    {
        now += step;
        idle += (ulong)(100 - (cpu ?? 0));
        kernel += 100;
        bool check = state.NeedsDisk(now);
        state.Observe(new(cpu == null ? null : new CpuTimes(idle,kernel,0),memory,check ? disk : null),now,check);
    }

    private void Repeat(int n,int? cpu = 20,double? memory = 50,double? disk = 50)
    {
        for (int i=0;i<n;i++) Tick(cpu,memory,disk);
    }

    [Fact]
    public void CpuCountsKernelIdleOnceAndRejectsBrokenCounters()
    {
        var first = new CpuTimes(10,20,10);
        Assert.Equal(75,new CpuTimes(20,50,20).UsageSince(first));
        Assert.Equal(0,new CpuTimes(40,50,10).UsageSince(first));
        Assert.Null(first.UsageSince(first));
        Assert.Null(new CpuTimes(0,21,20).UsageSince(first));
        Assert.Null(new CpuTimes(40,21,10).UsageSince(first));
    }

    [Fact]
    public void NeedsSixIndependentHighCpuIntervalsAfterBaseline()
    {
        Tick(99);
        Assert.Null(state.CpuPercent);
        Repeat(6,90);
        Repeat(5,95);
        Assert.False(state.Busy);
        state.Observe(new(new CpuTimes(idle,kernel+1,0),99,0),now+1,true);
        Assert.False(state.Busy);
        Tick(91);
        Assert.True(state.Busy);
        Assert.Equal(PressureReason.Processor,state.Reason);
        Assert.Equal(CareMessage.Busy,state.TakeMessage());
        Repeat(70,99);
        Assert.Equal(CareMessage.None,state.TakeMessage());
    }

    [Fact]
    public void MissingCpuRequiresANewBaseline()
    {
        Repeat(6,100);
        Tick(null);
        Repeat(6,100);
        Assert.False(state.Busy);
        Tick(99);
        Assert.True(state.Busy);
    }

    [Fact]
    public void MemoryMustStayHighForAFullMinute()
    {
        Repeat(4,memory:92);
        Assert.True(state.Checking);
        Tick(memory:89.9);
        Repeat(4,memory:90);
        Assert.False(state.Busy);
        Tick(memory:90);
        Assert.True(state.Busy);
        Assert.Equal(PressureReason.Memory,state.Reason);
    }

    [Fact]
    public void DiskUsesRealChecksAndTwoRecoverySamples()
    {
        Tick(disk:9);
        Repeat(3,disk:0);
        Assert.False(state.NeedsDisk(59_999));
        Assert.True(state.NeedsDisk(60_000));
        Assert.False(state.Busy);
        Assert.Equal(9,state.DiskFreeGiB);
        Tick(disk:9.9);
        Assert.Equal(PressureReason.Disk,state.Reason);
        Repeat(4,disk:14.99);
        Assert.False(state.Settling);
        Repeat(4,disk:15);
        Assert.True(state.Settling);
        Repeat(3);
        Assert.True(state.Busy);
        Tick();
        Assert.False(state.Busy);
        Repeat(19);
        Assert.False(state.NeedsDisk(now+14_999));
        Assert.True(state.NeedsDisk(now+15_000));
    }

    [Fact]
    public void UnavailableDiskDoesNotCountAsLowOrAsRecovery()
    {
        Tick(disk:0);
        Repeat(4,disk:null);
        Assert.False(state.Busy);
        Assert.True(state.Incomplete);
        Repeat(24,disk:9);
        Assert.True(state.Busy);
        Repeat(8,disk:null);
        Assert.True(state.Busy);
        Assert.False(state.Settling);
        Assert.Equal(CareMessage.None,state.Pending);
    }

    [Theory]
    [InlineData(25_001)]
    [InlineData(-15_000)]
    public void TimeDiscontinuityCannotInventPressureOrRecovery(int jump)
    {
        Repeat(4,95,93,3);
        Tick(95,93,3,jump);
        Assert.False(state.Busy);
        Assert.Null(state.CpuPercent);
        Repeat(5,95,93,3);
        Assert.True(state.Busy);
        state.NotifyOnRecovery = true;
        Tick(step:jump);
        Assert.False(state.Busy);
        Assert.False(state.NotifyOnRecovery);
        Assert.Equal(CareMessage.None,state.TakeMessage());
    }

    [Fact]
    public void MultipleCausesHysteresisAndMissingValuesRestartSettling()
    {
        Repeat(7,97,95);
        Assert.Equal(PressureReason.Memory,state.Reason);
        state.NotifyOnRecovery = true;
        Repeat(5,75,85);
        Assert.Equal(PressureReason.Processor,state.Reason);
        Assert.False(state.Settling);
        Repeat(4,74,85);
        Assert.True(state.Settling);
        Tick(74,null);
        Assert.False(state.Settling);
        Repeat(4,74,85);
        Tick(74,86);
        Assert.False(state.Settling);
        Repeat(4,74,85);
        Assert.True(state.Busy);
        Tick(74,85);
        Assert.False(state.Busy);
        Assert.Equal(CareMessage.Recovered,state.TakeMessage());
        Assert.Equal(CareMessage.None,state.TakeMessage());
        Assert.False(state.NotifyOnRecovery);
    }

    [Fact]
    public void MissedMessageExpiresAndNeverConsumesCooldown()
    {
        Repeat(5,memory:93);
        Assert.Equal(CareMessage.Busy,state.Pending);
        Tick();
        Assert.Equal(CareMessage.None,state.Pending);
        Repeat(4);
        Assert.False(state.Busy);
        Assert.Equal(CareMessage.None,state.TakeMessage());
        Repeat(5,memory:95);
        Assert.Equal(CareMessage.Busy,state.TakeMessage());
        Repeat(5);
        Repeat(5,memory:95);
        Assert.True(state.ShowOnHome);
        Assert.Equal(CareMessage.None,state.Pending);
        Repeat(45);
        Repeat(5,memory:95);
        Assert.Equal(CareMessage.Busy,state.TakeMessage());
    }

    [Fact]
    public void DismissalIsLocalAndDoesNotResumeAnimationOrCancelRecoveryRequest()
    {
        Repeat(5,memory:92);
        state.NotifyOnRecovery = true;
        state.Dismiss();
        Repeat(70,memory:98);
        Assert.True(state.Busy);
        Assert.False(state.ShowOnHome);
        Assert.Equal(CareMessage.None,state.TakeMessage());
        Repeat(5);
        Assert.Equal(CareMessage.Recovered,state.Pending);
        Repeat(9);
        Assert.Equal(CareMessage.None,state.TakeMessage());
    }

    [Fact]
    public void AReboundCancelsDelayedRecovery()
    {
        Repeat(5,memory:95);
        state.NotifyOnRecovery = true;
        Repeat(5);
        Assert.Equal(CareMessage.Recovered,state.Pending);
        Tick(99);
        Assert.Equal(CareMessage.None,state.Pending);
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(double.NaN)]
    [InlineData(double.PositiveInfinity)]
    public void InvalidDataNeverReportsHealthy(double value)
    {
        Repeat(10,null,value,value);
        Assert.True(state.Incomplete);
        Assert.Null(state.MemoryPercent);
        Assert.Null(state.DiskFreeGiB);
        Assert.False(state.Busy);
    }

    [Theory]
    [InlineData(Failed)]
    [InlineData(Interrupted)]
    public void OnlyAnUnprotectedIssueCanBeAcknowledgedInPlace(TurnPhase phase)
    {
        Reminder Row(TurnPhase status,string check = "") => new(
            new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),status,1000,1001),false,check,true);
        var target = Row(phase);
        var other = Row(phase);
        var book = new ReminderBook([target,other,Row(Waiting),Row(phase,"验收"),Row(Completed)],Script:true)
            .WithQuota(true).ObserveQuota([new(300,2,2000)],1000);
        Assert.Equal(2,book.Notices.Count(n => n.CanAcknowledge));
        var note = book.Notices.Single(n => n.Task == target);
        var next = book.MarkRead(note);
        Assert.Equal(5,next.Unread);
        Assert.Contains(other,next.Inbox);
        Assert.Same(book.Limits,next.Limits);
        Assert.Same(next,next.MarkRead(note));
        var changed = next with { Rows=[target with { Check="check" }] };
        Assert.Same(changed,changed.MarkRead(note));
    }
}
