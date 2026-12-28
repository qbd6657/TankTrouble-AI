import {step} from '../src/worker.mjs';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
const rows=JSON.parse(gunzipSync(readFileSync(new URL('lastReply.json.gz',import.meta.url))));
const actions=new Map(rows.map(row=>step(row).split(',')).map(([id,mask])=>[+id,+mask]));
assert.ok(actions.has(575) && !(actions.get(575)&16),'keep final round when reply misses a braking opponent');

