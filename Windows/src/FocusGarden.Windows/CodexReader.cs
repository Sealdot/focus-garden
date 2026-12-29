using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FocusGarden.Core;

namespace FocusGarden.Windows;

/// Only the installed Codex package is a trusted executable. Never search the
/// current project, the trial folder or arbitrary PATH entries for a helper.
internal sealed class CodexReader
{
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern int GetPackagesByPackageFamily(string family,ref uint count,
        [Out] IntPtr[]? names,ref uint length,IntPtr buffer);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern int GetPackagePathByFullName(string package,ref uint length,StringBuilder? path);

    internal static string? InstalledCli()
    {
        const string family = "OpenAI.Codex_2p2nqsd0c76g0";
        uint count = 0, size = 0;
        if (GetPackagesByPackageFamily(family,ref count,null,ref size,IntPtr.Zero) != 122 ||
            count is 0 or > 64 || size > 65536) return null;
        var space = Marshal.AllocHGlobal(checked((int)size*2));
        try
        {
            var names = new IntPtr[count];
            if (GetPackagesByPackageFamily(family,ref count,names,ref size,space) != 0) return null;
            foreach (var item in names)
            {
                if (Marshal.PtrToStringUni(item) is not string full) continue;
                uint n = 0;
                if (GetPackagePathByFullName(full,ref n,null) != 122 || n > 32768) continue;
                var path = new StringBuilder((int)n);
                if (GetPackagePathByFullName(full,ref n,path) != 0) continue;
                string exe = Path.Combine(path.ToString(),"app","resources","codex.exe");
                if (File.Exists(exe)) return exe;
            }
        }
        finally { Marshal.FreeHGlobal(space); }
        return null;
    }

    private readonly record struct Candidate(Guid Session,DateTime Modified,long Length);
    private readonly Dictionary<Guid,Candidate> sampled = new();
    private readonly string? fixtureHome;
    internal CodexReader(string? fixtureHome = null) => this.fixtureHome = fixtureHome;

    // No rollout is opened. Names and write times only determine which UUIDs
    // to query, never whether an activity has completed.
    private static IEnumerable<Candidate> Discover(string home)
    {
        string root = Path.Combine(home,"sessions");
        if (!Directory.Exists(root)) throw new DirectoryNotFoundException();
        for (int day=-1;day<7;day++)
        {
            string path = Path.Combine(root,DateTime.UtcNow.AddDays(-day)
                .ToString("yyyy/MM/dd",CultureInfo.InvariantCulture));
            var folder = new DirectoryInfo(path);
            if (!folder.Exists || folder.Attributes.HasFlag(FileAttributes.ReparsePoint)) continue;
            foreach (var item in folder.EnumerateFiles("rollout-*.jsonl").Take(2048))
            {
                string stem = Path.GetFileNameWithoutExtension(item.Name);
                if (stem.Length >= 44 && Guid.TryParseExact(stem[^36..],"D",out var session) &&
                    !item.Attributes.HasFlag(FileAttributes.ReparsePoint))
                    yield return new(session,item.LastWriteTimeUtc,item.Length);
            }
        }
    }

    internal string Home()
    {
        string home = fixtureHome ?? Environment.GetEnvironmentVariable("CODEX_HOME") ??
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".codex");
        if (!Path.IsPathFullyQualified(home) || home.StartsWith(@"\\",StringComparison.Ordinal) ||
            new DriveInfo(Path.GetPathRoot(home)!).DriveType != DriveType.Fixed)
            throw new InvalidDataException();
        return home;
    }

    internal Task<QuotaWindow[]> ReadQuotaAsync(CancellationToken stop)
    {
        if (fixtureHome != null) throw new InvalidOperationException("Use a synthetic quota response");
        return Query(InstalledCli() ?? throw new FileNotFoundException(),Home(),true,stop,RequestQuota);
    }

    internal static async Task<QuotaWindow[]> RequestQuota(TextWriter input,TextReader output,CancellationToken token)
    {
        await input.WriteLineAsync(QuotaWindow.Request.AsMemory(),token);
        using var response = await Reply(output,2,token);
        return QuotaWindow.Decode(response.RootElement);
    }

    internal async Task<TurnSignal[]> ReadAsync(CancellationToken stop)
    {
        string home = Home();
        string exe = InstalledCli() ?? throw new FileNotFoundException();
        var candidates = Discover(home).OrderByDescending(f => f.Modified).DistinctBy(f => f.Session).Take(8).ToArray();
        var changed = candidates.Where(f => !sampled.TryGetValue(f.Session,out var old) || f != old).ToArray();
        if (changed.Length == 0) return [];
        return await Query(exe,home,false,stop,async (input,output,token) =>
        {
            var events = new List<TurnSignal>();
            int sequence = 1;
            var success = new List<Candidate>();
            foreach (var candidate in changed)
            {
                int id = ++sequence;
                await input.WriteLineAsync(TaskSignals.TurnsRequest(candidate.Session,id).AsMemory(),token);
                using var response = await Reply(output,id,token);
                if (!response.RootElement.TryGetProperty("result",out var result)) continue;
                var turns = TaskSignals.DecodeTurns(candidate.Session,result);
                if (turns.Length == 0) continue;
                events.AddRange(turns.Where((s,i) => s.Finished || i == 0));
                success.Add(candidate);
            }
            if (success.Count == 0) throw new InvalidDataException();
            foreach (var seen in success) sampled[seen.Session] = seen;
            foreach (var id in sampled.Keys.Where(id => !candidates.Any(c => c.Session == id)).ToArray())
                sampled.Remove(id);
            return events.ToArray();
        });
    }

    private async Task<T> Query<T>(string exe,string home,bool quota,CancellationToken stop,
        Func<StreamWriter,StreamReader,CancellationToken,Task<T>> request)
    {
        using var time = CancellationTokenSource.CreateLinkedTokenSource(stop);
        time.CancelAfter(TimeSpan.FromSeconds(15));
        var token = time.Token;
        token.ThrowIfCancellationRequested();
        using var child = Start(exe,home,quota);
        try
        {
            var output = child.StandardOutput;
            var input = child.StandardInput;
            input.AutoFlush = true;
            await input.WriteLineAsync("""{"id":1,"method":"initialize","params":{"clientInfo":{"name":"focus_garden_status","version":"1.11.0"}}}""".AsMemory(),token);
            using (var first = await Reply(output,1,token))
                if (!first.RootElement.TryGetProperty("result",out _)) throw new InvalidDataException();
            await input.WriteLineAsync("""{"method":"initialized","params":{}}""".AsMemory(),token);
            return await request(input,output,token);
        }
        finally
        {
            child.StandardInput.Close();
            using var grace = new CancellationTokenSource(1500);
            try { await child.WaitForExitAsync(grace.Token); }
            catch (OperationCanceledException) { if (!child.HasExited) child.Kill(); }
        }
    }

    private Process Start(string exe,string home,bool quota)
    {
        var start = new ProcessStartInfo(exe)
        {
            UseShellExecute=false, CreateNoWindow=true, WindowStyle=ProcessWindowStyle.Hidden,
            WorkingDirectory=fixtureHome ?? Environment.SystemDirectory,
            RedirectStandardInput=true, RedirectStandardOutput=true, RedirectStandardError=true,
            StandardInputEncoding=new UTF8Encoding(false), StandardOutputEncoding=Encoding.UTF8
        };
        foreach (string arg in new[] { "app-server","--listen","stdio://","-c",
            "analytics.enabled=false","-c",
            "check_for_update_on_startup=false" }) start.ArgumentList.Add(arg);
        if (!quota)
        {
            start.ArgumentList.Add("-c");
            start.ArgumentList.Add("cli_auth_credentials_store=\"ephemeral\"");
        }
        start.Environment.Clear();
        foreach (string name in new[] { "SystemRoot","WINDIR","SystemDrive","TEMP","TMP","USERPROFILE","APPDATA","LOCALAPPDATA" })
            if (Environment.GetEnvironmentVariable(name) is string value) start.Environment[name] = value;
        start.Environment["PATH"] = Environment.SystemDirectory;
        start.Environment["CODEX_HOME"] = home;
        // Task metadata stays offline. Only an opted-in allowance poll may
        // use Codex's own session and network. Never pass tokens or login.
        if (!quota)
            foreach (string name in new[] { "HTTP_PROXY","HTTPS_PROXY","ALL_PROXY" })
                start.Environment[name] = "http://127.0.0.1:1";
        if (fixtureHome != null)
        {
            start.Environment["CODEX_SQLITE_HOME"] = home;
            foreach (string name in new[] { "HOME","USERPROFILE","APPDATA","LOCALAPPDATA" })
                start.Environment[name] = fixtureHome;
        }
        var process = Process.Start(start) ?? throw new Win32Exception();
        _ = process.StandardError.BaseStream.CopyToAsync(Stream.Null);
        return process;
    }

    private static async Task<JsonDocument> Reply(TextReader output,int id,CancellationToken token)
    {
        for (int n=0;n<64;n++)
        {
            string line = await output.ReadLineAsync(token) ?? throw new EndOfStreamException();
            if (line.Length > 256*1024) throw new InvalidDataException();
            var message = JsonDocument.Parse(line);
            var root = message.RootElement;
            if (!root.TryGetProperty("method",out _) && root.TryGetProperty("id",out var responseId) &&
                responseId.ValueKind == JsonValueKind.Number && responseId.TryGetInt32(out var number) && number == id)
                return message;
            message.Dispose();
        }
        throw new InvalidDataException();
    }
}
