"""Bundle openFPGALoader and its Homebrew libraries with relocatable install names."""
from pathlib import Path
import shutil
import subprocess
import sys

resources=Path(sys.argv[1]).resolve()
source=shutil.which("openFPGALoader")
if not source:
    raise SystemExit("Install openFPGALoader to build the Studio programmer.")
folder=resources/"Programmer"
licenses=folder/"Licenses"
licenses.mkdir(parents=True,exist_ok=True)
seen=set()
def bundle(path):
    path=Path(path).resolve()
    target=folder/path.name
    if path in seen:
        return target
    seen.add(path)
    shutil.copy2(path,target)
    target.chmod(0o755)
    deps=subprocess.check_output(["otool","-L",str(path)],text=True).splitlines()[1:]
    changes=[]
    for line in deps:
        dep=line.strip().split(" (compatibility")[0]
        if dep.startswith(("/usr/lib/","/System/Library/")):
            continue
        if Path(dep).resolve()==path:
            changes+=["-id","@loader_path/"+target.name]
        else:
            local=bundle(dep)
            changes+=["-change",dep,"@loader_path/"+local.name]
    if changes:
        subprocess.run(["install_name_tool",*changes,str(target)],check=True)
    subprocess.run(["codesign","--force","--sign","-",str(target)],check=True)
    prefix=path.parent.parent
    for name in ("LICENSE","COPYING","COPYING.LIB","AUTHORS"):
        if (prefix/name).is_file():
            shutil.copy2(prefix/name,licenses/(path.name+"-"+name))
    return target
bundle(source)
