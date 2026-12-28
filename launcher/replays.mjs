import fs from 'node:fs';
import path from 'node:path';
import {workerData} from 'node:worker_threads';
const root=workerData?.root || process.argv[2];
const hz=workerData?.hz || process.argv[3];
if(!['25Hz','60Hz'].includes(hz))throw Error('Unknown rate');
const movie=hz==='25Hz'?['游戏-Game','TankTroubleAI.swf']:['60Hz','Battle60.swf'];
const base=path.join(root,...(hz==='60Hz'?['60Hz']:[]),'回放-Replays');
const target=path.join(root,'回放-Replays',hz);
const source=path.join(base,'localhost',...path.resolve(root,...movie).slice(path.parse(path.resolve(root)).root.length).split(path.sep).map(encodeURIComponent));
const index=path.join(source,'replay-index-v1.sol');
fs.mkdirSync(target,{recursive:true});
fs.mkdirSync(source,{recursive:true});
const log=e=>fs.appendFileSync(path.join(root,'launcher','replay-errors.log'),new Date().toISOString()+' '+hz+' '+e+'\n');
function valid(data){
    return data.length>20 && data.readUInt16BE(0)===191 && data.readUInt32BE(2)+6===data.length && data.toString('ascii',6,10)==='TCSO';
}
// Read only the AMF0 index. Round contents pass through unmodified.
function readIndex(b){
    if(!valid(b))throw Error('Incomplete index');
    let i=22+b.readUInt16BE(16);
    const str=()=>{const n=b.readUInt16BE(i);i+=2;const s=b.toString('utf8',i,i+n);i+=n;return s;};
    function item(depth){
        if(depth>10)throw Error('Index nesting');
        switch(b[i++]){
        case 0: i+=8;return b.readDoubleBE(i-8);
        case 1:return !!b[i++];
        case 2:return str();
        case 5:case 6:return null;
        case 8:i+=4; // associative array
        case 3:{
            const o=Object.create(null);
            for(;;){
                const k=str();
                if(!k && b[i]===9){i++;return o;}
                o[k]=item(depth+1);
            }
        }
        default:throw Error('Unsupported index field at '+i);
        }
    }
    const data=Object.create(null);
    while(i<b.length){const k=str();data[k]=item(0);if(b[i++]!==0)throw Error('Incomplete property');}
    if(!Number.isSafeInteger(data.count)||data.count<0||data.count>1000000)throw Error('Invalid count');
    return data;
}
let last=0;
function publish(){
    if(!fs.existsSync(index))return;
    const {count,summaries}=readIndex(fs.readFileSync(index));
    const rows=[];
    for(let n=1;n<=count;n++){
        const file=path.join(source,'round-'+n+'.sol'),s=summaries?.['r'+n];
        const time=s?.startedAt||s?.savedAt||(hz==='25Hz' && fs.existsSync(file)?Math.floor(fs.statSync(file).mtimeMs):0);
        rows.push({n,file,time,leagueGame:s?.leagueGame});
    }
    rows.sort((a,b)=>a.time-b.time||a.n-b.n);
    for(const [j,r] of rows.entries()){
        const name='第'+String(j+1).padStart(3,'0')+'局-Round-'+String(j+1).padStart(3,'0')+(r.leagueGame>0?'-评分对局-'+r.leagueGame:'')+'.sol';
        const dst=path.join(target,name);
        if(fs.existsSync(dst))continue;
        if(!fs.existsSync(r.file))continue;
        const data=fs.readFileSync(r.file);
        if(!valid(data))throw Error('Incomplete '+name);
        const temp=path.join(target,'.'+name+'.'+process.pid+'.tmp');
        try{
            fs.writeFileSync(temp,data);
            const stamp=r.time?new Date(r.time):fs.statSync(r.file).mtime;
            fs.utimesSync(temp,stamp,stamp);
            try{fs.linkSync(temp,dst);}catch(e){
                if(e.code!=='EEXIST')fs.copyFileSync(temp,dst,fs.constants.COPYFILE_EXCL);
            }
        }finally{fs.rmSync(temp,{force:true});}
    }
    last=count;
}
if(!workerData && !process.argv[4]){
    publish();console.log(hz,last,target);
}else{
    let timer;
    function schedule(delay=120,attempt=0){
        clearTimeout(timer);
        timer=setTimeout(()=>{
            try{publish();}catch(e){if(attempt<5)schedule(350,attempt+1);else log(e);}
        },delay);
    }
    const watcher=fs.watch(source,(type,file)=>{if(!file||file==='replay-index-v1.sol'||/^round-\d+\.sol$/.test(file))schedule();});
    watcher.on('error',log);
    schedule(0);
    if(!workerData){
        const pid=Number(process.argv[4]);
        const poll=setInterval(()=>{
            try{process.kill(pid,0);}catch{
                clearInterval(poll);watcher.close();schedule(250);
            }
        },1500);
    }
}
