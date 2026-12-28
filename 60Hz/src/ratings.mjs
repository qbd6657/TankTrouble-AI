// Read completed 60 Hz rounds in a separate worker. Never write to SharedObject storage.
import fs from 'node:fs';
import path from 'node:path';
import {parentPort,workerData} from 'node:worker_threads';
const names=['一代','初代','Laika','Hybrid','Hybrid Night2','Rust Bot','Dot'];
const ids=new Map(names.map((s,i)=>[s,i]));
ids.set('Original',1);ids.set('Gen1',0);
function decode(b){
    if(b.length<24||b.readUInt16BE(0)!==191||b.readUInt32BE(2)+6!==b.length||b.toString('ascii',6,10)!=='TCSO')throw Error('Invalid header');
    let i=22+b.readUInt16BE(16);
    function str(){
        const n=b.readUInt16BE(i);i+=2;
        const s=b.toString('utf8',i,i+n);i+=n;return s;
    }
    function read(depth){
        if(depth>20)throw Error('Nested record');
        const kind=b[i++];
        switch(kind){
        case 0:i+=8;return b.readDoubleBE(i-8);
        case 1:return !!b[i++];
        case 2:return str();
        case 5:case 6:return null;
        case 8:case 3:{
            const array=kind===8;
            if(array)i+=4;
            const v=array?[]:Object.create(null);
            while(true){
                const key=str();
                if(!key && b[i]===9){i++;return v;}
                const value=read(depth+1);
                if(array)v.push(value);else v[key]=value;
            }
        }
        default:throw Error('Unsupported AMF0 field');
        }
    }
    if(str()!=='round')throw Error('Expected round');
    return read(0);
}
function summarize(a){
    if(a.players.length!==2||!a.frames.length||![-1,0,1].includes(a.winner)||!(a.scale>0))throw Error('Incomplete match');
    const result=a.players.map((p,i)=>({
        id:p.role==='Human'?undefined:ids.get(p.name),win:+(a.winner===i),draw:+(a.winner===-1),
        shots:0,hits:0,received:0,enemyShots:0,close:0,self:0
    }));
    if(!result.some(p=>p.id!==undefined))throw Error('No model');
    for(const [,type,actor,target] of a.events){
        if(type==='fire'){result[actor].shots++;result[1-actor].enemyShots++;}
        if(type==='hit'){
            if(target===actor)result[actor].self++;
            else {result[actor].hits++;result[target].received++;}
        }
    }
    const stop=a.events.find(e=>e[1]==="hit")?.[0]??a.frames.length;
    for(let i=0;i<Math.min(stop,a.frames.length);i++){
        const frame=a.frames[i];
        const [l,r]=frame[2];
        if(!l[3]||!r[3])continue;
        if((l[0]-r[0])**2+(l[1]-r[1])**2<=(1.5*a.scale)**2){
            result[0].close=result[1].close=1;break;
        }
    }
    return result;
}
const cache=new Map();
function calculate(dir){
    const stats=names.map((_,id)=>({id,n:0,win:0,draw:0,shots:0,hits:0,received:0,enemyShots:0,close:0,cw:0,cd:0,self:0}));
    let games=0,skipped=0;
    const files=fs.readdirSync(dir).filter(f=>/^round-\d+\.sol$/.test(f));
    for(const file of files){
        let rows;
        try{
            const name=path.join(dir,file),s=fs.statSync(name);
            const key=s.size+'-'+s.mtimeMs;
            const prior=cache.get(name);
            if(prior?.key===key)rows=prior.rows;
            else{
                rows=summarize(decode(fs.readFileSync(name)));
                cache.set(name,{key,rows});
            }
        }catch{skipped++;continue;}
        games++;
        for(const p of rows){
            if(p.id===undefined)continue;
            const t=stats[p.id];t.n++;
            for(const k of ['win','draw','shots','hits','received','enemyShots','close','self'])t[k]+=p[k];
            if(p.close){t.cw+=p.win;t.cd+=p.draw;}
        }
    }
    for(const t of stats){
        const rate=(a,b)=>b?Math.max(0,Math.min(100,100*a/b)):null;
        t.result=rate(t.win+t.draw/2,t.n);
        t.aim=rate(t.hits,t.shots);
        t.defense=rate(t.enemyShots-t.received,t.enemyShots);
        t.melee=rate(t.cw+t.cd/2,t.close);
        const raw=.5*t.result+.2*(t.aim??50)+.15*(t.defense??50)+.15*(t.melee??50);
        t.score=t.n?(t.n*raw+500)/(t.n+10):null;
    }
    stats.sort((a,b)=>(b.score??-1)-(a.score??-1)||b.n-a.n);
    return {games,skipped,stats};
}
function wire({games,skipped,stats}){
    const pct=x=>x==null?'-':x.toFixed(1);
    return [games+','+skipped,...stats.map(t=>[t.id,t.n,t.win,t.draw,pct(t.score),pct(t.result),pct(t.aim),pct(t.defense),pct(t.melee),t.close,t.shots,t.hits,t.enemyShots,t.received,t.self,t.cw,t.cd].join(','))].join('|');
}
if(parentPort){
    const movie=path.resolve(workerData.root,'60Hz','Battle60.swf');
    const dir=path.join(workerData.root,'60Hz','回放-Replays','localhost',...movie.slice(path.parse(movie).root.length).split(path.sep).map(encodeURIComponent));
    parentPort.on('message',()=>{
        try{parentPort.postMessage(wire(calculate(dir)));}
        catch{parentPort.postMessage('error');}
    });
}else if(process.argv[2])console.log(wire(calculate(process.argv[2])));

