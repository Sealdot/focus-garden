using System.Text.Json;
using FocusGarden.Core;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.Tests;

public class AlertSyncTests
{
    private const long Now = 1_800_000_000;
    private static ReminderBook On => ReminderBook.Empty.Enable(TaskSource.Script,true).Mode(true).WithQuota(true);
    private static TurnSignal Event(TurnPhase phase,long n = 0) =>
        new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,Now*1000,Now*1000+n);
    private static ReminderBook Sample(ReminderBook book,int left,long? reset = Now+60,long delta = 0) =>
        book.ObserveQuota([new(300,left,reset)],Now+delta);
    private static QuotaWindow[] Decode(string json)
    {
        using var doc = JsonDocument.Parse(json);
        return QuotaWindow.Decode(doc.RootElement);
    }

    [Theory]
    [InlineData(Completed)]
    [InlineData(Interrupted)]
    [InlineData(Failed)]
    public void OpeningRemovesExactlyThatNoticeAndKeepsHistory(TurnPhase phase)
    {
        var task = Event(phase);
        var book = On.Apply([task,Event(Failed,1)],0).Book;
        var selected = book.Notices.Single(n => n.Task!.Signal == task);
        var next = book.MarkRead(selected);
        Assert.Equal(1,next.Unread);
        Assert.DoesNotContain(next.Notices,selected.Matches);
        Assert.Same(next,next.MarkRead(selected));
        Assert.Contains(next.Recent.SelectMany(g => g),r => r.Signal == task);
    }

    [Fact]
    public void ApprovalAndCheckRequireExplicitHandling()
    {
        var turn = Event(Running);
        var book = On.Apply([turn],0).Book.Subscribe(turn.Id,false,"核对图片")
            .Apply([turn with {Phase=Completed,Changed=turn.Changed+1},Event(Waiting),Event(Failed)],0).Book.Read();
        Assert.Equal(2,book.Unread);
        foreach (var n in book.Notices)
        {
            Assert.True(n.Protected);
            Assert.Same(book,book.MarkRead(n));
            var handled = book.MarkRead(n,true);
            Assert.Equal(1,handled.Unread);
            Assert.Equal(Waiting,Assert.Single(handled.Open).Signal.Phase);
            Assert.Contains(handled.Rows,r => r.Check == "核对图片");
        }
    }

    [Fact]
    public void OldDetailCannotAcknowledgeNewResultOfSameTurn()
    {
        var request = Event(Waiting);
        var book = On.Apply([request],0).Book;
        var shown = Assert.Single(book.Notices);
        var result = book.Apply([request with {Phase=Failed,Changed=request.Changed+1}],0).Book;
        Assert.Same(result,result.MarkRead(shown,true));
        Assert.Equal(Failed,Assert.Single(result.Inbox).Signal.Phase);
    }

    [Fact]
    public void HidingReadsOnlyExposedRoutineAndLightNotices()
    {
        var pinned = Event(Running);
        var book = On.Apply([pinned],0).Book.Subscribe(pinned.Id,true,"");
        book = book.Apply([pinned with {Phase=Completed,Changed=pinned.Changed+1},
            Event(Completed,2),Event(Completed,3),Event(Failed),Event(Interrupted),Event(Waiting)],0).Book;
        book = book.ObserveQuota([new(300,2,null),new(10080,0,null)],Now);
        Assert.Equal(8,book.Unread);
        var exposed = book.Notices.Where(n => n.Task?.Signal.Changed != Now*1000+2);
        var next = book.ReadVisible(exposed);
        Assert.Equal(6,next.Unread);
        Assert.Single(next.Inbox,r => r.Ordinary);
        Assert.Equal(AllowanceKind.Empty,Assert.Single(next.Notices,n => n.Limit != null).Limit!.Kind);
        Assert.True(next.Notices.First().Protected);
    }

    [Fact]
    public void QuotaRequestHasOnlyTheRateLimitMethodAndMinimalOptions()
    {
        using var doc = JsonDocument.Parse(QuotaWindow.Request);
        var root = doc.RootElement;
        Assert.Equal("account/rateLimits/read",root.GetProperty("method").GetString());
        var param = Assert.Single(root.GetProperty("params").EnumerateObject());
        Assert.Equal("excludeResetCreditDetails",param.Name);
        Assert.True(param.Value.GetBoolean());
    }

    [Fact]
    public void DecodeOnlyWindowsIgnoresOtherFields()
    {
        var rows = Decode("""
        {"id":2,"result":{"unused":"discard","rateLimits":{"primary":{"usedPercent":98,"windowDurationMins":300,"resetsAt":1800001000},
            "secondary":{"usedPercent":0,"windowDurationMins":null,"resetsAt":null},"credits":{"ignored":true}}}}
        """);
        Assert.Equal(new QuotaWindow(300,2,Now+1000),rows[0]);
        Assert.Equal(new QuotaWindow(-1,100,null),rows[1]);
        Assert.DoesNotContain("discard",JsonSerializer.Serialize(On.ObserveQuota(rows,Now)));
    }

    [Theory]
    [InlineData("{}")]
    [InlineData("""{"error":{"code":1},"result":{"rateLimits":{"primary":{"usedPercent":99}}}}""")]
    [InlineData("""{"result":{"rateLimits":null}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":null}}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":{"usedPercent":101}}}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":{"usedPercent":-1}}}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":{"usedPercent":"98"}}}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":{"usedPercent":100,"resetsAt":1800000000000}}}}""")]
    [InlineData("""{"result":{"rateLimits":{"primary":{"usedPercent":100,"windowDurationMins":0}}}}""")]
    public void InvalidRepliesCannotInventAlerts(string response) =>
        Assert.Throws<JsonException>(() => Decode(response));

    [Fact]
    public void ThresholdDriftAndExhaustionAreDistinct()
    {
        var book = Sample(On,16);
        Assert.Equal(0,book.Unread);
        book = Sample(book,15);
        var low = Assert.Single(book.Notices);
        book = Sample(Sample(book,2),1,Now+65);
        Assert.True(low.Matches(Assert.Single(book.Notices)));
        Assert.Equal(1,book.Limits![0].Window.Left);
        book = book.MarkRead(low);
        Assert.Equal(0,Sample(book,1,Now+66).Unread);
        book = Sample(book,0);
        Assert.Equal(AllowanceKind.Empty,Assert.Single(book.Notices).Limit!.Kind);
        Assert.Same(book,book.MarkRead(low));
        Assert.Same(book,Sample(book,0));
        book = book.Read();
        Assert.Equal(0,Sample(Sample(book,1),0).Unread);
    }

    [Fact]
    public void OnlyAdvancingWindowAndRecoveredBalanceConfirmReset()
    {
        var previous = Sample(On,0);
        Assert.Equal(0,Sample(previous,90,Now+120,5).Unread);
        Assert.Equal(0,Sample(previous,90,null,61).Unread);
        Assert.Equal(0,Sample(previous,90,Now+60,61).Unread);
        var reset = Sample(previous,90,Now+120,61);
        var alert = Assert.Single(reset.Notices);
        Assert.Equal(AllowanceKind.Reset,alert.Limit!.Kind);
        Assert.Equal(0,Sample(reset.ReadVisible([alert]),89,Now+120,62).Unread);
        var low = Sample(On,1);
        Assert.False(Assert.Single(low.Notices).Matches(Assert.Single(Sample(low,2,Now+120,61).Notices)));
    }

    [Fact]
    public void OptOutClearsOnlyQuotaEvenWithLateSamples()
    {
        var initial = ReminderBook.Empty;
        Assert.False(initial.Quota);
        Assert.Same(initial,Sample(initial,0));
        var book = Sample(On.Apply([Event(Failed)],0).Book,2);
        Assert.False(book.Codex);
        var off = book.WithQuota(false);
        Assert.True(off.Script);
        Assert.Null(off.Limits);
        Assert.Single(off.Notices);
        Assert.Same(off,Sample(off,0));
    }

    [Fact]
    public void WindowOrderIsNotIdentityAndDistinctCyclesStaySeparate()
    {
        var book = On.ObserveQuota([new(300,2,Now+60),new(10080,11,null)],Now);
        var prior = book.Notices.Single(n => n.Limit!.Window.Key == 300);
        book = book.MarkRead(prior).ObserveQuota([new(10080,10,null),new(300,1,Now+60)],Now+1);
        Assert.Equal(10080,Assert.Single(book.Notices).Limit!.Window.Key);
        book = book.ObserveQuota([new(300,2,Now+500),new(10080,10,null)],Now+61);
        Assert.Equal(2,book.MarkRead(prior).Unread);
    }

    [Fact]
    public void TemporaryOmissionDoesNotRearmSecondWindow()
    {
        var pair = new QuotaWindow[] { new(300,12,null), new(10080,2,null) };
        var book = On.ObserveQuota(pair,Now).Read();
        var partial = book.ObserveQuota([pair[0]],Now+1);
        Assert.True(partial.Limits![1].Missing);
        var restored = partial.ObserveQuota(pair,Now+2);
        Assert.False(restored.Limits![1].Missing);
        Assert.Equal(0,restored.Unread);
    }

    [Fact]
    public void LegacyDataDefaultsOffAndReadStateSurvivesRestart()
    {
        var dir = Directory.CreateTempSubdirectory("fg-alert-");
        try
        {
            var file = Path.Combine(dir.FullName,"reminders.json");
            File.WriteAllText(file,"""{"Rows":[],"Script":true,"Every":true,"CodexFloor":28}""");
            var old = ReminderBook.Load(file);
            Assert.False(old.Quota);
            Assert.True(old.Script && old.Every && old.CodexFloor == 28);
            var active = Sample(old.WithQuota(true),2);
            AtomicFile.Write(file,active);
            var saved = ReminderBook.Load(file);
            using var stored = JsonDocument.Parse(File.ReadAllText(file));
            Assert.False(stored.RootElement.TryGetProperty("Notices",out _));
            Assert.False(stored.RootElement.TryGetProperty("Inbox",out _));
            Assert.Same(saved,Sample(saved,2));
            AtomicFile.Write(file,saved.Read());
            Assert.Empty(Sample(ReminderBook.Load(file),1).Notices);
            File.WriteAllText(file,"""{"Rows":[],"Quota":true,"Limits":[null]}""");
            Assert.Throws<JsonException>(() => ReminderBook.Load(file));
        }
        finally { dir.Delete(true); }
    }
}
