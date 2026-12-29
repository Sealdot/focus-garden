using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    internal void Refresh(Snapshot v)
    {
        syncing = true;
        try
        {
            var p = garden.Prefs;
            var s = v.Active;
            bool home = Page == Sheet.Home;
            bool due = v.Pose == Pose.Due;
            if (editing != s?.Id)
            {
                editing = s?.Id;
                confirming = false;
                Note.Text = s?.Note ?? "";
            }
            if (due) confirming = false;
            Body.Margin = IsShortcut ? new(9,8,9,8) : new(18,17,18,12);
            Navigation.Visibility = ShowIf(!home && !IsShortcut);
            Home.Visibility = HomeHeader.Visibility = ShowIf(home);
            Picker.Visibility = ShowIf(Page == Sheet.Duration);
            Hub.Visibility = ShowIf(Page == Sheet.More);
            History.Visibility = ShowIf(Page == Sheet.Records);
            PetOptions.Visibility = ShowIf(Page == Sheet.Desktop);
            PreferencesPage.Visibility = ShowIf(Page == Sheet.Settings);
            Leaving.Visibility = ShowIf(Page == Sheet.Exit);
            Shortcuts.Visibility = ShowIf(IsShortcut);

            Back.Content = L("‹  返回","‹  Back");
            TitleText.Text = Page switch
            {
                Sheet.Duration => garden.NextKind==TimerKind.Break ? L("休息时长","Break length") : L("专注时长","Focus length"),
                Sheet.More => L("更多","More"),
                Sheet.Desktop => L("栗子和桌面","Chestnut & desktop"),
                Sheet.Outcome => L("本轮结果","Session outcome"),
                Sheet.Records => L("记录与工作室","Records & studio"),
                Sheet.Settings => L("设置","Settings"),
                Sheet.Reminders => L("任务提醒","Task alerts"),
                Sheet.Care => L("照看电脑","PC care"),
                Sheet.Gate => L("安排重任务","Work queue"),
                Sheet.Grant => L("核对放行范围","Review scope"),
                Sheet.Tips => L("功能建议","Feature tips"),
                Sheet.Todos => L("我的待办","My to-dos"),
                Sheet.Edit => L("待办和下一步","To-do & next step"),
                Sheet.Paste => L("挑一条","Pick one item"),
                Sheet.Wait => L("陪我等 AI","Wait with me"),
                Sheet.Draft => L("聊一句","Chat"),
                Sheet.News => L("AI 前沿","AI news"),
                Sheet.Topics => L("项目与兴趣","Projects & interests"),
                Sheet.Topic => L("聊点自己的","Local exercise"),
                Sheet.Meeting => L("会议免扰","Meeting mode"),
                Sheet.Sources => L("提醒来源","Sources"),
                Sheet.Notice => L("提醒详情","Alert details"),
                Sheet.Watch => L("这一轮","This turn"),
                Sheet.Exit => L("退出时景？","Quit Focus Garden?"),
                _ => ""
            };

            Warnings.Visibility = ShowIf(home || Page == Sheet.Settings || Page == Sheet.Desktop);
            Warning.Text = garden.Alert(v);
            Warning.Visibility = ShowIf(home && Warning.Text.Length != 0);
            Reload.Content = L("重新读取记录","Reload records");
            Reload.Visibility = ShowIf(home && !garden.CanStart);
            RetryStart.Content = L("重试 · ","Retry · ")+garden.StartLabel;
            RetryStart.Visibility = ShowIf(home && garden.CanStart && v.SaveFailed && s == null);
            Retry.Content = L("再存一次","Save again");
            Retry.Visibility = ShowIf(home && garden.CanStart && v.SaveFailed && s != null);
            RetryPreferences.Content = L("重新保存设置","Save settings again");
            PreferenceWarning.Text = L("设置尚未保存，请检查写入权限。","Settings not saved. Check write permissions.");
            PreferenceWarning.Visibility = RetryPreferences.Visibility = ShowIf(garden.PreferencesFailed);

            Heading.Text = L("栗子","Chestnut");
            Label(Avatar,Heading.Text);
            CloseCard.Content = L("收起","Hide");
            Label(CloseCard,L("收起浮卡，继续计时","Hide the card without pausing"));
            Greeting.Text = s != null || v.Saved != null ? garden.Label(v)
                : L("我在桌角，随时陪你","Here whenever you need me.");
            Idle.Visibility = ShowIf(s == null && garden.CanStart);
            Placeholder.Text = L("这一轮做什么？（选填）","What will you focus on? (optional)");
            Label(TaskName,Placeholder.Text);
            string start = garden.StartLabel;
            var next=garden.NextKind;
            bool rest=s?.Kind==TimerKind.Break, up=s?.Kind==TimerKind.CountUp;
            Choice(CountdownMode,L("专注","Focus"),next==TimerKind.Countdown);
            Choice(CountUpMode,L("正计时","Count up"),next==TimerKind.CountUp);
            Choice(BreakMode,L("休息","Break"),next==TimerKind.Break);
            ModeHelp.Visibility=ShowIf(next!=TimerKind.Countdown || garden.OnceMinutes!=null || DraftProject?.FocusMinutes!=null);
            ModeHelp.Text=next==TimerKind.Countdown
                ? garden.OnceMinutes!=null ? L("仅本轮使用这个时长","One-time duration") : L("使用关联项目的默认时长","Using the linked project default")
                : next==TimerKind.CountUp
                ? L("从零开始，暂停不计时。点「保存记录」结束，最长 24 小时。","Counts up from zero, excluding pauses. Save to finish. Limit 24 hours.")
                : L("只计休息，不计入专注。保留原来的任务和时长，到点后由你开始下一轮。","Breaks don’t count as focus. Your task and focus length stay here. Start again when ready.");
            TaskInput.Visibility=ShowIf(next!=TimerKind.Break);
            Options.Visibility=ShowIf(next!=TimerKind.CountUp);
            NoteInput.Visibility=ShowIf(!rest);
            ShowTitle(v);
            TimerHelp.Visibility=ShowIf(rest || up);
            TimerHelp.Text=rest ? L("这段时间不计入专注。休息结束后可手动开始专注。","Break time is excluded. Start focus manually when ready.") :
                L("仅累计专注时间，满 24 小时自动保存。","Only active time counts. Saves at 24 hours.");
            Start.Content = start;
            Start.Visibility = ShowIf(!v.SaveFailed || s != null);
            Options.Content = L("改时长","Duration");
            Active.Visibility = ShowIf(s != null);
            CurrentTask.Text = s?.Task is { Length:>0 } title ? title : Todos.List.ById(s?.TodoId)?.Title ?? "";
            CurrentTask.Visibility = ShowIf(CurrentTask.Text.Length>0);
            CurrentTask.ToolTip = CurrentTask.Text;
            Time.Text = Garden.Duration(v.DisplaySeconds ?? 0);
            Label(Time,(up ? L("已专注 ","Elapsed ") : L("剩余 ","Time remaining ")) + Time.Text);
            Progress.Visibility=ShowIf(!up);
            Progress.Value = s == null ? 0 : s.ActiveTicks * 100d / s.Duration;
            Label(Progress,L("本轮进度","Session progress"));
            NoteHint.Text = L("写点手记（选填）","Add a note (optional)");
            Label(Note,NoteHint.Text);
            Note.IsReadOnly = due;
            NoteHint.Visibility = ShowIf(Note.Text.Length == 0);
            Actions.Visibility = ShowIf(!confirming && !due);
            Confirmation.Visibility = ShowIf(confirming && !due);
            Pause.Content = s?.Paused == true ? L("继续","Resume") : L("暂停","Pause");
            End.Content = up ? L("保存记录","Save session") : rest ? L("结束休息","End break") : L("结束","End");
            Question.Text = rest ? L("结束休息，回到专注准备页？计时不会自动开始。","End your break? The next focus timer will wait for you.") : L("提前结束？已专注的时间和手记都会保留。","End early? Your time and note will be saved.");
            CancelEnd.Content = CancelQuit.Content = L("取消","Cancel");
            ConfirmEnd.Content = rest ? L("结束休息","End break") : L("确认结束","End session");
            var restore = L("恢复点击栗子","Enable clicks on Chestnut");
            var visibility = p.Hidden ? L("叫栗子出来","Bring Chestnut back") : L("让栗子回窝","Hide Chestnut");
            RecoverPet.Content = p.Hidden ? visibility : restore;
            RecoverPet.Visibility = ShowIf(p.Hidden || p.Through);
            if (home)
            {
                long today = garden.TodayMinutes;
                Today.Text = L($"今天已专注 {today} 分钟",$"{today} min focused today")+"  ›";
                TodayLink.ToolTip=L("查看今天的专注记录","View today’s saved sessions");
                Label(TodayLink,Today.Text+" "+TodayLink.ToolTip);
            }
            ShowReminders();
            ShowCare();
            ShowGate();
            ShowTodos(v);
            ShowWait();
            ShowTopics();
            ShowMeeting();

            if (Page == Sheet.Duration)
            {
                foreach (var (n,button) in presets)
                {
                    button.Content = n + L(" 分钟"," min");
                    button.Background = n == Selected ? (Brush)FindResource("Leaf") : Brushes.Transparent;
                }
                MinuteLabel.Text = L("自定时长（1–1440 分钟）","Custom duration (1–1440 minutes)");
                Label(Minutes,MinuteLabel.Text);
                ApplyMinutes.Content = L("只用于本轮","Use once");
                ShowDefaults();
            }
            Records.Content = L("记录与工作室","Records & studio");
            Desktop.Content = L("栗子和桌面","Chestnut & desktop");
            Settings.Content = L("设置","Settings");
            ShowStudio(v);
            ShowPet.Content = L("在桌面显示栗子","Show Chestnut on the desktop");
            ShowPet.IsChecked = !p.Hidden;
            Through.Content = L("让鼠标点到后面的窗口","Click through to windows behind");
            ThroughHint.Text = L("开启后，点托盘爪印可恢复点击栗子。","Use the tray paw to turn clicks back on.");
            Through.IsChecked = p.Through;
            Scale.Value = p.Scale;
            ScaleLabel.Text = L("栗子的大小  ","Size  ") + p.Scale.ToString("0.0") + "×";
            Label(Scale,ScaleLabel.Text);
            ResetPosition.Content = L("找回栗子到屏幕右下角","Return to the bottom right");
            RestoreClicks.Content = QuickRestore.Content = restore;
            RestoreClicks.Visibility = QuickRestore.Visibility = ShowIf(p.Through);
            LanguageLabel.Text = L("语言","Language");
            SwitchLanguage.Content = L("English","简体中文");
            Reduce.Content = L("减少动态效果","Reduce motion");
            Reduce.IsChecked = p.ReducedMotion;
            Quit.Content = L("退出时景","Quit Focus Garden");

            bool running = s is { Paused:false } && !due;
            bool risk = garden.NeedsRetry(v) || Center.WriteFailed || HasDrafts;
            ExitText.Text = running ? L("退出后仍会计时。也可以先暂停，下次再继续。",
                "The timer keeps running after you quit. Pause first to resume later.") :
                L("确定现在退出时景吗？","Quit Focus Garden now?");
            ExitRisk.Text = L("尚未保存的记录、设置或输入可能丢失。可以取消退出，先保存。",
                "Unsaved records, settings or text may be lost. Cancel to save first.");
            ExitRisk.Visibility = ShowIf(risk);
            PauseQuit.Visibility = ShowIf(running);
            PauseQuit.Content = L("先暂停再退出","Pause and quit");
            ConfirmQuit.Content = L("仍然退出","Quit anyway");

            QuickFocus.Content = !garden.CanStart || v.SaveFailed || due ? L("查看保存状态","Check saving status")
                : IsShortcut && shortcutSession != s?.Id ? L("查看本轮结果","View session result")
                : s == null ? start : rest ? s.Paused ? L("继续休息","Resume break") : L("暂停休息","Pause break") : s.Paused ? L("继续专注","Resume focus") : L("暂停专注","Pause focus");
            QuickPet.Content = visibility;
            QuickOpen.Content = L("打开时景","Open Focus Garden");
        }
        finally { syncing = false; }
    }
}

internal static class Portrait
{
    // Honey coat, striped forehead, cream muzzle and whiskers in the desktop palette.
    internal static BitmapSource Create()
    {
        string[] rows = [
            "...##..............##...",
            "...#f#............#f#...",
            "...#ff#..........#ff#...",
            "...#fpp##########ppf#...",
            "...#fppffstfftsffppf#...",
            "...#fffffstfftsfffff#...",
            "..#ffffffftfftfffffff#..",
            "..#sffffffffffffffffs#..",
            ".#fssffffffffffffffssf#.",
            ".#fffff##ffffff##fffff#.",
            ".#fffff##ffffff##fffff#.",
            ".#fffff##fccccf##fffff#.",
            ".#ffppffccccccccffppff#.",
            "###ffffccccnnccccffff###",
            "..#ffffcccc##ccccffff#..",
            "###sffffcc#cc#ccffffs###",
            "...##sfffccccccfffs##...",
            ".....###ssssssss###.....",
            "........########........"
        ];
        var pixels = string.Concat(rows).Select(ch => ch switch
        {
            '#' => 0x66563F, 'f' => 0xDEAA69, 't' => 0xBC844E, 's' => 0xA77449,
            'p' => 0xD78F71, 'n' => 0xA36C5B, 'c' => 0xF1DDB5, _ => 0
        }).Select(c => c == 0 ? 0 : c | unchecked((int)0xff000000)).ToArray();
        var bitmap = BitmapSource.Create(24,rows.Length,96,96,PixelFormats.Bgra32,null,pixels,24*4);
        bitmap.Freeze();
        return bitmap;
    }
}
