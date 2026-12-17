# Security policy

This project is in public beta. Report suspected vulnerabilities privately through GitHub private vulnerability reporting if enabled, or via the contact channel on https://www.jakobrohrbach.ch/. Do not disclose exploit details or private logs in public issues. Include affected version, reproduction steps and impact, with sensitive information removed.

The installer runs as the current Windows user. Review downloads and scripts before execution. Keep Windows, drivers and upstream dependencies supported and updated. Default listeners are loopback-only; no authentication, encryption-at-rest or public-network hardening is promised. Do not expose API or web ports to the internet. A manually configured remote API can receive conversation and attachment contents.

Known limitations: optional NVIDIA digest currently empty, upstream digest availability varies, no signed manifest verification, mutable upstream release selection for uv and Python, structural checks only for unknown models, and no formal security audit. Do not treat ZIP checksums as proof of publisher authenticity.
