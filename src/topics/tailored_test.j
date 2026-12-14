# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - white-box tests for the Tailored AI topic. Spliced into
# academicai_test.j via include.

/**
 * Run `createTailoredAi` locally, expecting a refusal.
 *
 * @param name {string} the name
 * @param summary {string} the summary
 * @param prompt {string} the system prompt
 * @return {string} the error's message
 */
func refusedCreate(name as string, summary as string, prompt as string) {
    try {
        createTailoredAi(client("https://a.org", ID, SECRET), $name, $summary, $prompt);
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 0);
        return $err.message;
    }
    missed("createTailoredAi");
    return "";
}

/**
 * Run `updateTailoredAi` locally, expecting a refusal.
 *
 * @param id {string} the id
 * @param change {TailoredAiChange} the change
 * @return {string} the error's message
 */
func refusedUpdate(id as string, change as TailoredAiChange) {
    try {
        updateTailoredAi(client("https://a.org", ID, SECRET), $id, $change);
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 0);
        return $err.message;
    }
    missed("updateTailoredAi");
    return "";
}

func testCreateTailoredAiSendsItsFields() {
    def f as Fake init startFake({"POST /api/v1/tailored-ai/": answer(201, TAI_CREATED)});
    def ai as TailoredAi init createTailoredAi(
        fakeClient($f),
        "Customer Support Assistant",
        "AI to help with common customer questions.",
        "You are a friendly and helpful customer support assistant.");
    def seen as list of string init stopFake($f);
    testing.assertEqual($ai.id, "7c26da0a-71cc-4e8f-8773-9937dda8de15");
    testing.assertEqual(
        $ai.systemPrompt,
        "You are a friendly and helpful customer support assistant.");
    testing.assertEqual(len($ai.knowledgeBaseIds), 0);
    testing.assertEqual($ai.createdAt, 1765184807.56);
    testing.assertEqual(
        rawBodyOf($seen[0]),
        '{"name":"Customer Support Assistant",' +
            '"summary":"AI to help with common customer questions.",' +
            '"systemPrompt":"You are a friendly and helpful customer support assistant."}');
}

func testCreateTailoredAiChecksItsFields() {
    testing.assertContains(refusedCreate(" ", "s", "p"), "the name is blank");
    testing.assertContains(refusedCreate("n", "", "p"), "the summary is blank");
    testing.assertContains(refusedCreate("n", "s", "\n"), "the system prompt is blank");
    testing.assertContains(
        refusedCreate(strings.replicate("ü", 51), "s", "p"),
        "at most 50 characters, got 51");
    testing.assertContains(
        refusedCreate("n", strings.replicate("s", 101), "p"),
        "at most 100 characters");
    testing.assertContains(
        refusedCreate("n", "s", strings.replicate("p", 2001)),
        "at most 2000 characters");
    def f as Fake init startFake({"POST /api/v1/tailored-ai/": answer(201, TAI_CREATED)});
    createTailoredAi(
        fakeClient($f),
        strings.replicate("ü", 50),
        strings.replicate("s", 100),
        strings.replicate("p", 2000));
    testing.assertEqual(len(stopFake($f)), 1);
}

func testTailoredAisAndTheirKnowledgeBases() {
    def f as Fake init startFake({
        "GET /api/v1/tailored-ai/": answer(200, TAI_LIST),
        "GET /api/v1/tailored-ai/7c26da0a": answer(200, TAI_ONE)
    });
    def c as Client init fakeClient($f);
    def ais as list of TailoredAi init tailoredAis($c);
    def one as TailoredAi init tailoredAi($c, "7c26da0a");
    stopFake($f);
    testing.assertEqual(len($ais), 2);
    testing.assertEqual($ais[0].systemPrompt, "");
    testing.assertEqual($ais[1].knowledgeBaseIds, ["kb-uuid-1"]);
    testing.assertEqual($one.knowledgeBaseIds, ["kb-uuid-1"]);
    testing.assertEqual($one.createdAt, 1765184807.0);
    testing.assertEqual($one.updatedAt, 1765184900.5);
}

func testUpdateTailoredAiSendsOnlyTheChangedFields() {
    def f as Fake init startFake({"PUT /api/v1/tailored-ai/7c26da0a": answer(200, TAI_ONE)});
    def ai as TailoredAi init updateTailoredAi(
        fakeClient($f),
        "7c26da0a",
        TailoredAiChange{name: "", summary: "", systemPrompt: "Answer in German."});
    def seen as list of string init stopFake($f);
    testing.assertEqual($ai.systemPrompt, "Answer in German.");
    testing.assertEqual(rawBodyOf($seen[0]), '{"systemPrompt":"Answer in German."}');
}

func testUpdateTailoredAiRefusesAnEmptyOrOverlongChange() {
    testing.assertContains(
        refusedUpdate("7c26da0a", TailoredAiChange{name: "", summary: "", systemPrompt: ""}),
        "sets no field");
    testing.assertContains(
        refusedUpdate(
            "7c26da0a",
            TailoredAiChange{name: strings.replicate("n", 51), summary: "", systemPrompt: ""}),
        "the name is at most 50");
    testing.assertContains(
        refusedUpdate("../x", TailoredAiChange{name: "n", summary: "", systemPrompt: ""}),
        "a Tailored AI id is");
}

func testConnectAndDisconnectAKnowledgeBase() {
    def f as Fake init startFake({
        "POST /api/v1/tailored-ai/7c26da0a/knowledge-base": answer(
            200,
            '{"success": true, "message": "Connected"}'),
        "DELETE /api/v1/tailored-ai/7c26da0a": answer(200, KB_DELETED)
    });
    def c as Client init fakeClient($f);
    connectKnowledgeBase($c, "7c26da0a", "kb-uuid-1");
    disconnectKnowledgeBase($c, "7c26da0a");
    deleteTailoredAi($c, "7c26da0a");
    def seen as list of string init stopFake($f);
    testing.assertEqual(rawBodyOf($seen[0]), '{"knowledgeBaseId":"kb-uuid-1"}');
    testing.assertEqual(rawBodyOf($seen[1]), '{"knowledgeBaseId":null}');
    testing.assertContains(headOf($seen[2]), "DELETE /api/v1/tailored-ai/7c26da0a|");
}

func testATailoredAiPostIsNotRetriedOn5xx() {
    def f as Fake init startFake({
        "POST /api/v1/tailored-ai/": "503\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/tailored-ai/t/knowledge-base": "503\nRetry-After-Ms: 1\n\n"
    });
    def c as Client init fakeClient($f);
    def failed as int init 0;
    try {
        createTailoredAi($c, "n", "s", "p");
    } catch (e) {
        $failed = $failed + 1;
    }
    try {
        connectKnowledgeBase($c, "t", "kb");
    } catch (e) {
        $failed = $failed + 1;
    }
    testing.assertEqual($failed, 2);
    testing.assertEqual(len(stopFake($f)), 2);
}

func testAMalformedTailoredAiReplyIsRefused() {
    for (def body in [
        '{"data": {"name": "no id"}}',
        '{"data": {"id": "t", "knowledgeBases": [{"name": "no id"}]}}',
        '{"data": {"id": "t", "knowledgeBases": [5]}}',
        '{"data": {"id": "t", "createdAt": "today"}}'
    ]) {
        def f as Fake init startFake({"GET /api/v1/tailored-ai/t": answer(200, $body)});
        try {
            tailoredAi(fakeClient($f), "t");
            missed($body);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
        stopFake($f);
    }
}
