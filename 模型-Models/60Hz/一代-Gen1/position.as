// The last slot cannot be recovered until a projectile disappears. Require a
// central intersection even if the target brakes during the input delay.
function botFinalSlot(enemy,action)
{
   var pose=botDrivePose(botCurrentPose(),action.move,action.turn);
   if(!enemy.alive || pose.blocked || !_root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y)) { return false; }
   var s=_root.SCALE;
   var fast=botEnemyPaceTrack(enemy,14,1);
   var slow=botEnemyPaceTrack(enemy,14,0.25);
   for(var t=1;t<=12;t++)
   {
      var d=s*(4.5/16+t*_root.BULLETSPEED/50);
      var x=pose.x+pose.cos*d;
      var y=pose.y+pose.sin*d;
      var ax=x-fast[t+2].x;
      var ay=y-fast[t+2].y;
      var bx=x-slow[t+1].x;
      var by=y-slow[t+1].y;
      if(Math.max(ax*ax+ay*ay,bx*bx+by*by)<s*s*0.0225) { return true; }
   }
   return false;
}

// Penalize loss of turning room before the hull reaches a wall. A single
// successful turn step is not enough to leave a narrow corner.
function botEdgeCost(p)
{
   var s=_root.SCALE;
   var limit=Math.floor(s/16)+0.32*s;
   var cx=Math.round(p.x/s);
   var cy=Math.round(p.y/s);
   var wx=Math.floor(cx*s);
   var wy=Math.floor(cy*s);
   var a=limit-Math.abs(p.x-wx);
   var b=limit-Math.abs(p.y-wy);
   if(a<=0 || !botGridWall(wx,p.y,s)) { a=0; }
   if(b<=0 || !botGridWall(p.x,wy,s)) { b=0; }
   return (a+b+2*Math.min(a,b))/s;
}
function botPositionGuard(enemy,action,standing)
{
   if(myTank.currentWeapon!="bullet" || action.fire || action.pocket!=undefined || botPocketCommands.length>0) { return action; }
   var here=botCurrentPose();
   var s=_root.SCALE;
   var gap=Math.sqrt((enemy._x-here.x)*(enemy._x-here.x)+(enemy._y-here.y)*(enemy._y-here.y))/s;
   var finalSlot=myTank.bulletsFired==_root.settingsMaxBullets-1;
   var empty=enemy.alive && gap<1.45 && (myTank.bulletsFired>=_root.settingsMaxBullets || finalSlot && (gap<0.88 || botDecision=="reserve" && !botSettledLine(enemy,here))) &&
      _root.weaponReady(enemy,enemy.currentWeapon) && _root.tacticsLine(here.x,here.y,enemy._x,enemy._y);
   var edge=botEdgeCost(here);
   var next=botDrivePose(here,action.move,action.turn);
   var trapped=edge>0.001 && (next.blocked || botEdgeCost(next)>=edge-0.0001);
   var stalled=action.move==0 && action.turn==0 && standing<1.06;
   if(!empty && !trapped && !stalled) { return action; }
   // Turning at a corner is progress on a pickup route even if wall
   // clearance stays constant for the duration of the turn.
   if(!empty && !next.blocked && !botJam && !myTank.hitSomething &&
      botDecision=="pickup" && botPickupCrate!=undefined && botPickupCrate.weapon=="laser" &&
      (action.turn!=0 || action.move!=0) && standing>=1.65) { return action; }
   if(botLane!=undefined && !next.blocked && botLane.index<botLane.commands.length) { return action; }
   if(!empty && edge>0.06 && (trapped || stalled))
   {
      var escape=botWallExit(here,standing);
      if(escape!=undefined) { return escape; }
   }
   var best,high=-Infinity;
   var predicted=botEnemyTrack(enemy,10)[10];
   var originalScore=-Infinity;
   var originalMargin=0;
   for(var m=-1;m<=1;m++)
   {
      for(var r=-1;r<=1;r++)
      {
         var same=m==action.move && r==action.turn;
         var pose=here;
         var margin=9;
         var moved=0;
         for(var i=1;i<=24;i++)
         {
            var step=botDrivePose(pose,m,i<=5 ? r : 0);
            if(step.blocked && i==1) { margin=0; break; }
            if(!step.blocked) { pose=step; if(m!=0) { moved++; } }
            margin=Math.min(margin,botManeuverMargin(botTracks,i,pose));
            if(i==10) { var end=pose; }
         }
         if(margin<=0) { continue; }
         var dx=(end.x-predicted.x)/s,dy=(end.y-predicted.y)/s;
         var distance=Math.sqrt(dx*dx+dy*dy);
         var score=2*Math.min(1.6,margin)-12*botEdgeCost(end);
         if(empty)
         {
            score+=6*Math.min(finalSlot ? 0.85 : 1.5,distance);
            if(finalSlot)
            {
               var bearing=botBearing(-dx,-dy);
               score-=Math.abs(botDifference(bearing,end.angle*180/Math.PI+90))*0.011;
            }
         }
         if(!botHasPivot(end)) { score-=0.48; }
         if(m!=0 && moved<5) { score-=0.25; }
         if(same) { originalScore=score; originalMargin=margin; }
         if(margin<1.1 && !stalled) { continue; }
         if(score>high)
         {
            var candidate={move:m,turn:r,fire:false};
            if(botGuardCrates(enemy,candidate,standing,true)!=candidate) { continue; }
            high=score;
            best=candidate;
            best.margin=margin;
         }
      }
   }
   if(best==undefined || high<originalScore+0.17 || best.margin<Math.min(1.1,originalMargin) ||
      (best.move==action.move && best.turn==action.turn)) { return action; }
   if(botDecision=="evade" && botManeuver.length>=11 &&
      botCheckManeuver(botTracks,[action].concat(botManeuver.slice(0,23)))>=1.1 &&
      botSafety(botTracks,best.move,best.turn,5,24)<1.1) { return action; }
   botManeuver=[];
   botDecision=empty ? "disengage" : "clear-wall";
   return best;
}

// Next to a wall the first turn may fit, while the second needs several
// straight steps to clear the rear of the hull. Keep those steps together.
function botWallExit(start,standing)
{
   var best;
   var high=-Infinity;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn+=2)
      {
         for(var wait=0;wait<=6;wait+=3)
         {
            var pose=start;
            var path=[];
            var minimum=9;
            var changes=0;
            for(var i=1;i<=30;i++)
            {
               var steer=i>wait && changes<10 ? turn : 0;
               var next=botDrivePose(pose,move,steer);
               if(next.blocked && steer!=0) { steer=0; next=botDrivePose(pose,move,0); }
               if(next.blocked) { break; }
               if(steer!=0) { changes++; }
               minimum=Math.min(minimum,botManeuverMargin(botTracks,i,next));
               if(minimum<1.12) { break; }
               path.push({move:move,turn:steer,fire:false});
               pose=next;
               if(i<10 || changes<2) { continue; }
               var cost=botEdgeCost(pose);
               if(cost>0.012 || !botHasPivot(pose)) { continue; }
               if((botLane!=undefined || _root.aliveCount<2) && botRays.length>0 && move*botAppliedMove<0 && botLaneHit(botRays,pose,i+1,Math.max(60,i+36),1.32)) { continue; }
               var score=Math.min(2.3,minimum)-i*0.025-0.1*botControlCost(move,turn);
               if(score>high && botGuardCrates(_root.game["tank"+(1-myTank.playerNumber)],path[0],standing,true)==path[0])
               {
                  high=score;
                  best=path;
               }
               break;
            }
         }
      }
   }
   if(best==undefined) { return undefined; }
   botManeuver=[];
   botPocketCommands=best.slice(1,9);
   botDecision="wall-exit";
   return best[0];
}
