// SPDX-License-Identifier: AGPL-3.0-or-later
// Compare the browser's f32 samples, quantized as the device, to its RemoteFM1
// package. Use only freshly built exports of your own source.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {WASI} from 'node:wasi';

function load(path) {
    const wasi = new WASI({version: 'preview1'});
    const module = new WebAssembly.Module(readFileSync(path));
    const instance = new WebAssembly.Instance(module, wasi.getImportObject());
    wasi.initialize(instance);
    return instance.exports;
}

if (process.argv.length !== 4)
    throw new Error('usage: node tests/wasm.mjs build/emu/app.wasm build/rfm1/package.rfm1');

const web = load(process.argv[2]);
const rf = load(process.argv[3]);
web.web_boot();
rf.rfm1_init(0);
assert.ok(rf.rfm1_get(6), 'RemoteFM1 ABI');
const frames = 128;
const buffer = rf.rfm1_alloc(frames * 4);
assert.ok(buffer);
const large = rf.rfm1_alloc(1 << 20); // a staged flash image
const small = rf.rfm1_alloc(48);
assert.ok(large && small && buffer + frames * 4 <= large && large + (1 << 20) <= small);
assert.equal(rf.rfm1_alloc(1 << 20), 0);
assert.equal(rf.rfm1_alloc(-1), 0);
rf.rfm1_free(large);
assert.equal(rf.rfm1_alloc(1 << 20), large);
rf.rfm1_free(small);
rf.rfm1_free(large);
web.web_master(Math.floor(512 * 4096 / 1023)); // RemoteFM1 default
let peak = 0;
for (let b = 0; b < 224; ++b) {
    for (const [at, packet] of [[64, 0x643c9009], [88, 0x5114b00b], [140, 0x003c8008]]) {
        if (b !== at) continue;
        web.web_midi_in(0, packet);
        assert.equal(rf.rfm1_midi_in(packet), 1);
    }
    web.web_render(frames);
    rf.rfm1_audio(buffer, frames);
    const pair = new Int16Array(rf.memory.buffer, buffer, 2 * frames);
    for (const [channel, offset] of [[0, web.web_out_l()], [1, web.web_out_r()]]) {
        const samples = new Float32Array(web.memory.buffer, offset, frames);
        for (let i = 0; i < frames; ++i) {
            const value = pair[2 * i + channel];
            assert.ok(Number.isFinite(samples[i]));
            assert.equal(Math.floor(samples[i] * 32768) | 0, value, 'mismatch at block ' + b + ' frame ' + i);
            peak = Math.max(peak, Math.abs(value));
        }
    }
}
assert.ok(peak > 0, 'no signal');
assert.equal(rf.rfm1_halted(), 0);
assert.equal(web.web_store_writes(), 0);
rf.rfm1_free(buffer);
rf.rfm1_shutdown();
console.log('Web and RemoteFM1 matched for ' + 224 * frames + ' stereo frames.');
