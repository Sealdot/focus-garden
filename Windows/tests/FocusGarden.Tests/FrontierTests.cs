using System.Net;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public sealed class FrontierTests
{
    private static readonly DateTimeOffset Now = new(2026,12,29,5,0,0,TimeSpan.Zero);
    private const string Papers = """
        [{"paper":{"id":"2612.10100","publishedAt":"2026-12-29T01:00:00Z","title":"Example","summary":"<b>Text</b> only"}},
         {"paper":{"id":"2612.10100","publishedAt":"2026-12-29T01:00:00Z","title":"Duplicate"}},
         {"paper":{"id":"2609.10103","publishedAt":"2026-12-29T01:00:00Z","title":"Repost"}},
         {"paper":{"id":"2612.10104","publishedAt":"2026-12-01T01:00:00Z","title":"Old"}},
         {"paper":{"id":"2612.10105","publishedAt":"2026-12-30T01:00:00Z","title":"Future"}},
         {"paper":{"id":"../other","publishedAt":"2026-12-29T01:00:00Z","title":"Path"}}]
        """;
    private const string Rss = """
        <rss><channel>
          <item><title>Test story</title><pubDate>Mon, 28 Dec 2026 03:00:00 GMT</pubDate><link>https://huggingface.co/blog/test</link></item>
          <item><title>Drop</title><pubDate>Mon, 28 Dec 2026 02:00:00 GMT</pubDate><link>https://example.invalid/blog/other</link></item>
        </channel></rss>
        """;
    private sealed class Source(string json,string xml) : HttpMessageHandler
    {
        public List<string> Seen { get; }=[];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage r,CancellationToken token)
        {
            Assert.Equal(HttpMethod.Get,r.Method);
            Assert.Empty(r.Headers);
            Assert.Null(r.Content);
            Seen.Add(r.RequestUri!.AbsoluteUri);
            string raw=r.RequestUri.AbsolutePath.EndsWith(".xml") ? xml : json;
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content=new StringContent(raw) });
        }
    }

    [Fact]
    public async Task ExplicitReadHasNoLocalContextAndCachesOnlyValidOriginals()
    {
        var transport=new Source(Papers,Rss);
        using var news=new Frontier(transport);
        Assert.Empty(transport.Seen);
        var first=await news.Read(Now,default);
        Assert.Equal(["https://huggingface.co/api/daily_papers","https://huggingface.co/blog/feed.xml"],transport.Seen);
        Assert.Equal("Text only",first!.Excerpt);
        Assert.Equal("https://huggingface.co/papers/2612.10100",first.Link);
        Assert.Equal("Test story",(await news.Read(Now.AddMinutes(1),default))!.Title);
        Assert.Equal(first,await news.Read(Now.AddHours(3),default));
        Assert.Equal(2,transport.Seen.Count);
        Assert.Equal(first,await news.Read(Now.AddHours(4),default));
        Assert.Equal(4,transport.Seen.Count);
        Assert.Null(await news.Read(Now.AddDays(15),default));
    }

    [Fact]
    public async Task InvalidDataAndDtdProduceNoStory()
    {
        using var news=new Frontier(new Source("bad","<!DOCTYPE rss>"+Rss));
        Assert.Null(await news.Read(Now,default));
    }

    [Fact]
    public async Task OneBrokenSourceDoesNotDiscardTheOther()
    {
        using var news=new Frontier(new Source("[]",Rss));
        Assert.False((await news.Read(Now,default))!.Paper);
    }

    [Fact]
    public async Task CancelBeforeOpenSendsNothing()
    {
        var transport=new Source(Papers,Rss);
        using var news=new Frontier(transport);
        await Assert.ThrowsAnyAsync<OperationCanceledException>(()=>news.Read(Now,new CancellationToken(true)));
        Assert.Empty(transport.Seen);
    }
}
