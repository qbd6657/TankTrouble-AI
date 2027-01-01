function botManeuverMargin(threats, tick, pose)
{
   var safe=9;
   var s=_root.SCALE;
   var baseWidth=s*0.19;
   var baseLength=s*0.245;
   for(var i=0;i<threats.length;i++)
   {
      var next=threats[i][tick];
      if(next==undefined || !next.armed) { continue; }
      if(next.beam!=undefined || next.radius!=undefined)
      {
         safe=Math.min(safe,_root.tacticsClearance(threats[i],tick,pose.x,pose.y,pose.cos,pose.sin,s));
         continue;
      }
      var dx=next.x-pose.x;
      var dy=next.y-pose.y;
      if(dx>s || dx< -s || dy>s || dy< -s) { continue; }
      var longitudinal=dx*pose.cos+dy*pose.sin;
      var lateral=dy*pose.cos-dx*pose.sin;
      if(lateral<0) { lateral=-lateral; }
      var length=(longitudinal<0 ? -longitudinal : longitudinal)/baseLength;
      var width=lateral/baseWidth;
      var distance=length>width ? length : width;
      if(longitudinal>0)
      {
         length=longitudinal/(s*0.31);
         width=lateral/(s*0.065);
         var barrel=length>width ? length : width;
         if(barrel<distance) { distance=barrel; }
      }
      if(distance*distance<safe) { safe=distance*distance; }
   }
   return safe;
}

function botGridWall(x,y,s)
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
         if(y<Math.floor(j*s)-line || y>Math.floor((j+1)*s)+line) { continue; }
         if((column<cols && myMaze[column][j][2]!=0) ||
            (column==0 && myMaze[0][j][0]!=0) || (column==cols && myMaze[cols-1][j][0]!=0)) { return true; }
      }
   }
   if(Math.abs(y-edgeY)<=line && row>=0 && row<=rows)
   {
      for(var i=Math.max(0,column-1);i<=Math.min(cols-1,column);i++)
      {
         if(x<Math.floor(i*s)-line || x>Math.floor((i+1)*s)+line) { continue; }
         if((row>0 && myMaze[i][row-1][1]!=0) ||
            (row==0 && myMaze[i][0][0]!=0) || (row==rows && myMaze[i][rows-1][0]!=0)) { return true; }
      }
   }
   return false;
}

function botSearchStep(pose, move, turn, arcs, s)
{
   if(move==0 && turn==0) { return pose; }
   var angle=pose.angle;
   var cos=pose.cos;
   var sin=pose.sin;
   var driveX=cos;
   var driveY=sin;
   if(turn!=0)
   {
      var key=Math.round(angle*1000)*3+turn;
      var arc=arcs[key];
      if(arc==undefined)
      {
         var change=turn*myTank.turnSpeed*Math.PI/900;
         driveX=driveY=0;
         for(var step=0;step<5;step++)
         {
            angle+=change;
            cos=Math.cos(angle);
            sin=Math.sin(angle);
            driveX+=cos;
            driveY+=sin;
         }
         arcs[key]=arc={angle:angle,cos:cos,sin:sin,dx:driveX*0.2,dy:driveY*0.2};
      }
      angle=arc.angle; cos=arc.cos; sin=arc.sin;
      driveX=arc.dx; driveY=arc.dy;
   }
   var speed=move==1 ? myTank.forwardSpeed : (move==-1 ? -myTank.backUpSpeed : 0);
   var x=pose.x+driveX*speed;
   var y=pose.y+driveY*speed;
   if(botZones.length && botMineEntry(pose,x,y)) { return {blocked:true}; }
   var wallMargin=Math.floor(s/16)+1;
   var blocked=false;
   var reach=botHullRadius+wallMargin;
   var cx=Math.round(x/s)*s;
   var cy=Math.round(y/s)*s;
   if((Math.abs(x-cx)<=0.42*s || Math.abs(y-cy)<=0.42*s) &&
      (Math.abs(x-cx)<=reach || Math.abs(y-cy)<=reach))
   {
      var left=cx-wallMargin;
      var right=cx+wallMargin;
      var top=cy-wallMargin;
      var bottom=cy+wallMargin;
      var single=reach<s*0.5;
      for(var i=0;i<botHull.length;i++)
      {
         var h=botHull[i];
         var px=x-h.x*sin-h.y*cos;
         var py=y+h.x*cos-h.y*sin;
         if(single)
         {
            if((px<left || px>right) && (py<top || py>bottom)) { continue; }
         }
         else if(Math.abs(px-Math.round(px/s)*s)>wallMargin && Math.abs(py-Math.round(py/s)*s)>wallMargin) { continue; }
         var ix=Math.floor(px);
         var iy=Math.floor(py);
         var cell=ix+1024*iy;
         var wall=botPlanWallCache[cell];
         if(wall==undefined)
         {
            wall=botGridWall(ix+0.5,iy+0.5,s);
            botPlanWallCache[cell]=wall;
         }
         if(wall) { blocked=true; break; }
      }
   }
   return {x:x,y:y,angle:angle,cos:cos,sin:sin,blocked:blocked};
}

function botManeuverPatterns()
{
   var patterns=[];
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn+=2)
      {
         // Short arcs that exit the incoming line and then straighten or brake.
         patterns.push([[move,turn,3],[move,0,6]]);
         patterns.push([[move,turn,5],[move,0,5]]);
         patterns.push([[move,turn,2],[move,0,3],[0,-turn,3]]);
         patterns.push([[0,turn,2],[move,turn,5],[move,0,2]]);
         patterns.push([[0,turn,3],[move,turn,5],[move,0,2]]);
         patterns.push([[move,turn,3],[move,0,3]]);
         patterns.push([[move,turn,4],[move,-turn,4]]);
         patterns.push([[move,0,3],[move,turn,4],[move,0,2]]);
         patterns.push([[move,turn,6],[move,0,3]]);
      }
      patterns.push([[move,0,4]]);
      patterns.push([[move,0,8]]);
   }
   patterns.push([[0,0,15]]);
   // A sustained arc can get around a crossing trail that every short
   // steering pattern cuts through. Share the first six steps with those paths.
   for(var drive=-1;drive<=1;drive+=2)
   {
      for(var steer=-1;steer<=1;steer+=2) { patterns.push([[drive,steer,11],[drive,0,4]]); }
   }
   return patterns;
}

function botBuildManeuverPaths(horizon)
{
   var patterns=botManeuverPatterns();
   for(var group=0;group<patterns.length;group++)
   {
      var elapsed=0;
      var done=0;
      for(var n=0;n<patterns[group].length;n++)
      {
         var part=patterns[group][n];
         elapsed+=part[2];
         part[2]=Math.round(elapsed*2.4)-done;
         done+=part[2];
      }
   }
   var paths=[];
   var root={children:[]};
   var count=1;
   for(var i=0;i<patterns.length;i++)
   {
      var pattern=patterns[i];
      var path=[];
      var parent=root;
      var stage=0;
      var used=0;
      for(var tick=1;tick<=horizon;tick++)
      {
         var step=pattern[stage];
         var move=step==undefined ? 0 : step[0];
         var turn=step==undefined ? 0 : step[1];
         if(step!=undefined && ++used==step[2]) { stage++; used=0; }
         var key=(move+1)*3+turn+1;
         var child=parent.children[key];
         if(child==undefined)
         {
            child={id:count++,move:move,turn:turn,children:[]};
            parent.children[key]=child;
         }
         path.push(child);
         parent=child;
      }
      path.forwardAfter=[];
      path.reverseAfter=[];
      var forward=0;
      var reverse=0;
      for(var n=path.length-1;n>=0;n--)
      {
         path.forwardAfter[n]=forward;
         path.reverseAfter[n]=reverse;
         if(path[n].move>0) { forward++; }
         else if(path[n].move<0) { reverse++; }
      }
      paths.push(path);
   }
   return paths;
}

function botPlanManeuver(threats, intended, horizon)
{
   if(botPatterns[horizon]==undefined) { botPatterns[horizon]=botBuildManeuverPaths(horizon); }
   var paths=botPatterns[horizon];
   var scale=_root.SCALE;
   var goal=botRelocation!=undefined ? botRelocation : (botFlankGoal==undefined ? botGoal : botFlankGoal);
   var progressBonus=botRelocation==undefined ? 0.08 : 0.36;
   var start=botCurrentPose();
   var arcs={};
   var prefixes=[];
   var bestPath;
   var bestMargin;
   var bestScore=-Infinity;
   var forwardBound=1.415*myTank.forwardSpeed/scale;
   var reverseBound=1.415*myTank.backUpSpeed/scale;
   var goalDistance=goal==undefined ? 0 : Math.abs(goal.x-start.x)+Math.abs(goal.y-start.y);
   for(var p=0;p<paths.length;p++)
   {
      var path=paths[p];
      var pose=start;
      var safe=9;
      var sum=0;
      var continuity=0;
      var control=0;
      var progress=0;
      for(var j=0;j<horizon;j++)
      {
         var node=path[j];
         var sample=prefixes[node.id];
         if(sample==undefined)
         {
            var move=node.move;
            var turn=node.turn;
            var next=botSearchStep(pose,move,turn,arcs,scale);
            if(next.blocked && move!=0)
            {
               move=0;
               next=botSearchStep(pose,move,turn,arcs,scale);
            }
            if(next.blocked) { turn=0; next=pose; }
            sample={pose:next,margin:botManeuverMargin(threats,j+1,next),move:move,turn:turn,fire:false};
            prefixes[node.id]=sample;
         }
         if(j==0)
         {
            continuity=sample.move==intended.move && sample.turn==intended.turn ? 0.045 : 0;
            control=botControlCost(sample.move,sample.turn)*0.55;
         }
         pose=sample.pose;
         if(sample.margin<safe) { safe=sample.margin; }
         sum+=sample.margin<2.2 ? sample.margin : 2.2;
         if(goal!=undefined) { progress=(goalDistance-Math.abs(goal.x-pose.x)-Math.abs(goal.y-pose.y))/scale; }
         var remaining=horizon-j-1;
         // Bound a suffix by its best possible clearance and displacement.
         // A rejected path cannot outscore the best complete path.
         var score=1.45*(safe<2.4 ? safe : 2.4)+0.16*(sum+2.2*remaining)/horizon+continuity+
            progressBonus*(progress+(goal==undefined ? 0 : forwardBound*path.forwardAfter[j]+reverseBound*path.reverseAfter[j]));
         if(remaining>0)
         {
            if(bestMargin>=1.08 && safe<1.08) { break; }
            if((bestMargin>=1.08 || safe<1.08) && score+0.000000001<bestScore) { break; }
         }
         else
         {
            if(safe>=1.08) { score-=control; }
            if(bestPath==undefined || safe>=1.08 && bestMargin<1.08 ||
               (safe>=1.08)==(bestMargin>=1.08) && score>bestScore)
            {
               bestScore=score;
               bestMargin=safe;
               bestPath=path;
            }
         }
      }
   }
   if(bestPath==undefined) { return undefined; }
   var commands=[];
   for(var i=0;i<bestPath.length;i++)
   {
      var chosen=prefixes[bestPath[i].id];
      commands.push({move:chosen.move,turn:chosen.turn,fire:false});
   }
   return {commands:commands,margin:bestMargin,score:bestScore};
}

function botCheckManeuver(threats, commands)
{
   var pose=botCurrentPose();
   var safe=9;
   for(var i=0;i<commands.length;i++)
   {
      pose=botDrivePose(pose,commands[i].move,commands[i].turn);
      if(pose.blocked) { return 0; }
      safe=Math.min(safe,botManeuverMargin(threats,i+1,pose));
   }
   return safe;
}

function botPocketEscape(threats)
{
   var start=botCurrentPose();
   if(!botDrivePose(start,0,-1).blocked || !botDrivePose(start,0,1).blocked) { return undefined; }
   var best;
   var bestScore=-Infinity;
   var s=_root.SCALE;
   for(var move=-1;move<=1;move+=2)
   {
      var pose=start;
      var commands=[];
      var safe=9;
      for(var tick=1;tick<=12;tick++)
      {
         pose=botDrivePose(pose,move,0);
         if(pose.blocked) { break; }
         commands.push({move:move,turn:0,fire:false});
         safe=Math.min(safe,botManeuverMargin(threats,tick,pose));
         if(safe<0.86) { break; }
         for(var direction=-1;direction<=1;direction+=2)
         {
            for(var turn=-1;turn<=1;turn+=2)
            {
               var follow=pose;
               var margin=safe;
               var arc=[];
               for(var j=1;j<=5 && tick+j<=16;j++)
               {
                  var arcTurn=j<5 ? turn : 0;
                  var nextMove=direction;
                  var next=botDrivePose(follow,nextMove,arcTurn);
                  if(next.blocked) { next=botDrivePose(follow,0,arcTurn); nextMove=0; }
                  if(next.blocked) { break; }
                  var room=botManeuverMargin(threats,tick+j,next);
                  if(room<0.98) { break; }
                  margin=Math.min(margin,room);
                  arc.push({move:nextMove,turn:arcTurn,fire:false});
                  follow=next;
               }
               if(arc.length<2 || margin<1.04) { continue; }
               var open=0;
               if(!botDrivePose(follow,0,-1).blocked) { open++; }
               if(!botDrivePose(follow,0,1).blocked) { open++; }
               if(open==0) { continue; }
               var stride=Math.abs((follow.x-start.x)*start.sin-(follow.y-start.y)*start.cos)/s;
               var score=Math.min(margin,2.8)*1.5-tick*0.09+0.23*open+arc.length*0.27+stride*3.0;
               if(score>bestScore)
               {
                  bestScore=score;
                  best=commands.concat(arc);
               }
            }
         }
      }
   }
   if(best==undefined) { return undefined; }
   botPocketCommands=best;
   botPocketAvoid={x:start.x,y:start.y,cos:start.cos,sin:start.sin,until:botTick+33};
   botManeuver=[];
   return botPocketCommands.shift();
}

function botCrossfireBands(pose, direction, tracks)
{
   var s=_root.SCALE;
   var low=-Infinity;
   var high=Infinity;
   for(var i=0;i<tracks.length;i++)
   {
      var track=tracks[i];
      if(!track.flatShot || track.length<3) { continue; }
      var now=track[0];
      var next=track[1];
      var dx=next.x-now.x;
      var dy=next.y-now.y;
      var advance=(dx*pose.cos+dy*pose.sin)*direction;
      if(Math.abs(advance)<0.045*s || Math.abs(dy*pose.cos-dx*pose.sin)>0.6*Math.abs(advance)) { continue; }
      var along=((now.x-pose.x)*pose.cos+(now.y-pose.y)*pose.sin)*direction;
      if(Math.abs(along)>2.6*s || advance*along>0 && Math.abs(along)>0.7*s) { continue; }
      var side=(now.y-pose.y)*pose.cos-(now.x-pose.x)*pose.sin;
      if(side<0 && side>low && side>=-0.60*s) { low=side; }
      if(side>=0 && side<high && side<=0.60*s) { high=side; }
   }
   return high-low<=0.90*s ? {low:low,high:high} : undefined;
}

function botEscapeCrossfire(action, tracks)
{
   if(action.move==0 || action.turn!=0 || action.fire || botPocketCommands.length>0 || tracks.length<2) { return undefined; }
   var start=botCurrentPose();
   var strip=botCrossfireBands(start,action.move,tracks);
   if(strip==undefined) { return undefined; }
   var s=_root.SCALE;
   var baseline=botSafety(tracks,action.move,0,0,10);
   var best;
   var score=-Infinity;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn+=2)
      {
         var pose=start;
         var commands=[];
         var margin=9;
         for(var step=1;step<=10;step++)
         {
            var order={move:move,turn:step<=5 ? turn : 0,fire:false};
            var next=botDrivePose(pose,order.move,order.turn);
            if(next.blocked) { break; }
            pose=next;
            commands.push(order);
            margin=Math.min(margin,botManeuverMargin(tracks,step,pose));
         }
         if(commands.length<7 || margin<Math.min(1.10,baseline) || !botHasPivot(pose)) { continue; }
         var lateral=(pose.y-start.y)*start.cos-(pose.x-start.x)*start.sin;
         var clearance=Math.max(strip.low-lateral,lateral-strip.high)/s;
         if(clearance<0.16) { continue; }
         var value=Math.min(3,margin)+2.3*Math.min(0.65,clearance)-0.35*botControlCost(move,turn);
         if(value>score) { score=value; best=commands; }
      }
   }
   if(best==undefined) { return undefined; }
   return {move:best[0].move,turn:best[0].turn,fire:false,pocket:best.slice(1,7)};
}

function botClosingPocket(action)
{
   if(action.fire || action.move==0 || action.turn!=0 || botPocketCommands.length>0) { return false; }
   var pose=botCurrentPose();
   if(!botDrivePose(pose,0,-1).blocked || !botDrivePose(pose,0,1).blocked) { return false; }
   for(var tick=0;tick<4;tick++)
   {
      pose=botDrivePose(pose,action.move,0);
      if(pose.blocked) { return true; }
      if(!botDrivePose(pose,0,-1).blocked || !botDrivePose(pose,0,1).blocked) { return false; }
   }
   return false;
}

function botHasPivot(pose)
{
   return !botDrivePose(pose,0,-1).blocked || !botDrivePose(pose,0,1).blocked;
}

function botMobilityPreview(start, action)
{
   var pose=start;
   var hasPivot=true;
   var first=undefined;
   for(var tick=1;tick<=8;tick++)
   {
      var turn=tick<=2 ? action.turn : 0;
      var moved=botDrivePose(pose,action.move,turn);
      if(moved.blocked)
      {
         return {pose:pose,first:first,cost:botHasPivot(pose) ? 0.55 : 3};
      }
      pose=moved;
      if(tick==1) { first=pose; }
      if(tick==1 || tick==4 || tick==8) { hasPivot=botHasPivot(pose); }
      if(action.move==0 && tick==2) { break; }
   }
   if(action.move==0) { hasPivot=botHasPivot(pose); }
   return {pose:pose,first:first,cost:hasPivot ? 0 : 2.5};
}

function botAvoidLosingPivot(action)
{
   if(action.fire || (action.move==0 && action.turn==0) || botPocketCommands.length>0) { return action; }
   var start=botCurrentPose();
   var s=_root.SCALE;
   var runway=botOpenRunway;
   if(action.turn==0 && runway!=undefined && runway.maze==myMaze && runway.weapon==myTank.currentWeapon &&
      runway.rotation==myTank._rotation && runway.move==action.move && botTick<=runway.tick+2)
   {
      var elapsed=botTick-runway.tick;
      if(Math.abs(start.x-runway.x-runway.dx*elapsed)+Math.abs(start.y-runway.y-runway.dy*elapsed)<0.022*s) { return action; }
   }
   botOpenRunway=undefined;
   // A centered segment with room for the whole rotated hull cannot become a pocket.
   var r=botHullRadius+Math.floor(s/16)+2;
   var x=start.x-Math.floor(start.x/s)*s;
   var y=start.y-Math.floor(start.y/s)*s;
   var reach=8*(action.move<0 ? myTank.backUpSpeed : (action.move>0 ? myTank.forwardSpeed : 0));
   if(action.turn==0)
   {
      var spanX=start.cos*action.move*reach;
      var spanY=start.sin*action.move*reach;
      if(!_root.tacticsWallInBox(start.x+Math.min(0,spanX)-r,start.y+Math.min(0,spanY)-r,
         start.x+Math.max(0,spanX)+r,start.y+Math.max(0,spanY)+r))
      {
         botOpenRunway={x:start.x,y:start.y,dx:spanX/8,dy:spanY/8,rotation:myTank._rotation,
            move:action.move,tick:botTick,maze:myMaze,weapon:myTank.currentWeapon};
         return action;
      }
   }
   else if(Math.min(x,y,s-x,s-y)>r+reach) { return action; }
   if(!botHasPivot(start)) { return action; }
   var intended=botMobilityPreview(start,action);
   if(intended.cost<2)
   {
      if(action.turn==0 && intended.cost==0)
      {
         botOpenRunway={x:start.x,y:start.y,dx:spanX/8,dy:spanY/8,rotation:myTank._rotation,
            move:action.move,tick:botTick,maze:myMaze,weapon:myTank.currentWeapon};
      }
      return action;
   }
   var originalMargin=intended.first==undefined ? 0 : botManeuverMargin(botTracks,1,intended.first);
   var lengthX=intended.pose.x-start.x;
   var lengthY=intended.pose.y-start.y;
   var best;
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         if(move==0 && turn==0 || move==action.move && turn==action.turn) { continue; }
         var order={move:move,turn:turn,fire:false};
         var route=botMobilityPreview(start,order);
         if(route.first==undefined || route.cost>=2) { continue; }
         var early=botManeuverMargin(botTracks,1,route.first);
         if(early<Math.min(1.05,originalMargin)) { continue; }
         var clearance=botSafety(botTracks,move,turn,2,5);
         if(clearance<0.90 && move==0) { continue; }
         var dx=route.pose.x-start.x;
         var dy=route.pose.y-start.y;
         var progress=(dx*lengthX+dy*lengthY)/(s*s);
         var score=1.62*Math.min(2.3,clearance)+0.65*Math.min(1.6,early)+1.75*progress-route.cost;
         if(move!=0) { score+=0.17; }
         score-=botControlCost(move,turn)*0.38;
         if(score>bestScore) { bestScore=score; best=order; }
      }
   }
   if(best==undefined) { return action; }
   var step=botDrivePose(start,best.move,best.turn);
   var second={move:best.move,turn:best.turn,fire:false};
   if(botCheckManeuver(botTracks,[best,second])>=1.10) { best.pocket=[second]; }
   botManeuver=[];
   botDecision="open-route";
   return best;
}

function botResumePocket()
{
   if(botPocketCommands.length==0) { return undefined; }
   if(botCheckManeuver(botTracks,botPocketCommands.slice(0,2))<0.98)
   {
      botPocketCommands=[];
      return undefined;
   }
   return botPocketCommands.shift();
}

function botAvoidPocketReturn(action,enemy)
{
   var pocket=botPocketAvoid;
   if(pocket==undefined || botTick>pocket.until || action.fire || !enemy.alive || botPocketCommands.length>0) { return action; }
   var start=botCurrentPose();
   var s=_root.SCALE;
   var dx=start.x-pocket.x;
   var dy=start.y-pocket.y;
   var offset=Math.abs(dx*pocket.sin-dy*pocket.cos);
   if(offset>0.42*s || Math.abs(dx)+Math.abs(dy)>1.05*s) { botPocketAvoid=undefined; return action; }
   var gap=(dx*dx+dy*dy)/(s*s);
   var intended=botDrivePose(start,action.move,action.turn);
   var ax=intended.x-pocket.x; var ay=intended.y-pocket.y;
   if(!intended.blocked && (ax*ax+ay*ay)/(s*s)>=gap-0.025) { return action; }
   var best;
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         if(move==0 && turn==0) { continue; }
         var step=botDrivePose(start,move,turn);
         if(step.blocked) { continue; }
         var sx=step.x-pocket.x; var sy=step.y-pocket.y;
         var nextGap=(sx*sx+sy*sy)/(s*s);
         if(nextGap<gap-0.008) { continue; }
         var margin=botManeuverMargin(botTracks,1,step);
         if(margin<0.99) { continue; }
         var follow=botDrivePose(step,move,turn);
         if(!follow.blocked && botManeuverMargin(botTracks,2,follow)<0.99) { continue; }
         var side=Math.abs(sx*pocket.sin-sy*pocket.cos)/s;
         var aim=Math.abs(botDifference(botBearing(enemy._x-step.x,enemy._y-step.y),step.angle*180/Math.PI+90));
         var score=Math.min(2.4,margin)*1.18+side*1.8+3.8*(nextGap-gap)+(follow.blocked ? 0 : 0.15)-aim/270;
         if(score>bestScore) { bestScore=score; best={move:move,turn:turn,fire:false}; }
      }
   }
   if(best==undefined) { return action; }
   botDecision="evade";
   botManeuver=[];
   return best;
}

function botInterruptedTurn(threats)
{
   var best;
   var margin=1.02;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn+=2)
      {
         var steer={move:move,turn:turn,fire:false};
         var drive={move:move,turn:0,fire:false};
         var pivot={move:0,turn:turn,fire:false};
         var path=[steer,drive,drive,drive,drive,steer,steer,steer,steer,steer,pivot,steer,pivot];
         var safe=botCheckManeuver(threats,path);
         if(safe>margin) { margin=safe; best=path; }
      }
   }
   return best;
}

function botDodge(threats, intended, urgent)
{
   if(botManeuver.length>0 && botCheckManeuver(threats,botManeuver)>1.10)
   {
      return botManeuver.shift();
   }
   botManeuver=[];
   var pocket=botPocketEscape(threats);
   if(pocket!=undefined) { return pocket; }
   var simple=botEscape(threats,intended.move,intended.turn);
   if(simple.value>1.85 || (!urgent && simple.value>1.35))
   {
      if(simple.move!=0 || simple.turn!=0)
      {
         var settle={move:simple.move,turn:0,fire:false};
         var sequence=[simple,simple,settle];
         if(botCheckManeuver(threats,sequence)>1.35) { botManeuver=sequence.slice(1); }
      }
      return simple;
   }
   if(botTick<botNextSearch && simple.value>0.7) { return simple; }
   botNextSearch=botTick+3;
   var plan=botPlanManeuver(threats,simple,36);
   if(urgent && (plan==undefined || plan.margin<1.02))
   {
      var recover=botInterruptedTurn(threats);
      if(recover!=undefined)
      {
         botPocketCommands=recover.slice(1);
         botManeuver=[];
         return recover[0];
      }
   }
   if(plan==undefined || plan.margin<0.52 && simple.value>0.68) { return simple; }
   if(botDrivePose(botCurrentPose(),plan.commands[0].move,plan.commands[0].turn).blocked) { return simple; }
   var steady={move:simple.move,turn:0,fire:false};
   var simplePath=[simple,simple,simple,steady,steady,steady];
   var shortSimple=botCheckManeuver(threats,simplePath);
   var shortPlan=botCheckManeuver(threats,plan.commands.slice(0,simplePath.length));
   if(shortSimple>=1.05 && shortPlan+0.08<shortSimple && plan.margin<1.05)
   {
      botManeuver=simplePath.slice(1);
      return simple;
   }
   // Do not commit to a losing path. Reconsider it on the next sample.
   if(plan.margin<1.04) { botManeuver=[]; return plan.commands[0]; }
   botManeuver=plan.commands;
   return botManeuver.shift();
}

function botContinueDodge(chosen,standing)
{
   var next=botManeuver[0];
   if(chosen.fire || next==undefined || botTracks.length==0) { return false; }
   if(chosen.move==next.move && chosen.turn==next.turn)
   {
      if(botCheckManeuver(botTracks,botManeuver)<1.04) { botManeuver=[]; return false; }
      return true;
   }
   var margin=botSafety(botTracks,chosen.move,chosen.turn,3,8);
   if(standing>=2.7 && margin>=2.0) { return false; }
   var planned=botCheckManeuver(botTracks,botManeuver.slice(0,6));
   return planned>=1.26 && (margin<1.36 || next.move!=0 && planned>=margin+0.18);
}

function botKeepMomentum(action)
{
   if(action.fire || action.realign || action.pocket!=undefined || botPocketCommands.length>0 ||
      botJam || botDecision=="pickup" || botDecision=="clear-wall" ||
      action.move*botAppliedMove>=0 || botTick-botMovedAt>1 || botTick<botMomentumRetry ||
      myTank.hitSomething) { return action; }
   var pose=botCurrentPose();
   var alternate=botDrivePose(pose,botAppliedMove,action.turn);
   if(alternate.blocked || !botRouteClear(pose,botAppliedMove,action.turn) || !botHasPivot(alternate)) { return action; }
   var planned=botSafety(botTracks,action.move,action.turn,2,6);
   var continuing=botSafety(botTracks,botAppliedMove,action.turn,2,6);
   if(continuing<Math.max(1.35,Math.min(2.35,planned)-0.19)) { return action; }
   botMomentumRetry=botTick+2;
   if(botDecision=="evade") { botManeuver=[]; }
   return {move:botAppliedMove,turn:action.turn,fire:false};
}

function botWallDuel(enemy,sight,disengage)
{
   if(sight==undefined || sight.distance>1.40) { return undefined; }
   var pose=botCurrentPose();
   var s=_root.SCALE;
   var turnTo=sight.turn<0 ? -1 : 1;
   if(!disengage)
   {
      if(Math.abs(sight.turn)<16) { return undefined; }
      var firstPivot=botDrivePose(pose,0,turnTo);
      if(!firstPivot.blocked)
      {
         if(sight.distance>0.72 || Math.abs(sight.turn)<24 || !botDrivePose(firstPivot,0,turnTo).blocked) { return undefined; }
      }
   }
   var stock=enemy.currentWeapon;
   var armed=stock!="mine" && _root.weaponReady(enemy,stock);
   var speed=(stock=="laser" ? _root.LASERSPEED : (stock=="gatling" ? _root.GATLINGSPEED : _root.BULLETSPEED))/50;
   var startup=stock=="deathRay" ? _root.DEATHRAYWARMUPTIME : (stock=="gatling" ? _root.GATLINGSPINSPEED : 0);
   var closest=-Infinity;
   var best;
   for(var move=-1;move<=1;move+=2)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         var step=botDrivePose(pose,move,turn);
         if(step.blocked) { continue; }
         var sample=step;
         var command={move:move,turn:turn,fire:false};
         var moves=[command];
         var clear=botManeuverMargin(botTracks,1,step);
         for(var i=1;i<6;i++)
         {
            var after=botDrivePose(sample,move,turn);
            if(after.blocked) { break; }
            sample=after;
            moves.push(command);
            clear=Math.min(clear,botManeuverMargin(botTracks,i+1,sample));
         }
         var dx=enemy._x-sample.x;
         var dy=enemy._y-sample.y;
         var range=Math.sqrt(dx*dx+dy*dy)/s;
         var heading=botBearing(dx,dy);
         var align=botDifference(heading,sample.angle*180/Math.PI+90);
         var pivot=botDrivePose(sample,0,align<0 ? -1 : 1);
         var line=_root.tacticsLine(sample.x,sample.y,enemy._x,enemy._y);
         var opponentLead=Math.abs(botDifference(heading+180,enemy._rotation));
         var counter=armed && line ? Math.max(0,opponentLead-8)/Math.max(1,enemy.turnSpeed)+Math.max(0,range-0.28)/speed+startup : 15;
         var free=disengage ? range*0.95+(line ? 0 : 1.25) : (pivot.blocked ? -1.05 : 0.60)-Math.abs(align)/85;
         var cross=Math.abs((sample.x-pose.x)*(enemy._y-pose.y)-(sample.y-pose.y)*(enemy._x-pose.x));
         var sideStep=cross/(Math.max(0.25,sight.distance)*s*s);
         var score=Math.min(2.5,clear)*1.65+Math.min(9,counter)*0.17+moves.length*0.19+free+sideStep*1.15;
         score-=botControlCost(move,turn)*0.45+Math.max(0,0.46-range)*2.4;
         if(clear<1.0) { score-=2.3; }
         if(score>closest)
         {
            closest=score;
            best={move:move,turn:turn,fire:false,clearance:clear};
            if(clear>=1.10 && moves.length>=3) { best.pocket=moves.slice(1,4); }
         }
      }
   }
   return best;
}

function botAttackLane(enemy, start)
{
   var s=_root.SCALE;
   var target=_root.tacticsCell(myMaze,enemy._x,enemy._y);
   var distances=_root.distancesForMaze[target.x][target.y];
   if(distances==undefined) { return undefined; }
   var distance=distances[start.x][start.y];
   var angle=botBearing(myTank._x-enemy._x,myTank._y-enemy._y);
   var nodes=[{x:start.x,y:start.y,depth:0}];
   var visited={};
   visited[start.x+"_"+start.y]=true;
   var best;
   var bestScore=-Infinity;
   for(var head=0;head<nodes.length;head++)
   {
      var node=nodes[head];
      var choices=_root.tacticsExits(myMaze,node.x,node.y);
      if(node.depth>0)
      {
         var x=(node.x+0.5)*s;
         var y=(node.y+0.5)*s;
         var dx=enemy._x-x;
         var dy=enemy._y-y;
         var d=Math.sqrt(dx*dx+dy*dy)/s;
         var angleChange=Math.abs(botDifference(botBearing(-dx,-dy),angle));
         var flank=Math.min(1,angleChange/65);
         var clear=d<4.2 && _root.tacticsLine(x,y,enemy._x,enemy._y);
         var score=flank*0.78+(clear ? 1.15 : 0)+0.24*Math.min(3,choices.length);
         score-=botCoverCost(enemy,x,y)*0.7+Math.max(0,distances[node.x][node.y]-distance)*0.38+node.depth*0.19;
         score-=botMineCost(x,y)+2.3*botPocketCost(enemy,x,y);
         if(choices.length<2) { score-=0.75; }
          if(node.depth>1 && botPocketCost(enemy,(node.first.x+0.5)*s,(node.first.y+0.5)*s)>0) { score-=1.4; }
         if(score>bestScore) { best=node.first; bestScore=score; }
      }
      if(node.depth>=3) { continue; }
      for(var i=0;i<choices.length;i++)
      {
         var edge=choices[i];
         var key=edge.x+"_"+edge.y;
         if(visited[key]) { continue; }
         visited[key]=true;
         var first=node.depth==0 ? edge : node.first;
         nodes.push({x:edge.x,y:edge.y,depth:node.depth+1,first:first});
      }
   }
   return best==undefined ? undefined : botLaneWaypoint(start,best);
}

function botTrackProgress()
{
   var s=_root.SCALE;
   if(botProgress==undefined || Math.abs(myTank._x-botProgress.x)+Math.abs(myTank._y-botProgress.y)>0.44*s)
   {
      botProgress={x:myTank._x,y:myTank._y,tick:botTick};
   }
}

function botUpdateFlank(enemy)
{
   var s=_root.SCALE;
   if(!enemy.alive) { botFlankGoal=undefined; return; }
   if(botFlankGoal!=undefined && (botTick>botFlankUntil ||
      Math.abs(myTank._x-botFlankGoal.x)+Math.abs(myTank._y-botFlankGoal.y)<0.14*s)) { botFlankGoal=undefined; }
   var stalled=botTick-botProgress.tick>=53;
   var retreating=botReverseRun>=14 && botTick-botLastShot>34;
   if(botFlankGoal==undefined && botTick>=botFlankRetry && (stalled || retreating || botNeedsFiringLane()))
   {
      var cell=_root.tacticsCell(myMaze,myTank._x,myTank._y);
      botFlankGoal=botAttackLane(enemy,cell);
      botFlankUntil=botTick+26;
      botFlankRetry=botTick+18;
   }
}

function botNeedsFiringLane()
{
   return myTank.currentWeapon=="bullet" && botTick-botLastShot>=144 &&
      _root.weaponReady(myTank,"bullet") && botCanSpend(0);
}

function botTryFlank(standing)
{
   if(botFlankGoal==undefined || standing<1.1) { return undefined; }
   botDecision="flank";
   botShotPlan=undefined;
   botGoal=undefined;
   return botSteerTo(botCurrentPose(),botFlankGoal);
}

function botSharesLane(dx, dy)
{
   return Math.min(Math.abs(dx),Math.abs(dy))<0.42*_root.SCALE;
}

function botReadContact(enemy)
{
   if(!enemy.alive) { return undefined; }
   var dx=enemy._x-myTank._x;
   var dy=enemy._y-myTank._y;
   var range=Math.sqrt(dx*dx+dy*dy)/_root.SCALE;
   var sharedLane=botSharesLane(dx,dy);
   if(range>2.65 && !sharedLane) { return undefined; }
   var bearing=botBearing(dx,dy);
   var heading=botDifference(bearing,myTank._rotation);
   if(Math.abs(heading)<65 || !_root.tacticsLine(myTank._x,myTank._y,enemy._x,enemy._y)) { return undefined; }
   return {range:range,heading:heading,sharedLane:sharedLane,armed:_root.weaponReady(enemy,enemy.currentWeapon),
      enemyFacing:Math.abs(botDifference(bearing+180,enemy._rotation))};
}

function botRearThreat(contact)
{
   return contact!=undefined && contact.armed && contact.range<1.63 && Math.abs(contact.heading)>91;
}

function botFaceContact(enemy, contact, threats)
{
   var start=botCurrentPose();
   var s=_root.SCALE;
   var firstShot=contact.armed && contact.enemyFacing<50 && contact.range<1.8;
   var best;
   var bestScore=-Infinity;
   for(var move=-1;move<=1;move++)
   {
      for(var turn=-1;turn<=1;turn++)
      {
         if(move==0 && (turn==0 || (Math.abs(contact.heading)<169 && turn*contact.heading<0))) { continue; }
         var pose=start;
         var commands=[];
         var safe=9;
         var range=contact.range;
         var heading=contact.heading;
         for(var tick=1;tick<=7;tick++)
         {
            var drive=tick<=3 ? move : 0;
            var steer=tick<=3 ? turn : (heading<-7 ? -1 : (heading>7 ? 1 : 0));
            if(tick>1 && Math.abs(heading)<14 && _root.tacticsLine(pose.x,pose.y,enemy._x,enemy._y)) { break; }
            var next=botDrivePose(pose,drive,steer);
            if(next.blocked) { break; }
            var dx=enemy._x-next.x;
            var dy=enemy._y-next.y;
            var gap=Math.sqrt(dx*dx+dy*dy)/s;
            if(gap<Math.min(0.70,contact.range-0.03)) { break; }
            var clearance=botManeuverMargin(threats,tick,next);
            if(clearance<0.92) { break; }
            safe=Math.min(safe,clearance);
            commands.push({move:drive,turn:steer,fire:false});
            pose=next;
            range=gap;
            heading=botDifference(botBearing(dx,dy),pose.angle*180/Math.PI+90);
         }
         if(commands.length==0) { continue; }
         var gain=Math.abs(contact.heading)-Math.abs(heading);
         var escape=range-contact.range;
         var room=botHasPivot(pose);
         if(gain<7 && (move==0 || !room || escape<0.11)) { continue; }
         var score=gain/23+Math.min(2.1,safe)*0.46+Math.min(0.30,escape)*(firstShot ? 5 : 1.6);
         if(!room && Math.abs(heading)>22) { score-=1.3; }
         if(move==0 && !firstShot) { score+=0.12; }
         if(escape<0 && Math.abs(heading)>91) { score+=escape*3; }
         score-=botControlCost(move,turn)*0.62;
         if(score>bestScore)
         {
            bestScore=score;
            best=commands[0];
            best.realign=true;
            best.clearance=safe;
            if(safe>=1.10 && commands.length>1) { best.pocket=commands.slice(1,3); }
         }
      }
   }
   return best;
}

function botGuardRear(enemy, contact, action)
{
   if(!enemy.alive || action.fire || action.pocket!=undefined) { return action; }
   if(botRearThreat(contact) && action.move>=0)
   {
      var nextPose=botDrivePose(botCurrentPose(),action.move,action.turn);
      var after=botDifference(botBearing(enemy._x-nextPose.x,enemy._y-nextPose.y),nextPose.angle*180/Math.PI+90);
      if(!nextPose.blocked && Math.abs(after)+5<Math.abs(contact.heading)) { return action; }
      var reply=botFaceContact(enemy,contact,botTracks);
      var current=botTracks.length==0 ? 9 : botSafety(botTracks,action.move,action.turn,2,6);
      if(reply!=undefined && reply.clearance>=Math.min(1.15,current))
      {
         botManeuver=[];
         botDecision="face";
         return reply;
      }
      return action;
   }
   if(action.move>=0) { return action; }
   var next=botDrivePose(botCurrentPose(),action.move,action.turn);
   var dx=enemy._x-next.x;
   var dy=enemy._y-next.y;
   var currentX=enemy._x-myTank._x;
   var currentY=enemy._y-myTank._y;
   var s=_root.SCALE;
   var range=Math.sqrt(dx*dx+dy*dy)/s;
   if((range>2.35 && !botSharesLane(dx,dy)) || range>=Math.sqrt(currentX*currentX+currentY*currentY)/s-0.014 ||
      _root.tacticsAngle(Math.atan2(dy,dx),next.angle*180/Math.PI+90)<80) { return action; }
   if(contact==undefined)
   {
      if(!_root.tacticsLine(next.x,next.y,enemy._x,enemy._y)) { return action; }
      var bearing=botBearing(currentX,currentY);
      contact={range:Math.sqrt(currentX*currentX+currentY*currentY)/s,
         heading:botDifference(bearing,myTank._rotation),armed:_root.weaponReady(enemy,enemy.currentWeapon),
         enemyFacing:Math.abs(botDifference(bearing+180,enemy._rotation))};
   }
   var correction=botFaceContact(enemy,contact,botTracks);
   var original=botTracks.length==0 ? 9 : botSafety(botTracks,action.move,action.turn,2,6);
   var escapeFloor=botDecision=="evade" ? Math.min(2,original)-0.06 : Math.min(1.25,original)-0.06;
   if(correction!=undefined && correction.clearance>=Math.max(0.96,escapeFloor))
   {
      botManeuver=[];
      botDecision="face";
      return correction;
   }
   var standing=botTracks.length==0 ? 9 : botSafety(botTracks,0,0,0,6);
   if(standing>=Math.max(1.04,escapeFloor))
   {
      botManeuver=[];
      botDecision="face";
      return {move:0,turn:0,fire:false};
   }
   return action;
}
