import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
// Scripted target movement in an open room, one queued input and
// a conservative 0.16-cell center check. No replay or practice writes.
import {fileURLToPath} from 'node:url';
const root=process.argv[2]||fileURLToPath(new URL('../',import.meta.url));
const script=fs.readFileSync(root+'/src/worker.mjs','utf8').replace('../一代-Gen1/brain.mjs',pathToFileURL(root+'/一代-Gen1/brain.mjs').href).replace('../初代-Original/brain.mjs',pathToFileURL(root+'/初代-Original/brain.mjs').href).replace('let session;','export let session;');
const sim=await import('data:text/javascript;base64,'+Buffer.from(script).toString('base64'));
const s=50,turn=360/86,rad=a=>(a-90)*Math.PI/180;
const grid=Array.from({length:12},(_,x)=>Array.from({length:9},(_,y)=>'1'+Number(y===8)+Number(x===0)).join(',')).join(';');
const {hull}=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url)));
const row=(x,y,a,w,shield)=>[x,y,a,1,w,0,1,1,0,0,0,shield?'shield':'none',+shield,+shield,0,0,s/30,s/48,turn,s*.55].join(',');
function trial(gap,offset,direction,style,shield=false){
 let x=2.5*s,y=4.5*s,a=turn*21,prev=0,desired=0;
 const tx=x+gap*s,ty=t=>s*(4.5+offset+direction*(style==='brake'?Math.min(t,9):style==='reverse'?9-Math.abs(t-9):t)/30);
 for(let t=0;t<52;t++){
  const out=sim.step([['AI',t+1,1,0,s,5,'self',1,0,0,0,0,-1,prev&15].join(','),t?'':grid,t?'':hull,row(x,y,a,'laser',false),row(tx,ty(t),direction===1?180:0,'bullet',shield)].join('|')).split(',');
  let r=+(!!(prev&8))-+(!!(prev&4));
  const v=prev&1?s/30:prev&2?-s/48:0;
  if(prev&16 && Math.abs(desired-a)<=turn+.001)r=Math.round((desired-a)/turn);
  for(let k=1;k<=5;k++){x+=Math.cos(rad(a+r*k*turn/5))*v/5;y+=Math.sin(rad(a+r*k*turn/5))*v/5}
  a+=turn*r;
  if(prev&16 && Math.abs(a-desired)<.001){
   const g=sim.session.root,c=Math.cos(rad(a)),l=Math.sin(rad(a)),speed=g.LASERSPEED/30;
   const b={x:x+c*s*4.5/16,y:y+l*s*4.5/16,vx:c*speed,vy:l*speed};
   for(let i=1;i<=19;i++)for(let k=1;k<=30;k++){
    g.tacticsProjectileStep(b);if(i===1&&k<7)continue;
    if(Math.hypot(b.x-tx,b.y-ty(t+i))<.16*s)return [t,1];
    if(Math.hypot(b.x-x,b.y-y)<.22*s)return [t,0];
   }
   return [t,0];
  }
  prev=+out[1];desired=+out[4]+turn*(+(!!(prev&8))-+(!!(prev&4)));
 }
 return [0,0];
}
const tests=[];
for(const mode of ['still','cross','brake','reverse']){
 const results=[];
 for(const d of [1.2,2.3,3.5,5,6.5])for(const off of [-.42,-.19,0,.12,.27,.5])for(const dir of mode==='still'?[0]:[-1,1]){
   const [t,h]=trial(d,off,dir,mode);results.push([t,h]);tests.push([mode,d,off,dir,t,h]);
 }
 console.log(mode,results.length,results.filter(r=>r[0]).length,results.filter(r=>r[1]).length);
}
const fired=tests.filter(r=>r[4]).length, hits=tests.filter(r=>r[5]).length;
console.log({trials:tests.length,fired,hits});
assert.equal(trial(3,0,0,'still',true)[0],0,'shield should prevent firing');
assert.equal(tests.filter(r=>r[0]==='still'&&r[5]).length,30);
assert.ok(fired>=150 && hits>=145 && hits/fired>=.9);
