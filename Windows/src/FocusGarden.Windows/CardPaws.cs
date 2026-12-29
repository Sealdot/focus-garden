using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using FocusGarden.Core;
using Path = System.Windows.Shapes.Path;

namespace FocusGarden.Windows;

public partial class Card
{
    private bool paws,weekly;
    private static readonly Geometry PrintShape=Geometry.Parse(
        "M3,14 C3,12 6,7 9,7 C12,7 15,12 15,14 C15,18 11,16 9,16 C7,16 3,18 3,14 Z "+
        "M0,7 a2,2.7 0 1 0 4,0 a2,2.7 0 1 0 -4,0 M4,3 a2,3 0 1 0 4,0 a2,3 0 1 0 -4,0 "+
        "M10,3 a2,3 0 1 0 4,0 a2,3 0 1 0 -4,0 M14,7 a2,2.7 0 1 0 4,0 a2,2.7 0 1 0 -4,0");

    private void BindPaws()
    {
        PawTab.Click+=(_,_)=>SelectDay(day ?? garden.Today,true);
        OpenPawDay.Click+=(_,_)=>SelectDay(day);
        MonthView.Click+=(_,_)=>{ weekly=false; SelectDay(day,true); };
        WeekView.Click+=(_,_)=>{ weekly=true; SelectDay(day,true); };
        PawToday.Click+=(_,_)=>SelectDay(garden.Today,true);
        PrevPeriod.Click+=(_,_)=>MovePeriod(-1);
        NextPeriod.Click+=(_,_)=>MovePeriod(1);
        EarlierRecord.Click+=(_,_)=>JumpRecord(false);
        LaterRecord.Click+=(_,_)=>JumpRecord(true);
    }

    private void MovePeriod(int direction)
    {
        if (!paws || day is not DateOnly date) return;
        DateOnly next;
        try { next=weekly ? date.AddDays(7*direction) : date.AddMonths(direction); }
        catch (ArgumentOutOfRangeException) { return; }
        SelectDay(next>garden.Today ? garden.Today : next,true);
    }

    private void JumpRecord(bool forward)
    {
        if (paws && day is DateOnly date && garden.Calendar.Adjacent(date,forward) is DateOnly next)
            SelectDay(next,true);
    }

    private string PrintCount(long count) => L($"{count} 枚整印",count==1 ? "1 full print" : $"{count} full prints");

    private string ProgressText(PawDay row)
    {
        string progress=row.Stage switch
        {
            0 => L("还差 "+((300-row.Seconds+59)/60)+" 分钟到浅印",
                $"{(300-row.Seconds+59)/60} min to a faint print"),
            1 => L("浅印","Faint print"),
            _ => PrintCount(row.Prints)
        };
        return row.Stage==0 ? progress : progress+L($" · 再专注 {row.MinutesToNext} 分钟得一枚",
            $" · {row.MinutesToNext} min to the next");
    }

    private void ShowPaws(DateOnly? selected,DateOnly today)
    {
        Choice(PawTab,L("爪印日历","Paw calendar"),paws);
        PawPanel.Visibility=ShowIf(paws);
        var calendar=garden.Calendar;
        var detail=calendar.Day(selected ?? today);
        PrintStatus.Visibility=ShowIf(selected!=null && detail.HasRecords);
        PrintStatus.Text=ProgressText(detail);
        OpenPawDay.Visibility=ShowIf(paws && detail.HasRecords);
        OpenPawDay.Content=L("单独看当天记录  ›","View day records  ›");
        if (!paws || selected is not DateOnly date) return;

        var days=weekly ? calendar.Week(date) : calendar.Month(date);
        var first=days[0].Date;
        var last=days[^1].Date;
        Choice(MonthView,L("月历","Month"),!weekly);
        Choice(WeekView,L("一周","Week"),weekly);
        PawToday.Content=L("回今天","Today");
        Label(PrevPeriod,weekly ? L("上一周","Previous week") : L("上个月","Previous month"));
        Label(NextPeriod,weekly ? L("下一周","Next week") : L("下个月","Next month"));
        PrevPeriod.IsEnabled=first>DateOnly.MinValue;
        NextPeriod.IsEnabled=last<today;
        PawRange.Text=weekly ? $"{first:yyyy.MM.dd} – {last:MM.dd}" :
            L($"{date:yyyy 年 M 月}",date.ToString("MMMM yyyy",CultureInfo.InvariantCulture));
        EarlierRecord.Content=L("‹  上个有记录的日子","‹  Previous saved day");
        LaterRecord.Content=L("下个有记录的日子  ›","Next saved day  ›");
        EarlierRecord.IsEnabled=calendar.Adjacent(date,false)!=null;
        LaterRecord.IsEnabled=calendar.Adjacent(date,true)!=null;
        PawTotals.Text=(weekly ? L("当周","Week") : L("当月","Month"))+"  ·  "+
            Garden.Duration(days.Sum(d=>d.Seconds))+"  ·  "+PrintCount(days.Sum(d=>d.Prints));
        PawLegend.Text=L("小点表示不足 25 分钟 · 5 分钟浅印 · 25 分钟一枚",
            "Dot under 25 min · Faint at 5 · Full every 25 min");
        WeekDays.Children.Clear();
        foreach (string label in L("一 二 三 四 五 六 日","Mon Tue Wed Thu Fri Sat Sun").Split(' '))
            WeekDays.Children.Add(new TextBlock { Text=label,Style=(Style)FindResource("SmallText"),
                TextAlignment=TextAlignment.Center });
        PawGrid.Children.Clear();
        PawGrid.FirstColumn=PawCalendar.Column(first);
        long peak=Math.Max(60,days.Max(d=>d.Seconds));
        foreach (var row in days) PawGrid.Children.Add(PawButton(row,date,today,peak));
    }

    private Button PawButton(PawDay row,DateOnly selected,DateOnly today,long peak)
    {
        var date=row.Date;
        bool chosen=date==selected;
        Brush ink=(Brush)FindResource(chosen ? "Moss" : "Ink");
        Brush mark=row.Stage switch
        {
            1=>new SolidColorBrush(Color.FromRgb(131,158,136)),
            3=>new SolidColorBrush(Color.FromRgb(48,103,107)),
            4=>(Brush)FindResource("Clay"),
            5=>new SolidColorBrush(Color.FromRgb(153,99,12)),
            _=>(Brush)FindResource("Moss")
        };
        var stack=new StackPanel();
        stack.Children.Add(new TextBlock { Text=date.Day.ToString(),TextAlignment=TextAlignment.Center,
            Foreground=ink, FontWeight=chosen || date==today ? FontWeights.Bold : FontWeights.Normal,
            TextDecorations=date==today ? TextDecorations.Underline : null });
        if (weekly)
        {
            var bar=new Grid { Height=52, Margin=new Thickness(0,5,0,4) };
            bar.Children.Add(new Border { Width=12,Background=mark,VerticalAlignment=VerticalAlignment.Bottom,
                CornerRadius=new CornerRadius(5),Height=row.Seconds>0 ? Math.Max(row.Seconds*52d/peak,2) : 0 });
            stack.Children.Add(bar);
        }
        var stamps=new StackPanel { Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center,Height=16 };
        if (row.Stage>0)
            stamps.Children.Add(new Path { Data=PrintShape,Stretch=Stretch.Uniform,Fill=mark,Width=13,Height=13 });
        if (row.HasRecords)
            stamps.Children.Add(new TextBlock { Text=row.Prints==0 ? "•" : row.Prints.ToString(),Foreground=mark,
                FontSize=row.Prints>99 ? 10 : 12,FontWeight=FontWeights.SemiBold,Margin=new Thickness(1,0,0,0) });
        stack.Children.Add(stamps);
        var button=new Button { Content=stack,Padding=new Thickness(0,2,0,2),Margin=new Thickness(1),
            Background=chosen ? (Brush)FindResource("Leaf") : row.HasRecords ? (Brush)FindResource("Field") : Brushes.Transparent,
            IsEnabled=date<=today || row.HasRecords };
        string description=$"{date:yyyy-MM-dd}"+(date==today ? L(" 今天"," Today") : "")+
            (row.HasRecords ? $" · {Garden.Duration(row.Seconds)} · {ProgressText(row)}" : L(" · 没有记录"," · No records"));
        button.ToolTip=description;
        Label(button,description+(chosen ? L("，已选中",", selected") : ""));
        AutomationProperties.SetAutomationId(button,"Paw"+date.ToString("yyyyMMdd",CultureInfo.InvariantCulture));
        button.Click+=(_,_) =>
        {
            bool keyboard=button.IsKeyboardFocused;
            SelectDay(date,true);
            if (keyboard) PawGrid.Children[weekly ? PawCalendar.Column(date) : date.Day-1].Focus();
        };
        return button;
    }
}
