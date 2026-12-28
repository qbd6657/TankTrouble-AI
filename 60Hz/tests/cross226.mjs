import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import {fileURLToPath} from 'node:url';
const root=process.argv[2]||fileURLToPath(new URL('../',import.meta.url));

const url=file=>pathToFileURL(root+'/'+file).href;
let file=fs.readFileSync(root+'/src/worker.mjs','utf8').replace('../初代-Original/brain.mjs',url('初代-Original/brain.mjs')).replace('../一代-Gen1/brain.mjs',url('一代-Gen1/brain.mjs')).replace('let session;', 'export let session;');
const mod='data:text/javascript;base64,'+Buffer.from(file).toString('base64');
import assert from 'node:assert/strict';
const agent=await import(mod);
// Branch from recorded poses, lock recorded shots and carry them past the original hit.
const cases=JSON.parse(fs.readFileSync(new URL('cross226.json',import.meta.url)));
cases.push(...JSON.parse(fs.readFileSync(new URL('hit227.json',import.meta.url))));
for(const {s,grid,rows,mode,n,h} of cases){
const hull=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url))).hull;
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
// Keep enemy shots and prior friendly shots. Suppress new friendly fire after branching.
// A pass means survival through 30 ticks after the recorded death, not a match win.
function run(start,quant=false){
 let future=[],x,y,a,cmd,blocked=false,hit=0;
 for(let t=(h-90);t<h+30;t++){
  const [orig,enemy,objects]=rows[Math.min(89,t-(h-90))],me=orig.slice();
  if(t<=start){
   [x,y,a]=me;
   const next=rows[t-h+91][0],da=(next[2]-a+540)%360-180;
   cmd=(Math.hypot(next[0]-x,next[1]-y)>s*.027?1:Math.hypot(next[0]-x,next[1]-y)>.2?2:0)|(da>1?8:da< -1?4:0);
  }
  me[0]=x;me[1]=y;me[2]=a;me[8]=+blocked;
  const balls=t>(h-1)?future:objects.filter(b=>b[11]!==0 || t+b[9]-600<=start);

  if(t>start)me[5]=balls.filter(b=>b[11]===0).length;
  const out=agent.step([['AI',t+1,1,0,s,5,mode,n,0,0,0,0,-1,cmd].join(','),t==(h-90)?grid:'',t==(h-90)?hull:'',me,enemy,...balls].join('|')).split(',');
  if(t<start)continue;


  let d=(cmd&8?1:0)-(cmd&4?1:0),v=(cmd&1?s/30:cmd&2?-s/48:0);
  cmd=+out[1]&15;let X=x,Y=y,A=a+d*turn;
  for(let k=1;k<=5;k++){X+=v*Math.cos(rad(a+k*d*turn/5))/5;Y+=v*Math.sin(rad(a+k*d*turn/5))/5}
  blocked=wall(X,Y,A);
  if(blocked){if(!wall(x,y,A)){X=x;Y=y}else{A=a;X=x+v*Math.cos(rad(a));Y=y+v*Math.sin(rad(a));if(wall(X,Y,A)){X=x;Y=y}}}
  future=[];
  for(const b of balls){
   if(!b[0].startsWith("bullet"))continue;
   const q={x:b[5],y:b[6],vx:b[7],vy:b[8]};
   agent.session.root.tacticsAdvanceProjectile(q,3);
   if(t>=(h-1) && b[9]>1)future.push([b[0],0,q.x,q.y,0,q.x,q.y,q.vx,q.vy,b[9]-1,0,b[11],1]);
   for(const [u,w,r] of [[x,y,a],[X,Y,A]]){
    let dx=(q.x-u)/s,dy=(q.y-w)/s,c=Math.cos(rad(r)),l=Math.sin(rad(r)),along=dx*c+dy*l,cross=Math.abs(dy*c-dx*l);

    if(b[11]===0&&b[9]>=598)continue;
    if(Math.abs(along)<=.245&&cross<=.19||along>0&&along<=.31&&cross<=.065)hit ||= [t+1,b[0]];
   }
  }
  if(hit)break;
  x=quant?Math.round(X*20)/20:X;y=quant?Math.round(Y*20)/20:Y;a=A;
 }
 return hit;
}

for(const quant of [false,true]){
 const offsets=n===227?[48,46,42,38,34,30,28,26,24,22,20]:[70,60,50,45,35,25,15];
 const survived=offsets.filter(delta=>!run(h-delta,quant));
 console.log(n,quant?'rounded':'continuous',survived.length,'of',offsets.length,survived.join(','));
 if(!process.argv.includes('--baseline'))assert.ok(survived.length>=({215:5,217:7,218:4,221:6,226:1,227:11})[n]);
}
}
