// Controlled steering/trigger test from replay 040, not a full simulation.
// Fixed target or scripted lateral displacement, one frame of queued input.
// No incoming projectiles, hull collisions, or scoring in this fixture.
import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
const {step}=await import(process.argv[2] ? pathToFileURL(process.argv[2]+'/src/worker.mjs') : new URL('../src/worker.mjs',import.meta.url));
const {s,grid,hull,player,ai}=JSON.parse(fs.readFileSync(new URL('040.json',import.meta.url)));
const turn=360/86;
function test(gen,start,stock=0,lateral=0){
 let [x,y,a]=ai;a=start;let cmd=0,aim=a,free=true,shots=[];
 const row=(x,y,a,b=0,free=true)=>[x,y,a,1,'bullet',b,+free,+(b<5),0,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',');
 for(let t=3;t<75;t++){
  const out=step([['AI',t,gen,1,s,5,'self',40,0,0,0,0,-1,cmd&15].join(','),t===3?grid:'',t===3?hull:'',row(player[0]+lateral*Math.min(t-3,12)*s/30,player[1],player[2]),row(x,y,a,stock,free)].join('|')).split(',');
  let d=(cmd&8?1:0)-(cmd&4?1:0),fire=!!(cmd&16)&&free&&stock<5,target=aim+d*turn;
  if(gen&&fire){let delta=(target-a+540)%360-180;if(Math.abs(delta)<=turn+.0001)d=Math.round(delta/turn)}
  let v=cmd&1?s/30:cmd&2?-s/48:0;
  for(let k=1;k<=5;k++){let ang=(a+k*d*turn/5-90)*Math.PI/180;x+=v*Math.cos(ang)/5;y+=v*Math.sin(ang)/5}
  a=(a+turn*d+540)%360-180;
  if(fire&&(!gen||Math.abs((target-a+540)%360-180)<.0001)){
   shots.push([t,+a.toFixed(2)]);stock++;if(shots.length===2||stock===5)break;
  }
  free=!fire;cmd=+out[1];aim=+out[4]
 }
 return shots;
}

import assert from 'node:assert/strict';
const opening=test(1,ai[2]),front=test(1,180),last=test(1,180,4);
console.log({opening,front,last});
assert.ok(opening[0][0]<=15 && Math.abs(opening[0][1])>179.9);
assert.equal(front[0][0],4);
assert.ok(front[1][0]-front[0][0]<=7);
assert.equal(last[0][0],4);
for(const angle of [90,-90,0,180-4*turn]){
 const shots=test(1,angle);
 console.log(angle,shots);
 assert.ok(shots.length && Math.abs(shots[0][1])>=174);
}
for(const sign of [-1,1]){
 const shots=test(1,ai[2],0,sign);
 console.log("crossing",sign,shots);
 assert.ok(shots.length && shots[0][1]*sign>0);
}



