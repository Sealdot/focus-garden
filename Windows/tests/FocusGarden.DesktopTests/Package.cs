using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    [DllImport("user32",CharSet=CharSet.Unicode)] private static extern nint FindWindow(string? className,string title);
    [DllImport("user32")] private static extern nint WindowFromPoint(Point p);
    [DllImport("user32")] private static extern bool IsWindowVisible(nint window);
    [DllImport("user32")] private static extern uint GetWindowThreadProcessId(nint window,out int pid);
    [DllImport("user32")] private static extern nint SendMessage(nint window,int message,nint w,nint l);
    [DllImport("user32")] private static extern bool PostMessage(nint window,int message,nint w,nint l);
    [DllImport("user32")] private static extern bool ScreenToClient(nint window,ref Point point);

    private static void Until(Func<bool> condition,string description,int seconds = 8)
    {
        var watch = Stopwatch.StartNew();
        while (!condition() && watch.Elapsed.TotalSeconds < seconds)
        {
            Application.DoEvents();
            Thread.Sleep(40);
        }
        Check(condition(),description);
    }

    private static nint FindOwned(int pid,string title)
    {
        nint window = FindWindow(null,title);
        GetWindowThreadProcessId(window,out int found);
        return pid == found ? window : 0;
    }

    private static void Mouse(nint window,int msg,Point screen)
    {
        ScreenToClient(window,ref screen);
        SendMessage(window,msg,msg == 0x202 ? 0 : 1,(screen.X & 0xffff) | (screen.Y << 16));
    }

    [DllImport("user32")] private static extern nint GetFocus();

    private static AutomationElement FindControl(nint card, string id)
    {
        // Retry discovery only. Do not invoke twice while WPF is changing pages.
        var condition = new PropertyCondition(AutomationElement.AutomationIdProperty,id);
        var watch = Stopwatch.StartNew();
        while (watch.Elapsed.TotalSeconds < 8)
        {
            var root = AutomationElement.FromHandle(card);
            var item = root.FindFirst(TreeScope.Descendants,condition);
            if (item != null && !item.Current.IsOffscreen) return item;
            Application.DoEvents();
            Thread.Sleep(60);
        }
        throw new InvalidOperationException("Missing visible control " + id);
    }

    private static void Press(nint card, string id)
    {
        ((InvokePattern)FindControl(card,id).GetCurrentPattern(InvokePattern.Pattern)).Invoke();
        Thread.Sleep(150);
    }

    private static void QuitFromHome(nint card, string? confirm = null)
    {
        Press(card,"More");
        Press(card,"Settings");
        Press(card,"Quit");
        if (confirm != null) Press(card,confirm);
    }

    // Only send fixture characters to our own focused test control, on the private desktop.
    private static int RunTyping(string exe)
    {
        using var editor = new Form { ShowInTaskbar = false, WindowState = FormWindowState.Maximized };
        using var text = new TextBox { Multiline = true, Dock = DockStyle.Fill };
        editor.Controls.Add(text);
        editor.Show();
        text.Focus();
        void Type(char ch)
        {
            Application.DoEvents();
            Check(GetFocus() == text.Handle,"editor retains keyboard focus");
            SendMessage(text.Handle,0x102,ch,1);
        }
        Type('a');
        using var app = Spawn(desktop,exe,"",Path.GetDirectoryName(exe)!);
        try
        {
            nint pet = 0;
            Until(() => (pet=FindOwned(app.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet visible");
            Type('b');
            Native.GetWindowRect(pet,out var rect);
            var b = rect.Bounds;
            var cat = new Point(b.X+(int)(b.Width*75.5/125),b.Y+(int)(b.Height*49.5/72));
            Check(WindowFromPoint(cat)==pet && SendMessage(pet,0x21,0,0)==3,"non-activating hit");
            Mouse(pet,0x201,cat);
            Mouse(pet,0x202,cat);
            Type('c');
            var drag = new Point(cat.X-65,cat.Y-60);
            Mouse(pet,0x201,cat);
            Mouse(pet,0x200,drag);
            Mouse(pet,0x202,drag);
            Type('d');
            Check(text.Text == "abcd" && text.SelectionStart==4,"fixture text remains at the same caret");
            PostMessage(pet,0x8011,1,0x202);
            nint card=0;
            Until(() => (card=FindOwned(app.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"quit card");
            QuitFromHome(card);
            Check(app.WaitForExit(5000),"exit");
            return 0;
        }
        finally { if (!app.HasExited) app.Kill(); }
    }

    private static int RunUpgrade(string oldExe,string newExe)
    {
        var oldPath = Path.GetDirectoryName(oldExe)!;
        var newPath = Path.GetDirectoryName(newExe)!;
        var source = Path.Combine(oldPath,"Data");
        var target = Path.Combine(newPath,"Data");
        Check(!Directory.Exists(source) && !Directory.Exists(target) &&
            !string.Equals(oldPath,newPath,StringComparison.OrdinalIgnoreCase),"two clean trial folders");
        nint Open(Process app)
        {
            nint pet = 0, card = 0;
            Until(() => (pet=FindOwned(app.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet visible");
            PostMessage(pet,0x8011,1,0x202);
            Until(() => (card=FindOwned(app.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"tray open");
            return card;
        }
        ValuePattern Field(nint card,string id) =>
            (ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
        var version = FileVersionInfo.GetVersionInfo(oldExe);
        bool legacyAlerts = version.FileMajorPart==1 && version.FileMinorPart is 5 or 6 or 7 or 8 or 9 or 10 or 11 or 12 or 13;
        bool legacyCare = version.FileMajorPart==1 && version.FileMinorPart is 7 or 8 or 9 or 10 or 11 or 12 or 13;
        bool legacyTips = version.FileMajorPart==1 && version.FileMinorPart is 8 or 9 or 10 or 11 or 12 or 13;
        bool legacyTodos = version.FileMajorPart==1 && version.FileMinorPart is 9 or 10 or 11 or 12 or 13;
        bool legacyTopics=version.FileMajorPart==1 && version.FileMinorPart is 11 or 12 or 13;
        using (var old = Spawn(desktop,oldExe,"",oldPath))
        {
            try
            {
                nint card = Open(old);
                bool hasHub = FileVersionInfo.GetVersionInfo(oldExe).FileMajorPart >= 1;
                if (hasHub) { Press(card,"More"); Press(card,"Settings"); }
                Press(card,"SwitchLanguage");
                if (legacyTips)
                {
                    Press(card,"TipsLink");
                    ((TogglePattern)FindControl(card,"TipsEnabled").GetCurrentPattern(TogglePattern.Pattern)).Toggle();
                    Until(() => ReminderBook.Load(Path.Combine(source,"reminders.json")).Suggestions.Enabled,"1.8 opt-in saved");
                    Press(card,"Back");
                }
                if (hasHub) { Press(card,"Back"); Press(card,"Back"); }
                if (legacyTopics)
                {
                    Press(card,"More"); Press(card,"WaitLink"); Press(card,"TopicLink");
                    Field(card,"TopicName").SetValue("Orchard");
                    Press(card,"AddProject");
                    Field(card,"MemoryText").SetValue("Check export");
                    Press(card,"SaveMemory"); Press(card,"Back"); Press(card,"LocalInvite");
                    Until(()=>Topics.Load(Path.Combine(source,"topics.json")).Invites,"1.11 local invite saved");
                    Press(card,"Back"); Press(card,"Back"); Press(card,"Back");
                }
                if (version.FileMinorPart is 12 or 13)
                {
                    if (version.FileMinorPart==13) Press(card,"CountUpMode");
                    Field(card,"TaskName").SetValue("早一轮");
                    Press(card,"Start"); Press(card,"End");
                    if (version.FileMinorPart==12) Press(card,"ConfirmEnd");
                    else
                    {
                        Press(card,"HomeResult"); Press(card,"RoundProgress");
                        Press(card,"SaveResult"); Press(card,"Back");
                    }
                    var prior=new DiskLibrary(source).Load().History.Single();
                    Check(prior.Task=="早一轮" && prior.Recorded>0 && (version.FileMinorPart==12 ||
                        prior is { Kind:TimerKind.CountUp, Feedback:FocusFeedback.Progress }),
                        "earlier session actually saved by the previous ZIP");
                }
                Field(card,"TaskName").SetValue("整理插画");
                if (legacyTodos)
                {
                    Press(card,"SaveTask");
                    Until(()=>new TodoStore(source).List.Items.SingleOrDefault()?.Title=="整理插画","to-do created in the previous ZIP");
                    Field(card,"TaskName").SetValue("整理插画");
                }
                Press(card,"Start");
                Field(card,"Note").SetValue("检查配色");
                Press(card,"Pause");
                if (legacyAlerts)
                {
                    Press(card,"More"); Press(card,"ReminderLink");
                    ((TogglePattern)FindControl(card,"EveryRound").GetCurrentPattern(TogglePattern.Pattern)).Toggle();
                    Until(() => File.Exists(Path.Combine(source,"reminders.json")),"previous version writes reminder choices");
                    Press(card,"Back"); Press(card,"Back");
                    if (legacyCare)
                    {
                        Press(card,"More"); Press(card,"CareLink");
                        ((TogglePattern)FindControl(card,"CareEnabled").GetCurrentPattern(TogglePattern.Pattern)).Toggle();
                        Until(() => ReminderBook.Load(Path.Combine(source,"reminders.json")).ComputerCare,"legacy PC care enabled");
                        Press(card,"Back"); Press(card,"Back");
                    }
                }
                if (hasHub) QuitFromHome(card); else Press(card,"Quit");
                Check(old.WaitForExit(5000),"legacy trial exited");
            }
            finally { if (!old.HasExited) old.Kill(); }
        }
        var legacyData=new DiskLibrary(source).Load();
        var before=legacyData.Active!;
        Check(before is { Paused:true, Task:"整理插画", Note:"检查配色" },"legacy file is readable");
        Directory.CreateDirectory(target);
        foreach (string name in new[] { "focus.json","desktop.json" })
            File.Copy(Path.Combine(source,name),Path.Combine(target,name));
        string reminderFile = Path.Combine(target,"reminders.json");
        if (legacyAlerts) File.Copy(Path.Combine(source,"reminders.json"),reminderFile);
        if (legacyTodos) File.Copy(Path.Combine(source,"todos.json"),Path.Combine(target,"todos.json"));
        if (legacyTopics) File.Copy(Path.Combine(source,"topics.json"),Path.Combine(target,"topics.json"));
        using var current = Spawn(desktop,newExe,"",newPath);
        try
        {
            nint card = Open(current);
            Check(FindControl(card,"Pause").Current.Name == "Resume" &&
                Field(card,"Note").Current.Value == "检查配色","paused state, language and note restored");
            var alerts = ReminderBook.Load(reminderFile);
            Check(alerts.Every == legacyAlerts && !alerts.Quota && !alerts.Codex && !alerts.Script && alerts.ComputerCare==legacyCare &&
                !alerts.Coordinate && alerts.Suggestions.Enabled==legacyTips && File.Exists(Path.Combine(target,"todos.json"))==legacyTodos &&
                !File.Exists(Path.Combine(target,"frontier.json")) && File.Exists(Path.Combine(target,"topics.json"))==legacyTopics &&
                !Directory.Exists(Path.Combine(target,"TaskSignals")),"legacy choices restored without new sources");
            if (legacyTodos) Check(new TodoStore(target).List.Items.Single().Id==new TodoStore(source).List.Items.Single().Id,
                "to-do identity preserved");
            if (version.FileMinorPart is 10 or 11 or 12 or 13)
            {
                Press(card,"More"); Press(card,"MeetingLink");
                Check(FindControl(card,"MeetingHeading").Current.Name.Contains("How long"),"meeting off on upgrade");
                Press(card,"Back"); Press(card,"WaitLink"); Press(card,"TopicLink");
                if (legacyTopics)
                {
                    var previous=Topics.Load(Path.Combine(source,"topics.json")).Items.Single();
                    Check(FindControl(card,"LocalInvite").Current.Name.Contains("Turn off") &&
                        Topics.Load(Path.Combine(target,"topics.json")).Items.Single().Id==previous.Id,
                        "1.11 explicit local consent and project identity retained");
                    Press(card,"Topic"+previous.Id.ToString("N"));
                    Check(FindControl(card,"RecallText").Current.Name=="Check export","1.11 project reminder retained");
                    Press(card,"Back");
                }
                else Check(!FindControl(card,"LocalInvite").Current.IsEnabled && !File.Exists(Path.Combine(target,"topics.json")),
                    "upgrade has no personal data and no invitation consent");
                Press(card,"Back"); Press(card,"NewsLink");
                Check(FindControl(card,"ReadNews").Current.Name.Contains("Read once") &&
                    !File.Exists(Path.Combine(target,"frontier.json")),"upgrade opens news offline without consent or fetching");
                Press(card,"Back"); Press(card,"Back"); Press(card,"Back");
            }
            if (legacyAlerts)
            {
                Press(card,"More"); Press(card,"ReminderLink"); Press(card,"Sources");
                Check(((TogglePattern)FindControl(card,"QuotaEnabled").GetCurrentPattern(TogglePattern.Pattern))
                    .Current.ToggleState==ToggleState.Off,"migration keeps quota off");
                Press(card,"Back"); Press(card,"Back"); Press(card,"CareLink");
                Check(((TogglePattern)FindControl(card,"CareEnabled").GetCurrentPattern(TogglePattern.Pattern))
                    .Current.ToggleState==(legacyCare ? ToggleState.On : ToggleState.Off),"migration retains PC care selection");
                Press(card,"GateLink");
                Check(((TogglePattern)FindControl(card,"GateEnabled").GetCurrentPattern(TogglePattern.Pattern))
                    .Current.ToggleState==ToggleState.Off,"coordination stays off on upgrade");
                Press(card,"Back");
                Press(card,"Back"); Press(card,"Back");
            }
            Press(card,"End");
            Press(card,"ConfirmEnd");
            if (version.FileMinorPart is 12 or 13)
            {
                Check(FindControl(card,"Start").Current.Name.Contains("25 min") &&
                    Topics.Load(Path.Combine(target,"topics.json")).Items.Single().FocusMinutes==null,
                    "missing length settings inherit 25 minutes and keep the legacy project");
                Press(card,"More"); Press(card,"Records");
                long seconds=before.ActiveTicks/TimeSpan.TicksPerSecond+legacyData.History.Single().Recorded!.Value;
                Check(FindControl(card,"PeriodTotal").Current.Name==Garden.Duration(seconds),
                    $"1.{version.FileMinorPart} paused timer appears once in the new studio");
                Press(card,"PawTab"); Press(card,"WeekView");
                string date=before.Started.LocalDateTime.ToString("yyyyMMdd",System.Globalization.CultureInfo.InvariantCulture);
                Press(card,"Paw"+date);
                long daySeconds=before.ActiveTicks/TimeSpan.TicksPerSecond+
                    (legacyData.History.Single().Started.LocalDateTime.Date==before.Started.LocalDateTime.Date
                        ? legacyData.History.Single().Recorded!.Value : 0);
                Check(FindControl(card,"PeriodTotal").Current.Name==Garden.Duration(daySeconds) &&
                    FindControl(card,"PawTotals").Current.Name.Contains("0 full prints"),
                    "legacy session appears with exact seconds and no artificial print");
                Press(card,"OpenPawDay");
                Press(card,"Result"+before.Id.ToString("N"));
                Field(card,"OutcomeText").SetValue("已校对");
                Press(card,"SaveResult");
                Until(()=>new DiskLibrary(target).Load().History.Single(s=>s.Id==before.Id).Result=="已校对","new outcome saved against original ID");
                Check(new TodoStore(target).List.Items.Single() is { Done:false, Session:null } && before.TodoId==null,
                    "matching title does not link or complete legacy to-do");
                Press(card,"Back"); Press(card,"Back"); Press(card,"Back");
            }
            QuitFromHome(card);
            Check(current.WaitForExit(5000),"candidate exited");
            var records=new DiskLibrary(target).Load().History;
            if (version.FileMinorPart is 12 or 13)
            {
                var prior=legacyData.History.Single();
                Check(records.Length==2 && records[0].Id==prior.Id && records[0].Recorded==prior.Recorded &&
                    records[0].Feedback==prior.Feedback && records[0].Task==prior.Task && records[0].Kind==prior.Kind,
                    "earlier history remains intact after new outcome");
            }
            var after=records.Single(s=>s.Id==before.Id);
            Check(after.Id == before.Id && after.ActiveTicks == before.ActiveTicks &&
                after.Task == before.Task && after.Note == before.Note,"same session saved once with exact elapsed time");
            return 0;
        }
        finally { if (!current.HasExited) current.Kill(); }
    }

    private static int RunPackage(string exe)
    {
        var cwd = Path.GetDirectoryName(exe)!;
        string data = Path.Combine(cwd,"Data");
        Check(!Directory.Exists(data) && File.Exists(Path.Combine(cwd,"coreclr.dll")),"clean self-contained directory");
        using var lower = new Form { ShowInTaskbar = false, FormBorderStyle = FormBorderStyle.None,
            StartPosition = FormStartPosition.Manual, Bounds = Screen.PrimaryScreen!.WorkingArea };
        int clicks = 0;
        using var button = new Button { Dock = DockStyle.Fill };
        button.Click += (_,_) => clicks++;
        lower.Controls.Add(button);
        lower.Show();
        Application.DoEvents();
        using var app = Spawn(desktop,exe,"",cwd);
        try
        {
            nint pet = 0;
            Until(() => (pet = FindOwned(app.Id,"时景 · 栗子")) != 0 && IsWindowVisible(pet),"pet visible");
            Check(FindOwned(app.Id,"时景 · Focus Garden")==0,"no startup card");
            using (var second = Spawn(desktop,exe,"",cwd))
                Check(second.WaitForExit(6000) && !app.HasExited,"second launch exits, original alive");
            Check(app.Modules.Cast<ProcessModule>().Any(m => m.ModuleName == "coreclr.dll" &&
                string.Equals(Path.GetDirectoryName(m.FileName),cwd,StringComparison.OrdinalIgnoreCase)),"local runtime loaded");
            Check(SendMessage(pet,0x21,0,0)==3,"MA_NOACTIVATE");
            Rectangle Bounds()
            {
                Native.GetWindowRect(pet,out var r);
                return r.Bounds;
            }
            Point At(int x,int y)
            {
                var b = Bounds();
                return new(b.Left + (int)((x+.5)*b.Width/125),b.Top+(int)((y+.5)*b.Height/72));
            }
            int expected = 0;
            void Hit(int x,int y,bool pass,string description)
            {
                Point p = At(x,y);
                nint hit = WindowFromPoint(p);
                var target = pass ? button.Handle : pet;
                Log($"{description} expected {target:X}, hit {hit:X}");
                Check(hit == target,"routing " + description);
                Mouse(hit,0x201,p);
                Mouse(hit,0x202,p);
                Application.DoEvents();
                if (pass) expected++;
                Check(clicks == expected,"button count " + expected);
            }
            void Sequence(bool through)
            {
                Hit(52,51,true,"handle");
                Hit(75,49,through,"cat");
                Hit(40,51,through,"cup");
                Hit(1,1,true,"corner");
            }
            Sequence(false);
            var before = Bounds();
            var down = At(75,49);
            var moved = new Point(down.X-120,down.Y-70);
            Mouse(pet,0x201,down);
            Mouse(pet,0x200,moved);
            Mouse(pet,0x202,moved);
            Check(Bounds().Left == before.Left-120 && Bounds().Top == before.Top-70,"drag");
            const int tray = 0x8011;
            nint card = 0;
            void Toggle()
            {
                // The isolated desktop has no Explorer for v4 negotiation.
                // Simulate the legacy icon callback, not a global mouse click.
                PostMessage(pet,tray,1,0x202);
                Thread.Sleep(250);
            }
            Toggle();
            Until(() => (card=FindOwned(app.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"tray callback opened card");
            AutomationElement Control(string id) => FindControl(card,id);
            void Invoke(string id) => Press(card,id);
            void Change(string id)
            {
                ((TogglePattern)Control(id).GetCurrentPattern(TogglePattern.Pattern)).Toggle();
                Thread.Sleep(120);
            }
            Check(Control("TaskName").Current.Name.Contains("选填"),"task has a spoken label");
            Invoke("CloseCard");
            PostMessage(pet,tray,1,0x205);
            Until(() => IsWindowVisible(card),"tray context menu");
            Check(Control("QuickFocus").Current.Name.Contains("25"),"shortcut duration");
            Invoke("QuickOpen");
            Invoke("CloseCard");
            Mouse(pet,0x205,At(75,49));
            Until(() => IsWindowVisible(card),"pet right click opens desktop settings");
            Check(Control("ShowPet").Current.IsEnabled,"pet settings available");
            Change("Through");
            Until(() => (Native.GetWindowLong(pet,Native.ExStyle)&Native.Transparent)!=0,"enabled click-through");
            Toggle();
            Until(() => !IsWindowVisible(card),"card closed");
            Sequence(true);
            Toggle();
            Invoke("RecoverPet");
            Until(() => (Native.GetWindowLong(pet,Native.ExStyle)&Native.Transparent)==0,"tray restored interaction");
            Invoke("Options");
            ((ValuePattern)Control("Minutes").GetCurrentPattern(ValuePattern.Pattern)).SetValue("1");
            Invoke("ApplyMinutes");
            var elapsed = Stopwatch.StartNew();
            Invoke("Start");
            var library = new DiskLibrary(data);
            // Do not hold a deny-delete handle while the shipped process is
            // atomically replacing a checkpoint. Only sharing violations are
            // transient. Validate the settled file with the normal loader.
            bool Observed(Func<Library,bool> match)
            {
                try
                {
                    using var stream=new FileStream(Path.Combine(data,"focus.json"),FileMode.Open,
                        FileAccess.Read,FileShare.ReadWrite | FileShare.Delete);
                    return match(System.Text.Json.JsonSerializer.Deserialize<Library>(stream)
                        ?? throw new InvalidDataException("Missing focus data"));
                }
                catch (IOException e) when ((e.HResult & 0xffff) is 32 or 33) { return false; }
            }
            Until(() => Observed(snapshot => snapshot.Active?.Seconds==60),"real 60s started");
            Invoke("More");
            Invoke("Desktop");
            Change("ShowPet");
            Until(() => !IsWindowVisible(pet),"hidden while timing");
            Toggle();
            Thread.Sleep(1700);
            Toggle();
            Until(() => IsWindowVisible(card),"reopened during focus");
            Invoke("RecoverPet");
            Toggle();
            Until(() => IsWindowVisible(pet) && !IsWindowVisible(card),"tray restored hidden pet");
            Until(() => Observed(snapshot => snapshot.History.Length > 0),"timer expired",70);
            Log($"elapsed incl. UI Automation invoke {elapsed.Elapsed.TotalSeconds:F2}s");
            var saved = library.Load();
            Check(saved.Active==null && saved.History.Single() is { Completed:true, Recorded:60 } &&
                saved.History[0].Ended == saved.History[0].Started.AddMinutes(1),"one 60s entry, exact deadline");
            Check(!IsWindowVisible(card),"no card popped up at deadline");
            Toggle();
            Check(Control("Start").Current.Name.Contains("25"),"default 25 after trial");
            QuitFromHome(card);
            Check(app.WaitForExit(5000),"tray quit");
            using var reopened = Spawn(desktop,exe,"",cwd);
            try
            {
                Until(() => (pet=FindOwned(reopened.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"relaunch");
                Check(Bounds().Left==before.Left-120 && Bounds().Top==before.Top-70,"restored position");
                Check(library.Load().History.Length==1,"no duplicate entry");
                Toggle();
                Until(() => (card=FindOwned(reopened.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"reopened tray card");
                QuitFromHome(card);
                Check(reopened.WaitForExit(5000),"clean relaunch exit");
            }
            finally { if (!reopened.HasExited) reopened.Kill(); }
            // Reopen the shipped executable for running and paused recovery.
            void WithCard(Action action, string? confirm = null)
            {
                using var trial = Spawn(desktop,exe,"",cwd);
                try
                {
                    Until(() => (pet=FindOwned(trial.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"process ready");
                    Toggle();
                    Until(() => (card=FindOwned(trial.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"card ready");
                    action();
                    QuitFromHome(card,confirm);
                    Check(trial.WaitForExit(5000),"quit from card");
                }
                finally { if (!trial.HasExited) trial.Kill(); }
            }
            WithCard(() => Invoke("Start"),"ConfirmQuit");
            var original = library.Load().Active!;
            Thread.Sleep(1850);
            WithCard(() =>
            {
                Invoke("Pause");
                Until(() => Observed(snapshot => snapshot.Active?.Paused == true),"pause saved");
                var paused = library.Load().Active!;
                Check(paused.Paused && paused.Id == original.Id &&
                    paused.ActiveTicks > original.ActiveTicks + TimeSpan.TicksPerSecond,"counted time while closed");
            });
            var frozen = library.Load().Active!;
            Thread.Sleep(1250);
            WithCard(() =>
            {
                Invoke("End");
                Invoke("CancelEnd");
                Check(library.Load().Active!.Id == frozen.Id,"cancel retained session");
                Invoke("End");
                Invoke("ConfirmEnd");
                Until(() => Observed(snapshot => snapshot.Active == null),"confirmed end saved");
                var result = library.Load().History.Last();
                Check(result.Id == frozen.Id && !result.Completed && result.ActiveTicks == frozen.ActiveTicks,
                    "paused reopen, early end excludes downtime");
            });
            WithCard(() => Invoke("Start"),"PauseQuit");
            Check(library.Load().Active is { Paused:true },"pause and quit saved");
            return 0;
        }
        finally { if (!app.HasExited) app.Kill(); }
    }
}
