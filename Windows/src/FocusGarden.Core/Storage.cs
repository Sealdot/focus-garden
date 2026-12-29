using System.Text.Json;
using System.Text.Json.Serialization;

namespace FocusGarden.Core;

public static class AtomicFile
{
    private static readonly JsonSerializerOptions Options = new()
    {
        IgnoreReadOnlyProperties = true,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };

    public static T Load<T>(string path, T initial) where T : class
    {
        if (!File.Exists(path)) return initial;
        using var stream = File.OpenRead(path);
        return JsonSerializer.Deserialize<T>(stream, Options) ?? throw new JsonException("Missing data");
    }

    public static void Write<T>(string path, T value)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
        string tmp = path + ".tmp";
        using (var stream = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None))
        {
            JsonSerializer.Serialize(stream, value, Options);
            stream.Flush(true);
        }
        if (File.Exists(path)) File.Replace(tmp, path, path + ".bak");
        else File.Move(tmp, path);
    }
}

public sealed class DiskLibrary(string directory) : ILibrary
{
    private readonly string path = Path.Combine(directory, "focus.json");
    public Library Load()
    {
        var data = AtomicFile.Load(path, Library.Empty);
        if (data.History == null) throw new JsonException("Missing history");
        var ids = new HashSet<Guid>();
        if (data.Active is { } active) Validate(active, false, ids);
        foreach (var saved in data.History) Validate(saved, true, ids);
        return data;
    }

    // Validate the entire document before the timer can settle or replace any records.
    private static void Validate(Session? s, bool saved, HashSet<Guid> ids)
    {
        if (s == null || s.Id == Guid.Empty || !ids.Add(s.Id) || s.Seconds is < 60 or > 86400 ||
            !Enum.IsDefined(s.Kind) || s.Kind==TimerKind.CountUp && s.Seconds!=86400 ||
            s.Kind==TimerKind.Break && (saved || s.Task!="" || s.Note!="" || s.TodoId!=null) ||
            !Enum.IsDefined(s.Feedback) || s.Result?.Length>320 || !saved && (s.Result!=null || s.Feedback!=FocusFeedback.None) ||
            s.LogicalTicks < 0 || s.Anchor.Ticks < 0 || s.Pauses == null ||
            s.LogicalTicks > DateTime.MaxValue.Ticks - Math.Max(s.Started.Ticks, s.Started.UtcTicks) - s.Duration)
            throw new JsonException("Invalid session");

        long last = 0;
        for (int i = 0; i < s.Pauses.Length; i++)
        {
            var p = s.Pauses[i];
            if (p == null || p.From < last || p.From > s.LogicalTicks ||
                (p.To == null && (saved || i != s.Pauses.Length - 1)) ||
                p.To < p.From || p.To > s.LogicalTicks)
                throw new JsonException("Invalid pause interval");
            last = p.To ?? s.LogicalTicks;
        }

        long active = s.ActiveTicks;
        if (active < 0 || active > s.Duration ||
            (saved && (s.Recorded != active / TimeSpan.TicksPerSecond ||
                s.Completed != (active == s.Duration) || s.Ended != s.Started.AddTicks(s.LogicalTicks))) ||
            (!saved && (s.Recorded != null || s.Ended != null || s.Completed)))
            throw new JsonException("Invalid focus progress");
    }

    public void Write(Library data) => AtomicFile.Write(path, data);
}

public sealed record Preferences(bool Hidden = false, bool Through = false, double Scale = 1.6,
    bool ReducedMotion = false, bool English = false, Placement? Position = null, int FocusMinutes = 25)
{
    public int PersonalMinutes => FocusMinutes is >=1 and <=1440 ? FocusMinutes : 25;
}

public readonly record struct Placement(string Device, double X, double Y)
{
    public static Placement In(string device, int left, int top, int width, int height, int x, int y) =>
        new(device, Math.Clamp((x - left) / (double)Math.Max(1,width), 0, 1),
            Math.Clamp((y - top) / (double)Math.Max(1,height), 0, 1));
    public (int X, int Y) Resolve(int left, int top, int width, int height) =>
        (left + (int)Math.Round(Math.Clamp(X,0,1) * Math.Max(0,width)),
         top + (int)Math.Round(Math.Clamp(Y,0,1) * Math.Max(0,height)));
}
