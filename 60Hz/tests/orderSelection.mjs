import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {step} from '../src/worker.mjs';

// This callback is used for offline diagnosis only. Each active decision
// must emit exactly the drive selected by the arbiter, even if fire is vetoed.
const games=JSON.parse(gunzipSync(readFileSync(new URL('crossing490.json.gz',import.meta.url))));
let conflicts=0,protectedRoutes=0,commits=0;
for(const [id,rows] of Object.entries(games)){
  let decisions=0;
  for(const row of rows){
    let expected;
    const output=step(row,(offers,winner,fire,reason)=>{
      assert.equal(expected,undefined);
      assert.ok(offers.includes(winner) && !winner.reject);
      const a=winner.action;
      if(offers.length>1){
        conflicts++;
        assert.ok(offers.every(x=>x.score<=winner.score));
      }
      if(offers.some(x=>x.reject==='route-risk'))protectedRoutes++;
      expected=[(a.move===1?1:a.move===-1?2:0)|(a.turn===1?8:a.turn===-1?4:0)|(fire?16:0),reason];
      decisions++;
      if(process.env.TANK_ORDER_TRACE==='1' && offers.length>1){
        console.log(JSON.stringify({id,tick:+row.split(',')[1],offers:offers.map(o=>({
          source:o.source,reason:o.reason,move:o.action.move,turn:o.action.turn,fire:o.fire,
          score:o.score,margin:o.clearance,angle:o.error,rejected:o.reject,veto:o.veto,exposure:o.exposure,blocked:o.blocked
        })),winner:winner.source,fire,reason}));
      }
    }).split(',');
    if(expected)assert.deepEqual([+output[1],output[5]],expected);
  }
  assert.ok(decisions>rows.length*.9);
  commits+=decisions;
}
assert.ok(conflicts>0 && protectedRoutes>0);
console.log({commits,conflicts,protectedRoutes});

