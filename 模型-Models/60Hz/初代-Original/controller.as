function botDifference(target, current)
{
   return (target - current + 540) % 360 - 180;
}
function botBearing(x, y)
{
   return Math.atan2(y,x) * 180 / Math.PI + 90;
}
function botBodyBlocked(x, y)
{
   var r = 0.19 * _root.SCALE;
   return _root.tacticsEdge(x-r,y) || _root.tacticsEdge(x+r,y) || _root.tacticsEdge(x,y-r) || _root.tacticsEdge(x,y+r);
}
function botPoseBlocked(x, y, cos, sin)
{
   var s=_root.SCALE;
   var r=Math.max(0.32*s,botHullRadius)+Math.floor(s/16)+2;
   if(Math.abs(x-Math.round(x/s)*s)>r && Math.abs(y-Math.round(y/s)*s)>r) { return false; }
   if(!_root.tacticsWallInBox(x-r,y-r,x+r,y+r)) { return false; }
   for(var i=0;i<botHull.length;i++)
   {
      var point=botHull[i];
      if(_root.tacticsEdge(x-point.x*sin-point.y*cos,y+point.x*cos-point.y*sin)) { return true; }
   }
   return false;
}
function botCurrentPose()
{
   var x=myTank._x;
   var y=myTank._y;
   var rotation=myTank._rotation;
   var cache=botPoseRoot;
   if(cache!=undefined && cache.x==x && cache.y==y && cache.rotation==rotation &&
      cache.hull==botHull && cache.maze==myMaze && cache.scale==_root.SCALE &&
      cache.forward==myTank.forwardSpeed && cache.backup==myTank.backUpSpeed && cache.turn==myTank.turnSpeed)
   {
      return cache;
   }
   var angle=(rotation-90)*Math.PI/180;
   return botPoseRoot={x:x,y:y,rotation:rotation,angle:angle,cos:Math.cos(angle),sin:Math.sin(angle),blocked:false,
      hull:botHull,maze:myMaze,scale:_root.SCALE,forward:myTank.forwardSpeed,backup:myTank.backUpSpeed,turn:myTank.turnSpeed};
}
function botDrivePose(pose, move, turn)
{
   if(move==0 && turn==0) { return pose; }
   var key=(move+1)+3*(turn+1);
   if(pose.steps==undefined) { pose.steps=[]; }
   else if(pose.steps[key]!=undefined) { return pose.steps[key]; }
   var speed=move==1 ? myTank.forwardSpeed : (move==-1 ? -myTank.backUpSpeed : 0);
   var angle=pose.angle;
   var cos=pose.cos;
   var sin=pose.sin;
   var x=pose.x;
   var y=pose.y;
   if(turn==0) { x+=cos*speed; y+=sin*speed; }
   else
   {
      if(botArc==undefined || botArc.speed!=myTank.turnSpeed) { botArc=botDriveArc(myTank.turnSpeed); }
      var sinArc=turn*botArc.sy;
      var sinEnd=turn*botArc.sin;
      x+=(cos*botArc.sx-sin*sinArc)*speed;
      y+=(sin*botArc.sx+cos*sinArc)*speed;
      var previous=cos;
      cos=previous*botArc.cos-sin*sinEnd;
      sin=sin*botArc.cos+previous*sinEnd;
      angle+=turn*botArc.angle;
   }
   return pose.steps[key]={x:x,y:y,angle:angle,cos:cos,sin:sin,blocked:botPoseBlocked(x,y,cos,sin)};
}

function botDriveArc(degrees)
{
   var angle=degrees*Math.PI/180;
   var sx=0;
   var sy=0;
   // The displacement is the sum of the native game's five intermediate headings.
   for(var i=1;i<=5;i++) { sx+=Math.cos(i*angle/5); sy+=Math.sin(i*angle/5); }
   return {speed:degrees,angle:angle,cos:Math.cos(angle),sin:Math.sin(angle),sx:sx/5,sy:sy/5};
}
function botRouteClear(pose, move, turn)
{
   for(var i=0;i<3;i++)
   {
      pose=botDrivePose(pose,move,(move==0 || i==0) ? turn : 0);
      if(pose.blocked) { return false; }
   }
   return true;
}

function botRecenter(pose, preferredMove)
{
   var s=_root.SCALE;
   var centerX=(Math.floor(pose.x/s)+0.5)*s;
   var centerY=(Math.floor(pose.y/s)+0.5)*s;
   var best={move:0,turn:0,fire:false};
   var bestCost=Infinity;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var end=botDrivePose(pose,move,turn);
         if(end.blocked) { continue; }
         var dx=end.x-centerX;
         var dy=end.y-centerY;
         var cost=(dx*dx+dy*dy)/(s*s)+0.012*Math.abs(turn)+(move==preferredMove ? 0 : 0.012);
         cost+=botControlCost(move,turn)*0.15;
         if(!botRouteClear(pose,move,turn)) { cost+=1; }
         if(cost<bestCost) { bestCost=cost; best={move:move,turn:turn,fire:false}; }
      }
   }
   return best;
}
function botThreats()
{
   var nearby=[];
   botOwnBurstThreat=false;
   botIncomingGuide=undefined;
   botOwnSeeker=undefined;
   var guidedRange=1.9*_root.SCALE;
   var weapon=myTank.currentWeapon;
   var radius=(weapon=="deathRay" || weapon=="remote" ? 5.4 : 3.2)*_root.SCALE;
   var paths=_root.tacticsPaths();
   for(var i=0;i<paths.length;i++)
   {
      var track=paths[i];
      if(track.safeFor==myTank) { continue; }
      if(track.homingOwner==myTank) { botOwnSeeker=track[0]; }
      if(track[1].beam!=undefined || (Math.abs(track[0].x-myTank._x)<radius && Math.abs(track[0].y-myTank._y)<radius))
      {
         nearby.push(track);
         if(track.guided && botIncomingGuide==undefined &&
            Math.abs(track[0].x-myTank._x)+Math.abs(track[0].y-myTank._y)<guidedRange) { botIncomingGuide=track; }
         if(track.burstOwner==myTank && Math.abs(track[0].x-myTank._x)<1.3*_root.SCALE &&
            Math.abs(track[0].y-myTank._y)<1.3*_root.SCALE) { botOwnBurstThreat=true; }
      }
   }
   var enemy=_root.game["tank"+(1-myTank.playerNumber)];
   var s=_root.SCALE;
   var dx=enemy._x-myTank._x;
   var dy=enemy._y-myTank._y;
   var reach=(_root.tacticsLaserReach()+0.4)*s;
   if(enemy.alive && enemy.currentWeapon=="laser" && enemy.laserReady && dx*dx+dy*dy<=reach*reach)
   {
      nearby.push(botPotentialLaser(enemy,enemy._rotation));
      var toMe=botDifference(botBearing(myTank._x-enemy._x,myTank._y-enemy._y),enemy._rotation);
      var rotate=Math.round(toMe/enemy.turnSpeed);
      if(Math.abs(rotate)>0 && Math.abs(rotate)<=2 && _root.tacticsLine(enemy._x,enemy._y,myTank._x,myTank._y))
      {
         var lead=botPotentialLaser(enemy,enemy._rotation+rotate*enemy.turnSpeed);
         for(var frame=0;frame<Math.abs(rotate);frame++) { lead.unshift(lead[0]); }
         nearby.push(lead);
      }
   }
   return nearby;
}

function botPotentialLaser(enemy, heading)
{
   var s=_root.SCALE;
   var angle=(heading-90)*Math.PI/180;
   var cos=Math.cos(angle);
   var sin=Math.sin(angle);
   var speed=_root.LASERSPEED*s/(50*_root.LASERHITCHECKINTERVALS);
   var track=_root.tacticsLaserTrack({x:enemy._x+cos*s*4.5/16,y:enemy._y+sin*s*4.5/16,vx:cos*speed,vy:sin*speed},_root.LASERDEADLY,_root.LASERLIFETIME);
   track.unfired=true;
   return track;
}
function botSafety(threats, move, turn, steering, horizon, cutoff)
{
   var s=_root.SCALE;
   var frames=horizon==undefined ? 36 : horizon;
   if(threats.length==0)
   {
      return botDrivePose(botCurrentPose(),move,steering>0 ? turn : 0).blocked ? 0 : 25;
   }
   if(turn==0 || steering==undefined) { steering=0; }
   var key=(move+1)+3*(turn+1)+9*steering;
   var saved=botSafetyCache[key];
   if(saved==undefined || saved.threats!=threats)
   {
      saved={threats:threats,pose:botCurrentPose(),margins:[25]};
      if(botSafetyCache!=undefined) { botSafetyCache[key]=saved; }
   }
   var safe=saved.margins[saved.margins.length-1];
   if(saved.margins[frames]!=undefined) { return saved.margins[frames]; }
   if(safe==0 || safe<cutoff) { return safe; }
   var pose=saved.pose;
   var length=0.32*s;
   var alongScale=1/length;
   var crossScale=1/(0.24*s);
   var bound=length*length*safe;
   for(var tick=saved.margins.length;tick<=frames;tick++)
   {
      var steer=tick<=steering ? turn : 0;
      var next=move==0 && steer==0 ? pose : botDrivePose(pose,move,steer);
      if(next.blocked && tick==1) { saved.margins[1]=0; return 0; }
      if(next.blocked && steer!=0)
      {
         next=botDrivePose(pose,0,steer);
         if(next.blocked && move!=0) { next=botDrivePose(pose,move,0); }
      }
      if(!next.blocked) { pose=next; }
      var frameWeight=1+tick*0.014583333;
      for(var i=0; i<threats.length; i++)
      {
         var path=threats[i];
         var point=path[tick];
         if(point==undefined || !point.armed) { continue; }
         var clearance;
         if(point.fromX==undefined) { clearance=_root.tacticsClearance(path,tick,pose.x,pose.y,pose.cos,pose.sin,s); }
         else
         {
            var dx=point.fromX-pose.x;
            var dy=point.fromY-pose.y;
            var vx=point.dx;
            var vy=point.dy;

            var fraction=-(dx*vx+dy*vy)*point.inverse;
            if(fraction>0)
            {
               fraction=fraction<1 ? fraction : 1;
               dx+=vx*fraction;
               dy+=vy*fraction;
            }
            if(dx*dx+dy*dy>bound) { continue; }
            var along=(dx*pose.cos+dy*pose.sin)*alongScale;
            var cross=(dy*pose.cos-dx*pose.sin)*crossScale;
            clearance=along*along+cross*cross;
         }
         var weighted=clearance*frameWeight;
         if(weighted<safe)
         {
            safe=weighted;
            bound=length*length*safe;
         }
      }
      saved.margins[tick]=safe;
      if(safe==0 || safe<cutoff) { break; }
   }
   saved.pose=pose;
   return safe;
}
function botEscape(threats, intendedMove, intendedTurn)
{
   var pose=botCurrentPose();
   var best={move:0,turn:0,value:0};
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var next=botDrivePose(pose,move,turn);
         if(next.blocked) { continue; }
         // The running minimum can only decrease. Room + continuity of intent + guide bonus <= .31.
         var cutoff=bestScore-(botIncomingGuide==undefined ? 0.131 : 0.311);
         var value=botSafety(threats,move,turn,5,36,cutoff);
         if(value<cutoff) { continue; }
         var continuity=value>=1.35 ? botControlCost(move,turn)*0.38 : 0;
         var intended=move==intendedMove && turn==intendedTurn ? 0.07 : 0;
         var room=move!=0 && botRouteClear(pose,move,turn) ? 0.06 : 0;
         var score=value+room+intended-continuity;
         if(botIncomingGuide!=undefined && move!=0 && value>=0.98)
         {
            var a=botIncomingGuide[0]; var b=botIncomingGuide[1];
            var dx=b.x-a.x; var dy=b.y-a.y;
            var x=pose.x-a.x; var y=pose.y-a.y;
            if(x*dx+y*dy>0)
            {
               var before=Math.abs(x*dy-y*dx);
               var after=Math.abs((next.x-a.x)*dy-(next.y-a.y)*dx);
               var stride=_root.SCALE*Math.sqrt(dx*dx+dy*dy);
               if(stride>0) { score+=Math.max(-0.18,Math.min(0.18,2.2*(after-before)/stride)); }
            }
         }
         if(score>bestScore) { bestScore=score; best={move:move,turn:turn,value:value}; }
      }
   }
   return best;
}
function botCoverCost(enemy, x, y)
{
   var cell=_root.tacticsCell(myMaze,x,y);
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y).length;
   var exposed=_root.tacticsAim(enemy,x,y).pressure;
   return exposed*(1.8+Math.max(0,3-exits)*0.54);
}
function botWaypointFor(enemy)
{
   var s = _root.SCALE;
   var cols = myMaze.length;
   var rows = myMaze[0].length;
   var x = Math.max(0,Math.min(cols-1,Math.floor(myTank._x/s)));
   var y = Math.max(0,Math.min(rows-1,Math.floor(myTank._y/s)));
   var ex = Math.max(0,Math.min(cols-1,Math.floor(enemy._x/s)));
   var ey = Math.max(0,Math.min(rows-1,Math.floor(enemy._y/s)));
   if(x == ex && y == ey) { return {x:enemy._x,y:enemy._y}; }
   var distances = _root.distancesForMaze[ex][ey];
   var choices=_root.tacticsExits(myMaze,x,y);
   var best={x:x,y:y,cost:Infinity};
   var current=distances[x][y];
   for(var i=0;i<choices.length;i++)
   {
      var candidate=choices[i];
      var d=distances[candidate.x][candidate.y];
      if(d>=current) { continue; }
      var cx=(candidate.x+0.5)*s;
      var cy=(candidate.y+0.5)*s;
      var cost=d+botCoverCost(enemy,cx,cy)+botMineCost(cx,cy)+botCrateAvoidCost(cx,cy)*0.6;
      if(cost<best.cost) { best=candidate; best.cost=cost; }
   }
   return botLaneWaypoint({x:x,y:y},best);
}
function botLaneWaypoint(from, to)
{
   var s=_root.SCALE;
   if(to.x!=from.x && Math.abs(myTank._y-(from.y+0.5)*s)>0.19*s) { return {x:myTank._x,y:(from.y+0.5)*s}; }
   if(to.y!=from.y && Math.abs(myTank._x-(from.x+0.5)*s)>0.19*s) { return {x:(from.x+0.5)*s,y:myTank._y}; }
   return {x:(to.x+0.5)*s,y:(to.y+0.5)*s};
}
function botCoverWaypoint(enemy)
{
   var s=_root.SCALE;
   var cell=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var choices=_root.tacticsExits(myMaze,cell.x,cell.y);
   var current=botCoverCost(enemy,myTank._x,myTank._y);
   var bestCost=current-0.18;
   var best;
   for(var i=0;i<choices.length;i++)
   {
      var step=choices[i];
      var x=(step.x+0.5)*s;
      var y=(step.y+0.5)*s;
      var distanceToEnemy=Math.abs(x-enemy._x)+Math.abs(y-enemy._y);
      if(distanceToEnemy<0.60*s) { continue; }
      var exits=_root.tacticsExits(myMaze,step.x,step.y);
      var aim=botBearing(x-myTank._x,y-myTank._y);
      var steering=Math.abs(botDifference(aim,myTank._rotation));
      var exposure=botCoverCost(enemy,x,y);
      var escapeAhead=exposure;
      var cost=exposure+Math.min(steering,180-steering)/240+botMineCost(x,y);
      cost+=Math.max(0,2-exits.length)*0.40+Math.max(0,1.4-distanceToEnemy/s)*0.28;
      for(var j=0;j<exits.length;j++)
      {
         var next=exits[j];
         if(next.x==cell.x && next.y==cell.y) { continue; }
         escapeAhead=Math.min(escapeAhead,botCoverCost(enemy,(next.x+0.5)*s,(next.y+0.5)*s));
      }
      cost-=0.25*(exposure-escapeAhead);
      if(cost<bestCost) { best=step; bestCost=cost; }
   }
   return best==undefined ? undefined : botLaneWaypoint(cell,best);
}
function botEnemyTrack(enemy, horizon)
{
   var x=enemy._x;
   var y=enemy._y;
   var vx=botEnemyVX;
   var vy=botEnemyVY;
   var limit=horizon==undefined ? 36 : horizon;
   var old=botForecast[limit];
   if(old!=undefined && old.x==x && old.y==y && old.vx==vx && old.vy==vy && old.maze==myMaze) { return old.track; }
   var track=[{x:x,y:y}];
   botForecast[limit]={x:x,y:y,vx:vx,vy:vy,maze:myMaze,track:track};
   for(var n=1;n<=limit;n++)
   {
      if(vx==0 && vy==0) { track.push(track[track.length-1]); continue; }
      if(!botBodyBlocked(x+vx,y+vy)) { x+=vx; y+=vy; }
      else { vx=0; vy=0; }
      vx *= 0.97021;
      vy *= 0.97021;
      track.push({x:x,y:y});
   }
   return track;
}

function botBulletTime(heading, track, turnFrames, maxFrames, origin)
{
   var s=_root.SCALE;
   var x=origin==undefined ? myTank._x : origin.x;
   var y=origin==undefined ? myTank._y : origin.y;
   if(maxFrames!=undefined && maxFrames<60)
   {
      var dx0=track[0].x-x;
      var dy0=track[0].y-y;
      var reach=s*(0.63+maxFrames*_root.BULLETSPEED/50)+Math.min(turnFrames+maxFrames,track.length-1)*s*0.04;
      if(dx0*dx0+dy0*dy0>reach*reach) { return -1; }
   }
   var reuse=origin==undefined;
   var cache=botBulletPaths;
   if(reuse && (cache==undefined || cache.x!=x || cache.y!=y || cache.maze!=myMaze || cache.scale!=s))
   {
      cache=botBulletPaths={x:x,y:y,maze:myMaze,scale:s,angles:{}};
   }
   var key=((heading%360)+360)%360;
   var path=reuse ? cache.angles[key] : undefined;
   var steps=_root.BULLETHITCHECKINTERVALS;
   if(path==undefined)
   {
      var angle=(heading-90)*Math.PI/180;
      var cos=Math.cos(angle);
      var sin=Math.sin(angle);
      var muzzle=s*4.5/16;
      var velocity=_root.BULLETSPEED*s/(50*steps);
      path={p:{x:x+cos*muzzle,y:y+sin*muzzle,vx:cos*velocity,vy:sin*velocity},xs:[],ys:[],returnAt:Infinity};
      if(reuse) { cache.angles[key]=path; }
   }
   var lifetime=maxFrames==undefined ? 130 : Math.min(173,maxFrames);
   var state=path.p;
   var lastIndex=track.length-1;
   var selfRadius=s*s*0.073;
   var hitRadius=s*s*0.0484;
   for(var tick=1;tick<=lifetime && tick<path.returnAt;tick++)
   {
      var index=tick-1;
      if(index>=path.xs.length)
      {
         _root.tacticsAdvanceProjectile(state,steps);
         var ownX=path.p.x-x;
         var ownY=path.p.y-y;
         if(ownX*ownX+ownY*ownY<selfRadius) { path.returnAt=tick; return -1; }
         if(reuse)
         {
            path.xs.push(path.p.x);
            path.ys.push(path.p.y);
         }
      }
      var target=track[tick+turnFrames<lastIndex ? tick+turnFrames : lastIndex];
      var tx=(reuse ? path.xs[index] : path.p.x)-target.x;
      var ty=(reuse ? path.ys[index] : path.p.y)-target.y;
      if(tx*tx+ty*ty<hitRadius) { return tick+1; }
   }
   return -1;
}

function botShotTime(heading, track, turnFrames, maxFrames, origin)
{
   if(myTank.currentWeapon!="laser") { return botBulletTime(heading,track,turnFrames,maxFrames,origin); }
   var s = _root.SCALE;
   var steps=_root.LASERHITCHECKINTERVALS;
   var speed=_root.LASERSPEED*s/(50*steps);
   var radians=(heading-90)*Math.PI/180;
   var dx=Math.cos(radians);
   var dy=Math.sin(radians);
   var x=origin==undefined ? myTank._x : origin.x;
   var y=origin==undefined ? myTank._y : origin.y;
   var p={x:x+dx*s*4.5/16,y:y+dy*s*4.5/16,vx:dx*speed,vy:dy*speed};
   var hitRadius=s*s*0.0484;
   var lifetime=maxFrames==undefined ? _root.LASERLIFETIME : Math.min(_root.LASERLIFETIME,maxFrames);
   for(var tick=1;tick<=lifetime;tick++)
   {
      var target=track[Math.min(tick+turnFrames,track.length-1)];
      var reachX=Math.abs(p.vx)*steps;
      var reachY=Math.abs(p.vy)*steps;
      if((Math.abs(p.x-x)>reachX+0.36*s || Math.abs(p.y-y)>reachY+0.36*s) &&
         (Math.abs(p.x-target.x)>reachX+0.22*s || Math.abs(p.y-target.y)>reachY+0.22*s))
      {
         _root.tacticsAdvanceProjectile(p,steps);
         continue;
      }
      for(var step=1;step<=steps;step++)
      {
         _root.tacticsProjectileStep(p);
         if(tick==1 && step<_root.LASERDEADLY) { continue; }
         var ownX=p.x-x;
         var ownY=p.y-y;
         var along=(ownX*dx+ownY*dy)/(0.36*s);
         var across=(ownY*dx-ownX*dy)/(0.25*s);
         if(along*along+across*across<1) { return -1; }
         var tx=p.x-target.x;
         var ty=p.y-target.y;
         if(tx*tx+ty*ty<hitRadius) { return tick+step/steps; }
      }
   }
   return -1;
}
function botShot(enemy, track, sight)
{
   var best;
   var base = Math.round(myTank._rotation / 10) * 10;
   var distance = Math.sqrt((enemy._x-myTank._x)*(enemy._x-myTank._x)+(enemy._y-myTank._y)*(enemy._y-myTank._y));
   var shotSpeed = (myTank.currentWeapon == "laser" ? _root.LASERSPEED : _root.BULLETSPEED)*_root.SCALE/50;
   var future = track[Math.min(track.length-1,Math.ceil(distance/shotSpeed))];
   var aim = botBearing(future.x-myTank._x,future.y-myTank._y);
   var directStep = base + Math.round(botDifference(aim,base) / 10) * 10;
   var now = base + Math.round(botDifference(botBearing(enemy._x-myTank._x,enemy._y-myTank._y),base)/10)*10;
   var angles = [base,directStep,directStep-10,directStep+10,now];
   var mirrored=sight==undefined ? botReflectionAngles(base,future) : [];
   for(var j=0;j<mirrored.length;j++) { angles.push(mirrored[j]); }
   for(var i=0; i<5; i++) { angles.push(base + ((botRayIndex+i)%36)*10); }
   botRayIndex = (botRayIndex+5)%36;
   var seen={};
   for(var i=0; i<angles.length; i++)
   {
      var heading = angles[i];
      var key=(heading+360)%360;
      if(seen[key]) { continue; }
      seen[key]=true;
      var turning = Math.round(Math.abs(botDifference(heading,myTank._rotation))/myTank.turnSpeed);
      var horizon=undefined;
      for(var j=0;j<mirrored.length;j++)
      {
         if(heading==mirrored[j] && myTank.currentWeapon=="bullet" && myTank.bulletsFired<=1) { horizon=173; }
      }
      var eta = botShotTime(heading,track,turning,horizon);
      if(eta < 0) { continue; }
      var cost = eta + 1.35*turning + Math.max(0,eta-36)*0.6;
      if(botCanSpend(eta) && (best == undefined || cost < best.cost)) { best = {angle:heading,cost:cost,horizon:horizon}; }
   }
   return best;
}

function botCanSpend(eta, direct)
{
   if(myTank.currentWeapon!="bullet") { return true; }
   var max=_root.settingsMaxBullets;
   var reserve=Math.min(max-1,eta<=19 || (direct && eta<=48) ? 1 : 2);
   return max-myTank.bulletsFired>reserve;
}

function botCloseFire(enemy,sight,threats)
{
   if(myTank.currentWeapon!="bullet" || sight==undefined || sight.distance>1.12 || Math.abs(sight.turn)>32 ||
      !_root.weaponReady(myTank,"bullet") || myTank.triggerReleased==false ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   var pose=botCurrentPose();
   var s=_root.SCALE;
   var speed=_root.BULLETSPEED*s/50;
   var muzzle=s*4.5/16;
   var target=botEnemyTrack(enemy,14);
   for(var tick=1;tick<=14;tick++)
   {
      var distance=muzzle+speed*tick;
      var x=pose.x+pose.cos*distance;
      var y=pose.y+pose.sin*distance;
      if(!_root.tacticsLine(pose.x,pose.y,x,y)) { break; }
      var point={x:x+enemy._x-target[tick].x,y:y+enemy._y-target[tick].y};
      _root.game.localToGlobal(point);
      if(!enemy.hitTest(point.x,point.y,true)) { continue; }
      // Spending the last round or cutting the usual cooldown needs a near-certain close shot.
      if((myTank.bulletsFired>=_root.settingsMaxBullets-1 || botCooldown>0) && tick>10) { return undefined; }
      if(threats.length>0 && botSafety(threats,0,0,0,tick+(botOwnBurstThreat ? 3 : 1))<0.98) { return undefined; }
      return {move:0,turn:0,fire:true,impact:tick,eta:tick,direct:true,closeShot:true};
   }
   return undefined;
}

function botOpening(enemy, enemyAim, standing)
{
   if(botCooldown>0 || standing<1.8 || !botCanSpend(0) || !_root.weaponReady(myTank,myTank.currentWeapon)) { return; }
   if(myTank.currentWeapon!="bullet" && myTank.currentWeapon!="laser") { return; }
   if(myTank.currentWeapon=="laser" && !botLaserLockSafe()) { return; }
   if(myTank.currentWeapon=="bullet" && _root.tacticsShieldActive(enemy)) { return; }
   var track=botEnemyTrack(enemy);
   var impact=botShotTime(myTank._rotation,track,0,7);
   if(impact>=0 && impact+0.25<=enemyAim.eta && botCanSpend(impact))
   {
      return {move:0,turn:0,fire:true,impact:impact};
   }
   var pose=botCurrentPose();
   var bestTime=enemyAim.eta-1.2;
   var best;
   for(var turn=-1;turn<=1;turn+=2)
   {
      if(botDrivePose(pose,0,turn).blocked) { continue; }
      impact=botShotTime(myTank._rotation+turn*myTank.turnSpeed,track,1,6);
      if(impact>=0 && impact+1<bestTime && botCanSpend(impact))
      {
         bestTime=impact+1;
         best={move:0,turn:turn,fire:false};
      }
   }
   return best;
}

function botShotIntent(enemy, standing, sight)
{
   if(myTank.currentWeapon!="bullet" && myTank.currentWeapon!="laser") { return botItemAction(enemy,standing,sight); }
   if(myTank.currentWeapon=="bullet" && sight.distance<1.6 && _root.tacticsShieldActive(enemy)) { return undefined; }
   var ready=_root.weaponReady(myTank,myTank.currentWeapon) && botCanSpend(0);
   if(myTank.currentWeapon=="laser" && ready && !botLaserLockSafe()) { return undefined; }
   var pose=botCurrentPose();
   var phase=_root.localMatchMode=="self" ? myTank.playerNumber : 0;
   var scan=ready && (botTick+phase)%2==1;
   var activePlan=botShotPlan!=undefined && botTick-botShotPlan.tick<=26;
   var track;
   if(ready && (sight!=undefined || scan || activePlan)) { track=botEnemyTrack(enemy); }
   if(ready && botCooldown==0 && myTank.currentWeapon=="laser")
   {
      if(track==undefined) { track=botEnemyTrack(enemy); }
      var laserShot=botLaserIntent(pose,track);
      if(laserShot!=undefined) { return laserShot; }
   }
   if(ready && botCooldown==0 && sight!=undefined && Math.abs(sight.turn)<=14)
   {
      var direct=botShotTime(myTank._rotation,track,0);
      if(direct>=0 && botCanSpend(direct,true)) { return {move:0,turn:0,fire:true,impact:direct,eta:direct,direct:true}; }
   }
   if(ready && sight!=undefined && sight.distance<3.5 && standing>1.35)
   {
      var lead=botDirectLead(pose,sight,track);
      if(lead!=undefined) { return lead; }
   }
   if(ready && sight!=undefined && Math.abs(sight.turn)>14 && Math.abs(sight.turn)<=26 && standing>1.35)
   {
      var nearTurn=sight.turn<0 ? -1 : 1;
      if(!botDrivePose(pose,0,nearTurn).blocked)
      {
         return {move:0,turn:nearTurn,fire:false,realign:true,eta:2+sight.distance*24};
      }
   }
   if(scan)
   {
      var shot=botShot(enemy,track,sight);
      if(shot != undefined && (botShotPlan==undefined || botTick-botShotPlan.tick>17 || shot.cost+4<botShotPlan.cost))
      {
         botShotPlan=shot;
         botShotPlan.tick=botTick;
      }
   }
   if(botShotPlan != undefined && botTick-botShotPlan.tick<=26 && ready)
   {
      var aimDiff=botDifference(botShotPlan.angle,myTank._rotation);
      var aimTurn=aimDiff<0 ? -1 : 1;
      var aimTicks=Math.round(Math.abs(aimDiff)/myTank.turnSpeed);
      if(Math.abs(aimDiff)>2.1 && !botDrivePose(pose,0,aimTurn).blocked)
      {
         var arrival=botShotTime(botShotPlan.angle,track,aimTicks,botShotPlan.horizon);
         if(arrival>=0 && botCanSpend(arrival)) { return {move:0,turn:aimTurn,fire:false,eta:arrival+Math.max(aimTicks,botCooldown)}; }
         botShotPlan=undefined;
      }
      if(Math.abs(aimDiff)<=2.1 && botCooldown==0)
      {
         var impact=botShotTime(myTank._rotation,track,0,botShotPlan.horizon);
         if(impact>=0 && botCanSpend(impact)) { return {move:0,turn:0,fire:true,impact:impact,eta:impact}; }
      }
   }
   if(ready && sight!=undefined && Math.abs(sight.turn)>10 && standing>1.35)
   {
      var heading=sight.turn<0 ? -1 : 1;
      if(!botDrivePose(pose,0,heading).blocked)
      {
         return {move:0,turn:heading,fire:false,realign:true,
            eta:Math.ceil(Math.abs(sight.turn)/myTank.turnSpeed)+sight.distance*16.8};
      }
   }
   if(ready && sight!=undefined && standing>1.65 && botCooldown>0 && botCooldown<=7)
   {
      return {move:0,turn:0,fire:false,eta:botCooldown+sight.distance*16.8};
   }
   return undefined;
}

function botDirectLead(pose, sight, track)
{
   var speed=myTank.currentWeapon=="laser" ? _root.LASERSPEED : _root.BULLETSPEED;
   var travel=Math.max(1,Math.ceil((sight.distance-0.29)*50/speed));
   var target=track[Math.min(track.length-1,travel+3)];
   var delta=botDifference(botBearing(target.x-pose.x,target.y-pose.y),myTank._rotation);
   var turns=Math.round(delta/myTank.turnSpeed);
   if(turns==0 || Math.abs(turns)>19) { return undefined; }
   var turn=turns<0 ? -1 : 1;
   if(botDrivePose(pose,0,turn).blocked) { return undefined; }
   var hit=botShotTime(myTank._rotation+turns*myTank.turnSpeed,track,Math.abs(turns),travel+7);
   if(hit<0 || !botCanSpend(hit,true)) { return undefined; }
   return {move:0,turn:turn,fire:false,realign:true,eta:hit+Math.max(Math.abs(turns),botCooldown)};
}

function botFiringSight(enemy)
{
   var dx=enemy._x-myTank._x;
   var dy=enemy._y-myTank._y;
   var s=_root.SCALE;
   var distance=Math.sqrt(dx*dx+dy*dy)/s;
   var reach=myTank.currentWeapon=="laser" ? _root.tacticsLaserReach() : 6.1;
   if(distance>reach || !_root.tacticsLine(myTank._x,myTank._y,enemy._x,enemy._y)) { return undefined; }
   return {distance:distance,turn:botDifference(botBearing(dx,dy),myTank._rotation)};
}

function botAdvance(enemy)
{
   var pose=botCurrentPose();
   var s=_root.SCALE;
   if(botGoal == undefined || Math.abs(myTank._x-botGoal.x)+Math.abs(myTank._y-botGoal.y)<0.19*s)
   {
      botGoal=botWaypointFor(enemy);
   }
   var goal=botGoal;
   if(botTick%31==0)
   {
      if(botPosition!=undefined && Math.abs(myTank._x-botPosition.x)+Math.abs(myTank._y-botPosition.y)<0.07*s)
      {
         botGoal=undefined;
      }
      botPosition={x:myTank._x,y:myTank._y};
   }
   return botSteerTo(pose,goal);
}
function botSteerTo(pose, goal, allowReverse)
{
   var s=_root.SCALE;
   if(Math.abs(goal.x-pose.x)+Math.abs(goal.y-pose.y)<0.075*s) { return {move:0,turn:0,fire:false}; }
   var direction=botDifference(botBearing(goal.x-myTank._x,goal.y-myTank._y),myTank._rotation);
   if(!allowReverse || (botNavReverse && Math.abs(direction)<73)) { botNavReverse=false; }
   else if(!botNavReverse && Math.abs(direction)>118) { botNavReverse=true; }
   return botDriveTo(pose,goal,botNavReverse ? -1 : 1);
}

function botControlCost(move,turn)
{
   var cost=0;
   if(move*botAppliedMove<0 && botTick-botMovedAt<=4) { cost+=0.44; }
   if(turn*botAppliedTurn<0 && botTick-botTurnedAt<=3) { cost+=0.56; }
   if(move==0 && botAppliedMove!=0 && botTick-botMovedAt<=2) { cost+=0.10; }
   return cost;
}

function botDriveTo(pose, goal, desired)
{
   var s=_root.SCALE;
   var offset=desired<0 ? 180 : 0;
   var distance=Math.sqrt((goal.x-pose.x)*(goal.x-pose.x)+(goal.y-pose.y)*(goal.y-pose.y))/s;
   var original=botDifference(botBearing(goal.x-pose.x,goal.y-pose.y)+offset,pose.angle*180/Math.PI+90);
   if(Math.abs(original)<=7 && botUnwantedCrates.length==0 && botRouteClear(pose,desired,0))
   {
      return {move:desired,turn:0,fire:false};
   }
   var best={move:0,turn:0,fire:false};
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var next=botDrivePose(pose,move,turn);
         if(next.blocked) { continue; }
         var sample=next;
         var closest=distance;
         var obstructed=0;
         var crate=botCrateAvoidCost(next.x,next.y);
         for(var i=1;i<=4;i++)
         {
            var dx=goal.x-sample.x;
            var dy=goal.y-sample.y;
            closest=Math.min(closest,Math.sqrt(dx*dx+dy*dy)/s);
            if(i==4 || closest<0.08) { break; }
            var heading=botDifference(botBearing(dx,dy)+offset,sample.angle*180/Math.PI+90);
            var steer=i<2 && heading*turn>7 ? turn : 0;
            var advance=botDrivePose(sample,move,steer);
            if(advance.blocked) { obstructed=1.1/(i+1); break; }
            crate=Math.max(crate,botCrateAvoidCost(advance.x,advance.y));
            sample=advance;
         }
         var residual=Math.abs(botDifference(botBearing(goal.x-next.x,goal.y-next.y)+offset,next.angle*180/Math.PI+90));
         var gain=(distance-closest)*4+(Math.abs(original)-residual)*0.032;
         if(move!=0 && move!=desired) { gain-=0.26; }
         if(move!=0 && Math.abs(original)>76 && closest>distance-0.13) { gain-=0.52; }
         var score=gain-obstructed-botControlCost(move,turn)-crate;
         if(move==desired && move==botAppliedMove) { score+=0.14; }
         if(turn!=0 && Math.abs(original)<6) { score-=0.14; }
         if(score>bestScore) { bestScore=score; best={move:move,turn:turn,fire:false}; }
      }
   }
   if(best.move==0 && best.turn==0 && distance>0.15) { return botRecenter(pose,desired); }
   return best;
}

function botChooseAction(enemy, standing, contact)
{
   var sight=botFiringSight(enemy);
   var attack=botCloseFire(enemy,sight,botTracks);
   if(attack==undefined) { attack=botShotIntent(enemy,standing,sight); }
   if(attack!=undefined && attack.fire)
   {
      botCoverGoal=botFlankGoal=botGoal=undefined;
      botDecision="attack";
      return attack;
   }
   var missileOut=myTank.currentWeapon=="homing" && !myTank.homingReady;
   var wallDuel=botWallDuel(enemy,sight,missileOut);
   if(wallDuel!=undefined)
   {
      botShotPlan=undefined;
      botDecision=missileOut ? "missile-cover" : "wall-duel";
      return wallDuel;
   }
   if(missileOut)
   {
      var covered=sight==undefined && Math.abs(myTank._x-enemy._x)+Math.abs(myTank._y-enemy._y)>2.2*_root.SCALE;
      var shelter=covered && standing>=1.8 ? undefined : botWeaponPosition(enemy,"homing");
      botDecision="missile-cover";
      return shelter==undefined ? {move:0,turn:0,fire:false} : botSteerTo(botCurrentPose(),shelter,true);
   }
   if(botRearThreat(contact))
   {
      var turnBack=botFaceContact(enemy,contact,botTracks);
      if(turnBack!=undefined && turnBack.clearance>=1.05) { botDecision="face"; return turnBack; }
   }
   if(botRelocation!=undefined) { return botRelocate(); }
   if(myTank.currentWeapon=="mine") { return botMinePosition(enemy); }
   if(contact!=undefined && (contact.range<2.35 || contact.sharedLane) && Math.abs(contact.heading)>77)
   {
      var facing=botFaceContact(enemy,contact,botTracks);
      if(facing!=undefined && facing.clearance>=1.15)
      {
         botShotPlan=undefined;
         botDecision="face";
         return facing;
      }
   }
   var aim=_root.tacticsAim(enemy,myTank._x,myTank._y);
   var cell=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y).length;
   var holdingAmmo=_root.tacticsWeaponStock(myTank)>0.40;
   var exposed=aim.pressure>0.54 || (aim.pressure>0.32 && (!holdingAmmo || exits<=1));
   if(exposed)
   {
      var opening=botOpening(enemy,aim,standing);
      if(opening!=undefined)
      {
         botCoverGoal=undefined;
         botFlankGoal=undefined;
         botDecision="opening";
         return opening;
      }
   }
   if(attack!=undefined && attack.eta<=38 && (!exposed || attack.eta+1<aim.eta))
   {
      botCoverGoal=botFlankGoal=botGoal=undefined;
      botDecision="attack";
      return attack;
   }
   if(botCoverGoal!=undefined && (botTick>=botCoverUntil ||
      Math.abs(myTank._x-botCoverGoal.x)+Math.abs(myTank._y-botCoverGoal.y)<0.19*_root.SCALE)) { botCoverGoal=undefined; }
   if(exposed && botCoverGoal==undefined)
   {
      botCoverGoal=botCoverWaypoint(enemy);
      botCoverUntil=botTick+22;
   }
   if(botCoverGoal!=undefined)
   {
      botShotPlan=undefined;
      botGoal=undefined;
      botDecision="cover";
      return botSteerTo(botCurrentPose(),botCoverGoal,true);
   }
   var pickup=_root.localMatchMode=="self" ? botCratePickup(enemy,standing) : botLaserPickup(enemy,standing);
   if(pickup!=undefined)
   {
      botDecision="pickup";
      return botSteerTo(botCurrentPose(),pickup);
   }
   if(attack!=undefined && (sight!=undefined || myTank.currentWeapon=="deathRay" && attack.realign))
   {
      botDecision="attack";
      return attack;
   }
   var flank=botTryFlank(standing);
   if(flank!=undefined) { return flank; }
   if(attack!=undefined)
   {
      botDecision="attack";
      return attack;
   }
   var engage=botWeaponPosition(enemy,myTank.currentWeapon);
   if(engage!=undefined)
   {
      botDecision="weapon-position";
      return botSteerTo(botCurrentPose(),engage);
   }
   if(sight!=undefined && sight.distance<3.2 && (!_root.weaponReady(myTank,myTank.currentWeapon) || !botCanSpend(0)))
   {
      var turn=sight.turn < -7 ? -1 : (sight.turn>7 ? 1 : 0);
      if(botDrivePose(botCurrentPose(),0,turn).blocked) { turn=0; }
      botDecision="hold";
      return {move:0,turn:turn,fire:false};
   }
   botDecision="position";
   return botAdvance(enemy);
}

function botFireOnMove(enemy, action)
{
   if(action.move==0 || action.fire || botCooldown>0 || !botCanSpend(0) || !_root.weaponReady(myTank,myTank.currentWeapon)) { return false; }
   if(myTank.currentWeapon!="bullet" && myTank.currentWeapon!="laser") { return false; }
   if(myTank.currentWeapon=="laser" && !botLaserLockSafe()) { return false; }
   if(myTank.currentWeapon=="bullet" && _root.tacticsShieldActive(enemy)) { return false; }
   var pose=botDrivePose(botCurrentPose(),action.move,action.turn);
   var range=2.4*_root.SCALE;
   if(pose.blocked || Math.abs(enemy._x-pose.x)+Math.abs(enemy._y-pose.y)>range) { return false; }
   var heading=pose.angle*180/Math.PI+90;
   if(_root.tacticsAngle(Math.atan2(enemy._y-pose.y,enemy._x-pose.x),heading)>23) { return false; }
   var direct=_root.tacticsAngle(Math.atan2(enemy._y-pose.y,enemy._x-pose.x),heading)<=14 &&
      _root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y);
   var impact=botShotTime(heading,botEnemyTrack(enemy),1,direct ? 12 : 6,pose);
   if(impact<0 || !botCanSpend(impact,direct)) { return false; }
   if(botTracks.length==0) { return true; }
   if(botDecision=="evade")
   {
      var first=botManeuver.slice(0,4);
      first.unshift(action);
      return first.length>=3 && botCheckManeuver(botTracks,first)>1.24;
   }
   return botSafety(botTracks,action.move,action.turn,3,7)>1.7;
}

if(((_root.localMatchMode == "human" || _root.localMatchMode == "watch") && this._name == "laikaController1") ||
   (_root.localMatchMode == "self" && (this._name == "localAIController0" || this._name == "localAIController1")))
{
   var botTick = 0;
   var botRayIndex = 0;
   var botCooldown = 0;
   var botShotPlan;
   var botLaserForecast;
   var botGoal;
   var botCoverGoal;
   var botCoverUntil=0;
   var botDecision;
   var botPosition;
   var botNavReverse=false;
   var botAppliedMove=0;
   var botAppliedTurn=0;
   var botMovedAt=0;
   var botTurnedAt=0;
   var botEnemyPrevious;
   var botEnemyVX=0;
   var botEnemyVY=0;
   var botTracks=[];
   var botEnemyCount=-1;
   var botOwnCount=-1;
   var botSafetyCache;
   var botManeuver=[];
   var botPocketCommands=[];
   var botPocketAvoid;
   var botPatterns=[];
   var botPlanWallCache={};
   var botNextSearch=0;
   var botProgress;
   var botFlankGoal;
   var botFlankUntil=0;
   var botFlankRetry=0;
   var botLastShot=0;
   var botReverseRun=0;
   var botHull=[];
   var botHullRadius=0;
   var botOpenRunway;
   var botHullWeapon;
   var botArc;
   var botPoseRoot;
   var botForecast=[];
   var botBulletPaths;
   var botOwnPriorX;
   var botOwnPriorY;
   var botPickupCrate;
   var botCrateScan=0;
   var botPickupProgress;
   var botRejectedCrate;
   var botRejectedCrateUntil=0;
   var botUnwantedCrates=[];
   var botGatlingHidden=0;
   var botOwnBurstThreat=false;
   var botIncomingGuide;
   var botOwnSeeker;
   var botWeaponGoal;
   var botMirrorWalls;
   var botLastMine;
   var botRelocation;
   var botRelocationRetry=0;
   var botCurrentCell;
   var botCellSince=0;
   var botPreviousCell;
   var botRejectedCell;
   var botRejectedUntil=0;
   makeDecisionsAndUpdateGoal = function() { return false; };
   setInputToDoActions = function()
   {
      myTank.forward = myTank.backup = myTank.turnLeft = myTank.turnRight = myTank.fire = false;
      var enemy = _root.game["tank"+(1-myTank.playerNumber)];
      if(!myTank.alive || myMaze == undefined) { return; }
      botTick++;
      if(botTick%14==1) { botFindUnwantedCrates(); }
      if(botHullWeapon!=myTank.currentWeapon)
      {
         if(myTank.currentWeapon!="bullet") { botPickupCrate=botPickupProgress=undefined; }
         if(myTank.currentWeapon=="mine" || botHullWeapon=="mine") { botGoal=botRelocation=undefined; }
         botHullWeapon=myTank.currentWeapon;
         botGatlingHidden=0;
         botWeaponGoal=undefined;
         botPlanWallCache={};
         var hitPoints=myTank.hitPointsFront.concat(myTank.hitPointsRear,myTank.hitPointsLeft,myTank.hitPointsRight);
         botHull=[];
         botHullRadius=0;
         for(var p=0;p<hitPoints.length;p++)
         {
            var x=hitPoints[p].x*myTank._xscale/100;
            var y=hitPoints[p].y*myTank._yscale/100;
            botHull.push({x:x,y:y});
            botHullRadius=Math.max(botHullRadius,Math.sqrt(x*x+y*y));
         }
      }
      botCooldown = Math.max(0,botCooldown-0.416666666666667);
      if(enemy.alive)
      {
         if(botEnemyPrevious != undefined)
         {
            var elapsed=Math.max(1,botTick-botEnemyPrevious.tick);
            var retain=Math.pow(0.48,elapsed);
            botEnemyVX=retain*botEnemyVX+(1-retain)*(enemy._x-botEnemyPrevious.x)/elapsed;
            botEnemyVY=retain*botEnemyVY+(1-retain)*(enemy._y-botEnemyPrevious.y)/elapsed;
         }
         botEnemyPrevious={tick:botTick,x:enemy._x,y:enemy._y};
      }
      var newShot=enemy.bulletsFired>botEnemyCount || myTank.bulletsFired>botOwnCount;
      botEnemyCount=enemy.bulletsFired;
      botOwnCount=myTank.bulletsFired;
      if(newShot || botTick%2==1 || !enemy.alive || botOwnBurstThreat || botIncomingGuide!=undefined) { botTracks=botThreats(); }
      else
      {
         for(var i=0;i<botTracks.length;i++)
         {
            var track=botTracks[i];
            var remainder=track.slice(1);
            remainder.unfired=track.unfired;
            botTracks[i]=remainder;
         }
      }
      botSafetyCache=[];
      var standing=botTracks.length>0 ? botSafety(botTracks,0,0,0) : 25;
      var immediate=standing<2.0 ? botSafety(botTracks,0,0,0,14) : standing;
      var contact=botReadContact(enemy);
      if(myTank.currentWeapon=="gatling" && !myTank.gatlingReady)
      {
         if(_root.tacticsLine(myTank._x,myTank._y,enemy._x,enemy._y)) { botGatlingHidden=0; }
         else { botGatlingHidden++; }
      }
      botTrackProgress();
      botUpdateRelocation(enemy);
      if(botRelocation==undefined) { botUpdateFlank(enemy); }
      var chosen={move:0,turn:0,fire:false};
      botDecision="wait";
      var pocket=botResumePocket();
      if(pocket!=undefined)
      {
         var quick=enemy.alive ? botCloseFire(enemy,botFiringSight(enemy),botTracks) : undefined;
         chosen=quick==undefined ? pocket : quick;
         botDecision=quick==undefined ? "evade" : "attack";
         if(quick!=undefined) { botPocketCommands=[]; }
      }
      else if(immediate<(enemy.alive ? (botIncomingGuide==undefined ? 1.1 : 1.31) : 1.7))
      {
         var close=enemy.alive ? botCloseFire(enemy,botFiringSight(enemy),botTracks) : undefined;
         var exit=close==undefined ? botRelocate() : undefined;
         if(close!=undefined)
         {
            chosen=close;
            botDecision="attack";
            botManeuver=[];
         }
         else if(exit!=undefined && (exit.move!=0 || exit.turn!=0) && botSafety(botTracks,exit.move,exit.turn,3,7)>1.55)
         {
            chosen=exit;
            botManeuver=[];
         }
         else
         {
            botDecision="evade";
            var opening=enemy.alive ? botWallDuel(enemy,botFiringSight(enemy),false) : undefined;
            chosen=opening!=undefined && opening.pocket!=undefined ? opening : botDodge(botTracks,chosen,true);
         }
      }
      else
      {
         if(enemy.alive && _root.aliveCount>1) { chosen=botChooseAction(enemy,immediate,contact); }
         var shotWindow=chosen.closeShot || !botOwnBurstThreat && chosen.fire && immediate>1.8 && chosen.impact<=7;
         var aimWindow=chosen.realign && botSafety(botTracks,chosen.move,chosen.turn,3,8)>1.65;
         if(botTracks.length>0 && !shotWindow && !aimWindow && botSafety(botTracks,chosen.move,chosen.turn,5)<(enemy.alive ? 1.55 : 1.9))
         {
            var escape=botDodge(botTracks,chosen,false);
            if(escape.move!=chosen.move || escape.turn!=chosen.turn || standing<1.3 || botManeuver.length>0)
            {
               chosen=escape;
               botDecision="evade";
            }
         }
         else if(botContinueDodge(chosen,standing))
         {
            chosen=botManeuver.shift();
            botDecision="evade";
         }
         else { botManeuver=[]; }
      }
      if(botClosingPocket(chosen))
      {
         var safer=botPocketEscape(botTracks);
         if(safer!=undefined) { chosen=safer; botDecision="evade"; }
      }
      if(!chosen.fire && chosen.move==0 && chosen.turn==0 && botDecision!="evade" && botTick-botProgress.tick>=14)
      {
         var unstuck=botPocketEscape(botTracks);
         if(unstuck!=undefined) { chosen=unstuck; botDecision="evade"; }
      }
      if(botPocketCommands.length==0) { chosen=botGuardRear(enemy,contact,chosen); }
      chosen=botDefendLaser(enemy,chosen);
      if(chosen.pocket==undefined) { chosen=botAvoidLosingPivot(chosen); }
      if(chosen.pocket!=undefined) { botPocketCommands=chosen.pocket; botManeuver=[]; }
      chosen=botAvoidPocketReturn(chosen,enemy);
      if(chosen.move!=0) { botAppliedMove=chosen.move; botMovedAt=botTick; }
      if(chosen.turn!=0) { botAppliedTurn=chosen.turn; botTurnedAt=botTick; }
      if(chosen.move<0) { botReverseRun=Math.min(80,botReverseRun+1); }
      else if(chosen.move>0) { botReverseRun=Math.max(0,botReverseRun-3); }
      else { botReverseRun=Math.max(0,botReverseRun-1); }
      myTank.forward=chosen.move==1;
      myTank.backup=chosen.move==-1;
      myTank.turnLeft=chosen.turn==-1;
      myTank.turnRight=chosen.turn==1;
      if(chosen.fire || (enemy.alive && botFireOnMove(enemy,chosen)))
      {
         myTank.fire=true;
         if(chosen.dropMine) { botLastMine={x:myTank._x,y:myTank._y}; }
         botLastShot=botTick;
         botReverseRun=0;
         botCooldown=chosen.direct ? 5+Math.min(5,myTank.bulletsFired*2) : 7+Math.min(8,myTank.bulletsFired*2);
         botShotPlan=undefined;
      }
      else if(botKeepGatling(chosen)) { myTank.fire=true; }
      botOwnPriorX=myTank._x;
      botOwnPriorY=myTank._y;
      botSafetyCache=undefined;
   };
}
