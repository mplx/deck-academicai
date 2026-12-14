# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - chat: building a request, `chat`, and reading the reply.
# Spliced into academicai.j via include.

/** The roles a message may have: the service refuses any other, `system` included. */
export def const ROLES as list of string init ["user", "assistant"];

/** The `reasoningEffort` levels the service knows; each model takes a subset. */
export def const EFFORTS as list of string init [
    "none",
    "minimal",
    "low",
    "medium",
    "high",
    "xhigh",
    "max"
];

/**
 * The tokens a request used. The shape of `@deckyard/openai`'s, so code
 * written for it reads this one too.
 *
 * @field inputTokens {int} the prompt's tokens (`promptTokens`)
 * @field outputTokens {int} the tokens generated (`completionTokens`)
 * @field totalTokens {int} the service's `totalTokens`; when it sends none,
 *   `inputTokens + outputTokens`
 * @field cachedTokens {int} always 0: the service does not report cached tokens
 * @field reasoningTokens {int} always 0: the service does not report reasoning tokens
 */
export def struct Usage {
    inputTokens as int,
    outputTokens as int,
    totalTokens as int,
    cachedTokens as int,
    reasoningTokens as int
};

/**
 * A passage of a knowledge base the answer drew on (RAG mode, a request
 * with `withTailoredAi` whose Tailored AI has a knowledge base).
 *
 * @field index {int} the citation's number, as the answer refers to it
 * @field sourceType {string} what the source is, such as `document`
 * @field documentId {string} the document's id
 * @field documentName {string} the document's file name
 * @field knowledgeBaseId {string} the knowledge base it belongs to
 * @field pageContent {string} the passage's text
 * @field pageNumber {int} the page it is on; 0 when the service does not say
 */
export def struct Citation {
    index as int,
    sourceType as string,
    documentId as string,
    documentName as string,
    knowledgeBaseId as string,
    pageContent as string,
    pageNumber as int
};

/**
 * Refuse a request that is not a JSON map with a `messages` list.
 *
 * @param request {json.Value} the request
 * @param what {string} the caller, for the message
 */
func checkRequest(request as json.Value, what as string) {
    if (json.typeOf($request) != "map" or json.typeOf($request, "/messages") != "list") {
        fail($what + ": a request is a JSON map with a messages list, as newRequest builds it");
    }
}

/**
 * A chat request for a model, with no messages yet. Set more fields with
 * `json.set`, in the API's camelCase: `temperature`, `maxTokens`,
 * `maxCompletionTokens`, `verbosity`, `seed`, `stop`, `frequencyPenalty`,
 * `presencePenalty`. Which model takes which is the service's to decide.
 *
 * @param model {string} the model, such as `gpt-4o`; `models` lists them
 * @return {json.Value} `{"model": model, "messages": []}`
 * @example
 *   def req as json.Value init academicai.newRequest("gpt-4o");
 *   $req = json.set($req, "/maxTokens", 1000);
 */
export func newRequest(model as string) as json.Value {
    if (strings.trim($model) == "") {
        fail("newRequest: the model is blank");
    }
    def req as json.Value init json.map();
    $req = json.set($req, "/model", $model);
    return json.set($req, "/messages", json.list());
}

/**
 * The request with one more message.
 *
 * @param request {json.Value} the request
 * @param role {string} `user` or `assistant`
 * @param content {string} the text
 * @return {json.Value} the request
 */
export func addMessage(request as json.Value, role as string, content as string) as json.Value {
    checkRequest($request, "addMessage");
    if (not lists.contains(ROLES, $role)) {
        fail("addMessage: the role is user or assistant " +
            "(the service has no system role: use withSystem), got " + shown($role));
    }
    def msg as json.Value init json.map();
    $msg = json.set($msg, "/role", $role);
    $msg = json.set($msg, "/content", $content);
    return json.append($request, "/messages", $msg);
}

/**
 * The request with one more user message: `addMessage(request, "user",
 * text)`.
 *
 * @param request {json.Value} the request
 * @param text {string} the text
 * @return {json.Value} the request
 */
export func addUserText(request as json.Value, text as string) as json.Value {
    return addMessage($request, "user", $text);
}

/**
 * The request with the reply's answer added as the assistant's turn, to
 * continue the conversation. The service keeps no history: every request
 * carries all of it.
 *
 * @param request {json.Value} the request
 * @param reply {json.Value} the reply of `chat`
 * @return {json.Value} the request
 */
export func addReply(request as json.Value, reply as json.Value) as json.Value {
    return addMessage($request, "assistant", text($reply));
}

/**
 * The request with instructions for the model. The service has no system
 * role and refuses a `system` message, so the text is kept in the request's
 * `system` field, which is never sent: `chat` puts it before the first
 * user message's text (or sends it as a user message of its own when the
 * conversation starts otherwise). A Tailored AI's `systemPrompt` is the
 * service's own system prompt, applied before this. Called again, it
 * replaces the text; `""` removes it, and text of white space only is
 * refused.
 *
 * @param request {json.Value} the request
 * @param text {string} the instructions
 * @return {json.Value} the request
 */
export func withSystem(request as json.Value, text as string) as json.Value {
    checkRequest($request, "withSystem");
    if ($text == "") {
        if (json.typeOf($request, "/system") == "missing") {
            return $request;
        }
        return json.remove($request, "/system");
    }
    if (strings.trim($text) == "") {
        fail("withSystem: the text is blank; \"\" removes the instructions");
    }
    return json.set($request, "/system", $text);
}

/**
 * The request grounded in a Tailored AI: its system prompt applies, and
 * with a knowledge base connected the reply carries `citations` (RAG).
 * Needs the API client's Tailored AI permission.
 *
 * @param request {json.Value} the request
 * @param id {string} the Tailored AI's id
 * @return {json.Value} the request
 */
export func withTailoredAi(request as json.Value, id as string) as json.Value {
    checkRequest($request, "withTailoredAi");
    if (strings.trim($id) == "") {
        fail("withTailoredAi: the id is blank");
    }
    return json.set($request, "/tailoredAiId", $id);
}

/**
 * The request with a reasoning effort (`reasoningEffort`). Each model
 * takes a subset of `EFFORTS`, and some none at all; the service refuses
 * the rest.
 *
 * @param request {json.Value} the request
 * @param level {string} one of `EFFORTS`: `none`, `minimal`, `low`, `medium`, `high`, `xhigh`,
 *   `max`
 * @return {json.Value} the request
 */
export func withEffort(request as json.Value, level as string) as json.Value {
    checkRequest($request, "withEffort");
    if (not lists.contains(EFFORTS, $level)) {
        fail("withEffort: the level is one of " + strings.join(EFFORTS, ", ") + ", got " +
            shown($level));
    }
    return json.set($request, "/reasoningEffort", $level);
}

/**
 * The request asking for a JSON object as the answer (`responseFormat`
 * `json_object`; the OpenAI family of models only). As with OpenAI, one of
 * the messages (or the `withSystem` text) must say "JSON": `chat` refuses
 * the request otherwise.
 * Read the answer with `parsed`.
 *
 * @param request {json.Value} the request
 * @return {json.Value} the request
 */
export func withJsonOutput(request as json.Value) as json.Value {
    checkRequest($request, "withJsonOutput");
    def format as json.Value init json.map();
    $format = json.set($format, "/type", "json_object");
    return json.set($request, "/responseFormat", $format);
}

/**
 * The request as it goes out: the `system` field merged into the first
 * user message, every message checked.
 *
 * @param request {json.Value} the request
 * @return {json.Value} the body to send
 */
func wireOf(request as json.Value) {
    def what as string init "chat";
    if (json.typeOf($request, "/model") != "string" or
        strings.trim(json.asString($request, "/model")) == "") {
        fail("chat: the request names no model");
    }
    def n as int init json.length($request, "/messages");
    for (def i in 0..$n) {
        def at as string init "/messages/" + convert.toString($i);
        if (not lists.contains(ROLES, textAt($request, $at + "/role", $what))) {
            fail("chat: message " + convert.toString($i) + " has the role " +
                shown(textAt($request, $at + "/role", $what)) +
                "; the service takes user and assistant only (use withSystem for instructions)");
        }
        if (json.typeOf($request, $at + "/content") != "string") {
            fail("chat: message " + convert.toString($i) +
                "'s content is not text; the service takes plain text only");
        }
    }
    def t as string init json.typeOf($request, "/system");
    if ($t == "missing") {
        return $request;
    }
    if ($t != "string") {
        fail("chat: the request's system is not text");
    }
    def system as string init json.asString($request, "/system");
    def body as json.Value init json.remove($request, "/system");
    if ($n > 0 and json.asString($body, "/messages/0/role") == "user") {
        return json.set(
            $body,
            "/messages/0/content",
            $system + "\n\n" + json.asString($body, "/messages/0/content"));
    }
    def msg as json.Value init json.map();
    $msg = json.set($msg, "/role", "user");
    $msg = json.set($msg, "/content", $system);
    return json.insert($body, "/messages/0", $msg);
}

/**
 * Refuse a JSON-output request none of whose messages mentions JSON (the
 * instructions of `withSystem` merged in): the service answers it with a
 * 400, as OpenAI's API does.
 *
 * @param body {json.Value} the body to send
 */
func checkJsonAsked(body as json.Value) {
    if (json.typeOf($body, "/responseFormat/type") != "string" or
        json.asString($body, "/responseFormat/type") != "json_object") {
        return;
    }
    for (def i in 0..json.length($body, "/messages")) {
        def content as string init json.asString(
            $body,
            "/messages/" + convert.toString($i) + "/content");
        if (strings.contains(strings.lower($content), "json")) {
            return;
        }
    }
    fail("chat: a request for JSON output must say \"JSON\" in one of its messages");
}

/**
 * Send a chat request (`POST /api/v1/llm/chat`) and return the answer. The
 * service keeps no history: add the reply with `addReply` and the next
 * question with `addUserText`, then call again. A chat is billed, so it is
 * retried only on 429 or a network failure before the request was sent.
 *
 * @param c {Client} the client
 * @param request {json.Value} the request, as `newRequest` and the `add*` and `with*` functions
 *   build it, or any JSON map in the API's fields
 * @return {json.Value} the reply's `data`: `model`, `role`, `content`, `finishReason`, `usage`, and
 *   `citations` in RAG mode
 * @throws {AcademicaiError} when the request is malformed, the service refuses it, or the reply
 *   holds no answer
 * @example
 *   def req as json.Value init academicai.addUserText(academicai.newRequest("gpt-4o"), "Hello!");
 *   def reply as json.Value init academicai.chat($c, $req);
 *   io.printf("%s\n", academicai.text($reply));
 */
export func chat(c as Client, request as json.Value) as json.Value {
    checkRequest($request, "chat");
    def body as json.Value init wireOf($request);
    checkJsonAsked($body);
    def what as string init "chat " + shown(json.asString($body, "/model"));
    def data as json.Value init dataOf(
        send($c, "POST", "/llm/chat", jsonBody($body), $what, false),
        $what);
    if (json.typeOf($data) != "map") {
        fail($what + ": the reply's data is not an object");
    }
    textAt($data, "/content", $what);
    return $data;
}

/**
 * The answer's text.
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {string} the text, `""` when the service sent none
 */
export func text(reply as json.Value) as string {
    return textAt($reply, "/content", "text");
}

/**
 * Why the model stopped: `stop`, or a running out of tokens (`length`, or
 * `MAX_TOKENS` from some models), as the service reports it.
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {string} the reason, `""` when the service does not say
 */
export func finishReason(reply as json.Value) as string {
    return textAt($reply, "/finishReason", "finishReason");
}

/**
 * A warning the service attached to the answer.
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {string} the warning, `""` when there is none
 */
export func warning(reply as json.Value) as string {
    return textAt($reply, "/warning", "warning");
}

/**
 * The tokens the request used.
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {Usage} the counts, 0 where the service does not say; `totalTokens` the sum when it does
 *   not say
 */
export func usage(reply as json.Value) as Usage {
    def what as string init "usage";
    def u as Usage init Usage{
        inputTokens: intAt($reply, "/usage/promptTokens", $what),
        outputTokens: intAt($reply, "/usage/completionTokens", $what),
        totalTokens: intAt($reply, "/usage/totalTokens", $what),
        cachedTokens: 0,
        reasoningTokens: 0
    };
    if (json.typeOf($reply, "/usage/totalTokens") != "int") {
        $u.totalTokens = $u.inputTokens + $u.outputTokens;
    }
    return $u;
}

/**
 * The knowledge-base passages the answer drew on (RAG mode).
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {list of Citation} the citations, in the service's order; empty outside RAG mode
 * @throws {AcademicaiError} when a citation is malformed
 */
export func citations(reply as json.Value) as list of Citation {
    def what as string init "citations";
    def out as list of Citation init [];
    def t as string init json.typeOf($reply, "/citations");
    if ($t == "missing" or $t == "null") {
        return $out;
    }
    for (def i in 0..listAt($reply, "/citations", $what)) {
        def at as string init "/citations/" + convert.toString($i);
        if (json.typeOf($reply, $at) != "map") {
            fail($what + ": citation " + convert.toString($i) + " is not an object");
        }
        $out[] = Citation{
            index: intAt($reply, $at + "/index", $what),
            sourceType: textAt($reply, $at + "/sourceType", $what),
            documentId: textAt($reply, $at + "/source/documentId", $what),
            documentName: textAt($reply, $at + "/source/documentName", $what),
            knowledgeBaseId: textAt($reply, $at + "/source/knowledgeBaseId", $what),
            pageContent: textAt($reply, $at + "/source/pageContent", $what),
            pageNumber: intAt($reply, $at + "/source/pageNumber", $what)
        };
    }
    return $out;
}

/**
 * The answer to a request with `withJsonOutput`: its text, decoded.
 *
 * @param reply {json.Value} the reply of `chat`
 * @return {json.Value} the decoded answer
 * @throws {AcademicaiError} when the model ran out of tokens or the text is not JSON
 * @throws {Error} kind "limit" when the text nests too deep or holds too many values for
 *   `json.decode`
 */
export func parsed(reply as json.Value) as json.Value {
    def reason as string init finishReason($reply);
    if ($reason == "length" or strings.upper($reason) == "MAX_TOKENS") {
        fail("parsed: the model ran out of tokens (finishReason " + shown($reason) +
            "); the JSON is cut off");
    }
    def s as string init text($reply);
    def v as json.Value;
    try {
        $v = json.decode($s);
    } catch (e) {
        if (lists.contains(GENERIC_KINDS, $e.kind)) {
            throw $e;
        }
        fail("parsed: the answer is not JSON: " + shown($s));
    }
    return $v;
}
