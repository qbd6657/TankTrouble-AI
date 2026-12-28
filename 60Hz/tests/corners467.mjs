// Replay observations test decisions, not outcomes once a command changes.
import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const obs=JSON.parse(gunzipSync(readFileSync(new URL('./corners467.json.gz',import.meta.url))));
for(const [n,frames] of Object.entries(obs)){
  const a=[];
  for(const frame of frames){
    const [t,mask,,,,reason]=step(frame).split(',');
    a[t]={mask:Number(mask),reason};
  }
  if(n==='467'){
    assert.ok(!(a[248].mask&1) && (a[248].mask&8),'prepare bank behind cover');
    assert.ok(!(a[276].mask&1),'avoid driving through incoming fire');
  }else{
    assert.ok(a.slice(265,310).some(c=>c && c.mask&16),'no corner shot');
    assert.ok(a.slice(323,336).some(c=>c && c.mask&2),'no backing arc');
    assert.ok(a.slice(333,340).filter(c=>c && c.mask&1).length<5,'blind charge');
  }
}
console.log('467 and 471 approach, shot and exit passed');
