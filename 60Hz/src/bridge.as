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
   return [["AI",botTick,hzGeneration,myTank.playerNumber,_root.SCALE,_root.settingsMaxBullets,_root.localMatchMode,
      _root.localReplayCount,remote,hzDesired,myTank.modelAppliedControls,modelCurrent.tick,hzVeto,hzQueued].join(","),map,hull,world].join("|");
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
      owner.hzMaze=undefined;
      owner.hzReply=undefined;
   };
   channel.onClose=function()
   {
      if(owner.hzLink==this) { if(owner.hzConnected) { owner.hzRetry=owner.botTick+1; } owner.hzConnected=false; owner.hzReply=undefined; }
   };
   channel.onData=function(text)
   {
      if(owner.hzLink!=this) { return; }
      var a=text.split(",");
      var tick=Number(a[0]);
      if(a.length>=5 && tick<=owner.botTick && (owner.hzReply==undefined || tick>owner.hzReply.id))
      {
         owner.hzReply={id:tick,buttons:Number(a[1]),weapon:a[2],remote:Number(a[3]),angle:Number(a[4]),reason:a[5]};
      }
   };
   channel.connect("127.0.0.1",Number(_root.modelPort));
}
// First controller in the simulation step opens the frame for both players.
// Latch replies before sending either request. Nothing waits for a worker.
function hzBegin()
{
   var scene=_root.game;
   var now=_root.tacticsFrame;
   var frame=scene.hzSharedFrame;
   if(frame!=undefined && frame.time==now && frame.maze==_root.maze) { return; }
   var same=frame!=undefined && frame.maze==_root.maze;
   var tick=same ? frame.id+Math.max(1,now-frame.time) : 1;
   frame={time:now,id:tick,maze:_root.maze};
   scene.hzSharedFrame=frame;
   var dual=_root.localMatchMode=="self";
   var first=dual ? 0 : 1;
   for(var i=first;i<2;i++)
   {
      var ai=scene["tank"+i].AI;
      if(ai.hzSend==undefined) { continue; }
      ai.botTick=tick;
      ai.hzFrame=frame;
      ai.hzCurrent=ai.hzReply;
      ai.hzQueued=0;
      if(ai.hzCurrent!=undefined && ai.hzCurrent.remote==0 && ai.hzCurrent.weapon==ai.myTank.currentWeapon &&
         tick>ai.hzCurrent.id && tick-ai.hzCurrent.id<=3)
      {
         ai.hzQueued=ai.hzCurrent.buttons&15;
      }
      ai.modelCurrent=ai.modelReply;
   }
   frame.world=hzWorld(scene);
   frame.centers=[{x:scene.tank0._x,y:scene.tank0._y},{x:scene.tank1._x,y:scene.tank1._y}];
   if(_root.localMatchMode=="watch")
   {
      // Whichever actor is processed first opens the same pre-movement frame.
      var nativeTank=scene.tank0;
      var rival=scene.tank1.AI;
      if(scene.tank1.alive && rival.myMaze!=undefined)
      {
         rival.hzSend(scene.tank1.remoteControlling ? 1 : 0);
      }
      if(nativeTank.alive && nativeTank.AI.hzNativeStep!=undefined && nativeTank.AI.myMaze!=undefined)
      {
         nativeTank.AI.hzNativeStep(tick);
      }
   }
   var other=scene.tank1.AI;
   if(dual && _root.modelOpponent && other.modelConnected)
   {
      other.modelHistory[tick%4]={tick:tick,weapon:scene.tank1.currentWeapon,remote:scene.tank1.remoteControlling==true,
         normal:scene.tank0.currentWeapon=="bullet" && scene.tank1.currentWeapon=="bullet" && scene.tank0.alive};
      frame.external=other.modelInput(tick);
   }
   if(dual && _root.modelOpponent && scene.tank0.alive && scene.tank0.AI.myMaze!=undefined)
   {
      scene.tank0.AI.hzSend(scene.tank0.remoteControlling ? 1 : 0);
   }
   if(dual && !_root.modelOpponent)
   {
      // Alternate send order to avoid a systematic scheduling advantage.
      for(var k=0;k<2;k++)
      {
         var tank=scene["tank"+((tick+k)%2)];
         if(tank.alive && tank.AI.hzFrame==frame && tank.AI.myMaze!=undefined)
         {
            tank.AI.hzSend(tank.remoteControlling ? 1 : 0);
         }
      }
   }
}
function hzSend(remote)
{
   if(hzSent==botTick) { return; }
   hzSent=botTick;
   if(!hzConnected) { hzConnect(); return; }
   hzLink.send(hzSnapshot(remote));
}
function hzPoll(remote)
{
   hzSend(remote);
   var reply=hzCurrent;
   if(reply==undefined || reply.remote!=remote || reply.weapon!=myTank.currentWeapon) { return 0; }
   var age=botTick-reply.id;
   if(age>3 || age<1) { return 0; }
   if(remote==1) { return Math.min(1,Math.max(-1,reply.buttons)); }
   var mask=reply.buttons;
   if(mask<0 || mask>31) { return 0; }
   if((mask&16)!=0 && hzGeneration==1 && remote==0)
   {
      if(age>2 || hzFired==reply.id) { return mask&15; }
      hzFired=reply.id;
      // A second frag trigger detonates an existing object. It has no new launch heading.
      if(reply.weapon=="frag" && myTank.fragFired) { return mask; }
      // The worker evaluates firing after one movement step. Do not repeat a completed turn.
      var turn=((mask&8)!=0 ? 1 : 0)-((mask&4)!=0 ? 1 : 0);
      hzAim=reply.angle+turn*myTank.turnSpeed;
      var delta=(hzAim-myTank._rotation+540)%360-180;
      // Rebase the requested heading on the current pose. Only use legal key inputs.
      if(Math.abs(delta)<0.0001) { mask=mask&19; }
      else if(Math.abs(Math.abs(delta)-myTank.turnSpeed)<0.0001)
      {
         mask=(mask&19) | (delta>0 ? 8 : 4);
      }
      hzAimTick=botTick;
      return mask;
   }
   if(age>2 || hzFired==reply.id || Math.abs((myTank._rotation-reply.angle+540)%360-180)>6)
   {
      mask=mask & 15;
   }
   if((mask&16)!=0) { hzFired=reply.id; }
   return mask;
}
// Native Laika uses frame counts for its look-ahead and goal duration.
if(_root.localMatchMode=="watch" && this._name=="laikaController0")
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
   myGoal.period=Math.round(myGoal.period*2.4);
   var hzNativeInput=setInputToDoActions;
   var hzNativeNext;
   var hzNativeApply=0;
   var hzNativeTick;
   hzNativeStep=function(tick)
   {
      hzNativeTick=tick;
      hzNativeApply=0;
      if(hzNativeNext.tick==tick-1 && hzNativeNext.weapon==myTank.currentWeapon) { hzNativeApply=hzNativeNext.mask; }
      var held=modelControlMask(myTank);
      var prior=myGoal;
      var result=hzNativeGoal();
      if(myGoal!=prior && myGoal.period>0) { myGoal.period=Math.round(myGoal.period*2.4); }
      if(result) { decideActionsToAchieveGoal(); }
      hzNativeInput();
      hzNativeNext={tick:tick,mask:modelControlMask(myTank),weapon:myTank.currentWeapon};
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
      hzNativeKeys(hzNativeTick==_root.game.hzSharedFrame.id ? hzNativeApply : 0);
   };
}
var hzDesired=0;
function modelWallControls(buttons)
{
   hzDesired=buttons;
   return hzPoll(2);
}
function hzRemote(missile)
{
   hzBegin();
   return hzPoll(1);
}
if(((_root.localMatchMode=="human" || _root.localMatchMode=="watch") && this._name=="laikaController1") ||
   (_root.localMatchMode=="self" && (this._name=="localAIController0" || this._name=="localAIController1")))
{
   var hzQueued=0;
   var hzFrame;
   var hzCurrent;
   var hzSent=-1;
   var modelCurrent;
   var hzLink;
   var hzReply;
   var hzConnected=false;
   var hzRetry=0;
   var hzMaze;
   var hzWeapon;
   var hzFired=-1;
   var hzVeto=-1;
   var hzAim;
   var hzAimTick=-1;
   var botTick=0;
   var modelConnectTick=0;
   var modelConnected=false;
   var modelSocket;
   var modelReply;
   var modelHistory=[];
   var modelWallWeapon;
   var modelMap;
   var modelFireTick;
   var modelRecoveryUntil=0;
   var botTracks=[];
   onUnload=function()
   {
      if(hzLink!=undefined) { hzLink.close(); }
      if(modelSocket!=undefined) { modelSocket.close(); }
   };
   botRemoteSteer=hzRemote;
   makeDecisionsAndUpdateGoal=function() { return false; };
   setInputToDoActions=function()
   {
      myTank.forward=myTank.backup=myTank.turnLeft=myTank.turnRight=myTank.fire=false;
      if(!myTank.alive || myMaze==undefined) { return; }
      hzBegin();
      if(_root.modelOpponent)
      {
         myTank.modelPoseX=myTank._x;
         myTank.modelPoseY=myTank._y;
         if(applyExternalModel()) { myTank.modelAppliedControls=modelControlMask(myTank); return; }
      }
      var mask=hzPoll(0);
      myTank.forward=(mask&1)!=0;
      myTank.backup=(mask&2)!=0;
      myTank.turnLeft=(mask&4)!=0;
      myTank.turnRight=(mask&8)!=0;
      myTank.fire=(mask&16)!=0 && (myTank.triggerReleased || myTank.currentWeapon=="gatling");
      if(_root.modelOpponent) { myTank.modelAppliedControls=modelControlMask(myTank); }
   };
}
