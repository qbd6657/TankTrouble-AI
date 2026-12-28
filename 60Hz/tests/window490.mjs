import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const rows=JSON.parse(gunzipSync(readFileSync(new URL('window490.json.gz',import.meta.url))));
let fired;
for(const row of rows){
 const [tick,mask,,,,reason]=step(row).split(',');
 if(+tick>=1265 && (+mask&16)){console.log(tick,reason);fired=+tick;break}
}
assert.ok(fired<=1275,'fire on the aligned approach before the return volley');
