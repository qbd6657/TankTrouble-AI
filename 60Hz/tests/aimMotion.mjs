// Fixed open-floor motion test, 65 ticks. No opponent fire, ordinary bullets only.
// Compare with node 60Hz/tests/aimMotion.mjs <model directory> from the project root.
import fs from 'node:fs';import {pathToFileURL} from 'node:url';
const worker=fs.readFileSync('60Hz/src/worker.mjs','utf8').replaceAll("'../","'"+pathToFileURL('60Hz').href+'/').replace("let session;","export let session;");
const model=process.argv[2]||'模型-Models/60Hz/一代-Gen1';
const code=worker.replace(pathToFileURL('60Hz').href+'/一代-Gen1/brain.mjs',pathToFileURL(model+'/brain.mjs').href);
const sim=await import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'));

import assert from 'node:assert/strict';
const s=60,turn=360/86,rad=a=>(a-90)*Math.PI/180;
const grid=Array.from({length:16},(_,x)=>Array.from({length:12},(_,y)=>'1'+Number(y===11)+Number(x===0)).join(',')).join(';');
const {hull}=JSON.parse(fs.readFileSync('60Hz/tests/049.json'));
const row=(x,y,a,b,free=true)=>[x,y,a,1,'bullet',b,+free,+(b<5),0,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');
function trial(gap,off,dir,start,stock){
 let x=s*5,y=s*6,a=start*turn,cmd=0,free=true,shots=[];
 const tx=x+s*gap,ty=i=>s*(6+off+dir*(i<=change?i:change+speed*(i-change))/30);
 for(let i=1;i<=65;i++){
  const out=sim.step([['AI',i,1,0,s,5,'self',1,0,0,cmd&15,"b"+(shots.at(-1)?.at??-1),-1,0,"",0,"live"].join(','),i===1?grid:'',i===1?hull:'',row(x,y,a,shots.length,free),row(tx,ty(i),dir>0?180:0,stock),...shots.map(b=>['bullet'+b.at+'x',0,b.x,b.y,0,b.x,b.y,b.vx,b.vy,600-i+b.at,0,0,1].join(','))].join('|')).split(',');
  cmd=+out[1];let d=(cmd&8?1:0)-(cmd&4?1:0),v=cmd&1?s/30:cmd&2?-s/48:0;
  for(let k=1;k<=5;k++){x+=v*Math.cos(rad(a+k*d*turn/5))/5;y+=v*Math.sin(rad(a+k*d*turn/5))/5}
  a+=turn*d;
  for(const b of shots){sim.session.root.tacticsAdvanceProjectile(b,3);
   if(sim.session.me.hitTest.call({s,_x:tx,_y:ty(i),_rotation:dir>0?180:0},b.x,b.y))return {hit:i,shots:shots.length,ordinal:shots.indexOf(b)+1}}
  const fire=!!(cmd&16)&&free&&shots.length<5;
  if(fire){const c=Math.cos(rad(a)),l=Math.sin(rad(a));shots.push({at:i,x:x+c*s*4.5/16,y:y+l*s*4.5/16,vx:c*s/80,vy:l*s/80})}
  free=!fire;
 }
 return {hit:0,shots:shots.length}
}


// Heading is fixed. After change the target continues, brakes, or reverses.
let change=0,speed=0;
for(speed of [1,0,-0.625]){
 let a=[];
 for(change of (speed===1?[65]:[13,26]))for(let gap of [0.96,1.14,1.42,1.8,2.15])for(let off of [-0.36,-0.12,0.12,0.36])for(let dir of [-1,1])for(let start of [14,18,24,28])a.push(trial(gap,off,dir,start,0));
 let hits=a.filter(r=>r.hit).length,first=a.filter(r=>r.ordinal===1).length,shots=a.reduce((s,r)=>s+r.shots,0);
 console.log(JSON.stringify({speed,total:a.length,hits,first,shots}));
 assert.ok(hits>0 && first<=hits && shots>=hits);
}
