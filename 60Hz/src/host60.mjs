import {recorder} from './trace60.mjs';
import {pathToFileURL} from "node:url";
import {Worker} from "node:worker_threads";
import {appendFile} from "node:fs";
let faults=0;
function report(error){
    if(++faults<=12)appendFile(new URL('../worker-errors.log',import.meta.url),new Date().toISOString()+" "+error+"\n",()=>{});
}
import {existsSync, readFileSync, writeFileSync} from "node:fs";
import {createServer} from "node:net";
import {spawn} from "node:child_process";
import {createInterface} from "node:readline";
import {join} from "node:path";


const [root, readyFile] = process.argv.slice(2);
const pythonPath=join(root,"launcher","python-path.txt");
const pinnedPython=existsSync(pythonPath)?readFileSync(pythonPath,"utf8").trim():"";
const python=pinnedPython&&existsSync(pinnedPython)?pinnedPython:"python";
const gadgetNames = {deathRay:"death_ray",gatlingBullet:"gatling",fragbomb:"frag",fragbombfragment:"fragment",electricbullet:"electric",elToro:"el_toro"};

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
            if(tanks[owner]) tanks[owner].gatling={active:!!active,spinning:!!active&&warmup>0,warmup_left:warmup/2.4,shots_left:shots};
        } else if(kind==="mine") mines.push({...item,settled:!!landed,opacity:opacity/100,deadly_delay:armed?0:1,
            countdown:!!detonating,detonation_left:extraTicks,trigger_radius:0.29*scale});
        else if(kind==="laser") lasers.push({owner,points});
        else if(kind==="deathRay") {
            const ray={owner,phase:armed?"firing":"charging",origin:[x,y],angle,points,end:points.at(-1)||null};
            death_rays.push(ray);
            if(tanks[owner]) tanks[owner].my_death_ray=ray;
        }
        else projectiles.push(item);
        if(weapon==="frag" && tanks[owner]) tanks[owner].my_frag={...item,can_detonate:true};
        if(weapon==="remote" && tanks[owner]) tanks[owner].my_rc_missile=item;
    }
    return {type:"tick",tick,round:1,phase:"playing",me:tanks[1],tanks,bullets,projectiles,mines,
        lasers,death_rays,crates:crateRows.map(([x,y,weapon,landed])=>({x,y,weapon:gadgetNames[weapon]||weapon,landed:!!landed})),
        maze:board,events:[]};
}

// Warm only fresh instances. A controller that has seen a game is never reused.
// Startup, recovery and replenishment are independent of simulation time.
const reserve={local:new Set(),policy:new Set(),rust:new Set()};
function createController(kind){
    if(kind==='rust')return spawn(python,[join(root,"模型-Models","60Hz","Rust Bot","rust60.py")],{windowsHide:true,stdio:["pipe","pipe","ignore"]});
    const external=kind==='policy';
    return external ? new Worker(pathToFileURL(join(root,'60Hz','src','hybrid60.mjs')),{workerData:{root,inlineWall:true}})
                            : new Worker(new URL('./worker.mjs',import.meta.url));
}
function prepare(kind){
    const spare=createController(kind);
    if(kind==='local')spare.postMessage({warmGen1:true});
    const remove=()=>reserve[kind].delete(spare);
    spare.once('exit',remove);
    spare.once('error',remove);
    reserve[kind].add(spare);
}
function claim(kind){
    const spare=reserve[kind].values().next().value;
    if(!spare)return createController(kind);
    reserve[kind].delete(spare);
    setTimeout(()=>prepare(kind),1200).unref();
    return spare;
}
const server=createServer(socket=>{
    socket.setNoDelay(true);
    let worker,busy=false,latest,deadline;
    const log=recorder(root,report);
    socket.once("close",()=>log.close());
    // A wedged worker cannot report its own failure. Close only its channel.
    // The next connection resends the full maze and hull to a fresh worker.
    function timedOut(){
        report("Decision worker exceeded 750 ms; resetting its connection");
        socket.destroy();
    }
    function enqueue(snapshot){
        const external=Array.isArray(snapshot);
        if(!worker){
            worker=(!external && snapshot.split('|',1)[0].split(',')[8]==='3') ? createController('local') : claim(external?'policy':'local');
            worker.on('error',error=>{report(error);socket.destroy();});
            worker.on('exit',()=>socket.destroy());
            worker.on('message',answer=>{
                clearTimeout(deadline);
                if(socket.destroyed)return;
                if(typeof answer==='string')socket.write(answer+"\0");
                else report(answer.error);
                log.answer(answer);
                busy=false;
                if(latest){const next=latest;latest=null;enqueue(next);}
            });
            socket.once('close',()=>{clearTimeout(deadline);worker.terminate();});
        }
        if(busy){
            if(external){
                if(latest && !snapshot[4]){
                    snapshot[4]=latest[4];
                    if(latest[9] && snapshot[9]){
                        const old=latest[9].split('|',3),parts=snapshot[9].split('|');
                        if(!parts[1])parts[1]=old[1];
                        if(!parts[2])parts[2]=old[2];
                        snapshot[9]=parts.join('|');
                    }
                }
            }else if(latest){
                const old=latest.split('|',3),parts=snapshot.split('|');
                if(!parts[1]){
                    parts[1]=old[1];
                    if(!parts[2])parts[2]=old[2];
                }
                snapshot=parts.join('|');
            }
            latest=snapshot;
            return;
        }
        busy=true;
        deadline=setTimeout(timedOut,750);
        worker.postMessage(snapshot);
        log.start(snapshot);
    }
    let pending="", mode, board, bot, childLines, request;
    const reply=(tick, flags)=>{if(!socket.destroyed)socket.write(tick+","+flags+"\0");};
    function tick(frame) {
        const [id,kind,scale,ammo,maze,tankRows,bulletRows] = frame;
        if(!Number.isInteger(id)||!Array.isArray(tankRows)||tankRows.length!==2) return;
        if(mode && kind!==mode)return socket.destroy();
        mode=kind;
        if(kind==="hybrid" || kind==="night2")return enqueue(frame);
        if(kind!=="rust")return socket.destroy();
        if(maze){
            board={width:maze.length,height:maze[0].length,scale,wall_thickness:2*Math.floor(scale/16),walls:walls(maze,scale)};
            if(bot){childLines.close();bot.kill();}
            clearTimeout(deadline);request=null;latest=null;
            bot=claim('rust');
            const child=bot;
            child.once("exit",(code,signal)=>{
                if(!socket.destroyed && bot===child){
                    report("Rust Bot exited: "+(signal||code));socket.destroy();
                }
            });
            bot.on("error",err=>{report(err);socket.destroy();});
            bot.stdin.on("error",()=>socket.destroy());
            childLines=createInterface({input:bot.stdout});
            childLines.on("line",line=>{
                if(!request)return;
                clearTimeout(deadline);
                const id=request;request=null;
                try {
                    const a=JSON.parse(line);
                    reply(id,+!!a.forward+2*!!a.backward+4*!!a.left+8*!!a.right+16*!!a.fire);
                } catch { socket.destroy(); return; }
                if(latest){const next=latest;latest=null;tick(next);}
            });
        }
        if(!bot)return;
        if(request){latest=frame;return;}
        request=id;
        deadline=setTimeout(timedOut,750);
        bot.stdin.write(JSON.stringify(rustObservation(board,frame))+"\n");
    }
    socket.on("data",chunk=>{
        pending+=chunk.toString("utf8");
        if(pending.length>262144)return socket.destroy();
        for(let end;(end=pending.indexOf("\0"))>=0;){
            const message=pending.slice(0,end);pending=pending.slice(end+1);
            try {
                if(message==="<policy-file-request/>")socket.end('<cross-domain-policy><allow-access-from domain="localhost" to-ports="'+server.address().port+'"/></cross-domain-policy>\0');
                else if(message.startsWith("AI,"))enqueue(message);
                else tick(JSON.parse(message));
            } catch(error){console.error(error.message);socket.destroy();}
        }
    });
    socket.on("error",()=>{});
    socket.on("close",()=>{clearTimeout(deadline); if(bot)bot.kill();});
});
server.listen(0,"127.0.0.1",()=>writeFileSync(readyFile,String(server.address().port)));

for(const kind of ['local','local','policy','rust'])prepare(kind);

// Keep replay export off the game and model threads.
const exporter=new Worker(join(root,'launcher','replays.mjs'),{workerData:{root,hz:'60Hz'}});
exporter.on('error',err=>console.error('Replay export:',err.message));
exporter.unref();
