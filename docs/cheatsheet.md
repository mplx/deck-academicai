<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# academicai cheatsheet

Every export of `@mplx/academicai`. Guides are listed in
[the introduction](index.md).

```jennifer
import "@mplx/academicai/" as academicai;
```

A failure throws `AcademicaiError` (kind `"academicai"`) with the HTTP
`status` (0 when no service answered), the error `code` the service sent,
the request's `path` and the `retryAfterMs` it asked for; a reply over the
cap is kind `"limit"`, a deadline that passed kind `"timeout"`, a
connection closed mid-reply kind `"closed"`, a cancelled task kind
`"cancelled"`, a network failure kind `"net"` (a `net.NetError`, passed on
as it is). A `c` argument is a `Client`; a `body` is a `json.Value` in the
API's own fields.

## Constants

| Constant | Value | Meaning |
|---|---|---|
| `API_PREFIX` | `"/api/v1"` | the path every endpoint hangs below |
| `DEFAULT_TIMEOUT_MS` | `600000` | the deadline of one attempt |
| `DEFAULT_RETRIES` | `2` | retries of a failed attempt (see `withRetries`) |
| `DEFAULT_MAX_BYTES` | `33554432` | the largest reply read |
| `ROLES` | `["user", "assistant"]` | the roles a message may have (the service has no system role) |
| `EFFORTS` | `["none", "minimal", "low", "medium", "high", "xhigh", "max"]` | the `reasoningEffort` levels; each model takes a subset |
| `MAX_FILE_BYTES` | `50000000` | the largest file `uploadFile` sends (the service's 50 MB) |
| `KNOWLEDGE_BASE_STATES` | `["created", "enqueued", "preparing", "processing", "ready", "failed", "to_delete"]` | the states a knowledge base passes through |
| `MAX_NAME_CHARS` | `50` | the longest Tailored AI name |
| `MAX_SUMMARY_CHARS` | `100` | the longest Tailored AI summary |
| `MAX_PROMPT_CHARS` | `2000` | the longest Tailored AI system prompt |

## The client

| Function | Returns | Does |
|---|---|---|
| `client(baseUrl, clientId, clientSecret)` | `Client` | a client for the service at `baseUrl` (its root, without `/api/v1`); the credentials go out as `X-Client-ID` and `X-Client-Secret` |
| `withHeader(c, name, value)` | `Client` | send one more header (a name given again, in any case, replaces it); the client's own are refused |
| `withPlainHttp(c)` | `Client` | allow plain http to another machine |
| `withTls(c, tls)` | `Client` | certificate options (`caCert`, `skipVerify`) |
| `withTimeout(c, ms)` | `Client` | the deadline of one attempt, 1000 to 86400000 ms |
| `withRetries(c, n)` | `Client` | retries, 0 to 10: on 429; on 408 and 5xx for `GET`, `PUT` and `DELETE` (never a `POST` or `PATCH`: a chat is billed, a create may have happened); on a network failure before the request was sent |
| `withMaxBytes(c, most)` | `Client` | the largest reply, 65536 to 1073741824 bytes |
| `models(c)` | `list of Model` | the models the service offers this client |
| `call(c, method, path, body)` | `json.Value` | any other request below `/api/v1`, the reply whole; `body` JSON `null` for none |

## Chat

| Function | Returns | Does |
|---|---|---|
| `newRequest(model)` | `json.Value` | `{"model": model, "messages": []}`; more fields with `json.set` (`maxTokens`, `temperature`, ...) |
| `addMessage(request, role, content)` | `json.Value` | one more message, role `user` or `assistant` |
| `addUserText(request, text)` | `json.Value` | one more user message |
| `addReply(request, reply)` | `json.Value` | the reply's answer as the assistant's turn |
| `withSystem(request, text)` | `json.Value` | instructions, sent before the first user message's text (the service has no system role); `""` removes them, white space only is refused |
| `withTailoredAi(request, id)` | `json.Value` | ground the chat in a Tailored AI (`tailoredAiId`): its system prompt, and citations from its knowledge base |
| `withEffort(request, level)` | `json.Value` | `reasoningEffort`, one of `EFFORTS` |
| `withJsonOutput(request)` | `json.Value` | ask for a JSON object (`responseFormat` `json_object`); a message or the `withSystem` text must say "JSON" |
| `chat(c, request)` | `json.Value` | send it; the reply's `data` (`content`, `finishReason`, `usage`, `citations`) |
| `text(reply)` | `string` | the answer |
| `finishReason(reply)` | `string` | why the model stopped: `stop`, `length`, `MAX_TOKENS` |
| `warning(reply)` | `string` | a warning the service attached, `""` for none |
| `usage(reply)` | `Usage` | the tokens used |
| `citations(reply)` | `list of Citation` | the knowledge-base passages the answer drew on |
| `parsed(reply)` | `json.Value` | the JSON answer of a `withJsonOutput` request, decoded; refused when cut off |

## Knowledge bases

Needs the API client's Tailored AI permission. A file is searchable only
after an ingestion: upload, `ingest`, `waitIngest`, then connect the
knowledge base to a Tailored AI.

| Function | Returns | Does |
|---|---|---|
| `knowledgeBases(c)` | `list of KnowledgeBase` | the client's knowledge bases, with their files |
| `createKnowledgeBase(c, name)` | `KnowledgeBase` | a new, empty one; the name 3 to 50 characters |
| `knowledgeBase(c, id)` | `KnowledgeBase` | one, with its files |
| `uploadFile(c, knowledgeBaseId, fileName, data)` | `Document` | upload a file (multipart, the type by extension), at most `MAX_FILE_BYTES` |
| `deleteFile(c, knowledgeBaseId, documentId)` | `null` | delete a file; it stays searchable until the next ingestion |
| `ingest(c, knowledgeBaseId)` | `null` | start indexing new files and dropping deleted ones, in the background |
| `ingestStatus(c, knowledgeBaseId)` | `IngestStatus` | where the ingestion stands |
| `waitIngest(c, knowledgeBaseId, pollMs, timeoutMs)` | `IngestStatus` | poll until `ready` or `failed`; kind `"timeout"` past `timeoutMs`, which it keeps to |
| `deleteKnowledgeBase(c, id)` | `null` | delete it with all its files, for good |

## Tailored AIs

Needs the API client's Tailored AI permission. A chat names one with
`withTailoredAi`.

| Function | Returns | Does |
|---|---|---|
| `tailoredAis(c)` | `list of TailoredAi` | the client's Tailored AIs |
| `createTailoredAi(c, name, summary, systemPrompt)` | `TailoredAi` | a new one; none of the three blank |
| `tailoredAi(c, id)` | `TailoredAi` | one |
| `updateTailoredAi(c, id, change)` | `TailoredAi` | change the fields of `change` that are not `""` |
| `deleteTailoredAi(c, id)` | `null` | delete it for good; its knowledge base stays |
| `connectKnowledgeBase(c, tailoredAiId, knowledgeBaseId)` | `null` | answer from this knowledge base (a `ready` one), replacing the last |
| `disconnectKnowledgeBase(c, tailoredAiId)` | `null` | answer from none; the system prompt stays |

## Costs

| Function | Returns | Does |
|---|---|---|
| `costs(c, fromDate, toDate)` | `CostReport` | the costs of every user and API client the client may see, `yyyy-mm-dd` dates (`""` for no bound); needs the `ACCESS_API_MONITOR_CREDIT` permission |

## Types

### `Client`

| Field | Holds |
|---|---|
| `baseUrl as string` | the service's root URL, without a trailing slash |
| `clientId as string` | the API client's id |
| `clientSecret as string` | the API client's secret: do not print a `Client` |
| `headers as map of string to string` | more headers sent with every request |
| `tls as net.TLSOptions` | certificate checks for `https` |
| `allowPlainHttp as bool` | whether plain http to another machine is allowed |
| `timeoutMs as int` | the deadline of one attempt |
| `retries as int` | retries of a failed attempt |
| `maxBytes as int` | the largest reply read |

### `AcademicaiError`

| Field | Holds |
|---|---|
| `kind as string` | `"academicai"` |
| `message as string` | `academicai: <request>: <why>`, with `(HTTP nnn)` when the service answered |
| `status as int` | the HTTP status; 0 when no service answered or the deck refused locally |
| `code as string` | the service's error code (`meta.error.internalErrorCode`), such as `104` for bad credentials; `""` for none |
| `path as string` | the request's path, such as `/api/v1/llm/chat`; `""` when refused locally |
| `retryAfterMs as int` | the wait the service asked for; 0 for none |

### `Model`

| Field | Holds |
|---|---|
| `id as string` | the name a request's `model` takes (the API's `modelName`) |
| `contextWindow as int` | the most tokens one request may hold |
| `outputTokenLimit as int` | the most tokens one answer may have |
| `inputCost as float` | the lowest `input_tokens` price, in the service's unit |
| `outputCost as float` | the lowest `output_tokens` price |
| `costs as list of ModelCost` | every price entry, tiers and `per_tool_call` included |

### `ModelCost`

| Field | Holds |
|---|---|
| `costType as string` | `input_tokens`, `output_tokens`, `per_tool_call`, ... |
| `cost as float` | the price, in the service's unit |

### `Usage`

| Field | Holds |
|---|---|
| `inputTokens as int` | the prompt's tokens |
| `outputTokens as int` | the tokens generated |
| `totalTokens as int` | both together |
| `cachedTokens as int` | always 0: not reported (kept for `@deckyard/openai`'s shape) |
| `reasoningTokens as int` | always 0: not reported |

### `Citation`

| Field | Holds |
|---|---|
| `index as int` | the number the answer refers to it by |
| `sourceType as string` | such as `document` |
| `documentId as string` | the document's id |
| `documentName as string` | its file name |
| `knowledgeBaseId as string` | its knowledge base |
| `pageContent as string` | the passage |
| `pageNumber as int` | its page, 0 when not given |

### `KnowledgeBase`

| Field | Holds |
|---|---|
| `id as string` | its id |
| `name as string` | its name |
| `state as string` | one of `KNOWLEDGE_BASE_STATES` |
| `documents as list of Document` | its files |

### `Document`

| Field | Holds |
|---|---|
| `id as string` | the file's document id |
| `name as string` | its file name |
| `sizeBytes as int` | its size, 0 when not given |
| `pageCount as int` | its pages, 0 when not given |
| `lastUpdated as float` | when it last changed, Unix seconds |
| `indexed as bool` | whether an ingestion has indexed it |

### `IngestStatus`

| Field | Holds |
|---|---|
| `id as string` | the knowledge base's id |
| `name as string` | its name |
| `state as string` | one of `KNOWLEDGE_BASE_STATES` |
| `progress as float` | 0.0 to 1.0; -1.0 when the service reports none |
| `errors as list of IngestError` | the files that failed |

### `IngestError`

| Field | Holds |
|---|---|
| `documentId as string` | the file |
| `knowledgeBaseId as string` | its knowledge base |
| `errorMessage as string` | what went wrong |

### `TailoredAi`

| Field | Holds |
|---|---|
| `id as string` | its id |
| `name as string` | its name |
| `summary as string` | what it is for |
| `systemPrompt as string` | its instructions; `""` when a list leaves them out |
| `knowledgeBaseIds as list of string` | its knowledge base, empty for none |
| `createdAt as float` | when it was made, Unix seconds |
| `updatedAt as float` | when it last changed, Unix seconds |

### `TailoredAiChange`

| Field | Holds |
|---|---|
| `name as string` | the new name, `""` to keep it |
| `summary as string` | the new summary, `""` to keep it |
| `systemPrompt as string` | the new instructions, `""` to keep them |

### `CostReport`

| Field | Holds |
|---|---|
| `entries as list of CostEntry` | the users and API clients |
| `totalClients as int` | how many |
| `totalCost as float` | what they used together |

### `CostEntry`

| Field | Holds |
|---|---|
| `id as string` | its id |
| `name as string` | its name |
| `email as string` | its email, `""` for an API client |
| `freeCredit as float` | the credit it was given |
| `totalCost as float` | what it used in the range (0.0 when the service hides users' costs) |
| `clientType as string` | `USER` or `API_CLIENT` |
