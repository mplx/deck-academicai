<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Errors

Every failure the deck raises itself is an `AcademicaiError` (kind
`"academicai"`); its message starts `academicai: ` and names the request.

| Field | Holds |
|---|---|
| `status` | the HTTP status; 0 when no service answered or the deck refused before sending |
| `code` | the service's internal error code: `meta.error.internalErrorCode`, else a top-level `code` or `errorCode`, else `error.code`; `""` when none |
| `path` | the request's path, such as `/api/v1/llm/chat` |
| `retryAfterMs` | a wait the service asked for, 0 when none |

A reply with `"success": false` is an error even when its status is 200.
The service sends its error in the same envelope as a result, the code in
`meta.error`. The codes known so far, and the one the reference names:

| Status | Code | Means |
|---|---|---|
| 401 | 104 | missing or wrong credentials |
| 400 | 400 | an unknown model |
| 400 | 404 | a validation error: a field missing, a role other than `user` or `assistant` |
| 400 | | a parameter the model does not take (often only "An error occurred") |
| 403 | | the client's role lacks the permission |
| 404 | | no such knowledge base, file or Tailored AI for this client |
| 500 | 600, 605 | a reasoning model's token budget ran out: raise `maxTokens` |
| | 603 | the Tailored AI's knowledge base is not ready (reference) |

The kinds every library shares pass on unchanged:

| Kind | When |
|---|---|
| `"timeout"` | no reply within the client's deadline, or `waitIngest` past its own |
| `"limit"` | a reply over the client's cap (`withMaxBytes`) |
| `"closed"` | the service closed the connection in the middle of a reply |
| `"net"` | a `net.NetError`: the service cannot be reached |
| `"cancelled"` | the task running the request was cancelled |

A chat that timed out may still have been carried out, and billed.

```jennifer
try {
    io.printf("%s\n", academicai.text(academicai.chat($c, $req)));
} catch (e) {
    if ($e.kind == "academicai") {
        def err as academicai.AcademicaiError init $e;
        if ($err.status == 500 and ($err.code == "600" or $err.code == "605")) {
            io.eprintf("the model needs a larger maxTokens\n");
        } else {
            io.eprintf("%s\n", $err.message);
        }
    } elseif ($e.kind == "timeout" or $e.kind == "net") {
        io.eprintf("the service did not answer: %s\n", $e.message);
    } else {
        throw $e;
    }
}
```

Which failures are retried, and how often, is in
[Setting up a client](client.md).
