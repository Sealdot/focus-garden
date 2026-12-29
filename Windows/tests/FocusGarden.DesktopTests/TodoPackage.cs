using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Automation;
using FocusGarden.Core;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckTodoPackage(string exe)
    {
        string cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        nint card=0;
        Check(!Directory.Exists(data),"clean portable package");
        void Open(Process trial)
        {
            nint pet=0;
            Until(()=>(pet=FindOwned(trial.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            PostMessage(pet,0x8011,1,0x202);
            Until(()=>(card=FindOwned(trial.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"card ready");
        }
        void Click(string id) => Press(card,id);
        ValuePattern Field(string id) => (ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
        Guid id;
        using (var app=Spawn(desktop,exe,"",cwd))
        {
            try
            {
                Open(app);
                Field("TaskName").SetValue("虚构清单");
                Click("SaveTask");
                // UIA Invoke queues a dispatcher action. Do not infer a save from
                // the fixed delay in Press or issue the action a second time.
                Until(()=>File.Exists(Path.Combine(data,"todos.json")),"first to-do committed");
                var list=new TodoStore(data).List;
                id=list.Items.Single().Id;
                Check(list.Items[0].Title=="虚构清单" && new DiskLibrary(data).Load().Active==null,"record a to-do without starting");
                Click("TodoLink"); Click("Use"+id.ToString("N"));
                Check(Field("TaskName").Current.Value=="虚构清单","selection fills Home");
                Click("Start");
                FindControl(card,"Note");
                Check(new DiskLibrary(data).Load().Active is { Task:"" } s && s.TodoId==id,"actual timer linked privately");
                Click("More"); Click("WaitLink"); Click("BeginWait");
                Field("WaitNote").SetValue("检查虚构样例");
                Click("WaitTodo"); Click("StoreTodo");
                FindControl(card,"StopWaiting");
                Check(new TodoStore(data).List.Items.Count(t=>t.Wait!=null)==1,"one saved wait check");
                Click("StopWaiting"); Click("ClearWait");
                Click("Back"); Click("Back");
                Click("End"); Click("ConfirmEnd");
                QuitFromHome(card);
                Check(app.WaitForExit(6000),"first exit");
            }
            finally { if (!app.HasExited) app.Kill(); }
        }
        using var reopened=Spawn(desktop,exe,"",cwd);
        try
        {
            Open(reopened);
            Click("ResumeTodo");
            Check(Field("TaskName").Current.Value=="虚构清单","relaunch restores the last linked item");
            Click("TodoLink"); Click("Done"+id.ToString("N")); Click("Back");
            Check(Field("TaskName").Current.Value=="" && new TodoStore(data).List.ById(id)!.Done,"done removes selection");
            QuitFromHome(card);
            Check(reopened.WaitForExit(6000),"second exit");
            Check(new DiskLibrary(data).Load().History.Single().TodoId==id && !File.Exists(Path.Combine(data,"reminders.json")),
                "no duplicate history, sources or network subscriptions");
        }
        finally { if (!reopened.HasExited) reopened.Kill(); }
        return 0;
    }
}
