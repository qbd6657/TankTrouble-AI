// In a blind alley the two parallel walls restrict lateral escape.
// Head for the first bend before the opponent completes its aim.
function botLaserExit(enemy,chosen)
{
   var s=_root.SCALE;
   var here=botCurrentPose();
   var cell=_root.tacticsCell(myMaze,here.x,here.y);
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
   if(exits.length==0 || exits.length>2) { return undefined; }
   var goal;
   if(exits.length==2 && exits[0].x!=exits[1].x && exits[0].y!=exits[1].y)
   {
      if(!botLaserBend || botTick-botLaserBend.tick>35 || botLaserBend.x!=cell.x || botLaserBend.y!=cell.y) { return undefined; }
      var step=exits[0].x==botLaserBend.fromX && exits[0].y==botLaserBend.fromY ? exits[1] : exits[0];
      goal={x:(step.x+0.5)*s,y:(step.y+0.5)*s};
   }
   else for(var j=0;j<exits.length;j++)
   {
      var dx=exits[j].x-cell.x;
      var dy=exits[j].y-cell.y;
      for(var k=1;k<=5;k++)
      {
         var x=cell.x+k*dx;
         var y=cell.y+k*dy;
         var options=_root.tacticsExits(myMaze,x,y);
         if(options.length==1) { break; }
         if(options.length>2 || options[0].x!=options[1].x && options[0].y!=options[1].y)
         {
            if(goal!=undefined) { return undefined; }
            goal={x:(x+0.5)*s,y:(y+0.5)*s,corner:{x:x,y:y,fromX:x-dx,fromY:y-dy,tick:botTick}};
            break;
         }
         if(k==5) { return undefined; }
      }
   }
   if(goal==undefined || Math.abs(enemy._x-goal.x)+Math.abs(enemy._y-goal.y)<s || botMineCost(goal.x,goal.y)>0) { return undefined; }
   if(goal.corner)
   {
      botLaserBend=goal.corner;
      var gap=Math.abs(here.x-goal.x)+Math.abs(here.y-goal.y);
      var bends=_root.tacticsExits(myMaze,goal.corner.x,goal.corner.y);
      if(gap<0.70*s && bends.length==2)
      {
         var out=bends[0].x==goal.corner.fromX && bends[0].y==goal.corner.fromY ? bends[1] : bends[0];
         goal.x+=(out.x-goal.corner.x)*s*0.65;
         goal.y+=(out.y-goal.corner.y)*s*0.65;
      }
   }
   var error=botDifference(botBearing(goal.x-here.x,goal.y-here.y),myTank._rotation);
   var sign=Math.abs(error)>115 ? -1 : 1;
   if(sign<0) { error=botDifference(error,180); }
   var move={move:sign,turn:Math.abs(error)<myTank.turnSpeed*0.6 ? 0 : (error>0 ? 1 : -1)};
   if(botDrivePose(here,move.move,move.turn).blocked) { move.turn=0; }
   if(move.move==chosen.move && move.turn==chosen.turn) { return undefined; }
   if(botDrivePose(here,move.move,move.turn).blocked) { return undefined; }
   var margin=botSafety(botTracks,move.move,move.turn,3,12);
   if(margin<1.25 && margin<botSafety(botTracks,chosen.move,chosen.turn,3,12)) { return undefined; }
   return move;
}

// Match the moving beam tip against the oriented hull and narrow muzzle.
// Distance in cells, with a small allowance for quantization and hit testing.
function botBeamMargin(pose, points)
{
   var margin=0.16;
   for(var j=0;j<points.length;j++)
   {
      var dx=(points[j].x-pose.x)/_root.SCALE;
      var dy=(points[j].y-pose.y)/_root.SCALE;
      var u=dx*pose.cos+dy*pose.sin;
      var v=Math.abs(dy*pose.cos-dx*pose.sin);
      margin=Math.min(margin,Math.max(Math.abs(u)-0.24,v-0.18),Math.max(-u,u-0.31,v-0.045));
   }
   return margin;
}

function botBeamEscape(chosen)
{
   var beams=[];
   var last=0;
   var here=botCurrentPose();
   for(var name in _root.game)
   {
      if(name.indexOf("laser")!=0) { continue; }
      var c=_root.game[name];
      if(!c.active || !(c.lifetime>1)) { continue; }
      var ray={x:c._x+c.x,y:c._y+c.y,vx:c.xSpeed,vy:c.ySpeed};
      var n=_root.LASERHITCHECKINTERVALS;
      var limit=Math.min(c.lifetime,_root.LASERLIFETIME)*n;
      for(var k=1;k<=limit;k++)
      {
         _root.tacticsProjectileStep(ray);
         if(k<=n || k<c.deadly) { continue; }
         var t=Math.ceil(k/n);
         var range=(0.49+t/30)*_root.SCALE;
         if(Math.abs(ray.x-here.x)>range || Math.abs(ray.y-here.y)>range) { continue; }
         if(beams[t]==undefined) { beams[t]=[]; }
         beams[t].push({x:ray.x,y:ray.y});
         last=Math.max(last,t);
      }
   }
   if(!last) { return undefined; }
   var pending=_root.pendingInput;
   var start=botDrivePose(here,(pending&1 ? 1 : 0)-(pending&2 ? 1 : 0),
      (pending&8 ? 1 : 0)-(pending&4 ? 1 : 0));
   if(start.blocked) { start=here; }
   var other=[];
   for(var j=0;j<botTracks.length;j++)
   {
      var tr=botTracks[j];
      if(!tr.unfired && tr[1]!=undefined && tr[1].beam==undefined) { other.push(tr); }
   }
   var bestScore=-Infinity;
   var best;
   var original=-Infinity;
   // Compare straight runs, short steering corrections and sustained turns.
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         for(var steer=1;steer<=last;steer=steer==1 ? 3 : last)
         {
            var pose=start;
            var margin=0.16;
            for(var i=2;i<=last;i++)
            {
               var prev=pose;
               var next=botDrivePose(pose,move,i<=steer+1 ? turn : 0);
               if(next.blocked && i==2) { margin=-1; break; }
               if(next.blocked) { next=pose; }
               pose=next;
               if(beams[i]!=undefined)
               {
                  margin=Math.min(margin,botBeamMargin(pose,beams[i]),botBeamMargin(prev,beams[i]));
               }
               for(var h=0;h<other.length;h++)
               {
                  var safe=_root.tacticsClearance(other[h],i,pose.x,pose.y,pose.cos,pose.sin,_root.SCALE);
                  margin=Math.min(margin,(Math.sqrt(safe)-1)*0.24);
               }
            }
            var same=chosen.move==move && chosen.turn==turn;
            if(same) { original=Math.max(original,margin); }
            var score=margin+(same ? 0.004 : 0)+(move!=0 && move==botAppliedMove ? 0.002 : 0);
            if(score>bestScore) { bestScore=score; best={move:move,turn:turn,fire:false}; }
            if(turn==0 || steer>=last-1) { break; }
         }
      }
   }
   if(bestScore<=0.004 || original>=0.06 || bestScore<=original+0.004 || best.move==chosen.move && best.turn==chosen.turn) { return undefined; }
   return best;
}

function botLaserIntent(pose, track)
{
   var limit=botLaserHorizon(_root.game["tank"+(1-myTank.playerNumber)],pose);
   var hit=botShotTime(myTank._rotation,track,0,limit);
   if(hit>=0 && botLaserLockSafe()) { return {move:0,turn:0,fire:true,impact:hit,eta:hit}; }

   var best;
   for(var turn=-1;turn<=1;turn+=2)
   {
      if(botDrivePose(pose,0,turn).blocked) { continue; }
      hit=botShotTime(myTank._rotation+turn*myTank.turnSpeed,track,1,limit);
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

function botLaserExposure(lanes, pose, time)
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
      // A crossing before the beam arrives is safe. At the horizon
      // retain later threats, as the tank may stop at its destination.
      var arrival=lane.arrival+lane.flight*fraction;
      if(time!=undefined && time<11 && arrival>time+1.5) { continue; }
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
         margin=botLaserExposure(lanes,pose).margin;
         floor=Math.min(floor,margin);
         exposure+=(11-i)*Math.max(0,1.45-margin);
         break;
      }
      pose=next;
      progress=i;
      margin=botLaserExposure(lanes,pose,i+1).margin;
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
   var queued=_root.pendingInput;
   var scheduled=botDrivePose(pose,(queued&1 ? 1 : 0)-(queued&2 ? 1 : 0),
      (queued&8 ? 1 : 0)-(queued&4 ? 1 : 0));
   if(!scheduled.blocked) { pose=scheduled; }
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

// Ruffle tests the beam against stroked wall segments. At an exposed
// endpoint the hit region is circular, not the square used for tank routing.
function botLaserWall(x,y,p)
{
   var s=_root.SCALE;
   var col=Math.round(x/s),row=Math.round(y/s);
   if(Math.abs(x-col*s)>p.radius+1.1 && Math.abs(y-row*s)>p.radius+1.1) { return false; }
   // localToGlobal truncates local offsets toward zero before translation.
   x=p.ox+Math.trunc((x-p.ox)*20)/20;
   y=p.oy+Math.trunc((y-p.oy)*20)/20;
   var dx=x-Math.floor(col*s),dy=y-Math.floor(row*s);
   var radius=p.radius;
   if(Math.abs(dx)>radius && Math.abs(dy)>radius) { return false; }
   var cols=myMaze.length,rows=myMaze[0].length;
   if(Math.abs(dx)<=radius && col>=0 && col<=cols)
   {
      for(var j=Math.max(0,row-1);j<=Math.min(rows-1,row);j++)
      {
         var endY=Math.max(0,Math.floor(j*s)-y,y-Math.floor((j+1)*s));
         if(dx*dx+endY*endY<=radius*radius &&
            ((col<cols && myMaze[col][j][2]!=0) || (col==0 && myMaze[0][j][0]!=0) ||
             (col==cols && myMaze[cols-1][j][0]!=0))) { return true; }
      }
   }
   if(Math.abs(dy)<=radius && row>=0 && row<=rows)
   {
      for(var i=Math.max(0,col-1);i<=Math.min(cols-1,col);i++)
      {
         var endX=Math.max(0,Math.floor(i*s)-x,x-Math.floor((i+1)*s));
         if(dy*dy+endX*endX<=radius*radius &&
            ((row>0 && myMaze[i][row-1][1]!=0) || (row==0 && myMaze[i][0][0]!=0) ||
             (row==rows && myMaze[i][rows-1][0]!=0))) { return true; }
      }
   }
   return false;
}

function botLaserRay(x,y,heading)
{
   var s=_root.SCALE;
   // Native fireLaser uses a rounded PI and stores the muzzle in twips.
   var angle=(botDifference(heading,0)-90)*3.141593/180;
   var c=Math.cos(angle),d=Math.sin(angle);
   var speed=_root.LASERSPEED*s/(50*_root.LASERHITCHECKINTERVALS);
   var ox=Math.floor((x+c*s*4.5/16)*20)/20,oy=Math.floor((y+d*s*4.5/16)*20)/20;
   return {x:ox,y:oy,ox:ox,oy:oy,
      vx:c*speed,vy:d*speed,radius:Math.floor(s/16)};
}

function botLaserStep(p)
{
   var x=p.x+p.vx,y=p.y+p.vy;
   if(botLaserWall(x,y,p))
   {
      var hitX=botLaserWall(p.x-p.vx,y,p);
      var hitY=botLaserWall(x,p.y-p.vy,p);
      if(!hitX || hitY) { p.vx=-p.vx; }
      if(!hitY || hitX) { p.vy=-p.vy; }
      x=p.x+p.vx; y=p.y+p.vy;
   }
   p.x=x; p.y=y;
}

// Firing immobilizes the tank. Even if the predicted target moves out of
// the way, the complete beam must clear the locked hull and gun barrel.
// Only a moving shot has an estimated hull position. Recheck its near-edge
// bounces with a tolerance for Flash position rounding.
function botLaserReturn(pose)
{
   var s=_root.SCALE;
   var limit=_root.LASERLIFETIME*_root.LASERHITCHECKINTERVALS;
   var moving=pose.x!=myTank._x || pose.y!=myTank._y;
   for(var trial=0;trial<(moving ? 3 : 1);trial++)
   {
      var p=botLaserRay(pose.x,pose.y,pose.angle*180/Math.PI+90);
      p.radius+=trial==0 ? 0 : (trial==1 ? 0.075 : -0.075);
      for(var k=1;k<=limit;k++)
      {
         botLaserStep(p);
         if(k<_root.LASERDEADLY) { continue; }
         var x=(p.x-pose.x)/s,y=(p.y-pose.y)/s;
         if(Math.abs(x)>0.36 || Math.abs(y)>0.36) { continue; }
         var u=x*pose.cos+y*pose.sin,v=Math.abs(y*pose.cos-x*pose.sin);
         if((Math.abs(u)<0.25 && v<0.19) || (u>0 && u<0.33 && v<0.06)) { return true; }
      }
   }
   return false;
}



// Evaluate the beam from the pose at trigger time. Each forecast gets
// its own closest approach, since braking changes the arrival tick.
// Reflections use the same substep code as the normal laser planner.
function botLaserError(pose,paths,limit)
{
   var s=_root.SCALE,n=_root.LASERHITCHECKINTERVALS;
   var p=botLaserRay(pose.x,pose.y,pose.angle*180/Math.PI+90);
   var best=[Infinity,Infinity,Infinity],worst=Infinity;
   var horizon=limit==undefined ? _root.LASERLIFETIME : limit;
   for(var t=1;t<=horizon;t++)
   {
      for(var k=1;k<=n;k++)
      {
         botLaserStep(p);
         if(t==1 && k<_root.LASERDEADLY) { continue; }
         var x=(p.x-pose.x)/s,y=(p.y-pose.y)/s;
         var u=(x*pose.cos+y*pose.sin)/0.36,w=(x*pose.sin-y*pose.cos)/0.25;
         if(u*u+w*w<1) { return Infinity; }
         for(var j=0;j<3;j++)
         {
            var q=paths[j][t+1];
            var dx=(p.x-q.x)/s,dy=(p.y-q.y)/s;
            var d=dx*dx+dy*dy;
            if(d<best[j]) { best[j]=d; }
         }
      }
      worst=Math.max(best[0],best[1],best[2]);
      if(worst<0.01) { break; }
   }
   return worst;
}

function botLaserConfirm(enemy,cmd)
{
   if(!enemy.alive || _root.tacticsShieldActive(enemy) || !botLaserLockSafe() ||
      !myTank.triggerReleased || !myTank.laserReady || botMotionHistory.length<2) { return false; }
   var here=botCurrentPose(),mask=_root.pendingInput;
   var prevTurn=(mask&8 ? 1 : 0)-(mask&4 ? 1 : 0);
   var prevMove=(mask&1 ? 1 : 0)-(mask&2 ? 1 : 0);
   var pending=botDrivePose(here,prevMove,prevTurn);
   var turn=cmd.turn-prevTurn;
   if(pending.blocked || Math.abs(turn)>1) { return false; }
   var next=botDrivePose(pending,cmd.move,turn);
   if(next.blocked) { return false; }
   var end=_root.LASERLIFETIME+1;
   var paths=[botEnemyTrack(enemy,end),botEnemyPaceTrack(enemy,end,1),botEnemyPaceTrack(enemy,end,0)];
   // Prefer a short beam while the opponent can change lanes. Re-open
   // longer banks gradually if the angle stays blocked or the target stops.
   var horizon=botLaserHorizon(enemy,next);
   var error=botLaserError(next,paths,horizon);
   // A distant target turning at speed has more time to reverse.
   // A confirmed stationary target allows a little more lateral error.
   var dx=enemy._x-next.x,dy=enemy._y-next.y,s=_root.SCALE;
   var uncertain=dx*dx+dy*dy>16*s*s && Math.abs(botEnemyYaw)>2 && botStillTicks<3;
   var radius=uncertain ? 0.09 : (botStillTicks>=3 ? 0.16 : 0.14);
   if(error<=radius*radius)
   {
      if(!botLaserReturn(next)) { return true; }
      error=Infinity;
   }
   // A grazing shot must not freeze the aim. Seek a better neighboring
   // heading only for a stationary shot, leaving escape controls intact.
   if(cmd.move==0 && cmd.turn==0 && !prevMove && !prevTurn)
   {
      for(var r=-1;r<=1;r+=2)
      {
         var trial=botDrivePose(here,0,r);
         if(trial.blocked || botSafety(botTracks,0,r,1,10)<1.36) { continue; }
         var miss=botLaserError(trial,paths,horizon);
         if(miss+0.0009<error && !botLaserReturn(trial)) { error=miss; cmd.turn=r; }
      }
   }
   return false;
}



// At long range even the nearest legal heading can graze a stationary
// target. Move across the sight line on a short arc, then unwind the
// turn. Discard the arc on target motion, delayed inputs or danger.
function botLaserShiftAim(enemy,pose)
{
   var s=_root.SCALE;
   var plan=botLaserShift;
   if(botStillTicks<5 || botTracks.length || botUnwantedCrates.length || botPocketCommands.length ||
      _root.tacticsShieldActive(enemy) || myTank.hitSomething)
   {
      botLaserShift=undefined;
      return;
   }
   if(plan && plan.tick==botTick-1 && plan.x==enemy._x && plan.y==enemy._y && plan.left>0)
   {
      plan.tick=botTick;
      plan.left--;
      return {move:1,turn:plan.left>=plan.steps ? plan.sign : -plan.sign,fire:false,realign:true};
   }
   botLaserShift=undefined;
   var x=(enemy._x-pose.x)/s,y=(enemy._y-pose.y)/s;
   var delta=botDifference(botBearing(x,y),myTank._rotation);
   if(Math.abs(delta)>myTank.turnSpeed/2+0.01 || x*x+y*y<12.25 ||
      !_root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y)) { return; }
   var miss=y*pose.cos-x*pose.sin;
   if(Math.abs(miss)<0.15) { return; }
   var sign=miss>0 ? 1 : -1;
   for(var steps=3;steps<=10;steps++)
   {
      var p=pose;
      for(var k=1;k<=2*steps;k++)
      {
         p=botDrivePose(p,1,k<=steps ? sign : -sign);
         if(p.blocked || botFieldRoom(p,k)<1.35) { break; }
      }
      if(k<=2*steps) { continue; }
      var cross=((enemy._y-p.y)*p.cos-(enemy._x-p.x)*p.sin)/s;
      if(Math.abs(cross)<0.105 && _root.tacticsLine(p.x,p.y,enemy._x,enemy._y))
      {
         botLaserShift={tick:botTick,x:enemy._x,y:enemy._y,left:2*steps-1,sign:sign,steps:steps};
         return {move:1,turn:sign,fire:false,realign:true};
      }
   }
}

// Score the near leg independently of the crate itself. ETA and steering
// horizons use 60 Hz simulation ticks. Never trade a known crossing for loot.
function botLaserPickupDrive(enemy,goal,continuing)
{
   var s=_root.SCALE,crate=botPickupCrate,p=botCurrentPose();
   var threat=_root.tacticsAim(enemy,p.x,p.y);
   var gap=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
   var line=_root.tacticsLine(p.x,p.y,enemy._x,enemy._y);
   if(line && gap<=1.45 || threat.eta<=24) { return; }
   var here=_root.tacticsCell(myMaze,p.x,p.y);
   var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var dest=_root.tacticsCell(myMaze,crate._x,crate._y);
   var dist=_root.distancesForMaze[dest.x][dest.y];
   var steps=dist[here.x][here.y];
   var lead=dist[foe.x][foe.y]-steps;
   var shotLine=_root.tacticsLine(crate._x,crate._y,enemy._x,enemy._y);
   var stock=_root.settingsMaxBullets-myTank.bulletsFired;
   var value=botCrateValue("laser",!shotLine,gap)+Math.min(3,lead)*0.24;
   value+=stock<=1 ? 0.70 : 0;
   if(continuing && botPickupProgress!=undefined) { value+=0.42; }
   if(shotLine && lead>=2) { value+=0.48; }
   value-=Math.min(12,steps)*0.26;
   var drive=botSteerTo(p,goal,true);
   var safety=botSafety(botTracks,drive.move,drive.turn,5,24);
   if(safety<=1.45) { return; }
   var end=p;
   for(var k=1;k<=12;k++)
   {
      var next=botDrivePose(end,drive.move,k<=5 ? drive.turn : 0);
      if(next.blocked) { break; }
      end=next;
   }
   var forward=_root.tacticsAim(enemy,end.x,end.y);
   if(forward.eta<=19) { return; }
   var danger=Math.max(threat.pressure,forward.pressure);
   var eta=Math.min(threat.eta,forward.eta);
   var cost=danger*(1.4+Math.max(0,58-eta)*0.12);
   cost+=Math.max(0,2.4-safety)*0.75;
   cost+=Math.max(0,1.2-lead)*0.5;
   if(line && gap<2.15 && enemy.ready) { cost+=(2.15-gap)*2.4; }
   if(value<=cost) { return; }
   return drive;
}

// Never shorten a direct shot. Long banks against an occluded moving
// target give it multiple chances to leave the predicted corridor.
function botLaserHorizon(enemy,p)
{
   var life=_root.LASERLIFETIME;
   if(botLaserAcquired==undefined || botStillTicks>=32 ||
      _root.tacticsLine(p.x,p.y,enemy._x,enemy._y)) { return life; }
   var age=botTick-botLaserAcquired;
   return Math.min(life,9+Math.max(0,Math.floor((age-65)/6)));
}
