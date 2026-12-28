import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const rows=JSON.parse(gunzipSync(readFileSync(new URL('cornerReturn.json.gz',import.meta.url))));
const actions=new Map(rows.map(row=>step(row).split(',')).map(([id,mask])=>[+id,+mask]));
assert.ok(actions.get(260)&16,'keep the safe opening shot');
assert.ok(actions.has(375) && !(actions.get(375)&16),'second shot returns from a corner');
