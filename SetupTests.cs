using System;
using System.IO;
using System.Windows.Forms;

// Exercise the real planner and file operations in a disposable Win64 tree.
// The only real game operations used by this test are path and hash checks.
internal static class SetupTests
{
    static void Check(bool ok,string name)
    {
        if (!ok) throw new Exception(name);
    }
    static void Reject(Action fn, string name)
    {
        try {fn();} catch (IOException) {return;}
        throw new Exception("Expected refusal: "+name);
    }
    [STAThread] static void Main(string[] args)
    {
        using (var form=new Setup())
        {
            form.CreateControl();
            Check(form.Controls.Count>=10, "GUI controls");
        }
        string source=Path.Combine(args[0],"Files");
        if (args.Length>1) {
            string real=CameraFiles.Resolve(args[1]);
            CameraFiles.VerifyGame(real);

            Check(CameraFiles.Plan(real,source,false).Count==0,"Live V5 consistency");
        }
        string root=Path.GetFullPath(Path.Combine(args[0],"mock"));
        string win=CameraFiles.Safe(root,@"SilverPalace\Binaries\Win64");
        if (Directory.Exists(root)) throw new IOException("Fixture exists");
        Directory.CreateDirectory(win);
        File.WriteAllText(Path.Combine(win,CameraFiles.Game),"changed game");
        Check(CameraFiles.Resolve(root)==win && CameraFiles.Resolve(win)==win,"folder detection");
        Reject(delegate {CameraFiles.VerifyGame(win);},"game mismatch");
        Reject(delegate {CameraFiles.Resolve(Path.Combine(root,"wrong"));},"wrong folder");
        string dll=Path.Combine(win,"dwmapi.dll");
        string list=Path.Combine(win,CameraFiles.List);
        string camera=Path.Combine(win,CameraFiles.Root);
        string script=Path.Combine(camera,@"Scripts\main.lua");
        string flag=Path.Combine(camera,"enabled.txt");
        var plan=CameraFiles.Plan(win,source,false);
        Check(plan.Count==8, "eight packaged files");
        File.WriteAllText(dll,"different loader");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"foreign loader");
        Reject(delegate {CameraFiles.CopyMissing(win,source,plan);},"late destination conflict");
        Check(!File.Exists(script) && !File.Exists(list) && File.ReadAllText(dll)=="different loader","rollback");
        File.Delete(dll);
        CameraFiles.CopyMissing(win,source,CameraFiles.Plan(win,source,false));
        Check(CameraFiles.Plan(win,source,false).Count==0,"idempotence");
        File.WriteAllText(list,"OtherMod : 1\r\nCameraUnlock : 1\r\n");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"old CameraUnlock");
        File.WriteAllText(list,"OtherMod : 1\r\nCameraUnlock : 0\r\n");
        string hash=CameraFiles.Hash(list);
        File.Delete(flag);
        File.Delete(script);
        plan=CameraFiles.Plan(win,source,false);
        Check(plan.Count==2,"repair");
        CameraFiles.CopyMissing(win,source,plan);
        Check(CameraFiles.Hash(list)==hash && File.Exists(script),"preserve existing mods");
        File.WriteAllText(script,"private changes");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"changed Lua");
        Reject(delegate {CameraFiles.Plan(win,source,true);},"changed Lua removal");
        File.Delete(script);
        CameraFiles.CopyMissing(win,source,CameraFiles.Plan(win,source,false));
        string old=Path.Combine(camera,"main-v4.lua.bak");
        File.WriteAllText(old,"old");
        CameraFiles.RemoveCamera(win,CameraFiles.Plan(win,source,true));
        Check(!File.Exists(script) && !File.Exists(flag) && File.Exists(old) && File.Exists(dll)
              && CameraFiles.Hash(list)==hash && CameraFiles.Plan(win,source,true).Count==0,"remove only V5");
        File.WriteAllText(Path.Combine(source,CameraFiles.Root,"enabled.txt"),"damaged");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"damaged archive");
        Console.WriteLine("Passed GUI, folder, version, conflicts, rollback, clean install, repair, removal and damaged payload.");
    }
}
