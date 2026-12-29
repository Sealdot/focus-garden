using System;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FocusGarden.Windows;

namespace FocusGarden.DesktopTests;

internal static partial class Isolated
{
    private static string ScriptedReplies(string scenario)
    {
        var replies=new StringWriter();
        void Reply(int id,object result)=>replies.WriteLine(JsonSerializer.Serialize(new { id,result }));
        void Event(string method,object parameters)=>replies.WriteLine(JsonSerializer.Serialize(new { method,@params=parameters }));
        void Account(int id) => Reply(id,new { requiresOpenaiAuth=true,userId=id==7 && scenario=="switch" ? "other" : "sample",
            account=new { type=scenario=="api" ? "apiKey" : "chatgpt",planType=scenario=="free" ? "free" : "plus" } });
        void Usage(int id) => Reply(id,new { accountId=id==8 && scenario=="organization" ? "other" : "test",
            ordinaryUsageAllowed=scenario=="unknown" ? (bool?)null : scenario!="refused",
            rateLimits=new { limitId="codex",primary=new { usedPercent=10 }, secondary=new { usedPercent=
                scenario=="exhausted" || id==8 && scenario=="last-second" ? 100 : 20 } } });
        void Hooks(int id) => Reply(id,new { data=new[] { new { cwd=folder,errors=Array.Empty<string>(),warnings=Array.Empty<string>(),
            hooks=scenario=="hook"+id ? new[] { "fixture" } : Array.Empty<string>() } } });
        Reply(1,new {});
        Account(2);
        Usage(3);
        Hooks(4);
        Reply(5,new { model="synthetic",modelProvider=scenario=="provider" ? "other" : "openai",approvalPolicy="never",
            isolatedDynamicTools=scenario!="tool",runtimeWorkspaceRoots=scenario=="root" ? new[] { folder } : Array.Empty<string>(),
            instructionSources=scenario=="instruction" ? new[] { "test" } : Array.Empty<string>(),
            cwd=folder,sandbox=new { type=scenario=="write" ? "workspaceWrite" : "readOnly",networkAccess=scenario=="network" },
            thread=new { id="thread",ephemeral=scenario!="persist",modelProvider="openai",cwd=folder,turns=Array.Empty<string>(),
                path=scenario=="path" ? "not-empty" : null,projectId=scenario=="project" ? "fixture" : null,
                environments=scenario=="environment" ? new[] { "dev" } : null } });
        Hooks(6);
        if (scenario=="callback") replies.WriteLine("""{"id":35,"method":"item/tool/call"}""");
        if (scenario=="changed") Event("account/updated",new {});
        Account(7);
        Usage(8);
        Reply(9,new { turn=new { id="turn" } });
        if (scenario=="action") Event("item/started",new { item=new { type="commandExecution" } });
        Event("item/completed",new { threadId="thread",turnId="turn",item=new { type="agentMessage",phase="commentary",text="pending" } });
        Event("item/completed",new { threadId=scenario=="foreign" ? "foreign" : "thread",
            turnId=scenario=="turn" ? "old" : "turn",item=new { type="agentMessage",text="离线替身" } });
        if (scenario!="eof") Event("turn/completed",new { threadId="thread",turn=new { id="turn",status=scenario=="failure" ? "failed" : "completed" } });
        return replies.ToString();
    }

    private static async Task<int> ProbeChat()
    {
        // Only the preflight runs against an installed executable. No question,
        // model turn or quota request is ever made against a real app-server.
        string home=Path.Combine(folder,"empty-home"), work=Path.Combine(folder,"blank");
        Check(!Directory.Exists(home) && !Directory.Exists(work),"fresh isolated chat home and cwd");
        Directory.CreateDirectory(home);
        Directory.CreateDirectory(work);
        string exe=CodexReader.InstalledCli() ?? throw new FileNotFoundException();
        using (var server=CodexChat.Start(exe,home,work,true))
        {
            try
            {
                using var time=new CancellationTokenSource(TimeSpan.FromSeconds(25));
                var rpc=new ChatProtocol(server.StandardInput,server.StandardOutput,work,time.Token);
                await rpc.Initialize();
                string id=await rpc.IsolatedThread();
                Check(id.Length>0,"installed stdio isolated ephemeral read-only thread, no roots, instructions, hooks, project, tools or model turn");
                Check(!File.Exists(Path.Combine(home,"auth.json")) && !File.Exists(Path.Combine(home,"config.toml")) &&
                    !Directory.EnumerateFileSystemEntries(work).Any(),"blank profile and working directory remain clean");
            }
            finally
            {
                server.StandardInput.Close();
                if (!server.WaitForExit(1500)) server.Kill();
            }
        }
        foreach (string variant in new[] { "ok","free","api","unknown","refused","exhausted","last-second","switch","organization","prior",
            "hook4","hook6","instruction","provider","tool","root","write","network","persist","project","path","environment",
            "callback","changed","action","foreign","turn","failure","eof","cancel","overflow" })
        {
            using var requests=new StringWriter();
            var rpc=new ChatProtocol(requests,new StringReader(ScriptedReplies(variant)),folder,new CancellationToken(variant=="cancel"));
            var result=await rpc.Ask(variant=="overflow" ? new string('问',1067) : "已确认的问题",variant=="prior" ? "other" : null);
            string sent=requests.ToString();
            var lines=sent.Split(Environment.NewLine,StringSplitOptions.RemoveEmptyEntries).Select(x=>JsonSerializer.Deserialize<JsonElement>(x)).ToArray();
            var turns=lines.Where(x=>x.GetProperty("method").GetString()=="turn/start").ToArray();
            if (variant=="ok")
            {
                var start=lines.Single(x=>x.GetProperty("method").GetString()=="thread/start").GetProperty("params");
                Check(start.GetProperty("ephemeral").GetBoolean() && start.GetProperty("isolatedDynamicTools").GetBoolean() &&
                    !start.GetProperty("allowProviderModelFallback").GetBoolean() && start.GetProperty("modelProvider").GetString()=="openai" &&
                    new[] { "environments","selectedCapabilityRoots","runtimeWorkspaceRoots","dynamicTools" }.All(k=>start.GetProperty(k).GetArrayLength()==0),
                    "requests deny tool, environment, workspace and provider fallback");
                Check(turns.Single().GetProperty("params").GetProperty("input")[0].GetProperty("text").GetString()=="已确认的问题" &&
                    result is { Error:ChatError.None, Text:"离线替身", Identity:not null },"only reviewed message and matching completed answer");
                Check((await rpc.Ask("again",null)).Error==ChatError.Invalid && sent==requests.ToString(),"one shot, no replay");
            }
            else if (variant is "action" or "foreign" or "turn" or "failure" or "eof")
                Check(turns.Length==1 && result.Error!=ChatError.None && result.Text=="","reject after a single start · "+variant);
            else Check(turns.Length==0 && result.Error!=ChatError.None && result.Text=="","stop before model input · "+variant);
        }
        return 0;
    }
}
