using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Threading;
using FocusGarden.Core;

namespace FocusGarden.Windows;

/// All mutations run on the dispatcher. File discovery and the optional Codex
/// process run on a worker. A cancelled poll can never re-enable its source.
internal sealed class ReminderCenter : IDisposable
{
    private readonly DispatcherTimer poll = new() { Interval = TimeSpan.FromSeconds(12) };
    private readonly DispatcherTimer quotaTimer = new() { Interval = TimeSpan.FromMinutes(5) };
    private readonly Func<CancellationToken,Task<QuotaWindow[]>> readQuota;
    private CancellationTokenSource? quotaStop;
    private readonly string file, markers;
    private readonly bool automatic;
    private CancellationTokenSource? polling;
    private CodexReader reader = new();
    private long codexSince, scriptSince;
    private bool busy;
    internal ReminderBook Book { get; private set; } = ReminderBook.Empty;
    internal bool Unreadable { get; private set; }
    internal bool WriteFailed { get; private set; }
    internal bool CodexUnavailable { get; private set; }
    internal bool ScriptUnavailable { get; private set; }
    internal bool QuotaUnavailable { get; private set; }
    internal bool QuotaChecked { get; private set; }
    internal bool Checking => manualTurns || manualLimit;
    internal bool CanCheck => !Checking && (polling!=null || QuotaUnavailable && quotaStop!=null && quotaTimer.IsEnabled);
    internal DateTime? CheckedAt { get; private set; }
    internal long? LastSourcePoll { get; private set; }
    private bool manualTurns,manualLimit;
    internal event Action<Notice?>? Changed;
    internal int Revision { get; private set; }
    private static long Now => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

    internal ReminderCenter(string directory,bool automatic,Func<CancellationToken,Task<QuotaWindow[]>>? readQuota = null)
    {
        this.automatic = automatic;
        this.readQuota = readQuota ?? new CodexReader().ReadQuotaAsync;
        quotaTimer.Tick += (_,_) => PollQuota();
        file = Path.Combine(directory,"reminders.json");
        markers = Path.Combine(directory,"TaskSignals");
        poll.Tick += (_,_) => Poll();
        Load();
    }

    internal void Load()
    {
        try
        {
            Book = ReminderBook.Load(file);
            Unreadable = WriteFailed = false;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException)
        {
            Unreadable = true;
            Book = ReminderBook.Empty;
        }
        codexSince = scriptSince = Now;
        Restart();
        RestartQuota();
        Publish(null);
    }

    private void Publish(Notice? alert)
    {
        Revision++;
        Changed?.Invoke(alert);
    }

    internal bool Change(ReminderBook next,Notice? alert = null)
    {
        if (Unreadable) return false;
        next = next.AdjustChoices(Book);
        bool gateChanged = next.Coordinate != Book.Coordinate;
        bool tipsChanged = next.Suggestions.Enabled != Book.Suggestions.Enabled;
        bool quotaChanged = next.Quota != Book.Quota;
        bool careChanged = next.ComputerCare != Book.ComputerCare;
        bool sources = next.Codex != Book.Codex || next.Script != Book.Script;
        try
        {
            AtomicFile.Write(file,next);
            WriteFailed = false;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            // Keep an opt-out effective immediately. Never begin reading a
            // newly enabled source or announce results before the write succeeds.
            WriteFailed = true;
            if (quotaChanged || sources || careChanged || gateChanged || tipsChanged)
            {
                if (Book.Coordinate && !next.Coordinate) Book = Book with { Coordinate=false };
                if (!next.Suggestions.Enabled || Book.Suggestions.Enabled) Book = Book with { Tips=next.Tips };
                if (Book.ComputerCare && !next.ComputerCare) Book = Book with { ComputerCare=false };
                if (Book.Quota && !next.Quota) Book = Book.WithQuota(false);
                if (Book.Codex && !next.Codex) Book = Book.Enable(TaskSource.Codex,false);
                if (Book.Script && !next.Script) Book = Book.Enable(TaskSource.Script,false);
                if (sources) Restart();
                if (quotaChanged && !Book.Quota) RestartQuota();
            }
            else Book = next;
            Publish(null);
            return false;
        }
        if (next.Codex && !Book.Codex) codexSince = Now;
        if (next.Script && !Book.Script) scriptSince = Now;
        Book = next;
        if (sources) Restart();
        if (quotaChanged) RestartQuota();
        Publish(alert);
        return true;
    }

    private void Restart()
    {
        manualTurns=false;
        LastSourcePoll=null;
        CheckedAt=null;
        poll.Stop();
        polling?.Cancel();
        polling?.Dispose();
        polling = null;
        CodexUnavailable = ScriptUnavailable = false;
        if (!automatic || (!Book.Codex && !Book.Script)) return;
        polling = new CancellationTokenSource();
        reader = new CodexReader();
        poll.Start();
        Poll();
    }

    internal void Ingest(IEnumerable<TurnSignal> signals)
    {
        var book = Book;
        Reminder? highest = null;
        foreach (var source in signals.GroupBy(s => s.Id.Source))
        {
            var batch = book.Apply(source,source.Key == TaskSource.Codex ? codexSince : scriptSince);
            book = batch.Book;
            if (batch.Alert != null && (highest == null || batch.Alert.Priority < highest.Priority))
                highest = batch.Alert;
        }
        if (book != Book) Change(book,highest == null ? null : new Notice(highest,null));
    }

    private static TurnSignal[] ReadMarkers(string folder)
    {
        Directory.CreateDirectory(folder);
        if (File.GetAttributes(folder).HasFlag(FileAttributes.ReparsePoint)) throw new InvalidDataException();
        var all = new List<TurnSignal>();
        foreach (string path in Directory.EnumerateFiles(folder,"*.fg"))
        {
            if (TaskSignals.Marker(Path.GetFileName(path)) is not { } signal || signal.Changed > Now) continue;
            all.Add(signal);
        }
        return all.ToArray();
    }

    // Never enable an unselected source. Retry a limit only after a failed
    // query. A normal quota refresh retains its five-minute interval.
    internal void CheckConnections()
    {
        if (!CanCheck) return;
        manualTurns=polling!=null;
        manualLimit=QuotaUnavailable && quotaStop!=null && quotaTimer.IsEnabled;
        if (manualTurns) Poll();
        if (manualLimit) PollQuota();
        Publish(null);
    }

    private void FinishCheck(bool limit)
    {
        if (limit ? !manualLimit : !manualTurns) return;
        if (limit) manualLimit=false; else manualTurns=false;
        if (!Checking) CheckedAt=DateTime.Now;
        Publish(null);
    }

    private async void Poll()
    {
        if (busy || polling == null) return;
        var token = polling.Token;
        bool codex = Book.Codex, script = Book.Script;
        var source = reader;
        busy = true;
        try
        {
            var events = new List<TurnSignal>();
            bool badScript = false, badCodex = false;
            if (script)
            {
                try { events.AddRange(await Task.Run(() => ReadMarkers(markers),token)); }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException or OperationCanceledException or InvalidDataException)
                { badScript = true; }
            }
            if (codex && !token.IsCancellationRequested)
            {
                try { events.AddRange(await Task.Run(() => source.ReadAsync(token),token)); }
                // Incompatible or missing upstream metadata is not a completion signal.
                catch (Exception e) when (e is not OutOfMemoryException) { badCodex = true; }
            }
            if (token.IsCancellationRequested) return;
            LastSourcePoll=Now;
            bool health = badCodex != CodexUnavailable || badScript != ScriptUnavailable;
            CodexUnavailable = badCodex;
            ScriptUnavailable = badScript;
            int before = Revision;
            Ingest(events);
            if (health && Revision == before) Publish(null);
        }
        finally
        {
            busy = false;
            if (!token.IsCancellationRequested) FinishCheck(false);
            if (token.IsCancellationRequested && polling != null) Poll();
        }
    }

    internal void Read(Notice note,bool explicitAction = false)
    {
        var next = Book.MarkRead(note,explicitAction);
        if (next != Book) Change(next);
    }

    internal void IngestQuota(QuotaWindow[] windows,long now)
    {
        if (!Book.Quota) return;
        var next = Book.ObserveQuota(windows,now);
        bool refresh = !QuotaChecked || QuotaUnavailable;
        QuotaChecked = true;
        QuotaUnavailable = false;
        if (next != Book)
        {
            var fresh = next.Notices.FirstOrDefault(n => n.Limit != null && !Book.Notices.Any(n.Matches));
            Change(next,fresh);
        }
        else if (refresh) Publish(null);
    }

    private void StopQuota()
    {
        manualLimit=false;
        CheckedAt=null;
        quotaTimer.Stop();
        quotaStop?.Cancel();
        quotaStop?.Dispose();
        quotaStop = null;
    }

    private void RestartQuota()
    {
        StopQuota();
        QuotaChecked = QuotaUnavailable = false;
        if (!automatic || !Book.Quota) return;
        quotaStop = new CancellationTokenSource();
        PollQuota();
    }

    private async void PollQuota()
    {
        quotaTimer.Stop();
        if (quotaStop == null) return;
        var token = quotaStop.Token;
        QuotaWindow[] windows;
        try { windows = await Task.Run(() => readQuota(token),token); }
        catch (Exception e) when (e is not OutOfMemoryException)
        {
            if (token.IsCancellationRequested) return;
            bool refresh = !QuotaUnavailable;
            QuotaChecked = QuotaUnavailable = true;
            if (!token.IsCancellationRequested) quotaTimer.Start();
            if (refresh) Publish(null);
            if (!token.IsCancellationRequested) FinishCheck(true);
            return;
        }
        if (token.IsCancellationRequested) return;
        IngestQuota(windows,DateTimeOffset.UtcNow.ToUnixTimeSeconds());
        if (!token.IsCancellationRequested) quotaTimer.Start();
        if (!token.IsCancellationRequested) FinishCheck(true);
    }

    public void Dispose()
    {
        StopQuota();
        poll.Stop();
        polling?.Cancel();
        polling?.Dispose();
        polling = null;
    }
}
