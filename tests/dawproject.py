"""Exercise the public CLI with an independent, compressed DAWproject 1.0 fixture.
Optionally give the directory containing Bitwig's Project.xsd and MetaData.xsd.
All audio, native projects and the temporary import library stay in a scratch HOME.
"""
import argparse
import array
import io
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import wave
import xml.etree.ElementTree as ET
import zipfile

PROJECT = """<?xml version="1.0" encoding="UTF-8"?>
<Project version="1.0">
<Application name="Exchange fixture" version="1"/>
<Transport><Tempo id="tempo" value="120" unit="bpm"/><TimeSignature id="meter" numerator="4" denominator="4"/></Transport>
<Structure>
<Track id="g" name="Band" contentType="tracks"><Channel id="bus" role="submix" destination="master"/>
<Track id="keys" contentType="notes" name="Keys &amp; pads"><Channel id="ch1" destination="bus" role="regular">
<Devices><ClapPlugin deviceID="example.test" deviceName="Unavailable effect" deviceRole="audioFX"><State path="plugins/stub"/></ClapPlugin></Devices>
<Mute value="false"/><Pan value="0.25" unit="normalized"/><Sends><Send destination="return" type="pre"><Volume value="0.3" unit="linear"/></Send></Sends>
<Volume id="level" value="0.75" unit="linear"/></Channel></Track>
<Track id="mic" contentType="audio" name="Mic"><Channel id="ch2" destination="bus" role="regular"/></Track>
</Track>
<Track id="fx" name="Room" contentType="audio"><Channel id="return" destination="master" role="effect"/></Track>
<Track id="main" name="Master" contentType="audio notes"><Channel id="master" role="master"/></Track>
</Structure>
<Arrangement><Lanes timeUnit="beats">
<Lanes track="keys"><Clips><Clip time="0" duration="8" loopStart="0" loopEnd="4" name="Check"><Notes><Note time="1.25" duration="0.5" channel="0" key="64" vel="0.75"/></Notes></Clip></Clips>
<Points unit="linear"><Target parameter="level"/><RealPoint time="0" value="0.5" interpolation="linear"/><RealPoint time="4" value="1"/></Points></Lanes>
<Lanes track="mic"><Clips>
<Clip time="2" duration="2" fadeTimeUnit="beats" fadeInTime="0.125" fadeOutTime="0.25" name="Pulse"><Clips>
<Clip time="0" duration="2"><Warps contentTimeUnit="seconds" timeUnit="beats"><Audio channels="1" duration="1" sampleRate="44100" algorithm="stretch"><File path="audio/pulse one.wav"/></Audio>
<Warp time="0" contentTime="0"/><Warp time="2" contentTime="1"/></Warps></Clip></Clips></Clip>
<Clip time="5" duration="1" contentTimeUnit="seconds" playStart="0.1"><Audio channels="1" duration="1" sampleRate="44100"><File path="audio/pulse one.wav"/></Audio></Clip>
</Clips></Lanes></Lanes>
<Markers><Marker time="4" name="Change"/></Markers>
<TempoAutomation unit="bpm"><Target parameter="tempo"/><RealPoint time="0" value="120" interpolation="linear"/><RealPoint time="4" value="90"/></TempoAutomation>
<TimeSignatureAutomation><Target parameter="meter"/><TimeSignaturePoint time="4" numerator="3" denominator="4"/></TimeSignatureAutomation></Arrangement>
<Scenes><Scene name="Test"><Lanes><ClipSlot track="keys"><Clip time="0" duration="4"><Notes><Note time="0" duration="0.25" channel="1" key="60" vel="1"/></Notes></Clip></ClipSlot></Lanes></Scene></Scenes>
</Project>"""
META = b'<MetaData><Title>Exchange fixture</Title></MetaData>'


def fixture(path, *, example=False):
    project = PROJECT
    if example:
        # The interactive example needs no plug-in. Keep the intentionally
        # unreadable state only for the automated missing-device test.
        root = ET.fromstring(project)
        channel = root.find('.//Channel[@id="ch1"]')
        channel.remove(channel.find('Devices'))
        project = ET.tostring(root, encoding='utf-8', xml_declaration=True)
    buf = io.BytesIO()
    with wave.open(buf, 'wb') as audio:
        audio.setparams((1, 2, 44100, 0, 'NONE', ''))
        # Short clicks inside both clip ranges, including the one with a fade.
        pulse = struct.pack('<h', 9000) + bytes(2 * 11024)
        audio.writeframes(pulse * 4)
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as z:
        def add(name, data):
            info = zipfile.ZipInfo(name)
            z.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)
        add('project.xml', project)
        add('metadata.xml', META)
        add('audio/pulse one.wav', buf.getvalue())
        if not example:
            add('plugins/stub', b'do not load')


def validate(z, directory):
    assert z.testzip() is None
    if directory:
        for name in ['Project', 'MetaData']:
            subprocess.run(['xmllint', '--nonet', '--noout', '--schema',
                            directory / (name + '.xsd'), '-'],
                           input=z.read(name.lower() + '.xml'), check=True)
    return ET.fromstring(z.read('project.xml'))


def run(folder, args):
    def convert(*words):
        return subprocess.check_output([args.app.resolve(), 'dawproject', *words],
                                       cwd=folder, text=True, env=dict(os.environ, HOME=str(folder)))
    example = Path(__file__).resolve().parents[1] / 'Docs' / 'Exchange Check.dawproject'
    with zipfile.ZipFile(example) as z:
        assert validate(z, args.schemas).find('.//Devices') is None
    assert '4 tracks, 4 clips, 2 notes and 1 audio file' in convert('import', example)
    source = folder / 'fixture.dawproject'
    fixture(source)
    original = source.read_bytes()
    with zipfile.ZipFile(source) as z:
        validate(z, args.schemas)
    preview = convert('import', source)
    assert 'Unavailable effect' in preview
    assert not (folder / 'Music').exists()
    convert('import', source, 'copy.symbiosis')
    assert source.read_bytes() == original
    # Destination checks apply to both the native and exchange formats.
    for action, src, dest in (('import', source, folder / 'copy.symbiosis'),
                              ('export', folder / 'copy.symbiosis', source)):
        old = dest.read_bytes()
        rejected = subprocess.run([args.app.resolve(), 'dawproject', action, src, dest],
                                  cwd=folder, capture_output=True, env=dict(os.environ, HOME=str(folder)))
        assert rejected.returncode != 0 and b'PathAlreadyExists' in rejected.stderr
        assert dest.read_bytes() == old
    source.unlink()
    assert len(list((folder / 'Music').rglob('*.wav'))) == 1
    convert('export', 'copy.symbiosis', 'roundtrip.dawproject')
    with zipfile.ZipFile(folder / 'roundtrip.dawproject') as z:
        doc = validate(z, args.schemas)
        assert len(z.namelist()) == 3
        for f in doc.findall('.//Audio/File'):
            assert z.read(f.get('path'))[:4] == b'RIFF'
        assert len(doc.findall('.//Audio')) == 2
        assert len(doc.findall('.//Note')) == 2
        assert len(doc.findall('.//Track')) == 5  # group, keys, mic, return and master
        assert doc.find('.//Clip[@name="Check"]').get('loopEnd') == '4'
        assert doc.find('.//ClapPlugin') is None
        assert float(doc.find('.//Clip[@time="5"]').get('playStart')) == 0.1
        assert len(doc.findall('.//Scene')) == 1
        assert doc.find('.//TempoAutomation/RealPoint').get('interpolation') == 'linear'
        assert doc.find('.//Marker').get('name') == 'Change'
        assert doc.find('.//TimeSignaturePoint').get('numerator') == '3'
        assert doc.find('.//Track[@name="Keys & pads"]/Channel').get('destination') == 'ch0'
        assert doc.find('.//Send').get('type') == 'pre'
        assert doc.find('.//Points/RealPoint') is not None
        assert float(doc.find('.//Clip[@name="Pulse"]').get('fadeInTime')) == 0.125
    convert('import', 'roundtrip.dawproject', 'second.symbiosis')
    # Check playback after a native reload and the entire conversion, including
    # clip timing and gain. Ignore sub-milliscale fader fitting differences.
    def render(stem):
        path = folder / (stem + '.wav')
        subprocess.run([args.app.resolve(), 'render', path, stem + '.symbiosis', 'what=timeline'],
                       cwd=folder, check=True, capture_output=True, env=dict(os.environ, HOME=str(folder)))
        with wave.open(str(path)) as audio:
            assert audio.getsampwidth() == 2 and audio.getnchannels() == 2
            return array.array('h', audio.readframes(audio.getnframes()))
    before, after = render('copy'), render('second')
    assert len(before) == len(after) and max(map(abs, before)) > 1000
    error = sum((x - y) ** 2 for x, y in zip(before, after))
    assert error < sum(x * x for x in before) * 1e-6
    print("DAWproject round trip and rendered audio passed")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--schemas', type=Path)
    parser.add_argument('--app', type=Path, default=Path('zig-out/Symbiosis.app/Contents/MacOS/Symbiosis'))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        run(Path(folder), args)

