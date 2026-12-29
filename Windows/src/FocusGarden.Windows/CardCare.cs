using System;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private void BindCare(Action<CheckBox,Action> watch)
    {
        CareLink.Click += (_,_) => Go(Sheet.Care,CareLink);
        HomeCare.Click += (_,_) => Go(Sheet.Care,HomeCare);
        watch(CareEnabled,() => Center.Change(Center.Book with { ComputerCare=CareEnabled.IsChecked == true }));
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
        if (Page != Sheet.Care) return;

        CareEnabled.IsEnabled = !Center.Unreadable;
        CareEnabled.IsChecked = Center.Book.ComputerCare;
        CareEnabled.Content = L("让栗子照看电脑","Let Chestnut watch over this PC");
        CareIntro.Text = L("看看处理器、物理内存和系统盘空间。电脑持续繁忙时，栗子会先减少动画，等你方便时再提醒。专注计时照常。",
            "Checks CPU, physical memory and system drive space. If pressure persists, Chestnut reduces motion and waits for a quiet moment to tell you. Your timer keeps running.");
        CarePrivacy.Text = L("读数只留在内存里，关闭即清空。提醒前会检查系统通知状态和输入空闲时间，不读输入内容或应用列表。此功能不联网，也不操作其他任务。",
            "Readings stay in memory until you turn this off. Tips use Windows notification status and idle time. No keystrokes or app names are read. PC care stays offline and leaves other tasks alone.");
        CareReadings.Visibility = ShowIf(garden.Care.Running);
        if (!garden.Care.Running)
        {
            CareHeading.Text = CareBrief.Text = CpuValue.Text = MemoryValue.Text = DiskValue.Text = "";
            TellOnRecovery.IsChecked = false;
            return;
        }
        CareHeading.Text = garden.CareStatus();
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
    }
}
