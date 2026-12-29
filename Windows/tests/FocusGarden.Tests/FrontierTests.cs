using System.Net;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public sealed class FrontierTests
{
    private static readonly DateTimeOffset Now = new(2026,12,29,5,0,0,TimeSpan.Zero);
    private const string Papers = """
        [{"paper":{"id":"2612.10100","publishedAt":"2026-12-29T01:00:00Z","title":"Transformer example","summary":"<b>Text</b> only"}},
         {"paper":{"id":"2612.10100","publishedAt":"2026-12-29T01:00:00Z","title":"Duplicate transformer"}},
         {"paper":{"id":"2609.10103","publishedAt":"2026-12-29T01:00:00Z","title":"Repost transformer"}},
         {"paper":{"id":"2612.10104","publishedAt":"2026-12-01T01:00:00Z","title":"Old transformer"}},
         {"paper":{"id":"2612.10105","publishedAt":"2026-12-30T01:00:00Z","title":"Future transformer"}},
         {"paper":{"id":"../other","publishedAt":"2026-12-29T01:00:00Z","title":"Path transformer"}}]
        """;
    private const string Rss = """
        <rss><channel>
          <item><title>Test story on attention</title><pubDate>Mon, 28 Dec 2026 03:00:00 GMT</pubDate><link>https://huggingface.co/blog/test</link></item>
          <item><title>Drop transformer</title><pubDate>Mon, 28 Dec 2026 02:00:00 GMT</pubDate><link>https://example.invalid/blog/other</link></item>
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
        Assert.Equal(["https://huggingface.co/api/daily_papers","https://huggingface.co/blog/feed.xml","https://developer.nvidia.cn/blog/feed/"],transport.Seen);
        Assert.Equal("Text only",first!.Excerpt);
        Assert.Equal("https://huggingface.co/papers/2612.10100",first.Link);
        Assert.Equal("Test story on attention",(await news.Read(Now.AddMinutes(1),default))!.Title);
        Assert.Equal(first,await news.Read(Now.AddHours(3),default));
        Assert.Equal(3,transport.Seen.Count);
        Assert.Equal(first,await news.Read(Now.AddHours(4),default));
        Assert.Equal(6,transport.Seen.Count);
        Assert.Null(await news.Read(Now.AddDays(15),default));
    }

    [Fact]
    public async Task InvalidDataAndDtdProduceNoStory()
    {
        using var news=new Frontier(new Source("bad","<!DOCTYPE rss>"+Rss));
        Assert.Null(await news.Read(Now,default));
    }

    [Fact]
    public async Task BrokenUnicodeAndMaliciousPathsAreDiscarded()
    {
        const string bad="""[{"paper":{"id":"2612.10101","publishedAt":"2026-12-29T01:00:00Z","title":"KV cache \ud800"}}]""";
        using var news=new Frontier(new Source(bad,Rss.Replace("/blog/test","/blog/../files")));
        Assert.Null(await news.Read(Now,default));
    }

    [Fact]
    public async Task WhenAllLinksAreSeenAutomaticSelectionStaysEmpty()
    {
        var source=new Source(Papers,Rss);
        using var news=new Frontier(source);
        var first=await news.Read(Now,default);
        var next=await news.Read(Now,default,[first!.Id]);
        Assert.NotNull(next);
        Assert.Null(await news.Read(Now,default,[first.Id,next.Id]));
        Assert.Equal(3,source.Seen.Count);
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
