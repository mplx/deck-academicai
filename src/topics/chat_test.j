# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - white-box tests for the chat topic. Spliced into
# academicai_test.j via include.

/**
 * A reply whose envelope carries this data.
 *
 * @param data {string} the data, as JSON
 * @return {string} the reply
 */
func replyWith(data as string) {
    return '{"success": true, "message": "ok", "data": ' + $data + '}';
}

/**
 * Run `chat` against a fake answering with a reply, and return the body it
 * sent.
 *
 * @param req {json.Value} the request
 * @return {json.Value} the body the fake received
 */
func sentBody(req as json.Value) {
    def f as Fake init startFake({"POST /api/v1/llm/chat": answer(200, CHAT_REPLY)});
    chat(fakeClient($f), $req);
    def seen as list of string init stopFake($f);
    testing.assertEqual(len($seen), 1);
    return bodyOf($seen[0]);
}

/**
 * Run `chat` locally, expecting a refusal before anything is sent.
 *
 * @param req {json.Value} the request
 * @return {string} the error's message
 */
func refusedChat(req as json.Value) {
    def c as Client init client("https://a.org", ID, SECRET);
    try {
        chat($c, $req);
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 0);
        return $err.message;
    }
    missed("chat");
    return "";
}

func testNewRequestAndTheBuilders() {
    def req as json.Value init newRequest("gpt-4o");
    $req = addUserText($req, "Hi");
    $req = addMessage($req, "assistant", "Hello");
    $req = withTailoredAi($req, "7c26da0a");
    $req = withEffort($req, "none");
    testing.assertEqual(
        json.encode($req),
        '{"model":"gpt-4o","messages":[{"role":"user","content":"Hi"},' +
            '{"role":"assistant","content":"Hello"}],' +
            '"tailoredAiId":"7c26da0a","reasoningEffort":"none"}');
    $req = withJsonOutput($req);
    testing.assertEqual(json.encode(json.get($req, "/responseFormat")), '{"type":"json_object"}');
}

func testTheBuildersRefuseWhatTheServiceWould() {
    def req as json.Value init newRequest("gpt-4o");
    def refused as int init 0;
    for (def role in ["system", "developer", "tool", ""]) {
        try {
            addMessage($req, $role, "x");
        } catch (e) {
            $refused = $refused + 1;
        }
    }
    try {
        newRequest("  ");
    } catch (e) {
        $refused = $refused + 1;
    }
    try {
        withEffort($req, "extreme");
    } catch (e) {
        $refused = $refused + 1;
    }
    try {
        withTailoredAi($req, "");
    } catch (e) {
        $refused = $refused + 1;
    }
    try {
        addUserText(json.decode('{"model": "x"}'), "Hi");
    } catch (e) {
        $refused = $refused + 1;
    }
    testing.assertEqual($refused, 8);
}

func testChatSendsTheRequestAndReturnsTheData() {
    def f as Fake init startFake({"POST /api/v1/llm/chat": answer(200, CHAT_REPLY)});
    def reply as json.Value init chat(
        fakeClient($f),
        addUserText(newRequest("gpt-6.1-terra"), "Reply with OK."));
    def seen as list of string init stopFake($f);
    testing.assertEqual(text($reply), "OK");
    testing.assertEqual(finishReason($reply), "stop");
    testing.assertEqual(warning($reply), "");
    def u as Usage init usage($reply);
    testing.assertEqual($u.inputTokens, 195);
    testing.assertEqual($u.outputTokens, 5);
    testing.assertEqual($u.totalTokens, 200);
    testing.assertEqual(len(citations($reply)), 0);
    testing.assertEqual(
        headOf($seen[0]),
        "POST /api/v1/llm/chat|Accept=application/json|Content-Type=application/json|X-Client-ID=" +
            ID + "|X-Client-Secret=" + SECRET);
    testing.assertEqual(
        rawBodyOf($seen[0]),
        '{"model":"gpt-6.1-terra","messages":[{"role":"user","content":"Reply with OK."}]}');
}

func testTheSystemTextGoesBeforeTheFirstUserMessage() {
    def req as json.Value init withSystem(newRequest("gpt-4o"), "Answer in German.");
    $req = addUserText($req, "Hello");
    def body as json.Value init sentBody($req);
    testing.assertEqual(
        json.encode($body),
        '{"model":"gpt-4o","messages":[{"role":"user","content":"Answer in German.\n\nHello"}]}');
}

func testTheSystemTextOpensAConversationNotStartedByAUser() {
    def req as json.Value init addMessage(newRequest("gpt-4o"), "assistant", "How can I help?");
    $req = addUserText(withSystem($req, "Be brief."), "Hello");
    def body as json.Value init sentBody($req);
    testing.assertEqual(json.length($body, "/messages"), 3);
    testing.assertEqual(
        json.encode(json.get($body, "/messages/0")),
        '{"role":"user","content":"Be brief."}');
    testing.assertFalse(json.has($body, "/system"));
    def only as json.Value init sentBody(withSystem(newRequest("gpt-4o"), "Be brief."));
    testing.assertEqual(
        json.encode(json.get($only, "/messages")),
        '[{"role":"user","content":"Be brief."}]');
}

func testWithSystemReplacesAndRemoves() {
    def req as json.Value init withSystem(withSystem(newRequest("gpt-4o"), "a"), "b");
    testing.assertEqual(json.asString($req, "/system"), "b");
    testing.assertFalse(json.has(withSystem($req, ""), "/system"));
    testing.assertFalse(json.has(withSystem(newRequest("gpt-4o"), ""), "/system"));
}

func testAddReplyContinuesTheConversation() {
    def reply as json.Value init json.get(json.decode(CHAT_REPLY), "/data");
    def req as json.Value init addReply(addUserText(newRequest("gpt-4o"), "Say OK"), $reply);
    testing.assertEqual(
        json.encode(json.get($req, "/messages/1")),
        '{"role":"assistant","content":"OK"}');
}

func testChatRefusesWhatTheServiceWould() {
    testing.assertContains(refusedChat(json.decode('{"messages": []}')), "names no model");
    testing.assertContains(
        refusedChat(json.decode('{"model": "x", "messages": ' +
            '[{"role": "system", "content": "a"}]}')),
        "user and assistant only");
    testing.assertContains(
        refusedChat(json.decode('{"model": "x", "messages": ' +
            '[{"role": "user", "content": [{"type": "text", "text": "a"}]}]}')),
        "plain text only");
    testing.assertContains(
        refusedChat(json.decode('{"model": "x", "messages": [], "system": 1}')),
        "system is not text");
    testing.assertContains(refusedChat(json.decode('{"model": "x"}')), "a request is a JSON map");
}

func testJsonOutputMustBeAskedForInSomeMessage() {
    def none as json.Value init addUserText(withJsonOutput(newRequest("gpt-4o")), "Three animals.");
    testing.assertContains(refusedChat($none), "must say \"JSON\"");
    def f as Fake init startFake({
        "POST /api/v1/llm/chat": answer(
            200,
            replyWith('{"content": "{\"a\": 1}", "finishReason": "stop"}'))
    });
    def c as Client init fakeClient($f);
    # asked once, early: every later turn of the conversation is still a JSON request
    def req as json.Value init withJsonOutput(newRequest("gpt-4o"));
    $req = addUserText($req, "Answer in JSON, please.");
    $req = addMessage($req, "assistant", '{}');
    chat($c, addUserText($req, "Again, with more keys."));
    # asked in the instructions only
    def sys as json.Value init withSystem(
        withJsonOutput(newRequest("gpt-4o")),
        "Always reply in JSON.");
    $sys = addMessage(addUserText($sys, "Two animals."), "assistant", '{}');
    def reply as json.Value init chat($c, addUserText($sys, "Now three animals."));
    testing.assertEqual(len(stopFake($f)), 2);
    testing.assertEqual(json.asInt(parsed($reply), "/a"), 1);
}

func testWithSystemRefusesBlankText() {
    try {
        withSystem(newRequest("gpt-4o"), "  \n");
        missed("blank");
    } catch (e) {
        testing.assertContains($e.message, "the text is blank");
    }
}

func testParsedRefusesACutOffOrNonJsonAnswer() {
    # a cut-off answer is refused even when what arrived happens to parse
    for (def data in [
        '{"content": "[1]", "finishReason": "MAX_TOKENS"}',
        '{"content": "[1]", "finishReason": "length"}'
    ]) {
        try {
            parsed(json.decode($data));
            missed($data);
        } catch (e) {
            testing.assertContains($e.message, "ran out of tokens");
        }
    }
    try {
        parsed(json.decode('{"content": "not json", "finishReason": "stop"}'));
        missed("not json");
    } catch (e) {
        testing.assertContains($e.message, "the answer is not JSON");
    }
}

func testAChatIsNotRetriedOn5xxButOn429() {
    def f as Fake init startFake({
        "POST /api/v1/llm/chat#1": "429\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/llm/chat#2": "500\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/llm/chat#3": answer(200, CHAT_REPLY)
    });
    def c as Client init fakeClient($f);
    try {
        chat($c, addUserText(newRequest("gpt-5-nano"), "Hi"));
        missed("500");
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 500);
        testing.assertContains($err.message, "academicai: chat \"gpt-5-nano\":");
    }
    testing.assertEqual(len(stopFake($f)), 2);
}

func testCitationsOfARagReply() {
    def f as Fake init startFake({"POST /api/v1/llm/chat": answer(200, RAG_REPLY)});
    def reply as json.Value init chat(
        fakeClient($f),
        withTailoredAi(addUserText(newRequest("gpt-4o"), "Q2?"), "7c26da0a"));
    def seen as list of string init stopFake($f);
    testing.assertEqual(json.asString(bodyOf($seen[0]), "/tailoredAiId"), "7c26da0a");
    def cs as list of Citation init citations($reply);
    testing.assertEqual(len($cs), 1);
    testing.assertEqual($cs[0].index, 1);
    testing.assertEqual($cs[0].sourceType, "document");
    testing.assertEqual($cs[0].documentId, "bff94a7d-c41b-4db6-8471-70e91db19a52");
    testing.assertEqual($cs[0].documentName, "Document Name.pdf");
    testing.assertEqual($cs[0].knowledgeBaseId, "8083de83-ce52-43e0-bbe6-234ef7d7dbcf");
    testing.assertEqual($cs[0].pageContent, "Document Content ...");
    testing.assertEqual($cs[0].pageNumber, 2);
}

func testAMalformedReplyIsRefused() {
    for (def data in [
        '"text"',
        '{"content": 5}',
        '{"content": "a", "citations": {}}',
        '{"content": "a", "citations": [1]}'
    ]) {
        def f as Fake init startFake({"POST /api/v1/llm/chat": answer(200, replyWith($data))});
        try {
            citations(chat(fakeClient($f), addUserText(newRequest("gpt-4o"), "Hi")));
            missed($data);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
        stopFake($f);
    }
}
