using System;
using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Threading;
using System.Windows.Forms;

internal sealed class Launcher60
{
    private readonly string root = AppDomain.CurrentDomain.BaseDirectory;
    private readonly string folder, movie, player, saves;
    private readonly string ready = Path.Combine(Path.GetTempPath(), "tank60-" + Guid.NewGuid().ToString("N"));
    private Launcher60()
    {
        folder = Path.Combine(root, "60Hz");
        movie = Path.Combine(folder, "Battle60.swf");
        player = Path.Combine(root, "Ruffle", "ruffle.exe");
        saves = Path.Combine(folder, "回放-Replays");
    }
    private static string Quote(string value) { return "\"" + value + "\""; }
    private void Validate()
    {
        foreach (string path in new[] {movie, player, Path.Combine(folder,"src","worker.mjs"),Path.Combine(folder,"初代-Original","brain.mjs"),Path.Combine(folder,"一代-Gen1","brain.mjs"), Path.Combine(folder,"src","host60.mjs"),
            Path.Combine(folder,"Assets","GameTank.swf"),Path.Combine(folder,"Assets","Crate.swf"),
            Path.Combine(folder,"Assets","Tank.swf"),Path.Combine(folder,"Assets","Laika.swf")})
            if (!File.Exists(path)) throw new FileNotFoundException("缺少文件 " + path);
        using (var file = File.OpenRead(movie))
        {
            if (file.ReadByte()!='C' || file.ReadByte()!='W' || file.ReadByte()!='S')
                throw new InvalidDataException("无法识别 60 Hz 游戏文件");
            file.Position=10;
            using (var data = new BinaryReader(new DeflateStream(file,CompressionMode.Decompress)))
            {
                int bits=data.ReadByte() >> 3;
                data.ReadBytes((5+bits*4+7)/8-1);
                if (data.ReadUInt16()!=60*256) throw new InvalidDataException("游戏文件的显示帧率不匹配");
            }
        }
    }
    private Process StartHost()
    {
        var node = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"nodejs","node.exe");
        try
        {
            return Process.Start(new ProcessStartInfo {
                FileName=File.Exists(node) ? node : "node.exe",
                Arguments=Quote(Path.Combine(folder,"src","host60.mjs")) + " " +
                    Quote(root.TrimEnd(Path.DirectorySeparatorChar)) + " " + Quote(ready),
                WorkingDirectory=root, UseShellExecute=false, CreateNoWindow=true
            });
        }
        catch (System.ComponentModel.Win32Exception) { return null; }
    }
    private int WaitPort(Process host)
    {
        if(host==null) return 0;
        for(int i=0;i<60 && !host.HasExited;i++)
        {
            try
            {
                int port;
                if(File.Exists(ready) && int.TryParse(File.ReadAllText(ready),out port) && port>=1024 && port<=65535)
                    return port;
            }
            catch(IOException) { }
            Thread.Sleep(50);
        }
        return 0;
    }
    private int Run(bool check)
    {
        Validate();
        Directory.CreateDirectory(saves);
        using (var host=StartHost())
        {
            try
            {
                int port=WaitPort(host);
                if(check) return port==0 ? 2 : 0;
                if(port==0) MessageBox.Show("模型服务未启动。初代、一代和外部模型不可用。可继续本地真人对战。","坦克动荡 60 Hz");
                string model=port==0 ? "" : " --socket-allow 127.0.0.1:"+port+" -P modelPort="+port;
                var options=new ProcessStartInfo {
                    FileName=player,WorkingDirectory=folder,UseShellExecute=false,CreateNoWindow=true,
                    Arguments="--base "+Quote(new Uri(folder+Path.DirectorySeparatorChar).AbsoluteUri)+
                        " --storage disk --save-directory "+Quote(saves)+model+" "+Quote(movie)
                };
                using(var game=WindowMemory.Start(options, "60Hz")) { WindowMemory.Wait(game, "60Hz"); return game.ExitCode; }
            }
            finally
            {
                if(host!=null && !host.HasExited) { host.Kill(); host.WaitForExit(2000); }
                if(File.Exists(ready)) File.Delete(ready);
            }
        }
    }
    [STAThread]
    private static int Main(string[] args)
    {
        bool check=args.Length==1 && args[0]=="--check";
        try { return new Launcher60().Run(check); }
        catch(Exception error)
        {
            if(!check) MessageBox.Show(error.Message,"坦克动荡 60 Hz 启动失败",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }
    }
}


