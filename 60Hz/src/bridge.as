// Snapshot only. No wait loop, no synchronous path search or AI fallback.
function hzTankRow(t)
{
   return [t._x,t._y,t._rotation,Number(t.alive),t.currentWeapon,t.bulletsFired,
      Number(t.triggerReleased),Number(_root.weaponReady(t,t.currentWeapon)),Number(t.hitSomething==true),
      t.minesLayed,Number(t.fragFired==true),t.currentEquipment,t.equipment.size,t.equipment.targetSize,t.equipment.hitCount,
      Number(t.remoteControlling==true),t.forwardSpeed,t.backUpSpeed,t.turnSpeed,t._xscale].join(",");
}
function hzObjects(layer,bg,rows)
{
   for(var name in layer)
   {
      var c=layer[name];
      if(typeof(c)!="movieclip") { continue; }
      if(name.indexOf("bullet")==0)
      {
         rows.push([name,0,c._x,c._y,0,c.x,c.y,c.xSpeed,c.ySpeed,c.lifetime,c.deadly,c.owner.playerNumber,1].join(","));
         continue;
      }
      if(name.indexOf("Smoke")>=0 || (name.indexOf("crate")!=0 && name.indexOf("laser")!=0 &&
         name.indexOf("mine-")!=0 && name.indexOf("deathRay")!=0 && name.indexOf("remote")!=0 &&
         name.indexOf("homing")!=0 && name.indexOf("frag")!=0 && name.indexOf("electricbullet")!=0 &&
         name.indexOf("gatling")!=0)) { continue; }
      var points=[];
      if(name.indexOf("deathRay")==0 && c.active)
      {
         for(var k=0;k<c.curvePoints.length;k++) { points.push(c.curvePoints[k].x+":"+c.curvePoints[k].y); }
      }
      rows.push([name,bg,c._x,c._y,c._rotation,c.x,c.y,c.xSpeed,c.ySpeed,c.lifetime,c.deadly,c.owner.playerNumber,
         Number(c.active==true),Number(c.landed==true),c.weapon,c.startuptime,Number(c.homing==true),Number(c.detonating==true),
         c.detonateCounter,c._alpha,c.warmup,c.spinSpeed,c.fireCounter,c.bulletsLeft,c.turnSpeed,points.join(";"),c._xscale,c._yscale].join(","));
   }
}
function hzWorld(scene)
{
   var rows=[hzTankRow(scene.tank0),hzTankRow(scene.tank1)];
   hzObjects(scene,0,rows);
   hzObjects(scene.mazebg,1,rows);
   return rows.join("|");
}
function hzSnapshot(remote)
{
   var scene=_root.game;
   var map="";
   var hull="";
   if(hzMaze!=myMaze)
   {
      var grid=[];
      for(var x=0;x<myMaze.length;x++)
      {
         var col=[];
         for(var y=0;y<myMaze[x].length;y++) { col.push(myMaze[x][y].slice(0,3).join("")); }
         grid.push(col.join(","));
      }
      map=grid.join(";");
      hzMaze=myMaze;
      hzWeapon=undefined;
      hzReply=undefined;
   }
   if(hzWeapon!=myTank.currentWeapon)
   {
      var coords=[];
      var all=myTank.hitPointsFront.concat(myTank.hitPointsRear,myTank.hitPointsLeft,myTank.hitPointsRight);
      for(var i=0;i<all.length;i++) { coords.push(all[i].x+","+all[i].y); }
      hull=coords.join(";");
      hzWeapon=myTank.currentWeapon;
   }
   var world=remote==3 ? hzWorld(scene) : hzFrame.world;
   var stamp="";
   if(remote==0 && hzGeneration==1)
   {
      stamp="b"+hzAccepted;
   }
   return [["AI",botTick,hzGeneration,myTank.playerNumber,_root.SCALE,_root.settingsMaxBullets,_root.localMatchMode,
      _root.localReplayCount,remote,hzDesired,myTank.modelAppliedControls,stamp,-1,0,(_root.league.recordGen1 ? "league" : (_root.rematch!=undefined ? "practice" : "")),(_root.league.recordGen1 ? _root.league.n+1 : 0),"live"].join(","),map,hull,world].join("|");
}
function hzExternal()
{
   var kind=modelKind();
   return kind=="hybrid" || kind=="night2" || kind=="rust";
}
function hzConnect()
{
   if(hzConnected || botTick<hzRetry || !_root.modelPort) { return; }
   hzRetry=botTick+90;
   if(hzLink!=undefined) { hzLink.close(); }
   var owner=this;
   var channel=new XMLSocket();
   hzLink=channel;
   channel.onConnect=function(ok)
   {
      if(owner.hzLink!=this) { return; }
      owner.hzConnected=ok;
      owner.hzMaze=owner.modelMap=owner.hzReply=undefined;
      if(ok && owner.hzFrame!=undefined && !owner.hzFrame.closed) { owner.hzSend(); }
   };
   channel.onClose=function()
   {
      if(owner.hzLink!=this) { return; }
      if(owner.hzConnected) { owner.hzRetry=owner.botTick+1; }
      owner.hzConnected=false;
      owner.hzReply=undefined;
   };
   channel.onData=function(text)
   {
      if(owner.hzLink!=this || owner.hzFrame.closed) { return; }
      var a=text.split(",");
      var tick=Number(a[0]);
      var mask=Number(a[1]);
      if(tick!=owner.botTick || (owner.hzReply!=undefined && owner.hzReply.id==tick) || !isFinite(mask) || mask!=Math.floor(mask)) { return; }
      if(owner.hzPolicy)
      {
         if(a.length!=2 || mask<0 || mask>31) { return; }
         owner.hzReply={id:tick,buttons:mask,weapon:owner.hzWeapon,remote:owner.hzMode,reason:owner.modelKind()};
      }
      else
      {
         if(a.length<5 || a[2]!=owner.hzWeapon || Number(a[3])!=owner.hzMode) { return; }
         if(owner.hzMode==1 ? Math.abs(mask)>1 : (mask<0 || mask>31)) { return; }
         owner.hzReply={id:tick,buttons:mask,weapon:a[2],remote:Number(a[3]),reason:a[5]};
      }
   };
   channel.connect("127.0.0.1",Number(_root.modelPort));
}
function hzOffer(frame)
{
   botTick=frame.id;
   hzFrame=frame;
   hzCurrent=undefined;
   hzPolicy=hzExternal();
   hzMode=myTank.remoteControlling ? 1 : 0;
   hzReply=undefined;
   if(!hzConnected) { hzConnect(); }
   else { hzSend(); }
}
function hzSend()
{
   if(hzSent==botTick || hzFrame.closed || !hzConnected) { return; }
   hzSent=botTick;
   if(hzPolicy)
   {
      hzWeapon=myTank.currentWeapon;
      hzLink.send(modelInput(botTick));
   }
   else { hzLink.send(hzSnapshot(hzMode)); }
}
// The first live actor closes the input window for both sides. A missed
// deadline only releases that actor's keys. Old commands never roll forward.
function hzBegin()
{
   var scene=_root.game;
   var frame=scene.hzSharedFrame;
   if(frame==undefined || frame.maze!=_root.maze || frame.time!=_root.tacticsFrame) { return false; }
   if(!frame.closed)
   {
      frame.closed=true;
      for(var i=0;i<2;i++)
      {
         var ai=scene["tank"+i].AI;
         if(ai.hzFrame!=frame) { continue; }
         ai.hzCurrent=ai.hzReply;
         if(ai.hzCurrent!=undefined && ai.hzCurrent.id==frame.id) { ai.hzLastOK=frame.id; }
      }
   }
   return true;
}
function hzPoll(remote)
{
   var reply=hzCurrent;
   if(reply==undefined || reply.id!=botTick || reply.remote!=remote || reply.weapon!=myTank.currentWeapon) { return 0; }
   if(remote==1 && hzPolicy) { return ((reply.buttons&8)!=0 ? 1 : 0)-((reply.buttons&4)!=0 ? 1 : 0); }
   if(remote==0 && (reply.buttons&16)!=0) { hzFired=botTick; }
   return reply.buttons;
}

// Native Laika uses frame counts for its look-ahead and goal duration.
if((_root.localMatchMode=="watch" || _root.league!=undefined) && this._name=="laikaController0")
{
   MAXTIMETODODGEBULLET=180;
   MAXTIMETODODGEGATLINGBULLET=180;
   MAXTIMETODODGEFRAGBOMBFRAGMENT=120;
   MAXCELLDISTTODODGEBULLET=180*_root.BULLETSPEED/50;
   MAXCELLDISTTODODGEGATLINGBULLET=180*_root.GATLINGSPEED/50;
   MAXCELLDISTTODODGEFRAGBOMBFRAGMENT=120*(_root.FRAGSPEED+4*25/60)/50;
   var hzNativeGoal=makeDecisionsAndUpdateGoal;
   var hzNativePath=checkPathForCollision;
   checkPathForCollision=function(x,y,vx,vy,steps,limit,life)
   {
      if(steps>1 && limit==12) { limit=29; }
      return hzNativePath(x,y,vx,vy,steps,limit,life);
   };
   // The native AI counts periods, priority decay, aggression recovery
   // and timed actions in 25 Hz decisions. Never run catch-up decisions.
   var nativeClock=-1;
   var hzNativeInput=setInputToDoActions;
   var hzNativeWeapon;
   var hzNativeApply=0;
   var hzNativeTick;
   hzNativeStep=function(tick)
   {
      hzNativeTick=tick;
      if(hzNativeWeapon!=myTank.currentWeapon) { hzNativeApply=0; }
      var held=modelControlMask(myTank);
      var clock=Math.floor((tick-1)*25/60);
      var advance=clock!=nativeClock;
      nativeClock=clock;
      if(advance && hzNativeGoal()) { decideActionsToAchieveGoal(); }
      // Position and heading are sampled every physical step. Hold timed
      // keys between native ticks without consuming extra delay/dist units.
      var command=myActionsForGoal[myActionsForGoal.length-1];
      if(advance || command.action=="turnTo" || command.action=="driveToPos" || command.action=="driveToField")
      {
         hzNativeInput();
      }
      else
      {
         hzNativeKeys(hzNativeApply);
      }
      hzNativeApply=modelControlMask(myTank);
      hzNativeWeapon=myTank.currentWeapon;
      hzNativeKeys(held);
   };
   hzNativeKeys=function(mask)
   {
      myTank.forward=(mask&1)!=0;
      myTank.backup=(mask&2)!=0;
      myTank.turnLeft=(mask&4)!=0;
      myTank.turnRight=(mask&8)!=0;
      myTank.fire=(mask&16)!=0;
   };
   makeDecisionsAndUpdateGoal=function() { return false; };
   setInputToDoActions=function()
   {
      hzBegin();
      myTank.modelPoseX=myTank._x;
      myTank.modelPoseY=myTank._y;
      hzNativeKeys(hzNativeTick==_root.game.hzSharedFrame.id && hzNativeWeapon==myTank.currentWeapon ? hzNativeApply : 0);
      myTank.modelAppliedControls=modelControlMask(myTank);
   };
}
var hzDesired=0;
function hzRemote(missile)
{
   return hzBegin() ? hzPoll(1) : 0;
}
if(((_root.localMatchMode=="human" || _root.localMatchMode=="watch") && this._name=="laikaController1") ||
   (_root.localMatchMode=="self" && (this._name=="localAIController0" || this._name=="localAIController1")))
{
   if(_root.modelOpponent=="dot" && this._name=="localAIController1") { hzGeneration=2; }
   var hzFrame;
   var hzCurrent;
   var hzSent=-1;
   var hzLink;
   var hzReply;
   var hzPolicy;
   var hzMode;
   var hzConnected=false;
   var hzRetry=0;
   var hzMaze;
   var hzWeapon;
   var hzFired=-1;
   var hzAccepted=-1;
   var hzLastOK=-1;
   var botTick=0;
   var modelMap;
   onUnload=function()
   {
      if(hzLink!=undefined) { hzLink.close(); }
   };
   botRemoteSteer=hzRemote;
   makeDecisionsAndUpdateGoal=function() { return false; };
   setInputToDoActions=function()
   {
      var mask=myTank.alive && myMaze!=undefined && hzBegin() ? hzPoll(0) : 0;
      myTank.modelPoseX=myTank._x;
      myTank.modelPoseY=myTank._y;
      myTank.forward=(mask&1)!=0;
      myTank.backup=(mask&2)!=0;
      myTank.turnLeft=(mask&4)!=0;
      myTank.turnRight=(mask&8)!=0;
      myTank.fire=(mask&16)!=0;
      myTank.modelAppliedControls=mask;
   };
   hzConnect();
}

