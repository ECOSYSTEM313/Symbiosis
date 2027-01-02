"""Render the live Kit Rack. Only a temporary project gets step-light test data."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, default=root/'zig-out/Symbiosis.app/Contents/MacOS/Symbiosis')
parser.add_argument('--image', type=Path, default=root/'Docs/KitRack.png')
parser.add_argument('--view', choices=['rack-kit','rack-steps','rack-rows','drum-modules','drum-chrono'], default='rack-kit')
args = parser.parse_args()
source = root/'Instruments/Drums'/('Foundry 16.symbiosis' if args.view == 'drum-chrono' else 'Hybrid 16.symbiosis')
size = {'rack-kit': '1440x783', 'drum-chrono':'1550x817', 'drum-modules':'1550x817',
        'rack-rows':'1512x1060', 'rack-steps':'1340x786'}[args.view]
with tempfile.TemporaryDirectory() as tmp:
    project = Path(tmp)/source.name
    screenshot = Path(tmp)/'kit.bmp'
    data = json.loads(source.read_text())
    # Exercise all four lighting groups and several simultaneous rows.
    fixture = (0x4141, 0x0880, 0x1010, 0x3000, 0x0004, 0x0800, 0x4444)
    clip = data['tracks'][0]['clips'][0]
    clip['notes'] = [[step*240, 120, 3, 36+row, 90] for step in range(16)
                     for row, mask in enumerate(fixture) if mask & (1 << step)]
    project.write_text(json.dumps(data))
    subprocess.run([args.app, 'picture', screenshot, '0', args.view, size, project], cwd=root, check=True)
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i',
                    screenshot, '-vf', 'scale=2100:-1:flags=lanczos', '-frames:v', '1',
                    args.image], check=True)
