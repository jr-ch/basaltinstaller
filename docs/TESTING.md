# Release test checklist

Run on a disposable Windows x64 installation before expanding the supported hardware claims. Record versions, GPU, RAM, driver, model and result. Do not use sensitive prompts.

- [ ] Clean setup as standard user, paths including spaces and separate model folder.
- [ ] Hardware check, unsupported GPU handling, insufficient disk and RAM warnings.
- [ ] Catalogue download, correct SHA-256, interruption/resume, invalid HTML and incomplete model rejection, custom/local model selection.
- [ ] Default and custom ports, occupied ports, start/stop/Ctrl+C; foreign processes remain untouched.
- [ ] Two-turn real inference, streaming, abort, context error, parameter persistence.
- [ ] Chat creation, reload, branching, search, comparison, attachments and storage warnings.
- [ ] JSON round trip, Markdown/HTML/PDF exports; statistics modes and export switch.
- [ ] Upgrade from 2.6.1 preserves configuration and chats; new UI version and About link; cache headers.
- [ ] Confirm listeners bind only to loopback and no unexpected network traffic during default local chat.
- [ ] Verify release assets against SHA256SUMS.txt; review dependencies and terms.

Current package preparation: original archives inspected, ZIP integrity, JSON parsing, JS syntax and Python syntax checked. No new Windows or real inference test was run for this publication bundle. Earlier mocked browser tests are described in README.txt. Maintainer-reported successful operation is not a substitute for this checklist.
