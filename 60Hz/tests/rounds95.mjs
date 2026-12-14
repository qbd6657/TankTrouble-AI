// Fixed replay projectiles, continuing the fatal shot past impact.
// Rounds 93 and 95 simulate movement against the saved projectile field.
// Round 94 replays the recorded poses and pending controls up to the shot.
// Counterfire is not spawned. The test asserts the trigger, not a match win.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
const {step}=await import(process.argv[2]?pathToFileURL(process.argv[2]+'/src/worker.mjs'):new URL('../src/worker.mjs',import.meta.url));
const hull=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url))).hull;
function run({n,start,grid,s,initial,pending,rows}){
const turn=360/86,rad=a=>(a-90)*Math.PI/180;
const map=grid.split(';').map(c=>c.split(','));
const pts=hull.split(';').map(e=>e.split(',').map(v=>v*.0055*s));
function wall(x,y,a){
 const c=Math.cos(rad(a)),l=Math.sin(rad(a)),w=Math.floor(s/16);
 return pts.some(([u,v])=>{
 const X=x-u*l-v*c,Y=y+u*c-v*l;
 const i=Math.round(X/s),j=Math.round(Y/s);
 for(let r=j-1;r<=j;r++)if(Math.abs(X-Math.floor(i*s))<=w&&Y>=Math.floor(r*s)-w&&Y<=Math.floor((r+1)*s)+w&&(i===0||map[i]?.[r]?.[2]==='1'))return true;
 for(let col=i-1;col<=i;col++)if(Math.abs(Y-Math.floor(j*s))<=w&&X>=Math.floor(col*s)-w&&X<=Math.floor((col+1)*s)+w&&(j===0||map[col]?.[j-1]?.[1]==='1'))return true;
 return false;
 });
}
let shot=false,reserved=false;
let [x,y,a]=initial,cmd=pending,hit=false,min=100,trace=[],blocked=false,free=true;
for(let i=0;i<rows.length;i++){
 const [other,balls]=rows[i],t=i+start;
 if(n===94){[x,y,a]=rows[i][2];cmd=rows[i][3]&15;}
 const tank=(who,X,Y,A)=>{let b=balls.filter(v=>v[1]==who).length;return [X,Y,A,1,'bullet',b,+(who||free),+(b<5),+(!who&&blocked),0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',')};
 const out=step([['AI',t+1,1,0,s,5,'self',n,0,0,0,0,-1,cmd&15].join(','),i?'':grid,i?'':hull,tank(0,x,y,a),tank(1,...other),...balls.map(([name,own,ttl,X,Y,vx,vy])=>[name,0,X,Y,0,X,Y,vx,vy,ttl,0,own,1].join(','))].join('|')).split(',');
 if(+out[1]&16)shot=true;
 if(out[5]==='reserve')reserved=true;

 if(process.argv.includes("--detail") && trace.at(-1)?.[1]!=out[5])trace.push([t,out[5],+out[1],+x.toFixed(1),+y.toFixed(1)]);
 for(const [name,own,ttl,X,Y] of balls){
  const dx=(X-x)/s,dy=(Y-y)/s,u=dx*Math.cos(rad(a))+dy*Math.sin(rad(a)),w=Math.abs(dy*Math.cos(rad(a))-dx*Math.sin(rad(a)));
  if(!own&&ttl>596)continue;
  min=Math.min(min,Math.hypot(dx,dy));
  if(Math.abs(u)<=.24&&w<=.18||u>0&&u<=.31&&w<=.045)hit=[t,name];
 }
 if(hit)break;
 const d=(cmd&8?1:0)-(cmd&4?1:0),v=cmd&1?s/30:cmd&2?-s/48:0;
 let X=x,Y=y,A=a+turn*d;
 for(let k=1;k<=5;k++){X+=v*Math.cos(rad(a+k*d*turn/5))/5;Y+=v*Math.sin(rad(a+k*d*turn/5))/5}
 blocked=wall(X,Y,A);
 if(!blocked){x=X;y=Y;a=(A+540)%360-180}
 free=!(cmd&16);cmd=+out[1];
}
console.log(n,start,{hit,min,shot,reserved});
if(process.argv.includes('--detail'))console.log(trace);
if(n===94)return !shot && reserved;
return !hit;
}
const results=JSON.parse(fs.readFileSync(new URL('rounds95.json',import.meta.url))).map(run);
if(!process.argv.includes('--baseline'))assert.ok(results.every(Boolean));
