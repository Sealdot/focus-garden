using System;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private Guid? waitingId;
    private RoundId? boundTurn;
    private (Guid? Wait,RoundId? Bound,int Revision,bool English)? lastWait;
    private long waitingSince;
    private bool stopPrompt;
    private CancellationTokenSource? reading;
    private Story? story;
    private bool noStories;
    private bool? storyEnglish;
    internal Frontier? Feed { get; set; }
    private bool HasDrafts => TaskName.Text.Length!=0 || waitingId!=null || DraftText.Text.Length!=0 ||
        TodoTitle.Text.Length!=0 || TodoNext.Text.Length!=0 || PlainList.Text.Length!=0;
    private long WaitSeconds => Math.Max(0,(PcReadings.Now-waitingSince)/1000);

    private void BindWait()
    {
        WaitLink.Click += (_,_) => { stopPrompt=false; Go(Sheet.Wait,WaitLink); garden.Refresh(); };
        WaitReturn.Click += (_,_) => { stopPrompt=false; Go(Sheet.Wait,WaitReturn); garden.Refresh(); };
        BeginWait.Click += (_,_) =>
        {
            if (waitingId!=null) return;
            waitingId=Guid.NewGuid();
            waitingSince=PcReadings.Now;
            stopPrompt=false;
            garden.Refresh();
            WaitNote.Focus();
        };
        StopWaiting.Click += (_,_) =>
        {
            if (WaitNote.Text.Length==0 && DraftText.Text.Length==0) EndWaiting();
            else { stopPrompt=true; garden.Refresh(); KeepWaiting.Focus(); }
        };
        ClearWait.Click += (_,_) => { if (stopPrompt) EndWaiting(); };
        KeepWaiting.Click += (_,_) => { stopPrompt=false; garden.Refresh(); WaitNote.Focus(); };
        WaitTodo.Click += (_,_) =>
        {
            if (waitingId is not Guid id || Todos.List.ForWait(id)!=null) return;
            if (boundTurn is RoundId turn)
            {
                if (Todos.List.ForTurn(turn)==null) EditTodo(WaitTodo,WaitNote.Text,turn:turn);
            }
            else EditTodo(WaitTodo,WaitNote.Text,wait:id);
        };
        DraftLink.Click += (_,_) => Go(Sheet.Draft,DraftLink);
        SelectDraft.Click += (_,_) => { DraftText.Focus(); DraftText.SelectAll(); };
        ClearDraft.Click += (_,_) => { DraftText.Clear(); DraftText.Focus(); };
        NewsLink.Click += (_,_) => Go(Sheet.News,NewsLink);
        ReadNews.Click += async (_,_) =>
        {
            if (reading!=null || Page!=Sheet.News) return;
            using var cancel = new CancellationTokenSource();
            reading=cancel;
            noStories=false;
            story=null;
            storyEnglish=null;
            ShowWait();
            try
            {
                Feed ??= new Frontier();
                var result=await Feed.Read(DateTimeOffset.UtcNow,cancel.Token);
                if (!cancel.IsCancellationRequested) { story=result; noStories=result==null; }
            }
            catch (OperationCanceledException) { }
            finally
            {
                reading=null;
                if (!garden.Quitting && Page==Sheet.News) ShowWait();
            }
        };
        MuteAlerts.Click += (_,_) => garden.ToggleQuiet();
    }

    private void EndWaiting()
    {
        waitingId=null;
        boundTurn=null;
        lastWait=null;
        BoundTurns.Children.Clear();
        waitingSince=0;
        stopPrompt=false;
        WaitNote.Clear();
        DraftText.Clear();
        garden.Refresh();
        BeginWait.Focus();
    }

    internal void StopNews()
    {
        reading?.Cancel();
        Feed?.Dispose();
    }

    private void ShowBoundTurns()
    {
        if (waitingId==null) return;
        var state=(waitingId,boundTurn,Center.Revision,garden.Prefs.English);
        if (state==lastWait) return;
        lastWait=state;
        BoundTurns.Children.Clear();
        if (boundTurn is RoundId id)
        {
            var row=Center.Book.Rows.FirstOrDefault(r => r.Signal.Id==id);
            BoundTurns.Children.Add(Detail(row==null ? L("本轮已不可见，请回原工具核实。","Turn unavailable. Check the original tool.") :
                NameOf(row)+" · "+PhaseName(row.Signal.Phase),true));
            if (row is { Signal.Finished:false, Watch:true })
                BoundTurns.Children.Add(Detail(L("完成会提醒。结束陪等不取消本轮提醒。","End of turn alerts are independent of this wait.")));
            return;
        }
        if (Center.WriteFailed)
        {
            BoundTurns.Children.Add(Detail(L("本轮设置未保存，请先在任务提醒里重试。","Turn settings not saved. Retry in Task alerts.")));
            return;
        }
        if (!Center.Book.Open.Any()) return;
        BoundTurns.Children.Add(Detail(L("可选一轮，跟随状态并开启本轮完成提醒。","Optionally follow one turn and enable its completion alert.")));
        foreach (var row in Center.Book.Open.Take(5))
        {
            var key=row.Signal.Id;
            var button=GateButton(NameOf(row),"Follow"+key.Turn.ToString("N"),_=>
            {
                var current=Center.Book.Open.FirstOrDefault(r=>r.Signal.Id==key);
                if (current==null || waitingId==null || boundTurn!=null) return;
                if (current.Watch || Center.Change(Center.Book.Subscribe(key,true,current.Check)))
                {
                    boundTurn=key;
                    garden.Refresh();
                }
            },true);
            BoundTurns.Children.Add(button);
        }
    }

    private void ShowWait()
    {
        bool active=waitingId.HasValue;
        string clock=active ? Garden.Duration(WaitSeconds) : "";
        WaitLink.Content=L("陪我等 AI","Wait with me")+(active ? " · "+clock : "");
        WaitReturn.Visibility=ShowIf(active);
        WaitReturn.Content=L("陪等中 · ","Waiting · ")+clock+"   ›";
        WaitPage.Visibility=ShowIf(Page==Sheet.Wait);
        DraftPage.Visibility=ShowIf(Page==Sheet.Draft);
        NewsPage.Visibility=ShowIf(Page==Sheet.News);
        if (Page==Sheet.Reminders)
            MuteAlerts.Content=garden.Muted ? L("恢复气泡提醒","Resume pop-ups") : L("暂停气泡 30 分钟","Mute pop-ups for 30 min");
        if (Page==Sheet.Wait)
        {
            WaitingClock.Visibility=DuringWait.Visibility=ShowIf(active);
            WaitingClock.Text=clock;
            BeginWait.Visibility=ShowIf(!active);
            BeginWait.Content=L("开始陪等","Start waiting");
            WaitHelp.Text=L("独立计时，不计入专注，不会开启新来源。纸条和问题草稿只保留到结束等待或退出。",
                "Separate from focus. No new sources are enabled. The note and question draft last until waiting ends or you quit.");
            WaitLabel.Text=L("等结果时，记下要核对的事","What will you check?");
            Label(WaitNote,WaitLabel.Text);
            ShowBoundTurns();
            bool added=waitingId is Guid id && Todos.List.ForWait(id)!=null ||
                boundTurn is RoundId turn && Todos.List.ForTurn(turn)!=null;
            WaitTodo.Content=added ? L("已加入待办","Already saved") : L("加入待办…","Add to to-dos…");
            WaitTodo.IsEnabled=!added && !Todos.Unreadable;
            StopWaiting.Content=L("不等了","End wait");
            StopWaiting.Visibility=ShowIf(!stopPrompt);
            EndWaitPrompt.Visibility=ShowIf(stopPrompt);
            EndWaitHelp.Text=L("结束会清除纸条和问题草稿，已保存的待办会保留。","Ending clears the note and draft. Saved to-dos stay.");
            KeepWaiting.Content=L("继续等","Keep waiting");
            ClearWait.Content=L("清除并结束","Clear and end");
            DraftLink.Content=L("写个问题草稿","Draft a question");
            NewsLink.Content=L("看看 AI 前沿","Browse AI news");
        }
        if (Page==Sheet.Draft)
        {
            DraftHelp.Text=L("仅在本机起草，不会发送或回答。可选中文字，自行复制到原工具。结束等待或退出时清除。",
                "Draft locally. Nothing is sent or answered. Select and copy it yourself. Cleared when waiting ends or you quit.");
            Label(DraftText,L("问题草稿","Question draft"));
            SelectDraft.Content=L("全选，方便自己复制","Select all for copying");
            ClearDraft.Content=L("清空","Clear");
        }
        if (Page!=Sheet.News) return;
        if (story!=null && (story.Published<DateTimeOffset.UtcNow.AddDays(-14) || story.Published>DateTimeOffset.UtcNow))
            story=null;
        NewsHelp.Text=L("点下方按钮后才联网读取 Hugging Face 公开论文和博客。不发送纸条、问题或任务。只展示近 14 天的原文节选，内存缓存 4 小时。",
            "Only the button below fetches public Hugging Face papers and blogs. No notes, drafts or tasks are sent. Original excerpts from the past 14 days are cached in memory for 4 hours.");
        ReadNews.IsEnabled=reading==null;
        ReadNews.Content=reading!=null ? L("正在读取…","Reading…") :
            story==null ? L("联网看一条","Fetch a story") : L("换一条","Next story");
        NewsStatus.Text=noStories ? L("暂时没有可用内容，请稍后再试。","Nothing available right now. Try again later.") : "";
        if (story==null) { StoryCard.Children.Clear(); return; }
        if (storyEnglish==garden.Prefs.English) return;
        storyEnglish=garden.Prefs.English;
        var panel=new StackPanel();
        panel.Children.Add(Detail((story.Paper ? L("论文","Paper") : L("技术博客","Blog"))+" · Hugging Face · "+
            story.Published.ToUniversalTime().ToString("yyyy-MM-dd")));
        panel.Children.Add(Detail(story.Title,true));
        if (story.Excerpt.Length>0) panel.Children.Add(Detail(story.Excerpt));
        var source=new TextBox { Text=story.Link,IsReadOnly=true,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,7,0,4) };
        Label(source,L("原文地址","Source URL"));
        panel.Children.Add(source);
        panel.Children.Add(GateButton(L("把标题带入问题草稿","Use title in a draft"),"StoryDraft",button=>
        {
            string prompt=L("如何理解这篇文章的主要结论？","What is the main finding?")+"\n"+story.Title+"\n"+story.Link;
            if (DraftText.Text.Length+prompt.Length+2<=DraftText.MaxLength)
                DraftText.Text+=(DraftText.Text.Length>0 ? "\n\n" : "")+prompt;
            Go(Sheet.Draft,button);
        }));
        StoryCard.Children.Clear();
        StoryCard.Children.Add(Box(panel));
    }
}
