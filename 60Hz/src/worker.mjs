import {parentPort,workerData} from 'node:worker_threads';
import {createBrain as initial} from '../初代-Original/brain.mjs';
import {createBrain as current} from '../一代-Gen1/brain.mjs';
// Native host uses file URLs. Legacy test harnesses import this source as a data URL.
const dot=import.meta.url.startsWith('file:') ? (await import('../../模型-Models/60Hz/dot/brain.mjs')).createBrain : undefined;

function distances(root){
    const grid=root.maze;
    return grid.map((col,x)=>col.map((_,y)=>{
        const table=grid.map(c=>c.map(()=>Infinity));
        table[x][y]=0;
        const queue=[{x,y}];
        for(const node of queue){
            const next=table[node.x][node.y]+1;
            for(const p of root.tacticsExits(grid,node.x,node.y)){
                if(next<table[p.x][p.y]){table[p.x][p.y]=next;queue.push(p);}
            }
        }
        return table;
    }));
}
function tank(playerNumber){
    return {playerNumber,hitPointsFront:[],hitPointsRear:[],hitPointsLeft:[],hitPointsRight:[],
      hitTest(x,y){
        const a=(this._rotation-90)*Math.PI/180;
        const dx=(x-this._x)/this.s,dy=(y-this._y)/this.s;
        const u=dx*Math.cos(a)+dy*Math.sin(a),v=Math.abs(dy*Math.cos(a)-dx*Math.sin(a));
        return Math.abs(u)<=0.24 && v<=0.18 || u>0 && u<=0.31 && v<=0.045;
      }};
}
function updateTank(t,row,s){
    const a=row.split(',');
    Object.assign(t,{s,_x:+a[0],_y:+a[1],_rotation:+a[2],alive:!!+a[3],currentWeapon:a[4],bulletsFired:+a[5],
        triggerReleased:!!+a[6],ready:!!+a[7],hitSomething:!!+a[8],minesLayed:+a[9],fragFired:!!+a[10],
        currentEquipment:a[11],equipment:{size:+a[12],targetSize:+a[13],hitCount:+a[14]},remoteControlling:!!+a[15],
        forwardSpeed:+a[16],backUpSpeed:+a[17],turnSpeed:+a[18],_xscale:+a[19],_yscale:+a[19]});
    t[t.currentWeapon+'Ready']=t.ready;
    t.lastFrag=undefined;
}
function init(head,grid){
    // Archive count (7), recording type (14) and league index (15) are for trace60 only.
    const [,,generation,player,scale,ammo,mode]=head;
    const maze=grid.split(';').map(col=>col.split(',').map(cell=>[+cell[0],+cell[1],+cell[2]]));
    if(maze.length<1||maze.length>32||maze.some(c=>c.length!==maze[0].length||c.length>32))throw Error('map size');
    const tanks=[tank(0),tank(1)];
    const root={simHz:60,maze,TANKS:2,SCALE:+scale,settingsMaxBullets:+ammo,localMatchMode:mode,
      tacticsFrame:0,tacticsKnownMines:{},game:{tank0:tanks[0],tank1:tanks[1],mazebg:{},localToGlobal(){}},
      weaponReady:(t,w)=>w==='bullet'?t.bulletsFired<root.settingsMaxBullets:w===t.currentWeapon && t.ready,
      BULLETHITCHECKINTERVALS:3,BULLETSPEED:1.875,DEATHRAYLIFETIME:72,DEATHRAYWARMUPTIME:36,FRAGDEADLY:0,
      FRAGHITCHECKINTERVALS:3,FRAGSPEED:1.875,GATLINGHITCHECKINTERVALS:3,GATLINGSPEED:5.5*25/60,GATLINGSPINSPEED:24,
      HOMINGDEADLY:0,HOMINGHITCHECKINTERVALS:5,HOMINGSPEED:1.875,HOMINGSTARTUPTIME:120,LASERDEADLY:7,
      LASERHITCHECKINTERVALS:30,LASERLIFETIME:19,LASERSPEED:560/19,MINEHITCHECKINTERVALS:4,MINENUMBER:3,
      MINESPEED:5.5*25/60,REMOTEHITCHECKINTERVALS:5,REMOTESPEED:1.875,REMOTETURNSPEED:6.25};
    const me=tanks[+player];
    const make=generation==='0'?initial:generation==='1'?current:generation==='2'?dot:null;
    if(!make)throw Error('unknown local model generation: '+generation);
    const brain=make(root,me,maze);
    root.distancesForMaze=distances(root);
    return {root,tanks,brain,me,objects:new Map()};
}
let session;
export function step(message,observeOrders){
    const [meta,grid,hull,left,right,...objects]=message.split('|');
    const head=meta.split(',');
    const tick=+head[1],remote=+head[8];
    if(grid)session=init(head,grid);
    if(!session)throw Error('missing map');
    const {root,tanks,brain,me}=session;
    root.observeOrders=typeof observeOrders==="function"?observeOrders:undefined;
    root.tacticsFrame=tick;
    root.rejectedShot=Number(head[12]);
    // Only the local Gen1 bullet bridge sends a receipt. External wall
    // requests keep the numeric sequence field and old recordings still load.
    root.bulletReceipt=head[2]==='1' && remote===0 && /^b-?\d+$/.test(head[11]) ? Number(head[11].slice(1)) : undefined;
    root.sameFrame=head[16]==='live';
    // Slot 10 is the previous native mask, not a queued move. Only Gen1
    // consumes it. Wall, HUD and old delayed sessions keep their semantics.
    root.appliedDrive=root.sameFrame && head[2]==='1' && remote===0 &&
        /^\d+$/.test(head[10]) ? Number(head[10])&15 : undefined;
    root.pendingInput=root.sameFrame?0:Number(head[13])&15;
    updateTank(tanks[0],left,root.SCALE);
    updateTank(tanks[1],right,root.SCALE);
    root.aliveCount=Number(tanks[0].alive)+Number(tanks[1].alive);
    if(hull)me.hitPointsFront=hull.split(';').map(pair=>{const [x,y]=pair.split(',');return {x:+x,y:+y};});
    let missile;
    const next=new Map();
    for(const row of objects){
        if(!row)continue;
        const a=row.split(','),name=a[0];
        if(!/^(bullet|laser|homing|frag|remote|gatling|mine-|electricbullet|deathRay|crate)[\w-]*$/.test(name))continue;
        const scenery=+a[1],layer=scenery?root.game.mazebg:root.game;
        const key=scenery+':'+name;
        const c=session.objects.get(key)??{_name:name,layer};
        layer[name]=c;
        next.set(key,c);
        Object.assign(c,{_x:+a[2],_y:+a[3],_rotation:+a[4],x:+a[5],y:+a[6],xSpeed:!a[7]||!Number.isFinite(+a[7])?undefined:+a[7],
          ySpeed:+a[8],lifetime:+a[9],deadly:+a[10],owner:tanks[a[11]],active:!!+a[12],landed:!!+a[13],
          weapon:a[14],startuptime:+a[15],homing:!!+a[16],detonating:!!+a[17],detonateCounter:+a[18],
          _alpha:+a[19],warmup:+a[20],spinSpeed:+a[21],fireCounter:+a[22],bulletsLeft:+a[23],
          _xscale:Number.isFinite(+a[26])?+a[26]:root.SCALE*1.5,
          _yscale:Number.isFinite(+a[27])?+a[27]:root.SCALE*1.5,
          turnSpeed:+a[24],curvePoints:a[25]?a[25].split(';').map(pair=>{const [x,y]=pair.split(':');return {x:+x,y:+y};}):[]});
        if(c.owner && name.startsWith('frag') && !name.startsWith('fragfragment'))c.owner.lastFrag=c;
        if(c.owner===me && name.startsWith('remote'))missile=c;
    }
    for(const [key,c] of session.objects)if(!next.has(key)){delete c.layer[c._name];delete root.tacticsKnownMines[c._name];}
    // Refresh pickup preferences immediately when the available set changes.
    let crates="";
    for(const [key,c] of next)if(c.landed && c._name.startsWith("crate"))crates+=key+":"+c.weapon+";";
    root.cratesChanged=crates!==session.crates;
    session.crates=crates;
    session.objects=next;
    if(remote===3){
        root.frozen=!!+head[9];
        const meter=brain.scoreHud(...tanks);
        if(!meter.every(Number.isFinite))throw Error("invalid risk score");
        return [tick,...meter].join(',');
    }
    const buttons=remote===2?brain.wall(tick,+head[9],+head[10]):remote&&!missile?0:brain.decide(tick,remote?missile:null);
    if(!Number.isInteger(buttons))throw Error('invalid action');
    return [remote===2 && +head[11]>0 ? +head[11] : tick,buttons,me.currentWeapon,remote,me._rotation,root.lastDecision||''].join(',');
}
if(parentPort && !workerData?.inlineWall)parentPort.on('message',message=>{
    if(message?.warmGen1===true && !session){warmGen1();return;}
    try{parentPort.postMessage(step(message));}
    catch(error){parentPort.postMessage({error:error.stack});}
});

// Exercise expensive first-use code in a disposable arena while the host
// keeps a spare worker. No training positions or live state survive this.
function warmGen1(){
    const map=Array(6).fill('100,100,100,110').join(';');
    const tankRow=(x,y,a,count)=>[x,y,a,1,'bullet',count,1,1,0,0,0,'none',0,0,0,0,50/30,50/48,360/86,27.5].join(',');
    try{
        for(let i=1;i<=44;i++){
            const row=[['AI',i,1,0,50,5,'self',0,0,0,0,'b-1',-1,0,'',0,'live'].join(','),
                i===1?map:'',i===1?'-30,-40;30,-40;-30,40;30,40':'',
                tankRow(86,80,4*i,0),tankRow(185-i,105,-90,i>20?4:i>10?1:0)];
            const bullet=(id,x,y,vx,vy)=>row.push(['bullet'+id,0,x,y,0,x,y,vx/3,vy/3,600-i,0,1,1].join(','));
            if(i>10)bullet(1,180-1.875*i,80,-1.875,0);
            if(i>20){
                bullet(2,101,1.875*(i-12),0,1.875);
                bullet(3,73,158-1.875*(i-20),0,-1.875);
                bullet(4,1.875*(i-18),64,1.875,0);
            }
            step(row.join('|'));
        }
    }finally{session=undefined;}
}
