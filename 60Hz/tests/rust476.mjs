// Fixed observations validate decisions, not the altered game's outcome.
import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {step} from '../src/worker.mjs';
const series=JSON.parse(gunzipSync(readFileSync(new URL('rust476.json.gz',import.meta.url))));
const actions=new Map();
for(const row of series){
  const [frame,mask]=step(row).split(',');
  actions.set(+frame,+mask);
}
for(const tick of [143]){
  assert.ok(actions.has(tick));
  assert.equal(actions.get(tick)&16,0,'unreliable bank at '+tick);
}
assert.ok([439,487].every(t=>actions.get(t)&16),'retain direct shots against an unloaded opponent');
console.log('476 long bank rejected and close shots retained');
