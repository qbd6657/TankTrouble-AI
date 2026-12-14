import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const {step}=await import(process.argv[2]?pathToFileURL(process.argv[2]+'/src/worker.mjs'):new URL('../src/worker.mjs',import.meta.url));
const {hull}=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url)));
const s=50,turn=360/86;
let grid=Array.from({length:9},(_,x)=>Array.from({length:7},(_,y)=>'1'+Number(y==6)+Number(x==0)).join(',')).join(';');
function tank(x,y,a,w='bullet'){return [x*s,y*s,a,1,w,0,1,1,0,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',')}
function crate(id,x,y,w){return ['crate'+id,1,x*s,y*s,0,0,0,0,0,0,0,'',1,1,w].join(',')}
function run(t,me,enemy,...items){return step([['AI',t,1,0,s,5,'self',1,0,0,0,0,-1,0].join(','),t==1?grid:'',t==1?hull:'',me,enemy,...items].join('|')).split(',')}
const me=tank(2.5,3.5,0),foe=tank(7.5,5.5,90),laser=crate(1,2.5,1.5,'laser'),other=crate(2,3.5,3.5,'gatling');
const far=crate(4,8.5,3.5,'laser'),left=tank(.5,5.5,180);
const near=crate(5,1.5,2.5,'gatling');

const start=tank(1.5,3.5,90);
run(1,start,left,near);
assert.equal(run(2,start,left,near,far)[5],'pickup');
assert.notEqual(run(1,start,tank(7.5,5.5,180),far)[5],'pickup');
assert.notEqual(run(1,start,tank(.5,3.5,90),far)[5],'pickup');
assert.equal(run(1,start,left,far)[5],'pickup');
assert.notEqual(run(2,start,left)[5],'pickup');
function drive(){
 const map=grid.split(';').map(c=>c.split(','));
 const pts=hull.split(';').map(e=>e.split(',').map(v=>v*.0055*s));
 const rad=a=>(a-90)*Math.PI/180;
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


 let x=1.5,y=3.5,a=90,prev='',changes=[];
 for(let t=1;t<600;t++){
  const out=run(t,tank(x,y,a),left,near,far);
  if(prev!==out[5]){prev=out[5];changes.push([t,prev,x.toFixed(1),y.toFixed(1)])}
  const m=+out[1],d=(m&8?1:0)-(m&4?1:0),v=m&1?1/30:m&2?-1/48:0;
  for(let j=1;j<=5;j++){let r=(a+j*turn*d/5-90)*Math.PI/180;x+=Math.cos(r)*v/5;y+=Math.sin(r)*v/5}
  a=(a+turn*d+540)%360-180;
  assert.ok(!wall(x*s,y*s,a), "crossed a wall on frame "+t);
  if(Math.hypot(x-8.5,y-3.5)<.25){console.log(t,changes.slice(0,10));return true}
 }
 console.log(x,y,changes.slice(0,12));return false;
}
assert.ok(drive());
grid=grid.split(';').map((c,x)=>x!==4?c:c.split(',').map((v,y)=>y!==1?v.slice(0,2)+'1':v).join(',')).join(';');
assert.ok(drive());
