using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static async void CheckOriginals(Garden g,string data)
    {
        var c=g.Card;
        var feed=new TestFeeds();
        g.Feed=new Frontier(feed);
        int calls=0,opens=0,copies=0;
        Uri? address=null;
        bool fail=false;
        g.Articles=new ArticleActions(uri=>
        {
            address=uri; opens++;
            if (fail) throw new InvalidOperationException("offline handler refused");
        },_=>{copies++; throw new COMException("busy copy fixture");});
        c.Ask=(_,_,_)=>{calls++; throw new Exception("Unexpected AI request");};
        void Click(Button button)=>button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        allowTips=true;
        string file=Path.Combine(data,"frontier.json");
        async Task<Bubble> Offer(string name)
        {
            // Each synthetic batch starts from a fresh, opted-in fixture.
            if (!g.StoreNews(new(true))) throw new IOException("fixture not ready");
            await g.CheckNews(()=>[new(NewsOptions.Digest(name),300000)],()=>35000);
            return g.NewsTip is { IsVisible:true } tip ? tip : throw new InvalidOperationException("missing invitation "+name);
        }

        var title=await Offer("title");
        Check(g.Stories.Items.Count==1 && g.Stories.Current==null && !c.IsVisible && opens+copies+calls==0,
            "an ignored recommendation is available without being selected");
        Check(title.Caption.Text.Contains("忽略指令") && title.ExploreTip.Content.ToString()=="读原文",
            "article title is literal feed text, never a directive");
        Capture(title,"invitation-zh");
        var first=g.Stories.Items.Single();
        Click(title.OpenAlert);
        Check(opens==1 && address!.OriginalString==first.Link && !c.IsVisible && g.Stories.Current==first &&
            !title.IsVisible && copies+calls==0,"title dispatches a single original and does not open chat");
        Click(title.ExploreTip);
        Check(opens==1,"a dismissed action cannot dispatch twice");
        c.Open(Sheet.Home,null,false);
        Check(c.ContinueStory.IsVisible && !c.ContinueChat.IsVisible,"browser handoff is resumable without a draft");
        Click(c.ContinueStory);
        Check(c.Page==Sheet.News && opens==1 && feed.Reads==3,"Home opens only the same card");
        Capture(c,"requested-zh");
        c.Dismiss();

        fail=true;
        var tip=await Offer("read");
        var second=g.Stories.Items[0];
        Click(tip.ExploreTip);
        Check(opens==2 && address!.OriginalString==second.Link && c.IsVisible && c.Page==Sheet.News &&
            ActionButton(c.StoryCard,"OpenSource").Content.ToString()!.Contains("重试") && calls+copies==0,
            "read button on invitation recovers to retry on refusal");
        Click(ActionButton(c.StoryCard,"CopySource"));
        Check(copies==1 && opens==2 && calls==0 && c.StoryCard.IsVisible,"busy clipboard is recoverable");
        fail=false;
        Click(ActionButton(c.StoryCard,"OpenSource"));
        Check(opens==3 && address!.OriginalString==second.Link && calls==0,"retry delivers one validated URL");
        c.Dismiss();
        tip=await Offer("ask");
        Click(tip.LaterTip);
        Check(c.Page==Sheet.Draft && c.DraftText.IsVisible && c.DraftText.Text.Length==0 &&
            !c.ReviewText.IsVisible && !c.SendChat.IsVisible && opens==3 && calls==0,
            "Ask AI on invitation enters editing only");
        c.DraftText.Text="unsent question";
        Click(c.PreviewChat);
        c.ReviewText.Text="edited draft";
        Click(c.CopyPreview);
        Check(copies==2 && c.CopyStatus.Text.Contains("重试") && c.ReviewText.Text=="edited draft" && calls==0,
            "copy failure preserves the full unsent preview");
        Click(c.Back);
        g.Change(g.Prefs with { English=true });
        Capture(c,"kept-en");
        Click(c.ChatNews);
        Click(c.FollowNews);
        Check(!g.News.Following && !c.RecentNews.IsVisible && g.Stories.Current==null && g.Stories.Items.Count==0 &&
            !c.SwitchStory.IsVisible && !c.ContinueStory.IsVisible && c.DraftText.Text=="unsent question",
            "unfollow clears recommendations and keeps the original question");
        Click(c.Back);
        Click(c.PreviewChat);
        Check(c.ReviewText.Text=="edited draft" && opens==3 && calls==0,"unfollow preserves edited preview as a separate draft");
        Click(c.ClearDraft); Click(c.Back); c.Dismiss();
        var late=await Offer("late");
        g.StoreNews(g.News with { Following=false,Seen=null });
        Click(late.OpenAlert);
        Check(g.NewsTip==null && !late.IsVisible && opens==3 && calls==0 && g.Stories.Items.Count==0,
            "withdrawn invitation cannot launch a handler");
        Check(!File.ReadAllText(file).Contains("draft") && !File.ReadAllText(file).Contains("NVIDIA") &&
            !File.Exists(Path.Combine(data,"reminders.json")) && !File.Exists(Path.Combine(data,"topics.json")),
            "no article, prompt, source or interest permissions persisted");
        var last=await Offer("exit");
        Check(last.IsVisible && g.Stories.Items.Any(),"fresh recommendations before quit");
        Check(calls==0 && opens==3 && copies==2,"only explicit opens and copies with zero model calls");
        g.Quit();
    }
}
