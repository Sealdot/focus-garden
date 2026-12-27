using System.Text.Json;
using FocusGarden.Core;
using static FocusGarden.Core.TurnPhase;

namespace FocusGarden.Tests;

public class ReminderTests
{
    private const long Now = 1_780_000_000_000;
    private readonly Guid session = Guid.NewGuid();
    private static ReminderBook Active => ReminderBook.Empty.Enable(TaskSource.Codex,true).Enable(TaskSource.Script,true);
    private TurnSignal Signal(TurnPhase phase,long offset = 0, TaskSource source = TaskSource.Codex) =>
        new(new(source,session,Guid.NewGuid()),phase,Now,Now+offset);

    [Fact]
    public void SourcesRequireExplicitConsent()
    {
        var book = ReminderBook.Empty;
        Assert.False(book.Every || book.Codex || book.Script);
        Assert.Empty(book.Apply([Signal(Waiting),Signal(Failed,1,TaskSource.Script)],Now).Book.Rows);
    }

    [Fact]
    public void TwelveRoutineJobsProduceZeroAlertsAndZeroUnread()
    {
        var book = Active;
        int alerts = 0;
        foreach (int n in Enumerable.Range(1,12))
        {
            var result = book.Apply([Signal(Completed,n)],Now);
            if (result.Alert != null) alerts++;
            book = result.Book;
        }
        Assert.Equal(0,alerts);
        Assert.Equal(0,book.Unread);
        Assert.Equal(12,Assert.Single(book.Recent).Count());
        book = book.Apply([Signal(Completed,13,TaskSource.Script)],Now).Book;
        Assert.Equal(2,book.Recent.Count());
    }

    [Fact]
    public void KeepThirtyRoundsAcrossSourcesAndDoNotResurrectOldFiles()
    {
        var jobs = Enumerable.Range(0,43).Select(n => Signal(Completed,n)).ToArray();
        var book = Active.Apply(jobs,Now).Book;
        Assert.Equal(30,book.Recent.SelectMany(g => g).Count());
        var again = book.Mode(true).Apply(jobs,Now);
        Assert.Null(again.Alert);
        Assert.Equal(0,again.Book.Unread);
        Assert.Equal(Now+13,again.Book.Rows.Min(r => r.Signal.Changed));
    }

    [Theory]
    [InlineData(true,"")]
    [InlineData(false,"检查颜色")]
    [InlineData(true,"检查颜色")]
    public void UserChoiceAppliesOnceAndMergesWithAutomaticResult(bool watch,string check)
    {
        var start = Signal(Running);
        var book = Active.Apply([start],Now).Book.Subscribe(start.Id,watch,check);
        var end = start with { Phase=Completed, Changed=Now+1 };
        var change = book.Apply([end,end],Now);
        Assert.Equal(end.Id,change.Alert?.Signal.Id);
        Assert.Equal(check,Assert.Single(change.Book.Inbox).Check);
        Assert.Null(change.Book.Apply([end,start,Signal(Completed,2)],Now).Alert);
        Assert.Null(change.Book.Read().Apply([end],Now).Alert);
        Assert.Empty(change.Book.Open);
    }

    [Fact]
    public void PriorityAndModeChangeKeepOnlyImportantUnread()
    {
        var job = Signal(Running);
        var book = Active.Mode(true).Apply([job],Now).Book.Subscribe(job.Id,true,"");
        var changes = new[]{Signal(Completed),Signal(Failed,2),Signal(Interrupted,3),
            Signal(Waiting,4,TaskSource.Script),job with { Phase=Completed, Changed=Now+5 }};
        var result = book.Apply(changes,Now);
        Assert.Equal(Waiting,result.Alert!.Signal.Phase);
        Assert.Equal(5,result.Book.Unread);
        var quiet = result.Book.Mode(false);
        Assert.Equal(4,quiet.Unread);
        Assert.DoesNotContain(quiet.Inbox,r => r.Ordinary);
        Assert.Contains(quiet.Recent.SelectMany(g => g),r => r.Ordinary);
        Assert.Null(quiet.Mode(true).Apply(changes,Now).Alert);
        Assert.Equal(Waiting,Assert.Single(quiet.Read().Apply(changes,Now).Book.Inbox).Signal.Phase);
    }

    [Fact]
    public void UnknownAndMissingNeverFinishOrDowngradeWaiting()
    {
        var first = Signal(Waiting,3,TaskSource.Script);
        var book = Active.Apply([first],Now).Book;
        Assert.Same(book,book.Apply([],Now).Book);
        Assert.Same(book,book.Apply([first with { Phase=Unconfirmed, Changed=Now+6 },
            first with { Phase=Running, Changed=Now+1 }],Now).Book);
        var resumed = book.Apply([first with { Phase=Running, Changed=Now+8 }],Now);
        Assert.Null(resumed.Alert);
        Assert.Equal(0,resumed.Book.Unread);
        Assert.Empty(resumed.Book.Recent);
    }

    [Fact]
    public void ReopenDoesNotReplayAndRetainsWatch()
    {
        var root = Directory.CreateTempSubdirectory("fg-fixture-");
        try
        {
            string file = Path.Combine(root.FullName,"reminders.json");
            var pending = Signal(Unconfirmed);
            var issue = Signal(Interrupted);
            var book = Active.Apply([pending,issue],Now).Book.Subscribe(pending.Id,true,"验收");
            AtomicFile.Write(file,book);
            var restored = ReminderBook.Load(file);
            Assert.Equal(1,restored.Unread);
            Assert.Null(restored.Apply([issue,Signal(Failed,1)],Now+10).Alert);
            var result = restored.Apply([pending with { Phase=Completed, Changed=Now+30 }],Now+10);
            Assert.Equal("验收",result.Alert!.Check);
            var guarded = result.Book.Read();
            var check = Assert.Single(guarded.Notices);
            Assert.Equal("验收",check.Task!.Check);
            AtomicFile.Write(file,guarded.MarkRead(check,true));
            Assert.Equal(0,ReminderBook.Load(file).Unread);
        }
        finally { root.Delete(true); }
    }

    [Theory]
    [InlineData("completed",true,Completed)]
    [InlineData("completed",false,Unconfirmed)]
    [InlineData("interrupted",false,Unconfirmed)]
    [InlineData("interrupted",true,Interrupted)]
    [InlineData("failed",true,Failed)]
    [InlineData("inProgress",false,Running)]
    [InlineData("offline",true,Unconfirmed)]
    public void OnlyExplicitCodexSignals(string state,bool closed,TurnPhase expected)
    {
        var id = Guid.NewGuid();
        var result = JsonSerializer.SerializeToElement(new { data=new[]{new {
            id,items=Array.Empty<object>(),itemsView="notLoaded",status=state,startedAt=Now/1000,
            completedAt=closed ? Now/1000+1 : (long?)null }} });
        var signal = Assert.Single(TaskSignals.DecodeTurns(session,result));
        Assert.Equal(expected,signal.Phase);
        Assert.Equal(id,signal.Id.Turn);
    }

    [Fact]
    public void WaitingResolvesWithoutCreatingAnotherNotification()
    {
        var first = Signal(Waiting,0,TaskSource.Script);
        var done = first with { Phase=Completed, Changed=Now+40 };
        var book = Active.Apply([first],Now).Book;
        var fresh = book.Apply([done],Now);
        Assert.Null(fresh.Alert);
        Assert.Equal(0,fresh.Book.Unread);
        Assert.Equal(Completed,Assert.Single(fresh.Book.Rows).Signal.Phase);
        Assert.Same(fresh.Book,fresh.Book.Apply([first,done],Now).Book);
    }

    [Fact]
    public void ThirtyRoutineCompletionsCannotBuryFailure()
    {
        var issue = Signal(Failed);
        var book = Active.Apply([issue],Now).Book;
        var recent = book.Apply(Enumerable.Range(1,40).Select(n => Signal(Completed,n)),Now);
        Assert.Null(recent.Alert);
        Assert.Equal(issue,Assert.Single(recent.Book.Inbox).Signal);
        Assert.Equal(30,recent.Book.Recent.SelectMany(g => g).Count());
    }

    [Fact]
    public void SameTurnIdCannotAffectAnotherSessionOrSource()
    {
        var start = Signal(Running);
        var otherSession = start with { Id=start.Id with { Session=Guid.NewGuid() }, Phase=Completed };
        var otherSource = start with { Id=start.Id with { Source=TaskSource.Script }, Phase=Completed };
        var book = Active.Apply([start],Now).Book.Subscribe(start.Id,true,"");
        var result = book.Apply([otherSession,otherSource],Now);
        Assert.Null(result.Alert);
        Assert.Equal(2,result.Book.Recent.Count());
        Assert.True(Assert.Single(result.Book.Open).Requested);
    }

    [Fact]
    public void RejectContentAndUnknownMarkers()
    {
        var request = TaskSignals.TurnsRequest(session,1);
        Assert.Contains("thread/turns/list",request);
        Assert.Contains("notLoaded",request);
        var result = JsonSerializer.SerializeToElement(new { data=new[]{new {itemsView="full",items=new[]{1}}} });
        Assert.Throws<InvalidDataException>(() => TaskSignals.DecodeTurns(session,result));
        Assert.Null(TaskSignals.Marker("task-completed.fg"));
        Assert.Null(TaskSignals.Marker($"{session:N}.{Guid.NewGuid():N}.{Now}.lost.fg"));
        Assert.Equal(Waiting,TaskSignals.Marker($"{session:N}.{Guid.NewGuid():N}.{Now}.waiting.fg")!.Phase);
    }
}
