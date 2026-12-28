// Run the shipped AS2 schedule with deterministic outcomes and a fresh
// storage object on every resume. No game files or actual saves are touched.
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';
const src=readFileSync(new URL('../shared/menu.as',import.meta.url),'utf8');
const store={data:{result:'old'},flush(){return true;}};
const root={modelPort:1,gotoAndPlay(){},ratingBoard:{panel:{names:['a','b','c','d','e','f','g']},removeMovieClip(){}}};
const ctx=vm.createContext({_root:root,SharedObject:{getLocal:()=>store}});
vm.runInContext(src.slice(src.indexOf('function startLeague('),src.indexOf('function fillRatings(')),ctx);
let result='old', started;
for(let n=0;n<210;n++){
  store.data=structuredClone(store.data);
  ctx.startLeague();
  const l=root.league;
  started??=l.startedAt;
  assert.equal(l.startedAt,started);
  assert.equal(l.n,n);
  assert.equal(l.mapIndex,Math.floor(n/42));
  if(n%42===0){
    l.maps.push({grid:[n],start:[1,2],scale:100});
    assert.ok(ctx.checkpointLeague(l));
  }else assert.equal(root.rematch.round.frames[0][2][0],1+n%2);
  // Simulate an abandoned game before accepting any outcome.
  assert.equal(store.data.progress.n,n);
  assert.equal(store.data.result,result);
  const [a,b]=Array.from(l.pair).sort((x,y)=>x-y);
  l.stats[a].w++;l.stats[a].h++;l.stats[a].s++;l.stats[a].versus[b]+=2;
  l.n++;
  assert.ok(ctx.checkpointLeague(l));
  if(l.n%42===0){
    result=store.data.result;
    const [header,...rows]=result.split('|');
    assert.equal(header,l.n+',3');
    assert.equal(rows.length,7);
    rows.forEach((s,i)=>{
      const v=s.split(',').map(Number);
      assert.equal(v[0],i);assert.equal(v[1],l.n/42*12);
      assert.equal(v[2],(6-i)*l.n/42*2);
      assert.equal(v[4],Math.round(10000*(6-i)/6)/100);
      assert.equal(v[12],i+1);
    });
  }else assert.equal(store.data.result,result);
}
assert.equal(store.data.progress,undefined);
ctx.startLeague();
assert.equal(root.league.n,0);
assert.equal(store.data.result,result);
console.log('210 games, five cumulative updates and all resume boundaries passed');

