"""Bakes the dictionary of the lyrics from two free ones.

    python3 tools/words.py cmudict.dict WORDNET src/words/book.bin

cmudict.dict is the pronouncing dictionary of Carnegie Mellon University, and WORDNET the
folder `dict` of WordNet 3.1 from Princeton University. All numbers have the low byte
first.

    "WORDS1", then as 32-bit numbers: words, blocks, sets, where the sets begin
    a 32-bit number for each block: where it begins
    the words in the order of their bytes, 16 to a block:
        letters shared with the one before, letters that follow, those letters
        how familiar it is in the low half of a byte, and how many ways to say it above
        each way: how many sounds, then a byte for each, its stress in the two high bits
    the sets of words that mean the same: how many words in the low half of a byte and how
        many neighbours above, the kind of word, the words as 24-bit numbers, the most
        usual ones first, and the neighbours, with what they are in the two high bits

How familiar a word is comes from WordNet, which has counted how often each meaning is
in a body of texts. Names have 0, and so have words that WordNet calls a slur.
"""
import collections
import math
import os
import re
import struct
import sys

PHONES = "AA AE AH AO AW AY EH ER EY IH IY OW OY UH UW B CH D DH F G HH JH K L M N NG P R S SH T TH V W Y Z ZH".split()
# WordNet leaves out what only holds a sentence together.
SMALL = """a about above across after against all along although am among an and another any anybody anyone anything
are around as at be because been before behind being below beneath beside between beyond both but by could did do does
doing done down during each either else every everybody everyone everything few for from goes gone had has have having he
her here hers herself him himself his how i if in into is it its itself just like may me might mine more most must my
myself near neither no nobody none nor not nothing now of off on once one only onto or other our ours ourselves out over
own same shall she should since so some somebody someone something such than that the their theirs them themselves then
there these they this those though through till to too toward towards under underneath until unto up upon us very was we
were what whatever when whenever where wherever which while who whoever whom whose why will with within without would yes
yet you your yours yourself ain't aren't can't couldn't didn't doesn't don't hadn't hasn't haven't he'd he'll he's i'd
i'll i'm i've isn't it'd it'll it's let's shan't she'd she'll she's shouldn't that's there's they'd they'll they're
they've wasn't we'd we'll we're we've weren't what's where's who's won't wouldn't you'd you'll you're you've gonna wanna
gotta 'til 'cause oh ooh hey yeah la na""".split()
# What the relations of WordNet are here: the opposite, something wider, something close.
OPPOSITE, WIDER, CLOSE = 0, 1, 2


def sounds(path):
    ways = collections.defaultdict(list)
    for row in open(path, encoding="utf-8"):
        row = row.split("#")[0].split()
        if not row:
            continue
        word = re.sub(r"\(\d+\)$", "", row[0]).lower()
        if not re.fullmatch(r"'?[a-z]+('[a-z]+)*'?", word) or len(word) > 28:
            continue
        way = bytes(PHONES.index(p.rstrip("012")) | (int(p[-1]) if p[-1].isdigit() else 0) << 6 for p in row[1:])
        if len(way) < 30 and way not in ways[word] and len(ways[word]) < 6:
            ways[word].append(way)
    return ways


def wordnet(folder, ways):
    """The sets of words, how often each word is counted, and which ones are slurs."""
    counts = collections.Counter()
    for row in open(os.path.join(folder, "cntlist.rev"), encoding="latin-1"):
        key, _, n = row.split()
        counts[key.split("%")[0]] += int(n)
    raw, slurs = {}, set()
    for kind, name in enumerate(("noun", "verb", "adj", "adv")):
        letter = "nvar"[kind]
        for row in open(os.path.join(folder, "data." + name), encoding="latin-1"):
            if row.startswith(" "):
                continue
            row = row.split("|")[0].split()
            many = int(row[3], 16)
            words = [re.sub(r"\((a|p|ip)\)$", "", w) for w in row[4 : 4 + 2 * many : 2]]
            links = []
            at = 5 + 2 * many
            for i in range(int(row[4 + 2 * many])):
                sign, place, sort, which = row[at + 4 * i : at + 4 * i + 4]
                links.append((sign, sort.replace("s", "a") + place, which))
            raw[letter + row[0]] = (kind, words, links)
    # What is used to put somebody down is in the dictionary, but it is not proposed.
    roots = {k for k, (_, words, _) in raw.items() if set(words) & {"ethnic_slur", "disparagement", "obscenity", "vulgarism"}}
    for k, (_, words, links) in raw.items():
        if any(sign == ";u" and place in roots for sign, place, _ in links):
            slurs |= {w.lower() for w in words}
    known = {w for _, words, _ in raw.values() for w in words if w.islower() and "_" not in w}
    return raw, counts, known, slurs


def bases(word, known, irregular):
    """What an inflected word comes from."""
    if word in known:
        yield word
    yield from irregular.get(word, ())
    for end, others in (("ies", ("y",)), ("ied", ("y",)), ("ier", ("y",)), ("iest", ("y",)), ("ing", ("", "e")), ("in'", ("", "e")), ("ed", ("", "e")), ("es", ("", "e")), ("er", ("", "e")), ("est", ("", "e")), ("s", ("",)), ("ly", ("",)), ("'s", ("",))):
        if word.endswith(end) and len(word) > len(end) + 1:
            stem = word[: -len(end)]
            for o in others:
                if stem + o in known:
                    yield stem + o
            if len(stem) > 2 and stem[-1] == stem[-2] and stem[:-1] in known:
                yield stem[:-1]


def main():
    dictionary, folder, target = sys.argv[1:]
    ways = sounds(dictionary)
    raw, counts, known, slurs = wordnet(folder, ways)
    irregular = collections.defaultdict(list)
    for name in ("noun", "verb", "adj", "adv"):
        for row in open(os.path.join(folder, name + ".exc"), encoding="latin-1"):
            row = row.split()
            irregular[row[0]] += [w for w in row[1:] if w in known]
    order = sorted(ways, key=str.encode)
    number = {w: i for i, w in enumerate(order)}
    level = {}
    for w in order:
        best = 0
        if w in SMALL:
            best = 14
        for b in dict.fromkeys(bases(w, known, irregular)):
            n = counts[b]
            x = 1 if n == 0 else min(15, 2 + int(1.35 * math.log2(n)))
            # A form of a word is a little less usual than the word.
            best = max(best, x if b == w else max(1, x - 1 - w.endswith("'s") * 3))
        if w in slurs or any(b in slurs for b in bases(w, known, irregular)):
            best = 0
        level[w] = best
    blocks, body = [], bytearray()
    last = b""
    for i, w in enumerate(order):
        b = w.encode()
        if i % 16 == 0:
            blocks.append(len(body))
            last = b""
        same = len(os.path.commonprefix([last, b]))
        body += bytes((same, len(b) - same)) + b[same:]
        body.append(level[w] | len(ways[w]) << 4)
        for way in ways[w]:
            body += bytes((len(way),)) + way
        last = b
    kept = {}
    for k, (kind, words, links) in raw.items():
        list_ = [number[w] for w in words if w in number and w not in slurs]
        if list_:
            kept[k] = (kind, list(dict.fromkeys(list_))[:12], links)
    index = {k: i for i, k in enumerate(kept)}
    sets = bytearray()
    for kind, words, links in kept.values():
        near = []
        for sign, place, which in links:
            sort = {"!": OPPOSITE, "@": WIDER, "&": CLOSE, "^": CLOSE, "$": CLOSE}.get(sign)
            if sort is not None and place in index and len(near) < 8:
                near.append((sort, index[place]))
        words.sort(key=lambda n: -level[order[n]])
        sets += bytes((len(words) | len(near) << 4, kind))
        for n in words:
            sets += struct.pack("<I", n)[:3]
        for sort, n in near:
            sets += struct.pack("<I", n | sort << 22)[:3]
    head = b"WORDS1" + struct.pack("<IIII", len(order), len(blocks), len(kept), len(body))
    data = head + struct.pack(f"<{len(blocks)}I", *blocks) + body + sets
    open(target, "wb").write(data)
    print(len(order), "words,", sum(x > 0 for x in level.values()), "of them known,", len(kept), "sets,", len(body), "+", len(sets), "bytes")
    for w in sys.stdin.read().split() if not sys.stdin.isatty() else ():
        print(w, level.get(w))


main()
