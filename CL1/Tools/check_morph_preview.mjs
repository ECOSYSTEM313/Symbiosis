// Offline test of the actual Zig WebAssembly and checkpoint embedded in the page.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const html=readFileSync(process.argv[2],'utf8');
const payload=[...html.matchAll(/bytes\('([A-Za-z0-9+/=]+)'\)/g)].map(m=>Buffer.from(m[1],'base64'));
assert.equal(payload.length,2);
const synth=new WebAssembly.Instance(new WebAssembly.Module(payload[0])).exports;
new Uint8Array(synth.memory.buffer,synth.weights(),payload[1].length).set(payload[1]);
function play(block,mode){
  synth.start(48000);
  synth.clearPath();
  synth.point(1,0,0); synth.point(0,1,0); synth.point(0,0,1);
  synth.patch(1,0,0,.7,.8,.6,.7,5,3.4,.4);
  synth.playPath(mode,1,120,1,1);
  synth.key(57,.7);
  const audio=new Float32Array(48000);
  for(let i=0;i<audio.length;i+=block){
    const n=Math.min(block,audio.length-i);
    synth.render(n);
    audio.set(new Float32Array(synth.memory.buffer,synth.buffer(),n),i);
  }
  assert.equal(Boolean(synth.finished()),mode===3);
  if(mode===3)assert.equal(synth.position(0),1);
  assert.ok(audio.every(x=>Number.isFinite(x)&&Math.abs(x)<.95));
  assert.ok(audio.some(x=>Math.abs(x)>.01));
  return audio;
}
for(const mode of [1,2,3]){
  const ref=play(128,mode);
  for(const block of [1,37,64,257])assert.ok(Buffer.from(ref.buffer).equals(Buffer.from(play(block,mode).buffer)));
}
console.log('Embedded motion audio matched across 1/37/64/128/257 frames for reverse loop, bounce and one-shot playback.');
if(synth.midi){
  function playMPE(block){
    synth.start(48000);
    synth.clearPath();
    synth.point(1,0,0);synth.point(0,1,0);synth.point(0,0,1);
    synth.expression(1,.75);
    synth.playPath(1,0,120,2,1);
    synth.midi(0x91,60,90);
    const out=new Float32Array(24000);
    let pos=0;
    function until(end){
      while(pos<end){
        const n=Math.min(block,end-pos);
        synth.render(n);
        out.set(new Float32Array(synth.memory.buffer,synth.buffer(),n),pos);
        pos+=n;
      }
    }
    until(117);
    synth.midi(0x92,60,75);
    until(1499);
    synth.midi(0xe2,0,68);
    synth.midi(0xd1,96,0);
    synth.midi(0xb1,74,127);
    until(6800);
    const markers=new Float32Array(synth.memory.buffer,synth.markers(),30);
    assert.ok(markers[3]===1&&markers[8]===1&&markers[2]!==markers[7]);
    synth.midi(0x81,60,0);
    until(9000);
    synth.midi(0x92,60,0);
    until(out.length);
    assert.ok(out.every(x=>Number.isFinite(x)));
    assert.ok(out.slice(20000).every(x=>x===0));
    return Buffer.from(out.buffer);
  }
  const expected=playMPE(128);
  for(const n of [1,37,64,257])assert.ok(expected.equals(playMPE(n)));
  console.log('S4.2 staggered MPE unison, expression, release and partition checks passed.');
}
if(synth.layer){
  function dual(block){
    synth.start(48000);
    synth.clearPath();
    synth.point(1,0,0);synth.point(0,1,0);synth.point(0,0,1);
    synth.expression(1,.7);
    synth.playPath(1,0,124,3,1);
    synth.layer(.1,.6,.3,.48,.43,7.3,1,.64,.8,.33,.32,.7,.6,1.414,3.7,.36,.01,.21,.6,.15,.55,.4,124);
    for(const n of [36,45,57,68,83,105])synth.key(n,.7);
    const left=new Float32Array(48000),right=new Float32Array(48000);
    for(let i=0;i<left.length;i+=block){
      const n=Math.min(block,left.length-i);
      synth.render(n);
      left.set(new Float32Array(synth.memory.buffer,synth.buffer(),n),i);
      right.set(new Float32Array(synth.memory.buffer,synth.stereo(),n),i);
    }
    for(const c of [left,right])assert.ok(c.every(v=>Number.isFinite(v)&&Math.abs(v)<.98));
    assert.ok(left.some((x,i)=>Math.abs(x-right[i])>.01));
    synth.start(48000);
    synth.render(512);
    for(const ptr of [synth.buffer(),synth.stereo()])assert.ok(new Float32Array(synth.memory.buffer,ptr,512).every(x=>x===0));
    return Buffer.concat([Buffer.from(left.buffer),Buffer.from(right.buffer)]);
  }
  const r=dual(128);
  for(const n of [1,37,64,257])assert.ok(dual(n).equals(r));
  console.log('S4.3 six voices, two oscillators, sync, PWM, fold, fractional FM, stereo, reset and block checks passed.');
}
if(synth.layer){
  // MIDI 105 is 3520 Hz. At 48 kHz a 1200-frame window contains 88
  // periods. For static pulse, fold and reset sync all power belongs on
  // those six harmonics below Nyquist.
  for(const mode of ['pulse','fold','sync']){
    synth.start(48000);
    synth.patch(.7,.2,.1,.63,1,1,0,2,0,0);
    synth.layer(.4,.3,.3,.71,mode==='sync'?1:0,7.3,1,0,0,
        mode==='pulse'?1:0,.35,0,mode==='fold'?1:0,1.414,3.7,0,.004,.21,1,.15,0,0,120);
    synth.key(105,.7);
    synth.render(1024);
    const signal=new Float32Array(1200);
    for(let i=0;i<1200;i+=600){
      synth.render(600);
      signal.set(new Float32Array(synth.memory.buffer,synth.buffer(),600),i);
    }
    const power=signal.reduce((s,v)=>s+v*v,0);
    let captured=0;
    for(let h=1;h<=6;h++){
      let a=0,b=0;
      for(let i=0;i<1200;i++){
        const x=2*Math.PI*88*h*i/1200;
        a+=Math.sin(x)*signal[i];b+=Math.cos(x)*signal[i];
      }
      captured+=(a*a+b*b)/600;
    }
    const residue=10*Math.log10(Math.max(1e-15,1-captured/power));
    assert.ok(power>1e-4&&residue< -75,mode+' '+residue);
    console.log(mode+' high note residual '+residue.toFixed(1)+' dB');
  }
}

if(synth.character){
  function tone(values,block=128,route=null){
    synth.start(48000);
    synth.character(1);
    synth.patch(.59,.3,.11,.46,.7,.94,.25,2,2,.1);
    values.forEach((x,i)=>synth.knob(i,x));
    for(let i=0;i<8;i++)synth.assign(i,0,0,0);
    if(route)synth.assign(0,...route);
    synth.key(57,.88);
    const pair=new Float32Array(2*48000);
    let i=0;
    while(i<48000){
      if(i===33600)synth.key(57,0);
      const n=Math.min(block,(i<33600?33600:48000)-i);
      synth.render(n);
      const l=new Float32Array(synth.memory.buffer,synth.buffer(),n);
      const r=new Float32Array(synth.memory.buffer,synth.stereo(),n);
      for(let j=0;j<n;j++){
        assert.ok(Math.abs(l[j])<=.981&&Math.abs(r[j])<=.981);
        pair[2*(i+j)]=l[j];pair[2*(i+j)+1]=r[j];
      }
      i+=n;
    }
    return pair;
  }
  const base=[.64,.29,.32,0,0,.45,0,0,.23,.7,.21,.32,.3,.35,.6,.5,.4,.3];
  const preset=(overrides)=>Object.assign([...base],overrides);
  const reference=tone(base);
  const diff=(a,b)=>Math.sqrt(a.reduce((sum,x,i)=>sum+(x-b[i])**2,0)/a.length);
  const clips=[reference];
  for(const [key,name] of [[3,'drift'],[4,'stereo unison'],[6,'body'],[7,'string']]){
    const out=tone(preset({[key]:.95}));
    const delta=diff(reference,out);
    assert.ok(delta>.0001,name);console.log(name+' RMS change '+delta.toFixed(5));
    if(key===4)assert.ok(out.some((v,i)=>!(i%2)&&v!==out[i+1]));
    clips.push(out);
  }
  const full=preset({3:.7,4:.74,6:.75,7:.86});
  const mod=tone(full,128,[0,0,-.35]);
  assert.deepEqual(mod,tone(full,37,[0,0,-.35]));
  for(const src of [0,1,2,3,4,6,7,8,9]){
    assert.ok(diff(reference,tone(base,257,[src,0,-.4]))>.0001);
  }
  clips.push(mod);
  console.log('S5 matrix, isolated effects, stereo and 37/128-frame equivalence passed.');
  if(process.argv[3]){
    const {writeFileSync}=await import('node:fs');
    const size=clips.length*48000*4,b=Buffer.alloc(44+size);
    b.write('RIFF');b.writeUInt32LE(size+36,4);b.write('WAVEfmt ',8);b.writeUInt32LE(16,16);
    b.writeUInt16LE(1,20);b.writeUInt16LE(2,22);b.writeUInt32LE(48000,24);
    b.writeUInt32LE(192000,28);b.writeUInt16LE(4,32);b.writeUInt16LE(16,34);
    b.write('data',36);b.writeUInt32LE(size,40);
    let pos=44;
    for(const clip of clips)for(const x of clip){b.writeInt16LE(Math.round(x*32767),pos);pos+=2}
    writeFileSync(process.argv[3],b);
  }
}
