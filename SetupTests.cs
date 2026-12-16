using System;
using System.IO;
using System.Windows.Forms;

// Exercise the real planner and file operations in a disposable Win64 tree.
// An optional fixture exercises upgrades from the original V5 ZIP.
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
        Check(plan.Count==9, "nine packaged files");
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
        string preferences=Path.Combine(camera,"CenteredCamera-v6.ini");
        File.WriteAllText(preferences,"preserve");
        string menu=Path.Combine(camera,"menu-v6141.dll");
        string companion=Path.Combine(camera,"centered-v614.dll");
        if (Directory.Exists(Path.Combine(args[0],"v5"))) {
            string legacy=Path.Combine(win,CameraFiles.OldLibrary);
            File.Copy(Path.Combine(args[0],"v5","main.lua"),script,true);
            File.Delete(companion);
            File.Delete(menu);
            File.WriteAllText(legacy,"modified");
            Reject(delegate {CameraFiles.Plan(win,source,false);},"changed V5 DLL");
            File.Copy(Path.Combine(args[0],"v5","centered-v5.dll"),legacy,true);
            Reject(delegate {CameraFiles.Plan(win,source,true);},"V6 removal over V5");
            plan=CameraFiles.Plan(win,source,false);
            Check(plan.Count==3,"upgrade from V5");
            File.WriteAllText(list,"CameraUnlock : 1\r\n");
            Reject(delegate {CameraFiles.CopyMissing(win,source,plan);},"late conflict during upgrade");
            Check(CameraFiles.Hash(script)==CameraFiles.OldDriverHash && CameraFiles.Hash(legacy)==CameraFiles.OldLibraryHash
                  && !File.Exists(menu) && !File.Exists(companion),"V5 rollback");
            File.WriteAllText(list,"OtherMod : 1\r\nCameraUnlock : 0\r\n");
            CameraFiles.CopyMissing(win,source,CameraFiles.Plan(win,source,false));
            Check(!File.Exists(legacy) && File.Exists(companion) && File.Exists(menu)
                  && CameraFiles.Plan(win,source,false).Count==0 && CameraFiles.Hash(list)==hash
                  && File.ReadAllText(preferences)=="preserve","V5 upgrade");
            Console.WriteLine("Passed V5 upgrade, conflict handling and rollback.");
        }
        if (Directory.Exists(Path.Combine(args[0],"v614"))) {
            string previous=Path.Combine(win,CameraFiles.PreviousMenu);
            File.Copy(Path.Combine(args[0],"v614","main.lua"),script,true);
            File.Delete(menu);
            File.WriteAllText(previous,"modified");
            Reject(delegate {CameraFiles.Plan(win,source,false);},"changed V6.14 menu");
            File.Copy(Path.Combine(args[0],"v614","menu-v614.dll"),previous,true);
            Reject(delegate {CameraFiles.Plan(win,source,true);},"V6.14.1 removal over V6.14");
            plan=CameraFiles.Plan(win,source,false);
            Check(plan.Count==2,"upgrade from V6.14");
            File.WriteAllText(list,"CameraUnlock : 1\r\n");
            Reject(delegate {CameraFiles.CopyMissing(win,source,plan);},"late conflict during V6.14 upgrade");
            Check(CameraFiles.Hash(script)==CameraFiles.PreviousDriverHash && CameraFiles.Hash(previous)==CameraFiles.PreviousMenuHash
                  && !File.Exists(menu) && File.Exists(companion),"V6.14 rollback");
            File.WriteAllText(list,"OtherMod : 1\r\nCameraUnlock : 0\r\n");
            CameraFiles.CopyMissing(win,source,CameraFiles.Plan(win,source,false));
            Check(!File.Exists(previous) && File.Exists(companion) && File.Exists(menu)
                  && CameraFiles.Plan(win,source,false).Count==0 && CameraFiles.Hash(list)==hash
                  && File.ReadAllText(preferences)=="preserve","V6.14 upgrade");
            Console.WriteLine("Passed V6.14 upgrade, conflict handling and rollback.");
        }
        string old=Path.Combine(camera,"main-v4.lua.bak");
        File.WriteAllText(old,"old");
        CameraFiles.RemoveCamera(win,CameraFiles.Plan(win,source,true));
        Check(!File.Exists(menu) && !File.Exists(companion) && File.ReadAllText(preferences)=="preserve"
              && !File.Exists(script) && !File.Exists(flag) && File.Exists(old) && File.Exists(dll)
              && CameraFiles.Hash(list)==hash && CameraFiles.Plan(win,source,true).Count==0,"remove only V6.14.1");
        File.WriteAllText(Path.Combine(source,CameraFiles.Root,"enabled.txt"),"damaged");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"damaged archive");
        Console.WriteLine("Passed GUI, folder, version, conflicts, rollback, clean install, repair, removal and damaged payload.");
    }
}
