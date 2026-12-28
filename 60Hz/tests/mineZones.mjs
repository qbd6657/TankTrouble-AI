import fs from 'node:fs';
import {gunzipSync} from 'node:zlib';
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';
// Exercise the compiled controller with the same delayed input and independent state.
const root=pathToFileURL('60Hz').href;
const model=fs.readFileSync('模型-Models/60Hz/一代-Gen1/brain.mjs','utf8')
 .replace('return {scoreHud,wall','return {probe(){return [botRays.length,botWideTracks.length,botZones.length]},botCurrentPose,botDrivePose,scoreHud,wall');
const code=fs.readFileSync('60Hz/src/worker.mjs','utf8').replaceAll("'../","'"+root+'/')
 .replace(root+'/一代-Gen1/brain.mjs','data:text/javascript;base64,'+Buffer.from(model).toString('base64'))
 .replace('let session;', 'export let session;');
const load=id=>import('data:text/javascript;base64,'+Buffer.from(code).toString('base64')+'#'+id);
const a=await load(0),b=await load(1),c=await load(2);
const dir='60Hz/决策记录-Traces/';
const file=fs.readdirSync(dir).find(x=>x.startsWith('round-305-p0-1797429597469'));
const rows=gunzipSync(fs.readFileSync(dir+file)).toString().trim().split('\n').map(JSON.parse).filter(d=>d[0]==='input').map(d=>d[3].split('|'));
let count=0,diff=0;
for(const r of rows){
 const tick=+r[0].split(',')[1];if(tick<1369)continue;
 if(!count)r.splice(1,2,...rows[0].slice(1,3));
 const clean=r.filter(x=>!x.startsWith('mine-'));
 const mines=r.filter(x=>x.startsWith('mine-')).map(x=>{let v=x.split(',');v[19]=100;return v.join(',')});
 const x=a.step([...clean,...mines].join('|')),y=b.step(clean.join('|'));
 const remote=mines.map(o=>{let v=o.split(',');v[2]=v[5]=40;return v.join(',')});
 assert.equal(c.step([...clean,...remote].join('|')),y);
 const [shots,tracks,zones]=a.session.brain.probe();
 assert.equal(zones,3);assert.equal(shots,tracks);
 count++;if(x!==y)diff++;
}
console.log({count,remoteDifferences:0,localRouteDifferences:diff});
const g=a.session.brain,here=g.botCurrentPose();
const face={...here,cos:0,sin:-1,angle:-Math.PI/2,steps:undefined};
let p=face;
for(let k=0;k<40;k++){let next=g.botDrivePose(p,1,0);if(next.blocked)break;p=next}
console.log('stop',p.x,p.y);
assert.ok(p.y>181.95+0.52*78);
assert.ok(p.y<here.y-10);
assert.ok(!g.botDrivePose(p,-1,0).blocked);

