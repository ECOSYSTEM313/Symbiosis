import os
from playwright.sync_api import sync_playwright
import pathlib,wave,math,struct
with wave.open('/tmp/input.wav','wb') as f:
 f.setparams((1,2,44100,0,'NONE',''));f.writeframes(b''.join(struct.pack('<h',int(16000*math.sin(.05*i))) for i in range(22050)))
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=os.environ.get('CHROMIUM','/tmp/chromium'),args=['--no-sandbox','--autoplay-policy=no-user-gesture-required'])
 p=b.new_page(viewport={'width':1200,'height':810})
 p.on('pageerror',lambda e:print('ERR',e))
 p.goto(pathlib.Path('Relay_Keys.html').absolute().as_uri());p.click('#power');p.wait_for_timeout(500);print(p.inner_text('#status'))
 p.evaluate('window.ana=ac.createAnalyser();node.connect(ana);window.peak=()=>{let f=new Float32Array(2048);ana.getFloatTimeDomainData(f);return Math.max(...f)}')
 p.keyboard.down('a');p.keyboard.down('d');p.wait_for_timeout(250);print(p.inner_text('#meter'),p.evaluate('peak()'));assert p.evaluate('peak()')>.001
 p.screenshot(path='/tmp/keys.png');p.keyboard.up('a');p.keyboard.up('d')
 p.set_input_files('#file','/tmp/input.wav');p.wait_for_timeout(350);print(p.inner_text('#name'));p.click('#loop');p.keyboard.down('a');p.wait_for_timeout(900);print(p.inner_text('#meter'),p.evaluate('peak()'));assert p.evaluate('peak()')>.001
 p.keyboard.up('a');p.wait_for_timeout(700);assert p.evaluate('peak()')==0
