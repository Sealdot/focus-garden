using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace FocusGarden.Core;

public sealed record Story(string Title,string Excerpt,string Link,DateTimeOffset Published,bool Paper);

/// Only explicit user actions fetch public feeds. There are no application data parameters.
public sealed class Frontier : IDisposable
{
    private const int MaxBytes = 2*1024*1024;
    private static readonly Uri Papers = new("https://huggingface.co/api/daily_papers");
    private static readonly Uri Blog = new("https://huggingface.co/blog/feed.xml");
    private readonly HttpClient client;
    private DateTimeOffset? fetched;
    private Story[] stories=[];
    private int cursor;

    public Frontier(HttpMessageHandler? handler=null)
    {
        client = new HttpClient(handler ?? new HttpClientHandler
        {
            AllowAutoRedirect=false, UseCookies=false, UseDefaultCredentials=false,
            AutomaticDecompression=DecompressionMethods.GZip | DecompressionMethods.Deflate
        }) { Timeout=TimeSpan.FromSeconds(8), MaxResponseContentBufferSize=MaxBytes };
    }

    public async Task<Story?> Read(DateTimeOffset now,CancellationToken cancel)
    {
        cancel.ThrowIfCancellationRequested();
        if (fetched==null || now<fetched || now-fetched>=TimeSpan.FromHours(4))
        {
            var result = new List<Story>();
            foreach (var endpoint in new[]{Papers,Blog})
            {
                try
                {
                    var bytes=await client.GetByteArrayAsync(endpoint,cancel).ConfigureAwait(false);
                    var items=endpoint==Papers ? ParsePapers(bytes) : ParseBlog(bytes);
                    result.AddRange(items.Where(s => s.Published>=now.AddDays(-14) && s.Published<=now));
                }
                catch (Exception e) when (e is HttpRequestException or IOException or TaskCanceledException
                    or JsonException or XmlException or InvalidDataException or RegexMatchTimeoutException)
                {
                    cancel.ThrowIfCancellationRequested();
                }
            }
            cancel.ThrowIfCancellationRequested();
            stories=result.DistinctBy(s => s.Link).OrderByDescending(s => s.Published).Take(80).ToArray();
            cursor=0;
            fetched=stories.Length>0 ? now : null;
        }
        for (int i=0;i<stories.Length;i++)
        {
            var story=stories[cursor];
            cursor=(cursor+1)%stories.Length;
            if (story.Published>=now.AddDays(-14) && story.Published<=now) return story;
        }
        return null;
    }

    private static string Clean(string? raw,int max)
    {
        if (string.IsNullOrWhiteSpace(raw)) return "";
        var text = WebUtility.HtmlDecode(raw[..Math.Min(raw.Length,4096)]);
        text = Regex.Replace(text,@"<[^>]*>"," ",RegexOptions.NonBacktracking);
        text = Regex.Replace(text,@"[\s\p{Cc}\p{Cf}]+"," ").Trim();
        if (text.Length<=max) return text;
        int end=char.IsHighSurrogate(text[max-1]) ? max-1 : max;
        return text[..end]+"…";
    }

    private static IEnumerable<Story> ParsePapers(byte[] bytes)
    {
        using var doc=JsonDocument.Parse(bytes,new JsonDocumentOptions { MaxDepth=32 });
        static string Value(JsonElement item,string key) =>
            item.TryGetProperty(key,out var value) && value.ValueKind==JsonValueKind.String ? value.GetString()! : "";
        if (doc.RootElement.ValueKind!=JsonValueKind.Array) yield break;
        foreach (var wrapper in doc.RootElement.EnumerateArray().Take(200))
        {
            if (wrapper.ValueKind!=JsonValueKind.Object || !wrapper.TryGetProperty("paper",out var paper) ||
                paper.ValueKind!=JsonValueKind.Object) continue;
            string id=Value(paper,"id");
            if (!Regex.IsMatch(id,@"\A[0-9]{4}\.[0-9]{4,5}\z") ||
                !DateTimeOffset.TryParse(Value(paper,"publishedAt"),CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal,out var date) || date.UtcDateTime.ToString("yyMM",CultureInfo.InvariantCulture)!=id[..4]) continue;
            string title=Clean(Value(paper,"title"),200);
            if (title.Length>0) yield return new(title,Clean(Value(paper,"summary"),380),"https://huggingface.co/papers/"+id,date,true);
        }
    }

    private static IEnumerable<Story> ParseBlog(byte[] bytes)
    {
        using var stream=new MemoryStream(bytes);
        using var reader=XmlReader.Create(stream,new XmlReaderSettings
        {
            DtdProcessing=DtdProcessing.Prohibit, XmlResolver=null, MaxCharactersInDocument=MaxBytes
        });
        foreach (var item in XDocument.Load(reader).Descendants("item").Take(200))
        {
            string link=item.Element("link")?.Value.Trim() ?? "";
            if (link.Length>320 || !Regex.IsMatch(link,@"\Ahttps://huggingface\.co/blog/[a-zA-Z0-9_/-]+\z") ||
                !DateTimeOffset.TryParse(item.Element("pubDate")?.Value,CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal,out var date)) continue;
            string title=Clean(item.Element("title")?.Value,200);
            if (title.Length>0) yield return new(title,Clean(item.Element("description")?.Value,380),link,date,false);
        }
    }

    public void Dispose() => client.Dispose();
}
