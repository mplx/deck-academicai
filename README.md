# @mplx/academicai

[![test](https://github.com/mplx/deck-academicai/actions/workflows/test.yml/badge.svg)](https://github.com/mplx/deck-academicai/actions/workflows/test.yml)
[![Documentation](https://img.shields.io/badge/docs-github%20pages-blue)](https://mplx.github.io/deck-academicai/)
[![release](https://img.shields.io/github/v/release/mplx/deck-academicai)](https://github.com/mplx/deck-academicai/releases/latest)

A [Jennifer](https://jennifer-lang.dev/) client for the Academic AI API,
the shared LLM service of the Austrian academic sector: chat with the
service's models, Tailored AIs that answer from a knowledge base of your
files (RAG), the knowledge bases themselves, the model list with its
prices, and the cost report. Shaped like `@deckyard/openai`,
`@deckyard/anthropic` and `@deckyard/gemini`.

**[Documentation](https://mplx.github.io/deck-academicai/)**

## Install

```sh
jvc add @mplx/academicai
```

This vendors the deck to `vendor/<scope>/academicai/`. Without `jvc`, unpack the
`src/` subtree of a release archive (`<scope>-academicai-<version>.tar.gz`) there.

## Usage

```jennifer
import "@mplx/academicai/" as academicai;

def c as academicai.Client init academicai.client(
    os.getEnv("ACADEMICAI_URL"),
    os.getEnv("ACADEMICAI_CLIENT_ID"),
    os.getEnv("ACADEMICAI_CLIENT_SECRET"));
def req as json.Value init academicai.newRequest("gpt-4o");
$req = academicai.addUserText($req, "Name three Austrian universities.");
io.printf("%s\n", academicai.text(academicai.chat($c, $req)));
```

## The same interface elsewhere

| Language | GitHub | Package | Install |
|---|---|---|---|
| Jennifer (this one) | [mplx/deck-academicai](https://github.com/mplx/deck-academicai) | [@mplx/academicai](https://registry.jennifer-lang.dev/deck/mplx/academicai) | `jvc add @mplx/academicai` |
| PHP | [mplx/php-academicai](https://github.com/mplx/php-academicai) | [mplx/academicai](https://packagist.org/packages/mplx/academicai) | `composer require mplx/academicai` |
| Python | [mplx/python-academicai](https://github.com/mplx/python-academicai) | [academicai](https://pypi.org/project/academicai/) | `pip install academicai` |

All three have the same operations, limits, retries and error messages.

## Requirements

Jennifer 0.30.0 or newer, the default binary (`jennifer-tiny` has no
network stack), capability `net`. An API client of an Academic AI service:
its URL, client id and secret, from the service's administrators. The
examples in `examples/` read them from `ACADEMICAI_URL`,
`ACADEMICAI_CLIENT_ID` and `ACADEMICAI_CLIENT_SECRET`.

## Development

```sh
tools/check-all.sh                   # the full gate, as CI runs it
jennifer test src/academicai_test.j      # the test overlay
tools/check-docs.sh                  # docs against the code
tools/pack.sh dist                   # build the release archive
```

## Licence

LGPL-3.0-only, see [LICENSE](LICENSE). Copyright (C) 2026 mplx &lt;mplx@jennifer-lang.dev&gt;.

`tools/check-headers.sh` checks every source file's SPDX header against
`deck.toml`.
