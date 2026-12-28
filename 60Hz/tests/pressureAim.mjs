import fs from 'node:fs';import {pathToFileURL} from 'node:url';import {gunzipSync} from 'node:zlib';
const worker=fs.readFileSync('60Hz/src/worker.mjs','utf8').replaceAll("'../","'"+pathToFileURL('60Hz').href+'/').replace("let session;","export let session;");
const model=process.argv[2]||'模型-Models/60Hz/一代-Gen1';
const code=worker.replace(pathToFileURL('60Hz').href+'/一代-Gen1/brain.mjs',pathToFileURL(model+'/brain.mjs').href);
const sim=await import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'));

import assert from 'node:assert/strict';
const s=60,turn=360/86,rad=a=>(a-90)*Math.PI/180;
const grid=Array.from({length:16},(_,x)=>Array.from({length:12},(_,y)=>'1'+Number(y===11)+Number(x===0)).join(',')).join(';');
const {hull}=JSON.parse(fs.readFileSync('60Hz/tests/049.json'));
const row=(x,y,a,b,free=true)=>[x,y,a,1,'bullet',b,+free,+(b<5),0,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');
function trial(gap,off,dir,start,stock,ttl=350,count=stock){
 let x=s*5,y=s*6,a=start*turn,cmd=0,aim=a,first=0,free=true,shots=[],rush=0,cross=0,fast=0;
 const tx=x+s*gap,ty=i=>s*(6+off+dir*i/30);
 for(let i=1;i<=65;i++){
  const balls=Array.from({length:count},(_,n)=>['bullet'+n,0,2*s,i*2.25+30+n*10,0,2*s,i*2.25+30+n*10,0,.75,ttl-i,0,1,1].join(','));
  const out=sim.step([['AI',i,1,0,s,5,'self',1,0,0,0,0,-1,cmd&15].join(','),i===1?grid:'',i===1?hull:'',row(x,y,a,shots.length,free),row(tx,ty(i),dir>0?180:0,stock),...balls,...shots.map(b=>['bullet'+b.at+'x',0,b.x,b.y,0,b.x,b.y,b.vx,b.vy,600-i+b.at,0,0,1].join(','))].join('|')).split(',');
  if(out[5]==='rush')rush++;if(out[5]==='cross-shot')cross++;if(out[5]==='quick-shot')fast++;
  let d=(cmd&8?1:0)-(cmd&4?1:0),v=cmd&1?s/30:cmd&2?-s/48:0;
  for(let k=1;k<=5;k++){x+=v*Math.cos(rad(a+k*d*turn/5))/5;y+=v*Math.sin(rad(a+k*d*turn/5))/5}
  a+=turn*d;
  for(const b of shots){sim.session.root.tacticsAdvanceProjectile(b,3);
   if(sim.session.me.hitTest.call({s,_x:tx,_y:ty(i),_rotation:dir>0?180:0},b.x,b.y))return {first,rush,cross,fast,hit:i,shots:shots.length,ordinal:shots.indexOf(b)+1}}
  const fire=!!(cmd&16)&&free&&shots.length<5;
  if(fire){first||=i;const c=Math.cos(rad(a)),l=Math.sin(rad(a));shots.push({at:i,x:x+c*s*4.5/16,y:y+l*s*4.5/16,vx:c*s/80,vy:l*s/80})}
  free=!fire;cmd=+out[1];
 }
 return {first,rush,cross,fast,hit:0,shots:shots.length}
}
for(const stock of [0,5]){
 let results=[];
 for(const gap of [.75,1.2,1.65,2.1])for(const off of [-.3,0,.3])for(const dir of [-1,0,1])for(const start of [12,19,22,31])results.push(trial(gap,off,dir,start,stock));
 let sum=k=>results.reduce((n,r)=>n+r[k],0);
 console.log({stock,total:results.length,hit:results.filter(r=>r.hit).length,firstHit:results.filter(r=>r.ordinal===1).length,meanFirst:results.reduce((n,r)=>n+(r.first||66),0)/results.length,shots:sum('shots'),rush:sum('rush'),cross:sum('cross'),fast:sum('fast')})
}
assert.equal(trial(1.8,0,0,12,5,350,4).rush,0);
assert.equal(trial(1.8,0,0,12,5,20).rush,0);

