using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Automation;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckStudioPackage(string exe)
    {
        string cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        Check(!Directory.Exists(data),"fresh extraction for studio");
        var disk=new DiskLibrary(data);
        nint card=0;
        void Open(Process app)
        {
            nint pet=0;
            Until(()=>(pet=FindOwned(app.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"studio pet ready");
            PostMessage(pet,0x8011,1,0x202);
            Until(()=>(card=FindOwned(app.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"studio card ready");
        }
        void Click(string id)=>Press(card,id);
        ValuePattern Input(string id)=>(ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
        Guid todo,session;
        using (var app=Spawn(desktop,exe,"",cwd))
        {
            try
            {
                Open(app);
                Click("TodayLink"); Click("StudioFocus");
                Input("TaskName").SetValue("虚构专注");
                Click("SaveTask");
                Until(()=>File.Exists(Path.Combine(data,"todos.json")),"new to-do saved");
                todo=new TodoStore(data).List.Items.Single().Id;
                Click("TodoLink"); Click("Use"+todo.ToString("N"));
                Click("BreakMode"); Click("Start"); Click("End"); Click("ConfirmEnd");
                Check(disk.Load().History.Length==0 && Input("TaskName").Current.Value=="虚构专注",
                    "break keeps private to-do draft and no history");
                Click("CountUpMode"); Click("Start");
                Input("Note").SetValue("核对配色");
                Until(()=>FindControl(card,"Time").Current.Name!="00:00" &&
                    !FindControl(card,"Time").Current.Name.Contains("00:00"),"real count-up ticks");
                Click("Pause");
                var active=disk.Load().Active!;
                Check(active is { Kind:TimerKind.CountUp, Paused:true, Task:"" } && active.TodoId==todo,"private paused count-up committed");
                session=active.Id;
                QuitFromHome(card);
                Check(app.WaitForExit(6000),"quit paused count-up");
            }
            finally { if (!app.HasExited) app.Kill(); }
        }
        using (var app=Spawn(desktop,exe,"",cwd))
        {
            try
            {
                Open(app);
                Check(FindControl(card,"Pause").Current.Name=="继续" && Input("Note").Current.Value=="核对配色",
                    "relaunch restores count-up and hand note");
                var frozen=disk.Load().Active!.ActiveTicks;
                Click("End");
                Until(()=>disk.Load().History.Length==1,"direct save after restart");
                var saved=disk.Load().History.Single();
                Check(saved.Id==session && saved.ActiveTicks==frozen && saved.Recorded>0 && saved.Task=="",
                    "exactly one session at original pause cut-off");
                Click("More"); Click("Records");
                Check(FindControl(card,"PeriodTotal").Current.Name==Garden.Duration(saved.Recorded!.Value),"exact total in packaged studio");
                Click("Result"+session.ToString("N"));
                Input("OutcomeText").SetValue("初稿完成");
                Click("RoundDone");
                Click("SaveResult");
                Until(()=>disk.Load().History.Single() is { Feedback:FocusFeedback.Done,Result:"初稿完成" },"outcome committed");
                Check(!new TodoStore(data).List.ById(todo)!.Done,"to-do remains open after outcome");
                Click("Back"); Click("Back"); Click("Back");
                Click("TodoLink"); Click("Done"+todo.ToString("N")); Click("Back");
                QuitFromHome(card);
                Check(app.WaitForExit(6000),"quit after independent completion");
            }
            finally { if (!app.HasExited) app.Kill(); }
        }
        using var last=Spawn(desktop,exe,"",cwd);
        try
        {
            Open(last);
            Click("HomeResult");
            Check(Input("OutcomeText").Current.Value=="初稿完成" && FindControl(card,"OutcomeTodo").Current.Name.Contains("已完成"),
                "saved outcome and completion survive restart");
            Click("Back");
            QuitFromHome(card);
            Check(last.WaitForExit(6000),"studio exited");
            var record=disk.Load().History.Single();
            Check(record.Id==session && record is { Note:"核对配色",Task:"",Result:"初稿完成" } &&
                !File.Exists(Path.Combine(data,"reminders.json")) && !Directory.Exists(Path.Combine(data,"TaskSignals")),
                "original ID and private title preserved with no task integrations");
            return 0;
        }
        finally { if (!last.HasExited) last.Kill(); }
    }
}
