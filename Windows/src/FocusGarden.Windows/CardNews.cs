using System;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private CancellationTokenSource? reading;
    private Story? story;
    private bool noStories,switchExplain;
    private bool? storyEnglish;
    internal Frontier? Feed { get => garden.Feed; set => garden.Feed=value; }

    private void BindNews()
    {
        NewsLink.Click+=(_,_)=>Go(Sheet.News,NewsLink);
        ReadNews.Click+=async (_,_)=>await ReadStory();
        FollowNews.Click+=async (_,_) =>
        {
            if (garden.News.Following)
            {
                StopReading();
                garden.StoreNews(garden.News with { Following=false,Seen=null });
            }
            else if (!garden.NewsFailed && garden.StoreNews(garden.News with { Following=true })) await ReadStory();
            ShowNews();
        };
        QuietNews.Click+=(_,_) =>
        {
            if (garden.News.QuietUntil>DateTimeOffset.UtcNow.ToUnixTimeMilliseconds())
                garden.StoreNews(garden.News with { QuietUntil=0 });
            else garden.QuietToday();
            ShowNews();
        };
        RetryNews.Click+=(_,_) =>
        {
            if (garden.NewsUnreadable) garden.LoadNews();
            else garden.StoreNews(garden.News);
            ShowNews();
        };
        KeepChat.Click+=(_,_)=>{ SwitchStory.Visibility=Visibility.Collapsed; Go(Sheet.Draft,KeepChat); };
        ChangeChat.Click+=(_,_)=>StartArticle(switchExplain,true);
    }

    private void StopReading()
    {
        reading?.Cancel();
        reading=null;
        SwitchStory.Visibility=Visibility.Collapsed;
    }

    internal void StopNews()
    {
        StopReading();
        ClearChat();
    }

    internal void OpenStory(Story item,bool explain,bool activate)
    {
        story=item;
        storyEnglish=null;
        noStories=false;
        Open(Sheet.News,garden.Companion.Bounds,activate);
        if (explain && story!=null) StartArticle(true);
    }

    private async Task ReadStory()
    {
        if (reading!=null || Page!=Sheet.News) return;
        StopReading();
        using var stop=new CancellationTokenSource();
        reading=stop;
        noStories=false;
        story=null;
        storyEnglish=null;
        ShowNews();
        try
        {
            Feed ??=new Frontier();
            var item=await Feed.Read(DateTimeOffset.UtcNow,stop.Token);
            if (stop!=reading || stop.IsCancellationRequested || garden.Quitting) return;
            story=item;
            noStories=item==null;
            if (noStories) garden.NewsUnavailable();
            if (item!=null && garden.News.Following) garden.StoreNews(garden.News.Remember(item));
        }
        catch (OperationCanceledException) { }
        finally
        {
            if (stop==reading)
            {
                reading=null;
                if (!garden.Quitting && Page==Sheet.News) ShowNews();
            }
        }
    }

    private void StartArticle(bool explain,bool confirmed=false)
    {
        if (story==null || !story.Recent(DateTimeOffset.UtcNow)) { ShowNews(); return; }
        if (HasChat && !confirmed && (conversation.Article?.Id!=story.Id || explain && DraftText.Text.Length!=0))
        {
            switchExplain=explain;
            SwitchStory.Visibility=Visibility.Visible;
            KeepChat.Focus();
            return;
        }
        if (confirmed || conversation.Article?.Id!=story.Id) ClearChat(story);
        Go(Sheet.Draft,ReadNews);
        if (!explain) return;
        DraftText.Text=story.Prompt(garden.Prefs.English)+" "+L("请解释原理，区分文章主张和背景知识。","Explain why. Separate the author's claims from background.");
        Review();
    }

    private void ShowNews()
    {
        if (Page!=Sheet.News) return;
        if (story!=null && !story.Recent(DateTimeOffset.UtcNow)) story=null;
        bool following=garden.News.Following;
        NewsHelp.Text=L("只看一次会联网读取 Hugging Face 论文、博客和 NVIDIA 开发者博客。关注后，等待满 5 分钟且空闲时也会读取并邀请。只取近 14 天的公开列表，不带任务或聊天。",
            "One visit fetches public Hugging Face papers and posts and the NVIDIA developer blog. Follow to fetch and invite when idle after a 5-minute wait. Only public lists from the last 14 days. No tasks or chat.");
        ReadNews.IsEnabled=reading==null;
        ReadNews.Content=reading!=null ? L("正在读取…","Reading…") : story!=null ? L("换一条","Next story") :
            following ? L("看一条","Read a story") : L("只看这一次","Read once");
        FollowNews.Content=following ? L("已关注 · 取消关注","Following · Unfollow") : L("关注并看一条","Follow and read");
        FollowNews.IsEnabled=following || reading==null && !garden.NewsFailed && !garden.NewsUnreadable;
        QuietNews.Visibility=ShowIf(following);
        QuietNews.Content=garden.News.QuietUntil>DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() ?
            L("今天已静默 · 恢复邀请","Quiet today · Resume invitations") : L("今天安静","Quiet today");
        NewsWarning.Visibility=RetryNews.Visibility=ShowIf(garden.NewsUnreadable || garden.NewsFailed);
        NewsWarning.Text=garden.NewsUnreadable ? L("关注设置无法读取，已暂停邀请。","Settings unavailable. Invitations paused.") :
            L("设置未保存。已暂停邀请，请在退出前重试。","Unsaved settings. Invitations paused. Retry before quitting.");
        RetryNews.Content=L("重试","Retry");
        NewsStatus.Text=noStories ? L("暂时没有可用内容，请稍后再试。","No stories available. Try later.") : "";
        if (story==null) { StoryCard.Children.Clear(); return; }
        if (storyEnglish==garden.Prefs.English) return;
        storyEnglish=garden.Prefs.English;
        SwitchHelp.Text=L("要换到这篇文章吗？这会清空当前聊天和草稿。","Switch to this story? This clears the current chat and draft.");
        KeepChat.Content=L("保留并返回原对话","Keep current chat");
        ChangeChat.Content=L("清空并切换","Clear and switch");
        var panel=new StackPanel();
        panel.Children.Add(Detail(story.Prompt(garden.Prefs.English)!,true));
        panel.Children.Add(Detail($"{story.Source} · "+(story.Paper ? L("论文","Paper") : L("技术博客","Blog"))+
            " · "+story.Published.UtcDateTime.ToString("yyyy-MM-dd")+" UTC"));
        panel.Children.Add(Detail(story.Title,true));
        if (story.Excerpt.Length>0) panel.Children.Add(Detail(story.Excerpt));
        var source=new TextBox { Text=story.Link,IsReadOnly=true,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,7,0,4) };
        Label(source,L("原文地址","Source URL"));
        panel.Children.Add(source);
        panel.Children.Add(GateButton(L("选中原文地址","Select source URL"),"SelectSource",_=>{ source.Focus(); source.SelectAll(); }));
        panel.Children.Add(GateButton(L("让 Codex 讲讲 · 先查看内容","Ask Codex · Review first"),"ExplainStory",_=>StartArticle(true),true));
        panel.Children.Add(GateButton(L("自己提问","Ask your own question"),"StoryDraft",_=>StartArticle(false)));
        StoryCard.Children.Clear();
        StoryCard.Children.Add(Box(panel));
    }
}
