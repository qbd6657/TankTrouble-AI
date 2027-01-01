// Track actual displacement, including the effect of contact and input lag.
// Waiting with a stable heading and rotating through a large angle are not jams.
function botObserveMotion()
{
   var h=botMotionHistory;
   var last=h[h.length-1];
   if(last!=undefined && botTick-last.tick>1)
   {
      // Drop stale movement commitments after missed observations.
      h.length=0;
      botCommit=botShotPlan=undefined;
      botRearmFrame=botTick;
      botManeuver=[];
      botPocketCommands=[];
   }
   h.push({x:myTank._x,y:myTank._y,a:myTank._rotation,tick:botTick,hit:myTank.hitSomething});
   if(h.length>16) { h.shift(); }
   botJam=0;
   if(h.length<12) { return; }
   var travel=0,rotation=0,contacts=0;
   for(var i=1;i<h.length;i++)
   {
      travel+=Math.abs(h[i].x-h[i-1].x)+Math.abs(h[i].y-h[i-1].y);
      rotation+=Math.abs(botDifference(h[i].a,h[i-1].a));
      if(h[i].hit) { contacts++; }
   }
   var net=(Math.abs(myTank._x-h[0].x)+Math.abs(myTank._y-h[0].y))/_root.SCALE;
   if(net<0.09 && Math.abs(botDifference(myTank._rotation,h[0].a))<12 &&
      (contacts>=4 || rotation>24 || travel>0.19*_root.SCALE)) { botJam=1; }
}

function botProjectedTrail(pose,limit)
{
   var s=_root.SCALE;
   var v=s*_root.BULLETSPEED/(50*_root.BULLETHITCHECKINTERVALS);
   var p={x:pose.x+pose.cos*s*4.5/16,y:pose.y+pose.sin*s*4.5/16,vx:v*pose.cos,vy:v*pose.sin};
   var trail=[{x:p.x,y:p.y}];
   for(var i=1;i<=(limit || 36);i++)
   {
      botBallAdvance(p,_root.BULLETHITCHECKINTERVALS);
      trail.push({x:p.x,y:p.y,armed:true});
   }
   return trail;
}

// Branch over nine legal inputs. Beyond the first turn segment, coast or brake.
// Score the narrowest point and keep the number of distinct safe continuations.
function botRoutes(start,tracks,action,delay,limit)
{
   var best,high=-Infinity,open=0;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var pose=start,margin=9,usable=0;
         for(var t=1;t<=limit;t++)
         {
            var steer=t<=6 ? turn : 0;
            var next=botDrivePose(pose,move,steer);
            if(next.blocked && steer!=0 && t>1) { next=botDrivePose(pose,move,0); }
            if(next.blocked && t==1) { margin=0; break; }
            if(!next.blocked) { pose=next; usable++; }
            margin=Math.min(margin,botManeuverMargin(tracks,t+delay,pose));
            if(margin<0.98) { break; }
         }
         if(margin<1.06) { continue; }
         open++;
         var score=Math.min(2.6,margin)+0.02*usable-2.2*botEdgeCost(pose);
         if(move==action.move && turn==action.turn) { score+=0.15; }
         if(move!=0 && botJam) { score+=0.42; }
         if(!botHasPivot(pose)) { score-=0.36; }
         if(score>high)
         {
            var order={move:move,turn:turn,fire:false};
            if(botGuardCrates(_root.game["tank"+(1-myTank.playerNumber)],order,1.5,true)!=order) { continue; }
            high=score;
            best=order;
         }
      }
   }
   return {best:best,open:open};
}

function botReviewPlan(enemy,action,fire,standing)
{
   var result={action:action,fire:fire};
   if(myTank.currentWeapon!="bullet" || myTank.remoteControlling) { botCommit=undefined; return result; }
   var here=botCurrentPose();
   var next=botDrivePose(here,action.move,action.turn);
   var locked=botPocketCommands.length>0 || action.pocket!=undefined;
   if(fire)
   {
      if(next.blocked) { result.fire=false; return result; }
      var trail=botProjectedTrail(next);
      // Existing tracks start before the move, this one starts after it.
      trail.unshift(trail[0]);
      var tracks=botTracks.concat([trail]);
      var paths=botRoutes(next,tracks,action,1,28);
      var close=action.closeShot || action.impact>0 && action.impact<=4;
      if(paths.best==undefined && !close && !locked && action.direct &&
         action.impact>0 && action.impact<=12 && enemy.alive &&
         botSafety(botTracks,action.move,action.turn,3,action.impact+1)>=1.35 &&
         myTank.bulletsFired<_root.settingsMaxBullets-1 && botFinalSlot(enemy,action))
      {
         // Do not discard an immediate finish merely because the long
         // constant-input rollout runs out of space after impact.
         paths=botRoutes(next,tracks,action,1,Math.max(12,action.impact+5));
      }
      if(paths.best==undefined && !close && !locked && action.direct && action.impact>0 &&
         action.impact<=32 && botStillTicks>=4 && enemy.alive)
      {
         // The verified shot cannot return before impact. Check only
         // live threats up to that point, then replan next tick.
         var live=[];
         for(var k=0;k<botTracks.length;k++)
         {
            if(!botTracks[k].unfired) { live.push(botTracks[k]); }
         }
         var x=enemy._x-next.x,y=enemy._y-next.y;
         if(Math.abs(x*next.sin-y*next.cos)<0.085*_root.SCALE &&
            botDirectRayClear(next,next.cos*_root.SCALE*_root.BULLETSPEED/50,
               next.sin*_root.SCALE*_root.BULLETSPEED/50,action.impact,{checked:0,wall:Infinity}))
         {
            paths=botRoutes(next,live,action,1,action.impact);
         }
      }
      if(paths.best==undefined && !close && !locked)
      {
         result.fire=false;
         botDecision="no-exit";
         botShotPlan=undefined;
      }
      else if(paths.best!=undefined && !locked)
      {
         botCommit={order:paths.best,until:botTick+4,stock:myTank.bulletsFired};
      }
      return result;
   }
   if(locked || botDecision=="disengage" || botDecision=="clear-wall" || botDecision=="avoid-crate") { return result; }
   if(botCommit!=undefined && botTick<=botCommit.until && myTank.bulletsFired>botCommit.stock)
   {
      var follow=botCommit.order;
      var margin=botSafety(botTracks,follow.move,follow.turn,4,18);
      if(margin>=1.28 && botSafety(botTracks,action.move,action.turn,4,18)<1.16)
      {
         botDecision="follow";
         result.action=follow;
         return result;
      }
   }
   if(botJam && botDecision!="evade" && !action.realign)
   {
      var free=botRoutes(here,botTracks,action,0,18);
      if(free.best!=undefined && free.best.move!=0)
      {
         botManeuver=[];
         botPocketCommands=[free.best,free.best];
         result.action=free.best;
         botDecision="unstick";
         botMotionHistory=[];
      }
   }
   return result;
}

// Re-evaluate close exchanges together with the movement that would execute
// the command. Only consider ordinary game controls, using the same snapshot.
function botDuelChoice(enemy,order,standing)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      !myTank.triggerReleased || order.pocket!=undefined || botPocketCommands.length>0 ||
      botDecision=="avoid-crate" || botDecision=="pickup" || _root.tacticsShieldActive(enemy)) { return order; }
   var s=_root.SCALE;
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   if(slots<2 || botCooldown>0) { return order; }
   var here=botCurrentPose();
   var dx=enemy._x-here.x;
   var dy=enemy._y-here.y;
   var gap=Math.sqrt(dx*dx+dy*dy)/s;
   if(gap>2.45 || gap<0.28 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return order; }
   var bearing=botDifference(botBearing(dx,dy),myTank._rotation);
   if(Math.abs(bearing)>38) { return order; }
   var frames=Math.min(68,Math.ceil(gap*50/_root.BULLETSPEED)+4);
   var straight=botEnemyPaceTrack(enemy,frames+2,1);
   var brake=botEnemyPaceTrack(enemy,frames+2,0.25);
   var curve=botEnemyTrack(enemy,frames+2);
   var original=botSafety(botTracks,order.move,order.turn,3,12);
   var best,high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      for(var move=-1;move<=1;move++)
      {
         var next=botDrivePose(here,move,turn);
         if(next.blocked) { continue; }
         var safe=botSafety(botTracks,move,turn,3,12);
         if(safe<Math.max(1.18,Math.min(1.8,original)-0.08)) { continue; }
         var cx=next.cos,cy=next.sin;
         var fx=next.x+s*cx*4.5/16;
         var fy=next.y+s*cy*4.5/16;
         var vx=cx*_root.BULLETSPEED*s/50,vy=cy*_root.BULLETSPEED*s/50;
         var first=Infinity,second=Infinity,third=Infinity;
         var eta=0;
         for(var t=1;t<=frames;t++)
         {
            fx+=vx; fy+=vy;
            var a=straight[t+1],b=brake[t+1],c=curve[t+1];
            var q=(fx-c.x)*(fx-c.x)+(fy-c.y)*(fy-c.y);
            if(q<third) { third=q; eta=t; }
            first=Math.min(first,(fx-a.x)*(fx-a.x)+(fy-a.y)*(fy-a.y));
            second=Math.min(second,(fx-b.x)*(fx-b.x)+(fy-b.y)*(fy-b.y));
         }
         var worst=Math.max(first,second,third)/(s*s);
         var middle=(first+second+third-Math.max(first,second,third)-Math.min(first,second,third))/(s*s);
         if(middle>0.024 || eta>14 && worst>0.056 || (slots==2 && eta>31)) { continue; }
         var score=-11*middle-3*Math.min(0.1,worst)-eta*0.017+Math.min(2,safe)*0.20;
         if(move==order.move) { score+=0.08; }
         if(turn==order.turn) { score+=0.025; }
         if(score<=high) { continue; }
         var candidate={move:move,turn:turn,fire:true,direct:true,confirmed:true,impact:eta};
         if(!botDirectRayClear(next,vx,vy,eta,{checked:0,wall:Infinity}) ||
            botGuardCrates(enemy,candidate,standing,true)!=candidate) { continue; }
         high=score; best=candidate;
      }
   }
   if(best==undefined) { return order; }
   botDecision="intercept";
   return best;
}


// Test independent throttle and steering choices against the existing volley.
// A path blocked by a wall stops at its last legal pose. Do not count a
// continuation already covered by an earlier shot as a new opportunity.
function botOpenExits(enemy,horizon)
{
   var s=_root.SCALE,own=[],open=[];
   var reach=s*(0.22+horizon*enemy.forwardSpeed/s);
   for(var i=0;i<botRays.length;i++)
   {
      var ray=botRays[i];
      if(!ray.own) { continue; }
      for(var t=Math.max(1,ray.start-ray.offset);t<=horizon && t+ray.offset<=ray.end;t++)
      {
         var pt=ray.points[t+ray.offset];
         if(Math.abs(pt.x-enemy._x)<reach && Math.abs(pt.y-enemy._y)<reach) { own.push(ray); break; }
      }
   }

   var a=(enemy._rotation-90)*Math.PI/180;
   var origin={x:enemy._x,y:enemy._y,angle:a,cos:Math.cos(a),sin:Math.sin(a)};
   for(var m=-1;m<=1;m++)
   {
      for(var r=-1;r<=1;r++)
      {
         if(m==0 && r!=0) { continue; }
         var p=origin,path=[p],caught=false;
         for(t=1;t<=horizon && !caught;t++)
         {
            var q=botDrivePose(p,m,r);
            if(!q.blocked) { p=q; }
            path.push(p);
            for(i=0;i<own.length;i++)
            {
               ray=own[i];
               var k=ray.offset+t;
               if(k<ray.start || k>ray.end) { continue; }
               pt=ray.points[k];
               // Live projectiles advance before the next tank move.
               var prior=path[t-1];
               var x=pt.x-prior.x,y=pt.y-prior.y;
               if(x*x+y*y<0.0225*s*s) { caught=true; break; }
            }
         }
         if(!caught)
         {
            // Rank the remaining controls by observed throttle and yaw.
            // A path into open space also costs us more to leave uncovered.
            var v=(botEnemyVX*origin.cos+botEnemyVY*origin.sin)/s;
            var expected=Math.abs(v)<0.006 ? 0 : v>0 ? 1 : -1;
            var steer=Math.abs(botEnemyYaw)<0.3*enemy.turnSpeed ? 0 : botEnemyYaw>0 ? 1 : -1;
            var confidence=botTick-botLastFlip<8 ? 0.25 : Math.min(1,Math.max(botRunTicks,botStillTicks)/9);
            var likely=m==expected ? (m==0 || r==steer ? 1 : 0.4) : 0;
            var room=Math.max(0,1-3*botEdgeCost(p));
            path.value=0.65+0.35*room+confidence*likely;
            open.push(path);
         }
      }
   }
   return open.length ? open : undefined;
}

// Evaluate a follow-up after turning either way or holding the current
// angle. The second command is never committed without a fresh observation.
function botPair(next,open,horizon,slots)
{
   var first=botProjectedTrail(next,horizon-1),s=_root.SCALE,left=[],gain=0,total=0;
   for(var j=0;j<open.length;j++)
   {
      var path=open[j];
      for(var t=1;t<horizon;t++)
      {
         var x=first[t].x-path[t+1].x,y=first[t].y-path[t+1].y;
         if(x*x+y*y<0.0225*s*s) { break; }
      }
      total+=path.value;
      if(t==horizon) { left.push(path); }
      else { gain+=path.value; }
   }
   var now=open.length-left.length;
   var follow=0;
   if(now && left.length && slots>=3 && horizon>6)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var p=next;
         for(var k=0;k<4;k++)
         {
            p=botDrivePose(p,0,turn);
            if(p.blocked || botBendMargin(p,k+4,true)<1.12) { break; }
         }
         if(k<4) { continue; }
         var trail=botProjectedTrail(p,horizon-5),add=0;
         for(j=0;j<left.length;j++)
         {
            path=left[j];
            for(t=1;t<=horizon-5;t++)
            {
               x=trail[t].x-path[t+5].x; y=trail[t].y-path[t+5].y;
               if(x*x+y*y<0.0225*s*s) { add++; break; }
            }
         }
         follow=Math.max(follow,add);
      }
   }
   return {now:now,next:follow,value:gain,coverage:total>0 ? gain/total : 0};
}

// A single direct duel owns the trigger. A blocked line remains a bank-shot
// problem. A committed escape can still fire without changing its controls.
function botCloseExchange(enemy,route,standing)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   var s=_root.SCALE,here=botCurrentPose();
   var x=enemy._x-here.x,y=enemy._y-here.y;
   var gap=Math.sqrt(x*x+y*y)/s;
   if(gap>1.45 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return undefined; }
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   if(slots<=0) { return {move:route.move,turn:route.turn,fire:false,pocket:route.pocket}; }
   var stable=botStillTicks>=5 || botTick<=7 && botStillTicks>0;
   var locked=botDecision=="avoid-crate" || botDecision=="pickup" || route.pocket!=undefined || botPocketCommands.length>0;
   var limit=Math.min(64,Math.ceil(gap*50/_root.BULLETSPEED)+20);
   var curve=botEnemyTrack(enemy,limit+2);
   var brake=botEnemyPaceTrack(enemy,limit+2,0.35);
   var ready=myTank.triggerReleased && _root.weaponReady(myTank,"bullet");

   // When both players are finishing the turn together, start
   // drifting off the line before the return can be fired.
   var facing=botDifference(botBearing(-x,-y),enemy._rotation);
   var sweep=botDifference(botBearing(x,y),myTank._rotation);
   if(!locked && enemy.ready && gap<=1 && gap>0.72 && stable && route.move==0 &&
      facing*botEnemyYaw>0 && Math.abs(facing)<55 && Math.abs(sweep)>14 &&
      Math.abs(Math.abs(facing)-Math.abs(sweep))<18 && botDecision!="evade")
   {
      var pivotTurn=sweep>0 ? 1 : -1;
      var drift={move:-1,turn:pivotTurn,fire:false};
      if(botSafety(botTracks,-1,pivotTurn,6,18)>1.55 &&
         botGuardCrates(enemy,drift,standing,true)==drift) { route=drift; }
   }
   var horizon=Math.min(limit,Math.max(18,Math.ceil((gap-4.5/16)*50/_root.BULLETSPEED)+9));
   var exits=ready && slots>=2 && gap>0.45 &&
      Math.abs(botDifference(botBearing(x,y),myTank._rotation))<26 ? botOpenExits(enemy,horizon) : undefined;
   var original=botSafety(botTracks,route.move,route.turn,2,10);
   // When both players have almost exhausted the volley, keep
   // the direct intercept and avoid interrupting the escape turn.
   var flexible=slots>1 || enemy.bulletsFired<3;
   var leadTurn=!stable && gap>1.12 && flexible;
   var best,high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      var same=turn==route.turn;
      if(!same && locked) { continue; }
      var next=botDrivePose(here,route.move,turn);
      if(next.blocked) { continue; }
      var angle=next.angle*180/Math.PI+90;
      var error=Math.abs(botDifference(botBearing(x,y),angle));
      var gain=0;
      var shot=false,miss=Infinity,time=0,slow=Infinity,coverage=0;
      if(ready && error<48)
      {
         var aim=botMeasureAim(next,curve,limit,brake);
         var vx=aim.vx,vy=aim.vy;
         miss=Math.sqrt(aim.miss)/s;
         slow=Math.sqrt(aim.slow)/s;
         time=aim.time;
         var radius=stable ? Math.max(0.045,gap*0.038) : (time<=12 ? 0.13 : 0.095);
         var cadence=time<=10 || (time<=13 && slow<0.10 && miss<0.08) ? 3 : 7;
         var urgent=slots==1 || time<=13 || stable && gap<=1.15;
         // Conserve the last slot when a matching shot is still on its way.
         if(slots<=2 && time>10 && botPreviousHeading!=undefined &&
            Math.abs(botDifference(angle,botPreviousHeading))<5) { cadence=18; }
         shot=miss<=radius && (time<=13 || slow<0.18) &&
            (route.fire || urgent && (botLastShot<=0 || botTick-botLastShot>=cadence)) &&
            botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity});
         if(exits!=undefined && time<horizon && miss<0.33)
         {
            var pair=botPair(next,exits,horizon,slots);
            coverage=pair.coverage;
            gain=pair.value+0.35*pair.next;
            // Fire before completing a perfect turn when both the current
            // path and braking path are covered and the rival can fire first.
            var race=enemy.ready && gap<1.12 && Math.abs(facing)<24 && slots>=2 &&
               pair.coverage>=0.66 && miss<0.105 && slow<0.125;
            var split=exits.length<7 && pair.coverage>=0.70 && miss<0.12 && slow<0.145;
            if(!shot && (race || split) && (botLastShot<=0 || botTick-botLastShot>=3) &&
               botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity})) { shot=true; }
            var finish=pair.now==exits.length;
            var force=pair.now>=3 && pair.now+pair.next==exits.length;
            if(!shot && !stable && botTick>7 && (finish || force) && miss<0.115 && slow<0.15 &&
               (botLastShot<=0 || botTick-botLastShot>=4) &&
               botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity})) { shot=true; }
         }
      }
      if(!shot && ready && gap<0.72 && error<32 && Math.abs(facing)<30 &&
         miss<0.10 && slow<0.12 && time<=10 && (botLastShot<=0 || botTick-botLastShot>=2) &&
         botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity})) { shot=true; }
      // A fast intercept on just one throttle is fragile. Keep turning
      // toward the stopped target while we still have the initiative.
      var cross=Math.abs(x*next.sin-y*next.cos)/s;
      var grace=Math.max(0,Math.abs(facing)-10)/enemy.turnSpeed;
      if(shot && exits && !stable && gap<1.25 && time>6 && grace>2 &&
         cross>0.15 && coverage<0.38 && Math.abs(error)<32 && botRunTicks<10)
      {
         shot=false;
      }
      if(!same && !shot && (!stable && gap>1.12 && (!leadTurn || error>32) || botDecision=="evade" && original<1.5)) { continue; }
      // When turning in place would lose the race, keep the escape throttle
      // and require only the immediate part of the new arc to stay clear.
      var pivot=gap<=1.16 && error>12 && !shot;
      if(!same && pivot && botSafety(botTracks,route.move,turn,1,5)<1.12) { continue; }
      if(!same && !pivot && botSafety(botTracks,route.move,turn,2,10)<Math.max(1.12,Math.min(2,original)-0.05)) { continue; }
      var score=(same ? 0.5 : 0)-error;
      if(leadTurn && error<=32)
      {
         var target=brake[Math.min(limit,Math.round((gap-0.28)*50/_root.BULLETSPEED))];
         score=(same ? 0.5 : 0)-Math.abs(botDifference(botBearing(target.x-next.x,target.y-next.y),angle));
      }
      if(shot)
      {
         var penalty=flexible ? 55*miss+47*slow : 90*miss+12*slow;
         score=100+3*gain-penalty-time*0.1+(same ? 0.7 : 0);
         if(gap<1.25 && !stable && exits) { score+=8*coverage-19*cross; }
      }

      if(score<=high) { continue; }
      var act={move:route.move,turn:turn,fire:shot,direct:true,impact:time,pocket:route.pocket,realign:!shot};
      if(!same && botGuardCrates(enemy,act,standing,true)!=act) { continue; }
      best=act; high=score;
   }
   if(best==undefined) { return {move:route.move,turn:route.turn,fire:false,pocket:route.pocket}; }
   if(ready && !best.fire && !stable && route.fire && slots>1 && (route.confirmed || route.closeShot || botConfirmShot(enemy,route))) { return route; }
   if(!best.fire && best.turn==route.turn && !route.fire) { return route; }
   if(best.turn!=route.turn) { botManeuver=[]; }
   botDecision=best.fire ? "snap" : "align";
   return best;
}

// Ballistic traces live on the worker's projectile objects. Discard a trace on
// velocity, lifetime, map or observed path changes. Never extrapolate through
// a moving shield as if it were a fixed wall.
function botWatchRays()
{
   botRays=[];
   var game=_root.game;
   var shielded=_root.tacticsShieldActive(game.tank0) || _root.tacticsShieldActive(game.tank1);
   var steps=_root.BULLETHITCHECKINTERVALS;
   for(var name in game)
   {
      if(name.indexOf("bullet")!=0) { continue; }
      var clip=game[name];
      if(!(clip.lifetime>0) || clip.xSpeed==undefined) { continue; }
      if(shielded) { clip.laneTrace=undefined; continue; }
      var ray=clip.laneTrace;
      var offset=ray==undefined ? -1 : botTick-ray.tick;
      var at=offset<0 ? undefined : ray.points[offset];
      if(at==undefined || ray.map!=myMaze || ray.scale!=_root.SCALE ||
         Math.abs(at.x-clip.x)>0.06 || Math.abs(at.y-clip.y)>0.06 ||
         Math.abs(at.vx-clip.xSpeed)>0.00001 || Math.abs(at.vy-clip.ySpeed)>0.00001 ||
         clip.lifetime+offset>ray.points.length-1)
      {
         var p={x:clip.x,y:clip.y,vx:clip.xSpeed,vy:clip.ySpeed};
         var points=[{x:p.x,y:p.y,vx:p.vx,vy:p.vy}];
         var blocks=[];
         var block;
         for(var t=1;t<=clip.lifetime;t++)
         {
            if(t%16==1)
            {
               block={left:p.x,right:p.x,top:p.y,bottom:p.y};
               blocks.push(block);
            }
            botBallAdvance(p,steps);
            block.left=Math.min(block.left,p.x); block.right=Math.max(block.right,p.x);
            block.top=Math.min(block.top,p.y); block.bottom=Math.max(block.bottom,p.y);
            points.push({x:p.x,y:p.y,vx:p.vx,vy:p.vy,armed:true});
         }
         offset=0;
         ray=clip.laneTrace={tick:botTick,points:points,blocks:blocks,map:myMaze,scale:_root.SCALE};
      }
      ray.own=clip.owner==myTank;
      ray.offset=offset;
      ray.end=offset+clip.lifetime;
      ray.start=offset+Math.max(1,clip.deadly+1);
      botRays.push(ray);
   }
}

// Reject entire 16-frame blocks before testing individual swept segments.
function botLaneHit(paths,pose,from,to,threshold)
{
   var earliest=to+1,s=_root.SCALE,pad=s*0.51;
   for(var j=0;j<paths.length;j++)
   {
      var ray=paths[j];
      var first=Math.max(ray.start,ray.offset+from);
      var last=Math.min(ray.end,ray.offset+earliest-1);
      for(var t=first;t<=last;)
      {
         var index=(t-1)>>4;
         var block=ray.blocks[index];
         var stop=Math.min(last,16*(index+1));
         if(pose.x<block.left-pad || pose.x>block.right+pad ||
            pose.y<block.top-pad || pose.y>block.bottom+pad) { t=stop+1; continue; }
         for(;t<=stop;t++)
         {
            if(_root.tacticsClearance(ray.points,t,pose.x,pose.y,pose.cos,pose.sin,s)<threshold)
            {
               earliest=t-ray.offset;
               t=last+1;
               break;
            }
         }
      }
   }
   return earliest<Infinity && earliest<=to ? earliest : 0;
}

function botLaneSafe(pose,t)
{
   if(t<=36 && botManeuverMargin(botWideTracks,t,pose)<1.28) { return false; }
   var s=_root.SCALE;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j],k=t+ray.offset;
      if(k>=ray.start && k<=ray.end && _root.tacticsClearance(ray.points,k,pose.x,pose.y,pose.cos,pose.sin,s)<1.35) { return false; }
   }
   return true;
}
// Check a complete manoeuvre and its stopping point, not only the initial key.
// One tick of latency is already applied to the pose by the worker.
function botLaneCheck(start,commands,offset,until)
{
   var pose=start;
   for(var t=1;t<=commands.length-offset;t++)
   {
      var cmd=commands[offset+t-1];
      pose=botDrivePose(pose,cmd.move,cmd.turn);
      if(pose.blocked || !botLaneSafe(pose,t)) { return false; }
   }
   return !botLaneHit(botRays,pose,t,until,1.55);
}

// Projectile clearance alone can favor a short drive into a live opponent.
// Measure the closest approach along the whole route, including its prefix.
function botLaneExposure(here,enemy,commands,start)
{
   if(!enemy.alive || !enemy.ready) { return 0; }
   var s=_root.SCALE,x=here.x-enemy._x,y=here.y-enemy._y;
   var gap=Math.sqrt(x*x+y*y)/s;
   // Two vehicles closing head-on can consume most of a cell during
   // one exit. Reserve turning room even if a return shot is available.
   var headOn=Math.abs(botDifference(botBearing(x,y),enemy._rotation))<14 &&
      x*botEnemyVX+y*botEnemyVY>0.012*gap*s*s;
   // With no reply left, consider an oblique or reversing opponent
   // on a closing course, even when their turret is pointing elsewhere.
   var closing=!headOn && myTank.bulletsFired>=_root.settingsMaxBullets &&
      x*botEnemyVX+y*botEnemyVY>0.012*gap*s*s;
   // A loaded tank holding still can cover an exit without closing.
   var covered=gap<2.15 && Math.abs(botDifference(botBearing(x,y),enemy._rotation))<43 &&
      Math.abs(botDifference(botBearing(-x,-y),myTank._rotation))>58;
   // Check exposure on the far side of a corner, even with ammunition.
   var corner=gap<1.8 && enemy.bulletsFired>=2 && !botSightClear(here.x,here.y,enemy._x,enemy._y);
   var opening=0;
   // A possible future gun turn is less certain than a projectile in flight.
   // Do not charge every route for the same starting pose or for a distant
   // opponent behind cover. Sample the next short exchange only.
   var duel=_root.sameFrame && enemy.currentWeapon=="bullet" && gap<1.65 &&
      (covered || headOn || gap<1.25) && botSightClear(here.x,here.y,enemy._x,enemy._y);
   if(!duel && !corner && !headOn && !covered && myTank.bulletsFired<_root.settingsMaxBullets-1) { return 0; }
   var radius=headOn || closing || covered ? 1.45 : (myTank.bulletsFired>=_root.settingsMaxBullets ? 1 : 0.85);
   if(!duel && gap>radius+(commands.length-start)*myTank.forwardSpeed/s+(headOn || closing ? 0.4 : 0)) { return 0; }
   var limit=Math.min(radius,gap),closest=limit,pose=here;
   var horizon=Math.min(12,commands.length-start);
   var moving=closing ? botEnemyPaceTrack(enemy,horizon,1) : undefined;
   for(var i=start;i<commands.length;i++)
   {
      var c=commands[i];
      pose=botDrivePose(pose,c.move,c.turn);
      if(duel && i-start<14 && ((i-start)%5==3 || i==commands.length-1))
      {
         opening=Math.max(opening,0.55*botDuelExposure(pose,enemy,i-start+1));
      }
      var ahead=headOn ? Math.min(12,i-start+1) : 0;
      x=pose.x-enemy._x-ahead*botEnemyVX;
      y=pose.y-enemy._y-ahead*botEnemyVY;
      var d=Math.sqrt(x*x+y*y)/s;
      if(corner && d<1.38 && (d<1.0 || botSightClear(pose.x,pose.y,enemy._x,enemy._y)))
      {
         var off=Math.abs(botDifference(botBearing(-x,-y),pose.angle*180/Math.PI+90));
         var gun=Math.abs(botDifference(botBearing(x,y),enemy._rotation));
         var delay=Math.min(12,i-start+1)*myTank.turnSpeed;
         opening=Math.max(opening,Math.min(0.7,(off-Math.max(0,gun-delay)-14)/95));
      }
      if(d<closest && _root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y)) { closest=d; }
      if(closing)
      {
         var q=moving[Math.min(horizon,i-start+1)];
         x=pose.x-q.x; y=pose.y-q.y;
         var future=Math.sqrt(x*x+y*y)/s;
         if(future<closest && _root.tacticsLine(pose.x,pose.y,q.x,q.y)) { closest=future; }
      }
   }
   return limit-closest+opening;
}

// Account for the gun at the end of an escape, and for routes that
// surrender a junction to a loaded opponent. Preserve hard ray checks.
function botExitRisk(here,p,enemy,t)
{
   if(!enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet") { return 0; }
   var s=_root.SCALE,dx=enemy._x-p.x,dy=enemy._y-p.y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap>3.2) { return 0; }
   var a=_root.tacticsCell(myMaze,here.x,here.y),b=_root.tacticsCell(myMaze,p.x,p.y);
   var risk=0;
   if((a.x!=b.x || a.y!=b.y) && myTank.bulletsFired>=_root.settingsMaxBullets-1)
   {
      var count=_root.tacticsExits(myMaze,b.x,b.y).length;
      // Include a junction crossed mid-route, even when both ends
      // are corridors. The mouth is the last chance to change lanes.
      var mouth=a;
      if(Math.abs(a.x-b.x)+Math.abs(a.y-b.y)==2)
      {
         var links=_root.tacticsExits(myMaze,a.x,a.y);
         for(var i=0;i<links.length;i++)
         {
            var mid=links[i];
            if(Math.abs(mid.x-b.x)+Math.abs(mid.y-b.y)==1 &&
               _root.tacticsExits(myMaze,mid.x,mid.y).length>2 &&
               botSightClear((mid.x+0.5)*s,(mid.y+0.5)*s,(b.x+0.5)*s,(b.y+0.5)*s))
            {
               mouth=mid;
               break;
            }
         }
      }
      if(count<=2 && _root.tacticsExits(myMaze,mouth.x,mouth.y).length>count)
      {
         var x=(mouth.x+0.5)*s,y=(mouth.y+0.5)*s;
         risk=(count==1 ? 55 : 32)*botSealRisk(enemy,x,y,t+Math.hypot(x-p.x,y-p.y)/myTank.backUpSpeed);
      }
   }
   if(gap<1.9 && myTank.ready && myTank.bulletsFired>=_root.settingsMaxBullets-1 && botSightClear(p.x,p.y,enemy._x,enemy._y))
   {
      var aim=Math.abs(botDifference(botBearing(dx,dy),p.angle*180/Math.PI+90));
      var rival=Math.max(0,Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation))-t*enemy.turnSpeed);
      // Keep the front toward an active firing lane even on an
      // outbound arc. A distant, unaligned gun can be ignored.
      if(gap<Math.hypot(enemy._x-here.x,enemy._y-here.y)/s || rival<15)
      {
         risk+=Math.min(28,Math.max(0,aim-rival-8)*0.56);
      }
   }
   return risk;
}

function botLaneSearch(here,deadline,until,route,enemy,standing)
{
   var best,score=Infinity,blind=false;
   // In immediate crossfire, prioritize the existing live-ray solver.
   var positional=enemy.alive && enemy.ready && !botLaneHit(botRays,here,1,18,1.32);
   // Test straight exits first. In a corridor drive to the opening before
   // turning. In open ground either a short arc or a pivot can be faster.
   var options=[0,6,12,21,30,39,51,63];
   for(var i=0;i<options.length;i++)
   {
      var lead=options[i];
      if(lead>=deadline-4 || lead>=score) { break; }
      for(var m=1;m>=-1;m-=2)
      {
         var prefix=[],pose=here;
         var drive={move:m,turn:0,fire:false};
         for(var j=0;j<lead;j++)
         {
            pose=botDrivePose(pose,m,0);
            if(pose.blocked || !botLaneSafe(pose,j+1)) { break; }
            prefix.push(drive);
         }
         if(prefix.length<lead) { continue; }
         for(var a=0;a<(lead ? 4 : (blind ? 17 : 13));a++)
         {
            var steer=a%2==0 ? 1 : -1;
            var rotating=a<2 ? 10 : (a<4 ? 21 : (a<6 ? 7 : (a<8 ? 14 : 0)));
            if(a>=9) { rotating=a<11 ? 18 : 22; }
            // Shallow steering can pass between two slow return tracks.
            if(a>=13) { rotating=a<15 ? 2 : 4; }
            var arc=a>=4;
            var p=pose,commands=prefix.slice();
            var turn={move:arc ? m : 0,turn:steer,fire:false};
            var stop=Math.min(deadline-1,lead+rotating+38,score+3);
            for(var t=lead+1;t<=stop;t++)
            {
               var cmd=t<=lead+rotating ? turn : drive;
               p=botDrivePose(p,cmd.move,cmd.turn);
               if(p.blocked || !botLaneSafe(p,t)) { break; }
               commands.push(cmd);
               if(t<=lead+rotating || (t-lead-rotating)%4!=0) { continue; }
               var value=t+(m<0 ? 2 : 0)+(commands[0].move==route.move ? 0 : 1);
               if(enemy.alive)
               {
                  var bearing=botBearing(enemy._x-p.x,enemy._y-p.y);
                  value+=Math.min(9,Math.abs(botDifference(bearing,p.angle*180/Math.PI+90))*0.08);
                  if(route.fire && (route.move!=commands[0].move || route.turn!=commands[0].turn)) { value+=6; }
               }
               if(value>=score) { break; }
               // For a shallow alternative to a closing branch use the normal
               // lane validation margin, but require it for another 40 ticks.
               if(botLaneHit(botRays,p,t+1,until+(a>=13 ? 40 : 0),a>=13 ? 1.55 : 1.85)) { continue; }
               if(botGuardCrates(enemy,commands[0],standing,true)!=commands[0]) { break; }
               var trap=botBlindRisk(p.x,p.y);
               if(trap>0 && botLaneHit(botRays,p,until+1,Math.max(until+90,240),1.55)) { trap*=1.5; }
               value+=80*trap+24*botPocketCost(enemy,p.x,p.y);
               value+=90*Math.max(botLaneExposure(here,enemy,commands,0),botClosingRisk(here,enemy,commands,0))+botExitPenalty(p)+(positional ? botExitRisk(here,p,enemy,t) : 0);
               if(value>=score) { break; }
               score=value;
               blind=trap>0;
               best=commands.slice();
               break;
            }
         }
      }
   }
   return best;
}


// Detect a faster projectile overtaking the moving hull, including after a
// bounce. A parallel course by itself is safe if the two paths separate.
function botChaseDeadline(here,route)
{
   if(!route.move) { return 0; }
   var limit=84, pose=here, s=_root.SCALE;
   var speed=route.move>0 ? myTank.forwardSpeed : myTank.backUpSpeed;
   var steps=_root.BULLETHITCHECKINTERVALS;
   var candidates=[];
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      for(var k=1;k<=limit && k+ray.offset<=ray.end;k+=4)
      {
         var point=ray.points[k+ray.offset];
         var reach=s*0.46+speed*k;
         if(Math.abs(point.x-here.x)<=reach && Math.abs(point.y-here.y)<=reach &&
            route.move*(point.vx*here.cos+point.vy*here.sin)*steps>speed*0.65)
         {
            candidates.push(ray);
            break;
         }
      }
   }
   if(!candidates.length) { return 0; }
   for(var t=1;t<=limit;t++)
   {
      var next=botDrivePose(pose,route.move,t<=5 ? route.turn : 0);
      if(!next.blocked) { pose=next; }
      for(var i=0;i<candidates.length;i++)
      {
         var r=candidates[i],at=r.offset+t;
         if(at<r.start || at>r.end) { continue; }
         var q=r.points[at],dx=pose.x-q.x,dy=pose.y-q.y;
         if(Math.abs(dx)>0.42*s || Math.abs(dy)>0.42*s) { continue; }
         var closing=(q.vx*pose.cos+q.vy*pose.sin)*steps*route.move;
         if(closing<=speed || dx*q.vx+dy*q.vy<=0) { continue; }
         if(_root.tacticsClearance(r.points,at,pose.x,pose.y,pose.cos,pose.sin,s)<1.32) { return t; }
      }
   }
   return 0;
}


// After a kill, a close shot can leave no route with the normal lane
// padding. Check arcs against the hull and muzzle at both input boundaries.
// Recompute each frame so wall contact cannot leave a stale turn queued.
function botResidualArc(here)
{
   var best,high=1.0;
   for(var m=-1;m<=1;m++)
   {
      for(var a=0;a<9;a++)
      {
         var d=a==0 ? 0 : (a%2 ? -1 : 1);
         var lead=a==0 ? 0 : Math.floor((a-1)/2);
         if(!m && (a==0 || lead>0)) { continue; }
         var p=here,low=1.6,first;
         for(var t=1;t<=38;t++)
         {
            var move=m,turn=t<=lead ? 0 : d;
            var q=botDrivePose(p,move,turn);
            if(q.blocked && m && turn)
            {
               q=botDrivePose(p,0,d);
               if(!q.blocked) { move=0; }
               else { q=botDrivePose(p,m,0); turn=0; }
            }
            if(q.blocked) { break; }
            if(t==1) { first={move:move,turn:turn,fire:false}; }
            low=Math.min(low,botBendMargin(q,t+1,true),botBendMargin(q,t+2,true));
            if(low<=high) { break; }
            p=q;
            if(botLaneHit(botRays,p,t+2,96,1.45)) { continue; }
            // Prefer turning immediately when extra straight travel buys little.
            var score=low-0.04*lead;
            if(best!=undefined && score<=high) { break; }
            high=Math.max(1,score);
            best=first;
            break;
         }
      }
   }
   return best;
}

// If a shot is already on course and a stationary opponent can finish
// turning before impact, spend the remaining time leaving the return lane.
function botReturnLane(here,enemy,standing)
{
   if(!enemy.alive || !enemy.ready || botStillTicks<4 || !botEnemyYaw ||
      _root.tacticsShieldActive(enemy) || botRays.length!=botWideTracks.length) { return; }
   var s=_root.SCALE,x=here.x-enemy._x,y=here.y-enemy._y;
   var range=Math.sqrt(x*x+y*y)/s;
   if(range>1.28 || range<0.6) { return; }
   var bearing=botBearing(x,y);
   var delta=botDifference(bearing,enemy._rotation);
   if(delta*botEnemyYaw<=0 || Math.abs(delta)>50 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return; }
   var delay=Math.max(1,Math.round(delta/botEnemyYaw));
   var a=(enemy._rotation-90)*Math.PI/180;
   var target={x:enemy._x,y:enemy._y,cos:Math.cos(a),sin:Math.sin(a)};
   var impact=0;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      if(!ray.own) { continue; }
      var time=botLaneHit([ray],target,1,20,0.64);
      if(time && (!impact || time<impact)) { impact=time; }
   }
   if(!impact || delay>impact+2) { return; }
   var ux=x/(s*range),uy=y/(s*range),speed=_root.BULLETSPEED/50;
   var best,high=0.27;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d+=2)
      {
         for(var arc=3;arc<=30;arc++)
         {
            var p=here,path=[],low=1;
            for(var t=1;t<=40;t++)
            {
               var cmd={move:m,turn:t<=arc ? d : 0,fire:false};
               var q=botDrivePose(p,m,cmd.turn);
               if(q.blocked) { cmd={move:0,turn:d,fire:false}; q=botDrivePose(p,0,d); }
               if(q.blocked || botBendMargin(q,t+1,true)<1.10 || botBendMargin(q,t+2,true)<1.10) { break; }
               path.push(cmd);
               p=q;
               var dx=(p.x-enemy._x)/s,dy=(p.y-enemy._y)/s;
               var lateral=Math.abs(dx*uy-dy*ux);
               var along=dx*ux+dy*uy-0.28125-(t+1-delay)*speed;
               var gap=Math.max(0,Math.abs(along)-2*speed);
               low=Math.min(low,Math.sqrt(lateral*lateral+gap*gap));
               if(low<=high) { break; }
               if(t>=16 && lateral>0.34 && !botLaneHit(botRays,p,t+1,64,1.35))
               {
                  if(botGuardCrates(enemy,path[0],standing,true)!=path[0]) { break; }
                  best=path;
                  high=low;
                  break;
               }
            }
         }
      }
   }
   if(!best && botLaneHit(botRays,here,1,24,1.45)==0 && botSafety(botTracks,0,0,0,24)>1.5)
   {
      // Do not close the gap while waiting for a clear lateral route.
      var steer=botDifference(botBearing(-x,-y),myTank._rotation);
      var pivot={move:0,turn:steer>0 ? -1 : 1,fire:false};
      if(Math.abs(steer)<80 && !botDrivePose(here,0,pivot.turn).blocked &&
         botSafety(botTracks,0,pivot.turn,1,12)>1.5) { return [pivot]; }
   }
   return best;
}
// Avoid stepping into a ready barrel before we can line up a reply.
function botExposedApproach(here,enemy,route)
{
   if(!enemy.alive || _root.tacticsShieldActive(myTank)) { return; }
   var s=_root.SCALE,x=here.x-enemy._x,y=here.y-enemy._y;
   // When both slots are full the other player may reload first.
   // A travel order alone is not a reason to enter contact range.
   if(!enemy.ready)
   {
      if(myTank.bulletsFired>=_root.settingsMaxBullets && botDecision=="relocate" &&
         route.move==1 && x*x+y*y<s*s && x*here.cos+y*here.sin<0 &&
         !botLaneHit(botRays,here,1,24,1.5) && botSafety(botTracks,0,0,0,24)>1.5)
      {
         var aim=botDifference(botBearing(-x,-y),myTank._rotation);
         var pivot=Math.abs(aim)>myTank.turnSpeed*0.55 ? (aim<0 ? -1 : 1) : 0;
         if(pivot && !botDrivePose(here,0,pivot).blocked && botSafety(botTracks,0,pivot,3,12)>1.25)
         {
            return {move:0,turn:pivot,fire:false};
         }
         return {move:0,turn:0,fire:false};
      }
      return;
   }
   var gap=Math.sqrt(x*x+y*y)/s;
   if(gap>1.65 || gap<0.65) { return; }
   var turn=botDifference(botBearing(x,y),enemy._rotation);
   var aim=botDifference(botBearing(-x,-y),myTank._rotation);
   var empty=myTank.bulletsFired>=_root.settingsMaxBullets;
   // An old travel order can become exposed before the next cell.
   // If there is no reply left, start crossing the line while there is room.
   // Otherwise brake behind the corner and finish aiming before emerging.
   var corner=gap<1 && route.move==1 && Math.abs(aim)>35 &&
      botDecision=="cover";
   // An opponent already turning into the lane can fire before we
   // finish aligning. Check lateral room before committing the last slot.
   // A stationary pivot can take longer than the opposing turn.
   var exposedPivot=botDecision=="relocate" && !route.move && gap<1.2 &&
      Math.abs(turn)<18 && Math.abs(aim)>Math.abs(turn)+30 && turn*botEnemyYaw>0;
   var outpaced=exposedPivot || myTank.bulletsFired==_root.settingsMaxBullets-1 && gap<1.25 &&
      (botDecision=="align" || botDecision=="cover" || botDecision=="flank") &&
      Math.abs(aim)>Math.abs(turn)+22 && turn*botEnemyYaw>0 && Math.abs(turn)<40;
   if(botDecision=="disengage" || botDecision=="relocate" || corner || outpaced)
   {
      if(Math.abs(turn)>(outpaced ? 40 : (corner ? 24 : 16)) || gap>1.6 || botRays.length!=botWideTracks.length) { return; }
      var reach=here;
      for(var n=0;n<6;n++)
      {
         var step=botDrivePose(reach,route.move,n<3 ? route.turn : 0);
         if(!step.blocked) { reach=step; }
      }
      if(!_root.tacticsLine(here.x,here.y,enemy._x,enemy._y) &&
         !_root.tacticsLine(reach.x,reach.y,enemy._x,enemy._y)) { return; }
      if(empty || outpaced)
      {
         var crossBest,crossHigh=0.20;
         for(var dir=-1;dir<=1;dir+=2)
         {
            for(var side=-1;side<=1;side+=2)
            {
               var arc=here;
               for(var j=1;j<=16;j++)
               {
                  var q=botDrivePose(arc,dir,side);
                  if(q.blocked) { q=botDrivePose(arc,0,side); }
                  if(q.blocked || botFieldRoom(q,j)<1.16) { break; }
                  arc=q;
               }
               if(j<=16) { continue; }
               var lateral=Math.abs((arc.x-here.x)*y-(arc.y-here.y)*x)/(s*s*gap);
               if(lateral>crossHigh)
               {
                  crossBest={move:botDrivePose(here,dir,side).blocked ? 0 : dir,turn:side,fire:false};
                  crossHigh=lateral;
               }
            }
         }
         return crossBest;
      }
      else
      {
         if(route.move!=1 || Math.abs(aim)<35 || Math.abs(aim)>120 ||
            (reach.x-here.x)*x+(reach.y-here.y)*y>=0) { return; }
         var face=aim<0 ? -1 : 1;
         if(!botDrivePose(here,0,face).blocked && botSafety(botTracks,0,face,5,18)>1.35)
         {
            return {move:0,turn:face,fire:false};
         }
         return;
      }
   }
   if(!empty && (route.move!=1 || Math.abs(aim)<50 || botDecision=="evade")) { return; }
   var incoming=empty && turn*botEnemyYaw>0 && Math.abs(turn)<55;
   if(!incoming && Math.abs(turn)>21) { return; }
   if(!incoming && (here.cos*x+here.sin*y>=0 || Math.abs(aim)>110)) { return; }
   if(!_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return; }
   var steer=aim>0 ? 1 : -1;
   if(!empty)
   {
      if(botSafety(botTracks,0,steer,5,22)>1.6) { return {move:0,turn:steer,fire:false}; }
      return;
   }
   var best,high=0.35;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d++)
      {
         var p=here;
         for(var t=1;t<=12;t++)
         {
            p=botDrivePose(p,m,d);
            if(p.blocked || botBendMargin(p,t+1,true)<1.16) { break; }
         }
         if(t<=12) { continue; }
         var score=Math.abs((p.x-here.x)*y-(p.y-here.y)*x)/(s*s*gap)+
            0.4*((p.x-here.x)*x+(p.y-here.y)*y)/(s*s*gap);
         if(score>high && botSafety(botTracks,m,d,5,18)>1.35) { best={move:m,turn:d,fire:false}; high=score; }
      }
   }
   return best;
}


function botLaneOrder(enemy,order,standing)
{
   if(myTank.remoteControlling || myTank.currentWeapon!="bullet")
   {
      botLane=undefined;
      return order;
   }
   var here=botCurrentPose();
   var route=order.action;
   var plan=botLane;
   if(!botRays.length || enemy.alive && enemy.currentWeapon!="bullet") { botLane=undefined; return order; }
   if(plan!=undefined && (botTick!=plan.tick+1 || plan.index>=plan.commands.length ||
      (plan.narrow ? !botBendClear(here,plan.commands,plan.index) :
       !botLaneCheck(here,plan.commands,plan.index,Math.max(45,plan.until-botTick))) ||
      botGuardCrates(enemy,plan.commands[plan.index],standing,true)!=plan.commands[plan.index]))
   {
      plan=botLane=undefined;
   }
   // Reconsider a committed exit if the opponent closes the gap.
   // Only replace it with another route checked against the remaining field.
   var evaluate=plan && plan.chase && !plan.narrow && (plan.review==undefined || botTick>=plan.review);
   var currentRisk=evaluate ? botLaneExposure(here,enemy,plan.commands,plan.index) : 0;
   var pressure=plan && plan.chase ? botClosingRisk(here,enemy,plan.commands,plan.index) : 0;
   if(pressure>0.18 && (!plan.recheck || botTick>=plan.recheck))
   {
      plan.recheck=botTick+3;
      var replacement=botSeparate(here,enemy,standing,Math.max(45,plan.until-botTick));
      if(replacement)
      {
         plan.commands=replacement;plan.index=0;plan.narrow=false;plan.review=botTick+5;
         currentRisk=0;
      }
   }
   if(currentRisk>0.18)
   {
      plan.review=botTick+5;
      var horizon=Math.max(45,plan.until-botTick);
      var safer=botLaneSearch(here,Math.min(84,horizon),horizon,route,enemy,standing);
      if(enemy.bulletsFired>=2 && myTank.ready && Math.hypot(here.x-enemy._x,here.y-enemy._y)<1.55*_root.SCALE &&
         !botSightClear(here.x,here.y,enemy._x,enemy._y) && (!safer || botLaneExposure(here,enemy,safer,0)>=0.10))
      {
         var alt=botFieldSearch(here,route,enemy,standing,true);
         if(alt && botLaneExposure(here,enemy,alt,0)<0.10 && botLaneCheck(here,alt,0,alt.length+8))
         {
            safer=alt;
            plan.until=botTick+alt.length+8;
         }
      }
      var risk=safer ? botLaneExposure(here,enemy,safer,0) : Infinity;
      if(safer && (risk<0.10 || risk+0.16<currentRisk && risk<0.72*currentRisk))
      {
         plan.commands=safer;
         plan.index=0;
      }
      else if((here.x-enemy._x)*botEnemyVX+(here.y-enemy._y)*botEnemyVY>0.012*_root.SCALE*_root.SCALE &&
         myTank.bulletsFired>=_root.settingsMaxBullets && plan.commands[plan.index].move==1 &&
         !botLaneHit(botRays,here,1,32,1.6) && botSafety(botTracks,0,0,0,24)>1.6)
      {
         botLane=undefined;
         botDecision="hold";
         return {action:{move:0,turn:0,fire:false},fire:false};
      }
   }
   if(!plan && !botPocketCommands.length)
   {
      var exit=botReturnLane(here,enemy,standing);
      if(!exit && !order.fire)
      {
         var avoid=botExposedApproach(here,enemy,route);
         if(avoid && botGuardCrates(enemy,avoid,standing,true)==avoid)
         {
            botDecision="avoid-counter";
            return {action:avoid,fire:false};
         }
      }
      if(exit) { plan=botLane={commands:exit,index:0,narrow:true,chase:true,preempt:true,until:botTick+45}; }
   }
   // Check the moving route before the stationary and single-shot filters.
   // A short parallel leg is allowed only as part of a validated exit.
   var chase=!plan ? botChaseDeadline(here,route) : 0;
   if(chase && chase>=6)
   {
      var through=Math.max(90,chase+30);
      var exitPlan=botLaneSearch(here,chase,through,route,enemy,standing);
      // Avoid committing to a bottleneck when the projectile only
      // catches a moving vehicle and braking clears the entire horizon.
      if(exitPlan && chase>24 && enemy.ready && enemy.alive && !botLaneHit(botRays,here,1,18,1.32))
      {
         var stopPose=here;
         for(var e=0;e<exitPlan.length;e++) { stopPose=botDrivePose(stopPose,exitPlan[e].move,exitPlan[e].turn); }
         var pause={move:0,turn:0,fire:false};
         if(botExitRisk(here,stopPose,enemy,exitPlan.length)>12 &&
            botLaneCheck(here,[pause,pause,pause],0,through) && botSafety(botTracks,0,0,0,36)>1.6)
         {
            botDecision="brake";
            return {action:pause,fire:false};
         }
      }
      // A distant return is conditional on continuing the current move.
      // Brake and reassess instead of charging into a ready opponent.
      if(exitPlan && chase>36 && exitPlan[0].move==1 && enemy.alive && enemy.ready &&
         myTank.bulletsFired>=_root.settingsMaxBullets && botLaneExposure(here,enemy,exitPlan,0)>0.12 &&
         !botLaneHit(botRays,here,1,36,1.6) && botSafety(botTracks,0,0,0,24)>1.6)
      {
         botDecision="hold";
         return {action:{move:0,turn:0,fire:false},fire:false};
      }
      if(exitPlan==undefined)
      {
         var brake={move:0,turn:0,fire:false};
         var wait=[brake,brake,brake,brake];
         if(botLaneCheck(here,wait,0,through) && botSafety(botTracks,0,0,0,36)>=1.55) { exitPlan=wait; }
      }
      if(exitPlan && enemy.ready && enemy.bulletsFired>=2 && myTank.ready &&
         Math.hypot(here.x-enemy._x,here.y-enemy._y)<1.55*_root.SCALE &&
         !botSightClear(here.x,here.y,enemy._x,enemy._y) && botLaneExposure(here,enemy,exitPlan,0)>0.16)
      {
         // A nominal lane that fails the alternative bounce check will be
         // replaced by botGuardTip this frame. Skip redundant beam search.
         var bend=botTips.length && botGuardTip(exitPlan[0]) ? undefined :
            botFieldSearch(here,route,enemy,standing,true);
         if(bend && botLaneExposure(here,enemy,bend,0)<0.10 && botLaneCheck(here,bend,0,bend.length+8)) { exitPlan=bend; through=bend.length+8; }
      }
      if(exitPlan!=undefined)
      {
         plan=botLane={commands:exitPlan,index:0,narrow:false,until:botTick+through,chase:true};
      }
   }
   if(!enemy.alive && !plan && botRays.length==botWideTracks.length &&
      botLaneHit(botRays,here,1,36,1.6))
   {
      var residual=botResidualArc(here);
      if(residual!=undefined)
      {
         botManeuver=[];
         botPocketCommands=[];
         botDecision="residual-exit";
         return {action:residual,fire:false};
      }
   }
   // Resume pressure once both stopping and the new attacking move
   // clear the crossing. Never release straight into a wall correction.
   if(plan && !plan.chase && enemy.alive && plan.index>=8 && !botJam && botDecision!="wall-exit" &&
      botDecision!="clear-wall" && (order.fire || botDecision=="attack" || botDecision=="intercept") &&
      !botLaneHit(botRays,here,1,42,1.4) && botSafety(botTracks,route.move,route.turn,5,24)>=1.55)
   {
      botLane=undefined;
      return order;
   }
   if(!plan)
   {
      var moving=route.move!=0 || route.turn!=0 || botDecision=="evade";
      if(enemy.alive && !order.fire && botImminent(here,route))
      {
         var saved=botRescue(here,route,enemy,standing);
         if(saved!=undefined)
         {
            botDecision="escape";
            botManeuver=[];
            botPocketCommands=[];
            return {action:saved,fire:false};
         }
      }
      if(botTick<botLaneRetry) { return order; }
      if(enemy.alive && order.fire && route.impact<=12) { return order; }
      var active=enemy.alive && (moving || order.fire);
      var special=active && botClosingLane(here,route);
      if(active && !special && botRays.length<2) { return order; }
      var time=botLaneHit(botRays,here,1,active ? 48 : Infinity,active && !special ? 1.25 : (enemy.alive ? 0.60 : 1.2));
      if(time<6) { return order; }
      var crossing=false;
      if(enemy.alive)
      {
         if(moving || time<=36 || order.fire)
         {
            if(time>48) { return order; }
            crossing=active ? !special : !botClosingLane(here,route);
            if(crossing && (!botTrapRisk(here,time) || !botConstrained(here,route))) { return order; }
            if(!botPursued(here,route,time)) { return order; }
         }
         else
         {
            var h=botMotionHistory;
            var ref=botDecision=="hold" && myTank.bulletsFired>=_root.settingsMaxBullets ? Math.max(0,h.length-8) : 0;
            for(var i=ref+1;i<h.length;i++)
            {
               if(Math.abs(h[i].x-h[ref].x)+Math.abs(h[i].y-h[ref].y)>0.0001*_root.SCALE ||
                  Math.abs(botDifference(h[i].a,h[ref].a))>0.01) { return order; }
            }
         }
      }
      var until=Math.max(time+30,90);
      var commands;
      if(crossing) { commands=botCrossing(here,enemy,standing,time); }
      else if(enemy.alive && moving && route.move<0 && time<=32)
      {
         commands=botBend(here,enemy,standing);
      }
      var narrow=commands!=undefined;
      if(!narrow && !crossing) { commands=botLaneSearch(here,time,until,route,enemy,standing); }
      if(commands==undefined) { botLaneRetry=botTick+4; return order; }
      plan=botLane={commands:commands,index:0,narrow:narrow,until:botTick+until};
   }
   if(order.fire && !plan.chase && !plan.narrow && !botLaneHit(botRays,here,1,20,1.2))
   {
      var first=plan.commands[plan.index];
      plan.commands[plan.index]=route;
      if(!botLaneCheck(here,plan.commands,plan.index,Math.max(45,plan.until-botTick))) { plan.commands[plan.index]=first; }
   }
   // Steer toward the threat during a retreat only when the full
   // remaining course still clears walls, crates and live projectiles.
   if(plan.chase && !plan.narrow && enemy.alive && enemy.ready && myTank.ready &&
      myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" &&
      Math.hypot(enemy._x-here.x,enemy._y-here.y)<1.7*_root.SCALE &&
      botSightClear(here.x,here.y,enemy._x,enemy._y))
   {
      var yaw=botDifference(botBearing(enemy._x-here.x,enemy._y-here.y),myTank._rotation);
      var old=plan.commands[plan.index];
      var steer=Math.abs(yaw)<myTank.turnSpeed*0.5 ? 0 : yaw>0 ? 1 : -1;
      var approaching=(here.x-enemy._x)*botEnemyVX+(here.y-enemy._y)*botEnemyVY;
      var threat=Math.abs(botDifference(botBearing(here.x-enemy._x,here.y-enemy._y),enemy._rotation));
      var exposed=old.move>0 && threat<15 && old.turn*steer<0 && myTank.bulletsFired>=_root.settingsMaxBullets-1;
      if((old.move<0 && (approaching>0 || threat<20) || exposed) && steer!=old.turn &&
         Math.abs(yaw)<60 && Math.abs(yaw)>myTank.turnSpeed)
      {
         var arc={move:old.move,turn:steer,fire:false};
         plan.commands[plan.index]=arc;
         if(!botLaneCheck(here,plan.commands,plan.index,Math.max(45,plan.until-botTick)) ||
            botGuardCrates(enemy,arc,standing,true)!=arc) { plan.commands[plan.index]=old; }
      }
   }
   var aim=plan.preempt ? undefined : botLaneFire(enemy,order,plan,standing);
   var action=plan.commands[plan.index++];
   plan.tick=botTick;
   botDecision=plan.preempt ? "return-exit" : aim!=undefined ? "lane-fire" : (plan.chase ? "chase-exit" : "lane-escape");
   botManeuver=[];
   botPocketCommands=[];
   botCommit=undefined;
   botShotPlan=undefined;
   return {action:aim==undefined ? action : aim,fire:aim!=undefined};
}

// The steering plan owns the throttle, not the trigger. Try the actual
// post-move heading first. A different turn must preserve the escape.
function botLaneFire(enemy,order,plan,standing)
{
   var index=plan.index,cmd=plan.commands[index],route=order.action;
   if(!enemy.alive || !myTank.triggerReleased || !_root.weaponReady(myTank,"bullet") ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   if(order.fire && route.move==cmd.move && route.turn==cmd.turn) { return route; }
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=enemy._x-here.x,dy=enemy._y-here.y;
   var gap=Math.sqrt(dx*dx+dy*dy)/s;
   if(gap>4.55 || !order.fire && gap>1.45 && botCooldown>0 && (myTank.bulletsFired>=3 || botTick-botLastShot<8) ||
      Math.abs(botDifference(botBearing(dx,dy),myTank._rotation))>48 ||
      !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return undefined; }
   var limit=Math.min(135,Math.ceil(gap*50/_root.BULLETSPEED)+14);
   var track=botEnemyTrack(enemy,limit+2);
   var best,high=-Infinity;
   for(var i=0;i<(plan.narrow ? 1 : 3);i++)
   {
      var turn=i==0 ? cmd.turn : (cmd.turn+i+1)%3-1;
      var next=botDrivePose(here,cmd.move,turn);
      if(next.blocked) { continue; }
      var sample=botMeasureAim(next,track,limit);
      var vx=sample.vx,vy=sample.vy,miss=sample.miss,time=sample.time;
      var radius=botStillTicks>=5 || botTick<=7 && botStillTicks>0 ? Math.max(0.045,gap*0.038) : (time<=12 ? 0.13 : 0.095);
      if(miss>radius*radius*s*s || !order.fire && botLastShot>0 && botTick-botLastShot<(time<=10 ? 3 : 7)) { continue; }
      if(time>12 && myTank.bulletsFired>=3 && botTick-botLastShot<14) { continue; }
      var score=-miss/(s*s)+(i==0 ? 0.001 : 0);
      if(time>12 && myTank.bulletsFired>=2)
      {
         var brake=botMeasureAim(next,botEnemyPaceTrack(enemy,limit+2,0.15),limit);
         score-=0.4*Math.min(0.06,brake.miss/(s*s));
      }
      if(score<=high) { continue; }
      var aim={move:cmd.move,turn:turn,fire:true,direct:true,impact:time};
      if(!botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity}) ||
         gap>1.45 && !botConfirmShot(enemy,aim)) { continue; }
      if(i!=0)
      {
         if(botGuardCrates(enemy,aim,standing,true)!=aim) { continue; }
         plan.commands[index]=aim;
         var safe=botLaneCheck(here,plan.commands,index,Math.max(45,plan.until-botTick));
         plan.commands[index]=cmd;
         if(!safe) { continue; }
      }
      best=aim; high=score;
   }
   return best;
}

// One shot geometry for direct duels and evasive return fire.
function botMeasureAim(pose,track,limit,brake)
{
   var s=_root.SCALE,speed=s*_root.BULLETSPEED/50;
   var x=pose.x+pose.cos*s*4.5/16,y=pose.y+pose.sin*s*4.5/16;
   var vx=pose.cos*speed,vy=pose.sin*speed,miss=Infinity,slow=Infinity,time=0;
   for(var t=1;t<=limit;t++)
   {
      x+=vx; y+=vy;
      var q=track[t+1];
      var d=(x-q.x)*(x-q.x)+(y-q.y)*(y-q.y);
      if(d<miss) { miss=d; time=t; }
      if(brake!=undefined)
      {
         var v=brake[t+1];
         slow=Math.min(slow,(x-v.x)*(x-v.x)+(y-v.y)*(y-v.y));
      }
   }
   return {miss:miss,slow:slow,time:time,vx:vx,vy:vy};
}

// When the planned escape itself intersects a projectile, test legal
// continuations in short segments. Keep a small, diverse frontier.
function botRescue(here,route,enemy,standing)
{
   var nodes=[{pose:here,margin:2.5}];
   var s=_root.SCALE;
   var best;
   for(var base=0;base<20;base+=stride)
   {
      var stride=base<2 ? 1 : (base<4 ? 2 : 4);
      var next=[];
      for(var i=0;i<nodes.length;i++)
      {
         var parent=nodes[i];
         for(var m=-1;m<=1;m++)
         {
            for(var d=-1;d<=1;d++)
            {
               var p=parent.pose,margin=parent.margin;
               for(var t=1;t<=stride;t++)
               {
                  p=botDrivePose(p,m,d);
                  if(p.blocked) { break; }
                  for(var j=0;j<botRays.length;j++)
                  {
                     var r=botRays[j],at=r.offset+base+t+2;
                     if(at<r.start || at>r.end) { continue; }
                     var q=r.points[at],x=(q.x-p.x)/s,y=(q.y-p.y)/s;
                     if(Math.abs(x)>0.5 || Math.abs(y)>0.5) { continue; }
                     var u=x*p.cos+y*p.sin,v=Math.abs(y*p.cos-x*p.sin);
                     var gap=Math.max(Math.abs(u)/0.245,v/0.185);
                     if(u>0) { gap=Math.min(gap,Math.max(u/0.315,v/0.05)); }
                     margin=Math.min(margin,gap);
                  }
                  if(margin<0.98) { break; }
               }
               if(t<=stride) { continue; }
               var first=parent.first;
               if(!base)
               {
                  first={move:m,turn:d,fire:false};
                  if(botGuardCrates(enemy,first,standing,true)!=first) { continue; }
               }
               var score=margin-0.45*botEdgeCost(p)+(first.move==route.move ? 0.06 : 0)+(first.turn==route.turn ? 0.035 : 0);
               var node={pose:p,margin:margin,score:score,first:first};
               var k=next.length;
               while(k>0 && next[k-1].score<score) { k--; }
               if(k<6) { next.splice(k,0,node); if(next.length>6) { next.pop(); } }
            }
         }
      }
      if(!next.length) { break; }
      nodes=next;
      best=nodes[0].first;
   }
   return best;
}


// Check the pending input before branching. The first two world steps
// precede the collision check for a command issued on this observation.
function botImminent(here,route)
{
   var p=botDrivePose(here,route.move,route.turn);
   if(p.blocked) { return false; }
   if(botDirectCollision(p,3)) { return true; }
   var end=route.move<0 ? 11 : 8;
   if(!botLaneHit(botRays,p,4,end,1.9)) { return false; }
   return !botCanSurvive(p,4,{left:96,end:end});
}

function botDirectCollision(p,t)
{
   var s=_root.SCALE;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j],at=ray.offset+t;
      if(at<ray.start || at>ray.end) { continue; }
      var point=ray.points[at];
      var x=(point.x-p.x)/s,y=(point.y-p.y)/s;
      var u=x*p.cos+y*p.sin,v=Math.abs(y*p.cos-x*p.sin);
      if(Math.abs(u)<0.24 && v<0.18 || u>0 && u<0.31 && v<0.045) { return true; }
   }
   return false;
}

// Intervene only when no continuation can rescue the proposed move.
function botCanSurvive(p,t,budget)
{
   // A budget overrun is inconclusive. Preserve the original action.
   if(--budget.left<0) { return true; }
   var safe=true;
   for(var n=t;n<=budget.end;n++)
   {
      if(botDirectCollision(p,n)) { safe=false; break; }
   }
   if(safe) { return true; }
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var q=botDrivePose(p,m,d);
         if(!q.blocked && !botDirectCollision(q,t) && (t==budget.end || botCanSurvive(q,t+1,budget))) { return true; }
      }
   }
   return false;
}

// A reverse command may only delay a collision. Follow the proposed arc,
// then coast to the next wall and check whether the incoming lane catches up.
function botPursued(here,route,time)
{
   var p=here;
   for(var t=1;t<=time+28;t++)
   {
      var q=botDrivePose(p,route.move,t<=5 ? route.turn : 0);
      if(!q.blocked) { p=q; }
      if(botDirectCollision(p,t+2)) { return true; }
   }
   return false;
}

// A narrow corridor can require countersteering before straightening.
// Test the oriented hull, including the nose, against all observed balls.
function botBendMargin(p,t,padded)
{
   var s=_root.SCALE,margin=1.6;
   // Beam nodes query the same projectile frame repeatedly. Index the
   // immutable points once per trajectory set, keeping exact hull tests.
   if(!botMarginFrames || botMarginFrames.rays!=botRays)
   { botMarginFrames={rays:botRays,frames:[]}; }
   var points=botMarginFrames.frames[t];
   if(!points)
   {
      points=[];
      for(var k=0;k<botRays.length;k++)
      {
         var r=botRays[k],at=r.offset+t;
         if(at>=r.start && at<=r.end) { points.push(r.points[at]); }
      }
      botMarginFrames.frames[t]=points;
   }
   for(var j=0;j<points.length;j++)
   {
      var q=points[j],x=(q.x-p.x)/s;
      if(Math.abs(x)>0.55) { continue; }
      var y=(q.y-p.y)/s;
      if(Math.abs(y)>0.55) { continue; }
      var u=x*p.cos+y*p.sin,v=Math.abs(y*p.cos-x*p.sin);
      margin=Math.min(margin,Math.max(Math.abs(u)/(padded ? 0.245 : 0.24),v/(padded ? 0.19 : 0.18)));
      if(u>0) { margin=Math.min(margin,Math.max(u/0.31,v/(padded ? 0.065 : 0.045))); }
   }
   return margin;
}

function botBendClear(p,path,index)
{
   for(var i=index;i<path.length;i++)
   {
      p=botDrivePose(p,path[i].move,path[i].turn);
      if(p.blocked || botBendMargin(p,i-index+2)<1.015) { return false; }
   }
   return true;
}

function botBend(here,enemy,standing)
{
   var best,high=1.05;
   for(var d=-1;d<=1;d+=2)
   {
      var first={move:-1,turn:d},second={move:-1,turn:-d},straight={move:-1,turn:0};
      if(botGuardCrates(enemy,first,standing,true)!=first) { continue; }
      for(var k=6;k<=18;k+=2)
      {
         for(var delta=-3;delta<=3;delta+=3)
         {
            var p=here,margin=1.6,path=[];
            for(var t=1;t<=44;t++)
            {
               var cmd=t<=k ? first : (t<=2*k+delta ? second : straight);
               p=botDrivePose(p,cmd.move,cmd.turn);
               if(p.blocked) { break; }
               margin=Math.min(margin,botBendMargin(p,t+1));
               if(margin<=high) { break; }
               path.push(cmd);
            }
            if(t>44) { high=margin; best=path; }
         }
      }
   }
   return best;
}

// A cluster on the same line leaves no gap for a late turn. Also watch
// a returning shot when backing away along its path.
function botClosingLane(p,route)
{
   var s=_root.SCALE,first;
   var scale=50*_root.BULLETHITCHECKINTERVALS/(s*_root.BULLETSPEED);
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j],q=r.points[r.offset];
      var x=(p.x-q.x)/s,y=(p.y-q.y)/s;
      var vx=q.vx*scale,vy=q.vy*scale;
      var along=x*vx+y*vy;
      if(along<0.30 || along>1.95 || Math.abs(x*vy-y*vx)>0.21) { continue; }
      if(r.own && route.move<0 && along<1.25 && Math.abs(x*vy-y*vx)<0.065 && p.cos*vx+p.sin*vy< -0.965) { return true; }
      if(!r.own && r.end-r.offset>600-48)
      {
         if(first!=undefined && Math.abs(along-first.gap)<0.18 && vx*first.x+vy*first.y>0.999) { return true; }
         first={gap:along,x:vx,y:vy};
      }
   }
   return false;
}


// Score the center of the reachable hull, not the first grazing contact.
// A path already cut by an earlier round has less value for a follow-up.
var botLastOrigin;
var botLastFlip=-100,botDriveSign=0,botFineUntil=-1;
function botWindow(enemy,pose,tracks)
{
   var s=_root.SCALE,step=s*_root.BULLETSPEED/50;
   var ray={checked:0,wall:Infinity},score=0,covered=0,eta=99;
   for(var j=0;j<tracks.length;j++)
   {
      var track=tracks[j][0],best=0,at=0;
      for(var k=1;k<=36;k++)
      {
         var d=s*4.5/16+step*k,target=track[k+2];
         var dx=pose.x+pose.cos*d-target.x,dy=pose.y+pose.sin*d-target.y;
         var r=(dx*dx+dy*dy)/(s*s);
         if(r>=0.045 || !botDirectRayClear(pose,pose.cos*step,pose.sin*step,k,ray)) { continue; }
         var quality=(1-r/0.045)*(1-k*0.008);
         if(quality>best) { best=quality; at=k; }
      }
      if(!at) { continue; }
      var weight=tracks[j][1];
      covered+=weight;
      eta=Math.min(eta,at);
      var target=track[at+2];
      for(var i=0;i<botRays.length;i++)
      {
         var prev=botRays[i];
         if(!prev.own) { continue; }
         var q=prev.points[prev.offset+at];
         if(q && (q.x-target.x)**2+(q.y-target.y)**2<0.045*s*s) { weight*=0.35; break; }
      }
      score+=weight*best;
   }
   return {score:score,covered:covered,eta:eta};
}

function botRefineFire(enemy,cmd,fire,standing)
{
   if(!enemy.alive || (botStillTicks>5 || botRunTicks>6) || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      !myTank.ready || !myTank.triggerReleased || myTank.remoteControlling || cmd.closeShot ||
      botLane || botPocketCommands.length || cmd.pocket || _root.tacticsShieldActive(enemy)) { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=(enemy._x-here.x)/s,dy=(enemy._y-here.y)/s,r=dx*dx+dy*dy;
   if(r<0.46 || r>3.5 || dx*here.cos+dy*here.sin<0 ||
      Math.abs(dx*here.sin-dy*here.cos)>0.56 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return; }
   var pose=botDrivePose(here,cmd.move,cmd.turn);
   if(pose.blocked || !fire && (botTick-botLastShot<10 || standing<1.45 || botDecision=="evade")) { return; }
   var unstable=botTick-botLastFlip<9;
   var tracks=[[botEnemyTrack(enemy,38),0.30],[botEnemyPaceTrack(enemy,38,1),unstable?0.15:0.36],
      [botEnemyPaceTrack(enemy,38,0),0.21],[botEnemyPaceTrack(enemy,38,-0.65),unstable?0.34:0.13]];
   var now=botWindow(enemy,pose,tracks);
   if(!fire)
   {
      if((botStillTicks<4 || now.score>0.81) && now.score>0.64 && now.eta<=21 && myTank.bulletsFired<4 &&
         botSafety(botTracks,cmd.move,cmd.turn,3,10)>1.45)
      {
         cmd.direct=true;cmd.impact=now.eta;
         return true;
      }
      return;
   }
   if(!cmd.direct && now.covered==0 || now.eta<=8 || standing<1.4 || botTick<=botFineUntil || !enemy.ready && r<1.44) { return; }
   var best=now,turn=cmd.turn;
   for(var i=-1;i<=1;i++)
   {
      if(i==cmd.turn) { continue; }
      var alt=botDrivePose(here,cmd.move,i);
      if(alt.blocked || botExtraHazard(alt,1)) { continue; }
      var trial=botWindow(enemy,alt,tracks);
      if(trial.score>best.score+0.12 && trial.covered>=now.covered &&
         botSafety(botTracks,cmd.move,i,3,12)>1.55) { best=trial;turn=i; }
   }
   if(turn!=cmd.turn)
   {
      cmd.turn=turn;cmd.direct=true;cmd.impact=best.eta;
      botDecision="center-shot";
   }
   else if(cmd.turn && now.score<0.38 && r>0.85 && botTick>botFineUntil+1)
   {
      var ahead=botDrivePose(pose,cmd.move,cmd.turn);
      if(!ahead.blocked && botWindow(enemy,ahead,tracks).score>now.score+0.16)
      {
         botFineUntil=botTick+1;
         botDecision="fine-aim";
         return false;
      }
   }
}

// Require sustained evidence before relaxing the long-flight reserve.
// A stationary target can still turn or start moving across the shot.
function botSettledLine(enemy,pose)
{
   if(botStillTicks<36 || Math.abs(botEnemyLastTurn)>0.1 || botTick-botLastShot<30 ||
      _root.tacticsShieldActive(enemy) || !enemy.alive || enemy.currentWeapon!="bullet" ||
      pose.blocked || !myTank.triggerReleased || botPendingShot) { return false; }
   var x=(enemy._x-pose.x)/_root.SCALE,y=(enemy._y-pose.y)/_root.SCALE;
   var forward=x*pose.cos+y*pose.sin;
   if(forward<0.45 || forward>1.52 || Math.abs(x*pose.sin-y*pose.cos)>0.065) { return false; }
   var axis=(enemy._rotation-90)*Math.PI/180;
   if(Math.abs(Math.sin(axis-pose.angle))>0.24) { return false; }
   return botSightClear(pose.x,pose.y,enemy._x,enemy._y);
}

// Simulate a retreat after launch. Only credit cover reached before
// the opponent can turn and deliver a direct reply. Test our own bank too.
function botShotExit(p,enemy,trail,limit)
{
   var s=_root.SCALE;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var q=p,cover=0;
         for(var t=1;t<=limit;t++)
         {
            q=botDrivePose(q,move,t<=8 ? turn : 0);
            if(q.blocked || !botLaneSafe(q,t+1) ||
               _root.tacticsClearance(trail,t,q.x,q.y,q.cos,q.sin,s)<1.15) { break; }
            if(t>=4 && !botSightClear(q.x,q.y,enemy._x,enemy._y))
            {
               if(++cover>=3 && botHasPivot(q)) { return true; }
            }
            else { cover=0; }
         }
      }
   }
   return false;
}

function botReserveShot(enemy,cmd)
{
   if(!enemy.alive || _root.tacticsShieldActive(enemy)) { return false; }
   var next=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   if(next.blocked) { return false; }
   var finish=botFinalSlot(enemy,cmd);
   var duplicate=botLastShot>0 && botTick-botLastShot<=8 && botPreviousHeading!=undefined && cmd.impact>6 &&
      Math.abs(botDifference(myTank._rotation+cmd.turn*myTank.turnSpeed,botPreviousHeading))<9 &&
      botStillTicks<5 && (botTick-botLastShot<=4 || !finish);
   if(finish && !duplicate) { return true; }
   if(_root.sameFrame && !duplicate && cmd.direct && cmd.impact<=32 &&
      Math.hypot(enemy._x-next.x,enemy._y-next.y)<1.35*_root.SCALE &&
      myTank.currentWeapon=="bullet" && botSlotDelay()<=8 && botWindowConfirmed(enemy,next,28)>0)
   { return true; }
   // Both tanks would be empty. Do not concede the next firing
   // window on a speculative last shot with a long recovery.
   if(_root.sameFrame && !duplicate && !enemy.ready && enemy.currentWeapon=="bullet" &&
      myTank.bulletsFired==_root.settingsMaxBullets-1 && botEmptyWindow(enemy)>60 &&
      Math.hypot(enemy._x-next.x,enemy._y-next.y)>_root.SCALE)
   {
      var recover=Infinity;
      for(var i=0;i<botRays.length;i++)
      {
         var r=botRays[i];
         if(r.own) { recover=Math.min(recover,r.end-r.offset); }
      }
      if(recover<Infinity && recover>botEmptyWindow(enemy) && recover>100)
      {
         var eta=Math.min(54,Math.ceil((Math.hypot(enemy._x-next.x,enemy._y-next.y)/_root.SCALE+0.3)*50/_root.BULLETSPEED));
         var options=botOpenExits(enemy,eta);
         if(options && botPair(next,options,eta,1).coverage<0.65) { return false; }
      }
   }
   // Compare time to recover ammunition with the time the other tank
   // needs to face us. Evaluate the actual intercept, including turns.
   if(!duplicate && enemy.ready && enemy.currentWeapon=="bullet" && myTank.bulletsFired==_root.settingsMaxBullets-1)
   {
      var available=Infinity;
      for(var z=0;z<botRays.length;z++)
      {
         var live=botRays[z];
         if(live.own) { available=Math.min(available,live.end-live.offset); }
      }
      var spread=Math.hypot(enemy._x-next.x,enemy._y-next.y)/_root.SCALE;
      var threat=Math.abs(botDifference(botBearing(next.x-enemy._x,next.y-enemy._y),enemy._rotation));
      var window=Math.max(0,threat-12)/enemy.turnSpeed+Math.max(0,spread-0.42)*50/_root.BULLETSPEED;
      if(available<Infinity && available>window+25 && spread<2.4 && (threat>30 || threat>12 && spread>1.05))
      {
         var span=Math.min(54,Math.ceil((spread+0.3)*50/_root.BULLETSPEED));
         var outs=botOpenExits(enemy,span);
         if(outs && botPair(next,outs,span,1).coverage<(threat>90 && available>window+90 ? 0.8 : 0.64)) { return false; }
      }
   }
   // A loaded opponent about to fire warrants a last-slot reply if both
   // braking and continuing are covered and the line is unobstructed.
   if(!duplicate && cmd.direct && enemy.ready && enemy.currentWeapon=="bullet" &&
      cmd.impact<=24 && myTank.bulletsFired==_root.settingsMaxBullets-1 &&
      botLastShot>0 && botTick-botLastShot>10 && botStillTicks<5)
   {
      var dx=enemy._x-next.x,dy=enemy._y-next.y;
      if(Math.hypot(dx,dy)<1.5*_root.SCALE && dx*next.cos+dy*next.sin>0 &&
         Math.abs(dx*next.sin-dy*next.cos)<0.105*_root.SCALE &&
         Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation))<20 &&
         botSightClear(next.x,next.y,enemy._x,enemy._y))
      {
         var track=botEnemyPaceTrack(enemy,30,1);
         var test=botMeasureAim(next,track,27,botEnemyPaceTrack(enemy,30,0.25));
         if(Math.max(test.miss,test.slow)<0.015*_root.SCALE*_root.SCALE &&
            botDirectRayClear(next,test.vx,test.vy,test.time,{checked:0,wall:Infinity})) { return true; }
      }
   }
   var s=_root.SCALE,x=enemy._x-next.x,y=enemy._y-next.y;
   var gap=Math.hypot(x,y)/s,along=(x*next.cos+y*next.sin)/s;
   var flight=Math.max(1,(along-4.5/16)*50/_root.BULLETSPEED);
   var direct=cmd.direct && cmd.impact>0 && along>0 && _root.tacticsLine(next.x,next.y,enemy._x,enemy._y);
   var reload=Infinity,rivalReload=Infinity;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      if(ray.own) { reload=Math.min(reload,ray.end-ray.offset); }
      else { rivalReload=Math.min(rivalReload,ray.end-ray.offset); }
   }
   // Time to a free slot, including trigger release. Never assume a hit.
   reload=Math.max(2,reload);
   var remainingYaw=botDifference(botBearing(-x,-y),enemy._rotation);
   var yaw=Math.abs(remainingYaw);
   var reply=Math.max(enemy.ready ? 0 : rivalReload,Math.max(0,yaw-12)/Math.max(0.01,enemy.turnSpeed))+Math.max(0,gap-0.42)*50/(_root.BULLETSPEED+50*enemy.forwardSpeed/s);
   var horizon=Math.min(48,Math.max(12,Math.ceil(flight)+6));
   // Credit a pinch only when both salvos contribute. Seven sampled
   // controls are evidence of pressure, not a proof of a forced kill.
   if(reload<Infinity && gap<2.1)
   {
      var exits=botOpenExits(enemy,horizon);
      if(!exits) { return false; }
      if(exits.length<7 && botPair(next,exits,horizon,1).now==exits.length) { return true; }
   }
   if(!duplicate && cmd.direct && gap<1.68 && (!enemy.ready || yaw>60) &&
      botArrivalShot(next,enemy,gap,1,true)) { return true; }
   if(duplicate || !direct) { return false; }
   var cross=(y*next.cos-x*next.sin)/s;
   var speed=(botEnemyVY*next.cos-botEnemyVX*next.sin)/s;
   var miss=Math.max(Math.abs(cross+speed*flight),Math.abs(cross+speed*flight*0.25));
   var lateral=Math.abs(Math.sin((enemy._rotation-90)*Math.PI/180-next.angle))*enemy.forwardSpeed/s;
   var unstable=botTick-botLastFlip<10 || botStillTicks<6 && botRunTicks<4;
   miss+=flight*lateral*(unstable ? 0.65 : botStillTicks>=24 ? 0.08 : 0.20);
   // A braking rival rotating onto us will finish facing along the bore.
   // Require the present heading, coast and brake to agree before racing.
   if(enemy.ready && enemy.currentWeapon=="bullet" && remainingYaw*botEnemyYaw>0 &&
      yaw<30 && Math.abs(botEnemyYaw)>0.7*enemy.turnSpeed && gap<1.55 &&
      Math.hypot(botEnemyVX,botEnemyVY)<0.004*s && Math.abs(cross)<0.055 &&
      botArrivalShot(next,enemy,gap,1,true,true)) { return true; }
   if(miss>=0.18) { return false; }
   var exposed=reply==Infinity ? 0 : Math.min(1,Math.max(0,reload-reply)/36);
   if(exposed>0 && miss>0.075)
   {
      var limit=Math.min(24,Math.floor(reply));
      if(limit>=6 && botShotExit(next,enemy,botProjectedTrail(next,limit),limit)) { exposed*=0.25; }
   }
   return miss<0.18-0.105*exposed;
}

// Evaluate straight travel, both steering directions and countersteering
// after clearing the nearest corner. Validate the whole path in time.
function botCrossing(here,enemy,standing,time)
{
   // A reverse crossing can still be inside the incoming lane when
   // the stationary impact time has elapsed. Cover the catch-up interval.
   var limit,best,high=1.04;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d++)
      {
         limit=Math.min(48,Math.max(time+10,m<0 ? 30 : 0));
         var first={move:m,turn:d,fire:false};
         if(botDrivePose(here,m,d).blocked || botGuardCrates(enemy,first,standing,true)!=first) { continue; }
         for(var k=4;k<=20;k+=2)
         {
            for(var mode=0;mode<2;mode++)
            {
               if(!d && mode==1) { continue; }
               var second={move:m,turn:mode==1 ? -d : 0,fire:false};
               var p=here,margin=1.6;
               for(var t=1;t<=limit;t++)
               {
                  var cmd=t<=k ? first : second;
                  p=botDrivePose(p,cmd.move,cmd.turn);
                  if(p.blocked) { break; }
                  margin=Math.min(margin,botBendMargin(p,t+1));
                  if(margin<=high) { break; }
               }
               if(t<=limit) { continue; }
               high=margin;
               best=[];
               for(var i=1;i<=limit;i++) { best.push(i<=k ? first : second); }
               if(high>=1.59) { return best; }
            }
         }
      }
   }
   return best;
}

// An old ricochet can approach from any direction, including behind
// the planned turn. Check its swept path, not the current tank heading.
function botTrapRisk(here,time)
{
   for(var i=0;i<botRays.length;i++)
   {
      var ray=botRays[i],at=ray.offset+time;
      if(at<ray.start || at>ray.end || time>38) { continue; }
      if(_root.tacticsClearance(ray.points,at,here.x,here.y,here.cos,here.sin,_root.SCALE)>=1.25) { continue; }
      // Plan ahead when a ricochet will cross a constrained turn.
      var cell=_root.tacticsCell(myMaze,here.x,here.y);
      var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
      var approaches=ray.points[ray.offset],arrival=ray.points[at];
      if(exits.length<=2 && (approaches.vx*arrival.vx<0 || approaches.vy*arrival.vy<0))
      {
         for(var j=0;j<botRays.length;j++)
         {
            var other=botRays[j];
            if(other!=ray && other.own!=ray.own && botLaneHit([other],here,time,time+16,1.45)) { return true; }
         }
      }
      var speed=_root.SCALE*_root.BULLETSPEED/(50*_root.BULLETHITCHECKINTERVALS);
      var headOn=approaches.vx*here.cos+approaches.vy*here.sin < -0.84*speed;
      if(time<=22 && headOn && botReverseRun>0 &&
         botSafety(botTracks,-1,0,0,24)<1.12 && botSafety(botTracks,1,0,0,24)<1.12) { return true; }
   }
   return false;
}

// Use the full crossing search at confined turns and blocked retreats.
// In open space the routine movement solver already has lateral exits.
function botConstrained(p,route)
{
   if(botRays.length<2 || botDecision!="evade" && botDecision!="clear-wall" &&
      botDecision!="wall-exit" && botDecision!="no-exit" && botDecision!="align") { return false; }
   if(route.move<0 && botReverseRun>0)
   {
      var end=p;
      for(var i=0;i<19;i++)
      {
         end=botDrivePose(end,-1,0);
         if(end.blocked) { return true; }
      }
   }
   return botEdgeCost(p)>0 && botRays.length>=3;
}

// Check both sides of the input delay. Commands are consumed only while
// the measured hull and the updated projectile field still agree.
function botFieldRoom(p,t)
{
   return Math.min(botBendMargin(p,t+1,true),botBendMargin(p,t+2,true));
}

// A beam can prune turns which give up margin now to cross a line later.
// If it ran out of continuations, also check sustained arcs and the coast
// after braking. Keep the entire horizon, not just the last safe prefix.
function botBrakeArc(here,enemy,standing)
{
   var best,high=1.025;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d++)
      {
         var cmd={move:m,turn:d,fire:false};
         if(botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
         var p=here,low=1.6;
         for(var k=1;k<=40;k++)
         {
            p=botDrivePose(p,m,d);
            if(p.blocked) { break; }
            low=Math.min(low,botFieldRoom(p,k));
            if(low<=high) { break; }
            var margin=low;
            for(var t=k+2;t<=50 && margin>high;t++)
            {
               margin=Math.min(margin,botBendMargin(p,t,true));
            }
            if(margin>high)
            {
               high=margin;
               best={count:k,cmd:cmd};
            }
         }
      }
   }
   if(!best) { return; }
   var path=[];
   var stop={move:0,turn:0,fire:false};
   for(var i=0;i<48;i++) { path.push(i<best.count ? best.cmd : stop); }
   return path;
}

function botFieldSearch(here,route,enemy,standing,spacing,rescue)
{
   var s=_root.SCALE;
   // Convert the two bank shots into room to leave. Re-evaluate the
   // opponent's retreat every search and stop rewarding progress at the bend.
   var leg=botCornerStart;
   var breakout=leg && leg.first!=undefined && myTank.bulletsFired>=2 && !rescue &&
      enemy.alive && botTick<100 && ((here.x-leg.x)*leg.fx+(here.y-leg.y)*leg.fy)<0.84*_root.SCALE &&
      ((enemy._x-leg.x)*leg.ux+(enemy._y-leg.y)*leg.uy)>1.12*_root.SCALE;
   var crowded=botRays.length>=7 || rescue || !enemy.alive || botCornerStart && botTick<110 && botRays.length>=3;
   var guardFlank=enemy.ready && enemy.bulletsFired>=2 && myTank.ready && myTank.currentWeapon=="bullet" &&
      Math.hypot(enemy._x-here.x,enemy._y-here.y)<1.65*s && enemy.currentWeapon=="bullet" && (botRays.length<=5 || !botSightClear(here.x,here.y,enemy._x,enemy._y));
   // Reserve a lateral escape before an aimed enemy shot cuts the lane.
   var pinned=enemy.ready && enemy.currentWeapon=="bullet" && myTank.currentWeapon=="bullet" &&
      !myTank.ready &&
      Math.hypot(here.x-enemy._x,here.y-enemy._y)<1.8*s &&
      Math.abs(botDifference(botBearing(here.x-enemy._x,here.y-enemy._y),enemy._rotation))<32;
   var muzzle=(enemy._rotation-90)*Math.PI/180;
   var ux=Math.cos(muzzle),uy=Math.sin(muzzle);
   var defend=enemy.ready && myTank.currentWeapon=="bullet" &&
      !myTank.ready && Math.hypot(enemy._x-here.x,enemy._y-here.y)<2.2*s &&
      botSightClear(here.x,here.y,enemy._x,enemy._y);
   // Keep beam width independent of the duel cost in a dense volley.
   var closingDuel=(here.x-enemy._x)*botEnemyVX+(here.y-enemy._y)*botEnemyVY>0.008*s*s;
   var denseDuel=closingDuel && Math.abs(botDifference(botBearing(here.x-enemy._x,here.y-enemy._y),enemy._rotation))<30 && !guardFlank && !rescue && botRays.length>5 && myTank.ready && enemy.ready &&
      myTank.currentWeapon=="bullet" && enemy.currentWeapon=="bullet" &&
      Math.hypot(enemy._x-here.x,enemy._y-here.y)<1.85*s &&
      botSightClear(here.x,here.y,enemy._x,enemy._y);
   var chaseTrack=spacing && !myTank.ready && enemy.ready ? botEnemyPaceTrack(enemy,crowded ? 68 : 40,1) : undefined;
   // With a full magazine in flight, a wall-hugging route can clear the
   // first pass but leave no turning room on the return. Prefer space
   // while comparing viable paths, never relax the collision checks.
   var edgeWeight=crowded && !myTank.ready && myTank.currentWeapon=="bullet" &&
      botEdgeCost(here)>0 ? 4 : 0.08;
   // Bound expansions, not the collision horizon. Close tip encounters already
   // test more projectiles per pose and should not also widen the beam.
   var width=rescue ? 14 : (crowded ? 32 : 20);
   if(!rescue && guardFlank && botTips.length) { width=10; }
   var replyAim=_root.sameFrame && enemy.alive && myTank.ready && myTank.currentWeapon=="bullet" &&
      enemy.currentWeapon=="bullet" && Math.hypot(here.x-enemy._x,here.y-enemy._y)<2.7*s;
   var replyTrack=replyAim ? botEnemyTrack(enemy,70) : undefined;
   if(_root.sameFrame && crowded && botTips.length) { width=Math.min(width,16); }
   // Short-range replies cannot afford a late steering tick. Keep the
   // whole clearance horizon, but limit the number of parallel turns.
   var contactRace=_root.sameFrame && replyAim && enemy.ready && !rescue &&
      botTick-botLastShot<=8 && botSightClear(here.x,here.y,enemy._x,enemy._y) && Math.hypot(enemy._x-here.x,enemy._y-here.y)<1.48*s;
   if(contactRace) { width=Math.min(width,8); }
   var nodes=[{p:here,low:1.6,total:0}],best;
   for(var base=0;base<(crowded ? 68 : 40);base+=stride)
   {
      var stride=base<4 ? 2 : 4;
      var pool=[];
      for(var i=0;i<nodes.length;i++)
      {
         var prev=nodes[i];
         for(var m=-1;m<=1;m++)
         {
            for(var d=-1;d<=1;d++)
            {
               var p=prev.p,low=prev.low,total=prev.total;
               for(var k=1;k<=stride;k++)
               {
                  p=botDrivePose(p,m,d);
                  if(p.blocked) { break; }
                  var room=botFieldRoom(p,base+k);
                  if(rescue && (botMineCost(p.x,p.y)>0 || botExtraHazard(p,base+k))) { break; }
                  if(room<1.01) { break; }
                  low=Math.min(low,room);
                  total+=room;
               }
               if(k<=stride) { continue; }
               var cmd={move:m,turn:d,fire:false};
               if(!base && botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
               var end=base+stride;
               var future=Math.min(botBendMargin(p,end+5,true),botBendMargin(p,end+10,true));
               // A delayed first input shifts the whole crossing. Compare
               // clearance for both arrival times while recovering.
               if(botMissedDrive && end<=12 && _root.sameFrame)
               { future=Math.min(future,botFieldRoom(p,end+2)); }
               var score=low+0.18*future+0.12*total/end-edgeWeight*botEdgeCost(p);
               // Reward turning toward a viable counter while the path
               // still clears every observed round. Keep room to leave.
               if(breakout && low>1.08 && future>1.1)
               {
                  var advance=((p.x-here.x)*leg.fx+(p.y-here.y)*leg.fy)/s;
                  var remaining=0.95-((here.x-leg.x)*leg.fx+(here.y-leg.y)*leg.fy)/s;
                  score+=0.62*Math.min(remaining,advance);
               }
               if(replyAim && end%4==0 && low>1.08)
               {
                  var aim=replyTrack[end],rx=aim.x-p.x,ry=aim.y-p.y;
                  var range=Math.max(0.01,Math.sqrt(rx*rx+ry*ry));
                  var facing=(rx*p.cos+ry*p.sin)/range;
                  var gain=0.16*facing+0.15*Math.max(0,(facing-0.92)/0.08);
                  if(end%12==0 && facing>0.9 && botSightClear(p.x,p.y,aim.x,aim.y)) { gain+=0.12; }
                  score+=gain;
               }
               if(rescue && end%8==0)
               {
                  var risk=botLaneHit(botRays,p,end+2,end+22,1.25);
                  if(risk) { score-=0.42*(end+23-risk)/21; }
                  score-=0.22*botEdgeCost(p);
               }
               if(spacing)
               {
                  var ex=(here.x-enemy._x)/s,ey=(here.y-enemy._y)/s;
                  var across=Math.abs((p.x-here.x)*ey-(p.y-here.y)*ex)/s;
                  var retreat=((p.x-here.x)*ex+(p.y-here.y)*ey)/s;
                  score+=Math.min(0.5,across)+0.8*Math.min(0.6,retreat);
                  // A chaser can advance during the whole escape, not just the first frame.
                  if(!myTank.ready && enemy.ready)
                  {
                     var target=chaseTrack[end];
                     var gap=Math.hypot(p.x-target.x,p.y-target.y)/s;
                     score+=0.85*Math.min(1.65,gap)-1.35*Math.max(0,0.85-gap);
                     // Reversing is slower than a pursuit. With no reply,
                     // avoid a route that loses range with the gun still on us.
                     if(enemy.bulletsFired==0 && end<=32 && gap<1.45)
                     {
                        var lead=botBearing(p.x-target.x,p.y-target.y);
                        var aimTime=Math.abs(botDifference(lead,enemy._rotation))/enemy.turnSpeed;
                        var exposed=botSightClear(p.x,p.y,target.x,target.y);
                        if(!exposed) { score+=0.85; }
                        else if(aimTime<end+4)
                        {
                           score-=Math.max(0,1.45-gap)*1.6+0.55*Math.max(0,1-aimTime/(end+4));
                           if(m<0 && gap<1.1) { score-=0.24; }
                        }
                     }
                     if(m==1) { score+=0.04; }
                     if(base && prev.cmd.turn*d<0) { score-=0.045; }
                  }
                  var gx=(p.x-enemy._x)/s,gy=(p.y-enemy._y)/s;
                  score-=1.8*Math.max(0,Math.min(1.15,Math.sqrt(ex*ex+ey*ey))-Math.sqrt(gx*gx+gy*gy));
               }
               // Price the next shot as well as the bullets already on the map.
               if((guardFlank || denseDuel) && end<=32 && !rescue)
               {
                  var dir=botBearing(enemy._x-p.x,enemy._y-p.y);
                  var error=Math.abs(botDifference(dir,p.angle*180/Math.PI+90));
                  if(error>22)
                  {
                     var exposed=botSightClear(p.x,p.y,enemy._x,enemy._y);
                     var risk=Math.max(0,1.35-Math.hypot(enemy._x-p.x,enemy._y-p.y)/s);
                     score-=Math.min(1,(error-22)/85)*(exposed ? 1.35+1.8*risk : 0.32);
                  }
               }
               if(contactRace && end<=32)
               {
                  var rangeNow=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
                  var loss=(Math.hypot(enemy._x-here.x,enemy._y-here.y)/s-rangeNow);
                  if(loss>0 && rangeNow<1.1 && botSightClear(p.x,p.y,enemy._x,enemy._y))
                  {
                     var turnCost=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
                     score-=Math.min(1.3,loss*3)*Math.min(1,turnCost/40);
                  }
               }
               if(pinned && end<=32)
               {
                  var px=(p.x-enemy._x)/s,py=(p.y-enemy._y)/s;
                  var lateral=Math.abs(px*uy-py*ux),ahead=px*ux+py*uy;
                  if(ahead>0 && ahead<1.75 && lateral<0.42 && botSightClear(p.x,p.y,enemy._x,enemy._y))
                  {
                     var risk=(0.42-lateral)*(1.9-ahead);
                     score-=risk*4.2;
                  }
               }
               if(defend && end<=32)
               {
                  var ax=(p.x-enemy._x)/s,ay=(p.y-enemy._y)/s;
                  var reach=Math.hypot(ax,ay);
                  var gun=Math.abs(botDifference(botBearing(ax,ay),enemy._rotation));
                  if(gun<45 && reach<1.65 && _root.tacticsLine(p.x,p.y,enemy._x,enemy._y))
                  {
                     score-=(1.65-reach)*(1-gun/45)*1.7;
                  }
               }
               if(!base && m==route.move && d==route.turn) { score+=0.03; }
               if(base && prev.cmd.move*m<0) { score-=0.04; }
               if(end>=32 && (crowded || myTank.bulletsFired>=3) && end%16==0)
               {
                  var cell=_root.tacticsCell(myMaze,p.x,p.y);
                  var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
                  if(exits.length<2 && botLaneHit(botRays,p,end+1,end+36,1.5)) { score-=0.28; }
                  if(enemy.alive && myTank.bulletsFired>=3 && exits.length<=2 && enemy.ready)
                  {
                     if(exits.length<2) { score-=0.42; }
                     else if(botBranchDepth(cell,exits[0]) || botBranchDepth(cell,exits[1])) { score-=0.17; }
                  }
               }
               if(end>=16 && end%8==0)
               {
                  score-=0.85*botBlindRisk(p.x,p.y);
                  // At contact distance, clearance and gun bearing dominate.
                  if(!guardFlank && !denseDuel && Math.hypot(enemy._x-here.x,enemy._y-here.y)>1.1*s)
                  { score-=0.42*botPocketCost(enemy,p.x,p.y); }
               }
               if(end>=40 && !botLaneHit(botRays,p,end+1,85,1.35)) { score+=0.18; }
               pool.push({p:p,low:low,total:total,score:score,cmd:cmd,prev:prev,count:stride});
            }
         }
      }
      if(!pool.length) { break; }
      pool.sort(function(a,b){return b.score-a.score;});
      nodes=[];
      var seen={},places={};
      for(var j=0;j<pool.length && nodes.length<width;j++)
      {
         var q=pool[j],pose=q.p;
         var key=Math.round(pose.x*10/s)+","+Math.round(pose.y*10/s)+","+Math.round(pose.angle*5);
         var place=Math.round(pose.x*8/s)+","+Math.round(pose.y*8/s);
         if(seen[key] || places[place]>=4) { continue; }
         places[place]=(places[place]||0)+1;
         seen[key]=true;
         nodes.push(q);
      }
      best=nodes[0];
   }
   if(base<(crowded ? 68 : 40))
   {
      var arc=botBrakeArc(here,enemy,standing);
      if(arc) { return arc; }
      if(!best || crowded || base<20 || botLaneHit(botRays,best.p,base+1,base+14,1.15)) { return; }
   }
   var path=[];
   while(best.prev)
   {
      for(var r=0;r<best.count;r++) { path.unshift(best.cmd); }
      best=best.prev;
   }
   return path;
}

// If the threat is overtaking a reversing tank, compare complete arcs.
// A steering input that alternates each frame may never leave the lane.
function botPeel(here,enemy,route,standing)
{
   if(route.move!=-1 || !enemy.alive || !botRays.length || myTank.currentWeapon!="bullet" ||
      enemy.currentWeapon!="bullet" || botPocketCommands.length || route.pocket!=undefined ||
      myTank.ready) { return; }
   var danger=botLaneHit(botRays,here,1,24,1.4);
   if(!danger) { return; }
   var closing=false;
   for(var i=0;i<botRays.length;i++)
   {
      var ray=botRays[i],at=ray.points[ray.offset];
      if((at.vx*here.cos+at.vy*here.sin)<-0.009*_root.SCALE &&
         botLaneHit([ray],here,1,24,1.4)) { closing=true; break; }
   }
   if(!closing) { return; }
   var p=here;
   for(var t=1;t<=32;t++)
   {
      var next=botDrivePose(p,-1,t<=4 ? route.turn : 0);
      if(!next.blocked) { p=next; }
      if(botBendMargin(p,t+2,true)<1.15) { break; }
   }
   if(t>32) { return; }
   var high=1.02,best;
   for(var turn=-1;turn<=1;turn+=2)
   {
      var arc={move:-1,turn:turn,fire:false},coast={move:-1,turn:0,fire:false},stop={move:0,turn:0,fire:false};
      if(botGuardCrates(enemy,arc,standing,true)!=arc) { continue; }
      for(var k=6;k<=22;k+=4)
      {
         for(var brake=k;brake<=34;brake+=6)
         {
            var path=[],low=1.6;
            p=here;
            for(t=1;t<=40;t++)
            {
               var cmd=t<=k ? arc : (t<=brake ? coast : stop);
               p=botDrivePose(p,cmd.move,cmd.turn);
               if(p.blocked) { break; }
               low=Math.min(low,botFieldRoom(p,t));
               if(low<=high) { break; }
               path.push(cmd);
            }
            if(t>40) { high=low; best=path; }
         }
      }
   }
   return best;
}

function botFieldGuard(enemy,route,standing)
{
   // The destruction of the other tank removes its future shots, not
   // the projectiles already travelling. Keep a safe evasion through the
   // transition, dropping any old trigger and rechecking each step.
   if(!enemy.alive && _root.sameFrame && botFieldPlan && !myTank.remoteControlling &&
      botRays.length && botRays.length==botWideTracks.length && !botTips.length)
   {
      var tail=botFieldPlan,pose=botCurrentPose();
      botReconnectPath(pose,tail,enemy,standing);
      if(tail.tick==botTick-1 && tail.path.length && botBreakClear(pose,tail.path) &&
         botGuardCrates(enemy,tail.path[0],standing,true)==tail.path[0])
      {
         tail.tick=botTick;
         var step=tail.path.shift();
         return {move:step.move,turn:step.turn,fire:false};
      }
   }
   if((!enemy.alive && (!_root.sameFrame || botZones.length)) || myTank.remoteControlling ||
      enemy.currentWeapon!="bullet" || botRays.length<3 || botRays.length!=botWideTracks.length ||
      botLane && botLane.preempt)
   {
      botFieldPlan=undefined;
      return;
   }
   var here=botCurrentPose();
   if(myTank.currentWeapon!="bullet" && _root.pendingInput)
   {
      var mask=_root.pendingInput;
      var scheduled=botDrivePose(here,(mask&1 ? 1 : 0)-(mask&2 ? 1 : 0),(mask&8 ? 1 : 0)-(mask&4 ? 1 : 0));
      if(!scheduled.blocked) { here=scheduled; }
   }
   if(!botFieldPlan && botTick>=botFieldRetry && !route.fire && !botLane && !myTank.remoteControlling)
   {
      var side=botPeel(botCurrentPose(),enemy,route,standing);
      if(side)
      {
         botFieldPlan={tick:botTick,path:side,life:10,spacing:false};
         return side.shift();
      }
   }
   var plan=botFieldPlan,p=here;
   botReconnectPath(here,plan,enemy,standing);
   // Estimate when each player next has a free slot. The two counts
   // can be equal even when one tank can fire much earlier. Recompute
   // on each observation because a hit can remove a projectile early.
   var reloadRisk=false;
   if(!enemy.ready && !myTank.ready && myTank.currentWeapon=="bullet")
   {
      var ours=Infinity,theirs=Infinity;
      for(var n=0;n<botRays.length;n++)
      {
         var shot=botRays[n],remaining=shot.end-shot.offset;
         if(shot.own) { ours=Math.min(ours,remaining); }
         else { theirs=Math.min(theirs,remaining); }
      }
      var gx=here.x-enemy._x,gy=here.y-enemy._y;
      reloadRisk=theirs<=60 && theirs+12<ours && gx*gx+gy*gy<2.25*_root.SCALE*_root.SCALE &&
         _root.tacticsLine(here.x,here.y,enemy._x,enemy._y);
   }
   var spacing=reloadRisk;
   if(reloadRisk && plan && !plan.spacing) { plan=botFieldPlan=undefined; botFieldRetry=0; }
   // Reassess the firing line while following or renewing an escape path.
   // A full magazine in flight leaves no reply. More than one player's
   // shot limit in flight means both sides already contribute to the field.
   var pressured=plan && plan.tick==botTick-1 &&
      (!myTank.ready || botRays.length>_root.settingsMaxBullets);
   // Waiting for a slot is only safe while the opponent cannot
   // close into our current lane. Start the search before a live
   // projectile forces the first escape plan.
   var exposed=!myTank.ready && route.move==0 && !route.fire &&
      myTank.currentWeapon=="bullet" && !botLane && !botPocketCommands.length;
   // Do not wait for an empty magazine when the opposing gun is already
   // closing on a straight line and we have no immediate shot.
   var pin=false;
   if(enemy.ready && enemy.bulletsFired==0 && myTank.currentWeapon=="bullet" && !route.fire && !botLane && !botPocketCommands.length &&
      myTank.bulletsFired>=2 && !botPickupCrate)
   {
      var ux=here.x-enemy._x,uy=here.y-enemy._y;
      var facing=Math.abs(botDifference(botBearing(ux,uy),enemy._rotation));
      pin=facing<16 && ux*botEnemyVX+uy*botEnemyVY>0.008*_root.SCALE*_root.SCALE;
   }
   if(enemy.ready && (pin || myTank.currentWeapon!="bullet" || pressured || exposed || !myTank.ready))
   {
      var dx=here.x-enemy._x,dy=here.y-enemy._y;
      var delta=botDifference(botBearing(dx,dy),enemy._rotation);
      spacing=dx*dx+dy*dy<2.56*_root.SCALE*_root.SCALE &&
         (Math.abs(delta)<24 || Math.abs(delta)<100 && delta*botEnemyYaw>0) &&
         _root.tacticsLine(here.x,here.y,enemy._x,enemy._y);
      if(spacing && plan && !plan.spacing) { plan=undefined; botFieldRetry=0; }
   }
   // Refresh on a new enemy launch or a change of control at the lip.
   // Keep a valid tail as fallback if the fresh search fails.
   var leg=botCornerStart,review=false;
   if(leg && leg.first!=undefined && botTick<100 && enemy.alive && myTank.bulletsFired>=2 &&
      ((here.x-leg.x)*leg.fx+(here.y-leg.y)*leg.fy)<0.84*_root.SCALE)
   {
      var open=((enemy._x-leg.x)*leg.ux+(enemy._y-leg.y)*leg.uy)>1.12*_root.SCALE;
      review=leg.open!=open || leg.rounds!=enemy.bulletsFired;
      leg.open=open;leg.rounds=enemy.bulletsFired;
      if(review) { botFieldRetry=0; if(plan) { plan.life=0; } }
   }
   // Life is a review interval. A still-valid tail can bridge a failed
   // search. Recheck it again on the next observation, including new shots.
   var fallback;
   if(plan && plan.tick==botTick-1 && plan.path.length)
   {
      for(var i=0;i<plan.path.length;i++)
      {
         var cmd=plan.path[i];
         p=botDrivePose(p,cmd.move,cmd.turn);
         if(p.blocked || botFieldRoom(p,i+1)<1.0) { break; }
      }
      if(i==plan.path.length && botGuardCrates(enemy,plan.path[0],standing,true)==plan.path[0])
      {
         if(plan.life>0)
         {
            plan.tick=botTick;
            plan.life--;
            return plan.path.shift();
         }
         // An expired plan must not displace a fresh lane or trade away
         // the final steering room beside a loaded, visible opponent.
         if(plan.path.length>=6 && !spacing && !route.fire && !botLane &&
            (!enemy.ready || Math.hypot(here.x-enemy._x,here.y-enemy._y)>1.2*_root.SCALE ||
               !botSightClear(here.x,here.y,enemy._x,enemy._y)) &&
            !botLaneHit(botRays,p,plan.path.length+1,plan.path.length+10,1.15) &&
            botLaneHit(botRays,here,1,plan.path.length+8,1.55))
         {
            fallback=plan;
         }
      }
   }
   botFieldPlan=undefined;
   if(botTick<botFieldRetry || botLane && botLane.narrow) { return; }
   // Without another enemy launch the existing lanes are predictable.
   // Look past the first crossing while there is still room to steer.
   var saturated=!route.fire && !botLane && standing>1.5 && Math.hypot(here.x-enemy._x,here.y-enemy._y)>1.7*_root.SCALE &&
      !enemy.ready && enemy.bulletsFired>=_root.settingsMaxBullets &&
      botRays.length>=_root.settingsMaxBullets+3;
   var look=!enemy.alive ? 56 : (saturated ? 48 : 28);
   var threats=0,old=false,closeCount=0;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      if(botLaneHit([ray],here,1,saturated ? look : 36,5))
      {
         threats++;
         var tipPoint=ray.points[ray.offset];
         var cx=tipPoint.x-here.x,cy=tipPoint.y-here.y;
         if(cx*cx+cy*cy<2.25*_root.SCALE*_root.SCALE) { closeCount++; }
         if(ray.end-ray.offset<420) { old=true; }
      }
   }
   if(!spacing && (botLane && !old || !threats || threats<2 && !old)) { return; }
   p=here;
   for(var t=1;t<=look;t++)
   {
      var next=botDrivePose(p,route.move,t<=5 ? route.turn : 0);
      if(!next.blocked) { p=next; }
      if(botFieldRoom(p,t)<1.1) { break; }
   }
   if(t>look && !spacing && !review && !(!old && myTank.bulletsFired>0 && enemy.bulletsFired>=2 && closeCount>=3 && botRays.length<7 && botDecision=="evade" && botLaneHit(botRays,here,1,36,1.4))) { return; }
   if(!review && !spacing && !botLaneHit(botRays,here,1,60,1.65))
   {
      return {move:0,turn:0,fire:false};
   }
   botFieldRetry=botTick+4;
   var path=botFieldSearch(here,route,enemy,standing,spacing);
   if(!path && fallback)
   {
      botFieldPlan=fallback;
      fallback.tick=botTick;
      fallback.life=Math.min(3,fallback.path.length-1);
      return fallback.path.shift();
   }
   if(!path) { return; }
   botFieldPlan={tick:botTick,path:path,life:spacing && !myTank.ready ? 9 : 18,spacing:spacing};
   return path.shift();
}




function botTipWall(x,y,s)
{
   var line=Math.floor(s/16);
   var column=Math.round(x/s);
   var row=Math.round(y/s);
   var cols=myMaze.length;
   var rows=myMaze[0].length;
   var edgeX=Math.floor(column*s);
   var edgeY=Math.floor(row*s);
   if(Math.abs(x-edgeX)<=line && column>=0 && column<=cols)
   {
      for(var j=Math.max(0,row-1);j<=Math.min(rows-1,row);j++)
      {
         var dy=Math.max(0,Math.floor(j*s)-y,y-Math.floor((j+1)*s)); if((x-edgeX)*(x-edgeX)+dy*dy>line*line) { continue; }
         if((column<cols && myMaze[column][j][2]!=0) ||
            (column==0 && myMaze[0][j][0]!=0) || (column==cols && myMaze[cols-1][j][0]!=0)) { return true; }
      }
   }
   if(Math.abs(y-edgeY)<=line && row>=0 && row<=rows)
   {
      for(var i=Math.max(0,column-1);i<=Math.min(cols-1,column);i++)
      {
         var dx=Math.max(0,Math.floor(i*s)-x,x-Math.floor((i+1)*s)); if((y-edgeY)*(y-edgeY)+dx*dx>line*line) { continue; }
         if((row>0 && myMaze[i][row-1][1]!=0) ||
            (row==0 && myMaze[i][0][0]!=0) || (row==rows && myMaze[i][rows-1][0]!=0)) { return true; }
      }
   }
   return false;
}

// A square wall cap and the rasterized tip can disagree. Follow the other
// continuation only when it can reach our hull in the near future.
function botTipStep(p)
{
   var x=p.x,y=p.y,vx=p.vx,vy=p.vy,s=_root.SCALE;
   if(_root.sameFrame) { _root.tacticsProjectileStep(p);return; }
   if(botTipWall(x+vx,y+vy,s))
   {
      var a=botTipWall(x-vx,y+vy,s),b=botTipWall(x+vx,y-vy,s);
      if(!a || b) { p.vx=-vx; }
      if(a || !b) { p.vy=-vy; }
   }
   p.x+=p.vx;
   p.y+=p.vy;
}
function botTipRisks()
{
   var risks=[],s=_root.SCALE;
   for(var i=0;i<botRays.length;i++)
   {
      var ray=botRays[i],base=ray.points[ray.offset];
      if(Math.abs(base.x-myTank._x)>2.7*s || Math.abs(base.y-myTank._y)>2.7*s) { continue; }
      for(var k=1;k<=42 && ray.offset+k<=ray.end;k++)
      {
         var prev=ray.points[ray.offset+k-1],next=ray.points[ray.offset+k];
         if(prev.vx==next.vx && prev.vy==next.vy) { continue; }
         var p={x:prev.x,y:prev.y,vx:prev.vx,vy:prev.vy};
         for(var j=0;j<_root.BULLETHITCHECKINTERVALS;j++) { botTipStep(p); }
         if(Math.abs(p.x-next.x)+Math.abs(p.y-next.y)<0.01) { continue; }
         var path=ray.points.slice(ray.offset,ray.offset+k),near=false;
         for(var u=k;u<=48 && ray.offset+u<=ray.end;u++)
         {
            if(u>k) { for(j=0;j<_root.BULLETHITCHECKINTERVALS;j++) { botTipStep(p); } }
            path.push({x:p.x,y:p.y,armed:ray.offset+u>=ray.start});
            if(Math.abs(p.x-myTank._x)<0.85*s && Math.abs(p.y-myTank._y)<0.85*s) { near=true; }
         }
         if(near) { risks.push(path); }
         break;
      }
   }
   return risks;
}
function botGuardTip(route)
{
   if(!botTips.length || myTank.remoteControlling) { return; }
   var here=botCurrentPose(),p=here;
   for(var t=1;t<=36;t++)
   {
      var q=botDrivePose(p,route.move,t<=5 ? route.turn : 0);
      if(!q.blocked) { p=q; }
      if(botManeuverMargin(botTips,t+1,p)<1.15) { break; }
   }
   if(t>36) { return; }
   var best,high=1.05;
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         p=here;
         var low=1.6;
         for(t=1;t<=40;t++)
         {
            p=botDrivePose(p,t<=12 ? m : 0,t<=5 ? d : 0);
            if(p.blocked) { break; }
            low=Math.min(low,botManeuverMargin(botTips,t+1,p),botFieldRoom(p,t),botManeuverMargin(botTracks,t,p));
            if(low<1.05) { break; }
         }
         if(t<=40) { continue; }
         var score=low+(m==0 && d==0 ? 0.12 : 0);
         var foe=_root.game["tank"+(1-myTank.playerNumber)];
         if(_root.sameFrame && foe.alive && myTank.ready && low>=1.18)
         {
            var dx=foe._x-p.x,dy=foe._y-p.y;
            score+=0.18*(dx*p.cos+dy*p.sin)/Math.max(1,Math.hypot(dx,dy));
         }
         if(score>high) { high=score; best={move:m,turn:d,fire:false}; }
      }
   }
   if(best) { return best; }
   // Near a wall end, both continuing straight and bouncing are possible.
   // Try braking earlier or sustaining the turn past the first five frames.
   for(var lead=4;lead<=24;lead+=4)
   {
      for(m=-1;m<=1;m+=2)
      {
         for(d=-1;d<=1;d++)
         {
            p=here;
            low=1.6;
            for(t=1;t<=40;t++)
            {
               p=botDrivePose(p,t<=lead ? m : 0,t<=lead ? d : 0);
               if(p.blocked) { break; }
               low=Math.min(low,botManeuverMargin(botTips,t+1,p),botFieldRoom(p,t),botManeuverMargin(botTracks,t,p));
               if(low<=high) { break; }
            }
            if(t>40) { high=low; best={move:m,turn:d,fire:false}; }
         }
      }
   }
   return best;
}

// Prefer an existing escape heading: do not change the keys to take a shot.
function botPassingShot(enemy,cmd)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || !myTank.triggerReleased ||
      myTank.bulletsFired>=_root.settingsMaxBullets-1 || botTick-botLastShot<12 ||
      _root.tacticsShieldActive(enemy) || botTips.length || botRays.length<2) { return false; }
   if(botDecision!="no-exit" && botDecision!="lane-escape" && botDecision!="field-escape") { return false; }
   var s=_root.SCALE,p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   if(p.blocked || botFieldRoom(p,1)<1.06) { return false; }
   var x=enemy._x-p.x,y=enemy._y-p.y;
   var along=(x*p.cos+y*p.sin)/s;
   if(along<0.7 || along>2.2 || Math.abs(y*p.cos-x*p.sin)>0.10*s || !_root.tacticsLine(p.x,p.y,enemy._x,enemy._y)) { return false; }
   var track=botEnemyTrack(enemy,54),trail=botProjectedTrail(p,54);
   for(var i=1;i<=52;i++)
   {
      var b=trail[i],target=track[i+1];
      if(!target || (b.x-trail[i-1].x)*p.cos+(b.y-trail[i-1].y)*p.sin<s*0.035) { return false; }
      var dx=b.x-target.x,dy=b.y-target.y;
      if(dx*dx+dy*dy<0.0225*s*s) { return true; }
   }
   return false;
}

// Suppress a distant repeat only while a live round still covers that line.
function botOverlappingFire(enemy,cmd)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      enemy.bulletsFired>0 && botTick-botLastShot>40 || !myTank.bulletsFired || cmd.closeShot || cmd.pinch || cmd.impact<=10 || !botLastOrigin ||
      botTick-botLastShot>60 || !enemy.ready) { return false; }
   var here=botCurrentPose(),p=botDrivePose(here,cmd.move,cmd.turn),s=_root.SCALE;
   var dx=enemy._x-p.x,dy=enemy._y-p.y;
   if(dx*dx+dy*dy<2.3*2.3*s*s || dx*p.cos+dy*p.sin<0 ||
      Math.abs(botDifference(myTank._rotation+cmd.turn*myTank.turnSpeed,botPreviousHeading))>0.6 ||
      Math.abs((p.x-botLastOrigin.x)*p.sin-(p.y-botLastOrigin.y)*p.cos)>0.135*s) { return false; }
   // Test the previous round at its actual arrival time. A bounced or
   // cleared shot must not suppress a fresh lane just because yaw matches.
   for(var i=0;i<botRays.length;i++)
   {
      var r=botRays[i];
      if(!r.own) { continue; }
      for(var t=Math.max(r.start,r.offset+1);t<=Math.min(r.end,r.offset+88);t+=2)
      {
         var q=r.points[t];
         if(!q) { continue; }
         var x=q.x-enemy._x,y=q.y-enemy._y;
         if(x*x+y*y<0.09*s*s && Math.abs((q.x-p.x)*p.sin-(q.y-p.y)*p.cos)<0.135*s)
         {
            return true;
         }
      }
   }
   return false;
}

// Only veto a speculative repeat when the return crosses a limited exit.
function botRiskyReturn(enemy,cmd)
{
   if(myTank.currentWeapon!="bullet" || !enemy.alive || myTank.bulletsFired<2 || cmd.closeShot || cmd.impact<=18) { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var line;
   // A near pass by the opponent does not remove a bank. Reject
   // a return to our turning circle while another round cuts it off.
   if((botRays.length>=5 && !botHasPivot(p)) || botRays.length>=7)
   {
      line=botProjectedTrail(p,100);
      for(var t=24;t<line.length;t++)
      {
         var ax=line[t].x-p.x,ay=line[t].y-p.y;
         // At a wall cap either axis can invert. A double reversal
         // retraces the outgoing path back to the hull.
         if(t<47 && Math.abs(line[t].x-Math.floor(Math.round(line[t].x/s)*s))<0.1*s &&
            Math.abs(line[t].y-Math.floor(Math.round(line[t].y/s)*s))<0.1*s &&
            botGridWall(Math.floor(Math.round(line[t].x/s)*s),Math.floor(Math.round(line[t].y/s)*s),s))
         {
            var a=line[t-1],b=line[t],c=line[t+1];
            if((b.x-a.x)*(c.x-b.x)<0 || (b.y-a.y)*(c.y-b.y)<0)
            {
               var back=2*t+Math.round(4.5/16*50/_root.BULLETSPEED);
               if(botLaneHit(botRays,p,back-10,back+10,1.45)) { return true; }
            }
         }
         if(ax*ax+ay*ay>0.10*s*s) { continue; }
         if(botLaneHit(botRays,p,t-8,t+8,1.42)) { return true; }
      }
   }
   if(_root.tacticsExits(myMaze,cell.x,cell.y).length>2) { return false; }
   line=botProjectedTrail(p,180);
   var hits=0;
   for(var i=1;i<line.length;i++)
   {
      var b=line[i],dx=b.x-enemy._x,dy=b.y-enemy._y;
      if(i<=55 && dx*dx+dy*dy<0.055*s*s) { return false; }
      if(i<36) { continue; }
      dx=b.x-p.x;dy=b.y-p.y;
      if(dx*dx+dy*dy<0.12*s*s && botBendMargin(p,i+1)<1.5) { hits++; }
   }
   return hits>=3;
}

function botApproachBend(enemy,fire)
{
   if(!enemy.alive || myTank.remoteControlling || botUnwantedCrates.length || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.bulletsFired || botRays.length>1 || botPickupCrate || botTick>150) { return; }
   if(!botBendRoute && botTick>12) { return; }
   var s=_root.SCALE,p=botCurrentPose();
   // A confirmed shot or an active aim plan takes priority.
   if(fire || botDecision=="attack" && botShotPlan) { return; }
   // A 0.12-cell stride can step over thin walls at small scales.
   var ux=enemy._x-p.x,uy=enemy._y-p.y;
   var samples=Math.ceil(Math.sqrt(ux*ux+uy*uy)/Math.max(1,Math.floor(s/16)));
   for(var k=1;k<=samples;k++)
   {
      if(botGridWall(p.x+ux*k/samples,p.y+uy*k/samples,s)) { break; }
   }
   if(k>samples) { return; }
   var foe=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var dist=_root.distancesForMaze[foe.x][foe.y];
   var count=dist[cell.x][cell.y];
   if(count<2 || count>8) { return; }
   if(!botBendRoute)
   {
      // Commit only from a junction with a fallback and a constrained enemy exit.
      if(count<5 || botRays.length ||
         _root.tacticsExits(myMaze,cell.x,cell.y).length<3 ||
         _root.tacticsExits(myMaze,foe.x,foe.y).length!=1) { return; }
      var path=[cell];
      for(var i=count;i>0;i--)
      {
         var exits=_root.tacticsExits(myMaze,cell.x,cell.y),next;
         next=undefined;
         for(var j=0;j<exits.length;j++)
         {
            var q=exits[j];
            if(dist[q.x][q.y]!=i-1) { continue; }
            if(next) { return; }
            next=q;
         }
         if(!next) { return; }
         path.push(next);
         cell=next;
      }
      var neck=false;
      for(i=1;i<path.length-1;i++)
      {
         if(_root.tacticsExits(myMaze,path[i].x,path[i].y).length==2 && path[i-1].x!=path[i+1].x && path[i-1].y!=path[i+1].y) { neck=true; }
      }
      // Approach only a long, forced bend into a straight corridor.
      if(!neck) { return; }
      var tail=path[count-2];
      if(Math.abs(foe.x-tail.x)!=2 && Math.abs(foe.y-tail.y)!=2) { return; }
      botBendRoute=path.slice(1);
   }
   while(botBendRoute.length)
   {
      var pt=botBendRoute[0],gx=(pt.x+0.5)*s,gy=(pt.y+0.5)*s;
      var dx=gx-p.x,dy=gy-p.y;
      if(dx*dx+dy*dy>0.0144*s*s) { break; }
      botBendRoute.shift();
   }
   if(!botBendRoute.length || dist[pt.x][pt.y]>count) { return; }
   var delta=botDifference(botBearing(dx,dy),myTank._rotation);
   var turn=Math.abs(delta)<3 ? 0 : (delta<0 ? -1 : 1);
   var m=Math.abs(delta)<35 ? 1 : 0;
   var test=botDrivePose(p,m,turn);
   if(test.blocked)
   {
      if(!turn) { return; }
      m=0;
      test=botDrivePose(p,m,turn);
      if(test.blocked) { return; }
   }
   if(botRays.length && (botLaneHit(botRays,p,1,40,2) || botSafety(botTracks,m,turn,5,20)<1.4)) { return; }
   return {move:m,turn:turn,fire:false};
}

function botExtraHazard(p,t)
{
   for(var j=0;j<botWideTracks.length;j++)
   {
      var track=botWideTracks[j];
      if(!track.flatShot && _root.tacticsClearance(track,t+1,p.x,p.y,p.cos,p.sin,_root.SCALE)<1.3) { return true; }
   }
   return false;
}

// Revalidate the remaining path on each observation, including new shots.
function botBreakClear(p,path)
{
   for(var i=0;i<path.length;i++)
   {
      p=botDrivePose(p,path[i].move,path[i].turn);
      if(p.blocked || botFieldRoom(p,i+1)<1.01 || botMineCost(p.x,p.y)>0 || botExtraHazard(p,i+1)) { return false; }
   }
   return true;
}

function botBreakTrap(here,enemy,cmd,standing)
{
   var plan=botBreakout;
   botReconnectPath(here,plan,enemy,standing);
   if(plan && plan.tick+1==botTick && plan.path.length && plan.life>0 &&
      botBreakClear(here,plan.path) && botGuardCrates(enemy,plan.path[0],standing,true)==plan.path[0])
   {
      plan.tick=botTick;
      plan.life--;
      return plan.path.shift();
   }
   botBreakout=undefined;
   if(botRays.length<3 || botTick<botRetryBreak || botFieldPlan || botPocketCommands.length) { return; }
   // A route may clear the first pass while its stopping cell is about
   // to be swept from both sides. Check the pocket before entering it.
   var pocket=false;
   if(botLane && !botLane.preempt && enemy.bulletsFired==_root.settingsMaxBullets && !enemy.ready)
   {
      var pos=here;
      for(var n=0;n<30;n++)
      {
         var step=n==0 ? cmd : botLane.commands[botLane.index+n-1];
         if(!step) { break; }
         pos=botDrivePose(pos,step.move,step.turn);
         if(pos.blocked) { break; }
         var endCell=_root.tacticsCell(myMaze,pos.x,pos.y);
         var exits=_root.tacticsExits(myMaze,endCell.x,endCell.y);
         if(exits.length==2)
         {
            var ahead=false;
            for(var z=0;z<2;z++)
            {
               var side=exits[z];
               if((side.x-endCell.x)*(pos.x-here.x)+(side.y-endCell.y)*(pos.y-here.y)>0 &&
                  _root.tacticsExits(myMaze,side.x,side.y).length==1) { ahead=true; }
            }
            if(!ahead) { continue; }
         }
         else if(exits.length!=1) { continue; }
         var center={x:(endCell.x+0.5)*_root.SCALE,y:(endCell.y+0.5)*_root.SCALE,cos:1,sin:0};
         var lines=0;
         for(var h=0;h<botRays.length;h++)
         {
            if(botLaneHit([botRays[h]],center,n+1,68,3.0)) { lines++; }
         }
         pocket=lines>=2;
         break;
      }
   }
   if(botLane && !pocket && botLane.narrow && !botLane.preempt)
   {
      // A short crossing used to validate only its moving prefix.
      var stop=here;
      var len=botLane.commands.length-botLane.index+1;
      for(var r=0;r<len;r++)
      {
         var a=r==0 ? cmd : botLane.commands[botLane.index+r-1];
         stop=botDrivePose(stop,a.move,a.turn);
         if(stop.blocked) { break; }
      }
      if(!stop.blocked && botLaneHit(botRays,stop,len+1,len+16,1.25))
      {
         var converging=0,firstRay,split=false;
         for(var b=0;b<botRays.length;b++)
         {
            var ray=botRays[b];
            var arrival=botLaneHit([ray],stop,len+1,len+20,2.2);
            if(!arrival) { continue; }
            var sample=ray.points[ray.offset+arrival];
            if(!firstRay) { firstRay=sample; }
            else if(firstRay.vx*sample.vx+firstRay.vy*sample.vy<
               0.8*(sample.vx*sample.vx+sample.vy*sample.vy)) { split=true; }
            converging++;
         }
         pocket=split && converging>=2;
      }
   }
   if(botLane && !pocket) { return; }
   var p=here,count=0;
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var tight=_root.tacticsExits(myMaze,cell.x,cell.y).length<2;
   for(var i=0;i<botRays.length;i++)
   {
      if(botLaneHit([botRays[i]],here,1,54,4)) { count++; }
   }
   // Start a lateral exit before a spaced volley reaches a corridor.
   // Require a full coast check, including our own returns.
   if(!botLane && enemy.bulletsFired>=2 && enemy.ready && botRays.length<=6 &&
      Math.hypot(here.x-enemy._x,here.y-enemy._y)>2.1*_root.SCALE)
   {
      var wave=0;
      for(var n=0;n<botRays.length;n++)
      {
         if(!botRays[n].own && botLaneHit([botRays[n]],here,1,68,3)) { wave++; }
      }
      if(wave>=2 && botLaneHit(botRays,here,1,65,1.5))
      {
         var best,high=-Infinity;
         for(var m=-1;m<=1;m+=2) for(var d=-1;d<=1;d+=2)
         {
            for(var bend=6;bend<=22;bend+=4)
            {
               var path=[],pose=here,low=1.6;
               for(var j=1;j<=50;j++)
               {
                  var act={move:m,turn:j<=bend ? d : 0,fire:false};
                  pose=botDrivePose(pose,m,act.turn);
                  if(pose.blocked || botExtraHazard(pose,j)) { break; }
                  low=Math.min(low,botFieldRoom(pose,j));
                  if(low<1.08) { break; }
                  path.push(act);
                  if(j<14 || j%3 || botLaneHit(botRays,pose,j+1,90,1.5)) { continue; }
                  var score=low-0.6*botEdgeCost(pose)-0.004*j-0.7*botPocketCost(enemy,pose.x,pose.y);
                  var gateRisk=botBlindRisk(pose.x,pose.y);
                  if(gateRisk>0)
                  {
                     var crossing=botLaneHit(botRays,pose,91,210,1.55);
                     score-=gateRisk*(crossing ? 1.5 : 0.8);
                  }
                  if(score>high && botGuardCrates(enemy,path[0],standing,true)==path[0])
                  {
                     best=path.slice();high=score;
                  }
               }
            }
         }
         if(best)
         {
            botBreakout={tick:botTick,path:best,life:best.length};
            // Route cancellation is committed only for a winning breakout.
            return best.shift();
         }
         pocket=true;
      }
   }
   if(!pocket && (!count || botWideTracks.length==botRays.length && (!tight || count<2))) { return; }
   for(var t=1;t<=38;t++)
   {
      var next=botDrivePose(p,cmd.move,t<=5 ? cmd.turn : 0);
      if(!next.blocked) { p=next; }
      if(botFieldRoom(p,t)<1.15) { break; }
   }
   if(!pocket && (t>38 || !botLaneHit(botRays,here,1,60,1.8))) { return; }
   botRetryBreak=botTick+6;
   var path=botFieldSearch(here,cmd,enemy,standing,false,true);
   if(!path || !botBreakClear(here,path)) { return; }
   botBreakout={tick:botTick,path:path,life:22};

   return path.shift();
}

// Count observed hostile rounds only. Recheck on every tick: a pickup,
// early impact or expiring projectile can end the advantage immediately.
function botEmptyWindow(enemy)
{
   if(enemy.ready || enemy.bulletsFired!=_root.settingsMaxBullets || _root.tacticsShieldActive(enemy)) { return 0; }
   var count=0,left=Infinity;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      if(!ray.own) { count++; left=Math.min(left,ray.end-ray.offset); }
   }
   return count==_root.settingsMaxBullets ? left : 0;
}

function botRushSafe(here,move,turn,frames)
{
   var p=here;
   for(var t=1;t<=frames;t++)
   {
      p=botDrivePose(p,t<=10 ? move : 0,t<=4 ? turn : 0);
      if(p.blocked || botFieldRoom(p,t)<1.18 || botExtraHazard(p,t) || botMineCost(p.x,p.y)>0) { return false; }
   }
   return !botLaneHit(botRays,p,frames+1,frames+10,1.35);
}

function botRush(here,enemy,standing,gap,window)
{
   if(window<24 || !myTank.ready || botLane || botFieldPlan || botPocketCommands.length || botTips.length || botPickupCrate) { return; }
   var visible=_root.tacticsLine(here.x,here.y,enemy._x,enemy._y);
   var goal=visible ? {x:enemy._x,y:enemy._y} : botWaypointFor(enemy);
   var err=botDifference(botBearing(goal.x-here.x,goal.y-here.y),myTank._rotation);
   var turn=Math.abs(err)<myTank.turnSpeed*0.55 ? 0 : (err>0 ? 1 : -1);
   var move=Math.abs(err)<62 && (!visible || gap>0.61) ? 1 : 0;
   if(!turn && !move) { return; }
   var action={move:move,turn:turn,fire:false};
   if(botGuardCrates(enemy,action,standing,true)!=action || !botRushSafe(here,move,turn,22)) { return; }
   return action;
}

function botPressureOrder(enemy,cmd,fire,standing)
{
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=(enemy._x-here.x)/s,dy=(enemy._y-here.y)/s,gap=Math.sqrt(dx*dx+dy*dy);
   var escape=botBreakTrap(here,enemy,cmd,standing);
   if(escape)
   {
      if(escape.move!=cmd.move || escape.turn!=cmd.turn) { fire=false; }
      cmd=escape;
      botDecision="breakout";
   }
   var window=botEmptyWindow(enemy);
   if(!escape && (!fire || gap>0.95 && !cmd.closeShot) && (!enemy.ready || !botRays.length || botDecision!='evade'))
   {
      var lead=botRunningLead(here,enemy,gap,window);
      if(lead && !(fire && (botDecision=="center-shot" || cmd.impact<=10)) && botGuardCrates(enemy,lead,standing,true)==lead)
      {
         botDecision=lead.fire ? "run-shot" : "lead";
         return {cmd:lead,fire:lead.fire};
      }
   }
   if(!escape && !fire && window>0 && (gap>1.18 || botDecision!='attack' && botDecision!='align') && !botBreakout && !botLaneHit(botRays,here,1,36,2))
   {
      var rush=botRush(here,enemy,standing,gap,window);
      if(rush) { cmd=rush; botDecision="rush"; }
   }
   if(!fire && !escape && !botPickupCrate && !botLane && !botFieldPlan && !botPocketCommands.length)
   {
      var fan=botFanOrder(here,enemy,cmd,gap,window);
      if(fan)
      {
         cmd=fan;
         fire=true;
         botDecision=fan.pinch ? "cross-shot" : "quick-shot";
      }
   }
   // For a distant follow-up check the actual ricochet path. A one-step
   // angular change alone does not imply a second useful firing lane.
   if(fire && gap>2.15 && botPreviousHeading!=undefined && botTick-botLastShot<35 &&
      myTank.bulletsFired>0 && Math.abs(botDifference(myTank._rotation+cmd.turn*myTank.turnSpeed,botPreviousHeading))<=2.1*myTank.turnSpeed &&
      !botDistinctShot(here,cmd,enemy,gap))
   {
      fire=false;
      botCommit=undefined;
      botDecision="wait-aim";
   }
   // A slow observation just before reversing makes linear, coasting
   // and braking estimates agree spuriously. Check full-speed restarts.
   if(fire && gap>0.9 && myTank.bulletsFired>=_root.settingsMaxBullets-2 &&
      !cmd.pinch && !cmd.closeShot && (window>28 || cmd.impact>=24) &&
      (botRunTicks<3 || Math.abs(botEnemyYaw)>1))
   {
      var launch=botDrivePose(here,cmd.move,cmd.turn);
      var candidates=botFanTargets(enemy,50);
      var trace=botProjectedTrail(launch,48);
      var options=0;
      for(var j=2;j<candidates.length;j++)
      {
         for(var k=1;k<=48;k++)
         {
            var x=trace[k].x-candidates[j][k+2].x,y=trace[k].y-candidates[j][k+2].y;
            if(x*x+y*y<0.03*s*s) { options++; break; }
         }
      }
      // Do not trade a checked escape for a better angle. Compare the two
      // adjacent headings only if the original shot was poorly supported.
      if(options<3 && !escape && !botLane && !botFieldPlan && !botPocketCommands.length &&
         !botTips.length && cmd.move==0 && !botLaneHit(botRays,here,1,26,1.65))
      {
         for(var d=-1;d<=1;d++)
         {
            if(d==cmd.turn || !botRushSafe(here,0,d,18)) { continue; }
            var alt=botDrivePose(here,0,d);
            var line=botProjectedTrail(alt,48);
            var total=0,impact=Infinity;
            for(var n=0;n<candidates.length;n++)
            {
               for(var t=1;t<=48;t++)
               {
                  if((line[t].x-line[t-1].x)*alt.cos+(line[t].y-line[t-1].y)*alt.sin<0.0374*s) { break; }
                  var u=line[t].x-candidates[n][t+2].x,v=line[t].y-candidates[n][t+2].y;
                  if(u*u+v*v<0.026*s*s)
                  {
                     if(n<2) { impact=Math.min(impact,t); }
                     else { total++; }
                     break;
                  }
               }
            }
            if(total<Math.max(4,options+2) || impact>35) { continue; }
            var better={move:0,turn:d,fire:true,direct:true,impact:impact};
            if(botGuardCrates(enemy,better,standing,true)!=better || botRiskyReturn(enemy,better)) { continue; }
            options=total;
            cmd=better;
            botDecision="spread-aim";
         }
      }
      if(options<3 || window>45 && botRunTicks<2 && botStillTicks<3 && options<5)
      {
         fire=false;
         botCommit=undefined;
         botDecision="wait-aim";
      }
   }
   if(fire && (window>28 || enemy.ready && botTick-botLastFlip<10) && myTank.bulletsFired==_root.settingsMaxBullets-1 &&
      gap>0.83 && !botFinalSlot(enemy,cmd))
   {
      fire=false;
      botCommit=undefined;
      botDecision="save-finish";
   }
   return {cmd:cmd,fire:fire};
}

// Evaluate the union of existing lines and the candidate shot. A second
// shot should catch an uncovered escape, not follow the first one.
function botFanTargets(enemy,limit)
{
   var a=(enemy._rotation-90)*Math.PI/180;
   var origin={x:enemy._x,y:enemy._y,angle:a,cos:Math.cos(a),sin:Math.sin(a)};
   var paths=[botEnemyTrack(enemy,limit),botEnemyPaceTrack(enemy,limit,0.35)];
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         if(!m && d) { continue; }
         var p=origin,path=[p];
         for(var t=1;t<=limit;t++)
         {
            var next=botDrivePose(p,m,t<=7 ? d : 0);
            if(!next.blocked) { p=next; }
            path.push(p);
         }
         paths.push(path);
      }
   }
   return paths;
}

// Assess the actual launch pose, independent of which planner requested
// a shot. Include braking and reversing, and discount escape paths already
// covered at the right time by one of our live shells.
function botShotSpread(enemy,pose,limit)
{
   var paths=botFanTargets(enemy,limit+2),s=_root.SCALE;
   var line=botProjectedTrail(pose,limit),covered=0,hits=0,eta=99;
   for(var i=1;i<=limit;i++)
   {
      var q=line[i];
      if((q.x-line[i-1].x)*pose.cos+(q.y-line[i-1].y)*pose.sin<0.037*s) { break; }
      for(var k=0;k<paths.length;k++)
      {
         if(hits&(1<<k)) { continue; }
         var v=paths[k][i+1],x=v.x-q.x,y=v.y-q.y;
         if(x*x+y*y<0.030*s*s) { hits|=1<<k;eta=Math.min(eta,i); }
      }
   }
   for(var j=0;j<botRays.length && hits!=covered;j++)
   {
      var r=botRays[j];
      if(!r.own) { continue; }
      for(var t=1;t<=limit+1 && t+r.offset<=r.end;t++)
      {
         var b=r.points[t+r.offset];
         for(var a=0;a<paths.length;a++)
         {
            if(!((hits&~covered)&(1<<a))) { continue; }
            var target=paths[a][t],dx=b.x-target.x,dy=b.y-target.y;
            if(dx*dx+dy*dy<0.026*s*s) { covered|=1<<a; }
         }
      }
   }
   var fresh=hits&~covered,count=0;
   for(var mask=fresh;mask;mask=mask&(mask-1)) { count++; }
   return {hits:hits,fresh:fresh,count:count,eta:eta};
}
function botThinShot(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.alive || myTank.currentWeapon!="bullet" ||
      enemy.currentWeapon!="bullet" || !myTank.bulletsFired || botTips.length ||
      (botDecision!="lane-fire" && botDecision!="fast-window" && botDecision!="run-shot" &&
       botDecision!="quick-shot" && botDecision!="cross-shot")) { return false; }
   var s=_root.SCALE,gap=Math.hypot(myTank._x-enemy._x,myTank._y-enemy._y)/s;
   if(gap<0.84 || gap>2.35 || !botSightClear(myTank._x,myTank._y,enemy._x,enemy._y)) { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   var a=botShotSpread(enemy,p,Math.min(56,Math.ceil(gap*31+9)));
   if(a.eta<=9 || a.eta==99) { return false; }
   if(botRays.length>=7 && myTank.bulletsFired>=3 && botTick-botLastShot<16 &&
      a.eta>13 && !(a.fresh&32) && !((a.fresh&28) && (a.fresh&448))) { return true; }
   // Indices 0,1 are current motion and braking; 2..4 reverse,
   // 5 stationary and 6..8 forward. Preserve genuine crossfire.
   if(botLastShot>0 && botTick-botLastShot<=10 && myTank.bulletsFired>=2)
   { // Braking and holding are often the same point. A long,
      // immediate follow-up must also cover a new moving exit.
      return !a.fresh || a.count<2 && !(a.fresh&32) ||
         a.eta>=15 && botTick-botLastShot<=5 && !(a.fresh&(28|448)); }
   return a.eta>=16 && myTank.bulletsFired>=2 && !(a.hits&34) && a.count<4;
}

function botDistinctShot(here,cmd,enemy,gap)
{
   var pose=botDrivePose(here,cmd.move,cmd.turn);
   if(pose.blocked) { return false; }
   var limit=Math.min(125,Math.ceil(gap*32+15));
   var trail=botProjectedTrail(pose,limit);
   var paths=botFanTargets(enemy,limit+2);
   var radius=0.03*_root.SCALE*_root.SCALE;
   for(var n=0;n<paths.length;n++)
   {
      var hit=false;
      for(var i=1;i<=limit;i++)
      {
         var target=paths[n][i+2];
         var x=trail[i].x-target.x,y=trail[i].y-target.y;
         if(x*x+y*y<radius) { hit=true; break; }
      }
      if(!hit) { continue; }
      var occupied=false;
      for(var j=0;j<botRays.length && !occupied;j++)
      {
         var ray=botRays[j];
         if(!ray.own) { continue; }
         for(var k=1;k<=i+2 && k+ray.offset<=ray.end;k++)
         {
            var b=ray.points[k+ray.offset];
            var dx=b.x-paths[n][k].x,dy=b.y-paths[n][k].y;
            if(dx*dx+dy*dy<radius) { occupied=true; break; }
         }
      }
      if(!occupied) { return true; }
   }
   return false;
}

function botFanOrder(here,enemy,cmd,gap,window)
{
   var age=botTick-botLastShot;
   if(!myTank.ready || !myTank.triggerReleased || botTips.length || gap>2.45 ||
      _root.tacticsShieldActive(enemy) || (botLastShot>0 && age<(gap<0.86 ? 3 : 6))) { return; }
   var s=_root.SCALE;
   var left=_root.settingsMaxBullets-myTank.bulletsFired;
   if(left<1 || left==1 && gap>0.91 || !window && gap>1.6 && !myTank.bulletsFired) { return; }
   var to=botDifference(botBearing(enemy._x-here.x,enemy._y-here.y),myTank._rotation);
   if(Math.abs(to)>55 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return; }
   var limit=Math.min(56,Math.ceil(gap*32+7));
   var paths=botFanTargets(enemy,limit+2);
   var covered=0;
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j];
      if(!r.own) { continue; }
      for(var t=2;t<=limit+2 && t+r.offset<=r.end;t++)
      {
         var b=r.points[t+r.offset];
         for(var k=0;k<paths.length;k++)
         {
            if(covered&(1<<k)) { continue; }
            var target=paths[k][t];
            var x=b.x-target.x,y=b.y-target.y;
            if(x*x+y*y<0.026*s*s) { covered|=1<<k; }
         }
      }
   }
   var best,high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      if((botStillTicks>=2 || !myTank.bulletsFired && botRunTicks<2) && Math.abs(to-turn*myTank.turnSpeed)>myTank.turnSpeed*0.51) { continue; }
      if(turn!=cmd.turn && (botLane || botFieldPlan || botPocketCommands.length || botDecision=="breakout" || botDecision=="tip-escape")) { continue; }
      var p=botDrivePose(here,cmd.move,turn);
      if(p.blocked) { continue; }
      var trail=botProjectedTrail(p,limit);
      var hits=0,eta=Infinity;
      for(var i=1;i<=limit;i++)
      {
         var point=trail[i];
         var step=(point.x-trail[i-1].x)*p.cos+(point.y-trail[i-1].y)*p.sin;
         if(step<0.0374*s) { break; }
         for(var n=0;n<paths.length;n++)
         {
            if(hits&(1<<n)) { continue; }
            var q=paths[n][i+2],dx=q.x-point.x,dy=q.y-point.y;
            if(dx*dx+dy*dy<0.024*s*s)
            {
               hits|=1<<n;
               eta=Math.min(eta,i);
            }
         }
      }
      var fresh=hits&~covered;
      if(!fresh) { continue; }
      var count=0;
      for(var mask=fresh;mask;mask=mask&(mask-1)) { count++; }
      var pinch=covered!=0 && count>=2 && (fresh&~3)!=0;
      if(left==1 && (!botFinalSlot(enemy,{move:cmd.move,turn:turn}) || eta>12)) { continue; }
      if(!(hits&1) && !pinch || !(hits&3) && count<3) { continue; }
      if(!pinch && !window && age<10 && gap>0.9) { continue; }
      if(!pinch && !(hits&2) && count<3 && eta>10) { continue; }
      if(eta>22 && !pinch && !window && botStillTicks<6) { continue; }
      var split=(fresh&28) && (fresh&448);
      var score=count+((fresh&1) ? 3 : 0)+((fresh&2) ? 1 : 0)-0.07*eta+(turn==cmd.turn ? 0.3 : 0);
      if(covered) { score+=(split ? 1.5 : 0)+((fresh&32) ? 0.65 : 0); }
      if(score<=high) { continue; }
      if(turn!=cmd.turn && (botLaneHit(botRays,here,1,36,2) || !botRushSafe(here,cmd.move,turn,18))) { continue; }
      var action={move:cmd.move,turn:turn,impact:eta,fire:true,direct:true,pinch:pinch};
      if(botRiskyReturn(enemy,action)) { continue; }
      high=score;best=action;
   }
   return best;
}

// Resolve the first reachable intercept after the queued input and launch.
// Require sustained movement and a clear future flight corridor.
function botRunningLead(here,enemy,gap,window)
{
   if(botRunTicks<2 || gap>2.6 || gap<0.56 || !myTank.ready || !myTank.triggerReleased ||
      myTank.bulletsFired>=_root.settingsMaxBullets-1 || botTick-botLastShot<7 && botLastShot>0 ||
      botLane || botFieldPlan || botPocketCommands.length || botTips.length || botPickupCrate ||
      _root.tacticsShieldActive(enemy) || botLaneHit(botRays,here,1,32,2.2)) { return; }
   var s=_root.SCALE;
   var target=botEnemyPaceTrack(enemy,66,botRunTicks==2 ? 1.095 : 1);
   var speed=s*_root.BULLETSPEED/50;
   for(var i=1;i<=64;i++)
   {
      var q=target[i+2];
      var dx=q.x-here.x,dy=q.y-here.y;
      var range=4.5*s/16+i*speed;
      if(dx*dx+dy*dy<=range*range) { break; }
   }
   if(i>64 || !_root.tacticsLine(here.x,here.y,q.x,q.y)) { return; }
   var error=botDifference(botBearing(dx,dy),myTank._rotation);
   if(Math.abs(error)>100) { return; }
   var turn=Math.abs(error)<myTank.turnSpeed*0.5 ? 0 : (error>0 ? 1 : -1);
   var move=gap>0.78 && Math.abs(error)<(window>30 ? 58 : 42) && (window>30 || botRays.length==0) ? 1 : 0;
   if(!botRushSafe(here,move,turn,18)) { return; }
   var p=botDrivePose(here,move,turn);
   var cmd={move:move,turn:turn,fire:false,direct:true};
   if(Math.abs(error-turn*myTank.turnSpeed)>myTank.turnSpeed*0.55) { return cmd; }
   var trail=botProjectedTrail(p,i+3);
   for(var k=1;k<=Math.min(i+3,64);k++)
   {
      var point=trail[k];
      if((point.x-trail[k-1].x)*p.cos+(point.y-trail[k-1].y)*p.sin<speed*0.998) { break; }
      var x=point.x-target[k+2].x,y=point.y-target[k+2].y;
      if(x*x+y*y<0.017*s*s)
      {
         cmd.impact=k;
         // A long lead based solely on the last velocity is fragile when
         // the target brakes. Preserve one round for the crossing.
         if(k>14 && myTank.bulletsFired>=2)
         {
            var branches=[[botEnemyTrack(enemy,38),0.30],[botEnemyPaceTrack(enemy,38,1),0.25],
               [botEnemyPaceTrack(enemy,38,0.3),0.25],[botEnemyPaceTrack(enemy,38,0),0.20]];
            var support=botWindow(enemy,p,branches);
            if(support.covered<0.57) { return cmd; }
         }
         cmd.fire=true;
         if(botRiskyReturn(enemy,cmd)) { return; }
         break;
      }
   }
   return cmd;
}

var botCornerPlan;
// Resolve close contact once, after navigation and projectile planning agree on the pending pose.
// Clearance at both ends of each movement covers the one-frame input queue.
function botSightClear(x,y,u,v)
{
   var steps=Math.ceil(Math.max(Math.abs(u-x),Math.abs(v-y))/Math.max(1,Math.floor(_root.SCALE/16)*0.65));
   for(var i=1;i<=steps;i++) { if(_root.tacticsEdge(x+(u-x)*i/steps,y+(v-y)*i/steps)) { return false; } }
   return true;
}

function botContactShot(p,enemy,gap,slots)
{
   var s=_root.SCALE, dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
   if(dx*p.cos+dy*p.sin<=0 || Math.abs(dx*p.sin-dy*p.cos)>0.84) { return; }
   var limit=Math.min(60,Math.ceil(gap/0.0375)+10);
   var line=botProjectedTrail(p,limit);
   var best=0,eta=0;
   var coast=botEnemyPaceTrack(enemy,limit+2,1);
   var slow=botEnemyPaceTrack(enemy,limit+2,0.4);
   var curve=botEnemyTrack(enemy,limit+2);
   var straight=botRunTicks>=5;
   for(var t=1;t<=limit;t++)
   {
      var q=line[t],prev=line[t-1];
      if((q.x-prev.x)*p.cos+(q.y-prev.y)*p.sin<0.0374*s) { break; }
      var a=coast[t+2],b=slow[t+2],c=curve[t+2];
      var value=(straight ? 0.42 : 0.20)*Math.max(0,1-Math.hypot(q.x-a.x,q.y-a.y)/(0.225*s))
         +0.20*Math.max(0,1-Math.hypot(q.x-b.x,q.y-b.y)/(0.225*s))
         +0.28*Math.max(0,1-Math.hypot(q.x-c.x,q.y-c.y)/(0.225*s))
         +(straight ? 0.10 : 0.32)*Math.max(0,1-Math.hypot(q.x-enemy._x,q.y-enemy._y)/(0.225*s));
      if(value>best) { best=value; eta=t; }
   }
   if(best<(slots==1?0.66:(slots==2?0.44:0.30)) || slots==1 && eta>17 || slots==2 && eta>31) { return; }

   if(botLastShot>0 && botTick-botLastShot<5) { return; }
   if(botPreviousHeading!=undefined && botLastShot>0 && botTick-botLastShot<14 &&
      Math.abs(botDifference(p.angle*180/Math.PI+90,botPreviousHeading))<6 && eta>11) { return; }
   return {quality:best*(1-eta/80),eta:eta};
}

function botContactOrder(enemy,action,fire,standing)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || _root.tacticsShieldActive(enemy) || _root.tacticsShieldActive(myTank) ||
      botZones.length || botRays.length!=botWideTracks.length || botTips.length || botUnwantedCrates.length ||
      botDecision=="pickup" || botDecision=="avoid-crate") { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=enemy._x-here.x,dy=enemy._y-here.y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap<0.42 || gap>2.2 && (botRays.length || gap>2.65) && (botStillTicks<32 || gap>3.25)) { return; }
   var visible=botSightClear(here.x,here.y,enemy._x,enemy._y);
   var bearing=botDifference(botBearing(dx,dy),myTank._rotation);
   var rival=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation));
   if(!botRays.length && botStillTicks>=24 && (!fire || botCornerPlan) && myTank.triggerReleased && (!visible || botCornerPlan) &&
      !botPickupCrate && (botLastShot<=0 || botTick-botLastShot>=8))
   {
      var corner=botCornerOrder(here,enemy,gap);
      if(corner) { return corner; }
   }
   if(!fire)
   {
      if(visible && Math.abs(bearing)<15 && myTank.bulletsFired<_root.settingsMaxBullets-1)
      {
         var at=botClosingShot(botDrivePose(here,action.move,action.turn),enemy,gap);
         if(at) { return {move:action.move,turn:action.turn,fire:true,direct:true,impact:at,reason:"intercept"}; }
      }
      var turnOrder=botFaceCorner(here,enemy,gap,bearing,rival,visible,action);
      if(turnOrder) { return turnOrder; }
   }
   // Look for a bank before the tank reaches the lip, not only
   // after a second projectile has already cut off the retreat.
   if(!visible && !fire && enemy.ready && (enemy.bulletsFired>=2 || enemy.bulletsFired && !myTank.bulletsFired) && gap<1.75 && myTank.ready &&
      myTank.bulletsFired<_root.settingsMaxBullets-1 && (!botLane || botLane.chase) && !botFieldPlan &&
      !botPocketCommands.length && !botPendingShot && myTank.triggerReleased && botDecision!="tip-escape" &&
      botDecision!="return-exit" && (botLastShot<=0 || botTick-botLastShot>20))
   {
      var bank=botBlindCorner(here,enemy,action,bearing,gap);
      if(bank) { return bank; }
   }
   var track=!fire ? botTrackRush(here,enemy,bearing,rival,gap,visible,action,standing) : undefined;
   if(gap>2.2) { return track; }
   if(!fire)
   {
      var burst=botFastWindow(here,enemy,gap,bearing,action,standing);
      if(burst) { return burst; }
   }
   if(track) { action=track; }
   if(!visible && track) { return track; }
   if(!visible)
   {
      if(gap>1.9 || botStillTicks<7 || botRays.length || fire || !enemy.ready || Math.abs(bearing)<38 || !action.move) { return; }
      var end=here;
      for(var t=1;t<=12;t++)
      {
         end=botDrivePose(end,action.move,t<=3 ? action.turn : 0);
         if(end.blocked) { return; }
         if(botSightClear(end.x,end.y,enemy._x,enemy._y)) { break; }
      }
      if(t>12) { return; }
      var steer=bearing<0 ? -1 : 1;
      var p=botDrivePose(here,action.move,steer);
      if(p.blocked || action.turn==steer) { return; }
      return {move:action.move,turn:steer,fire:false,reason:"corner-aim"};
   }

   // Don't cancel a proven exit to fire. Try its exact muzzle first.
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   var retry=botTick<=botRetryUntil;
   var locked=rival<10 && gap<1.45 && slots>1 && enemy.bulletsFired>0 && !botLane && !botFieldPlan;
   // When the target closes along our bore the different speed hypotheses
   // intersect at different times. Check each trajectory at ITS arrival time.
   if(!fire && slots>0 && gap<2.1 && myTank.triggerReleased && Math.abs(bearing)<18 &&
      !botPendingShot && (botLastShot<=0 || botTick-botLastShot>=(gap<1.05 ? 3 : 6)) &&
      (retry || botRunTicks>=3 && rival<20 || gap<1.22 && rival<22))
   {
      var launch=botDrivePose(here,action.move,action.turn);
      if(!launch.blocked && botArrivalShot(launch,enemy,gap,slots,retry))
      {
         return {move:action.move,turn:action.turn,fire:true,direct:true,reason:"arrival-shot"};
      }
   }
   if(!fire && slots>0 && (retry || locked || botLane || botFieldPlan || botDecision=="evade" || slots==1) && myTank.triggerReleased && Math.abs(bearing)<19 && gap<1.86 &&
      (retry || locked || enemy.ready && rival<38) && botDecision!="tip-escape" && botDecision!="return-exit" &&
      (slots>1 || gap<1.12 || botStillTicks>=10 && gap<1.36) && (botLastShot<=0 || botTick-botLastShot>=8))
   {
      var muzzle=botDrivePose(here,action.move,action.turn);
      if(!muzzle.blocked && botFieldRoom(muzzle,1)>1.08)
      {
         var aim=botContactShot(muzzle,enemy,gap,slots);
         if(aim && aim.quality>=(slots==1 ? 0.41 : 0.25) && (slots>1 || aim.eta<=33 || botStillTicks>=10))
         {
            return {move:action.move,turn:action.turn,direct:true,fire:true,impact:aim.eta,reason:"reply-shot"};
         }
      }
   }
   if(track) { return track; }
   // A validated lane already clears a future crossing. Reopen only a
   // chase that is turning the rear into an armed opponent's firing arc.
   // Anticipate an aimed gun even when there is no new projectile yet.
   // A committed exit may be reopened only after testing live trajectories.
   var threatened=enemy.ready && enemy.bulletsFired>=2 && botRays.length<=6 && !botFieldPlan && (!botLane || botLane.chase) && gap<1.95 && rival<12 &&
      Math.abs(bearing)>18 && !botLaneHit(botRays,here,1,17,1.32);
   var losingRear=threatened || enemy.ready && gap<1.88 && rival<52 && Math.abs(bearing)>62;
   if(!losingRear && (rival>52 || Math.abs(bearing)<28 || gap>1.62)) { return; }
   var free=!enemy.bulletsFired && !botLaneHit(botRays,here,1,32,1.6) && gap>1.22;
   if(botLane && !(botLane.chase && !botLane.preempt && losingRear) && !free ||
      botDecision=="return-exit" || botDecision=="tip-escape" || botDecision=="reserve" && !free ||
      botDecision=="breakout" || botDecision=="save-finish" || botDecision=="wall-exit" ||
      botPocketCommands.length || botFieldPlan && !losingRear || !enemy.ready ||
      !botRays.length && gap<1.2 && Math.abs(bearing)<61 && rival>48 || botLaneHit(botRays,here,1,9,1.1)) { return; }
   if(botRays.length && !free && !losingRear && (standing<1.50 || botLaneHit(botRays,here,1,26,1.5))) { return; }
   if(fire && (action.closeShot || action.impact<=12)) { return; }
   var ready=myTank.triggerReleased && slots>0 && (botLastShot<=0 || botTick-botLastShot>=5);
   if(!slots || slots==1 && !losingRear && Math.abs(bearing)<35) { return; }
   var urgent=enemy.ready && gap<1.5 && rival<45;
   // Evaluate both tanks on the same clock. A safe endpoint can hide
   // a lethal crossing, especially while the opponent reverses.
   var approach=enemy.ready && gap<1.85 && botRays.length<=5 && !botLane && !botFieldPlan;
   var forecast=approach ? botEnemyPaceTrack(enemy,24,1) : undefined;
   var best,high=-Infinity,original=-Infinity;
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var first=botDrivePose(here,m,d);
         if(first.blocked) { continue; }
         var same=action.move==m && action.turn==d;
         var shot=ready ? botContactShot(first,enemy,gap,slots) : undefined;
         var holdFire=same && fire;
         var bonus=shot ? 1.1+shot.quality*3 : (holdFire ? 1.65 : 0);
         var before=Math.abs(botDifference(botBearing(enemy._x-first.x,enemy._y-first.y),first.angle*180/Math.PI+90));
         var limit=d ? 3 : 1;
         for(var option=0;option<limit;option++)
         {
            var p=here,margin=1.6,early=1.6,wall=0,loss=0;
            var turns=option==0 ? 4 : option==1 ? 10 : 20;
            for(var i=1;i<=22;i++)
            {
               var move=m;
               if(!m && option==1 && i>10) { move=1; }
               var step=botDrivePose(p,move,i<=turns ? d : 0);
               if(step.blocked) { wall++; }
               else { p=step; }
               var clearance=botFieldRoom(p,i);
               margin=Math.min(margin,clearance);
               if(i<=10) { early=Math.min(early,clearance); }
               if(margin<0.99) { break; }
               if(i%5==0 && enemy.ready)
               {
                  if(approach)
                  {
                     var foe=forecast[i];
                     var vx=foe.x-p.x,vy=foe.y-p.y;
                     var rangeNow=Math.hypot(vx,vy)/s;
                     var facingNow=Math.abs(botDifference(botBearing(vx,vy),p.angle*180/Math.PI+90));
                     var rivalNow=Math.abs(botDifference(botBearing(-vx,-vy),enemy._rotation));
                     if(rangeNow<1.5 && facingNow>rivalNow && botSightClear(p.x,p.y,foe.x,foe.y))
                     {
                        loss+=Math.min(1.4,Math.max(0,1.55-rangeNow))*
                           Math.min(1,(facingNow-rivalNow)/42)*(shot ? 0.3 : 0.95);
                     }
                  }
                  var risk=_root.tacticsAim(enemy,p.x,p.y);
                  if(risk.eta<=19) { loss+=risk.pressure*0.48; }
               }
            }
            if(margin<1.03 || early<1.10) { continue; }
            var x=enemy._x-p.x,y=enemy._y-p.y;
            var range=Math.hypot(x,y)/s;
            var facing=Math.abs(botDifference(botBearing(x,y),p.angle*180/Math.PI+90));
            var cost=loss+wall*0.10+0.019*facing+before*0.006;
            if(threatened)
            {
               // At a disadvantage, don't drive down the line of fire just
               // because a ricochet will miss the approach.
               var closing=Math.max(0,gap-range);
               var offAxis=Math.abs(botDifference(botBearing(-x,-y),enemy._rotation));
               cost+=closing*(offAxis<19 ? 3.1 : 0.65)+before*0.024;
               if(d*bearing<=0 && Math.abs(bearing)>20) { cost+=0.54; }
               if(m>0 && before<60 && gap<1.55 && !shot) { cost+=0.72; }
            }
            if(enemy.ready && range<0.87) { cost+=(0.87-range)*5; }
            if(enemy.ready && before>75 && m<0 && range<gap) { cost+=1.3; }
            if(m==0 && d==0 && !shot && (before<12 || !ready)) { cost+=0.65; }
            var score=bonus-cost+margin*1.15+early*0.6+(same ? 0.23 : 0);
            if(same) { original=Math.max(original,score); }
            if(score>high)
            {
               var cmd={move:m,turn:d,fire:!!shot || holdFire,impact:shot ? shot.eta : action.impact,direct:true,reason:shot ? "contact-shot" : "contact-turn"};
               if(botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
               high=score;best=cmd;
            }
         }
      }
   }
   if(!best || best.move==action.move && best.turn==action.turn && !!best.fire==!!fire) { return; }
   if(best.fire && !fire) { return botRiskyReturn(enemy,best) ? undefined : best; }
   if(high<original+0.20 || original==-Infinity && !threatened && !urgent && Math.abs(bearing)<65 || fire && !best.fire) { return; }
   if(standing<1.15 && !best.fire && Math.abs(bearing)<58) { return; }
   return best;
}

// Search for a firing pose on our side of a bend. A visible opponent is not
// required, but every candidate must actually reach the target before returning.
function botCornerOrder(here,enemy,gap)
{
   var s=_root.SCALE;
   if(botCornerPlan && (botCornerPlan.tick!=botTick-1 ||
      Math.hypot(enemy._x-botCornerPlan.x,enemy._y-botCornerPlan.y)>0.12*s)) { botCornerPlan=undefined; }
   if(!botCornerPlan && botTick>=botPeekRetry)
   {
      botPeekRetry=botTick+6;
      var best,low=Infinity,work=0;
      for(var m=-1;m<=1;m++)
      {
         for(var d=-1;d<=1;d++)
         {
            if(!m && !d) { continue; }
            for(var lead=0;lead<=(m && d ? 12 : 0);lead+=4)
            {
               var p=here;
               var path=[];
               var exposed=0;
               for(var i=1;i<=36 && work<54000;i++)
               {
                  var move=i<=lead || !lead ? m : 0;
                  var turn=i<=lead ? 0 : d;
                  p=botDrivePose(p,move,turn);
                  if(p.blocked) { break; }
                  path.push({move:move,turn:turn,fire:false,reason:"corner-setup"});
                  var dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
                  var dist=Math.hypot(dx,dy);
                  if(dist<0.68) { break; }
                  var visible=botSightClear(p.x,p.y,enemy._x,enemy._y);
                  if(visible && enemy.ready) { exposed++; }
                  if(i+exposed*2>low || exposed>9 || gap>2.3 && i>19) { break; }
                  if(i<=lead && lead>0) { continue; }
                  // Lower bound on flight time, even with a reflection.
                  var earliest=Math.max(1,Math.floor((dist-0.38)*50/_root.BULLETSPEED));
                  if(i+2*exposed+0.53*earliest>=low) { continue; }
                  var across=Math.abs(dx*p.sin-dy*p.cos);
                  if(visible && across>0.16 || !visible && dist>3.25) { continue; }
                  if(_root.tacticsEdge(p.x+p.cos*s*0.31,p.y+p.sin*s*0.31)) { continue; }
                  var v=s*_root.BULLETSPEED/(50*_root.BULLETHITCHECKINTERVALS);
                  var ball={x:p.x+p.cos*s*0.28125,y:p.y+p.sin*s*0.28125,vx:p.cos*v,vy:p.sin*v};
                  var bounces=0,nearest=0.095,eta=0;
                  for(var j=1;j<=98;j++)
                  {
                     work++;
                     var vx=ball.vx,vy=ball.vy;
                     botBallAdvance(ball,_root.BULLETHITCHECKINTERVALS);
                     if(ball.vx*vx+ball.vy*vy<0.99999*v*v) { bounces++; }
                     if(bounces>2 || bounces && Math.hypot(ball.x-p.x,ball.y-p.y)<0.44*s) { break; }
                     if(j<earliest) { continue; }
                     var miss=Math.hypot(ball.x-enemy._x,ball.y-enemy._y)/s;
                     if(miss<nearest) { nearest=miss; eta=j; }
                     if(eta && miss>nearest+0.03) { break; }
                  }
                  if(!eta) { continue; }
                  var score=i+exposed*2+eta*.53+nearest*95+bounces*4;
                  if(score<low)
                  {
                     low=score;best={x:enemy._x,y:enemy._y,path:path.slice(),eta:eta,angle:p.angle,px:p.x,py:p.y};
                  }
               }
            }
         }
      }
      botCornerPlan=best;
   }
   var plan=botCornerPlan;
   if(!plan) { return; }
   plan.tick=botTick;
   var first=plan.path.shift();
   plan.last=first;plan.ox=here.x;plan.oy=here.y;plan.oa=myTank._rotation;
   var next=botDrivePose(here,first.move,first.turn);
   if(next.blocked) { botCornerPlan=undefined; return; }
   if(!plan.path.length)
   {
      botCornerPlan=undefined;
      if(Math.hypot(next.x-plan.px,next.y-plan.py)>s*0.04 || Math.abs(botDifference(next.angle*180/Math.PI,plan.angle*180/Math.PI))>0.1) { return; }
      first.fire=true;first.impact=plan.eta;first.reason="corner-shot";
   }
   return first;
}


// Avoid tying up another slot on a near-duplicate bank shot.
// Preserve the opening and deliberate crossing fire.
function botWastefulShot(enemy,cmd)
{
   if(!enemy.alive || !enemy.ready || myTank.remoteControlling || myTank.currentWeapon!="bullet" ||
      enemy.currentWeapon!="bullet" || myTank.bulletsFired<3 || cmd.closeShot || cmd.pinch ||
      cmd.impact<=15 || botDecision!="attack" || botPreviousHeading==undefined ||
      botTick-botLastShot>48 || botStillTicks>=6) { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var gap=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
   if(gap<1.2 || gap>3.5 || botSightClear(p.x,p.y,enemy._x,enemy._y)) { return false; }
   if(Math.abs(botDifference(p.angle*180/Math.PI+90,botPreviousHeading))>17) { return false; }
   return !botDistinctShot(botCurrentPose(),cmd,enemy,gap);
}

// Score each legal target forecast independently. Stop at the first bank.
function botArrivalShot(p,enemy,gap,slots,retry,turningIn)
{
   var s=_root.SCALE;
   var dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
   if(dx*p.cos+dy*p.sin<0.32 || Math.abs(dx*p.sin-dy*p.cos)>0.28) { return false; }
   var closing=-(dx*botEnemyVX+dy*botEnemyVY)/(gap*s);
   if(!retry && closing<0.018 && gap>1.16) { return false; }
   var limit=Math.min(62,Math.ceil(gap/0.0375)+9);
   var trace=botProjectedTrail(p,limit);
   var fast=botEnemyPaceTrack(enemy,limit+2,1);
   var slow=botEnemyPaceTrack(enemy,limit+2,0.4);
   var a=1,b=1,c=1,eta=100;
   for(var i=1;i<=limit;i++)
   {
      var q=trace[i];
      if((q.x-trace[i-1].x)*p.cos+(q.y-trace[i-1].y)*p.sin<0.0374*s) { break; }
      var x=fast[i+2],y=slow[i+2];
      a=Math.min(a,Math.hypot(q.x-x.x,q.y-x.y)/s);
      b=Math.min(b,Math.hypot(q.x-y.x,q.y-y.y)/s);
      c=Math.min(c,Math.hypot(q.x-enemy._x,q.y-enemy._y)/s);
      if(a<0.15 && eta==100) { eta=i; }
   }
   // Both pace forecasts share one heading. Do not spend the last
   // round on a long intercept while the target is turning or its speed is unsettled.
   if(turningIn) { return a<0.115 && b<0.13 && c<0.15; }
   if(slots==1 && eta>8 && gap>0.9 && (Math.abs(botEnemyLastTurn)>enemy.turnSpeed*0.6 ||
      botStillTicks<3 && botRunTicks<3 && Math.max(a,b,c)>0.095)) { return false; }
   if(slots==1) { return gap<1.68 && a<0.115 && b<0.13 && c<0.15 && eta<=21; }
   if(retry && gap<1.4 && c<0.13 && b<0.16) { return true; }
   return a<0.13 && b<0.155 && (c<0.18 || slots>2) && eta<=26;
}

function botKeepReserve(enemy,cmd)
{
   if(myTank.currentWeapon!="bullet" || !enemy.alive || enemy.currentWeapon!="bullet" ||
      enemy.bulletsFired || !enemy.ready || myTank.bulletsFired<2 || !myTank.ready) { return false; }
   var s=_root.SCALE,p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   var gap=Math.hypot(p.x-enemy._x,p.y-enemy._y)/s;
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   // A close crossing is not a guaranteed finish. If the opponent is
   // pointing away and the fourth shot is still travelling, check both
   // acceleration and braking before spending the final slot.
   if(slots==1 && gap>0.56 && gap<=1.15 && botLastShot>0 && botTick-botLastShot<=10 &&
      botStillTicks<5 && !(cmd.impact<=4) &&
      Math.abs(botDifference(botBearing(p.x-enemy._x,p.y-enemy._y),enemy._rotation))>36)
   {
      if(botTick-botLastShot<=5 || !botArrivalShot(p,enemy,gap,slots,true)) { return true; }
   }
   if(slots==2 && botClosingShot(p,enemy,gap)) { return false; }
   if(gap<0.84 || cmd.impact<=9 || botStillTicks>=14) { return false; }
   
   if(slots==2 && gap>1.68) { return true; }
   if(slots==3 && gap>3.2 && botStillTicks<8) { return true; }
   return false;
}

// Turn under cover before the gap opens. Keep the muzzle on an advancing
// tank while backing away. A live crossing always takes precedence.
function botTrackRush(here,enemy,bearing,rival,gap,visible,action,standing)
{
   if(!enemy.ready || myTank.bulletsFired>=_root.settingsMaxBullets ||
      gap>2.65 || rival>53 || botStillTicks>7 || standing<1.65 || botPocketCommands.length ||
      botDecision=="tip-escape" || botDecision=="return-exit" || botDecision=="wall-exit") { return; }
   var s=_root.SCALE,dx=enemy._x-here.x,dy=enemy._y-here.y;
   var closing=-(dx*botEnemyVX+dy*botEnemyVY)/(gap*s*s);
   if(closing<0.012 && (rival>15 || gap>1.28)) { return; }
   if(enemy.bulletsFired && (gap>1.92 || rival>32 || Math.abs(bearing)<20 ||
      botLane && !botLane.chase || botFieldPlan || botLaneHit(botRays,here,1,22,1.38))) { return; }
   if(gap>1.96 && (Math.abs(bearing)<75 || rival>32 || botRays.length)) { return; }
   if(!visible && gap>1.7 && Math.abs(bearing)<68) { return; }
   var lead=Math.min(10,Math.max(2,(gap-0.3)*9));
   var aim=botDifference(botBearing(dx+lead*botEnemyVX,dy+lead*botEnemyVY),myTank._rotation);
   var turn=Math.abs(aim)<myTank.turnSpeed*0.56 ? 0 : (aim<0 ? -1 : 1);
   if(turn==action.turn && (!action.move || Math.abs(aim)<24 || action.move<0 && Math.abs(aim)>100)) { return; }
   var move=visible && Math.abs(aim)<32 && action.move<0 ? -1 : 0;
   var p=here;
   for(var i=1;i<=15;i++)
   {
      p=botDrivePose(p,move,i*myTank.turnSpeed<=Math.abs(aim)+2 ? turn : 0);
      if(p.blocked || botFieldRoom(p,i)<1.32) { return; }
   }
   return {move:move,turn:turn,fire:false,reason:"rush-track"};
}

// Test the exact muzzle after movement, including a shot that clears
// the wall tip before the two tank centres have line of sight.
function botFastWindow(here,enemy,gap,bearing,action,standing)
{
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   if(botStillTicks>=2 && !enemy.bulletsFired || !slots || botPendingShot || !myTank.triggerReleased || gap>1.68 || Math.abs(bearing)>46 ||
      botLastShot>0 && botTick-botLastShot<(gap<1.1 ? 3 : 6) || slots==1 && gap>1.08) { return; }
   var s=_root.SCALE;
   var fast=botEnemyPaceTrack(enemy,37,1),slow=botEnemyPaceTrack(enemy,37,0.4);
   var high=slots==1 ? 0.725 : slots==2 ? 0.60 : 0.49;
   var follow=myTank.bulletsFired>=2 && botLastShot>0 && botTick-botLastShot<=10;
   var best;
   for(var d=-1;d<=1;d++)
   {
      var same=d==action.turn;
      if(!same && (standing<1.7 || botLane || botFieldPlan || botPocketCommands.length || botDecision=="breakout")) { continue; }
      var p=botDrivePose(here,action.move,d);
      if(p.blocked || botFieldRoom(p,1)<1.10) { continue; }
      if(!same)
      {
         var end=p;
         for(var j=2;j<=14;j++)
         {
            end=botDrivePose(end,action.move,0);
            if(end.blocked || botFieldRoom(end,j)<1.24) { break; }
         }
         if(j<=14) { continue; }
      }
      var line=botProjectedTrail(p,35);
      var a=1,b=1,c=1,eta=99;
      for(var k=1;k<=35;k++)
      {
         var q=line[k];
         if((q.x-line[k-1].x)*p.cos+(q.y-line[k-1].y)*p.sin<0.0374*s) { break; }
         var x=fast[k+2],y=slow[k+2];
         a=Math.min(a,Math.hypot(q.x-x.x,q.y-x.y)/s);
         b=Math.min(b,Math.hypot(q.x-y.x,q.y-y.y)/s);
         c=Math.min(c,Math.hypot(q.x-enemy._x,q.y-enemy._y)/s);
         if(a<0.14 && eta==99) { eta=k; }
      }
      if(botLastShot>0 && botTick-botLastShot<9 && eta>10 && Math.abs(botDifference(p.angle*180/Math.PI+90,botPreviousHeading))<5) { continue; }
      if(eta>26 || a>0.135 || slots<3 && b>0.15) { continue; }
      if(follow && eta>10)
      {
         var spread=botShotSpread(enemy,p,35);
         if(!spread.fresh || eta>=15 && !(spread.fresh&(28|448))) { continue; }
      }
      var score=1-(0.46*a+0.30*Math.min(0.23,b)+0.24*Math.min(0.23,c))/0.23+(same ? 0.025 : 0);
      if(follow && eta>10) { score+=Math.min(0.075,spread.count*0.015); }
      if(score>high)
      {
         high=score;
         best={move:action.move,turn:d,direct:true,fire:true,impact:eta,reason:"fast-window"};
      }
   }
   return best;
}

// Commit only when the neighbouring corridor is contested. The alternative
// of firing into the lip of a pocket often blocks our own only exit.
var botSpawnLeg,botExitMouth;
function botReadSpawnLeg(enemy,p)
{
   var s=_root.SCALE;
   var c=_root.tacticsCell(myMaze,p.x,p.y);
   var exits=_root.tacticsExits(myMaze,c.x,c.y);
   if(exits.length!=1 || botRays.length || myTank.bulletsFired || enemy.bulletsFired ||
      botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
   var e=exits[0],fx=e.x-c.x,fy=e.y-c.y;
   var x=(c.x+0.5)*s,y=(c.y+0.5)*s;
   var side=fx*(enemy._y-y)-fy*(enemy._x-x)>0 ? 1 : -1;
   var ux=-fy*side,uy=fx*side;
   var across=((enemy._x-x)*ux+(enemy._y-y)*uy)/s;
   var depth=((enemy._x-x)*fx+(enemy._y-y)*fy)/s;
   if(across<1.4 || across>3.3 || Math.abs(depth-1)>0.45 ||
      !botSightClear(x+fx*s,y+fy*s,enemy._x,enemy._y)) { return; }
   var heading=botBearing(fx,fy);
   if(Math.abs(botDifference(heading,myTank._rotation))>112) { return; }
   var target=botDifference(botBearing(-ux,-uy),enemy._rotation);
   if(!myTank.ready || !enemy.ready || Math.abs(target)>112 || across/0.0375+Math.abs(target)/enemy.turnSpeed>88) { return; }
   return {x:x,y:y,fx:fx,fy:fy,ux:ux,uy:uy,side:side,heading:heading};
}

function botSpawnDrive(leg,p)
{
   var s=_root.SCALE;
   var depth=((p.x-leg.x)*leg.fx+(p.y-leg.y)*leg.fy)/s;
   var lateral=((p.x-leg.x)*leg.ux+(p.y-leg.y)*leg.uy)/s;
   var angle=botDifference(leg.heading,p.angle*180/Math.PI+90);
   var corner=depth>=(leg.turnAt || 0.315);
   var turn=corner ? leg.side : Math.abs(angle)>myTank.turnSpeed*0.53 ? (angle<0 ? -1 : 1) : 0;
   var move=1;
   if(!corner && Math.abs(angle)>8)
   {
      var radius=myTank.forwardSpeed/s/(myTank.turnSpeed*Math.PI/180);
      var drift=radius*(1-Math.cos(angle*Math.PI/180));
      if(Math.abs(angle)>92 || drift+(angle*leg.side<0 ? lateral : -lateral)>0.138) { move=lateral>-0.108 && Math.abs(angle)>58 ? -1 : 0; }
   }
   var q=botDrivePose(p,move,turn);
   if(q.blocked && turn) { move=0; q=botDrivePose(p,0,turn); }
   if(q.blocked) { return; }
   return {move:move,turn:turn,fire:false,pose:q};
}

// Evaluate complete turns before entering the crossfire. Compare the actual
// step with the conservative lead used by the lane planner. A near miss on
// the tight arc should change the turn point before it forces a retreat.
function botSpawnArc(leg,p,depth)
{
   if(depth<0.25 || depth>=0.72 || !botRays.length) { return; }
   var hostile=0;
   for(var j=0;j<botRays.length;j++) { if(!botRays[j].own) { hostile++; } }
   if(!hostile || leg.incoming==hostile) { return; }
   leg.incoming=hostile;
   var s=_root.SCALE;
   var radius=myTank.forwardSpeed/s/(myTank.turnSpeed*Math.PI/180);
   var wide=Math.max(0.46,Math.min(0.72,1.05-radius));
   var original=leg.turnAt || 0.315;
   var options=[original,wide,(original+wide)*0.5,wide+0.09];
   var best=original,high=-100;
   for(var k=0;k<options.length;k++)
   {
      leg.turnAt=options[k];
      var q=p,room=1.6;
      for(var i=1;i<=28;i++)
      {
         var cmd=botSpawnDrive(leg,q);
         if(!cmd || cmd.move<0) { room=0; break; }
         q=cmd.pose;
         room=Math.min(room,botBendMargin(q,i,true),botFieldRoom(q,i));
         if(room<1.12 || q.cos*leg.ux+q.sin*leg.uy>0.995) { break; }
      }
      if(room<1.12) { continue; }
      if(k==0 && room>=1.22) { return; }
      var across=((q.x-leg.x)*leg.fx+(q.y-leg.y)*leg.fy)/s;
      var score=room-0.38*Math.abs(across-1);
      if(score>high) { high=score; best=leg.turnAt; }
   }
   leg.turnAt=best;
}

function botSpawnOrder(enemy)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || botZones.length || botUnwantedCrates.length || botHasLaserCrate ||
      botTick>65 || _root.tacticsShieldActive(enemy)) { botSpawnLeg=undefined; return; }
   var p=botCurrentPose(),s=_root.SCALE;
   if(botSpawnLeg==undefined && botTick<=5) { botSpawnLeg=botReadSpawnLeg(enemy,p); }
   var leg=botSpawnLeg;
   if(!leg) { return; }
   var depth=((p.x-leg.x)*leg.fx+(p.y-leg.y)*leg.fy)/s;
   var diff=botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),myTank._rotation);
   var gap=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
   if(depth>1.03 || depth>0.68 && Math.abs(diff)<9 || gap<0.55)
   {
      botSpawnLeg=undefined;
      return;
   }
   if(depth>=0.36) { botExitMouth=leg; }
   botSpawnArc(leg,p,depth);
   var cmd=botSpawnDrive(leg,p);
   // A projectile leaving our barrel overlaps the padded hull, but a
   // returning bank is unsafe. Inspect its actual path before committing.
   var outgoing=false;
   if(botRays.length==1 && botRays[0].own && botTick-botLastShot<=18)
   {
      var ray=botRays[0];
      outgoing=true;
      for(var h=0;h<=12;h++)
      {
         var b=ray.points[ray.offset+h];
         if(!b || b.vx*leg.ux+b.vy*leg.uy<0.003*s || b.vx*leg.fx+b.vy*leg.fy<0)
         {
            outgoing=false;
            break;
         }
      }
   }
   if(!cmd || !outgoing && botFieldRoom(cmd.pose,1)<1.15) { botSpawnLeg=undefined; return; }
   var ahead=cmd.pose;
   for(var i=2;i<=10 && botRays.length && !outgoing;i++)
   {
      var step=botSpawnDrive(leg,ahead);
      if(!step) { break; }
      if(botFieldRoom(step.pose,i)<1.12) { botSpawnLeg=undefined; return; }
      ahead=step.pose;
   }
   if(myTank.triggerReleased && !botPendingShot && myTank.bulletsFired<2 &&
      (botLastShot<=0 || botTick-botLastShot>=9))
   {
      var shot=botContactShot(cmd.pose,enemy,gap,4);
      if(shot && shot.quality>0.29 && shot.eta<=30)
      {
         cmd.fire=cmd.direct=true;
         cmd.impact=shot.eta;
      }
   }
   if(!myTank.bulletsFired && !cmd.fire && !botPendingShot && myTank.triggerReleased && depth<0.38)
   {
      var q=cmd.pose;
      var u=q.cos*leg.ux+q.sin*leg.uy;
      var f=q.cos*leg.fx+q.sin*leg.fy;
      if(u>0.45 && f>0.58)
      {
         var trail=botProjectedTrail(q,65);
         var screen=1,aim=1;
         var along=((enemy._x-leg.x)*leg.ux+(enemy._y-leg.y)*leg.uy)/s;
         for(var j=1;j<=65;j++)
         {
            var b=trail[j];
            var x=((b.x-leg.x)*leg.ux+(b.y-leg.y)*leg.uy)/s;
            var y=((b.x-leg.x)*leg.fx+(b.y-leg.y)*leg.fy)/s;
            if(j<=22 && ((b.x-trail[j-1].x)*leg.ux+(b.y-trail[j-1].y)*leg.uy)<0.001*s) { break; }
            if(x>0.68 && x<along+0.20)
            {
               screen=Math.min(screen,Math.hypot(x-1.05,y-0.90));
               aim=Math.min(aim,Math.hypot(x-along,y-1));
            }
         }
         if(screen<0.20 || aim<0.125) { cmd.fire=true; cmd.direct=true; }
      }
   }
   return cmd;
}
// Score the endpoint only after the path passed the full ricochet check.
// Prefer a forward dodge to giving the opponent the mouth of the corridor.
function botExitPenalty(p)
{
   var e=botExitMouth;
   if(!e || botTick>88) { return 0; }
   var d=((p.x-e.x)*e.fx+(p.y-e.y)*e.fy)/_root.SCALE;
   return Math.min(34,Math.max(0,0.91-d)*74);
}



// Compare arrival distances separately: a tank that brakes meets the
// round later than one driving straight at the muzzle.
function botClosingShot(p,enemy,gap)
{
   var s=_root.SCALE;
   if(p.blocked || gap>2.35 || gap<0.85 || botRunTicks<4 ||
      botLastShot>0 && botTick-botLastShot<12 || !myTank.triggerReleased ||
      botPendingShot || !myTank.ready) { return; }
   var dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
   var closing=-(dx*botEnemyVX+dy*botEnemyVY)/(gap*s);
   if(closing<0.022 || dx*p.cos+dy*p.sin<0 || Math.abs(dx*p.sin-dy*p.cos)>0.17) { return; }
   var line=botProjectedTrail(p,58);
   var moving=botEnemyPaceTrack(enemy,60,1);
   var a=1,b=1,eta;
   for(var k=1;k<=58;k++)
   {
      var q=line[k];
      if((q.x-line[k-1].x)*p.cos+(q.y-line[k-1].y)*p.sin<0.0374*s) { break; }
      var r=moving[k+1];
      var miss=Math.hypot(q.x-r.x,q.y-r.y)/s;
      if(miss<a) { a=miss;eta=k; }
      b=Math.min(b,Math.hypot(q.x-enemy._x,q.y-enemy._y)/s);
   }
   if(a<0.105 && b<0.125 && eta<=29) { return eta; }
}

// Don't let a dodge carry us across the lip of a corner before the barrel
// can engage. Check the stationary pivot and a backing arc against live rays.
function botFaceCorner(here,enemy,gap,bearing,rival,visible,action)
{
   if(botFieldPlan || botLane && !botLane.chase || botPocketCommands.length || gap>1.40 || !enemy.ready || rival>42 || Math.abs(bearing)<12 ||
      botDecision=="tip-escape" || botDecision=="return-exit" ||
      myTank.bulletsFired>=_root.settingsMaxBullets || botLaneHit(botRays,here,1,34,1.36)) { return; }
   var s=_root.SCALE;
   var x=enemy._x-here.x,y=enemy._y-here.y;
   var closing=-(x*botEnemyVX+y*botEnemyVY)/(gap*s*s);
   if(!visible && (gap>1.38 || closing< -0.009)) { return; }
   if(visible && (Math.abs(bearing)<Math.max(27,rival+12) || gap>1.3 && rival>23)) { return; }
   var lead=Math.min(9,Math.max(1,(gap-0.42)*10));
   var aim=botDifference(botBearing(x+lead*botEnemyVX,y+lead*botEnemyVY),myTank._rotation);
   var turn=aim<0 ? -1 : 1;
   if(action.turn==turn && action.move<=0 && Math.abs(aim)<84) { return; }
   var steps=Math.min(16,Math.max(5,Math.round(Math.abs(aim)/myTank.turnSpeed)));
   var best,high=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      var p=here,margin=1.6;
      for(var i=1;i<=steps;i++)
      {
         p=botDrivePose(p,move,turn);
         if(p.blocked) { break; }
         margin=Math.min(margin,botBendMargin(p,i,true),botFieldRoom(p,i));
         if(margin<1.15) { break; }
      }
      if(i<=steps || botLaneHit(botRays,p,steps+1,steps+18,1.31)) { continue; }
      var dx=enemy._x-p.x,dy=enemy._y-p.y;
      var range=Math.hypot(dx,dy)/s;
      var angle=Math.abs(botDifference(botBearing(dx,dy),p.angle*180/Math.PI+90));
      var threat=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation));
      var exposed=botSightClear(p.x,p.y,enemy._x,enemy._y);
      var score=margin-angle*0.035-Math.max(0,gap-range)*3;
      if(exposed && angle>14 && threat<21) { score-=1.3; }
      if(exposed && angle<9) { score+=0.5; }
      if(!visible && !exposed && move<0) { score-=0.65; }
      if(range<0.56) { score-=2; }
      if(score>high) { high=score;best={move:move,turn:turn,fire:false,reason:"cover-turn"}; }
   }
   return best;
}

// Check the final muzzle direction, including turn and translation. Do
// not spend a close shot on the outer edge while turning toward center.
function botRimShot(enemy,cmd)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      !enemy.ready || enemy.bulletsFired || botStillTicks>=14) { return false; }
   var s=_root.SCALE;
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   var dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
   var gap=Math.hypot(dx,dy);
   if(myTank.bulletsFired && Math.abs(dx*p.sin-dy*p.cos)>0.6 && gap>2.45 && botLastOrigin && botTick-botLastShot<28 &&
      Math.abs(botDifference(myTank._rotation+cmd.turn*myTank.turnSpeed,botPreviousHeading))<5 &&
      Math.hypot(p.x-botLastOrigin.x,p.y-botLastOrigin.y)<0.35*s) { return true; }
   if(gap>1.4 && myTank.bulletsFired>=2 && botRunTicks<5 && !botSightClear(p.x,p.y,enemy._x,enemy._y) && !(cmd.impact<35)) { return true; }
   // Do not project a fast target through the end of a corridor for
   // a long bank. Demand a body intercept before the next turn.
   if(!myTank.bulletsFired && gap<3.1 && gap>2.2 && botRunTicks>10 &&
      !botSightClear(p.x,p.y,enemy._x,enemy._y) && !(cmd.impact<58))
   {
      var path=botProjectedTrail(p,76);
      var coast=botEnemyPaceTrack(enemy,78,1);
      for(var k=1;k<=76;k++)
      {
         if(Math.hypot(path[k].x-coast[k+1].x,path[k].y-coast[k+1].y)<0.135*s) { return false; }
      }
      return true;
   }
   if(gap<0.52 || gap>1.22 || !cmd.turn || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return false; }
   var cross=Math.abs(dx*p.sin-dy*p.cos);
   if(cross<0.14 || dx*p.cos+dy*p.sin<0) { return false; }
   var line=botProjectedTrail(p,30),track=botEnemyPaceTrack(enemy,32,1);
   for(var i=1;i<=30;i++)
   {
      var q=line[i],r=track[i+1];
      if(Math.hypot(q.x-r.x,q.y-r.y)<s*0.13) { return false; }
   }
   var next=botDrivePose(p,0,cmd.turn);
   return !next.blocked && Math.abs(dx*next.sin-dy*next.cos)<cross-0.012;
}


// A wall between centres need not block a shot around the tip or
// a short bank. Check the actual muzzle before committing to the exit.
function botBlindCorner(here,enemy,action,bearing,gap)
{
   var s=_root.SCALE;
   var safe=!botLaneHit(botRays,here,1,24,1.3);
   var step=botDrivePose(here,action.move,action.turn);
   var lead=botEnemyPaceTrack(enemy,70,1);
   var limit=safe ? 17 : 0;
   if(safe && gap<1.15 && botLane && botLane.chase) { limit=6; }
   
   var left=here,right=here;
   for(var k=0;k<=limit;k++)
   {
      if(k) { left=botDrivePose(left,0,-1);right=botDrivePose(right,0,1); }
      for(var side=0;side<(k || safe ? 2 : 1);side++)
      {
         var p=k ? (side ? left : right) : (side ? here : step);
         if(p.blocked || botFieldRoom(p,k+1)<1.15) { continue; }
         var path=botProjectedTrail(p,68);
         if(_root.tacticsEdge(path[0].x,path[0].y)) { continue; }
         for(var i=1;i<=68;i++)
         {
            var q=path[i];
            if(Math.hypot(q.x-p.x,q.y-p.y)<0.275*s) { break; }
            var miss=Math.hypot(q.x-enemy._x,q.y-enemy._y)/s;
            var r=lead[Math.min(69,i+k)];
            if(miss>0.128 || botRunTicks>=5 && Math.hypot(q.x-r.x,q.y-r.y)>0.32*s) { continue; }
            if(!k)
            {
               var shot={move:side ? 0 : action.move,turn:side ? 0 : action.turn,fire:true,impact:i,reason:"corner-bank"};
               if(botBankWindow(enemy,shot)) { return shot; }
               break;
            }
            if(botBendMargin(side ? botDrivePose(here,0,-1) : botDrivePose(here,0,1),1,true)<1.25) { break; }
            return {move:0,turn:side ? -1 : 1,fire:false,reason:"bank-turn"};
         }
      }
   }
   // Keep cover if the next leg would cross a loaded gun while still
   // aiming at the wall. Never brake in the path of a live projectile.
   if(!safe || gap>1.38 || !action.move || Math.abs(bearing)<24 || botDecision=="escape") { return; }
   var test=here;
   for(var f=1;f<=12;f++)
   {
      test=botDrivePose(test,action.move,f<4 ? action.turn : 0);
      if(test.blocked) { break; }
      var dx=enemy._x-test.x,dy=enemy._y-test.y;
      if(!botSightClear(test.x,test.y,enemy._x,enemy._y)) { continue; }
      if(Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation))>48 ||
         Math.abs(botDifference(botBearing(dx,dy),test.angle*180/Math.PI+90))<26) { break; }
      var steer=bearing>0 ? 1 : -1;
      var pose=botDrivePose(here,0,steer);
      if(!pose.blocked && botFieldRoom(pose,1)>1.35 && botBendMargin(pose,1,true)>1.35)
      {
         return {move:0,turn:steer,fire:false,reason:"guard-corner"};
      }
      break;
   }
}

// A gun facing away from a contested lane needs time to swing.
// Use an open side exit if the opponent can sweep the lane first.
var botOpeningCrossing;
function botEarlyCrossing(enemy)
{
   if(botTick>82 || !enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || botHasLaserCrate || botZones.length || myTank.bulletsFired) { botOpeningCrossing=undefined; return; }
   if(!botOpeningCrossing && botTick>5) { return; }
   var p=botCurrentPose(),s=_root.SCALE;
   var dx=(enemy._x-p.x)/s,dy=(enemy._y-p.y)/s;
   var distance=Math.hypot(dx,dy);
   if(!botOpeningCrossing)
   {
      var aim=Math.abs(botDifference(botBearing(dx,dy),myTank._rotation));
      var rival=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation));
      if(distance<2.7 || distance>5.5 || aim<135 || aim-rival<42 || !enemy.ready) { return; }
      var cell=_root.tacticsCell(myMaze,p.x,p.y);
      var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
      if(exits.length!=2 || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
      for(var i=0;i<exits.length;i++)
      {
         var fx=exits[i].x-cell.x,fy=exits[i].y-cell.y;
         if(Math.abs(dx*fx+dy*fy)>distance*0.45) { continue; }
         if(_root.tacticsExits(myMaze,exits[i].x,exits[i].y).length<2) { continue; }
         botOpeningCrossing={x:p.x,y:p.y,fx:fx,fy:fy,heading:botBearing(fx,fy),until:0.94};
         // Continue behind the side wall to the next firing lane when it is open.
         var beyond=_root.tacticsExits(myMaze,exits[i].x,exits[i].y);
         for(var j=0;j<beyond.length;j++)
         {
            if(beyond[j].x==cell.x+2*fx && beyond[j].y==cell.y+2*fy &&
               !botSightClear(p.x+fx*s,p.y+fy*s,enemy._x,enemy._y)) { botOpeningCrossing.until=1.74; }
         }
         break;
      }
   }
   var leg=botOpeningCrossing;
   if(!leg) { return; }
   var depth=((p.x-leg.x)*leg.fx+(p.y-leg.y)*leg.fy)/s;
   if(depth>leg.until || distance<2 || myTank.hitSomething) { botOpeningCrossing=undefined; return; }
   var first;
   for(var t=1;t<=12;t++)
   {
      var err=botDifference(leg.heading,p.angle*180/Math.PI+90);
      var turn=Math.abs(err)>myTank.turnSpeed*0.51 ? (err<0 ? -1 : 1) : 0;
      var offset=((p.x-leg.x)*leg.fy-(p.y-leg.y)*leg.fx)/s;
      var move=Math.abs(err)<45 ? 1 : Math.abs(err)>70 && Math.abs(offset)<0.09 ? -1 : 0;
      var next=botDrivePose(p,move,turn);
      if(next.blocked && turn) { move=0; next=botDrivePose(p,0,turn); }
      if(next.blocked || botFieldRoom(next,t)<1.35 || botManeuverMargin(botTips,t+1,next)<1.25)
      { botOpeningCrossing=undefined; return; }
      if(t==1) { first={move:move,turn:turn,fire:false}; }
      p=next;
   }
   return first;
}

// A movement order may brake, but should not give up a close firing angle.
function botMaintainBearing(enemy,cmd)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || botPocketCommands.length || botLane ||
      (botDecision!="relocate" && botDecision!="avoid-counter" && botDecision!="align" && botDecision!="field-escape")) { return cmd; }
   var p=botCurrentPose(),dx=enemy._x-p.x,dy=enemy._y-p.y,s=_root.SCALE;
   if(dx*dx+dy*dy>1.55*1.55*s*s || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return cmd; }
   var angle=botDifference(botBearing(dx,dy),myTank._rotation);
   var turn=Math.abs(angle)<myTank.turnSpeed*0.52 ? 0 : (angle<0 ? -1 : 1);
   var drive=cmd.move;
   if(myTank.bulletsFired>=_root.settingsMaxBullets && drive*(dx*p.cos+dy*p.sin)>0) { drive=0; }
   if(turn==cmd.turn && drive==cmd.move) { return cmd; }
   // A field route owns translation. Recheck the remaining segment with a
   // corrected first turn, preserving the entire escape if still feasible.
   if(botDecision=="field-escape" && (cmd.move || cmd.turn))
   {
      if(!botFieldPlan || !botFieldPlan.path.length || Math.abs(angle)<12 ||
         Math.abs(angle)>110 || cmd.turn==turn) { return cmd; }
      var q=botDrivePose(p,cmd.move,turn);
      if(q.blocked || botFieldRoom(q,1)<1.18) { return cmd; }
      var path=botFieldPlan.path;
      for(var j=0;j<path.length;j++)
      {
         q=botDrivePose(q,path[j].move,path[j].turn);
         if(q.blocked || botFieldRoom(q,j+2)<1.12 || botManeuverMargin(botTips,j+2,q)<1.12) { return cmd; }
      }
      botDecision="track-exit";
      return {move:cmd.move,turn:turn,fire:false};
   }
   // Check braking and a short reverse as well as the original drive.
   // A wall can block a long sweep even when a short counterturn is safe.
   var best=cmd,score=-Infinity;
   for(var i=0;i<10;i++)
   {
      var m=i==0 ? cmd.move : (i==1 ? drive : (i%2 ? -1 : 0));
      var steer=i==0 ? cmd.turn : (i<8 ? turn : 0);
      var travel=i<4 ? 5 : (i<6 ? 2 : 1);
      var pivot=i<6 ? 3 : 1;
      var q=p,margin=1.6;
      for(var t=1;t<=16;t++)
      {
         q=botDrivePose(q,t<=travel ? m : 0,t<=pivot ? steer : 0);
         if(q.blocked) { break; }
         margin=Math.min(margin,botFieldRoom(q,t),botManeuverMargin(botTips,t+1,q));
         if(margin<1.01 && margin-3<=score) { break; }
      }
      if(t<=16) { continue; }
      var residual=Math.abs(botDifference(botBearing(enemy._x-q.x,enemy._y-q.y),q.angle*180/Math.PI+90));
      // Always prefer a collision-free route. If every tested route is
      // threatened, retain the largest worst-case clearance.
      var value=margin<1.01 ? margin-3 : margin-Math.min(90,residual)*0.012-(m!=drive ? 0.05 : 0);
      if(value>score) { score=value; best={move:m,turn:steer,fire:false}; }
   }
   if(best.move!=cmd.move || best.turn!=cmd.turn)
   {
      botDecision="track-contact";
      return best;
   }
   return cmd;
}

// Cut each edge leaving a junction. A small component that cannot get
// back around the cut is a pocket, even when it forks or contains a loop.
// Ignore large rooms. Cache once per maze, outside the search.

function botMapPockets()
{
   var h=myMaze[0].length,n=h*myMaze.length,adj=[],zones=[];
   for(var id=0;id<n;id++)
   {
      var list=_root.tacticsExits(myMaze,Math.floor(id/h),id%h);
      adj[id]=[];
      for(var i=0;i<list.length;i++) { adj[id].push(list[i].x*h+list[i].y); }
   }
   for(var gate=0;gate<n;gate++)
   {
      if(adj[gate].length<3) { continue; }
      for(var j=0;j<adj[gate].length;j++)
      {
         var entry=adj[gate][j],queue=[entry],dist=[];
         dist[entry]=1;
         for(var head=0;head<queue.length && queue.length<=10 && !dist[gate];head++)
         {
            var u=queue[head];
            for(var k=0;k<adj[u].length;k++)
            {
               var v=adj[u][k];
               if(u==entry && v==gate || dist[v]) { continue; }
               dist[v]=dist[u]+1;queue.push(v);
            }
         }
         if(dist[gate] || queue.length>10 || queue.length*2>=n) { continue; }
         for(var z=0;z<queue.length;z++)
         {
            var cell=queue[z];
            if(!zones[cell] || zones[cell].size<queue.length)
            { zones[cell]={depth:dist[cell],size:queue.length,inside:dist}; }
         }
      }
   }
   return {maze:myMaze,zones:zones};
}
// Penalize losing an exit, never the act of returning through it.
// A trapped opponent remains a valid target for pursuit.
function botPocketCost(enemy,x,y)
{
   if(!_root.sameFrame || !enemy.alive) { return 0; }
   if(!botPocketMap || botPocketMap.maze!=myMaze) { botPocketMap=botMapPockets(); }
   var h=myMaze[0].length,s=_root.SCALE;
   var zone=botPocketMap.zones[Math.floor(x/s)*h+Math.floor(y/s)];
   if(!zone || zone.inside[Math.floor(enemy._x/s)*h+Math.floor(enemy._y/s)]) { return 0; }
   var before=zone.inside[Math.floor(myTank._x/s)*h+Math.floor(myTank._y/s)] || 0;
   if(before>=zone.depth) { return 0; }
   return (before ? 0.45 : 1)+0.16*Math.min(3,zone.depth-1);
}

// Mark each blind branch from its tip up to, but excluding, a junction.
// Ordinary through corridors and rooms with multiple ways out stay neutral.
function botBlindBranches()
{
   var width=myMaze.length,height=myMaze[0].length;
   var map=[];
   for(var x=0;x<width;x++)
   {
      for(var y=0;y<height;y++)
      {
         var ways=_root.tacticsExits(myMaze,x,y);
         if(ways.length!=1) { continue; }
         var cells=[{x:x,y:y}],last=cells[0],at=ways[0];
         while(cells.length<=width*height)
         {
            ways=_root.tacticsExits(myMaze,at.x,at.y);
            if(ways.length!=2) { break; }
            var step=ways[0].x==last.x && ways[0].y==last.y ? ways[1] : ways[0];
            last=at;cells.push(at);at=step;
         }
         if(ways.length<3) { continue; }
         var outer;
         for(var i=cells.length-1;i>=0;i--)
         {
            var cell=cells[i];
            outer={x:cell.x,y:cell.y,dx:at.x-cell.x,dy:at.y-cell.y,parent:outer,depth:cells.length-i};
            map[cell.x*height+cell.y]=outer;
            at=cell;
         }
         outer=undefined;
      }
   }
   return map;
}

// A projectile bouncing across a narrow corridor can drift through its
// entire width. Count separate crossings, not samples on the same pass.
// Cache by cell for this observation only. Shielded and expired rays are
// already excluded by botWatchRays.
function botGateSweep(gate)
{
   if(gate.frame==botTick) { return gate.risk; }
   gate.frame=botTick;
   var s=_root.SCALE,cx=(gate.x+0.5)*s,cy=(gate.y+0.5)*s;
   var high=0;
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j],last=0,first=0,count=0,outer=-1;
      var stop=Math.min(r.end,r.offset+360);
      for(var k=Math.max(r.offset+1,r.start);k<=stop;k+=3)
      {
         var p=r.points[k],x=(p.x-cx)/s,y=(p.y-cy)/s;
         var along=x*gate.dx+y*gate.dy;
         if(along< -0.51 || along>0.65 || Math.abs(x*gate.dy-y*gate.dx)>0.14) { continue; }
         var across=p.vx*gate.dy-p.vy*gate.dx;
         if(Math.abs(across)<Math.abs(p.vx*gate.dx+p.vy*gate.dy)) { continue; }
         if(last && k-last<12) { continue; }
         last=k;
         if(!count) { first=k-r.offset;outer=along; }
         count++;
         if(count>=2)
         {
            var inward=outer-along;
            var sweep=inward>0.05 ? 1 : 0.55;
            high=Math.max(high,sweep*Math.min(1,count/3)*(1-0.45*first/360));
         }
      }
   }
   gate.risk=high;
   return high;
}

function botBlindRisk(x,y)
{
   if(!_root.sameFrame || !botRays || !botRays.length) { return 0; }
   if(!botBlindMap) { botBlindMap=botBlindBranches(); }
   var s=_root.SCALE,ix=Math.floor(x/s),iy=Math.floor(y/s);
   if(ix<0 || iy<0 || ix>=myMaze.length || iy>=myMaze[0].length) { return 0; }
   var gate=botBlindMap[ix*myMaze[0].length+iy],risk=0;
   if(!gate) { return 0; }
   var depth=gate.depth;
   while(gate)
   {
      risk=Math.max(risk,botGateSweep(gate));
      gate=gate.parent;
   }
   return risk*(1+0.12*Math.min(3,depth-1));
}
// Ordinary shells move at full precision. Ruffle converts the sprite
// position to twips for each of the three wall tests, including both axes.
function botBallWall(x,y,s)
{
   return botTipWall(Math.floor(x*20)/20,Math.floor(y*20)/20,s);
}
function botBallAdvance(p,steps)
{
   if(!_root.sameFrame) { _root.tacticsAdvanceProjectile(p,steps);return; }
   var s=_root.SCALE;
   var x=p.x,y=p.y,u=p.vx,v=p.vy;
   var pad=Math.floor(s/16)+1.1;
   if(Math.abs(x-Math.round(x/s)*s)>pad+Math.abs(u*steps) &&
      Math.abs(y-Math.round(y/s)*s)>pad+Math.abs(v*steps))
   { p.x+=u*steps;p.y+=v*steps;return; }
   for(var i=0;i<steps;i++)
   {
      if(botBallWall(x+u,y+v,s))
      {
         var a=botBallWall(x-u,y+v,s),b=botBallWall(x+u,y-v,s);
         if(!a || b) { u=-u; }
         if(!b || a) { v=-v; }
      }
      x+=u;y+=v;
   }
   p.x=x;p.y=y;p.vx=u;p.vy=v;
}

// When all projectiles are ordinary rounds, use the observed lifetime
// traces for short evasions too. Preserve the unarmed muzzle interval.
function botBallTracks(paths)
{
   if(!_root.sameFrame || !botRays.length || paths.length!=botRays.length) { return paths; }
   var result=[];
   for(var i=0;i<botRays.length;i++)
   {
      var ray=botRays[i];
      var first=ray.offset;
      if(!paths[i].flatShot || paths[i].burstOwner || Math.abs(paths[i][0].x-ray.points[first].x)>0.07 ||
         Math.abs(paths[i][0].y-ray.points[first].y)>0.07) { return paths; }
      var last=Math.min(ray.end,first+paths[i].length-1);
      var track=ray.points.slice(first,last+1);
      track.flatShot=true;
      for(var j=0;j<track.length && (j==0 || first+j<ray.start);j++)
      {
         var q=track[j];
         track[j]={x:q.x,y:q.y,vx:q.vx,vy:q.vy,armed:j ? first+j>=ray.start : paths[i][0].armed};
      }
      result.push(track);
   }
   return result;
}

// Recheck banks from the final muzzle. The alternate wall envelope is
// significant only if it can change a hit. A parked opponent may start
// driving in either direction before a long reflection arrives.
function botBankWindow(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.alive || myTank.currentWeapon!="bullet" || cmd.closeShot || cmd.direct) { return true; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var end=Math.min(140,Math.ceil(cmd.impact>0 ? cmd.impact+8 : 120));
   var steps=_root.BULLETHITCHECKINTERVALS;
   var speed=s*_root.BULLETSPEED/(50*steps);
   var muzzle=4.5*s/16;
   var a={x:p.x+p.cos*muzzle,y:p.y+p.sin*muzzle,vx:p.cos*speed,vy:p.sin*speed};
   var b={x:a.x,y:a.y,vx:a.vx,vy:a.vy};
   var bounced=false,alt=false,hit=0,other=false;
   var track=botEnemyTrack(enemy,end+1);
   for(var t=1;t<=end;t++)
   {
      var vx=a.vx,vy=a.vy;
      botBallAdvance(a,steps);
      _root.tacticsAdvanceProjectile(b,steps);
      if(a.vx!=vx || a.vy!=vy) { bounced=true; }
      if(a.vx!=b.vx || a.vy!=b.vy) { alt=true; }
      var q=track[t];
      if(Math.abs(a.x-q.x)<0.26*s && Math.abs(a.y-q.y)<0.26*s &&
         Math.hypot(a.x-q.x,a.y-q.y)<0.22*s && !hit)
      {
         if(!bounced) { return true; }
         hit=t;
      }
      if(Math.abs(b.x-q.x)<0.23*s && Math.abs(b.y-q.y)<0.23*s &&
         Math.hypot(b.x-q.x,b.y-q.y)<0.22*s) { other=true; }
      if(hit && t>=hit+3) { break; }
   }
   if(!bounced) { return true; }
   if(cmd.split && !alt) { return true; }
   if(!hit || (alt && !other && (cmd.move || hit>24))) { return false; }
   if(hit>35 && botStillTicks>=3 && enemy.currentWeapon=="bullet")
   {
      var angle=(enemy._rotation-90)*Math.PI/180;

      var mobile=0;
      for(var sign=-1;sign<=1;sign+=2)
      {
         var v=sign>0 ? enemy.forwardSpeed : -enemy.backUpSpeed;
         var x=enemy._x,y=enemy._y;
         for(var k=1;k<=Math.min(22,hit-5);k++)
         {
            x+=v*Math.cos(angle);y+=v*Math.sin(angle);
            if(botPoseBlocked(x,y,Math.cos(angle),Math.sin(angle))) { break; }
            if(Math.hypot(x-enemy._x,y-enemy._y)>0.36*s) { mobile++;break; }
         }
      }
      // With one exit blocked, a settled target is safer to shoot at
      // than an open target which has only just stopped.
      if(mobile && (mobile==2 || botStillTicks<14) && (myTank.bulletsFired>=2 || botStillTicks<12))
      {
         var opts=botOpenExits(enemy,hit+2);
         if(opts && botPair(p,opts,hit+2,1).coverage<0.4)
         {
            // Recheck with an inset oriented hull on the same candidate paths.
            var trail=botProjectedTrail(p,hit+1),weight=0,covered=0;
            for(var j=0;j<opts.length;j++)
            {
               var path=opts[j];
               weight+=path.value;
               for(var step=1;step<=hit+1;step++)
               {
                  var pose=path[step+1],dx=trail[step].x-pose.x,dy=trail[step].y-pose.y;
                  if(Math.abs(dx*pose.cos+dy*pose.sin)<0.22*s &&
                     Math.abs(dx*pose.sin-dy*pose.cos)<0.16*s)
                  {
                     covered+=path.value;
                     break;
                  }
               }
            }
            // Grazing hits become less reliable with flight time and a low
            // reserve. Require additional support from the movement branches.
            var confidence=0.4+Math.min(0.18,Math.max(0,hit-48)*0.004)+0.055*Math.max(0,myTank.bulletsFired-1);
            if(weight<=0 || covered/weight<confidence) { return false; }
         }
      }
   }
   return true;
}

// Check the muzzle on the exact escape command. Never alter the route
// to fire and never use the last slot for a marginal moving intercept.
function botEscapeReply(enemy,cmd)
{
   if(!_root.sameFrame || !myTank.ready || !myTank.triggerReleased || botPendingShot ||
      myTank.bulletsFired>=_root.settingsMaxBullets-1 || botTick-botLastShot<8 ||
      _root.tacticsShieldActive(enemy) || botRays.length<2) { return; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   var dx=enemy._x-p.x,dy=enemy._y-p.y,s=_root.SCALE;
   var gap=Math.hypot(dx,dy)/s;
   if(p.blocked || gap>2.05 || gap<0.45 || dx*p.cos+dy*p.sin<=0 ||
      Math.abs(dx*p.sin-dy*p.cos)>0.32*s || botFieldRoom(p,1)<1.2 ||
      botManeuverMargin(botTips,2,p)<1.2 || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
   var shot={move:cmd.move,turn:cmd.turn,fire:true,direct:true,impact:Math.ceil((gap-0.28)*50/_root.BULLETSPEED)};
   if(botConfirmShot(enemy,shot) && !botImmediateReturn(enemy,shot)) { return shot; }
}

// If the first evasive leg runs into a second crossing, compare a
// short steering arc with a braking tail. Never displace a safe plan.
function botCounterArc(enemy,base)
{
   if(!_root.sameFrame || !myTank.ready || !base.move || botLane || botFieldPlan || botBreakout ||
      botPocketCommands.length || botManeuver.length || botZones.length || botUnwantedCrates.length ||
      botRays.length<2 || botRays.length!=botWideTracks.length) { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=enemy._x-here.x,dy=enemy._y-here.y;
   if(Math.hypot(dx,dy)>2.3*s || !botLaneHit(botRays,here,1,32,1.4)) { return; }
   var face=botDifference(botBearing(dx,dy),myTank._rotation);
   if(Math.abs(face)<24 && botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var best,high=-Infinity;
   for(var n=-1;n<9;n++)
   {
      var move=n<0 ? base.move : Math.floor(n/3)-1;
      var turn=n<0 ? base.turn : n%3-1;
      var p=here,low=1.6;
      for(var t=1;t<=22;t++)
      {
         p=botDrivePose(p,t<=9 ? move : 0,t<=5 ? turn : 0);
         if(p.blocked || !botLaneSafe(p,t)) { break; }
         low=Math.min(low,botFieldRoom(p,t),botManeuverMargin(botTips,t+1,p));
         if(low<1.12) { break; }
      }
      if(t<=22) { continue; }
      if(n<0) { return; }
      var yaw=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
      var value=low-0.007*yaw-botBlindRisk(p.x,p.y)-0.25*botEdgeCost(p);
      if(value>high && yaw<=Math.abs(face)+3)
      {
         best={move:move,turn:turn,fire:false};high=value;
      }
   }
   return best;
}

// The game publishes the last applied mask, even when a worker reply missed
// its window. Reconcile control history before choosing the next action.
function botObserveDrive()
{
   botMissedDrive=undefined;
   var prev=botSentDrive;
   botSentDrive=undefined;
   if(!prev || !_root.sameFrame || _root.appliedDrive==undefined) { return; }
   var actual=_root.appliedDrive;
   var m=(actual&1 ? 1 : 0)-(actual&2 ? 1 : 0);
   var t=(actual&8 ? 1 : 0)-(actual&4 ? 1 : 0);
   var gap=botTick-prev.tick;
   if(gap==1 && m==prev.move && t==prev.turn) { return; }
   botAppliedMove=m || prev.oldMove;
   botAppliedTurn=t || prev.oldTurn;
   botMovedAt=m ? botTick-1 : prev.moved;
   botTurnedAt=t ? botTick-1 : prev.turned;
   botReverseRun=prev.reverse;
   if(m<0) { botReverseRun=Math.min(80,botReverseRun+1); }
   if(m>0) { botReverseRun=Math.max(0,botReverseRun-3); }
   if(!m) { botReverseRun=Math.max(0,botReverseRun-gap); }
   if(_root.bulletReceipt==prev.tick) { botReverseRun=0; }
   // Rejoin a missed steering prefix only if the observed pose still
   // matches its origin. The shot itself must always be recomputed.
   var corner=botCornerPlan;
   if(corner && gap==1 && corner.tick==prev.tick && corner.last && !m && !t &&
      corner.last.move==prev.move && corner.last.turn==prev.turn && !corner.last.fire &&
      Math.hypot(myTank._x-corner.ox,myTank._y-corner.oy)<0.01*_root.SCALE &&
      Math.abs(botDifference(myTank._rotation,corner.oa))<0.5)
   {
      corner.path.unshift(corner.last);corner.last=undefined;
   }
   else { botCornerPlan=undefined; }
   botCommit=botShotPlan=undefined;
   if(gap==1 && prev.weapon==myTank.currentWeapon && prev.weapon=="bullet")
   {
      botMissedDrive={move:prev.move,turn:prev.turn,fire:false};
   }
}

// Check the remaining trajectory against the observed world, never repeat
// a stale trigger. Try a missing steering step or join a later safe segment.
function botReconnectPath(here,plan,enemy,standing)
{
   if(!plan || !plan.path.length || plan.tick!=botTick-1 || !botMissedDrive ||
      botTips.length || botZones.length || botUnwantedCrates.length ||
      botRays.length!=botWideTracks.length) { return; }
   var path=plan.path;
   if(botBreakClear(here,path)) { return; }
   var steps=[botMissedDrive,{move:0,turn:0,fire:false}];
   for(var i=0;i<steps.length;i++)
   {
      for(var skip=0;skip<=2 && skip<path.length;skip++)
      {
         var test=[steps[i]].concat(path.slice(skip));
         if(test.length>=8 && botBreakClear(here,test) &&
            botGuardCrates(enemy,test[0],standing,true)==test[0])
         {
            plan.path=test;
            return;
         }
      }
   }
}

// Risk from the next possible shot, independent of how much closer we
// will get. A nearly stationary target beside a loaded gun is still exposed.
function botDuelExposure(pose,enemy,t)
{
   if(!enemy.ready || !enemy.alive || enemy.currentWeapon!="bullet") { return 0; }
   var s=_root.SCALE;
   var dt=Math.min(10,t);
   var x=enemy._x+dt*botEnemyVX,y=enemy._y+dt*botEnemyVY;
   var dx=x-pose.x,dy=y-pose.y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap>1.72) { return 0; }
   var aim=Math.abs(botDifference(botBearing(dx,dy),pose.angle*180/Math.PI+90));
   var gun=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation));
   var delay=Math.max(0,gun/enemy.turnSpeed-dt);
   var loss=(myTank.ready ? aim/myTank.turnSpeed : 22)-delay;
   if(delay>10 || loss<=3 || !botSightClear(pose.x,pose.y,x,y)) { return 0; }
   return Math.min(1,(1.72-gap)/0.94)*Math.min(1,(loss-3)/13)*(1-delay/13);
}

// Candidate drive is substituted for the first command, then the SAME
// remaining plan and stopping point must remain traversable.
function botKeepsRoute(here,cmd,fire,enemy)
{
   var p=botDrivePose(here,cmd.move,cmd.turn);
   if(p.blocked || botFieldRoom(p,1)<1.10 || botManeuverMargin(botTips,2,p)<1.08) { return false; }
   if(botFieldPlan)
   {
      var path=botFieldPlan.path;
      for(var j=0;j<path.length;j++)
      {
         p=botDrivePose(p,path[j].move,path[j].turn);
         if(p.blocked || botFieldRoom(p,j+2)<1.08 || botManeuverMargin(botTips,j+2,p)<1.08) { return false; }
      }
      return path.length>0 || fire;
   }
   if(botLane && botLane.tick==botTick)
   {
      var lane=botLane;
      // Close to an incoming crossing, braking to aim can cost the only
      // step that clears the hull. Preserve translation through the crossing.
      var active=lane.commands[lane.index-1];
      if(active && active.move && !cmd.move && !fire &&
         (botLaneHit(botRays,here,1,28,1.6) ||
            (enemy.ready && Math.hypot(enemy._x-here.x,enemy._y-here.y)<1.1*_root.SCALE &&
               botSightClear(here.x,here.y,enemy._x,enemy._y)))) { return false; }
      var test=[cmd].concat(lane.commands.slice(lane.index));
      if(botTips.length || lane.preempt) { return false; }
      return lane.narrow ? botBendClear(here,test,0) :
         botLaneCheck(here,test,0,Math.max(45,lane.until-botTick));
   }
   return !!fire;
}

// A long direct intercept should also cover a braking rival. Compare the
// current heading with the next reachable one before spending a shot.
function botLeadCoverage(pose,enemy,eta,delay)
{
   var s=_root.SCALE;
   var fast=botEnemyPaceTrack(enemy,eta+10,1);
   var slow=botEnemyPaceTrack(enemy,eta+10,0.25);
   var base=botEnemyTrack(enemy,eta+10);
   var probes=[fast,base,slow],weights=[0.20,0.35,0.45];
   var score=0,limit=Math.min(eta+7,76);
   var line=botProjectedTrail(pose,limit);
   for(var i=0;i<3;i++)
   {
      var miss=1;
      for(var t=1;t<=limit;t++)
      {
         var q=line[t],v=probes[i][t+delay+1];
         if((q.x-line[t-1].x)*pose.cos+(q.y-line[t-1].y)*pose.sin<0.037*s) { break; }
         var x=(q.x-v.x)/s,y=(q.y-v.y)/s;
         miss=Math.min(miss,x*x+y*y);
      }
      score+=weights[i]*Math.max(0,1-miss/0.045);
   }
   return score;
}
// A retreating opponent can brake before the projectile arrives. Compare
// discrete launch times with the same wall and ammunition constraints.
function botPaceWindow(enemy,standing)
{
   if(!_root.sameFrame || botRunTicks<5 || !enemy.ready || !myTank.ready ||
      !myTank.triggerReleased || botPendingShot || botLane || botFieldPlan || botBreakout ||
      botTips.length || botPickupCrate || botPocketCommands.length || botZones.length ||
      botUnwantedCrates.length || _root.tacticsShieldActive(enemy) ||
      myTank.bulletsFired>=_root.settingsMaxBullets-1 || standing<1.5 ||
      botLastShot>0 && botTick-botLastShot<8) { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var dx=enemy._x-here.x,dy=enemy._y-here.y,gap=Math.hypot(dx,dy)/s;
   if(gap<1.22 || gap>2.55 || dx*botEnemyVX+dy*botEnemyVY<0.010*gap*s*s ||
      Math.abs(botDifference(botBearing(dx,dy),myTank._rotation))>24 ||
      botLaneHit(botRays,here,1,26,1.65)) { return; }
   var score=0.48,best;
   var span=Math.min(68,Math.ceil(gap*32+6));
   for(var turn=-1;turn<=1;turn++)
   {
      var pose=here;
      for(var delay=0;delay<=(turn ? 2 : 0);delay++)
      {
         pose=botDrivePose(pose,0,turn);
         if(pose.blocked || botFieldRoom(pose,delay+1)<1.2) { break; }
         var value=botLeadCoverage(pose,enemy,span,delay)-0.018*delay;
         if(value<=score) { continue; }
         var cmd={move:0,turn:turn,fire:delay==0,direct:true,impact:Math.ceil((gap-0.28)*50/_root.BULLETSPEED)};
         if(botGuardCrates(enemy,cmd,standing,true)!=cmd || !botRushSafe(here,0,turn,16)) { continue; }
         if(cmd.fire && botRiskyReturn(enemy,cmd)) { continue; }
         score=value;
         best=cmd;
      }
   }
   if(best) { best.quality=score; }
   return best;
}

// Test a second firing line only if the opponent is opening the range.
// Sweep different braking distances and discard paths already controlled
// by a live friendly round. No decisions depend on a map or opponent ID.
function botSplitExit(enemy,cmd)
{
   if(!_root.sameFrame || !myTank.ready || !myTank.triggerReleased || !enemy.alive ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" || botPendingShot ||
      _root.tacticsShieldActive(enemy) || botZones.length || botTips.length ||
      myTank.bulletsFired!=1 || _root.settingsMaxBullets-myTank.bulletsFired<3 ||
      botLastShot<=0 || botTick-botLastShot>18 || botRunTicks<1 || !cmd.turn) { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var x=enemy._x-here.x,y=enemy._y-here.y,dist=Math.hypot(x,y);
   if(dist>2.5*s || (x*botEnemyVX+y*botEnemyVY)<0.009*dist*s) { return; }
   var p=botDrivePose(here,cmd.move,cmd.turn);
   if(p.blocked || Math.abs(botDifference(p.angle*180/Math.PI+90,botPreviousHeading))<2*myTank.turnSpeed) { return; }
   var prior;
   for(var i=0;i<botRays.length;i++) { if(botRays[i].own) { prior=botRays[i];break; } }
   if(!prior) { return; }
   var limit=Math.min(96,Math.ceil(42*dist/s)+24);
   var line=botProjectedTrail(p,limit);
   var target=botEnemyPaceTrack(enemy,limit+1,1);
   var gain=0,missing=0,first=Infinity;
   for(var end=10;end<=limit;end+=10)
   {
      var hit=0,covered=false;
      for(var j=1;j<=limit;j++)
      {
         var q=target[Math.min(j+1,end)];
         var b=prior.points[prior.offset+j+1];
         if(b && Math.hypot(b.x-q.x,b.y-q.y)<0.17*s) { covered=true; break; }
         if(!hit && Math.hypot(line[j].x-q.x,line[j].y-q.y)<0.16*s) { hit=j; }
      }
      if(!covered)
      {
         missing++;
         if(hit) { gain++; first=Math.min(first,hit); }
      }
   }
   if(gain<3 || gain<missing*0.5) { return; }
   return {move:cmd.move,turn:cmd.turn,fire:true,split:true,impact:first};
}

// Compare the earliest direct shots in physical ticks. Plan only before
// either magazine is committed. A new volley is checked against the tail.
var botWithdrawal,botNextRace=0;
function botRaceExit(enemy)
{
   if(!_root.sameFrame || !enemy.alive || myTank.currentWeapon!="bullet" ||
      enemy.currentWeapon!="bullet" || myTank.remoteControlling || botZones.length ||
      botUnwantedCrates.length || botTips.length || botRays.length!=botWideTracks.length ||
      _root.tacticsShieldActive(myTank)) { botWithdrawal=undefined; return; }
   var pose=botCurrentPose(),s=_root.SCALE;
   var dx=enemy._x-pose.x,dy=enemy._y-pose.y,dist=Math.hypot(dx,dy)/s;
   var our=Math.abs(botDifference(botBearing(dx,dy),myTank._rotation))/myTank.turnSpeed;
   var their=Math.abs(botDifference(botBearing(-dx,-dy),enemy._rotation))/enemy.turnSpeed;
   var plan=botWithdrawal;
   // An absent input and an unapplied reply can occur together. Rebase
   // only if the observed hull is still at the previous starting pose.
   // Otherwise start a fresh search without waiting for the retry timer.
   if(plan && plan.tick!=botTick-1)
   {
      if(botTick-plan.tick<=4 && pose.x==plan.originX && pose.y==plan.originY &&
         pose.rotation==plan.originHeading && plan.last)
      {
         plan.path.unshift(plan.last);
         plan.tick=botTick-1;
         plan.last=undefined;
      }
      else { plan=botWithdrawal=undefined; botNextRace=botTick; }
   }
   // Revalidate the missed translation instead of abandoning the escape.
   if(plan && botMissedDrive && plan.tick==botTick-1 && plan.last) { plan.path.unshift(plan.last); }
   if(plan && (plan.tick!=botTick-1 || !plan.path.length ||
      !botSightClear(pose.x,pose.y,enemy._x,enemy._y))) { plan=botWithdrawal=undefined; }
   if(!plan)
   {
      if(botTick<botNextRace || dist>1.65 || dist<0.58 || !enemy.ready || !myTank.ready ||
         botRays.length || botLane || botFieldPlan || botPocketCommands.length ||
         our<5 || !botSightClear(pose.x,pose.y,enemy._x,enemy._y)) { return; }
      var flight=Math.max(0,dist-0.5)*50/_root.BULLETSPEED;
      var deadline=Math.min(52,Math.ceil(their+flight));
      if(deadline<10) { return; }
      if(our<their+3)
      {
         if(our+6<their || botBankClock(enemy,pose,their,Math.ceil(our+flight+10))>=our-2)
         { botNextRace=botTick+4; return; }
      }
      var away=(pose.cos*dx+pose.sin*dy)/s<-0.45*dist;
      var best,high=-Infinity;
      // Enumerate translating arcs, including reverse and straight departures.
      // Compare cover time with the earliest direct shot along each arc.
      for(var m=-1;m<=1;m+=2)
      {
         for(var dir=-1;dir<=1;dir++)
         {
            for(var k=0;k<=(dir ? 5 : 0);k++)
            {
               var p=pose,path=[],cover=0,margin=100;
               var hold=dir ? k*3 : 0;
               for(var t=1;t<=deadline+8;t++)
               {
                  var turn=t<=hold ? dir : 0;
                  var next=botDrivePose(p,m,turn);
                  if(next.blocked) { break; }
                  p=next;
                  path.push({move:m,turn:turn,fire:false});
                  if(t%3 && t!=deadline && t!=deadline+8) { continue; }
                  var ux=(p.x-enemy._x)/s,uy=(p.y-enemy._y)/s;
                  var range=Math.hypot(ux,uy);
                  if(range<0.58) { break; }
                  var lane=Math.abs(ux*dy-uy*dx)/(s*dist);
                  if(!botSightClear(p.x,p.y,enemy._x,enemy._y))
                  {
                     if(!cover) { cover=t; }
                  }
                  else
                  {
                     cover=0;
                     var yaw=Math.abs(botDifference(botBearing(ux,uy),enemy._rotation))/enemy.turnSpeed;
                     var eta=yaw+Math.max(0,range-0.51)*50/_root.BULLETSPEED;
                     margin=Math.min(margin,eta-Math.min(t,deadline));
                  }
                  if(t<Math.min(12,deadline)) { continue; }
                  var score=2.5*(range-dist)+Math.min(1,lane)*2+
                     0.12*Math.min(14,margin)+0.05*Math.min(t,deadline)+
                     (cover ? 7+0.10*(deadline-cover)+0.08*(t-cover) : 0);
                  if(away && m==1) { score+=3; }
                  if(t>=deadline && !cover && margin<0) { score-=2; }
                  if(score>high) { high=score;best=path.slice(); }
               }
            }
         }
      }
      botNextRace=botTick+5;
      if(!best || high<1.65) { return; }
      plan=botWithdrawal={path:best};
      botShotPlan=botCommit=botRelocation=undefined;
   }
   var q=pose;
   for(var i=0;i<plan.path.length;i++)
   {
      var a=plan.path[i];
      q=botDrivePose(q,a.move,a.turn);
      if(q.blocked || botFieldRoom(q,i+1)<1.1) { botWithdrawal=undefined;return; }
   }
   // A short safe prefix is insufficient when coasting into an axial shot.
   if(botRays.length && plan.path.length<25 &&
      botLaneHit(botRays,q,plan.path.length+1,plan.path.length+18,1.45))
   {
      botWithdrawal=undefined;
      return;
   }
   plan.tick=botTick;
   plan.originX=pose.x; plan.originY=pose.y; plan.originHeading=pose.rotation;
   plan.last=plan.path.shift();
   return plan.last;
}




// Movement arbitration has already selected this exact drive. Check the
// shot independently and leave all ammunition and return vetoes in force.
function botTransitFire(enemy,cmd)
{
   if(!myTank.ready || !myTank.triggerReleased || !enemy.alive || botPendingShot ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      _root.tacticsShieldActive(enemy) || botTick-botLastShot<7 || botTips.length) { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var dx=enemy._x-p.x,dy=enemy._y-p.y,gap=Math.hypot(dx,dy)/s;
   if(p.blocked || gap>1.9 || dx*p.cos+dy*p.sin<=0 ||
      Math.abs(dx*p.sin-dy*p.cos)>0.22*s || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return false; }
   var limit=Math.ceil((gap+0.28)*50/_root.BULLETSPEED);
   var hit=botMeasureAim(p,botEnemyTrack(enemy,limit+2),limit,botEnemyPaceTrack(enemy,limit+2,0.15));
   if(hit.time>38 || hit.miss>0.013*s*s || hit.slow>0.022*s*s ||
      !botDirectRayClear(p,hit.vx,hit.vy,hit.time,{checked:0,wall:Infinity})) { return false; }
   return hit.time;
}

// Estimate the earliest reachable bank. The enemy need not finish
// rotating to the direct bearing before their first dangerous shot.
function botBankClock(enemy,pose,turns,limit)
{
   var s=_root.SCALE,base=(enemy._rotation-90)*Math.PI/180;
   var step=enemy.turnSpeed*Math.PI/180;
   for(var t=0;t<Math.min(12,turns-2);t++)
   {
      for(var d=-1;d<=1;d+=2)
      {
         if(!t && d>0) { continue; }
         var a=base+step*d*t,c=Math.cos(a),v=Math.sin(a);
         var p={x:enemy._x+s*c*4.5/16,y:enemy._y+s*v*4.5/16,vx:c*s/80,vy:v*s/80};
         var bounce=false;
         for(var j=1;j<=limit-t;j++)
         {
            var u=p.vx,w=p.vy;
            botBallAdvance(p,_root.BULLETHITCHECKINTERVALS);
            if(p.vx!=u || p.vy!=w) { bounce=true; }
            if(bounce && Math.hypot(p.x-pose.x,p.y-pose.y)<0.23*s) { return t; }
         }
      }
   }
   return Infinity;
}

// Reprice the remaining drive at each new observation. Time to point
// the opponent's gun is compared to time to expose the hull.
function botCrossCost(here,enemy,path,start)
{
   if(!enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet") { return 0; }
   var s=_root.SCALE,p=here,worst=0;
   var gap=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
   if(gap>2.65) { return 0; }
   for(var i=start;i<path.length && i<start+30;i++)
   {
      var cmd=path[i],dt=i-start+1;
      p=botDrivePose(p,cmd.move,cmd.turn);
      if(dt%4 && i+1<path.length) { continue; }
      var x=p.x-enemy._x-Math.min(9,dt)*botEnemyVX;
      var y=p.y-enemy._y-Math.min(9,dt)*botEnemyVY;
      var r=Math.hypot(x,y)/s;
      if(r>=1.75 || r>=gap-0.08 || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { continue; }
      var aim=Math.abs(botDifference(botBearing(x,y),enemy._rotation))/enemy.turnSpeed;
      var need=myTank.ready ? Math.abs(botDifference(botBearing(-x,-y),p.angle*180/Math.PI+90))/myTank.turnSpeed : 30;
      if(aim<=dt+4 && need>5) { worst=Math.max(worst,(1.75-r)*Math.min(1,need/10)); }
   }
   return worst;
}

// The final slot can answer a pursuer if the same trajectory covers
// continued motion and braking. Keep all return and obstruction checks.
function botPursuitReply(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.ready || !enemy.alive || !myTank.ready ||
      myTank.bulletsFired!=_root.settingsMaxBullets-1 || botTick-botLastShot<16 ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet") { return; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var x=enemy._x-p.x,y=enemy._y-p.y,gap=Math.hypot(x,y)/s;
   if(gap<1 || gap>1.9 || x*botEnemyVX+y*botEnemyVY>-0.012*s*s*gap ||
      Math.abs(botDifference(botBearing(-x,-y),enemy._rotation))>12 ||
      Math.abs(x*p.sin-y*p.cos)>0.115*s) { return; }
   var t=botTransitFire(enemy,cmd);
   if(t && t<=32) { return {move:cmd.move,turn:cmd.turn,direct:true,impact:t,fire:true}; }
}

// While steering away test the actual reflected trajectory against
// coasting and braking, and reject any return through our planned drive.
function botTransitBank(enemy,cmd)
{
   if(!myTank.ready || !myTank.triggerReleased || !enemy.alive || botPendingShot ||
      myTank.bulletsFired || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      _root.tacticsShieldActive(enemy) || botTips.length || !botWithdrawal) { return; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var x=enemy._x-p.x,y=enemy._y-p.y;
   if(p.blocked || Math.hypot(x,y)>1.55*s || Math.abs(x*p.sin-y*p.cos)<0.35*s) { return; }
   var trail=botProjectedTrail(p,44),enemyPath=botEnemyTrack(enemy,45);
   var bounced=false,low=1,best=0,self=p,path=botWithdrawal.path;
   for(var t=1;t<=44;t++)
   {
      var q=trail[t],a=trail[t-1];
      if((q.x-a.x)*p.cos+(q.y-a.y)*p.sin<0.035*s) { bounced=true; }
      if(bounced)
      {
         if(Math.hypot(q.x-self.x,q.y-self.y)<0.34*s) { return; }
         var cost=Math.max(Math.hypot(q.x-enemy._x,q.y-enemy._y),Math.hypot(q.x-enemyPath[t].x,q.y-enemyPath[t].y))/s;
         if(cost<low) { low=cost;best=t; }
      }
      if(t<=path.length) { self=botDrivePose(self,path[t-1].move,path[t-1].turn); }
   }
   if(low<0.15) { return best; }
}

// Estimate when a slot will actually reopen. A potential hit is not a receipt.
function botSlotDelay()
{
   var delay=Infinity;
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j];
      if(r.own) { delay=Math.min(delay,r.end-r.offset); }
   }
   return delay;
}

function botBudgetAllows(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet" ||
      myTank.currentWeapon!="bullet" || myTank.bulletsFired<_root.settingsMaxBullets-1 ||
      cmd.closeShot || cmd.impact<=16 || botSlotDelay()<65) { return true; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var gap=Math.hypot(p.x-enemy._x,p.y-enemy._y)/s;
   // The reserve has a cost even when the opponent is turning away.
   // Spend it on a distant direct shot only if braking or accelerating
   // still leaves a viable intercept before the next round is free.
   if(gap>1.4 && gap<2.05 && botSlotDelay()>95 && botStillTicks<5 &&
      cmd.direct && botSightClear(p.x,p.y,enemy._x,enemy._y))
   {
      var reserve=botWindow(enemy,p,[[botEnemyTrack(enemy,38),0.35],
         [botEnemyPaceTrack(enemy,38,1),0.2],[botEnemyPaceTrack(enemy,38,0.35),0.25],
         [botEnemyPaceTrack(enemy,38,0),0.2]]);
      if(reserve.covered<0.56) { return false; }
   }
   var contested=botStillTicks<8 && enemy.bulletsFired>=_root.settingsMaxBullets-1 && botSlotDelay()>100;
   if(gap<(contested ? 1.05 : 1.25) || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return true; }
   var yaw=Math.abs(botDifference(botBearing(p.x-enemy._x,p.y-enemy._y),enemy._rotation));
   var eta=Math.ceil((gap-0.25)*50/_root.BULLETSPEED);
   if(yaw>40 || eta<(contested ? 21 : 26) || botSlotDelay()<eta+40) { return true; }
   // An accurate snap before a loaded rival completes its turn has priority.
   var lateral=Math.abs((enemy._x-p.x)*p.sin-(enemy._y-p.y)*p.cos)/s;
   if(eta<=32 && lateral<0.105 && cmd.direct && (!contested || yaw>16)) { return true; }
   var exits=botOpenExits(enemy,eta+6);
   return !exits || botPair(p,exits,eta+6,1).coverage>=0.62;
}

// Evaluate a possible near-term enemy shot against actual translation,
// preserving the normal wall and projectile checks on both ends of each step.
function botReplyDrive(enemy,order,standing)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet" ||
      myTank.currentWeapon!="bullet" || myTank.remoteControlling || botTips.length ||
      botZones.length || botUnwantedCrates.length || botRays.length!=botWideTracks.length ||
      botRays.length<3 || order.action.closeShot || _root.tacticsShieldActive(myTank)) { return; }
   var here=botCurrentPose(),s=_root.SCALE,dx=(here.x-enemy._x)/s,dy=(here.y-enemy._y)/s;
   var gap=Math.hypot(dx,dy);
   if(gap>1.85 || gap<0.55 || !botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var yaw=Math.abs(botDifference(botBearing(dx,dy),enemy._rotation));
   if(yaw>40 || myTank.ready && (order.source=="opening" || myTank.bulletsFired<_root.settingsMaxBullets-1 || !enemy.bulletsFired)) { return; }
   var wait=Math.ceil(Math.max(0,yaw-7)/enemy.turnSpeed);
   var limit=Math.min(40,Math.max(16,wait+Math.ceil((gap-0.36)*50/_root.BULLETSPEED)+5));
   var base=order.action,keep=-Infinity,best,high=-Infinity;
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var same=m==base.move && d==base.turn;
         if(!same && !m) { continue; }
         var cmd={move:m,turn:d,fire:false};
         if(!same && botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
         for(var bend=4;bend<=16;bend+=6)
         {
            var p=here,low=1.6,clear=1.6,reach=gap;
            for(var t=1;t<=limit;t++)
            {
               var q=botDrivePose(p,m,t<=bend ? d : 0);
               if(q.blocked) { break; }
               low=Math.min(low,botFieldRoom(q,t),botBendMargin(p,t,true));
               if(low<1.055) { break; }
               p=q;
               if(t<=wait) { continue; }
               var x=(p.x-enemy._x)/s,y=(p.y-enemy._y)/s;
               var along=(dx*x+dy*y)/gap;
               var cross=(dy*x-dx*y)/gap;
               var dist=0.28125+(t-wait)*_root.BULLETSPEED/50;
               clear=Math.min(clear,Math.hypot(along-dist,cross)/0.28);
               reach=Math.min(reach,along);
            }
            if(t>limit)
            {
               var value=low+1.35*clear+0.8*(reach-gap);
               if(same) { keep=Math.max(keep,value); }
               if(clear>1.1 && value>high) { high=value;best=cmd; }
            }
            if(!d || t<=4) { break; }
         }
      }
   }
   if(best && !botSameDrive(best,base) && high>keep+0.48 && high>2.65) { return best; }
}



// When a wall masks a returning round, keep the planned stopping
// position clear beyond the pass, not just until the next review.
function botBankExit(here,enemy)
{
   if(!enemy.alive || !enemy.bulletsFired || botRays.length<3 ||
      botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var due=Infinity;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j];
      if(ray.own) { continue; }
      var hit=botLaneHit([ray],here,1,54,1.55);
      if(!hit || hit<16) { continue; }
      var head=ray.points[ray.offset],tail=ray.points[ray.offset+hit];
      if(head && tail && (head.vx!=tail.vx || head.vy!=tail.vy)) { due=Math.min(due,hit); }
   }
   if(due==Infinity) { return; }
   var high=-Infinity,best;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d++)
      {
         for(var bend=4;bend<=16;bend+=4)
         {
            var p=here,path=[],low=1.6;
            for(var t=1;t<=Math.min(36,due+4);t++)
            {
               var act={move:m,turn:t<=bend ? d : 0,fire:false};
               p=botDrivePose(p,m,act.turn);
               if(p.blocked) { break; }
               low=Math.min(low,botFieldRoom(p,t));
               if(low<1.12) { break; }
               path.push(act);
               if(t<6 || t%3 || botLaneHit(botRays,p,t+1,due+24,1.55)) { continue; }
               var score=low-0.015*t-0.3*botEdgeCost(p)-botLaneExposure(here,enemy,path,0);
               if(!botSightClear(p.x,p.y,enemy._x,enemy._y)) { score+=0.5; }
               if(score>high && botLaneCheck(here,path,0,due+24)) { high=score;best=path.slice(); }
            }
            if(!d) { break; }
         }
      }
   }
   if(best)
   {
      while(best.length<due+4) { best.push({move:0,turn:0,fire:false}); }
      return best;
   }
}


// Keep cover after withdrawing until the gun can contest the next sight line.
function botDuelWindow(enemy,order,fire)
{
   if(!_root.sameFrame || !enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || botZones.length || botUnwantedCrates.length || botTips.length ||
      botRays.length!=botWideTracks.length || _root.tacticsShieldActive(myTank) || _root.tacticsShieldActive(enemy) ||
      order.source=="opening") { return; }
   var here=botCurrentPose(),s=_root.SCALE,dx=enemy._x-here.x,dy=enemy._y-here.y;
   var gap=Math.hypot(dx,dy)/s;
   if(gap>1.45 || gap<0.42) { return; }
   var err=botDifference(botBearing(dx,dy),myTank._rotation);
   if(!botSightClear(here.x,here.y,enemy._x,enemy._y))
   {
      if(!fire && botTick-botExitSight<=22 && myTank.ready && enemy.bulletsFired && !myTank.bulletsFired &&
         Math.abs(err)>35 && Math.abs(err)<137)
      {
         // Move to a firing edge without losing the turn to a wall.
         var best,high=-Infinity;
         for(var m=-1;m<=1;m++)
         {
            for(var span=0;span<=15;span+=3)
            {
               if(!m && span) { break; }
               var p=here,low=1.6,first;
               for(var t=1;t<=24;t++)
               {
                  var a=botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90);
                  var turn=Math.abs(a)>myTank.turnSpeed*0.55 ? (a<0 ? -1 : 1) : 0;
                  var move=t<=span ? m : 0;
                  if(t==1) { first={move:move,turn:turn,fire:false,reason:"cover-aim"}; }
                  p=botDrivePose(p,move,turn);
                  low=Math.min(low,botFieldRoom(p,t),botBendMargin(p,t,true));
                  if(p.blocked || low<1.09) { break; }
                  if(t%4) { continue; }
                  var visible=botSightClear(p.x,p.y,enemy._x,enemy._y);
                  var rival=Math.abs(botDifference(botBearing(p.x-enemy._x,p.y-enemy._y),enemy._rotation));
                  if(visible && rival<Math.min(40,t*enemy.turnSpeed+6) && Math.abs(a)>rival) { break; }
                  if(t>=16)
                  {
                     var value=low+0.04*t-0.06*Math.abs(a)+(visible ? 3 : 0)-0.035*span;
                     if(value>high) { high=value;best=first; }
                  }
               }
            }
         }
         return best;
      }
      return;
   }
   // Roll out shots from the rival's current heading, immediate steering,
   // and a delayed aimed reply. All share the same wall physics as real rounds.
   var foe=botDifference(botBearing(-dx,-dy),enemy._rotation);
   var danger=enemy.ready && Math.abs(foe)<38;
   var attack=myTank.bulletsFired<_root.settingsMaxBullets-1 && myTank.ready && myTank.triggerReleased && !botPendingShot &&
      botTick-botLastShot>=6 && Math.abs(err)<24;
   if(gap>1.3 || (!danger && !attack) || (fire && order.action.bank)) { return; }
   var horizon=Math.min(32,Math.ceil((gap+0.16)*50/_root.BULLETSPEED)+5);
   var replies=[];
   if(danger)
   {
      for(var d=-1;d<=2;d++)
      {
         var delay=d==2 ? Math.max(2,Math.ceil(Math.abs(foe)/enemy.turnSpeed)-1) : 0;
         var a=(enemy._rotation-90+(d==2 ? foe : d*enemy.turnSpeed))*Math.PI/180;
         var ray=botProjectedTrail({x:enemy._x,y:enemy._y,cos:Math.cos(a),sin:Math.sin(a)},horizon-delay);
         replies.push({path:ray,delay:delay});
      }
   }
   var base=order.action,best,high=-Infinity,keep=-Infinity,counter;
   var fast=attack ? botEnemyTrack(enemy,horizon+2) : undefined;
   var slow=attack ? botEnemyPaceTrack(enemy,horizon+2,0.18) : undefined;
   for(var m=-1;m<=1;m++)
   {
      for(var dir=-1;dir<=1;dir++)
      {
         var same=base.move==m && base.turn==dir;
         var next=botDrivePose(here,m,dir);
         if(next.blocked) { continue; }
         var hit=-1,confirmed=false;
         if(attack)
         {
            var wall={checked:0,wall:Infinity};
            hit=botDirectImpact(enemy,next,fast,1,horizon-1,wall);
            if(hit>0 && hit<=22 && botDirectImpact(enemy,next,slow,1,horizon-1,wall)>0)
            {
               confirmed=true;
            }
         }
         if(same && confirmed && !fire && hit<=12 && myTank.bulletsFired<_root.settingsMaxBullets-1)
         { counter={move:m,turn:dir,fire:true,direct:true,impact:hit,reason:"duel-counter"}; }
         for(var bend=1;bend<=13;bend+=4)
         {
            var p=here,low=1.6,clear=1.6,worst=0;
            for(var t=1;t<=horizon;t++)
            {
               var q=botDrivePose(p,t>bend && bend<=5 ? 0 : m,t<=bend ? dir : 0);
               if(q.blocked) { break; }
               low=Math.min(low,botFieldRoom(q,t),botBendMargin(p,t,true));
               if(low<1.08) { break; }
               p=q;
               for(var j=0;j<replies.length;j++)
               {
                  var shot=replies[j];
                  if(t<=shot.delay || confirmed && shot.delay>hit) { continue; }
                  var point=shot.path[t-shot.delay];
                  var x=(point.x-p.x)/s,y=(point.y-p.y)/s;
                  var room=Math.max(Math.abs(x*p.cos+y*p.sin)/0.26,Math.abs(y*p.cos-x*p.sin)/0.20);
                  clear=Math.min(clear,room);
                  if(room<1.03) { worst=1;break; }
               }
               if(worst) { break; }
            }
            if(t>horizon)
            {
               var aim=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
               var score=low+clear-0.006*aim+(confirmed ? 5-0.07*hit : 0)+(same ? 0.25 : 0);
               if(same) { keep=Math.max(keep,score); }
               if(score>high)
               {
                  best={move:m,turn:dir,fire:confirmed,direct:confirmed,impact:hit,reason:confirmed ? "duel-shot" : "duel-exit"};
                  high=score;
               }
            }
            if(t<=1 || !dir && bend>=9) { break; }
         }
      }
   }
   if(best && best.fire && !fire && !botImmediateReturn(enemy,best)) { return best; }
   if(best && danger && keep==-Infinity && !botSameDrive(base,best) && (!fire || best.fire) &&
      Math.abs(foe)<24 && ((!botFieldPlan && !botLane && !botCrossPlan && !botManeuver.length && botRays.length<=2) || (base.move && Math.abs(err)>34 && (dx*here.cos+dy*here.sin)*base.move>0 && keep==-Infinity))) { return best; }
   if(!best && counter && !botImmediateReturn(enemy,counter)) { return counter; }

}


// Predict the whole exposed approach, even when both tanks still have ammunition.
function botClosingRisk(here,enemy,path,index)
{
   if(!enemy.alive || !enemy.ready || enemy.currentWeapon!="bullet" || myTank.currentWeapon!="bullet" || !path) { return 0; }
   var s=_root.SCALE,dx=here.x-enemy._x,dy=here.y-enemy._y,gap=Math.hypot(dx,dy)/s;
   if(gap>2.8 || gap<0.5) { return 0; }
   var p=here,risk=0;
   for(var t=1;t<=Math.min(30,path.length-index);t++)
   {
      var cmd=path[index+t-1];
      p=botDrivePose(p,cmd.move,cmd.turn);
      if(t%4 && t!=path.length-index) { continue; }
      var dt=Math.min(t,16),x=enemy._x+dt*botEnemyVX,y=enemy._y+dt*botEnemyVY;
      var dist=Math.hypot(p.x-x,p.y-y)/s;
      if(dist>=1.82 || dist>gap-0.06 || (p.x-here.x)*dx+(p.y-here.y)*dy>=0) { continue; }
      var gun=Math.abs(botDifference(botBearing(p.x-x,p.y-y),enemy._rotation));
      var aim=Math.abs(botDifference(botBearing(x-p.x,y-p.y),p.angle*180/Math.PI+90));
      var lost=aim-Math.max(0,gun-enemy.turnSpeed*Math.min(10,t));
      if(lost>26 && gun<44 && botSightClear(p.x,p.y,x,y))
      { risk=Math.max(risk,Math.min(1,(lost-20)/48)*Math.min(1,(1.85-dist)*2)); }
   }
   return risk;
}

// A stop is a candidate only if the trailing projectile will also miss it.
function botSeparate(here,enemy,standing,horizon)
{
   var s=_root.SCALE,gap=Math.hypot(here.x-enemy._x,here.y-enemy._y)/s;
   var best,high=-Infinity;
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var first={move:m,turn:d,fire:false};
         if(botGuardCrates(enemy,first,standing,true)!=first) { continue; }
         var p=here,low=1.6,path=[];
         for(var t=1;t<=48;t++)
         {
            var cmd=t<=6 ? first : {move:m,turn:0,fire:false};
            var q=botDrivePose(p,cmd.move,cmd.turn);
            if(q.blocked) { break; }
            low=Math.min(low,botFieldRoom(q,t),botBendMargin(p,t,true));
            if(low<1.08) { break; }
            p=q;path.push(cmd);
            if(t%4) { continue; }
            var dist=Math.hypot(p.x-enemy._x,p.y-enemy._y)/s;
            if(dist<gap+0.12 || botLaneHit(botRays,p,t+1,horizon,1.55)) { continue; }
            var score=low+Math.min(0.72,dist-gap)-0.009*t-0.003*Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
            if(score>high && !botClosingRisk(here,enemy,path,0) && botLaneCheck(here,path,0,horizon)) { best=path.slice();high=score; }
         }
      }
   }
   return best;
}
function botRouteGuard(enemy,order,standing,fire)
{
   if(fire || !_root.sameFrame || !enemy.alive || !enemy.ready || !order.action.move ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" || botZones.length || botTips.length ||
      botUnwantedCrates.length || botRays.length!=botWideTracks.length || order.source=="opening" ||
      !(order.score<0 || botFieldPlan || botLane)) { return; }
   var here=botCurrentPose(),s=_root.SCALE,dx=enemy._x-here.x,dy=enemy._y-here.y;
   if(Math.hypot(dx,dy)>1.95*s || order.action.move*(dx*here.cos+dy*here.sin)<=0) { return; }
   var path=[order.action];
   for(var t=1;t<12;t++) { path.push({move:order.action.move,turn:t<4 ? order.action.turn : 0}); }
   if(botClosingRisk(here,enemy,path,0)<=0.18) { return; }
   var alt=botSeparate(here,enemy,standing,48);
   if(alt) { return {move:alt[0].move,turn:alt[0].turn,fire:false,reason:"separate"}; }
}

// Near a corner the centre line can be blocked while the hull is hittable.
// Only spend a reserved round when a live slot will reopen before impact.
function botWindowConfirmed(enemy,p,cap)
{
   var ray={checked:0,wall:Infinity},limit=cap+2;
   var fast=botDirectImpact(enemy,p,botEnemyPaceTrack(enemy,limit,1),1,cap,ray);
   if(fast<=0) { return 0; }
   var brake=botDirectImpact(enemy,p,botEnemyPaceTrack(enemy,limit,0.3),1,cap,ray);
   if(brake<=0) { return 0; }
   var stop=botDirectImpact(enemy,p,botEnemyPaceTrack(enemy,limit,0),1,cap,ray);
   return stop>0 ? Math.max(stop,brake,fast) : 0;
}

// Before crossing a blind mouth check both the incoming salvo and the
// bearing on emergence. Keep the first drive only, replan from live input.
function botScreenArc(enemy,order,standing)
{
   if(!_root.sameFrame || !enemy.alive || botRays.length<6 || botRays.length!=botWideTracks.length ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" || botZones.length ||
      botUnwantedCrates.length || myTank.remoteControlling || order.source=="opening") { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var gap=Math.hypot(enemy._x-here.x,enemy._y-here.y)/s;
   if(gap>1.65 || gap<0.65 || botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var late=enemy.ready && Math.abs(botDifference(botBearing(enemy._x-here.x,enemy._y-here.y),myTank._rotation))>52;
   var volley=enemy.bulletsFired>=_root.settingsMaxBullets-1 && botRays.length>=8 && !botTips.length;
   if(!late && !volley) { return; }
   var high=-Infinity,best,base=order.action,keep=-Infinity;
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var cmd={move:m,turn:d,fire:false,reason:"screen-arc"};
         if(botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
         var p=here,low=1.6;
         for(var t=1;t<=32;t++)
         {
            var q=botDrivePose(p,m,d);
            if(q.blocked) { break; }
            low=Math.min(low,botFieldRoom(q,t),botBendMargin(p,t,true),botManeuverMargin(botTips,t+1,q));
            if(low<1.06) { break; }
            p=q;
            if(t%4) { continue; }
            var open=botSightClear(p.x,p.y,enemy._x,enemy._y);
            var yaw=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
            if(open && late && yaw>36) { break; }
            if(t<8 || botLaneHit(botRays,p,t+1,volley ? 58 : 36,1.16)) { continue; }
            var score=low-0.008*t-0.003*yaw+(open ? 0 : 0.35);
            if(botSameDrive(cmd,base)) { keep=Math.max(keep,score); }
            if(score>high) { high=score;best=cmd; }
         }
      }
   }
   if(best && high>keep+0.3 && !botSameDrive(best,base)) { return best; }
}

// A corridor ending at a wall can look safe until a volley returns.
// Count independent continuations beyond the cell, not just doorways.
function botPassRoom(p)
{
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var out=_root.tacticsExits(myMaze,cell.x,cell.y),open=0;
   for(var i=0;i<out.length;i++)
   {
      if(!botBranchDepth(cell,out[i])) { open++; }
   }
   return open+0.15*out.length;
}

// Two turns with a straight leg between them can thread a doorway
// without steering into the blind branch. Share rollout prefixes.
function botPassSearch(here,enemy)
{
   var s=_root.SCALE,start=botPassRoom(here),best,high=0;
   if(start>=2) { return; }
   var cache={};
   for(var side=-1;side<=1;side+=2)
   {
      for(var a=3;a<=15;a+=4)
      {
         for(var b=0;b<=20;b+=5)
         {
            for(var c=4;c<=16;c+=6)
            {
               var p=here,low=1.6;
               for(var t=1;t<=60;t++)
               {
                  var turn=t<=a ? side : t<=a+b ? 0 : t<=a+b+c ? -side : 0;
                  p=botDrivePose(p,t<=a ? 0 : 1,turn);
                  if(p.blocked) { break; }
                  low=Math.min(low,botBendMargin(p,t,true),botFieldRoom(p,t));
                  if(low<1.02) { break; }
                  if(t<36 || t%6) { continue; }
                  var cell=_root.tacticsCell(myMaze,p.x,p.y);
                  var id=cell.y+":"+cell.x;
                  if(cache[id]==undefined) { cache[id]=botPassRoom(p); }
                  var freedom=cache[id];
                  if(freedom<1.2) { continue; }
                  var dist=Math.hypot(here.x-p.x,here.y-p.y)/s;
                  if(dist<1.05) { continue; }
                  var entry=botPocketCost(enemy,p.x,p.y);
                  var score=dist+0.55*freedom+low-0.02*a-5.5*entry;
                  if(entry && botLaneHit(botRays,p,t+1,t+60,1.45)) { continue; }
                  if(score<=high) { continue; }
                  high=score;
                  best={a:a,b:b,c:c,side:side,length:t,index:0};
               }
            }
         }
      }
   }
   return best;
}
function botPassStep(plan,i)
{
   var turn=i<plan.a ? plan.side : i<plan.a+plan.b ? 0 : i<plan.a+plan.b+plan.c ? -plan.side : 0;
   return {move:i<plan.a ? 0 : 1,turn:turn,fire:false};
}
// An omitted steering command can move a crossing by a whole hull width.
// Do not replay its trigger. Rejoin only after testing every remaining step.
function botPassClear(here,plan,index)
{
   var p=here;
   for(var i=index;i<plan.length;i++)
   {
      var cmd=botPassStep(plan,i);
      p=botDrivePose(p,cmd.move,cmd.turn);
      if(p.blocked || botFieldRoom(p,i-index+1)<1.02) { return false; }
   }
   return true;
}

function botPassOrder(enemy,standing,newShot)
{
   var plan=botPassage;
   botPassage=undefined;
   if(!_root.sameFrame || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      botZones.length || botUnwantedCrates.length || myTank.remoteControlling || botRays.length!=botWideTracks.length)
   { return; }
   var here=botCurrentPose(),s=_root.SCALE;
   var distance=Math.hypot(enemy._x-here.x,enemy._y-here.y)/s;
   if(enemy.alive && distance<1.45) { return; }
   var drift=false;
   if(plan)
   {
      var q=plan.expected;
      drift=botMissedDrive || botTick!=plan.tick+1 || Math.hypot(q.x-here.x,q.y-here.y)>0.015*s ||
         q.cos*here.cos+q.sin*here.sin<0.999;
      if(drift && plan.index>0 && botPassClear(here,plan,plan.index-1)) { plan.index--; }
      else if(plan.index>=plan.length || !botPassClear(here,plan,plan.index)) { plan=undefined; }
   }
   if(!plan && (drift || newShot && botTick>=botPassRetry) && botRays.length>=3 && myTank.bulletsFired &&
      enemy.bulletsFired>=2 && (!enemy.alive || distance>2.25))
   {
      botPassRetry=botTick+8;
      plan=botPassSearch(here,enemy);
   }
   if(!plan) { return; }
   var step=botPassStep(plan,plan.index++);
   if(botGuardCrates(enemy,step,standing,true)!=step) { return; }
   var next=botDrivePose(here,step.move,step.turn);
   plan.expected={x:next.x,y:next.y,cos:next.cos,sin:next.sin};
   plan.tick=botTick;
   botPassage=plan;
   return step;
}

// Test the new round along the actual remaining exit, including its bounces.
function botPassFire(chosen)
{
   var plan=botPassage,p=botDrivePose(botCurrentPose(),chosen.move,chosen.turn);
   if(!plan || p.blocked) { return false; }
   // The projectile starts inside the padded safety ellipse. Until the
   // first deflection it outruns the tank, even at full forward speed.
   var s=_root.SCALE,velocity=s*_root.BULLETSPEED/50;
   var vx=velocity*p.cos,vy=velocity*p.sin;
   var trail=botProjectedTrail(p,plan.length-plan.index+1),returned=false;
   for(var i=plan.index;i<plan.length;i++)
   {
      var cmd=botPassStep(plan,i),t=i-plan.index+1;
      p=botDrivePose(p,cmd.move,cmd.turn);
      if(p.blocked) { return false; }
      if(!returned)
      {
         var dx=trail[t].x-trail[t-1].x-vx,dy=trail[t].y-trail[t-1].y-vy;
         if(dx*dx+dy*dy<0.000001) { continue; }
         returned=true;
      }
      if(_root.tacticsClearance(trail,t,p.x,p.y,p.cos,p.sin,s)<1.1) { return false; }
   }
   return true;
}
// Compare the existing order with evasive counterfire from the same pose.
// Check the muzzle and hull separately: a blocked centre line need not
// prevent a round from clipping the front of a moving tank.
function botReplyFan(enemy,here,horizon)
{
   var fan=[],s=_root.SCALE;
   var lead=botDifference(botBearing(here.x-enemy._x,here.y-enemy._y),enemy._rotation);
   for(var j=-1;j<=3;j++)
   {
      var delay=j<2 ? 0 : Math.max(1,Math.ceil(Math.abs(lead)/enemy.turnSpeed)-1);
      if(delay>=horizon-2) { continue; }
      var a=(enemy._rotation-90+(j<2 ? j*enemy.turnSpeed : lead))*Math.PI/180;
      var advance=j==3 ? Math.min(delay,5)*enemy.forwardSpeed : 0;
      var q={cos:Math.cos(a),sin:Math.sin(a),x:enemy._x+advance*Math.cos(a),y:enemy._y+advance*Math.sin(a)};
      if(advance && botPoseBlocked(q.x,q.y,q.cos,q.sin)) { continue; }
      if(_root.tacticsEdge(q.x+s*0.28*q.cos,q.y+s*0.28*q.sin)) { continue; }
      fan.push({delay:delay,path:botProjectedTrail(q,horizon-delay)});
   }
   return fan;
}

function botReplyRoom(p,fan,t)
{
   var s=_root.SCALE,room=1.6;
   for(var j=0;j<fan.length;j++)
   {
      var r=fan[j];
      if(t<=r.delay) { continue; }
      var q=r.path[t-r.delay],x=(q.x-p.x)/s,y=(q.y-p.y)/s;
      if(Math.abs(x)>0.54 || Math.abs(y)>0.54) { continue; }
      var u=x*p.cos+y*p.sin,v=Math.abs(y*p.cos-x*p.sin);
      room=Math.min(room,Math.max(Math.abs(u)/0.25,v/0.19));
      if(u>0) { room=Math.min(room,Math.max(u/0.31,v/0.06)); }
   }
   return room;
}

// Same comparison for the nominal trajectory and for lost movement ticks.
// Preserve a confirmed shot. Relinquish a route only for a clear improvement.
function botRaceReview(enemy,base,fire,standing)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || myTank.remoteControlling ||
      enemy.currentWeapon!="bullet" || myTank.currentWeapon!="bullet" || botZones.length ||
      botUnwantedCrates.length || botRays.length!=botWideTracks.length ||
      _root.tacticsShieldActive(myTank) || _root.tacticsShieldActive(enemy)) { return; }
   var here=botCurrentPose(),s=_root.SCALE,x=here.x-enemy._x,y=here.y-enemy._y;
   var gap=Math.hypot(x,y)/s;
   if(gap>1.46 || gap<0.52 || fire) { return; }
   var foil=botDifference(botBearing(x,y),enemy._rotation);
   var foe=Math.abs(foil);
   var delta=botDifference(botBearing(-x,-y),myTank._rotation);
   var aim=Math.abs(delta);
   // Fresh tracks can make the short-range guard alternate directions.
   // Keep withdrawing only when the entire arc is clear at both timings.
   if(botTips.length)
   {
      if(myTank.bulletsFired || gap>1.24 || foe>54 || aim<foe+8 || base.move<0) { return; }
      var dir=delta>0 ? 1 : -1;
      var away={move:-1,turn:dir,fire:false,reason:"extend-cover"};
      var u=here;
      for(var j=1;j<=16;j++)
      {
         u=botDrivePose(u,-1,dir);
         if(u.blocked || Math.min(botBendMargin(u,j,true),botBendMargin(u,j+2,true))<1.25) { return; }
      }
      if(Math.hypot(u.x-enemy._x,u.y-enemy._y)>s*(gap+0.18) &&
         botGuardCrates(enemy,away,standing,true)==away) { return away; }
      return;
   }
   // Reaching partial cover is not a reason to turn back into a loaded
   // muzzle. Continue the lateral crossing if waiting loses the gun race.
   if(!botRays.length && !myTank.bulletsFired && gap<0.93 && aim>80 && aim<149 &&
      foe<48 && aim>foe+40 && !botWithdrawal && !botSightClear(here.x,here.y,enemy._x,enemy._y))
   {
      var q=here;
      for(var k=1;k<=6;k++)
      {
         q=botDrivePose(q,1,0);
         if(q.blocked || botSightClear(q.x,q.y,enemy._x,enemy._y)) { break; }
      }
      if(k>6 && Math.hypot(q.x-enemy._x,q.y-enemy._y)>s*(gap+0.05))
      { return {move:1,turn:0,fire:false,reason:"cross-cover"}; }
   }
   if(foe>22 || aim<foe+18 || aim<34 || !botRays.length || botRays.length>4 ||
      myTank.bulletsFired || botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var horizon=Math.min(30,Math.ceil((gap+0.08)*50/_root.BULLETSPEED));
   var fan=botReplyFan(enemy,here,horizon);
   if(!fan.length) { return; }
   var best,high=-Infinity,keep=-Infinity;
   var track=botEnemyTrack(enemy,horizon+2);
   for(var m=-1;m<=1;m++)
   {
      for(var d=-1;d<=1;d++)
      {
         var same=m==base.move && d==base.turn;
         var p=here,low=1.6,reply=1.6,grace=1.6;
         for(var t=1;t<=horizon;t++)
         {
            var q=botDrivePose(p,m,t<=8 ? d : 0);
            if(q.blocked) { break; }
            low=Math.min(low,botFieldRoom(q,t),botBendMargin(p,t,true));
            if(low<1.06) { break; }
            reply=Math.min(reply,botReplyRoom(q,fan,t));
            if(t<horizon) { grace=Math.min(grace,botReplyRoom(q,fan,t+1),botFieldRoom(q,t+1)); }
            if(t+2<=horizon) { grace=Math.min(grace,botReplyRoom(q,fan,t+2),botFieldRoom(q,t+2)); }
            p=q;
         }
         if(t<=horizon) { continue; }
         var near=Math.min(Math.hypot(p.x-enemy._x,p.y-enemy._y),Math.hypot(p.x-track[horizon].x,p.y-track[horizon].y))/s;
         var turn=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
         var score=low+reply+Math.min(reply,grace)+2.6*(near-gap)-0.007*turn;
         if(reply<1.04) { score-=5; }
         if(grace<1.02) { score-=2; }
         if(same) { keep=score; }
         if(score>high && reply>=1.06 && grace>1.01)
         {
            var cmd={move:m,turn:d,fire:false,reason:"race-cover"};
            if(botGuardCrates(enemy,cmd,standing,true)!=cmd) { continue; }
            high=score;best=cmd;
         }
      }
   }
   if(best && high>keep+0.55 && !botSameDrive(base,best)) { return best; }
}

// A bank aimed beyond the first return is unsafe when the shot sweeps
// back through the space needed to turn away from the opponent.
function botBankTransitRisk(enemy,cmd)
{
   if(!_root.sameFrame || cmd.direct || cmd.closeShot || !(cmd.impact>42) ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet") { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   if(p.blocked || Math.hypot(p.x-enemy._x,p.y-enemy._y)>1.65*s) { return false; }
   var trail=botProjectedTrail(p,40),outside=false;
   for(var t=1;t<trail.length;t++)
   {
      var dx=trail[t].x-p.x,dy=trail[t].y-p.y;
      var r=(dx*dx+dy*dy)/(s*s);
      if(r>0.32) { outside=true; }
      if(outside && r<0.235 && t<cmd.impact-8) { return true; }
   }
   return false;
}

// Once the other tank is gone, the entire volley is known. Search a
// turn followed by a coast and a brake before the first pass closes.
function botSurvivalOrder(enemy,standing)
{
   if(enemy.alive || !_root.sameFrame || myTank.remoteControlling || botZones.length ||
      botUnwantedCrates.length || botRays.length!=botWideTracks.length || !botRays.length)
   { botSurvival=undefined;return; }
   var here=botCurrentPose(),plan=botSurvival;
   botSurvival=undefined;
   if(plan && plan.tick==botTick-1 && plan.path.length)
   {
      botReconnectPath(here,plan,enemy,standing);
      if(botBreakClear(here,plan.path))
      {
         plan.tick=botTick;botSurvival=plan;
         return plan.path.shift();
      }
   }
   if(botTick<botSurvivalRetry || !botLaneHit(botRays,here,1,72,1.38)) { return; }
   botSurvivalRetry=botTick+4;
   var best,high=1.012;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d+=2)
      {
         for(var arc=0;arc<=30;arc+=2)
         {
            if(d==1 && !arc) { continue; }
            var p=here,low=1.6,path=[];
            for(var t=1;t<=78;t++)
            {
               var turn=t<=arc ? d : 0;
               var q=botDrivePose(p,m,turn);
               if(q.blocked) { break; }
               low=Math.min(low,botBendMargin(q,t,true),botFieldRoom(q,t));
               if(low<=high) { break; }
               p=q;path.push({move:m,turn:turn,fire:false});
               if(t<6 || t%3 || botLaneHit(botRays,p,t+1,Math.max(t+9,78),1.06)) { continue; }
               high=low;
               best=path.slice();
               break;
            }
            if(high>=1.6) { break; }
         }
      }
   }
   if(!best) { return; }
   botSurvival={path:best,tick:botTick};
   return best.shift();
}

// Keep steering under a closing gun. A short direct crossing can be
// evaluated before the slower manoeuvre search when backing away.
function botRetreatWindow(enemy)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || !myTank.ready || !myTank.triggerReleased ||
      myTank.remoteControlling || enemy.currentWeapon!="bullet" || myTank.currentWeapon!="bullet" ||
      botPendingShot || botLane || botFieldPlan || botReverseRun<3 || botTick-botLastShot<6 || myTank.bulletsFired!=1 ||
      botRays.length>3 || botRays.length!=botWideTracks.length || botTips.length ||
      botZones.length || botUnwantedCrates.length || _root.tacticsShieldActive(enemy)) { return; }
   var here=botCurrentPose(),s=_root.SCALE,x=enemy._x-here.x,y=enemy._y-here.y;
   var gap=Math.hypot(x,y)/s,turn=botDifference(botBearing(x,y),myTank._rotation);
   if(gap<0.68 || gap>1.25 || Math.abs(turn)>16 ||
      Math.abs(botDifference(botBearing(-x,-y),enemy._rotation))>21 ||
      !botSightClear(here.x,here.y,enemy._x,enemy._y)) { return; }
   var d=Math.abs(turn)>myTank.turnSpeed*0.5 ? (turn>0 ? 1 : -1) : 0;
   var p=botDrivePose(here,-1,d);
   if(p.blocked || botBendMargin(p,1,true)<1.3 || botFieldRoom(p,1)<1.3) { return; }
   var wall={checked:0,wall:Infinity};
   var a=botDirectImpact(enemy,p,botEnemyPaceTrack(enemy,34,0),1,31,wall);
   if(a<=0 || a>24 || botDirectImpact(enemy,p,botEnemyPaceTrack(enemy,34,0.55),1,31,wall)<=0) { return; }
   for(var j=2;j<=8;j++) { p=botDrivePose(p,-1,0); if(p.blocked || botBendMargin(p,j,true)<1.15 || botFieldRoom(p,j)<1.15) { return; } }
   var cmd={move:-1,turn:d,fire:true,direct:true,impact:a,reason:"retreat-shot"};
   if(!botImmediateReturn(enemy,cmd)) { return cmd; }
}



// No caller can spend the last slot on a speculative chase while trapped.
// Recheck at the actual muzzle after movement arbitration. Count exits
// from the next cell before the last round is released.
function botPocketReserve(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.alive || myTank.remoteControlling ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.bulletsFired!=_root.settingsMaxBullets-1 || botSlotDelay()<45) { return false; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var cell=_root.tacticsCell(myMaze,p.x,p.y);
   var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
   // Project exposure before spending the reserve, including cases where
   // the hull still occupies a junction and both tanks can fire.
   var contested=enemy.ready && enemy.bulletsFired>0;
   var longWait=botSlotDelay()>90;
   var trapped=exits.length<=1;
   if(!trapped && (botStillTicks>=12 || !contested || !longWait)) { return false; }
   var gap=Math.hypot(p.x-enemy._x,p.y-enemy._y)/s;
   if(gap<=0.92 || cmd.impact<=10) { return false; }
   if(p.blocked || gap>1.9 || !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return trapped; }
   var hit=botWindowConfirmed(enemy,p,32);
   if(!hit) { return true; }
   if(hit<=12) { return false; }
   var track=botFanTargets(enemy,36),wall={checked:0,wall:Infinity};
   var covered=0;
   for(var i=2;i<track.length;i++)
   {
      if(botDirectImpact(enemy,p,track[i],1,32,wall)>0) { covered++; }
   }
   if(covered<4) { return true; }
   if(!longWait || !contested) { return false; }
   // A clear shot at constant speed is not a guaranteed finish. Avoid
   // counting multiple similar straight forecasts as independent escapes.
   // Evaluate deliberate turns forward and backward until the intercept.
   var heading=(enemy._rotation-90)*Math.PI/180;
   var start={x:enemy._x,y:enemy._y,angle:heading,cos:Math.cos(heading),sin:Math.sin(heading)};
   var reach=Math.min(33,hit+9);
   for(var m=-1;m<=1;m+=2)
   {
      var missed=0;
      for(var d=-1;d<=1;d+=2)
      {
         var q=start,path=[q];
         for(var t=1;t<=reach+1;t++)
         {
            var z=botDrivePose(q,m,d);
            if(!z.blocked) { q=z; }
            path.push(q);
         }
         if(botDirectImpact(enemy,p,path,1,reach,wall)<=0) { missed++; }
      }
      if(missed==2 || (missed && botSlotDelay()>150)) { return true; }
   }
   return covered<6;
}

// During a reversing duel, compute a short safe steering prefix while
// the barrel is still rotating. Recheck the shot on the following input.
function botRetreatPrefix(enemy)
{
   if(!_root.sameFrame || !enemy.alive || !enemy.ready || myTank.remoteControlling ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      botZones.length || botUnwantedCrates.length || botRays.length!=botWideTracks.length ||
      botLane || botFieldPlan || botRays.length>4 || !enemy.bulletsFired ||
      _root.tacticsShieldActive(enemy)) { return; }
   var follow=botRetreatTick==botTick-1 && myTank.bulletsFired==2;
   if(!follow && (myTank.bulletsFired!=1 || botReverseRun<3 || botTick-botLastShot>6)) { return; }
   var p=botCurrentPose(),s=_root.SCALE,x=enemy._x-p.x,y=enemy._y-p.y;
   var gap=Math.hypot(x,y)/s,turn=botDifference(botBearing(x,y),myTank._rotation);
   if(gap<0.75 || gap>1.25 || Math.abs(turn)>26 || Math.abs(turn)<6 ||
      Math.abs(botDifference(botBearing(-x,-y),enemy._rotation))>26 ||
      !botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
   var d=turn>0 ? 1 : -1;
   for(var t=1;t<=12;t++)
   {
      p=botDrivePose(p,-1,t<=2 ? d : 0);
      if(p.blocked || botBendMargin(p,t,true)<1.08 || botFieldRoom(p,t)<1.08) { return; }
   }
   return {move:-1,turn:d,fire:false,reason:"retreat-steer"};
}


// Pursue a sustained lateral run only on a clear approach. Predict from
// the post-drive muzzle, using the same-frame flight clock. A brake or
// turn immediately hands control back to the close-combat planner.
function botSweepRun(enemy)
{
   if(!_root.sameFrame || !enemy.alive || botRunTicks<2 || Math.abs(botEnemyLastTurn)>0.3 ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      myTank.remoteControlling || !myTank.ready || !myTank.triggerReleased ||
      botPendingShot || botTips.length || botZones.length || botUnwantedCrates.length ||
      botRays.length!=botWideTracks.length || enemy.bulletsFired || myTank.bulletsFired>1 ||
      botLane || botFieldPlan || botBreakout || botPocketCommands.length ||
      botPickupCrate || _root.tacticsShieldActive(enemy)) { return; }
   var h=botCurrentPose(),s=_root.SCALE,x=enemy._x-h.x,y=enemy._y-h.y;
   var gap=Math.hypot(x,y)/s,v=Math.hypot(botEnemyVX,botEnemyVY)/s;
   if(gap<0.82 || gap>2.5 || v<0.028 ||
      Math.abs(x*botEnemyVY-y*botEnemyVX)<0.52*gap*v*s*s ||
      Math.abs(botDifference(botBearing(-x,-y),enemy._rotation))<53 ||
      !botSightClear(h.x,h.y,enemy._x,enemy._y)) { return; }
   var track=botEnemyPaceTrack(enemy,64,1);
   var best,high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      var p=botDrivePose(h,1,turn);
      if(p.blocked || botEdgeCost(p)>0.04 || botPocketCost(enemy,p.x,p.y)>0) { continue; }
      var near=Infinity,eta=0,angle=0,aim=0;
      for(var t=1;t<=64;t++)
      {
         var q=track[t],dx=(q.x-p.x)/s,dy=(q.y-p.y)/s;
         var length=4.5/16+t*_root.BULLETSPEED/50;
         var a=dx-p.cos*length,b=dy-p.sin*length;
         var miss=a*a+b*b;
         if(miss<near) { near=miss;eta=t; }
         if(!aim && Math.hypot(dx,dy)<=length+0.045) { aim=t; }
      }
      if(!aim) { aim=64; }
      var dest=track[aim];
      if(!botSightClear(p.x,p.y,dest.x,dest.y)) { continue; }
      angle=Math.abs(botDifference(botBearing(dest.x-p.x,dest.y-p.y),p.angle*180/Math.PI+90));
      var fire=near<0.011 && eta<=38 && (!myTank.bulletsFired || botTick-botLastShot>=14);
      if(angle>84 && !fire) { continue; }
      var score=fire ? 6-near*150-eta*0.02 : -angle;
      if(score<=high || !botRushSafe(h,1,turn,15)) { continue; }
      if(fire)
      {
         var line=botProjectedTrail(p,eta);
         var end=line[eta];
         if(Math.hypot(end.x-track[eta].x,end.y-track[eta].y)>0.11*s) { continue; }
         if(myTank.bulletsFired && !(botShotSpread(enemy,p,eta+4).fresh&1)) { fire=false;score=-angle; }
      }
      if(score>high) { best={move:1,turn:turn,fire:fire,direct:true,impact:eta};high=score; }
   }
   return best;
}

// Reuse the selected movement when a wall masks the rival. Evaluate
// ricochets against reachable poses, including reversing out of cover.
// Never reserve a steering input or displace a survival manoeuvre.
function botBankNet(enemy,cmd)
{
   if(!_root.sameFrame || !enemy.alive || myTank.remoteControlling ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      !myTank.ready || !myTank.triggerReleased || botPendingShot || botTips.length ||
      botZones.length || botRays.length!=botWideTracks.length ||
      botLastShot<0 || botTick-botLastShot<72 ||
      myTank.bulletsFired>_root.settingsMaxBullets-3 || _root.tacticsShieldActive(enemy)) { return; }
   var p=botDrivePose(botCurrentPose(),cmd.move,cmd.turn),s=_root.SCALE;
   var gap=Math.hypot(enemy._x-p.x,enemy._y-p.y)/s;
   if(p.blocked || gap<1.35 || gap>3.1 || botFieldRoom(p,1)<1.35 ||
      botSightClear(p.x,p.y,enemy._x,enemy._y)) { return; }
   var line=botProjectedTrail(p,105),nearest=Infinity;
   for(var k=1;k<=105;k++)
   {
      var q=line[k],dx=(q.x-enemy._x)/s,dy=(q.y-enemy._y)/s;
      if(k<=84) { nearest=Math.min(nearest,dx*dx+dy*dy); }
      if(k>5 && _root.tacticsClearance(line,k,p.x,p.y,p.cos,p.sin,s)<1.6) { return; }
   }
   if(nearest>0.11) { return; }
   var paths=botFanTargets(enemy,86),hits=0,fresh=0,count=0,eta=99;
   for(var i=0;i<paths.length;i++)
   {
      for(var t=3;t<=84;t++)
      {
         var dest=paths[i][t+1],x=(line[t].x-dest.x)/s,y=(line[t].y-dest.y)/s;
         if(x*x+y*y>0.023) { continue; }
         hits|=1<<i;
         var occupied=false;
         for(var j=0;j<botRays.length && !occupied;j++)
         {
            var r=botRays[j];
            if(!r.own) { continue; }
            for(var a=1;a<=t+1 && a+r.offset<=r.end;a++)
            {
               var b=r.points[a+r.offset],target=paths[i][a];
               var u=b.x-target.x,v=b.y-target.y;
               if(u*u+v*v<0.026*s*s) { occupied=true;break; }
            }
         }
         if(!occupied) { count++;fresh|=1<<i;eta=Math.min(eta,t); }
         break;
      }
   }
   if(count<3 || !(fresh&3) || !(fresh&476) || eta>60 && count<5) { return; }
   if(!(hits&32) && !((fresh&28) && (fresh&448))) { return; }
   return {move:cmd.move,turn:cmd.turn,impact:eta,bank:true,fire:true};
}

// In a one-cell pocket the far side of the exit can shoot down our
// lane before our hull can clear the bend. Use the wall opposite that
// bend as a reflector. Work in exit / side coordinates, never map IDs.
function botCornerFan(enemy)
{
   if(!_root.sameFrame || !enemy.alive || botTick>32 || myTank.remoteControlling ||
      myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      botZones.length || botUnwantedCrates.length || botTips.length ||
      botRays.length!=botWideTracks.length || _root.tacticsShieldActive(enemy)) { return; }
   var s=_root.SCALE,h=botCurrentPose();
   if(botTick<=3 && !botCornerStart && !botRays.length)
   {
      var cell=_root.tacticsCell(myMaze,h.x,h.y);
      var ways=_root.tacticsExits(myMaze,cell.x,cell.y);
      if(ways.length!=1 || botSightClear(h.x,h.y,enemy._x,enemy._y)) { return; }
      var fx=ways[0].x-cell.x,fy=ways[0].y-cell.y;
      var dx=(enemy._x-h.x)/s,dy=(enemy._y-h.y)/s;
      var side=fx*dy-fy*dx>0 ? 1 : -1;
      var ux=-side*fy,uy=side*fx;
      if(Math.abs(dx*fx+dy*fy-1)>0.22 || Math.abs(dx*ux+dy*uy-1)>0.22 ||
         !botSightClear(h.x+s*fx,h.y+s*fy,enemy._x,enemy._y) ||
         h.cos*ux+h.sin*uy> -0.5 || h.cos*fx+h.sin*fy>0.35) { return; }
      botCornerStart={x:h.x,y:h.y,fx:fx,fy:fy,ux:ux,uy:uy,turn:side};
   }
   var leg=botCornerStart;
   if(!leg || leg.done) { return; }
   if(myTank.bulletsFired>=2 || Math.hypot(h.x-leg.x,h.y-leg.y)>s*0.20 ||
      botLaneHit(botRays,h,4,13,1.45) || botSightClear(h.x,h.y,enemy._x,enemy._y))
   { leg.done=true;return; }
   // The recent friendly muzzle trace overlaps the padded hull for a
   // few ticks. Never skip those ticks for an incoming enemy shot.
   for(var i=0;i<botRays.length;i++)
   {
      if(!botRays[i].own && botLaneHit([botRays[i]],h,1,3,1.45))
      { leg.done=true;return; }
   }
   var p=botDrivePose(h,0,leg.turn);
   var forward=p.cos*leg.fx+p.sin*leg.fy,across=p.cos*leg.ux+p.sin*leg.uy;
   if(p.blocked || across> -0.62 || botFieldRoom(p,1)<1.05) { leg.done=true;return; }
   var action={move:0,turn:leg.turn,fire:false};
   if(!myTank.ready || !myTank.triggerReleased || botPendingShot || forward<0.35) { return action; }
   if(myTank.bulletsFired && leg.first==undefined) { leg.done=true;return; }
   var line=botProjectedTrail(p,86);
   for(var t=1;t<line.length;t++)
   {
      var q=line[t],x=(q.x-leg.x)/s,y=(q.y-leg.y)/s;
      var along=leg.fx*x+leg.fy*y,lateral=leg.ux*x+leg.uy*y;
      if(lateral<0.99) { continue; }
      var approach=((enemy._x-leg.x)*leg.fx+(enemy._y-leg.y)*leg.fy)/s;
      // At the opponent's original lateral depth, separate the two
      // crossings by at least a hull half-width plus a steering margin.
      // Against a rush, cover the near edge before sweeping deeper.
      if(along>=(approach<0.9 ? 0.68 : 0.82) && along<1.56 && (!myTank.bulletsFired || along-leg.first>0.27))
      {
         action.fire=action.bank=true;action.impact=t;action.split=approach<0.9;
         action.crossing=along;
      }
      break;
   }
   return action;
}



// Measure round trips, not just movement since the last anchor.
function botObserveLoop(enemy)
{
   var h=botLoopHistory,s=_root.SCALE,p=botCurrentPose();
   if(!enemy.alive || !_root.sameFrame || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet")
   { h.length=0;botLoopRoute=undefined;botLooping=false;return; }
   var prev=h[h.length-1];
   var travel=prev ? prev.travel+Math.hypot(p.x-prev.x,p.y-prev.y)/s : 0;
   h.push({x:p.x,y:p.y,travel:travel});
   if(h.length>56) { h.shift(); }
   var net=Math.hypot(p.x-h[0].x,p.y-h[0].y)/s;
   var walked=travel-h[0].travel;
   botLooping=h.length>=48 && botTick-botLastShot>42 && net<0.46 &&
      (walked-net>0.3 || net<0.13 && botTick-botLastShot>70);
}

// Compare interception times along each predicted enemy route. An old
// round already covering a route makes duplicating it less useful.
function botPressureAim(enemy,here,drive)
{
   if(!myTank.ready || !myTank.triggerReleased || botPendingShot ||
      myTank.bulletsFired>=_root.settingsMaxBullets-1 || _root.tacticsShieldActive(enemy)) { return; }
   var s=_root.SCALE,paths=botFanTargets(enemy,66),covered=[],pressed=false;
   for(var i=0;i<paths.length;i++)
   {
      for(var j=0;j<botRays.length;j++)
      {
         var r=botRays[j];
         if(!r.own) { continue; }
         for(var t=1;t<=64 && t+r.offset<=r.end;t+=2)
         {
            var q=r.points[t+r.offset],u=q.x-paths[i][t].x,v=q.y-paths[i][t].y;
            if(u*u+v*v<0.032*s*s) { covered[i]=true;pressed=true;break; }
         }
         if(covered[i]) { break; }
      }
   }
   var best,high=0;
   for(var d=-1;d<=1;d++)
   {
      var p=botDrivePose(here,drive.move,d);
      if(p.blocked || botFieldRoom(p,1)<1.2 || d!=drive.turn && botLaneHit(botRays,p,2,19,1.35)) { continue; }
      var trail=botProjectedTrail(p,64),fresh=0,score=0,eta=65,main=false;
      for(i=0;i<paths.length;i++)
      {
         if(covered[i]) { continue; }
         var miss=Infinity,at;
         for(t=2;t<=64;t++)
         {
            var a=paths[i][t+1],x=trail[t].x-a.x,y=trail[t].y-a.y;
            if(x*x+y*y<miss) { miss=x*x+y*y;at=t; }
         }
         if(miss>0.019*s*s) { continue; }
         fresh++;eta=Math.min(eta,at);
         if(i<2 || i==5) { main=true; }
         score+=(i<2 ? 1.5 : 1)*(1-miss/(0.04*s*s));
      }
      if(fresh<3 || !main && !pressed || !main && fresh<4) { continue; }
      score-=eta*0.022;
      if(score<=high) { continue; }
      var direct=botSightClear(p.x,p.y,enemy._x,enemy._y) &&
         (enemy._x-p.x)*p.cos+(enemy._y-p.y)*p.sin>0;
      best={move:drive.move,turn:d,fire:true,direct:direct,bank:!direct,impact:eta,reason:pressed ? "cross-pressure" : "loop-shot"};
      high=score;
   }
   return best;
}

function botBreakLoop(enemy,order,standing)
{
   if(!enemy.alive || !botLoopHistory.length || botTips.length || botZones.length ||
      botUnwantedCrates.length || myTank.remoteControlling || botRays.length!=botWideTracks.length ||
      order.fire || botTick-botLastShot<18 || botTick<65)
   { botLoopRoute=undefined;return; }
   var here=botCurrentPose(),s=_root.SCALE,gap=Math.hypot(here.x-enemy._x,here.y-enemy._y)/s;
   if(gap<1.12 || gap>3.2 || botLaneHit(botRays,here,1,12,1.35))
   { botLoopRoute=undefined;return; }
   var route=botLoopRoute;
   if(route && (route.tick!=botTick-1 || route.rounds!=enemy.bulletsFired ||
      !botLaneCheck(here,route.path,0,route.path.length+12))) { route=botLoopRoute=undefined; }
   if(!route && !botLooping && !(myTank.bulletsFired && botTick-botLastShot>=24 && botTick%4==0)) { return; }
   var drive=route ? route.path[0] : order.action;
   var aim=botPressureAim(enemy,here,drive);
   // A changed firing angle must still allow the remaining escape.
   if(aim && aim.turn!=drive.turn && (botFieldPlan || botLane || route))
   {
      var tail=route ? route.path.slice(1) : botFieldPlan ? botFieldPlan.path.slice() : botLane.commands.slice(botLane.index);
      tail.unshift(aim);
      if(!botLaneCheck(here,tail,0,Math.max(24,tail.length+6))) { aim=undefined; }
   }
   if(aim && (botLooping || route || aim.reason=="cross-pressure") &&
      botGuardCrates(enemy,aim,standing,true)==aim)
   { botLoopRoute=undefined;return aim; }
   if(!route && botLooping && !botFieldPlan && botTick>=botLoopRetry)
   {
      botLoopRetry=botTick+7;
      // Protect a clear firing lane. Do not trade it for distance travelled.
      var hasLine=botSightClear(here.x,here.y,enemy._x,enemy._y);
      var high=0.48,best,originRisk=botBlindRisk(here.x,here.y);
      for(var m=-1;m<=1;m+=2)
      {
         for(var d=-1;d<=1;d++)
         for(var pivot=0;pivot<=16;pivot+=8)
         {
            var p=here,path=[];
            for(var t=1;t<=32;t++)
            {
               var turn=t<=Math.max(8,pivot) ? d : 0; var move=t<=pivot ? 0 : m;
               p=botDrivePose(p,move,turn);
               if(p.blocked || botFieldRoom(p,t)<1.16) { break; }
               path.push({move:move,turn:turn,fire:false,reason:"loop-flank"});
               if(t<pivot+8 || t%4 || botLaneHit(botRays,p,t+1,t+16,1.35)) { continue; }
               var angle=Math.abs(botDifference(botBearing(enemy._x-p.x,enemy._y-p.y),p.angle*180/Math.PI+90));
               var open=botSightClear(p.x,p.y,enemy._x,enemy._y);
               if(hasLine && !open || open && enemy.ready && angle>40) { continue; }
               var reach=Math.hypot(p.x-enemy._x,p.y-enemy._y)/s;
               if(reach<0.98 || reach>gap+0.6) { continue; }
               var score=Math.hypot(p.x-here.x,p.y-here.y)/s+(open ? 0.55 : 0)+0.35*(1-angle/90);
               score+=0.65*(gap-reach);
               if(!open && reach>gap+0.12) { continue; }
               score-=botPocketCost(enemy,p.x,p.y)+botBlindRisk(p.x,p.y)-originRisk;
               if(score>high && botLaneExposure(here,enemy,path,0)<0.16 && botLaneCheck(here,path,0,t+14))
               { high=score;best=path.slice(); }
            }
         }
      }
      if(best) { route=botLoopRoute={path:best,rounds:enemy.bulletsFired}; }
   }
   if(!route) { return; }
   var cmd=route.path.shift();
   if(botGuardCrates(enemy,cmd,standing,true)!=cmd) { botLoopRoute=undefined;return; }
   route.tick=botTick;
   if(!route.path.length) { botLoopRoute=undefined; }
   return cmd;
}


