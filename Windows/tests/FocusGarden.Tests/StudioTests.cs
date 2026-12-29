using System.Text.Json;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public class StudioTests
{
    private sealed class Clock : IClock
    {
        public Guid Boot=Guid.NewGuid();
        public double Seconds;
        public Sample Read()=>new(Boot,TimeSpan.FromSeconds(Seconds).Ticks,
            new DateTimeOffset(2026,1,31,23,59,58,500,TimeSpan.Zero).AddSeconds(Seconds));
    }

    private sealed class Store : ILibrary
    {
        public Library State=Library.Empty;
        public bool Block;
        public int Writes;
        public Library Load()=>State;
        public void Write(Library data)
        {
            if (Block) throw new IOException("no space");
            Writes++;
            State=data;
        }
    }

    [Fact]
    public void CountUpUsesActiveSecondsAcrossRestartAndPause()
    {
        var store=new Store();
        var clock=new Clock();
        var focus=new Focus(clock,store);
        Assert.True(focus.Start(kind:TimerKind.CountUp));
        Assert.Equal(0,focus.View().DisplaySeconds);
        Assert.Null(focus.View().Remaining);
        clock.Seconds=72.6;
        focus.TogglePause();
        clock.Seconds=812;
        focus=new Focus(clock,store);
        Assert.Equal(72,focus.View().DisplaySeconds);
        focus.TogglePause();
        clock.Seconds=815.6;
        focus.EndEarly();
        focus.EndEarly();
        Assert.True(Assert.Single(store.State.History) is { Kind:TimerKind.CountUp,Recorded:76,Completed:false });
        Assert.Equal(0,focus.View().Marks);
    }

    [Fact]
    public void CapIsTwentyFourActiveHoursWithoutCountdownReward()
    {
        var clock=new Clock();
        var f=new Focus(clock,new Store());
        f.Start(kind:TimerKind.CountUp);
        clock.Seconds=86411;
        f.Tick();
        f.Tick();
        Assert.Equal(86400,Assert.Single(f.Data.History).Recorded);
        Assert.Null(f.Data.Active);
        Assert.Equal(Pose.Finished,f.View().Pose);
        Assert.Equal(0,f.View().Marks);
    }

    [Fact]
    public void NewBootDoesNotCreditUnknownTime()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        f.Start(kind:TimerKind.CountUp);
        c.Seconds=20;
        f.Tick();
        c.Boot=Guid.NewGuid();
        c.Seconds=157;
        f.Tick();
        Assert.True(f.View().Active is { Paused:true, CheckClock:true });
        f.EndEarly();
        Assert.Equal(20,Assert.Single(f.Data.History).Recorded);
    }

    [Theory]
    [InlineData(TimerKind.CountUp,1)]
    [InlineData(TimerKind.Break,0)]
    public void RetryKeepsCutoffAndNeverAddsAnotherSession(TimerKind kind,int expected)
    {
        var c=new Clock();
        var disk=new Store();
        var f=new Focus(c,disk);
        f.Start(kind:kind);
        c.Seconds=42;
        disk.Block=true;
        f.EndEarly();
        c.Seconds=600;
        f.Retry();
        Assert.True(f.View().SaveFailed);
        Assert.Equal(Pose.Due,f.View().Pose);
        Assert.Empty(disk.State.History);
        disk.Block=false;
        f.Retry();
        f.Retry();
        f.Tick();
        Assert.Equal(expected,disk.State.History.Length);
        Assert.Equal(42,f.View().Saved!.Recorded);
    }

    [Fact]
    public void RestCannotCarryPrivateDataOrChangeProgress()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        Assert.True(f.Start(1,"private",Guid.NewGuid(),TimerKind.Break));
        f.WriteNote("private");
        Assert.True(f.Data.Active is { Task:"",Note:"",TodoId:null });
        c.Seconds=45;
        Assert.False(f.Start());
        Assert.Equal(0,f.View().Marks);
        c.Seconds=80;
        f.Tick();
        Assert.True(f.View().Saved is { Kind:TimerKind.Break, Completed:true });
        Assert.Empty(f.Data.History);
        Assert.Equal(0,DailyFocus.SavedSeconds(f.Data,c.Read().Wall,TimeZoneInfo.Utc));
        Assert.Null(f.View().Active);
    }

    [Fact]
    public void MidnightSplitCountsFractionalSecondsOnlyOnce()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        f.Start(kind:TimerKind.CountUp);
        c.Seconds=1.2;
        f.TogglePause();
        c.Seconds=10;
        f.TogglePause();
        c.Seconds=11.9;
        f.EndEarly();
        var s=Assert.Single(f.Data.History);
        var duplicate=new Library(null,[s,s]);
        var a=Assert.Single(DailyFocus.OnDay(duplicate,new DateOnly(2026,1,31),TimeZoneInfo.Utc));
        var b=Assert.Single(DailyFocus.OnDay(duplicate,new DateOnly(2026,2,1),TimeZoneInfo.Utc));
        Assert.Equal(1,a.Seconds);
        Assert.Equal(2,b.Seconds);
        Assert.Equal(3,a.Seconds+b.Seconds);
        Assert.Equal(a.Session.Id,b.Session.Id);
        Assert.Equal(3,Assert.Single(DailyFocus.Recent(duplicate)).Seconds);
        Assert.Empty(DailyFocus.OnDay(duplicate,new DateOnly(2026,2,2),TimeZoneInfo.Utc));
    }

    [Fact]
    public void ZeroLengthEntryAppearsOnlyOnItsStartDate()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        f.Start();
        f.EndEarly();
        Assert.Single(DailyFocus.OnDay(f.Data,new DateOnly(2026,1,31),TimeZoneInfo.Utc));
        Assert.Empty(DailyFocus.OnDay(f.Data,new DateOnly(2026,2,1),TimeZoneInfo.Utc));
    }

    [Fact]
    public void ResultWritesAreIdempotentAndIndependentOfTimerAndTodo()
    {
        var c=new Clock();
        var disk=new Store();
        var f=new Focus(c,disk);
        var list=TodoList.Empty.Add("private");
        var todo=list.Items.Single();
        f.Start(todoId:todo.Id);
        f.WriteNote("note");
        c.Seconds=63;
        f.EndEarly();
        var s=Assert.Single(f.Data.History);
        f.Start(5);
        var active=f.Data.Active;
        disk.Block=true;
        Assert.False(f.SetResult(s.Id,"draft"));
        Assert.False(f.View().SaveFailed);
        Assert.Null(f.Data.History[0].Result);
        disk.Block=false;
        Assert.True(f.SetResult(s.Id,"result"));
        int count=disk.Writes;
        Assert.True(f.SetResult(s.Id,"result"));
        Assert.False(f.SetResult(s.Id,new string('x',321)));
        Assert.False(f.SetResult(active!.Id,"active"));
        Assert.Equal(count,disk.Writes);
        Assert.Equal(active,disk.State.Active);
        Assert.Equal(s with { Result="result" },Assert.Single(disk.State.History));
        Assert.False(todo.Done);
        Assert.True(list.Toggle(todo.Id).ById(todo.Id)!.Done);
        Assert.Equal(63,todo.Seconds(disk.State.History));
        Assert.True(f.SetResult(s.Id," "));
        Assert.Equal(s,disk.State.History[0]);
    }

    [Fact]
    public void LinkByIdOnceWithoutCopyingTitlesOrDuplicatingTime()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        f.Start();
        c.Seconds=91;
        f.EndEarly();
        var list=TodoList.Empty.Add("one").Add("one");
        var s=f.Data.History.Single();
        var todo=list.Items[0];
        Assert.False(f.Link(s.Id,list.Toggle(todo.Id),todo.Id));
        Assert.False(f.Link(s.Id,list.Add("next",saved:s),todo.Id));
        Assert.True(f.Link(s.Id,list,todo.Id));
        Assert.False(f.Link(s.Id,list,list.Items[1].Id));
        var after=Assert.Single(f.Data.History);
        Assert.Equal("",after.Task);
        Assert.Equal(todo,list.ForSession(after));
        Assert.Equal(todo,list.Resume([after]));
        Assert.Equal(91,todo.Seconds([after,after]));
        Assert.Equal(0,list.Items[1].Seconds([after]));
        Assert.Equal(2,list.Add("again",saved:after).Items.Length);
    }

    [Fact]
    public void PendingTimerWriteCannotBeOverwrittenByOutcome()
    {
        var disk=new Store();
        var c=new Clock();
        var f=new Focus(c,disk);
        f.Start(1);
        c.Seconds=60;
        f.Tick();
        f.Start();
        disk.Block=true;
        c.Seconds=95;
        f.EndEarly();
        disk.Block=false;
        Assert.False(f.SetResult(f.Data.History.Single().Id,"stale"));
        f.Retry();
        Assert.Equal(95,DailyFocus.Recent(disk.State).Sum(r=>r.Seconds));
    }

    [Fact]
    public void FeedbackIsExplicitAndSeparateFromTimerCompletion()
    {
        var c=new Clock();
        var f=new Focus(c,new Store());
        f.Start(1);
        c.Seconds=60;
        f.Tick();
        var saved=f.Data.History.Single();
        Assert.True(saved.Completed);
        Assert.Equal(FocusFeedback.None,saved.Feedback);
        foreach (var status in new[]{ FocusFeedback.Progress,FocusFeedback.Done,FocusFeedback.Interrupted,FocusFeedback.None })
        {
            Assert.True(f.SetResult(saved.Id,"",status));
            Assert.Equal(saved with { Feedback=status },f.Data.History.Single());
        }
        Assert.False(f.SetResult(saved.Id,"bad",(FocusFeedback)88));
        Assert.Equal(saved,f.Data.History.Single());
    }

    [Fact]
    public void ClearingReadHistoryIsIndependentAndCannotHideNewOrProtectedEvents()
    {
        TurnSignal Signal(TurnPhase phase,int t)=>new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,1,t);
        var input=Signal(TurnPhase.Waiting,2);
        var finished=Signal(TurnPhase.Failed,200);
        var review=Signal(TurnPhase.Completed,6);
        var unread=Signal(TurnPhase.Interrupted,8);
        var book=new ReminderBook([new(input),new(finished),new(review,Check:"inspect"),new(unread,Unread:true)],Script:true);
        var cleaned=book.ClearReadTurns();
        Assert.Equal(book.ScriptFloor,cleaned.ScriptFloor);
        Assert.Equal(book.Unread,cleaned.Unread);
        Assert.Equal(input,cleaned.Open.Single().Signal);
        Assert.Equal(2,cleaned.Recent.SelectMany(g=>g).Count());
        Assert.Null(cleaned.Apply([finished,finished with { Changed=250 }],0).Alert);
        var late=Signal(TurnPhase.Waiting,90);
        Assert.Equal(late,cleaned.Apply([late],0).Alert!.Signal);
    }

    [Fact]
    public void OldFileDefaultsToCountdownAndInvalidKindsDoNotReplaceData()
    {
        var dir=Directory.CreateTempSubdirectory();
        try
        {
            var disk=new DiskLibrary(dir.FullName);
            var c=new Clock();
            var f=new Focus(c,disk);
            f.Start();
            var file=Path.Combine(dir.FullName,"focus.json");
            var old=File.ReadAllText(file).Replace(",\"Kind\":0","").Replace(",\"Feedback\":0","");
            Assert.DoesNotContain("\"Kind\"",old);
            File.WriteAllText(file,old);
            var active=disk.Load().Active!;
            Assert.Equal(TimerKind.Countdown,active.Kind);
            foreach (var bad in new[]{ active with { Kind=(TimerKind)88 }, active with { Result="invalid" },
                active with { Feedback=FocusFeedback.Done }, active with { Feedback=(FocusFeedback)88 },
                active with { Kind=TimerKind.Break,Task="leak" }, active with { Kind=TimerKind.CountUp } })
            {
                disk.Write(new(bad,[]));
                var original=File.ReadAllBytes(file);
                Assert.Throws<JsonException>(()=>new Focus(c,disk));
                Assert.Equal(original,File.ReadAllBytes(file));
            }
        }
        finally { dir.Delete(true); }
    }
}
