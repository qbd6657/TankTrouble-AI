import assert from 'node:assert/strict';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {step} from '../src/worker.mjs';
const games=JSON.parse(gunzipSync(readFileSync(new URL('cornerFan.json.gz',import.meta.url))));
for(const [id,rows] of Object.entries(games)){
 const commands=rows.map(row=>step(row).split(','));
 assert.equal(commands[0][5],'corner-pivot');
 const volley=commands.filter(c=>+c[1]&16);
 // Old inputs acknowledge only the recorded shot. An earlier attempt
 // may be retried before that acknowledgement on the rushing trace.
 assert.ok(volley.length>=2 && volley.every(c=>c[5]==='corner-fan'));
 assert.ok(Math.abs(+volley[0][4]-volley.at(-1)[4])>=8);
 if(id==='805') assert.ok(+volley[0][0]<=13);
}
const parts=games[799][0].split('|');
const grid=parts[1].split(';').map(c=>c.split(','));
const width=grid.length*Number(parts[0].split(',')[4]);
const mirror=parts.slice();
mirror[1]=grid.map((col,x)=>col.map((_,y)=>grid[grid.length-1-x][y].slice(0,2)+(x?grid[grid.length-x][y][2]:'1')).join(',')).join(';');
for(const i of [3,4]){
 const t=parts[i].split(',');
 t[0]=width-t[0];t[2]=-t[2];mirror[i]=t.join(',');
}
assert.match(step(mirror.join('|')),/^1,8,.*corner-pivot$/);
grid[0][2]='100';
parts[1]=grid.map(c=>c.join(',')).join(';');
assert.doesNotMatch(step(parts.join('|')),/corner-pivot/);
console.log('cornerFan OK');


