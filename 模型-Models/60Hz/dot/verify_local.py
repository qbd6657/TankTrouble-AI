"""Exercise the installed local host with Dot generation 2. No GUI or replay writes."""
from pathlib import Path
import json, socket, subprocess, tempfile, time
root=Path(__file__).resolve().parents[3]
base=root/'60Hz'
rows=json.loads((base/'tests'/'frames.json').read_text(encoding='utf8'))['self']
with tempfile.TemporaryDirectory(prefix='dot-protocol-') as folder:
    ready=Path(folder)/'ready'
    host=subprocess.Popen(['node',str(base/'src'/'host60.mjs'),str(root),str(ready)],
                          creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    try:
        for _ in range(150):
            if ready.exists() and ready.stat().st_size:break
            if host.poll() is not None:raise RuntimeError('host exited')
            time.sleep(.02)
        port=int(ready.read_text())
        count=0
        with socket.create_connection(('127.0.0.1',port),timeout=4) as sock:
            sock.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
            with sock.makefile('rb') as unused:
                buffer=b''
                for row in rows:
                    parts=row.split('|'); h=parts[0].split(',')
                    if not row.startswith('AI,') or h[2]!='1' or h[8]!='0':continue
                    h[2]='2'
                    h=h[:14]+['practice'] # Trace recorder skips practice only.
                    parts[0]=','.join(h)
                    sock.sendall(('|'.join(parts)+'\0').encode())
                    while b'\0' not in buffer:
                        data=sock.recv(65536)
                        assert data,'local host disconnected'
                        buffer+=data
                    reply,buffer=buffer.split(b'\0',1)
                    answer=reply.decode().split(',')
                    assert int(answer[0])==int(h[1])
                    mask=int(answer[1])
                    assert 0<=mask<=31 and mask&3!=3 and mask&12!=12
                    assert answer[5].startswith('dot-') or not mask,answer
                    count+=1
        assert count>=4
        print('Installed host accepted Dot generation 2:',count,'frames')
    finally:
        if host.poll() is None:host.terminate()
        host.wait(timeout=10)
