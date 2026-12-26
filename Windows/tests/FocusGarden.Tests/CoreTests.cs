using System.Text.Json;
using FocusGarden.Core;

namespace FocusGarden.Tests;

public class CoreTests
{
    private sealed class Clock : IClock
    {
        public Guid Boot = Guid.NewGuid();
        public double Now;
        public int Day;
        public Sample Read() => new(Boot, TimeSpan.FromSeconds(Now).Ticks,
            DateTimeOffset.UnixEpoch.AddDays(Day).AddSeconds(Now));
    }

    private sealed class Store : ILibrary
    {
        public Library State = Library.Empty;
        public bool Fail;
        public int Attempts;
        public Library Load() => State;
        public void Write(Library data)
        {
            Attempts++;
            if (Fail) throw new IOException("synthetic disk failure");
            State = data;
        }
    }

    private static JsonElement Fixture(string name) =>
        JsonSerializer.Deserialize<JsonElement>(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, name + ".json")));

    public static IEnumerable<object[]> Countdowns() =>
        Fixture("focus").GetProperty("countdowns").EnumerateArray().Select(c => new object[] { c.GetProperty("id").GetString()! });

    [Theory, MemberData(nameof(Countdowns))]
    public void Countdown(string id)
    {
        var c = Fixture("focus").GetProperty("countdowns").EnumerateArray().Single(x => x.GetProperty("id").GetString() == id);
        var time = new Clock();
        var store = new Store();
        var engine = new Focus(time, store);
        Assert.True(engine.Start(c.GetProperty("duration").GetInt32() / 60));
        foreach (var pair in c.GetProperty("pauses").EnumerateArray())
        {
            time.Now = pair[0].GetDouble();
            engine.TogglePause();
            if (pair[1].ValueKind == JsonValueKind.Null) continue;
            time.Now = pair[1].GetDouble();
            engine.TogglePause();
        }
        time.Now = c.GetProperty("at").GetDouble();
        string? action = c.GetProperty("save").GetString();
        store.Fail = action == "failed";
        if (action == "success" && engine.View().Remaining > 0) engine.EndEarly();
        else engine.Tick();
        var v = engine.View();
        var expected = c.GetProperty("expect");
        Assert.Equal(expected.GetProperty("view").GetString(), v.Pose.ToString().ToLowerInvariant());
        Assert.Equal(expected.GetProperty("remaining").Deserialize<int?>(), v.Remaining);
        Assert.Equal(expected.GetProperty("marks").GetInt32(), v.Marks);
        Assert.Equal(expected.GetProperty("recorded").Deserialize<int?>(), store.State.History.SingleOrDefault()?.Recorded);
    }

    public static IEnumerable<object[]> Positions()
    {
        var doc = Fixture("hit-tests");
        foreach (var scale in doc.GetProperty("scales").EnumerateArray())
        foreach (var sample in doc.GetProperty("samples").EnumerateArray())
            yield return [scale.GetDouble(), sample.GetProperty("id").GetString()!];
    }

    [Theory, MemberData(nameof(Positions))]
    public void FrameMask(double s, string id)
    {
        var doc = Fixture("hit-tests");
        var sample = doc.GetProperty("samples").EnumerateArray().Single(x => x.GetProperty("id").GetString() == id);
        var frame = doc.GetProperty("frames").GetProperty(sample.GetProperty("frame").GetString()!);
        var art = new PetArt(new(Pose.Waiting, 0, frame.GetProperty("frame").GetInt32(), frame.GetProperty("depth").GetInt32()));
        var xy = sample.GetProperty("cell");
        double pad = doc.GetProperty("verticalPaddingEachSide").GetDouble();
        var target = art.Hit((xy[0].GetInt32() + .5) * s, (xy[1].GetInt32() + .5) * s + pad, 125*s, 72*s + 2*pad);
        Assert.Equal(sample.GetProperty("opaque").GetBoolean(), target != Target.Clear);
        Assert.Equal(sample.GetProperty("cup").GetBoolean(), target == Target.Cup);
    }

    [Theory, InlineData(1), InlineData(1.25), InlineData(1.5)]
    public void RasterAndHitAgreeAtEveryPixel(double dpi)
    {
        int w = (int)(200 * dpi), h = (int)Math.Round(72 * 1.6 * dpi);
        foreach (var pose in Enum.GetValues<Pose>())
        {
            var art = new PetArt(new(pose, 2, 3));
            var pixels = art.Raster(w,h);
            for (int i = 0; i < pixels.Length; i++)
                Assert.Equal(pixels[i] != 0, art.Hit(i % w + .5, i / w + .5, w, h) != Target.Clear);
        }
    }

    [Fact]
    public void SingleSessionDefaultAndOneMinute()
    {
        var clock = new Clock();
        var store = new Store();
        var focus = new Focus(clock, store);
        Assert.False(focus.Start(0));
        Assert.False(focus.Start(1441));
        Assert.True(focus.Start(1));
        Assert.False(focus.Start());
        clock.Now = 60;
        focus.Tick();
        Assert.Equal(4, focus.View().Marks);
        clock.Now = 66;
        Assert.Equal(Pose.Waiting, focus.View().Pose);
        Assert.True(focus.Start());
        Assert.Equal(1500, focus.View().Remaining);
    }

    [Fact]
    public void PauseTwoReopensCancelAndConfirm()
    {
        var clock = new Clock();
        var store = new Store();
        var f = new Focus(clock, store);
        f.Start(1);
        f.WriteNote("测试草稿");
        clock.Now = 12;
        f.TogglePause();
        var id = f.View().Active!.Id;
        f = new Focus(clock, store);
        clock.Now += 90000;
        f = new Focus(clock, store);
        Assert.Equal(48, f.View().Remaining);
        f.TogglePause();
        clock.Now += 7;
        Assert.Equal(id, f.View().Active!.Id);
        f.EndEarly();
        var entry = Assert.Single(store.State.History);
        Assert.Equal(19, entry.Recorded);
        Assert.Equal("测试草稿", entry.Note);
        Assert.False(entry.Completed);
        Assert.Equal(0, f.View().Marks);
        Assert.Equal(90000 * TimeSpan.TicksPerSecond, entry.Pauses[0].To - entry.Pauses[0].From);
    }

    [Fact]
    public void SleepAndWallJumps()
    {
        var clock = new Clock();
        var store = new Store();
        var f = new Focus(clock, store);
        f.Start(1);
        clock.Day = -50;
        clock.Now = 7;
        Assert.Equal(53, f.View().Remaining);
        clock.Day = 50;
        f = new Focus(clock, store);
        Assert.Equal(53, f.View().Remaining);
        clock.Now = 91000;
        f.Tick();
        f.Tick();
        _ = new Focus(clock, store);
        var result = Assert.Single(store.State.History);
        Assert.Equal(result.Started.AddMinutes(1), result.Ended);
        Assert.Equal(60, result.Recorded);
    }

    [Fact]
    public void UnknownBootPausesAtCheckpoint()
    {
        var clock = new Clock();
        var store = new Store();
        var f = new Focus(clock, store);
        f.Start(1);
        clock.Now = 16;
        f.Tick();
        clock.Boot = Guid.NewGuid();
        clock.Now = 90000;
        f = new Focus(clock, store);
        Assert.True(f.View().Active!.CheckClock);
        clock.Now += 500;
        Assert.Equal(Pose.Paused, f.View().Pose);
        Assert.Equal(44, f.View().Remaining);
        f.TogglePause();
        clock.Now += 44;
        f.Tick();
        Assert.Equal(60, Assert.Single(store.State.History).Recorded);
    }

    [Theory, InlineData(true), InlineData(false)]
    public void FailureRetainsPreviousDraftAndFreezesCutoff(bool early)
    {
        var clock = new Clock();
        var store = new Store();
        var f = new Focus(clock, store);
        f.Start(1);
        clock.Now = 60;
        f.Tick();
        f.Start(1);
        f.WriteNote("fixture");
        store.Fail = true;
        clock.Now += early ? 19.75 : 60;
        if (early) f.EndEarly(); else f.Tick();
        int attempts = store.Attempts;
        clock.Now += 100;
        for (int i = 0; i < 10; i++) f.Tick();
        Assert.Equal(attempts, store.Attempts);
        Assert.Single(store.State.History);
        Assert.Equal("fixture", store.State.Active!.Note);
        Assert.Equal(Pose.Due, f.View().Pose);
        Assert.True(f.View().SaveFailed);
        Assert.True(f.View().Marks <= 3);
        store.Fail = false;
        f.Retry();
        f.Retry();
        Assert.Equal(early ? 0 : 4, f.View().Marks);
        _ = new Focus(clock, store);
        Assert.Equal(2, store.State.History.Length);
        Assert.Equal(early ? 19 : 60, store.State.History.Last().Recorded);
    }

    [Fact]
    public void BrokenPauseCannotCrashStartupOrOverwriteLibrary()
    {
        var dir = Directory.CreateTempSubdirectory("garden-");
        try
        {
            var store = new DiskLibrary(dir.FullName);
            var clock = new Clock();
            var focus = new Focus(clock, store);
            focus.Start(1);
            clock.Now = 9;
            focus.TogglePause();
            var paused = store.Load().Active!;
            string path = Path.Combine(dir.FullName, "focus.json");
            foreach (var pauses in new Pause[][] {
                [null!], [new(-1, 0)], [new(0, 5), new(2, 8)], [new(2, null),new(4, 5)],
                [new(7, 1)], [new(10 * TimeSpan.TicksPerSecond, null)]
            })
            {
                var damaged = paused with { Pauses = pauses };
                store.Write(new(damaged, []));
                var bytes = File.ReadAllBytes(path);
                Assert.Throws<JsonException>(() => new Focus(clock,store));
                Assert.Equal(bytes, File.ReadAllBytes(path));
            }
        }
        finally { dir.Delete(true); }
    }

    [Fact]
    public void DuplicateHistoryCannotInflateTotals()
    {
        var dir = Directory.CreateTempSubdirectory("garden-");
        try
        {
            var store = new DiskLibrary(dir.FullName);
            var clock = new Clock();
            var focus = new Focus(clock,store);
            focus.Start(1);
            clock.Now = 60;
            focus.Tick();
            var done = Assert.Single(store.Load().History);
            store.Write(new(null, [done,done]));
            Assert.Throws<JsonException>(() => new Focus(clock,store));
        }
        finally { dir.Delete(true); }
    }

    [Fact]
    public void DiskRoundTripAndNegativeScreen()
    {
        var dir = Directory.CreateTempSubdirectory("garden-");
        try
        {
            var clock = new Clock();
            var f = new Focus(clock, new DiskLibrary(dir.FullName));
            f.Start(1, "synthetic");
            clock.Now = 12;
            f.TogglePause();
            f.WriteNote("test");
            var p = new Preferences(true, true, 2.3, true, true, Placement.In("B", -1920,-50,1720,950,-1060,425));
            string path = Path.Combine(dir.FullName, "prefs.json");
            AtomicFile.Write(path, p);
            Assert.Equal(p, AtomicFile.Load(path, new Preferences()));
            Assert.Equal((-1060,425), p.Position!.Value.Resolve(-1920,-50,1720,950));
            Assert.Equal((750,350), p.Position.Value.Resolve(0,0,1500,700));
            f = new Focus(clock, new DiskLibrary(dir.FullName));
            Assert.Equal(48, f.View().Remaining);
            Assert.Equal("test", f.View().Active!.Note);
            f.EndEarly();
            var records = new DiskLibrary(dir.FullName).Load();
            Assert.Null(records.Active);
            Assert.Equal(12, Assert.Single(records.History).Recorded);
            Assert.True(File.Exists(Path.Combine(dir.FullName, "focus.json.bak")));
        }
        finally { dir.Delete(true); }
    }
}
