// Fixed replay enemies and projectiles, movement approximation. Stop at first
// fire request and check its trajectory against the recorded future poses.
// New own shots from the original replay must not spawn under the new tank.
import fs from 'node:fs';import {pathToFileURL} from 'node:url';import {gunzipSync} from 'node:zlib';
const worker=fs.readFileSync('60Hz/src/worker.mjs','utf8').replaceAll("'../","'"+pathToFileURL('60Hz').href+'/').replace("let session;","export let session;");
const model=process.argv[2]||'模型-Models/60Hz/一代-Gen1';
const code=worker.replace(pathToFileURL('60Hz').href+'/一代-Gen1/brain.mjs',pathToFileURL(model+'/brain.mjs').href);
const sim=await import('data:text/javascript;base64,'+Buffer.from(code).toString('base64'));
for(const num of [305,306]){
const dir='60Hz/决策记录-Traces/',filename=fs.readdirSync(dir).find(f=>f.startsWith('round-'+num+'-p0-1797429'));
const inputs=gunzipSync(fs.readFileSync(dir+filename)).toString().trim().split('\n').map(JSON.parse).filter(d=>d[0]==='input').map(d=>d[3].split('|'));
const data=Object.fromEntries(inputs.map(r=>[+r[0].split(',')[1],r]));
function run(start,end){
let initial,me,cmd,hit=0,nearest=99,shots=[],why={},last,peak=0;
for(let j=Math.max(2,start-65),first=true;j<start;j++){
 if(!data[j])continue;
 const row=data[j].slice();if(first){row.splice(1,2,...inputs[0].slice(1,3));first=false}sim.step(row.join('|'))
}
for(let i=start;i<=end;i++){
if(!data[i])continue;
const r=data[i].slice(),head=r[0].split(','),s=+head[4],turn=360/86;
if(!me){me=r[3].split(',');cmd=+head[13];initial=new Set(r.slice(5).map(x=>x.split(",")[0]))}
for(let k=r.length-1;k>=5;k--){let b=r[k].split(',');if(b[0].startsWith('bullet')&&+b[11]===0&&!initial.has(b[0]))r.splice(k,1)}
head[13]=cmd&15;r[0]=head.join(',');r[3]=me.join(',');
const now=performance.now(),a=sim.step(r.join('|')).split(','),{root:g,me:t}=sim.session;
peak=Math.max(peak,performance.now()-now);
why[a[5]]=(why[a[5]]||0)+1;
let [x,y,h]=me.slice(0,3).map(Number);
const foe=r[4].split(',');nearest=Math.min(nearest,Math.hypot(x-foe[0],y-foe[1])/s);
for(const row of r.slice(5)){
let b=row.split(',');if(!b[0].startsWith('bullet'))continue;
let p={x:+b[5],y:+b[6],vx:+b[7],vy:+b[8]};
for(let k=0;k<3;k++){g.tacticsProjectileStep(p);if(t.hitTest.call({s,_x:x,_y:y,_rotation:h},p.x,p.y))hit=i}
}
if(hit)break;
let v=cmd&1?s/30:cmd&2?-s/48:0,d=(cmd&8?1:0)-(cmd&4?1:0),angle=h+d*turn;
const rad=a=>(a-90)*Math.PI/180;
function wall(x,y,a){let c=Math.cos(rad(a)),l=Math.sin(rad(a));return t.hitPointsFront.some(({x:u,y:w})=>g.tacticsEdge(x-(u*l+w*c)*s*.0055,y+(u*c-w*l)*s*.0055))}
let u=x,w=y;
for(let k=1;k<=5;k++){u+=v*Math.cos(rad(h+k*d*turn/5))/5;w+=v*Math.sin(rad(h+k*d*turn/5))/5}
if(wall(u,w,angle)){u=x;w=y;if(wall(x,y,angle))angle=h}
if(cmd&16){
 shots.push(i);
 let p={x:u+Math.cos(rad(angle))*s*4.5/16,y:w+Math.sin(rad(angle))*s*4.5/16,vx:Math.cos(rad(angle))*s/80,vy:Math.sin(rad(angle))*s/80};
 for(let z=1;z<=60;z++){
 g.tacticsAdvanceProjectile(p,3);
 if(!data[i+z])continue;
 const [X,Y,A]=data[i+z][4].split(',').map(Number);
 if(t.hitTest.call({s,_x:X,_y:Y,_rotation:A},p.x,p.y)){shots.push('contact@'+(i+z));break}
 }
 if(start<1000&&num==305)break;
}
me.splice(0,3,Math.round(u*20)/20,Math.round(w*20)/20,(angle+540)%360-180);
cmd=+a[1];if(start>=1000||num===306)cmd&=15;last=[Math.round(u),Math.round(w)];
}
console.log(num,start,hit||'ok',last,nearest.toFixed(2),shots.join(','),why.breakout||0,why.rush||0,peak.toFixed(1))
}
if(num==305){for(let t of [810,850,900])run(t,988);for(let t of [1380,1400,1420,1430,1440,1450])run(t,1489)}
else for(let t of [275,290,300,310,320,330])run(t,362)
}
