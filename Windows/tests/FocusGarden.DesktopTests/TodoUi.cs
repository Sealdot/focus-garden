using System;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static void CheckTodos(Garden g,string data)
    {
        var c=g.Card;
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        var store=g.Todos;
        void Use(Todo item,string action) => Click(ActionButton(c.TodoRows,action+item.Id.ToString("N")));
        c.Open(Sheet.Home,null,false);
        Check(!c.ResumeTodo.IsVisible && !File.Exists(Path.Combine(data,"todos.json")),"no list file or backlog on first open");
        c.TaskName.Text="写周报";
        Check(c.SaveTask.IsVisible,"save only action available");
        Click(c.SaveTask);
        var todo=store.List.Items.Single();
        Check(c.TaskName.Text=="" && g.Engine.Data.Active==null && !c.ResumeTodo.IsVisible,"capture does not start or pin");
        Click(c.TodoLink);
        Use(todo,"Use");
        Check(c.Page==Sheet.Home && c.LinkedTodo.IsVisible && c.TaskName.Text==todo.Title && g.Engine.Data.Active==null,
            "choose only fills the round");
        Click(c.Start);
        Check(g.Engine.Data.Active is { Task:"" } s && s.TodoId==todo.Id && c.CurrentTask.Text==todo.Title,
            "local link without copying title by default");
        demo.Seconds+=1080;
        Click(c.TodoLink); Click(c.NewTodo);
        c.TodoTitle.Text="约访谈"; Click(c.StoreTodo);
        Check(g.Engine.View().Active is { Paused:false } && store.List.Items.Length==2,"add while focusing without pausing");
        Click(c.Back); Click(c.End); Click(c.ConfirmEnd);
        Check(g.Engine.Data.History.Single().Recorded==1080 && c.ResumeTodo.IsVisible,"saved time resumes the linked item");
        Click(c.More); Click(c.Records);
        c.UpdateLayout();
        var presenter=(ContentPresenter)c.Entries.ItemContainerGenerator.ContainerFromIndex(0);
        Button? Action(DependencyObject node)
        {
            if (node is Button button && button.Tag is Session) return button;
            for (int i=0;i<System.Windows.Media.VisualTreeHelper.GetChildrenCount(node);i++)
                if (Action(System.Windows.Media.VisualTreeHelper.GetChild(node,i)) is { } found) return found;
            return null;
        }
        Click(Action(presenter)!);
        Check(c.Page==Sheet.Edit && c.TodoTitle.Text==todo.Title,"history remembers the linked title");
        c.TodoNext.Text="核对渠道差异";
        Click(c.StoreTodo); Click(c.Back); Click(c.Back);
        c.TaskName.Text="写周报"; Click(c.SaveTask);
        Click(c.ResumeTodo);
        Check(c.LinkedNext.Text.Contains("核对渠道") && g.Engine.Data.Active==null,"pinned next step survives later and duplicate captures");
        Capture(c,"resume-zh");
        c.KeepTitle.IsChecked=true;
        Click(c.Start);
        demo.Seconds+=900;
        Click(c.End); Click(c.ConfirmEnd);
        var history=new DiskLibrary(data).Load().History;
        Check(history.Length==2 && history[1].Task==todo.Title && history[1].TodoId==todo.Id &&
            todo.Seconds(history)==1980 && !store.List.ById(todo.Id)!.Done,"33 minutes, two linked sessions and no automatic completion");
        Click(c.TodoLink);
        Capture(c,"todos-zh");
        Use(todo,"Done");
        Check(store.List.ById(todo.Id)!.Done && store.List.Items.Count(t=>t.Title==todo.Title && !t.Done)==1,
            "completion leaves same title independent");
        Click(c.ShowCompleted); Use(todo,"Done"); Click(c.ShowCompleted);
        Check(!store.List.ById(todo.Id)!.Done,"reopen");
        Click(c.PasteTodo); c.PlainList.Text="- [x] skip\n- [ ] Review figures\n2. Publish";
        Click(c.PreviewList);
        Check(c.Candidates.Children.Count==2,"preview skips checked rows");
        Check(c.ListCounts.IsVisible && c.ListCounts.Text.Contains("2") && c.ListCounts.Text.Contains("1"),"preview states available and skipped counts");
        Capture(c,"list-counts");
        c.PlainList.Text+="\n";
        Check(!c.ListCounts.IsVisible && c.Candidates.Children.Count==0,"edits hide stale counts");
        Click(c.PreviewList);
        Click(ActionButton(c.Candidates,"Line0"));
        c.TodoTitle.Text="Review all figures";
        Click(c.UseText);
        Check(c.Page==Sheet.Home && c.TaskName.Text=="Review all figures" && !c.LinkedTodo.IsVisible &&
            store.List.Items.Length==3 && g.Engine.Data.Active==null,"one-off choice changes neither saved list nor timer");
        c.TaskName.Clear();
        Click(c.ResumeTodo);
        c.TaskName.Text="Edited";
        Check(!c.LinkedTodo.IsVisible,"editing unlinks title");
        c.TaskName.Clear();
        g.Change(g.Prefs with { English=true });
        Click(c.TodoLink); Capture(c,"todos-en");
        Use(todo,"Edit");
        Check(c.TodoHistory.Children.Count==2,"view each linked session");
        Capture(c,"next-en");
        Check(new TodoStore(data).List.ById(todo.Id)!.Next=="核对渠道差异","next step persists separately");
        g.Quit();
    }

    private sealed class OfflineNews : HttpMessageHandler
    {
        internal int Reads;
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token)
        {
            Reads++;
            var date=DateTimeOffset.UtcNow.AddDays(-1);
            string fixture=request.RequestUri!.AbsolutePath.EndsWith(".xml") ? "<rss/>" :
                System.Text.Json.JsonSerializer.Serialize(new[] { new { paper=new { id=date.ToString("yyMM")+".01001",
                    title="Offline fixture · KV cache",summary="Sample only",publishedAt=date } } });
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content=new StringContent(fixture) });
        }
    }

    private static async void CheckWait(Garden g,string data)
    {
        var c=g.Card;
        var center=g.Reminders;
        var source=new OfflineNews();
        c.Feed=new Frontier(source);
        void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        c.Open(Sheet.Home,null,false);
        Click(c.Start);
        Click(c.More); Click(c.WaitLink);
        Check(!c.WaitingClock.IsVisible && source.Reads==0 && !center.Book.Codex && !center.Book.Script,"navigation starts no waiting or network source");
        Click(c.BeginWait);
        c.WaitNote.Text="检查导出的小字";
        demo.Seconds+=30;
        g.Refresh();
        Check(c.WaitingClock.IsVisible && g.Engine.View().Remaining==1470,"manual wait coexists with focus");
        Check(c.BoundTurns.Children.OfType<TextBlock>().Any(t=>t.Text.Contains("未设提醒")),"waiting alone never promises a task alert");
        Capture(c,"wait-zh");
        Click(c.WaitTodo);
        Check(c.TodoTitle.Text==c.WaitNote.Text,"preview only the selected check");
        Click(c.StoreTodo);
        Check(g.Todos.List.Items.Single().Wait!=null && !c.WaitTodo.IsEnabled,"one saved item per wait");
        Click(c.DraftLink); c.DraftText.Text="本地问题"; Click(c.SelectDraft);
        Check(c.DraftText.SelectedText=="本地问题" && source.Reads==0,"local draft only");
        Click(c.Back); Click(c.NewsLink);
        Check(source.Reads==0,"news page requires another click");
        Click(c.ReadNews);
        for (int i=0;i<100 && c.StoryCard.Children.Count==0;i++) await Task.Delay(25);
        Check(source.Reads==3 && c.StoryCard.Children.Count==1,"public feed UI via isolated handler");
        g.Change(g.Prefs with {English=true});
        Capture(c,"news-fixture-en");
        Click(ActionButton(c.StoryCard,"StoryDraft"));
        Check(c.SwitchStory.IsVisible && source.Reads==3,"a new topic needs a separate decision");
        Click(c.KeepChat);
        Check(c.DraftText.Text=="本地问题" && source.Reads==3,"untrusted title does not enter an existing question");
        Click(c.Back); Click(c.Back); Click(c.StopWaiting);
        Check(c.EndWaitPrompt.IsVisible,"confirm before losing draft");
        Click(c.KeepWaiting); c.Dismiss();
        c.Open(Sheet.Home,null,false);
        Check(c.WaitReturn.IsVisible,"waiting survives closing card");
        Click(c.WaitReturn);
        Click(c.StopWaiting); Click(c.ClearWait);
        Check(c.DraftText.Text=="" && c.WaitNote.Text=="" && g.Engine.View().Remaining==1470 &&
            g.Todos.List.Items.Length==1,"end only clears temporary notes and draft");
        Click(c.Back);
        Click(c.End); Click(c.ConfirmEnd);
        Check(g.Engine.Data.History.Single().Recorded==30 && !File.ReadAllText(Path.Combine(data,"focus.json")).Contains("本地问题"),
            "wait time never credited separately and no draft persisted");
        Click(c.More); Click(c.ReminderLink); Click(c.MuteAlerts);
        Check(g.Muted && c.MuteHelp.Text.Contains("queue continue"),"temporary mute explains monitoring and queue");
        c.Dismiss();
        center.Change(center.Book.Enable(TaskSource.Script,true));
        var id=new RoundId(TaskSource.Script,Guid.NewGuid(),Guid.NewGuid());
        long stamp=DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()+1;
        center.Ingest([new(id,TurnPhase.Running,stamp,stamp)]);
        center.Change(center.Book.Subscribe(id,false,"确认交付内容"));
        c.Open(Sheet.Wait,null,false);
        Click(c.BeginWait);
        Click(ActionButton(c.BoundTurns,"Follow"+id.Turn.ToString("N")));
        Check(center.Book.Open.Single() is { Watch:true,Check:"确认交付内容" },"explicit follow preserves an existing check");
        Click(c.StopWaiting);
        c.Dismiss();
        Check(center.Book.Open.Single().Watch && !g.ReminderVisible,"ending a wait never cancels subscribed alerts");
        center.Ingest([new(id,TurnPhase.Completed,stamp,stamp+2000)]);
        Check(!g.ReminderVisible && g.ReminderPopups==0 && center.Book.Unread==1,"muted result stays unread");
        c.Open(Sheet.Home,null,false);
        Click(c.HomeTask); Click(c.NoticeTodo);
        Check(c.TodoTitle.Text=="确认交付内容","protected reminder can become a to-do");
        Click(c.StoreTodo);
        Check(center.Book.Unread==1 && c.ReviewNotice.IsVisible && !c.NoticeTodo.IsEnabled &&
            g.Todos.List.ForTurn(id)!=null,"saving check preserves protected unread and is idempotent");
        Click(c.ReviewNotice);
        Click(c.More); Click(c.ReminderLink); Click(c.MuteAlerts);
        center.Change(center.Book.Enable(TaskSource.Script,false));
        Check(!g.Muted && center.Book.Unread==0 && new TodoStore(data).List.ForTurn(id)!=null &&
            g.Engine.Data.History.Length==1,"read and source removal leave saved checks intact");
        g.Quit();
    }
}
