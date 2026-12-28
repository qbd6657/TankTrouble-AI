// Dot v0.2: independent decision policy for the local 2D TankTrouble 60 Hz game.
// Existing game geometry/trajectory helpers are read-only dependencies, not its decision policy.
import {createBrain as installGameGeometry} from '../一代-Gen1/brain.mjs';

const HORIZON=20;
const ACTIONS=[1,9,5,8,4,2,10,6,0];
const clamp=(v,a,b)=>Math.min(b,Math.max(a,v));
const rad=a=>(a-90)*Math.PI/180;
const diff=(a,b)=>((a-b+540)%360+360)%360-180;
const bearing=(x,y)=>Math.atan2(y,x)*180/Math.PI+90;
const dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y);

export function createBrain(root,me,maze){
  // Installs the exact game geometry helpers. Never calls the older controller's decide or wall.
  const geometry=installGameGeometry(root,me,maze);
  const s=root.SCALE;
  if(root.simHz!==60 || !Number.isFinite(s) || s<=0) throw Error('Dot requires 60 Hz game state');
  const tankPoint=t=>({x:t._x,y:t._y,a:t._rotation});
  const cell=p=>({x:clamp(Math.floor(p.x/s),0,maze.length-1),y:clamp(Math.floor(p.y/s),0,maze[0].length-1)});
  const key=c=>c.x+','+c.y;
  const center=c=>({x:(c.x+.5)*s,y:(c.y+.5)*s});
  let lastAction=0,lastFrame=-1,lastShot=-100,stationary=0,prev=null;

  function validPose(p){
    if(p.x<0||p.y<0||p.x>=maze.length*s||p.y>=maze[0].length*s) return false;
    // Hull points match the replay fixture's coordinate convention (game sprite local coordinates).
    const hull=me.hitPointsFront?.length ? me.hitPointsFront : null;
    const c=Math.cos(rad(p.a)),q=Math.sin(rad(p.a));
    const scale=Number.isFinite(me._xscale)?me._xscale/100:s*.0055;
    const points=hull?.length&&scale>0?hull.map(h=>[h.x*scale,h.y*scale]):
      [[-.18*s,-.24*s],[.18*s,-.24*s],[-.18*s,.24*s],[.18*s,.24*s],[0,-.30*s]];
    return !points.some(([u,v])=>root.tacticsEdge(p.x-u*q-v*c,p.y+u*c-v*q));
  }
  function drive(p,mask){
    const turn=(mask&8?1:0)-(mask&4?1:0);
    const speed=mask&1?me.forwardSpeed:mask&2?-me.backUpSpeed:0;
    let x=p.x,y=p.y;
    const a=p.a+turn*me.turnSpeed;
    for(let k=1;k<=5;k++){
      const r=rad(p.a+turn*me.turnSpeed*k/5);
      x+=speed*Math.cos(r)/5;y+=speed*Math.sin(r)/5;
    }
    let next={x,y,a};
    if(validPose(next))return {...next,blocked:false};
    // Follow the native collision fallback rather than pretending a wall can be crossed.
    next={x:p.x,y:p.y,a};
    if(validPose(next))return {...next,blocked:!!speed};
    next={x:p.x+speed*Math.cos(rad(p.a)),y:p.y+speed*Math.sin(rad(p.a)),a:p.a};
    if(validPose(next))return {...next,blocked:!!turn};
    return {...p,blocked:mask!==0};
  }
  function nextWaypoint(from,target){
    const a=cell(from),b=cell(target);
    if(key(a)===key(b)||root.tacticsLine(from.x,from.y,target.x,target.y))return target;
    const queue=[a], parent=new Map([[key(a),null]]);
    for(let i=0;i<queue.length;i++){
      const at=queue[i];
      if(key(at)===key(b))break;
      for(const n of root.tacticsExits(maze,at.x,at.y)){
        if(!parent.has(key(n))){parent.set(key(n),at);queue.push(n);}
      }
    }
    if(!parent.has(key(b)))return center(a);
    let n=b;
    while(parent.get(key(n))&&key(parent.get(key(n)))!==key(a))n=parent.get(key(n));
    return center(n);
  }
  function chooseGoal(start,enemy){
    const foe=tankPoint(enemy),d=dist(start,foe)/s;
    let goal=foe,pickup=false;
    if(me.currentWeapon==='bullet'&&d>1.15){
      let best=Infinity;
      for(const [name,crate] of Object.entries(root.game.mazebg||{})){
        if(!name.startsWith('crate')||!crate.landed||crate.weapon!=='laser')continue;
        const item={x:crate._x,y:crate._y};
        if(!Number.isFinite(item.x)||!Number.isFinite(item.y))continue;
        const c=cell(start),t=cell(item),other=cell(foe);
        const own=root.distancesForMaze?.[c.x]?.[c.y]?.[t.x]?.[t.y]??Infinity;
        const rival=root.distancesForMaze?.[other.x]?.[other.y]?.[t.x]?.[t.y]??Infinity;
        if(own<=4&&own<=rival+1&&own<best){best=own;goal=item;pickup=true;}
      }
    }
    const visible=!pickup&&root.tacticsLine(start.x,start.y,foe.x,foe.y);
    // Avoid unnecessary approach when in an open close duel; retain maneuvering room.
    return {goal,waypoint:nextWaypoint(start,goal),foe,visible,pickup,d};
  }
  function evaluate(start,mask,hold,follow,tracks,goal,alive,enemy){
    const afterMask=follow;
    let p=start,penalty=0,nearest=25,blocked=0;
    for(let tick=1;tick<=HORIZON;tick++){
      // The worker consumes a snapshot before applying the next command.
      p=drive(p,tick===1?(root.pendingInput&15):(tick<=hold+1?mask:afterMask));
      if(p.blocked)blocked++;
      if(alive&&tick%5===0){const threat=root.tacticsAim(enemy,p.x,p.y); if(threat.eta<=18)penalty+=threat.pressure*.85;}
      const r=rad(p.a),c=Math.cos(r),q=Math.sin(r);
      for(const track of tracks){
        if(track.safeFor===me)continue;
        const v=root.tacticsClearance(track,tick,p.x,p.y,c,q,s);
        if(!Number.isFinite(v))continue;
        nearest=Math.min(nearest,v);
        if(v<1.35)penalty+=(1.35-v)*(9+(HORIZON-tick)*.35);
        else if(v<2.8)penalty+=(2.8-v)*.15;
      }
    }
    let value=-penalty-blocked*.24;
    if(alive){
      const d=dist(p,goal.foe)/s;
      const ang=Math.abs(diff(bearing(goal.foe.x-p.x,goal.foe.y-p.y),p.a));
      const nav=dist(start,goal.waypoint)/s-dist(p,goal.waypoint)/s;
      const heading=Math.abs(diff(bearing(goal.waypoint.x-p.x,goal.waypoint.y-p.y),p.a));
      if(goal.visible&&goal.d<4.5){
        value-=Math.abs(d-1.25)*.48+ang/180*2.5;
        if(d<.62)value-=(.62-d)*5;
        value+=Math.max(0,nav)*.35;
      }else{
        value+=nav*3.4-heading/180*1.1;
      }
    }
    if(stationary>=18&&(mask&3))value+=.14;
    if(mask===lastAction)value+=.035;
    if(mask&2)value-=.015;
    return {mask,value,nearest,end:p};
  }
  function shotQuality(start,enemy,mask,tick){
    if(!enemy.alive||!me.triggerReleased||tick-lastShot<5||root.rejectedShot===tick-1)return 0;
    if(me.currentWeapon!=='bullet'&&me.currentWeapon!=='laser')return 0;
    if(!root.weaponReady(me,me.currentWeapon))return 0;
    const pose=drive(start,mask),foe=tankPoint(enemy),distance=dist(pose,foe);
    if(pose.blocked||distance<.35*s)return 0;
    const angle=rad(pose.a),c=Math.cos(angle),q=Math.sin(angle);
    if(root.tacticsEdge(pose.x+c*s*.32,pose.y+q*s*.32))return 0;
    const aim=Math.abs(diff(bearing(foe.x-pose.x,foe.y-pose.y),pose.a));
    if(me.currentWeapon==='laser'){
      if(distance>root.tacticsLaserReach()*s||!root.tacticsLine(pose.x,pose.y,foe.x,foe.y))return 0;
      return aim<=Math.max(me.turnSpeed*.6,Math.atan2(.15*s,distance)*180/Math.PI)?2.0:0;
    }
    const remaining=root.settingsMaxBullets-me.bulletsFired;
    if(remaining<=0||distance>4.8*s)return 0;
    const m=root.tacticsMotionSample(enemy),v={x:m.vx||0,y:m.vy||0};
    const steps=root.BULLETHITCHECKINTERVALS;
    const pelletStep=root.BULLETSPEED*s/(50*steps);
    const pellet={x:pose.x+c*s*.28125,y:pose.y+q*s*.28125,vx:c*pelletStep,vy:q*pelletStep};
    let own=pose,reflected=false,bounces=0,quality=0,pred={x:foe.x,y:foe.y};
    // Simulate the virtual ball using the game's own wall functions, not an independent physics model.
    for(let i=1;i<=58;i++){
      const vx=pellet.vx,vy=pellet.vy;
      root.tacticsAdvanceProjectile(pellet,steps);
      if(pellet.vx*vx+pellet.vy*vy<.9*pelletStep*pelletStep){bounces++;reflected=true;}
      if(bounces>2)break;
      if(i<=18)own=drive(own,mask&3);
      if(reflected&&dist(pellet,own)<.42*s)return 0;
      if(i<=16){
        const np={x:pred.x+v.x,y:pred.y+v.y};
        if(!root.tacticsEdge(np.x,np.y)&&root.tacticsLine(pred.x,pred.y,np.x,np.y))pred=np;
      }
      // The further ahead, the less reliable extrapolation of the opposing game sprite.
      const close=Math.min(dist(pellet,foe)+.035*s*Math.min(i,10),dist(pellet,pred));
      const urgency=1-i/70-bounces*.075;
      if(close<.20*s){
        const chance=(1-close/(.24*s))*Math.max(.1,urgency);
        if(remaining>1||i<=10)quality=Math.max(quality,chance);
      }
      if(quality>.35&&i>20)break;
    }
    return quality>=.12?quality*2.2:0;
  }
  function decide(tick,remote=null){
    if(!me.alive||remote)return 0;
    if(tick<=lastFrame){lastAction=0;lastShot=-100;stationary=0;prev=null;}
    const start=tankPoint(me);
    stationary=prev&&dist(start,prev)<.01*s?stationary+1:0;
    const foe=root.game['tank'+(1-me.playerNumber)];
    let tracks=root.tacticsPaths();
    const goal=foe?.alive?chooseGoal(start,foe):null;
    let best=null;
    const shots=new Map();
    for(const mask of ACTIONS){
      const shot=goal?shotQuality(start,foe,mask,tick):0;
      shots.set(mask,shot);
      const variants=mask&12 ? [[3,mask&3],[8,mask&3],[20,mask]] : [[20,mask]];
      if((mask&12)&&!(mask&3))variants.push([4,1],[9,1]);
      for(const [hold,follow] of variants){
        const cand=evaluate(start,mask,hold,follow,tracks,goal,!!goal,foe);
        if(cand.nearest>=.85)cand.value+=shot*.85;
        if(!best||cand.value>best.value)best=cand;
      }
    }
    // If the foe is out, hold still unless the game still contains a dangerous moving object.
    if(!goal&&!tracks.length)best={mask:0,nearest:25};
    let output=best.mask;
    if(goal&&best.nearest>=.85&&(shots.get(output)||0)>0){
      output|=16;
      lastShot=tick;
    }
    root.lastDecision=output&16?'dot-direct':best.nearest<1.35?'dot-escape':goal?.pickup?'dot-pickup':goal?'dot-route':'dot-clear';
    lastAction=output&15;lastFrame=tick;prev=start;
    return output;
  }
  return {decide,scoreHud:(...args)=>geometry.scoreHud(...args),wall(_tick,buttons){
    // Input masks remain in the game's valid domain; no competing opposite directions.
    let mask=buttons&31;
    if((mask&3)===3)mask&=~3;
    if((mask&12)===12)mask&=~12;
    return drive(tankPoint(me),mask).blocked?mask&~3:mask;
  }};
}
