// Headless checks for the 60 Hz Dot worker and the JS-compatible AS2 input gate.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {step} from '../src/worker.mjs';
const source=readFileSync(new URL('../src/bridge.as',import.meta.url),'utf8');
const gate=source.slice(source.indexOf('function hzBegin('),source.indexOf('// Native Laika'));
const receive=source.slice(source.indexOf('channel.onData=function(text)'),source.indexOf('channel.connect('));
for(const generation of [0,1,2,'hybrid','night2','rust']){
  const channel={},frame={id:8,time:8,maze:[]};
  const scene={hzSharedFrame:frame,tank0:{},tank1:{}};
  const owner={hzFrame:frame,botTick:8,hzLink:channel,hzPolicy:typeof generation==='string',
    hzMode:0,hzWeapon:'bullet',modelKind:()=>generation,myTank:{currentWeapon:'bullet'},
    _root:{game:scene,maze:frame.maze,tacticsFrame:8}};
  scene.tank0.AI=owner;
  scene.tank1.AI={hzFrame:frame};
  const c=vm.createContext({channel,owner,...owner});
  vm.runInContext(receive+gate,c);
  const reply=(tick,mask)=>channel.onData(owner.hzPolicy ? tick+','+mask : [tick,mask,'bullet',0,90,'aim'].join(','));
  reply(5,17);reply(9,1);
  assert.equal(owner.hzReply,undefined);
  reply(8,25);reply(8,2);
  assert(c.hzBegin());
  assert.equal(scene.tank1.AI.hzCurrent,undefined);
  c.hzCurrent=owner.hzCurrent;
  assert.equal(c.hzPoll(0),25);
  c.myTank.currentWeapon='laser';
  assert.equal(c.hzPoll(0),0);
  c.myTank.currentWeapon='bullet';
  c.botTick=9;
  assert.equal(c.hzPoll(0),0);
  owner.hzReply=undefined;
  reply(8,16);
  assert.equal(owner.hzReply,undefined);
}
const grid=Array(8).fill('100,100,100,110').join(';');
function tank(x,angle,weapon,ready=1){
  return [x,75,angle,1,weapon,0,1,ready,0,0,0,'none',0,0,0,0,4*25/60,2.5*25/60,360/86,27.5].join(',');
}
function dot(weapon,angle,ready=1,crate=false,map=grid){
  const row=['AI,10,2,1,50,5,self,0,0,0,0,,-1,0,,0,live',map,'',tank(275,0,'bullet'),tank(75,angle,weapon,ready)];
  if(crate)row.push('crate1,1,125,75,0,0,0,,,0,0,,0,1,laser');
  const out=step(row.join('|')).split(',');
  assert.match(out[5],/^dot-/);
  return {fire:(Number(out[1])&16)!==0,reason:out[5]};
}
assert.equal(dot('bullet',90,1,true).reason,'dot-pickup');
assert.equal(dot('laser',90).fire,true);
assert.equal(dot('laser',90,0).fire,false);
assert.equal(dot('laser',180).fire,false);
assert.equal(dot('laser',90,1,false,grid.replaceAll('100,100,100,110','101,101,101,111')).fire,false);
console.log('PASS: same-step inputs, stale/duplicate commands, laser pickup and firing');

