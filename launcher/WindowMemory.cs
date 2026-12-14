using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

// Track only the Ruffle process started by this launcher. Store physical screen
// coordinates, including negative coordinates on secondary displays.
internal static class WindowMemory
{
    [StructLayout(LayoutKind.Sequential)]
    internal struct Bounds
    {
        public int Left, Top, Right, Bottom;
        public int Width { get { return Right-Left; } }
        public int Height { get { return Bottom-Top; } }
        public bool Valid { get { return Left!=-32000 && Top!=-32000 && Math.Abs((long)Left)<100000 && Math.Abs((long)Top)<100000 &&
            (long)Right-Left>=120 && (long)Bottom-Top>=80 && Width<=65535 && Height<=65535; } }
        public Bounds(int x,int y,int w,int h) { Left=x; Top=y; Right=x+w; Bottom=y+h; }
    }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out Bounds b);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll",EntryPoint="GetWindowLongW")] static extern int GetStyle(IntPtr h,int index);
    [DllImport("user32.dll",SetLastError=true)] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h,int command);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);

    internal sealed class State
    {
        public Bounds Normal;
        public bool Maximized;
        public void Observe(Bounds rect,bool minimized,bool maximized,bool framed)
        {
            if(minimized || !framed || !rect.Valid) return;
            if(!maximized) Normal=rect;
            Maximized=maximized;
        }
        public string Encode()
        {
            return Normal.Valid ? String.Join(",",Normal.Left,Normal.Top,Normal.Width,Normal.Height,Maximized?1:0) : "";
        }
        public static State Load(string path)
        {
            var result=new State();
            try {
                var parts=File.ReadAllText(path).Trim().Split(',');
                int x,y,w,h;
                if(parts.Length==5 && Int32.TryParse(parts[0],out x) && Int32.TryParse(parts[1],out y)
                    && Int32.TryParse(parts[2],out w) && Int32.TryParse(parts[3],out h)
                    && (parts[4]=="0" || parts[4]=="1")) {
                    var b=new Bounds(x,y,w,h);
                    if(b.Valid) { result.Normal=b; result.Maximized=parts[4]=="1"; }
                }
            } catch(IOException) {} catch(UnauthorizedAccessException) {}
            return result;
        }
        public bool Save(string path)
        {
            if(!Normal.Valid) return false;
            var temp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
            try {
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                File.WriteAllText(temp,Encode());
                if(File.Exists(path)) File.Replace(temp,path,null);
                else File.Move(temp,path);
                return true;
            } catch(IOException) {} catch(UnauthorizedAccessException) {}
            try { File.Delete(temp); } catch(IOException) {} catch(UnauthorizedAccessException) {}
            return false;
        }
    }
    internal static Bounds Fit(Bounds b,Bounds[] areas,Bounds primary)
    {
        // Preserve intentional partial overhang or spanning if the title bar is accessible.
        int left=Int32.MaxValue,top=Int32.MaxValue,right=Int32.MinValue,bottom=Int32.MinValue;
        bool accessible=false;
        foreach(var a in areas) {
            left=Math.Min(left,a.Left); top=Math.Min(top,a.Top);
            right=Math.Max(right,a.Right); bottom=Math.Max(bottom,a.Bottom);
            if(b.Top>=a.Top-12 && b.Top+32<=a.Bottom &&
                Math.Min(b.Right,a.Right)-Math.Max(b.Left,a.Left)>=100) accessible=true;
        }
        if(accessible && b.Width<=right-left+24 && b.Height<=bottom-top+24) return b;
        int w=Math.Min(primary.Width,b.Width),h=Math.Min(primary.Height,b.Height);
        return new Bounds(primary.Left+(primary.Width-w)/2,primary.Top+(primary.Height-h)/2,w,h);
    }
    static Bounds Area(Screen screen)
    {
        var a=screen.WorkingArea;
        return new Bounds(a.X,a.Y,a.Width,a.Height);
    }
    // Seed creation itself. The movie may override the startup dimensions,
    // so hold its initial layout outside the visible desktop until publication.
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]
    internal struct Startup
    {
        public int cb;
        public IntPtr reserved,desktop,title;
        public int x,y,cx,cy,cols,rows,fill,flags;
        public short show,extra;
        public IntPtr data,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Child { public IntPtr process,thread; public int pid,tid; }
    [StructLayout(LayoutKind.Sequential)]
    struct Placement
    {
        public int length,flags,show,minX,minY,maxX,maxY;
        public Bounds normal;
    }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern bool CreateProcessW(string application,System.Text.StringBuilder command,IntPtr p,IntPtr t,
        bool inherit,uint flags,IntPtr environment,string folder,ref Startup startup,out Child child);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("user32.dll",SetLastError=true)] static extern bool SetWindowPlacement(IntPtr h,ref Placement placement);
    [DllImport("user32.dll",SetLastError=true)] static extern bool GetWindowPlacement(IntPtr h,ref Placement placement);

    static string Settings(string mode)
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                            "TankTrouble","window-"+mode+".txt");
    }
    internal static Startup Plan(Bounds b,int right)
    {
        var si=new Startup();
        si.cb=Marshal.SizeOf(typeof(Startup));
        si.flags=7; // USESHOWWINDOW | USESIZE | USEPOSITION
        si.show=0; // SW_HIDE
        si.x=right+256; si.y=b.Top;
        si.cx=b.Width; si.cy=b.Height;
        return si;
    }
    static int stagedPid;
    static State launchState;
    public static Process Start(ProcessStartInfo options,string mode)
    {
        var state=State.Load(Settings(mode));
        if(!state.Normal.Valid) return Process.Start(options);
        return StartPrepared(options,state);
    }
    internal static Process StartPrepared(ProcessStartInfo options,State state)
    {
        var si=Plan(state.Normal,SystemInformation.VirtualScreen.Right);
        var command=new System.Text.StringBuilder("\""+options.FileName+"\" "+options.Arguments);
        Child child;
        if(!CreateProcessW(options.FileName,command,IntPtr.Zero,IntPtr.Zero,false,0x08000000,
                           IntPtr.Zero,options.WorkingDirectory,ref si,out child))
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        try {
            var game=Process.GetProcessById(child.pid);
            var handle=game.Handle;
            launchState=state;
            stagedPid=child.pid;
            return game;
        } finally {
            CloseHandle(child.thread);
            CloseHandle(child.process);
        }
    }
    static Bounds Target(Bounds b)
    {
        try { return Fit(b,Array.ConvertAll(Screen.AllScreens,Area),Area(Screen.PrimaryScreen)); }
        catch(Exception) { return b; }
    }
    internal static Bounds Workspace(Bounds b,int offsetX,int offsetY)
    {
        return new Bounds(b.Left-offsetX,b.Top-offsetY,b.Width,b.Height);
    }
    static void Publish(IntPtr h,int pid,Bounds dest,bool maximize,string log)
    {
        if(!Owned(h,pid)) return;
        var wp=new Placement();
        wp.length=Marshal.SizeOf(typeof(Placement));
        bool ok=false;
        if(GetWindowPlacement(h,ref wp)) {
            var monitor=Screen.FromRectangle(new System.Drawing.Rectangle(dest.Left,dest.Top,dest.Width,dest.Height));
            var work=monitor.WorkingArea;
            wp.normal=Workspace(dest,work.Left-monitor.Bounds.Left,work.Top-monitor.Bounds.Top);
            wp.flags=0;
            wp.show=maximize ? 3 : 1;
            ok=SetWindowPlacement(h,ref wp);
        }
        if(!ok || !IsWindowVisible(h)) {
            SetWindowPos(h,IntPtr.Zero,dest.Left,dest.Top,dest.Width,dest.Height,0x14);
            ShowWindowAsync(h,maximize ? 3 : 5);
        }
        Log(log,"publish="+Format(dest)+" max="+maximize+" placement="+ok);
    }
    static void RevealOnFailure(Process game)
    {
        try {
            for(int i=0;i<100 && !game.WaitForExit(50);i++) {
                var h=Find(game.Id,true);
                if(h==IntPtr.Zero) continue;
                var b=launchState.Normal;
                SetWindowPos(h,IntPtr.Zero,b.Left,b.Top,b.Width,b.Height,0x54);
                ShowWindowAsync(h,5);
                return;
            }
        } catch(Exception) {}
    }
    static void Prepare(Process game,State state,string log)
    {
        var target=Target(state.Normal);
        var timer=Stopwatch.StartNew();
        IntPtr current=IntPtr.Zero;
        long detected=0;
        while(!game.WaitForExit(10)) {
            var h=Find(game.Id,true);
            if(h==IntPtr.Zero) continue;
            if(current!=h) {
                detected=timer.ElapsedMilliseconds;
                current=h;
                Log(log,"created="+h+" visible="+IsWindowVisible(h));
            }
            // Ruffle creates an invisible frame, then sizes its client to the SWF.
            // If it already set WS_VISIBLE, the startup position keeps it off screen.
            if(!IsWindowVisible(h) && timer.ElapsedMilliseconds-detected<360) continue;
            Bounds actual;
            if(GetWindowRect(h,out actual)) Log(log,"before publish="+Format(actual)+" visible="+IsWindowVisible(h));
            Publish(h,game.Id,target,state.Maximized,log);
            return;
        }
    }
    delegate bool Visit(IntPtr hwnd,IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visit visitor,IntPtr data);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
    [DllImport("user32.dll",SetLastError=true)] static extern bool MoveWindow(IntPtr h,int x,int y,int w,int height,bool redraw);

    static bool Owned(IntPtr h,int pid)
    {
        uint owner;
        return h!=IntPtr.Zero && GetWindowThreadProcessId(h,out owner)!=0 && owner==(uint)pid;
    }
    static bool Framed(IntPtr h) { return (GetStyle(h,-16)&0x00C00000)==0x00C00000; }

    internal static IntPtr Find(int pid,bool hidden=false)
    {
        IntPtr selected=IntPtr.Zero;
        long best=0;
        EnumWindows(delegate(IntPtr h,IntPtr data) {
            Bounds b;
            if(Owned(h,pid) && (hidden || IsWindowVisible(h)) && Framed(h) &&
               (GetStyle(h,-20)&0x80)==0 && GetWindowRect(h,out b) && b.Valid) {
                long size=(long)b.Width*b.Height;
                if(size>best) { best=size; selected=h; }
            }
            return true;
        },IntPtr.Zero);
        return selected;
    }
    static string Format(Bounds b) { return String.Join(",",b.Left,b.Top,b.Width,b.Height); }
    static void Log(string path,string message)
    {
        try {
            File.AppendAllText(path,DateTime.Now.ToString("HH:mm:ss.fff")+" "+message+Environment.NewLine);
        } catch(IOException) {} catch(UnauthorizedAccessException) {}
    }

    internal sealed class Restore
    {
        public Bounds Target;
        public bool WantMax;
        public int Attempts;
        public bool Verified,Failed;
        long next,matched=-1;
        public Restore(Bounds target,bool max) { Target=target; WantMax=max; }
        public bool Matches(Bounds b)
        {
            return Math.Abs(b.Left-Target.Left)<=1 && Math.Abs(b.Top-Target.Top)<=1 &&
                   Math.Abs(b.Width-Target.Width)<=1 && Math.Abs(b.Height-Target.Height)<=1;
        }
        // 1: restore normal state, 2: position, 3: maximize, 0: observe only.
        public int Poll(Bounds b,bool zoom,long ms)
        {
            if(Verified || Failed) return 0;
            if(zoom==WantMax && (zoom || Matches(b))) {
                if(matched<0) matched=ms;
                if(ms-matched>=180) Verified=true;
                return 0;
            }
            matched=-1;
            if(ms<next) return 0;
            if(Attempts>=8) { Failed=true; return 0; }
            Attempts++;
            next=ms+(Attempts<=3 ? 160 : 400);
            if(zoom) return 1;
            return Matches(b) && WantMax ? 3 : 2;
        }
    }
    static void Apply(IntPtr h,int pid,int action,Restore restore,string log)
    {
        if(!Owned(h,pid) || IsIconic(h) || !Framed(h)) return;
        Bounds r=restore.Target;
        bool ok;
        if(action==1 || action==3) ok=ShowWindowAsync(h,action==1 ? 9 : 3);
        else if(restore.Attempts%2==1)
            ok=SetWindowPos(h,IntPtr.Zero,r.Left,r.Top,r.Width,r.Height,0x4014);
        else ok=MoveWindow(h,r.Left,r.Top,r.Width,r.Height,true);
        int error=Marshal.GetLastWin32Error();
        Log(log,"attempt="+restore.Attempts+" action="+action+" target="+Format(r)+" result="+ok+(ok?"":" error="+error));
    }
    public static void Wait(Process game,string mode)
    {
        string dir=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"TankTrouble");
        string path=Path.Combine(dir,"window-"+mode+".txt"),log=Path.ChangeExtension(path,"log");
        IntPtr previous=IntPtr.Zero;
        try {
            Directory.CreateDirectory(dir);
            try { File.WriteAllText(log,""); } catch(IOException) {} catch(UnauthorizedAccessException) {}
            try { previous=SetThreadDpiAwarenessContext(new IntPtr(-4)); }
            catch(EntryPointNotFoundException) {}
            if(game.Id==stagedPid) Prepare(game,launchState,log);
            Track(game,path,log);
        } catch(Exception e) {
            if(game.Id==stagedPid) RevealOnFailure(game);
            Log(log,e.ToString());
            game.WaitForExit();
        } finally {
            if(previous!=IntPtr.Zero) SetThreadDpiAwarenessContext(previous);
        }
    }
    static void Track(Process game,string path,string log)
    {
        int pid=game.Id;
        var state=pid==stagedPid ? launchState : State.Load(path);
        string saved=state.Encode(),pending=saved;
        Log(log,"pid="+pid+" saved="+saved);
        var timer=Stopwatch.StartNew();
        long changed=0,lastReport=-5000;
        IntPtr h=IntPtr.Zero;
        Restore restore=null;
        bool tracking=false;
        while(!game.WaitForExit(tracking ? 75 : 40)) {
            long now=timer.ElapsedMilliseconds;
            if(!Owned(h,pid) || !IsWindowVisible(h)) {
                var found=Find(pid);
                if(found==IntPtr.Zero) {
                    if(now-lastReport>=5000) { Log(log,"waiting for game window"); lastReport=now; }
                    continue;
                }
                if(h!=found) {
                    h=found;

                    tracking=false;
                    restore=null;
                    Log(log,"window="+h);
                }
            }
            Bounds b;
            if(IsIconic(h) || !Framed(h) || !GetWindowRect(h,out b) || !b.Valid) continue;
            bool zoom=IsZoomed(h);
            if(!tracking && state.Normal.Valid) {

                if(restore==null) {
                    var target=Target(state.Normal);
                    restore=new Restore(target,state.Maximized);
                    Log(log,"initial="+Format(b)+" target="+Format(target));
                }
                int action=restore.Poll(b,zoom,now);
                if(action!=0) Apply(h,pid,action,restore,log);
                if(restore.Failed) {
                    Log(log,"restore failed, retaining saved bounds. actual="+Format(b));
                    // Allow a later deliberate resize, but never store the failed startup size.
                    pending=Format(b)+",0";
                    tracking=true;
                    continue;
                }
                if(!restore.Verified) continue;
                Log(log,"verified="+Format(b)+" maximized="+zoom);
                tracking=true;
            }
            tracking=true;
            if(restore!=null && restore.Failed) {
                if(pending==Format(b)+",0" || zoom) continue;
                restore=null;
            }
            state.Observe(b,IsIconic(h),zoom,Framed(h));
            string current=state.Encode();
            if(current!=pending) { pending=current; changed=now; }
            if(current!=saved && now-changed>=230) {
                if(state.Save(path)) { saved=current; Log(log,"saved="+current); }
                else { Log(log,"save failed"); changed=now+1000; }
            }
        }
        if(state.Encode()!=saved) Log(log,"final="+state.Encode()+" saved="+state.Save(path));
        Log(log,"exit");
    }
}

