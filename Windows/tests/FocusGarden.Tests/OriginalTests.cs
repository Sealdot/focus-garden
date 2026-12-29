using FocusGarden.Core;

namespace FocusGarden.Tests;

public sealed class OriginalTests
{
    private static readonly DateTimeOffset Now=new(2026,12,29,0,0,0,TimeSpan.Zero);
    private static Story Item(int index) => new("Attention "+index,"","https://huggingface.co/blog/entry-"+index,Now,false);

    [Theory]
    [InlineData("https://huggingface.co/papers/2612.01234",true)]
    [InlineData("https://huggingface.co/papers/0704.0001",true)]
    [InlineData("https://huggingface.co/blog/test-123",false)]
    [InlineData("https://huggingface.co/blog/team/ai_test-10/",false)]
    [InlineData("https://developer.nvidia.cn/blog/推理加速-2/",false)]
    public void OriginalIsOneHttpsDocument(string url,bool paper)
    {
        var uri=Originals.Address(url,paper)!;
        Assert.Equal(url,uri.OriginalString);
        Assert.Equal("https",uri.Scheme);
        Assert.Equal(443,uri.Port);
        Assert.Null(Originals.Address(url,!paper));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("file:///D:/story")]
    [InlineData("javascript:alert(1)")]
    [InlineData("http://huggingface.co/blog/news")]
    [InlineData("https://huggingface.co@else.invalid/blog/news")]
    [InlineData("https://user@huggingface.co/blog/news")]
    [InlineData("https://huggingface.co:8900/blog/news")]
    [InlineData("https://developer.nvidia.cn.evil.invalid/blog/news")]
    [InlineData("https://huggingface.co./blog/news")]
    [InlineData("https://huggingface。co/blog/news")]
    [InlineData("https://huggingface.co\\blog\\article")]
    [InlineData("https://huggingface.co/blog/a/../b")]
    [InlineData("https://huggingface.co/blog/a%2Fb")]
    [InlineData("https://huggingface.co/blog/test?to=https://other.invalid")]
    [InlineData("https://huggingface.co/blog/test#fragment")]
    [InlineData("https://huggingface.co/blog/redirect")]
    [InlineData("https://huggingface.co/blog/feed.xml")]
    [InlineData("https://developer.nvidia.cn/blog/feed/")]
    [InlineData("https://developer.nvidia.cn/blog/path/to/another")]
    [InlineData("https://huggingface.co/settings")]
    [InlineData("https://huggingface.co/blog/\" & test")]
    [InlineData("https://huggingface.co/blog/foo\r\n--flag")]
    [InlineData("https://huggingface.co/blog/foo|word")]
    [InlineData("https://huggingface.co/blog/article%20-run")]
    [InlineData("https://huggingface.co/blog/foo;bar")]
    [InlineData("https://huggingface.co/blog/foo$(abc)")]
    [InlineData("https://huggingface.co/blog/\u202ebox")]
    [InlineData("https://huggingface.co/papers/2613.12121")]
    [InlineData("https://huggingface.co/papers/2612.12121/comments")]
    [InlineData("https://developer.nvidia.cn/papers/2612.12121")]
    public void RejectBeforeNormalization(string? url)
    {
        Assert.Null(Originals.Address(url,true));
        Assert.Null(Originals.Address(url,false));
    }

    [Fact]
    public void InMemoryNewestEightExpireAndNeverRestoreFromDigests()
    {
        var shelf=new RecentStories();
        Assert.False(shelf.Offer(Item(0) with { Link="https://example.invalid/blog/1" },Now,true));
        Assert.False(shelf.Offer(Item(0) with { Published=Now.AddSeconds(1) },Now,true));
        Assert.False(shelf.Offer(Item(0) with { Published=Now.AddDays(-14).AddTicks(-1) },Now));
        for (int i=0;i<10;i++) Assert.True(shelf.Offer(Item(i),Now,i==3));
        Assert.Equal(Item(3),shelf.Current);
        Assert.Equal(Enumerable.Range(2,8).Reverse().Select(i=>Item(i)),shelf.Items);
        var slash=Item(4) with { Link=Item(4).Link+"/" };
        Assert.True(shelf.Offer(slash,Now,true));
        Assert.Equal(slash,shelf.Current);
        Assert.Equal(slash,shelf.Items[0]);
        Assert.Equal(8,shelf.Items.Select(s=>s.Id).Distinct().Count());
        shelf.Prune(Now.AddDays(14));
        Assert.Equal(8,shelf.Items.Count);
        shelf.Prune(Now.AddDays(14).AddTicks(1));
        Assert.Empty(shelf.Items);
        Assert.Null(shelf.Current);
        Assert.True(shelf.Offer(Item(8),Now,true));
        shelf.Clear();
        Assert.Empty(shelf.Items);
        Assert.Null(shelf.Current);
    }

    [Fact]
    public void PreviewExcludesBlankLinesAndAccountsForEveryOtherLine()
    {
        var raw=" \r\n- [X] done\r\n - [ ] choose\r\n\n[ ]\r\n"+new string('a',161)+"\nnext\n";
        Assert.Equal(["choose","next"],TodoList.Preview(raw,out int skipped));
        Assert.Equal(3,skipped);
    }

    [Fact]
    public void DisablingASourceRetainsOutstandingDecisionsAndChecks()
    {
        Reminder Row(TurnPhase phase,string check="")=>new(new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),phase,1000,2000),
            Check:check,Unread:true);
        var waiting=Row(TurnPhase.Waiting);
        var check=Row(TurnPhase.Completed,"verify");
        var other=Row(TurnPhase.Failed);
        var off=new ReminderBook([waiting,check,other],Script:true).Enable(TaskSource.Script,false);
        Assert.Empty(off.Open);
        Assert.Equal([waiting,check],off.Inbox);
        Assert.Equal([waiting,check],off.Read().Inbox);
        Assert.Equal([waiting,check],off.Enable(TaskSource.Script,true).Inbox);
    }
}
