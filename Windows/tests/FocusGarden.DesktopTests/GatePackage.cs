using System;
using System.IO;
using System.Threading;
using System.Windows.Automation;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckGatePackage(string exe)
    {
        var cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        string file=Path.Combine(data,"reminders.json");
        Check(!Directory.Exists(data) && File.Exists(Path.Combine(cwd,"GardenGate.psm1")) &&
            File.Exists(Path.Combine(cwd,"WORK-GATE.md")),"clean package includes optional local adapter and guide");
        using var trial = Spawn(desktop,exe,"",cwd);
        try
        {
            nint pet=0,card=0;
            Until(() => (pet=FindOwned(trial.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            PostMessage(pet,0x8011,1,0x202);
            Until(() => (card=FindOwned(trial.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"open card");
            void Click(string id) => Press(card,id);
            TogglePattern Option(string id) => (TogglePattern)FindControl(card,id).GetCurrentPattern(TogglePattern.Pattern);
            void Toggle(string id) { Option(id).Toggle(); Thread.Sleep(200); }
            Click("More"); Click("Settings"); Click("TipsLink");
            Check(Option("TipsEnabled").Current.ToggleState==ToggleState.Off && !File.Exists(file),"suggestions opt-in");
            Toggle("TipsEnabled");
            Click("ToggleTipCare");
            Until(() => ReminderBook.Load(file).Suggestions.Hidden(Feature.Care),"hide a single suggestion");
            Click("ToggleTipCare");
            Toggle("TipsEnabled");
            Click("Back"); Click("Back"); Click("CareLink");
            Toggle("CareEnabled"); Click("GateLink");
            Check(Option("GateEnabled").Current.ToggleState==ToggleState.Off,"PC care alone grants no slot");
            Toggle("GateEnabled");
            Until(() => ReminderBook.Load(file).Coordinate,"explicit gate opt-in");
            Click("Reserve");
            using var name = new GateHost(data,_=>WorkHold.Unknown);
            using var peer = new Peer(name.PipeName);
            string queued = peer.Connect(request).GetAwaiter().GetResult();
            Check(queued.StartsWith("queued|"),"extracted app opened actual local pipe");
            var id=queued.Split('|')[1];
            string Poll() => peer.Ask("poll").GetAwaiter().GetResult();
            Check(Poll()=="wait|Approval","pending permission");
            Click("Day"+id);
            Check(FindControl(card,"GrantScope").Current.Name.Contains("Release") && Poll()=="wait|Approval",
                "daily preview cannot grant");
            Click("Decline");
            Click("Once"+id);
            Check(Poll()=="wait|Approval","once preview cannot grant");
            Click("Approve");
            Check(Poll()=="wait|Reserved" && FindControl(card,"Phase"+id).Current.Name.Contains("尚未启动"),
                "real reservation keeps approved request queued");
            Click("Cancel"+id);
            Check(Poll()=="returned","actual caller receives handback without a command");
            Toggle("GateEnabled");
            Click("Back"); Toggle("CareEnabled"); Click("StopCare");
            Click("Back"); Click("Back");
            QuitFromHome(card);
            Check(trial.WaitForExit(6000) && ReminderBook.Load(file) is { Coordinate:false,ComputerCare:false },
                "clean exit with both features stopped");
        }
        finally { if (!trial.HasExited) trial.Kill(); }
        return 0;
    }
}
