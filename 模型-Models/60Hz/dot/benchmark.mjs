// Reuse the existing game simulator without editing it or the original worker.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
const base=new URL('../../../60Hz/',import.meta.url);
const compare=new URL('tests/compare.mjs',base);
const dotURL=new URL('brain.mjs',import.meta.url).href;
const genURL=new URL('一代-Gen1/brain.mjs',base).href;
let src=fs.readFileSync(compare,'utf8');
const curr="url('一代-Gen1/brain.mjs')",initial="url('初代-Original/brain.mjs')";
assert(src.includes(curr)&&src.includes(initial),'Compare harness import format changed');
src=src.replace(curr,JSON.stringify(dotURL)).replace(initial,JSON.stringify(genURL));
src=src.replaceAll('import.meta.url',JSON.stringify(compare.href));
const seed=process.argv[2]||'66',full=process.argv.includes('--full');
if(!full){assert(src.includes('id<maps.length'));src=src.replace('id<maps.length','id<Math.min(2,maps.length)');}
process.argv=[process.argv[0],process.argv[1],fileURLToPath(base),seed,'--aim'];
console.log('Dot vs Gen1, '+(full?'all ten maps':'first two maps')+', both spawn orders, ordinary in-game projectiles');
await import('data:text/javascript;base64,'+Buffer.from(src).toString('base64'));
