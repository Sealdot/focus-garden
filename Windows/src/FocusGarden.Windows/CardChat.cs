using System;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private readonly Conversation conversation=new();
    private string? preview,identity,savedEdit;
    private double offset;
    private bool? chatEnglish;
    private ChatError error;
    private CancellationTokenSource? sending;
    internal Func<string,string?,CancellationToken,Task<ChatReply>> Ask { get; set; }=CodexChat.Send;
    private bool HasChat => conversation.Turns.Count>0 || conversation.Article!=null || DraftText.Text.Length>0 || preview!=null;
    internal bool BusyForNews => HasChat || WaitNote.Text.Length>0 || reading!=null || HasLocalDraft;
    internal NewsWait? ManualWait => waitingId is Guid id ?
        new(NewsOptions.Digest("manual/"+id.ToString("N")),Math.Max(0,PcReadings.Now-waitingSince)) : null;

    private void BindChat()
    {
        CollapseChat.Click += (_,_)=>Dismiss(true);
        ContinueChat.Click += (_,_)=>Go(Sheet.Draft,ContinueChat);
        ChatNews.Click += (_,_)=>Go(Sheet.News,ChatNews);
        SelectDraft.Click += (_,_)=>{ DraftText.Focus(); DraftText.SelectAll(); };
        ClearDraft.Click += (_,_)=>{ ClearChat(); ShowChat(); DraftText.Focus(); };
        DraftText.TextChanged += (_,_) =>
        {
            savedEdit=null;
            error=ChatError.None;
            if (Page==Sheet.Draft) ShowChat();
        };
        PreviewChat.Click += (_,_)=>Review();
        ReviewText.TextChanged += (_,_)=>{ CopyStatus.Text=""; ShowBudget(); };
        UseExample.Click+=(_,_) =>
        {
            if (conversation.Article is not {} article || DraftText.Text.Length!=0 || preview!=null) return;
            DraftText.Text=Example(article);
            DraftText.Focus();
            DraftText.CaretIndex=DraftText.Text.Length;
        };
        DropEdit.Click+=(_,_) =>
        {
            savedEdit=null;
            ShowChat();
            DraftText.Focus();
        };
        CopyPreview.Click+=(_,_) =>
        {
            if (Page!=Sheet.Draft || preview==null) return;
            CopyStatus.Text=garden.Articles.CopyMessage(ReviewText.Text) ?
                L("已复制当前正文。","Current text copied.") : L("无法复制，请稍后重试。","Copy failed. Try again.");
            CopyStatus.Visibility=Visibility.Visible;
        };
        SendChat.Click += async (_,_)=>await SendQuestion();
        ReviseChat.Click += (_,_)=>LeaveReview();
    }

    private string Example(Story article) => article.Prompt(garden.Prefs.English)+" "+
        L("请解释原理，区分文章主张和背景知识。","Explain why. Separate the author’s claims from background.");

    private void Review()
    {
        if (preview!=null || sending!=null || string.IsNullOrWhiteSpace(DraftText.Text)) return;
        if (Reading.IsVisible) offset=Reading.VerticalOffset;
        preview=conversation.Preview(DraftText.Text,garden.Prefs.English);
        ReviewText.Text=savedEdit ?? preview;
        // Compare against the generated WPF text (line endings included).
        if (savedEdit==null) preview=ReviewText.Text;
        error=ChatError.None;
        ShowChat();
        ReviewText.Focus();
        ReviewText.ScrollToHome();
    }

    private void StopChat()
    {
        if (sending==null) return;
        sending.Cancel();
        sending=null;
        error=ChatError.Interrupted;
    }

    private void PauseChat()
    {
        if (Reading.IsVisible) offset=Reading.VerticalOffset;
        StopChat();
    }

    private void LeaveReview()
    {
        StopChat();
        savedEdit=preview!=ReviewText.Text ? ReviewText.Text : null;
        preview=null;
        ReviewText.Clear();
        ShowChat();
        RestoreReading();
        DraftText.Focus();
    }

    private void ClearChat(Story? next=null)
    {
        StopChat();
        chatTopic=null;
        careQuestion=false;
        preview=savedEdit=identity=null;
        error=ChatError.None;
        conversation.Reset(next);
        chatEnglish=null;
        offset=0;
        Turns.Children.Clear();
        DraftText.Clear();
        ReviewText.Clear();
    }

    private void RestoreReading(bool latest=false)
    {
        Dispatcher.BeginInvoke(DispatcherPriority.Loaded,() =>
        {
            if (!Reading.IsVisible || preview!=null || Turns.Children.Count==0) return;
            Reading.UpdateLayout();
            if (latest) offset=Turns.Children[^1].TranslatePoint(new Point(0,0),Turns).Y;
            Reading.ScrollToVerticalOffset(offset);
        });
    }

    private async Task SendQuestion()
    {
        if (preview==null || Page!=Sheet.Draft || !IsVisible || garden.Quitting || sending!=null ||
            !Conversation.CanSend(ReviewText.Text)) return;
        string payload=ReviewText.Text;
        bool edited=payload!=preview;
        using var ticket=new CancellationTokenSource();
        sending=ticket;
        error=ChatError.None;
        ShowChat();
        ChatReply reply;
        var prior=identity;
        try { reply=await Task.Run(()=>Ask(payload,prior,ticket.Token),ticket.Token); }
        catch (Exception e) when (e is not OutOfMemoryException) { reply=new(ChatError.Interrupted); }
        if (ticket!=sending || ticket.IsCancellationRequested || garden.Quitting) return;
        sending=null;
        error=reply.Error;
        if (error!=ChatError.None) { ShowChat(); return; }
        identity=reply.Identity;
        conversation.Append(edited ? payload : DraftText.Text,reply.Text,edited);
        preview=savedEdit=null;
        chatEnglish=null;
        ReviewText.Clear();
        DraftText.Clear();
        ShowChat();
        Scroller.ScrollToHome();
        Reading.Focus();
        RestoreReading(true);
    }

    private void ShowBudget()
    {
        int size=Conversation.Bytes(ReviewText.Text);
        bool valid=Conversation.CanSend(ReviewText.Text);
        ByteCount.Text=$"{Math.Max(0,size)} / 3200 "+L("个 UTF-8 字节","UTF-8 bytes")+
            (valid ? "" : L(" · 请填写或缩短内容"," · Enter or shorten text"));
        ByteCount.Foreground=(Brush)FindResource(valid ? "Muted" : "Clay");
        SendChat.IsEnabled=valid && sending==null;
        CopyPreview.IsEnabled=ReviewText.Text.Length>0;
        CopyStatus.Visibility=ShowIf(CopyStatus.Text.Length>0);
    }

    private string ChatProblem() => error switch
    {
        ChatError.Missing => L("没找到受支持的 Windows 版 Codex。","No supported Codex installation found."),
        ChatError.Subscription => L("无法核实当前 ChatGPT 订阅。请在 Codex 内检查登录和方案。","Check the current ChatGPT sign-in and subscription in Codex."),
        ChatError.Quota => L("无法确认订阅内可用额度，已停止。","Included usage could not be verified."),
        ChatError.Exhausted => L("订阅额度已用完，请等重置。","Included usage is exhausted. Wait for a reset."),
        ChatError.Changed => L("账号或方案已变化。请核对账号，换账号需先清空聊天。","Account or plan changed. Check the account and clear chat before switching."),
        ChatError.Isolation => L("无法确认临时会话无工具、无挂钩且只读。","Could not verify a temporary, tool-free, hook-free read-only session."),
        ChatError.Interrupted => L("已停止等待。已发出的请求无法撤回。","Stopped waiting. An issued request cannot be recalled."),
        ChatError.Session => L("本机 Codex 连接失败或接口不兼容。","Codex did not respond or the interface is incompatible."),
        ChatError.Invalid => L("请检查要发送的内容。","Check the text to send."),
        _ => ""
    };

    private void ShowChat()
    {
        bool reviewing=preview!=null,active=sending!=null,hasAnswer=conversation.Turns.Count>0;
        CollapseChat.Visibility=ShowIf(Page is Sheet.Draft or Sheet.News);
        CollapseChat.Content=L("收起","Hide");
        ContinueChat.Visibility=ShowIf(HasChat);
        ContinueChat.Content=(hasAnswer && (conversation.Article!=null || Reading.ScrollableHeight>0)
            ? L("继续阅读","Continue reading") : L("继续聊天","Continue chat"))+"   ›";
        if (Page!=Sheet.Draft) return;
        ConversationPage.Visibility=ShowIf(!reviewing);
        ReviewPage.Visibility=ShowIf(reviewing);
        DraftHelp.Text=reviewing ?
            L("下方是要发送的全部正文，可直接编辑。确认后使用本机 Codex 的 ChatGPT 订阅额度。无工具，不接入项目。",
              "Edit the full message below. Sending uses the ChatGPT subscription in Codex. No tools or project access.")+
            (conversation.Article==null ? "" : L(" 资料可能有误。只发送编辑框中的文字。"," Sources may be wrong. Only the text in the box will be sent.")) :
            L("只在本次运行保留最近四轮。追问最多附两轮节选。请在发送前核对和编辑内容。",
              "Four turns in memory. Review and edit your message and up to two earlier excerpts before sending.");
        ChatSource.Visibility=ShowIf(conversation.Article!=null);
        UseExample.Visibility=Visibility.Collapsed;
        if (conversation.Article is {} article)
        {
            ChatSource.Text=Byline(article)+" · "+(article.Excerpt.Length>0 ? L("有节选","Excerpt available") : L("无节选","No excerpt"))+"\n"+article.Title;
            if (reviewing) ChatSource.Text=L("原始资料 · ","Original source · ")+ChatSource.Text;
            UseExample.Visibility=ShowIf(!hasAnswer && DraftText.Text.Length==0);
            ExampleText.Text=L("填入示例 · ","Use example · ")+article.Prompt(garden.Prefs.English);
            Label(UseExample,ExampleText.Text);
        }
        else ChatSource.Text="";
        DraftText.IsReadOnly=savedEdit!=null;
        SavedHint.Visibility=DropEdit.Visibility=ShowIf(savedEdit!=null);
        SavedHint.Text=L("已保留改过的发送正文。可继续修改正文，或放弃修改再编辑原问题。","Your edited message is saved. Continue editing it, or discard the edits to change your original question.");
        DropEdit.Content=L("放弃正文修改，编辑原问题","Discard edits and edit question");
        CopyPreview.Content=L("复制正文","Copy message");
        Reading.Visibility=ShowIf(hasAnswer);
        Label(Reading,L("问答记录","Conversation"));
        if (chatEnglish!=garden.Prefs.English)
        {
            Turns.Children.Clear();
            foreach (var turn in conversation.Turns)
            {
                var block=new StackPanel();
                block.Children.Add(Detail(turn.Edited ? L("你 · 已编辑","You · Edited") : L("你","You"),true));
                var q=Detail(turn.Question);
                q.FontSize=14;
                block.Children.Add(q);
                var answer=Detail(turn.Answer);
                answer.Foreground=(Brush)FindResource("Ink");
                answer.FontSize=14;
                answer.LineHeight=23;
                var panel=new StackPanel();
                panel.Children.Add(Detail("Codex",true));
                panel.Children.Add(answer);
                block.Children.Add(Box(panel));
                Turns.Children.Add(block);
            }
            if (Turns.Children.Count>1) ((FrameworkElement)Turns.Children[^1]).MinHeight=Reading.Height;
            chatEnglish=garden.Prefs.English;
        }
        QuestionLabel.Text=hasAnswer ? L("继续追问","Follow up") : L("写下问题","Ask a question");
        Label(DraftText,QuestionLabel.Text);
        Label(ReviewText,L("将发给 Codex 的内容","Message to Codex"));
        PreviewChat.Content=savedEdit!=null ? L("继续编辑发送正文","Continue editing message") : L("查看内容","Review message");
        PreviewChat.IsEnabled=!string.IsNullOrWhiteSpace(DraftText.Text);
        SelectDraft.Content=L("全选问题","Select question");
        ClearDraft.Content=L("清空聊天和草稿","Clear chat and draft");
        ChatNews.Content=L("看看 AI 前沿","AI news");
        ReviewText.IsReadOnly=active;
        SendChat.Content=active ? L("等待 Codex…","Waiting for Codex…") : L("确认发送给 Codex","Send to Codex");
        ReviseChat.Content=active ? L("停止等待","Stop waiting") : L("返回并保留","Back & keep");
        ChatStatus.Visibility=ShowIf(error!=ChatError.None || active);
        ChatStatus.Text=active ? L("收起会停止等待。已发出的请求无法撤回。","Closing stops the wait. Sent requests cannot be recalled.") :
            error==ChatError.None ? "" : ChatProblem()+L(" 草稿保留，不会自动重发。"," Draft kept. No automatic retry.");
        ShowBudget();
    }
}
