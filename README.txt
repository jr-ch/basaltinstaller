Basalt Portable Installer 2.6.2 - BETA
Windows x64 / NVIDIA Blackwell sm_120
Provided by www.jakobrohrbach.ch

QUICK START
1. Extract this ZIP to a dedicated folder. Run Check-Hardware.cmd if desired.
2. Run Setup.cmd as a normal user. Choose a writable installation folder,
   model folder, Basalt release, API and web ports (defaults 8080/8081).
   Both ports must differ. Existing listeners are shown before downloads;
   choose free ports, or keep occupied ports for a later start.
3. Confirm the paths and ports. The installer downloads Basalt, cuBLAS, uv,
   installs local Python 3.13 and locked packages, then runs basalt doctor.
   The upstream doctor may still report its own default port 8080.
4. Select a catalogue model, local file L<number>, P (full path including
   filename and .basalt), D (custom HTTPS URL), or S to skip. Known model
   filenames are checked against the current catalogue's size and SHA256.
   Older revisions with identical names may be rejected; the catalogue is
   pinned by digest, not by revision URL. No automatic file deletion.
5. Set context length; choose Y/Enter to start or N to finish. Later use
   Start.cmd and Stop.cmd in the installed folder. The web interface opens
   automatically. All listening servers bind to 127.0.0.1.

REQUIREMENTS
Windows 10 build 18362 or newer, native x64, installed NVIDIA Blackwell
compute capability 12.0 driver, 8 GB-class VRAM, 32 GB-class RAM (installer
policy), adequate free storage and internet. Actual model requirements vary.
No administrator rights needed for installation to a writable directory.

MODEL VALIDATION
Supports single-file Basalt format V2. Multipart/V3 packs are not supported
by this installer, even though Basalt 0.8.0 supports them. Downloads use
.part, source URL sidecar and curl resume. HTTPS redirects only. HTML
responses and invalid magic BASALTMF are rejected. Header version, section
count and declared file length are checked. Known models also require the
catalogue SHA256 and approximate size. Unknown models without a supplied
SHA256 receive header checks only; these are not a full integrity or trust
verification. The engine performs its own checks. A failed existing file or
partial is never silently overwritten: inspect and move it aside before retry.
Catalogue downloads have a 12-character SHA256 prefix so different revisions
can coexist. Keep the large verified file; the tiny HTML impostor is not a
model. At startup header validation is repeated, not the full SHA256 hash.
Format reference: https://github.com/jesdga95/basalt/blob/main/docs/model-file.md

CHAT
The web UI is self-contained, with no CDN assets. Completed turns remain
visible and are sent as conversation history. Cancelled/failed turns remain
visible but are not sent as history; retry from the restored prompt. A
length-limited completed response is marked and remains in history.
New Chat retains prior chats; use the selector to switch, rename or delete.
Ctrl+Enter sends a message. The composer stays at the bottom; scroll through
previous turns independently. Markdown, Delphi highlighting, code copying,
request settings, per-response benchmark JSON and optional Thinking remain.
JSON import/export and Markdown export are available. JSON contains the chat
and its metadata, including Thinking if supplied. Chats use browser localStorage
for this origin and model profile. Clearing site data, changing port, model,
installation path or browser may hide/remove saved chats. Export before making
such changes. Storage quota is limited; export long conversations. Chats are
not encrypted by the app. The context indicator reports the last API usage,
including Thinking, not an exact prediction of the next request's length.
No automatic truncation of history. Start a new chat when context fills up.
Chat defaults: Low, temperature 0.6, top_p 0.95 for catalogue models; other
models use API defaults. Seed is not fixed. Recommendations are provisional.

UPGRADE EXISTING 2.4.5 / 2.4.4
Stop the runtime first, check the listening ports and close existing servers.
Back up config.json, Welcome.txt and the current web/index.html. Copy
Installer.ps1, Runtime.ps1, sources.json, models.json and web/index.html from
this ZIP into the existing installed directory; preserve config.json and
custom Welcome.txt. Existing ports are retained. For different ports edit
apiPort/webPort in config.json while stopped (or run Setup again). Start.cmd
publishes model-defaults.json with the API port and context. V2.5.1 starts
WebServer.py (standard library only) with no-cache headers and opens a
versioned URL. Ctrl+F5 is normally unnecessary.
For new installations, extract the complete ZIP and run Setup.cmd.
The optional {{VERSION}} placeholder in Welcome.txt is replaced from
sources.json at display time; custom text is not overwritten. Old customized
welcome files with hardcoded version strings may still show old versions.

SOURCES / SECURITY
https://github.com/jesdga95/basalt/releases
https://developer.download.nvidia.com/compute/cuda/redist/libcublas/windows-x86_64/
https://github.com/astral-sh/uv/releases
https://github.com/astral-sh/python-build-standalone/releases
https://huggingface.co/florian862-art/Qwen4-35B-A3B-STQ-Basalt
No third-party binaries included. Review all third-party licences and source
code. Basalt archive digest used where provided; NVIDIA hash is optional in
sources.json; signed release manifest verification not implemented. uv is
currently selected from latest release; exact versions may change. Stop only
owns the installation's job group and offers cleanup of matching Python
listeners after confirmation. Foreign processes are never killed automatically.
Parallel installs with different ports can compete for GPU/RAM. The web UI
uses browser-local storage and a local API by default; changing the API field
changes the destination of prompts. The installer does not add a firewall rule.

VALIDATION STATUS
BETA: JS syntax checked; Chromium with mock fetch and simulated localStorage
verified two consecutive turns, full history on second request, configured
API port and defaults, escaped HTML, storage payload, new chat, chat switching
and JSON import. Real HTTP navigation in the test environment was blocked;
no real Basalt inference, Windows PowerShell execution, actual browser storage
quota or live port conflict test performed. Test before public release.

V2.5.1 UPDATE
Stop the installed runtime first. Copy Installer.ps1, Runtime.ps1,
WebServer.py, sources.json and web/index.html into the installed folder.
Keep config.json, models and customized Welcome.txt. Run Start.cmd.
The new HTTP cache headers were tested locally on Python; Windows startup
and orphan cleanup with the new server still require a Windows test.

V2.6.0 CHAT UPDATE
Stop the runtime and extract the update ZIP into the installation folder.
Only sources.json, README.txt and web/index.html change. Start normally.
Existing browser storage keys, chat format, configuration and runtime are unchanged.
HTML export is self-contained, offline and contains the displayed prompt, answer,
request parameters and metrics (not hidden thinking). Markdown/JSON remain available.
PDF / Drucken opens the browser print dialog; choose Save as PDF.
Search scans locally stored chat titles, prompts and answers, returning up to 100 hits.
Edit or resend a prior message creates a separate chat branch, preserving the
original; edit the prepared prompt or adjust settings and click Senden.
Response comparison selects two previously saved responses, including imported
chats or responses generated with different API endpoints/models. It does not
launch multiple models or issue parallel requests.
File attachment accepts UTF-8 text/code only, up to 256 KiB combined per request.
File contents are appended to the prompt, sent to the currently configured API,
and stored with the chat; context limits still apply. No PDF/image parsing.
V2.6.0 validation: Node syntax check and Chromium DOM test with mocked API and
storage passed: history, search, comparison, HTML export (escaped model text),
print invocation, branching, file attachment, and storage reload. Actual browser
PDF saving, real Basalt requests and Windows runtime not tested here.

V2.6.1 DISPLAY UPDATE
Choose Hidden, Compact (default) or Detailed in the chat toolbar.
The display preference is stored locally in the browser; no data is removed.
Context information, error messages and response actions remain available.
The separate export checkbox includes full metrics and request parameters in
Markdown, HTML and print/PDF; default off. JSON backup and response comparison
always retain full statistics. Update sources.json, README.txt and web/index.html.

V2.6.2 ABOUT / WEBSITE
The chat header links to https://www.jakobrohrbach.ch/ and includes an About
/ Impressum dialog identifying the independent installer and web client.
The external website opens only when clicked, in a new tab, with no referrer.
No external assets or new runtime dependencies. Update sources.json, README.txt
and web/index.html. Existing chats and preferences are unchanged.
