function botLaserIntent(pose, track)
{
   var hit=botShotTime(myTank._rotation,track,0);
   if(hit>=0 && botLaserLockSafe()) { return {move:0,turn:0,fire:true,impact:hit,eta:hit}; }

   var best;
   for(var turn=-1;turn<=1;turn+=2)
   {
      if(botDrivePose(pose,0,turn).blocked) { continue; }
      hit=botShotTime(myTank._rotation+turn*myTank.turnSpeed,track,1);
      if(hit>=0 && (best==undefined || hit+1<best.eta))
      {
         best={move:0,turn:turn,fire:false,realign:true,eta:hit+1};
      }
   }
   return best;
}

function botLaserLockSafe()
{
   return botTracks.length==0 || botSafety(botTracks,0,0,0,_root.LASERLIFETIME+1)>=1.36;
}

function botLaserSegments(enemy, heading)
{
   var s=_root.SCALE;
   var steps=_root.LASERHITCHECKINTERVALS;
   var distance=_root.LASERSPEED*s/(50*steps);
   var angle=(heading-90)*Math.PI/180;
   var cos=Math.cos(angle);
   var sin=Math.sin(angle);
   var origin=s*4.5/16;
   var ray={x:enemy._x+cos*origin,y:enemy._y+sin*origin,vx:cos*distance,vy:sin*distance};
   var tick=_root.LASERDEADLY;
   var limit=steps*_root.LASERLIFETIME;
   var margin=Math.floor(s/16)+2;
   _root.tacticsAdvanceProjectile(ray,tick);
   var segments=[];
   var start={x:ray.x,y:ray.y};
   var startTick=tick;
   while(tick<limit)
   {
      // Skip the wall-free interior of each cell. At each wall use the same
      // substeps and reflection rule as the live projectile forecast.
      var x=ray.x;
      var y=ray.y;
      var vx=ray.vx;
      var vy=ray.vy;
      var localX=x-Math.floor(x/s)*s;
      var localY=y-Math.floor(y/s)*s;
      if(localX>margin && localX<s-margin && localY>margin && localY<s-margin)
      {
         var crossX=vx==0 ? Infinity : Math.abs(((vx>0 ? s-margin : margin)-localX)/vx);
         var crossY=vy==0 ? Infinity : Math.abs(((vy>0 ? s-margin : margin)-localY)/vy);
         var skip=Math.floor(Math.min(crossX,crossY,limit-tick));
         if(skip>1)
         {
            ray.x+=skip*vx;
            ray.y+=skip*vy;
            tick+=skip;
            continue;
         }
      }
      _root.tacticsProjectileStep(ray);
      if(ray.vx!=vx || ray.vy!=vy)
      {
         var end={x:x,y:y};
         segments.push([start,end,startTick/steps]);
         start=end;
         startTick=tick;
      }
      tick++;
   }
   segments.push([start,{x:ray.x,y:ray.y},startTick/steps]);
   return segments;
}

function botLaserLanes(enemy)
{
   var cache=botLaserForecast;
   if(cache==undefined || cache.x!=enemy._x || cache.y!=enemy._y || cache.maze!=myMaze)
   {
      cache=botLaserForecast={x:enemy._x,y:enemy._y,maze:myMaze,headings:{}};
   }
   var lanes=[];
   for(var turns=-3;turns<=3;turns++)
   {
      var heading=enemy._rotation+turns*enemy.turnSpeed;
      var key=Math.round((heading+360)%360*1000);
      if(cache.headings[key]==undefined)
      {
         cache.headings[key]=botLaserSegments(enemy,heading);
      }
      var segments=cache.headings[key];
      var delay=Math.abs(turns);
      for(var i=0;i<segments.length;i++)
      {
         var start=segments[i][0];
         var end=segments[i][1];
         var reach=_root.SCALE*1.35;
         if(myTank._x<Math.min(start.x,end.x)-reach || myTank._x>Math.max(start.x,end.x)+reach ||
            myTank._y<Math.min(start.y,end.y)-reach || myTank._y>Math.max(start.y,end.y)+reach) { continue; }
         var dx=end.x-start.x;
         var dy=end.y-start.y;
         var length=dx*dx+dy*dy;
         lanes.push({start:start,dx:dx,dy:dy,inverse:length>0 ? 1/length : 0,
            flight:Math.sqrt(length)*50/(_root.SCALE*_root.LASERSPEED),
            arrival:segments[i][2]+delay,weight:1+0.12*delay});
      }
   }
   return lanes;
}

function botLaserExposure(lanes, pose)
{
   var radius=0.30*_root.SCALE;
   var margin=4;
   var eta=Infinity;
   for(var i=0;i<lanes.length;i++)
   {
      var lane=lanes[i];
      var dx=pose.x-lane.start.x;
      var dy=pose.y-lane.start.y;
      var fraction=_root.tacticsLimit((dx*lane.dx+dy*lane.dy)*lane.inverse,0,1);
      dx-=lane.dx*fraction;
      dy-=lane.dy*fraction;
      var clearance=(dx*dx+dy*dy)/(radius*radius);
      margin=Math.min(margin,clearance*lane.weight);
      if(clearance<1.20) { eta=Math.min(eta,lane.arrival+lane.flight*fraction); }
   }
   return {margin:margin,eta:eta};
}

function botLaserRoute(lanes, pose, move, turn)
{
   var floor=4;
   var exposure=0;
   var progress=0;
   var margin=4;
   for(var i=1;i<=10;i++)
   {
      var next=botDrivePose(pose,move,i<=3 ? turn : 0);
      if(next.blocked)
      {
         if(i==1) { return undefined; }
         exposure+=(10-i)*Math.max(0,1.45-margin);
         break;
      }
      pose=next;
      progress=i;
      margin=botLaserExposure(lanes,pose).margin;
      floor=Math.min(floor,margin);
      exposure+=Math.max(0,1.45-margin);
   }
   var steerable=!(botDrivePose(pose,0,1).blocked && botDrivePose(pose,0,-1).blocked);
   var score=0.74*Math.min(2.2,margin)+0.43*Math.min(1.45,floor)-0.14*exposure;
   score+=0.035*progress+(steerable ? 0.20 : 0);
   return {score:score,margin:margin,floor:floor};
}

function botDefendLaser(enemy, chosen)
{
   if(!enemy.alive || enemy.currentWeapon!="laser" || !enemy.laserReady) { return chosen; }
   var pose=botCurrentPose();
   var dx=enemy._x-pose.x;
   var dy=enemy._y-pose.y;
   var reach=(_root.tacticsLaserReach()+0.35)*_root.SCALE;
   if(dx*dx+dy*dy>reach*reach) { return chosen; }
   var lanes=botLaserLanes(enemy);
   if(lanes.length==0) { return chosen; }
   var standing=botLaserExposure(lanes,pose);
   if(chosen.fire && chosen.impact>=0 && chosen.impact+1<standing.eta && standing.margin>=0.82) { return chosen; }
   var intended=botLaserRoute(lanes,pose,chosen.move,chosen.turn);
   if(intended!=undefined && intended.floor>=1.45) { return chosen; }
   var live=[];
   for(var i=0;i<botTracks.length;i++) { if(!botTracks[i].unfired) { live.push(botTracks[i]); } }
   var best;
   var bestScore=-Infinity;
   var intendedLive=live.length==0 ? 25 : botSafety(live,chosen.move,chosen.turn,3,8);
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         if(move==0 || move==chosen.move && turn==chosen.turn) { continue; }
         var route=botLaserRoute(lanes,pose,move,turn);
         if(route==undefined) { continue; }
         var margin=live.length==0 ? 25 : botSafety(live,move,turn,3,8);
         if(margin<Math.min(1.20,intendedLive-0.08)) { continue; }
         var score=route.score-botControlCost(move,turn)*0.30;
         if(score>bestScore)
         {
            bestScore=score;
            best={move:move,turn:turn,fire:false};
         }
      }
   }
   if(best==undefined || intended!=undefined && bestScore<intended.score+0.12) { return chosen; }
   botDecision="laser-cover";
   botManeuver=[];
   botPocketCommands=[];
   return best;
}

function botLaserPickup(enemy, standing)
{
   return botCratePickup(enemy,standing,"laser");
}

function botLeaveCrate()
{
   if(botPickupCrate==undefined) { return; }
   botRejectedCrate=botPickupCrate;
   botRejectedCrateUntil=botTick+55;
   botPickupCrate=botPickupProgress=undefined;
   botCrateScan=botTick+4;
}

function botCratePickup(enemy, standing, filter)
{
   if(myTank.currentWeapon!="bullet" || standing<1.65) { return undefined; }
   var s=_root.SCALE;
   var here=_root.tacticsCell(myMaze,myTank._x,myTank._y);
   var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var myDistance=_root.distancesForMaze[here.x][here.y];
   var foeDistance=_root.distancesForMaze[foe.x][foe.y];
   var arena=_root.game.mazebg;
   if(myDistance==undefined || foeDistance==undefined || arena==undefined) { return undefined; }
   if(_root.cratesChanged && botHasLaserCrate && botPickupCrate!=undefined && botPickupCrate.weapon!="laser")
   {
      botPickupCrate=botPickupProgress=undefined;
   }
   if(botPickupCrate!=undefined)
   {
      var current=botPickupCrate;
      var cell=_root.tacticsCell(myMaze,current._x,current._y);
      var mine=myDistance[cell.x][cell.y];
      var theirs=foeDistance[cell.x][cell.y];
      var own=(Math.abs(myTank._x-current._x)+Math.abs(myTank._y-current._y))/s;
      var other=(Math.abs(enemy._x-current._x)+Math.abs(enemy._y-current._y))/s;
      if(arena[current._name]!=current || !current.landed || current.weapon==undefined) { botPickupCrate=botPickupProgress=undefined; }
      else if(mine==undefined || mine==Infinity || theirs<mine || theirs==mine && other+0.22<own ||
         _root.tacticsAim(enemy,current._x,current._y).pressure>0.65 ||
         !botCrateWorthTaking(current,enemy,standing)) { botLeaveCrate(); }
      else
      {
         var laser=current.weapon=="laser";
         var remaining=mine+0.38*own;
         if(botPickupProgress==undefined)
         {
            botPickupProgress={remaining:remaining,at:botTick,deadline:botTick+28+Math.min(4,mine)*15};
         }
         else if(!laser && botTick>=botPickupProgress.deadline) { botLeaveCrate(); }
         else if(remaining<botPickupProgress.remaining-0.075)
         {
            botPickupProgress.remaining=remaining;
            botPickupProgress.at=botTick;
         }
         else if(botTick-botPickupProgress.at>=(laser ? 58 : 19)) { botLeaveCrate(); }
      }
   }
   if(botPickupCrate==undefined && botTick>=botCrateScan)
   {
      botCrateScan=botTick+5;
      var best;
      var bestCost=Infinity;
      for(var name in arena)
      {
         var crate=arena[name];
         if(name.indexOf("crate")!=0 || !crate.landed || crate.weapon==undefined ||
            (filter!=undefined && crate.weapon!=filter)) { continue; }
         if(crate==botRejectedCrate && botTick<botRejectedCrateUntil) { continue; }
         var target=_root.tacticsCell(myMaze,crate._x,crate._y);
         var steps=myDistance[target.x][target.y];
         var foeSteps=foeDistance[target.x][target.y];
         if(steps==undefined || foeSteps==undefined || steps==Infinity || (crate.weapon!="laser" && steps>4) || foeSteps<steps ||
            _root.tacticsAim(enemy,crate._x,crate._y).pressure>0.55 || botMineCost(crate._x,crate._y)>0 ||
            !botCrateWorthTaking(crate,enemy,standing)) { continue; }
         var distance=foeSteps;
         var screened=!_root.tacticsLine(enemy._x,enemy._y,crate._x,crate._y);
         var worth=botCrateValue(crate.weapon,screened,distance);
         if(worth<=0 || (steps>1 && worth<0.85) || (!screened && distance<=1 && myTank.bulletsFired<3)) { continue; }
         var myApproach=(Math.abs(myTank._x-crate._x)+Math.abs(myTank._y-crate._y))/s;
         var foeApproach=(Math.abs(enemy._x-crate._x)+Math.abs(enemy._y-crate._y))/s;
         if(foeSteps==steps && foeApproach<myApproach+0.22) { continue; }
         var cost=steps*0.66+0.15*myApproach-0.1*Math.min(3,foeSteps-steps)-worth*0.92;
         // Compare safe laser routes before considering other pickups.
         if(best==undefined || (crate.weapon=="laser" && best.weapon!="laser") ||
            ((crate.weapon=="laser")==(best.weapon=="laser") && cost<bestCost))
         {
            best=crate;
            bestCost=cost;
         }
      }
      botPickupCrate=best;
      botPickupProgress=undefined;
   }
   if(botPickupCrate==undefined || botPickupCrate.weapon==undefined || (filter!=undefined && botPickupCrate.weapon!=filter)) { return undefined; }
   var cell=_root.tacticsCell(myMaze,botPickupCrate._x,botPickupCrate._y);
   if(here.x==cell.x && here.y==cell.y) { return {x:botPickupCrate._x,y:botPickupCrate._y}; }
   var toCrate=_root.distancesForMaze[cell.x][cell.y];
   if(toCrate==undefined) { return undefined; }
   if(toCrate[here.x][here.y]==1 && _root.tacticsLine(myTank._x,myTank._y,botPickupCrate._x,botPickupCrate._y))
   {
      return {x:botPickupCrate._x,y:botPickupCrate._y};
   }
   var exits=_root.tacticsExits(myMaze,here.x,here.y);
   var bestExit;
   var bestValue=Infinity;
   for(var i=0;i<exits.length;i++)
   {
      var next=exits[i];
      var distance=toCrate[next.x][next.y];
      if(distance>=toCrate[here.x][here.y]) { continue; }
      var cx=(next.x+0.5)*s;
      var cy=(next.y+0.5)*s;
      var cover=botCoverCost(enemy,cx,cy)+botMineCost(cx,cy);
      if(cover>1.55) { continue; }
      if(distance+cover<bestValue) { bestExit=next; bestValue=distance+cover; }
   }
   if(bestExit==undefined) { botLeaveCrate(); return undefined; }
   return botLaneWaypoint(here,bestExit);
}

function botReflectionWalls()
{
   var map=myMaze;
   var s=_root.SCALE;
   var cols=map.length;
   var rows=map[0].length;
   var walls=[];
   for(var x=0;x<cols;x++)
   {
      for(var y=0;y<rows;y++)
      {
         var left=Math.floor(x*s);
         var right=Math.floor((x+1)*s);
         var top=Math.floor(y*s);
         var bottom=Math.floor((y+1)*s);
         if(map[x][y][2]!=0 || x==0 && map[x][y][0]!=0) { walls.push([false,left,top,bottom]); }
         if(map[x][y][1]!=0 || y==rows-1 && map[x][y][0]!=0) { walls.push([true,bottom,left,right]); }
         if(x==cols-1 && map[x][y][0]!=0) { walls.push([false,right,top,bottom]); }
         if(y==0 && map[x][y][0]!=0) { walls.push([true,top,left,right]); }
      }
   }
   return walls;
}

function botReflectionAngles(base, target)
{
   if(botMirrorWalls==undefined) { botMirrorWalls=botReflectionWalls(); }
   var s=_root.SCALE;
   var thickness=Math.floor(s/16);
   var reach=(myTank.currentWeapon=="laser" ? _root.tacticsLaserReach() : 6.5)*s;
   var best={cost:Infinity};
   var second={cost:Infinity};
   for(var i=0;i<botMirrorWalls.length;i++)
   {
      var wall=botMirrorWalls[i];
      var flat=wall[0];
      var own=flat ? myTank._y : myTank._x;
      var other=flat ? target.y : target.x;
      var side=own>wall[1] ? 1 : -1;
      var edge=wall[1]+side*thickness;
      if((other-edge)*side<=0 || (own-edge)*side<=0) { continue; }
      var reflected=2*edge-other;
      var dx=(flat ? target.x : reflected)-myTank._x;
      var dy=(flat ? reflected : target.y)-myTank._y;
      var fraction=(edge-own)/(reflected-own);
      var point=flat ? myTank._x+dx*fraction : myTank._y+dy*fraction;
      if(point<wall[2]+0.07*s || point>wall[3]-0.07*s) { continue; }
      var length=Math.sqrt(dx*dx+dy*dy);
      if(length>reach) { continue; }
      var heading=botBearing(dx,dy);
      var turns=Math.round(botDifference(heading,base)/myTank.turnSpeed);
      var angle=base+myTank.turnSpeed*turns;
      var cost=length+s*(0.022*Math.abs(turns)+0.028*Math.abs(botDifference(heading,angle)));
      var bounceX=myTank._x+dx*fraction;
      var bounceY=myTank._y+dy*fraction;
      if(cost>=second.cost || !_root.tacticsLine(myTank._x,myTank._y,bounceX+(flat ? 0 : side)*2,bounceY+(flat ? side : 0)*2)) { continue; }
      if(angle==best.angle) { continue; }
      if(cost<best.cost) { second=best; best={angle:angle,cost:cost}; }
      else { second={angle:angle,cost:cost}; }
   }
   var angles=[];
   if(best.angle!=undefined) { angles.push(best.angle); }
   if(second.angle!=undefined) { angles.push(second.angle); }
   return angles;
}
