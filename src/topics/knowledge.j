# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - knowledge bases: creating them, uploading and deleting
# files, ingesting, and waiting for the ingestion. Spliced into academicai.j
# via include.

/** The largest file `uploadFile` sends: 50 MB, the service's limit. */
export def const MAX_FILE_BYTES as int init 50000000;

/** The states a knowledge base passes through, as the API reference lists them. */
export def const KNOWLEDGE_BASE_STATES as list of string init [
    "created",
    "enqueued",
    "preparing",
    "processing",
    "ready",
    "failed",
    "to_delete"
];

# a file's type by its extension, for the upload's Content-Type
def const FILE_TYPES as map of string to string init {
    ".pdf": "application/pdf",
    ".txt": "text/plain",
    ".md": "text/markdown",
    ".csv": "text/csv",
    ".html": "text/html",
    ".htm": "text/html",
    ".json": "application/json",
    ".doc": "application/msword",
    ".docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    ".pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
};

/**
 * A file in a knowledge base.
 *
 * @field id {string} the document's id
 * @field name {string} its file name
 * @field sizeBytes {int} its size; 0 when the service does not say
 * @field pageCount {int} its pages; 0 when the service does not say
 * @field lastUpdated {float} when it last changed, Unix seconds; 0.0 when the service does not say
 * @field indexed {bool} whether an ingestion has indexed it, so chats can find it
 */
export def struct Document {
    id as string,
    name as string,
    sizeBytes as int,
    pageCount as int,
    lastUpdated as float,
    indexed as bool
};

/**
 * A knowledge base: files a Tailored AI answers from.
 *
 * @field id {string} its id
 * @field name {string} its name
 * @field state {string} where its ingestion stands, one of `KNOWLEDGE_BASE_STATES`
 * @field documents {list of Document} its files; empty when the reply lists none
 */
export def struct KnowledgeBase {
    id as string,
    name as string,
    state as string,
    documents as list of Document
};

/**
 * A file an ingestion could not index.
 *
 * @field documentId {string} the file's id
 * @field knowledgeBaseId {string} its knowledge base
 * @field errorMessage {string} what went wrong
 */
export def struct IngestError {
    documentId as string,
    knowledgeBaseId as string,
    errorMessage as string
};

/**
 * Where a knowledge base's ingestion stands.
 *
 * @field id {string} the knowledge base's id
 * @field name {string} its name
 * @field state {string} one of `KNOWLEDGE_BASE_STATES`
 * @field progress {float} how far the ingestion is, 0.0 to 1.0; -1.0 when the service reports none
 * @field errors {list of IngestError} the files that failed
 */
export def struct IngestStatus {
    id as string,
    name as string,
    state as string,
    progress as float,
    errors as list of IngestError
};

/**
 * A document entry of a reply.
 *
 * @param v {json.Value} the reply
 * @param at {string} the pointer to the entry
 * @param what {string} the request, for messages
 * @return {Document} the document
 */
func documentOf(v as json.Value, at as string, what as string) {
    if (json.typeOf($v, $at) != "map") {
        fail($what + ": the reply's " + shown($at) + " is not an object");
    }
    def d as Document init Document{
        id: textAt($v, $at + "/id", $what),
        name: textAt($v, $at + "/name", $what),
        sizeBytes: intAt($v, $at + "/sizeBytes", $what),
        pageCount: intAt($v, $at + "/pageCount", $what),
        lastUpdated: floatAt($v, $at + "/lastUpdated", $what),
        indexed: boolAt($v, $at + "/indexed", $what)
    };
    if ($d.id == "") {
        fail($what + ": the reply's document at " + shown($at) + " has no id");
    }
    return $d;
}

/**
 * A knowledge-base entry of a reply.
 *
 * @param v {json.Value} the reply
 * @param at {string} the pointer to the entry
 * @param what {string} the request, for messages
 * @return {KnowledgeBase} the knowledge base
 */
func knowledgeBaseOf(v as json.Value, at as string, what as string) {
    if (json.typeOf($v, $at) != "map") {
        fail($what + ": the reply's " + shown($at) + " is not an object");
    }
    def kb as KnowledgeBase init KnowledgeBase{
        id: textAt($v, $at + "/id", $what),
        name: textAt($v, $at + "/name", $what),
        state: textAt($v, $at + "/state", $what),
        documents: []
    };
    if ($kb.id == "") {
        fail($what + ": the reply's knowledge base at " + shown($at) + " has no id");
    }
    def docs as string init $at + "/documents";
    def t as string init json.typeOf($v, $docs);
    if ($t != "missing" and $t != "null") {
        for (def i in 0..listAt($v, $docs, $what)) {
            $kb.documents[] = documentOf($v, $docs + "/" + convert.toString($i), $what);
        }
    }
    return $kb;
}

/**
 * The client's knowledge bases (`GET /api/v1/knowledge-base/`), those
 * marked for deletion left out. Needs the Tailored AI permission.
 *
 * @param c {Client} the client
 * @return {list of KnowledgeBase} the knowledge bases, with their files
 * @throws {AcademicaiError} when the service refuses or sends something else
 */
export func knowledgeBases(c as Client) as list of KnowledgeBase {
    def what as string init "knowledgeBases";
    def data as json.Value init dataOf(
        send($c, "GET", "/knowledge-base/", noBody(), $what, true),
        $what);
    def out as list of KnowledgeBase init [];
    for (def i in 0..listAt($data, "", $what)) {
        $out[] = knowledgeBaseOf($data, "/" + convert.toString($i), $what);
    }
    return $out;
}

/**
 * Create an empty knowledge base (`POST /api/v1/knowledge-base/`). Upload
 * files to it, then `ingest` it.
 *
 * @param c {Client} the client
 * @param name {string} its name, 3 to 50 characters, any Unicode, not only white space
 * @return {KnowledgeBase} the new knowledge base, in state `created`
 * @throws {AcademicaiError} when the name is out of range or the service refuses
 * @example
 *   def kb as academicai.KnowledgeBase init academicai.createKnowledgeBase($c, "Course notes");
 */
export func createKnowledgeBase(c as Client, name as string) as KnowledgeBase {
    if (len($name) < 3 or len($name) > 50) {
        fail(io.sprintf("createKnowledgeBase: a name is 3 to 50 characters, got %d", len($name)));
    }
    if (strings.trim($name) == "") {
        fail("createKnowledgeBase: the name is blank");
    }
    def what as string init "createKnowledgeBase";
    def body as json.Value init json.set(json.map(), "/name", $name);
    def r as json.Value init send($c, "POST", "/knowledge-base/", jsonBody($body), $what, false);
    return knowledgeBaseOf(dataOf($r, $what), "", $what);
}

/**
 * One knowledge base with its files (`GET /api/v1/knowledge-base/{id}`).
 *
 * @param c {Client} the client
 * @param id {string} its id
 * @return {KnowledgeBase} the knowledge base
 * @throws {AcademicaiError} status 404 when the client has no such knowledge base
 */
export func knowledgeBase(c as Client, id as string) as KnowledgeBase {
    def what as string init "knowledgeBase " + shown($id);
    def path as string init "/knowledge-base/" + idOf($id, "a knowledge base id");
    return knowledgeBaseOf(dataOf(send($c, "GET", $path, noBody(), $what, true), $what), "", $what);
}

/**
 * Upload a file to a knowledge base (`POST .../{id}/files`, multipart).
 * It is not searchable until the next `ingest`. The `Content-Type` comes
 * from the name's extension (PDF, Word, text, Markdown, ...), else
 * `application/octet-stream`.
 *
 * @param c {Client} the client
 * @param knowledgeBaseId {string} the knowledge base
 * @param fileName {string} the file's name, without a directory: 1 to 255 characters
 * @param data {bytes} its content, at most `MAX_FILE_BYTES`
 * @return {Document} the new document: its `id` and `name`, the rest unset
 * @throws {AcademicaiError} when the name or size is refused, or the service refuses
 * @example
 *   def d as academicai.Document init academicai.uploadFile(
 *       $c, $kb.id, "notes.pdf", fs.readBytes("notes.pdf"));
 */
export func uploadFile(
    c as Client,
    knowledgeBaseId as string,
    fileName as string,
    data as bytes) as Document {
    def path as string init "/knowledge-base/" + idOf($knowledgeBaseId, "a knowledge base id") +
        "/files";
    if (strings.trim($fileName) == "" or len($fileName) > 255 or
        regex.matches('[\x00-\x1f\x7f/\\\\"]', $fileName)) {
        fail("uploadFile: a file name is 1 to 255 characters without a directory, " +
            "quotes or control characters, got " + shown($fileName));
    }
    if (len($data) == 0) {
        fail("uploadFile: " + shown($fileName) + " is empty");
    }
    if (len($data) > MAX_FILE_BYTES) {
        fail(io.sprintf(
            "uploadFile: %s is %d bytes, over the service's limit of %d",
            shown($fileName),
            len($data),
            MAX_FILE_BYTES));
    }
    def type as string init "application/octet-stream";
    def ext as string init strings.lower(path.ext($fileName));
    if (maps.has(FILE_TYPES, $ext)) {
        $type = FILE_TYPES[$ext];
    }
    def built as multipart.Built init multipart.build([
        multipart.file("file", $fileName, $type, $data)
    ]);
    def what as string init "uploadFile " + shown($fileName);
    def r as json.Value init send(
        $c,
        "POST",
        $path,
        Body{data: $built.body, contentType: $built.contentType},
        $what,
        false);
    return documentOf(dataOf($r, $what), "", $what);
}

/**
 * Delete a file from a knowledge base (`DELETE .../{id}/files/{docId}`).
 * The file stays in the search index, and in chats' citations, until the
 * next `ingest`.
 *
 * @param c {Client} the client
 * @param knowledgeBaseId {string} the knowledge base
 * @param documentId {string} the file's document id
 * @return {null} nothing
 * @throws {AcademicaiError} status 404 when there is no such file
 */
export func deleteFile(c as Client, knowledgeBaseId as string, documentId as string) as null {
    def path as string init "/knowledge-base/" + idOf($knowledgeBaseId, "a knowledge base id") +
        "/files/" + idOf($documentId, "a document id");
    send($c, "DELETE", $path, noBody(), "deleteFile " + shown($documentId), true);
}

/**
 * Start indexing a knowledge base's new files, and dropping its deleted
 * ones (`POST .../{id}/ingest`). It runs in the background: follow it with
 * `ingestStatus` or `waitIngest`. One ingestion runs per knowledge base at
 * a time; one without any file fails.
 *
 * @param c {Client} the client
 * @param knowledgeBaseId {string} the knowledge base
 * @return {null} nothing
 * @throws {AcademicaiError} when the service refuses
 */
export func ingest(c as Client, knowledgeBaseId as string) as null {
    def path as string init "/knowledge-base/" + idOf($knowledgeBaseId, "a knowledge base id") +
        "/ingest";
    send($c, "POST", $path, noBody(), "ingest " + shown($knowledgeBaseId), false);
}

/**
 * Where a knowledge base's ingestion stands (`GET .../{id}/status`).
 *
 * @param c {Client} the client
 * @param knowledgeBaseId {string} the knowledge base
 * @return {IngestStatus} the state, progress and failed files
 * @throws {AcademicaiError} status 404 when there is no such knowledge base
 */
export func ingestStatus(c as Client, knowledgeBaseId as string) as IngestStatus {
    def path as string init "/knowledge-base/" + idOf($knowledgeBaseId, "a knowledge base id") +
        "/status";
    def what as string init "ingestStatus " + shown($knowledgeBaseId);
    def data as json.Value init dataOf(send($c, "GET", $path, noBody(), $what, true), $what);
    if (json.typeOf($data) != "map") {
        fail($what + ": the reply's data is not an object");
    }
    def st as IngestStatus init IngestStatus{
        id: textAt($data, "/id", $what),
        name: textAt($data, "/name", $what),
        state: textAt($data, "/state", $what),
        progress: -1.0,
        errors: []
    };
    def pt as string init json.typeOf($data, "/progress");
    if ($pt != "missing" and $pt != "null") {
        $st.progress = floatAt($data, "/progress", $what);
    }
    if ($st.state == "") {
        fail($what + ": the reply has no state");
    }
    def et as string init json.typeOf($data, "/errors");
    if ($et != "missing" and $et != "null") {
        for (def i in 0..listAt($data, "/errors", $what)) {
            def at as string init "/errors/" + convert.toString($i);
            $st.errors[] = IngestError{
                documentId: textAt($data, $at + "/documentId", $what),
                knowledgeBaseId: textAt($data, $at + "/knowledgeBaseId", $what),
                errorMessage: textAt($data, $at + "/errorMessage", $what)
            };
        }
    }
    return $st;
}

/**
 * Poll a knowledge base until its ingestion has ended: state `ready` or
 * `failed` (check `errors`). The wait keeps to `timeoutMs`: a poll is not
 * retried and may take no longer than the time left, and a poll the
 * service answers with 408, 429 or 5xx, or that runs out of time, counts as
 * not ended yet. Past the deadline it throws kind "timeout".
 *
 * @param c {Client} the client
 * @param knowledgeBaseId {string} the knowledge base
 * @param pollMs {int} the wait between polls, 1000 to 3600000 milliseconds
 * @param timeoutMs {int} how long to wait in all, 1000 to 86400000 milliseconds
 * @return {IngestStatus} the last status, `ready` or `failed`
 * @throws {AcademicaiError} when a poll is refused otherwise (404, 403, ...) or the knowledge base
 *   is marked for deletion
 * @throws {Error} kind "timeout" when the ingestion has not ended in time
 * @example
 *   academicai.ingest($c, $kb.id);
 *   def st as academicai.IngestStatus init academicai.waitIngest($c, $kb.id, 5000, 600000);
 */
export func waitIngest(
    c as Client,
    knowledgeBaseId as string,
    pollMs as int,
    timeoutMs as int) as IngestStatus {
    checkRange($pollMs, 1000, 3600000, "the poll interval");
    checkRange($timeoutMs, 1000, 86400000, "the timeout");
    def deadline as int init time.unixMilliseconds(time.now()) + $timeoutMs;
    def poller as Client init $c;
    $poller.retries = 0;
    def state as string init "not polled";
    while (true) {
        def left as int init $deadline - time.unixMilliseconds(time.now());
        if ($left <= 0) {
            throw Error{
                kind: "timeout",
                message: io.sprintf(
                    "academicai: waitIngest: %s still %s after %d ms",
                    shown($knowledgeBaseId),
                    $state,
                    $timeoutMs)
            };
        }
        $poller.timeoutMs = math.min($c.timeoutMs, $left);
        def st as IngestStatus init pollIngest($poller, $knowledgeBaseId);
        if ($st.state == "ready" or $st.state == "failed") {
            return $st;
        }
        if ($st.state == "to_delete") {
            fail("waitIngest: knowledge base " + shown($knowledgeBaseId) +
                " is marked for deletion");
        }
        if ($st.state != "") {
            $state = $st.state;
        }
        $left = $deadline - time.unixMilliseconds(time.now());
        if ($left > 0) {
            time.sleep(time.fromMilliseconds(math.min($pollMs, $left)));
        }
    }
    return IngestStatus{id: "", name: "", state: "", progress: -1.0, errors: []};
}

/**
 * One poll of `waitIngest`: the status, or a status with no state when the
 * service answered 408, 429 or 5xx or the poll ran out of time.
 *
 * @param c {Client} the client, its deadline set to the time left
 * @param knowledgeBaseId {string} the knowledge base
 * @return {IngestStatus} the status
 */
func pollIngest(c as Client, knowledgeBaseId as string) {
    try {
        return ingestStatus($c, $knowledgeBaseId);
    } catch (e) {
        if ($e.kind == "timeout") {
            return IngestStatus{id: "", name: "", state: "", progress: -1.0, errors: []};
        }
        if ($e.kind != "academicai") {
            throw $e;
        }
        def err as AcademicaiError init $e;
        if (not retryable($err.status, true)) {
            throw $err;
        }
    }
    return IngestStatus{id: "", name: "", state: "", progress: -1.0, errors: []};
}

/**
 * Delete a knowledge base with all its files (`DELETE
 * /api/v1/knowledge-base/{id}`). The service removes it in the background;
 * it cannot be undone.
 *
 * @param c {Client} the client
 * @param id {string} its id
 * @return {null} nothing
 * @throws {AcademicaiError} status 404 when the client has no such knowledge base
 */
export func deleteKnowledgeBase(c as Client, id as string) as null {
    def path as string init "/knowledge-base/" + idOf($id, "a knowledge base id");
    send($c, "DELETE", $path, noBody(), "deleteKnowledgeBase " + shown($id), true);
}
