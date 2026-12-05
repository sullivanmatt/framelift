# Third-party notices

Framelift as a whole is licensed under AGPL-3.0-only ([LICENSE](LICENSE)). This file lists its third-party code and assets, with upstream sources and licenses. License texts are in [licenses/](licenses/).

## Third-party source code

Code from the following projects has been modified for Framelift since November 23, 2026. Release source archives list dependency revisions in `SOURCE_REVISIONS.txt`.

| Component | Upstream | License |
| --- | --- | --- |
| Veyra | [Likely7/Veyra-NRVideo](https://github.com/Likely7/Veyra-NRVideo) | GPL-3.0-only ([license](licenses/GPL-3.0-Veyra.txt)); chiaki patches retain AGPL-3.0-only with the OpenSSL exception |
| PushFPS | [DosukaSOL/PushFPS](https://github.com/DosukaSOL/PushFPS) (modified from Veyra) | GPL-3.0-or-later. Copyright (C) 2026 DosukaSOL and the PushFPS contributors. |
| P5M | [beecrepaldi-afk/P5M](https://github.com/beecrepaldi-afk/P5M) | AGPL-3.0. The chiaki-ng patches use AGPL-3.0-only with the OpenSSL exception. |

## Controller pairing models

- **PS5 Controller** by Taohid Animation, [original model](https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Framelift uses the [StonedModder adaptation](https://github.com/StonedModder/dualsense-controller/blob/f9ab38fb25d3ce5bce6f6404c5ab51f9a4ae1eac/controller/ATTRIBUTION.md), with monochrome materials.

## Linked libraries

| Component | Upstream | License |
| --- | --- | --- |
| chiaki-ng (libchiaki), based on Chiaki by Florian Märkl | https://github.com/streetpea/chiaki-ng | AGPL-3.0-only with an OpenSSL linking exception (`LicenseRef-AGPL-3.0-only-OpenSSL`) ([licenses/AGPL-3.0-only-OpenSSL-chiaki-ng.txt](licenses/AGPL-3.0-only-OpenSSL-chiaki-ng.txt)) |
| `lib/src/vl_rbsp.h` inside chiaki-ng | Part of chiaki-ng's source tree | MIT-style license, Copyright 2013 Advanced Micro Devices, Inc. (notice kept in the file) |
| nanopb | https://github.com/nanopb/nanopb, chiaki-ng submodule | zlib license ([licenses/nanopb.txt](licenses/nanopb.txt)) |
| Jerasure | https://github.com/streetpea/jerasure (fork of Jerasure 2.0), chiaki-ng submodule | BSD-3-Clause ([licenses/jerasure.txt](licenses/jerasure.txt)) |
| GF-Complete | https://github.com/streetpea/gf-complete, chiaki-ng submodule | BSD-3-Clause ([licenses/gf-complete.txt](licenses/gf-complete.txt)) |
| curl (libcurl) | https://github.com/curl/curl, chiaki-ng submodule (8.11.1-DEV) | curl license, an MIT/X derivative ([licenses/curl.txt](licenses/curl.txt)) |
| OpenSSL 3 | https://github.com/openssl/openssl, from Homebrew `openssl@3` | Apache-2.0 ([licenses/openssl.txt](licenses/openssl.txt)) |
| Opus | https://opus-codec.org/, from Homebrew `opus` | BSD-3-Clause ([licenses/opus.txt](licenses/opus.txt)) |
| json-c | https://github.com/json-c/json-c, from Homebrew `json-c` | MIT ([licenses/json-c.txt](licenses/json-c.txt)) |
| miniupnpc | https://github.com/miniupnp/miniupnp, from Homebrew `miniupnpc` | BSD-3-Clause ([licenses/miniupnpc.txt](licenses/miniupnpc.txt)) |
| libevent | https://libevent.org/, from Homebrew `libevent` | BSD-3-Clause ([licenses/libevent.txt](licenses/libevent.txt)) |
| zlib | Provided by macOS (`/usr/lib/libz`) | zlib license (system library; not redistributed) |

The license files in `licenses/` come from the installed Homebrew packages and pinned chiaki-ng submodules.

## Bundled framework

| Component | Upstream | License |
| --- | --- | --- |
| Sparkle 2.10.1 | https://github.com/sparkle-project/Sparkle, via Swift Package Manager | MIT and related permissive licenses ([licenses/sparkle.txt](licenses/sparkle.txt)) |

## Other source credits

| Component | Upstream | License |
| --- | --- | --- |
| ps5-mac-companion | https://github.com/cestercian/ps5-mac-companion | MIT, Copyright (c) 2026 Cestercian |
| dsfm | https://github.com/brc-xyz/dsfm | MIT, Copyright (c) 2026 Alexandru Bracau |
| TriggerEffectGenerator | [ExtendInput](https://github.com/Nielk1/ExtendInput), `Controller/Sony/TriggerEffectGenerator.cs` | MIT, Copyright (c) 2021–2022 John "Nielk1" Klein |
| Linux `hid-playstation.c` | https://github.com/torvalds/linux/blob/master/drivers/hid/hid-playstation.c | GPL-2.0 (reference only; no code copied) |

### MIT License

The MIT notices above use this text, with the copyright line given in the table:

```
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
