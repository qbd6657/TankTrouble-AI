import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const rows=JSON.parse(gunzipSync(readFileSync(new URL('settled490.json.gz',import.meta.url))));
let fired;
for(const row of rows){
 const [t,mask,,,,reason]=step(row).split(',');
 if(+t>=1100 && (+mask&16)){fired=+t;console.log(t,reason);break}
}
assert.ok(fired && fired<1176,'use the free slot before the opponent opens fire');
