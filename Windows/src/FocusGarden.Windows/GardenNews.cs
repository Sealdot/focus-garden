using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal sealed partial class Garden
{
    private readonly DispatcherTimer newsTimer=new() { Interval=TimeSpan.FromSeconds(12) };
    private readonly NewsGate newsGate=new();
    private CancellationTokenSource? invitation;
    private long? latestNotice;
    private string NewsFile => Path.Combine(directory,"frontier.json");
    internal NewsOptions News { get; private set; }=new();
    internal bool NewsFailed { get; private set; }
    internal bool NewsUnreadable { get; private set; }
    internal Bubble? NewsTip { get; private set; }
    internal Frontier? Feed { get; set; }
    internal RecentStories Stories { get; }=new();
    internal ArticleActions Articles { get; set; }=ArticleActions.WindowsDefault;

    internal void ClearStories()
    {
        CancelInvite();
        NewsTip?.Close();
        NewsTip=null;
        Stories.Clear();
        card?.ForgetStories();
    }

    private void StartNews()
    {
        newsTimer.Tick+=async (_,_)=>await CheckNews();
        LoadTopics();
        LoadNews();
    }

    internal void LoadNews()
    {
        try { News=NewsOptions.Load(NewsFile); NewsUnreadable=false; }
        catch (Exception e) when (FileProblem(e)) { News=new(); NewsUnreadable=true; }
        UpdateNewsTimer();
    }

    internal void CancelInvite()
    {
        invitation?.Cancel();
        invitation=null;
        NewsTip?.Dismiss();
    }

    private void EndNews()
    {
        newsTimer.Stop();
        ClearStories();
        Feed?.Dispose();
    }

    internal void NewsUnavailable() => newsGate.NoResult(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());

    private void UpdateNewsTimer()
    {
        bool allow=(News.Following || AllowTopics) && !suspended && !Quitting && !NewsFailed && !NewsUnreadable;
        newsTimer.IsEnabled=automaticTips && allow;
        if (!allow) CancelInvite();
    }

    internal bool StoreNews(NewsOptions next)
    {
        if (NewsUnreadable) return false;
        if (News.Following && !next.Following) ClearStories();
        if (News==next && !NewsFailed) return true;
        try { AtomicFile.Write(NewsFile,next); News=next; NewsFailed=false; }
        catch (Exception e) when (FileProblem(e))
        {
            // Opt-out and quiet take effect even if persisting them fails.
            if (!next.Following || News.Following) News=next;
            NewsFailed=true;
        }
        UpdateNewsTimer();
        return !NewsFailed;
    }

    internal void QuietToday()
    {
        CancelInvite();
        StoreNews(News.QuietToday(DateTimeOffset.Now,TimeZoneInfo.Local));
    }

    private IEnumerable<NewsWait> Waiting(long now)
    {
        if (card?.ManualWait is {} manual) yield return manual;
        if (Reminders.LastSourcePoll is not long poll || now-poll is <0 or >=45000) yield break;
        foreach (var row in Reminders.Book.Open)
        {
            var s=row.Signal;
            if (s.Phase!=TurnPhase.Running || now-s.Changed is <0 or >=3600000 ||
                (s.Id.Source==TaskSource.Codex ? Reminders.CodexUnavailable : Reminders.ScriptUnavailable)) continue;
            yield return new(NewsOptions.Digest($"{s.Id.Source}/{s.Id.Session:N}/{s.Id.Turn:N}"),now-s.Started);
        }
    }

    private bool Silence(long now) => Quitting || suspended || Muted || NewsFailed || NewsUnreadable ||
        Prefs.Hidden || Prefs.Through || !Companion.Visible || bubble.IsVisible || ReminderVisible ||
        Care.State.Busy || CareTip?.IsVisible==true || Gate.Plan.NeedsDecision || GateTip?.IsVisible==true ||
        Suggestion?.IsVisible==true || NewsTip?.IsVisible==true || Engine.View().Active is { Paused:false } ||
        card?.IsVisible==true || card?.BusyForNews==true || Reminders.Unreadable || Reminders.WriteFailed ||
        Reminders.Book.Open.Any(r=>r.Signal.Phase==TurnPhase.Waiting) ||
        Reminders.Book.Inbox.Any(r=>now-r.Signal.Changed<90000) ||
        latestNotice is long at && PcReadings.Now-at<90000;

    internal async Task CheckNews(Func<NewsWait[]>? sample=null,Func<uint>? idle=null)
    {
        if (!News.Following && !AllowTopics || invitation!=null || Quitting) return;
        NewsWait? Eligible(string? required=null)
        {
            long now=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            var waits=sample?.Invoke() ?? Waiting(now).ToArray();
            var observed=newsGate.Observe(News,waits,now);
            if (observed!=News && !StoreNews(observed)) return null;
            var target=waits.FirstOrDefault(t=>t.ElapsedMs>=300000 && (required==null || required==t.Digest));
            if (target==null || Silence(now) || !newsGate.Ready(News,now,idle?.Invoke() ?? PcReadings.IdleMilliseconds(),false,target,AllowTopics)
                || !canNotify() || automaticTips && !PcReadings.InputDesktop) return null;
            return target;
        }
        if (Eligible() is not {} first) return;
        if (!News.Following || DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()<newsGate.RetryAt)
        {
            InviteTopic();
            return;
        }
        using var stop=new CancellationTokenSource();
        invitation=stop;
        try
        {
            Feed ??=new Frontier();
            var story=await Feed.Read(DateTimeOffset.UtcNow,stop.Token,News.Seen);
            if (stop.IsCancellationRequested || invitation!=stop || Quitting) return;
            var now=DateTimeOffset.UtcNow;
            if (!News.Following || Eligible(first.Digest)==null) return;
            if (story==null || !story.Recent(now) || News.Seen?.Contains(story.Id)==true)
            {
                newsGate.NoResult(now.ToUnixTimeMilliseconds());
                InviteTopic();
                return;
            }
            if (!StoreNews(newsGate.Consume(News,story,now.ToUnixTimeMilliseconds()))) return;
            if (!Stories.Offer(story,now)) return;
            Bubble? current=null;
            void Read(bool ask)
            {
                if (NewsTip!=current || !News.Following || Quitting ||
                    !Stories.Items.Contains(story) || !Stories.Offer(story,DateTimeOffset.UtcNow,true)) return;
                current!.Dismiss();
                if (ask) Card.AskFromInvite(tray!=null);
                else Card.OpenOriginal(story,fromInvite:true,activate:tray!=null);
            }
            var b=current=new Bubble(()=>Read(false),()=>{}) { Title="时景 · AI news" };
            NewsTip?.Close();
            NewsTip=b;
            b.TipOptions.Visibility=Visibility.Visible;
            b.TipOptions.Width=274;
            b.ExploreTip.Content=L("读原文","Read original");
            b.LaterTip.Content=L("问 AI","Ask AI");
            b.HideTip.Content=L("今天安静","Quiet today");
            b.ExploreTip.Click+=(_,_)=>{ if (b.IsVisible) Read(false); };
            b.LaterTip.Click+=(_,_)=>{ if (b.IsVisible) Read(true); };
            b.HideTip.Click+=(_,_)=>QuietToday();
            b.Caption.MaxHeight=76;
            b.Caption.TextTrimming=TextTrimming.CharacterEllipsis;
            b.OpenAlert.ToolTip=L("用默认浏览器读原文","Open the original in your default browser");
            System.Windows.Automation.AutomationProperties.SetHelpText(b.OpenAlert,b.OpenAlert.ToolTip.ToString());
            b.Say(story.Source+" · "+story.Published.UtcDateTime.ToString("yyyy-MM-dd")+" UTC\n"+story.Title,
                Companion.Bounds,18,L("收起邀请","Dismiss invitation"));
        }
        catch (OperationCanceledException) { }
        finally { if (invitation==stop) invitation=null; }
    }
}
