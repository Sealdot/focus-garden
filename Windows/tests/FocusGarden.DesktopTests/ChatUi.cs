using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static async Task WaitFor(Func<bool> done)
    {
        for (int i=0;i<200 && !done();i++) await Task.Delay(25);
        if (!done()) throw new TimeoutException("UI did not settle");
        await Task.Delay(70);
    }

    private static async void CheckChat(Garden g,string data)
    {
        var c=g.Card;
        void Click(Button button)=>button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        var sent=new List<string>();
        string synthetic=string.Join("\n",Enumerable.Range(1,18).Select(n=>$"离线测试段落 {n}　这条回答仅用于检查阅读位置。"));
        c.Ask=async (text,previous,token) =>
        {
            sent.Add(text);
            var rpc=new ChatProtocol(new StringWriter(),new StringReader(ScriptedReplies("ok")),folder,token);
            var reply=await rpc.Ask(text,previous);
            return reply with { Text=sent.Count==6 ? "离线短答" : synthetic };
        };
        c.Open(Sheet.Home,null,false);
        c.TaskName.Text="任务不外发";
        Click(c.More); Click(c.WaitLink); Click(c.BeginWait);
        c.WaitNote.Text="不带纸条";
        Click(c.DraftLink);
        c.DraftText.Text="为什么长上下文需要更多显存？";
        Click(c.PreviewChat);
        Check(c.ReviewText.Text==c.DraftText.Text && sent.Count==0,"review contains only the question, no tasks, notes or calls");
        c.ReviewText.Text=new string('问',1067);
        Check(!c.SendChat.IsEnabled && c.ByteCount.Text.Contains("3201"),"review counts UTF-8, no truncation");
        c.ReviewText.Text=c.DraftText.Text;
        Click(c.SendChat); Click(c.SendChat);
        await WaitFor(()=>c.Reading.IsVisible);
        Check(sent.Count==1 && c.Turns.Children.Count==1 && c.DraftText.Text=="","double click sends once, completed turn clears only the question");
        c.Reading.ScrollToVerticalOffset(171);
        await Task.Delay(100);
        var offset=c.Reading.VerticalOffset;
        c.DraftText.Text="能用一个例子解释吗？";
        Capture(c,"reading-zh");
        Click(c.CollapseChat);
        c.Open(Sheet.Home,null,false);
        Check(c.ContinueChat.IsVisible && c.ContinueChat.Content.ToString()!.Contains("继续阅读") &&
            !c.Reading.IsVisible && !c.DraftText.IsVisible,"home offers reading without exposing the conversation");
        Capture(c,"return-zh");
        Click(c.ContinueChat);
        await Task.Delay(150);
        Check(offset>0 && Math.Abs(c.Reading.VerticalOffset-offset)<1 && c.DraftText.Text=="能用一个例子解释吗？" &&
            sent.Count==1,"resume exact scroll and draft without a request");
        Click(c.PreviewChat);
        Check(c.ReviewText.Text.Contains("问答节选") && !c.ReviewText.Text.Contains("任务不外发") &&
            !c.ReviewText.Text.Contains("不带纸条"),"follow-up has explicit bounded excerpts only");
        c.ReviewText.Text="只发送改写的文本";
        c.Dismiss(); c.Open(Sheet.Home,null,false); Click(c.ContinueChat);
        Check(c.ReviewText.Text=="只发送改写的文本" && sent.Count==1,"unsent edit survives collapse without sending");
        Click(c.SendChat);
        await WaitFor(()=>c.Turns.Children.Count==2);
        Check(sent.Last()=="只发送改写的文本" && c.Reading.VerticalOffset>offset &&
            Math.Abs(c.Turns.Children[^1].TranslatePoint(new Point(),c.Reading).Y)<3,
            "exact edited message sent, new turn starts at its question");
        for (int i=3;i<=6;i++)
        {
            c.DraftText.Text="第"+i+"轮";
            Click(c.PreviewChat);
            Check(!c.ReviewText.Text.Contains("只发送改写") && c.ReviewText.Text.Split("问答节选").Length<=3 &&
                Conversation.CanSend(c.ReviewText.Text),"history limit and edited message omitted · "+i);
            Click(c.SendChat);
            await WaitFor(()=>sent.Count==i && c.Reading.IsVisible);
        }
        Check(c.Turns.Children.Count==4,"only four exchanges rendered");
        Check(Math.Abs(c.Turns.Children[^1].TranslatePoint(new Point(),c.Reading).Y)<3,"even a short final answer starts at its question");
        c.DraftText.Text="保留这条追问";
        Click(c.Back); Click(c.WaitReturn); Click(c.StopWaiting); Click(c.ClearWait); Click(c.Back);
        Click(c.ContinueChat);
        Check(c.WaitNote.Text=="" && c.DraftText.Text=="保留这条追问" && c.Turns.Children.Count==4,
            "ending a wait clears its note but keeps follow-ups and reading");
        int attempts=0;
        c.Ask=(_,_,_)=> { Interlocked.Increment(ref attempts); return Task.FromResult(new ChatReply(ChatError.Quota)); };
        Click(c.PreviewChat); Click(c.SendChat);
        await WaitFor(()=>c.SendChat.IsEnabled);
        Check(attempts==1 && c.ChatStatus.Text.Contains("额度") && c.DraftText.Text=="保留这条追问" &&
            c.ReviewText.Text.Contains("保留这条追问"),"quota unavailable leaves review and draft");
        c.Dismiss(); c.Open(Sheet.Home,null,false); Click(c.ContinueChat);
        g.Change(g.Prefs with { English=true });
        Capture(c,"quota-unavailable-en");
        Check(attempts==1 && c.ChatStatus.Text.Contains("Included usage"),"no replay after failure and language switch");
        var late=new TaskCompletionSource<ChatReply>(TaskCreationOptions.RunContinuationsAsynchronously);
        CancellationToken token=default;
        c.Ask=(_,_,cancel)=> { token=cancel; Interlocked.Increment(ref attempts); return late.Task; };
        Click(c.SendChat);
        await WaitFor(()=>attempts==2);
        c.Dismiss();
        late.SetResult(new(ChatError.None,"迟到的回答"));
        await Task.Delay(100);
        c.Open(Sheet.Home,null,false); Click(c.ContinueChat);
        Check(token.IsCancellationRequested && attempts==2 && c.DraftText.Text=="保留这条追问" && c.ChatStatus.Text.Contains("cannot be recalled"),
            "close cancels the local wait, ignores a late answer and never replays it");
        Click(c.ClearDraft);
        Check(c.Turns.Children.Count==0 && c.DraftText.Text=="" && c.ReviewText.Text=="" && !c.DraftText.CanUndo,
            "clear removes text, history and undo buffer");
        Click(c.Back);
        Check(!c.ContinueChat.IsVisible,"cleared chat has no Home continuation");
        Check(Directory.GetFiles(data,"*",SearchOption.AllDirectories).All(file=>
            !File.ReadAllText(file).Contains("追问") && !File.ReadAllText(file).Contains("离线测试段落")),
            "questions and answers absent from disk library");
        g.Quit();
    }
}
