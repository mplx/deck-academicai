<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Design

## Scope

The whole of the Academic AI API v1: the model list, chat (with RAG through
a Tailored AI), knowledge bases, Tailored AIs and the cost report, plus
`call` for an endpoint added later. It leaves out what the service does not
offer (streaming, tools, images, embeddings, schema output; see
[Not in this version](scope.md)) and does not emulate it client-side, as
an OpenAI™-compatible proxy would.

## Decisions

- **The shape of the other LLM decks.** `client` plus `with*` builders,
  requests and replies as `json.Value` in the API's own camelCase,
  `newRequest` / `addUserText` / `addReply` / `withSystem`, the readers
  `text` / `finishReason` / `usage`, one error struct, `models` and `call`.
  `Usage` keeps `@deckyard/openai`'s five fields, two of them always 0.
- **No default URL.** Each university reaches its own backend, so
  `client` takes the URL with the credentials. The three are arguments
  and the tunables builders, not an options struct: at the 0.30.0 floor a
  deck struct literal names every field.
- **`withSystem` without a system role.** The service refuses `system`
  messages. Dropping `withSystem` would break code written for the other
  decks; sending the text as a system message would fail. It is kept in
  the request's `system` field, never sent, and merged into the first user
  message at send time.
- **`chat` returns the envelope's `data`**, so the readers take what the
  other decks' readers take: one object holding the answer.
- **No per-model parameter checks.** Which model takes which field changes
  with the roster and the vendors; a table in the guide, dated, is easier
  to keep right than code. What the service refuses for every model (a
  role, content parts, an unasked-for JSON answer) is refused before
  sending.
- **Prices without a unit.** The reference says USD per token, the
  service sends them per 1,000 tokens; `inputCost` and
  `outputCost` carry the number as sent, and `costs` keeps every entry.
- **Retries by cost of repeating.** `GET`, `PUT` and `DELETE` are retried
  on 408, 429 and 5xx; a `POST` or `PATCH` only on 429 and on a failure
  before the request was sent. A chat is billed, and its 500 is often a token budget a
  repeat does not fix; a create repeated after a 5xx can leave a duplicate.
- **Upload limit at upload.** The service reports a file over 50 MB only
  at ingestion; the deck refuses it before sending, at 50,000,000 bytes.
- **Lenient where the reference is vague, strict elsewhere.** A Tailored
  AI's `knowledgeBases` entry is read as an id or an object with one; the
  cost report is read from `data` or from the top level. Every other
  reply field has one type, and another is an error.

## Errors

`AcademicaiError{kind: "academicai", message, status, code, path,
retryAfterMs}` for every failure the deck raises: a refusal before
sending (`status` 0), a refusal by the service (its status, and
`meta.error.internalErrorCode` as `code`), a reply that is not what the
API sends. A 2xx with `"success": false` is an error. When a body is not
the envelope, the message comes from an `error` string or object, a
FastAPI `detail`, a top-level `message` or plain text, an HTML page giving
only the status text. `"timeout"`, `"limit"`, `"closed"`, `"cancelled"`
and `"net"` pass on unchanged; `waitIngest` throws its own `"timeout"`.

## Security and limits

- **The secret** goes only into the `X-Client-Secret` header. It is never
  in a message, and masked if the service echoes it. Credentials with
  white space at either end or control characters are refused.
- **Plain http** only to the loopback addresses without `withPlainHttp`.
- **Ids** go into paths only as 1 to 100 letters, digits, `-` and `_`, so
  `../cost` cannot reach another endpoint; `call` refuses dot segments,
  encoded ones too.
- **Caps:** a 32 MiB reply (`withMaxBytes`), a 10-minute deadline per
  attempt (`withTimeout`), at most 10 retries, waits the service names
  honoured up to a minute.
- **Service text** in a message is cut at 500 characters, with control and
  bidi characters replaced.
- **Uploads:** no directory, quotes or control characters in a file name,
  which goes into a multipart header.

## Testing and validation

White-box overlays per topic (`jennifer test src/academicai_test.j`)
against a fake service on 127.0.0.1 that records each request: path,
headers and body. No test needs credentials.

| Fixture | Source |
|---|---|
| models, chat in RAG mode, knowledge bases, Tailored AIs, cost report | the API reference's examples |
| a chat reply, the error envelope and its codes | the service's replies |
| a FastAPI `detail` error | assumed, should a route send one |

Every rule was checked by breaking the code and watching a test fail.
Following the reference only: knowledge bases, Tailored AIs, the cost
report and citations, and a 429.

## Known limitations and open questions

- The knowledge-base, Tailored AI and cost replies, the disconnect body
  and the trailing `/` of the list and create paths follow the reference
  only.
- The service has no documented rate limit; no 429 has been seen.
- The model table in [Chat](chat.md) ages with the roster.
- No `@deckyard/llm` backend yet.

## Dependencies on the interpreter

Jennifer 0.30.0 or newer, capability `net`; the default binary
(`jennifer-tiny` has no network stack). The bundled `http` module
(`sendBytes` with `http.Options`) and `multipart` module, and `httpd` for
the tests.
