#!/usr/bin/env python3
"""Offline integration tests. Use the compiler and the Lab from this checkout."""
import argparse
import contextlib
import io
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
import modular as kit


def gallery_check(compiler, work, channel):
    """Optional integration check for the offline file, including real downloads."""
    from playwright.sync_api import sync_playwright
    path = kit.ROOT/"Docs/Modular-Lab.html"
    errors, files, expected = [], [], []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel=channel, args=["--mute-audio"])
        page = browser.new_page(viewport={"width": 360, "height": 780})
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.goto(path.resolve().as_uri())
        count = page.locator("option").count()
        assert count >= 27
        for i in range(count):
            if i:
                page.select_option("select", value=str(i))
                page.wait_for_function("i => patch.title === devices[i].title", arg=i)
            title = page.inner_text("h1")
            assert page.evaluate("document.body.scrollWidth <= innerWidth"), title
            assert page.evaluate("savedText() === patch.source"), title
            page.click("#play")
            page.wait_for_function("playing && ctx.state === 'running'")
            page.evaluate("""() => {
                window.peak = null;
                node.port.onmessage = m => window.peak = Math.max(...m.data.map(Math.abs));
            }""")
            page.wait_for_function("window.peak !== null")
            assert 0 <= page.evaluate("window.peak") <= 1, title
            page.locator("#controls input").first.fill("0.93")
            expected.append((title, page.evaluate("Math.fround(setting(patch.controls[0], values[0]))")))
            with page.expect_download() as req:
                page.click("a")
            target = work/f"browser-{i}.protein"
            req.value.save_as(target)
            assert target.read_text() != page.evaluate("patch.source"), title
            files.append(target)
            page.click("#reset")
            assert page.evaluate("savedText() === patch.source"), title
            page.click("#play")
            page.wait_for_function("!playing && ctx.state === 'suspended'")
        assert not errors, errors
        browser.close()
    for p, (name, start) in zip(kit.compile_lab(compiler, files), expected):
        assert p["title"] == name
        assert math.isclose(p["controls"][0]["start"], start, rel_tol=1e-6), name
    print(f"Checked playback and Protein downloads for {count} devices in {channel}.")


def rejects(operation, phrase):
    try:
        operation()
    except ValueError as error:
        assert phrase in str(error), str(error)
    else:
        raise AssertionError("Expected rejection: " + phrase)


def check(compiler, work):
    lib = kit.library(compiler)
    inputs = []
    for i, entry in enumerate(lib.values()):
        path = work / f"{i}.protein"
        path.write_text(entry["text"])
        inputs.append(path)
    programs = kit.compile_lab(compiler, inputs)
    sources = dict(zip(lib, zip(inputs, programs)))
    assert len(sources) == len(programs) == len(lib)
    root = work / "all.zig"
    tests = ['const check = @import("compare.zig").compare;']
    (work/"compare.zig").write_text((kit.KIT/"compare.zig").read_text())
    good = []
    compare = {"Glass Reed","Tide Pool","Howler","Eel","Riverbed","Firefly","Swift","Tide Table","Bloodhound"}
    for name, (src,p) in sources.items():
        try:
            kit.check_target(p, "zig")
        except ValueError:
            continue
        assert kit.emit.slug(name) not in good
        folder = kit.emit.slug(name)
        good.append(folder)
        dest = work/folder
        dest.mkdir()
        kit.export(dest, "zig", p, src.read_text(), kit.emit.panel(p))
        tests.append(f'test "{folder}" {{ _ = @import("{folder}/device.zig"); }}')
        if name in compare:
            tests.append(f'test "Lab {folder}" {{ try check(@import("{folder}/device.zig"), @embedFile("{folder}/source.protein")); }}')
    assert compare <= {p["title"] for p in programs if kit.emit.slug(p["title"]) in good}
    assert len(good) >= 27
    tests.append('test "DIN" { _ = @import("glass_reed/bridge.zig"); }')
    root.write_text("\n".join(tests))
    print(f"Checking {len(good)} Zig devices, including {len(compare)} Lab DSP comparisons",flush=True)
    subprocess.run([kit.ZIG, "test", "--dep","lab",f"-Mroot={root}",
                    "--dep","analog",f"-Mlab={kit.ROOT/'src/protein/root.zig'}",
                    f"-Manalog={kit.ROOT/'src/analog/root.zig'}"],check=True)
    invalid = work/"bad.protein"
    invalid.write_text("protein osc Fault\nout = mystery(pitch)\n")
    rejects(lambda: kit.resolve(compiler,str(invalid)), "2:")
    voice, v = sources["Glass Reed"]
    effect, fx = sources["Barnacle"]
    control, cv = sources["Moth"]
    rejects(lambda: kit.check_target(fx,"esp32"),"accepts osc")
    rejects(lambda: kit.check_target(cv,"daisy"),"accepts")
    rejects(lambda: kit.check_target(sources["Spider Silk"][1],"zig"),"delay")
    rejects(lambda: kit.emit.panel(v,["bite","bite"]),"different knobs")
    custom = work/"edited.protein"
    custom.write_text('protein effect A "B" </script>\nknob wet 0 to 1 at 0.75\nknob gain 0 to 2 at 1\nout = in * wet * gain\n---\nknob wet 6\nknob gain 2\n')
    text,p = kit.resolve(compiler,str(custom))
    order = kit.emit.panel(p,["gain","wet"])
    assert [k["reg"] for k in order] == [5,9]
    def submit():
        kit.submit(work/"edited", "web", p, text, order)
    with contextlib.redirect_stdout(io.StringIO()):
        submit()
    rejects(submit,"existing files")
    assert (work/"edited/source.protein").read_text() == text
    assert '</script>' not in (work/"edited/preview.html").read_text().split('const devices = ')[1].split(';')[0]
    assert (work/"edited/preview.html").read_text().count('</script>') == 1
    assert [k["name"] for k in json.loads((work/"edited/panel.json").read_text())["controls"]] == ["gain","wet"]
    for target in kit.TARGETS:
        if target in ("zig","web"):
            continue
        src, program = (control,cv) if target=="europi" else (voice,v)
        out = work/("test-"+target)
        out.mkdir()
        kit.export(out,target,program,src.read_text(),kit.emit.panel(program))
        assert (out/"source.protein").read_text() == src.read_text()
        assert (out/"README.md").exists(), target
        if target in kit.RV:
            assert (out/"chip.txt").read_text().strip()==target.replace("-","")
        if target=="rack":
            assert (out/"assets/Panel.png").read_bytes().startswith(b"\x89PNG")
            assert json.loads((out/"plugin.json").read_text())["name"] == "Glass Reed"
            assert (out/"assets/SYMBIOSIS-LICENSE.txt").read_bytes() == (kit.ROOT/"LICENSE").read_bytes()
    print("Panel mapping, output isolation, unsupported blocks and all adapter exports passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--compiler")
    parser.add_argument("--browser", help="also test the offline gallery with Playwright, e.g. chrome")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        check(args.compiler,Path(work))
        if args.browser:
            gallery_check(args.compiler,Path(work),args.browser)
