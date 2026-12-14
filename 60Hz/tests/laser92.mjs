import fs from 'node:fs';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const {step}=await import(process.argv[2]?pathToFileURL(process.argv[2]+'/src/worker.mjs'):new URL('../src/worker.mjs',import.meta.url));
const {hull}=JSON.parse(fs.readFileSync(new URL('049.json',import.meta.url)));
const s=50,turn=360/86;
const grid=Array.from({length:9},(_,x)=>Array.from({length:7},(_,y)=>'1'+Number(y==6)+Number(x==0)).join(',')).join(';');
function tank(x,y,a,w='bullet'){return [x*s,y*s,a,1,w,0,1,1,0,0,0,'none',0,0,0,0,s/30,s/48,turn,s*.55].join(',')}
function crate(id,x,y,w){return ['crate'+id,1,x*s,y*s,0,0,0,0,0,0,0,'',1,1,w].join(',')}
function run(t,me,enemy,...items){return step([['AI',t,1,0,s,5,'self',1,0,0,0,0,-1,0].join(','),t==1?grid:'',t==1?hull:'',me,enemy,...items].join('|')).split(',')}
const me=tank(2.5,3.5,0),foe=tank(7.5,5.5,90),laser=crate(1,2.5,1.5,'laser'),other=crate(2,3.5,3.5,'gatling');
// The nearer gatling is to the right, the laser straight ahead.
assert.equal(+run(1,me,foe,other)[1],8);
assert.equal(+run(2,me,foe,other,laser)[1],1);
assert.equal(+run(1,me,foe,laser,other)[1],1);
assert.notEqual(run(1,me,tank(2.5,1.1,90),laser,other)[5],'pickup');
assert.ok(+run(1,tank(2.5,3.5,90),tank(3.3,3.5,90),laser)[1]&16);
for(const sign of [-1,1]){
 const aligned=tank(2.5,3.5,90+sign*turn,'laser'),target=tank(6.5,3.5,90);
 for(const t of [1,2]) assert.equal(+run(t,aligned,target)[1],sign<0?8:4);
}
const target=tank(5.5,3.5,90);
assert.ok(+run(1,tank(2.5,3.5,90),target)[1]&16);
assert.ok(+run(2,tank(2.5,3.5,90,'laser'),target)[1]&16);
console.log('Laser pickup, contest, close duel, turning and rearm passed');
