// CenteredCamera V5 for Windows x64. Built with the .NET Framework C# compiler.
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

[assembly: System.Reflection.AssemblyTitle("CenteredCamera V5 Setup")]
[assembly: System.Reflection.AssemblyVersion("5.0.0.0")]

internal static class CameraFiles
{
    internal const string Game = "SilverPalaceClient-Win64-Shipping.exe";
    internal const string GameHash = "A100D60C3FD46452060778BCB6931C290382A3A83080717EE4E717EEBCDA0B45";
    internal const string Root = @"ue4ss\Mods\CenteredCamera\";
    internal const string List = @"ue4ss\Mods\mods.txt";
    internal const string Settings = @"ue4ss\UE4SS-settings.ini";
    const string FullIni = "4D994F37A06F3BF137DE0FBC4BB4974E3FC780FF1D94521879D455DE1D9B29B8";
    internal static readonly string[,] Files = {
        { @"ue4ss\LICENSE", "99E1D8F8B7CB68E8B2313380AE3B0C8115E39DFBC443FCF21FD67AB74CE1D57E" },
        { Settings, "CB786B1391B55017A3D616B180FE2CB1641CE66471BFF6D49876B3DDA6429315" },
        { List, "F549E1E42377F75A3A0FA74FD57674FF4F749E0FAD223D9EAC21C30F3FCCEFB2" },
        { @"ue4ss\UE4SS.dll", "3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA" },
        { Root+"centered-v5.dll", "4F0DD5BA595E54DD69EC465F1AD33E78C896AF76D93D230EB11F936C31A2E993" },
        { Root+@"Scripts\main.lua", "D6B7C263FFE79F440A5112F95A97EE4FC53172AD7CFEF2BAB8F18FA7A432E927" },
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
                + "Wait for a compatible build. If V5 was already installed, you can still remove it here.");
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

    static void Verify(string path, int i)
    {
        string hash = Hash(path);
        if (hash == Files[i,1] || (Files[i,0] == Settings && hash == FullIni)) return;
        throw new IOException("Unrecognized file. Setup will leave it alone.\n" + path);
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
                else Verify(dst,i);
                if (remove) plan.Insert(0,i);
            }
            else if (!remove) plan.Add(i);
        }
        return plan;
    }

    // No overwrite. Undo only files created by this invocation if a copy fails.
    internal static void CopyMissing(string win, string source, List<int> plan)
    {
        var created=new List<string>();
        try {
            foreach (int i in plan)
            {
                string dst=Safe(win,Files[i,0]);
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                using (var input=File.OpenRead(Safe(source,Files[i,0])))
                using (var output=new FileStream(dst,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                {
                    created.Add(dst);
                    input.CopyTo(output);
                }
                Verify(dst,i);
            }
            if (Plan(win,source,false).Count!=0) throw new IOException("Verification failed. Run Check again.");
        } catch {
            created.Reverse();
            foreach (string file in created) File.Delete(Safe(Path.GetDirectoryName(file),Path.GetFileName(file)));
            throw;
        }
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
        Text="CenteredCamera V5  |  Silver Palace Global";
        Font=new Font("Segoe UI",10); BackColor=Color.White; AutoScaleMode=AutoScaleMode.Dpi;
        ClientSize=new Size(620,389); FormBorderStyle=FormBorderStyle.FixedDialog;
        StartPosition=FormStartPosition.CenterScreen; MaximizeBox=false;
        Note("CenteredCamera V5",18,43,Color.FromArgb(26,52,78),20);
        Note("Silver Palace Global   /   Windows x64   /   Zoom 40 to 800",65,28,Color.DimGray,10);
        Note("Game folder",104,25,Color.Black,10);
        folder.SetBounds(24,136,464,30); Controls.Add(folder);
        ActionButton("Browse...",498,130,98,delegate {
            using (var picker=new FolderBrowserDialog {Description="Choose the Silver Palace game folder", ShowNewFolderButton=false})
            {
                if (Directory.Exists(folder.Text)) picker.SelectedPath=folder.Text;
                if (picker.ShowDialog(this)==DialogResult.OK) {folder.Text=picker.SelectedPath; Run("Check");}
            }
        });
        Note("Unofficial mod. UE4SS changes camera settings in memory. Using mods can cause a crash or an account ban. Close the game before installing or removing V5.",183,62,Color.SaddleBrown,10);
        ActionButton("Check",24,257,115,delegate {Run("Check");});
        ActionButton("Remove V5",149,257,127,delegate {Run("Remove");});
        var install=ActionButton("Install / repair V5",396,257,200,delegate {Run("Install");});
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
            if (plan.Count==0) {status.Text=remove ? "V5 is already removed." : "V5 is installed and verified. No changes needed.";return;}
            if (mode=="Check") {status.Text="Compatible build. Install / repair will add "+plan.Count+" missing files.";return;}
            CameraFiles.RequireClosed();
            string prompt=remove ? "Remove only verified V5 files? The shared UE4SS loader will remain installed."
                : "Install V5 and any missing UE4SS files? Using mods carries an account-ban risk.";
            if (MessageBox.Show(this,prompt+"\n\n"+win,Text,MessageBoxButtons.YesNo,MessageBoxIcon.Warning,MessageBoxDefaultButton.Button2)!=DialogResult.Yes) return;
            CameraFiles.RequireClosed();
            if (!remove) CameraFiles.VerifyGame(win);
            plan=CameraFiles.Plan(win,source,remove);
            if (remove) CameraFiles.RemoveCamera(win,plan);
            else CameraFiles.CopyMissing(win,source,plan);
            status.Text=remove ? "V5 removed. UE4SS remains installed. See the included guide for full removal."
                : "V5 installed and verified. Start the game from your usual launcher.";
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
