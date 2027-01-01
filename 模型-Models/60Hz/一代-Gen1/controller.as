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
   var r=botHullRadius+Math.floor(s/16)+1.001;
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
   return botPoseRoot={ownRoute:true,x:x,y:y,rotation:rotation,angle:angle,cos:Math.cos(angle),sin:Math.sin(angle),blocked:false,
      hull:botHull,maze:myMaze,scale:_root.SCALE,forward:myTank.forwardSpeed,backup:myTank.backUpSpeed,turn:myTank.turnSpeed};
}
// Preserve room to turn before the trigger circle. A vehicle already
// inside the buffer can still rotate and drive out along a safe direction.
function botMineEntry(pose,x,y)
{
   var s=_root.SCALE;
   for(var i=0;i<botZones.length;i++)
   {
      var zone=botZones[i],dx=zone.x-x,dy=zone.y-y;
      if(Math.abs(dx)>0.82*s || Math.abs(dy)>0.82*s) { continue; }
      var d=dx*dx+dy*dy,ox=zone.x-pose.x,oy=zone.y-pose.y;
      if(d>=ox*ox+oy*oy || d>0.82*0.82*s*s) { continue; }
      if(d<0.53*0.53*s*s) { return true; }
      if(!_root.tacticsLine(x,y,zone.x,zone.y)) { continue; }
      var cell=_root.tacticsCell(myMaze,x,y);
      if(_root.tacticsExits(myMaze,cell.x,cell.y).length<3) { return true; }
   }
   return false;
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
   var blocked=botPoseBlocked(x,y,cos,sin) ||
      (pose.ownRoute && botZones.length && botMineEntry(pose,x,y));
   return pose.steps[key]={ownRoute:pose.ownRoute,x:x,y:y,angle:angle,cos:cos,sin:sin,blocked:blocked};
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
   var paths=botBallTracks(_root.tacticsPaths());
   botWideTracks=[];
   var zones=[];
   var zoneKey="";
   for(var i=0;i<paths.length;i++)
   {
      var track=paths[i];
      if(track.safeFor==myTank) { continue; }
      // Placed mines constrain reachable space. Only a detonation within
      // reach is also a timed threat. Never count a dormant mine as a shot.
      if(track.mine!=undefined)
      {
         var mine=track.mine;
         var spot=track[0];
         var dx=spot.x-myTank._x,dy=spot.y-myTank._y;
         var s=_root.SCALE;
         zones.push({x:spot.x,y:spot.y});
         zoneKey+=spot.x+","+spot.y+";";
         if(!mine.detonating || dx*dx+dy*dy>5.76*s*s) { continue; }
      }
      botWideTracks.push(track);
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
   botZones=zones;
   if(botZoneKey!=zoneKey) { botZoneKey=zoneKey; botPoseRoot=undefined; }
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
         // Time discount must never turn a predicted contact into a safe route.
         var weighted=clearance<=1.18 ? clearance : 1.18+(clearance-1.18)*frameWeight;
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
   return botMotionForecast(enemy,horizon==undefined ? 36 : horizon,"turning",1,botEnemyYaw*Math.PI/180,0.97021);
}

function botEnemyPaceTrack(enemy, limit, pace)
{
   return botMotionForecast(enemy,limit,"pace"+pace,pace,0,1);
}

function botMotionForecast(enemy, limit, key, pace, yaw, decay)
{
   var vx=botEnemyVX*pace;
   var vy=botEnemyVY*pace;
   var cache=botForecast[key];
   if(cache==undefined || cache.x!=enemy._x || cache.y!=enemy._y || cache.vx!=vx || cache.vy!=vy ||
      cache.yaw!=yaw || cache.maze!=myMaze || cache.scale!=_root.SCALE)
   {
      cache={x:enemy._x,y:enemy._y,vx:vx,vy:vy,yaw:yaw,maze:myMaze,scale:_root.SCALE,
         track:[{x:enemy._x,y:enemy._y}],views:{},dx:vx,dy:vy};
      botForecast[key]=cache;
   }
   if(cache.views[limit]!=undefined) { return cache.views[limit]; }
   var track=cache.track;
   var point=track[track.length-1];
   var x=point.x;
   var y=point.y;
   vx=cache.dx;
   vy=cache.dy;
   for(var n=track.length;n<=limit;n++)
   {
      if(vx!=0 || vy!=0)
      {
         if(n<=5 && yaw!=0)
         {
            var angle=yaw*(1-n/6);
            var cos=Math.cos(angle);
            var sin=Math.sin(angle);
            var original=vx;
            vx=vx*cos-vy*sin;
            vy=original*sin+vy*cos;
         }
         if(botBodyBlocked(x+vx,y+vy)) { vx=vy=0; }
         else
         {
            x+=vx;
            y+=vy;
            point={x:x,y:y};
            vx*=decay;
            vy*=decay;
         }
      }
      track.push(point);
   }
   cache.dx=vx;
   cache.dy=vy;
   return cache.views[limit]=track.slice(0,limit+1);
}

function botDirectImpact(enemy, pose, track, delay, limit, ray)
{
   var s=_root.SCALE;
   var vx=pose.cos*_root.BULLETSPEED*s/50;
   var vy=pose.sin*_root.BULLETSPEED*s/50;
   var x=pose.x+pose.cos*s*4.5/16;
   var y=pose.y+pose.sin*s*4.5/16;
   var radius=0.115*s*s;
   for(var tick=1;tick<=limit;tick++)
   {
      x+=vx;
      y+=vy;
      var target=track[Math.min(track.length-1,tick+delay)];
      var dx=x-target.x;
      var dy=y-target.y;
      if(dx*dx+dy*dy>=radius) { continue; }
      var point={x:enemy._x+dx,y:enemy._y+dy};
      _root.game.localToGlobal(point);
      if(enemy.hitTest(point.x,point.y,true))
      {
         if(!botDirectRayClear(pose,vx,vy,tick,ray)) { return -1; }
         return tick;
      }
   }
   return -1;
}

function botDirectRayClear(pose,vx,vy,ticks,ray)
{
   if(ray.wall<=ticks) { return false; }
   var steps=_root.BULLETHITCHECKINTERVALS;
   var s=_root.SCALE;
   var muzzleX=pose.x+pose.cos*s*4.5/16;
   var muzzleY=pose.y+pose.sin*s*4.5/16;
   var old=ray.checked/steps;
   if(steps*ticks<=ray.checked) { return true; }
   var startX=muzzleX+vx*old;
   var startY=muzzleY+vy*old;
   var endX=muzzleX+vx*ticks;
   var endY=muzzleY+vy*ticks;
   // A wall-free box can skip the substeps. Expand by the native wall thickness.
   var pad=Math.floor(s/16)+2;
   if(_root.tacticsWallInBox(Math.min(startX,endX)-pad,Math.min(startY,endY)-pad,
      Math.max(startX,endX)+pad,Math.max(startY,endY)+pad))
   {
      for(var step=ray.checked+1;step<=steps*ticks;step++)
      {
         if(_root.tacticsEdge(muzzleX+vx*step/steps,muzzleY+vy*step/steps))
         {
            ray.wall=step/steps;
            ray.checked=step-1;
            return false;
         }
      }
   }
   ray.checked=steps*ticks;
   return true;
}

function botConfirmShot(enemy, action)
{
   var pose=botCurrentPose();
   var moving=action.move!=0 || action.turn!=0;
   if(moving)
   {
      pose=botDrivePose(pose,action.move,action.turn);
      if(pose.blocked) { return false; }
   }
   var delay=moving ? 1 : 0;
   var heading=pose.angle*180/Math.PI+90;
   var remaining=_root.settingsMaxBullets-myTank.bulletsFired;
   if(remaining<=0 || !enemy.alive || _root.tacticsShieldActive(enemy)) { return false; }
   var s=_root.SCALE;
   var dx=enemy._x-pose.x;
   var dy=enemy._y-pose.y;
   var range=Math.sqrt(dx*dx+dy*dy)/s;
   if(range<1.5)
   {
      var close=botCloseImpact(enemy,pose,delay);
      if(close>0 && close<=10 && (remaining>1 || close<=5 || botLastRound(enemy,pose,delay))) { return true; }
   }
   if(remaining<=1) { return false; }
   var direct=action.direct && range<=4.55;
   var flight=Math.ceil(range*50/_root.BULLETSPEED);
   var horizon=direct ? Math.min(125,flight+24) : Math.max(62,Math.min(130,flight+48));
   var trajectory=botEnemyTrack(enemy,horizon+delay);
   var origin=moving ? pose : undefined;
   var ray={checked:0,wall:Infinity};
   var impact=direct ? botDirectImpact(enemy,pose,trajectory,delay,horizon,ray) :
      botBulletTime(heading,trajectory,delay,horizon,origin,enemy);
   if(impact<0 && (!direct || remaining<3 || range>3.4)) { return false; }
   if(impact>0 && impact<=14 && direct) { return true; }
   if(remaining<=2 && (!direct || impact>34)) { return false; }
   var window=impact<0 ? horizon : Math.min(horizon,impact+Math.max(3,Math.ceil(impact/6)));
   var continued=botEnemyPaceTrack(enemy,window+delay,1);
   var braking=botEnemyPaceTrack(enemy,window+delay,0.35);
   if(!direct)
   {

      return botBulletTime(heading,continued,delay,window,origin,enemy)>=0 &&
         botBulletTime(heading,braking,delay,window,origin,enemy)>=0;
   }
   var keepsPace=botDirectImpact(enemy,pose,continued,delay,window,ray)>=0;
   var slowsDown=botDirectImpact(enemy,pose,braking,delay,window,ray)>=0;
   // Preserve ammo at range. Two plausible hit forecasts need not be identical.
   if(impact<0) { return keepsPace && slowsDown; }
   return impact<=29 && remaining>2 && keepsPace || keepsPace && slowsDown ||
      range<=4.25 && remaining>=4 && (keepsPace || slowsDown);
}

function botBulletTime(heading, track, turnFrames, maxFrames, origin, targetTank)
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
   // A pivot changes heading but not origin. The same cached path serves
   // lead, braking and steady-motion checks within this frame.
   var reuse=x==myTank._x && y==myTank._y;
   var cache=botBulletPaths;
   if(reuse && (cache==undefined || cache.x!=x || cache.y!=y || cache.maze!=myMaze || cache.scale!=s))
   {
      cache=botBulletPaths={x:x,y:y,maze:myMaze,scale:s,angles:{}};
   }
   var key=Math.round(((heading%360)+360)%360*100000000);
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
   // Long banks extrapolate the final forecast point far beyond the time
   // the opponent can change lanes. Shorten searches as the magazine fills.
   if(myTank.currentWeapon=="bullet" && botStillTicks<14)
   {
      lifetime=Math.min(lifetime,myTank.bulletsFired==0 ? 116 : myTank.bulletsFired==1 ? 70 : 48);
   }
   var state=path.p;
   var lastIndex=track.length-1;
   var selfRadius=s*s*0.073;
   // With two shots still in play, prefer a body hit beyond the
   // 36-frame forecast. This only affects search, never game collision.
   var hitRadius=s*s*0.0484;
   var farRadius=botStillTicks>=14 ? hitRadius : s*s*(myTank.bulletsFired<2 ? 0.0256 : 0.0196);
   var perFrame=_root.BULLETSPEED*s/50;
   var radius=(targetTank==undefined ? 0.221 : 0.34)*s;
   for(var tick=1;tick<=lifetime && tick<path.returnAt;tick++)
   {
      var index=tick-1;
      if(index>=path.xs.length)
      {
         botBallAdvance(state,steps);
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
      var distance=tx*tx+ty*ty;
      // Once the forecast is stationary, the remaining path length
      // bounds the reachable distance even with reflections.
      if((tick&15)==0 && tick+turnFrames>=lastIndex)
      {
         var reachLeft=(lifetime-tick)*perFrame+radius;
         if(distance>reachLeft*reachLeft) { return -1; }
      }
      if(targetTank==undefined)
      {
         if(distance<(tick<=36 ? hitRadius : farRadius)) { return tick+1; }
      }
      else if(distance<0.115*s*s)
      {
         var point={x:targetTank._x+tx,y:targetTank._y+ty};
         _root.game.localToGlobal(point);
         if(targetTank.hitTest(point.x,point.y,true)) { return tick+1; }
      }
   }
   return -1;
}

function botShotTime(heading, track, turnFrames, maxFrames, origin)
{
   if(myTank.currentWeapon!="laser") { return botBulletTime(heading,track,turnFrames,maxFrames,origin); }
   var s = _root.SCALE;
   var steps=_root.LASERHITCHECKINTERVALS;
   var radians=(heading-90)*Math.PI/180;
   var dx=Math.cos(radians);
   var dy=Math.sin(radians);
   var x=origin==undefined ? myTank._x : origin.x;
   var y=origin==undefined ? myTank._y : origin.y;
   var p=botLaserRay(x,y,heading);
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
         for(var skip=0;skip<steps;skip++) { botLaserStep(p); }
         continue;
      }
      for(var step=1;step<=steps;step++)
      {
         botLaserStep(p);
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
   var base=myTank._rotation;
   var step=myTank.turnSpeed;
   var distance = Math.sqrt((enemy._x-myTank._x)*(enemy._x-myTank._x)+(enemy._y-myTank._y)*(enemy._y-myTank._y));
   var shotSpeed = (myTank.currentWeapon == "laser" ? _root.LASERSPEED : _root.BULLETSPEED)*_root.SCALE/50;
   var future = track[Math.min(track.length-1,Math.ceil(distance/shotSpeed))];
   var aim = botBearing(future.x-myTank._x,future.y-myTank._y);
   var directStep = base + Math.round(botDifference(aim,base)/step)*step;
   var now = base + Math.round(botDifference(botBearing(enemy._x-myTank._x,enemy._y-myTank._y),base)/step)*step;
   var angles = [base,directStep,directStep-step,directStep+step,now];
   var mirrored=sight==undefined ? botReflectionAngles(base,future) : [];
   for(var j=0;j<mirrored.length;j++) { angles.push(mirrored[j]); }
   var headings=Math.ceil(360/step);
   for(var i=0;i<5;i++) { angles.push(base+((botRayIndex+i)%headings)*step); }
   botRayIndex=(botRayIndex+5)%headings;
   // Axis-aligned reflections preserve the absolute velocity on each
   // axis. Reject unreachable headings without stepping through the maze.
   var seen={};
   var minX=Infinity,minY=Infinity;
   var ordinary=myTank.currentWeapon=="bullet";
   if(ordinary)
   {
      for(var n=0;n<track.length;n++)
      {
         minX=Math.min(minX,Math.abs(track[n].x-myTank._x));
         minY=Math.min(minY,Math.abs(track[n].y-myTank._y));
      }
      minX-=0.221*_root.SCALE;
      minY-=0.221*_root.SCALE;
   }
   for(var i=0; i<angles.length; i++)
   {
      var heading = angles[i];
      var key=Math.round(((heading%360)+360)%360*1000000);
      if(seen[key]) { continue; }
      seen[key]=true;
      var turning = Math.round(Math.abs(botDifference(heading,myTank._rotation))/myTank.turnSpeed);
      var horizon=undefined;
      for(var j=0;j<mirrored.length;j++)
      {
         if(heading==mirrored[j] && myTank.currentWeapon=="bullet" && myTank.bulletsFired<=1) { horizon=173; }
      }
      // A bullet costs at least tick + 1 plus turning. Ties retain the earlier heading.
      if(best!=undefined && myTank.currentWeapon=="bullet")
      {
         var limit=Math.ceil(best.cost-1.35*turning)-2;
         if(limit<1) { continue; }
         var search=Math.min(horizon==undefined ? 130 : horizon,limit);
      }
      else { search=horizon; }
      if(ordinary)
      {
         var reach=(search==undefined ? 130 : search)*shotSpeed+_root.SCALE*4.5/16;
         var radians=(heading-90)*Math.PI/180;
         if(minX>reach*Math.abs(Math.cos(radians)) || minY>reach*Math.abs(Math.sin(radians))) { continue; }
      }
      var eta = botShotTime(heading,track,turning,search);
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

// A corner can reverse both velocity components within a few ticks.
// Check the launch pose after every override, including the opening shot.
function botImmediateReturn(enemy,cmd)
{
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   var s=_root.SCALE;
   var line=botProjectedTrail(p,35);
   for(var i=1;i<line.length;i++)
   {
      var b=line[i];
      var dx=b.x-enemy._x,dy=b.y-enemy._y;
      if(dx*dx+dy*dy<0.0324*s*s) { return false; }
      // Rounding at the end of a wall can flip both axes instead of one.
      // Reject a grazing trajectory while a reversal can still reach us.
      if(i<=16)
      {
         var cx=Math.floor(Math.round(b.x/s)*s),cy=Math.floor(Math.round(b.y/s)*s);
         var edge=Math.floor(s/16);
         var ax=cx-b.x,ay=cy-b.y;
         if(ax*p.cos>0 && ay*p.sin>0 && Math.abs(Math.abs(ax)-edge)<=1.4 &&
            Math.abs(Math.abs(ay)-edge)<=1.4 && botGridWall(cx,cy,s)) { return true; }
      }
      dx=b.x-p.x;
      dy=b.y-p.y;
      if(dx*dx+dy*dy<0.0625*s*s) { return true; }
   }
   return false;
}

function botCloseFire(enemy,sight,threats)
{
   if(myTank.currentWeapon!="bullet" || sight==undefined || sight.distance>1.12 || Math.abs(sight.turn)>32 ||
      !_root.weaponReady(myTank,"bullet") || myTank.triggerReleased==false ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   var tick=botCloseImpact(enemy,botCurrentPose(),0);
   if(tick<0 || ((myTank.bulletsFired>=_root.settingsMaxBullets-1 || botCooldown>0) && tick>10)) { return undefined; }
   if(myTank.bulletsFired>=_root.settingsMaxBullets-1 && tick>2 && !botLastRound(enemy,botCurrentPose(),0)) { return undefined; }
   if(threats.length>0 && botSafety(threats,0,0,0,tick+(botOwnBurstThreat ? 3 : 1))<0.98) { return undefined; }
   return {move:0,turn:0,fire:true,impact:tick,eta:tick,direct:true,closeShot:true};
}

function botCloseImpact(enemy,pose,delay)
{
   var s=_root.SCALE;
   var speed=_root.BULLETSPEED*s/50;
   var muzzle=s*4.5/16;
   var target=botEnemyTrack(enemy,14+delay);
   for(var tick=1;tick<=14;tick++)
   {
      var distance=muzzle+speed*tick;
      var x=pose.x+pose.cos*distance;
      var y=pose.y+pose.sin*distance;
      if(!_root.tacticsLine(pose.x,pose.y,x,y)) { break; }
      var point={x:x+enemy._x-target[tick+delay].x,y:y+enemy._y-target[tick+delay].y};
      _root.game.localToGlobal(point);
      if(enemy.hitTest(point.x,point.y,true)) { return tick; }
   }
   return -1;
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
   if(myTank.currentWeapon=="bullet" && sight!=undefined && sight.distance<1.6 && _root.tacticsShieldActive(enemy)) { return undefined; }
   var ready=_root.weaponReady(myTank,myTank.currentWeapon) && botCanSpend(0);
   if(myTank.currentWeapon=="laser" && ready && !botLaserLockSafe()) { return undefined; }
   var pose=botCurrentPose();
   // At 60 Hz the input deadline is shared. Check both seats every ready frame.
   var track;
   if(ready) { track=botEnemyTrack(enemy); }
   if(ready && botCooldown==0 && myTank.currentWeapon=="laser")
   {
      var shift=botLaserShiftAim(enemy,pose);
      if(shift!=undefined) { return shift; }
      var laserShot=botLaserIntent(pose,track);
      if(laserShot!=undefined) { return laserShot; }
   }
   if(ready && botCooldown==0 && sight!=undefined && Math.abs(sight.turn)<=14)
   {
      if(myTank.currentWeapon=="bullet")
      {
         var shot={move:0,turn:0,fire:true,direct:true};
         if(botConfirmShot(enemy,shot))
         {
            shot.impact=Math.max(1,Math.ceil((sight.distance-0.31)*50/_root.BULLETSPEED));
            shot.eta=shot.impact;
            shot.confirmed=true;
            return shot;
         }
      }
      else
      {
         var direct=botShotTime(myTank._rotation,track,0);
         if(direct>=0 && botCanSpend(direct,true)) { return {move:0,turn:0,fire:true,impact:direct,eta:direct,direct:true}; }
      }
   }
   if(ready && sight!=undefined && sight.distance<3.5 && standing>1.35)
   {
      // Keep the long lead forecast separate from the short bank-shot scan.
      var aimTrack=track;
      if(myTank.currentWeapon=="bullet" && sight.distance>1.4)
      {
         aimTrack=botEnemyTrack(enemy,Math.ceil(sight.distance*50/_root.BULLETSPEED)+28);
      }
      var lead=botDirectLead(pose,sight,aimTrack,enemy);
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
   if(ready)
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

// Solve |r + vt| = muzzle + speed*t. Frames and world pixels throughout.
// Forward speed is below bullet speed. Reject teleport samples and use
// the bounded movement forecast when a wall or turn breaks linear motion.
function botInterceptTime(x,y,vx,vy,speed,muzzle)
{
   var a=speed*speed-vx*vx-vy*vy;
   var b=x*vx+y*vy-muzzle*speed;
   var c=x*x+y*y-muzzle*muzzle;
   if(c<=0) { return 0; }
   if(a<=0) { return -1; }
   var root=Math.sqrt(b*b+a*c);
   return b<0 ? c/(root-b) : (root+b)/a;
}

function botDirectLead(pose, sight, track, enemy)
{
   var speed=myTank.currentWeapon=="laser" ? _root.LASERSPEED : _root.BULLETSPEED;
   var travel=Math.max(1,Math.ceil((sight.distance-0.29)*50/speed));
   var target=track[Math.min(track.length-1,travel+3)];
   if(myTank.currentWeapon=="bullet" && sight.distance>1.4)
   {
      var v=speed*_root.SCALE/50,muzzle=_root.SCALE*4.5/16;
      var dx=track[0].x-pose.x,dy=track[0].y-pose.y;
      var vx=botEnemyVX,vy=botEnemyVY;
      var delay=1+Math.abs(Math.round(sight.turn/myTank.turnSpeed));
      var flight=botTracks.length==0 && sight.distance>2.4 && botEnemyYaw==0 && vx*vx+vy*vy>0.00095*_root.SCALE*_root.SCALE ?
         botInterceptTime(dx+vx*delay,dy+vy*delay,vx,vy,v,muzzle) : -1;
      var linear=flight>0 && flight+delay<=track.length-1;
      if(linear)
      {
         var path=botEnemyPaceTrack(enemy,track.length-1,1);
         var at=Math.round(flight+delay);
         var q=path[at];
         linear=Math.abs(q.x-track[0].x-vx*at)+Math.abs(q.y-track[0].y-vy*at)<0.01*_root.SCALE;
         if(linear) { travel=Math.ceil(flight); target=q; track=path; }
      }
      if(!linear)
      {
         // Turning, braking or blocked. Use the collision-aware forecast.
         for(var k=0;k<3;k++)
         {
            var x=target.x-pose.x,y=target.y-pose.y;
            delay=Math.abs(Math.round(botDifference(botBearing(x,y),myTank._rotation)/myTank.turnSpeed));
            travel=Math.max(1,Math.round((Math.sqrt(x*x+y*y)-muzzle)/v));
            target=track[Math.min(track.length-1,travel+delay+1)];
         }
      }
   }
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
   // In unopposed navigation, finish a tight pivot before accelerating
   // into the side wall. Keep translation for live races and open lanes.
   var approach=botSteerTo(pose,goal);
   if(_root.sameFrame && !botRays.length && approach.move && approach.turn &&
      !botAppliedMove && !botSightClear(pose.x,pose.y,enemy._x,enemy._y))
   {
      var error=Math.abs(botDifference(botBearing(goal.x-pose.x,goal.y-pose.y),myTank._rotation));
      if(error>42 && !botDrivePose(pose,0,approach.turn).blocked)
      { return {move:0,turn:approach.turn,fire:false}; }
   }
   return approach;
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

function botCombatOrder(enemy,contact,standing,immediate)
{
   botUpdateRelocation(enemy);
   if(botRelocation==undefined) { botUpdateFlank(enemy); }
   var chosen={move:0,turn:0,fire:false};
   botDecision="wait";
   if(_root.cratesChanged && botHasLaserCrate && botPocketCommands.length>0 &&
      botTracks.length==0 && !myTank.hitSomething && !botJam && enemy.alive &&
      _root.tacticsAim(enemy,myTank._x,myTank._y).pressure<0.32)
   {
      botPocketCommands=[];
   }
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
   if(myTank.currentWeapon=="bullet" && myTank.bulletsFired>=_root.settingsMaxBullets && !chosen.fire &&
      (chosen.move!=0 || chosen.turn!=0) && botDecision!="evade" &&
      enemy.alive && _root.tacticsWeaponStock(enemy)>0 && botFiringSight(enemy)!=undefined)
   {
      var here=botCurrentPose();
      var end=botDrivePose(here,chosen.move,chosen.turn);
      var distance=(here.x-enemy._x)*(here.x-enemy._x)+(here.y-enemy._y)*(here.y-enemy._y);
      if(distance<2.25*_root.SCALE*_root.SCALE &&
         (end.x-here.x)*(enemy._x-here.x)+(end.y-here.y)*(enemy._y-here.y)>0.15)
      {
         var waypoint=botCoverWaypoint(enemy);
         if(waypoint!=undefined)
         {
            var cover=botSteerTo(here,waypoint,true);
            var exit=botDrivePose(here,cover.move,cover.turn);
            if(!exit.blocked) { chosen=cover; }
         }
         else if(!botDrivePose(here,-chosen.move,chosen.turn).blocked) { chosen.move=-chosen.move; }
      }
   }
   // Carry speed through a free pivot. Keep stationary firing and evasion plans intact.
   if(!chosen.fire && chosen.move==0 && chosen.turn && !chosen.realign && !chosen.pocket &&
      !botPocketCommands.length && !botLane && !botCommit && !botJam && !myTank.hitSomething &&
      botDecision!="evade" && botDecision!="clear-wall" && botTick-botMovedAt<=1 && botAppliedMove && (!enemy.ready || botTracks.length==0 && botAppliedMove==1 && botTick>25 && botTick-botProgress.tick>=12) &&
      myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" && enemy.alive &&
      standing>1.8 && (enemy._x-myTank._x)**2+(enemy._y-myTank._y)**2>2.56*_root.SCALE*_root.SCALE &&
      botRouteClear(botCurrentPose(),botAppliedMove,chosen.turn) &&
      botSafety(botTracks,botAppliedMove,chosen.turn,4,14)>1.9)
   {
      chosen.move=botAppliedMove;
   }
   if(botPocketCommands.length==0) { chosen=botGuardRear(enemy,contact,botKeepMomentum(chosen)); }
   chosen=botDefendLaser(enemy,chosen);
   if(chosen.pocket==undefined) { chosen=botAvoidLosingPivot(chosen); }
   if(chosen.pocket!=undefined) { botPocketCommands=chosen.pocket; botManeuver=[]; }
   chosen=botAvoidPocketReturn(chosen,enemy);
   chosen=botGuardCrates(enemy,chosen,standing);
   var sidestep=botEscapeCrossfire(chosen,botTracks);
   if(sidestep!=undefined)
   {
      chosen=sidestep;
      botPocketCommands=sidestep.pocket;
      botManeuver=[];
      botDecision="evade";
   }
   // Reuse the movement solver even in close combat. Keep one trigger owner.
   var duel=botDuel(enemy,chosen);
   if(duel!=undefined) { chosen=duel; }
   else
   {
      chosen=botFaceWhileEvading(enemy,chosen);
      chosen=botCounterfire(enemy,chosen);
   }
   chosen=botDuelChoice(enemy,chosen,standing);
   if(botTracks.length>0) { chosen=botCheckLiveFire(enemy,chosen,standing); }
   chosen=botPositionGuard(enemy,chosen,standing);
   var exchange=botCloseExchange(enemy,chosen,standing);
   if(exchange==undefined) { exchange=botReleaseTurn(enemy,chosen,standing); }
   var fire=false;
   if(exchange!=undefined)
   {
      chosen=exchange;
      fire=chosen.fire;
   }
   else
   {
      fire=myTank.triggerReleased && (chosen.fire || (enemy.alive && botFireOnMove(enemy,chosen)));
      if(fire && myTank.currentWeapon=="bullet" && enemy.alive && !chosen.confirmed && !chosen.closeShot)
      {
         fire=botConfirmShot(enemy,chosen);
      }
   }
   var refined=botRefineFire(enemy,chosen,fire,standing);
   if(refined!=undefined) { fire=refined; chosen.fire=fire; }
   var finalOrder=botReviewPlan(enemy,chosen,fire,standing);
   // A near wall tip has two bounce hypotheses. Resolve it before
   // building a long route that assumes only the nominal trajectory.
   var earlyTip=botTips.length && !finalOrder.fire ? botGuardTip(finalOrder.action) : undefined;
   if(!earlyTip) { finalOrder=botLaneOrder(enemy,finalOrder,standing); }
   chosen=finalOrder.action;
   fire=finalOrder.fire;
   // Every trigger path, including snap shots and changes of direction
   // made while escaping, must justify spending the last slot.
   if(fire && myTank.currentWeapon=="bullet" && myTank.bulletsFired==_root.settingsMaxBullets-1 &&
      !botReserveShot(enemy,chosen))
   {
      fire=false;
      botCommit=undefined;
      if(!botLane)
      {
         botDecision="reserve";
         chosen=botPositionGuard(enemy,{move:chosen.move,turn:chosen.turn,fire:false},standing);
      }
   }
   var approach=botApproachBend(enemy,fire);
   if(approach)
   {
      chosen=approach;
      fire=approach.fire;
      botDecision="approach";
      botShotPlan=botCommit=botRelocation=undefined;
   }
   var field=earlyTip ? undefined : botFieldGuard(enemy,chosen,standing);
   if(field)
   {
      if(!enemy.alive || chosen.move!=field.move || chosen.turn!=field.turn) { fire=false; }
      chosen=field;
      botDecision="field-escape";
      botManeuver=[];
      botPocketCommands=[];
      botLane=botCommit=undefined;
   }
   var tip=earlyTip || botGuardTip(chosen);
   if(tip)
   {
      chosen=tip;
      fire=false;
      botFieldPlan=botLane=botCommit=undefined;
      botManeuver=[];
      botPocketCommands=[];
      botDecision="tip-escape";
   }
   if(enemy.currentWeapon=="laser" || myTank.currentWeapon=="laser")
   {
      var escape=botBeamEscape(chosen);
      if(escape==undefined && enemy.alive && enemy.currentWeapon=="laser" && enemy.laserReady &&
         myTank.currentWeapon=="bullet" && !fire)
      {
         escape=botLaserExit(enemy,chosen);
      }
      if(escape!=undefined)
      {
         chosen=escape;
         fire=false;
         botManeuver=[];
         botPocketCommands=[];
         botFieldPlan=botLane=botCommit=botShotPlan=undefined;
         botDecision="laser-escape";
      }
   }
   return botChooseOrder(enemy,botOffer("route",chosen,fire,botDecision),standing);
}

function botTrigger(enemy,order)
{
   var chosen=order.action,fire=order.fire;
   if(!fire && order.reason!="reserve" && order.source!="opening" && botDecision!="laser-escape" && botDecision!="tip-escape" && botDecision!="wait-aim" && botDecision!="breakout" && botDecision!="fine-aim" && botDecision!="save-finish" && botPassingShot(enemy,chosen)) { fire=true; botDecision="passing-shot"; }
   // The selected command is the only pose allowed to launch a shot.
   var lastRound=myTank.currentWeapon=="bullet" && myTank.bulletsFired==_root.settingsMaxBullets-1;
   // A steering order can already have the best firing angle. Submit
   // that exact pose to the same last-round checks without changing course.
   if(!fire && lastRound && myTank.ready && myTank.triggerReleased &&
      !botPendingShot && !botTips.length && botTick-botLastShot>=12 && enemy.alive &&
      enemy.currentWeapon=="bullet" && (botStillTicks>=6 || botStillTicks>=1 && Math.abs(botEnemyYaw)>0.7*enemy.turnSpeed))
   {
      var bore=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
      var distance=Math.hypot(enemy._x-bore.x,enemy._y-bore.y)/_root.SCALE;
      var dx=enemy._x-bore.x,dy=enemy._y-bore.y;
      var centered=dx*bore.cos+dy*bore.sin>0 && Math.abs(dx*bore.sin-dy*bore.cos)<0.075*_root.SCALE;
      if((centered || botDecision=="align") && !bore.blocked && distance<1.85 && botSightClear(bore.x,bore.y,enemy._x,enemy._y))
      {
         var lined={move:chosen.move,turn:chosen.turn,direct:true,impact:Math.max(1,(distance-4.5/16)*50/_root.BULLETSPEED)};
         if(botReserveShot(enemy,lined)) { chosen=lined; fire=true; botDecision="aligned-shot"; }
      }
   }
   // A retreat can already be aligned before the steering plan asks
   // to shoot. Let the normal reserve and return checks arbitrate it.
   if(!fire && lastRound && enemy.alive && enemy.ready && enemy.currentWeapon=="bullet" &&
      myTank.triggerReleased && myTank.ready && !botPendingShot && !botTips.length &&
      botTick-botLastShot>10 && botStillTicks<5 && !_root.tacticsShieldActive(enemy))
   {
      var pose=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
      var range=Math.hypot(enemy._x-pose.x,enemy._y-pose.y)/_root.SCALE;
      // Extend the last-slot reply only on a converging, centered shot.
      var intercept=range<1.85 && (enemy._x-pose.x)*botEnemyVX+(enemy._y-pose.y)*botEnemyVY<0 &&
         Math.abs((enemy._x-pose.x)*pose.sin-(enemy._y-pose.y)*pose.cos)<0.075*_root.SCALE &&
         botSightClear(pose.x,pose.y,enemy._x,enemy._y);
      if((range<1.5 || intercept) && !pose.blocked &&
         Math.abs(botDifference(botBearing(pose.x-enemy._x,pose.y-enemy._y),enemy._rotation))<20 &&
         Math.abs(botDifference(botBearing(enemy._x-pose.x,enemy._y-pose.y),pose.angle*180/Math.PI+90))<5)
      {
         var reply={move:chosen.move,turn:chosen.turn,direct:true,impact:Math.max(1,(range-4.5/16)*50/_root.BULLETSPEED)};
         if(botReserveShot(enemy,reply)) { chosen=reply; fire=true; botDecision="reply"; }
      }
   }
   if(!fire && _root.sameFrame && enemy.alive && myTank.ready && myTank.triggerReleased && !botPendingShot &&
      myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" && !lastRound &&
      botTick-botLastShot>=5 && botTick-botLastShot<=16 && botRays.length>=5 &&
      !enemy.ready && !_root.tacticsShieldActive(enemy) && Math.abs(botEnemyYaw)>0.5*enemy.turnSpeed)
   {
      var follow=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
      if(!follow.blocked && Math.hypot(enemy._x-follow.x,enemy._y-follow.y)<1.45*_root.SCALE &&
         Math.abs(botDifference(botBearing(enemy._x-follow.x,enemy._y-follow.y),follow.angle*180/Math.PI+90))<16)
      {
         var hit=botWindowConfirmed(enemy,follow,24);
         if(hit>0) { chosen={move:chosen.move,turn:chosen.turn,direct:true,impact:hit};fire=true;botDecision="turn-window"; }
      }
   }
   if(!fire && !lastRound && order.source!="opening" &&
      (botDecision=="position" || botDecision=="relocate" || botDecision=="flank" ||
       botDecision=="attack" || botDecision=="cover" || botDecision=="bank-turn"))
   {
      var bankNet=botBankNet(enemy,chosen);
      if(bankNet) { chosen=bankNet;fire=true;botDecision="bank-net"; }
   }
   var pursuit;
   if(!fire && lastRound && !botPendingShot && myTank.triggerReleased && !_root.tacticsShieldActive(enemy))
   {
      pursuit=botPursuitReply(enemy,chosen);
      if(pursuit) { chosen=pursuit; fire=true; botDecision="pursuit-reply"; }
   }
   if(fire && lastRound && chosen!=lined && !pursuit && !botReserveShot(enemy,chosen))
   {
      fire=false; botCommit=undefined; botDecision="reserve";
   }
   if(fire && (botRimShot(enemy,chosen) || botWastefulShot(enemy,chosen) || botKeepReserve(enemy,chosen)))
   {
      fire=false;
      botCommit=botShotPlan=undefined;
      botDecision="hold-bank";
   }
   if(fire && botOverlappingFire(enemy,chosen))
   {
      fire=false;
      botCommit=botShotPlan=undefined;
      botDecision="hold-lane";
   }
   if(fire && botRiskyReturn(enemy,chosen)) { fire=false; botCommit=undefined; botDecision="hold-return"; }
   // All attack routes, including firing on the move, must agree
   // with the final heading after the pending input has executed.
   if(fire && myTank.currentWeapon=="laser" && !botLaserConfirm(enemy,chosen))
   {
      fire=false;
      botShotPlan=undefined;
      botDecision="laser-track";
   }
   if(fire && myTank.currentWeapon=="bullet" && botPendingShot) { fire=false; botDecision="pending-shot"; }
   if(fire && myTank.currentWeapon=="bullet" && botImmediateReturn(enemy,chosen))
   {
      fire=false;
      botCommit=botShotPlan=undefined;
      botDecision="hold-return";
   }
   // Do not spend the penultimate shell on another long, exposed
   // intercept while a ready rival can advance through our line.
   if(fire && myTank.currentWeapon=="bullet" && enemy.alive && enemy.ready && enemy.currentWeapon=="bullet" &&
      myTank.bulletsFired==_root.settingsMaxBullets-2 && botTick-botLastShot<36 &&
      Math.hypot(enemy._x-myTank._x,enemy._y-myTank._y)>1.65*_root.SCALE &&
      botStillTicks<10 && !chosen.closeShot && !botLaneHit(botRays,botCurrentPose(),1,16,1.2))
   {
      fire=false;
      botDecision="hold-pair";
      botCommit=botShotPlan=undefined;
   }
   if(fire && !botBudgetAllows(enemy,chosen))
   {
      fire=false;botCommit=botShotPlan=undefined;botDecision="slot-budget";
   }
   if(fire && !botBankWindow(enemy,chosen))
   {
      fire=false;botCommit=botShotPlan=undefined;botDecision="bank-review";
   }
   // Late intercept proposals share the same close-range brake test.
   if(fire && myTank.currentWeapon=="bullet" && enemy.alive && enemy.currentWeapon=="bullet" &&
      botStillTicks<5 && botRunTicks<10 && !chosen.bank && botTick>7)
   {
      var shotPose=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
      var sx=enemy._x-shotPose.x,sy=enemy._y-shotPose.y;
      var radius=Math.hypot(sx,sy)/_root.SCALE;
      if(radius>0.65 && radius<1.25 && sx*shotPose.cos+sy*shotPose.sin>0 &&
         Math.abs(sx*shotPose.sin-sy*shotPose.cos)>0.15*_root.SCALE &&
         Math.abs(botDifference(botBearing(sx,sy),shotPose.angle*180/Math.PI+90))<32 &&
         Math.abs(botDifference(botBearing(-sx,-sy),enemy._rotation))>10+2*enemy.turnSpeed &&
         botSightClear(shotPose.x,shotPose.y,enemy._x,enemy._y))
      {
         var paths=botOpenExits(enemy,32);
         if(paths && botPair(shotPose,paths,32,1).coverage<0.38)
         {
            fire=false;
            botCommit=botShotPlan=undefined;
            botDecision="track-brake";
         }
      }
   }
   return fire;
}

// Candidate proposals share one observation. Only the winner owns its route.
// Scores are computed only when two different commands compete.
function botOffer(source,cmd,fire,reason)
{
   return {source:source,action:cmd,fire:!!fire,reason:reason,score:0};
}

function botSameDrive(a,b)
{
   return a.move==b.move && a.turn==b.turn;
}

// Search a full turn-and-drive response before falling back to short
// reactions. Validate remaining commands against every observed bounce.
function botCrossThreat(enemy,changed)
{
   // This trajectory starts with a command applied in the current tick.
   // Queued controls use the original delayed-input escape planner.
   if(!_root.sameFrame || myTank.currentWeapon!="bullet" || myTank.remoteControlling || !botRays.length ||
      botRays.length!=botWideTracks.length || botTips.length || botZones.length || botUnwantedCrates.length)
   { botCrossPlan=undefined; return; }
   var here=botCurrentPose();
   if(botCrossPlan)
   {
      var c=botCrossPlan;
      if(c.tick+1==botTick && c.index<c.moves.length && botCrossCost(here,enemy,c.moves,c.index)<0.48 && botLaneCheck(here,c.moves,c.index,Math.max(24,c.moves.length-c.index+15)))
      {
         c.tick=botTick;
         return c.moves[c.index++];
      }
      botCrossPlan=undefined;
   }
   if(changed && enemy.currentWeapon=="bullet" && (!myTank.ready || Math.abs(botDifference(botBearing(enemy._x-here.x,enemy._y-here.y),myTank._rotation))>15*myTank.turnSpeed))
   {
      var exit=botBankExit(here,enemy);
      if(exit)
      {
         botCrossPlan={moves:exit,index:1,tick:botTick};
         botFieldPlan=botLane=botCommit=botShotPlan=botBreakout=undefined;
         return exit[0];
      }
   }
   if(!enemy.alive || !enemy.ready || botLane || botFieldPlan || myTank.bulletsFired<3 || !changed && botTick<botCrossRetry) { return; }
   var hit=botLaneHit(botRays,here,1,46,1.28);
   if(!hit || hit<18) { return; }
   var direct=false;
   for(var v=0;v<botRays.length;v++)
   {
      var ray=botRays[v],head=ray.points[ray.offset],later=ray.points[ray.offset+hit];
      if(!ray.own && later && head.vx==later.vx && head.vy==later.vy &&
         Math.abs(head.vx*here.sin-head.vy*here.cos)<0.008*_root.SCALE &&
         Math.hypot(later.x-here.x,later.y-here.y)<0.36*_root.SCALE) { direct=true; }
   }
   if(!direct) { return; }
   var s=_root.SCALE;
   var close=Math.hypot(enemy._x-here.x,enemy._y-here.y)/s;
   if(enemy.alive && myTank.ready && close<1.2 && Math.abs(botDifference(botBearing(enemy._x-here.x,enemy._y-here.y),myTank._rotation))<16) { return; }
   var best,high=-Infinity;
   var limit=Math.min(44,hit+6);
   botCrossRetry=botTick+5;
   for(var turn=-1;turn<=1;turn+=2)
   {
      for(var m=-1;m<=1;m+=2)
      {
         for(var j=0;j<9;j++)
         {
            var rotate=j==0 ? 0 : 4+4*((j-1)%4);
            if(rotate>=hit && j>4 || !rotate && turn==1) { continue; }
            var p=here,cmds=[];
            for(var t=1;t<=limit;t++)
            {
               var steer=t<=rotate ? turn : 0;
               var drive=t<=rotate && j>4 ? 0 : m;
               var q=botDrivePose(p,drive,steer);
               if(q.blocked || !botLaneSafe(q,t) || !botLaneSafe(p,t)) { break; }
               cmds.push({move:drive,turn:steer,fire:false});
               p=q;
               if(t<Math.max(6,hit-18) || (t%4 && t!=limit)) { continue; }
               if(botLaneHit(botRays,p,t+1,hit+30,1.6)) { continue; }
               var facing=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
               var cover=!enemy.alive || !botSightClear(p.x,p.y,enemy._x,enemy._y);
               var pocket=botPocketCost(enemy,p.x,p.y);
               var value=(cover && !pocket ? 4 : 0)-2*pocket-botBlindRisk(p.x,p.y)*9-botEdgeCost(p)*6-t*0.036-(cover ? 0 : Math.min(90,facing)*0.026);
               if(!cover && enemy.ready)
               {
                  var yaw=Math.abs(botDifference(botBearing(p.x-enemy._x,p.y-enemy._y),enemy._rotation));
                  value+=Math.min(35,yaw)*0.06;
               }
               var penalty=botCrossCost(here,enemy,cmds,0);
               if(penalty>=0.48) { break; }
               value-=4*penalty;
               if(value>high) { best=cmds.slice();high=value; }
               break;
            }
         }
      }
   }
   if(best)
   {
      botManeuver=[];botPocketCommands=[];botFieldPlan=botLane=botCommit=botShotPlan=undefined;
      botCrossPlan={moves:best,index:1,tick:botTick};
      return best[0];
   }
}

// A direct opportunity can be taken on the selected drive even while
// another subsystem is aligning or recovering from an earlier shot.
function botReflex(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.ready || !botRays.length || !myTank.ready || !myTank.triggerReleased || !enemy.alive || botPendingShot ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      _root.tacticsShieldActive(enemy) || botTick-botLastShot<6 || botTips.length ||
      botLane || botFieldPlan || botPocketCommands.length || botTick<10) { return; }
   var s=_root.SCALE,x=enemy._x-myTank._x,y=enemy._y-myTank._y;
   var gap=Math.hypot(x,y)/s;
   if(gap>1.58 || gap<0.42 || Math.abs(botDifference(botBearing(x,y),myTank._rotation))>18 ||
      !botSightClear(myTank._x,myTank._y,enemy._x,enemy._y)) { return; }
   var here=botCurrentPose(),slots=_root.settingsMaxBullets-myTank.bulletsFired;
   var limit=Math.ceil((gap+0.28)*50/_root.BULLETSPEED);
   var track=botEnemyTrack(enemy,limit+2),brake=botEnemyPaceTrack(enemy,limit+2,0.15);
   var best,low=Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      var p=botDrivePose(here,cmd.move,turn);
      if(p.blocked) { continue; }
      var test=botMeasureAim(p,track,limit,brake);
      var coast=Math.sqrt(test.miss)/s,slow=Math.sqrt(test.slow)/s;
      var miss=0.62*coast+0.38*slow;
      if(coast>0.115 || miss>(slots==1 ? 0.075 : 0.108) || miss>=low || test.time>31 ||
         turn!=cmd.turn && botSafety(botTracks,cmd.move,turn,2,16)<1.55 ||
         !botDirectRayClear(p,test.vx,test.vy,test.time,{checked:0,wall:Infinity})) { continue; }
      var aim={move:cmd.move,turn:turn,direct:true,fire:true,impact:test.time};
      if(botGuardCrates(enemy,aim,2,true)!=aim) { continue; }
      low=miss;best=aim;
   }
   return best;
}



// An obstructed centre line does not protect the side of a tank.
// Test reachable gun headings against the actual oriented hull.
function botCornerGuard(enemy)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet" ||
      myTank.currentWeapon!="bullet" || myTank.remoteControlling || botStillTicks<3 ||
      botTips.length || botZones.length || botUnwantedCrates.length || botLane || botFieldPlan ||
      !botRays.length || botRays.length!=botWideTracks.length || myTank.bulletsFired<3) { return; }
   var p=botCurrentPose(),s=_root.SCALE,dx=p.x-enemy._x,dy=p.y-enemy._y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap>1.65 || gap<0.75 || Math.abs(botDifference(botBearing(dx,dy),enemy._rotation))>32 ||
      botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
   var limit=Math.ceil(gap*50/_root.BULLETSPEED)+3;
   var threats=[];
   for(var k=-4;k<=4;k++)
   {
      var a=(enemy._rotation+k*enemy.turnSpeed-90)*Math.PI/180;
      var trail=botProjectedTrail({x:enemy._x,y:enemy._y,cos:Math.cos(a),sin:Math.sin(a)},limit);
      for(var i=1;i<=limit;i++)
      {
         if(_root.tacticsClearance(trail,i,p.x,p.y,p.cos,p.sin,s)<1.25)
         { threats.push(trail);break; }
      }
   }
   if(!threats.length) { return; }
   var high=-Infinity,best;
   for(var turn=-1;turn<=1;turn++)
   {
      for(var drive=-1;drive<=1;drive+=2)
      {
         var q=p,steps=[];
         for(var t=1;t<=14;t++)
         {
            var steer=t<=8 ? turn : 0;
            q=botDrivePose(q,drive,steer);
            if(q.blocked || !botLaneSafe(q,t)) { break; }
            steps.push({move:drive,turn:steer,fire:false});
            if(t<6 || t%2 || botLaneHit(botRays,q,t+1,limit+8,1.5) || botSightClear(q.x,q.y,enemy._x,enemy._y)) { continue; }
            var margin=4;
            for(var j=0;j<threats.length;j++)
            {
               for(var h=t;h<=limit;h++)
               { margin=Math.min(margin,_root.tacticsClearance(threats[j],h,q.x,q.y,q.cos,q.sin,s)); }
            }
            if(margin<1.6) { continue; }
            var facing=Math.abs(botDifference(botBearing(enemy._x-q.x,enemy._y-q.y),q.angle*180/Math.PI+90));
            var score=margin-t*0.05-facing*0.012-botEdgeCost(q)*3;
            if(score>high) { high=score;best=steps.slice(); }
         }
      }
   }
   if(best)
   {
      botRelocation=botShotPlan=botCommit=undefined;
      botCrossPlan={moves:best,index:1,tick:botTick};
      return best[0];
   }
}

function botRateOrder(option,enemy,here,gap,guarded)
{
   var cmd=option.action,pose=here,low=1.6;
   for(var t=1;t<=10;t++)
   {
      var next=botDrivePose(pose,t<=5 ? cmd.move : 0,t<=3 ? cmd.turn : 0);
      if(next.blocked)
      {
         if(t==1) { option.blocked=true; return -100; }
         break;
      }
      pose=next;
      low=Math.min(low,botFieldRoom(pose,t),botManeuverMargin(botTips,t+1,pose));
   }
   var angle=Math.abs(botDifference(botBearing(enemy._x-pose.x,enemy._y-pose.y),pose.angle*180/Math.PI+90));
   option.clearance=low;
   option.error=angle;
   var score=low<1.01 ? -12+low*5 : 2*low;
   if(gap<2.2)
   {
      // Compare the two firing windows in game ticks, including the next
      // free slot. A turn away from a ready gun has an immediate cost.
      var ex=enemy._x-pose.x,ey=enemy._y-pose.y;
      var rival=Math.abs(botDifference(botBearing(-ex,-ey),enemy._rotation));
      var ourTurn=angle/myTank.turnSpeed,enemyTurn=rival/enemy.turnSpeed;
      score-=Math.min(angle,120)*0.018;
      if(enemy.ready && enemyTurn<8 && botSightClear(pose.x,pose.y,enemy._x,enemy._y))
      {
         var delay=option.fire ? 0 : (myTank.ready ? ourTurn : 12);
         var lost=Math.max(0,Math.min(12,delay-enemyTurn));
         option.exposure=lost;
         score-=lost*0.19;
      }
   }
   if(guarded && gap<2 && !option.fire) { score-=3.4*botDuelExposure(pose,enemy,5); }
   if(option.fire) { score+=cmd.closeShot || cmd.impact<=10 ? 4 : (cmd.direct ? 1.9 : 1.15); }
   if((option.source=="route" || option.source=="counter") && guarded) { score+=1.4; }
   if(option.source=="reflex" && option.fire) { score+=1.5; }
   if(option.source=="timing" && !option.veto) { score+=0.65+cmd.quality; }
   if(option.source=="bearing") { score+=0.35; }
   if(option.source=="contact") { score+=0.32; }
   if(option.source=="pressure") { score+=0.22; }
   if(option.reason=="breakout") { score+=1.55; }
   if(!myTank.ready && enemy.ready && gap<1.85 && cmd.move && !option.fire)
   {
      var range=Math.hypot(pose.x-enemy._x,pose.y-enemy._y)/_root.SCALE;
      if(range<gap && botSightClear(pose.x,pose.y,enemy._x,enemy._y))
      { score-=Math.min(4,25*(gap-range)); }
   }
   return score;
}

function botChooseOrder(enemy,route,standing)
{
   var base=route.action;
   if(route.reason=="relocate" && !route.fire)
   {
      var shelter=botCornerGuard(enemy);
      if(shelter) { botDecision="corner-guard";return botOffer("guard",shelter,false,botDecision); }
   }
   var offers=[route];
   var reflex=botReflex(enemy,base);
   if(reflex) { offers.push(botOffer("reflex",reflex,true,"reflex")); }
   if(!route.fire && !reflex && route.reason!="tip-escape")
   {
      var split=botSplitExit(enemy,base);
      if(split) { offers.push(botOffer("counter",split,true,"split-exit")); }
   }
   var guarded=!!(botLane || botFieldPlan || botPocketCommands.length);
   var live=enemy.alive && myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" && !myTank.remoteControlling;
   var tip=route.reason=="tip-escape";
   if(live && !route.fire && route.reason=="evade")
   {
      var arc=botCounterArc(enemy,base);
      if(arc)
      {
         base=arc;
         route=botOffer("route",arc,false,"counter-arc");
         offers=[route];botDecision=route.reason;
      }
   }
   if(live && !route.fire && (route.reason=="counter-arc" || tip || guarded || route.reason=="escape" || route.reason=="evade" ||
      route.reason=="breakout" || route.reason=="field-escape" || route.reason=="lane-escape"))
   {
      var reply=botEscapeReply(enemy,base);
      if(reply) { offers.push(botOffer("counter",reply,true,"evade-counter")); }
   }
   var pressure,contact,bearing;
   if(live && !tip)
   {
      var commit=botCommit;
      var result=botPressureOrder(enemy,base,route.fire,standing);
      var proposedCommit=botCommit;
      botCommit=commit;
      if(result.cmd!=base || result.fire!=route.fire || botDecision!=route.reason)
      {
         pressure=botOffer("pressure",result.cmd,result.fire,botDecision);
         offers.push(pressure);
      }
      botDecision=route.reason;
      // A shot veto applies to this exact muzzle, never to another heading.
      if(pressure && !pressure.fire && route.fire && botSameDrive(base,pressure.action))
      {
         route.fire=false;
         route.reason=pressure.reason;
      }
      botDecision=route.reason;
      contact=botContactOrder(enemy,base,route.fire,standing);
      // A pressure forecast declining to fire is not a global veto.
      // Independently validated intercepts still pass the shared trigger checks.
      if(contact) { offers.push(botOffer("contact",contact,contact.fire,contact.reason)); }
      botDecision=route.reason;
      if(!route.fire)
      {
         bearing=botMaintainBearing(enemy,base);
         if(bearing!=base) { offers.push(botOffer("bearing",bearing,false,botDecision)); }
      }
   }
   // A field route owns the drive, not the trigger. Evaluate its muzzle
   // even if the movement planner never requested an attack.
   if(live && guarded && !tip && !route.fire && (!contact || !contact.fire) &&
      (!pressure || pressure.reason!="wait-aim" && pressure.reason!="save-finish") &&
      myTank.triggerReleased && myTank.ready && !botPendingShot && !_root.tacticsShieldActive(enemy))
   {
      var room=_root.settingsMaxBullets-myTank.bulletsFired;
      var range=Math.hypot(enemy._x-myTank._x,enemy._y-myTank._y)/_root.SCALE;
      if(room>=2 && range<1.55 && range>0.36)
      {
         var muzzle=botDrivePose(botCurrentPose(),base.move,base.turn);
         var check=!muzzle.blocked && botContactShot(muzzle,enemy,range,room);
         if(check && check.quality>=0.42 && check.eta<=24)
         {
            var shot={move:base.move,turn:base.turn,fire:true,direct:true,impact:check.eta};
            if(botConfirmShot(enemy,shot)) { offers.push(botOffer("counter",shot,true,"route-shot")); }
         }
      }
   }
   // Compare timing across proposals, including a shot requested by the
   // navigation layer. A direct snap or an emergency exit keeps priority.
   if(live && !guarded && !tip && !base.closeShot && enemy.bulletsFired==0)
   {
      var pace=botPaceWindow(enemy,standing);
      if(pace)
      {
         for(var h=0;h<offers.length;h++)
         {
            var old=offers[h];
            if(!old.fire || old.action.closeShot || old.action.impact<=14) { continue; }
            var muzzle=botDrivePose(botCurrentPose(),old.action.move,old.action.turn);
            if(botLeadCoverage(muzzle,enemy,68,0)+0.04<pace.quality)
            {
               old.fire=false;
               old.veto="wait-aim";
            }
         }
         offers.push(botOffer("timing",pace,pace.fire,pace.fire ? "pace-shot" : "pace-turn"));
      }
   }
   // Evaluate trigger permission before scoring. A rejected shot must
   // not earn a firing bonus or cancel the active route of another offer.
   if(offers.length>1)
   {
      var remembered=botCommit,rememberedShot=botShotPlan;
      for(var n=0;n<offers.length;n++)
      {
         var test=offers[n];
         if(!test.fire) { continue; }
         botDecision=test.reason;
         test.checked=true;
         test.fire=botTrigger(enemy,test);
         if(!test.fire)
         {
            test.veto=botDecision;
            test.dropPlan=botShotPlan==undefined;
            test.dropCommit=botCommit==undefined;
         }
         botCommit=remembered;
         botShotPlan=rememberedShot;
      }
   }
   var winner=route;
   if(offers.length>0)
   {
      var here=botCurrentPose(),gap=Math.hypot(enemy._x-here.x,enemy._y-here.y)/_root.SCALE;
      for(var i=0;i<offers.length;i++)
      {
         var opt=offers[i];
         // A validated escape cannot be displaced by a short aim forecast.
         // The challenger must preserve its motion or clear the entire route.
         if(i && guarded && !botSameDrive(base,opt.action) && opt.source!="bearing" &&
            opt.reason!="breakout" && !opt.action.closeShot)
         {
            if(!botKeepsRoute(here,opt.action,opt.fire,enemy))
            {
               opt.reject="route-risk";
               opt.score=-Infinity;
               continue;
            }
         }
         opt.score=botRateOrder(opt,enemy,here,gap,guarded && (!bearing || bearing==base));
         if(opt.score>winner.score) { winner=opt; }
      }
   }
   if(pressure && (winner==pressure || winner.reason==pressure.reason)) { botCommit=proposedCommit; }
   var changed=!botSameDrive(base,winner.action);
   if(pressure && winner==pressure && winner.reason=="breakout") { changed=true; }
   if(changed)
   {
      var keep=guarded && winner.source!="bearing" && winner.reason!="breakout" && !winner.action.closeShot;
      if(!keep && winner.reason!="track-exit") { botFieldPlan=undefined; }
      if(!keep) { botLane=undefined; }
      botCommit=botShotPlan=undefined;
      botPocketCommands=[];
      botManeuver=[];
   }
   if(pressure && pressure.reason=="breakout" && winner!=pressure) { botBreakout=undefined; }
   if(contact && winner.source!="contact") { botCornerPlan=undefined; }
   if(winner.dropPlan) { botShotPlan=undefined; }
   if(winner.dropCommit) { botCommit=undefined; }
   botDecision=winner.veto || winner.reason;
   if(_root.observeOrders) { _root.orderOptions=offers; }
   return winner;
}


function botChooseAction(enemy, standing, contact)
{
   var sight=botFiringSight(enemy);
   var attack=botCloseFire(enemy,sight,botTracks);
   var scanned=false;
   var pickup;
   // Re-evaluate the route even when a distant gun points at this cell.
   if(attack==undefined && botHasLaserCrate && myTank.currentWeapon=="bullet" && standing>=1.65)
   {
      scanned=true;
      var continuing=botPickupCrate!=undefined && botPickupCrate.weapon=="laser";
      pickup=_root.localMatchMode=="self" ? botCratePickup(enemy,standing) : botLaserPickup(enemy,standing);
      if(pickup!=undefined && botPickupCrate.weapon=="laser")
      {
         var drive=botLaserPickupDrive(enemy,pickup,continuing);
         if(drive!=undefined)
         {
            botShotPlan=botFlankGoal=botCoverGoal=botRelocation=undefined;
            botDecision="pickup";
            return drive;
         }
         pickup=undefined;
      }
   }
   if(attack==undefined) { attack=botShotIntent(enemy,standing,sight); }
   if(attack!=undefined && attack.fragEscape)
   {
      botDecision="evade";
      return attack;
   }
   if(attack!=undefined && attack.fire && myTank.currentWeapon=="bullet" && !attack.closeShot && !attack.confirmed)
   {
      if(botConfirmShot(enemy,attack)) { attack.confirmed=true; }
      else { attack=undefined; botShotPlan=undefined; }
   }
   // Validate a stationary bank before it can suppress relocation.
   if((!botRays.length || botStationaryVeto>=2) && attack && attack.fire && !attack.move && !attack.turn && (!botBankWindow(enemy,attack) || !botBudgetAllows(enemy,attack)))
   {
      botCommit=botShotPlan=attack=undefined;
   }
   if(attack!=undefined && attack.fire)
   {
      botCoverGoal=botFlankGoal=botGoal=undefined;
      botDecision="attack";
      return attack;
   }
   var rear=botRearThreat(contact);
   if(rear)
   {
      var turnBack=botFaceContact(enemy,contact,botTracks);
      if(turnBack!=undefined && turnBack.clearance>=1.05) { botDecision="face"; return turnBack; }
   }
   if(botFlankGoal!=undefined && botNeedsFiringLane() && standing>=1.45 &&
      (attack==undefined || attack.eta>9) && (sight==undefined || Math.abs(sight.turn)>39))
   {
      var route=botTryFlank(standing);
      if(route.move!=0 || route.turn!=0) { return route; }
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
   // Relocation is interruptible when a short turn produces a firing window.
   if(botRelocation!=undefined && attack!=undefined && attack.realign && sight!=undefined &&
      sight.distance<=2.8 && Math.abs(sight.turn)<=55 && standing>1.5 &&
      _root.tacticsAim(enemy,myTank._x,myTank._y).eta>attack.eta-1)
   {
      botRelocation=undefined;
      botRelocationRetry=botTick+8;
      botDecision="attack";
      return attack;
   }
   if(botRelocation!=undefined) { return botRelocate(); }
   if(myTank.currentWeapon=="mine") { return botMinePosition(enemy); }
   if(!rear && contact!=undefined && (contact.range<2.35 || contact.sharedLane) && Math.abs(contact.heading)>77)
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
   if(!scanned) { pickup=_root.localMatchMode=="self" ? botCratePickup(enemy,standing) : botLaserPickup(enemy,standing); }
   // The earlier disengagement check owns laser pursuit. Do not fall
   // back to chasing the same crate during a dangerous exchange.
   if(pickup!=undefined && botPickupCrate.weapon!="laser")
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

// Release while finishing a turn only when the same bank trajectory
// intersects all three forecasts. No second angle search.
function botReleaseTurn(enemy,chosen,standing)
{
   if(botDecision=="attack" && botShotPlan!=undefined && !chosen.fire && chosen.turn!=0 &&
      myTank.currentWeapon=="bullet" && enemy.alive && enemy.currentWeapon=="bullet" &&
      ((myTank.bulletsFired==0 && botStillTicks>0) || (myTank.bulletsFired==1 && botTick-botLastShot>=90 && botEnemyYaw==0)) &&
      myTank.triggerReleased && botCooldown==0 && standing>1.45 && !_root.tacticsShieldActive(enemy) &&
      botTick-botShotPlan.tick<=12 &&
      (enemy._x-myTank._x)*(enemy._x-myTank._x)+(enemy._y-myTank._y)*(enemy._y-myTank._y)<=6.25*_root.SCALE*_root.SCALE &&
      !_root.tacticsLine(myTank._x,myTank._y,enemy._x,enemy._y))
   {
      var next=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
      if(!next.blocked)
      {
         var heading=next.angle*180/Math.PI+90;
         var impact=botBulletTime(heading,botEnemyTrack(enemy,101),1,100,next);
         if(impact>0 && botBulletTime(heading,botEnemyPaceTrack(enemy,101,0.35),1,100,next)>0 &&
            botBulletTime(heading,botEnemyPaceTrack(enemy,101,1),1,100,next)>0)
         {
            botDecision="bank";
            return {move:chosen.move,turn:chosen.turn,fire:true,impact:impact};
         }
      }
   }
   return undefined;
}

function botFireOnMove(enemy, action)
{
   if((action.move==0 && action.turn==0) || action.fire || myTank.triggerReleased==false ||
      !_root.weaponReady(myTank,myTank.currentWeapon)) { return false; }
   if(myTank.currentWeapon!="bullet" && myTank.currentWeapon!="laser") { return false; }
   if(myTank.currentWeapon=="laser" && !botLaserLockSafe()) { return false; }
   if(myTank.currentWeapon=="bullet" && _root.tacticsShieldActive(enemy)) { return false; }
   var s=_root.SCALE;
   var dx=enemy._x-myTank._x;
   var dy=enemy._y-myTank._y;
   if(dx*dx+dy*dy>6.25*s*s) { return false; }
   var pose=botDrivePose(botCurrentPose(),action.move,action.turn);
   if(pose.blocked) { return false; }
   dx=enemy._x-pose.x;
   dy=enemy._y-pose.y;
   var distance=dx*dx+dy*dy;
   var heading=pose.angle*180/Math.PI+90;
   var angle=_root.tacticsAngle(Math.atan2(dy,dx),heading);
   if(angle>28) { return false; }
   var direct=_root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y);
   if(myTank.currentWeapon=="bullet" && distance<1.45*s*s && direct)
   {
      var close=botCloseImpact(enemy,pose,1);
      if(close>0 && close<=10)
      {
         var retreat=action.pocket!=undefined ? action.pocket : (botPocketCommands.length>0 ? botPocketCommands : botManeuver);
         var path=[action].concat(retreat.slice(0,close));
         var margin=path.length>1 ? botCheckManeuver(botTracks,path) : botSafety(botTracks,action.move,action.turn,1,close+1);
         if(margin>=1.03) { return true; }
      }
   }
   if(botCooldown>0 || !botCanSpend(0) || angle>23) { return false; }
   direct=direct && angle<=14;
   var lateWindow=direct && myTank.currentWeapon=="bullet" && botTick-botLastShot>=90;
   var reach=direct ? Math.min(lateWindow ? 34 : 24,Math.ceil(Math.sqrt(distance)*50/(s*_root.BULLETSPEED))+7) : 6;
   var impact=botShotTime(heading,botEnemyTrack(enemy,reach+1),1,reach,pose);
   if(impact<0 || !botCanSpend(impact,direct)) { return false; }
   if(lateWindow)
   {
      action.direct=true;
      action.impact=impact;
   }
   if(botTracks.length==0) { return true; }
   if(botDecision=="evade")
   {
      var first=botManeuver.slice(0,4);
      first.unshift(action);
      if(first.length>=3 && botCheckManeuver(botTracks,first)>1.24) { return true; }
      return direct && botSafety(botTracks,action.move,action.turn,1,7)>1.45;
   }
   return botSafety(botTracks,action.move,action.turn,3,7)>1.7;
}

function botFaceWhileEvading(enemy,action)
{
   if(!enemy.alive || action.fire || myTank.currentWeapon!="bullet" || botPocketCommands.length>0 ||
      botDecision!="evade" && botDecision!="cover" && botDecision!="position") { return action; }
   var sight=botFiringSight(enemy);

   if(sight==undefined || sight.distance>2.8 || Math.abs(sight.turn)<13) { return action; }
   var pose=botCurrentPose();
   var turn=sight.turn<0 ? -1 : 1;
   if(action.turn==turn) { return action; }
   var step=botDrivePose(pose,action.move,turn);
   if(step.blocked || !botHasPivot(step)) { return action; }
   var chosenMargin=botSafety(botTracks,action.move,action.turn,2,7);
   var aimingMargin=botSafety(botTracks,action.move,turn,2,7);
   if(aimingMargin<Math.max(1.19,Math.min(1.85,chosenMargin)-0.03)) { return action; }
   var alternative={move:action.move,turn:turn,fire:false,realign:true};
   return botGuardCrates(enemy,alternative,aimingMargin,true)==alternative ? alternative : action;
}

function botCheckLiveFire(enemy,chosen,standing)
{
   if(botTracks.length==0) { return chosen; }
   var due=botSafety(botTracks,chosen.move,chosen.turn,3,12);
   if(due>=1.15) { return chosen; }
   if(chosen.fire && chosen.impact>0 && chosen.impact<=3 &&
      botSafety(botTracks,chosen.move,chosen.turn,1,chosen.impact+1)>=1.12) { return chosen; }
   // A speculative replan must not consume the second command in the same tick.
   // Retain the full route when its actual turns clear a threat that straight driving would hit.
   if(botDecision=="evade")
   {
      var tail=botPocketCommands.length>0 ? botPocketCommands : botManeuver;
      if(tail.length>=11 && botCheckManeuver(botTracks,[chosen].concat(tail.slice(0,11)))>=1.12) { return chosen; }
   }
   var savedRoute=botManeuver;
   var savedPocket=botPocketCommands;
   var savedAvoid=botPocketAvoid;
   var savedNext=botNextSearch;
   botManeuver=[];
   botPocketCommands=[];
   var alternative=botDodge(botTracks,chosen,due<0.97);
   var better=botSafety(botTracks,alternative.move,alternative.turn,3,12);
   if(botManeuver.length>=11)
   {
      better=Math.max(better,botCheckManeuver(botTracks,[alternative].concat(botManeuver.slice(0,11))));
   }
   if(better<1.04 || better<due+0.12)
   {
      botManeuver=savedRoute;
      botPocketCommands=savedPocket;
      botPocketAvoid=savedAvoid;
      botNextSearch=savedNext;
      return chosen;
   }
   botDecision="evade";
   return botGuardCrates(enemy,alternative,standing);
}

function botCounterfire(enemy, chosen)
{
   if(!enemy.alive || chosen.fire || botDecision=="avoid-crate" || botDecision=="laser-cover" ||
      myTank.currentWeapon!="bullet" || !myTank.triggerReleased || !_root.weaponReady(myTank,"bullet") ||
      _root.tacticsShieldActive(enemy)) { return chosen; }
   if(botCooldown>0 && (botPreviousHeading==undefined || botTick-botLastShot<7 ||
      myTank.bulletsFired>=_root.settingsMaxBullets-2 ||
      Math.abs(botDifference(myTank._rotation+chosen.turn*myTank.turnSpeed,botPreviousHeading))<9 ||
      Math.abs(enemy._x-myTank._x)+Math.abs(enemy._y-myTank._y)>1.85*_root.SCALE)) { return chosen; }
   var start=botCurrentPose();
   var s=_root.SCALE;
   var dx=enemy._x-start.x;
   var dy=enemy._y-start.y;
   if(dx*dx+dy*dy>4.55*4.55*s*s) { return chosen; }
   var difference=botDifference(botBearing(dx,dy),myTank._rotation);
   if(Math.abs(difference)>34) { return chosen; }

   var pose=botDrivePose(start,chosen.move,chosen.turn);
   var target=botEnemyTrack(enemy,5)[5];
   if(!pose.blocked && (_root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y) ||
      _root.tacticsLine(pose.x,pose.y,target.x,target.y)) &&
      botSafety(botTracks,chosen.move,chosen.turn,1,3)>1.05 &&
      botConfirmShot(enemy,{move:chosen.move,turn:chosen.turn,direct:true}))
   {
      // A command may be shared with the remaining route. Never persist a trigger.
      return {move:chosen.move,turn:chosen.turn,fire:true,direct:true,confirmed:true};
   }

   // A committed dodge can carry a shot, but an alternative firing pose must be comparably safe.
   if(botPocketCommands.length>0 || botDecision=="pickup" || chosen.pocket!=undefined) { return chosen; }
   var safe;
   var aim=difference<0 ? -1 : 1;
   var best;
   var bestValue=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=0;turn!=2*aim;turn+=aim)
      {
         if(move==chosen.move && turn==chosen.turn) { continue; }
         var next=botDrivePose(start,move,turn);
         if(next.blocked || !botHasPivot(next)) { continue; }
         if(Math.abs(botDifference(botBearing(enemy._x-next.x,enemy._y-next.y),next.angle*180/Math.PI+90))>19 ||
            !_root.tacticsLine(next.x,next.y,enemy._x,enemy._y)) { continue; }
         var action={move:move,turn:turn,fire:false,direct:true};
         if(!botConfirmShot(enemy,action)) { continue; }
         if(safe==undefined) { safe=botSafety(botTracks,chosen.move,chosen.turn,2,6); }
         var margin=botSafety(botTracks,move,turn,1,6);
         if(margin<Math.max(1.33,Math.min(1.85,safe)-0.08) || botGuardCrates(enemy,action,margin,true)!=action) { continue; }
         var value=Math.min(2.5,margin)+0.22*(move==chosen.move)+0.15*(turn==chosen.turn);
         value-=botControlCost(move,turn)*0.47;
         if(value>bestValue) { best=action; bestValue=value; }
      }
   }
   if(best==undefined) { return chosen; }
   botManeuver=[];
   best.fire=best.confirmed=true;
   return best;
}

if(((_root.localMatchMode == "human" || _root.localMatchMode == "watch") && this._name == "laikaController1") ||
   (_root.localMatchMode == "self" && (this._name == "localAIController0" || this._name == "localAIController1")))
{
   var botBendRoute;
   var botTips=[],botFieldPlan,botFieldRetry=0;
   var botRays=[],botWideTracks=[],botLane,botLaneRetry=0;
   var botSentDrive,botMissedDrive;
   var botMotionHistory=[];
   var botLoopHistory=[],botLoopRoute,botLoopRetry=0,botLooping=false;
   var botJam=0;
   var botCommit;
   var botTick = 0;
   var modelSocket;
   var modelConnected=false;
   var modelReply;
   var modelFireTick;
   var modelMap;
   var modelConnectTick=0;
   var modelPriorX;
   var modelPriorY;
   var modelRecoveryMove;
   var modelRecoveryTurn;
   var modelRecoveryUntil=0;
   onUnload=function() { if(modelSocket!=undefined) { modelSocket.close(); } };
   var botRayIndex = 0;
   var botCooldown = 0;
   var botShotPlan;
   var botLaserForecast;
   var botBreakout;
   var botRetreatTick=-100,botSurvival,botSurvivalRetry=0,botPassage,botPassRetry=0,botMarginFrames,botExitSight=-100;
   var botStationaryVeto=0;
   var botRetryBreak=0;
   var botRunTicks=0;
   var botLaserBend;
   var botLaserShift;
   var botLaserAcquired;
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
   var botMomentumRetry=0;
   var botStillTicks=0;
   var botEnemyPrevious;
   var botEnemyVX=0;
   var botEnemyVY=0;
   var botEnemyYaw=0;
   var botEnemyLastTurn=0;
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
   var botPeekRetry=0;
   var botFlankGoal;
   var botFlankUntil=0;
   var botFlankRetry=0;
   var botPreviousHeading;
   var botLastShot=0;
   var botPendingShot,botRetryUntil=-1;
   var botReverseRun=0;
   var botHull=[];
   var botHullRadius=0;
   var botOpenRunway;
   var botHullWeapon;
   var botArc;
   var botPoseRoot;
   var botZones=[];
   var botZoneKey="";
   var botForecast=[];
   var botBulletPaths;
   var botOwnPriorX;
   var botOwnPriorY;
   var botPickupCrate;
   var botHasLaserCrate=false;
   var botCrateScan=0;
   var botPickupProgress;
   var botRejectedCrate;
   var botRejectedCrateUntil=0;
   var botUnwantedCrates=[];
   var botGuidedCrates=[];
   var botRearmFrame=-1;
   var botGatlingHidden=0;
   var botOwnBurstThreat=false;
   var botIncomingGuide;
   var botOwnSeeker;
   var botWeaponGoal;
   var botMirrorWalls;
   var botLastMine;
   var botRelocation;
   var botBlindMap,botPocketMap,botCornerStart;
   var botCrossPlan,botCrossRetry=0;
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
      // In live play the next snapshot already contains the shot receipt.
      // Legacy recordings allowed two additional ticks for delivery.
      if(botPendingShot)
      {
         var sent=botPendingShot;
         if(myTank.currentWeapon!="bullet" || _root.bulletReceipt==sent.tick)
         {
            botPendingShot=undefined;
         }
         else if(_root.rejectedShot==sent.tick || botTick-sent.tick>=(_root.sameFrame ? 1 : 3))
         {
            botLastShot=sent.last;
            botCooldown=Math.max(0,sent.cool-(botTick-sent.tick-1)*25/60);
            botPreviousHeading=sent.heading;
            botLastOrigin=sent.origin;
            botPendingShot=botShotPlan=botCommit=undefined;
            botRearmFrame=botTick;
            if(_root.rejectedShot!=sent.tick) { botRetryUntil=botTick+3; }
         }
      }
      // A rejected request consumed neither a shot nor a cooldown in the game.
      if(_root.rejectedShot>0 && _root.rejectedShot==botLastShot)
      {
         botCooldown=0;
         botLastShot=-1;
         botPreviousHeading=undefined;
         botShotPlan=undefined;
         botRearmFrame=botTick;
      }
      if(_root.modelOpponent)
      {
         myTank.modelPoseX=myTank._x;
         myTank.modelPoseY=myTank._y;
      }
      if(_root.cratesChanged || botTick%14==1)
      {
         botFindUnwantedCrates();
         if(_root.cratesChanged) { botCrateScan=botTick; }
      }
      if(botHullWeapon!=myTank.currentWeapon)
      {
         if(myTank.currentWeapon=="bullet" && botHullWeapon!=undefined)
         {
            botRearmFrame=botTick;
            botCooldown=0;
            botShotPlan=botGoal=botWeaponGoal=botCoverGoal=botFlankGoal=botRelocation=undefined;
            botManeuver=[];
            botFindUnwantedCrates();
         }
         if(myTank.currentWeapon!="bullet") { botPickupCrate=botPickupProgress=undefined; }
         if(myTank.currentWeapon=="laser")
         {
            botLaserAcquired=botTick;
            botCooldown=0;
            botShotPlan=botCoverGoal=botRelocation=botFlankGoal=undefined;
            botRearmFrame=botTick;
         }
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
      if(applyExternalModel())
      {
         myTank.modelAppliedControls=modelControlMask(myTank);
         return;
      }
      if(enemy.alive)
      {
         if(botEnemyPrevious != undefined)
         {
            var elapsed=Math.max(1,botTick-botEnemyPrevious.tick);
            var axis=(enemy._rotation-90)*Math.PI/180;
            var speed=((enemy._x-botEnemyPrevious.x)*Math.cos(axis)+(enemy._y-botEnemyPrevious.y)*Math.sin(axis))/elapsed;
            if(Math.abs(speed)>0.009*_root.SCALE)
            {
               var sign=Math.sign(speed);
               if(sign*botDriveSign<0) { botLastFlip=botTick; }
               botDriveSign=sign;
            }
            var retain=Math.pow(0.30,elapsed);
            botEnemyVX=retain*botEnemyVX+(1-retain)*(enemy._x-botEnemyPrevious.x)/elapsed;
            botEnemyVY=retain*botEnemyVY+(1-retain)*(enemy._y-botEnemyPrevious.y)/elapsed;
            var turn=botDifference(enemy._rotation,botEnemyPrevious.rotation)/elapsed;
            botEnemyYaw=turn*botEnemyLastTurn>0 ? 0.5*(turn+botEnemyLastTurn) : 0;
            botEnemyLastTurn=turn;
         }
         botEnemyPrevious={tick:botTick,x:enemy._x,y:enemy._y,rotation:enemy._rotation};
      }
      botStillTicks=botEnemyVX*botEnemyVX+botEnemyVY*botEnemyVY<0.000009*_root.SCALE*_root.SCALE ? botStillTicks+1 : 0;
      botRunTicks=enemy.alive && !enemy.hitSomething && Math.abs(botEnemyYaw)<0.3 &&
         botEnemyVX*botEnemyVX+botEnemyVY*botEnemyVY>0.00035*_root.SCALE*_root.SCALE ? botRunTicks+1 : 0;
      botObserveDrive();
      botObserveMotion();
      if(myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" && _root.pendingInput)
      {
         var pending=_root.pendingInput;
         var scheduled=botDrivePose(botCurrentPose(),(pending&1 ? 1 : 0)-(pending&2 ? 1 : 0),
            (pending&8 ? 1 : 0)-(pending&4 ? 1 : 0));
         if(!scheduled.blocked)
         {
            myTank._x=scheduled.x;
            myTank._y=scheduled.y;
            myTank._rotation=(scheduled.angle*180/Math.PI+630)%360-180;
         }
      }
      var newShot=enemy.bulletsFired>botEnemyCount || myTank.bulletsFired>botOwnCount;
      botEnemyCount=enemy.bulletsFired;
      botOwnCount=myTank.bulletsFired;
      botWatchRays();
      botTips=botTipRisks();
      if(newShot || botTick%2==1 || botTick==botRearmFrame || !enemy.alive || botOwnBurstThreat || botIncomingGuide!=undefined) { botTracks=botThreats(); }
      else
      {
         for(var i=0;i<botTracks.length;i++)
         {
            var track=botTracks[i];

            var remainder=track.slice(1);
            remainder.unfired=track.unfired;
            remainder.flatShot=track.flatShot;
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
      botObserveLoop(enemy);
      var residual=botSurvivalOrder(enemy,standing);
      var quick=botRetreatWindow(enemy) || botRetreatPrefix(enemy);
      var passage=residual || botPassOrder(enemy,standing,newShot);
      var withdraw=passage || quick || botRaceExit(enemy);
      if(!passage && !enemy.alive && _root.sameFrame && botRays.length && !botTips.length && !botZones.length &&
         botRays.length==botWideTracks.length && botLaneHit(botRays,botCurrentPose(),1,42,1.5))
      {
         withdraw=botResidualArc(botCurrentPose());
         if(withdraw) { botCrossPlan=botLane=botFieldPlan=undefined; }
      }
      var lateral=withdraw || botCrossThreat(enemy,newShot);
      var departure=lateral || botEarlyCrossing(enemy);
      var reason=quick && !passage ? quick.reason : residual ? "survival" : passage ? "passage" : withdraw ? "withdraw" : lateral ? "clear-line" : "cross-lane";
      if(!departure && (botTick<=3 || botCornerStart && !botCornerStart.done))
      {
         departure=botCornerFan(enemy);
         if(departure) { reason=departure.fire ? "corner-fan" : "corner-pivot"; }
      }
      if(!departure && (botTick<=5 || botSpawnLeg))
      {
         departure=botSpawnOrder(enemy);
         if(departure) { reason=departure.fire ? "exit-shot" : "exit-turn"; }
      }
      if(!departure)
      {
         departure=botSweepRun(enemy);
         if(departure) { reason=departure.fire ? "sweep-shot" : "sweep-track"; }
      }
      var order;
      if(departure)
      {
         botDecision=reason;
         var transit=enemy.alive && lateral && !departure.fire ? botTransitFire(enemy,departure) : 0;
         var reflected=!passage && withdraw && !departure.fire && enemy.alive && !transit ? botTransitBank(enemy,departure) : 0;
         if(reflected)
         {
            departure={move:departure.move,turn:departure.turn,fire:true,bank:true,impact:reflected};
            botDecision=reason="exit-bank";
         }
         if(transit)
         {
            departure={move:departure.move,turn:departure.turn,fire:true,direct:true,impact:transit};
         }
         order=botOffer("opening",departure,departure.fire,reason);
         if(_root.observeOrders) { _root.orderOptions=[order]; }
      }
      else { order=botCombatOrder(enemy,contact,standing,immediate); }
      var chosen=order.action;
      var fire=order.checked ? order.fire : botTrigger(enemy,order);
      if(!departure && !fire)
      {
         var pressure=botBreakLoop(enemy,order,standing);
         if(pressure)
         {
            var prior=botDecision;
            botDecision=pressure.reason;
            var option=botOffer("route",pressure,pressure.fire,botDecision);
            if(!pressure.fire || botTrigger(enemy,option))
            {
               chosen=pressure;order=option;fire=pressure.fire;
               botLane=botFieldPlan=botCommit=botShotPlan=botRelocation=undefined;
               botManeuver=[];botPocketCommands=[];
            }
            else { botDecision=prior; }
         }
      }
      else { botLoopRoute=undefined; }
      // A single proposal is still subject to the same safety review.
      if(withdraw) { botExitSight=enemy.bulletsFired ? botTick : -100; }
      var joint=botRouteGuard(enemy,order,standing,fire);
      if(!joint && !fire) { joint=botScreenArc(enemy,order,standing); }
      if(!joint) { joint=botDuelWindow(enemy,order,fire); }
      if(joint)
      {
         chosen=joint;
         botDecision=joint.reason;
         order=botOffer("duel",chosen,chosen.fire,botDecision);
         fire=joint.fire && botTrigger(enemy,order);
         botCrossPlan=botLane=botFieldPlan=botBreakout=botCommit=botShotPlan=botRelocation=undefined;
         botPocketCommands=[];botManeuver=[];
         if(_root.observeOrders) { _root.orderOptions=[order]; }
      }
      var escape=!joint && !fire ? botReplyDrive(enemy,order,standing) : undefined;
      if(escape)
      {
         chosen=escape;
         botDecision="preempt";
         order=botOffer("safety",chosen,false,botDecision);
         botCrossPlan=botLane=botFieldPlan=botBreakout=botCommit=botShotPlan=botRelocation=undefined;
         botPocketCommands=[];botManeuver=[];
         if(_root.observeOrders) { _root.orderOptions=[order]; }
      }
      if(fire && botThinShot(enemy,chosen))
      {
         fire=false;botDecision="spread-hold";botCommit=botShotPlan=undefined;
      }
      if(fire && botPocketReserve(enemy,chosen))
      {
         fire=false;botDecision="pocket-reserve";botCommit=botShotPlan=undefined;
      }
      if(fire && chosen==quick) { botRetreatTick=botTick; }
      if(fire && botBankTransitRisk(enemy,chosen))
      {
         fire=false;botDecision="return-hold";botShotPlan=botCommit=undefined;
      }
      var checkedDrive=botRaceReview(enemy,chosen,fire,standing);
      if(checkedDrive)
      {
         chosen=checkedDrive;fire=false;botDecision=chosen.reason;
         botLane=botCornerPlan=botFieldPlan=botBreakout=botWithdrawal=botPassage=undefined;
         botManeuver=[];botPocketCommands=[];botShotPlan=botCommit=undefined;
         order=botOffer("safety",chosen,false,botDecision);
      }
      if(passage && fire && !botPassFire(chosen))
      {
         fire=false;
         botDecision="passage-hold";
      }
      if(_root.observeOrders)
      {
         _root.observeOrders(_root.orderOptions,order,fire,botDecision);
         _root.orderOptions=undefined;
      }
      if(_root.sameFrame)
      {
         botSentDrive={move:chosen.move,turn:chosen.turn,tick:botTick,weapon:myTank.currentWeapon,
            moved:botMovedAt,turned:botTurnedAt,oldMove:botAppliedMove,oldTurn:botAppliedTurn,reverse:botReverseRun};
      }
      if(!fire && !chosen.move && !chosen.turn && (botDecision=="bank-review" || botDecision=="slot-budget"))
      { botStationaryVeto++; }
      else { botStationaryVeto=0; }
      if(chosen.move!=0) { botAppliedMove=chosen.move; botMovedAt=botTick; }
      if(chosen.turn!=0) { botAppliedTurn=chosen.turn; botTurnedAt=botTick; }
      if(chosen.move<0) { botReverseRun=Math.min(80,botReverseRun+1); }
      else if(chosen.move>0) { botReverseRun=Math.max(0,botReverseRun-3); }
      else { botReverseRun=Math.max(0,botReverseRun-1); }
      myTank.forward=chosen.move==1;
      myTank.backup=chosen.move==-1;
      myTank.turnLeft=chosen.turn==-1;
      myTank.turnRight=chosen.turn==1;
      if(fire)
      {
         myTank.fire=true;
         if(chosen.dropMine) { botLastMine={x:myTank._x,y:myTank._y}; }
         if(myTank.currentWeapon=="bullet" && _root.bulletReceipt!=undefined)
         {
            botPendingShot={tick:botTick,last:botLastShot,cool:botCooldown,heading:botPreviousHeading,origin:botLastOrigin};
            botRetryUntil=-1;
         }
         if(botCornerStart && chosen.crossing!=undefined && botDecision=="corner-fan")
         { botCornerStart.first=chosen.crossing; }
         botLastShot=botTick;
         botReverseRun=0;
         botCooldown=chosen.direct ? 5+Math.min(5,myTank.bulletsFired*2) : 7+Math.min(8,myTank.bulletsFired*2);
         if(myTank.currentWeapon=="bullet")
         {
            var muzzlePose=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
            botLastOrigin={x:muzzlePose.x,y:muzzlePose.y};
            botPreviousHeading=myTank._rotation+chosen.turn*myTank.turnSpeed;
         }
         botShotPlan=undefined;
      }
      else if(botKeepGatling(chosen)) { myTank.fire=true; }
      if(_root.modelOpponent) { myTank.modelAppliedControls=modelControlMask(myTank); }
      botOwnPriorX=myTank._x;
      botOwnPriorY=myTank._y;
      botSafetyCache=undefined;
   };
}

