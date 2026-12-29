using System.Text.Json;

namespace FocusGarden.Core;

public enum Preference { Normal, More, Paused }

public sealed record Topic(Guid Id,string Name,bool Project,Preference Preference=Preference.Normal,
    string Reminder="",Guid[]? Todos=null,int? FocusMinutes=null)
{
    public bool Includes(Guid todo) => Todos?.Contains(todo)==true;

    public string Exercise(int variant,bool english)
    {
        string L(string zh,string en) => english ? en : zh;
        int i=Math.Abs(variant%3);
        if (Project) return i switch
        {
            0=>L("这次交付，你会亲手核对哪一步？","Which step will you check yourself before accepting this work?"),
            1=>L("哪一种边界情况最容易漏掉？","Which edge case is easiest to miss?"),
            _=>L("如果只剩五分钟，怎样看出这次改动有用？","With five minutes left, how could you tell whether this change helps?")
        };
        if (Name.Contains("英语") || Name.Contains("English",StringComparison.OrdinalIgnoreCase))
            return i switch
            {
                0=>L("用英语说一句你今天的计划。试试用 I’m going to 开头。","Describe one plan for today. Try starting with “I’m going to”."),
                1=>L("把 Where is the station? 换成更客气的问法。","Can you make “Where is the station?” sound more polite?"),
                _=>L("用一句英语描述窗外的天气，再换一个形容词。","Describe the weather in one sentence, then change one adjective.")
            };
        if (Name.Contains("摄影") || Name.Contains("photo",StringComparison.OrdinalIgnoreCase))
            return i switch
            {
                0=>L("想象同一个杯子，侧光和逆光下轮廓有什么不同？","Imagine a cup. How would its outline change between side light and backlight?"),
                1=>L("把主体从正中挪到画面边缘，会多出什么故事？","What changes if the subject moves from the center to the edge of the frame?"),
                _=>L("选一个普通物件。只换拍摄高度，可以拍出哪两种感觉？","Imagine photographing one everyday object from two heights. What changes?")
            };
        return i switch
        {
            0=>L($"试着用一句话向新手介绍「{Name}」。",$"How would you introduce “{Name}” to a beginner in one sentence?"),
            1=>L($"学「{Name}」时，哪一个小误会最值得澄清？",$"What is one common misunderstanding about “{Name}”?"),
            _=>L($"围绕「{Name}」，你能想出一个两分钟的小练习吗？",$"What two-minute exercise would you try for “{Name}”?")
        };
    }
}

// The library is the scope. No path lookups, session labels, note imports or title matching.
public sealed record Topics(Topic[] Items,bool Invites=false)
{
    public static Topics Empty => new([]);
    public Topic? Find(Guid? id) => Items.FirstOrDefault(t=>t.Id==id);
    public Topic? Linked(Guid? todo) => todo is Guid id ? Items.FirstOrDefault(t=>t.Includes(id)) : null;
    public Topic? FocusProject(Guid? todo)
    {
        if (todo is not Guid id || id==Guid.Empty) return null;
        var linked=Items.Where(t=>t.Includes(id)).Take(2).ToArray();
        return linked is [{ Project:true } project] && project.Id!=Guid.Empty &&
            Items.Count(t=>t.Id==project.Id)==1 ? project : null;
    }

    public Topics SetFocusMinutes(Guid todo,Guid project,int? minutes)
    {
        if (minutes is <1 or >1440 || FocusProject(todo)?.Id!=project) return this;
        return this with { Items=Items.Select(t=>t.Id==project ? t with { FocusMinutes=minutes } : t).ToArray() };
    }
    public bool CanInvite => Invites && Items.Any(t=>t.Preference!=Preference.Paused);

    public Topic? Pick(int rotation,Guid? current)
    {
        if (!CanInvite) return null;
        var pool=Items.Where(t=>t.Preference!=Preference.Paused).ToArray();
        if (rotation%2==0 && Linked(current) is { Preference:not Preference.Paused } active) return active;
        var candidates=pool.Where(t=>t.Preference==Preference.More).Concat(pool).ToArray();
        int index=Linked(current) is { Preference:not Preference.Paused } ? rotation/2 : rotation;
        return candidates[index%candidates.Length];
    }

    private static bool Valid(string? text,int max) => text!=null && text.Length<=max && text.Trim()==text &&
        !text.Any(char.IsControl) && Conversation.Bytes(text)>=0;

    public Topics Add(string name,bool project)
    {
        name=name.Trim();
        if (!Valid(name,30) || name.Length==0 || Items.Count(t=>t.Project==project)>=12 ||
            Items.Any(t=>t.Project==project && string.Equals(t.Name,name,StringComparison.OrdinalIgnoreCase))) return this;
        return this with { Items=[..Items,new(Guid.NewGuid(),name,project)] };
    }

    public Topics Update(Guid id,Preference preference,string reminder)
    {
        var old=Find(id);
        reminder=reminder.Trim();
        if (old==null || !Enum.IsDefined(preference) || !Valid(reminder,160) ||
            !old.Project && reminder.Length!=0) return this;
        return this with { Items=Items.Select(t=>t.Id==id ? t with { Preference=preference,Reminder=reminder } : t).ToArray() };
    }

    public Topics Forget(Guid id) => this with
    {
        Items=Items.Where(t=>t.Id!=id).ToArray(),
        Invites=Invites && Items.Any(t=>t.Id!=id)
    };

    public Topics Link(Guid todo,Guid? project)
    {
        if (todo==Guid.Empty || project!=null && Find(project)?.Project!=true) return this;
        if (Linked(todo)==null && Items.Sum(t=>t.Todos?.Length ?? 0)>=512) return this;
        return this with { Items=Items.Select(t=>t.Id==project && !t.Includes(todo) ? t with { Todos=[..t.Todos ?? [],todo] } :
            t.Id!=project && t.Includes(todo) ? t with { Todos=t.Todos!.Where(i=>i!=todo).ToArray() } : t).ToArray() };
    }

    private Topics Checked()
    {
        var ids=new HashSet<Guid>();
        var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var links=new HashSet<Guid>();
        if (Items==null || Items.Length>24 || Invites && Items.Length==0 || Items.Any(t=>t==null ||
            t.Id==Guid.Empty || !ids.Add(t.Id) || !Valid(t.Name,30) || t.Name.Length==0 ||
            !names.Add((t.Project ? "p" : "i")+t.Name) || !Enum.IsDefined(t.Preference) || !Valid(t.Reminder,160) ||
            t.FocusMinutes is <1 or >1440 || !t.Project && (t.Reminder.Length>0 || t.Todos!=null || t.FocusMinutes!=null) ||
            t.Todos?.Any(id=>id==Guid.Empty || !links.Add(id))==true) ||
            Items.GroupBy(t=>t.Project).Any(g=>g.Count()>12) || links.Count>512)
            throw new JsonException("Invalid local topics");
        return this;
    }

    public static Topics Load(string file) => AtomicFile.Load(file,Empty).Checked();

    // Avoid retaining a forgotten interest or reminder in a rolling .bak file.
    public void Save(string file)
    {
        Checked();
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file))!);
        var tmp=file+"."+Guid.NewGuid().ToString("N")+".tmp";
        try
        {
            using (var stream=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            {
                JsonSerializer.Serialize(stream,this,new JsonSerializerOptions { IgnoreReadOnlyProperties=true });
                stream.Flush(true);
            }
            File.Move(tmp,file,true);
        }
        finally { if (File.Exists(tmp)) File.Delete(tmp); }
    }
}
