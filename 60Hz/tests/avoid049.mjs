// Recorded world positions through frame 195 of round 049. Hold the projectile
// path fixed; vary its owner, lifetime, and whether a live target can be shot.
// This checks controller commands; it does not simulate the countershot itself.
import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const {step}=await import(process.argv[2]?pathToFileURL(process.argv[2]+'/src/worker.mjs'):new URL('../src/worker.mjs',import.meta.url));
const {s,hull,grid,initial,enemy,balls}=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url)));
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
function run(start,owner,live=false,ttl=575,offset=0,loaded=false){
 let fired=null;let [x,y,a]=initial,cmd=0,blocked=false,first=null,margin=99,hit=false,escape=null,prev='',trace=[];
 const row=(x,y,a,alive,count)=>[x,y,a,+alive,'bullet',count,1,+(count<5),+blocked,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');
 for(let t=start;t<196;t++){
  let [bx,by]=balls[t-40];bx+=offset;
  let ball=['bullet6',0,bx,by,0,bx,by,0,(t<110?1:-1)*s/80,ttl-(t-start),0,owner,1].join(',');
  const output=step([['AI',t+1,1,1,s,5,'self',49,0,0,0,0,-1,cmd&15].join(','),t==start?grid:'',t==start?hull:'',row(...enemy,live,owner===0?1:0),row(x,y,a,true,live?(loaded?0:5):1),ball].join('|')).split(',');
  if((+output[1]&16) && fired===null) fired=t;
  if(output[5]!=prev){trace.push([t,output[5]]);prev=output[5]}
  if(!escape&&prev=='lane-escape')escape=t;
  let d=(cmd&8?1:0)-(cmd&4?1:0),v=(cmd&1?s/30:cmd&2?-s/48:0);
  if((cmd&15)&&!first)first=t;
  cmd=+output[1];let X=x,Y=y,A=a+d*turn;
  for(let k=1;k<=5;k++){X+=v*Math.cos(rad(a+k*d*turn/5))/5;Y+=v*Math.sin(rad(a+k*d*turn/5))/5}
  blocked=wall(X,Y,A);
  if(!blocked){x=X;y=Y;a=(A+540)%360-180}
  if(t>=start+ttl)continue;
  let dx=(bx-x)/s,dy=(by-y)/s,c=Math.cos(rad(a)),l=Math.sin(rad(a)),u=dx*c+dy*l,vv=Math.abs(dy*c-dx*l);
  margin=Math.min(margin,Math.hypot(dx,dy));
  if(Math.abs(u)<=.24&&vv<=.18||u>0&&u<=.31&&vv<=.045){hit=true;break}
 }
 console.log({start,owner,live,ttl,first,escape,hit,margin:+margin.toFixed(3),x:+x.toFixed(1),y:+y.toFixed(1)},process.argv.includes('--detail')?trace.slice(0,18):'');
 return {first,escape,hit,margin,fired};
}
const results=[run(40,1),run(110,1),run(110,0,true),run(40,1,false,25),run(40,1,false,575,s*2),run(110,0,true,490,0,true)];

if(!process.argv.includes('--baseline')){
 for(const idx of [0,1,2,5])assert.ok(!results[idx].hit && results[idx].margin>.30);
 assert.equal(results[0].first,41);
 assert.equal(results[1].first,111);
 assert.ok(results[2].first<130 && results[2].first!==null);
 assert.equal(results[3].escape,null);
 assert.equal(results[4].escape,null);
 assert.ok(results[5].fired!==null && results[5].fired<=113);
}
