<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Tailored AIs and knowledge bases

A **knowledge base** holds files the service indexes for search. A
**Tailored AI** is a system prompt kept on the service, with at most one
knowledge base. A chat that names a Tailored AI (`withTailoredAi`) gets its
system prompt, and, with a knowledge base connected, passages of the files
as context and as `citations` in the reply: retrieval-augmented
generation.

Both need the API client's `USE_API_TAILORED_AI` permission. This page
follows the API reference.

## The workflow

| Step | Call | Note |
|---|---|---|
| 1 | `createKnowledgeBase(c, name)` | a name of 3 to 50 characters |
| 2 | `uploadFile(c, kbId, fileName, data)` | once per file, at most 50 MB each |
| 3 | `ingest(c, kbId)` | indexes in the background |
| 4 | `waitIngest(c, kbId, pollMs, timeoutMs)` | until `ready` or `failed` |
| 5 | `createTailoredAi(c, name, summary, systemPrompt)` | can happen during steps 1 to 4 |
| 6 | `connectKnowledgeBase(c, taiId, kbId)` | only once the knowledge base is `ready` |
| 7 | `chat` with `withTailoredAi(req, taiId)` | the reply carries `citations` |

```jennifer
def kb as academicai.KnowledgeBase init academicai.createKnowledgeBase($c, "Course notes");
for (def name in ["week1.pdf", "week2.pdf"]) {
    academicai.uploadFile($c, $kb.id, $name, fs.readBytes($name));
}
academicai.ingest($c, $kb.id);
def st as academicai.IngestStatus init academicai.waitIngest($c, $kb.id, 5000, 600000);
if ($st.state == "failed") {
    for (def e in $st.errors) {
        io.eprintf("%s: %s\n", $e.documentId, $e.errorMessage);
    }
    exit 1;
}

def ai as academicai.TailoredAi init academicai.createTailoredAi(
    $c, "Course helper", "Answers from the course notes.",
    "Answer from the course notes only, and say when they do not cover the question.");
academicai.connectKnowledgeBase($c, $ai.id, $kb.id);

def req as json.Value init academicai.withTailoredAi(academicai.newRequest("gpt-4o"), $ai.id);
$req = academicai.addUserText($req, "What does week 2 say about indexing?");
def reply as json.Value init academicai.chat($c, $req);
io.printf("%s\n", academicai.text($reply));
for (def cite in academicai.citations($reply)) {
    io.printf("[%d] %s, page %d\n", $cite.index, $cite.documentName, $cite.pageNumber);
}
```

## Files

`uploadFile` sends the file as a multipart form, its type by extension
(PDF, Word, PowerPoint, Excel, text, Markdown, CSV, HTML, JSON; anything
else as `application/octet-stream`). The service names PDF, DOC, DOCX, TXT
"and other text formats". An empty file, a name with a directory, quotes
or control characters, and a file over `MAX_FILE_BYTES` (50,000,000 bytes)
are refused before sending: the service would report the size only at
ingestion.

An upload is not searchable until the next ingestion. A deleted file
(`deleteFile`) stays in the index, and can still be cited, until the next
`ingest`.

## Ingestion

`ingest` starts indexing every new file and dropping every deleted one; one
ingestion runs per knowledge base at a time, and one without any file
fails. The knowledge base moves through `KNOWLEDGE_BASE_STATES`:

| State | Means |
|---|---|
| `created` | made, never ingested |
| `enqueued`, `preparing`, `processing` | an ingestion is under way |
| `ready` | ingested; usable in chats |
| `failed` | the ingestion failed; `IngestStatus.errors` names the files |
| `to_delete` | being deleted |

`ingestStatus` reads the state once, with `progress` from 0.0 to 1.0 (-1.0
when the service reports none). `waitIngest` polls every `pollMs` until
`ready` or `failed`, throws on `to_delete`, and throws kind `"timeout"`
after `timeoutMs`, which it keeps to: a poll is not retried and gets only
the time left, and a poll answered with 408, 429 or 5xx counts as not
ended yet. A chat with a Tailored AI whose knowledge base is not
ready fails (internal code 603); files that failed ingestion are simply
not found.

## Tailored AIs

| Field | Limit |
|---|---|
| `name` | 50 characters |
| `summary` | 100 characters |
| `systemPrompt` | 2,000 characters |

None may be blank. `updateTailoredAi` changes only the fields of its
`TailoredAiChange` that are not `""`:

```jennifer
$ai = academicai.updateTailoredAi($c, $ai.id,
    academicai.TailoredAiChange{name: "", summary: "", systemPrompt: "Answer in German."});
```

`connectKnowledgeBase` replaces the knowledge base a Tailored AI had;
`disconnectKnowledgeBase` leaves it with none, its system prompt still
applying. `deleteTailoredAi` keeps the knowledge base;
`deleteKnowledgeBase` deletes the files with it. Neither can be undone.
