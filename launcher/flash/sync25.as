// GameTank queries lockedControl before reading the keyboard or changing its pose.
// Use that boundary also for the first live tank in human and native Laika modes.
function syncKeys25(t)
{
   return {forward:t.forward,backup:t.backup,left:t.turnLeft,right:t.turnRight,fire:t.fire,
      applied:t.modelAppliedControls,px:t.modelPoseX,py:t.modelPoseY,weapon:t.currentWeapon};
}
function syncWrite25(t,k)
{
   t.forward=k.forward;
   t.backup=k.backup;
   t.turnLeft=k.left;
   t.turnRight=k.right;
   t.fire=k.fire;
   t.modelAppliedControls=k.applied;
   t.modelPoseX=k.px;
   t.modelPoseY=k.py;
}
function syncApply25()
{
   var k=this.syncOrder25;
   if(k!=undefined && this.syncStamp25==_root.tacticsFrame && k.weapon==this.myTank.currentWeapon)
   {
      _root.syncWrite25(this.myTank,k);
      this.syncOrder25=undefined;
   }
   else
   {
      this.myTank.forward=this.myTank.backup=this.myTank.turnLeft=this.myTank.turnRight=this.myTank.fire=false;
   }
}
function syncPlan25(t,frame)
{
   var ai=t.AI;
   if(!t.alive || ai==undefined || ai.myMaze==undefined || ai.setInputToDoActions==undefined) { return; }
   var old=syncKeys25(t);
   ai.syncStamp25=frame.id;
   ai.syncOrder25=undefined;
   if(t.remoteControlling)
   {
      var obj=frame.remote[t.playerNumber];
      if(obj!=undefined && ai.botRemoteSteer!=undefined)
      {
         obj.syncStamp25=frame.id;
         obj.syncTurn25=_root.modelOpponent=="rust" && t.playerNumber==1 ? ai.modelRemoteTurn() : ai.botRemoteSteer(obj);
         syncWrite25(t,old);
      }
      return;
   }
   if(_root.syncLocked25(t,t.currentWeapon)) { return; }
   if(ai.syncInput25==undefined)
   {
      ai.syncGoal25=ai.makeDecisionsAndUpdateGoal;
      ai.syncInput25=ai.setInputToDoActions;
      ai.makeDecisionsAndUpdateGoal=function() { return false; };
      ai.setInputToDoActions=_root.syncApply25;
   }
   if(ai.syncGoal25()) { ai.decideActionsToAchieveGoal(); }
   ai.syncInput25();
   ai.syncOrder25=syncKeys25(t);
   syncWrite25(t,old);
}
function syncBegin25()
{
   var g=_root.game;
   var now=_root.tacticsFrame;
   if(_root.frozen || g.tank0==undefined || g.tank1==undefined || _root.TANKS!=2) { return; }
   var last=g.syncFrame25;
   if(last!=undefined && last.id==now && last.maze==_root.maze) { return; }
   var frame={id:now,maze:_root.maze,remote:[]};
   g.syncFrame25=frame;
   if(g.tank0.remoteControlling || g.tank1.remoteControlling)
   {
      for(var name in g)
      {
         if(name.indexOf("remote")==0 && g[name].owner!=undefined)
         {
            frame.remote[g[name].owner.playerNumber]=g[name];
         }
      }
   }
   var other=g.tank1.AI;
   if(_root.modelOpponent && other.modelConnected && g.tank1.alive &&
      (g.tank1.remoteControlling && _root.modelOpponent=="rust" || !_root.syncLocked25(g.tank1,g.tank1.currentWeapon)))
   {
      other.modelOffer25(other.botTick+1);
   }
   // Neither controller can see the other's uncommitted keys. No movement here.
   var first=now%2;
   syncPlan25(g["tank"+first],frame);
   syncPlan25(g["tank"+(1-first)],frame);
}
if(_root.localMatchMode!="replay" && _root.TANKS==2)
{
   var syncLocked25=lockedControl;
   lockedControl=function(owner,weapon)
   {
      _root.syncBegin25();
      return _root.syncLocked25(owner,weapon);
   };
}
