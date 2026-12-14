<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Setting up a client

`client` takes the service's URL and the API client's credentials:

```jennifer
def c as academicai.Client init academicai.client(
    os.getEnv("ACADEMICAI_URL"),
    os.getEnv("ACADEMICAI_CLIENT_ID"),
    os.getEnv("ACADEMICAI_CLIENT_SECRET"));
```

**The URL.** Each university runs its own backend, so there is no default:
use the one your university's API documentation names. Give its root; the
deck adds `/api/v1`, and refuses a URL whose path already ends in
`/api/v<n>`. A trailing slash is dropped.

**The credentials.** An API client is set up by an administrator of the
service, who gives you its id and a secret. They go out as `X-Client-ID`
and `X-Client-Secret` on every request. A client can have two secrets at
once, so a new one can be rolled out before the old one is withdrawn: the
deck takes either. Keep them out of the source (environment variables, a
secrets store); the deck never shows the secret in an error message, and
masks it should the service echo it. A blank credential, or one with
surrounding white space or a control character, is refused by `client`.

**What the client may do** depends on its role:

| Permission | Allows |
|---|---|
| `USE_API_LLM` | `models`, `chat` |
| `USE_API_TAILORED_AI` | the above, Tailored AIs, knowledge bases, `chat` with `withTailoredAi` |
| `ACCESS_API_MONITOR_CREDIT` | `costs` (administrators only) |

A call the role does not allow fails with an `AcademicaiError` of status
403.

**Plain http.** The secret and every prompt would cross the network in
clear, so plain `http` is refused to anything but this machine
(`127.0.0.1`, `localhost`, `[::1]`) unless the client has `withPlainHttp`.

**Settings.** Every `with*` function returns a changed copy:

| Setting | Default | Change with |
|---|---|---|
| deadline of one attempt | 10 minutes | `withTimeout(c, ms)` |
| retries | 2 | `withRetries(c, n)` |
| largest reply | 32 MiB | `withMaxBytes(c, most)` |
| certificate checks | system roots | `withTls(c, tls)` |
| more headers | none | `withHeader(c, name, value)` |

The deadline is generous because a reasoning model at a high effort can
think for minutes before it answers. It applies to each attempt.

**Retries** depend on what a repeat would cost:

| Request | Retried on |
|---|---|
| `GET`, `PUT`, `DELETE` (lists, reads, `updateTailoredAi`, deletes) | 408, 429, 5xx, a network failure before the request was sent |
| `POST` (`chat`, the creates, `uploadFile`, `ingest`, connecting a knowledge base), `PATCH` through `call` | 429, a network failure before the request was sent |

A chat is billed, and a 500 from it is often a model that ran out of its
token budget, which a repeat does not cure (see [Errors](errors.md)); a
create repeated after a 5xx could leave a duplicate. A wait the service
names in `Retry-After` is honoured up to a minute; a longer one is not
waited for, and the error carries it in `retryAfterMs`.
