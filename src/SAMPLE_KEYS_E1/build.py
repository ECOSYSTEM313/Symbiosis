import base64,pathlib,subprocess,shutil,sys
zig=['zig'] if shutil.which('zig') else [sys.executable,'-m','ziglang']
subprocess.run(zig+'build-exe keys.zig -target wasm32-freestanding -O ReleaseSmall -fno-entry -rdynamic'.split(),check=True)
P=pathlib.Path
P('Relay_Keys.html').write_text(P('keyboard.in').read_text().replace('WASM_DATA',base64.b64encode(P('keys.wasm').read_bytes()).decode()))
