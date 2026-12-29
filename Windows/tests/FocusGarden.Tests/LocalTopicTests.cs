using FocusGarden.Core;
using System.Text.Json;

namespace FocusGarden.Tests;

public sealed class LocalTopicTests
{
    [Fact]
    public void NoDefaultsAndNoImplicitInvitations()
    {
        var prefs=Topics.Empty.Add("  Photography  ",false);
        Assert.Equal("Photography",prefs.Items.Single().Name);
        Assert.False(prefs.Invites);
        Assert.Null(prefs.Pick(0,null));
        Assert.Same(prefs,prefs.Add("PHOTOGRAPHY",false));
        Assert.Equal(2,prefs.Add("photography",true).Items.Length);
        Assert.NotEqual(prefs.Items[0].Exercise(0,true),prefs.Items[0].Exercise(1,true));
    }

    [Theory]
    [InlineData("")]
    [InlineData("  ")]
    [InlineData("a\nb")]
    [InlineData("a\tb")]
    [InlineData("0123456789012345678901234567890")]
    public void RejectBadLabels(string name)
    {
        var list=Topics.Empty;
        Assert.Same(list,list.Add(name,false));
    }

    [Fact]
    public void BoundedData()
    {
        var list=Topics.Empty;
        for (int i=0;i<13;i++) list=list.Add($"p{i}",true).Add($"i{i}",false);
        Assert.Equal(24,list.Items.Length);
        Assert.Same(list,list.Update(list.Items[0].Id,Preference.More,new string('a',161)));
        Assert.Same(list,list.Update(list.Items[1].Id,Preference.Normal,"never attach to interest"));
        Assert.Same(list,list.Update(list.Items[0].Id,(Preference)99,""));
        Assert.Same(list,list.Link(Guid.NewGuid(),list.Items[1].Id));
    }

    [Fact]
    public void RotatePreferPauseRestoreAndForget()
    {
        var list=Topics.Empty.Add("a",false).Add("b",false) with { Invites=true };
        var first=list.Items[0].Id;
        list=list.Update(first,Preference.More,"");
        Assert.Equal(["a","a","b"],Enumerable.Range(0,3).Select(i=>list.Pick(i,null)!.Name));
        list=list.Update(first,Preference.Paused,"");
        Assert.Equal("b",list.Pick(3,null)!.Name);
        list=list.Forget(list.Items[1].Id);
        Assert.Null(list.Pick(0,null));
        list=list.Update(first,Preference.Normal,"");
        Assert.Equal("a",list.Pick(1,null)!.Name);
        Assert.False(list.Forget(first).Invites);
    }

    [Fact]
    public void ExplicitManyToOneLinksSurviveRenameButNotRemoval()
    {
        var list=Topics.Empty.Add("orchard",true).Add("bee",true) with { Invites=true };
        var a=list.Items[0].Id;
        var b=list.Items[1].Id;
        var tasks=TodoList.Empty.Add("same").Add("same");
        var id=tasks.Items[0].Id;
        var other=tasks.Items[1].Id;
        list=list.Update(a,Preference.Normal,"inspect").Link(id,a);
        Assert.Null(list.Linked(other));
        Assert.Equal("inspect",list.Linked(tasks.Update(id,"new","").Items[0].Id)!.Reminder);
        list=list.Link(other,a);
        Assert.Equal(2,list.Find(a)!.Todos!.Length);
        list=list.Link(id,b);
        Assert.Equal(b,list.Pick(0,id)!.Id);
        Assert.Equal("",list.Linked(id)!.Reminder);
        Assert.Equal("inspect",list.Linked(other)!.Reminder);
        Assert.Null(list.Forget(a).Linked(other));
        Assert.Null(list.Link(id,null).Linked(id));
        Assert.Equal(a,list.Update(b,Preference.Paused,"").Pick(0,id)!.Id);
    }

    [Fact]
    public void SharedQuietAndBatchDoNotGiveNetworkConsent()
    {
        var gate=new NewsGate();
        var prefs=new NewsOptions();
        long now=1999000000000;
        var a=new NewsWait(NewsOptions.Digest("one"),300000);
        var b=new NewsWait(NewsOptions.Digest("two"),300000);
        gate.Observe(prefs,[a],now);
        gate.NoResult(now);
        Assert.True(gate.Ready(prefs,now,30000,false,a,true));
        Assert.False(gate.Ready(prefs,now,30000,false,a));
        Assert.False(gate.Ready(prefs with { QuietUntil=now+1 },now,30000,false,a,true));
        var after=gate.ConsumeLocal(prefs,now);
        Assert.False(after.Following);
        Assert.Null(after.Seen);
        Assert.Equal(1,after.Rotation);
        after=gate.Observe(after,[a,b],now+1800000);
        var restarted=new NewsGate();
        restarted.Observe(after,[b],now+1800000);
        Assert.False(restarted.Ready(after with { Following=true },now+1800000,150000,false,b));
        restarted.Observe(after,[a],now+1800000);
        Assert.False(restarted.Ready(after,now+1800000,150000,false,a,true));
    }

    [Theory]
    [InlineData(299999,30000,false)]
    [InlineData(300000,29999,false)]
    [InlineData(300000,30000,true)]
    [InlineData(300000,150000,true)]
    [InlineData(300000,150001,false)]
    public void LocalBoundary(int elapsed,int idle,bool allowed)
    {
        var gate=new NewsGate();
        var wait=new NewsWait(NewsOptions.Digest("one"),elapsed);
        var prefs=new NewsOptions(Last:1);
        gate.Observe(prefs,[wait],1);
        Assert.False(gate.Ready(prefs,1800000,(uint)idle,false,wait,true));
        Assert.Equal(allowed,gate.Ready(prefs,1800001,(uint)idle,false,wait,true));
        Assert.False(gate.Ready(prefs,1800001,(uint)idle,true,wait,true));
    }

    [Fact]
    public void NoRollingPlaintextBackupAndNoBrokenConsent()
    {
        string dir=Directory.CreateTempSubdirectory("GardenTopic").FullName;
        string file=Path.Combine(dir,"topics.json");
        try
        {
            var list=Topics.Empty.Add("private",true) with { Invites=true };
            var item=list.Items[0].Id;
            list=list.Update(item,Preference.More,"sensitive");
            list.Save(file);
            Assert.Equal("sensitive",Topics.Load(file).Find(item)!.Reminder);
            list.Forget(item).Save(file);
            Assert.Single(Directory.GetFiles(dir));
            Assert.DoesNotContain("private",File.ReadAllText(file));
            Assert.DoesNotContain("sensitive",File.ReadAllText(file));
            string bad="""{"Items":[null],"Invites":true}""";
            File.WriteAllText(file,bad);
            Assert.Throws<JsonException>(()=>Topics.Load(file));
            Assert.Equal(bad,File.ReadAllText(file));
            var invalid=list with { Items=[list.Items[0],list.Items[0]] };
            Assert.Throws<JsonException>(()=>invalid.Save(file));
            Assert.Equal(bad,File.ReadAllText(file));
        }
        finally { File.Delete(file); Directory.Delete(dir); }
    }
}
