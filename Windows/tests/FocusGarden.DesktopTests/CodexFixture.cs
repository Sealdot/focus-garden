using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    // Build an empty, synthetic Codex home, including only lifecycle metadata.
    private static int ProbeCodex()
    {
        var home = Path.Combine(folder,"fixture-codex");
        Check(!Directory.Exists(home),"fresh isolated profile");
        Check(CodexReader.InstalledCli() != null,"installed Codex app-server");
        var stamp = DateTimeOffset.UtcNow.AddMinutes(-1);
        var target = Path.Combine(home,"sessions",stamp.ToString("yyyy/MM/dd"));
        Directory.CreateDirectory(target);
        var session = Guid.NewGuid();
        var turn = Guid.NewGuid();
        var path = Path.Combine(target,$"rollout-{stamp:yyyy-MM-ddTHH-mm-ss}-{session:D}.jsonl");
        void Add(string type,object payload)
        {
            File.AppendAllText(path,JsonSerializer.Serialize(new { timestamp=stamp,type,payload })+"\n");
            stamp = stamp.AddSeconds(1);
        }
        Add("session_meta",new {id=session,timestamp=stamp,cwd=home,originator="fixture",cli_version="0.180.0",
            source="cli",model_provider="openai"});
        Add("event_msg",new {type="task_started",turn_id=turn,started_at=stamp.ToUnixTimeSeconds()});
        var reader = new CodexReader(home);
        TurnSignal[] Poll() => reader.ReadAsync(CancellationToken.None).GetAwaiter().GetResult();
        var running = Poll().Single();
        Check(running.Id.Session == session && running.Id.Turn == turn &&
            running.Phase is TurnPhase.Running or TurnPhase.Unconfirmed,"open turn never implies interruption");
        Add("event_msg",new {type="task_complete",turn_id=turn,completed_at=stamp.ToUnixTimeSeconds()});
        var done = Poll().Single();
        Check(done.Id == running.Id && done.Phase == TurnPhase.Completed,"explicit completion without items");
        Check(Poll().Length == 0,"unchanged metadata requires no new query");
        Check(!File.Exists(Path.Combine(home,"auth.json")) && !File.Exists(Path.Combine(home,"config.toml")),
            "no credentials or configuration created");
        return 0;
    }
}
