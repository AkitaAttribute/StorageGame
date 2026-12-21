"""Rebuild original refrigerator, pocket watch, and recessed crochet-hat GLBs."""
from pathlib import Path
import shutil,subprocess,sys
ROOT=Path(__file__).resolve().parents[1]
SOURCE=ROOT/'tools'/'generated_assets'
for label,script in [('refrigerator','fridge.py'),('pocket watch','watch.py'),('crochet hat','hat.py'),('recessed face','recess.py')]:
    print('Generating',label,flush=True)
    subprocess.run([sys.executable,str(SOURCE/script)],cwd=SOURCE,check=True,timeout=600)
for source,target in [('refrigerator.glb','custom_fridge.glb'),('pocket_watch.glb','custom_pocket_watch.glb'),('witch_hat.glb','custom_witch_hat.glb')]:
    path=SOURCE/source
    if path.read_bytes()[:4]!=b'glTF': raise RuntimeError('Invalid binary GLB '+str(path))
    destination=ROOT/'assets'/target
    shutil.copy2(path,destination)
    print('Prepared',destination.name,destination.stat().st_size,flush=True)
