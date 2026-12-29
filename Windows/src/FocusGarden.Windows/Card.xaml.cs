using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using FocusGarden.Core;
using Screen = System.Windows.Forms.Screen;
using Drawing = System.Drawing;
using static FocusGarden.Windows.Native;

namespace FocusGarden.Windows;

internal enum Sheet { Home, Duration, More, Records, Outcome, Desktop, Settings, Exit, Shortcut, Reminders, Sources, Watch, Notice, Care, Gate, Grant, Tips, Todos, Edit, Paste, Wait, Draft, News, Topics, Topic, Meeting }

public partial class Card : Window
{
    private readonly Garden garden;
    private readonly nint handle;
    private readonly Stack<(Sheet Page, Control ReturnTo, Guid? TopicId, int Variant)> trail = new();
    private bool syncing, confirming, hideOnBlur;
    private Guid? editing;
    private Guid? shortcutSession;
    private Drawing.Rectangle? anchor;
    private long closedOnTray;
    private bool closedShortcut;
    private int Selected => garden.NextKind==TimerKind.Break ? garden.BreakMinutes : garden.SelectedMinutes;
    private string L(string zh,string en) => garden.L(zh,en);
    private static Visibility ShowIf(bool yes) => yes ? Visibility.Visible : Visibility.Collapsed;
    private static void Label(DependencyObject control,string text) => AutomationProperties.SetName(control,text);
    internal Sheet Page { get; private set; }
    internal bool IsShortcut => Page == Sheet.Shortcut;

    internal Card(Garden garden)
    {
        this.garden = garden;
        InitializeComponent();
        Avatar.Source = Portrait.Create();
        handle = new WindowInteropHelper(this).EnsureHandle();
        SetWindowLong(handle,ExStyle,GetWindowLong(handle,ExStyle) | ToolWindow);
        SizeChanged += (_,_) => { if (IsVisible) Place(); };
        Closing += (_,e) => { if (!garden.Quitting) { e.Cancel = true; Dismiss(); } };
        Deactivated += (_,_) =>
        {
            if (!hideOnBlur || !IsVisible) return;
            if (garden.TrayBounds()?.Contains(System.Windows.Forms.Cursor.Position) == true)
            {
                closedShortcut = IsShortcut;
                closedOnTray = Environment.TickCount64;
                Dismiss(!closedShortcut);
                return;
            }
            Dismiss();
        };
        PreviewKeyDown += (_,e) =>
        {
            if (e.IsRepeat && e.Key == Key.Enter && !Note.IsKeyboardFocused) e.Handled = true;
            else if (e.Key == Key.Escape) { e.Handled = true; GoBack(); }
            else if (e.Key == Key.Enter && (TaskName.IsKeyboardFocused || Minutes.IsKeyboardFocused))
            {
                e.Handled = true;
                if (Minutes.IsKeyboardFocused) UseCustom();
                else if (Keyboard.Modifiers == ModifierKeys.Control) RememberTask();
                else Begin();
            }
        };
        Back.Click += (_,_) => GoBack();
        CloseCard.Click += (_,_) => Dismiss(true);
        More.Click += (_,_) => Go(Sheet.More,More);
        BindStudio();
        BindFocusOptions();
        CountdownMode.Click += (_,_) => SelectTimer(TimerKind.Countdown);
        CountUpMode.Click += (_,_) => SelectTimer(TimerKind.CountUp);
        BreakMode.Click += (_,_) => SelectTimer(TimerKind.Break);
        Desktop.Click += (_,_) => Go(Sheet.Desktop,Desktop);
        Settings.Click += (_,_) => Go(Sheet.Settings,Settings);
        SwitchLanguage.Click += (_,_) => garden.Change(garden.Prefs with { English = !garden.Prefs.English });
        TaskName.TextChanged += (_,_) =>
        {
            Placeholder.Visibility = ShowIf(TaskName.Text.Length == 0);
            if (!syncing && !fillingTodo)
            {
                selectedTodo=null;
                KeepTitle.IsChecked=false;
                ShowHomeTodo();
                Start.Content=garden.StartLabel;
                if (garden.NextKind==TimerKind.Countdown && garden.OnceMinutes==null) ModeHelp.Visibility=Visibility.Collapsed;
            }
            if (!syncing && garden.Engine.View() is { Active: null, SaveFailed: true })
            {
                garden.Engine.DiscardFailedStart();
                garden.Refresh();
            }
        };
        Note.TextChanged += (_,_) =>
        {
            NoteHint.Visibility = ShowIf(Note.Text.Length == 0);
            if (!syncing) { garden.Engine.WriteNote(Note.Text); garden.Refresh(); }
        };
        foreach (int n in new[] { 1,5,10,15,20,25,30,50 })
        {
            var b = new Button { FontSize = 13, Padding = new Thickness(1,6,1,6), Margin = new Thickness(2) };
            AutomationProperties.SetAutomationId(b,"Preset" + n);
            b.Click += (_,_) => Choose(n);
            Presets.Children.Add(b);
            presets.Add((n,b));
        }
        Options.Click += (_,_) =>
        {
            if (garden.Engine.Data.Active!=null || garden.NextKind==TimerKind.CountUp) return;
            durationProject=DraftProject?.Id;
            durationTodo=LinkedItem?.Id;
            Minutes.Text = Selected.ToString();
            MinuteError.Visibility = Visibility.Collapsed;
            Go(Sheet.Duration,Options);
            Minutes.SelectAll();
        };
        Minutes.TextChanged += (_,_) => MinuteError.Visibility = Visibility.Collapsed;
        ApplyMinutes.Click += (_,_) => UseCustom();
        Start.Click += (_,_) => Begin();
        Pause.Click += (_,_) => Toggle();
        End.Click += (_,_) =>
        {
            if (garden.Engine.View().Active?.Kind!=TimerKind.CountUp) { Confirm(true); return; }
            garden.Engine.EndEarly();
            garden.Refresh();
            FocusPrimary();
        };
        CancelEnd.Click += (_,_) => Confirm(false);
        ConfirmEnd.Click += (_,_) =>
        {
            if (!confirming) return;
            confirming = false;
            garden.Engine.EndEarly();
            garden.Refresh();
            FocusPrimary();
        };
        Reload.Click += (_,_) => { garden.Reload(); FocusPrimary(); };
        RetryStart.Click += (_,_) =>
        {
            if (garden.CanStart && garden.Engine.View() is { Active:null, SaveFailed:true }) Begin();
        };
        Retry.Click += (_,_) =>
        {
            if (garden.Engine.View() is not { Active:not null, SaveFailed:true }) return;
            garden.Engine.Retry();
            garden.Refresh();
            FocusPrimary();
        };
        RetryPreferences.Click += (_,_) => garden.RetryPreferences();
        void Watch(CheckBox box, Action update)
        {
            void Changed(object sender, RoutedEventArgs e) { if (!syncing) update(); }
            box.Checked += Changed;
            box.Unchecked += Changed;
        }
        Watch(ShowPet, () => garden.Change(garden.Prefs with { Hidden = ShowPet.IsChecked != true }));
        Watch(Through, () => garden.Change(garden.Prefs with { Through = Through.IsChecked == true }));
        Watch(Reduce, () => garden.Change(garden.Prefs with { ReducedMotion = Reduce.IsChecked == true }));
        BindReminders(Watch);
        CheckSources.Click += (_,_) => Center.CheckConnections();
        BindCare(Watch);
        BindGate(Watch);
        BindTodos();
        BindWait();
        BindChat();
        BindTopics();
        BindMeeting();
        ResetPosition.Click += (_,_) => garden.Change(garden.Prefs with { Position = null, Hidden = false });
        RestoreClicks.Click += (_,_) => RestoreMouse();
        RecoverPet.Click += (_,_) =>
        {
            if (garden.Prefs.Hidden) garden.Change(garden.Prefs with { Hidden = false });
            else RestoreMouse();
            FocusPrimary();
        };
        Scale.ValueChanged += (_,_) =>
        {
            if (!syncing) garden.Change(garden.Prefs with { Scale = Math.Round(Scale.Value,1) });
        };
        QuickOpen.Click += (_,_) => HomePage();
        QuickPet.Click += (_,_) => { garden.Change(garden.Prefs with { Hidden = !garden.Prefs.Hidden }); Dismiss(); };
        QuickRestore.Click += (_,_) => { RestoreMouse(); Dismiss(); };
        QuickFocus.Click += (_,_) =>
        {
            var v = garden.Engine.View();
            if (!garden.CanStart || v.SaveFailed || v.Pose == Pose.Due || v.Active?.Id != shortcutSession)
            {
                HomePage();
                return;
            }
            if (v.Active == null) Begin(); else Toggle();
            if (garden.Engine.View().SaveFailed) HomePage(); else Dismiss();
        };
        Quit.Click += (_,_) =>
        {
            var v = garden.Engine.View();
            if (v.Active is { Paused:false } || garden.NeedsRetry(v) || Center.WriteFailed || HasDrafts)
                Go(Sheet.Exit,Quit);
            else garden.Quit();
        };
        CancelQuit.Click += (_,_) => GoBack();
        ConfirmQuit.Click += (_,_) => { if (Page == Sheet.Exit) garden.Quit(); };
        PauseQuit.Click += (_,_) =>
        {
            if (Page != Sheet.Exit) return;
            if (garden.Engine.View().Active is { Paused:false }) Toggle();
            var v = garden.Engine.View();
            if (!garden.NeedsRetry(v) && !Center.WriteFailed && v.Active is not { Paused:false }) garden.Quit();
            else if (Center.WriteFailed) Navigate(Sheet.Reminders);
            else HomePage();
        };
    }

    private readonly List<(int Minutes,Button Button)> presets = new();
    private void RestoreMouse() => garden.Change(garden.Prefs with { Through = false });
    private void Toggle() { garden.Engine.TogglePause(); garden.Refresh(); }

    private void SelectTimer(TimerKind kind)
    {
        if (garden.Engine.Data.Active!=null || kind==garden.NextKind) return;
        garden.Engine.DiscardFailedStart();
        garden.NextKind=kind;
        garden.Refresh();
    }

    private void Begin()
    {
        if (!garden.CanStart || garden.Engine.View().Active != null) return;
        var item = LinkedItem;
        var kind=garden.NextKind;
        if (garden.Engine.Start(Selected,item==null || KeepTitle.IsChecked==true ? TaskName.Text : "",item?.Id,kind))
        {
            garden.NextKind=TimerKind.Countdown;
            if (kind!=TimerKind.Break)
            {
                if (kind==TimerKind.Countdown) garden.OnceMinutes=null;
                selectedTodo=null;
                TaskName.Clear();
            }
            else garden.BreakMinutes=5;
        }
        garden.Refresh();
        if (!IsShortcut) FocusPrimary();
    }

    private void Confirm(bool yes)
    {
        confirming = yes;
        garden.Refresh();
        if (yes) CancelEnd.Focus(); else Pause.Focus();
    }

    private void UseCustom()
    {
        if (ReadMinutes(out int n)) Choose(n);
    }

    private void Choose(int n)
    {
        if (Page!=Sheet.Duration || garden.Engine.Data.Active!=null || garden.NextKind==TimerKind.CountUp) return;
        if (n != Selected) garden.Engine.DiscardFailedStart();
        if (garden.NextKind==TimerKind.Break) garden.BreakMinutes=n;
        else garden.OnceMinutes=n;
        HomePage();
    }

    private void HomePage()
    {
        trail.Clear();
        Navigate(Sheet.Home);
    }

    private void Go(Sheet page, Control source)
    {
        trail.Push((Page,source,Page==Sheet.Topic ? currentTopic : null,variant));
        Navigate(page);
    }

    private void GoBack()
    {
        if (Page==Sheet.Care && confirmCareOff) { CancelCareOff(); return; }
        if (Page==Sheet.Reminders && clearPreview!=null) { CancelClearTurns(); return; }
        if (Page==Sheet.Draft && preview!=null) { LeaveReview(); return; }
        if (Page == Sheet.Home && confirming) { Confirm(false); return; }
        if (Page == Sheet.Home && titleFor!=null) { ResetTitle(); garden.Refresh(); return; }
        while (trail.TryPop(out var previous))
        {
            if (previous.Page==Sheet.Topic)
            {
                if (Local.Find(previous.TopicId)==null) continue;
                currentTopic=previous.TopicId;
                variant=previous.Variant;
            }
            Navigate(previous.Page);
            if (previous.ReturnTo.IsVisible && previous.ReturnTo.IsEnabled) previous.ReturnTo.Focus();
            return;
        }
        if (Page is Sheet.Desktop or Sheet.Reminders or Sheet.Notice or Sheet.Care or Sheet.Gate or Sheet.Draft or Sheet.News or Sheet.Topics or Sheet.Topic or Sheet.Meeting) HomePage();
        else Dismiss(true);
    }

    private void Navigate(Sheet page)
    {
        confirmCareOff=false;
        confirmForget=false;
        CancelQuestion();
        if (Page==Sheet.Outcome && page!=Sheet.Outcome) ChooseLink.IsExpanded=false;
        if (Page==Sheet.Topic && page!=Sheet.Topic) MemoryText.Clear();
        if (Page==Sheet.News && page!=Sheet.News) StopReading();
        if (Page==Sheet.Draft && page!=Sheet.Draft) PauseChat();
        if (Page==Sheet.Edit && page!=Sheet.Edit) ResetEditor();
        if (Page==Sheet.Paste && page!=Sheet.Edit) { PlainList.Clear(); Candidates.Children.Clear(); }
        ResetExposure();
        Page = page;
        if (page==Sheet.Topic) MemoryEditor.IsExpanded=Item?.Reminder.Length==0;
        confirming = false;
        Scroller.ScrollToHome();
        Refresh(garden.Engine.View());
        UpdateLayout();
        Place();
        FocusPrimary();
        if (Page==Sheet.Draft) RestoreReading();
    }

    private void FocusPrimary()
    {
        if (!IsVisible) return;
        Control target = Page switch
        {
            Sheet.Home when Reload.IsVisible => Reload,
            Sheet.Home when Retry.IsVisible => Retry,
            Sheet.Home when RetryStart.IsVisible => RetryStart,
            Sheet.Home when Pause.IsVisible => Pause,
            Sheet.Home => Start,
            Sheet.More => Records,
            Sheet.Records => paws ? PawTab : day.HasValue ? DailyTab : RecentTab,
            Sheet.Outcome => OutcomeText,
            Sheet.Duration => Minutes,
            Sheet.Desktop => ShowPet,
            Sheet.Settings => SwitchLanguage,
            Sheet.Reminders => Sources,
            Sheet.Care => CareEnabled,
            Sheet.Gate => GateEnabled.IsEnabled ? GateEnabled : GoCare,
            Sheet.Grant => Decline,
            Sheet.Tips => TipsEnabled,
            Sheet.Todos => NewTodo.IsEnabled ? NewTodo : ReadTodos,
            Sheet.Edit => TodoTitle,
            Sheet.Paste => PlainList,
            Sheet.Wait => waitingId.HasValue ? WaitNote : BeginWait,
            Sheet.Draft => preview!=null ? ReviewText : conversation.Turns.Count>0 ? Reading : DraftText,
            Sheet.News when RecentNews.IsExpanded => RecentNews,
            Sheet.News => readOriginal ?? ReadNews,
            Sheet.Topics => TopicName,
            Sheet.Topic => Item?.Project==true ? Back : NextExercise,
            Sheet.Meeting => garden.Meeting ? EndMeeting : Meet60,
            Sheet.Sources => CodexEnabled,
            Sheet.Watch => NotifyOnce,
            Sheet.Exit => CancelQuit,
            Sheet.Shortcut => QuickFocus,
            _ => Back
        };
        target.Focus();
    }

    internal void Open(Sheet page,Drawing.Rectangle? from,bool activate = true)
    {
        if (closedOnTray != 0 && Environment.TickCount64 - closedOnTray < 350 &&
            page is Sheet.Home or Sheet.Shortcut && (page == Sheet.Shortcut) == closedShortcut)
        {
            closedOnTray = 0;
            return;
        }
        garden.HideReminder();
        garden.CancelInvite();
        trail.Clear();
        closedOnTray = 0;
        if (page == Sheet.Shortcut) shortcutSession = garden.Engine.View().Active?.Id;
        RecentRounds.IsExpanded = false;
        anchor = from;
        hideOnBlur = activate;
        ShowActivated = activate;
        Navigate(page);
        if (!IsVisible) Show();
        garden.Refresh();
        UpdateLayout();
        Place();
        if (activate)
        {
            SetForegroundWindow(handle);
            Activate();
            FocusPrimary();
        }
    }

    internal void Dismiss(bool deliberate = false)
    {
        CancelClearTurns();
        confirmCareOff=false;
        ChooseLink.IsExpanded=false;
        CancelQuestion();
        confirmForget=false;
        StopReading();
        if (Page==Sheet.Draft) PauseChat();
        var before = Center.Book;
        var next = deliberate && IsVisible && Page == Sheet.Home ? before.ReadVisible(exposed) : before;
        ResetExposure();
        trail.Clear();
        confirming = false;
        Hide();
        if (next != before) Center.Change(next);
    }

    private void Place()
    {
        var screen = anchor is { } a ? Screen.FromRectangle(a) : Screen.PrimaryScreen!;
        var area = screen.WorkingArea;
        double dpi = Dpi(screen);
        MaxHeight = Math.Max(150,area.Height/dpi - 16);
        Width = Math.Min(IsShortcut ? 238 : 374,area.Width/dpi - 16);
        var size = new Drawing.Size(Round(Width*dpi),Round(ActualHeight*dpi));
        int gap = Round(8*dpi);
        var target = anchor ?? new Drawing.Rectangle(area.Right-gap,area.Bottom,1,1);
        var p = new Drawing.Point(target.Right-size.Width,target.Top-gap-size.Height);
        if (p.Y < area.Top) p.Y = target.Bottom + gap;
        if (target.Left >= area.Right) p.X = area.Right - size.Width - gap;
        if (target.Right <= area.Left) p.X = area.Left + gap;
        area.Inflate(-gap,-gap);
        p = Fit(area,p,size);
        SetWindowPos(handle,0,p.X,p.Y,0,0,NoSize | KeepZ | NoActivation);
    }
}
