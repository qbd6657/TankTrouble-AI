// Run from the project root. Optional argument: an older Gen1 model directory.
// Replays fixed enemy poses until firing, then simulates only the laser.
// The worker hull is an approximation, not the native Flash hit test.
import assert from 'node:assert/strict';
import fs from 'node:fs';import {pathToFileURL} from 'node:url';
const {cases,inputs}=JSON.parse(fs.readFileSync(new URL('laserEscape.json',import.meta.url)));
const worker=fs.readFileSync('60Hz/src/worker.mjs','utf8').replaceAll("'../","'"+pathToFileURL('60Hz').href+'/').replace("let session;","export let session;");
async function load(path){
const brain=fs.readFileSync(path+'/brain.mjs','utf8').replace('return {scoreHud,wall','return {botDrivePose,botCurrentPose,scoreHud,wall');
const code=worker.replace(pathToFileURL('60Hz').href+'/一代-Gen1/brain.mjs','data:text/javascript;base64,'+Buffer.from(brain).toString('base64'));
return import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'));
}
function run(sim,input,dx=0,dy=0,log=false){
let r=input.split('|'),head=r[0].split(','),me=r[3+Number(head[3])].split(','),pending=+head[13],beam=r.find(x=>x.startsWith('laser')).split(',');
me[0]=+me[0]+dx;me[1]=+me[1]+dy;
let p={x:+beam[2]+ +beam[5],y:+beam[3]+ +beam[6],vx:+beam[7],vy:+beam[8]};
let left=+beam[9],hit=0;
for(let i=0;i<left;i++){
head[13]=pending;r[0]=head.join(',');r[3+Number(head[3])]=me.join(',');
beam.splice(5,5,p.x-beam[2],p.y-beam[3],p.vx,p.vy,left-i);r[5]=beam.join(',');r.length=6;
let a=sim.step(r.join('|')).split(','),{root:g,brain:b,me:t}=sim.session;
let pose=b.botDrivePose(b.botCurrentPose(),(pending&1?1:0)-(pending&2?1:0),(pending&8?1:0)-(pending&4?1:0));
if(!pose.blocked)me.splice(0,3,pose.x,pose.y,pose.angle*180/Math.PI+90);
[t._x,t._y,t._rotation]=me.slice(0,3).map(Number);pending=+a[1]&15;head[1]++;r[1]=r[2]='';
for(let k=1;k<=30;k++){g.tacticsProjectileStep(p);if(t.hitTest(p.x,p.y)&&!hit)hit=i+1}
if(log)console.log(i,Math.round(t._x),Math.round(t._y),Math.round(t._rotation),pending,a[5],hit)
}
return hit;
}
function pre(sim,start,log=false){
let first=inputs[start-2].split('|'),me=first[3].split(','),pending=+first[0].split(',')[13];
for(let i=start;i<128;i++){
let r=inputs[i-2].split('|'),head=r[0].split(',');
if(i==start)r.splice(1,2,...inputs[0].split('|').slice(1,3));
head[13]=pending;r[0]=head.join(',');r[3]=me.join(',');
let a=sim.step(r.slice(0,5).join('|')).split(','),b=sim.session.brain;
let pose=b.botDrivePose(b.botCurrentPose(),(pending&1?1:0)-(pending&2?1:0),(pending&8?1:0)-(pending&4?1:0));
if(!pose.blocked)me.splice(0,3,pose.x,pose.y,pose.angle*180/Math.PI+90);
pending=+a[1]&15;
if(log&&i%3==0) console.log(i,Math.round(me[0]),Math.round(me[1]),Math.round(me[2]),pending,a[5]);
}
let r=cases[0][1].split('|'),h=r[0].split(',');h[13]=pending;r[0]=h.join(',');r[3]=me.join(',');
return [Math.round(me[0]),Math.round(me[1]),run(sim,r.join('|'))]
}
function trials(sim){
let hit=0,total=0,by=[];
for(let gap of [1.8,3,4.8,6.6,8.4]){
let n=0;
for(let angle of [0,30,60,90,120,150])for(let dir of [-1,1])for(let off of [-.2,-.12,-.06,0,.06,.12,.2]){
const r=cases[0][1].split('|'),s=+r[0].split(',')[4],a=r[3].split(','),b=r[4].split(','),l=r[5].split(',');
r[1]=Array.from({length:26},(_,x)=>Array.from({length:9},(_,y)=>'1'+Number(y==8)+Number(x==0)).join(',')).join(';');
a.splice(0,3,13*s,(4.5+off)*s,angle);a[5]=0;b.splice(0,3,(13-dir*(gap+.9))*s,4.5*s,90*dir);
l.splice(2,8,(13-dir*gap)*s,4.5*s,0,0,0,dir*s*560/19/1500,0,18);
r[0]=r[0].replace(/,10$/,',0');r[3]=a.join(',');r[4]=b.join(',');r[5]=l.join(',');
if(run(sim,r.join('|'))){hit++;n++}total++
}
by.push(n)}
console.log({hit,total,by});return hit
}

const sim=await load(process.argv[2]||'模型-Models/60Hz/一代-Gen1');
const results=[70,80,90,100,110,120].map(t=>pre(sim,t));
console.log('294 [x,y,hit frame or zero]',results);
let hits=0;
for(const [label,input] of cases){
 let n=0;for(let x=-16;x<=16;x+=4)for(let y=-6;y<=6;y+=3)if(run(sim,input,x,y))n++;
 console.log(label,n,'/45 hit');hits+=n;
}
const direct=trials(sim);
if(!process.argv[2]){
 assert.equal(results[0][2],0);
 assert.equal(results[1][2],0);
 assert.ok(hits<=112);
 assert.ok(direct<234);
}
