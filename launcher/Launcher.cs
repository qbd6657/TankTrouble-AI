using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;
using System.Windows.Forms;

internal static class TankTroubleLauncher
{
    private static Process StartModels(string root, string readiness)
    {
        try
        {
            string installedNode = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "nodejs", "node.exe");
            return Process.Start(new ProcessStartInfo
            {
                FileName = File.Exists(installedNode) ? installedNode : "node.exe",
                Arguments = Quote(Path.Combine(root, "launcher", "model-host.mjs")) + " " +
                            Quote(root.TrimEnd(Path.DirectorySeparatorChar)) + " " + Quote(readiness),
                WorkingDirectory = root,
                UseShellExecute = false,
                CreateNoWindow = true
            });
        }
        catch (System.ComponentModel.Win32Exception) { return null; }
    }
    private static string Quote(string path) { return "\"" + path + "\""; }

    [STAThread]
    private static int Main()
    {
        string projectDirectory = AppDomain.CurrentDomain.BaseDirectory;
        string gameDirectory = Path.Combine(projectDirectory, "游戏-Game") + Path.DirectorySeparatorChar;
        string movieName = "TankTroubleChatGPT.swf";
        string movie = Path.Combine(gameDirectory, movieName);
        string player = Path.Combine(projectDirectory, "Ruffle", "ruffle.exe");

        try
        {
            foreach (string path in new[] { movie, player })
            {
                if (!File.Exists(path))
                {
                    throw new FileNotFoundException("找不到启动所需的文件：\n" + path);
                }
            }

            string gameBase = new Uri(gameDirectory).AbsoluteUri;
            string replayDirectory = Path.Combine(projectDirectory, "回放-Replays");
            Directory.CreateDirectory(replayDirectory);
            string replayArguments = ReplayFileTimeArguments(replayDirectory, movie);
            var readiness = Path.Combine(Path.GetTempPath(), "tank-model-" + Guid.NewGuid().ToString("N"));
            using (Process host = StartModels(projectDirectory, readiness))
            {
                int port = 0;
                if (host != null)
                {
                    for (int i=0; i<30 && !host.HasExited; i++)
                    {
                        if (File.Exists(readiness) && int.TryParse(File.ReadAllText(readiness),out port)) { break; }
                        System.Threading.Thread.Sleep(100);
                    }
                }
                if (File.Exists(readiness)) { File.Delete(readiness); }
                string modelArguments = port > 1023 ? " --socket-allow 127.0.0.1:" + port + " -P modelPort=" + port : "";
                try
                {
                    var options = new ProcessStartInfo
            {
                FileName = player,
                Arguments = "--base \"" + gameBase + "\" --storage disk --save-directory \"" + replayDirectory + "\"" + replayArguments + modelArguments + " \"" + movie + "\"",
                WorkingDirectory = gameDirectory,
                UseShellExecute = false,
                CreateNoWindow = true,
            };
                    using (Process game = WindowMemory.Start(options, "25Hz"))
                    {
                        WindowMemory.Wait(game, "25Hz");
                    }
                    return 0;
                }
                finally
                {
                    if (host != null && !host.HasExited) { host.Kill(); }
                }
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "无法启动坦克动荡", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string ReplayFileTimeArguments(string replayDirectory, string movie)
    {
        // Ruffle stores local-file SharedObjects under localhost and the escaped movie path, without the drive.
        string path = new Uri(movie).AbsolutePath.TrimStart('/');
        int driveSeparator = path.IndexOf(":/", StringComparison.Ordinal);
        if (driveSeparator >= 0) path = path.Substring(driveSeparator + 2);
        string movieStorage = Path.Combine(replayDirectory, "localhost", path.Replace('/', Path.DirectorySeparatorChar));
        if (!Directory.Exists(movieStorage)) return "";

        var rounds = new SortedDictionary<int, long>();
        var epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        foreach (var file in new DirectoryInfo(movieStorage).EnumerateFiles("round-*.sol"))
        {
            string name = Path.GetFileNameWithoutExtension(file.Name);
            int number;
            if (int.TryParse(name.Substring("round-".Length), NumberStyles.None, CultureInfo.InvariantCulture, out number))
            {
                rounds[number] = (file.LastWriteTimeUtc.Ticks - epoch.Ticks) / TimeSpan.TicksPerMillisecond;
            }
        }

        var pairs = new StringBuilder();
        foreach (var pair in rounds)
        {
            if (pairs.Length >= 16000) break;
            if (pairs.Length > 0) pairs.Append(',');
            pairs.Append(pair.Key.ToString(CultureInfo.InvariantCulture));
            pairs.Append('_');
            pairs.Append(pair.Value.ToString(CultureInfo.InvariantCulture));
        }
        return pairs.Length == 0 ? "" : " -P replayFileTimes=" + pairs;
    }
}



