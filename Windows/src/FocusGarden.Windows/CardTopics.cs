using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    internal Guid? CurrentTodo => garden.Engine.Data.Active?.TodoId ?? LinkedItem?.Id;
    private Topics Local => garden.Personal;
    private Topics? renderedTopics;
    private bool renderedEnglish,confirmForget;
    private Guid? currentTopic;
    private int variant;
    private Topic? Item => Local.Find(currentTopic);

    private void BindTopics()
    {
        TopicLink.Click+=(_,_)=>Go(Sheet.Topics,TopicLink);
        ChatTopics.Click+=(_,_)=>Go(Sheet.Topics,ChatTopics);
        LinkProject.Click+=(_,_)=>
        {
            if (Local.Linked(CurrentTodo) is {} item) ChooseTopic(item.Id,LinkProject);
            else Go(Sheet.Topics,LinkProject);
        };
        AllTopics.Click+=(_,_) =>
        {
            if (trail.TryPeek(out var last) && last.Page==Sheet.Topics) GoBack();
            else Navigate(Sheet.Topics);
        };
        TopicName.TextChanged+=(_,_)=>NameProblem.Text="";
        AddInterest.Click+=(_,_)=>AddTopic(false);
        AddProject.Click+=(_,_)=>AddTopic(true);
        LocalInvite.Click+=(_,_)=>ChangeLocal(Local with { Invites=!Local.Invites });
        LocalQuiet.Click+=(_,_) =>
        {
            if (garden.News.QuietUntil>DateTimeOffset.UtcNow.ToUnixTimeMilliseconds())
                garden.StoreNews(garden.News with { QuietUntil=0 });
            else garden.QuietToday();
            ShowTopics();
        };
        RetryTopics.Click+=(_,_) =>
        {
            if (garden.TopicsUnreadable) garden.LoadTopics();
            else if (garden.TopicsFailed) garden.StoreTopics(Local);
            if (garden.NewsUnreadable) garden.LoadNews();
            else if (garden.NewsFailed) garden.StoreNews(garden.News);
            ShowTopics();
        };
        NextExercise.Click+=(_,_)=>{ variant=(variant+1)%3; ShowTopics(); };
        MoreTopic.Click+=(_,_)=>Rate(Preference.More);
        PauseTopic.Click+=(_,_)=>Rate(Preference.Paused);
        AssignTodo.Click+=(_,_) =>
        {
            if (CurrentTodo is not Guid id || Item is not { Project:true } item) return;
            ChangeLocal(Local.Link(id,item.Includes(id) ? null : item.Id));
        };
        MemoryText.TextChanged+=(_,_)=>UpdateCheck();
        UseNote.Click+=(_,_) =>
        {
            if (waitingId!=null && MemoryText.Text.Length==0)
                MemoryText.Text=WaitNote.Text.ReplaceLineEndings(" ").Replace('\t',' ').Trim();
        };
        UseCheck.Click+=(_,_) =>
        {
            if (waitingId==null || WaitNote.Text.Length!=0 || Item is not { Project:true,Reminder.Length:>0 } item) return;
            WaitNote.Text=item.Reminder;
            Go(Sheet.Wait,UseCheck);
        };
        SaveMemory.Click+=(_,_) =>
        {
            if (Item is not { Project:true } item || string.IsNullOrWhiteSpace(MemoryText.Text)) return;
            var next=Local.Update(item.Id,item.Preference,MemoryText.Text);
            if (next==Local) return;
            if (item.Reminder.Length>0) DiscardQuestion(item.Id);
            MemoryText.Clear();
            MemoryEditor.IsExpanded=false;
            ChangeLocal(next);
        };
        ForgetReminder.Click+=(_,_) =>
        {
            if (Item is not { Project:true } item) return;
            DiscardQuestion(item.Id);
            MemoryEditor.IsExpanded=true;
            ChangeLocal(Local.Update(item.Id,item.Preference,""));
        };
        ForgetTopic.Click+=(_,_) =>
        {
            if (Item is not {} item) return;
            if (!confirmForget) { confirmForget=true; ShowTopics(); return; }
            DiscardQuestion(item.Id);
            MemoryText.Clear();
            currentTopic=null;
            TopicHeading.Text=Exercise.Text=RecallText.Text="";
            ChangeLocal(Local.Forget(item.Id));
            if (trail.TryPeek(out var last) && last.Page==Sheet.Topics) GoBack();
            else Navigate(Sheet.Topics);
        };
        AskTopic.Click+=(_,_)=>OfferQuestion(AskTopic);
        AskReminder.Click+=(_,_)=>OfferQuestion(AskReminder);
        CareAsk.Click+=(_,_)=>OfferQuestion(CareAsk);
        KeepQuestion.Click+=(_,_)=>Go(Sheet.Draft,KeepQuestion);
        ReplaceQuestion.Click+=(_,_)=>{ if (pendingQuestion!=null) OfferQuestion(pendingQuestion,true); };
    }

    private void UpdateCheck()
    {
        SaveMemory.IsEnabled=!string.IsNullOrWhiteSpace(MemoryText.Text) && !MemoryText.Text.Trim().Any(char.IsControl);
        UseNote.Visibility=ShowIf(waitingId!=null && !string.IsNullOrWhiteSpace(WaitNote.Text) && MemoryText.Text.Length==0);
    }

    private void Rate(Preference preference)
    {
        if (Item is {} item)
            ChangeLocal(Local.Update(item.Id,item.Preference==preference ? Preference.Normal : preference,item.Reminder));
    }

    private void ChangeLocal(Topics next)
    {
        confirmForget=false;
        CancelQuestion();
        garden.StoreTopics(next);
        ShowTopics();
    }

    private void AddTopic(bool project)
    {
        var next=Local.Add(TopicName.Text,project);
        if (next==Local)
        {
            NameProblem.Text=L("请换个不重复的名称，每类最多 12 条。","Choose a unique name. Up to 12 of each kind.");
            return;
        }
        TopicName.Clear();
        ChangeLocal(next);
        ChooseTopic(next.Items[^1].Id,project ? AddProject : AddInterest);
    }

    private void ChooseTopic(Guid id,Button source)
    {
        currentTopic=id;
        variant=0;
        Go(Sheet.Topic,source);
    }

    internal void OpenTopic(Guid id,bool activate)
    {
        if (Local.Find(id)==null) return;
        currentTopic=id;
        variant=0;
        Open(Sheet.Topic,garden.Companion.Bounds,activate);
    }

    private void ShowTopics()
    {
        TopicsPage.Visibility=ShowIf(Page==Sheet.Topics);
        TopicPage.Visibility=ShowIf(Page==Sheet.Topic);
        TopicLink.Content=ChatTopics.Content=L("聊点自己的 · 项目与兴趣","My projects and interests");
        bool unreadable=garden.TopicsUnreadable || garden.NewsUnreadable;
        bool failed=garden.TopicsFailed || garden.NewsFailed;
        TopicFault.Visibility=ShowIf((Page is Sheet.Topic or Sheet.Topics) && (failed || unreadable));
        TopicWarning.Text=unreadable ? L("本机设置无法读取。请检查资料目录后重试。","Settings unreadable. Check the data directory and retry.") :
            L("更改尚未保存。退出后旧内容可能恢复，请先重试。","Changes unsaved. Old data may return on restart. Retry before quitting.");
        RetryTopics.Content=L("重试","Retry");
        if (Page==Sheet.Topics)
        {
            LocalHelp.Text=L("自选话题只存在本机 Data 目录，明文保存。等满 5 分钟且空闲时才可邀请，气泡不写私人内容。与 AI 前沿共用冷却和今天安静。不会自动联网或提问。",
                "Saved as plain text in Data. Invitations wait for 5 minutes and idle time. No names in bubbles. Cooldown and Quiet today are shared with AI news. No automatic fetch or question.");
            TopicLabel.Text=L("兴趣或项目别名 · 最多 30 字","Interest or project alias · up to 30 characters");
            Label(TopicName,TopicLabel.Text);
            LocalInvite.Content=Local.Invites ? L("关闭项目和兴趣邀请","Turn off local invitations") : L("等 AI 时聊项目和兴趣","Invite me while I wait");
            LocalInvite.IsEnabled=Local.Items.Length>0 && (Local.Invites || !unreadable && !failed);
            LocalQuiet.Visibility=ShowIf(Local.Invites);
            LocalQuiet.Content=garden.News.QuietUntil>DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() ?
                L("今天已静默 · 恢复邀请","Quiet today · Resume invitations") : L("今天安静","Quiet today");
            LocalQuiet.IsEnabled=!garden.NewsUnreadable;
            AddInterest.Content=L("添加兴趣","Add interest");
            AddProject.Content=L("新建项目","Add project");
            AddInterest.IsEnabled=AddProject.IsEnabled=!garden.TopicsUnreadable;
            if (renderedTopics==Local && renderedEnglish==garden.Prefs.English) return;
            renderedTopics=Local;
            renderedEnglish=garden.Prefs.English;
            TopicList.Children.Clear();
            foreach (var item in Local.Items.OrderByDescending(t=>t.Project))
            {
                var tag=item.Project ? L("项目","Project") : L("兴趣","Interest");
                if (item.Preference==Preference.More) tag+=L(" · 优先"," · More");
                if (item.Preference==Preference.Paused) tag+=L(" · 暂停"," · Paused");
                var b=GateButton(tag+"  "+item.Name+"   ›","Topic"+item.Id.ToString("N"),x=>ChooseTopic(item.Id,x),true);
                b.HorizontalContentAlignment=HorizontalAlignment.Left;
                Label(b,(string)b.Content);
                b.Content=new TextBlock { Text=(string)b.Content,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(6,3,6,3) };
                TopicList.Children.Add(b);
            }
            return;
        }
        // Drop detached controls that still contain a deleted name.
        if (renderedTopics!=Local) { renderedTopics=null; TopicList.Children.Clear(); }
        if (Page!=Sheet.Topic || Item is not {} topic) return;
        TopicHeading.Text=(topic.Project ? L("项目 · ","Project · ") : L("兴趣 · ","Interest · "))+topic.Name;
        ProjectOptions.Visibility=ShowIf(topic.Project);
        if (topic.Project)
        {
            int count=topic.Todos?.Length ?? 0;
            var other=Local.Linked(CurrentTodo);
            ProjectContext.Text=L($"已关联 {count} 件待办。先从首页选一件，再关联到这里。下次选中时可查看提醒。",
                $"{count} linked to-dos. Choose one on Home to link it. Its reminder will be available next time.");
            AssignTodo.Visibility=ShowIf(CurrentTodo!=null);
            AssignTodo.Content=other==topic ? L("解除当前待办关联","Unlink current to-do") : other!=null ?
                L("把当前待办改关联到这里","Move current to-do here") : L("关联当前待办","Link current to-do");
            Recall.Visibility=ShowIf(topic.Reminder.Length>0);
            RecallLabel.Text=L("上次留的提醒还适用吗？","Does your last check still apply?");
            RecallText.Text=topic.Reminder;
            AskReminder.Content=L("用这条提醒提问 · 先预览","Ask about this check · Review");
            ForgetReminder.Content=L("忘掉这条提醒","Forget this reminder");
            UseCheck.Visibility=ShowIf(waitingId!=null && WaitNote.Text.Length==0);
            UseCheck.Content=L("填入这次陪等纸条","Use in this wait");
            MemoryEditor.Header=topic.Reminder.Length==0 ? L("给下次留个提醒","Leave a reminder") : L("修改提醒","Update reminder");
            Label(MemoryText,L("项目提醒","Project reminder"));
            UseNote.Content=L("从本次陪等纸条填入","Fill from this wait");
            UpdateCheck();
            SaveMemory.Content=topic.Reminder.Length==0 ? L("下次做这个项目时提醒","Remind me next time") : L("替换上次的提醒","Replace reminder");
        }
        Exercise.Text=topic.Exercise(variant,garden.Prefs.English);
        NextExercise.Content=L("换个角度","Another angle");
        AskTopic.Content=L("聊聊这句 · 先预览","Ask about this · Review");
        TopicPrivacy.Text=L("确认后才发送。删除会清除关联聊天，已发请求无法撤回。",
            "Review before sending. Deletion clears the related chat. Sent requests cannot be recalled.")+
            (topic.Project ? L(" 返回会丢弃未保存的提醒草稿。"," Back discards an unsaved check.") : "");
        MoreTopic.Content=topic.Preference==Preference.More ? L("取消优先","Undo priority") : L("多来点","More like this");
        PauseTopic.Content=topic.Preference==Preference.Paused ? L("恢复推荐","Resume") : L("少聊这个","Pause this");
        ForgetTopic.Content=confirmForget ? L("确认删除并清除关联聊天","Confirm delete and clear related chat") : L("删除这项","Delete this");
        AllTopics.Content=L("全部项目与兴趣","All projects and interests");
    }
}
