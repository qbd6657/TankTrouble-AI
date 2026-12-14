from pathlib import Path
import sys, argparse, struct, subprocess, shutil
src=Path(__file__).resolve().parent
out=src.parent
project=out.parent
sys.path.insert(0,str(project/'launcher'/'flash'))
from build_movie import read_tags,decode_movie,encode_movie,tag_bytes,insert_actions,insert_initial_controller

def number(x):
    a=struct.pack('<d',x)
    return b'\x06'+a[4:]+a[:4]

def edit(data,old,new,count):
    assert len(old)==len(new) and data.count(old)==count, (old,data.count(old),count)
    return data.replace(old,new)

def native(tags,tank=False):
    result=[]
    found=set()
    for code,d,raw in read_tags(tags):
        if code==39:
            ident=int.from_bytes(d[:2],'little')
            if tank and ident==69:
                inner=[]
                first=True
                for c,v,r in read_tags(d[4:]):
                    if first and c==1:
                        inner.append(tag_bytes(12,tank_action))
                        first=False
                    inner.append(r)
                assert not first
                d=d[:4]+b''.join(inner)
            elif not tank and ident==225:
                d=edit(d,number(.12),number(.12*(25/60)**2),4)
            elif not tank and ident==237:
                d=edit(d,number(.35),number(.35*25/60),2)
            elif not tank and ident==234:
                d=edit(d,number(.75),number(.75**(25/60)),2)
                d=edit(d,number(.15),number(.15*25/60),2)
            elif not tank and ident==220:
                d=edit(d,bytes.fromhex('96050007030000003f'),bytes.fromhex('96050007070000003f'),1)
            else:
                result.append(raw)
                continue
            found.add(ident)
            raw=tag_bytes(39,d)
        result.append(raw)
    assert found==({69} if tank else {220,225,234,237})
    return b''.join(result)

parser=argparse.ArgumentParser()
for opt in ('java','ffdec','work'):
    parser.add_argument('--'+opt,required=True,type=Path)
args=parser.parse_args()
movie=project/'游戏-Game'/'TankTroublev40.swf'
raw=movie.read_bytes()
header,tags=decode_movie(raw)
assert header[-4:-2]==struct.pack('<H',25*256)
args.work.mkdir(exist_ok=True,parents=True)
template=args.work/'template.swf'
def bundle(folder,*names):
    return b'\n'.join((folder/(name+'.as')).read_bytes() for name in names)
current=project/'模型-Models'/'60Hz'/'一代-Gen1'
initial=project/'模型-Models'/'60Hz'/'初代-Original'
shared=out/'shared'
subprocess.run([sys.executable,str(src/'compile_worker.py')],check=True)
def bridge(gen):
    model=bundle(current,'model-bridge')
    model=model[:model.index(b'function modelDriveClearance')]+model[model.index(b'function applyExternalModel'):]
    return ('var hzGeneration=%d;\n'%gen).encode()+model+b'\n'+bundle(src,'bridge')
def hud():
    lib=bundle(shared,'tactics')
    snap=bundle(src,'bridge').split(b'function hzConnect')[0]
    snap=snap.replace(b'var scene=_root.game;',b'var scene=_root.game; var myMaze=_root.maze; var myTank=scene.tank0; var botTick=_root.tacticsFrame; var hzGeneration=1; var hzDesired=Number(_root.frozen==true);')
    return (b'var hzMaze; var hzWeapon; var hzReply;\n'+snap+lib[:lib.index(b'function tacticsUpdateHud')]+
            bundle(src,'hud')+b'\n'+lib[lib.index(b'function tacticsSetupHud'):])
scripts=[bundle(shared,'menu','archive'),bundle(shared,'join'),
         bundle(src,'rates')+b'\n'+bundle(shared,'battle','arsenal-world')+b'\n'+hud()+b'\n'+bundle(shared,'replay')+b'\n'+bundle(src,'precision'),
         bridge(1),
         bundle(shared,'remote'),bridge(0),bundle(src,'tank60')]
template.write_bytes(encode_movie(raw[3],header[:-2]+struct.pack('<H',len(scripts))+
                  (tag_bytes(12,b'\x96\x07\x00\x00dummy\x00\x17\x00')+tag_bytes(1,b''))*len(scripts)+tag_bytes(0,b'')))
for i,data in enumerate(scripts,1):
    folder=args.work/'scripts'/f'frame_{i}'
    folder.mkdir(exist_ok=True,parents=True)
    (folder/'DoAction.as').write_bytes(data)
compiled=args.work/'controllers.swf'
subprocess.run([str(args.java),'-Djava.awt.headless=true','-jar',str(args.ffdec),'-onerror','abort','-importScript',str(template),str(compiled),str(args.work/'scripts')],check=True)
actions=[d for c,d,_ in read_tags(decode_movie(compiled.read_bytes())[1]) if c==12]
assert len(actions)==7 and all(len(d)>15 for d in actions)
tank_action=actions[6]
assets=out/'Assets'
shutil.copytree(movie.parent/'Assets',assets,dirs_exist_ok=True)
tank=assets/'GameTank.swf'
t=tank.read_bytes()
h,body=decode_movie(t)
tank.write_bytes(encode_movie(t[3],h+native(body,True)))
tags=insert_initial_controller(native(tags),actions[5])
body=insert_actions(tags,actions[:5],True)
header=header[:-4]+struct.pack('<H',60*256)+header[-2:]
for f,act in [(initial,actions[5]),(current,actions[3])]:
    assert b'setInputToDoActions' in act and act in body
    (f/'controller.avm1').write_bytes(act)
target=out/'Battle60.swf'
tmp=target.with_suffix('.tmp')
tmp.write_bytes(encode_movie(raw[3],header+body))
tmp.replace(target)
print('60 Hz',len(actions[5]),len(actions[3]),len(body))
