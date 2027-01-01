"""Build the offline listening card from the actual Thumb code. No MIDI or audio I/O."""
import base64
from html import escape
from io import BytesIO
import json
import struct
import wave

from check_arm import HERE, Unit

RATE = 48000
PAGE = HERE.parents[1] / "Docs/Widgets/Minilogue xd.html"


def audition(path, voice):
    unit = Unit(path)
    assert unit.header["name"] == voice["name"]
    assert [p[0] for p in unit.header["params"]] == voice["params"]
    # One dry C3 per button. Don't run the user's hardware or play through
    # a session. Add a very short attack and release in place of the xd VCA.
    unit.start(48, voice["defaults"] + [512, 512])
    samples = unit.samples(1125)
    peak = max(map(abs, samples))
    assert 1 << 21 < peak < 1 << 31
    pcm = [round(y * 20000 / peak * min(1, i / 96, (len(samples) - i - 1) / 4800))
           for i, y in enumerate(samples)]
    output = BytesIO()
    with wave.open(output, "wb") as w:
        w.setparams((1, 2, RATE, len(pcm), "NONE", "PCM"))
        w.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))
    # Trace the first 30 ms after attack, preserving the local maxima and minima.
    line = []
    for i in range(180):
        block = pcm[144 + i * 8:152 + i * 8]
        line.extend((f"{i},{22 - max(block) / 1000:.1f}", f"{i},{22 - min(block) / 1000:.1f}"))
    return base64.b64encode(output.getvalue()).decode("ascii"), " ".join(line)


def card(index, voice):
    name = voice["name"]
    path = HERE / ("Symbiosis.mnlgxdunit" if index == 2 else f"units/{name}.mnlgxdunit")
    data, trace = audition(path, voice)
    knobs = "".join(f"<li>{escape(label)} <b>{value}%</b></li>"
                    for label, value in zip(voice["params"], voice["defaults"]))
    return f"""
    <article>
      <button type="button" aria-label="Preview {escape(name)}" aria-pressed="false">
        <span class="slot">USR {index:02}</span><strong>{escape(name)}</strong>
        <svg aria-hidden="true" viewBox="0 0 180 44"><polyline points="{trace}"/></svg>
        <span class="play" aria-hidden="true"></span>
      </button>
      <p>{escape(voice["what"])}</p>
      <div><span>Shape</span> {escape(voice["shape"])} <span>Shift + Shape</span> {escape(voice["shift"])}</div>
      <ol>{knobs}</ol>
      <audio preload="none" src="data:audio/wav;base64,{data}"></audio>
    </article>"""


if __name__ == "__main__":
    bank = json.loads((HERE / "units/catalog.json").read_text())
    cards = "".join(card(i, v) for i, v in enumerate(bank, 2))
    template = (HERE / "preview.html.in").read_text()
    PAGE.write_text(template.replace("<!--voices-->", cards))
    print(PAGE)
