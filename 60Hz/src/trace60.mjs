// Only local AI snapshots, no external clients or account data. One stream
// per controller connection. A full record identifies the exact worker input.
import {createWriteStream,mkdirSync} from 'node:fs';
import {createGzip} from 'node:zlib';
import {join} from 'node:path';
export function recorder(root,report){
 let stream,out,failed=false,sequence=0;
 const fail=e=>{if(!failed)report(e);failed=true;stream?.destroy();out?.destroy()};
 function write(data){
   if(failed||!stream)return;
   if(stream.writableLength>4*1024*1024 || out.writableLength>4*1024*1024){fail(Error('decision recording backlog'));return}
   stream.write(JSON.stringify(data)+'\n');
 }
 return {
   start(input){
    if(failed || typeof input!=='string')return;
    const a=input.split('|',1)[0].split(',');
    if(a[8]==='3'||a[14]==='practice')return;
    try{
     if(!stream){
      const dir=join(root,'60Hz','决策记录-Traces');
      mkdirSync(dir,{recursive:true});
      const prefix=a[14]==='league'?'评分对局-'+Number(a[15])+'-':'';
      const name=prefix+'round-'+(Number(a[7])+1)+'-p'+(+a[3])+'-'+Date.now()+'-'+process.pid+'-'+ (serial++) +'.jsonl.gz';
      out=createWriteStream(join(dir,name),{flags:'wx'});out.on('error',fail);
      stream=createGzip({level:1,flush:2});stream.on('error',fail);stream.pipe(out);
     }
     write(['input',++sequence,performance.now(),input]);
    }catch(e){fail(e)}
   },
   answer(text){if(stream)write(['output',sequence,performance.now(),text])},
   close(){if(stream&&!failed)stream.end()}
 };
}
let serial=0;
