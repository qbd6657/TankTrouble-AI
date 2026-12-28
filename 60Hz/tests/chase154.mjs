// Round 154, fixed recorded projectiles, reconstructed velocities and one tick input delay.
// No extra shots are spawned. Compare against the recorded tank motion.
import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const {step}=await import(process.argv[2]?pathToFileURL(process.argv[2]+'/src/worker.mjs'):new URL('../src/worker.mjs',import.meta.url));
const {s,hull,grid,frames}=JSON.parse(fs.readFileSync(new URL('154.json',import.meta.url)));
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

function run(start,replay=false){
 let [x,y,a]=frames[start][1],cmd=2,blocked=false,trace=[],prev='',min=99;
 const row=(x,y,a,alive,count)=>[x,y,a,+alive,'bullet',count,1,+(count<5),+blocked,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');

 for(let t=start;t<=618;t++){
  const [enemy,me,balls]=frames[t];
  const output=step([['AI',t+1,1,1,s,5,'watch',154,0,0,0,0,-1,cmd&15].join(','),t==start?grid:'',t==start?hull:'',row(...enemy,true,1),row(x,y,a,true,3),...balls.map(b=>b.join(','))].join('|')).split(',');
  if(t===572 && start===572)assert.equal(+output[1]&3,1,'leave reverse pursuit with forward drive'); if(output[5]!=prev){trace.push([t,output[5]]);prev=output[5]}
  let d=(cmd&8?1:0)-(cmd&4?1:0),v=(cmd&1?s/30:cmd&2?-s/48:0);
  cmd=+output[1];let X=x,Y=y,A=a+d*turn;
  for(let k=1;k<=5;k++){X+=v*Math.cos(rad(a+k*d*turn/5))/5;Y+=v*Math.sin(rad(a+k*d*turn/5))/5}
  blocked=wall(X,Y,A);
  if(!blocked){x=X;y=Y;a=(A+540)%360-180}

  if(replay)[x,y,a]=me;
  for(const [name,,bx,by] of balls){
  let dx=(bx-x)/s,dy=(by-y)/s,c=Math.cos(rad(a)),l=Math.sin(rad(a)),u=dx*c+dy*l,vv=Math.abs(dy*c-dx*l);

   min=Math.min(min,Math.hypot(dx,dy));
   if(Math.abs(u)<=.245&&vv<=.19||u>0&&u<=.31&&vv<=.065)return {hit:name,t,trace,min};
  }
 }
 return {hit:null,trace,min};
}
for(const start of [548,555,565,572,580,590]){
 const result=run(start);
 assert.equal(result.hit,null);
 if(start===572 || start===580)assert.deepEqual(result.trace[0],[start,'chase-exit']);
 console.log(start,result.hit,result.min.toFixed(3),result.trace.filter(x=>x[1].includes('chase')));
}
assert.equal(run(572,true).hit,'bullet7');

