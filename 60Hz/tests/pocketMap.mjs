// Instrument only this test instance. No production exports are needed.
import {strict as assert} from 'node:assert';
import {readFileSync} from 'node:fs';
import {gunzipSync} from 'node:zlib';
const source=readFileSync(new URL('../../模型-Models/60Hz/一代-Gen1/brain.mjs',import.meta.url),'utf8');
const {createBrain}=await import('data:text/javascript;base64,'+Buffer.from(source.replace('return {scoreHud,wall(', 'return {botPocketCost,botMapPockets,scoreHud,wall(')).toString('base64'));
const grid=JSON.parse(gunzipSync(readFileSync(new URL('pocket782.json.gz',import.meta.url))))[0].split('|')[1];
const maze=grid.split(';').map(c=>c.split(',').map(v=>[...v].map(Number)));
function fixture(map){
 const root={maze:map,SCALE:60,sameFrame:true,simHz:60,game:{}};
 const me={_x:270,_y:150,playerNumber:0};
 const enemy={_x:390,_y:150,alive:true};
 const brain=createBrain(root,me,map);
 return {brain,me,enemy,cost:(x,y)=>brain.botPocketCost(enemy,60*x+30,60*y+30)};
}
let {me,enemy,cost,brain}=fixture(maze);
for(const x of [4,5])for(const y of [3,4,5]){
 assert.equal(brain.botMapPockets().zones[x*6+y].size,6);
 assert.ok(cost(x,y)>0);
}
assert.equal(cost(4,2),0);
enemy._x=330;enemy._y=210;assert.equal(cost(4,3),0);
enemy._x=390;enemy._y=150;me._x=330;me._y=270;
assert.equal(cost(4,3),0);
assert.ok(cost(5,5)>0);
const open=structuredClone(maze);
open[5][2][1]=0;
assert.equal(fixture(open).cost(4,3),0);
console.log('single exit, fork, pursuit, return and second exit passed');
