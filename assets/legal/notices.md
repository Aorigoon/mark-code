# Open-Source Notices

*Mark for Android · Aorigoon · updated 14 October 2026*

Mark itself is proprietary software, Copyright (c) 2026 Aorigoon. It is built with the open-source components below. Each one stays under its own license, which is what allows Mark to use it. None of these licenses requires Mark's own source code to be published: the permissive ones (MIT, BSD, Apache, OFL) only require this notice, and the copyleft programs (PRoot, talloc, Linux packages) are separate programs that Mark ships unmodified and runs, not code compiled into the app.

## 1. AI agent engine
**OpenCode** · MIT License · Copyright (c) 2025 opencode
https://github.com/anomalyco/opencode
Downloaded at first start into Mark's Linux environment and run there.

```
MIT License

Copyright (c) 2025 opencode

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

## 2. Linux environment (separate programs, shipped unmodified)
| Component | License | Source code |
|---|---|---|
| PRoot (Termux build) | GPL-2.0 | https://github.com/termux/proot |
| libtalloc | LGPL-3.0 | https://talloc.samba.org |
| libandroid-shmem | BSD-3-Clause | https://github.com/termux/libandroid-shmem |
| Ubuntu Base root filesystem | Various free licenses (GPL, LGPL, MIT, BSD and others); each package's terms are in /usr/share/doc/<package>/copyright inside the environment | https://cdimage.ubuntu.com/ubuntu-base/ · https://launchpad.net/ubuntu |

These programs run as separate processes. Their licenses give you the right to get their complete source code: use the links above, or write to **contact@aorigoon.com** within three years of receiving Mark and we will send you the exact source of the versions included, for no more than the cost of providing it.

## 3. App framework and libraries
Mark is built with **Flutter** and **Dart** (BSD-3-Clause, Copyright 2014 The Flutter Authors / the Dart project authors) and these packages:

| Package | License | Copyright |
|---|---|---|
| xterm | MIT | (c) 2020 xuty |
| flutter_pty | MIT | (c) 2022 xuty |
| webview_flutter | BSD-3-Clause | 2013 The Flutter Authors |
| url_launcher | BSD-3-Clause | 2013 The Flutter Authors |
| path_provider | BSD-3-Clause | 2013 The Flutter Authors |
| shared_preferences | BSD-3-Clause | 2013 The Flutter Authors |
| image_picker | BSD-3-Clause | 2013 The Flutter Authors |
| flutter_markdown_plus | BSD-3-Clause | 2013 The Flutter Authors |
| http | BSD-3-Clause | 2014 the Dart project authors |
| share_plus | BSD-3-Clause | 2017 the Flutter project authors |
| flutter_secure_storage | BSD-3-Clause | 2017 German Saprykin |
| open_filex | BSD-3-Clause | 2018 crazecoder |
| speech_to_text | BSD-2-Clause | (c) 2019 Corner Software Development Corp. |
| wakelock_plus | BSD-2-Clause | (c) 2020-2023 creativecreatorormaybenot |
| cached_network_image | MIT | (c) 2018 Rene Floor |
| file_picker | MIT | (c) 2018 Miguel Ruivo |
| flutter_foreground_task | MIT | (c) 2021 Dev-hwang |
| permission_handler | MIT | (c) 2018 Baseflow |

These packages also use smaller libraries of their own (from the Dart, Flutter and AndroidX projects, under BSD, MIT and Apache-2.0 licenses). The full license text of every one of them, including Flutter's engine components, is bundled inside the app package by Flutter (the NOTICES file in the APK's assets).

## 4. Fonts and art
| Item | License | Copyright |
|---|---|---|
| Schibsted Grotesk font | SIL Open Font License, Version 1.1 (https://openfontlicense.org) | 2023 The Schibsted-Grotesk Project Authors |
| Geist font | SIL Open Font License 1.1 | 2024 The Geist Project Authors |

- **Fluent Emoji** (pet stickers in onboarding) by Microsoft, MIT License. Copyright (c) Microsoft Corporation. https://github.com/microsoft/fluentui-emoji

## 5. License texts

**MIT License.** Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

**BSD 3-Clause License.** Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met: (1) Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer. (2) Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution. (3) Neither the name of the copyright holder nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission. THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

**BSD 2-Clause License.** The same as the BSD 3-Clause License above, without condition (3).

**Apache License 2.0.** https://www.apache.org/licenses/LICENSE-2.0

**SIL Open Font License 1.1.** https://openfontlicense.org — the fonts may be bundled with software but not sold on their own.

**GNU GPL 2.0** https://www.gnu.org/licenses/old-licenses/gpl-2.0.html · **GNU LGPL 3.0** https://www.gnu.org/licenses/lgpl-3.0.html

Questions: contact@aorigoon.com
