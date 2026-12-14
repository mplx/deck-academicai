<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Chat

A request is a `json.Value` in the API's own camelCase fields. The helpers
build the common parts; any other field is set with `json.set`.

```jennifer
def req as json.Value init academicai.newRequest("gpt-4o");
$req = academicai.withSystem($req, "Answer in one sentence.");
$req = academicai.addUserText($req, "What is retrieval-augmented generation?");
$req = json.set($req, "/maxTokens", 300);
def reply as json.Value init academicai.chat($c, $req);
io.printf("%s\n", academicai.text($reply));
```

`chat` returns the reply's `data`: `content`, `finishReason`, `usage`,
`model`, `role`, and `citations` when a Tailored AI's knowledge base was
used. The readers take it:

| Reader | Returns |
|---|---|
| `text(reply)` | the answer |
| `finishReason(reply)` | `stop`, or `length` / `MAX_TOKENS` when the model ran out of tokens |
| `usage(reply)` | `Usage`: `inputTokens`, `outputTokens`, `totalTokens` |
| `warning(reply)` | a warning the service attached, `""` for none |
| `citations(reply)` | the knowledge-base passages used (see [Tailored AIs](rag.md)) |
| `parsed(reply)` | the answer of a JSON request, decoded |

## Instructions: `withSystem`

The service has no system role: a `system` message is refused with a 400,
and only `user` and `assistant` messages are taken. `withSystem` keeps the
instructions apart in the request (its `system` field, which is never
sent), and `chat` puts them before the first user message's text, a blank
line between. When the conversation does not start with a user message,
they go out as a user message of their own. Called again, `withSystem`
replaces the text; `""` removes it.

A Tailored AI's system prompt is the service's own, kept on the service
and applied to every chat that names it (`withTailoredAi`); `withSystem`
comes on top of it.

## Conversations

The service keeps no history: every request carries the whole
conversation. Add the answer with `addReply` and the next question with
`addUserText`, then send the request again.

```jennifer
$req = academicai.addReply($req, $reply);
$req = academicai.addUserText($req, "And in German?");
$reply = academicai.chat($c, $req);
```

Each user's conversation is theirs to keep apart: the API offers no
isolation of its own. Messages are plain text; content parts such as
images are refused by the service, and by `chat` before sending.

## Reasoning effort

`withEffort` sets `reasoningEffort`, one of `EFFORTS`. Each model takes a
subset, and some none; the service refuses the rest with a 400.

```jennifer
$req = academicai.withEffort($req, "low");
```

A reasoning model's hidden reasoning counts against `maxTokens`: a small
cap starves it, and the service answers with a 500 (internal code 600 or
605). Give reasoning models at least a few hundred tokens.

## JSON answers

`withJsonOutput` asks for a JSON object (`responseFormat` `json_object`).
As with the OpenAI™ API, one of the messages (or the `withSystem` text)
must say "JSON"; `chat` refuses the request otherwise, instead of the
service's 400. `parsed`
decodes the answer, and refuses one cut off by the token limit even when
the part that arrived parses.

```jennifer
$req = academicai.withJsonOutput(academicai.newRequest("gpt-4o"));
$req = academicai.addUserText($req, "Reply in JSON with the keys city and country for Vienna.");
def answer as json.Value init academicai.parsed(academicai.chat($c, $req));
io.printf("%s\n", json.asString($answer, "/country"));
```

There is no JSON schema mode.

## Which model takes which parameter

The service passes most parameters to the model's vendor, so what a model
accepts differs. The deck does not check it, since the roster changes; the
service answers a parameter a model does not take with a 400. At the time
of writing:

| Field | Taken by |
|---|---|
| `maxTokens` | every model |
| `maxCompletionTokens`, `verbosity` | the `gpt-5*` and `gpt-6*` models |
| `responseFormat` | `gpt-4o`, `gpt-5*`, `gpt-6*` |
| `frequencyPenalty`, `presencePenalty`, `seed`, `stop` | `gpt-4o` and Mistral™ only |
| `temperature` | most models; some reasoning models only with `reasoningEffort` `none` |
| `reasoningEffort` | the reasoning models, each a subset of `EFFORTS` |
| `tailoredAiId` | every model, with the Tailored AI permission |
| `topP`, `n`, `user`, `logitBias`, `logprobs`, `tools` | no model |

`models($c)` lists the models this client may use today (see
[Models and costs](costs.md)).
