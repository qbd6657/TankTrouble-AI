from pathlib import Path as P
import socket,subprocess as sp,sys,tempfile,time,json,statistics
d=P(__file__).resolve().parents[1]
root=d.parent
# The game usually stays in the menu for much longer than this startup grace.
fixtures=json.loads((d/'tests/frames.json').read_text(encoding="utf8"))
with tempfile.TemporaryDirectory() as tmp:
 f=P(tmp)/'port'
 proc=sp.Popen(['node',d/'src/host60.mjs',root,f],creationflags=sp.CREATE_NO_WINDOW)
 try:
  for _ in range(120):
   if f.exists() and f.stat().st_size:break
   time.sleep(.02)
  port=int(f.read_text());time.sleep(.4)
  print("model frames actions first_ms warm_p95_ms warm_max_ms")
  for mode in ['self','hybrid','night2','rust']:
   rows=fixtures[mode]
   for tag in (['0','1'] if mode=='self' else [mode]):
    if mode=='night2':time.sleep(1.4)
    with socket.create_connection(('127.0.0.1',port),timeout=2) as s:
     s.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
     buf=b'';times=[];outputs=[]
     for row in rows:
      if mode=='self':
       if not row.startswith('AI,'):continue
       h=row.split('|')[0].split(',')
       if h[2]!=tag or h[8]!='0':continue
       n=int(h[1])
      elif row.startswith('['):n=json.loads(row)[0]
      else:continue
      start=time.perf_counter()
      s.sendall(row.encode()+b'\0')
      while b'\0' not in buf:
       data=s.recv(65536)
       assert data,(mode,n)
       buf+=data
      reply,buf=buf.split(b'\0',1)
      k,mask,*_=reply.decode().split(',')
      assert int(k)==n and 0<=int(mask)<32
      times.append(1000*(time.perf_counter()-start));outputs.append(int(mask))
     assert len(times)>=4 and any(outputs),tag
     print({"0":"initial","1":"current"}.get(tag,tag),len(times),len(set(outputs)),round(times[0],2),round(statistics.quantiles(times[2:],n=100,method="inclusive")[94],2),round(max(times[2:]),2))
 finally:proc.kill();proc.wait()
