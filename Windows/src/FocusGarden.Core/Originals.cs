using System.Text.RegularExpressions;

namespace FocusGarden.Core;

// Validate the original spelling before Uri normalizes slashes, dots, escapes or authority.
public static class Originals
{
    private const string HuggingFace = "https://huggingface.co/";
    private const string Nvidia = "https://developer.nvidia.cn/";
    private const string Slug = @"[a-zA-Z0-9_\-\u4e00-\u9fff]+";
    private static readonly Regex Paper = new(@"\Apapers/[0-9]{2}(?:0[1-9]|1[0-2])\.[0-9]{4,5}\z",RegexOptions.NonBacktracking);
    private static readonly Regex Post = new(@"\Ablog/(?:"+Slug+@"/)?"+Slug+@"/?\z",RegexOptions.NonBacktracking);
    private static readonly Regex PostCn = new(@"\Ablog/"+Slug+@"/?\z",RegexOptions.NonBacktracking);

    public static Uri? Address(string? link,bool paper)
    {
        if (link is not { Length: >0 and <=320 }) return null;
        bool hf=link.StartsWith(HuggingFace,StringComparison.Ordinal);
        if (!hf && !link.StartsWith(Nvidia,StringComparison.Ordinal)) return null;
        string path=link[(hf ? HuggingFace.Length : Nvidia.Length)..];
        if (paper ? !hf || !Paper.IsMatch(path) : !(hf ? Post : PostCn).IsMatch(path)) return null;
        if (!paper && path.Split('/').Skip(1).Any(segment=>segment.ToLowerInvariant() is
            "feed" or "search" or "author" or "category" or "tag" or "page" or "redirect")) return null;
        if (!Uri.TryCreate(link,UriKind.Absolute,out var uri) || uri.Scheme!=Uri.UriSchemeHttps ||
            uri.Host!=(hf ? "huggingface.co" : "developer.nvidia.cn") || !uri.IsDefaultPort ||
            uri.UserInfo!="" || uri.Query!="" || uri.Fragment!="") return null;
        return uri;
    }
}

// No file backing. Only a bounded list of offers and the user's current selection.
// The persistent invitation cooldown and seen digests belong to NewsOptions.
public sealed class RecentStories
{
    private readonly List<Story> items=[];
    public IReadOnlyList<Story> Items=>items.AsReadOnly();
    public Story? Current { get; private set; }
    public int Revision { get; private set; }

    public void Prune(DateTimeOffset now)
    {
        if (items.RemoveAll(s=>!s.Recent(now))>0) Revision++;
        if (Current!=null && !Current.Recent(now)) { Current=null; Revision++; }
    }

    public bool Offer(Story item,DateTimeOffset now,bool select=false)
    {
        Prune(now);
        if (!item.Recent(now) || Originals.Address(item.Link,item.Paper)==null) return false;
        items.RemoveAll(s=>s.Id==item.Id);
        items.Insert(0,item);
        if (items.Count>8) items.RemoveAt(8);
        if (select || Current?.Id==item.Id) Current=item;
        else if (Current!=null && !items.Contains(Current)) Current=null;
        Revision++;
        return true;
    }

    public void Clear()
    {
        items.Clear();
        Current=null;
        Revision++;
    }
}
