using System;
using System.IO;
using System.Windows.Forms;

// Exercise the real planner and file operations in a disposable Win64 tree.
// Optional fixtures exercise the four earlier public installers.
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
        string menu=Path.Combine(camera,"menu-v6164.dll");
        string companion=Path.Combine(camera,"centered-v6157.dll");
        string ini=Path.Combine(win,CameraFiles.Settings);
        string iniDir=Path.GetDirectoryName(ini);
        string iniHash=CameraFiles.Hash(ini);
        File.AppendAllText(ini,"; custom");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"custom loader settings");
        File.Copy(Path.Combine(source,CameraFiles.Settings),ini,true);
        int expectedBackups=0;
        foreach (string version in new [] {"v5","v614","v6141","v6157"}) {
            string fixture=Path.Combine(args[0],version);
            if (!Directory.Exists(fixture)) continue;
            bool v5=version=="v5";
            bool boost=version=="v6157";
            string prior=boost?companion:Path.Combine(win,v5?CameraFiles.OldLibrary:CameraFiles.PriorLibrary);
            string priorMenu=Path.Combine(win,boost?CameraFiles.BoostMenu:version=="v614"?CameraFiles.PreviousMenu:CameraFiles.StyledMenu);
            File.Copy(Path.Combine(fixture,"UE4SS-settings.ini"),ini,true);
            File.Copy(Path.Combine(fixture,"main.lua"),script,true);
            string scriptHash=CameraFiles.Hash(script);
            File.Delete(companion);
            File.Delete(menu);
            if (!v5) {
                File.WriteAllText(priorMenu,"modified");
                Reject(delegate {CameraFiles.Plan(win,source,false);},"changed "+version+" menu");
                File.Copy(Path.Combine(fixture,Path.GetFileName(priorMenu)),priorMenu,true);
            }
            File.WriteAllText(prior,"modified");
            Reject(delegate {CameraFiles.Plan(win,source,false);},"changed "+version+" DLL");
            File.Copy(Path.Combine(fixture,Path.GetFileName(prior)),prior,true);
            Reject(delegate {CameraFiles.Plan(win,source,true);},"removal over "+version);
            plan=CameraFiles.Plan(win,source,false);
            Check(plan.Count==(boost?2:4),"upgrade from "+version);
            string priorHash=CameraFiles.Hash(prior);
            string priorMenuHash=v5?null:CameraFiles.Hash(priorMenu);
            File.WriteAllText(list,"CameraUnlock : 1\r\n");
            Reject(delegate {CameraFiles.CopyMissing(win,source,plan);},"late conflict during "+version+" upgrade");
            Check(CameraFiles.Hash(script)==scriptHash && CameraFiles.Hash(ini)==(boost?iniHash:CameraFiles.OldIni)
                  && CameraFiles.Hash(prior)==priorHash && (v5 || CameraFiles.Hash(priorMenu)==priorMenuHash)
                  && Directory.GetFiles(iniDir,"UE4SS-settings.ini.*.bak").Length==expectedBackups
                  && !File.Exists(menu) && File.Exists(companion)==boost,version+" rollback");
            File.WriteAllText(list,"OtherMod : 1\r\nCameraUnlock : 0\r\n");
            CameraFiles.CopyMissing(win,source,CameraFiles.Plan(win,source,false));
            string[] backups=Directory.GetFiles(iniDir,"UE4SS-settings.ini.*.bak");
            if (!boost) expectedBackups++;
            Check(backups.Length==expectedBackups && CameraFiles.Hash(ini)==iniHash,"settings migration");
            foreach (string backup in backups) Check(CameraFiles.Hash(backup)==CameraFiles.OldIni,"original settings");
            Check((boost ? CameraFiles.Hash(companion)==priorHash : !File.Exists(prior)) && !File.Exists(priorMenu) && File.Exists(companion) && File.Exists(menu)
                  && CameraFiles.Plan(win,source,false).Count==0 && CameraFiles.Hash(list)==hash
                  && File.ReadAllText(preferences)=="preserve",version+" upgrade");
            Console.WriteLine("Passed "+version+" upgrade, shared settings, conflict handling and rollback.");
        }
        string old=Path.Combine(camera,"main-v4.lua.bak");
        File.WriteAllText(old,"old");
        CameraFiles.RemoveCamera(win,CameraFiles.Plan(win,source,true));
        Check(!File.Exists(menu) && !File.Exists(companion) && File.ReadAllText(preferences)=="preserve"
              && !File.Exists(script) && !File.Exists(flag) && File.Exists(old) && File.Exists(dll)
              && CameraFiles.Hash(list)==hash && CameraFiles.Plan(win,source,true).Count==0,"remove only V6.16.4");
        File.WriteAllText(Path.Combine(source,CameraFiles.Root,"enabled.txt"),"damaged");
        Reject(delegate {CameraFiles.Plan(win,source,false);},"damaged archive");
        Console.WriteLine("Passed GUI, folder, version, conflicts, rollback, clean install, repair, removal and damaged payload.");
    }
}
