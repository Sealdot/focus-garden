using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private TodoStore Todos => garden.Todos;
    private Guid? selectedTodo,editId,editWait;
    private RoundId? editTurn;
    private Session? editSession;
    private bool fillingTodo,completedList,fromPaste;
    private int limit = 12;
    private TodoList? shownList, cachedList;
    private Session[]? shownHistory,cachedHistory;
    private bool shownEnglish,canFill;
    private Todo? resume;
    private Todo? LinkedItem => Todos.List.ById(selectedTodo) is { Done:false } item ? item : null;
    private bool CanFill => garden.CanStart && garden.Engine.Data.Active==null && !garden.Engine.View().SaveFailed &&
        (TaskName.Text.Length==0 || LinkedItem!=null);
    private string TodoError => Todos.Unreadable
        ? L("待办文件无法读取，已保留原件。专注仍可用。","Cannot read to-dos. File preserved. Focus is available.")
        : L("待办未保存。请检查目录和空间再试。","To-do not saved. Check permissions and disk space, then retry.");

    private void BindTodos()
    {
        TodoTitle.TextChanged += (_,_) => { if (Page==Sheet.Edit && !syncing) ShowTodos(garden.Engine.View()); };
        TodoNext.TextChanged += (_,_) => { if (Page==Sheet.Edit && !syncing) ShowTodos(garden.Engine.View()); };
        TodoLink.Click += (_,_) =>
        {
            completedList=false;
            limit=12;
            shownList=null;
            Go(Sheet.Todos,TodoLink);
        };
        ReadTodos.Click += (_,_) => { Todos.Reload(); garden.Refresh(); };
        SaveTask.Click += (_,_) => RememberTask();
        ResumeTodo.Click += (_,_) => { if (ResumeItem() is { } todo) Fill(todo.Title,todo.Id); };
        NewTodo.Click += (_,_) => EditTodo(NewTodo);
        PasteTodo.Click += (_,_) => { ListCounts.Visibility=Visibility.Collapsed; PlainList.Clear(); Candidates.Children.Clear(); Go(Sheet.Paste,PasteTodo); };
        PlainList.TextChanged += (_,_) => { Candidates.Children.Clear(); ListCounts.Visibility=Visibility.Collapsed; };
        PreviewList.Click += (_,_) =>
        {
            Candidates.Children.Clear();
            var lines = TodoList.Preview(PlainList.Text,out int skipped);
            ListCounts.Visibility=Visibility.Visible;
            ListCounts.Text=L($"可选 {lines.Length} 条 · 跳过 {skipped} 条（空行不计）",$"{lines.Length} available · {skipped} skipped (blank lines excluded)");
            if (lines.Length==0) Candidates.Children.Add(Detail(L("没有可用的行。","No eligible lines.")));
            foreach (var text in lines)
            {
                var choice = GateButton(text,"Line"+Candidates.Children.Count,b => EditTodo(b,text,paste:true));
                choice.Content = Detail(text);
                Label(choice,text);
                Candidates.Children.Add(choice);
            }
        };
        StoreTodo.Click += (_,_) => StoreEdit();
        UseText.Click += (_,_) =>
        {
            if (!fromPaste || !CanFill || string.IsNullOrWhiteSpace(TodoTitle.Text)) return;
            Fill(TodoTitle.Text.Trim(),null);
            ResetEditor();
            PlainList.Clear();
        };
        ShowCompleted.Click += (_,_) => { completedList=!completedList; limit=12; shownList=null; garden.Refresh(); };
        MoreTodos.Click += (_,_) => { limit+=12; shownList=null; garden.Refresh(); };
        NoticeTodo.Click += (_,_) =>
        {
            if (detail?.Task is not { Signal.Finished:true } r || Todos.List.ForTurn(r.Signal.Id)!=null) return;
            EditTodo(NoticeTodo,r.Check,turn:r.Signal.Id);
        };
    }

    private void RememberTask()
    {
        if (LinkedItem!=null || garden.Engine.Data.Active!=null || string.IsNullOrWhiteSpace(TaskName.Text)) return;
        if (Todos.Change(Todos.List.Add(TaskName.Text))) { TaskName.Clear(); TodoLink.Focus(); }
        garden.Refresh();
    }

    private void Fill(string text,Guid? id)
    {
        if (!CanFill || id!=null && Todos.List.ById(id) is not { Done:false }) return;
        if (garden.NextKind==TimerKind.Break) garden.NextKind=TimerKind.Countdown;
        fillingTodo=true;
        try { selectedTodo=id; TaskName.Text=text; KeepTitle.IsChecked=false; }
        finally { fillingTodo=false; }
        HomePage();
    }

    private Todo? ResumeItem()
    {
        var history = garden.Engine.Data.History;
        if (cachedList!=Todos.List || cachedHistory!=history)
        {
            cachedList=Todos.List;
            cachedHistory=history;
            resume=cachedList.Resume(history);
        }
        return resume;
    }

    private void ShowHomeTodo()
    {
        var selected = LinkedItem;
        SaveTask.Visibility = ShowIf(selected==null && !string.IsNullOrWhiteSpace(TaskName.Text));
        ResumeTodo.Visibility = ShowIf(TaskName.Text.Length==0 && CanFill && ResumeItem()!=null);
        ResumeTodo.ToolTip = resume?.Title;
        LinkedTodo.Visibility = ShowIf(selected!=null);
        LinkProject.Content=Local.Linked(selected?.Id) switch
        {
            { Reminder.Length:>0 } => L("上次的项目提醒还适用吗？  ›","Review your project reminder  ›"),
            {} => L("查看关联项目  ›","View linked project  ›"),
            null => L("关联项目提醒…","Link a project reminder…")
        };
        LinkedNext.Text = selected?.Next is { Length:>0 } next ? L("下一步 · ","Next · ")+next :
            L("已关联待办。改动标题会解除关联。","Linked to a to-do. Editing this title unlinks it.");
        KeepTitle.Content = L("标题也写入专注记录","Include title in focus history");
    }

    private void LeaveForNext(object sender,RoutedEventArgs e)
    {
        if (sender is Button { Tag:Session saved } source)
        {
            var existing = Todos.List.ForSession(saved);
            if (existing?.Done==true)
            {
                completedList=true;
                shownList=null;
                Go(Sheet.Todos,source);
                return;
            }
            EditTodo(source,existing?.Title ?? saved.Task,existing,saved);
        }
    }

    private void EditTodo(Button source,string title="",Todo? item=null,Session? saved=null,
        RoundId? turn=null,Guid? wait=null,bool paste=false)
    {
        editId=item?.Id;
        editSession=saved;
        editTurn=turn;
        editWait=wait;
        fromPaste=paste;
        TodoTitle.Text=title;
        TodoNext.Text=item?.Next ?? "";
        TodoHistory.Children.Clear();
        if (item!=null)
        {
            foreach (var s in garden.Engine.Data.History.Where(item.Includes).Reverse())
                TodoHistory.Children.Add(Detail($"{s.Started.ToLocalTime():yyyy-MM-dd HH:mm} · {Garden.Duration(s.Recorded ?? 0)}"+
                    (string.IsNullOrWhiteSpace(s.Note) ? "" : "\n"+s.Note)));
        }
        Go(Sheet.Edit,source);
        if (saved!=null && title.Length>0) TodoNext.Focus();
    }

    private void ResetEditor()
    {
        TodoTitle.Clear();
        TodoNext.Clear();
        TodoHistory.Children.Clear();
        editSession=null;
        editId=editWait=null;
        editTurn=null;
        fromPaste=false;
    }

    private void StoreEdit()
    {
        if (Page!=Sheet.Edit || string.IsNullOrWhiteSpace(TodoTitle.Text)) return;
        var list=Todos.List;
        var next=editId is Guid id ? list.Update(id,TodoTitle.Text,TodoNext.Text) :
            list.Add(TodoTitle.Text,TodoNext.Text,editSession,editTurn,editWait);
        if (!Todos.Change(next)) { garden.Refresh(); return; }
        if (selectedTodo==editId && editId!=null)
        {
            fillingTodo=true;
            try { TaskName.Text=next.ById(editId)!.Title; }
            finally { fillingTodo=false; }
        }
        if (fromPaste) PlainList.Clear();
        bool paste = fromPaste;
        ResetEditor();
        GoBack();
        if (paste && Page==Sheet.Paste) GoBack();
    }

    private void ShowTodos(Snapshot view)
    {
        TodoLink.Content=L("待办","To-dos");
        SavedLabel();
        TodosPage.Visibility = ShowIf(Page==Sheet.Todos);
        EditPage.Visibility = ShowIf(Page==Sheet.Edit);
        PastePage.Visibility = ShowIf(Page==Sheet.Paste);
        if (Page==Sheet.Home)
        {
            ShowHomeTodo();
            ListWarning.Visibility=ShowIf(Todos.WriteFailed || Todos.Unreadable);
            ListWarning.Text=TodoError;
        }
        if (Page==Sheet.Notice)
        {
            var row = detail?.Task;
            NoticeTodo.Visibility=ShowIf(row?.Signal.Finished==true);
            bool added = row!=null && Todos.List.ForTurn(row.Signal.Id)!=null;
            NoticeTodo.Content=added ? L("已加入待办","Already saved") : L("加入待办…","Add to to-dos…");
            NoticeTodo.IsEnabled=!added && !Todos.Unreadable;
        }
        if (Page==Sheet.Paste)
        {
            PasteHelp.Text=L("手动粘贴纯文本或 Markdown 清单。跳过已勾选和超过 160 字的行，选一行后可修改。",
                "Paste text or a Markdown checklist. Checked lines and lines over 160 characters are skipped. Pick one to edit.");
            Label(PlainList,PasteHelp.Text);
            PreviewList.Content=L("预览清单","Preview list");
        }
        if (Page==Sheet.Edit)
        {
            bool pin = editSession!=null || editId!=null;
            EditHelp.Text=pin ? L("保存后可从首页接着做。原记录和手记保持不变。","Save to resume from Home. Past sessions and notes stay unchanged.") :
                L("只把这件事存到本机。不会开始计时、发出消息或标记已读。","Save one item locally. No timer, messages or read receipts.");
            Label(TodoTitle,L("待办标题","To-do title"));
            NextLabel.Text=L("下一步（可选）","Next step (optional)");
            Label(TodoNext,NextLabel.Text);
            StoreTodo.Content=pin ? L("留到下次","Save for next time") : L("存为本机待办","Save to this PC");
            UseText.Content=L("只填入本轮","Use for one session only");
            UseText.Visibility=ShowIf(fromPaste && CanFill);
            UseText.IsEnabled=!string.IsNullOrWhiteSpace(TodoTitle.Text) && TodoNext.Text.Length==0;
            TodoWarning.Visibility=ShowIf(Todos.WriteFailed || Todos.Unreadable || string.IsNullOrWhiteSpace(TodoTitle.Text));
            TodoWarning.Text=Todos.WriteFailed || Todos.Unreadable ? TodoError : L("写一个标题再保存。","Enter a title to save.");
            StoreTodo.IsEnabled=!Todos.Unreadable && !string.IsNullOrWhiteSpace(TodoTitle.Text);
        }
        if (Page!=Sheet.Todos) return;
        var list = Todos.List;
        var history = garden.Engine.Data.History;
        bool available = !Todos.Unreadable;
        NewTodo.IsEnabled=PasteTodo.IsEnabled=available;
        NewTodo.Content=L("＋ 记一件","＋ New to-do");
        PasteTodo.Content=L("粘贴清单","Paste a list");
        ReadTodos.Visibility=ShowIf(!available);
        ReadTodos.Content=L("重新读取待办","Reload to-dos");
        TodoHelp.Text=!available || Todos.WriteFailed ? TodoError :
            view.Active!=null ? garden.Label(view)+" · "+Garden.Duration(view.DisplaySeconds ?? 0) :
            CanFill ? L("选一件带回首页，确认后再开始。","Pick an item to fill Home. Start when ready.") :
            L("先处理首页的输入，再选择另一件事。","Finish the draft on Home before choosing another item.");
        if (shownList==list && shownHistory==history && shownEnglish==garden.Prefs.English && canFill==CanFill) return;
        shownList=list;
        shownHistory=history;
        shownEnglish=garden.Prefs.English;
        canFill=CanFill;
        TodoRows.Children.Clear();
        ShowCompleted.Content=completedList ? L("返回未完成","Back to open items") : L("查看已完成","Show completed");
        ShowCompleted.Visibility=ShowIf(completedList || list.Items.Any(t => t.Done));
        var items=list.Items.Where(t => t.Done==completedList).Take(limit+1).ToArray();
        MoreTodos.Visibility=ShowIf(items.Length>limit);
        MoreTodos.Content=L("再看一些","Show more");
        if (items.Length==0 && available) TodoRows.Children.Add(Detail(L("这里还没有待办。","No items here yet.")));
        foreach (var item in items.Take(limit))
        {
            string suffix=item.Id.ToString("N");
            var panel=new StackPanel();
            panel.Children.Add(Detail(item.Title,true));
            if (item.Next.Length>0) panel.Children.Add(Detail(L("下一步 · ","Next · ")+item.Next));
            var sessions=history.Where(item.Includes).ToArray();
            if (sessions.Length>0) panel.Children.Add(Detail(L($"{sessions.Length} 轮 · ",$"{sessions.Length} sessions · ")+Garden.Duration(item.Seconds(sessions))));
            var buttons=new System.Windows.Controls.Primitives.UniformGrid { Columns=item.Done ? 1 : 3 };
            if (!item.Done)
            {
                var choose=GateButton(L("选这件","Use"),"Use"+suffix,_=>Fill(item.Title,item.Id),true);
                choose.IsEnabled=canFill;
                buttons.Children.Add(choose);
                buttons.Children.Add(GateButton(L("下一步","Next step"),"Edit"+suffix,b=>EditTodo(b,item.Title,item)));
            }
            buttons.Children.Add(GateButton(item.Done ? L("重新打开","Reopen") : L("做完了","Done"),"Done"+suffix,_=>
            {
                if (Todos.Change(Todos.List.Toggle(item.Id)) && selectedTodo==item.Id)
                {
                    selectedTodo=null;
                    TaskName.Clear();
                }
                garden.Refresh();
            }));
            panel.Children.Add(buttons);
            TodoRows.Children.Add(Box(panel));
        }
    }

    private void SavedLabel()
    {
        SaveTask.Content=L("只记下来","Save for later");
        ResumeTodo.Content=L("接着做  ›","Continue  ›");
    }
}
