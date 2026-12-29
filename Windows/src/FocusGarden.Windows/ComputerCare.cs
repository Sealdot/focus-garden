using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

// No process list, performance-counter service, files or network. A missing
// counter stays unknown. Only the volume containing Windows is queried.
internal static class PcReadings
{
    [StructLayout(LayoutKind.Sequential)]
    private struct MemoryStatus
    {
        public uint Size, Load;
        public ulong Physical, Available, Page, FreePage, Virtual, FreeVirtual, Extended;
    }
    [StructLayout(LayoutKind.Sequential)]
    private struct LastInput { public uint Size, Time; }

    [DllImport("kernel32")] private static extern bool GetSystemTimes(out ulong idle, out ulong kernel, out ulong user);
    [DllImport("kernel32")] private static extern ushort GetActiveProcessorGroupCount();
    [DllImport("kernel32")] private static extern ulong GetTickCount64();
    [DllImport("kernel32")] private static extern bool GlobalMemoryStatusEx(ref MemoryStatus memory);
    [DllImport("kernel32", CharSet=CharSet.Unicode)]
    private static extern bool GetDiskFreeSpaceEx(string path, out ulong free, out ulong total, out ulong available);
    [DllImport("user32")] private static extern bool GetLastInputInfo(ref LastInput input);
    [DllImport("kernel32")] private static extern uint GetCurrentThreadId();
    [DllImport("user32")] private static extern nint GetThreadDesktop(uint thread);
    [DllImport("user32",CharSet=CharSet.Unicode)]
    private static extern bool GetUserObjectInformation(nint handle,int index,out int value,int size,out int needed);
    [DllImport("shell32", ExactSpelling=true)] private static extern int SHQueryUserNotificationState(out int state);

    internal static CareReading Read(bool disk, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        // GetSystemTimes would only describe the calling group on large machines.
        CpuTimes? cpu = GetActiveProcessorGroupCount() == 1 &&
            GetSystemTimes(out ulong idle,out ulong kernel,out ulong user) ? new(idle,kernel,user) : null;
        var memory = new MemoryStatus { Size=(uint)Marshal.SizeOf<MemoryStatus>() };
        double? used = GlobalMemoryStatusEx(ref memory) && memory.Physical > 0 && memory.Available <= memory.Physical
            ? 100d * (memory.Physical - memory.Available) / memory.Physical : null;
        double? free = disk && !token.IsCancellationRequested &&
            GetDiskFreeSpaceEx(Environment.SystemDirectory,out ulong bytes,out _,out _) ? bytes / 1073741824d : null;
        return new(cpu,used,free);
    }

    internal static long Now => (long)GetTickCount64();

    internal static bool AcceptsTips => SHQueryUserNotificationState(out int state) == 0 && state == 5;
    // UOI_IO is true only when our desktop is receiving input. Never switch desktops.
    internal static bool InputDesktop => GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),6,out int active,4,out _) && active!=0;
    internal static uint IdleMilliseconds()
    {
        var input = new LastInput { Size=(uint)Marshal.SizeOf<LastInput>() };
        // LASTINPUTINFO uses the low 32 bits of the Windows uptime clock.
        return GetLastInputInfo(ref input) ? unchecked((uint)Now - input.Time) : uint.MaxValue;
    }

    internal static bool CanNotify() => IdleMilliseconds() is >= 4000 and < 0x80000000 && AcceptsTips;
}

// One read at a time. All state changes, including cancellation and publication,
// run on the WPF dispatcher. A late result belongs to its original opt-in.
internal sealed class ComputerCare : IDisposable
{
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(15) };
    private readonly Func<bool,CancellationToken,CareReading>? read;
    private CancellationTokenSource? session;
    internal ComputerPressure State { get; private set; } = new();
    internal CareEvents Events { get; } = new();
    internal bool Running => session != null;
    internal event Action? Changed;

    internal ComputerCare(Func<bool,CancellationToken,CareReading>? read)
    {
        this.read = read;
        timer.Tick += (_,_) => Poll();
    }

    internal void SetRunning(bool run)
    {
        if (run == Running) return;
        if (run)
        {
            session = new CancellationTokenSource();
            // On launch the saved opt-in is restored before Application.Run.
            // Start on the dispatcher so await always returns to the UI thread.
            var token = session.Token;
            if (read != null) timer.Dispatcher.BeginInvoke(() => { if (!token.IsCancellationRequested) Poll(); });
        }
        else
        {
            timer.Stop();
            session!.Cancel();
            session.Dispose();
            session = null;
            State = new();
            Events.Clear();
        }
        Changed?.Invoke();
    }

    private async void Poll()
    {
        timer.Stop();
        if (session == null || read == null) return;
        var token = session.Token;
        long start = PcReadings.Now;
        bool disk = State.NeedsDisk(start);
        CareReading sample;
        try { sample = await Task.Run(() => read(disk,token),token); }
        catch (Exception e) when (e is not OutOfMemoryException) { sample = default; }
        if (token.IsCancellationRequested) return;
        long now = PcReadings.Now;
        Observe(now - start <= 10_000 ? sample : default,now,disk);
        if (!token.IsCancellationRequested) timer.Start();
    }

    internal void Observe(CareReading sample,long now,bool checkedDisk)
    {
        if (!Running) return;
        bool wasBusy=State.Busy;
        State.Observe(sample,now,checkedDisk);
        Events.Observe(now,DateTimeOffset.Now,wasBusy,State.Busy,State.Reason);
        Changed?.Invoke();
    }

    public void Dispose() => SetRunning(false);
}
