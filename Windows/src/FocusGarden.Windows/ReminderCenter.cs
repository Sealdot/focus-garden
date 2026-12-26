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
    internal event Action<Reminder?>? Changed;
    internal int Revision { get; private set; }
    private static long Now => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();

    internal ReminderCenter(string directory,bool automatic)
    {
        this.automatic = automatic;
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
        Publish(null);
    }

    private void Publish(Reminder? alert)
    {
        Revision++;
        Changed?.Invoke(alert);
    }

    internal bool Change(ReminderBook next,Reminder? alert = null)
    {
        if (Unreadable) return false;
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
            if (sources)
            {
                Book = Book with { Codex=Book.Codex && next.Codex, Script=Book.Script && next.Script };
                Restart();
            }
            else Book = next;
            Publish(null);
            return false;
        }
        if (next.Codex && !Book.Codex) codexSince = Now;
        if (next.Script && !Book.Script) scriptSince = Now;
        Book = next;
        if (sources) Restart();
        Publish(alert);
        return true;
    }

    private void Restart()
    {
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
        if (book != Book) Change(book,highest);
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
            if (token.IsCancellationRequested && polling != null) Poll();
        }
    }

    public void Dispose()
    {
        poll.Stop();
        polling?.Cancel();
        polling?.Dispose();
        polling = null;
    }
}
