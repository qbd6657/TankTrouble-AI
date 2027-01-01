function tacticsLimit(value, low, high)
{
   return Math.max(low,Math.min(high,value));
}
function tacticsAngle(radians, rotation)
{
   return Math.abs((radians*180/Math.PI+90-rotation+540)%360-180);
}
function tacticsWall(x, y)
{
   var game=_root.game;
   return game.mazemc.hitTest(game._x+x,game._y+y,true);
}
function tacticsEdge(x, y)
{
   var s=_root.SCALE;
   var margin=Math.floor(s/16)+2;
   var column=Math.round(x/s);
   var row=Math.round(y/s);
   var nearX=Math.abs(x-column*s)<=margin;
   var nearY=Math.abs(y-row*s)<=margin;
   if(!nearX && !nearY) { return false; }
   var map=_root.maze;
   var cached=_root.tacticsEdges;
   if(map!=undefined && map.length>0)
   {
      if(cached.map!=map) { cached=_root.tacticsEdges=tacticsMazeEdges(map); }
      var vertical=cached.vertical[column];
      var horizontal=cached.horizontal[row];
      var v=nearX && (nearY ? (vertical[row-1] || vertical[row]) : vertical[Math.floor(y/s)]);
      var h=nearY && (nearX ? (horizontal[column-1] || horizontal[column]) : horizontal[Math.floor(x/s)]);
      if(!v && !h) { return false; }
   }
   return tacticsWall(x,y);
}

function tacticsMazeEdges(map)
{
   var cols=map.length;
   var rows=map[0].length;
   var vertical=[];
   var horizontal=[];
   for(var x=0;x<=cols;x++) { vertical[x]=[]; }
   for(var y=0;y<=rows;y++) { horizontal[y]=[]; }
   for(var x=0;x<cols;x++)
   {
      for(var y=0;y<rows;y++)
      {
         vertical[x][y]=map[x][y][2]!=0 || x==0 && map[x][y][0]!=0;
         horizontal[y+1][x]=map[x][y][1]!=0 || y==rows-1 && map[x][y][0]!=0;
      }
      horizontal[0][x]=map[x][0][0]!=0;
   }
   for(var y=0;y<rows;y++) { vertical[cols][y]=map[cols-1][y][0]!=0; }
   return {map:map,vertical:vertical,horizontal:horizontal};
}

function tacticsWallInBox(left,top,right,bottom)
{
   var s=_root.SCALE;
   var x0=Math.floor(left/s);
   var y0=Math.floor(top/s);
   var x1=Math.floor(right/s);
   var y1=Math.floor(bottom/s);
   var map=_root.maze;
   if(x0<0 || y0<0 || x1>=map.length || y1>=map[0].length) { return true; }
   if(x0==x1 && y0==y1) { return false; }
   var edges=_root.tacticsEdges;
   if(edges.map!=map) { edges=_root.tacticsEdges=tacticsMazeEdges(map); }
   for(var x=x0+1;x<=x1;x++)
   {
      for(var y=y0;y<=y1;y++) { if(edges.vertical[x][y]) { return true; } }
   }
   for(var y=y0+1;y<=y1;y++)
   {
      for(var x=x0;x<=x1;x++) { if(edges.horizontal[y][x]) { return true; } }
   }
   return false;
}
function tacticsProjectileStep(p)
{
   var nx=p.x+p.vx;
   var ny=p.y+p.vy;
   if(tacticsEdge(nx,ny))
   {
      var invX=tacticsEdge(p.x-p.vx,ny);
      var invY=tacticsEdge(nx,p.y-p.vy);
      if(!invX || invY) { p.vx=-p.vx; }
      if(invX || !invY) { p.vy=-p.vy; }
      nx=p.x+p.vx;
      ny=p.y+p.vy;
   }
   p.x=nx;
   p.y=ny;
}

function tacticsAdvanceProjectile(p,steps)
{
   var s=_root.SCALE;
   var margin=Math.floor(s/16)+2;
   var limit=s-margin;
   var localX=p.x-Math.floor(p.x/s)*s;
   var localY=p.y-Math.floor(p.y/s)*s;
   var dx=p.vx*steps;
   var dy=p.vy*steps;
   // The entire segment is inside one cell, away from all four wall strips.
   if(localX>margin && localX<limit && localY>margin && localY<limit &&
      localX+dx>margin && localX+dx<limit && localY+dy>margin && localY+dy<limit)
   {
      p.x+=dx;
      p.y+=dy;
      return;
   }
   for(var i=0;i<steps;i++) { tacticsProjectileStep(p); }
}

function tacticsLine(x, y, targetX, targetY)
{
   var dx=targetX-x;
   var dy=targetY-y;
   var samples=Math.max(1,Math.ceil(Math.sqrt(dx*dx+dy*dy)/(_root.SCALE*0.12)));
   for(var i=1;i<=samples;i++)
   {
      if(tacticsEdge(x+dx*i/samples,y+dy*i/samples)) { return false; }
   }
   return true;
}
function tacticsExits(map, x, y)
{
   var open=[];
   if(x>0 && map[x][y][2]==0) { open.push({x:x-1,y:y}); }
   if(x+1<map.length && map[x+1][y][2]==0) { open.push({x:x+1,y:y}); }
   if(y>0 && map[x][y-1][1]==0) { open.push({x:x,y:y-1}); }
   if(y+1<map[x].length && map[x][y][1]==0) { open.push({x:x,y:y+1}); }
   return open;
}
function tacticsCell(map, x, y)
{
   var s=_root.SCALE;
   return {x:tacticsLimit(Math.floor(x/s),0,map.length-1),y:tacticsLimit(Math.floor(y/s),0,map[0].length-1)};
}
function tacticsWeaponStock(tank)
{
   if(tank.currentWeapon!="bullet") { return _root.weaponReady(tank,tank.currentWeapon) ? 1 : 0; }
   var max=Math.max(1,_root.settingsMaxBullets);
   return tacticsLimit((max-tank.bulletsFired)/max,0,1);
}
function tacticsLaserReach()
{
   return _root.LASERSPEED/50*_root.LASERLIFETIME+4.5/16;
}
function tacticsAim(shooter, x, y)
{
   var result={pressure:0,eta:Infinity};
   var weapon=shooter.currentWeapon;
   var spin=weapon=="gatling" && !shooter.gatlingReady && !shooter.triggerReleased;
   if(!shooter.alive || weapon=="mine" || (!spin && !_root.weaponReady(shooter,weapon))) { return result; }
   var s=_root.SCALE;
   var dx=x-shooter._x;
   var dy=y-shooter._y;
   var distance=Math.sqrt(dx*dx+dy*dy)/s;
   var laser=weapon=="laser";
   var ray=weapon=="deathRay";
   var reach=laser ? tacticsLaserReach() : (ray ? 8 : 4.8);
   if(distance>reach) { return result; }
   var angle=tacticsAngle(Math.atan2(dy,dx),shooter._rotation);
   if(angle>75 || (!ray && !tacticsLine(shooter._x,shooter._y,x,y))) { return result; }
   var speed=laser ? _root.LASERSPEED : (weapon=="gatling" ? _root.GATLINGSPEED : _root.BULLETSPEED);
   result.eta=Math.ceil(Math.max(0,angle-5)/Math.max(1,shooter.turnSpeed))+Math.max(1,(distance-0.42)*50/speed);
   if(weapon=="gatling" && !spin) { result.eta+=_root.GATLINGSPINSPEED; }
   if(ray)
   {
      var bend=Math.asin(Math.min(0.5,distance/26))*180/Math.PI;
      result.eta=_root.DEATHRAYWARMUPTIME+Math.ceil(Math.max(0,angle-bend)/Math.max(1,shooter.turnSpeed));
   }
   result.pressure=tacticsLimit(1-angle/81,0,1)*tacticsLimit(1-distance/(reach+0.6),0,1);
   return result;
}
function tacticsLaserTrack(p, deadly, frames)
{
   var track=[{x:p.x,y:p.y,armed:false}];
   for(var tick=1;tick<=frames;tick++)
   {
      var samples=[];
      var steps=_root.LASERHITCHECKINTERVALS;
      var i=3;
      for(;i<=steps;i+=3)
      {
         tacticsAdvanceProjectile(p,3);
         deadly=Math.max(0,deadly-3);
         if(deadly==0) { samples.push({x:p.x,y:p.y}); }
      }
      var tail=steps-(i-3);
      if(tail>0) { tacticsAdvanceProjectile(p,tail); deadly=Math.max(0,deadly-tail); }
      track.push({x:p.x,y:p.y,armed:true,beam:samples});
   }
   return track;
}
function tacticsPaths()
{
   if(_root.tacticsPathsFrame==_root.tacticsFrame) { return _root.tacticsPathsCache; }
   var tracks=[];
   var game=_root.game;
   var left=game.tank0.currentWeapon;
   var right=game.tank1.currentWeapon;
   var extended=left=="deathRay" || right=="deathRay" || left=="remote" || right=="remote";
   var shieldGeometry;
   for(var name in game)
   {
      var laser=name.indexOf("laser")==0;
      var ordinary=name.indexOf("bullet")==0;
      var gatling=name.indexOf("gatlingBullet")==0;
      var frag=name.indexOf("frag")==0;
      var homing=name.indexOf("homing")==0;
      var remote=name.indexOf("remote")==0;
      if(!laser && !ordinary && !gatling && !frag && !homing && !remote && name.indexOf("electricbullet")!=0) { continue; }
      var clip=game[name];
      if(clip.xSpeed==undefined || clip.lifetime<=0) { continue; }
      if(laser)
      {
         if(clip.active) { tracks.push(tacticsLaserTrack({x:clip._x+clip.x,y:clip._y+clip.y,vx:clip.xSpeed,vy:clip.ySpeed},clip.deadly,Math.min(_root.LASERLIFETIME,clip.lifetime))); }
         continue;
      }
      if(homing || remote)
      {
         tracks.push(tacticsGuidedTrack(clip,homing));
         if(remote && clip.owner.alive)
         {
            var opponent=game["tank"+(1-clip.owner.playerNumber)];
            if(opponent.alive && Math.abs(clip.x-opponent._x)+Math.abs(clip.y-opponent._y)<2.15*_root.SCALE)
            {
               tracks.push(tacticsGuidedTrack(clip,false,-1));
               tracks.push(tacticsGuidedTrack(clip,false,1));
            }
         }
         continue;
      }
      var fragment=frag && name.indexOf("fragfragment")==0;
      if(frag && !fragment) { tracks.push(tacticsFragTrack(clip)); continue; }
      if(fragment && !clip.active) { continue; }
      var steps=_root.BULLETHITCHECKINTERVALS;
      if(gatling) { steps=_root.GATLINGHITCHECKINTERVALS; }
      if(fragment) { steps=_root.FRAGHITCHECKINTERVALS; }
      var horizon=fragment ? 26 : (extended ? _root.DEATHRAYWARMUPTIME+_root.DEATHRAYLIFETIME+5 : 36);
      if(clip.lifetime!=undefined) { horizon=Math.min(horizon,clip.lifetime); }
      var p={x:clip.x,y:clip.y,vx:clip.xSpeed,vy:clip.ySpeed};
      var track=[{x:p.x,y:p.y,armed:clip.deadly<=0}];
      track.flatShot=ordinary || gatling;
      if(gatling) { track.burstOwner=clip.owner; }
      var shielded=false;
      var shields=[];
      if(ordinary)
      {
         if(shieldGeometry==undefined) { shieldGeometry=tacticsReadShields(); }
         for(var i=0;i<shieldGeometry.length;i++)
         {
            var cap=shieldGeometry[i];
            shields.push({x:cap.x,y:cap.y,radius:cap.radius,remaining:cap.remaining});
         }
         shielded=shields.length>0;
      }
      // Reuse a prediction only if the native clip reached the exact expected
      // point with the same velocity. Any divergence starts a fresh trace.
      var reuse=ordinary && !shielded && clip.deadly<=0;
      var prior=clip.tacticsTrace;
      var offset=_root.tacticsFrame-prior.frame;
      if(reuse && prior!=undefined && offset>0 && offset<prior.length &&
         prior.map==_root.maze && prior.scale==_root.SCALE && prior.steps==steps)
      {
         var at=prior[offset];
         if(at.x==p.x && at.y==p.y && at.vx==p.vx && at.vy==p.vy)
         {
            track=prior.slice(offset,offset+horizon+1);
            track.flatShot=true;
            var tail=track[track.length-1];
            p={x:tail.x,y:tail.y,vx:tail.vx,vy:tail.vy};
         }
      }
      var hitWall=false;
      for(var tick=track.length;tick<=horizon && !hitWall;tick++)
      {
         if(!fragment && !shielded) { tacticsAdvanceProjectile(p,steps); }
         else for(var step=0;step<steps;step++)
         {
            if(fragment && tacticsEdge(p.x+p.vx,p.y+p.vy)) { hitWall=true; break; }
            tacticsProjectileStep(p);
            if(shielded) { tacticsShieldReflect(p,shields); }
         }
         var previous=track[tick-1];
         var dx=p.x-previous.x;
         var dy=p.y-previous.y;
         var squared=dx*dx+dy*dy;
         track.push({x:p.x,y:p.y,vx:p.vx,vy:p.vy,armed:fragment || tick>clip.deadly,
            fromX:previous.x,fromY:previous.y,dx:dx,dy:dy,inverse:squared>0 ? 1/squared : 0});
      }
      if(reuse)
      {
         track.frame=_root.tacticsFrame;
         track.map=_root.maze;
         track.steps=steps;
         track.scale=_root.SCALE;
         clip.tacticsTrace=track;
      }
      else if(prior!=undefined) { clip.tacticsTrace=undefined; }
      tracks.push(track);
   }
   tacticsArenaHazards(tracks);
   _root.tacticsPathsFrame=_root.tacticsFrame;
   _root.tacticsPathsCache=tracks;
   return tracks;
}
function tacticsPointClearance(dx, dy, cos, sin, s)
{
   var along=(dx*cos+dy*sin)/(s*0.32);
   var cross=(dy*cos-dx*sin)/(s*0.24);
   return along*along+cross*cross;
}
function tacticsClearance(track, tick, x, y, cos, sin, s)
{
   var now=track[tick];
   if(now==undefined || !now.armed) { return 25; }
   if(now.radius!=undefined)
   {
      if(track.fragmentShell && !tacticsLine(x,y,now.x,now.y)) { return 25; }
      var radius=now.radius+0.19*s;
      var dx=now.x-x;
      var dy=now.y-y;
      return (dx*dx+dy*dy)/(radius*radius);
   }
   if(now.beam!=undefined)
   {
      var safe=25;
      for(var i=0;i<now.beam.length;i++) { safe=Math.min(safe,tacticsPointClearance(now.beam[i].x-x,now.beam[i].y-y,cos,sin,s)); }
      return safe;
   }
   var previous=track[tick-1];
   var vx=now.x-previous.x;
   var vy=now.y-previous.y;
   var dx=previous.x-x;
   var dy=previous.y-y;
   if(Math.abs(dx)>Math.abs(vx)+1.6*s || Math.abs(dy)>Math.abs(vy)+1.6*s) { return 25; }
   var travel=vx*vx+vy*vy;
   var along=travel>0 ? tacticsLimit(-(dx*vx+dy*vy)/travel,0,1) : 0;
   return tacticsPointClearance(dx+vx*along,dy+vy*along,cos,sin,s);
}
function tacticsMotionSample(tank)
{
   var previous=tank.tacticsSample;
   var x=tank._x;
   var y=tank._y;
   var frame=_root.tacticsFrame;
   if(previous!=undefined && previous.frame==frame) { return previous; }
   var result={x:x,y:y,frame:frame,vx:0,vy:0};
   if(previous!=undefined && frame-previous.frame<=19 && !_root.frozen)
   {
      var dx=(x-previous.x)/(frame-previous.frame);
      var dy=(y-previous.y)/(frame-previous.frame);
      var limit=Math.max(tank.forwardSpeed,tank.backUpSpeed)*1.20;
      if(dx*dx+dy*dy<=limit*limit) { result.vx=dx; result.vy=dy; }
   }
   tank.tacticsSample=result;
   return result;
}

function tacticsShotRisk(tracks,tank)
{
   if(tracks.length==0) { return 0; }
   var angle=(tank._rotation-90)*Math.PI/180;
   var cos=Math.cos(angle);
   var sin=Math.sin(angle);
   var s=_root.SCALE;
   var motion=tacticsMotionSample(tank);
   var x=tank._x;
   var y=tank._y;
   var vx=motion.vx;
   var vy=motion.vy;
   var path=[{x:x,y:y}];
   var horizon=43;
   var shoulder=0.21*s;
   for(var tick=1;tick<=horizon;tick++)
   {
      if(vx!=0 || vy!=0)
      {
         var nx=x+vx;
         var ny=y+vy;
         if(tacticsEdge(nx-shoulder,ny) || tacticsEdge(nx+shoulder,ny) ||
            tacticsEdge(nx,ny-shoulder) || tacticsEdge(nx,ny+shoulder)) { vx=vy=0; }
         else { x=nx; y=ny; }
      }
      if(tick>=14) { vx*=0.887; vy*=0.887; }
      path.push({x:x,y:y});
   }
   var survive=1;
   var missileRisk={};
   for(var i=0;i<tracks.length;i++)
   {
      var track=tracks[i];
      if(track.safeFor==tank) { continue; }
      var closest=0;
      for(var tick=1;tick<track.length && tick<=horizon;tick++)
      {
         var margin=tacticsClearance(track,tick,path[tick].x,path[tick].y,cos,sin,s);
         // Discount distant encounters, especially grazing passes.
         var overlap=tacticsLimit((1.52-margin)/0.84,0,1);
         var danger=overlap*overlap*(3-2*overlap)/(1+0.025*(tick-1));
         closest=Math.max(closest,danger);
      }
      if(track.guidedKey!=undefined) { missileRisk[track.guidedKey]=Math.max(missileRisk[track.guidedKey] || 0,closest); }
      else { survive*=1-closest; }
   }
   for(var key in missileRisk) { survive*=1-missileRisk[key]; }
   return 1-survive;
}
function tacticsRead(tank, enemy, tracks)
{
   var cell=tacticsCell(_root.maze,tank._x,tank._y);
   var exits=tacticsExits(_root.maze,cell.x,cell.y).length;
   var shot=tacticsShotRisk(tracks,tank);
   var incoming=tacticsAim(enemy,tank._x,tank._y);
   var outgoing=tacticsAim(tank,enemy._x,enemy._y);
   var aimed=incoming.pressure*tacticsLimit(1-incoming.eta/65,0,1);
   var terrain=1+Math.max(0,2-exits)*0.14;
   var pressure=Math.min(0.72,aimed*terrain);
   shot=tacticsLimit(shot*(1+0.14*Math.max(0,2-exits)*(1-shot)),0,1);
   return {risk:1-(1-shot)*(1-pressure),shot:shot,stock:tacticsWeaponStock(tank),
      initiative:outgoing.pressure*tacticsLimit(1-outgoing.eta/58,0,1)};
}
function tacticsMeter(parent, name, x)
{
   var card=parent.createEmptyMovieClip(name,parent.getNextHighestDepth());
   var riskWidth=82;
   var winWidth=110;
   var padding=4;
   var width=riskWidth+winWidth+2*padding;
   card._x=x-width/2;
   card._y=412;
   card.beginFill(0xffffff,100);
   card.moveTo(0,0);
   card.lineTo(width,0);
   card.lineTo(width,19);
   card.lineTo(0,19);
   card.lineTo(0,0);
   card.endFill();
   card.createTextField("risk",1,padding,0,riskWidth,18);
   card.createTextField("win",2,padding+riskWidth,0,winWidth,18);
   card.risk.selectable=card.win.selectable=false;
   var format=new TextFormat("_sans",12,0x202020,true);
   format.align="center";
   card.risk.setNewTextFormat(format);
   card.win.setNewTextFormat(format);
   return card;
}
function tacticsSetMeter(card, risk, win)
{
   var percent=Math.round(risk*100);
   var color=percent>=62 ? 0xb92b26 : (percent>=32 ? 0x7c5000 : 0x12685d);
   if(card.shownRisk!=percent) { card.risk.text="Risk "+percent+"%"; card.shownRisk=percent; }
   if(card.shownColor!=color) { card.risk.textColor=color; card.shownColor=color; }
   if(card.shownWin!=win) { card.win.text="Win est. "+win+"%"; card.shownWin=win; }
}
function tacticsUpdateHud()
{
   var hud=_root.tacticsHud;
   var left=_root.game.tank0;
   var right=_root.game.tank1;
   if(hud==undefined || left==undefined || right==undefined || _root.settingsPanelRequested) { return; }
   tacticsMotionSample(left);
   tacticsMotionSample(right);
   var tracks=_root.frozen ? [] : tacticsPaths();
   var a=left.alive ? tacticsRead(left,right,tracks) : {risk:1,stock:0};
   var b=right.alive ? tacticsRead(right,left,tracks) : {risk:1,stock:0};
   var winA=0;
   var winB=0;
   if(left.alive && right.alive)
   {
      // Current fire takes precedence over ammunition and potential aim.
      var room=1-Math.max(a.risk,b.risk);
      var edge=(b.risk-a.risk)*3.2+(b.shot-a.shot)*1.25+
         room*((a.stock-b.stock)*0.55+(a.initiative-b.initiative)*0.35);
      winA=Math.round(100/(1+Math.exp(-edge)));
      winB=100-winA;
   }
   else if(left.alive) { winA=100-Math.round(a.shot*100); }
   else if(right.alive) { winB=100-Math.round(b.shot*100); }
   tacticsSetMeter(hud.left,a.risk,winA);
   tacticsSetMeter(hud.right,b.risk,winB);
}
function tacticsSetupHud()
{
   _root.tacticsHud.removeMovieClip();
   _root.tacticsPathsFrame=-1;
   _root.tacticsEdges=undefined;
   _root.tacticsKnownMines={};
   if(_root.TANKS!=2 || _root.settingsPanelRequested || _root.game.tank1==undefined) { return; }
   var hud=_root.createEmptyMovieClip("tacticsHud",_root.getNextHighestDepth());
   tacticsMeter(hud,"left",_root.player1ScoreBoard._x);
   tacticsMeter(hud,"right",_root.player2ScoreBoard._x);
   tacticsUpdateHud();
}

if(_root.localMatchMode!="replay")
{
   _root.tacticsFrame=0;
   var tacticsOriginalSetup=setupBattle;
   setupBattle=function() { tacticsOriginalSetup(); tacticsSetupHud(); };
   var tacticsOriginalFrame=_root.onEnterFrame;
   _root.onEnterFrame=function()
   {
      _root.tacticsFrame++;
      tacticsOriginalFrame();
      if(_root.tacticsFrame%12==0) { tacticsUpdateHud(); }
   };
   tacticsSetupHud();
}
