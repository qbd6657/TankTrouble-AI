// Decisions on recorded inputs, independent of native match outcomes.
import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {step} from '../src/worker.mjs';
const rows=JSON.parse(gunzipSync(readFileSync(new URL('pocket782.json.gz',import.meta.url))));
const keys=new Map();
for(const row of rows){
  const [t,mask]=step(row).split(',').map(Number);
  keys.set(t,mask);
}
assert.equal(keys.size,1643);
assert.ok(keys.get(319)&2,'keep the safe reverse route out of the fork');
assert.ok(!(keys.get(743)&16),'do not rely on continuing forward through the bend');
assert.ok(keys.get(1042)&16,'keep the lead shot');
assert.ok(!(keys.get(1045)&16),'do not repeat a volley without covering a new moving exit');
assert.ok(keys.get(1566)&16,'keep the cross shot');
assert.ok(keys.get(1643)&16,'keep the final close shot');
console.log('782 route, aim, spread and final shot passed');
