using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace FocusGarden.Core;

public sealed record Story(string Title,string Excerpt,string Link,DateTimeOffset Published,bool Paper)
{
    public string Source => Link.StartsWith("https://developer.nvidia.cn/",StringComparison.Ordinal) ? "NVIDIA" : "Hugging Face";
    public string Id => NewsOptions.Digest(Link.TrimEnd('/'));
    public bool Recent(DateTimeOffset now) => Published>=now.AddDays(-14) && Published<=now;

    // Only a local, fixed question can appear in an unsolicited invitation.
    public string? Prompt(bool english)
    {
        string text=" "+Title.ToLowerInvariant()+" ";
        bool Has(params string[] terms) => terms.Any(text.Contains);
        if (Has("kv cache","kv-cache","kv 缓存","kv缓存","long context","long-context","长上下文","attention","注意力机制"))
            return english ? "Why do long conversations need more memory?" : "长对话为什么更占显存？";
        if (Has("quantization","quantized","量化推理","模型量化","distillation","模型蒸馏","知识蒸馏"))
            return english ? "What can a smaller model lose?" : "模型变小后，哪些能力容易受影响？";
        if (Has("speculative decoding","drafters","投机解码","推测解码","inference engine","llm inference","vllm","推理加速","推理引擎"))
            return english ? "How can the same model answer faster?" : "同一个模型怎样才能答得更快？";
        if (Has(" lora ","fine-tun","finetuning","微调","reinforcement learning","pretraining","pre-training","强化学习","预训练"))
            return english ? "What changes when a model learns a skill?" : "模型学会一项技能时，什么发生了变化？";
        if (Has("vision-language","multimodal","多模态","world model","世界模型","video diffusion"))
            return english ? "How do models connect images and words?" : "模型怎样把画面和文字联系起来？";
        if (Has("multi-agent","agent harness","智能体架构","多智能体","ai 智能体"))
            return english ? "How do agents divide the work?" : "多个智能体怎样分工？";
        if (Has("transformer","state space model","模型架构","mixture of experts","mixture-of-experts"," moe ","混合专家"))
            return english ? "Which parts of a model work on each word?" : "生成一个词时，模型的哪些部分会参与？";
        return null;
    }
}

/// Only the three fixed public lists are requested, never links in the response.
public sealed class Frontier : IDisposable
{
    private const int MaxBytes = 2*1024*1024;
    private static readonly Uri Papers = new("https://huggingface.co/api/daily_papers");
    private static readonly Uri Blog = new("https://huggingface.co/blog/feed.xml");
    private static readonly Uri Nvidia = new("https://developer.nvidia.cn/blog/feed/");
    private readonly HttpClient client;
    private readonly SemaphoreSlim reads=new(1,1);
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

    public async Task<Story?> Read(DateTimeOffset now,CancellationToken cancel,string[]? skip=null)
    {
        await reads.WaitAsync(cancel).ConfigureAwait(false);
        try { return await ReadList(now,cancel,skip).ConfigureAwait(false); }
        finally { reads.Release(); }
    }

    private async Task<Story?> ReadList(DateTimeOffset now,CancellationToken cancel,string[]? skip)
    {
        cancel.ThrowIfCancellationRequested();
        if (fetched==null || now<fetched || now-fetched>=TimeSpan.FromHours(4))
        {
            var result = new List<Story>();
            foreach (var endpoint in new[]{Papers,Blog,Nvidia})
            {
                cancel.ThrowIfCancellationRequested();
                try
                {
                    var bytes=await client.GetByteArrayAsync(endpoint,cancel).ConfigureAwait(false);
                    var items=endpoint==Papers ? ParsePapers(bytes) : ParseBlog(bytes,endpoint);
                    result.AddRange(items.Where(s => s.Recent(now) && s.Prompt(false)!=null));
                }
                catch (Exception e) when (e is HttpRequestException or IOException or TaskCanceledException
                    or JsonException or XmlException or InvalidDataException or RegexMatchTimeoutException
                    or InvalidOperationException or ArgumentException or NotSupportedException)
                {
                    cancel.ThrowIfCancellationRequested();
                }
            }
            cancel.ThrowIfCancellationRequested();
            stories=result.DistinctBy(s => s.Id).OrderByDescending(s => s.Published).Take(80).ToArray();
            cursor=0;
            fetched=stories.Length>0 ? now : null;
        }
        cancel.ThrowIfCancellationRequested();
        for (int i=0;i<stories.Length;i++)
        {
            var story=stories[cursor];
            cursor=(cursor+1)%stories.Length;
            if (story.Recent(now) && skip?.Contains(story.Id)!=true) return story;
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

    private static IEnumerable<Story> ParseBlog(byte[] bytes,Uri feed)
    {
        using var stream=new MemoryStream(bytes);
        using var reader=XmlReader.Create(stream,new XmlReaderSettings
        {
            DtdProcessing=DtdProcessing.Prohibit, XmlResolver=null, MaxCharactersInDocument=MaxBytes
        });
        foreach (var item in XDocument.Load(reader).Descendants("item").Take(200))
        {
            string link=item.Element("link")?.Value.Trim() ?? "";
            if (link.Length>320 || !link.StartsWith("https://"+feed.Host+"/blog/",StringComparison.Ordinal) ||
                !Regex.IsMatch(link,@"\Ahttps://[a-z.]+/blog/[\p{L}\p{N}_-]+(?:/[\p{L}\p{N}_-]+)*/?\z") ||
                !DateTimeOffset.TryParse(item.Element("pubDate")?.Value,CultureInfo.InvariantCulture,
                    DateTimeStyles.AssumeUniversal,out var date)) continue;
            string title=Clean(item.Element("title")?.Value,200);
            if (title.Length>0) yield return new(title,Clean(item.Element("description")?.Value,380),link,date,false);
        }
    }

    public void Dispose() => client.Dispose();
}
