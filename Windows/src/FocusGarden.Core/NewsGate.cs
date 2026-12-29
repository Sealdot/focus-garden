using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace FocusGarden.Core;

public sealed record NewsOptions(bool Following=false,long QuietUntil=0,long Last=0,string[]? Seen=null,string[]? Batch=null,int Rotation=0)
{
    public static string Digest(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)))[..24];
    public static NewsOptions Load(string file)
    {
        var options=AtomicFile.Load(file,new NewsOptions());
        static bool Invalid(string[]? items,int max) => items!=null && (items.Length>max ||
            items.Any(k=>k==null || k.Length!=24 || !k.All(char.IsAsciiHexDigit)) || items.Distinct().Count()!=items.Length);
        if (options.Rotation<0 || Invalid(options.Seen,80) || Invalid(options.Batch,256) || options.Last is <0 or >253402300799999 ||
            options.QuietUntil is <0 or >253402300799999) throw new JsonException("Invalid news preferences");
        return options;
    }

    public NewsOptions Remember(Story story) => !Following || Seen?.Contains(story.Id)==true ? this :
        this with { Seen=(Seen ?? []).Append(story.Id).TakeLast(80).ToArray() };

    public NewsOptions QuietToday(DateTimeOffset now,TimeZoneInfo zone)
    {
        var next=TimeZoneInfo.ConvertTime(now,zone).Date.AddDays(1);
        while (zone.IsInvalidTime(next)) next=next.AddMinutes(1);
        return this with { QuietUntil=new DateTimeOffset(next,zone.GetUtcOffset(next)).ToUnixTimeMilliseconds() };
    }
}

public sealed record NewsWait(string Digest,long ElapsedMs);

public sealed class NewsGate
{
    private long? emptyAt;
    private string[] members=[];
    private bool invited;
    public long RetryAt { get; private set; }

    // Observe even when quiet so an overlapping wait can't start a second invitation.
    public NewsOptions Observe(NewsOptions options,IEnumerable<NewsWait> waits,long now)
    {
        var ids=waits.Select(w=>w.Digest).Distinct().Order().Take(256).ToArray();
        if (ids.Length==0)
        {
            emptyAt ??= now;
            if (now-emptyAt>25000) { members=[]; invited=false; }
            return options;
        }
        emptyAt=null;
        invited=invited && members.Intersect(ids).Any() || (options.Batch ?? []).Intersect(ids).Any();
        members=ids;
        return invited && !ids.SequenceEqual(options.Batch ?? []) ? options with { Batch=ids } : options;
    }

    public bool Ready(NewsOptions options,long now,uint idleMs,bool busy,NewsWait target,bool local=false) =>
        (local || options.Following && now>=RetryAt) && !busy && !invited && emptyAt==null && members.Contains(target.Digest) &&
        target.ElapsedMs>=300000 && idleMs is >=30000 and <=150000 &&
        now>=options.QuietUntil && (options.Last==0 || now-options.Last>=1800000);

    public void NoResult(long now) => RetryAt=now+900000;
    public NewsOptions ConsumeLocal(NewsOptions options,long now)
    {
        invited=true;
        return options with { Batch=members,Last=now,Rotation=options.Rotation==int.MaxValue ? 0 : options.Rotation+1 };
    }
    public NewsOptions Consume(NewsOptions options,Story story,long now)
    {
        invited=true;
        return options.Remember(story) with { Batch=members,Last=now };
    }
}
