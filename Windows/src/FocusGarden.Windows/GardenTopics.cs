using System;
using System.IO;
using System.Windows;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal sealed partial class Garden
{
    private string TopicsFile => Path.Combine(directory,"topics.json");
    internal Topics Personal { get; private set; }=Topics.Empty;
    internal bool TopicsUnreadable { get; private set; }
    internal bool TopicsFailed { get; private set; }
    private bool AllowTopics => Personal.CanInvite && !TopicsUnreadable && !TopicsFailed;

    internal void LoadTopics()
    {
        try { Personal=Topics.Load(TopicsFile); TopicsUnreadable=false; }
        catch (Exception e) when (FileProblem(e)) { Personal=Topics.Empty; TopicsUnreadable=true; }
        UpdateNewsTimer();
    }

    internal bool StoreTopics(Topics next)
    {
        if (TopicsUnreadable) return false;
        CancelInvite();
        try { next.Save(TopicsFile); TopicsFailed=false; }
        catch (Exception e) when (FileProblem(e))
        {
            // A failed opt-in never grants permission. Deletion and opt-out still take effect in memory.
            TopicsFailed=true;
            if (next.Invites && !Personal.Invites) next=next with { Invites=false };
        }
        Personal=next;
        UpdateNewsTimer();
        return !TopicsFailed;
    }

    private void InviteTopic()
    {
        if (!AllowTopics || Personal.Pick(News.Rotation,card?.CurrentTodo) is not {} item) return;
        if (!StoreNews(newsGate.ConsumeLocal(News,DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()))) return;
        void OpenTopic()
        {
            NewsTip?.Dismiss();
            if (!Quitting && AllowTopics && Personal.Find(item.Id)==item) Card.OpenTopic(item.Id,tray!=null);
        }
        // Only generic text on the desktop. Even the chosen name stays inside the card.
        var b=new Bubble(OpenTopic,()=>{}) { Title="时景 · Focus Garden" };
        NewsTip?.Close();
        NewsTip=b;
        b.TipOptions.Visibility=Visibility.Visible;
        b.TipOptions.Width=226;
        b.TipOptions.Columns=2;
        b.ExploreTip.Content=L("看一看","View");
        b.ExploreTip.Click+=(_,_)=>OpenTopic();
        b.LaterTip.Visibility=Visibility.Collapsed;
        b.HideTip.Content=L("今天安静","Quiet today");
        b.HideTip.Click+=(_,_)=>QuietToday();
        var line=item.Project ? L("等结果时，想想这次怎么验收？","Plan a quick check while waiting?") :
            L("等结果时，来个小练习吗？","A short exercise while you wait?");
        b.Say(line,Companion.Bounds,18,L("收起邀请","Dismiss invitation"));
    }
}
