using System;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private CancellationTokenSource? reading;
    private bool noStories;
    private int shelfRevision=-1;
    private bool shelfEnglish;
    private RecentStories Shelf=>garden.Stories;
    internal Frontier? Feed { get => garden.Feed; set => garden.Feed=value; }
    private enum Delivery { None, Requested, Retry, Copied, CopyFailed }
    private Button? readOriginal;
    private Delivery delivery;
    private Story? delivered;

    private void BindNews()
    {
        NewsLink.Click+=(_,_)=>Go(Sheet.News,NewsLink);
        ContinueStory.Click+=(_,_) =>
        {
            RecentNews.IsExpanded=Shelf.Current==null;
            Go(Sheet.News,ContinueStory);
        };
        ClearRecent.Click+=(_,_)=>{ StopReading(); garden.ClearStories(); ShowNews(); ReadNews.Focus(); };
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
        ChangeChat.Click+=(_,_)=>StartArticle(true);
    }

    private void StopReading()
    {
        reading?.Cancel();
        reading=null;
        shelfRevision=-1;
        SwitchStory.Visibility=Visibility.Collapsed;
    }

    internal void ForgetStories()
    {
        StopReading();
        delivered=null;
        readOriginal=null;
        noStories=false;
        RecentNews.IsExpanded=false;
        RecentList.Children.Clear();
        StoryCard.Children.Clear();
        NewsStatus.Text="";
    }

    internal void StopNews()
    {
        ForgetStories();
        ClearChat();
    }

    private void Feedback(Story item,Delivery state)
    {
        delivered=item;
        delivery=state;
        shelfRevision=-1;
        ShowNews();
    }

    internal void OpenOriginal(Story item,bool fromInvite=false,bool activate=false)
    {
        if (garden.Quitting || Shelf.Current!=item || (!fromInvite && (!IsVisible || Page!=Sheet.News))) return;
        noStories=false;
        bool requested=garden.Articles.Open(item);
        if (!requested && fromInvite) Open(Sheet.News,garden.Companion.Bounds,activate);
        Feedback(item,requested ? Delivery.Requested : Delivery.Retry);
    }

    internal void AskFromInvite(bool activate)
    {
        noStories=false;
        Open(Sheet.News,garden.Companion.Bounds,activate);
        StartArticle();
    }

    private async Task ReadStory()
    {
        if (reading!=null || Page!=Sheet.News) return;
        StopReading();
        using var stop=new CancellationTokenSource();
        reading=stop;
        noStories=false;
        delivered=null;
        RecentNews.IsExpanded=false;
        ShowNews();
        try
        {
            Feed ??=new Frontier();
            var now=DateTimeOffset.UtcNow;
            var item=await Feed.Read(now,stop.Token,Shelf.Current is {} current ? [current.Id] : null);
            if (stop!=reading || stop.IsCancellationRequested || garden.Quitting) return;
            noStories=item==null || !Shelf.Offer(item,DateTimeOffset.UtcNow,true);
            if (noStories && Shelf.Current==null) garden.NewsUnavailable();
            else if (!noStories && garden.News.Following) garden.StoreNews(garden.News.Remember(item!));
        }
        catch (OperationCanceledException) { }
        finally
        {
            if (stop==reading)
            {
                reading=null;
                shelfRevision=-1;
                if (!garden.Quitting && Page==Sheet.News)
                {
                    ShowNews();
                    if (IsVisible && !noStories) { Scroller.ScrollToHome(); readOriginal?.Focus(); }
                }
            }
        }
    }

    private void StartArticle(bool confirmed=false)
    {
        if (Page!=Sheet.News || Shelf.Current is not {} item || !item.Recent(DateTimeOffset.UtcNow)) { ShowNews(); return; }
        if (HasChat && !confirmed && conversation.Article?.Id!=item.Id)
        {
            SwitchStory.Visibility=Visibility.Visible;
            KeepChat.Focus();
            KeepChat.BringIntoView();
            return;
        }
        if (confirmed || conversation.Article?.Id!=item.Id) ClearChat(item);
        if (preview!=null) LeaveReview();
        Go(Sheet.Draft,ReadNews);
    }

    private static string Byline(Story item)=>item.Source+" · "+item.Published.UtcDateTime.ToString("yyyy-MM-dd")+" UTC";

    private void ShowNews()
    {
        if (Page is not (Sheet.Home or Sheet.News)) return;
        Shelf.Prune(DateTimeOffset.UtcNow);
        var item=Shelf.Current;
        if (delivered!=item) delivered=null;
        int count=Shelf.Items.Count;
        ContinueStory.Visibility=ShowIf(count>0);
        ContinueStory.Content=(item==null ? L("近期推荐","Recent stories")+$" · {count}" :
            L("继续读原文","Continue article")+" · "+item.Source)+"   ›";
        if (Page!=Sheet.News) return;
        bool following=garden.News.Following;
        NewsHelp.Text=L("只看一次会读取 Hugging Face 论文、博客和 NVIDIA 开发者博客近 14 天的公开列表。关注后，等待满 5 分钟且空闲时也可邀请。不会附上任务或聊天。",
            "Read once fetches public Hugging Face papers and posts and NVIDIA developer posts from the last 14 days. Follow for invitations after a 5-minute wait when idle. No tasks or chat.")+
            (following ? L(" 取消关注会停止邀请并清空近期推荐，保留提问草稿。"," Unfollowing stops invitations and clears recent stories. Drafts stay.") : "");
        ReadNews.Style=(Style)FindResource(item==null ? "Main" : "Sub");
        ReadNews.IsEnabled=reading==null;
        ReadNews.Content=reading!=null ? L("正在读取…","Reading…") : item!=null ? L("换一篇","Next story") :
            following ? L("看一篇","Read a story") : L("只看这一次","Read once");
        FollowNews.Content=following ? L("已关注 · 取消关注","Following · Unfollow") : L("关注并看一条","Follow and read");
        FollowNews.IsEnabled=following || reading==null && !garden.NewsFailed && !garden.NewsUnreadable;
        QuietNews.Visibility=ShowIf(following);
        QuietNews.Content=garden.News.QuietUntil>DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() ?
            L("今天已静默 · 恢复邀请","Quiet today · Resume invitations") : L("今天安静","Quiet today");
        NewsWarning.Visibility=RetryNews.Visibility=ShowIf(garden.NewsUnreadable || garden.NewsFailed);
        NewsWarning.Text=garden.NewsUnreadable ? L("关注设置无法读取，已暂停邀请。","Settings unavailable. Invitations paused.") :
            L("设置未保存。已暂停邀请，请在退出前重试。","Unsaved settings. Invitations paused. Retry before quitting.");
        RetryNews.Content=L("重试","Retry");
        NewsStatus.Text=noStories ? L("暂时没有其他文章，请稍后再试。","No other stories available. Try later.") : "";
        NewsStatus.Visibility=ShowIf(noStories);
        RecentNews.Visibility=ShowIf(count>0);
        if (shelfRevision==Shelf.Revision && shelfEnglish==garden.Prefs.English) return;
        shelfRevision=Shelf.Revision;
        shelfEnglish=garden.Prefs.English;
        RecentNews.Header=L("近期推荐","Recent stories")+$" · {count}";
        RecentHelp.Text=L("仅本次运行，最多 8 篇。清空不会重新邀请，也不清除提问草稿。","Up to eight this session. Clearing keeps drafts and does not replay invitations.");
        ClearRecent.Content=L("清空近期推荐","Clear recent stories");
        RecentList.Children.Clear();
        foreach (var entry in Shelf.Items)
        {
            var button=GateButton(entry.Title,"Recent"+entry.Id,_=>
            {
                if (!Shelf.Items.Contains(entry)) return;
                StopReading();
                delivered=null;
                noStories=false;
                Shelf.Offer(entry,DateTimeOffset.UtcNow,true);
                RecentNews.IsExpanded=false;
                ShowNews();
                Scroller.ScrollToHome();
                readOriginal?.Focus();
            });
            button.Content=Detail(Byline(entry)+"\n"+entry.Title);
            Label(button,entry.Title+" · "+Byline(entry));
            RecentList.Children.Add(button);
        }
        readOriginal=null;
        StoryCard.Children.Clear();
        if (item==null || reading!=null) { SwitchStory.Visibility=Visibility.Collapsed; return; }
        SwitchHelp.Text=L("换篇提问会清空原对话和草稿。","Asking about this story clears your previous chat and draft.");
        KeepChat.Content=L("保留并返回原对话","Keep current chat");
        ChangeChat.Content=L("清空并切换","Clear and switch");
        ShowArticle(item);
    }

    private void ShowArticle(Story item)
    {
        bool valid=Originals.Address(item.Link,item.Paper)!=null;
        var panel=new StackPanel();
        panel.Children.Add(Detail(Byline(item)+(item.Paper ? L(" · 论文"," · Paper") : L(" · 技术博客"," · Blog"))));
        panel.Children.Add(Detail(item.Title,true));
        bool retry=delivered==item && delivery==Delivery.Retry;
        var open=GateButton(retry ? L("重试打开原文","Retry opening") : L("读原文  ↗","Read original  ↗"),"OpenSource",_=>OpenOriginal(item),true);
        open.Style=(Style)FindResource("Main");
        open.IsEnabled=valid;
        readOriginal=open;
        panel.Children.Add(open);
        var actions=new System.Windows.Controls.Primitives.UniformGrid { Columns=2 };
        var copy=GateButton(L("复制原文地址","Copy link"),"CopySource",_=>
        {
            if (item!=Shelf.Current || Page!=Sheet.News) return;
            Feedback(item,garden.Articles.CopyAddress(item) ? Delivery.Copied : Delivery.CopyFailed);
        });
        copy.IsEnabled=valid;
        actions.Children.Add(copy);
        actions.Children.Add(GateButton(L("问 AI…","Ask AI…"),"StoryDraft",_=>StartArticle()));
        panel.Children.Add(actions);
        panel.Children.Add(Detail(!valid ? L("原文地址不可用。","Link unavailable.") :
            delivered!=item ? L("用默认浏览器打开。提问需另行确认。","Opens your default browser. Questions require confirmation.") :
            delivery switch
            {
                Delivery.Requested=>L("已请求默认浏览器打开原文。","Open request sent to your default browser."),
                Delivery.Retry=>L("打开失败。可重试或复制原文地址。","Could not open. Retry or copy the link."),
                Delivery.Copied=>L("已复制原文地址。","Link copied."),
                _=>L("复制失败。可重试或展开地址手动选择。","Copy failed. Retry or select the address below.")
            }));
        if (item.Excerpt.Length>0) panel.Children.Add(Detail(L("节选 · ","Excerpt · ")+item.Excerpt));
        if (valid)
        {
            var source=new TextBox { Text=item.Link,IsReadOnly=true,TextWrapping=TextWrapping.Wrap };
            Label(source,L("原文地址","Source URL"));
            panel.Children.Add(new Expander { Header=L("原文地址","Source URL"),Content=source,Margin=new Thickness(0,6,0,0) });
        }
        StoryCard.Children.Add(Box(panel));
    }
}
