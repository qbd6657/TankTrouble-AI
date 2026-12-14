function modelEncode(value)
{
   if(typeof value=="number") { return isFinite(value) ? String(value) : "0"; }
   if(typeof value=="boolean") { return value ? "1" : "0"; }
   if(typeof value=="string") { return '"'+value+'"'; }
   if(value instanceof Array)
   {
      var cells=[];
      for(var i=0;i<value.length;i++) { cells.push(modelEncode(value[i])); }
      return "["+cells.join(",")+"]";
   }
   return "null";
}

function modelControlMask(tank)
{
   return (tank.forward ? 1 : 0) | (tank.backup ? 2 : 0) | (tank.turnLeft ? 4 : 0) |
      (tank.turnRight ? 8 : 0) | (tank.fire ? 16 : 0);
}

function modelTank(tank, buttons)
{
   if(tank.hitSomething)
   {
      buttons|=32;
      var angle=(tank._rotation-90)*Math.PI/180;
      var lateral=(tank._y-tank.modelPoseY)*Math.cos(angle)-(tank._x-tank.modelPoseX)*Math.sin(angle);
      // The original Flash tank exposes contact; infer actual lateral wall slide from the applied step.
      if(_root.settingsUseSmoothCollision && Math.abs(lateral)>0.005*_root.SCALE) { buttons|=64; }
   }
   return [tank._x,tank._y,tank._rotation,tank.forwardSpeed*2.4,tank.backUpSpeed*2.4,tank.turnSpeed*2.4,tank._xscale,
      tank.bulletsFired,tank.triggerReleased,tank.alive,tank.currentWeapon,tank.minesLayed,_root.lockedControl(tank,tank.currentWeapon),
      tank.currentWeapon=="gatling" && !tank.gatlingReady,buttons,tank.currentEquipment,
      tank.equipment.size*_root.SCALE/100,tank.equipment.targetSize,tank.equipment.charging,
      tank.currentEquipment=="elToro" && !tank.elToroReady];
}

function modelReadItems(layer, ox, oy, crates, items)
{
   for(var name in layer)
   {
      var clip=layer[name];
      if(typeof clip!="movieclip") { continue; }
      if(name.indexOf("crate")==0 && clip.weapon!=undefined)
      {
         crates.push([clip._x+ox,clip._y+oy,clip.weapon,clip.landed]);
         continue;
      }
      var kind=_root.replayProjectileSymbol(name);
      if(name.indexOf("gatling")==0 && clip.bulletsLeft!=undefined) { kind="gatlingState"; }
      if(kind=="bullet" || (kind=="" && name.indexOf("laser")!=0 && name.indexOf("deathRay")!=0)) { continue; }
      var beam=[];
      if(kind=="") 
      {
         kind=name.indexOf("deathRay")==0 ? "deathRay" : "laser";
         var points=kind=="deathRay" ? clip.curvePoints : clip.linePoints;
         for(var i=0;i<points.length;i++) { beam.push([points[i].x+clip._x+ox,points[i].y+clip._y+oy]); }
      }
      if(kind=="homingbullet") { kind="homing"; }
      if(kind=="rCMissile") { kind="remote"; }
      var trackTarget=kind=="homing" && clip.target!=undefined ? clip.target.playerNumber : -1;
      var vx=clip.xSpeed;
      var vy=clip.ySpeed;
      var steps=(kind=="remote" ? _root.REMOTEHITCHECKINTERVALS :
         (kind=="homing" ? _root.HOMINGHITCHECKINTERVALS :
         (kind=="gatlingBullet" ? _root.GATLINGHITCHECKINTERVALS :
         (kind=="mine" ? _root.MINEHITCHECKINTERVALS : _root.BULLETHITCHECKINTERVALS))));
      items.push([kind,clip.owner==undefined ? -1 : clip.owner.playerNumber,clip._x+ox,clip._y+oy,clip._rotation,vx*steps*2.4,vy*steps*2.4,
         clip.lifetime/2.4,kind=="deathRay" || kind=="fragbombfragment" ? clip.active : clip.deadly==0,clip.landed,clip._alpha,
         clip.detonating,clip.detonateCounter/2.4,beam,trackTarget,kind=="homing" ? clip.homing : clip.active,
         kind=="gatlingState" ? Math.max(0,_root.GATLINGSPINSPEED-clip.spinSpeed) : 0,clip.bulletsLeft]);
   }
}

function modelInput(tick)
{
   var game=_root.game;
   var bullets=[];
   for(var name in game)
   {
      var b=game[name];
      if(name.indexOf("bullet")==0 && typeof b=="movieclip" && b.owner!=undefined && b.lifetime>0)
      {
         bullets.push([Number(name.substr(6)),b.owner.playerNumber,b.x,b.y,b.xSpeed*3*2.4/7,b.ySpeed*3*2.4/7,b.lifetime/2.4,b.deadly/2.4,b.hitOnXInvert!=undefined || b.hitOnYInvert!=undefined]);
      }
   }
   var crates=[];
   var items=[];
   if(_root.modelOpponent=="rust")
   {
      modelReadItems(game,0,0,crates,items);
      modelReadItems(game.mazebg,game.mazebg._x,game.mazebg._y,crates,items);
   }
   var maze=modelMap==myMaze ? null : myMaze;
   modelMap=myMaze;
   var wall=null;
   if(_root.modelOpponent!="rust")
   {
      // Independent cache for the policy socket and the special-item fallback.
      var savedMap=hzMaze;
      var savedWeapon=hzWeapon;
      var savedReply=hzReply;
      hzMaze=maze==null ? modelMap : undefined;
      hzWeapon=maze==null ? modelWallWeapon : undefined;
      wall=hzSnapshot(2);
      modelWallWeapon=hzWeapon;
      hzMaze=savedMap;
      hzWeapon=savedWeapon;
      hzReply=savedReply;
   }
   return modelEncode([tick,_root.modelOpponent,_root.SCALE,_root.settingsMaxBullets,maze,
      [modelTank(game.tank0,game.tank0.modelAppliedControls),modelTank(game.tank1,game.tank1.modelAppliedControls)],bullets,crates,items,wall]);
}

function modelStatus(message)
{
   if(_root.modelStatus._parent==undefined)
   {
      _root.createTextField("modelStatus",_root.getNextHighestDepth(),8,3,228,20);
      _root.modelStatus.selectable=false;
      _root.modelStatus.setNewTextFormat(new TextFormat("Microsoft YaHei",11,0x202020,true));
   }
   if(_root.modelStatus.text!=message) { _root.modelStatus.text=message; }
   _root.modelStatus._visible=message!="";
}
function modelDriveClearance(tracks, pose, move, turn)
{
   var clearance=9;
   for(var i=1;i<=5;i++)
   {
      var next=botDrivePose(pose,move,i<=2 ? turn : 0);
      if(!next.blocked) { pose=next; }
      clearance=Math.min(clearance,botManeuverMargin(tracks,i,pose));
   }
   return clearance;
}

function modelWallControls(buttons)
{
   var pose=botCurrentPose();
   var move=(buttons&1) ? 1 : ((buttons&2) ? -1 : 0);
   var turn=(buttons&8) ? 1 : ((buttons&4) ? -1 : 0);
   var priorMove=(myTank.modelAppliedControls&3)!=0;
   var stalled=priorMove && modelPriorX==pose.x && modelPriorY==pose.y;
   modelPriorX=pose.x;
   modelPriorY=pose.y;
   var requested=botDrivePose(pose,move,turn);
   if(!requested.blocked && !(move!=0 && stalled && myTank.hitSomething) &&
      !(modelRecoveryUntil>=botTick && !botHasPivot(pose))) { return buttons; }

   var tracks=botThreats();
   var baseline=modelDriveClearance(tracks,pose,move,turn);
   var best=buttons;
   var bestScore=-Infinity;
   var recovery;
   for(var m=-1;m<=1;m++)
   {
      for(var r=-1;r<=1;r++)
      {
         if(m==0 && r==0 || stalled && m==move && r==turn || !botRouteClear(pose,m,r)) { continue; }
         var end=botDrivePose(pose,m,r);
         var margin=modelDriveClearance(tracks,pose,m,r);
         if(margin<Math.min(1.45,baseline)) { continue; }
         var score=1.25*botHasPivot(end)+0.38*(m!=0)+0.40*(r==turn)+0.30*(m==move);
         score+=0.4*Math.min(2,margin);
         if(modelRecoveryUntil>=botTick && modelRecoveryMove==m && modelRecoveryTurn==r) { score+=0.72; }
         if(score>bestScore)
         {
            bestScore=score;
            best=(m==1 ? 1 : (m==-1 ? 2 : 0)) | (r==1 ? 8 : (r==-1 ? 4 : 0));
            recovery={move:m,turn:r};
         }
      }
   }
   if(bestScore==-Infinity) { return buttons; }
   modelRecoveryMove=recovery.move;
   modelRecoveryTurn=recovery.turn;
   modelRecoveryUntil=botTick+2;
   return best;
}

function applyExternalModel()
{
   if(_root.modelOpponent=="" || _root.modelOpponent==undefined || myTank.playerNumber!=1 || _root.localMatchMode!="self") { return false; }
   var port=Number(_root.modelPort);
   if(!port || port<1024) { modelStatus("模型服务未启动"); return true; }
   if(modelSocket==undefined || !modelConnected && botTick-modelConnectTick>75)
   {
      if(modelSocket!=undefined) { modelSocket.close(); }
      modelConnected=false;
      modelMap=undefined;
      modelConnectTick=botTick;
      modelSocket=new XMLSocket();
      var controller=this;
      modelSocket.onConnect=function(ok) { if(controller.modelSocket==this) { controller.modelConnected=ok; } };
      modelSocket.onClose=function() { if(controller.modelSocket==this) { controller.modelConnected=false; controller.modelReply=undefined; controller.modelConnectTick=controller.botTick-75; } };
      modelSocket.onData=function(payload)
      {
         if(controller.modelSocket!=this) { return; }
         var values=payload.split(",");
         var tick=Number(values[0]);
         var buttons=Number(values[1]);
         if(values.length==2 && tick<=controller.botTick && (controller.modelReply==undefined || tick>controller.modelReply.tick) && buttons>=0 && buttons<32)
         {
            controller.modelReply={tick:tick,buttons:buttons};
         }
      };
      modelSocket.connect("127.0.0.1",port);
   }
   if(!modelConnected) { modelStatus("正在连接本地模型"); return true; }
   if(hzFrame.external==undefined) { return true; }
   modelSocket.send(hzFrame.external);
   // The two trained policies only take over normal-cannon play.
   if(_root.modelOpponent!="rust" &&
      (myTank.currentWeapon!="bullet" || _root.game.tank0.currentWeapon!="bullet" || !_root.game.tank0.alive))
   {
      modelStatus(_root.game.tank0.alive ? "特殊武器阶段：一代规则" : "");
      return false;
   }
   if(modelCurrent==undefined || botTick-modelCurrent.tick>3 || botTick<=modelCurrent.tick)
   {
      modelStatus("等待本地模型应答");
      return true;
   }
   var origin=modelHistory[modelCurrent.tick%4];
   if(origin.tick!=modelCurrent.tick || origin.weapon!=myTank.currentWeapon ||
      origin.remote!=(myTank.remoteControlling==true) || (_root.modelOpponent!="rust" && !origin.normal))
   {
      return true;
   }
   modelStatus("");
   var buttons=modelCurrent.buttons;
   myTank.forward=(buttons&1)!=0;
   myTank.backup=(buttons&2)!=0;
   myTank.turnLeft=(buttons&4)!=0;
   myTank.turnRight=(buttons&8)!=0;
   var freshShot=modelFireTick!=modelCurrent.tick;
   myTank.fire=botTick-modelCurrent.tick<=2 && (buttons&16)!=0 && (freshShot && myTank.triggerReleased ||
       myTank.currentWeapon=="gatling" && !myTank.gatlingReady);
   if(myTank.fire) { modelFireTick=modelCurrent.tick; }
   return true;
}

function modelRemoteTurn()
{
   // The tank stops ticking its AI while the native remote missile owns the controls.
   hzBegin();
   applyExternalModel();
   var reply=modelCurrent;
   if(reply==undefined || botTick-reply.tick>3 || botTick<=reply.tick) { return 0; }
   var origin=modelHistory[reply.tick%4];
   if(origin.tick!=reply.tick || !origin.remote) { return 0; }
   return ((reply.buttons&8)!=0 ? 1 : 0)-((reply.buttons&4)!=0 ? 1 : 0);
}
