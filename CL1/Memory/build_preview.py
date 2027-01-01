"""Build an offline R2 editor using the rack's Zig DSP and native presets."""
import base64
import json
from pathlib import Path
import subprocess
import tempfile
import wave

here = Path(__file__).resolve().parent
root = here.parents[1]
bank = {}
for p in sorted((here / 'Presets').glob('*.symbiosis-preset')):
    patch = json.loads(p.read_text())['device']
    assert patch['kind'] == 'cl1_memory' and len(patch['settings']) == 15
    bank[p.stem] = [v['value'] for v in patch['settings']]
with wave.open(str(here / 'R2.wav')) as demo:
    assert (demo.getnchannels(), demo.getframerate(), demo.getsampwidth()) == (2, 48000, 2)
    dry = demo.readframes(192000)
with tempfile.TemporaryDirectory() as d:
    # No speech engine in the preview. Clock holds only null pointers to these types.
    words = Path(d) / 'words.zig'
    words.write_text('pub const Recital = opaque {}; pub const Spoken = opaque {};')
    wasm = Path(d) / 'r2.wasm'
    subprocess.run([root/'CL1/Tools/zig', 'build-exe','-target','wasm32-freestanding',
                    '-O','ReleaseSmall','-fno-entry','-rdynamic','--dep','memory',
                    '-Mroot=CL1/Memory/preview.zig','--dep','words',
                    '-Mmemory=src/fx/cl1_memory.zig',f'-Mwords={words}',f'-femit-bin={wasm}'],
                   cwd=root,check=True)
    code = wasm.read_bytes()
page = (here / 'preview.html').read_text().replace('@@BANK@@',json.dumps(bank))
for tag, blob in [('@@DSP@@',code),('@@DRY@@',dry)]:
    page = page.replace(tag,base64.b64encode(blob).decode())
(here/'R2.html').write_text(page)
