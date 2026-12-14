<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Not in this version

What the other LLM decks offer and this one does not, because the service
does not:

| Feature | The service |
|---|---|
| streaming | answers whole; there is no streaming route |
| tools | refuses a `tools` field on every model |
| images and other content parts | takes plain-text messages only |
| JSON schema output | offers `json_object` only (`withJsonOutput`) |
| embeddings | has no embeddings route |
| a system role | refuses it; `withSystem` sends the text as part of a user message |

The deck does not check which model takes which parameter: the roster and
the vendors' rules change faster than a release. [Chat](chat.md) has a
table.

The deck has no backend for `@deckyard/llm` yet, which would let one
program switch between this service and the others.
