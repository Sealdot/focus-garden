using System;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static WorkHold gatePressure = WorkHold.Clear;
    private static readonly string request = "FG1|星河 3.2|Terminal|build|win-x64|Release|"+new string('a',64)+"|1200";

    private sealed class Peer(string name) : IDisposable
    {
        private readonly NamedPipeClientStream pipe = new(".",name,PipeDirection.InOut,
            PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
        private StreamReader? reader;
        private StreamWriter? writer;

        internal async Task<string> Connect(string line)
        {
            try { await pipe.ConnectAsync(4000).ConfigureAwait(false); }
            catch (UnauthorizedAccessException e)
            {
                using var current=System.Security.Principal.WindowsIdentity.GetCurrent();
                throw new UnauthorizedAccessException($"CurrentUserOnly rejected the pipe. Owner matches User = {current.Owner==current.User}. Run both peers as the same standard user, without elevation.",e);
            }
            reader = new StreamReader(pipe,Encoding.UTF8);
            writer = new StreamWriter(pipe,new UTF8Encoding(false)) { AutoFlush=true };
            return await Ask(line).ConfigureAwait(false);
        }

        internal async Task<string> Ask(string message)
        {
            await writer!.WriteLineAsync(message).ConfigureAwait(false);
            return await reader!.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(5)).ConfigureAwait(false) ?? "closed";
        }

        public void Dispose() => pipe.Dispose();
    }

    private static Button ActionButton(DependencyObject root,string id)
    {
        Button? Find(DependencyObject node)
        {
            if (node is Button b && AutomationProperties.GetAutomationId(b)==id) return b;
            foreach (var child in LogicalTreeHelper.GetChildren(node).OfType<DependencyObject>())
                if (Find(child) is { } found) return found;
            return null;
        }
        return Find(root) ?? throw new InvalidOperationException("No action "+id);
    }

    private static async void CheckGate(Garden g,string data)
    {
        var card = g.Card;
        var host = g.Gate;
        var plan = host.Plan;
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void PressJob(WorkRequest j,string prefix) => Click(ActionButton(card.GateJobs,prefix+j.Id.ToString("N")));
        card.Open(Sheet.Home,null,false);
        Click(card.More); Click(card.CareLink); Click(card.GateLink);
        string file = Path.Combine(data,"reminders.json");
        Check(card.Page==Sheet.Gate && !card.GateEnabled.IsEnabled && !plan.Enabled && !File.Exists(file),
            "opening the gate requests no access");
        Click(card.Back);
        card.CareEnabled.IsChecked = true;
        Click(card.GateLink);
        Check(!plan.Enabled && card.GateEnabled.IsEnabled && !g.Reminders.Book.Coordinate,
            "PC care alone is not authorization");
        var blocker = Directory.CreateDirectory(file+".tmp");
        card.GateEnabled.IsChecked = true;
        Check(!plan.Enabled && g.Reminders.WriteFailed,"write failure cannot open a pipe");
        blocker.Delete();
        card.GateEnabled.IsChecked = true;
        Check(plan.Enabled && !g.Reminders.WriteFailed && !g.Reminders.Book.Script && !g.Reminders.Book.Codex,
            "gate enabled separately");
        using var a = new Peer(host.PipeName);
        string ack = await a.Connect(request);
        Check(ack.StartsWith("queued|"),"real local pipe accepted metadata");
        var first = plan.Jobs.Single();
        Check(ack=="queued|"+first.Id.ToString("N") && first.Waiting && plan.NeedsDecision &&
            g.TrayCaption(g.Engine.View()).Contains("待确认"),"queue identity and tray");
        Check(await a.Ask("poll")=="wait|Approval","no authority before choice");
        Check(card.GateSummary.IsVisible && card.GateIntro.Text.Contains("今日放行"),"before disabling the queue see its impact");
        card.Open(Sheet.Home,null,false);
        Check(card.HomeGate.IsVisible && card.HomeGate.Content.ToString()!.Contains("等待放行"),"Home labels a decision, not machine recovery");
        Click(card.HomeGate);
        Capture(card,"gate-wait-zh");
        PressJob(first,"Day");
        Check(card.Page==Sheet.Grant && card.GrantScope.Text.Contains("Release") &&
            card.GrantScope.Text.Contains(first.Scope.DirectoryId) && plan.Today.Count==0,
            "full scope preview before daily approval");
        Capture(card,"gate-confirm-zh");
        Click(card.Decline);
        Check(!plan.Allowed(first) && plan.Today.Count==0,"back grants nothing");
        PressJob(first,"Once");
        Check(!plan.Allowed(first) && card.GrantHelp.Text.Contains("编号"),"once has a distinct confirmation");
        Click(card.Approve);
        Click(card.Reserve);
        Check(await a.Ask("poll")=="wait|Reserved" && first.Once && first.Waiting,"approved once but reserved for user");
        Capture(card,"gate-reserved-zh");
        Click(card.Reserve);
        g.ToggleQuiet();
        Check(g.Muted && g.Care.Running && plan.Enabled && await a.Ask("poll")=="ready","muting leaves monitoring and slot offer live");
        g.ToggleQuiet();
        gatePressure = WorkHold.Memory;
        Check(await a.Ask("claim")=="wait|Memory" && first.Waiting,"pressure rechecked before handoff");
        card.Open(Sheet.Home,null,false);
        Check(card.HomeGate.IsVisible && card.HomeGate.Content.ToString()!.Contains("等待电脑恢复"),"Home labels approved work waiting for recovery");
        Click(card.HomeGate);
        Capture(card,"gate-pressure-zh");
        PressJob(first,"Cancel");
        Check(await a.Ask("poll")=="returned","cancel waiting sends handback");
        card.GateEnabled.IsChecked = false;
        await Task.Delay(150);
        gatePressure = WorkHold.Clear;
        card.GateEnabled.IsChecked = true;
        using var b = new Peer(host.PipeName);
        Check((await b.Connect(request)).StartsWith("queued|"),"new connection requires new authorization");
        var second = plan.Jobs.Last();
        PressJob(second,"Day"); Click(card.Approve);
        Check(plan.Today.Count==1 && await b.Ask("poll")=="ready","daily approval after second click");
        Click(ActionButton(card.GateGrants,"Revoke1"));
        Check(await b.Ask("claim")=="wait|Approval" && !plan.Allowed(second),"revocation stops an outstanding offer");
        PressJob(second,"Day"); Click(card.Approve);
        using var c = new Peer(host.PipeName);
        await c.Connect(request);
        var third = plan.Jobs.Last();
        Check(await c.Ask("poll")=="wait|Earlier" && plan.Allowed(third),"exact daily match still queues");
        await b.Ask("poll");
        Check(await b.Ask("claim")=="go|7000" && second.Phase==WorkPhase.Issued,"slot has no fabricated start");
        g.Change(g.Prefs with { English=true });
        Capture(card,"gate-issued-en");
        Check(await b.Ask("started")=="running" && second.Phase==WorkPhase.Running,"tool receipt alone marks running");
        Click(ActionButton(card.GateGrants,"Revoke1"));
        Check(second.Phase==WorkPhase.Running && !plan.Allowed(third),"revoke leaves running job alone");
        Check(await b.Ask("pulse")=="running" && await b.Ask("done")=="done","heartbeat and real completion message");
        PressJob(third,"Once"); Click(card.Approve);
        await c.Ask("poll"); await c.Ask("claim");
        c.Dispose();
        for (int i=0;i<80 && !third.Uncertain;i++) await Task.Delay(25);
        Check(third.Phase==WorkPhase.Lost && third.Uncertain,"lost handoff is unknown");
        Capture(card,"gate-lost-en");
        PressJob(third,"Checked");
        Check(!third.Uncertain && third.Phase==WorkPhase.Checked,"manual verification does not replay");
        using var d = new Peer(host.PipeName);
        await d.Connect(request);
        var fourth = plan.Jobs.Last();
        PressJob(fourth,"Day");
        d.Dispose();
        for (int i=0;i<80 && fourth.Waiting;i++) await Task.Delay(25);
        Check(!card.Approve.IsEnabled && fourth.Phase==WorkPhase.Lost,"stale preview invalidated when tool disappears");
        Click(card.Decline);
        card.Open(Sheet.Care,null,false);
        Check(card.CarePrivacy.Text.Contains("coordination"),"turning off care explains coordination impact first");
        card.CareEnabled.IsChecked=false;
        Check(plan.Enabled && card.StopCareImpact.Text.Contains("coordination") &&
            card.StopCareImpact.Text.Contains("Running work continues"),"impact explains queue and running work before any change");
        Click(card.Back);
        Check(card.Page==Sheet.Care && plan.Enabled && card.CareEnabled.IsChecked==true,"back keeps the queue running");
        card.CareEnabled.IsChecked=false;
        Click(card.StopCare);
        Check(!plan.Enabled && plan.Today.Count==0 && !ReminderBook.Load(file).Coordinate,
            "PC care off disables coordination and erases grants");
        Check(!File.ReadAllText(file).Contains("Terminal") && !File.ReadAllText(file).Contains(first.Scope.DirectoryId),
            "no requests or grants persisted");
        g.Quit();
    }

    private static void CheckTips(Garden g,string data)
    {
        long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var c=g.Card;
        var center=g.Reminders;
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void Show() => g.Suggest(now,1200,10000);
        allowTips = true;
        Show();
        Check(g.Suggestion==null && !g.Care.Running,"default off with no sampling");
        c.Open(Sheet.Home,null,false);
        Click(c.More); Click(c.Settings); Click(c.TipsLink);
        c.TipsEnabled.IsChecked = true;
        Show();
        Check(g.Suggestion==null && !g.Care.Running && !g.Gate.Plan.Enabled,"no popup over card and no new permissions");
        c.Dismiss();
        allowTips=false;
        Show();
        allowTips=true;
        g.Change(g.Prefs with { Through=true }); Show();
        g.Change(g.Prefs with { Hidden=true,Through=false }); Show();
        Check(g.Suggestion==null,"quiet, click-through and hidden suppress suggestions");
        g.Change(g.Prefs with { Hidden=false });
        g.Engine.Start(1);
        Show();
        Check(g.Suggestion==null,"focus wins");
        g.Engine.EndEarly();
        Show();
        var b=g.Suggestion!;
        Check(b.IsVisible && !b.IsActive && !c.IsVisible && !g.Care.Running,"passive visible suggestion");
        Click(b.LaterTip);
        Check(!b.IsVisible && center.Book.Suggestions.CareAfter==now+7*86400,"later waits seven days");
        now+=6*86400;
        Show();
        Check(!b.IsVisible && ReminderBook.Load(Path.Combine(data,"reminders.json")).Suggestions==center.Book.Suggestions,
            "cooldown survives loading preferences");
        now+=86400;
        Show(); Click(g.Suggestion!.ExploreTip);
        Check(c.Page==Sheet.Care && !g.Care.Running && !g.Gate.Plan.Enabled,"take a look opens without enabling");
        c.Dismiss();
        now+=21*86400;
        Show(); Click(g.Suggestion!.HideTip);
        Check(center.Book.Suggestions.Hidden(Feature.Care),"hide this topic only");
        c.Open(Sheet.Tips,null,false);
        Capture(c,"tips-zh");
        Click(ActionButton(c.TipList,"ToggleTipCare"));
        Check(!center.Book.Suggestions.Hidden(Feature.Care) && !g.Care.Running,"per-topic restore grants nothing");
        g.Change(g.Prefs with { English=true });
        Capture(c,"tips-en");
        c.Dismiss();
        now+=4*86400;
        center.Change(center.Book.Enable(TaskSource.Script,true));
        long t=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()+1;
        center.Ingest([new(new(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid()),TurnPhase.Waiting,t,t)]);
        g.HideReminder();
        Show();
        Check(!g.Suggestion!.IsVisible && center.Book.Unread==1,"even a hidden unread request prevents tips");
        g.Quit();
    }

    private static async void CheckAdapter(Garden g)
    {
        var c = g.Card;
        c.Open(Sheet.Care,null,false);
        c.CareEnabled.IsChecked=true;
        c.GateLink.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        c.GateEnabled.IsChecked=true;
        Check(g.Gate.Plan.Enabled,"adapter fixture ready");
        var jobs = g.Gate.Plan.Jobs;
        for(int n=0;n<600 && jobs.Count==0;n++) await Task.Delay(50);
        var job = jobs.Single();
        Check(job.Scope.Project=="Fixture" && job.Scope.Tool=="PowerShell" && job.Waiting,"PowerShell adapter joined");
        ActionButton(c.GateJobs,"Once"+job.Id.ToString("N")).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        c.Approve.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        for(int n=0;n<400 && job.Phase!=WorkPhase.Done;n++) await Task.Delay(50);
        Check(job.Phase==WorkPhase.Done && !job.Uncertain,"adapter completion received");
        g.Quit();
    }
}
