using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Windows.Automation;
using FocusGarden.Core;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckTopicPackage(string exe)
    {
        string cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        string file=Path.Combine(data,"topics.json");
        nint card=0;
        void Click(string id)=>Press(card,id);
        ValuePattern Field(string id)=>(ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
        void Run(Action actions)
        {
            using var trial=Spawn(desktop,exe,"",cwd);
            try
            {
                nint pet=0;
                Until(()=>(pet=FindOwned(trial.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
                PostMessage(pet,0x8011,1,0x202);
                Until(()=>(card=FindOwned(trial.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"card ready");
                actions();
                QuitFromHome(card);
                Check(trial.WaitForExit(6000),"portable trial exited normally");
            }
            finally { if (!trial.HasExited) trial.Kill(); }
        }
        var version=FileVersionInfo.GetVersionInfo(exe).ProductVersion;
        Check(!Directory.Exists(data) && !string.IsNullOrWhiteSpace(version),$"clean {version} portable package");
        Run(()=>
        {
            Click("More"); Click("MeetingLink"); Click("Meet60");
            FindControl(card,"EndMeeting");
            Click("Back"); Click("Back");
            Check(FindControl(card,"MeetingStatus").Current.Name.Contains("会议"),"Home displays meeting status");
            Click("More"); Click("WaitLink"); Click("TopicLink");
            Field("TopicName").SetValue("虚构花园");
            Click("AddProject");
            Field("MemoryText").SetValue("核对导出结果"); Click("SaveMemory");
            Until(()=>Topics.Load(file).Items.SingleOrDefault()?.Reminder=="核对导出结果","explicit reminder saved");
            Click("AskReminder");
            string text=Field("ReviewText").Current.Value;
            Check(text.Contains("核对导出结果") && !text.Contains("虚构花园"),"selected check preview omits project name");
            Click("ClearDraft"); Click("Back"); Click("Back");
            Field("TopicName").SetValue("摄影"); Click("AddInterest"); Click("MoreTopic"); Click("Back");
            Click("LocalInvite");
            Until(()=>Topics.Load(file).Invites,"local invitation permission persisted");
            Click("Back"); Click("Back"); Click("Back");
        });
        var saved=Topics.Load(file);
        Check(saved.Items.Length==2 && saved.Items.Single(t=>!t.Project).Preference==Preference.More,"explicit local feedback saved across quit");
        Run(()=>
        {
            Click("More"); Click("MeetingLink");
            Check(FindControl(card,"MeetingHeading").Current.Name.Contains("多久"),"time-limited meeting mode reset on quit");
            Click("Back"); Click("WaitLink"); Click("TopicLink");
            Check(FindControl(card,"LocalInvite").Current.Name.Contains("关闭"),"previous manual invitation choice is visible");
            Click("LocalInvite");
            Until(()=>!Topics.Load(file).Invites,"invitation permission revoked");
            Click("Topic"+saved.Items.Single(t=>t.Project).Id.ToString("N"));
            Check(FindControl(card,"RecallText").Current.Name=="核对导出结果","project reminder recalled after restart");
            Click("ForgetReminder");
            Until(()=>Topics.Load(file).Items.All(t=>t.Reminder.Length==0),"forgotten check removed");
            Click("Back");
            Click("Topic"+saved.Items.Single(t=>!t.Project).Id.ToString("N"));
            Click("ForgetTopic"); Click("ForgetTopic");
            Until(()=>Topics.Load(file).Items.Length==1,"single interest removed");
            Click("Back"); Click("Back"); Click("Back");
        });
        Check(!File.Exists(file+".bak") && !File.Exists(Path.Combine(data,"frontier.json")) &&
            !File.Exists(Path.Combine(data,"reminders.json")) && !Directory.Exists(Path.Combine(data,"TaskSignals")),
            "no topic backup, automatic feed or unrelated task permission");
        return 0;
    }
}
