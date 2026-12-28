import fs from 'node:fs';
import assert from 'node:assert/strict';
import {step} from '../../../60Hz/src/worker.mjs';
const base=new URL('../../../60Hz/',import.meta.url);
const fixture=JSON.parse(fs.readFileSync(new URL('tests/frames.json',base),'utf8'));
let count=0, nonzero=0, worst=0;
for(const row of fixture.self){
  if(!row.startsWith('AI,'))continue;
  const parts=row.split('|'),header=parts[0].split(',');
  if(header[2]!=='1'||header[8]!=='0')continue;
  header[2]='2';parts[0]=header.join(',');
  const t=performance.now();
  const result=step(parts.join('|')).split(',');
  worst=Math.max(worst,performance.now()-t);
  const mask=Number(result[1]);assert.equal(Number(result[0]),Number(header[1]));
  assert(Number.isInteger(mask)&&mask>=0&&mask<=31);
  assert.notEqual(mask&3,3);assert.notEqual(mask&12,12);
  if(mask)nonzero++;count++;
  assert(result[5].startsWith('dot-')||mask===0,'not Dot policy');
}
assert(count>=4&&nonzero>0);
console.log(JSON.stringify({generation:2,frames:count,nonzero,worstMs:worst}));
