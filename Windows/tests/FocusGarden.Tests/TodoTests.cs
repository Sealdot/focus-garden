using System.Text.Json;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public sealed class TodoTests : IDisposable
{
    private readonly string folder = Path.Combine(Path.GetTempPath(),"GardenList_"+Guid.NewGuid().ToString("N"));
    private sealed class Clock : IClock
    {
        public int Time;
        public Sample Read() => new(Guid.Empty,Time*TimeSpan.TicksPerSecond,DateTimeOffset.UnixEpoch.AddSeconds(Time));
    }

    [Fact]
    public void LinkLaterAndDoNotChangeTheOriginal()
    {
        var clock=new Clock();
        var disk=new DiskLibrary(folder);
        var focus=new Focus(clock,disk);
        focus.Start(25,"Report");
        clock.Time=18*60;
        focus.WriteNote("Source");
        focus.EndEarly();
        var original=disk.Load().History.Single();
        var list=TodoList.Empty.Add("Report","Verify",original).Add("Report");
        var first=list.Resume(disk.Load().History)!;
        Assert.Equal("Verify",first.Next);
        Assert.NotEqual(list.Items[0].Id,first.Id);
        focus.Start(25,todoId:first.Id);
        clock.Time+=500;
        focus.TogglePause();
        clock.Time+=700;
        focus.TogglePause();
        clock.Time+=400;
        focus.EndEarly();
        var saved=disk.Load().History;
        Assert.Equal(2,saved.Length);
        Assert.Equal(33*60,first.Seconds(saved));
        Assert.Equal(0,list.Items[0].Seconds(saved));
        Assert.Empty(saved[1].Task);
        Assert.Equal(first.Id,saved[1].TodoId);
        list=list.Update(first.Id,"Renamed","Publish");
        Assert.Equal("Publish",list.Resume(saved)!.Next);
        Assert.Equal("Report",saved[0].Task);
        Assert.Equal("Source",saved[0].Note);
        Assert.Null(list.Toggle(first.Id).Resume(saved));
        Assert.Equal(first.Id,list.Toggle(first.Id).Toggle(first.Id).Resume(saved)!.Id);
    }

    [Fact]
    public void ManualPinWinsAndZeroTimeDoesNotCount()
    {
        var clock=new Clock();
        var focus=new Focus(clock,new DiskLibrary(folder));
        var list=TodoList.Empty.Add("First").Add("Other");
        var first=list.Items[1];
        focus.Start(1,todoId:first.Id);
        focus.EndEarly();
        Assert.Null(list.Resume(focus.Data.History));
        focus.Start(1,todoId:first.Id);
        clock.Time=10;
        focus.EndEarly();
        Assert.Same(first,list.Resume(focus.Data.History));
        Assert.Equal("Other",list.Update(list.Items[0].Id,"Other","pin").Resume(focus.Data.History)!.Title);
    }

    [Fact]
    public void AddingCheckTwiceNeverReopens()
    {
        var id=new RoundId(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid());
        var store=new TodoStore(folder);
        Assert.True(store.Change(store.List.Add("Check",turn:id)));
        var one=store.List.Items.Single();
        var done=store.List.Toggle(one.Id);
        Assert.True(store.Change(done));
        var loaded=new TodoStore(folder).List;
        Assert.Same(loaded,loaded.Add("New words",turn:id));
        Assert.True(loaded.Items.Single().Done);
        Assert.Equal(2,loaded.Add("Check",turn:id with {Source=TaskSource.Codex}).Items.Length);
    }

    [Fact]
    public void WaitOriginIsIndependentOfText()
    {
        var id=Guid.NewGuid();
        var list=TodoList.Empty.Add("First",wait:id);
        Assert.Same(list,list.Add("Second",wait:id));
        Assert.Equal(2,list.Add("First",wait:Guid.NewGuid()).Items.Length);
    }

    [Fact]
    public void PreviewOnlyReturnsEligibleLines()
    {
        Assert.Equal(["Record","Review","Plain","Other"],
            TodoList.Preview("- [x] skip\r\n + [X] done\n - [ ] Record\n2. Review\nPlain\n\n* Other\n"+new string('a',161)));
    }

    [Fact]
    public void BadFileCannotBeOverwrittenOrStopFocus()
    {
        Directory.CreateDirectory(folder);
        string path=Path.Combine(folder,"todos.json");
        File.WriteAllText(path,"{");
        var store=new TodoStore(folder);
        Assert.True(store.Unreadable);
        Assert.False(store.Change(store.List.Add("New")));
        Assert.Equal("{",File.ReadAllText(path));
        Assert.True(new Focus(new Clock(),new DiskLibrary(folder)).Start(5));
    }

    [Fact]
    public void WriteFailureDoesNotCommitInMemory()
    {
        var store=new TodoStore(folder);
        Assert.True(store.Change(store.List.Add("Original")));
        var block=Directory.CreateDirectory(Path.Combine(folder,"todos.json.tmp"));
        var next=store.List.Add("Retry");
        Assert.False(store.Change(next));
        Assert.True(store.WriteFailed);
        Assert.Single(store.List.Items);
        block.Delete();
        Assert.True(store.Change(next));
        Assert.Equal(2,new TodoStore(folder).List.Items.Length);
    }

    [Fact]
    public void DuplicateIdsAndMixedOriginsAreRejected()
    {
        var item=new Todo(Guid.NewGuid(),"One");
        Assert.Throws<JsonException>(()=>new TodoList([item,item]).Validate());
        Assert.Throws<JsonException>(()=>new TodoList([item with { Session=Guid.NewGuid(),Wait=Guid.NewGuid() }]).Validate());
        Assert.Throws<JsonException>(()=>new TodoList([item],Guid.NewGuid()).Validate());
        Assert.Throws<JsonException>(()=>new TodoList([item with { Title=" " }]).Validate());
    }

    public void Dispose()
    {
        if (Directory.Exists(folder)) Directory.Delete(folder,true);
    }
}
