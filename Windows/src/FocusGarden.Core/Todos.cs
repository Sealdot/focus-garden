using System.Text.Json;
using System.Text.RegularExpressions;

namespace FocusGarden.Core;

public sealed record Todo(Guid Id, string Title, string Next = "", bool Done = false,
    Guid? Session = null, RoundId? Turn = null, Guid? Wait = null)
{
    public bool Includes(Session s) => s.Kind!=TimerKind.Break && (s.TodoId is Guid id ? id==Id : s.Id==Session);
    public long Seconds(IEnumerable<Session> history) => history.Where(Includes).DistinctBy(s=>s.Id).Sum(s => (long)(s.Recorded ?? 0));
}

public sealed record TodoList(Todo[] Items, Guid? Pinned = null)
{
    public static TodoList Empty => new([]);
    public Todo? ById(Guid? id) => id==null ? null : Items.FirstOrDefault(i => i.Id == id);
    public Todo? ForSession(Session s) => Items.FirstOrDefault(i => i.Includes(s));
    public Todo? ForTurn(RoundId id) => Items.FirstOrDefault(i => i.Turn == id);
    public Todo? ForWait(Guid id) => Items.FirstOrDefault(i => i.Wait == id);

    public Todo? Resume(Session[] history)
    {
        if (ById(Pinned) is { Done:false } pinned) return pinned;
        if (Items.Length==0 || history.Length==0) return null;
        var open=Items.Where(t => !t.Done).ToDictionary(t => t.Id);
        var initial=open.Values.Where(t => t.Session.HasValue).ToDictionary(t => t.Session!.Value);
        for (int i = history.Length-1; i >= 0; i--)
        {
            var s = history[i];
            if (s.Kind==TimerKind.Break || s.Recorded is not > 0) continue;
            if (s.TodoId is Guid id && open.TryGetValue(id,out var linked)) return linked;
            if (s.TodoId==null && initial.TryGetValue(s.Id,out var saved)) return saved;
        }
        return null;
    }

    // Save a single selected check, never the task payload or a chat transcript.
    public TodoList Add(string title,string next = "",Session? saved = null,RoundId? turn = null,Guid? wait = null)
    {
        if (turn.HasValue && ForTurn(turn.Value)!=null || wait.HasValue && ForWait(wait.Value)!=null) return this;
        if (saved != null && ForSession(saved) is { } linked) return Update(linked.Id,linked.Title,next);
        if (saved is { TodoId:not null } or { Kind:TimerKind.Break }) return this;
        var todo = new Todo(Guid.NewGuid(),title.Trim().ReplaceLineEndings(" "),next.Trim(),Session:saved?.Id,Turn:turn,Wait:wait);
        return this with { Items=[todo,..Items],Pinned=saved==null ? Pinned : todo.Id };
    }

    public TodoList Update(Guid id,string title,string next)
    {
        if (ById(id) is not { Done:false } old) return this;
        var item = old with { Title=title.Trim().ReplaceLineEndings(" "),Next=next.Trim() };
        return this with { Items=Items.Select(t => t.Id==id ? item : t).ToArray(),Pinned=id };
    }

    public TodoList Toggle(Guid id)
    {
        if (ById(id) is not { } item) return this;
        return this with
        {
            Items=Items.Select(t => t.Id==id ? item with { Done=!item.Done } : t).ToArray(),
            Pinned=Pinned==id ? null : Pinned
        };
    }

    public static string[] Preview(string text) => Preview(text,out _);

    public static string[] Preview(string text,out int skipped)
    {
        skipped=0;
        var result = new List<string>();
        foreach (var raw in text.Split('\n'))
        {
            if (string.IsNullOrWhiteSpace(raw)) continue;
            var line = Regex.Replace(raw.Trim(),@"^(?:[-*+]|\d+[.)])\s+","");
            if (line.StartsWith("[x]",StringComparison.OrdinalIgnoreCase)) { skipped++; continue; }
            if (line.StartsWith("[ ]")) line=line[3..].Trim();
            if (line.Length is >0 and <=160) result.Add(line); else skipped++;
        }
        return result.ToArray();
    }

    public TodoList Validate()
    {
        if (Items==null) throw new JsonException("Missing to-dos");
        var ids = new HashSet<Guid>();
        var sessions = new HashSet<Guid>();
        var waits = new HashSet<Guid>();
        var turns = new HashSet<RoundId>();
        foreach (var t in Items)
        {
            if (t==null || t.Id==Guid.Empty || !ids.Add(t.Id) ||
                string.IsNullOrWhiteSpace(t.Title) || t.Title.Length>160 || t.Next==null || t.Next.Length>320 ||
                t.Session is Guid s && (s==Guid.Empty || !sessions.Add(s)) ||
                t.Wait is Guid w && (w==Guid.Empty || !waits.Add(w)) ||
                t.Turn is RoundId r && (!r.Valid || !turns.Add(r)) ||
                (t.Session.HasValue ? 1 : 0)+(t.Wait.HasValue ? 1 : 0)+(t.Turn.HasValue ? 1 : 0)>1)
                throw new JsonException("Invalid to-do");
        }
        if (Pinned!=null && ById(Pinned) is not { Done:false }) throw new JsonException("Invalid continuation");
        return this;
    }
}

// Independent from the focus library: a corrupt list must not block the timer.
public sealed class TodoStore
{
    private readonly string file;
    public TodoList List { get; private set; } = TodoList.Empty;
    public bool Unreadable { get; private set; }
    public bool WriteFailed { get; private set; }

    public TodoStore(string directory)
    {
        file = Path.Combine(directory,"todos.json");
        Reload();
    }

    public void Reload()
    {
        try { List = AtomicFile.Load(file,TodoList.Empty).Validate(); Unreadable = false; }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException) { Unreadable=true; }
    }

    public bool Change(TodoList next)
    {
        if (Unreadable) return false;
        if (next==List) return true;
        try { AtomicFile.Write(file,next.Validate()); }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException)
        {
            WriteFailed=true;
            return false;
        }
        List=next;
        WriteFailed=false;
        return true;
    }
}
