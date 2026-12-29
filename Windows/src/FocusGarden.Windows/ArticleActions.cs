using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows;
using FocusGarden.Core;

namespace FocusGarden.Windows;

internal sealed class ArticleActions(Action<Uri> open,Action<string> copy)
{
    internal static ArticleActions WindowsDefault { get; }=new(uri =>
    {
        // A single validated URL is the document. Never use a command interpreter,
        // command-line arguments, a title or a guessed browser executable.
        using var process=Process.Start(new ProcessStartInfo
        {
            FileName=uri.AbsoluteUri, UseShellExecute=true, Verb="open", ErrorDialog=false
        });
    },text=>Clipboard.SetText(text));

    private static bool Attempt(Action action)
    {
        try { action(); return true; }
        catch (Exception e) when (e is Win32Exception or COMException or InvalidOperationException or
            NotSupportedException or UnauthorizedAccessException or ArgumentException or System.IO.IOException or System.Security.SecurityException)
        { return false; }
    }

    internal bool Open(Story item) => item.Recent(DateTimeOffset.UtcNow) &&
        Originals.Address(item.Link,item.Paper) is {} uri && Attempt(()=>open(uri));
    internal bool CopyAddress(Story item) => item.Recent(DateTimeOffset.UtcNow) &&
        Originals.Address(item.Link,item.Paper) is {} uri && CopyMessage(uri.AbsoluteUri);
    internal bool CopyMessage(string text) => text.Length>0 && Attempt(()=>copy(text));
}
