"""A 12 HP panel. Use the same drawing at Rack and MetaModule resolutions."""
import json
from pathlib import Path
import shutil
import struct
import zlib
import emit

# Five rows per character. Paths avoid depending on a particular system font.
LETTERS = {
    "A":"25755","B":"65656","C":"34443","D":"65556","E":"74647","F":"74644",
    "G":"34553","H":"55755","I":"72227","J":"11152","K":"55655","L":"44447",
    "M":"57755","N":"57775","O":"25552","P":"65644","Q":"25573","R":"65655",
    "S":"34216","T":"72222","U":"55557","V":"55552","W":"55775","X":"55255",
    "Y":"55222","Z":"71247","0":"75557","1":"26227","2":"61247","3":"61216",
    "4":"55711","5":"74616","6":"34757","7":"71222","8":"75757","9":"75713",
    " ":"00000","-":"00700","_":"00007","+":"02720","/":"11244",".":"00002",
}


def panel(root, title, names, voice):
    # Rasterize directly onto the 4ms 240px grid, retaining vectors for Rack.
    width, height = 114, 240
    svg = []
    data = [bytearray(width*3) for _ in range(height)]

    def rect(x, y, w, h, color):
        svg.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#{color}"/>')
        for row in data[y:y+h]:
            row[x*3:(x+w)*3] = bytes.fromhex(color)*w

    def label(x, y, text, limit, color):
        name = text.upper()[:limit]
        x -= (len(name)*4-1)//2
        for ch in name:
            for j, row in enumerate(LETTERS.get(ch, "71602")):
                for col in range(3):
                    if int(row) & (4>>col):
                        rect(x+col,y+j,1,1,color)
            x += 4

    cyan, white, line = "63efd5", "e2edf6", "344357"
    rect(0,0,width,height,"101822")
    rect(5,6,104,1,cyan)
    label(57,13,title,25,white)
    for i in range(4):
        x, y = (30 if i%2==0 else 83), (49 if i<2 else 101)
        rect(x-19,y-16,38,1,line)
        rect(x-1,y-16,2,3,cyan)
        label(x,y+16,names[i] if i<len(names) else "-",12,cyan)
    rect(5,127,104,1,line)
    rect(5,200,104,34,"1a3741")
    for i, name in enumerate(["V/OCT","GATE","IN L","IN R","OUT L","OUT R"]):
        if voice and i in (2,3):
            continue
        label(30 if i%2==0 else 83, (135,166,204)[i//2],name,10,white)
    if voice:
        label(57,181,"SYMBIOSIS",20,cyan)
    (root/"res").mkdir()
    (root/"assets").mkdir()
    (root/"res/Panel.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="180" height="380" viewBox="0 0 114 240">' +
        ''.join(svg) + '</svg>\n')

    def chunk(name, payload):
        return (struct.pack(">I",len(payload))+name+payload+
                struct.pack(">I",zlib.crc32(name+payload)))
    raw = b''.join(b'\0'+row for row in data)
    (root/"assets/Panel.png").write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B",width,height,8,2,0,0,0)) +
        chunk(b"IDAT",zlib.compress(raw,9)) + chunk(b"IEND",b""))


def build(root, p, chosen):
    for f in (Path(__file__).parent/"targets/rack").iterdir():
        if f.is_file():
            shutil.copy2(f, root/f.name)
    name = p["title"]
    slug = "Sym-" + emit.slug(name).replace("_","-")
    tag = dict(osc="Oscillator",control="LFO",filter="Filter",effect="Effect")[p["sort"]]
    module = dict(slug="LabDevice",name=name,tags=[tag])
    for path, metadata in {
        "plugin.json": dict(slug=slug,name=name,version="2.0.0",brand="Symbiosis",
                            author="Symbiosis",license="MIT",modules=[module]),
        "plugin-mm.json": dict(MetaModuleBrandName="Symbiosis",
                               MetaModuleIncludedModules=[dict(slug="LabDevice",name=name)])}.items():
        (root/path).write_text(json.dumps(metadata, indent=2)+"\n")
    panel(root,name,[k["name"] for k in chosen],p["sort"]=="osc")
