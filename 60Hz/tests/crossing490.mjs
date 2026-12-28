// Recorded inputs test individual commands. Outcome checks require live rematches.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
import {step} from '../src/worker.mjs';
const cases=JSON.parse(gunzipSync(readFileSync(new URL('crossing490.json.gz',import.meta.url))));
function actions(n){
  return new Map(cases[n].map(row=>{
    const [tick,mask]=step(row).split(',');
    return [+tick,+mask];
  }));
}
for(const id of [488,490]){
  const keys=actions(id);
  assert.ok((keys.get(1)&3) && (keys.get(1)&12),'begin moving and turning together');
  if(id===490) for(let t=393;t<=397;t++) assert.equal(keys.get(t)&12,4,'keep tracking instead of turning away at '+t);
  if(id===490) assert.equal(keys.get(60)&16,0,'premature bank shot');
}
const keys=actions(489);
assert.equal(keys.get(599)&16,0,'unsettled intercept with last round');
for(let t=657;t<=681;t++){
  assert.equal(keys.get(t)&12,8,'keep aiming while braking at '+t);
}

