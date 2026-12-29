using System;
using System.IO;
using System.Linq;
using System.Windows.Automation;
using FocusGarden.Core;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    // Clean extracted trial only. No task sources or account services.
    private static int CheckCarePackage(string exe)
    {
        var cwd = Path.GetDirectoryName(exe)!;
        string data = Path.Combine(cwd,"Data");
        string file = Path.Combine(data,"reminders.json");
        Check(!Directory.Exists(data),"empty PC care trial");
        nint card=0;
        TogglePattern Toggle() =>
            (TogglePattern)FindControl(card,"CareEnabled").GetCurrentPattern(TogglePattern.Pattern);
        void Open(int pid)
        {
            nint pet=0;
            Until(() => (pet=FindOwned(pid,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            Check(FindOwned(pid,"时景 · Focus Garden")==0,"no automatic card");
            PostMessage(pet,0x8011,1,0x202);
            Until(() => (card=FindOwned(pid,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"open card");
            Press(card,"More"); Press(card,"CareLink");
        }
        void Quit() { Press(card,"Back"); Press(card,"Back"); QuitFromHome(card); }
        using (var trial = Spawn(desktop,exe,"",cwd))
        {
            try
            {
                Open(trial.Id);
                Check(Toggle().Current.ToggleState==ToggleState.Off && !File.Exists(file),
                    "opt-in initially off and no file written");
                Toggle().Toggle();
                Until(() => File.Exists(file) && ReminderBook.Load(file) is
                    { ComputerCare:true, Codex:false, Quota:false, Script:false },"care only");
                var first = File.ReadAllBytes(file);
                Until(() => FindControl(card,"MemoryValue").Current.Name.EndsWith('%') &&
                    FindControl(card,"DiskValue").Current.Name.EndsWith("GiB"),"live aggregate memory and disk");
                Until(() => FindControl(card,"CpuValue").Current.Name.EndsWith('%'),"CPU after a real interval",35);
                Check(first.SequenceEqual(File.ReadAllBytes(file)) && !Directory.Exists(Path.Combine(data,"TaskSignals")) &&
                    !File.Exists(file+".bak"),"sampling does not rewrite preferences or start scripts");
                Quit();
                Check(trial.WaitForExit(6000),"quit with opt-in saved");
            }
            finally { if (!trial.HasExited) trial.Kill(); }
        }
        using var resumed = Spawn(desktop,exe,"",cwd);
        try
        {
            Open(resumed.Id);
            Check(Toggle().Current.ToggleState==ToggleState.On,"restored PC care preference");
            Until(() => FindControl(card,"MemoryValue").Current.Name.EndsWith('%'),"fresh reading after restart");
            Toggle().Toggle();
            Check(FindControl(card,"StopCareImpact").Current.Name.Contains("采样") &&
                ReminderBook.Load(file).ComputerCare,"confirmation precedes opt-out");
            Press(card,"StopCare");
            Until(() => !ReminderBook.Load(file).ComputerCare && Toggle().Current.ToggleState==ToggleState.Off,
                "opt-out saved and displayed");
            Quit();
            Check(resumed.WaitForExit(6000),"quit after opt-out");
        }
        finally { if (!resumed.HasExited) resumed.Kill(); }
        return 0;
    }
}
