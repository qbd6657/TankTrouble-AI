// Gen1 Round 460. Replay observations through the actual live worker and
// separately compare the laser solver with the native recorded beam tip.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import {step} from '../src/worker.mjs';
const trace=JSON.parse(gunzipSync(readFileSync(new URL('./beam460.json.gz',import.meta.url))));
let response;
for(const input of trace.inputs) response=step(input).split(',');
assert.equal(+response[0],838);
assert.equal(+response[1]&16,0,'460: returning beam must not be fired');
assert.ok(+response[1]&15,'seek a new angle instead of freezing');
const source=readFileSync(new URL('../../模型-Models/60Hz/一代-Gen1/brain.mjs',import.meta.url),'utf8')
 .replace('return {scoreHud,wall','return {botLaserRay,botLaserStep,botLaserReturn,scoreHud,wall');
const {createBrain}=await import('data:text/javascript;base64,'+Buffer.from(source).toString('base64'));
for(const [id,scale,maze,[x,y,angle],points,unsafe] of trace.cases){
 const g={maze,SCALE:scale,game:{},simHz:60,LASERHITCHECKINTERVALS:30,LASERSPEED:560/19,LASERLIFETIME:19,LASERDEADLY:7};
 const brain=createBrain(g,{_x:x,_y:y,_rotation:angle},maze);
 const a=(angle-90)*Math.PI/180;
 const ray=brain.botLaserRay(x,y,angle);
 for(let k=1;k<=570;k++){
   brain.botLaserStep(ray);
   if(points[k])assert.ok(Math.hypot(ray.x-points[k][0],ray.y-points[k][1])<0.002,'beam '+id+' step '+k);
 }
 assert.equal(brain.botLaserReturn({x,y,angle:a,cos:Math.cos(a),sin:Math.sin(a)}),unsafe,'return '+id);
}
console.log('460 live veto, wall caps, twip rounding, long returns and safe bank passed');

