# Web services for Symbiosis

Research of 2026-12-30. It covers what the app stores today, the single-file pack that
was built with this review, and how to add cloud backup, collaboration, a music library
and sharing on top of it. It is written for somebody who builds the server side, so it
spends its words on what is particular to a DAW and leaves ordinary web work alone.

Where a statement comes from a source, the source is linked. Where it is a judgement,
it says so.

## 1. What a song is on disk today

| Thing | Where | Form | Size |
|---|---|---|---|
| Project | `Song.symbiosis` | JSON text, whole song | kB to 320 MB (limit in `project.zig`) |
| Sounds of samplers and drums | inside the project | base64 in the JSON | most of a large project |
| Plug-in states, Pd patches, recorded voltages | inside the project | base64 or text | small |
| Sounds of audio clips, takes, DJ decks | anywhere on the disk | WAV, AIFF, FLAC, MP3 named by absolute path | the bulk |
| Collected sounds | `Song Sounds/` beside the project | copies, plus `Collected.json` (old place, new name) | the bulk |
| Earlier versions | `Song Versions/` beside the project | whole project files with a time in the name | project size times count, thinned by age |
| Last state | `~/Library/Application Support/Symbiosis/Last State.symbiosis` | one project file, rewritten every few seconds | project size |
| Presets, skins, tunings, control maps, luggage | app support and user folders | JSON text | kB |

Three properties matter for everything below.

1. **A project is one JSON text, and it is self-describing.** A server can read track
   names, tempo, devices and file references without running the app. `luggage.zig`
   already takes a single track or device out of a project file without opening it.
2. **Sound files are written once and never changed.** A recording, a frozen track, a
   separated stem and a collected copy are all new files. That makes them ideal for
   storage by content hash: the same file is uploaded once, for ever, across all songs
   and all versions.
3. **The exception is the sounds inside the project.** A drum kit in a sampler is base64
   in the JSON, so every version of the song repeats it. That is fine on a disk and
   wasteful on a server. See "Format changes worth making" in section 8.

## 2. The pack: one file for a whole song (built)

Ableton's Collect All and Save copies outside samples into the Samples folder of the
Set's Project folder ([Ableton help](https://help.ableton.com/hc/en-us/articles/5068208334226-Managing-Audio-Clips-and-Samples),
[manual](https://www.ableton.com/en/manual/managing-files-and-sets/)). The result is
still a folder, and it only stays whole if nobody moves the `.als` out of it. Symbiosis
had the same shape with Collect Sounds.

**File > Collect All and Save…** now writes `Song.symbiosispack`:

- A plain ZIP without compression (audio does not compress, and stored members can be
  read at an offset). ZIP64 is used only when a member or the file passes 4 GB. Any
  unzip tool opens it, and so can a server or a browser.
- Inside: `Manifest.json` (`{"symbiosis_pack":1,"project":"Song.symbiosis"}`), the
  project, `Song Sounds/` with every sound the song plays and `Collected.json`, and
  `Song Versions/`.
- The same folder always gives byte-for-byte the same file (sorted names, fixed dates),
  so a hash of the pack means something.
- While the song is open it lies unpacked in
  `~/Library/Application Support/Symbiosis/Packs/<name> <id>/`. Versions, recovery and
  recording work there as they always did. **Save collects anything new, saves, and
  writes the pack anew**, first beside the old one and then in its place, so the old
  file is whole until the new one is.
- If the pack was replaced from outside (a download, a friend's copy) the working
  folder follows it. If the working folder had work that never reached the file, that
  folder is kept under another name and the app says where.
- Save looks before it writes: if somebody else has written the file since it was opened,
  theirs is moved aside under another name and the app names it. That is not a merge, but
  a synced folder can no longer swallow a friend's work. The service needs the same rule
  (compare the revision, then write).
- Opening unpacks into a folder of its own, checks sizes, names and checksums, and only
  then takes the place of what was there. Damaged, cut off or oversized files are refused.
- If collecting fails halfway, for instance on a full disk, the song goes back to the
  sounds it had before.

Code: `src/app/parcel.zig`, wiring in `src/app/window.zig`, tests in `parcel.zig` and
`takes_tests.zig`.

Known limits of this first version:

- Save rewrites the whole file, so its time grows with the sounds (about a second per
  GB on an internal SSD, by judgement, not measured). Appending changed members and a
  new directory would make it constant, at the price of a file that needs compacting.
- Third-party plug-ins are not in the pack, only their state. Nothing can change that.
- macOS only so far. The Linux and Windows players still expect a `.symbiosis`.
- Paths inside a pack are written without the account: `pack:/...` for what lies in the
  pack and `~/...` for what lies under the home folder, among them plug-ins. Opening
  makes them whole again. A pack can name no plug-in inside itself and no sound under
  your home folder. Paths elsewhere, such as on a USB stick, stay as they are, and so do
  names that you typed yourself.
- Working folders that nobody opened for a month are removed, if their pack still has all
  that is in them. A folder whose pack was moved or deleted stays, for it may be the only
  copy.

**The pack is the unit the web services should speak.** Upload, download, share and
import all mean "a pack", and a server can open one with any ZIP library.

## 3. What to change in the app first (modularization)

The app has no HTTP client code today. `nearby.zig` speaks its own control protocol on
the LAN and `tablets` take over a computer, but nothing talks to the internet. Before
any service, three seams should exist in the app. None needs a server to build or test.

**3.1 A store interface.** Everything that reads or writes a song goes through
`std.Io.Dir.cwd()` with absolute paths. A small interface with two implementations
keeps the cloud out of the rest of the app:

```
Store.put(hash, bytes or file)   Store.get(hash) -> file   Store.has(hashes) -> bitmap
Store.putManifest(song, version, manifest)   Store.manifests(song) -> list
```

The first implementation is a folder on a disk (which also gives backup to an external
drive or a NAS for free). The second is HTTPS. The pack writer already walks a song's
files in a fixed order and can feed either.

**3.2 A sync thread.** Network work must never touch the audio thread and must not make
the main thread wait. `archive.zig` already has the pattern: a job thread that adds to
the versions folder, thins it and reports back, while the main thread only looks at
results. Cloud upload is the same job with a slower disk.

**3.3 An identity and a secrets place.** One signed-in account, tokens in the macOS
Keychain (Credential Manager on Windows, Secret Service on Linux), never in a project,
a pack or a preferences file. Projects and packs are shared, so nothing in them may
identify the account.

Zig's standard library has an HTTP client with TLS. Whether its TLS is good enough for
production (certificate stores on three platforms, HTTP/2, proxies) has to be tried
before relying on it. The fallback on macOS is `NSURLSession` through the Objective-C
runtime that `window.zig` already uses, which also gives background uploads that
survive the app quitting.

## 4. The services

### 4.1 Accounts

- Sign in from a desktop app with the authorization code flow and PKCE, through the
  system browser and a loopback redirect, as [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252)
  describes for native apps. Never a password field inside the app.
- For the Linux player on a box without a browser, and for hardware, the device
  authorization grant ([RFC 8628](https://www.rfc-editor.org/rfc/rfc8628)): the box
  shows a short code, the user confirms it on a phone.
- Short-lived access tokens, a refresh token in the keychain, and per-device sessions
  that the user can list and revoke on the web.

### 4.2 Backup

**Model: content-addressed blobs plus small manifests.** This is how every serious
backup tool works, and a DAW fits it unusually well because of property 2 above.

- A **blob** is one file of a song, named by the hash of its bytes (BLAKE3 or SHA-256,
  both are in Zig's standard library). Blobs are immutable and shared by all songs and
  all versions of an account.
- A **manifest** is a small JSON: song id, version time, label, parent version, and a
  list of `{path, size, hash}`. It is the pack's directory, without the bytes.
- **Backing up a version**: hash the files (cached by size and mtime, sounds never
  change), ask the server which hashes it lacks, upload only those, then post the
  manifest. After the first backup, a save usually uploads one project file.
- **Restoring** is the reverse, and the result is a pack or a working folder.

Whole-file hashing is enough for sounds. For the project JSON, which changes a little
on every save and can be large because of embedded sounds, content-defined chunking
would save more: boundaries follow the data, so an insertion does not shift every later
chunk. FastCDC is the usual choice and is about ten times faster than Rabin chunking at
nearly the same deduplication ([Xia et al., USENIX ATC 2016](https://www.usenix.org/conference/atc16/technical-sessions/presentation/xia)).
Judgement: do not build chunking first. Move the embedded sounds out of the JSON
(section 8) and whole-file hashing is enough everywhere.

**Upload path.** The client uploads straight to object storage with URLs the server
signs, so the web servers never carry audio. Large files go as multipart uploads: a
single PUT ends at 5 GiB and one failed request starts over. Resuming is not built in;
the client or server tracks which part numbers and ETags are done and asks for URLs for
the rest. Unfinished multipart uploads must be aborted or they are billed as storage
([Cloudflare R2 docs](https://developers.cloudflare.com/r2/objects/upload-objects)).
The client must send the hash and the server must verify it before it believes a blob
exists, or one bad client poisons a shared hash.

**When to back up.** After Save, in the background, with a small mark in the title bar
(up to date, uploading, offline). Never on every autosave tick: the last state changes
every few seconds. Versions that the user named with Keep a Version are kept for ever;
timed ones follow the same thinning that `archive.zig` uses locally.

**Privacy.** Unreleased music is the most sensitive thing a musician has. Offer
client-side encryption per account as an option (a key derived from a passphrase the
server never sees, blobs encrypted before hashing). It costs deduplication across
accounts and server-side features like previews, so it is a choice the user makes, with
that trade said plainly.

### 4.3 Collaboration

There are three levels, and they differ by an order of magnitude in work each.

**Level 1: turn-based, built on backup (recommended first).** A song has members. Any
member can pull the latest version and push a new one. A push names its parent version;
if somebody else pushed meanwhile the server refuses, and the app offers "keep both"
(the other's version appears in VERSIONS) rather than a merge. This is what Splice
Studio was (cloud project backup with version history and collaborators) until Splice
closed it in 2023 because it had not been a focus since 2017
([MusicRadar](https://musicradar.com/news/splice-studio-closing),
[Splice](https://splice.com/blog/studio-shutdown/)). Nobody of that size has replaced
it, so there is room. Avid's cloud collaboration is the same check-in shape, with a
small fixed number of collaborators ([Evercast overview](https://www.evercast.us/blog/remote-music-collaboration-software)).

What makes it good rather than merely present:

- **Missing things are said, not hidden.** The app already says which plug-ins and
  sounds a song lacks on this computer (`Collect.absent`). On push, the server can
  record which plug-ins a version uses, and the web page can show a collaborator what
  they would be missing before they download.
- **Freeze before sending.** A track with a plug-in the other side lacks can travel
  frozen (`freeze.zig`), sound and all, and thaw again where the plug-in exists.
- **Comments on the timeline**, by beat, stored on the server and drawn in the app.

**Level 2: track-level merge.** Two people worked on different tracks of the same
parent version. Because a project is JSON with a list of tracks, and `luggage.zig` and
`compare.zig` already move and compare single tracks between versions of a song, a
three-way merge at the granularity of a track is realistic: take tracks changed only on
one side, and ask about tracks changed on both. This needs stable ids on tracks, clips
and devices in the project format (check which exist today before designing it).

**Level 3: live editing in one session.** Browser DAWs offer it (BandLab's live mode,
Soundtrap, Soundation), and reviewers describe their approach as shared-document
editing rather than low-latency audio ([SoundBridge](https://soundbridge.io/cloud-based-daw-your-2026-collaboration-guide),
[MusicRadar](https://musicradar.com/music-tech/daws/how-online-daws-are-ushering-in-a-new-era-for-music-making)).
No primary source says how any of them merges edits, so nothing here should be copied
from hearsay. For Symbiosis it would mean turning every edit into an operation that can
be sent, ordered and replayed. The undo history (`history.zig`) is the natural place,
but today it is not a list of operations a second machine could apply. Judgement: a
large rewrite, not for the first year.

Playing together in time is a separate matter and partly there: the LAN clock in
`nearby.zig` syncs machines in one room. Over the internet the latency of the network
decides, and no service of ours can remove it.

### 4.4 Music library

The user's finished music and its sources, on the web:

- Every backed-up song with its versions, tempo, key, length, track list and devices,
  all read from the project JSON on the server. No audio engine is needed for that.
- **Previews.** A server cannot render a song (plug-ins, and the engine is the app). So
  the app uploads a preview when it backs up: a low-bitrate render of the mix and a
  peak file for a waveform. Export already exists; the preview is a small export.
- Exports (masters, stems) as first-class items next to the song they came from, with
  the version they were rendered from.
- Search by name, tempo, key, device, tag, and "songs that use this sample" (free, by
  blob hash).

### 4.5 Sharing

Everything shareable is already a small self-describing file, which is the hard part
done:

| Thing | Today | As a shared item |
|---|---|---|
| Device preset | JSON via `luggage.zig` (`symbiosis_preset`) | the same file |
| Rack patch, own devices (proteins), Pd patch | inside a project or preset | preset file |
| Sample bank / drum kit | sampler state with base64 sounds | a pack with one device |
| Session with mappings | project + control surface map | a pack |
| Skin, tuning, control surface | JSON / `.scl` | the same file |

- One item type on the server: **a pack or a single JSON, with a manifest that says
  what kind it is**, a title, tags, a licence, and a preview.
- Links are private by default, unlisted on request, public on request. Public items
  need reporting and takedown from the first day.
- **Licences and samples.** A shared kit made from somebody else's sample pack is the
  obvious legal problem. Require a licence choice on publishing, keep the uploader's
  statement, and plan a notice-and-takedown process before opening public sharing.
- **Opening a shared item must be safe.** A Pd patch or an own device is a program. The
  app already islands and tests proteins; shared ones must go through the same door,
  and a shared pack must never be able to write outside its working folder (the unpack
  code refuses names that lead out of it).
- The app is AGPL-3.0. That binds the app's code. A separate server that only stores
  files is not a derived work of it, but taking app code into the server would bring
  the licence along. Decide this on purpose, with advice if money is involved.

## 5. A first API

Judgement, to be argued with. Plain HTTPS and JSON, versioned under `/v1`.

```
POST /v1/blobs/missing            {hashes:[...]}            -> {missing:[...]}
POST /v1/blobs/{hash}/upload      {size}                    -> {url} or {uploadId, partSize}
POST /v1/blobs/{hash}/parts       {uploadId, numbers:[...]} -> {urls:[...]}
POST /v1/blobs/{hash}/complete    {uploadId, etags:[...]}   -> 204 after the hash is verified
GET  /v1/blobs/{hash}                                       -> redirect to a signed URL

POST /v1/songs                    {title}                   -> {id}
GET  /v1/songs/{id}/versions                                -> [{id, time, label, parent, by}]
POST /v1/songs/{id}/versions      manifest, If-Match: parent -> 201, or 409 with the head
GET  /v1/songs/{id}/versions/{v}                            -> manifest
POST /v1/songs/{id}/members       {email, role}
GET  /v1/songs/{id}/comments      POST the same             {beat, text}

POST /v1/items                    {kind, title, tags, licence, manifest} -> {id, link}
GET  /v1/items?kind=&q=&tag=
```

Tables: `accounts`, `devices`, `blobs(hash, size, verified_at)`, `account_blobs` (who
may read which hash, and the basis of quota), `songs`, `members`, `versions(manifest)`,
`comments`, `items`. Deleting is reference counting on `account_blobs`, with a delay
before the bytes go.

## 6. Storage and cost

One minute of 48 kHz 24-bit stereo is about 17 MB; of 32-bit float, 23 MB. A song with
an hour of recorded takes is 1 to 1.5 GB. An active user plausibly holds 20 to 100 GB.

Egress decides the bill for a service whose users download their own large files and
share them. Cloudflare R2 charges for storage and operations and nothing for egress;
reported prices are $0.015 per GB-month, $4.50 per million writes and $0.36 per million
reads, with a rise announced for 2027, so check the current page before planning
([pricing summary](https://upstash.com/kb/cloudflare-r2-pricing-in-2026-storage-operations-and-real-monthly-bills),
[Cloudflare R2](https://www.cloudflare.com/developer-platform/products/r2/)). At that
price 50 GB costs about $0.75 a month to hold. Its presigned URLs work only on the S3
API domain, support GET, HEAD, PUT and DELETE, and need a CORS rule for browser uploads
([R2 docs](https://developers.cloudflare.com/r2/objects/upload-objects)). Any
S3-compatible store fits the design, so the choice can change later.

Deduplication by hash is worth the most on shared sample packs (thousands of users,
one copy) and on versions (hundreds of versions, one copy of each sound).

## 7. What can go wrong

- **A half-uploaded version that looks complete.** The manifest is posted last, and the
  server refuses it while any blob it names is missing.
- **Two computers, one account, same song.** The same parent check as for two people.
- **A user's disk is the only copy of a sound the server thinks it has.** Verify hashes
  server-side on completion, and re-verify a sample of blobs over time.
- **Quota surprise.** Versions are cheap because of deduplication, but say what counts.
- **The service closes.** Splice Studio did. Everything a user has must be downloadable
  as packs that open without any server, which the format already guarantees.

## 8. Format changes worth making before the server exists

1. **Sounds of samplers and drums out of the JSON, into files of the pack**, named by
   hash. Projects shrink from hundreds of MB to kB, versions stop repeating kits, and
   backup needs no chunking. A plain `.symbiosis` outside a pack could keep the base64
   form, so nothing old breaks.
2. **Stable ids** for tracks, clips and devices, if they are not there, for comments
   and for merging.
3. **Relative paths inside a pack** (done). `pack:/` in the file, whole paths in the
   working folder.
4. **Append on save** for packs, once large sessions make the rewrite felt.

## 9. Order of work

1. Pack (done). Use it by hand for a while; it is also the manual backup.
2. Store interface with the folder implementation: backup to a second disk, with
   hashes and manifests. This proves the whole client side without a server.
3. Accounts, blob upload, manifests: cloud backup and restore.
4. Web library with previews.
5. Members, parent check, comments: turn-based collaboration.
6. Sharing of presets and packs by link; public catalogue after the takedown process
   exists.
7. Track-level merge. Live editing only if the first six have users who ask for it.

## 10. Open questions for the owner

- Is the server open source too, and under which licence?
- Client-side encryption: optional, default, or not at all?
- Free quota and what a paid plan holds.
- Which identity providers besides email.
- Whether shared items may contain own devices and Pd patches from the first day.

## Sources

- [Ableton: Managing Audio Clips and Samples](https://help.ableton.com/hc/en-us/articles/5068208334226-Managing-Audio-Clips-and-Samples)
- [Ableton manual: Managing Files and Sets](https://www.ableton.com/en/manual/managing-files-and-sets/)
- [Splice: letter on the Studio shutdown](https://splice.com/blog/studio-shutdown/)
- [MusicRadar: Splice Studio closing](https://musicradar.com/news/splice-studio-closing)
- [Cloudflare R2: upload objects](https://developers.cloudflare.com/r2/objects/upload-objects)
- [Cloudflare R2 product page](https://www.cloudflare.com/developer-platform/products/r2/)
- [Upstash: Cloudflare R2 pricing in 2026](https://upstash.com/kb/cloudflare-r2-pricing-in-2026-storage-operations-and-real-monthly-bills)
- [Xia et al.: FastCDC, USENIX ATC 2016](https://www.usenix.org/conference/atc16/technical-sessions/presentation/xia)
- [RFC 8628: OAuth 2.0 Device Authorization Grant](https://www.rfc-editor.org/rfc/rfc8628)
- [RFC 8252: OAuth 2.0 for Native Apps](https://www.rfc-editor.org/rfc/rfc8252) (cited from knowledge of the document, not re-read for this review)
- [SoundBridge: cloud-based DAWs](https://soundbridge.io/cloud-based-daw-your-2026-collaboration-guide) (a vendor's overview)
- [MusicRadar: online DAWs](https://musicradar.com/music-tech/daws/how-online-daws-are-ushering-in-a-new-era-for-music-making)
- [Evercast: remote music collaboration software](https://www.evercast.us/blog/remote-music-collaboration-software)
