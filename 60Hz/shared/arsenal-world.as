function tacticsPathPoint(x,y,targetX,targetY,straightGate)
{
   var s=_root.SCALE;
   var map=_root.maze;
   var start=tacticsCell(map,x,y);
   var finish=tacticsCell(map,targetX,targetY);
   if(start.x==finish.x && start.y==finish.y) { return {x:targetX,y:targetY}; }
   var table=_root.distancesForMaze[finish.x][finish.y];
   if(table==undefined) { return {x:targetX,y:targetY}; }
   var exits=tacticsExits(map,start.x,start.y);
   var best;
   var distance=table[start.x][start.y];
   for(var i=0;i<exits.length;i++)
   {
      var cell=exits[i];
      if(table[cell.x][cell.y]<distance) { best=cell; distance=table[cell.x][cell.y]; }
   }
   if(best==undefined) { return {x:targetX,y:targetY}; }
   if(!straightGate && best.x!=start.x && Math.abs(y-(start.y+0.5)*s)>0.19*s) { return {x:x,y:(start.y+0.5)*s}; }
   if(!straightGate && best.y!=start.y && Math.abs(x-(start.x+0.5)*s)>0.19*s) { return {x:(start.x+0.5)*s,y:y}; }
   return {x:(best.x+0.5)*s,y:(best.y+0.5)*s};
}

function tacticsHomingTarget(missile)
{
   var nearest;
   var best=Infinity;
   var cell=tacticsCell(_root.maze,missile.x,missile.y);
   var distances=_root.distancesForMaze[cell.x][cell.y];
   for(var i=0;i<_root.TANKS;i++)
   {
      var tank=_root.game["tank"+i];
      if(!tank.alive) { continue; }
      var next=tacticsCell(_root.maze,tank._x,tank._y);
      var distance=distances==undefined ? Math.abs(next.x-cell.x)+Math.abs(next.y-cell.y) : distances[next.x][next.y];
      if(distance<best || distance==best && tank!=missile.owner) { nearest=tank; best=distance; }
   }
   return nearest;
}

function tacticsRemoteTurn(p,goal,rate)
{
   var bearing=Math.atan2(goal.y-p.y,goal.x-p.x)*180/Math.PI+90;
   var delta=(bearing-p.heading+540)%360-180;
   return delta<-rate*0.48 ? -1 : (delta>rate*0.48 ? 1 : 0);
}

function tacticsRemoteStep(p,turn,rate,speed,steps)
{
   p.heading=(p.heading+turn*rate+540)%360-180;
   var angle=(p.heading-90)*Math.PI/180;
   p.vx+=0.145833333333333*Math.cos(angle)*speed;
   p.vy+=0.145833333333333*Math.sin(angle)*speed;
   tacticsCapVelocity(p,speed);
   var vx=p.vx;
   var vy=p.vy;
   tacticsAdvanceProjectile(p,steps);
   return vx!=p.vx || vy!=p.vy;
}

function tacticsGuidedTrack(clip, homing, branch)
{
   var s=_root.SCALE;
   var steps=homing ? _root.HOMINGHITCHECKINTERVALS : _root.REMOTEHITCHECKINTERVALS;
   var speed=(homing ? _root.HOMINGSPEED : _root.REMOTESPEED)*s/(50*steps);
   var p={x:clip.x,y:clip.y,vx:clip.xSpeed,vy:clip.ySpeed,heading:clip._rotation,owner:clip.owner};
   var track=[{x:p.x,y:p.y,armed:clip.deadly<=0}];
   track.guided=true;
   track.guidedKey=clip._name;
   track.homingOwner=homing ? clip.owner : undefined;
   var target=homing ? undefined : _root.game["tank"+(1-clip.owner.playerNumber)];
   var lastCell;
   var horizon=branch==undefined ? 31 : 17;
   for(var tick=1;tick<=Math.min(horizon,clip.lifetime);tick++)
   {
      if(homing && (clip.homing || clip.startuptime<tick))
      {
         var cell=tacticsCell(_root.maze,p.x,p.y);
         if(lastCell==undefined || cell.x!=lastCell.x || cell.y!=lastCell.y)
         {
            target=tacticsHomingTarget(p);
            lastCell=cell;
         }
      }
      var guiding=target!=undefined && target.alive && (!homing || clip.homing || clip.startuptime<tick);
      var goal=guiding ? tacticsPathPoint(p.x,p.y,target._x,target._y,homing) : undefined;
      if(!homing)
      {
         var rate=_root.REMOTETURNSPEED;
         var turn=0;
         if(guiding && clip.owner.alive)
         {
            turn=branch!=undefined && tick<=2 ? branch : tacticsRemoteTurn(p,goal,rate);
         }
         tacticsRemoteStep(p,turn,rate,speed,steps);
      }
      else if(guiding)
      {
         for(var j=0;j<steps;j++)
         {
            tacticsProjectileStep(p);
            p.vx+=(goal.x<p.x ? -0.020833333333333 : 0.020833333333333)/steps;
            p.vy+=(goal.y<p.y ? -0.020833333333333 : 0.020833333333333)/steps;
            tacticsCapVelocity(p,speed);
         }
      }
      else { tacticsAdvanceProjectile(p,steps); }
      track.push({x:p.x,y:p.y,armed:tick>clip.deadly});
   }
   return track;
}

function tacticsCapVelocity(p,speed)
{
   var squared=p.vx*p.vx+p.vy*p.vy;
   if(squared>speed*speed)
   {
      var ratio=speed/Math.sqrt(squared);
      p.vx*=ratio;
      p.vy*=ratio;
   }
}

function tacticsFragTrack(clip)
{
   var p={x:clip.x,y:clip.y,vx:clip.xSpeed,vy:clip.ySpeed};
   var track=[{x:p.x,y:p.y,armed:false}];
   track.burstOwner=clip.owner;
   track.fragmentShell=true;
   for(var tick=1;tick<=36;tick++)
   {
      if(tick<=clip.lifetime)
      {
         for(var j=0;j<_root.FRAGHITCHECKINTERVALS;j++) { tacticsProjectileStep(p); }
      }
      var radius=tick+5>=clip.lifetime ? 1.18 : 0.77;
      track.push({x:p.x,y:p.y,armed:true,radius:radius*_root.SCALE});
   }
   return track;
}

function tacticsMineLanding(p)
{
   for(var tick=0;tick<36;tick++)
   {
      for(var i=0;i<_root.MINEHITCHECKINTERVALS;i++) { tacticsProjectileStep(p); }
      p.vx*=0.886999;
      p.vy*=0.886999;
      if(Math.abs(p.vx)<0.0625 && Math.abs(p.vy)<0.0625) { break; }
   }
   return p;
}

function tacticsMineTrack(mine)
{
   var s=_root.SCALE;
   var start=mine.landed ? {x:mine._x,y:mine._y} : tacticsMineLanding({x:mine.x,y:mine.y,vx:mine.xSpeed,vy:mine.ySpeed});
   start.armed=false;
   var track=[start];
   track.mine=mine;
   for(var tick=1;tick<=36;tick++)
   {
      var radius=mine.detonating && tick>=mine.detonateCounter ? 0.84*s : 0.22*s;
      var closed=mine.detonating && tick>mine.detonateCounter+8;
      track.push({x:start.x,y:start.y,armed:!closed && tick>=mine.deadly,radius:radius});
   }
   return track;
}

function tacticsDeathRayPath(x,y,angle,target,maxSteps)
{
   var s=_root.SCALE;
   var dx=target.x-x;
   var dy=target.y-y;
   var distance=dx*dx+dy*dy;
   var forward=dx*Math.cos(angle)+dy*Math.sin(angle);
   var side=dy*Math.cos(angle)-dx*Math.sin(angle);
   var curvature=forward>0 && distance>0 ? tacticsLimit(2*side/distance,-1/(13*s),1/(13*s)) : 0;
   var step=s/16;
   var maze=_root.maze;
   var points=[{x:x,y:y}];
   var leftTarget=forward<=0;
   for(var i=0;i<maxSteps;i++)
   {
      var vx=Math.cos(angle);
      var vy=Math.sin(angle);
      if(!leftTarget && (target.x-x)*vx+(target.y-y)*vy<=0) { leftTarget=true; curvature=0; }
      x+=step*vx;
      y+=step*vy;
      var col=Math.floor(x/s);
      var row=Math.floor(y/s);
      if(col<0 || col>=maze.length || row<0 || row>=maze[col].length || maze[col][row][0]==0) { break; }
      points.push({x:x,y:y});
      angle+=step*curvature;
   }
   return points;
}

function tacticsDeathRayTrack(ray)
{
   var points=[];
   var s=_root.SCALE;
   var delay=ray.active ? 0 : Math.max(0,ray.warmup);
   if(ray.active && ray.curvePoints.length>0)
   {
      for(var i=0;i<ray.curvePoints.length;i++)
      {
         var point=ray.curvePoints[i];
         points.push({x:ray._x+point.x,y:ray._y+point.y});
      }
   }
   else if(delay>0 && delay<=15)
   {
      var victim=_root.game["tank"+(1-ray.owner.playerNumber)];
      var angle=Math.atan2(ray.ySpeed,ray.xSpeed);
      if(victim.alive)
      {
         var forecast=tacticsDeathRayPath(ray._x,ray._y,angle,{x:victim._x,y:victim._y},12*16);
         for(var i=0;i<forecast.length;i+=2) { points.push(forecast[i]); }
      }
   }
   var track=[{x:ray._x,y:ray._y,armed:false}];
   track.safeFor=ray.owner;
   for(var tick=1;tick<=36;tick++)
   {
      track.push({x:ray._x,y:ray._y,armed:tick>=delay && tick<=delay+ray.lifetime,beam:points});
   }
   return track;
}

function tacticsArenaHazards(tracks)
{
   var scenery=_root.game.mazebg;
   for(var name in scenery)
   {
      var clip=scenery[name];
      if(name.indexOf("mine-")==0)
      {
         if(clip._alpha>0) { _root.tacticsKnownMines[name]=clip; }
         if(_root.tacticsKnownMines[name]==clip && (clip.landed || clip.detonating || clip.deadly<=15)) { tracks.push(tacticsMineTrack(clip)); }
      }
      if(name.indexOf("deathRay")==0 && (clip.active || clip.warmup>0)) { tracks.push(tacticsDeathRayTrack(clip)); }
   }
}

function tacticsShieldActive(tank)
{
   return tank.currentEquipment=="shield" && tank.equipment.targetSize>0 && tank.equipment.size>0;
}

function tacticsReadShields()
{
   var result=[];
   for(var i=0;i<_root.TANKS;i++)
   {
      var tank=_root.game["tank"+i];
      if(!tank.alive || !tacticsShieldActive(tank)) { continue; }
      var radius=tank.equipment.size*_root.SCALE/100;
      result.push({x:tank._x,y:tank._y,radius:radius,remaining:Math.max(0,2-tank.equipment.hitCount)});
   }
   return result;
}

function tacticsShieldReflect(p, shields)
{
   for(var i=0;i<shields.length;i++)
   {
      var shield=shields[i];
      if(shield.remaining<=0) { continue; }
      var dx=p.x-shield.x;
      var dy=p.y-shield.y;
      var dist=dx*dx+dy*dy;
      var dot=dx*p.vx+dy*p.vy;
      if(dist>0 && dist<shield.radius*shield.radius && dot<0)
      {
         var reflect=2*dot/dist;
         p.vx-=reflect*dx;
         p.vy-=reflect*dy;
         shield.remaining--;
      }
   }
}
