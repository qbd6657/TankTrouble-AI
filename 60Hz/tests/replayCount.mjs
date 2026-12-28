// Compare identical observation histories, including decision labels and trigger bits.
import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {resolve} from 'node:path';
const base=process.argv[2] ? pathToFileURL(resolve(process.argv[2])+'/') : new URL('../',import.meta.url);
const series=JSON.parse(gunzipSync(readFileSync(new URL('tests/rust476.json.gz',base))));
for(const generation of [1,0]){
  const baseline=await import(new URL('src/worker.mjs?league'+generation,base));
  const replay=await import(new URL('src/worker.mjs?practice'+generation,base));
  const errors=[];
  for(const row of series){
    const pos=row.indexOf('|'), head=row.slice(0,pos).split(',');
    head[2]=generation;
    head[7]=475;
    const expected=baseline.step(head.join(',')+row.slice(pos));
    head[7]=0;
    head[14]='practice';
    head[15]=0;
    const actual=replay.step(head.join(',')+row.slice(pos));
    if(actual!==expected) errors.push(head[1]);
  }
  assert.ok(series.length>400 && errors.length===0,'model '+generation+' mismatches '+errors.length+' first '+errors[0]);
}
