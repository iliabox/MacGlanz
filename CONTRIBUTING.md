# Contributing to MacGlanz

## Issues and ideas

Bug reports, feature requests and ideas are welcome. You do not need to sign anything to
open an issue. Please report security problems privately, as [SECURITY.md](SECURITY.md)
describes.

## Pull requests need you to accept the CLA

A pull request is not merged until its author has accepted the
[Contributor License Agreement](CLA.md). To accept it, tick the box "I have read and accept
the CLA" in the pull request description; there is nothing else to sign. A check on the
pull request stays red until the box is ticked. The box covers its author only: if the pull
request has commits by someone else, that person writes in a comment that they accept the
CLA. This applies to code, translations, cleaning
rules, graphics and documentation.

**Why.** The code in this repository and the direct downloads are GPL-3.0-only. The App
Store imposes its own terms on what it distributes, and those do not fit with the GPL. So
the free App Store version needs other terms, which may not be the GPL, and the rights
holder, Ilia Bulychov, releases it. That is only possible while the rights holder may
license every part of the app on such terms, including the parts that other people wrote.

**What it means for you.** You keep your copyright. You also allow the rights holder to
distribute your contribution under other terms than the GPL, closed-source ones included,
as long as MacGlanz with your contribution is offered to users free of charge. Your
contribution in this repository stays available to everyone under GPL-3.0-only. If you are
not comfortable with that, please do not send a pull request; an issue that describes the
change is still useful, and you are free to keep your own fork under the GPL.

## Code that you did not write

- Accepted only under a permissive license: MIT, BSD-2-Clause, BSD-3-Clause, Apache-2.0,
  ISC or similar. Ask in an issue first if you are not sure.
- Say in the pull request where it comes from (a link to the exact source), and include
  its license text and copyright notice. Third-party components are listed in
  [NOTICE](NOTICE).
- **GPL, LGPL and AGPL code is not accepted**, and neither is code with no license. The
  rights holder cannot release it under other terms.
- The same applies to graphics, fonts, translations and cleaning rules. Do not copy from
  other cleaning tools.

## Before you open a pull request

```bash
cd macos
swift build
swift test
swiftlint lint --strict --config ../.swiftlint.yml
cd ..
scripts/check-license-headers.sh
scripts/check-offline.sh
python3 scripts/check-localization.py
```

- Warnings are errors.
- Every `*.swift`, `*.sh` and `*.py` file starts with the project's copyright and SPDX
  header; copy it from an existing file.
- New text in the app needs all 7 languages: en, uk, pt-PT, es, fr, de, it.
- The app works offline: no network code.
- Cleaning rules: see [rules/README.md](rules/README.md).

## Names and icons

A fork needs its own name, icon and bundle identifier: see
[TRADEMARKS.md](TRADEMARKS.md).
