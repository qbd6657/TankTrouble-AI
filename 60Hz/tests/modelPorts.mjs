// Exercise the shipped AS2 serializer and the host's actual Rust conversion.
// Only the Flash-specific MovieClip type tag is stubbed.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
const read=p=>readFileSync(new URL(p,import.meta.url),'utf8');
const bridge=read('../../模型-Models/60Hz/一代-Gen1/model-bridge.as').split('function modelDriveClearance')[0];
const replay=read('../shared/replay.as');
const host=read('../src/host60.mjs');
const code=bridge.replaceAll('"movieclip"','"object"')+
  replay.slice(replay.indexOf('function replayProjectileSymbol'),replay.indexOf('function replayReadProjectiles'))+
  host.slice(host.indexOf('const gadgetNames'),host.indexOf('// Warm only'));
for(const seat of [0,1])for(const mode of ['hybrid','night2','rust']){
  const make=id=>({playerNumber:id,_x:id*50,_y:100,_rotation:90,alive:true,triggerReleased:true,
    currentWeapon:'bullet',equipment:{},bulletsFired:1,forwardSpeed:4/2.4,backUpSpeed:2.5/2.4,
    turnSpeed:360/86,_xscale:27.5,modelAppliedControls:id?17:4});
  const game={tank0:make(0),tank1:make(1),mazebg:{_x:0,_y:0}};
  const me=game['tank'+seat],opp=game['tank'+(1-seat)];
  game.bullet3={owner:me,x:10,y:20,xSpeed:4.5/2.4/3,ySpeed:0,lifetime:600,deadly:0};
  game.frag1={owner:me,_x:43}; game.remote1={owner:me,_x:51};
  game.homing1={owner:opp,target:me};game.homing2={owner:me,target:opp};
  game['mine-1']={owner:opp}; game['mine-2']={};
  const root={game,league:{leftKind:mode},modelOpponent:mode,SCALE:50,settingsMaxBullets:5,
      lockedControl:()=>false,BULLETHITCHECKINTERVALS:3};
  const c=vm.createContext({_root:root,myMaze:[],modelMap:null,myTank:me});
  vm.runInContext(code,c);
  root.replayProjectileSymbol=c.replayProjectileSymbol;
  const f=JSON.parse(c.modelInput(8));
  assert.equal(f[1],mode);assert.equal(f[5][1][0],me._x);
  assert.equal(f[5][1][14],me.modelAppliedControls);
  assert.equal(f[5][1][3],4);assert.equal(f[6][0][1],1);
  assert.ok(Math.abs(f[6][0][4]*7-4.5)<1e-8);assert.equal(f[6][0][6],250);
  if(mode!=='rust'){assert.equal(f[8].length,0);continue;}
  const obs=c.rustObservation({},f);
  assert.equal(obs.me.my_frag.x,43);assert.equal(obs.me.my_rc_missile.x,51);
  const missiles=obs.projectiles.filter(x=>x.kind==='homing');
  assert.equal(missiles[0].owner,0);assert.equal(missiles[0].target,1);
  assert.equal(missiles[1].owner,1);assert.equal(missiles[1].target,0);
  assert.equal(obs.mines[0].owner,0);assert.equal(obs.mines[1].owner,-1);
  assert.equal(obs.me.my_frag.target,null);
}
console.log('Both seats passed for Hybrid, Night2 and Rust Bot.');

