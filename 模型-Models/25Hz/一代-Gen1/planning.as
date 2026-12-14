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
   if(h.length>7) { h.shift(); }
   botJam=0;
   if(h.length<5) { return; }
   var travel=0; var rotation=0; var contacts=0;
   for(var i=1;i<h.length;i++)
   {
      travel+=Math.abs(h[i].x-h[i-1].x)+Math.abs(h[i].y-h[i-1].y);
      rotation+=Math.abs(botDifference(h[i].a,h[i-1].a));
      if(h[i].hit) { contacts++; }
   }
   var net=(Math.abs(myTank._x-h[0].x)+Math.abs(myTank._y-h[0].y))/_root.SCALE;
   if(net<0.09 && Math.abs(botDifference(myTank._rotation,h[0].a))<12 &&
      (contacts>=2 || rotation>24 || travel>0.19*_root.SCALE)) { botJam=1; }
}

function botProjectedTrail(pose)
{
   var s=_root.SCALE;
   var v=s*_root.BULLETSPEED/(50*_root.BULLETHITCHECKINTERVALS);
   var p={x:pose.x+pose.cos*s*4.5/16,y:pose.y+pose.sin*s*4.5/16,vx:v*pose.cos,vy:v*pose.sin};
   var trail=[{x:p.x,y:p.y}];
   for(var i=1;i<=15;i++)
   {
      _root.tacticsAdvanceProjectile(p,_root.BULLETHITCHECKINTERVALS);
      trail.push({x:p.x,y:p.y,armed:true});
   }
   return trail;
}

// Branch over nine legal inputs. Beyond the first turn segment, coast or brake.
// Score the narrowest point and keep the number of distinct safe continuations.
function botRoutes(start,tracks,action,delay,limit)
{
   var best; var high=-Infinity; var open=0;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var pose=start; var margin=9; var usable=0;
         for(var t=1;t<=limit;t++)
         {
            var steer=t<=3 ? turn : 0;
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
      var paths=botRoutes(next,tracks,action,1,12);
      var close=action.closeShot || action.impact>0 && action.impact<=4;
      if(paths.best==undefined && !close && !locked && action.direct &&
         action.impact>0 && action.impact<=5 && enemy.alive &&
         botSafety(botTracks,action.move,action.turn,3,action.impact+1)>=1.35 &&
         myTank.bulletsFired<_root.settingsMaxBullets-1 && botFinalSlot(enemy,action))
      {
         // Do not discard an immediate finish merely because the long
         // constant-input rollout runs out of space after impact.
         paths=botRoutes(next,tracks,action,1,Math.max(5,action.impact+2));
      }
      if(paths.best==undefined && !close && !locked && action.direct && action.impact>0 &&
         action.impact<=13 && botStillTicks>=2 && enemy.alive)
      {
         // The verified shot cannot return before impact. Check only
         // live threats up to that point, then replan next tick.
         var live=[];
         for(var k=0;k<botTracks.length;k++)
         {
            if(!botTracks[k].unfired) { live.push(botTracks[k]); }
         }
         var x=enemy._x-next.x; var y=enemy._y-next.y;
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
         botCommit={order:paths.best,until:botTick+2,stock:myTank.bulletsFired};
      }
      return result;
   }
   if(locked || botDecision=="disengage" || botDecision=="clear-wall" || botDecision=="avoid-crate") { return result; }
   if(botCommit!=undefined && botTick<=botCommit.until && myTank.bulletsFired>botCommit.stock)
   {
      var follow=botCommit.order;
      var margin=botSafety(botTracks,follow.move,follow.turn,2,8);
      if(margin>=1.28 && botSafety(botTracks,action.move,action.turn,2,8)<1.16)
      {
         botDecision="follow";
         result.action=follow;
         return result;
      }
   }
   if(botJam && botDecision!="evade" && !action.realign)
   {
      var free=botRoutes(here,botTracks,action,0,8);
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
   var frames=Math.min(28,Math.ceil(gap*50/_root.BULLETSPEED)+4);
   var straight=botEnemyPaceTrack(enemy,frames+2,1);
   var brake=botEnemyPaceTrack(enemy,frames+2,0.25);
   var curve=botEnemyTrack(enemy,frames+2);
   var original=botSafety(botTracks,order.move,order.turn,2,5);
   var best; var high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      for(var move=-1;move<=1;move++)
      {
         var next=botDrivePose(here,move,turn);
         if(next.blocked) { continue; }
         var safe=botSafety(botTracks,move,turn,2,5);
         if(safe<Math.max(1.18,Math.min(1.8,original)-0.08)) { continue; }
         var cx=next.cos; var cy=next.sin;
         var fx=next.x+s*cx*4.5/16;
         var fy=next.y+s*cy*4.5/16;
         var vx=cx*_root.BULLETSPEED*s/50; var vy=cy*_root.BULLETSPEED*s/50;
         var first=Infinity; var second=Infinity; var third=Infinity;
         var eta=0;
         for(var t=1;t<=frames;t++)
         {
            fx+=vx; fy+=vy;
            var a=straight[t+1]; var b=brake[t+1]; var c=curve[t+1];
            var q=(fx-c.x)*(fx-c.x)+(fy-c.y)*(fy-c.y);
            if(q<third) { third=q; eta=t; }
            first=Math.min(first,(fx-a.x)*(fx-a.x)+(fy-a.y)*(fy-a.y));
            second=Math.min(second,(fx-b.x)*(fx-b.x)+(fy-b.y)*(fy-b.y));
         }
         var worst=Math.max(first,second,third)/(s*s);
         var middle=(first+second+third-Math.max(first,second,third)-Math.min(first,second,third))/(s*s);
         if(middle>0.024 || eta>6 && worst>0.056 || (slots==2 && eta>13)) { continue; }
         var score=-11*middle-3*Math.min(0.1,worst)-eta*0.041+Math.min(2,safe)*0.20;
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


// A single direct duel owns the trigger. A blocked line remains a bank-shot
// problem. A committed escape can still fire without changing its controls.
// Native steering is quantized to ten degrees. Allow half a step of
// angular error and half a frame of travel, capped inside the hull.
function botCloseExchange(enemy,route,standing)
{
   if(!enemy.alive || myTank.currentWeapon!="bullet" || enemy.currentWeapon!="bullet" ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   var s=_root.SCALE; var here=botCurrentPose();
   var x=enemy._x-here.x; var y=enemy._y-here.y;
   var gap=Math.sqrt(x*x+y*y)/s;
   if(gap>1.45 || !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return undefined; }
   var slots=_root.settingsMaxBullets-myTank.bulletsFired;
   if(slots<=0) { return {move:route.move,turn:route.turn,fire:false,pocket:route.pocket}; }
   var stable=botStillTicks>=2 || botTick<=3 && botStillTicks>0;
   var locked=botDecision=="avoid-crate" || botDecision=="pickup" || route.pocket!=undefined || botPocketCommands.length>0;
   var limit=Math.min(27,Math.ceil(gap*50/_root.BULLETSPEED)+8);
   var curve=botEnemyTrack(enemy,limit+2);
   var brake=botEnemyPaceTrack(enemy,limit+2,0.35);
   var ready=myTank.triggerReleased && _root.weaponReady(myTank,"bullet");

   var original=botSafety(botTracks,route.move,route.turn,1,4);
   var best; var high=-Infinity;
   for(var turn=-1;turn<=1;turn++)
   {
      var same=turn==route.turn;
      if(!same && locked) { continue; }
      var next=botDrivePose(here,route.move,turn);
      if(next.blocked) { continue; }
      var angle=next.angle*180/Math.PI+90;
      var error=Math.abs(botDifference(botBearing(x,y),angle));
      var shot=false; var miss=Infinity; var time=0; var slow=Infinity;
      if(ready && error<48)
      {
         var aim=botMeasureAim(next,curve,limit,brake);
         var vx=aim.vx; var vy=aim.vy;
         miss=Math.sqrt(aim.miss)/s;
         slow=Math.sqrt(aim.slow)/s;
         time=aim.time;
         var radius=stable ? Math.min(0.15,Math.sqrt(0.0021+gap*gap*0.0077)) : (time<=5 ? 0.13 : 0.095);
         var cadence=time<=4 ? 2 : 3;
         var urgent=slots==1 || time<=5 || stable && gap<=1.15;
         // Conserve the last slot when a matching shot is still on its way.
         if(slots<=2 && time>4 && botPreviousHeading!=undefined &&
            Math.abs(botDifference(angle,botPreviousHeading))<5) { cadence=8; }
         shot=miss<=radius && (time<=5 || slow<0.18) &&
            (route.fire || urgent && (botLastShot<=0 || botTick-botLastShot>=cadence)) &&
            botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity});
      }
      if(!same && !shot && (!stable && gap>1.12 || botDecision=="evade" && original<1.5)) { continue; }
      // When turning in place would lose the race, keep the escape throttle
      // and require only the immediate part of the new arc to stay clear.
      var pivot=gap<=1.16 && error>12 && !shot;
      if(!same && pivot && botSafety(botTracks,route.move,turn,1,5)<1.12) { continue; }
      if(!same && !pivot && botSafety(botTracks,route.move,turn,1,4)<Math.max(1.12,Math.min(2,original)-0.05)) { continue; }
      var score=(same ? 0.5 : 0)-error;
      if(shot) { score=100-90*miss-12*slow-time*0.1+(same ? 0.7 : 0); }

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

// Ballistic traces live on the game's projectile objects. Discard a trace on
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
            _root.tacticsAdvanceProjectile(p,steps);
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
   var earliest=to+1; var s=_root.SCALE; var pad=s*0.51;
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
   if(t<=15 && botManeuverMargin(botWideTracks,t,pose)<1.28) { return false; }
   var s=_root.SCALE;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j]; var k=t+ray.offset;
      if(k>=ray.start && k<=ray.end && _root.tacticsClearance(ray.points,k,pose.x,pose.y,pose.cos,pose.sin,s)<1.35) { return false; }
   }
   return true;
}
// Check a complete manoeuvre and its stopping point, not only the initial key.
// sync25 applies the first command in this tick.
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

function botLaneSearch(here,deadline,until,route,enemy,standing)
{
   var best; var score=Infinity;
   // Test straight exits first. In a corridor drive to the opening before
   // turning. In open ground either a short arc or a pivot can be faster.
   var options=[0,3,5,9,13,16,21,26];
   for(var i=0;i<options.length;i++)
   {
      var lead=options[i];
      if(lead>=deadline-4 || lead>=score) { break; }
      for(var m=1;m>=-1;m-=2)
      {
         var prefix=[]; var pose=here;
         var drive={move:m,turn:0,fire:false};
         for(var j=0;j<lead;j++)
         {
            pose=botDrivePose(pose,m,0);
            if(pose.blocked || !botLaneSafe(pose,j+1)) { break; }
            prefix.push(drive);
         }
         if(prefix.length<lead) { continue; }
         for(var a=0;a<(lead ? 4 : 13);a++)
         {
            var steer=a%2==0 ? 1 : -1;
            var rotating=a<2 ? 4 : (a<4 ? 9 : (a<6 ? 3 : (a<8 ? 6 : 0)));
            if(a>=9) { rotating=a<11 ? 8 : 9; }
            var arc=a>=4;
            var p=pose; var commands=prefix.slice();
            var turn={move:arc ? m : 0,turn:steer,fire:false};
            var stop=Math.min(deadline-1,lead+rotating+16,score+3);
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
               if(botLaneHit(botRays,p,t+1,until,1.85)) { continue; }
               if(botGuardCrates(enemy,commands[0],standing,true)!=commands[0]) { break; }
               score=value;
               best=commands.slice();
               break;
            }
         }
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
       !botLaneCheck(here,plan.commands,plan.index,Math.max(19,plan.until-botTick))) ||
      botGuardCrates(enemy,plan.commands[plan.index],standing,true)!=plan.commands[plan.index]))
   {
      plan=botLane=undefined;
   }
   // Resume pressure once both stopping and the new attacking move
   // clear the crossing. Never release straight into a wall correction.
   if(plan && enemy.alive && plan.index>=3 && !botJam && botDecision!="wall-exit" &&
      botDecision!="clear-wall" && (order.fire || botDecision=="attack" || botDecision=="intercept") &&
      !botLaneHit(botRays,here,1,18,1.4) && botSafety(botTracks,route.move,route.turn,3,10)>=1.55)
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
      if(enemy.alive && order.fire && route.impact<=5) { return order; }
      var active=enemy.alive && (moving || order.fire);
      var special=active && botClosingLane(here,route);
      if(active && !special && botRays.length<2) { return order; }
      var time=botLaneHit(botRays,here,1,active ? 20 : Infinity,active && !special ? 1.25 : (enemy.alive ? 0.60 : 1.2));
      if(time<6) { return order; }
      var crossing=false;
      if(enemy.alive)
      {
         if(moving || time<=15 || order.fire)
         {
            if(time>20) { return order; }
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
      var until=Math.max(time+13,38);
      var commands;
      if(crossing) { commands=botCrossing(here,enemy,standing,time); }
      else if(enemy.alive && moving && route.move<0 && time<=13)
      {
         commands=botBend(here,enemy,standing);
      }
      var narrow=commands!=undefined;
      if(!narrow && !crossing) { commands=botLaneSearch(here,time,until,route,enemy,standing); }
      if(commands==undefined) { botLaneRetry=botTick+2; return order; }
      plan=botLane={commands:commands,index:0,narrow:narrow,until:botTick+until};
   }
   if(order.fire && !plan.narrow && !botLaneHit(botRays,here,1,8,1.2))
   {
      var first=plan.commands[plan.index];
      plan.commands[plan.index]=route;
      if(!botLaneCheck(here,plan.commands,plan.index,Math.max(19,plan.until-botTick))) { plan.commands[plan.index]=first; }
   }
   var aim=botLaneFire(enemy,order,plan,standing);
   var action=plan.commands[plan.index++];
   plan.tick=botTick;
   botDecision=aim!=undefined ? "lane-fire" : "lane-escape";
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
   var index=plan.index; var cmd=plan.commands[index]; var route=order.action;
   if(!enemy.alive || !myTank.triggerReleased || !_root.weaponReady(myTank,"bullet") ||
      _root.tacticsShieldActive(enemy)) { return undefined; }
   if(order.fire && route.move==cmd.move && route.turn==cmd.turn) { return route; }
   var here=botCurrentPose(); var s=_root.SCALE;
   var dx=enemy._x-here.x; var dy=enemy._y-here.y;
   var gap=Math.sqrt(dx*dx+dy*dy)/s;
   if(gap>4.55 || !order.fire && gap>1.45 && botCooldown>0 && (myTank.bulletsFired>=3 || botTick-botLastShot<8) ||
      Math.abs(botDifference(botBearing(dx,dy),myTank._rotation))>48 ||
      !_root.tacticsLine(here.x,here.y,enemy._x,enemy._y)) { return undefined; }
   var limit=Math.min(56,Math.ceil(gap*50/_root.BULLETSPEED)+6);
   var track=botEnemyTrack(enemy,limit+2);
   var best; var high=-Infinity;
   for(var i=0;i<(plan.narrow ? 1 : 3);i++)
   {
      var turn=i==0 ? cmd.turn : (cmd.turn+i+1)%3-1;
      var next=botDrivePose(here,cmd.move,turn);
      if(next.blocked) { continue; }
      var sample=botMeasureAim(next,track,limit);
      var vx=sample.vx; var vy=sample.vy; var miss=sample.miss; var time=sample.time;
      var radius=botStillTicks>=2 || botTick<=3 && botStillTicks>0 ? Math.min(0.15,Math.sqrt(0.0021+gap*gap*0.0077)) : (time<=5 ? 0.13 : 0.095);
      if(miss>radius*radius*s*s || !order.fire && botLastShot>0 && botTick-botLastShot<(time<=4 ? 2 : 3)) { continue; }
      if(time>5 && myTank.bulletsFired>=3 && botTick-botLastShot<6) { continue; }
      var score=-miss/(s*s)+(i==0 ? 0.001 : 0);
      if(score<=high) { continue; }
      var aim={move:cmd.move,turn:turn,fire:true,direct:true,impact:time};
      if(!botDirectRayClear(next,vx,vy,time,{checked:0,wall:Infinity}) ||
         gap>1.45 && !botConfirmShot(enemy,aim)) { continue; }
      if(i!=0)
      {
         if(botGuardCrates(enemy,aim,standing,true)!=aim) { continue; }
         plan.commands[index]=aim;
         var safe=botLaneCheck(here,plan.commands,index,Math.max(19,plan.until-botTick));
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
   var s=_root.SCALE; var speed=s*_root.BULLETSPEED/50;
   var x=pose.x+pose.cos*s*4.5/16; var y=pose.y+pose.sin*s*4.5/16;
   var vx=pose.cos*speed; var vy=pose.sin*speed; var miss=Infinity; var slow=Infinity; var time=0;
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
   for(var base=0;base<8;base+=stride)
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
               var p=parent.pose; var margin=parent.margin;
               for(var t=1;t<=stride;t++)
               {
                  p=botDrivePose(p,m,d);
                  if(p.blocked) { break; }
                  for(var j=0;j<botRays.length;j++)
                  {
                     var r=botRays[j]; var at=r.offset+base+t+1;
                     if(at<r.start || at>r.end) { continue; }
                     var q=r.points[at]; var x=(q.x-p.x)/s; var y=(q.y-p.y)/s;
                     if(Math.abs(x)>0.5 || Math.abs(y)>0.5) { continue; }
                     var u=x*p.cos+y*p.sin; var v=Math.abs(y*p.cos-x*p.sin);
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


// Native input is applied before the next projectile step.
function botImminent(here,route)
{
   var p=botDrivePose(here,route.move,route.turn);
   if(p.blocked) { return false; }
   if(botDirectCollision(p,2)) { return true; }
   var end=route.move<0 ? 5 : 4;
   if(!botLaneHit(botRays,p,3,end,1.9)) { return false; }
   return !botCanSurvive(p,3,{left:48,end:end});
}

function botDirectCollision(p,t)
{
   var s=_root.SCALE;
   for(var j=0;j<botRays.length;j++)
   {
      var ray=botRays[j]; var at=ray.offset+t;
      if(at<ray.start || at>ray.end) { continue; }
      var point=ray.points[at];
      var x=(point.x-p.x)/s; var y=(point.y-p.y)/s;
      var u=x*p.cos+y*p.sin; var v=Math.abs(y*p.cos-x*p.sin);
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
   for(var t=1;t<=time+12;t++)
   {
      var q=botDrivePose(p,route.move,t<=5 ? route.turn : 0);
      if(!q.blocked) { p=q; }
      if(botDirectCollision(p,t+1)) { return true; }
   }
   return false;
}

// A narrow corridor can require countersteering before straightening.
// Test the oriented hull, including the nose, against all observed balls.
function botBendMargin(p,t)
{
   var s=_root.SCALE; var margin=1.6;
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j]; var at=r.offset+t;
      if(at<r.start || at>r.end) { continue; }
      var q=r.points[at]; var x=(q.x-p.x)/s; var y=(q.y-p.y)/s;
      if(Math.abs(x)>0.55 || Math.abs(y)>0.55) { continue; }
      var u=x*p.cos+y*p.sin; var v=Math.abs(y*p.cos-x*p.sin);
      margin=Math.min(margin,Math.max(Math.abs(u)/0.24,v/0.18));
      if(u>0) { margin=Math.min(margin,Math.max(u/0.31,v/0.045)); }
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
   var best; var high=1.05;
   for(var d=-1;d<=1;d+=2)
   {
      var first={move:-1,turn:d}; var second={move:-1,turn:-d}; var straight={move:-1,turn:0};
      if(botGuardCrates(enemy,first,standing,true)!=first) { continue; }
      for(var k=3;k<=8;k++)
      {
         for(var delta=-3;delta<=3;delta+=3)
         {
            var p=here; var margin=1.6; var path=[];
            for(var t=1;t<=18;t++)
            {
               var cmd=t<=k ? first : (t<=2*k+delta ? second : straight);
               p=botDrivePose(p,cmd.move,cmd.turn);
               if(p.blocked) { break; }
               margin=Math.min(margin,botBendMargin(p,t+1));
               if(margin<=high) { break; }
               path.push(cmd);
            }
            if(t>18) { high=margin; best=path; }
         }
      }
   }
   return best;
}

// A cluster on the same line leaves no gap for a late turn. Also watch
// a returning shot when backing away along its path.
function botClosingLane(p,route)
{
   var s=_root.SCALE; var first;
   var scale=50*_root.BULLETHITCHECKINTERVALS/(s*_root.BULLETSPEED);
   for(var j=0;j<botRays.length;j++)
   {
      var r=botRays[j]; var q=r.points[r.offset];
      var x=(p.x-q.x)/s; var y=(p.y-q.y)/s;
      var vx=q.vx*scale; var vy=q.vy*scale;
      var along=x*vx+y*vy;
      if(along<0.30 || along>1.95 || Math.abs(x*vy-y*vx)>0.21) { continue; }
      if(r.own && route.move<0 && along<1.25 && Math.abs(x*vy-y*vx)<0.065 && p.cos*vx+p.sin*vy< -0.965) { return true; }
      if(!r.own && r.end-r.offset>_root.BULLETLIFETIME-20)
      {
         if(first!=undefined && Math.abs(along-first.gap)<0.18 && vx*first.x+vy*first.y>0.999) { return true; }
         first={gap:along,x:vx,y:vy};
      }
   }
   return false;
}

function botReserveShot(enemy,cmd)
{
   if(!enemy.alive || _root.tacticsShieldActive(enemy)) { return false; }
   if(botFinalSlot(enemy,cmd)) { return true; }
   var next=botDrivePose(botCurrentPose(),cmd.move,cmd.turn);
   if(next.blocked) { return false; }
   var x=enemy._x-next.x; var y=enemy._y-next.y; var s=_root.SCALE;
   if(!cmd.direct || !(cmd.impact>0) || cmd.impact>14 || x*next.cos+y*next.sin<=0) { return false; }
   var lateral=Math.abs(botEnemyVX*next.sin-botEnemyVY*next.cos);
   // The lead becomes speculative if the opponent can brake and leave
   // the predicted line before impact. Keep the round for closer contact.
   return (cmd.impact<=7 || lateral*cmd.impact<0.4*s) &&
      _root.tacticsLine(next.x,next.y,enemy._x,enemy._y);
}

// Evaluate straight travel, both steering directions and countersteering
// after clearing the nearest corner. Validate the whole path in time.
function botCrossing(here,enemy,standing,time)
{
   var limit=Math.min(20,time+4); var best; var high=1.04;
   for(var m=-1;m<=1;m+=2)
   {
      for(var d=-1;d<=1;d++)
      {
         var first={move:m,turn:d,fire:false};
         if(botDrivePose(here,m,d).blocked || botGuardCrates(enemy,first,standing,true)!=first) { continue; }
         for(var k=2;k<=8;k++)
         {
            for(var mode=0;mode<2;mode++)
            {
               if(!d && mode==1) { continue; }
               var second={move:m,turn:mode==1 ? -d : 0,fire:false};
               var p=here; var margin=1.6;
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
      var ray=botRays[i]; var at=ray.offset+time;
      if(at<ray.start || at>ray.end || time>16) { continue; }
      if(_root.tacticsClearance(ray.points,at,here.x,here.y,here.cos,here.sin,_root.SCALE)>=1.25) { continue; }
      // Plan ahead when a ricochet will cross a constrained turn.
      var cell=_root.tacticsCell(myMaze,here.x,here.y);
      var exits=_root.tacticsExits(myMaze,cell.x,cell.y);
      var approaches=ray.points[ray.offset]; var arrival=ray.points[at];
      if(exits.length<=2 && (approaches.vx*arrival.vx<0 || approaches.vy*arrival.vy<0))
      {
         for(var j=0;j<botRays.length;j++)
         {
            var other=botRays[j];
            if(other!=ray && other.own!=ray.own && botLaneHit([other],here,time,time+7,1.45)) { return true; }
         }
      }
      var speed=_root.SCALE*_root.BULLETSPEED/(50*_root.BULLETHITCHECKINTERVALS);
      var headOn=approaches.vx*here.cos+approaches.vy*here.sin < -0.84*speed;
      if(time<=9 && headOn && botReverseRun>0 &&
         botSafety(botTracks,-1,0,0,10)<1.12 && botSafety(botTracks,1,0,0,10)<1.12) { return true; }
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
      for(var i=0;i<8;i++)
      {
         end=botDrivePose(end,-1,0);
         if(end.blocked) { return true; }
      }
   }
   return botEdgeCost(p)>0 && botRays.length>=3;
}
