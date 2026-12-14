# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - white-box tests for the knowledge-base topic. Spliced into
# academicai_test.j via include.

/**
 * Run a call that must be refused before anything is sent, and return the
 * message.
 *
 * @param name {string} the function, called with `args`
 * @param args {list of string} its string arguments after the client
 * @return {string} the error's message
 */
func refusedLocally(name as string, args as list of string) {
    def c as Client init client("https://a.org", ID, SECRET);
    try {
        match ($name) {
            when "createKnowledgeBase" { createKnowledgeBase($c, $args[0]); }
            when "knowledgeBase" { knowledgeBase($c, $args[0]); }
            when "deleteFile" { deleteFile($c, $args[0], $args[1]); }
            when "ingest" { ingest($c, $args[0]); }
            when "uploadFile" {
                uploadFile($c, $args[0], $args[1], encoding.encode("utf-8", $args[2]));
            }
            else { missed("no such case " + $name); }
        }
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 0);
        return $err.message;
    }
    missed($name);
    return "";
}

func testKnowledgeBasesListsThemWithTheirFiles() {
    def f as Fake init startFake({"GET /api/v1/knowledge-base/": answer(200, KB_LIST)});
    def kbs as list of KnowledgeBase init knowledgeBases(fakeClient($f));
    stopFake($f);
    testing.assertEqual(len($kbs), 2);
    testing.assertEqual($kbs[0].id, "kb-uuid-1");
    testing.assertEqual($kbs[0].name, "Product Documentation");
    testing.assertEqual($kbs[0].state, "ready");
    testing.assertEqual($kbs[1].state, "processing");
    testing.assertEqual(len($kbs[1].documents), 0);
}

func testCreateKnowledgeBaseSendsTheName() {
    def f as Fake init startFake({"POST /api/v1/knowledge-base/": answer(201, KB_CREATED)});
    def kb as KnowledgeBase init createKnowledgeBase(fakeClient($f), "Kurs Ü");
    def seen as list of string init stopFake($f);
    testing.assertEqual($kb.id, "new-kb-uuid");
    testing.assertEqual($kb.state, "created");
    testing.assertEqual(rawBodyOf($seen[0]), '{"name":"Kurs Ü"}');
}

func testCreateKnowledgeBaseChecksTheNamesLength() {
    testing.assertContains(
        refusedLocally("createKnowledgeBase", ["ab"]),
        "3 to 50 characters, got 2");
    testing.assertContains(
        refusedLocally("createKnowledgeBase", [strings.replicate("ä", 51)]),
        "got 51");
    def f as Fake init startFake({"POST /api/v1/knowledge-base/": answer(201, KB_CREATED)});
    createKnowledgeBase(fakeClient($f), strings.replicate("ä", 50));
    createKnowledgeBase(fakeClient($f), "abc");
    testing.assertEqual(len(stopFake($f)), 2);
}

func testKnowledgeBaseReadsItsDocuments() {
    def f as Fake init startFake({"GET /api/v1/knowledge-base/kb-uuid-1": answer(200, KB_ONE)});
    def kb as KnowledgeBase init knowledgeBase(fakeClient($f), "kb-uuid-1");
    stopFake($f);
    testing.assertEqual(len($kb.documents), 1);
    def d as Document init $kb.documents[0];
    testing.assertEqual($d.id, "doc-uuid-1");
    testing.assertEqual($d.name, "manual.pdf");
    testing.assertEqual($d.sizeBytes, 1024000);
    testing.assertEqual($d.pageCount, 50);
    testing.assertEqual($d.lastUpdated, 1700000000.0);
    testing.assertTrue($d.indexed);
}

func testIdsAreCheckedBeforeTheyGoIntoAPath() {
    for (def id in ["", "../cost", "a/b", "a b", "a?x=1", strings.replicate("a", 101)]) {
        testing.assertContains(refusedLocally("knowledgeBase", [$id]), "a knowledge base id is");
    }
    testing.assertContains(refusedLocally("deleteFile", ["kb-1", "doc/1"]), "a document id is");
    testing.assertContains(refusedLocally("ingest", ["kb 1"]), "a knowledge base id is");
}

func testUploadFileSendsAMultipartForm() {
    def f as Fake init startFake({
        "POST /api/v1/knowledge-base/kb-uuid-1/files": answer(201, KB_UPLOADED)
    });
    def d as Document init uploadFile(
        fakeClient($f),
        "kb-uuid-1",
        "notes.txt",
        encoding.encode("utf-8", "line one\n"));
    def seen as list of string init stopFake($f);
    testing.assertEqual($d.id, "new-document-uuid");
    testing.assertEqual($d.name, "notes.txt");
    testing.assertEqual($d.sizeBytes, 0);
    def head as string init headOf($seen[0]);
    testing.assertContains($head, "|Content-Type=multipart/form-data; boundary=");
    def body as string init rawBodyOf($seen[0]);
    testing.assertContains(
        $body,
        "Content-Disposition: form-data; name=\"file\"; filename=\"notes.txt\"");
    testing.assertContains($body, "Content-Type: text/plain");
    testing.assertContains($body, "line one\n");
}

func testUploadFileTypesByExtension() {
    def f as Fake init startFake({"POST /api/v1/knowledge-base/k/files": answer(201, KB_UPLOADED)});
    def c as Client init fakeClient($f);
    uploadFile($c, "k", "Paper.PDF", encoding.encode("utf-8", "%PDF"));
    uploadFile($c, "k", "data.bin", encoding.encode("utf-8", "x"));
    def seen as list of string init stopFake($f);
    testing.assertContains(rawBodyOf($seen[0]), "Content-Type: application/pdf");
    testing.assertContains(rawBodyOf($seen[1]), "Content-Type: application/octet-stream");
}

func testUploadFileRefusesABadNameOrSize() {
    for (def name in [
        "",
        "  ",
        "dir/notes.txt",
        "c:\\notes.txt",
        "a\"b.txt",
        "a\nb.txt",
        strings.replicate("a", 256)
    ]) {
        testing.assertContains(refusedLocally("uploadFile", ["kb", $name, "x"]), "a file name is");
    }
    testing.assertContains(refusedLocally("uploadFile", ["kb", "empty.txt", ""]), "is empty");
    def c as Client init client("https://a.org", ID, SECRET);
    try {
        uploadFile($c, "kb", "big.pdf", binary.make(MAX_FILE_BYTES + 1));
        missed("big");
    } catch (e) {
        testing.assertContains($e.message, "over the service's limit of 50000000");
    }
}

func testNoKnowledgeBasePostIsRetriedOn5xx() {
    def f as Fake init startFake({
        "POST /api/v1/knowledge-base/": "503\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/knowledge-base/kb/files": "503\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/knowledge-base/kb/ingest": "503\nRetry-After-Ms: 1\n\n"
    });
    def c as Client init fakeClient($f);
    def failed as int init 0;
    for (def step in ["create", "upload", "ingest"]) {
        try {
            match ($step) {
                when "create" { createKnowledgeBase($c, "Docs"); }
                when "upload" { uploadFile($c, "kb", "a.txt", encoding.encode("utf-8", "x")); }
                else { ingest($c, "kb"); }
            }
        } catch (e) {
            def err as AcademicaiError init $e;
            testing.assertEqual($err.status, 503);
            $failed = $failed + 1;
        }
    }
    testing.assertEqual($failed, 3);
    testing.assertEqual(len(stopFake($f)), 3);
}

func testDeleteIngestAndTheirPaths() {
    def f as Fake init startFake({
        "DELETE /api/v1/knowledge-base/kb-1/files/doc-1": answer(200, KB_DELETED),
        "POST /api/v1/knowledge-base/kb-1/ingest": answer(202, KB_INGESTING),
        "DELETE /api/v1/knowledge-base/kb-1": answer(200, KB_DELETED)
    });
    def c as Client init fakeClient($f);
    deleteFile($c, "kb-1", "doc-1");
    ingest($c, "kb-1");
    deleteKnowledgeBase($c, "kb-1");
    def seen as list of string init stopFake($f);
    testing.assertEqual(len($seen), 3);
    testing.assertContains(headOf($seen[0]), "DELETE /api/v1/knowledge-base/kb-1/files/doc-1|");
    testing.assertContains(headOf($seen[1]), "POST /api/v1/knowledge-base/kb-1/ingest|");
    testing.assertContains(headOf($seen[2]), "DELETE /api/v1/knowledge-base/kb-1|");
}

func testIngestStatusReadsProgressAndErrors() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-1/status#1": answer(
            200,
            statusReply("processing", "0.5", "[]")),
        "GET /api/v1/knowledge-base/kb-1/status#2": answer(
            200,
            statusReply("created", "null", "[]")),
        "GET /api/v1/knowledge-base/kb-1/status#3": answer(
            200,
            statusReply(
                "failed",
                "1",
                '[{"documentId": "d1", "knowledgeBaseId": "kb-1", "errorMessage": "not a PDF"}]'))
    });
    def c as Client init fakeClient($f);
    def a as IngestStatus init ingestStatus($c, "kb-1");
    def b as IngestStatus init ingestStatus($c, "kb-1");
    def x as IngestStatus init ingestStatus($c, "kb-1");
    stopFake($f);
    testing.assertEqual($a.state, "processing");
    testing.assertEqual($a.progress, 0.5);
    testing.assertEqual($b.progress, -1.0);
    testing.assertEqual($x.state, "failed");
    testing.assertEqual($x.progress, 1.0);
    testing.assertEqual(len($x.errors), 1);
    testing.assertEqual($x.errors[0].documentId, "d1");
    testing.assertEqual($x.errors[0].errorMessage, "not a PDF");
}

func testWaitIngestPollsUntilReady() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-1/status#1": answer(
            200,
            statusReply("enqueued", "null", "[]")),
        "GET /api/v1/knowledge-base/kb-1/status#2": answer(200, statusReply("ready", "1.0", "[]"))
    });
    def st as IngestStatus init waitIngest(fakeClient($f), "kb-1", 1000, 30000);
    testing.assertEqual($st.state, "ready");
    testing.assertEqual(len(stopFake($f)), 2);
}

func testWaitIngestEndsOnFailureDeletionOrTheDeadline() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-f/status": answer(200, statusReply("failed", "1.0", "[]")),
        "GET /api/v1/knowledge-base/kb-d/status": answer(
            200,
            statusReply("to_delete", "null", "[]")),
        "GET /api/v1/knowledge-base/kb-s/status": answer(
            200,
            statusReply("processing", "0.1", "[]"))
    });
    def c as Client init fakeClient($f);
    testing.assertEqual(waitIngest($c, "kb-f", 1000, 30000).state, "failed");
    try {
        waitIngest($c, "kb-d", 1000, 30000);
        missed("to_delete");
    } catch (e) {
        testing.assertContains($e.message, "marked for deletion");
    }
    try {
        waitIngest($c, "kb-s", 1000, 1000);
        missed("deadline");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        testing.assertContains($e.message, "still processing after 1000 ms");
    }
    stopFake($f);
}

func testAMalformedKnowledgeBaseReplyIsRefused() {
    for (def body in [
        '{"data": {"name": "no id"}}',
        '{"data": [1]}',
        '{"data": {"id": "kb", "documents": [{"name": "no id"}]}}',
        '{"data": {"id": "kb", "documents": [{"id": "d", "indexed": "yes"}]}}',
        '{"data": {"id": "kb", "documents": {}}}'
    ]) {
        def f as Fake init startFake({"GET /api/v1/knowledge-base/kb": answer(200, $body)});
        try {
            knowledgeBase(fakeClient($f), "kb");
            missed($body);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
        stopFake($f);
    }
}

func testCreateKnowledgeBaseRefusesABlankName() {
    testing.assertContains(refusedLocally("createKnowledgeBase", ["    "]), "the name is blank");
}

func testWaitIngestKeepsToItsDeadline() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-1/status": "503\nRetry-After-Ms: 3000\n\n"
    });
    def t0 as int init time.unixMilliseconds(time.now());
    try {
        waitIngest(fakeClient($f), "kb-1", 1000, 1500);
        missed("deadline");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
    }
    def took as int init time.unixMilliseconds(time.now()) - $t0;
    stopFake($f);
    testing.assertTrue($took >= 1500);
    testing.assertTrue($took < 2500);
}

func testWaitIngestRidesOutATransientFailure() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-1/status#1": "503\nRetry-After-Ms: 1\n\n",
        "GET /api/v1/knowledge-base/kb-1/status#2": answer(200, statusReply("ready", "1.0", "[]"))
    });
    testing.assertEqual(waitIngest(fakeClient($f), "kb-1", 1000, 30000).state, "ready");
    testing.assertEqual(len(stopFake($f)), 2);
}

func testWaitIngestStopsOnARefusal() {
    def f as Fake init startFake({
        "GET /api/v1/knowledge-base/kb-1/status": answer(
            404,
            '{"success": false, "message": "not found"}')
    });
    try {
        waitIngest(fakeClient($f), "kb-1", 1000, 30000);
        missed("404");
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 404);
    }
    testing.assertEqual(len(stopFake($f)), 1);
}
