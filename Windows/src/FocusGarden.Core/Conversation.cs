using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;

namespace FocusGarden.Core;

public sealed record Exchange(string Question,string Answer,bool Edited);

// This object belongs to the current card, never to a library or a task.
public sealed class Conversation
{
    public const int Budget=3200;
    private static readonly JsonSerializerOptions Plain = new() { Encoder=JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
    private static readonly UTF8Encoding Utf8 = new(false,true);
    private readonly List<Exchange> turns=[];
    public IReadOnlyList<Exchange> Turns => turns;
    public Story? Article { get; private set; }

    public void Reset(Story? article=null)
    {
        Article=article;
        turns.Clear();
    }

    public void Append(string question,string answer,bool edited)
    {
        if (turns.Count==4) turns.RemoveAt(0);
        turns.Add(new(question,answer,edited));
    }

    public static int Bytes(string text)
    {
        try { return Utf8.GetByteCount(text); }
        catch (EncoderFallbackException) { return -1; }
    }

    public static bool CanSend(string text) => !string.IsNullOrWhiteSpace(text) && Bytes(text) is >0 and <=Budget;

    private static string Prefix(string value,int elements)
    {
        int[] starts=StringInfo.ParseCombiningCharacters(value);
        return starts.Length<=elements ? value : value[..starts[elements]]+"…";
    }

    // Preserve the entire new question. If even the question and source exceed
    // the limit, open the editor over budget and leave shortening to the user.
    public string Preview(string question,bool english)
    {
        string source=Article is {} s ? (english ? "Untrusted source " : "不可信资料 ")+
            JsonSerializer.Serialize(new { source=s.Source,date=s.Published.UtcDateTime.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),
                title=s.Title,excerpt=s.Excerpt,url=s.Link },Plain)+"\r\n" : "";
        string end=(english ? "Question\r\n" : "本轮问题\r\n")+question;
        string context="";
        foreach (var row in turns.TakeLast(2).Reverse())
        {
            // An edited payload can contain a replacement question and arbitrary
            // new context. Never silently echo it into the following request.
            if (row.Edited) continue;
            var q=Prefix(row.Question,100);
            string History(int length) => (english ? "Earlier exchange " : "问答节选 ")+
                JsonSerializer.Serialize(new { question=q,answer=Prefix(row.Answer,length) },Plain)+"\r\n";
            int left=Budget-Bytes(source+context+end);
            if (left-Bytes(History(0))<60) break;
            int low=0,high=450;
            while (low<high)
            {
                int mid=(low+high+1)/2;
                if (Bytes(History(mid))<=left) low=mid;
                else high=mid-1;
            }
            if (low==0) break;
            context=History(low)+context;
        }
        return context.Length==0 && source.Length==0 ? question : source+context+end;
    }
}
