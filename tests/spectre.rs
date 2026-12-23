// Writes spectre.txt with the original code of Spectre-Filter:
//   cp tests/spectre.rs Spectre-Filter/src/ && cd Spectre-Filter
//   rustc --edition 2021 -O -A warnings src/spectre.rs -o spectre && ./spectre > spectre.txt
mod dsp {
    pub mod color;
    pub mod envelope;
    pub mod lfo;
    pub mod transient;
    pub mod util;
}
use dsp::{color::*, lfo::*, transient::*};

fn input(i: usize) -> (f32, f32) {
    // A tone that fades and strikes again.
    let t = i as f64;
    let fade = (-((i % 1500) as f64) / 400.0).exp();
    ((((t * 0.031).sin() * 0.7 + (t * 0.47).sin() * 0.2) * fade) as f32, ((t * 0.043).sin() * 0.6 * fade) as f32)
}
fn row(name: &str, k: usize, mut tick: impl FnMut(usize) -> (f32, f32)) {
    print!("{name} {k}");
    let mut i = 0;
    for n in 0..20 {
        let at = 37 + n * 239;
        let mut x = (0.0, 0.0);
        while i <= at {
            x = tick(i);
            i += 1;
        }
        print!(" {}", if n % 2 == 0 { x.0 } else { x.1 });
    }
    println!();
}
fn main() {
    for shape in 0..LFO_SHAPE_NAMES.len() {
        print!("lfo {shape}");
        for i in 0..48 {
            print!(" {}", lfo_shape_value(shape as i32, (i as f32 + 0.37) / 48.0));
        }
        println!();
    }
    for k in 0..24 {
        let mut c = MasterColor::default();
        c.prepare(48000.0);
        let v = k / 8;
        let s = ColorSettings { model: ColorModel::from_index(1 + k as i32 % 8), drive_db: [6.0, 18.0, 30.0][v], tone: [0.0, -0.8, 0.6][v], character: [0.5, 1.0, 0.1][v], mix: [1.0, 0.7, 1.0][v] };
        row("color", k, |i| { let x = input(i); c.process_stereo(x.0, x.1, s) });
    }
    for k in 0..4 {
        let mut t = MasterTransient::default();
        t.prepare(48000.0);
        row("transient", k, |i| { let x = input(i); t.process_stereo(x.0, x.1, TransientSettings { amount: [-1.0, -0.4, 0.5, 1.0][k] }) });
    }
}
