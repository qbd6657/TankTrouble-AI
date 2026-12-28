// Fixed observations, not an outcome test: once an action differs the next
// recorded frame no longer describes the new controller's actual position.
import assert from 'node:assert/strict';
import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
const games=JSON.parse(gunzipSync(readFileSync(new URL('./leagueDuel.json.gz',import.meta.url))));
for (const [game,inputs] of Object.entries(games)){
 const keys={};
 for (const input of inputs){
   const [tick,mask]=step(input).split(',');
   keys[tick]=+mask;
 }
 if(game==='442'){
   assert.ok(!(keys[18]&16 && keys[53]&16),'repeated long bank');
   assert.equal(keys[398]&16,0,'spent last shot on an uncertain intercept');
 }else if(game==='447'){
   assert.ok(keys[202]&8,'turn toward opponent before rounding the corner');
   assert.ok(!(keys[202]&1),'do not expose the hull before aiming');
 }else{
   const fire=Object.keys(keys).filter(t=>t>=235&&(keys[t]&16));
   assert.ok(fire.length&&fire[0]<=250,'missed early intercept against closing tank');
 }
}
console.log('442 reserve, 447 pre-aim and 448 interception passed');

