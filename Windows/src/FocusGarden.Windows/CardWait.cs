using System;
using System.Linq;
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
    private bool HasLocalDraft => TopicName.Text.Length!=0 || MemoryText.Text.Length!=0;
    private bool HasDrafts => ResultDraft || SessionTitle.Text.Length!=0 || TaskName.Text.Length!=0 || waitingId!=null || HasChat || garden.NewsFailed || HasLocalDraft || garden.TopicsFailed ||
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
            if (WaitNote.Text.Length==0 && (conversation.Turns.Count>0 || DraftText.Text.Length==0)) EndWaiting();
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
        BindNews();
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
        if (conversation.Turns.Count==0) ClearChat();
        garden.Refresh();
        BeginWait.Focus();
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
            if (row is { Signal.Finished:false, Requested:false })
                BoundTurns.Children.Add(Detail(L("未设本轮提醒","No turn alert set")));
            if (row is { Signal.Finished:false, Requested:true })
                BoundTurns.Children.Add(Detail(L("完成会提醒。结束陪等不取消本轮提醒。","End of turn alerts are independent of this wait.")));
            return;
        }
        BoundTurns.Children.Add(Detail(L("未关联任务 · 未设提醒","No linked task · No turn alert set"),true));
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
        {
            MuteHelp.Text=L("暂停只收起提醒气泡。已开启的监测和排队继续，未读仍保留。","Muting only hides alert pop-ups. Monitoring and the queue continue. Unread alerts stay.");
            MuteAlerts.Content=garden.AlertsPaused ? L("恢复气泡提醒","Resume pop-ups") : L("暂停气泡 30 分钟","Mute pop-ups for 30 min");
        }
        if (Page==Sheet.Wait)
        {
            WaitingClock.Visibility=DuringWait.Visibility=ShowIf(active);
            WaitingClock.Text=clock;
            BeginWait.Visibility=ShowIf(!active);
            BeginWait.Content=L("开始陪等","Start waiting");
            WaitHelp.Text=L("独立计时，不计入专注，不会开启新来源。结束陪等会清除纸条和首问草稿，保留追问。",
                "Separate from focus. No new sources are enabled. Ending clears the note and first draft. Follow-ups stay.");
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
            EndWaitHelp.Text=L("清除纸条和首问草稿，保留对话、追问和已保存的待办。","Clear the note and first draft. Keep chats, follow-ups and saved to-dos.");
            KeepWaiting.Content=L("继续等","Keep waiting");
            ClearWait.Content=L("清除并结束","Clear and end");
            DraftLink.Content=HasChat ? L("继续聊天","Continue chat") : L("聊一句 · 问 Codex","Chat · Ask Codex");
            NewsLink.Content=L("看看 AI 前沿","Browse AI news");
        }
        ShowChat();
        ShowNews();
    }
}
