import {parentPort,workerData} from 'node:worker_threads';
import {join} from 'node:path';
import {readFileSync} from 'node:fs';
import {HybridPolicy} from '../../模型-Models/共享-Shared/Hybrid/policy.mjs';
import {step as correctWall} from './worker.mjs';
const root=workerData.root;
if(!workerData.inlineWall)throw Error('Missing inline wall adapter');
const weights = (folder) => {
    const base = join(root,"模型-Models","共享-Shared",folder);
    const bytes = readFileSync(join(base, "hybrid.bin"));
    return new HybridPolicy(JSON.parse(readFileSync(join(base,"hybrid.json"))),
        new Float32Array(bytes.buffer, bytes.byteOffset, bytes.byteLength / 4));
};
const models = {hybrid:weights("Hybrid"), night2:weights("Hybrid Night2")};
const {instance:{exports:kf}} = await WebAssembly.instantiate(readFileSync(join(root,"模型-Models","共享-Shared","Hybrid","encoder.wasm")));
const tankWidth = 20;
const bulletWidth = 9;
const maxPackedBullets = Math.floor((1024 - tankWidth) / bulletWidth);
function packedMap(board) {
    return board.flatMap(column => column.map(([ground,bottom,left]) => ground+2*bottom+4*left));
}
function decodeFlags(action) {
    const turn=Math.floor(action/2)%3;
    const drive=Math.floor(action/6);
    return (drive===2?1:0)+(drive===0?2:0)+(turn===0?4:0)+(turn===2?8:0)+(action%2)*16;
}

if(kf.kf_hybrid_observation_len()!==1038 || kf.kf_hybrid_action_count()!==18 || kf.kf_hybrid_schema_version()!==24)throw Error('Hybrid schema mismatch');
let handle=0,mode,lastFrame=0,lastClock=-1;
parentPort.on('message',frame=>{
    const [id,kind,scale,ammo,maze,tankRows,bulletRows]=frame;
    if(maze){
        mode=kind;lastFrame=0;lastClock=-1;
        if(handle)kf.kf_free(handle);
        handle=kf.kf_new(1,0);
        const input=new Float64Array(kf.memory.buffer,kf.kf_flash_input(),1024);
        input.set(packedMap(maze));
        if(!kf.kf_flash_map(handle,maze.length,maze[0].length,scale,tankRows[0][0],tankRows[0][1]))throw Error('Invalid Hybrid input');

    }
    if(!handle || kind!==mode) throw Error('Missing Hybrid map');
    const input=new Float64Array(kf.memory.buffer,kf.kf_flash_input(),1024);
    for(let i=0;i<2;i++)input.set(tankRows[i].slice(0,10),i*10);
    const count=Math.min(maxPackedBullets,bulletRows.length);
    for(let i=0;i<count;i++) input.set(bulletRows[i],tankWidth+i*bulletWidth);
    const leftButtons=tankRows[0][14]|0, rightButtons=tankRows[1][14]|0;
    const drive=rightButtons&1 ? 2 : (rightButtons&2 ? 0 : 1);
    const steer=rightButtons&8 ? 2 : (rightButtons&4 ? 0 : 1);
    // 60 observations/s, but the trained policy counts 25 history slots/s.
    const clock=Math.floor(id*25/60)+1;
    const previousAction=maze || clock===lastClock ? -1 : drive*6+steer*2+Number(Boolean(rightButtons&16));
    if(!kf.kf_flash_frame(handle,clock,ammo,count,previousAction,leftButtons,rightButtons)) throw Error('Invalid Hybrid input');
    const ptr=kf.kf_hybrid_observation(handle,1), dodge=kf.kf_flash_dodge(handle);
    const obs=new Float32Array(kf.memory.buffer,ptr,1038);
    // Schema 24, duel_obs.rs: 12x10x7 map + 16 rays, two 12-value poses.
    const ratio=lastFrame ? 2.4/Math.max(1,id-lastFrame) : 1;
    for(const pose of [856,868])for(let j=4;j<=6;j++)
        obs[pose+j]=Math.max(-1,Math.min(1,obs[pose+j]*ratio));
    lastFrame=id;lastClock=clock;
    const action=models[mode].act(obs.subarray(0,1028),obs.subarray(1028),new Float32Array(kf.memory.buffer,dodge,9));
    let flags=decodeFlags(action);
    if(frame[9]){
        const cut=frame[9].indexOf('|');
        const head=frame[9].slice(0,cut).split(',');
        head[9]=flags;head[11]=id;
        const result=correctWall(head.join(',')+frame[9].slice(cut)).split(',');
        if(+result[0]!==id)throw Error('Wall frame mismatch');
        flags=+result[1];
    }
    parentPort.postMessage(id+','+flags);
});
