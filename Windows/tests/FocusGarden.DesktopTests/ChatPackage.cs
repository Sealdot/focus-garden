using System;
using System.IO;
using System.Windows.Automation;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static int CheckChatPackage(string exe)
    {
        string cwd=Path.GetDirectoryName(exe)!;
        string data=Path.Combine(cwd,"Data");
        Check(!Directory.Exists(data),"fresh portable archive");
        using var trial=Spawn(desktop,exe,"",cwd);
        try
        {
            nint pet=0,card=0;
            Until(()=>(pet=FindOwned(trial.Id,"时景 · 栗子"))!=0 && IsWindowVisible(pet),"pet ready");
            void Open()
            {
                PostMessage(pet,0x8011,1,0x202);
                Until(()=>(card=FindOwned(trial.Id,"时景 · Focus Garden"))!=0 && IsWindowVisible(card),"card ready");
            }
            void Click(string id)=>Press(card,id);
            ValuePattern Text(string id)=>(ValuePattern)FindControl(card,id).GetCurrentPattern(ValuePattern.Pattern);
            Open();
            Click("More"); Click("WaitLink"); Click("DraftLink");
            Text("DraftText").SetValue("纯本地样例");
            Click("PreviewChat");
            Check(Text("ReviewText").Current.Value=="纯本地样例","actual archive review without invoking Codex");
            Text("ReviewText").SetValue(new string('问',1067));
            Check(!FindControl(card,"SendChat").Current.IsEnabled,"actual archive UTF-8 budget blocks overlong message");
            Text("ReviewText").SetValue("已编辑的本地样例");
            Check(FindControl(card,"SendChat").Current.IsEnabled,"edited question can be confirmed explicitly");
            Click("ReviseChat"); Click("CollapseChat");
            Until(()=>!IsWindowVisible(card),"collapsed");
            System.Threading.Thread.Sleep(420);
            Open();
            Check(FindControl(card,"ContinueChat").Current.Name.Contains("继续聊天"),"home offers continuation");
            Click("ContinueChat");
            Check(Text("DraftText").Current.Value=="纯本地样例","unsent draft restored");
            Click("PreviewChat");
            Check(Text("ReviewText").Current.Value=="已编辑的本地样例","edited preview restored");
            Click("ReviseChat"); Click("ClearDraft");
            Check(!FindControl(card,"PreviewChat").Current.IsEnabled && Text("DraftText").Current.Value=="","clear conversation and draft");
            Click("ChatNews");
            Check(FindControl(card,"FollowNews").Current.Name.Contains("关注并看一条") &&
                FindControl(card,"ReadNews").Current.Name.Contains("只看这一次"),"two separate choices without fetching");
            Click("Back"); Click("Back");
            QuitFromHome(card);
            Check(trial.WaitForExit(6000),"exit without pending draft");
            Check(!File.Exists(Path.Combine(data,"frontier.json")) && !File.Exists(Path.Combine(data,"reminders.json")),
                "navigation and edits neither subscribe nor connect a task source");
        }
        finally { if (!trial.HasExited) trial.Kill(); }
        return 0;
    }
}
