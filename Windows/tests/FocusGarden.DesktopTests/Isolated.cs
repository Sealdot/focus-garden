using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

// A private, never switched-to Win32 desktop. No SendInput, desktop capture or live user apps.
internal static partial class Isolated
{
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    private struct Startup
    {
        public int Size;
        public string? Reserved, Desktop, Title;
        public uint X,Y,Width,Height,CharsX,CharsY,Fill,Flags;
        public ushort Show,Bytes;
        public nint Extra,In,Out,Error;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct ProcessInfo { public nint Process, Thread; public int Id, ThreadId; }
    [DllImport("user32",CharSet=CharSet.Unicode,SetLastError=true)]
    private static extern nint CreateDesktop(string name,nint device,nint mode,int flags,int access,nint security);
    [DllImport("user32")] private static extern bool CloseDesktop(nint desk);
    [DllImport("user32")] private static extern nint GetThreadDesktop(uint id);
    [DllImport("kernel32")] private static extern uint GetCurrentThreadId();
    [DllImport("kernel32")] private static extern uint SetErrorMode(uint mode);
    [DllImport("user32",CharSet=CharSet.Unicode)] private static extern bool GetUserObjectInformation(
        nint handle,int index,StringBuilder name,int length,out int size);
    [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]
    private static extern bool CreateProcess(string? exe,StringBuilder command,nint pa,nint ta,bool inherit,
        uint flags,nint environment,string cwd,ref Startup info,out ProcessInfo process);
    [DllImport("kernel32")] private static extern bool CloseHandle(nint h);

    private static Process Spawn(string desktop, string exe, string args, string cwd)
    {
        var info = new Startup { Size = Marshal.SizeOf<Startup>(), Desktop = desktop };
        if (!CreateProcess(exe,new StringBuilder($"\"{exe}\" {args}"),0,0,false,0x08000000,0,cwd,ref info,out var p))
            throw new System.ComponentModel.Win32Exception();
        try { var child = Process.GetProcessById(p.Id); _ = child.Handle; return child; }
        finally { CloseHandle(p.Thread); CloseHandle(p.Process); }
    }

    [DllImport("kernel32")] private static extern bool GetExitCodeProcess(nint process,out int result);
    private static string folder = "", desktop = "", role = "";
    private static void Log(string message) => File.AppendAllText(Path.Combine(folder,role+".log"),message+"\n");
    private static void Check(bool ok,string what)
    {
        if (!ok) throw new InvalidOperationException(what);
        Log("PASS " + what);
    }

    [STAThread]
    public static int Main(string[] args)
    {
        SetErrorMode(3);
        if (args[0] != "worker")
        {
            folder = Path.GetFullPath(args[1]);
            Directory.CreateDirectory(folder);
            if (args[0] == "tray") return CheckShellIcon();
            var roles = args[0] == "resources" ? new[] { "idle","focus","hidden" } : new[] { args[0] };
            var runs = roles.Select(r =>
            {
                var name = "GardenTest" + Guid.NewGuid().ToString("N");
                nint desk = CreateDesktop(name,0,0,0,0x01ff,0);
                if (desk == 0) throw new System.ComponentModel.Win32Exception();
                var assembly = typeof(Isolated).Assembly.Location;
                var command = $"\"{assembly}\" worker {name} {r} \"{folder}\"";
                if (args.Length > 2) command += $" \"{Path.GetFullPath(args[2])}\"";
                if (args.Length > 3) command += $" \"{Path.GetFullPath(args[3])}\"";
                var child = Spawn(name,Path.Combine(Environment.GetEnvironmentVariable("DOTNET_ROOT")!,"dotnet.exe"),command,folder);
                return (desk,child,r);
            }).ToList();
            int failure = 0;
            foreach (var (desk,child,r) in runs)
            {
                using (child)
                {
                    if (!child.WaitForExit(r is "idle" or "focus" or "hidden" or "care-load" or "upgrade" ? 350000 : 260000))
                    { child.Kill(true); failure++; }
                    else if (!GetExitCodeProcess(child.Handle,out int exit) || exit != 0) failure++;
                    CloseDesktop(desk);
                }
                string file = Path.Combine(folder,r+".log");
                if (File.Exists(file)) Console.WriteLine(File.ReadAllText(file));
            }
            return failure;
        }
        desktop = args[1];
        role = args[2];
        folder = args[3];
        try
        {
            var name = new StringBuilder(256);
            Check(desktop.StartsWith("GardenTest") && GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),
                2,name,512,out _) && name.ToString() == desktop,"private desktop");
            Native.SetProcessDpiAwarenessContext(-4);
            RenderOptions.ProcessRenderMode = RenderMode.SoftwareOnly;
            if (role == "typing") return RunTyping(args[4]);
            if (role == "package") return RunPackage(args[4]);
            if (role == "upgrade") return RunUpgrade(args[4],args[5]);
            if (role == "codex") return ProbeCodex();
            if (role == "chat-protocol") return ProbeChat().GetAwaiter().GetResult();
            if (role == "chat-package") return CheckChatPackage(args[4]);
            if (role == "topics-package") return CheckTopicPackage(args[4]);
            if (role == "alert-package") return CheckAlertPackage(args[4]);
            if (role == "care-package") return CheckCarePackage(args[4]);
            if (role == "gate-package") return CheckGatePackage(args[4]);
            if (role == "todo-package") return CheckTodoPackage(args[4]);
            if (role == "paws-package") return CheckPawPackage(args[4]);
            if (role == "studio-package") return CheckStudioPackage(args[4]);
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            var data = Path.Combine(folder,role=="adapter" ? "Data" : role+"-data");
            if (role=="adapter" && Directory.Exists(data)) throw new IOException("Use a fresh adapter fixture");
            if (role == "recovery") SeedRecovery(data);
            using var garden = new Garden(data,false,role is "ui" or "studio" or "paws" or "reminders" or "sync" or "care" or "todos" or "wait" or "chat" or "news" or "originals" or "topics" or "meeting" or "local-invite" ? demo : null,
                () => allowTips,role == "care-load" ? new ComputerCare(PcReadings.Read) : null,
                role is "gate" or "adapter" ? _ => gatePressure : null);
            garden.Articles=new ArticleActions(_=>throw new Exception("Unexpected browser request"),
                _=>throw new Exception("Unexpected clipboard write"));
            app.DispatcherUnhandledException += (_,e) =>
            {
                Log(e.Exception.ToString());
                e.Handled = true;
                app.Shutdown(1);
            };
            if (role == "ui") app.Dispatcher.BeginInvoke(() => RunUi(garden));
            else if (role == "paws") app.Dispatcher.BeginInvoke(() => CheckPaws(garden,data));
            else if (role == "studio") app.Dispatcher.BeginInvoke(() => CheckStudio(garden,data));
            else if (role == "care") app.Dispatcher.BeginInvoke(() => CheckCare(garden,data));
            else if (role == "issues") app.Dispatcher.BeginInvoke(() => CheckIssues(garden,data));
            else if (role == "gate") app.Dispatcher.BeginInvoke(() => CheckGate(garden,data));
            else if (role == "tips") app.Dispatcher.BeginInvoke(() => CheckTips(garden,data));
            else if (role == "adapter") app.Dispatcher.BeginInvoke(() => CheckAdapter(garden));
            else if (role == "todos") app.Dispatcher.BeginInvoke(() => CheckTodos(garden,data));
            else if (role == "wait") app.Dispatcher.BeginInvoke(() => CheckWait(garden,data));
            else if (role == "chat") app.Dispatcher.BeginInvoke(() => CheckChat(garden,data));
            else if (role == "news") app.Dispatcher.BeginInvoke(() => CheckNews(garden,data));
            else if (role == "originals") app.Dispatcher.BeginInvoke(() => CheckOriginals(garden,data));
            else if (role == "topics") app.Dispatcher.BeginInvoke(() => CheckTopics(garden,data));
            else if (role == "meeting") app.Dispatcher.BeginInvoke(() => CheckMeeting(garden,data));
            else if (role == "local-invite") app.Dispatcher.BeginInvoke(() => CheckInvitations(garden,data));
            else if (role == "sync") app.Dispatcher.BeginInvoke(() => CheckAlertSync(garden,data));
            else if (role == "reminders") app.Dispatcher.BeginInvoke(() => CheckReminders(garden,data));
            else if (role == "recovery") app.Dispatcher.BeginInvoke(() => CheckRecovery(garden,data));
            else Sample(garden);
            int result=app.Run();
            if (role=="originals")
                Check(garden.Quitting && garden.Stories.Items.Count==0 && garden.Stories.Current==null,
                    "quit drops recent stories before disposal");
            return result;
        }
        catch (Exception e) { Log(e.ToString()); return 1; }
    }

    private static void Sample(Garden garden)
    {
        int samples = 0;
        if (role == "care-load")
        {
            garden.Care.Changed += () => { if (garden.Care.State.Sampled) samples++; };
            Check(!garden.Care.Running && garden.Reminders.Change(ReminderBook.Empty with { ComputerCare=true }),
                "fresh opt-in for aggregate PC readings only");
        }
        if (role == "focus") Check(garden.Engine.Start(), "25 min");
        if (role == "hidden") garden.Change(garden.Prefs with { Hidden = true });
        garden.Refresh();
        Check(garden.Animating == (role != "hidden"),role + " animation policy");
        var proc = Process.GetCurrentProcess();
        var watch = Stopwatch.StartNew();
        Log($"{role} | seconds, cumulative CPU ms, working set MiB, handles");
        void Record()
        {
            proc.Refresh();
            Log(FormattableString.Invariant($"{watch.Elapsed.TotalSeconds:F1}, {proc.TotalProcessorTime.TotalMilliseconds:F0}, {proc.WorkingSet64/1048576d:F2}, {proc.HandleCount}"));
        }
        Record();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(30) };
        timer.Tick += (_,_) =>
        {
            Record();
            if (watch.Elapsed < TimeSpan.FromSeconds(300)) return;
            timer.Stop();
            Check(garden.Animating == (role != "hidden" && !garden.Care.State.Busy),"final animation policy");
            if (role == "care-load")
            {
                Log($"readings {samples}");
                Check(samples is >= 18 and <= 21 && !garden.Care.State.Incomplete,"native CPU, RAM and disk at low cadence");
                garden.Reminders.Change(ReminderBook.Empty);
                Check(!garden.Care.Running && !garden.Care.State.Sampled,"stopped and cleared readings");
            }
            garden.Quit();
        };
        timer.Start();
    }
}
