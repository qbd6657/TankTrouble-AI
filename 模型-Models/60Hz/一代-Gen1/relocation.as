// Follow the branch up to its next junction. A long blind branch ties up
// the hull for the entire return trip even if its first cell has two exits.
function botBranchDepth(from,cell)
{
   var prev=from,cur=cell;
   for(var depth=1;depth<=6;depth++)
   {
      var out=_root.tacticsExits(myMaze,cur.x,cur.y);
      if(out.length<2) { return depth; }
      if(out.length>2) { break; }
      var dest=out[0].x==prev.x && out[0].y==prev.y ? out[1] : out[0];
      prev=cur;
      cur=dest;
   }
   return 0;
}

// Time for the opponent to cover a mouth compared with our drive back.
// Estimate travel around intervening walls from the maze distances.
function botSealRisk(enemy,x,y,escape)
{
   if(!enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet") { return 0; }
   var s=_root.SCALE,dx=x-enemy._x,dy=y-enemy._y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap>3.2) { return 0; }
   var turn=Math.abs(botDifference(botBearing(dx,dy),enemy._rotation))/enemy.turnSpeed;
   var flight=Math.max(0,gap-0.42)*50/_root.BULLETSPEED;
   var travel=0;
   if(!botSightClear(enemy._x,enemy._y,x,y))
   {
      var start=_root.tacticsCell(myMaze,enemy._x,enemy._y);
      var end=_root.tacticsCell(myMaze,x,y);
      var hops=_root.distancesForMaze[start.x][start.y][end.x][end.y];
      travel=Math.max(0.5,hops-1)*s/enemy.forwardSpeed;
   }
   return Math.max(0,Math.min(1,(escape+18-Math.max(turn,travel)-flight)/30));
}

function botRelocationCost(cell, enemy)
{
   var s=_root.SCALE;
   var x=(cell.x+0.5)*s;
   var y=(cell.y+0.5)*s;
   var destination=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var map=_root.distancesForMaze[destination.x][destination.y];
   var lower=map==undefined ? 0 : map[cell.x][cell.y];
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y).length;
   var heading=botBearing(x-myTank._x,y-myTank._y);
   var line=_root.tacticsLine(x,y,enemy._x,enemy._y);
   var cost=3.2*botPocketCost(enemy,x,y)+4.8*botBlindRisk(x,y)+lower*0.62+botCoverCost(enemy,x,y)*0.53+botMineCost(x,y)*1.6;
   // An open firing angle or a junction is worth taking a longer approach.
   if(line)
   {
      cost-=0.72;
      var dx=enemy._x-x,dy=enemy._y-y;
      var target=botBearing(dx,dy);
      var theirTurn=Math.abs(botDifference(target+180,enemy._rotation))/enemy.turnSpeed;
      var approach=Math.hypot(x-myTank._x,y-myTank._y)/myTank.forwardSpeed;
      var ourTurn=Math.abs(botDifference(target,heading))/myTank.turnSpeed;
      // Visibility is a liability when the rival can cover our approach
      // before we can even traverse the mouth and turn.
      if(enemy.ready && Math.hypot(dx,dy)<2.6*s && theirTurn<approach+ourTurn)
      {
         var spare=_root.settingsMaxBullets-myTank.bulletsFired;
         var entry=Math.abs(Math.sin((target-heading)*Math.PI/180));
         var lateral=0;
         for(var side=-1;side<=1;side+=2)
         {
            var tx=x-side*dy*s*0.42/Math.hypot(dx,dy);
            var ty=y+side*dx*s*0.42/Math.hypot(dx,dy);
            if(botSightClear(x,y,tx,ty) && !botGridWall(tx,ty,s)) { lateral++; }
         }
         cost+=(spare<=1 ? 2.2 : 0.65)+(2-lateral)*0.62+0.8*(1-entry);
      }
   }
   var here=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var pressure=enemy.alive && enemy.ready && Math.hypot(enemy._x-myTank._x,enemy._y-myTank._y)<2.6*s;
   var depth=pressure ? botBranchDepth(here,cell) : 0;
   var contested=false;
   if(pressure)
   {
      var choices=_root.tacticsExits(myMaze,here.x,here.y);
      for(var branch=0;branch<choices.length && choices.length>=3;branch++)
      {
         if(botBranchDepth(here,choices[branch])) { contested=true; break; }
      }
   }
   if(!pressure && exits<=1 && !line) { cost+=0.68; }
   if(depth)
   {
      var risk=botSealRisk(enemy,(here.x+0.5)*s,(here.y+0.5)*s,2*depth*s/myTank.forwardSpeed);
      // Cover can be more valuable than an extra exit in a live lane.
      // Penalize blind branches most when the mouth can be sealed.
      cost+=(exits==1 && !line ? 0.68 : 0)+(1.35+0.55*depth)*risk;
   }
   cost-=Math.min(3,exits)*0.14;
   if(botPreviousCell!=undefined && cell.x==botPreviousCell.x && cell.y==botPreviousCell.y) { cost+=contested ? 0.36 : 0.88; }
   if(botRejectedCell!=undefined && botTick<botRejectedUntil && cell.x==botRejectedCell.x && cell.y==botRejectedCell.y) { cost+=contested ? 1.35 : 3.2; }
   cost+=Math.abs(botDifference(heading,myTank._rotation))/270;
   return cost;
}

function botStartRelocation(enemy, here)
{
   var exits=_root.tacticsExits(myMaze,here.x,here.y);
   var best;
   var score=Infinity;
   for(var i=0;i<exits.length;i++)
   {
      var cell=exits[i];
      var cost=botRelocationCost(cell,enemy);
      if(cost<score) { best=cell; score=cost; }
   }
   if(best==undefined) { return; }
   if(botPickupCrate==undefined || botPickupCrate.weapon!="laser") { botLeaveCrate(); }
   var s=_root.SCALE;
   var onX=best.x!=here.x;
   var middle=onX ? (here.y+0.5)*s : (here.x+0.5)*s;
   var needsSpace=Math.abs((onX ? myTank._y : myTank._x)-middle)>0.14*s;
   botRelocation={cell:best,until:botTick+125,onX:onX,center:middle,align:needsSpace,
      x:(best.x+0.5)*s,y:(best.y+0.5)*s,lastMove:0,lastTurn:0};
   botShotPlan=botCoverGoal=botFlankGoal=botGoal=undefined;
}

function botUpdateRelocation(enemy)
{
   if(!enemy.alive || myTank.remoteControlling) { botRelocation=undefined; return; }
   var s=_root.SCALE;
   var here=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   if(botCurrentCell==undefined || here.x!=botCurrentCell.x || here.y!=botCurrentCell.y)
   {
      botPreviousCell=botCurrentCell;
      botCellSince=botTick;
   }
   botCurrentCell=here;
   if(botRelocation!=undefined)
   {
      var reached=Math.abs(myTank._x-botRelocation.x)+Math.abs(myTank._y-botRelocation.y)<0.22*s;
      if(reached) { botRelocation=undefined; botRelocationRetry=botTick+13; return; }
      if(botTick<=botRelocation.until) { return; }
      botRejectedCell=botRelocation.cell;
      botRejectedUntil=botTick+75;
      botRelocation=undefined;
   }
   // Stalling is measured in game ticks, independent of archive and seat.
   var delay=53;
   var stalled=botTick-botProgress.tick>=delay || botTick-botCellSince>=delay+55;
   if(!stalled || botTick<botRelocationRetry || botTick-botLastShot<delay) { return; }
   botStartRelocation(enemy,here);
}

function botRelocationStep(pose, goal, route)
{
   var s=_root.SCALE;
   var error=botDifference(botBearing(goal.x-pose.x,goal.y-pose.y),pose.angle*180/Math.PI+90);
   var steer=error<-6 ? -1 : (error>6 ? 1 : 0);
   if(Math.abs(error)>169 && route.lastTurn!=0) { steer=route.lastTurn; }
   if(Math.abs(error)<21 && botRouteClear(pose,1,steer)) { return {move:1,turn:steer,fire:false}; }
   if(steer!=0 && botRouteClear(pose,0,steer)) { return {move:0,turn:steer,fire:false}; }
   var start=Math.abs(goal.x-pose.x)+Math.abs(goal.y-pose.y);
   var best={move:0,turn:0,fire:false};
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var after=botDrivePose(pose,move,turn);
         if(after.blocked) { continue; }
         var sample=after;
         for(var i=0;i<3;i++)
         {
            var next=botDrivePose(sample,move,0);
            if(next.blocked) { break; }
            sample=next;
         }
         var distance=Math.abs(goal.x-sample.x)+Math.abs(goal.y-sample.y);
         var direction=botBearing(goal.x-after.x,goal.y-after.y);
         var facing=Math.abs(botDifference(direction,after.angle*180/Math.PI+90));
         var score=(start-distance)/s*2.9-facing/180*0.85-botCrateAvoidCost(sample.x,sample.y);
         if(move<0) { score-=0.21; }
         if(route.lastMove*move<0) { score-=0.16; }
         if(route.lastTurn*turn<0) { score-=0.12; }
         if(move==0 && turn==0) { score-=0.08; }
         if(score>bestScore) { bestScore=score; best={move:move,turn:turn,fire:false}; }
      }
   }
   return best;
}

function botRelocate()
{
   var route=botRelocation;
   if(route==undefined) { return undefined; }
   var pose=botCurrentPose();
   var s=_root.SCALE;
   var orthogonal=route.onX ? pose.y : pose.x;
   if(route.align && Math.abs(orthogonal-route.center)<0.085*s) { route.align=false; }
   var goal=route;
   if(route.align)
   {
      goal=route.onX ? {x:pose.x,y:route.center} : {x:route.center,y:pose.y};
   }
   if(route.anchor==undefined || Math.abs(pose.x-route.anchor.x)+Math.abs(pose.y-route.anchor.y)>0.14*s)
   {
      route.anchor={x:pose.x,y:pose.y,tick:botTick};
      route.flips=0;
   }
   var action=botRelocationStep(pose,goal,route);
   if(action.turn*route.lastTurn<0) { route.flips++; }
   var stalled=botTick-route.anchor.tick;
   if((stalled>=43 || stalled>=17 && route.flips>=2) && botTracks.length==0)
   {
      var arc=botRelocationArc(pose,route);
      route.anchor=undefined;
      if(arc!=undefined)
      {
         action=arc.shift();
         action.pocket=arc;
         route.align=false;
      }
      else
      {
         route.until=botTick;
      }
   }
   route.lastMove=action.move;
   route.lastTurn=action.turn;
   botDecision="relocate";
   return action;
}
// Pick a short translating arc when steering toward the lane center makes
// no physical progress. Recheck collisions, hazards and pickups on each tick.
function botRelocationArc(start,route)
{
   var s=_root.SCALE;
   var best;
   var high=-Infinity;
   var centerX=(Math.floor(start.x/s)+0.5)*s;
   var centerY=(Math.floor(start.y/s)+0.5)*s;
   for(var drive=-1;drive<=1;drive+=2)
   {
      for(var steer=-1;steer<=1;steer++)
      {
         var pose=start;
         var plan=[];
         for(var tick=1;tick<=12;tick++)
         {
            var turn=tick<=7 ? steer : 0;
            var next=botDrivePose(pose,drive,turn);
            if(next.blocked || botManeuverMargin(botTracks,tick,next)<1.45 ||
               botCrateAvoidCost(next.x,next.y)>0) { break; }
            pose=next;
            plan.push({move:drive,turn:turn,fire:false});
            if(tick<2 || !botHasPivot(pose)) { continue; }
            var target=(Math.abs(route.x-pose.x)+Math.abs(route.y-pose.y))/s;
            var center=(Math.abs(centerX-pose.x)+Math.abs(centerY-pose.y))/s;
            var score=tick*0.054-target-center*0.52;
            if(!botDrivePose(pose,0,-1).blocked && !botDrivePose(pose,0,1).blocked) { score+=0.4; }
            if(score>high) { best=plan.slice(); high=score; }
         }
      }
   }
   return best;
}
