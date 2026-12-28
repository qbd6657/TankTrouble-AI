// Recorded input only. The full interactive rematch is a separate test.
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {step} from '../src/worker.mjs';

const inputs=gunzipSync(readFileSync(new URL('./opening429.txt.gz',import.meta.url))).toString().trimEnd().split('\n');
const keys=[0];
for(const input of inputs){
  const [frame,mask]=step(input).split(',').map(Number);
  assert.ok(frame>=keys.length);
  keys[frame]=mask;
}
assert.ok(keys[15]&16,'lost the first suppression shot');
assert.ok(keys.slice(25,33).some(mask=>mask&4),'did not correct the tight arc');
assert.ok(Array.from(keys.slice(27,45)).every(mask=>mask&1),'abandoned the exit');
assert.ok(keys.slice(45,52).some(mask=>mask&16),'missed the second shot');
console.log('429 pressure, exit and follow-up shot passed.');

