using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using FocusGarden.Core;
using Screen = System.Windows.Forms.Screen;
using Drawing = System.Drawing;
using static FocusGarden.Windows.Native;

namespace FocusGarden.Windows;

public partial class Card : Window
{
    private readonly Garden garden;
    private readonly nint handle;
    private bool syncing, confirming;
    private int minutes = 25;
    private Guid? editing;
    private Picture? shown;
    private Drawing.Rectangle? anchor;
    private bool hideOnBlur = true;
    private long closedOnTray;
    private string L(string zh, string en) => garden.L(zh,en);
    private static Visibility VisibleIf(bool yes) => yes ? Visibility.Visible : Visibility.Collapsed;
    private static void NameOf(DependencyObject control, string name) => AutomationProperties.SetName(control,name);

    internal Card(Garden garden)
    {
        this.garden = garden;
        InitializeComponent();
        handle = new WindowInteropHelper(this).EnsureHandle();
        SetWindowLong(handle,ExStyle,GetWindowLong(handle,ExStyle) | ToolWindow);
        SizeChanged += (_,_) => { if (IsVisible) Place(); };
        PreviewKeyDown += (_,e) =>
        {
            if (e.Key == Key.Escape)
            {
                e.Handled = true;
                if (confirming) Confirm(false);
                else Dismiss();
            }
            if (e.Key == Key.Enter && (TaskName.IsKeyboardFocused || Minutes.IsKeyboardFocused))
            {
                e.Handled = true;
                if (Minutes.IsKeyboardFocused) UseCustom();
                else Begin();
            }
        };
        Closing += (_,e) => { if (!garden.Quitting) { e.Cancel = true; Dismiss(); } };
        Deactivated += (_,_) =>
        {
            if (!hideOnBlur || !IsVisible) return;
            if (garden.TrayBounds()?.Contains(System.Windows.Forms.Cursor.Position) == true)
                closedOnTray = Environment.TickCount64;
            Dismiss();
        };
        CloseCard.Click += (_,_) => Dismiss();
        SwitchLanguage.Click += (_,_) => garden.Change(garden.Prefs with { English = !garden.Prefs.English });
        TaskName.TextChanged += (_,_) => Placeholder.Visibility = VisibleIf(TaskName.Text.Length == 0);
        Note.TextChanged += (_,_) =>
        {
            NoteHint.Visibility = VisibleIf(Note.Text.Length == 0);
            if (!syncing) { garden.Engine.WriteNote(Note.Text); garden.Refresh(); }
        };
        foreach (int n in new[] { 1,5,10,15,20,25,30,50 })
        {
            var button = new Button { Tag = n, FontSize = 13, Padding = new Thickness(2,4,2,4) };
            button.Click += (_,_) => Choose(n);
            Presets.Children.Add(button);
        }
        Options.Click += (_,_) =>
        {
            Picker.Visibility = VisibleIf(!Picker.IsVisible);
            Minutes.Text = minutes.ToString();
            if (Picker.IsVisible) { Minutes.Focus(); Minutes.SelectAll(); }
        };
        ApplyMinutes.Click += (_,_) => UseCustom();
        Start.Click += (_,_) => Begin();
        Pause.Click += (_,_) => { garden.Engine.TogglePause(); garden.Refresh(); };
        End.Click += (_,_) => Confirm(true);
        CancelEnd.Click += (_,_) => Confirm(false);
        ConfirmEnd.Click += (_,_) =>
        {
            if (!confirming) return;
            confirming = false;
            garden.Engine.EndEarly();
            garden.Refresh();
        };
        Retry.Click += (_,_) =>
        {
            if (garden.CanStart && garden.Engine.View() is { SaveFailed: true, Active: null }) Begin();
            else garden.Retry();
        };
        Pet.Click += (_,_) => garden.Pet();
        Peek.Click += (_,_) => garden.Peek();
        Desktop.Click += (_,_) => Settings.Visibility = VisibleIf(!Settings.IsVisible);
        void Watch(CheckBox box, Action update)
        {
            void Changed(object sender, RoutedEventArgs e) { if (!syncing) update(); }
            box.Checked += Changed;
            box.Unchecked += Changed;
        }
        Watch(ShowPet, () => garden.Change(garden.Prefs with { Hidden = ShowPet.IsChecked != true }));
        Watch(Through, () => garden.Change(garden.Prefs with { Through = Through.IsChecked == true }));
        Watch(Reduce, () => garden.Change(garden.Prefs with { ReducedMotion = Reduce.IsChecked == true }));
        ResetPosition.Click += (_,_) => garden.Change(garden.Prefs with { Position = null, Hidden = false, Scale = 1.6, Through = false });
        Scale.ValueChanged += (_,_) =>
        {
            if (!syncing) garden.Change(garden.Prefs with { Scale = Math.Round(Scale.Value,1) });
        };
        Last.Click += (_,_) => LastNote.Visibility = VisibleIf(!LastNote.IsVisible);
        Quit.Click += (_,_) => garden.Quit();
    }

    private void Confirm(bool yes)
    {
        confirming = yes;
        garden.Refresh();
        if (yes) CancelEnd.Focus(); else Pause.Focus();
    }

    private void UseCustom()
    {
        if (int.TryParse(Minutes.Text, out int n) && n is >= 1 and <= 1440) Choose(n);
        else
        {
            Minutes.Clear();
            Minutes.Focus();
            Warning.Text = L("请输入 1 到 1440 之间的整数。","Enter a whole number from 1 to 1440.");
            Warning.Visibility = Visibility.Visible;
        }
    }

    private void Choose(int n)
    {
        minutes = n;
        Picker.Visibility = Visibility.Collapsed;
        garden.Refresh();
        Start.Focus();
    }

    private void Begin()
    {
        if (garden.Engine.Start(minutes,TaskName.Text))
        {
            minutes = 25;
            TaskName.Clear();
            Picker.Visibility = Visibility.Collapsed;
        }
        garden.Refresh();
        if (Pause.IsVisible) Pause.Focus();
    }

    internal void Open(bool settings, Drawing.Rectangle? from, bool activate = true)
    {
        if (closedOnTray != 0 && Environment.TickCount64 - closedOnTray < 350)
        {
            closedOnTray = 0;
            return;
        }
        anchor = from;
        hideOnBlur = activate;
        ShowActivated = activate;
        Settings.Visibility = VisibleIf(settings);
        Scroller.ScrollToHome();
        Refresh(garden.Engine.View(),garden.Current);
        Place();
        if (!IsVisible) Show();
        UpdateLayout();
        Place();
        if (activate)
        {
            SetForegroundWindow(handle);
            Activate();
            if (settings) ShowPet.Focus();
            else if (Retry.IsVisible) Retry.Focus();
            else if (Pause.IsVisible) Pause.Focus();
            else Start.Focus();
        }
    }

    internal void Dismiss()
    {
        confirming = false;
        LastNote.Visibility = Picker.Visibility = Visibility.Collapsed;
        Hide();
    }

    private void Place()
    {
        var screen = anchor is { } a ? Screen.FromRectangle(a) : Screen.PrimaryScreen!;
        var area = screen.WorkingArea;
        double dpi = Dpi(screen);
        MaxHeight = Math.Max(150,area.Height/dpi - 16);
        Width = Math.Min(366,area.Width/dpi - 16);
        var size = new Drawing.Size(Round(Width*dpi),Round(ActualHeight*dpi));
        int gap = Round(8*dpi);
        var target = anchor ?? new Drawing.Rectangle(area.Right-gap,area.Bottom,1,1);
        var p = new Drawing.Point(target.Right - size.Width, target.Top - gap - size.Height);
        if (p.Y < area.Top) p.Y = target.Bottom + gap;
        if (target.Left >= area.Right) p.X = area.Right - size.Width - gap;
        if (target.Right <= area.Left) p.X = area.Left + gap;
        area.Inflate(-gap,-gap);
        p = Fit(area,p,size);
        SetWindowPos(handle,0,p.X,p.Y,0,0,NoSize | KeepZ | NoActivation);
    }

    internal void Refresh(Snapshot v, Picture picture)
    {
        syncing = true;
        var prefs = garden.Prefs;
        bool active = v.Active != null, due = v.Pose == Pose.Due;
        var s = v.Active;
        if (s?.Id != editing)
        {
            confirming = false;
            editing = s?.Id;
            Note.Text = s?.Note ?? "";
            LastNote.Visibility = Visibility.Collapsed;
        }
        var last = garden.Engine.Data.History.LastOrDefault();
        Heading.Text = L("伙伴","Companion");
        Total.Text = L("累计 ","Total ") + Garden.Duration(garden.Engine.Data.History.Sum(x => (long)(x.Recorded ?? 0)));
        SwitchLanguage.Content = L("EN","中文");
        NameOf(SwitchLanguage,L("Switch to English","切换为中文"));
        NameOf(CloseCard,L("收起","Close"));
        Phase.Text = garden.Label(v);
        Time.FontSize = active ? 30 : 20;
        Time.Text = active ? Garden.Duration(v.Remaining!.Value) :
            v.Saved != null ? Garden.Duration(v.Saved.Recorded ?? 0) : L("一起开工吧","Let's focus");
        for (int i=0; i<4; i++)
            ((Border)Lights.Children[i]).Background = (Brush)FindResource(i < v.Marks ? "Lit" : "Unlit");
        if (shown != picture)
        {
            var art = new PetArt(picture);
            Preview.Source = BitmapSource.Create(125,72,96,96,PixelFormats.Bgra32,null,art.Pixels,125*4);
            shown = picture;
        }
        Warning.Text = garden.Alert(v);
        Warning.Visibility = VisibleIf(Warning.Text.Length > 0);
        Retry.Visibility = VisibleIf(garden.NeedsRetry(v));
        Retry.Content = L("重试保存","Retry save");
        Idle.Visibility = VisibleIf(!active);
        Idle.IsEnabled = garden.CanStart;
        Active.Visibility = VisibleIf(active);
        TaskLabel.Text = L("本次专注","This session");
        Placeholder.Text = L("这次想做什么？（选填）","What will you work on? (optional)");
        NameOf(TaskName,Placeholder.Text);
        Start.Content = L($"▶  开始专注 · {minutes} 分",$"▶  Focus · {minutes} min");
        Options.Content = L("其他时长","Duration");
        foreach (Button button in Presets.Children)
            button.Content = button.Tag + L(" 分"," min");
        MinuteLabel.Text = L("自定分钟","Minutes");
        NameOf(Minutes,L("自定分钟，1 到 1440","Minutes, 1 to 1440"));
        ApplyMinutes.Content = L("仅本轮","Use once");
        CurrentTask.Text = string.IsNullOrWhiteSpace(s?.Task) ? L("本次专注","This session") : s.Task;
        NoteHint.Text = L("留一笔手记…","Add a note…");
        NameOf(Note,NoteHint.Text);
        Note.IsReadOnly = due;
        NoteHint.Visibility = VisibleIf(Note.Text.Length == 0);
        if (due) confirming = false;
        Actions.Visibility = VisibleIf(!confirming && !due);
        Confirmation.Visibility = VisibleIf(confirming && !due);
        Pause.Content = s?.Paused == true ? L("▶  继续","▶  Resume") : L("Ⅱ  暂停","Ⅱ  Pause");
        End.Content = L("提前结束","End early");
        Question.Text = L("提前结束这轮专注？按实际用时保存，手记会保留。",
            "End now? Your time so far and your note will be saved.");
        CancelEnd.Content = L("取消","Cancel");
        ConfirmEnd.Content = L("确认结束","End session");
        Pet.Content = L("♡  抚摸","♡  Pet");
        Pet.IsEnabled = !prefs.Hidden;
        Peek.IsEnabled = !prefs.Hidden && !prefs.Through;
        Peek.Content = L("看杯子","Check cup");
        Desktop.Content = L("桌面设置  ⌄","Desktop  ⌄");
        ShowPet.Content = L("显示栗子","Show Chestnut");
        ShowPet.IsChecked = !prefs.Hidden;
        Through.Content = L("鼠标穿透","Click through");
        Through.IsChecked = prefs.Through;
        Reduce.Content = L("减少动态效果","Reduce motion");
        Reduce.IsChecked = prefs.ReducedMotion;
        Scale.Value = prefs.Scale;
        ScaleLabel.Text = L("大小 ","Size ") + prefs.Scale.ToString("0.0") + "×";
        NameOf(Scale,ScaleLabel.Text);
        ResetPosition.Content = L("找回栗子","Reset pet");
        Hint.Text = prefs.Hidden ? L("栗子已隐藏，可在桌面设置中找回。","Chestnut is hidden. Restore in Desktop.") :
            prefs.Through ? L("穿透已开启，可在桌面设置中关闭。","Click-through is on. Turn off in Desktop.") :
            L("点杯子看时间 · 拖动栗子换位置","Check the cup for time · Drag Chestnut to move");
        Quit.Content = L("退出时景","Quit");
        Last.Visibility = VisibleIf(last != null);
        Last.Content = L("上次专注  ","Last session  ") + Garden.Duration(last?.Recorded ?? 0);
        NameOf(LastNote,L("上次专注和手记","Last session and note"));
        string detail = string.Join(Environment.NewLine,new[] { last?.Task, last?.Note }
            .Where(x => !string.IsNullOrWhiteSpace(x)));
        if (detail.Length == 0) detail = L("这轮没有手记。","No note for this session.");
        if (LastNote.Text != detail) LastNote.Text = detail;
        syncing = false;
    }
}
