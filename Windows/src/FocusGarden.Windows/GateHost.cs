using System;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using FocusGarden.Core;
using Microsoft.Win32.SafeHandles;

namespace FocusGarden.Windows;

// One current-user pipe per portable installation. The connection itself
// identifies the request. There is no file inbox or reconnect/replay path.
internal sealed class GateHost : IDisposable
{
    private readonly Dispatcher dispatcher = Dispatcher.CurrentDispatcher;
    private readonly DispatcherTimer timer = new() { Interval=TimeSpan.FromSeconds(2) };
    private readonly Func<long,WorkHold> inspect;
    private CancellationTokenSource? session;
    private int published;
    internal WorkGate Plan { get; } = new();
    internal string PipeName { get; }
    internal bool Unavailable { get; private set; }
    internal event Action? Changed;

    [StructLayout(LayoutKind.Sequential)]
    private struct SecurityAttributes { public int Size; public IntPtr Descriptor; public int Inherit; }

    [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]
    private static extern SafePipeHandle CreateNamedPipe(string name,uint mode,uint flags,int instances,
        int outputSize,int inputSize,int timeout,ref SecurityAttributes security);

    // Enforce locality in the kernel. A local connection need not expose
    // any client computer name. Keep the same per-user restriction as well.
    private NamedPipeServerStream CreateLocal(bool first)
    {
        const uint duplex = 3, overlapped = 0x40000000, firstInstance = 0x80000, rejectRemote = 8;
        using var user = WindowsIdentity.GetCurrent();
        var sid = user.User ?? throw new UnauthorizedAccessException();
        var acl = new PipeSecurity();
        acl.SetOwner(sid);
        acl.SetAccessRuleProtection(true,false);
        acl.AddAccessRule(new PipeAccessRule(sid,PipeAccessRights.FullControl,AccessControlType.Allow));
        var bytes = GCHandle.Alloc(acl.GetSecurityDescriptorBinaryForm(),GCHandleType.Pinned);
        try
        {
            var security = new SecurityAttributes { Size=Marshal.SizeOf<SecurityAttributes>(),Descriptor=bytes.AddrOfPinnedObject() };
            var handle = CreateNamedPipe(@"\\.\pipe\"+PipeName,duplex|overlapped|(first ? firstInstance : 0),
                rejectRemote,32,1024,1024,0,ref security);
            if (handle.IsInvalid)
            {
                int error = Marshal.GetLastWin32Error();
                handle.Dispose();
                throw new IOException("Cannot open local pipe",error);
            }
            try { return new NamedPipeServerStream(PipeDirection.InOut,true,false,handle); }
            catch { handle.Dispose(); throw; }
        }
        finally { bytes.Free(); }
    }

    internal GateHost(string data,Func<long,WorkHold> inspect)
    {
        this.inspect = inspect;
        string directory = Path.GetFullPath(data).TrimEnd('\\').ToUpperInvariant();
        PipeName = "FocusGarden.Work.1."+Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(directory)))[..32];
        timer.Tick += (_,_) => Update();
    }

    internal void Enable(bool on)
    {
        if (on == Plan.Enabled && !Unavailable || on && Unavailable) return;
        session?.Cancel();
        session?.Dispose();
        session = null;
        timer.Stop();
        Plan.Enable(on);
        Unavailable = false;
        if (on)
        {
            session = new();
            var token = session.Token;
            _ = Task.Run(() => Listen(token));
        }
        Update();
    }

    // Includes an immediate recheck at every user decision and client claim.
    internal void Update(Action? edit = null)
    {
        long tick = PcReadings.Now;
        Plan.Advance(tick,DateTime.Now,Plan.Enabled && Plan.Jobs.Count > 0 ? inspect(tick) : WorkHold.Unknown);
        edit?.Invoke();
        timer.IsEnabled = Plan.Enabled && (Plan.Jobs.Count != 0 || Plan.Today.Count != 0 || Plan.ReservedUntil > 0);
        if (published == Plan.Revision) return;
        published = Plan.Revision;
        Changed?.Invoke();
    }

    private async Task Listen(CancellationToken token)
    {
        var slots = new SemaphoreSlim(16);
        bool first = true;
        try
        {
            while (!token.IsCancellationRequested)
            {
                await slots.WaitAsync(token);
                var pipe = CreateLocal(first);
                try { await pipe.WaitForConnectionAsync(token); }
                catch { pipe.Dispose(); throw; }
                first = false;
                _ = Serve(pipe,token,slots);
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or OperationCanceledException)
        {
            if (token.IsCancellationRequested) return;
            await dispatcher.InvokeAsync(() =>
            {
                if (token.IsCancellationRequested) return;
                Unavailable = true;
                session?.Cancel();
                timer.Stop();
                Plan.Enable(false);
                Changed?.Invoke();
            });
        }
    }

    private static async Task<string> Read(NamedPipeServerStream pipe,CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(21));
        byte[] line = new byte[512];
        int n = 0;
        while (n < line.Length)
        {
            int count = await pipe.ReadAsync(line.AsMemory(n),timeout.Token);
            if (count == 0) throw new EndOfStreamException();
            n += count;
            if (line[n-1] == 10) return new UTF8Encoding(false,true).GetString(line,0,n-1).TrimEnd('\r');
        }
        throw new InvalidDataException();
    }

    private async Task Serve(NamedPipeServerStream pipe,CancellationToken token,SemaphoreSlim slots)
    {
        using (pipe)
        {
            WorkRequest? job = null;
            try
            {
                while (!token.IsCancellationRequested)
                {
                    string request = await Read(pipe,token);
                    string reply = "invalid";
                    await dispatcher.InvokeAsync(() =>
                    {
                        if (token.IsCancellationRequested) return;
                        Update(() =>
                        {
                            if (job == null)
                            {
                                job = Plan.Open(request);
                                if (job != null) reply = "queued|"+job.Id.ToString("N");
                            }
                            else reply = Plan.Exchange(job,request);
                        });
                    },DispatcherPriority.Normal,token);
                    using var send = CancellationTokenSource.CreateLinkedTokenSource(token);
                    send.CancelAfter(3000);
                    await pipe.WriteAsync(Encoding.ASCII.GetBytes(reply+"\n"),send.Token);
                    if (reply is "invalid" or "lost" or "expired" or "returned" or "done" or "failed") break;
                }
            }
            catch (Exception e) when (e is IOException or OperationCanceledException or InvalidDataException
                or DecoderFallbackException or ObjectDisposedException) { }
            finally
            {
                slots.Release();
                if (job != null && !token.IsCancellationRequested && !dispatcher.HasShutdownStarted)
                    await dispatcher.InvokeAsync(() => Update(() => Plan.Disconnect(job)));
            }
        }
    }

    public void Dispose() => Enable(false);
}
