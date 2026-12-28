function botCrateValue(weapon, screened, separation)
{
   if(weapon=="laser") { return screened ? 3.45 : 3.15; }
   if(weapon=="deathRay") { return screened ? 1.50 : 0.86; }
   if(weapon=="gatling") { return screened ? 0.80 : 1.23; }
   if(weapon=="homing") { return separation>=2.3 ? 1.16 : 0.63; }
   if(weapon=="frag") { return separation<5.25 ? 1.11 : 0.81; }
   if(weapon=="remote") { return screened ? 1.08 : 0.55; }
   if(weapon=="mine") { return 0.95; }
   return 0;
}

function botFindUnwantedCrates()
{
   var scenery=_root.game.mazebg;
   botHasLaserCrate=false;
   botUnwantedCrates=[];
   botGuidedCrates=[];
   if(myTank.currentWeapon!="bullet") { return; }
   for(var name in scenery)
   {
      var crate=scenery[name];
      if(name.indexOf("crate")!=0 || !crate.landed) { continue; }
      if(crate.weapon=="laser") { botHasLaserCrate=true; }
      if(crate.weapon=="mine" || crate.weapon=="gatling") { botUnwantedCrates.push(crate); }
      if(crate.weapon=="homing" || crate.weapon=="remote") { botGuidedCrates.push(crate); }
   }
}

function botCrateAvoidCost(x,y)
{
   if(botUnwantedCrates.length==0 || myTank.currentWeapon!="bullet") { return 0; }
   var s=_root.SCALE;
   var cost=0;
   for(var i=0;i<botUnwantedCrates.length;i++)
   {
      var crate=botUnwantedCrates[i];
      if(crate==botPickupCrate) { continue; }
      var dx=(crate._x-x)/s;
      var dy=(crate._y-y)/s;
      var distance=dx*dx+dy*dy;
      if(distance<0.32) { cost=Math.max(cost,(0.32-distance)*5); }
   }
   return cost;
}

function botOpponentClosing(enemy, x, y)
{
   var path=_root.tacticsPathPoint(enemy._x,enemy._y,x,y);
   var dx=path.x-enemy._x;
   var dy=path.y-enemy._y;
   var length=Math.sqrt(dx*dx+dy*dy);
   return length>0 && (dx*botEnemyVX+dy*botEnemyVY)>0.016*_root.SCALE*length;
}

function botCrateWorthTaking(crate,enemy,standing)
{
   var s=_root.SCALE;
   var weapon=crate.weapon;
   var x=crate._x;
   var y=crate._y;
   var dx=myTank._x-x;
   var dy=myTank._y-y;
   var near=dx*dx+dy*dy<1.9*s*s;
   var pressure=_root.tacticsAim(enemy,x,y).pressure;
   if(weapon=="gatling")
   {
      var cell=_root.tacticsCell(myMaze,x,y);
      var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
      var dist=Math.sqrt((x-enemy._x)*(x-enemy._x)+(y-enemy._y)*(y-enemy._y))/s;
      if(exits.length<2 || standing<2.3 || pressure>0.22 || dist<2.4 || dist>5 ||
         !_root.tacticsLine(x,y,enemy._x,enemy._y)) { return false; }
      var angle=(myTank._rotation-90)*Math.PI/180;
      if(botLaneHit(botRays,{x:x,y:y,cos:Math.cos(angle),sin:Math.sin(angle)},1,_root.GATLINGSPINSPEED+16,1.75)) { return false; }
   }
   if(weapon=="mine")
   {
      var reserve=_root.settingsMaxBullets-myTank.bulletsFired;
      if(reserve>=2 || standing<2.0 || _root.tacticsLine(enemy._x,enemy._y,x,y)) { return false; }
      var cell=_root.tacticsCell(myMaze,x,y);
      var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
      var path=_root.distancesForMaze[cell.x][cell.y];
      if(path==undefined || _root.distancesForMaze[foe.x][foe.y]==undefined) { return false; }
      var distance=path[foe.x][foe.y];
      var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
      if(distance<1 || distance>3 || exits.length<2 || pressure>0.28 ||
         !botOpponentClosing(enemy,x,y)) { return false; }
      var enemySteps=_root.distancesForMaze[foe.x][foe.y];
      var escape=false;
      for(var i=0;i<exits.length;i++) { if(enemySteps[exits[i].x][exits[i].y]>distance) { escape=true; break; } }
      if(!escape) { return false; }
   }
   else if(weapon!="homing" && weapon!="remote")
   {
      // Arrival time matters more than where the hazard is at the instant of pickup.
      if(!near) { return true; }
      var eta=Math.max(1,Math.round(Math.sqrt(dx*dx+dy*dy)/myTank.forwardSpeed-7));
      if(eta>32) { return true; }
      for(var pi=0;pi<botTracks.length;pi++)
      {
         var path=botTracks[pi];
         for(var j=Math.max(1,eta-3);j<path.length && j<=eta+5;j++)
         {
            if(_root.tacticsClearance(path,j,x,y,1,0,s)<1.35) { return false; }
         }
      }
      return true;
   }
   if(standing<1.9 && near || pressure>0.36) { return false; }
   if(!near || botTracks.length==0) { return true; }
   for(var i=0;i<botTracks.length;i++)
   {
      var track=botTracks[i];
      if(weapon!="mine" && track[0]!=undefined)
      {
         var bx=track[0].x-myTank._x;
         var by=track[0].y-myTank._y;
         if(bx*bx+by*by<0.55*s*s) { return false; }
      }
      for(var tick=1;tick<track.length && tick<=12;tick++)
      {
         if(_root.tacticsClearance(track,tick,x,y,1,0,s)<1.85) { return false; }
      }
   }
   return true;
}

function botCrateGap(crate, pose)
{
   var s=_root.SCALE;
   var dx=crate._x-pose.x;
   var dy=crate._y-pose.y;
   if(Math.abs(dx)>0.70*s || Math.abs(dy)>0.70*s) { return 1; }
   var width=0;
   var height=0;
   for(var i=0;i<botHull.length;i++)
   {
      var point=botHull[i];
      width=Math.max(width,Math.abs(point.x*pose.sin+point.y*pose.cos));
      height=Math.max(height,Math.abs(point.x*pose.cos-point.y*pose.sin));
   }
   var angle=crate._rotation*Math.PI/180;
   var sideX=0.10*crate._xscale;
   var sideY=0.10*crate._yscale;
   var cos=Math.cos(angle);
   var sin=Math.sin(angle);
   var closest=1;
   for(var i=-1;i<=1;i+=2)
   {
      for(var j=-1;j<=1;j+=2)
      {
         var x=dx+i*sideX*cos-j*sideY*sin;
         var y=dy+i*sideX*sin+j*sideY*cos;
         closest=Math.min(closest,Math.max(Math.abs(x)-width,Math.abs(y)-height)/s);
      }
   }
   return closest;
}

function botCrateRoute(crate, pose, action)
{
   var gap=1;
   var end=pose;
   for(var i=1;i<=5;i++)
   {
      var next=botDrivePose(end,action.move,i<=2 ? action.turn : 0);
      if(next.blocked)
      {
         if(i==1) { return undefined; }
         break;
      }
      gap=Math.min(gap,botCrateGap(crate,next));
      end=next;
   }
   return {gap:gap,end:end};
}

function botGuardCrates(enemy, chosen, standing, testOnly)
{
   if(myTank.currentWeapon!="bullet" || !enemy.alive ||
      (chosen.move==0 && chosen.turn==0) || botUnwantedCrates.length+botGuidedCrates.length==0) { return chosen; }
   var pose=botCurrentPose();
   var s=_root.SCALE;
   var scenery=_root.game.mazebg;
   var crates=botUnwantedCrates.concat(botGuidedCrates);
   for(var i=0;i<crates.length;i++)
   {
      var crate=crates[i];
      if(scenery[crate._name]!=crate || Math.abs(crate._x-pose.x)>s || Math.abs(crate._y-pose.y)>s) { continue; }
      var route=botCrateRoute(crate,pose,chosen);
      if(route==undefined || route.gap>0.065 || botCrateWorthTaking(crate,enemy,standing)) { continue; }
      if(testOnly) { return undefined; }
      if(botPickupCrate==crate) { botLeaveCrate(); }
      var safe=botSafety(botTracks,chosen.move,chosen.turn,2,6);
      var best;
      var bestScore=-Infinity;
      for(var move=-1;move<=1;move++)
      {
         for(var turn=-1;turn<=1;turn++)
         {
            if(move==chosen.move && turn==chosen.turn) { continue; }
            var action={move:move,turn:turn,fire:false};
            var alternative=botCrateRoute(crate,pose,action);
            if(alternative==undefined || alternative.gap<Math.max(0.01,route.gap+0.06)) { continue; }
            var margin=botSafety(botTracks,move,turn,2,6);
            if(margin<Math.max(1.15,Math.min(1.8,safe)-0.05)) { continue; }
            var progress=((alternative.end.x-pose.x)*(route.end.x-pose.x)+
               (alternative.end.y-pose.y)*(route.end.y-pose.y))/(s*s);
            var score=Math.min(2.4,margin)*0.7+Math.min(0.28,alternative.gap)*4+progress*2.2;
            if(move!=0) { score+=0.18; }
            else if(turn==0) { score-=0.25; }
            score-=botControlCost(move,turn)*0.32;
            if(score>bestScore) { bestScore=score; best=action; }
         }
      }
      if(best!=undefined)
      {
         botManeuver=[];
         botPocketCommands=[];
         botDecision="avoid-crate";
         return best;
      }
   }
   return chosen;
}

function botWeaponPosition(enemy,weapon)
{
   var support=weapon=="homing" && !myTank.homingReady;
   var sheltered=weapon=="deathRay" || weapon=="remote" || support;
   if(!sheltered && weapon!="frag" && weapon!="homing" && weapon!="gatling") { return undefined; }
   if(!support && !_root.weaponReady(myTank,weapon) || weapon=="frag" && myTank.fragFired) { return undefined; }
   var s=_root.SCALE;
   if(botWeaponGoal!=undefined && botWeaponGoal.support==support && botTick<botWeaponGoal.until &&
      Math.abs(myTank._x-botWeaponGoal.x)+Math.abs(myTank._y-botWeaponGoal.y)>0.19*s) { return botWeaponGoal; }
   botWeaponGoal=undefined;
   var here=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var exits=_root.tacticsExits(myMaze,here.x,here.y);
   var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var table=_root.distancesForMaze[foe.x][foe.y];
   if(table==undefined) { return undefined; }
   var seekerDistances;
   if(support && botOwnSeeker!=undefined)
   {
      var seeker=_root.tacticsCell(myMaze,botOwnSeeker.x,botOwnSeeker.y);
      seekerDistances=_root.distancesForMaze[seeker.x][seeker.y];
   }
   var present=table[here.x][here.y];
   var best=Infinity;
   for(var i=0;i<exits.length;i++)
   {
      var next=exits[i];
      var x=(next.x+0.5)*s;
      var y=(next.y+0.5)*s;
      var dx=enemy._x-x;
      var dy=enemy._y-y;
      var range=Math.sqrt(dx*dx+dy*dy)/s;
      if(range<0.8 || (support ? table[next.x][next.y]<present && range<2 : table[next.x][next.y]>present+1)) { continue; }
      var line=_root.tacticsLine(x,y,enemy._x,enemy._y);
      if(!support && range>5.8 && (sheltered || table[next.x][next.y]>=present)) { continue; }
      var exposed=botCoverCost(enemy,x,y);
      var shot=botBearing(dx,dy);
      var steer=Math.abs(botDifference(botBearing(x-myTank._x,y-myTank._y),myTank._rotation))/180;
      var shotTurn=Math.abs(botDifference(shot,myTank._rotation))/180;
      var score=exposed+botMineCost(x,y)+0.23*steer;
      if(support)
      {
         score+=Math.max(0,2.5-range)*0.82+(line ? 0.74 : -0.20);
         if(seekerDistances!=undefined)
         {
            score+=0.54*Math.max(0,seekerDistances[foe.x][foe.y]-seekerDistances[next.x][next.y]);
         }
      }
      else { score+=0.38*table[next.x][next.y]+0.13*shotTurn; }
      score+=Math.max(0,1.9-range)*0.55+Math.max(0,range-4.8)*0.45;
      score+=(sheltered ? (line ? 0.72 : -0.34) : (!line ? 0.46 : -0.35));
      if(botPreviousCell!=undefined && next.x==botPreviousCell.x && next.y==botPreviousCell.y) { score+=0.45; }
      if(score<best)
      {
         best=score;
         botWeaponGoal=botLaneWaypoint(here,next);
         botWeaponGoal.until=botTick+20;
         botWeaponGoal.support=support;
      }
   }
   return botWeaponGoal;
}

function botMineCost(x,y)
{
   var mines=_root.tacticsKnownMines;
   var scenery=_root.game.mazebg;
   var radius=0.64*_root.SCALE;
   for(var name in mines)
   {
      var mine=mines[name];
      if(scenery[name]!=mine || !mine.landed) { continue; }
      var dx=mine._x-x;
      var dy=mine._y-y;
      if(dx*dx+dy*dy<radius*radius) { return 2.4; }
   }
   return 0;
}

function botWeaponAim(point, tolerance, fire)
{
   var heading=botBearing(point.x-myTank._x,point.y-myTank._y);
   var delta=botDifference(heading,myTank._rotation);
   if(Math.abs(delta)<=tolerance)
   {
      return fire ? {move:0,turn:0,fire:true,impact:6,eta:6} : undefined;
   }
   var turn=delta<0 ? -1 : 1;
   if(botDrivePose(botCurrentPose(),0,turn).blocked) { return undefined; }
   return {move:0,turn:turn,fire:false,realign:true,eta:Math.abs(delta)/myTank.turnSpeed+6};
}

function botMineAction(enemy, standing)
{
   if(botCooldown>0 || standing<1.7 || myTank.minesLayed>=_root.MINENUMBER) { return undefined; }
   var s=_root.SCALE;
   var x=myTank._x;
   var y=myTank._y;
   var dx=enemy._x-x;
   var dy=enemy._y-y;
   var distance=Math.sqrt(dx*dx+dy*dy)/s;
   var cell=_root.tacticsCell(myMaze,x,y);
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
   if(distance<1.05 || distance>4.8 || exits.length<2) { return undefined; }
   var route=_root.tacticsPathPoint(x,y,enemy._x,enemy._y);
   var rear=botBearing(route.x-x,route.y-y);
   if(Math.abs(botDifference(rear,myTank._rotation))<125) { return undefined; }
   if(botLastMine!=undefined && Math.abs(botLastMine.x-x)+Math.abs(botLastMine.y-y)<1.55*s) { return undefined; }
   if(!botRouteClear(botCurrentPose(),1,0)) { return undefined; }
   if(botTracks.length>0 && botSafety(botTracks,1,0,1,10)<1.5) { return undefined; }
   var pose=botCurrentPose();
   var future=botDrivePose(pose,1,0);
   var speed=_root.MINESPEED*s/(50*_root.MINEHITCHECKINTERVALS);
   var landing=_root.tacticsMineLanding({x:future.x,y:future.y,vx:-pose.cos*speed,vy:-pose.sin*speed});
   var back=(landing.x-future.x)*pose.cos+(landing.y-future.y)*pose.sin;
   if(back>-0.22*s || botMineCost(landing.x,landing.y)>0) { return undefined; }
   if(botCoverCost(enemy,future.x,future.y)>1.3 || botMineCost(future.x,future.y)>0) { return undefined; }
   return {move:1,turn:0,fire:true,impact:10,eta:10,dropMine:true};
}

function botMinePosition(enemy)
{
   var s=_root.SCALE;
   var cell=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var distances=_root.distancesForMaze[foe.x][foe.y];
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
   if(botGoal==undefined || Math.abs(botGoal.x-myTank._x)+Math.abs(botGoal.y-myTank._y)<0.22*s || botTick%10==0)
   {
      var best=Infinity;
      for(var i=0;i<exits.length;i++)
      {
         var next=exits[i];
         var x=(next.x+0.5)*s;
         var y=(next.y+0.5)*s;
         var since=distances==undefined ? 0 : distances[next.x][next.y]-distances[cell.x][cell.y];
         var toward=since<0 ? 1.7 : 0;
         var heading=Math.abs(botDifference(botBearing(x-myTank._x,y-myTank._y),myTank._rotation))/180;
         var score=toward+botCoverCost(enemy,x,y)*1.2+botMineCost(x,y)*1.5+heading*0.45;
         if(_root.tacticsExits(myMaze,next.x,next.y).length==1) { score+=1.1; }
         if(score<best) { best=score; botGoal=botLaneWaypoint(cell,next); }
      }
   }
   botDecision="mine-position";
   return botGoal==undefined ? {move:0,turn:0,fire:false} : botSteerTo(botCurrentPose(),botGoal);
}

function botRayCommitSafe(enemy,standing)
{
   if(standing<2.0) { return false; }
   var duration=_root.DEATHRAYWARMUPTIME+_root.DEATHRAYLIFETIME+2;
   if(botTracks.length>0 && botSafety(botTracks,0,0,0,duration)<1.75) { return false; }
   var stock=enemy.currentWeapon;
   if(stock=="mine" || !_root.weaponReady(enemy,stock)) { return true; }
   var x=myTank._x;
   var y=myTank._y;
   var s=_root.SCALE;
   var track=botEnemyTrack(enemy);
   for(var delay=0;delay<=10;delay+=5)
   {
      var point=track[delay];
      if(stock!="deathRay" && !_root.tacticsLine(point.x,point.y,x,y)) { continue; }
      var turns=Math.abs(botDifference(botBearing(x-point.x,y-point.y),enemy._rotation))/enemy.turnSpeed;
      var range=Math.sqrt((x-point.x)*(x-point.x)+(y-point.y)*(y-point.y))/s;
      var speed=stock=="laser" ? _root.LASERSPEED : (stock=="gatling" ? _root.GATLINGSPEED : _root.BULLETSPEED);
      var lead=Math.max(0,turns-delay);
      var eta=delay+lead+(range-0.28)*50/speed;
      if(stock=="deathRay") { eta=delay+lead+_root.DEATHRAYWARMUPTIME; }
      if(stock=="gatling") { eta+=_root.GATLINGSPINSPEED; }
      if(eta<_root.DEATHRAYWARMUPTIME+5) { return false; }
   }
   return true;
}

function botRayAction(enemy,standing)
{
   var warmup=_root.DEATHRAYWARMUPTIME;
   var s=_root.SCALE;
   var x=myTank._x;
   var y=myTank._y;
   var track=botEnemyTrack(enemy,warmup+6);
   var base=track[warmup];
   var dx=base.x-x;
   var dy=base.y-y;
   var distance=Math.sqrt(dx*dx+dy*dy)/s;
   if(distance>8 || distance<0.55 || !botRayCommitSafe(enemy,standing)) { return undefined; }
   var desired=Math.round(botDifference(botBearing(dx,dy),myTank._rotation)/myTank.turnSpeed);
   var turns=[0,-1,1,desired,desired-1,desired+1];
   var seen={};
   var best;
   var bestCost=Infinity;
   for(var n=0;n<turns.length;n++)
   {
      var rotate=turns[n];
      if(seen[rotate] || Math.abs(rotate)>7) { continue; }
      seen[rotate]=true;
      var time=Math.abs(rotate);
      var lead=track[Math.min(track.length-1,warmup+time)];
      var angle=(myTank._rotation+rotate*myTank.turnSpeed-90)*Math.PI/180;
      var muzzleX=x+Math.cos(angle)*s*4.5/16;
      var muzzleY=y+Math.sin(angle)*s*4.5/16;
      var paths=_root.tacticsDeathRayPath(muzzleX,muzzleY,angle,lead,Math.ceil((distance+2)*16));
      var miss=Infinity;
      for(var i=0;i<paths.length;i++)
      {
         var a=paths[i].x-lead.x;
         var b=paths[i].y-lead.y;
         miss=Math.min(miss,(a*a+b*b)/(s*s));
      }
      if(miss>0.034) { continue; }
      var steer=rotate<0 ? -1 : (rotate>0 ? 1 : 0);
      if(steer!=0 && botDrivePose(botCurrentPose(),0,steer).blocked) { continue; }
      var cost=miss*36+time*0.65;
      if(cost<bestCost)
      {
         bestCost=cost;
         best={move:0,turn:steer,fire:steer==0,realign:steer!=0,impact:warmup,eta:warmup+time};
      }
   }
   return best;
}

function botHomingLaunch(enemy, heading)
{
   var s=_root.SCALE;
   var angle=((heading==undefined ? myTank._rotation : heading)-90)*Math.PI/180;
   var cos=Math.cos(angle);
   var sin=Math.sin(angle);
   var steps=_root.HOMINGHITCHECKINTERVALS;
   var speed=_root.HOMINGSPEED*s/(50*steps);
   var p={x:myTank._x+cos*s*4.5/16,y:myTank._y+sin*s*4.5/16,vx:cos*speed,vy:sin*speed};
   var target=botEnemyTrack(enemy,Math.min(_root.HOMINGSTARTUPTIME,28));
   for(var tick=1;tick<=_root.HOMINGSTARTUPTIME;tick++)
   {
      for(var step=0;step<steps;step++) { _root.tacticsProjectileStep(p); }
      var future=target[Math.min(tick,target.length-1)];
      var dx=p.x-future.x;
      var dy=p.y-future.y;
      if(dx*dx+dy*dy<0.054*s*s) { return true; }
      var ownX=p.x-myTank._x;
      var ownY=p.y-myTank._y;
      if(tick>_root.HOMINGDEADLY && ownX*ownX+ownY*ownY<0.085*s*s) { return false; }
   }
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var mine=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var future=target[target.length-1];
   var foe=_root.tacticsCell(myMaze,future.x,future.y);
   var distances=_root.distancesForMaze[cell.x][cell.y];
   return distances!=undefined && distances[foe.x][foe.y]<=distances[mine.x][mine.y];
}

function botFragEscape(track)
{
   var s=_root.SCALE;
   var start=botCurrentPose();
   var safest;
   var best=0;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         if(move==0 && turn==0 || !botRouteClear(start,move,turn)) { continue; }
         var pose=start;
         var clearance=2.6;
         for(var tick=1;tick<=6 && tick<track.length;tick++)
         {
            var next=botDrivePose(pose,move,tick<3 ? turn : 0);
            if(next.blocked) { break; }
            pose=next;
            var point=track[tick];
            var dx=pose.x-point.x;
            var dy=pose.y-point.y;
            var distance=Math.sqrt(dx*dx+dy*dy)/s;
            if(!_root.tacticsLine(pose.x,pose.y,point.x,point.y)) { distance+=0.65; }
            if(tick>=2) { clearance=Math.min(clearance,distance); }
         }
         var enemySafety=botSafety(botTracks,move,turn,2,6);
         if(enemySafety<1.02) { continue; }
         var score=clearance+0.21*botHasPivot(pose)-0.15*botControlCost(move,turn);
         if(score>best) { best=score; safest={move:move,turn:turn,fire:false,fragEscape:true}; }
      }
   }
   return safest;
}

function botFragLaunch(enemy)
{
   var s=_root.SCALE;
   var steps=_root.FRAGHITCHECKINTERVALS;
   var speed=_root.FRAGSPEED*s/(50*steps);
   var track=botEnemyTrack(enemy,30);
   var origin=botCurrentPose();
   var target=track[12];
   var lead=Math.round(botDifference(botBearing(target.x-origin.x,target.y-origin.y),myTank._rotation)/myTank.turnSpeed);
   var turns=[0,-1,1,lead,lead-1,lead+1];
   var anchor=botFiringSight(enemy);
   if(anchor==undefined && botTick%4==1)
   {
      var banks=botReflectionAngles(myTank._rotation,target);
      for(var i=0;i<banks.length;i++) { turns.push(Math.round(botDifference(banks[i],myTank._rotation)/myTank.turnSpeed)); }
   }
   var best;
   var cost=Infinity;
   var seen={};
   for(var n=0;n<turns.length;n++)
   {
      var turn=turns[n];
      if(seen[turn] || Math.abs(turn)>7) { continue; }
      seen[turn]=true;
      var steer=turn<0 ? -1 : (turn>0 ? 1 : 0);
      if(steer!=0 && botDrivePose(origin,0,steer).blocked) { continue; }
      var angle=origin.angle+turn*myTank.turnSpeed*Math.PI/180;
      var dx=Math.cos(angle);
      var dy=Math.sin(angle);
      var p={x:origin.x+dx*s*4.5/16,y:origin.y+dy*s*4.5/16,vx:dx*speed,vy:dy*speed};
      for(var tick=1;tick<=30;tick++)
      {
         for(var step=0;step<steps;step++) { _root.tacticsProjectileStep(p); }
         var own=Math.sqrt((p.x-origin.x)*(p.x-origin.x)+(p.y-origin.y)*(p.y-origin.y))/s;
         if(tick>=_root.FRAGDEADLY && own<0.32) { break; }
         if(own<1.32) { continue; }
         var future=track[Math.min(track.length-1,tick+Math.abs(turn))];
         var sep=Math.sqrt((p.x-future.x)*(p.x-future.x)+(p.y-future.y)*(p.y-future.y))/s;
         var eta=tick+Math.abs(turn);
         var estimate=eta+sep*4;
         if(sep>0.66 || estimate>=cost || !_root.tacticsLine(p.x,p.y,future.x,future.y)) { continue; }
         cost=estimate;
         best={move:0,turn:steer,fire:steer==0,realign:steer!=0,impact:tick,eta:eta};
         break;
      }
   }
   return best;
}

function botGatlingConeSafe(pose)
{
   var s=_root.SCALE;
   var steps=_root.GATLINGHITCHECKINTERVALS;
   var speed=_root.GATLINGSPEED*s/(50*steps);
   for(var spread=-1;spread<=1;spread++)
   {
      var angle=pose.angle+spread*5.5*Math.PI/180;
      var cos=Math.cos(angle);
      var sin=Math.sin(angle);
      var muzzle=s*4.5/16;
      if(_root.tacticsLine(pose.x,pose.y,pose.x+cos*1.03*s,pose.y+sin*1.03*s)) { continue; }
      var p={x:pose.x+cos*muzzle,y:pose.y+sin*muzzle,vx:cos*speed,vy:sin*speed};
      if(_root.tacticsEdge(p.x,p.y)) { return false; }
      for(var tick=1;tick<=14;tick++)
      {
         _root.tacticsAdvanceProjectile(p,steps);
         var dx=p.x-pose.x;
         var dy=p.y-pose.y;
         if(_root.tacticsPointClearance(dx,dy,pose.cos,pose.sin,s)<1.12) { return false; }
      }
   }
   return true;
}

function botItemAction(enemy, standing, sight)
{
   var weapon=myTank.currentWeapon;
   var s=_root.SCALE;
   var x=myTank._x;
   var y=myTank._y;
   var distance=Math.sqrt((enemy._x-x)*(enemy._x-x)+(enemy._y-y)*(enemy._y-y))/s;
   var line=sight!=undefined;
   if(weapon=="mine") { return botMineAction(enemy,standing); }
   if(weapon=="frag" && myTank.fragFired)
   {
      var bomb=myTank.lastFrag;
      if(bomb==undefined) { return undefined; }
      var sdx=bomb._x-x;
      var sdy=bomb._y-y;
      if(sdx*sdx+sdy*sdy<2.56*s*s && _root.tacticsLine(x,y,bomb._x,bomb._y))
      {
         var path=_root.tacticsFragTrack(bomb);
         var danger=9;
         for(var i=1;i<=8;i++)
         {
            danger=Math.min(danger,_root.tacticsClearance(path,i,x,y,0,1,s));
         }
         var retreat=danger<1.8 ? botFragEscape(path) : undefined;
         if(retreat!=undefined) { return retreat; }
      }
      if(!myTank.triggerReleased) { return undefined; }
      var lead=botEnemyTrack(enemy)[3];
      var sep=Math.sqrt((lead.x-bomb._x)*(lead.x-bomb._x)+(lead.y-bomb._y)*(lead.y-bomb._y))/s;
      var own=Math.sqrt((x-bomb._x)*(x-bomb._x)+(y-bomb._y)*(y-bomb._y))/s;
      if(sep<=0.68 && (own>=1.65 || own>=0.95 && !_root.tacticsLine(x,y,bomb._x,bomb._y)) && standing>=1.2 )
      {
         return {move:0,turn:0,fire:true,impact:4,eta:4};
      }
      return undefined;
   }
   var ready=_root.weaponReady(myTank,weapon);
   var aimOnly=botCooldown>0 || standing<1.28;
   if(weapon=="gatling")
   {
      if(!line || distance>5 || (ready && standing<2.0)) { return undefined; }
      var time=Math.round(distance*50/_root.GATLINGSPEED)+(ready ? _root.GATLINGSPINSPEED : 2);
      var track=botEnemyTrack(enemy);
      var lead=track[Math.min(track.length-1,time)];
      if(!_root.tacticsLine(x,y,lead.x,lead.y)) { return undefined; }
      var aim=botWeaponAim(lead,ready ? 8 : 5,ready && !aimOnly);
      if(ready && aim!=undefined && aim.fire && !botGatlingConeSafe(botCurrentPose())) { return undefined; }
      if(!ready && aim==undefined && botKeepGatling()) { return {move:0,turn:0,fire:false,eta:time}; }
      return aim;
   }
   if(!ready || aimOnly) { return undefined; }
   if(weapon=="frag") { return distance<=4.25 ? botFragLaunch(enemy) : undefined; }
   if(weapon=="homing" || weapon=="remote")
   {
      var goal=line ? botEnemyTrack(enemy)[6] : _root.tacticsPathPoint(x,y,enemy._x,enemy._y);
      var enemyAim=_root.tacticsAim(enemy,x,y);
      var corridor=_root.tacticsLine(x,y,goal.x,goal.y);
      var blocked=!line && Math.abs(goal.x-x)+Math.abs(goal.y-y)<0.32*s;
      if(blocked || !corridor || distance>5.7) { return undefined; }
      if(weapon=="remote")
      {
         var travel=Math.sqrt((goal.x-x)*(goal.x-x)+(goal.y-y)*(goal.y-y))/s;
         var hold=8+Math.min(22,Math.ceil(distance*50/_root.REMOTESPEED));
         if(standing<2.5 || travel<0.55 || enemyAim.pressure>0.37 ||
            (botTracks.length>0 && botSafety(botTracks,0,0,0,hold)<2.0)) { return undefined; }
      }
      if(weapon=="homing" && !line && distance<1.2) { return undefined; }
      var launch=botWeaponAim(goal,weapon=="remote" ? 12 : 9,true);
      if(weapon=="homing" && launch!=undefined && launch.fire && !botHomingLaunch(enemy))
      {
         var pose=botCurrentPose();
         for(var turn=-1;turn<=1;turn+=2)
         {
            if(!botDrivePose(pose,0,turn).blocked && botHomingLaunch(enemy,myTank._rotation+turn*myTank.turnSpeed))
            {
               return {move:0,turn:turn,fire:false,realign:true,eta:7};
            }
         }
         return undefined;
      }
      return launch;
   }
   if(weapon=="deathRay") { return botRayAction(enemy,standing); }
   if(weapon=="electric" && line && distance<3.8) { return botWeaponAim(botEnemyTrack(enemy)[8],10,true); }
   if(weapon=="elToro" && line && distance<1.9 && botRouteClear(botCurrentPose(),1,0))
   {
      return botWeaponAim(botEnemyTrack(enemy)[10],8,true);
   }
   return undefined;
}

function botKeepGatling(action)
{
   if(myTank.currentWeapon!="gatling" || myTank.gatlingReady || _root.aliveCount<=1 || botGatlingHidden>=14) { return false; }
   var game=_root.game;
   for(var name in game)
   {
      var burst=game[name];
      if(name.indexOf("gatling")==0 && burst.active && burst.owner==myTank && burst.bulletsLeft>0)
      {
         if(burst.spinSpeed<_root.GATLINGSPINSPEED-2 || burst.fireCounter%7<6) { return true; }
         var pose=botCurrentPose();
         if(action!=undefined) { pose=botDrivePose(pose,action.move,action.turn); }
         return !pose.blocked && botGatlingConeSafe(pose);
      }
   }
   return false;
}

function botRemoteSteer(missile)
{
   var enemy=_root.game["tank"+(1-myTank.playerNumber)];
   if(!enemy.alive) { return 0; }
   var s=_root.SCALE;
   var x=missile.x;
   var y=missile.y;
   var previous=missile.botTarget;
   var vx=previous==undefined ? 0 : 0.45*previous.vx+0.55*(enemy._x-previous.x);
   var vy=previous==undefined ? 0 : 0.45*previous.vy+0.55*(enemy._y-previous.y);
   missile.botTarget={x:enemy._x,y:enemy._y,vx:vx,vy:vy};
   var direct=_root.tacticsLine(x,y,enemy._x,enemy._y);
   var steps=_root.REMOTEHITCHECKINTERVALS;
   var speed=_root.REMOTESPEED*s/(50*steps);
   var rate=missile.turnSpeed;
   var point;
   if(direct)
   {
      var dx=enemy._x-x;
      var dy=enemy._y-y;
      var lead=Math.min(7,Math.sqrt(dx*dx+dy*dy)/(speed*steps));
      var tx=enemy._x+vx*lead;
      var ty=enemy._y+vy*lead;
      point=!botBodyBlocked(tx,ty) && _root.tacticsLine(x,y,tx,ty) ? {x:tx,y:ty} : {x:enemy._x,y:enemy._y};
   }
   else { point=_root.tacticsPathPoint(x,y,enemy._x,enemy._y,true); }
   var best=0;
   var bestScore=Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      var first={x:x,y:y,vx:missile.xSpeed,vy:missile.ySpeed,heading:missile._rotation};
      var bounce=_root.tacticsRemoteStep(first,turn,rate,speed,steps);
      var vary=!direct || bounce;
      var preferred=_root.tacticsRemoteTurn(first,point,rate);
      for(var next=vary ? -1 : preferred;next<=(vary ? 1 : preferred);next++)
      {
         var p={x:first.x,y:first.y,vx:first.vx,vy:first.vy,heading:first.heading};
         var cost=(turn==0 ? 0 : 0.025)+(bounce ? 0.43 : 0);
         if(turn*missile.botLastTurn<0) { cost+=0.10; }
         var closest=Infinity;
         var goal=point;
         for(var frame=1;frame<=5;frame++)
         {
            var steer=frame==1 ? next : _root.tacticsRemoteTurn(p,goal,rate);
            if(_root.tacticsRemoteStep(p,steer,rate,speed,steps)) { cost+=0.38; }
            var dx=p.x-myTank._x;
            var dy=p.y-myTank._y;
            if(dx*dx+dy*dy<0.12*s*s) { cost+=2.2; }
            var gap=(Math.abs(point.x-p.x)+Math.abs(point.y-p.y))/s;
            closest=Math.min(closest,gap);
            if(!direct && frame==3 && gap<0.34)
            {
               goal=_root.tacticsPathPoint(p.x,p.y,enemy._x,enemy._y,true);
            }
         }
         cost+=(Math.abs(goal.x-p.x)+Math.abs(goal.y-p.y))/s*0.72+closest*0.42;
         cost+=Math.abs(botDifference(botBearing(goal.x-p.x,goal.y-p.y),p.heading))/205;
         if(cost<bestScore) { best=turn; bestScore=cost; }
      }
   }
   missile.botLastTurn=best;
   return best;
}
