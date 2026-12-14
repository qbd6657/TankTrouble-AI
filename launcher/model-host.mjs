import {Worker} from 'node:worker_threads';
import {existsSync, readFileSync, writeFileSync} from "node:fs";
import {createServer} from "node:net";
import {spawn} from "node:child_process";
import {createInterface} from "node:readline";
import {join} from "node:path";
import {HybridPolicy} from "../模型-Models/共享-Shared/Hybrid/policy.mjs";

const [root, readyFile] = process.argv.slice(2);
const pythonPath=join(root,"launcher","python-path.txt");
const pinnedPython=existsSync(pythonPath)?readFileSync(pythonPath,"utf8").trim():"";
const python=pinnedPython&&existsSync(pinnedPython)?pinnedPython:"python";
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
const gadgetNames = {deathRay:"death_ray",gatlingBullet:"gatling",fragbomb:"frag",fragbombfragment:"fragment",electricbullet:"electric",elToro:"el_toro"};

function packedMap(board) {
    return board.flatMap(column => column.map(([ground,bottom,left]) => ground+2*bottom+4*left));
}
function walls(board, scale) {
    const result=[];
    const w=board.length, h=board[0].length;
    const add=(a,b,c,d) => result.push([a*scale,b*scale,c*scale,d*scale]);
    for(let x=0;x<w;x++) for(let y=0;y<h;y++) {
        if(board[x][y][2] || x===0) add(x,y,x,y+1);
        if(board[x][y][1] || y===h-1) add(x,y+1,x+1,y+1);
        if(x===w-1) add(x+1,y,x+1,y+1);
        if(y===0) add(x,y,x+1,y);
    }
    return result;
}
function decodeFlags(action) {
    const turn=Math.floor(action/2)%3;
    const drive=Math.floor(action/6);
    return (drive===2?1:0)+(drive===0?2:0)+(turn===0?4:0)+(turn===2?8:0)+(action%2)*16;
}
function rustObservation(board, frame) {
    const [tick,,scale,ammo,,tankRows,bulletRows,crateRows,extra] = frame;
    const tanks=tankRows.map((t,id) => ({
        id,x:t[0],y:t[1],angle:t[2],alive:!!t[9],weapon:gadgetNames[t[10]]||t[10],
        live_bullets:t[7],max_bullets:ammo,trigger_latched:!t[8],tank_scale:t[6]/100,
        mines_left:Math.max(0,3-t[11]),control_locked:!!t[12],equipment:t[15]==="shield"
            ? {kind:"shield",radius:t[16],impacts_left:Math.max(0,Math.ceil(t[17]/10))}
            : (t[15]==="elToro" ? {kind:"el_toro",phase:t[18]?"charging":(t[19]?"running":"ready")} : null),
        my_frag:null,my_rc_missile:null,my_death_ray:null,
        gatling:{active:false,spinning:false,warmup_left:0,shots_left:0}
    }));
    const bullets=bulletRows.map(b=>({owner:b[1],x:b[2],y:b[3],vx:b[4]*7,vy:b[5]*7,ticks_left:b[6]}));
    const projectiles=[],mines=[],lasers=[],death_rays=[];
    for(const [kind,owner,x,y,angle,vx,vy,lifetime,armed,landed,opacity,detonating,extraTicks,points,target,active,warmup,shots] of extra) {
        const weapon=gadgetNames[kind]||kind;
        const item={kind:weapon,owner,x,y,angle,vx,vy,ticks_left:lifetime,armed:!!armed,locked:kind==="homing"&&!!active,target:target>=0?target:null};
        if(kind==="gatlingState") {
            if(tanks[owner]) tanks[owner].gatling={active:!!active,spinning:!!active&&warmup>0,warmup_left:warmup,shots_left:shots};
        } else if(kind==="mine") mines.push({...item,settled:!!landed,opacity:opacity/100,deadly_delay:armed?0:1,
            countdown:!!detonating,detonation_left:extraTicks,trigger_radius:0.29*scale});
        else if(kind==="laser") lasers.push({owner,points});
        else if(kind==="deathRay") {
            const ray={owner,phase:armed?"firing":"charging",origin:[x,y],angle,points,end:points.at(-1)||null};
            death_rays.push(ray);
            if(tanks[owner]) tanks[owner].my_death_ray=ray;
        }
        else projectiles.push(item);
        if(owner===1 && kind==="frag") tanks[1].my_frag={...item,can_detonate:true};
        if(owner===1 && kind==="remote") tanks[1].my_rc_missile=item;
    }
    return {type:"tick",tick,round:1,phase:"playing",me:tanks[1],tanks,bullets,projectiles,mines,
        lasers,death_rays,crates:crateRows.map(([x,y,weapon,landed])=>({x,y,weapon:gadgetNames[weapon]||weapon,landed:!!landed})),
        maze:board,events:[]};
}

const server=createServer(socket=>{
    socket.setNoDelay(true);
    let pending="", mode, board, handle=0, bot, childLines, request, latest, deadline;
    const reply=(tick, flags)=>{if(!socket.destroyed)socket.write(tick+","+flags+"\0");};
    function tick(frame) {
        const [id,kind,scale,ammo,maze,tankRows,bulletRows] = frame;
        if(!Number.isInteger(id)||!Array.isArray(tankRows)||tankRows.length!==2) return;
        if(!mode || maze) {
            if(!maze || (kind!=="rust"&&!models[kind])) return;
            mode=kind;
            if(mode==="rust"){
                board={width:maze.length,height:maze[0].length,scale,wall_thickness:2*Math.floor(scale/16),walls:walls(maze,scale)};
                if(bot){childLines.close();bot.kill();}
                clearTimeout(deadline);latest=null;request=null;
                bot=spawn(python,[join(root,"模型-Models","25Hz","Rust Bot","_engine_4399.py")],{windowsHide:true,stdio:["pipe","pipe","ignore"]});
                const child=bot;
                child.once("exit",()=>{if(bot===child)socket.destroy();});
                bot.on("error",()=>socket.destroy());
                bot.stdin.on("error",()=>socket.destroy());
                childLines=createInterface({input:bot.stdout});
                childLines.on("line",line=>{
                    if(!request || child!==bot)return;
                    clearTimeout(deadline);
                    const id=request;request=null;
                    try {
                        const a=JSON.parse(line);
                        reply(id,+!!a.forward+2*!!a.backward+4*!!a.left+8*!!a.right+16*!!a.fire);
                    } catch { socket.destroy(); return; }
                    if(latest){const next=latest;latest=null;tick(next);}
                });
            } else {
                if(handle)kf.kf_free(handle);
                handle=kf.kf_new(1,0);
                const input=new Float64Array(kf.memory.buffer,kf.kf_flash_input(),1024);
                input.set(packedMap(maze));
                if(!kf.kf_flash_map(handle,maze.length,maze[0].length,scale,tankRows[0][0],tankRows[0][1]))return socket.destroy();
            }
        }
        if(mode==="rust") {
            // Keep the newest unsent snapshot when Python is still working.
            if(request){latest=frame;return;}
            deadline=setTimeout(()=>socket.destroy(),1500);
            request=id; bot.stdin.write(JSON.stringify(rustObservation(board,frame))+"\n");return;
        }
        const input=new Float64Array(kf.memory.buffer,kf.kf_flash_input(),1024);
        for(let i=0;i<2;i++)input.set(tankRows[i].slice(0,10),i*10);
        const count=Math.min(maxPackedBullets,bulletRows.length);
        for(let i=0;i<count;i++) input.set(bulletRows[i],tankWidth+i*bulletWidth);
        const leftButtons=tankRows[0][14]|0, rightButtons=tankRows[1][14]|0;
        const drive=rightButtons&1 ? 2 : (rightButtons&2 ? 0 : 1);
        const steer=rightButtons&8 ? 2 : (rightButtons&4 ? 0 : 1);
        const previousAction=maze ? -1 : drive*6+steer*2+Number(Boolean(rightButtons&16));
        if(!kf.kf_flash_frame(handle,id,ammo,count,previousAction,leftButtons,rightButtons)) return socket.destroy();
        const ptr=kf.kf_hybrid_observation(handle,1), dodge=kf.kf_flash_dodge(handle);
        const obs=new Float32Array(kf.memory.buffer,ptr,1038);
        const action=models[mode].act(obs.subarray(0,1028),obs.subarray(1028),new Float32Array(kf.memory.buffer,dodge,9));
        reply(id,decodeFlags(action));
    }
    socket.on("data",chunk=>{
        pending+=chunk.toString("utf8");
        if(pending.length>262144)return socket.destroy();
        for(let end;(end=pending.indexOf("\0"))>=0;){
            const message=pending.slice(0,end);pending=pending.slice(end+1);
            try {
                if(message==="<policy-file-request/>")socket.end('<cross-domain-policy><allow-access-from domain="localhost" to-ports="'+server.address().port+'"/></cross-domain-policy>\0');
                else tick(JSON.parse(message));
            } catch(error){console.error(error.message);socket.destroy();}
        }
    });
    socket.on("error",()=>{});
    socket.on("close",()=>{clearTimeout(deadline);if(handle)kf.kf_free(handle); if(bot)bot.kill();});
});
server.listen(0,"127.0.0.1",()=>writeFileSync(readyFile,String(server.address().port)));

// Keep replay export off the game and model threads.
const exporter=new Worker(join(root,'launcher','replays.mjs'),{workerData:{root,hz:'25Hz'}});
exporter.on('error',err=>console.error('Replay export:',err.message));
exporter.unref();
