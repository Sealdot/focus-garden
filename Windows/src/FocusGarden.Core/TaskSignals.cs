using System.Globalization;
using System.Text.Json;

namespace FocusGarden.Core;

public static class TaskSignals
{
    // The private stdio reader only sends these requests. In particular, never use
    // thread/list or thread/read, which can return a title or message preview.
    public static string TurnsRequest(Guid session,int requestId) => JsonSerializer.Serialize(new
    {
        id=requestId, method="thread/turns/list",
        @params=new { threadId=session.ToString("D"), itemsView="notLoaded", sortDirection="desc", limit=30 }
    });

    public static TurnSignal[] DecodeTurns(Guid session,JsonElement result)
    {
        if (!result.TryGetProperty("data",out var data) || data.ValueKind != JsonValueKind.Array)
            throw new InvalidDataException();
        var signals = new List<TurnSignal>();
        foreach (var row in data.EnumerateArray().Take(30))
        {
            if (!row.TryGetProperty("itemsView",out var view) || !view.ValueEquals("notLoaded") ||
                !row.TryGetProperty("items",out var items) || items.ValueKind != JsonValueKind.Array ||
                items.GetArrayLength() != 0) throw new InvalidDataException();
            if (!row.TryGetProperty("id",out var token) || !token.TryGetGuid(out var turn) ||
                !row.TryGetProperty("status",out var state) || !row.TryGetProperty("startedAt",out var start) ||
                start.ValueKind != JsonValueKind.Number || !start.TryGetInt64(out long first) ||
                first is < 1 or > 253402300799) continue;
            long last = 0;
            bool closed = row.TryGetProperty("completedAt",out var end) && end.ValueKind == JsonValueKind.Number &&
                end.TryGetInt64(out last) && last >= first && last <= 253402300799;
            TurnPhase phase = state.GetString() switch
            {
                "completed" when closed => TurnPhase.Completed,
                "interrupted" when closed => TurnPhase.Interrupted,
                "failed" => TurnPhase.Failed,
                "inProgress" when !closed => TurnPhase.Running,
                // A different app-server process can report an active turn as
                // interrupted without a completion time. Never infer a stop.
                _ => TurnPhase.Unconfirmed
            };
            var entry = new TurnSignal(new(TaskSource.Codex,session,turn),phase,
                first*1000,(closed ? last : first)*1000);
            if (entry.Valid) signals.Add(entry);
        }
        return signals.ToArray();
    }

    // Optional local integration. A script supplies a zero-byte marker, never a
    // task title or body. Unix milliseconds are in the filename so a copied or
    // repeatedly enumerated file cannot acquire a different event timestamp.
    public static TurnSignal? Marker(string filename)
    {
        var parts = filename.Split('.');
        if (parts.Length != 5 || parts[4] != "fg" ||
            !Guid.TryParseExact(parts[0],"N",out var session) || !Guid.TryParseExact(parts[1],"N",out var turn) ||
            !long.TryParse(parts[2],NumberStyles.None,CultureInfo.InvariantCulture,out var time)) return null;
        var phase = parts[3] switch
        {
            "running" => TurnPhase.Running,
            "waiting" => TurnPhase.Waiting,
            "completed" => TurnPhase.Completed,
            "failed" => TurnPhase.Failed,
            "interrupted" => TurnPhase.Interrupted,
            _ => TurnPhase.Unconfirmed
        };
        var signal = new TurnSignal(new(TaskSource.Script,session,turn),phase,time,time);
        return phase != TurnPhase.Unconfirmed && signal.Valid ? signal : null;
    }
}
