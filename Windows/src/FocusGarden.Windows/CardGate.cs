using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;

namespace FocusGarden.Windows;

public partial class Card
{
    private GateHost Host => garden.Gate;
    private WorkGate Plan => Host.Plan;
    private WorkRequest? reviewing;
    private bool daily, gateEnglish;
    private DateTime reviewDay;
    private int gateRevision = -1;
    private FeatureTips? tipsShown;
    private bool tipsEnglish;

    private void BindGate(Action<CheckBox,Action> watch)
    {
        GateLink.Click += (_,_) => Go(Sheet.Gate,GateLink);
        HomeGate.Click += (_,_) => Go(Sheet.Gate,HomeGate);
        GoCare.Click += (_,_) =>
        {
            if (trail.TryPeek(out var previous) && previous.Page == Sheet.Care) GoBack();
            else Go(Sheet.Care,GoCare);
        };
        watch(GateEnabled,() => Center.Change(Center.Book with { Coordinate=GateEnabled.IsChecked == true }));
        Reserve.Click += (_,_) => Host.Update(() => Plan.Reserve(Plan.ReservedUntil == 0));
        Decline.Click += (_,_) => GoBack();
        Approve.Click += (_,_) =>
        {
            if (Page != Sheet.Grant || reviewing is not { } job) return;
            Host.Update(() =>
            {
                if (!daily || reviewDay == DateTime.Today) Plan.Approve(job,daily);
            });
            reviewing = null;
            GoBack();
        };
        TipsLink.Click += (_,_) => Go(Sheet.Tips,TipsLink);
        watch(TipsEnabled,() => Center.Change(Center.Book with
        {
            Tips=Center.Book.Suggestions with { Enabled=TipsEnabled.IsChecked == true }
        }));
    }

    private Button GateButton(string title,string id,Action<Button> click,bool main=false)
    {
        var button = new Button { Content=title, Style=(Style)FindResource(main ? "Sub" : "Small"),
            Margin=new Thickness(1,4,1,0),Padding=new Thickness(5,4,5,4) };
        AutomationProperties.SetAutomationId(button,id);
        button.Click += (_,_) => click(button);
        return button;
    }

    private Border Box(StackPanel body,bool important=false) => new()
    {
        Child=body,Padding=new Thickness(11),CornerRadius=new CornerRadius(12),Margin=new Thickness(0,4,0,4),
        Background=(Brush)FindResource(important ? "Blush" : "Field")
    };

    private void ShowTips()
    {
        TipsLink.Content = L("功能建议  ›","Feature tips  ›");
        TipsPage.Visibility = ShowIf(Page==Sheet.Tips);
        if (Page!=Sheet.Tips) return;
        var tips = Center.Book.Suggestions;
        TipsEnabled.IsEnabled = !Center.Unreadable;
        TipsEnabled.IsChecked = tips.Enabled;
        TipsEnabled.Content = L("桌宠偶尔介绍功能","Occasional tips from Chestnut");
        TipsIntro.Text = L("只根据已有状态推荐。所有建议合计每 3 天最多一次。稍后等 7 天，忽略等 21 天。去看看只打开设置。手动关闭过的功能会保持安静。",
            "Based on existing activity only. At most one tip every 3 days. Later waits 7 days, ignoring waits 21. Opening a tip grants nothing. Features you turn off stay quiet.");
        if (tipsShown == tips && tipsEnglish == garden.Prefs.English) return;
        tipsShown = tips;
        tipsEnglish = garden.Prefs.English;
        TipList.Children.Clear();
        foreach (var feature in Enum.GetValues<Feature>())
        {
            string title = feature switch
            {
                Feature.Care => L("照看电脑","PC care"),
                Feature.Alerts => L("任务提醒","Task alerts"),
                _ => L("安排重任务","Work queue")
            };
            var line = new DockPanel { Margin=new Thickness(0,3,0,3) };
            bool hidden = tips.Hidden(feature);
            var button = GateButton(hidden ? L("恢复建议","Restore") : L("不再提","Don’t suggest"),
                "ToggleTip"+feature,_ =>
                {
                    var current = Center.Book;
                    Center.Change(current with { Tips=hidden ? current.Suggestions.Restore(feature)
                        : current.Suggestions.Hide(feature) });
                });
            Label(button,title+" · "+button.Content);
            DockPanel.SetDock(button,Dock.Right);
            line.Children.Add(button);
            var name = Detail(title,true);
            name.VerticalAlignment = VerticalAlignment.Center;
            line.Children.Add(name);
            TipList.Children.Add(line);
        }
    }

    private string Operation(WorkScope scope)
    {
        string action = scope.Operation switch
        {
            "test" => L("运行测试","Run tests"),
            "publish" => L("生成发布文件","Publish build"),
            "pack" => L("打包","Pack"),
            "analyze" => L("代码分析","Analyze"),
            _ => L("编译","Build")
        };
        return $"{action} · {scope.Platform} · {scope.Configuration}";
    }

    private string Cost(WorkScope scope) => scope.Operation switch
    {
        "test" => L("测试可能同时启动多个测试进程，占用处理器和内存。","Test workers may share CPU and memory."),
        "publish" or "pack" => L("生成文件和压缩可能占用处理器和磁盘空间。","Writing and compressing files can use CPU and disk space."),
        "analyze" => L("扫描源码可能占用内存和处理器。","Scanning code may use memory and CPU."),
        _ when scope.Configuration=="Release" => L("发布版代码优化通常需要更多处理器和内存。","Release optimizations can demand more CPU and memory."),
        _ => L("编译可能同时占用处理器和内存。","Compiling can use both CPU and memory.")
    };

    private string Why(WorkHold hold) => hold switch
    {
        WorkHold.Approval => L("等待放行 · 请核对请求","Awaiting approval · review the request"),
        WorkHold.Reserved => L("电脑已为你预留","Time reserved for you"),
        WorkHold.Memory => L("内存吃紧，等待恢复","Waiting for memory to recover"),
        WorkHold.Cpu => L("处理器繁忙，等待回落","Waiting for CPU load to ease"),
        WorkHold.Disk => L("系统盘空间不足","Low system drive space"),
        WorkHold.System => L("系统暂时不便打扰","Windows is in a quiet state"),
        WorkHold.Settling => L("正在确认负载恢复稳定","Waiting for stable recovery"),
        WorkHold.Other => L("另一项工作已取得时段","Another job holds the slot"),
        WorkHold.Earlier => L("前面还有已放行的任务","Another approved job is ahead"),
        WorkHold.Verify => L("先回原工具核实失联任务","Check the disconnected job first"),
        WorkHold.Unknown => L("读数不全或过期，继续等","Waiting for fresh readings"),
        _ => L("等待原工具复核启动条件","Waiting for the tool’s final check")
    };

    private static bool WaitingForRecovery(WorkHold hold) =>
        hold is WorkHold.Memory or WorkHold.Cpu or WorkHold.Disk or WorkHold.Settling;

    private string Phase(WorkRequest job) => job.Phase switch
    {
        WorkPhase.Issued => L("时段已交出，等待启动回执","Slot handed off · waiting for start receipt"),
        WorkPhase.Running => L("已启动，等待原工具完成","Started · awaiting completion"),
        WorkPhase.Done => L("原工具已回报完成","Tool reported completion"),
        WorkPhase.Failed => L("原工具报告失败，请回原工具查看","Tool reported failure. Check there."),
        WorkPhase.Expired => L("等待超时，未发出启动许可","Timed out before handoff"),
        WorkPhase.Returned => L("已取消等待，未启动","Returned without starting"),
        WorkPhase.Lost => L("已失联，请回原工具核实，勿重复提交","Contact lost. Check the tool before resubmitting."),
        WorkPhase.Checked => L("已人工核实，不会重新提交","Checked manually · no retry"),
        _ when WaitingForRecovery(Plan.Hold(job)) => L("已放行 · 等待电脑恢复，尚未启动","Approved · waiting for PC recovery · not started"),
        _ when job.Once => L("本次已放行，尚未启动","Approved once · not started"),
        _ when Plan.Allowed(job) => L("今天同类已放行，尚未启动","Approved today · not started"),
        _ => L("待确认，尚未启动","Needs approval · not started")
    };

    private void Review(WorkRequest job,bool day,Button source)
    {
        if (!job.Waiting || Plan.Allowed(job)) return;
        reviewing = job;
        daily = day;
        reviewDay = DateTime.Today;
        Go(Sheet.Grant,source);
    }

    private void ShowReview(WorkRequest job)
    {
        var scope = job.Scope;
        GrantHeading.Text = daily ? L("放行今天的同类请求？","Allow matching jobs today?") :
            L("只安排这一次？","Allow this request only?");
        GrantScope.Text = $"{scope.Project} · {scope.Tool}\n{Operation(scope)}\n"+
            L("目录摘要","Directory ID")+"\n"+scope.DirectoryId+"\n"+
            L("本次编号 ","Request ")+job.Id.ToString("N")[..8];
        bool valid = Plan.Enabled && job.Waiting && !Plan.Allowed(job) && (!daily || reviewDay==DateTime.Today);
        GrantHelp.Text = !valid ? L("请求已变化，请返回查看。","Request changed. Go back to review.") :
            (daily ? L("限当前 Windows 用户、此目录、同名项目、同一工具、操作、平台和配置。到本地午夜、关闭协调或退出时失效，可随时撤回。",
                "Only this Windows user, directory, project, tool, operation, platform and configuration. Expires at local midnight, on disable or on exit. Revocable.") :
                L("只对这个编号生效，下一次仍须确认。","Only this request ID. Future jobs still need approval."))+
            L(" 工具标签由发起方填写，请先核实。时景只协调时段，不授权执行。"," Verify the caller’s labels. This only schedules a slot. The tool controls execution.");
        Approve.IsEnabled = valid;
        Approve.Content = daily ? L("放行今天同类","Allow matches today") : L("确认只排这次","Allow once");
        Decline.Content = L("返回，不授权","Back without allowing");
    }

    private void ShowGate()
    {
        ShowTips();
        GateLink.Content = L("安排重任务","Work queue")+(Plan.Enabled ? L(" · 已开启"," · On") : "")+"  ›";
        bool check=Plan.Jobs.Any(x=>x.Uncertain);
        bool recovery=Plan.Jobs.Any(x=>x.Waiting && WaitingForRecovery(Plan.Hold(x)));
        HomeGate.Visibility = ShowIf(Page==Sheet.Home && (Plan.NeedsDecision || check || recovery));
        HomeGate.Content = check ? L("重任务失联，去核实  ›","Check a disconnected job  ›") :
            Plan.NeedsDecision ? L("重任务等待放行  ›","Job awaiting approval  ›") :
            L("已放行 · 等待电脑恢复  ›","Approved · waiting for recovery  ›");
        GatePage.Visibility = ShowIf(Page==Sheet.Gate);
        GrantPage.Visibility = ShowIf(Page==Sheet.Grant);
        if (Page==Sheet.Grant && reviewing != null) ShowReview(reviewing);
        if (Page!=Sheet.Gate) return;

        GateEnabled.Content = L("协调本机重任务","Coordinate local jobs");
        GateEnabled.IsChecked = Center.Book.Coordinate;
        GateEnabled.IsEnabled = Center.Book.ComputerCare && !Center.Unreadable;
        GoCare.Visibility = ShowIf(!Center.Book.ComputerCare);
        GoCare.Content = L("先去开启照看电脑","Set up PC care first");
        GateIntro.Text = L("同一普通用户启动时景和接入工具，请勿以管理员身份运行。原工具负责启动和回报。关闭协调会取消等待和今日放行，已启动的工作继续。接入方法见包内 WORK-GATE.md。",
            "Run both apps as the same standard user, without elevation. Only the original tool can start a job and report back. Turning off cancels waiting and daily grants. Started work continues. See WORK-GATE.md.");
        GateHealth.Visibility = ShowIf(Host.Unavailable);
        GateHealth.Text = L("本机入口不可用，请关闭后重开协调。","Local connection unavailable. Turn coordination off, then on.");
        bool unresolved = Plan.Jobs.Any(j => j.Uncertain);
        GateControls.Visibility = ShowIf(Plan.Enabled || unresolved);
        Reserve.Visibility = ShowIf(Plan.Enabled);
        GateSummary.Visibility = ShowIf(Plan.Enabled);
        if (!Plan.Enabled && !unresolved) return;
        Reserve.Content = Plan.ReservedUntil == 0 ? L("留给我 10 分钟","Reserve 10 minutes for me") :
            L("取消预留 · 至 ","End reservation · until ")+Until(Plan.ReservedUntil);
        GateSummary.Text = (Plan.Jobs.Count==0 ? L("尚无接入的请求","No requests yet") : garden.CareStatus()) +
            (Plan.Pressure is WorkHold.Clear or WorkHold.Unknown || Plan.Jobs.Count==0 ? "" : " · "+Why(Plan.Pressure));
        if (Plan.Revision==gateRevision && gateEnglish==garden.Prefs.English) return;
        gateRevision = Plan.Revision;
        gateEnglish = garden.Prefs.English;
        GateJobs.Children.Clear();
        GateGrants.Children.Clear();
        foreach (var job in Plan.Jobs.Where(j => Plan.Enabled || j.Uncertain)
            .OrderBy(j => j.Uncertain ? 0 : j.Waiting ? 1 : j.Phase is WorkPhase.Issued or WorkPhase.Running ? 2 : 3))
        {
            var scope = job.Scope;
            string id = job.Id.ToString("N");
            var panel = new StackPanel();
            panel.Children.Add(Detail($"{scope.Project} · {scope.Tool} · {id[..8]}",true));
            panel.Children.Add(Detail(Operation(scope)));
            if (job.Waiting) panel.Children.Add(Detail(Cost(scope)));
            var stage = Detail(Phase(job),true);
            AutomationProperties.SetAutomationId(stage,"Phase"+id);
            panel.Children.Add(stage);
            if (job.Waiting)
            {
                panel.Children.Add(Detail(Why(Plan.Hold(job))+L(" · 等到 "," · until ")+Until(job.Deadline)));
                if (!Plan.Allowed(job))
                {
                    var buttons = new System.Windows.Controls.Primitives.UniformGrid { Columns=2 };
                    buttons.Children.Add(GateButton(L("只排这次","Just once"),"Once"+id,b => Review(job,false,b),true));
                    buttons.Children.Add(GateButton(L("今天同类…","Today’s matches…"),"Day"+id,b => Review(job,true,b),true));
                    panel.Children.Add(buttons);
                }
                panel.Children.Add(GateButton(L("取消排队","Cancel waiting"),"Cancel"+id,_ => Host.Update(() => Plan.Cancel(job))));
            }
            if (job.Uncertain) panel.Children.Add(GateButton(L("已在原工具确认空闲","Verified idle in the tool"),"Checked"+id,
                _ => Host.Update(() => Plan.Checked(job))));
            GateJobs.Children.Add(Box(panel,job.Uncertain || job.Waiting && !Plan.Allowed(job)));
        }
        if (Plan.Today.Count > 0) GateGrants.Children.Add(Detail(L("今日授权 · 本地午夜到期","Today’s approvals · until midnight"),true));
        foreach (var scope in Plan.Today)
        {
            var body = new StackPanel();
            body.Children.Add(Detail($"{scope.Project} · {scope.Tool}\n{Operation(scope)}\n{scope.DirectoryId[..16]}…"));
            body.Children.Add(GateButton(L("撤回今天同类","Revoke today’s approval"),"Revoke"+GateGrants.Children.Count,
                _ => Host.Update(() => Plan.Revoke(scope))));
            GateGrants.Children.Add(Box(body));
        }
    }

    private static string Until(long tick) =>
        DateTime.Now.AddMilliseconds(Math.Max(0,tick-PcReadings.Now)).ToString("HH:mm:ss");
}
