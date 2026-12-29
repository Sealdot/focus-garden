using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Windows.Automation;
using FocusGarden.Core;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckAlertPackage(string exe)
    {
        var cwd = Path.GetDirectoryName(exe)!;
        string home = Path.Combine(folder,"fixture-home");
        string data = Path.Combine(cwd,"Data");
        Check(!Directory.Exists(home) && !Directory.Exists(data),"clean package and fixture home");
        var stamp = DateTimeOffset.UtcNow.AddMinutes(-1);
        var logs = Path.Combine(home,"sessions",stamp.ToString("yyyy/MM/dd"));
        Directory.CreateDirectory(logs);
        foreach (string name in new[] { "CODEX_HOME","CODEX_SQLITE_HOME","USERPROFILE","HOME","APPDATA","LOCALAPPDATA" })
            Environment.SetEnvironmentVariable(name,home);
        var session = Guid.NewGuid();
        var turn = Guid.NewGuid();
        var log = Path.Combine(logs,$"rollout-{stamp:yyyy-MM-ddTHH-mm-ss}-{session:D}.jsonl");
        void Event(string type,object payload) => File.AppendAllText(log,
            JsonSerializer.Serialize(new {timestamp=stamp, type, payload})+"\n");
        Event("session_meta",new {id=session,timestamp=stamp,cwd=home,originator="fixture",
            cli_version="0.180.0",source="cli",model_provider="openai"});
        stamp=stamp.AddSeconds(1);
        Event("event_msg",new { type="task_started",turn_id=turn,started_at=stamp.ToUnixTimeSeconds() });
        string file = Path.Combine(data,"reminders.json");
        string markers = Path.Combine(data,"TaskSignals");
        ReminderBook Book()
        {
            // Observe another process's atomic replacement without preventing
            // rename/deletion. Only retry a transient sharing violation.
            for (int attempt=0;;attempt++)
            {
                try
                {
                    using var stream = File.Open(file,FileMode.Open,FileAccess.Read,FileShare.ReadWrite | FileShare.Delete);
                    return JsonSerializer.Deserialize<ReminderBook>(stream) ?? throw new InvalidDataException();
                }
                catch (FileNotFoundException) { return ReminderBook.Empty; }
                catch (IOException e) when (attempt < 10 && (e.HResult & 0xffff) is 32 or 33)
                { Thread.Sleep(30); }
            }
        }
        void Signal(string kind) => File.WriteAllBytes(Path.Combine(markers,
            $"{session:N}.{Guid.NewGuid():N}.{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}.{kind}.fg"),[]);
        nint card = 0, pet = 0;
        void Open(int pid)
        {
            Until(() => (pet=FindOwned(pid,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            PostMessage(pet,0x8011,1,0x202);
            Until(() => (card=FindOwned(pid,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"open card");
        }
        void Click(string name) => Press(card,name);
        void Toggle(string name)
        {
            ((TogglePattern)FindControl(card,name).GetCurrentPattern(TogglePattern.Pattern)).Toggle();
            Thread.Sleep(180);
        }
        using var trial = Spawn(desktop,exe,"",cwd);
        try
        {
            Open(trial.Id);
            Click("More"); Click("ReminderLink");
            Check(!File.Exists(file) && !Directory.Exists(markers) && !File.Exists(Path.Combine(home,"state_5.sqlite")),
                "opening task alerts alone starts no reader");
            Click("Sources");
            Check(((TogglePattern)FindControl(card,"QuotaEnabled").GetCurrentPattern(TogglePattern.Pattern))
                .Current.ToggleState == ToggleState.Off,"quota starts off in extracted app");
            Toggle("ScriptEnabled");
            Until(() => Directory.Exists(markers) && Book().Script,"local script opt-in");
            Toggle("CodexEnabled");
            Until(() => Book().Open.Any(r => r.Signal.Id.Turn == turn),"installed Codex reports synthetic open turn",35);
            Click("Back");
            Click("Turn"+turn.ToString("N"));
            Toggle("NotifyOnce");
            ((ValuePattern)FindControl(card,"CheckItem").GetCurrentPattern(ValuePattern.Pattern)).SetValue("核对图例");
            Click("SaveWatch");
            Until(() => Book().Open.Any(r => r.Watch && r.Check == "核对图例"),"round choice saved");
            PostMessage(pet,0x8011,1,0x202);
            Until(() => !IsWindowVisible(card),"close without pausing monitoring");
            for (int i=0;i<12;i++) Signal("completed");
            Until(() => Book().Recent.SelectMany(g => g).Count() == 12,"12 automatic completions",35);
            Check(Book().Unread == 0 && Book().Recent.Count()==1 && !IsWindowVisible(card) &&
                FindOwned(trial.Id,"时景 · Task alerts")==0,"no unread, popup or tray card after 12 successes");
            stamp=DateTimeOffset.UtcNow;
            Event("event_msg",new { type="task_complete",turn_id=turn,completed_at=stamp.ToUnixTimeSeconds() });
            Until(() => Book().Unread == 1 && IsWindowVisible(FindOwned(trial.Id,"时景 · Task alerts")),
                "chosen Codex completion shows a single bubble",35);
            Check(Book().Inbox.Single().Signal.Id.Turn == turn && !IsWindowVisible(card),"same watched turn without card");
            Press(FindOwned(trial.Id,"时景 · Task alerts"),"CloseAlert");
            Check(Book().Unread == 1 && !IsWindowVisible(card),"closing checklist bubble keeps review pending");
            Signal("failed"); Signal("waiting"); Signal("interrupted");
            Until(() => Book().Unread == 4,"three important results plus requested completion",35);
            Check(Book().Inbox.First().Signal.Phase == TurnPhase.Waiting,"pending input first");
            Open(trial.Id);
            var failed = Book().Inbox.Single(r => r.Signal.Phase == TurnPhase.Failed);
            Click("More"); Click("ReminderLink"); Click("GotIt"+failed.Signal.Id.Turn.ToString("N"));
            Until(() => Book().Unread==3 && Book().Inbox.Any(r => r.Signal.Phase==TurnPhase.Waiting) &&
                Book().Inbox.Any(r => r.Signal.Phase==TurnPhase.Interrupted) && Book().Inbox.Any(r => r.Check=="核对图例"),
                "dismiss only this failure, keep input, interruption and review");
            Click("Back"); Click("Back");
            Click("HomeTask");
            Check(Book().Unread==3,"approval detail keeps unread");
            Click("LaterNotice");
            Check(FindControl(card,"More").Current.Name.Contains("3") && Book().Unread==3 &&
                Book().Inbox.First().Signal.Phase==TurnPhase.Waiting,"later preserves pending input and badge");
            Click("HomeTask");
            Click("ReviewNotice");
            Until(() => Book().Unread==2 && Book().Open.Any(r => r.Signal.Phase == TurnPhase.Waiting),
                "manual read does not approve");
            Click("HomeGotIt");
            Until(() => Book().Unread==1 && Book().Inbox.Single().Check=="核对图例","preserve checklist");
            Click("More"); Click("ReminderLink");
            Click("Notice"+turn.ToString("N"));
            Click("ReviewNotice");
            Until(() => Book().Unread==0,"review checklist");
            Click("Back"); Click("Back"); QuitFromHome(card);
            Check(trial.WaitForExit(6000),"candidate quit");
        }
        finally { if (!trial.HasExited) trial.Kill(); }
        using var resumed = Spawn(desktop,exe,"",cwd);
        try
        {
            Until(() => (pet=FindOwned(resumed.Id,"时景 · 栗子"))!=0,"reopened");
            Thread.Sleep(14000);
            Check(Book().Unread==0 && FindOwned(resumed.Id,"时景 · Task alerts")==0 &&
                Book().Rows.Length == 16,"no replays on renewed polls");
            Open(resumed.Id);
            Click("More"); Click("ReminderLink");
            Toggle("EveryRound");
            Click("Back"); Click("Back"); Click("CloseCard");
            Signal("completed");
            nint bubble = 0;
            Until(() => Book().Unread==1 && IsWindowVisible(bubble=FindOwned(resumed.Id,"时景 · Task alerts")),
                "routine alert in all mode",35);
            Press(bubble,"CloseAlert");
            Until(() => Book().Unread==0 && !IsWindowVisible(bubble) && !IsWindowVisible(card),
                "bubble close persists read without opening");
            Signal("completed"); Signal("completed");
            Until(() => Book().Unread==2 && IsWindowVisible(bubble),"two completions one bubble",35);
            Until(() => !IsWindowVisible(bubble),"bubble timeout",10);
            Check(Book().Unread==2,"timeout preserves both");
            Open(resumed.Id);
            FindControl(card,"HomeTask");
            Thread.Sleep(300);
            Click("CloseCard");
            Until(() => Book().Unread==1,"home hide reads only one displayed task");
            Open(resumed.Id);
            Click("HomeTask");
            Until(() => Book().Unread==0 && FindControl(card,"NoticeHeading").Current.Name.Contains("完成"),
                "detail remains after automatic read");
            Click("Back");
            Click("More"); Click("ReminderLink"); Click("Sources");
            Toggle("CodexEnabled"); Toggle("ScriptEnabled");
            Until(() => !Book().Codex && !Book().Script,"turn off both sources");
            Click("Back"); Click("Back"); Click("Back");
            QuitFromHome(card);
            Check(resumed.WaitForExit(6000),"normal exit");
        }
        finally { if (!resumed.HasExited) resumed.Kill(); }
        return 0;
    }
}
