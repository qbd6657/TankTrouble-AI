import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import {fileURLToPath} from 'node:url';
const root=process.argv[2]||fileURLToPath(new URL('../',import.meta.url));

const url=file=>pathToFileURL(root+'/'+file).href;
let file=fs.readFileSync(root+'/src/worker.mjs','utf8').replace('../初代-Original/brain.mjs',url('初代-Original/brain.mjs')).replace('../一代-Gen1/brain.mjs',url('一代-Gen1/brain.mjs')).replace('let session;', 'export let session;');
const mod='data:text/javascript;base64,'+Buffer.from(file).toString('base64');
// Fixed duel shots and opponent positions. Ignore new trigger requests. Continue the last shot through its modeled lifetime.
import assert from 'node:assert/strict';
const agent=await import(mod);
const {s,grid,hull,v,frames,before}=JSON.parse(fs.readFileSync(new URL('200.json',import.meta.url)));
const turn=360/86,rad=a=>(a-90)*Math.PI/180;
const pts=hull.split(';').map(e=>e.split(',').map(v=>v*.0055*s));
function run(start,recorded=false,pending=2,quantize=false){
 const [enemy,me,b]=start<270?before[start-254]:frames[start-270];
 let [x,y,a]=me,cmd=pending,blocked=false,trace=[],prev='',min=99;
 const q={x:b[0],y:b[1],vx:v[0],vy:v[1]};
 let t;const row=(x,y,a,alive)=>[x,y,a,+alive,'bullet',+(t<270||!alive),1,1,+blocked,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');
 for(t=start;t<854;t++){
  const sample=t<270?before[t-254]:frames[t-270];
  if(sample){
   if(recorded)[x,y,a]=sample[1];
   [q.x,q.y]=sample[2];
  }
  const ball=['bullet6',0,q.x,q.y,0,q.x,q.y,q.vx,q.vy,854-t,0,0,1].join(',');
  const extra=[];
  if(t<270){
   const [bx,by]=sample[3],a0=rad(58.604651162790724);
   extra.push(['bullet5',0,bx,by,0,bx,by,s/80*Math.cos(a0),s/80*Math.sin(a0),852-t,0,1,1].join(','));
  }
  const output=agent.step([['AI',t+1,1,1,s,5,'watch',200,0,0,0,0,-1,cmd&15].join(','),t===start?grid:'',t===start?hull:'',row(...(sample?.[0]??frames[0][0]),t<270),row(x,y,a,true),ball,...extra].join('|')).split(',');
  if(output[5]!=prev){trace.push([t,output[5],+output[1]]);prev=output[5]}
  const g=agent.session.root;
  const d=(cmd&8?1:0)-(cmd&4?1:0),speed=cmd&1?s/30:cmd&2?-s/48:0;
  cmd=+output[1];
  const wall=(X,Y,A)=>pts.some(([u,w])=>g.tacticsEdge(X-u*Math.sin(rad(A))-w*Math.cos(rad(A)),Y+u*Math.cos(rad(A))-w*Math.sin(rad(A))));
  let X=x,Y=y,A=a+d*turn;
  for(let k=1;k<=5;k++){X+=speed*Math.cos(rad(a+k*d*turn/5))/5;Y+=speed*Math.sin(rad(a+k*d*turn/5))/5}
  blocked=wall(X,Y,A);
  if(blocked){if(!wall(x,y,A)){X=x;Y=y}else{A=a;X=x+speed*Math.cos(rad(a));Y=y+speed*Math.sin(rad(a));if(wall(X,Y,A)){X=x;Y=y}}}
  g.tacticsAdvanceProjectile(q,3);
  for(const [xx,yy,aa] of [[x,y,a],[X,Y,A]]){
   let dx=(q.x-xx)/s,dy=(q.y-yy)/s,c=Math.cos(rad(aa)),l=Math.sin(rad(aa)),u=dx*c+dy*l,w=Math.abs(dy*c-dx*l);
   min=Math.min(min,Math.hypot(dx,dy));
   if(Math.abs(u)<=.245&&w<=.19||u>0&&u<=.31&&w<=.065)return {hit:t+1,trace:trace.slice(0,5),min};
  }
  x=quantize?Math.round(X*20)/20:X;y=quantize?Math.round(Y*20)/20:Y;a=(A+540)%360-180;
 }
 return {hit:null,trace:trace.slice(0,5),min};
}

assert.equal(run(270,true).hit,289);
for(const start of [254,255,260,265,268,269,270,271,272]){
 for(const quantize of [false,true]){
  const r=run(start,false,start<=264?6:2,quantize);
  if(start<=270){assert.equal(r.hit,null);if(start===270)assert.equal(r.trace[0][1],'residual-exit');} console.log(start,quantize,r.hit,r.trace[0]);
 }
}

