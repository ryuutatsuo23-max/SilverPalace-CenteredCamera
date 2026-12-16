// CenteredCamera V6.16.4 for Windows x64. Built with Roslyn for .NET Framework.
// Offline file installation only. No process access beyond checking game names.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("CenteredCamera V6.16.4 Setup")]
[assembly: System.Reflection.AssemblyVersion("6.16.4.0")]

internal static class CameraFiles
{
    internal const string Game = "SilverPalaceClient-Win64-Shipping.exe";
    internal const string GameHash = "A100D60C3FD46452060778BCB6931C290382A3A83080717EE4E717EEBCDA0B45";
    internal const string Root = @"ue4ss\Mods\CenteredCamera\";
    internal const string List = @"ue4ss\Mods\mods.txt";
    internal const string Settings = @"ue4ss\UE4SS-settings.ini";
    internal const string OldIni = "CB786B1391B55017A3D616B180FE2CB1641CE66471BFF6D49876B3DDA6429315";
    const string FullIni = "F79FD56D9AD380F20B76E99404DA94DB0A9F61964ED79A415FA0D6E084FEFDEB";
    const string OldFullIni = "4D994F37A06F3BF137DE0FBC4BB4974E3FC780FF1D94521879D455DE1D9B29B8";
    internal const string Driver = Root+@"Scripts\main.lua";
    internal const string BoostMenu = Root+"menu-v6151.dll";
    internal const string BoostMenuHash = "F6B22C1EB92A7C8E0AA6EFAD740C89567AB9E8A7703B56ECC38B05EFB1E2C81B";
    internal const string BoostDriverHash = "851CEBDD8F914E42D07D7550E22D023304E74925A781D9E2072262651C5ED567";
    internal const string PriorLibrary = Root+"centered-v614.dll";
    internal const string PriorLibraryHash = "9566DB64143649FE49A9CD7ECAE51284483A394E5A669ED464F3F5E1A6EED834";
    internal const string StyledMenu = Root+"menu-v6141.dll";
    internal const string StyledMenuHash = "9CB0F4DA37AE3D906D80397DBA7BBFB87FB300E5150E1A21F4BBEEDA203E6748";
    internal const string StyledDriverHash = "57EC354D7DA7397FE050898EC3141F7E4B98E5623C7A90F563346E4D5391F43F";
    internal const string PreviousMenu = Root+"menu-v614.dll";
    internal const string PreviousMenuHash = "0890C38E73375D8D1089860FA6060B72D2C3E2A05F9465EC9C1C475890457CA3";
    internal const string PreviousDriverHash = "02B1A1B37612BE4A92C7996C9C243AFCB75C7DB4DDFFB6A66AD92BBCA1344DE4";
    internal const string OldDriverHash = "D6B7C263FFE79F440A5112F95A97EE4FC53172AD7CFEF2BAB8F18FA7A432E927";
    internal const string OldLibrary = Root+"centered-v5.dll";
    internal const string OldLibraryHash = "4F0DD5BA595E54DD69EC465F1AD33E78C896AF76D93D230EB11F936C31A2E993";
    internal static readonly string[,] Files = {
        { @"ue4ss\LICENSE", "99E1D8F8B7CB68E8B2313380AE3B0C8115E39DFBC443FCF21FD67AB74CE1D57E" },
        { Settings, "44092941DA506C610E103D4D3303840A3F3B2819697DE07C14D7C60276CB2F43" },
        { List, "F549E1E42377F75A3A0FA74FD57674FF4F749E0FAD223D9EAC21C30F3FCCEFB2" },
        { @"ue4ss\UE4SS.dll", "3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA" },
        { Root+"centered-v6157.dll", "A113C8556B727F979D7564831B5278F8EE9A178F9DEA4D2BDAEEB9CE5888CC14" },
        { Root+"menu-v6164.dll", "1AA0FDEEBBFE41052C4C1A2D35FF02CA3AD78F738E1B875A8C4572D8B9C4A31F" },
        { Driver, "12F607683D66BC37B4A61B2410BC4079A9A23503CA3F4DB41D06349B3A16300B" },
        { Root+"enabled.txt", "4C098481EAC747F7DE7EED97F7838022DD570712F8B9A1DD4B2D354A8731E064" },
        { "dwmapi.dll", "21FAFB3E49958E2B16721D57D5C1AF3EFCAAAE6D91A430BB6124A67E80F5FB42" }
    };

    internal static string Hash(string path)
    {
        using (var stream = File.OpenRead(path))
        using (var sha = SHA256.Create())
            return BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "");
    }

    // The relative names come exclusively from the table above. Refuse links
    // on either side of the copy, including existing parent directories.
    internal static string Safe(string folder, string name)
    {
        string full = Path.GetFullPath(Path.Combine(folder, name));
        if (full.StartsWith(@"\\") || full.IndexOf(':', 2) >= 0)
            throw new IOException("Use a local drive.");
        for (string p = full; p != null; p = Path.GetDirectoryName(p))
        {
            try {
                if ((File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("Select the real folder instead of a link.\n" + p);
            } catch (FileNotFoundException) {} catch (DirectoryNotFoundException) {}
        }
        return full;
    }

    internal static string Resolve(string input)
    {
        string path = input.Trim().Trim('"');
        if (!Regex.IsMatch(path, @"^[A-Za-z]:[\\/]")) throw new IOException("Please select the Silver Palace folder.");
        foreach (string sub in new [] { "", @"Binaries\Win64", @"SilverPalace\Binaries\Win64",
                                        @"Silver Palace\SilverPalace\Binaries\Win64" })
        {
            string dir = Path.Combine(path, sub);
            string exe = Safe(dir, Game);
            if (File.Exists(exe) && String.Equals(Path.GetFileName(Path.GetDirectoryName(exe)), "Win64",
                                                StringComparison.OrdinalIgnoreCase))
                return Path.GetDirectoryName(exe);
        }
        throw new IOException("Could not find " + Game + ". Select Silver Palace or its Binaries\\Win64 folder.");
    }

    internal static void VerifyGame(string win)
    {
        if (Hash(Safe(win, Game)) != GameHash)
            throw new IOException("This game executable differs from the tested Global build. Installation stopped. "
                + "Wait for a compatible build. If V6.16.4 was already installed, you can still remove it here.");
    }

    internal static void RequireClosed()
    {
        foreach (string name in new [] { "SilverPalaceClient", Path.GetFileNameWithoutExtension(Game) })
        {
            Process[] matches = Process.GetProcessesByName(name);
            foreach (Process proc in matches) proc.Dispose();
            if (matches.Length != 0) throw new IOException("Close Silver Palace and try again. Setup never closes your game.");
        }
    }

    static void CheckList(string path)
    {
        foreach (string raw in File.ReadAllLines(path))
        {
            string line = raw.Trim();
            if (!Regex.IsMatch(line, @"^(CameraUnlock|CenteredCamera)\b", RegexOptions.IgnoreCase)) continue;
            if (!Regex.IsMatch(line, @"^(CameraUnlock\s*:\s*0|CenteredCamera\s*:\s*1)\s*(;.*)?$", RegexOptions.IgnoreCase))
                throw new IOException("Conflicting camera setting in mods.txt. Disable CameraUnlock and allow CenteredCamera before installing.");
        }
    }

    static void Verify(string path, int i, bool installed=false)
    {
        string hash = Hash(path);
        if (hash == Files[i,1] || (installed && Files[i,0] == Settings && hash == FullIni)) return;
        throw new IOException("Unrecognized file. Setup will leave it alone.\n" + path);
    }

    static bool NeedsViewport(string hash) { return hash == OldIni || hash == OldFullIni; }

    // Only migrate complete, recognized settings. Keep comments and line endings intact.
    static byte[] WithViewport(string path)
    {
        byte[] bytes = File.ReadAllBytes(path);
        string text = Encoding.ASCII.GetString(bytes);
        const string key = "HookGameViewportClientTick = 0";
        int pos = text.IndexOf(key,StringComparison.Ordinal);
        if (pos < 0 || pos != text.LastIndexOf(key,StringComparison.Ordinal))
            throw new IOException("Cannot verify the viewport setting.");
        bytes[pos+key.Length-1] = (byte)'1';
        return bytes;
    }

    static void CheckLegacy(string win,string name,string expected)
    {
        string path=Safe(win,name);
        if (Directory.Exists(path) || (File.Exists(path) && Hash(path)!=expected))
            throw new IOException("Unrecognized previous file. Setup will leave it alone.\n"+path);
    }

    internal static List<int> Plan(string win, string source, bool remove)
    {
        var plan = new List<int>();
        if (!remove && File.Exists(Safe(win, @"ue4ss\Mods\CameraUnlock\enabled.txt")))
            throw new IOException("CameraUnlock is enabled. Disable that other camera mod first.");
        for (int i=0; i<Files.GetLength(0); i++)
        {
            string name=Files[i,0];
            if (remove && !name.StartsWith(Root, StringComparison.Ordinal)) continue;
            string dst=Safe(win,name);
            if (Directory.Exists(dst)) throw new IOException("Expected a file at " + dst);
            if (!remove)
            {
                string src=Safe(source,name);
                if (!File.Exists(src)) throw new IOException("Extract the entire ZIP first. Missing " + name);
                Verify(src,i);
            }
            if (File.Exists(dst))
            {
                if (name == List) CheckList(dst);
                else if (!remove && name == Settings && NeedsViewport(Hash(dst))) plan.Add(i);
                else if (!remove && name == Driver) {
                    string hash=Hash(dst);
                    if (hash == BoostDriverHash) {
                        // V6.15.7 already uses the verified camera DLL in Files.
                        CheckLegacy(win,BoostMenu,BoostMenuHash);
                        plan.Add(i);
                    } else if (hash == OldDriverHash) {
                        CheckLegacy(win,OldLibrary,OldLibraryHash);
                        plan.Add(i);
                    } else if (hash == PreviousDriverHash || hash == StyledDriverHash) {
                        CheckLegacy(win,PriorLibrary,PriorLibraryHash);
                        if (hash == StyledDriverHash) CheckLegacy(win,StyledMenu,StyledMenuHash);
                        else CheckLegacy(win,PreviousMenu,PreviousMenuHash);
                        plan.Add(i);
                    } else Verify(dst,i);
                }
                else Verify(dst,i,true);
                if (remove) plan.Insert(0,i);
            }
            else if (!remove) plan.Add(i);
        }
        return plan;
    }

    // Stage recognized files on the same volume and keep them until
    // the whole installation verifies. Never overwrite an unexpected file.
    static void StageOld(string win,string name,string expected,Dictionary<string,string> backups)
    {
        string path=Safe(win,name);
        if (!File.Exists(path)) return;
        if (Hash(path)!=expected) throw new IOException("The previous installation changed. Run Check again.");
        string backup=Safe(win,name+"."+Guid.NewGuid().ToString("N")+".bak");
        File.Move(path,backup);
        backups.Add(path,backup);
        if (Hash(backup)!=expected) throw new IOException("The previous file changed during installation.");
    }

    internal static void CopyMissing(string win, string source, List<int> plan)
    {
        var created=new List<string>();
        var backups=new Dictionary<string,string>();
        try {
            foreach (int i in plan)
            {
                string dst=Safe(win,Files[i,0]);
                byte[] settings=null;
                if (Files[i,0]==Settings && File.Exists(dst)) {
                    string hash=Hash(dst);
                    if (!NeedsViewport(hash)) throw new IOException("Settings changed. Run Check again.");
                    StageOld(win,Settings,hash,backups);
                    settings=WithViewport(backups[dst]);
                }
                if (Files[i,0]==Driver && File.Exists(dst)) {
                    string hash=Hash(dst);
                    if (hash!=OldDriverHash && hash!=PreviousDriverHash && hash!=StyledDriverHash && hash!=BoostDriverHash)
                        throw new IOException("Camera changed. Run Check again.");
                    StageOld(win,Driver,hash,backups);
                    if (hash==BoostDriverHash) StageOld(win,BoostMenu,BoostMenuHash,backups);
                    else if (hash==OldDriverHash) StageOld(win,OldLibrary,OldLibraryHash,backups);
                    else {
                        StageOld(win,PriorLibrary,PriorLibraryHash,backups);
                        if (hash==StyledDriverHash) StageOld(win,StyledMenu,StyledMenuHash,backups);
                        else StageOld(win,PreviousMenu,PreviousMenuHash,backups);
                    }
                }
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                using (Stream input=settings==null ? (Stream)File.OpenRead(Safe(source,Files[i,0])) : new MemoryStream(settings))
                using (var output=new FileStream(dst,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                {
                    created.Add(dst);
                    input.CopyTo(output);
                }
                Verify(dst,i,settings!=null);
            }
            if (Plan(win,source,false).Count!=0) throw new IOException("Verification failed. Run Check again.");
        } catch {
            created.Reverse();
            foreach (string file in created) File.Delete(Safe(Path.GetDirectoryName(file),Path.GetFileName(file)));
            foreach (var pair in backups) File.Move(pair.Value,pair.Key);
            throw;
        }
        // The shared loader remains after removal. Keep its original INI for manual rollback.
        foreach (var pair in backups)
            if (pair.Key!=Safe(win,Settings)) File.Delete(Safe(Path.GetDirectoryName(pair.Value),Path.GetFileName(pair.Value)));
    }

    internal static void RemoveCamera(string win, List<int> plan)
    {
        foreach (int i in plan)
        {
            if (!Files[i,0].StartsWith(Root,StringComparison.Ordinal)) throw new IOException("Unexpected removal target.");
            string dst=Safe(win,Files[i,0]);
            Verify(dst,i);
            File.Delete(dst);
        }
    }
}

internal sealed class Setup : Form
{
    readonly TextBox folder = new TextBox();
    readonly Label status = new Label();
    readonly string source = Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"Files");
    Label Note(string copy, int y, int height, Color color, float size)
    {
        var label=new Label {Text=copy, ForeColor=color, Font=new Font("Segoe UI",size),
            Location=new Point(24,y), Size=new Size(572,height), UseMnemonic=false};
        Controls.Add(label); return label;
    }
    Button ActionButton(string text,int x,int y,int width, EventHandler handler)
    {
        var button=new Button {Text=text, Location=new Point(x,y), Size=new Size(width,36)};
        button.Click+=handler; Controls.Add(button); return button;
    }
    internal Setup()
    {
        Text="CenteredCamera V6.16.4  |  Silver Palace Global";
        Font=new Font("Segoe UI",10); BackColor=Color.White; AutoScaleMode=AutoScaleMode.Dpi;
        ClientSize=new Size(620,389); FormBorderStyle=FormBorderStyle.FixedDialog;
        StartPosition=FormStartPosition.CenterScreen; MaximizeBox=false;
        Note("CenteredCamera V6.16.4",18,43,Color.FromArgb(26,52,78),20);
        Note("Silver Palace Global   /   Windows x64   /   Home opens settings",65,28,Color.DimGray,10);
        Note("Game folder",104,25,Color.Black,10);
        folder.SetBounds(24,136,464,30); Controls.Add(folder);
        ActionButton("Browse...",498,130,98,delegate {
            using (var picker=new FolderBrowserDialog {Description="Choose the Silver Palace game folder", ShowNewFolderButton=false})
            {
                if (Directory.Exists(folder.Text)) picker.SelectedPath=folder.Text;
                if (picker.ShowDialog(this)==DialogResult.OK) {folder.Text=picker.SelectedPath; Run("Check");}
            }
        });
        Note("Unofficial mod. UE4SS changes camera and visibility settings in memory. Using mods can cause a crash or an account ban. Close the game before installing or removing V6.16.4.",183,62,Color.SaddleBrown,10);
        ActionButton("Check",24,257,115,delegate {Run("Check");});
        ActionButton("Remove V6.16.4",149,257,155,delegate {Run("Remove");});
        var install=ActionButton("Install / update",396,257,200,delegate {Run("Install");});
        install.BackColor=Color.FromArgb(29,79,100);install.ForeColor=Color.White;install.FlatStyle=FlatStyle.Flat;
        status=Note("Choose a folder, then click Check.",313,70,Color.DarkSlateGray,10);
        folder.TextChanged+=delegate {status.Text="Click Check to verify this folder.";};
        foreach (DriveInfo drive in DriveInfo.GetDrives())
        {
            if (drive.DriveType!=DriveType.Fixed) continue;
            string guess=Path.Combine(drive.Name,@"SilverPalaceLauncherGlobal\Silver Palace");
            if (!File.Exists(Path.Combine(guess,@"SilverPalace\Binaries\Win64",CameraFiles.Game))) continue;
            folder.Text=guess; break;
        }
    }
    void Run(string mode)
    {
        try {
            bool remove=mode=="Remove";
            string win=CameraFiles.Resolve(folder.Text);
            if (!remove) CameraFiles.VerifyGame(win);
            var plan=CameraFiles.Plan(win,source,remove);
            if (plan.Count==0) {status.Text=remove ? "V6.16.4 is already removed." : "V6.16.4 is installed and verified. No changes needed.";return;}
            if (mode=="Check") {status.Text="Compatible build. Click Install / update for V6.16.4. You can upgrade from V5, V6.14, V6.14.1 or V6.15.7.";return;}
            CameraFiles.RequireClosed();
            string prompt=remove ? "Remove only verified V6.16.4 files? The shared UE4SS loader and its viewport setting will remain."
                : "Install V6.16.4 and any missing UE4SS files?\n\nThis enables the shared UE4SS viewport tick for flight and combat. Setup keeps a backup if it changes existing settings. Other mods may be affected.\n\nUsing mods carries an account-ban risk.";
            if (MessageBox.Show(this,prompt+"\n\n"+win,Text,MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)!=DialogResult.Yes) return;
            CameraFiles.RequireClosed();
            if (!remove) CameraFiles.VerifyGame(win);
            plan=CameraFiles.Plan(win,source,remove);
            if (remove) CameraFiles.RemoveCamera(win,plan);
            else CameraFiles.CopyMissing(win,source,plan);
            status.Text=remove ? "V6.16.4 removed. UE4SS remains installed. Your saved preferences are kept."
                : "V6.16.4 installed and verified. Launch as usual and press Home in game.";
        } catch (Exception e) {
            status.Text="Setup stopped. See the message for details.";
            MessageBox.Show(this,e.Message,Text,MessageBoxButtons.OK,MessageBoxIcon.Information);
        }
    }
    [STAThread] static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new Setup());
    }
}
