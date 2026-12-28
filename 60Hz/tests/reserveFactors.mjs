// Hold geometry fixed and change one piece of last-slot evidence at a time.
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
const source=readFileSync(new URL('../../模型-Models/60Hz/一代-Gen1/planning.as',import.meta.url),'utf8');
const body=source.slice(source.indexOf('function botReserveShot('),source.indexOf('// Evaluate straight travel'));
const ctx={
 _root:{SCALE:1,BULLETSPEED:1.875,tacticsShieldActive:()=>false,tacticsLine:()=>true},
 botRays:[{own:true,offset:10,end:200},{own:false,offset:0,end:2}],
 botTick:100,botLastShot:0,botStillTicks:30,botLastFlip:0,botEnemyVX:0,botEnemyVY:0,
 botCurrentPose:()=>({x:0,y:0,angle:0,cos:1,sin:0}),botDrivePose:p=>p,
 botBearing:()=>0,botDifference:()=>0,botArrivalShot:()=>false,botFinalSlot:()=>false,
 botOpenExits:()=>Array(7),botPair:()=>({now:1}),botShotExit:()=>false,botProjectedTrail:()=>[]
};
const decide=runInNewContext(body+'\nbotReserveShot',ctx);
const rival={alive:true,ready:true,_x:1.44,_y:0.12,_rotation:90,turnSpeed:4,forwardSpeed:1/30};
const shoot=()=>decide(rival,{direct:true,impact:31,move:0,turn:0});
assert.equal(shoot(),false,'exposed without a follow-up');
ctx.botRays[0].end=15;
assert.equal(shoot(),true,'slot returns before reply');
ctx.botRays[0].end=200;
ctx.botShotExit=()=>true;
assert.equal(shoot(),true,'verified cover lowers exposure');
ctx.botShotExit=()=>false;
ctx.botOpenExits=()=>Array(2);
assert.equal(shoot(),false,'one escape remains');
ctx.botPair=()=>({now:2});
assert.equal(shoot(),true,'old and new fire cover all samples');
ctx.botOpenExits=()=>Array(7);
rival._y=0;
assert.equal(shoot(),true,'centered beyond 28 ticks');
ctx.botEnemyVY=0.02;
assert.equal(shoot(),false,'lateral miss with the same flight time');
console.log('last-slot scenarios passed');
