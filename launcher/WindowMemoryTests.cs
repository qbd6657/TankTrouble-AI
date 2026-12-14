using System;
using System.IO;
using B=WindowMemory.Bounds;
using S=WindowMemory.State;
class Test {
 static void Check(bool x){if(!x)throw new Exception("test failed");}
  [System.Runtime.InteropServices.DllImport("kernel32.dll",EntryPoint="GetStartupInfoW")]
 static extern void ReadStartup(out WindowMemory.Startup si);
 static void Main(string[] args){
  if(args.Length>0) {
    WindowMemory.Startup got;
    ReadStartup(out got);
    Environment.ExitCode=((got.flags&7)==7 && got.show==0 && got.cx==922 && got.cy==611 &&
        got.x>System.Windows.Forms.SystemInformation.VirtualScreen.Right && got.y==447 &&
        args.Length==2 && args[1]=="中文 路径") ? 0 : 2;
    return;
  }
  var target=new B(886,447,922,611);
  var si=WindowMemory.Plan(target,2560);
  Check(si.x>2560 && si.show==0 && si.flags==7 && si.cx==922 && si.cy==611);
  Check(si.cb==(IntPtr.Size==8 ? 104 : 68));
  var placed=WindowMemory.Workspace(target,48,0);
  Check(placed.Left==838 && placed.Top==447 && placed.Width==922 && placed.Height==611);
  Console.WriteLine("PASS hidden creation, startup struct, workspace offsets");
  var childStart=new System.Diagnostics.ProcessStartInfo {
    FileName=System.Reflection.Assembly.GetExecutingAssembly().Location,
    WorkingDirectory=AppDomain.CurrentDomain.BaseDirectory,Arguments="--probe \"中文 路径\""
  };
  using(var child=WindowMemory.StartPrepared(childStart,new S { Normal=target, Maximized=true })){
    Check(child.WaitForExit(5000)); Check(child.ExitCode==0);
  }
  Console.WriteLine("PASS OS child startup flags, hidden, geometry, Unicode and exit code");
  var initial=new B(78,78,728,553);
  var restore=new WindowMemory.Restore(target,false);
  Check(restore.Poll(initial,false,200)==2);
  Check(restore.Poll(target,false,250)==0 && !restore.Verified);
  Check(restore.Poll(initial,false,410)==2);
  Check(restore.Poll(target,false,460)==0 && restore.Poll(target,false,710)==0 && restore.Verified);
  var fail=new WindowMemory.Restore(target,false);
  for(int t=0;t<5000;t+=50) fail.Poll(initial,false,t);
  Check(fail.Failed && !fail.Verified && fail.Attempts==8);
  var max=new WindowMemory.Restore(target,true);
  Check(max.Poll(initial,false,200)==2 && max.Poll(target,false,400)==3);
  max.Poll(initial,true,600);max.Poll(initial,true,800);Check(max.Verified);
  Console.WriteLine("PASS restore verification, overwrite retry, failed restore, maximize");

  string dir=AppDomain.CurrentDomain.BaseDirectory;
  string a=Path.Combine(dir,"test25.txt"),b=Path.Combine(dir,"test60.txt");
  var screen=new B(0,0,1920,1040);var other=new B(-1920,0,1920,1040);
  var s=new S();
  s.Observe(new B(-1500,120,1000,600),false,false,true);
  Check(s.Save(a));
  s.Observe(screen,false,true,true); Check(s.Save(a));
  s.Observe(new B(-32000,-32000,160,20),true,false,true);
  s.Observe(screen,false,false,false);
  Check(s.Encode()=="-1500,120,1000,600,1" && S.Load(a).Encode()==s.Encode());
  s.Observe(new B(311,240,930,560),false,false,true);Check(s.Save(b));
  Check(S.Load(b).Encode()=="311,240,930,560,0" && S.Load(a).Maximized);
  Check(WindowMemory.Fit(S.Load(a).Normal,new[]{screen,other},screen).Left==-1500);
  Check(WindowMemory.Fit(S.Load(a).Normal,new[]{screen},screen).Left==460);
  Check(WindowMemory.Fit(new B(-4000,0,3000,1800),new[]{screen},screen).Width==1920);
  foreach(string junk in new[]{"", "1,2,0,0,0","-32000,-32000,500,600,0","bad", "1,2,999999,300,0"}){
    File.WriteAllText(b,junk);Check(!S.Load(b).Normal.Valid);
  }
  Console.WriteLine("PASS state, separate files, restore, minimized, maximized, fullscreen, monitors, corrupt input");
 }
}





