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
    private static int CheckPawPackage(string exe)
    {
        string cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        Check(!Directory.Exists(data),"new clean folder for paw trial");
        var disk=new DiskLibrary(data);
        nint card=0;
        void Open(Process app)
        {
            nint pet=0;
            Until(()=>(pet=FindOwned(app.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            PostMessage(pet,0x8011,1,0x202);
            Until(()=>(card=FindOwned(app.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"card ready");
        }
        void Click(string id)=>Press(card,id);
        string Name(string id)=>FindControl(card,id).Current.Name;
        ValuePattern Input(string id)=>(ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
        Guid todo,session;
        using (var first=Spawn(desktop,exe,"",cwd))
        {
            try
            {
                Open(first);
                Click("Options"); Input("Minutes").SetValue("31"); Click("SavePersonal");
                Check(Name("Start").Contains("31 分钟"),"new personal default on home");
                Input("TaskName").SetValue("虚构的私人清单"); Click("SaveTask");
                todo=new TodoStore(data).List.Items.Single().Id;
                Click("TodoLink"); Click("Use"+todo.ToString("N")); Click("LinkProject");
                Input("TopicName").SetValue("虚构项目"); Click("AddProject"); Click("AssignTodo");
                Click("Back"); Click("Back"); Click("Options");
                Check(Name("DefaultDetails").Contains("虚构项目"),"scope visible for explicit to-do project");
                Input("Minutes").SetValue("46"); Click("SaveProject");
                Check(Name("Start").Contains("46 分钟"),"project override on home");
                Click("Options"); Click("Preset10"); Click("Start");
                var running=disk.Load().Active!;
                session=running.Id;
                Check(running is { Task:"",Seconds:600 } && running.TodoId==todo,"one-time timer with ID only");
                Click("AddTitle");
                Check(Input("SessionTitle").Current.Value=="","blank private title editor");
                Input("SessionTitle").SetValue("新标题"); Click("SaveTitle"); Click("Pause");
                Until(()=>disk.Load().Active is { Task:"新标题",Paused:true },"new title only on current timer");
                Click("End"); Click("ConfirmEnd");
                Until(()=>disk.Load().History.SingleOrDefault()?.Id==session,"saved once in history");
                QuitFromHome(card);
                Check(first.WaitForExit(6000),"first launch ended");
            }
            finally { if (!first.HasExited) first.Kill(); }
        }

        using var second=Spawn(desktop,exe,"",cwd);
        try
        {
            Open(second);
            Check(Name("Start").Contains("31 分钟"),"personal default restored on restart");
            Click("TodoLink"); Click("Use"+todo.ToString("N"));
            Check(Name("Start").Contains("46 分钟"),"project default restored by linked ID only");
            Input("TaskName").SetValue("different"); Input("TaskName").SetValue("");
            Check(Name("Start").Contains("31 分钟"),"detaching restores personal length");
            Click("TodayLink"); Click("PawTab");
            var saved=disk.Load().History.Single();
            string date=saved.Started.LocalDateTime.ToString("yyyyMMdd",System.Globalization.CultureInfo.InvariantCulture);
            Click("Paw"+date);
            Check(Name("PeriodTotal")==Garden.Duration(saved.Recorded!.Value) && Name("PawTotals").Contains("0 枚"),
                "calendar shows saved short day and original seconds");
            Click("WeekView"); Click("Paw"+date); Click("OpenPawDay");
            Click("Result"+session.ToString("N"));
            Check(Name("OutcomeSummary").EndsWith(Garden.Duration(saved.Recorded.Value)),"chart routes to the original session");
            Click("Back"); Click("Back");
            QuitFromHome(card);
            Check(second.WaitForExit(6000),"second launch ended");
            Check(new TodoStore(data).List.ById(todo) is { Title:"虚构的私人清单", Done:false } &&
                saved.Task=="新标题" && !System.Text.RegularExpressions.Regex.Unescape(
                    File.ReadAllText(Path.Combine(data,"focus.json"))).Contains("虚构的私人清单") &&
                !Topics.Load(Path.Combine(data,"topics.json")).Invites && !File.Exists(Path.Combine(data,"reminders.json")),
                "no to-do mutation, private title import or automatic subscription");
            return 0;
        }
        finally { if (!second.HasExited) second.Kill(); }
    }
}
