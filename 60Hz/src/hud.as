function tacticsUpdateHud()
{
   var hud=_root.tacticsHud;
   if(!hud || !_root.game.tank0 || !_root.game.tank1 || _root.settingsPanelRequested || !_root.modelPort) { return; }
   if(hud.connected)
   {
      hud.link.send(hzSnapshot(3));
      return;
   }
   if(hud.retry>_root.tacticsFrame) { return; }
   hud.retry=_root.tacticsFrame+90;
   if(hud.link!=undefined) { hud.link.close(); }
   var link=hud.link=new XMLSocket();
   hud.onUnload=function() { this.link.close(); };
   link.onConnect=function(ok)
   {
      if(hud.link!=this) { return; }
      hud.connected=ok;
      _root.hzMaze=undefined;
   };
   link.onClose=function() { if(hud.link==this) { hud.connected=false; } };
   link.onData=function(text)
   {
      var a=text.split(",");
      if(hud!=_root.tacticsHud || hud.link!=this || a.length!=5 || _root.tacticsFrame-Number(a[0])>24) { return; }
      tacticsSetMeter(hud.left,Number(a[1]),Number(a[2]));
      tacticsSetMeter(hud.right,Number(a[3]),Number(a[4]));
   };
   link.connect("127.0.0.1",Number(_root.modelPort));
}
