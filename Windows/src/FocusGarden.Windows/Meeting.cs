using System;
using System.Windows.Threading;

namespace FocusGarden.Windows;

internal sealed partial class Garden
{
    private readonly DispatcherTimer meetingTimer=new() { Interval=TimeSpan.FromMinutes(1) };
    internal Func<long> MeetingClock { get; set; }=()=>PcReadings.Now;
    private long meetingUntil;
    internal int MeetingMinutes => (int)Math.Ceiling(Math.Max(0,meetingUntil-MeetingClock())/60000.0);
    internal bool Meeting => MeetingMinutes>0;
    internal bool Muted => Meeting || AlertsPaused;

    internal void SetMeeting(int minutes)
    {
        if (minutes is not (0 or 30 or 60 or 120)) return;
        meetingUntil=minutes==0 ? 0 : MeetingClock()+minutes*60000L;
        if (minutes>0)
        {
            CancelInvite();
            HideReminder();
            bubble.Dismiss();
        }
        meetingTimer.Stop();
        if (minutes>0) meetingTimer.Start();
        Refresh();
    }

    private void CheckMeeting()
    {
        if (!Meeting) meetingTimer.Stop();
        Refresh();
    }
}

public partial class Card
{
    private void BindMeeting()
    {
        MeetingLink.Click+=(_,_)=>Go(Sheet.Meeting,MeetingLink);
        MeetingStatus.Click+=(_,_)=>Go(Sheet.Meeting,MeetingStatus);
        Meet30.Click+=(_,_)=>garden.SetMeeting(30);
        Meet60.Click+=(_,_)=>garden.SetMeeting(60);
        Meet120.Click+=(_,_)=>garden.SetMeeting(120);
        EndMeeting.Click+=(_,_)=>garden.SetMeeting(0);
    }

    private void ShowMeeting()
    {
        int left=garden.MeetingMinutes;
        MeetingLink.Content=L("会议免扰","Meeting mode")+(left>0 ? L($" · 剩余 {left} 分钟",$" · {left} min left") : "");
        MeetingStatus.Visibility=ShowIf(left>0);
        MeetingStatus.Content=MeetingLink.Content+"  ›";
        MeetingPage.Visibility=ShowIf(Page==Sheet.Meeting);
        if (Page!=Sheet.Meeting) return;
        MeetingHeading.Text=left>0 ? L($"已静默 · 还剩 {left} 分钟",$"Quiet · {left} min left") :
            L("这场会议要多久？","How long is your meeting?");
        MeetingHelp.Text=L("暂时收起时景的所有气泡。专注、任务和排队照常，未读留在爪印里。选择时长会从现在重新计时。",
            "Hide all Focus Garden pop-ups. Focus, tasks and the queue continue. Find unread alerts under the paw. Each choice restarts the timer.");
        MeetingPrivacy.Text=L("手动开启，不读取日历或麦克风。到时、手动结束或退出时景后失效。不会更改 Windows 通知设置。",
            "Manual only. No calendar or microphone access. Ends on timeout, on request or when you quit. Windows settings stay unchanged.")+
            (garden.AlertsPaused ? L(" 单独的气泡暂停仍有效。"," The separate alert mute is still active.") : "");
        Meet30.Content=L("30 分钟","30 min");
        Meet60.Content=L("1 小时","1 hour");
        Meet120.Content=L("2 小时","2 hours");
        EndMeeting.Content=L("结束会议免扰","End meeting mode");
        EndMeeting.Visibility=ShowIf(left>0);
    }
}
