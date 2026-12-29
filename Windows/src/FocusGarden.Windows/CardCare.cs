using System;
using System.Linq;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private bool confirmCareOff;
    private void CancelCareOff()
    {
        confirmCareOff=false;
        garden.Refresh();
        CareEnabled.Focus();
    }

    private void BindCare(Action<CheckBox,Action> watch)
    {
        CareLink.Click += (_,_) => Go(Sheet.Care,CareLink);
        HomeCare.Click += (_,_) => Go(Sheet.Care,HomeCare);
        ClearCare.Click += (_,_) => { DiscardQuestion(null); garden.Care.Events.Clear(); garden.Refresh(); };
        watch(CareEnabled,() =>
        {
            if (CareEnabled.IsChecked==true) Center.Change(Center.Book with { ComputerCare=true });
            else if (Center.Book.ComputerCare)
            {
                confirmCareOff=true;
                garden.Refresh();
                KeepCare.Focus();
            }
        });
        KeepCare.Click += (_,_) => CancelCareOff();
        StopCare.Click += (_,_) =>
        {
            if (Page!=Sheet.Care || !confirmCareOff || !Center.Book.ComputerCare) return;
            confirmCareOff=false;
            Center.Change(Center.Book with { ComputerCare=false });
            CareEnabled.Focus();
        };
        watch(TellOnRecovery,() =>
        {
            var state = garden.Care.State;
            state.NotifyOnRecovery = state.Busy && TellOnRecovery.IsChecked == true;
        });
        DismissCare.Click += (_,_) =>
        {
            garden.Care.State.Dismiss();
            GoBack();
        };
    }

    private void ShowCare()
    {
        var state = garden.Care.State;
        CareLink.Content = L("照看电脑","PC care");
        CarePage.Visibility = ShowIf(Page == Sheet.Care);
        HomeCare.Visibility = ShowIf(Page == Sheet.Home && state.ShowOnHome);
        if (Page == Sheet.Home && state.ShowOnHome)
        {
            CareBrief.Text = garden.CareStatus()+"  ›";
            Label(HomeCare,CareLink.Content+" · "+garden.CareStatus());
        }
        if (!garden.Care.Running)
        {
            ClearCareChat();
            CareRecent.Text = "";
            CareWhy.IsExpanded = false;
        }
        if (Page != Sheet.Care) return;

        if (!Center.Book.ComputerCare) confirmCareOff=false;
        CareEnabled.IsEnabled = !Center.Unreadable && !confirmCareOff;
        StopCarePanel.Visibility=ShowIf(confirmCareOff);
        KeepCare.Content=L("继续照看","Keep on");
        StopCare.Content=L("确认停用","Turn off");
        StopCareImpact.Text=L("停用会停止采样和恢复提醒，清除本次照看记录及相关聊天。专注和任务提醒照常。",
            "Stops sampling and recovery tips. Clears PC care history and its chat. Focus and task alerts continue.");
        if (Center.Book.Coordinate)
            StopCareImpact.Text+=L(" 重任务协调会关闭，等待和今日放行将取消。已启动的工作继续。"," This also stops coordination and cancels waiting and daily grants. Running work continues.");
        CareEnabled.IsChecked = Center.Book.ComputerCare;
        CareEnabled.Content = L("让栗子照看电脑","Let Chestnut watch over this PC");
        CareIntro.Text = L("看看处理器、物理内存和系统盘空间。电脑持续繁忙时，栗子会先减少动画，等你方便时再提醒。专注计时照常。",
            "Checks CPU, physical memory and system drive space. If pressure persists, Chestnut reduces motion and waits for a quiet moment to tell you. Your timer keeps running.");
        CarePrivacy.Text = L("采样离线，不读应用或输入内容。仅确认提问才发送预览正文。关闭或清空记录也清除相关聊天，已发请求无法撤回。",
            "Sampling stays offline. No app list or keystrokes. Only confirmed questions send the preview. Switching off or clearing history clears the linked chat. Sent requests cannot be recalled.");
        if (Center.Book.Coordinate)
            CarePrivacy.Text+=L(" 关闭照看同时关闭协调，取消等待和今日放行，已启动的工作继续。",
                " Turning off PC care ends coordination, waiting and daily grants. Started work continues.");
        CareReadings.Visibility = ShowIf(garden.Care.Running);
        if (!garden.Care.Running)
        {
            CareHeading.Text = CareBrief.Text = CpuValue.Text = MemoryValue.Text = DiskValue.Text = "";
            TellOnRecovery.IsChecked = false;
            return;
        }
        CareHeading.Text = garden.CareStatus();
        CareAsk.Visibility=ShowIf(Symptom!=PressureReason.None);
        CareAsk.Content=L("问 Codex · 先看现象摘要","Ask Codex · Review symptom");
        CarePanel.Background = (Brush)FindResource(state.Busy && !state.Settling ? "Blush" : "Leaf");
        CareHint.Text = state.Busy ?
            L("已减少动画，平稳后恢复原设置。","Motion is reduced. Your usual settings return when the load settles.") :
            L("短暂的高负载不会触发提醒。","Brief spikes won’t trigger a tip.");
        CpuLabel.Text = L("处理器使用率","CPU usage");
        MemoryLabel.Text = L("物理内存使用率","Memory usage");
        DiskLabel.Text = L("系统盘可用空间","System drive free");
        CpuValue.Text = state.CpuPercent is double cpu ? $"{cpu:F0}%" : "—";
        MemoryValue.Text = state.MemoryPercent is double mem ? $"{mem:F0}%" : "—";
        DiskValue.Text = state.DiskFreeGiB is double free ? $"{free:F1} GiB" : "—";
        CareFrequency.Text = L("约每 15 秒更新。系统盘每 5 分钟检查一次，空间紧张时每分钟一次。横线表示暂时没有读数。",
            "Updates about every 15 seconds. Disk space is checked every 5 minutes, or every minute when low. A dash means no reading yet.");
        TellOnRecovery.Visibility = ShowIf(state.Busy);
        TellOnRecovery.IsChecked = state.NotifyOnRecovery;
        TellOnRecovery.Content = L("这次恢复时提醒我","Tell me when this clears");
        DismissCare.Visibility = ShowIf(state.ShowOnHome);
        DismissCare.Content = L("知道了","Got it");
        CareWhy.Header=L("为什么要等？","Why wait?");
        CareReason.Text=L("处理器忙会让其他程序响应变慢，内存紧张时系统可能频繁换页，写入大文件还需要足够空间。汇总读数无法判断是谁造成了压力。协调会等读数完整、压力回落并稳定后再交出时段。",
            "Busy CPUs can slow other apps. Low memory may cause paging. Large writes need free space. These readings cannot identify a specific app. The queue waits for complete readings and stable recovery.");
        var log=garden.Care.Events.All;
        CareLog.Visibility=ShowIf(log.Count!=0);
        CareRecent.Text=log.Count==0 ? "" : L("最近 24 小时 · 最多显示三条","Last 24 hours · up to three events")+"\n"+
            string.Join("\n",log.Take(3).Select(e => e.At.ToLocalTime().ToString("HH:mm:ss")+" · "+(e.Reason switch
            {
                PressureReason.Memory=>L("内存吃紧","Low memory"),
                PressureReason.Processor=>L("处理器繁忙","Busy CPU"),
                PressureReason.Disk=>L("系统盘空间不足","Low disk space"),
                _=>L("负载恢复","Recovered")
            })));
        ClearCare.Content=L("清空照看记录和相关聊天","Clear care history and chat");
    }
}
