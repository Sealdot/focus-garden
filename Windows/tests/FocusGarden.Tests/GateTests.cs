using FocusGarden.Core;

namespace FocusGarden.Tests;

public class GateTests
{
    private static readonly string Request = "FG1|星河 3.2|Terminal|build|win-x64|Release|"+new string('a',64)+"|1200";
    private readonly WorkGate gate = new();
    private readonly DateTime day = new(2026,12,29,9,0,0);
    private long tick = 50000;
    public GateTests() { gate.Enable(true); Advance(0); }

    private void Advance(int ms,WorkHold reason=WorkHold.Clear)
    {
        tick += ms;
        gate.Advance(tick,day.AddMilliseconds(tick),reason);
    }

    private WorkRequest RequestOnce()
    {
        var j = gate.Open(Request)!;
        Assert.True(gate.Approve(j,false));
        return j;
    }

    [Fact]
    public void DisabledRefusesJobsAndCommandsAreNeverAccepted()
    {
        Assert.Null(new WorkGate().Open(Request));
        foreach (var bad in new[] { Request+"|extra", Request.Replace("1200","3601"),Request.Replace("1200","0"),
            Request.Replace("build","run"),Request.Replace("星河","C:/tmp"),Request.Replace("Terminal","other"),
            Request.Replace("星河","x\n"),Request.Replace("win-x64","unknown"),Request.Replace("Release","Any") })
            Assert.Null(gate.Open(bad));
        Assert.Empty(gate.Jobs);
    }

    [Theory]
    [InlineData("星河 3.2","星河 3.3")]
    [InlineData("build","test")]
    [InlineData("build","publish")]
    [InlineData("build","pack")]
    [InlineData("Terminal","Codex")]
    [InlineData("Release","Debug")]
    [InlineData("win-x64","win-arm64")]
    [InlineData("aaaaaaaa","12345678")]
    public void TodayIsAnExactScope(string old,string replacement)
    {
        var first = gate.Open(Request)!;
        Assert.True(gate.Approve(first,true));
        var other = gate.Open(Request.Replace(old,replacement))!;
        Assert.False(gate.Allowed(other));
        Assert.True(gate.Allowed(gate.Open(Request)!));
        gate.Revoke(first.Scope);
        Assert.True(gate.NeedsDecision);
        Assert.Empty(gate.Today);
    }

    [Fact]
    public void MidnightRevokeAndDisablePreventStaleClaims()
    {
        var job = gate.Open(Request)!;
        gate.Approve(job,true);
        Assert.Equal("ready",gate.Exchange(job,"poll"));
        gate.Advance(tick+1,day.AddDays(1),WorkHold.Clear);
        Assert.Equal("wait|Approval",gate.Exchange(job,"claim"));
        gate.Approve(job,true);
        gate.Exchange(job,"poll");
        gate.Revoke(job.Scope);
        Assert.Equal("wait|Approval",gate.Exchange(job,"claim"));
        gate.Approve(job,true);
        gate.Enable(false);
        Assert.Equal("returned",gate.Exchange(job,"claim"));
        gate.Enable(true);
        Assert.False(gate.Allowed(gate.Open(Request)!));
        Assert.False(gate.Approve(job,false));
    }

    [Fact]
    public void PermitNeverCrossesMidnightOrRequestDeadline()
    {
        gate.Advance(tick,day.Date.AddDays(1).AddMilliseconds(-350),WorkHold.Clear);
        var a = gate.Open(Request)!;
        gate.Approve(a,true);
        gate.Exchange(a,"poll");
        Assert.Equal("go|350",gate.Exchange(a,"claim"));
        gate.Exchange(a,"return");
        Advance(1000);
        var shortJob = gate.Open(Request.Replace("1200","2"))!;
        gate.Approve(shortJob,false);
        gate.Exchange(shortJob,"poll");
        Advance(1500);
        Assert.Equal("go|500",gate.Exchange(shortJob,"claim"));
    }

    [Fact]
    public void LostContactDoesNotCarryOverDailyApproval()
    {
        var old = gate.Open(Request)!;
        gate.Approve(old,true);
        gate.Exchange(old,"poll");
        gate.Exchange(old,"claim");
        gate.Disconnect(old);
        Assert.True(old.Uncertain);
        Assert.Empty(gate.Today);
        var next = gate.Open(Request)!;
        Assert.Equal("wait|Approval",gate.Exchange(next,"poll"));
        gate.Checked(old);
        Assert.Equal("wait|Approval",gate.Exchange(next,"poll"));
        Assert.Equal("lost",gate.Exchange(old,"started"));
    }

    [Fact]
    public void ClaimIsRecheckedAndConsumedOnlyOnce()
    {
        var j = RequestOnce();
        Assert.Equal("wait|Recheck",gate.Exchange(j,"claim"));
        Assert.Equal("ready",gate.Exchange(j,"poll"));
        Advance(7000);
        Assert.Equal("wait|Recheck",gate.Exchange(j,"claim"));
        gate.Exchange(j,"poll");
        gate.Reserve(true);
        Assert.Equal("wait|Reserved",gate.Exchange(j,"claim"));
        gate.Reserve(false);
        Assert.Equal("wait|Recheck",gate.Exchange(j,"claim"));
        gate.Exchange(j,"poll");
        Assert.Equal("go|7000",gate.Exchange(j,"claim"));
        Assert.Equal(WorkPhase.Issued,j.Phase);
        Assert.Equal("invalid",gate.Exchange(j,"claim"));
        gate.Cancel(j);
        Assert.Equal("running",gate.Exchange(j,"started"));
        Assert.Equal("running",gate.Exchange(j,"pulse"));
        Assert.Equal("done",gate.Exchange(j,"done"));
        Assert.Equal("invalid",gate.Exchange(j,"started"));
        Assert.False(gate.Allowed(gate.Open(Request)!));
    }

    [Fact]
    public void PressureReservationAndUnknownInputPreventRelease()
    {
        var j = RequestOnce();
        gate.Exchange(j,"poll");
        Advance(100,WorkHold.Memory);
        Assert.Equal("wait|Memory",gate.Exchange(j,"claim"));
        for (int i=0;i<5;i++)
        {
            Advance(10000);
            Assert.Equal("wait|Settling",gate.Exchange(j,"poll"));
        }
        Advance(10000,WorkHold.Unknown);
        Assert.Equal("wait|Unknown",gate.Exchange(j,"poll"));
        Advance(100,WorkHold.System);
        Assert.Equal("wait|System",gate.Exchange(j,"claim"));
        gate.Reserve(true);
        for (int i=0;i<59;i++)
        {
            Advance(10000);
            Assert.Equal("wait|Reserved",gate.Exchange(j,"poll"));
        }
        Advance(10000);
        Assert.Equal("ready",gate.Exchange(j,"poll"));
    }

    [Fact]
    public void MissingReceiptNeverImpliesSuccessAndBlocksNextSlotUntilVerified()
    {
        var a = RequestOnce();
        var b = RequestOnce();
        Assert.Equal("wait|Earlier",gate.Exchange(b,"poll"));
        gate.Exchange(a,"poll");
        gate.Exchange(a,"claim");
        Assert.Equal("wait|Other",gate.Exchange(b,"poll"));
        Advance(7001);
        Assert.Equal("lost",gate.Exchange(a,"started"));
        Assert.Equal("wait|Verify",gate.Exchange(b,"poll"));
        gate.Checked(a);
        Assert.Equal("ready",gate.Exchange(b,"poll"));
        Assert.Equal("go|7000",gate.Exchange(b,"claim"));
        gate.Exchange(b,"started");
        Advance(20001);
        Assert.True(b.Uncertain);
        Assert.Equal("lost",gate.Exchange(b,"done"));
    }

    [Fact]
    public void TimeoutCancellationAndSilenceAreTerminal()
    {
        var j = gate.Open(Request.Replace("1200","1"))!;
        Advance(1000);
        Assert.Equal("expired",gate.Exchange(j,"claim"));
        var second = RequestOnce();
        gate.Cancel(second);
        Assert.Equal("returned",gate.Exchange(second,"poll"));
        var third = RequestOnce();
        Advance(20001);
        Assert.False(third.Uncertain);
        Assert.Equal("lost",gate.Exchange(third,"poll"));
        Advance(120001);
        Assert.Empty(gate.Jobs);
    }

    [Fact]
    public void PressureUsesOnlyFreshCompleteReadings()
    {
        var s = new ComputerPressure();
        WorkHold Hold(long time) => WorkGate.Inspect(s,time,false);
        s.Observe(new(new(0,0,0),20,40),0,true);
        Assert.Equal(WorkHold.Unknown,Hold(0));
        s.Observe(new(new(80,100,0),20,null),15000,false);
        Assert.Equal(WorkHold.Clear,Hold(15000));
        Assert.Equal(WorkHold.System,WorkGate.Inspect(s,15000,true));
        Assert.Equal(WorkHold.Unknown,Hold(40001));
        s.Observe(new(new(84,200,0),20,null),30000,false);
        Assert.Equal(WorkHold.Cpu,Hold(30000));
        s.Observe(new(new(164,300,0),30,5),45000,true);
        Assert.Equal(WorkHold.Disk,Hold(45000));
        s.Observe(new(new(244,400,0),95,40),60000,true);
        Assert.Equal(WorkHold.Memory,Hold(60000));
    }

    [Theory]
    [InlineData(true,7)]
    [InlineData(false,21)]
    public void TipsAreGlobalAndPerFeature(bool later,int days)
    {
        const long start=1_800_000_000;
        FeatureTips tips = new();
        Feature? Pick(long t,Feature f=Feature.Care) => tips.Choose(t,180,8000,false,[f]);
        Assert.Null(Pick(start));
        tips = tips with { Enabled=true };
        Assert.Equal(Feature.Care,Pick(start));
        tips = tips.Seen(Feature.Care,start,later);
        Assert.Null(Pick(start-1,Feature.Alerts));
        Assert.Null(Pick(start+72*3600-1,Feature.Alerts));
        Assert.Equal(Feature.Alerts,Pick(start+72*3600,Feature.Alerts));
        Assert.Null(Pick(start+days*86400-1));
        Assert.Equal(Feature.Care,Pick(start+days*86400));
        tips = tips.Hide(Feature.Care);
        Assert.Null(Pick(start+100*86400));
        tips = tips.Restore(Feature.Care);
        Assert.NotNull(Pick(start+100*86400));
    }

    [Theory]
    [InlineData(179,60000,false)]
    [InlineData(200,7999,false)]
    [InlineData(200,120001,false)]
    [InlineData(200,9000,true)]
    public void NoTipsDuringQuietWindows(int uptime,int idle,bool quiet) =>
        Assert.Null(new FeatureTips(true).Choose(1000000,uptime,(uint)idle,quiet,[Feature.Care]));

    [Fact]
    public void ManualOptOutStaysQuiet()
    {
        var current = ReminderBook.Empty with { ComputerCare=true,Coordinate=true,Script=true };
        var next = ReminderBook.Empty.AdjustChoices(current);
        Assert.False(next.Coordinate);
        Assert.All(Enum.GetValues<Feature>(),f => Assert.True(next.Suggestions.Hidden(f)));
    }
}
