using System;
using System.Windows;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private Guid? durationTodo,durationProject,titleFor;
    internal Topic? DraftProject => garden.TopicsUnreadable || garden.TopicsFailed || Todos.Unreadable
        ? null : Local.FocusProject(LinkedItem?.Id);

    private void BindFocusOptions()
    {
        SavePersonal.Click+=(_,_)=>SaveDefault(false);
        SaveProject.Click+=(_,_)=>SaveDefault(true);
        InheritPersonal.Click+=(_,_)=>SaveDefault(true,true);
        UseDefault.Click+=(_,_) =>
        {
            if (Page!=Sheet.Duration || garden.Engine.Data.Active!=null || garden.NextKind!=TimerKind.Countdown) return;
            garden.OnceMinutes=null;
            garden.Engine.DiscardFailedStart();
            HomePage();
        };
        AddTitle.Click+=(_,_) =>
        {
            if (Page!=Sheet.Home || titleFor!=null || garden.Engine.View() is not
                { Active:{ Task:"",Kind:not TimerKind.Break } a, SaveFailed:false, Pose:not Pose.Due }) return;
            ResetTitle();
            titleFor=a.Id;
            garden.Refresh();
            SessionTitle.Focus();
        };
        CancelTitle.Click+=(_,_)=>{ ResetTitle(); garden.Refresh(); };
        SessionTitle.TextChanged+=(_,_) =>
        {
            TitleError.Text="";
            SaveTitle.IsEnabled=!string.IsNullOrWhiteSpace(SessionTitle.Text);
        };
        SaveTitle.Click+=(_,_) =>
        {
            if (Page!=Sheet.Home || titleFor is not Guid id || confirming) return;
            if (garden.Engine.AddTitle(id,SessionTitle.Text)) ResetTitle();
            else TitleError.Text=L("标题未保存。请核对输入和磁盘，再在本轮结束前重试。",
                "Title not saved. Check your text and disk, then retry before this session ends.");
            garden.Refresh();
        };
    }

    private void ResetTitle()
    {
        titleFor=null;
        SessionTitle.Clear();
        TitleError.Text="";
    }

    private void ShowTitle(Snapshot view)
    {
        if (titleFor!=null && titleFor!=view.Active?.Id) ResetTitle();
        bool available=view is { Active:{ Task:"",Kind:not TimerKind.Break }, Pose:not Pose.Due } && !confirming;
        AddTitle.Visibility=ShowIf(available && titleFor==null && !view.SaveFailed);
        AddTitle.Content=L("补写专注标题…","Add a focus title…");
        TitleEditor.Visibility=ShowIf(available && titleFor!=null);
        TitleHelp.Text=L("仅将你输入的标题存入本轮记录。保存后不可改，结束时未存的输入会清除。",
            "Only the title you type is saved for this session. It cannot be edited later. Unsaved text clears when the timer ends.");
        Label(SessionTitle,L("本轮标题，最多 160 字","Session title, up to 160 characters"));
        SaveTitle.IsEnabled=!view.SaveFailed && !string.IsNullOrWhiteSpace(SessionTitle.Text);
        SaveTitle.Content=L("存入本轮","Save title");
        CancelTitle.Content=L("放弃输入","Discard");
        TitleError.Visibility=ShowIf(TitleError.Text.Length>0);
    }

    private bool ReadMinutes(out int n)
    {
        if (int.TryParse(Minutes.Text,out n) && n is >=1 and <=1440) return true;
        MinuteError.Text=L("请输入 1 到 1440 之间的整数。","Enter a whole number from 1 to 1440.");
        MinuteError.Visibility=Visibility.Visible;
        Minutes.Focus();
        Minutes.SelectAll();
        return false;
    }

    private void SaveDefault(bool project,bool inherit=false)
    {
        if (Page!=Sheet.Duration || garden.NextKind!=TimerKind.Countdown || garden.Engine.Data.Active!=null) return;
        int n=0;
        if (!inherit && !ReadMinutes(out n)) return;
        bool saved=project ? durationTodo is Guid todo && durationProject is Guid target &&
            LinkedItem?.Id==todo && DraftProject?.Id==target && garden.SaveProjectMinutes(todo,target,inherit ? null : n)
            : garden.SavePersonalMinutes(n);
        if (!saved)
        {
            MinuteError.Text=L("默认时长未保存。请检查关联项目、设置和磁盘后重试。",
                "Default not saved. Check your project link, settings and disk, then retry.");
            MinuteError.Visibility=Visibility.Visible;
            return;
        }
        garden.Engine.DiscardFailedStart();
        garden.OnceMinutes=null;
        HomePage();
    }

    private void ShowDefaults()
    {
        PresetHelp.Text=L("下方快捷时长只用于本轮。","Quick picks apply once.");
        FocusDefaults.Visibility=ShowIf(garden.NextKind==TimerKind.Countdown);
        if (garden.NextKind!=TimerKind.Countdown) return;
        var item=DraftProject;
        int personal=garden.Prefs.PersonalMinutes;
        string summary=L($"个人默认 {personal} 分钟",$"Personal default · {personal} min");
        if (item!=null)
            summary+="\n"+(item.FocusMinutes is int n
                ? L($"「{item.Name}」优先使用项目默认 {n} 分钟。",$"“{item.Name}” uses its own {n} min default first.")
                : L($"「{item.Name}」跟随个人默认。",$"“{item.Name}” uses your personal default."));
        else summary+=L("。选用已关联项目的待办后，可设置项目时长。",
            ". Choose a project-linked to-do to set a project default.");
        DefaultDetails.Text=summary;
        SavePersonal.Content=L("存为个人默认","Save as personal default");
        SaveProject.Content=L("存为此项目默认","Save as project default");
        SaveProject.Visibility=ShowIf(item!=null);
        InheritPersonal.Content=L("清除项目时长，跟随个人默认","Remove override and use personal default");
        InheritPersonal.Visibility=ShowIf(item?.FocusMinutes!=null);
        UseDefault.Visibility=ShowIf(garden.OnceMinutes!=null);
        UseDefault.Content=L("本轮改用默认时长","Use default instead of one-time length");
    }
}
