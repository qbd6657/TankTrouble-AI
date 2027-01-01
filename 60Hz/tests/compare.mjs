import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import {fileURLToPath} from 'node:url';
const root=process.argv[2]||fileURLToPath(new URL('../',import.meta.url));
const legacy=process.argv.includes('--legacy');
const delayed=legacy||process.argv.includes('--delayed');
const openings=JSON.parse(fs.readFileSync(new URL('openings.json',import.meta.url)));
const starts226=process.argv.includes("--starts226");
const replayStarts=starts226 || process.argv.includes("--starts209");
const seed=Number(process.argv[3]||0);
const url=file=>pathToFileURL(root+'/'+file).href;
let file=fs.readFileSync(root+'/src/worker.mjs','utf8').replace('../初代-Original/brain.mjs',url('初代-Original/brain.mjs')).replace('../一代-Gen1/brain.mjs',url('一代-Gen1/brain.mjs')).replace('let session;', 'export let session;');
const mod='data:text/javascript;base64,'+Buffer.from(file).toString('base64');
const agents=await Promise.all([0,1].map(i=>import(mod+'#'+i)));
const hull="-30.5,-40.5;-15.25,-40.5;15.25,-40.5;30.5,-40.5;-7.5,-53.28125;7.5,-53.28125;-30.5,40.5;-15.25,40.5;0,40.5;15.25,40.5;30.5,40.5;-30.5,-27;-30.5,-13.5;-30.5,0;-30.5,13.5;-30.5,27;30.5,-27;30.5,-13.5;30.5,0;30.5,13.5;30.5,27";
const maps=JSON.parse(fs.readFileSync(new URL('maps.json',import.meta.url)));
let stats=[],times=[];
function test([s,maze,pos],swap,id){
 const grid=maze.map(c=>c.map(v=>v.slice(0,3).map(Number).join('')).join(',')).join(';');
 const turn=360/86;
 let tanks=pos.map(([x,y,a],i)=>({x,y,a:replayStarts?a:Math.round(a/turn+seed*(i?7:-11))*turn,b:0,free:true,blocked:false,cmd:0,aim:0,shots:0,stuck:0,streak:0,veto:-1,receipt:-1}));
 if(swap)tanks.reverse();
 // Snap headings as in tank60.as. Use the first observed reply age when available.
 const launch=replayStarts?openings[id]:null;
 if(!legacy)for(const t of tanks)t.a=Math.round(t.a/turn)*turn;
 let firstLoss=0;
 let balls=[],uid=0,loss=-1,owner=-1,frame=0;
 const pts=hull.split(';').map(e=>e.split(',').map(v=>v*.0055*s));
 for(frame=1;frame<=(firstLoss?firstLoss+180:(replayStarts?4500:1000));frame++){
  const rows=tanks.map(t=>[t.x,t.y,t.a,+!t.dead,'bullet',t.b,+t.free,+(t.b<5),+t.blocked,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(','));
  for(const q of balls)rows.push(['bullet'+q.id,0,q.x,q.y,0,q.x,q.y,q.vx,q.vy,q.ttl,0,q.who,1].join(','));
  const out=agents.map(({step},i)=>{
   if(tanks[i].dead || (!legacy && delayed && launch && frame<launch[i]-1))return [0,tanks[i].a];
   const t=performance.now();
   const a=step([['AI',frame,1-i,i,s,5,'self',id,0,0,delayed?0:tanks[i].cmd,delayed?0:'b'+tanks[i].receipt,tanks[i].veto,delayed?tanks[i].cmd&15:0,'',0,delayed?'':'live'].join(','),!tanks[i].init?grid:'',!tanks[i].init?hull:'',...rows].join('|')).split(',');
   tanks[i].init=true;if(!i)times.push(performance.now()-t); return [+a[1],+a[4]];
  });
  if(!tanks.every(t=>t.init))continue;
  const g=agents[1].session.root;
  for(const q of balls){
   g.tacticsAdvanceProjectile(q,3);
   for(let i=0;i<2;i++)if(!tanks[i].dead && agents[1].session.tanks[i].hitTest.call({s,_x:tanks[i].x,_y:tanks[i].y,_rotation:tanks[i].a},q.x,q.y)){
    tanks[i].dead=true; q.ttl=0;
    if(!firstLoss){loss=i;owner=q.who;firstLoss=frame;}else loss=2;
    if(q.who!==i)tanks[q.who].hit=q.ordinal;
    break;
   }
   if(legacy&&firstLoss)break;
   if(q.ttl===0||--q.ttl===0)tanks[q.who].b--;
  }
  if(firstLoss&&(legacy||loss===2||frame>=firstLoss+180))break;
  balls=balls.filter(q=>q.ttl);
  tanks.forEach((t,i)=>{
   if(t.dead)return;
   let mask=delayed?t.cmd:out[i][0],d=(mask&8?1:0)-(mask&4?1:0),a0=t.a;
   let fire=(legacy||!firstLoss)&&!!(mask&16)&&t.free&&t.b<5;
   const target=t.aim+turn*d,delta=(target-a0+540)%360-180;
   if(delayed&&!i&&fire&&Math.abs(delta)<=turn+.0001)d=Math.round(delta/turn);
   if(delayed&&i&&Math.abs((t.aim-a0+540)%360-180)>6)fire=false;
   t.cmd=out[i][0];t.aim=out[i][1];
   const v=(mask&1?s/30:mask&2?-s/48:0);
   let a=t.a+turn*d,x=t.x,y=t.y;
   const rad=r=>(r-90)*Math.PI/180;
   for(let k=1;k<=5;k++){x+=v*Math.cos(rad(a0+k*d*turn/5))/5;y+=v*Math.sin(rad(a0+k*d*turn/5))/5;}
   function wall(x,y,a){let c=Math.cos(rad(a)),l=Math.sin(rad(a));return pts.some(([u,w])=>g.tacticsEdge(x-u*l-w*c,y+u*c-w*l));}
   t.blocked=wall(x,y,a);
   if(t.blocked){if(!wall(t.x,t.y,a)){x=t.x;y=t.y;}else{a=a0;x=t.x+v*Math.cos(rad(a));y=t.y+v*Math.sin(rad(a));if(wall(x,y,a)){x=t.x;y=t.y;}}}
   t.streak=(!firstLoss&&a===a0&&x===t.x&&y===t.y)?t.streak+1:0;t.stuck=Math.max(t.stuck,t.streak);
   t.x=legacy?x:Math.round(x*20)/20;t.y=legacy?y:Math.round(y*20)/20;t.a=(a+540)%360-180;
   if(fire){
    let c=Math.cos(rad(a)),l=Math.sin(rad(a));
    const q={id:++uid,who:i,x:x+c*s*4.5/16,y:y+l*s*4.5/16,vx:c*s/80,vy:l*s/80,ttl:600};
    if(delayed&&!i){
     if(Math.abs((a-target+540)%360-180)>.0001)fire=false;
     let b={...q},reversed=false,other=agents[0].session.tanks[1];
     for(let j=1;fire&&j<=32;j++){g.tacticsAdvanceProjectile(b,3);if(b.vx*c+b.vy*l<0)reversed=true;
      if(reversed&&Math.hypot(b.x-x,b.y-y)<.339*s)fire=false;
      if(!reversed&&(j>=17||Math.hypot(b.x-other._x,b.y-other._y)<.16*s))break;}
     if(!fire)t.veto=frame-1;
    }
    if(fire){t.receipt=frame;q.ordinal=++t.shots;
     if(q.ordinal===1)t.first=frame;
     balls.push(q);t.b++;}
   }
   t.free=delayed?!fire:!(mask&16);
  });
 }
 stats.push([id,+swap,loss,owner,firstLoss||frame,tanks[0].shots,tanks[0].stuck,...tanks.map(t=>t.first??null),tanks[1].shots,...tanks.map(t=>t.hit??null)]);
}
// Recorded starts only. Both controllers play freely with ordinary shots.
if(replayStarts){
 const starts=JSON.parse(fs.readFileSync(new URL(starts226?'starts226.json':'starts209.json',import.meta.url)));
 for(const [id,s,grid,pos] of starts)test([s,grid.split(';').map(c=>c.split(',').map(v=>v.split(''))),pos],false,id);
}else for(let id=0;id<maps.length;id++)for(const swap of [false,true])test(maps[id],swap,id);
times.sort((a,b)=>a-b);
console.log(seed,JSON.stringify({wins:stats.filter(t=>t[2]==1).length,losses:stats.filter(t=>t[2]==0).length,draws:stats.filter(t=>t[2]===2).length,timeouts:stats.filter(t=>t[2]===-1).length,self:stats.filter(t=>t[2]==0&&t[3]==0).length,stalls:stats.filter(t=>t[6]>=35).length,p95:times[Math.floor(.95*times.length)],max:times.at(-1)}));
// Keep the original seven-column output for existing consumers.
// --aim appends first shot frames, opponent shot count and hit ordinals.
if(process.argv.includes('--aim')) console.log(JSON.stringify(stats));
else if(process.argv.includes('--detail')) console.log(JSON.stringify(stats.map(row=>row.slice(0,7))));

if(legacy && replayStarts && !starts226 && stats.some(row=>row[2]!==1))process.exitCode=1;

