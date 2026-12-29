using System.Text.Json;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public class PawTests
{
    private static readonly DateTimeOffset Noon=new(2026,1,1,12,0,0,TimeSpan.Zero);
    private static readonly DateOnly First=new(2026,1,1);

    private sealed class Fixture : IClock, ILibrary
    {
        public DateTimeOffset Start=Noon;
        public double Seconds;
        public bool Block;
        public Library State=Library.Empty;
        public Library Load()=>State;
        public void Write(Library value)
        {
            if (Block) throw new IOException();
            State=value;
        }
        public Sample Read()=>new(Guid.Empty,TimeSpan.FromSeconds(Seconds).Ticks,Start.AddSeconds(Seconds));
    }

    private static Session Row(int seconds,int offset=0)
    {
        var fixture=new Fixture { Start=Noon.AddDays(offset) };
        var f=new Focus(fixture,fixture);
        f.Start(kind:TimerKind.CountUp);
        fixture.Seconds=seconds;
        f.EndEarly();
        return fixture.State.History.Single();
    }

    [Theory]
    [InlineData(0,0,0,25)]
    [InlineData(299,0,0,21)]
    [InlineData(300,1,0,20)]
    [InlineData(1499,1,0,1)]
    [InlineData(1500,2,1,25)]
    [InlineData(2999,2,1,1)]
    [InlineData(3000,3,2,25)]
    [InlineData(4500,4,3,25)]
    [InlineData(6000,5,4,25)]
    [InlineData(7501,5,5,25)]
    public void ThresholdsAndShortDays(int seconds,int stage,int prints,int next)
    {
        var cal=new PawCalendar(new(null,[Row(seconds)]),TimeZoneInfo.Utc);
        var day=cal.Day(First);
        Assert.True(day.HasRecords);
        Assert.Equal((stage,(long)prints,next),(day.Stage,day.Prints,day.MinutesToNext));
        Assert.False(cal.Day(First.AddDays(1)).HasRecords);
    }

    [Fact]
    public void WeekAcrossYearSumsPerDayPrintsNotWeeklyMinutes()
    {
        var original=Row(1198);
        var second=Row(423);
        var cal=new PawCalendar(new(original with { Ended=null,Recorded=null },
            [Row(1400,-3),Row(1400,-1),original,original,second,Row(7000) with { Kind=TimerKind.Break },
             Row(80) with { Ended=null }, Row(9300,3)]),TimeZoneInfo.Utc);
        var week=cal.Week(First);
        Assert.Equal(7,week.Length);
        Assert.Equal(new DateOnly(2025,12,29),week.First().Date);
        Assert.Equal(DayOfWeek.Sunday,week.Last().Date.DayOfWeek);
        Assert.Equal(7,week.Sum(d=>d.Prints));
        Assert.Equal(9,week.Sum(d=>d.Seconds)/1500);
        Assert.Equal(1621,week[3].Seconds);
        Assert.Equal(23,week[3].MinutesToNext);
        Assert.Equal(new[]{ second,original },cal.Rows(First).Select(r=>r.Session));
        Assert.Equal(First.AddDays(-1),cal.Adjacent(First,false));
        Assert.Equal(First.AddDays(3),cal.Adjacent(First,true));
        Assert.Equal(First,cal.Adjacent(First.AddDays(1),false));
        Assert.Equal(First,cal.Adjacent(First.AddDays(-1),true));
        Assert.Null(cal.Adjacent(week.Last().Date,true));
        Assert.Null(cal.Adjacent(week.First().Date,false));
        Assert.Equal(29,cal.Month(new DateOnly(2024,2,2)).Length);
        Assert.Equal(3,PawCalendar.Column(First));
    }

    [Fact]
    public void FractionalMidnightConservesSecondsAcrossYearsOfPauseAndZoneChanges()
    {
        var x=new Fixture { Start=Noon.AddHours(12).AddMilliseconds(-1250) };
        var f=new Focus(x,x);
        f.Start(kind:TimerKind.CountUp);
        x.Seconds=1.5;
        f.TogglePause();
        x.Seconds=365*86400+1.5;
        f.TogglePause();
        x.Seconds+=1.75;
        f.EndEarly();
        var cal=new PawCalendar(x.State,TimeZoneInfo.Utc);
        var end=First.AddDays(366);
        Assert.Equal(end,cal.Adjacent(First,true));
        Assert.Equal(1,cal.Day(First).Seconds);
        Assert.Equal(2,cal.Day(end).Seconds);
        Assert.Same(cal.Rows(First).Single().Session,cal.Rows(end).Single().Session);
        var east=new PawCalendar(x.State,TimeZoneInfo.CreateCustomTimeZone("East",TimeSpan.FromHours(8),"East","East"));
        Assert.False(east.Day(First).HasRecords);
        Assert.Equal(1,east.Day(First.AddDays(1)).Seconds);
        Assert.Equal(3,DailyFocus.Recent(x.State).Single().Seconds);
    }

    [Theory]
    [InlineData(3,8,5,23)]
    [InlineData(11,1,4,25)]
    public void PausedCountUpDuringDaylightChange(int month,int day,int utcHour,int elapsedHours)
    {
        var zone=TimeZoneInfo.FindSystemTimeZoneById("Eastern Standard Time");
        var date=new DateOnly(2026,month,day);
        var x=new Fixture { Start=new DateTimeOffset(2026,month,day,utcHour,0,0,TimeSpan.Zero) };
        var f=new Focus(x,x);
        f.Start(kind:TimerKind.CountUp);
        x.Seconds=3600;
        f.TogglePause();
        x.Seconds+=7200;
        f.TogglePause();
        x.Seconds=elapsedHours*3600+270;
        f.EndEarly();
        var cal=new PawCalendar(x.State,zone);
        Assert.Equal((elapsedHours-2)*3600,cal.Day(date).Seconds);
        Assert.Equal(270,cal.Day(date.AddDays(1)).Seconds);
        Assert.Equal((elapsedHours-2)*3600/1500,cal.Day(date).Prints);
    }

    [Fact]
    public void FailedEndAndRetryDoNotInflatePrints()
    {
        var x=new Fixture();
        var f=new Focus(x,x);
        f.Start();
        x.Seconds=1500;
        x.Block=true;
        f.Tick();
        Assert.False(new PawCalendar(f.Data,TimeZoneInfo.Utc).Day(First).HasRecords);
        x.Block=false;
        f.Retry(); f.Retry();
        Assert.Equal(new PawDay(First,1500,1),new PawCalendar(x.State,TimeZoneInfo.Utc).Day(First));
    }

    [Fact]
    public void PersonalPreferenceSurvivesLegacySettingsAndScopeIsByStableProjectAndTodoOnly()
    {
        var prefs=JsonSerializer.Deserialize<Preferences>("""{"ReducedMotion":true,"English":true,"Scale":1.8}""")!;
        Assert.Equal(25,prefs.PersonalMinutes);
        Assert.Equal(25,(prefs with { FocusMinutes=1441 }).PersonalMinutes);
        Assert.Equal(new Preferences(ReducedMotion:true,English:true,Scale:1.8,FocusMinutes:47),prefs with { FocusMinutes=47 });
        var todo=Guid.NewGuid();
        var topics=Topics.Empty.Add("demo",true).Add("demo",false);
        var project=topics.Items.First().Id;
        var list=topics.Link(todo,project).SetFocusMinutes(todo,project,67);
        Assert.Null(list.FocusProject(Guid.NewGuid()));
        Assert.Equal(67,list.FocusProject(todo)?.FocusMinutes);
        Assert.Same(list,list.SetFocusMinutes(todo,project,0));
        Assert.Same(list,list.SetFocusMinutes(todo,Guid.NewGuid(),30));
        Assert.Same(list,list.SetFocusMinutes(todo,project,1441));
        Assert.Null(list.Link(todo,null).FocusProject(todo));
        Assert.Null(list.Forget(project).FocusProject(todo));
        Assert.Null(list.SetFocusMinutes(todo,project,null).FocusProject(todo)?.FocusMinutes);
        Assert.Null(new Topics([..list.Items,new(Guid.NewGuid(),"another",true,Todos:[todo])]).FocusProject(todo));
        Assert.Null(list.Items.Last().FocusMinutes);
        Assert.False(list.Invites);
    }

    [Fact]
    public void AddTitleRequiresLiveBlankSessionAndExplicitSuccessfulWrite()
    {
        var x=new Fixture();
        var f=new Focus(x,x);
        var todo=Guid.NewGuid();
        f.Start(todoId:todo,kind:TimerKind.CountUp);
        f.WriteNote("note");
        var id=x.State.Active!.Id;
        x.Seconds=90;
        f.TogglePause();
        x.Seconds=180;
        x.Block=true;
        Assert.False(f.AddTitle(id,"typed"));
        Assert.False(f.View().SaveFailed);
        Assert.Equal("",f.Data.Active!.Task);
        x.Block=false;
        Assert.False(f.AddTitle(Guid.NewGuid(),"wrong"));
        Assert.False(f.AddTitle(id,new string('a',161)));
        Assert.False(f.AddTitle(id,"  "));
        Assert.False(f.AddTitle(id,"bad\n"));
        Assert.True(f.AddTitle(id," typed "));
        Assert.False(f.AddTitle(id,"edit"));
        Assert.True(x.State.Active.Paused);
        f.EndEarly();
        var saved=x.State.History.Single();
        Assert.Equal(("typed","note",todo,90),(saved.Task,saved.Note,saved.TodoId,saved.Recorded));
        Assert.False(f.AddTitle(id,"late"));
        f.Start(1);
        Assert.False(f.AddTitle(id,"stale"));
        x.Seconds+=60;
        Assert.False(f.AddTitle(f.Data.Active!.Id,"late"));
        f.Tick();
        f.Start(kind:TimerKind.Break);
        Assert.False(f.AddTitle(f.Data.Active!.Id,"rest"));
        Assert.Same(saved,x.State.History.First());
    }
}
