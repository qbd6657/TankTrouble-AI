"""Build only the local 60Hz SWF, leaving the existing model modules and assets untouched."""
from pathlib import Path
import sys
here=Path(__file__).resolve().parent
root=here.parents[2]
source=root/'60Hz'/'src'/'build60.py'
text=source.read_text(encoding='utf8')
compile_line="subprocess.run([sys.executable,str(src/'compile_worker.py')],check=True)"
assert text.count(compile_line)==1
text=text.replace(compile_line,"# Existing worker modules are already built; leave them untouched.",1)
a=text.index("assets=out/'Assets'")
b=text.index("tags=insert_initial_controller",a)
text=text[:a]+"# Existing game assets have not changed.\n"+text[b:]
write_line="    (f/'controller.avm1').write_bytes(act)"
assert text.count(write_line)==1
text=text.replace(write_line,"    # Do not overwrite original model controller artifacts.",1)
target="target=out/'Battle60.swf'"
assert text.count(target)==1
text=text.replace(target,"target=args.work/'Battle60-dot.swf'",1)
scope={"__file__":str(source),"__name__":"__main__"}
exec(compile(text,str(source),'exec'),scope)
