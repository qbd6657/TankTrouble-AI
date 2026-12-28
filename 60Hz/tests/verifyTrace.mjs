import {readFileSync} from 'node:fs';
import {gunzipSync,constants} from 'node:zlib';
import {step} from '../src/worker.mjs';
for(const file of process.argv.slice(2)){
 const raw=gunzipSync(readFileSync(file),{finishFlush:constants.Z_SYNC_FLUSH}).toString();
 let pending,first,count=0,skipped=0,prior=0,slow=0;
 for(const row of raw.split('\n').slice(0,-1)){
  const [kind,id,ms,data]=JSON.parse(row);
  if(kind==='input'){
   const tick=+data.split(',',2)[1];skipped+=Math.max(0,tick-prior-1);prior=tick;
   pending={id,ms,tick,actual:step(data)};
  }else{
   if(id!==pending?.id)throw Error('unmatched response');
   if(data!==pending.actual)first??={tick:pending.tick,saved:data,computed:pending.actual};
   if(ms-pending.ms>1000/60)slow++;
   count++;pending=null;
  }
 }
 console.log(JSON.stringify({file,count,skipped,slow,unfinished:!!pending,first:first??null}));
 if(!count||first||pending||!raw.endsWith('\n'))process.exitCode=1;
}
