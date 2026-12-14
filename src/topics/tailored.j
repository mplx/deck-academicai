# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - Tailored AIs: a system prompt kept by the service, and the
# knowledge base a chat with it answers from. Spliced into academicai.j via
# include.

/** The longest Tailored AI name, in characters. */
export def const MAX_NAME_CHARS as int init 50;

/** The longest Tailored AI summary, in characters. */
export def const MAX_SUMMARY_CHARS as int init 100;

/** The longest Tailored AI system prompt, in characters. */
export def const MAX_PROMPT_CHARS as int init 2000;

/**
 * A Tailored AI: a system prompt the service applies to every chat that
 * names it (`withTailoredAi`), and at most one knowledge base it answers
 * from.
 *
 * @field id {string} its id
 * @field name {string} its name
 * @field summary {string} what it is for
 * @field systemPrompt {string} its instructions; `""` when a list reply leaves them out
 * @field knowledgeBaseIds {list of string} the knowledge base it uses, empty for none
 * @field createdAt {float} when it was made, Unix seconds; 0.0 when the service does not say
 * @field updatedAt {float} when it last changed, Unix seconds; 0.0 when the service does not say
 */
export def struct TailoredAi {
    id as string,
    name as string,
    summary as string,
    systemPrompt as string,
    knowledgeBaseIds as list of string,
    createdAt as float,
    updatedAt as float
};

/**
 * A change to a Tailored AI for `updateTailoredAi`: a field left `""`
 * stays as it is.
 *
 * @field name {string} the new name, at most `MAX_NAME_CHARS`; `""` to keep it
 * @field summary {string} the new summary, at most `MAX_SUMMARY_CHARS`; `""` to keep it
 * @field systemPrompt {string} the new instructions, at most `MAX_PROMPT_CHARS`; `""` to keep them
 */
export def struct TailoredAiChange {
    name as string,
    summary as string,
    systemPrompt as string
};

/**
 * Refuse a Tailored AI field that is blank or too long.
 *
 * @param value {string} the value
 * @param most {int} the most characters
 * @param what {string} the field and caller, for the message
 */
func checkField(value as string, most as int, what as string) {
    if (strings.trim($value) == "") {
        fail($what + " is blank");
    }
    if (len($value) > $most) {
        fail(io.sprintf("%s is at most %d characters, got %d", $what, $most, len($value)));
    }
}

/**
 * A Tailored AI entry of a reply.
 *
 * @param v {json.Value} the reply
 * @param at {string} the pointer to the entry
 * @param what {string} the request, for messages
 * @return {TailoredAi} the Tailored AI
 */
func tailoredAiOf(v as json.Value, at as string, what as string) {
    if (json.typeOf($v, $at) != "map") {
        fail($what + ": the reply's " + shown($at) + " is not an object");
    }
    def ai as TailoredAi init TailoredAi{
        id: textAt($v, $at + "/id", $what),
        name: textAt($v, $at + "/name", $what),
        summary: textAt($v, $at + "/summary", $what),
        systemPrompt: textAt($v, $at + "/systemPrompt", $what),
        knowledgeBaseIds: [],
        createdAt: floatAt($v, $at + "/createdAt", $what),
        updatedAt: floatAt($v, $at + "/updatedAt", $what)
    };
    if ($ai.id == "") {
        fail($what + ": the reply's Tailored AI at " + shown($at) + " has no id");
    }
    def kbs as string init $at + "/knowledgeBases";
    def t as string init json.typeOf($v, $kbs);
    if ($t == "missing" or $t == "null") {
        return $ai;
    }
    for (def i in 0..listAt($v, $kbs, $what)) {
        def k as string init $kbs + "/" + convert.toString($i);
        # the reference shows only an empty list: an id, or an object with one
        def id as string init "";
        if (json.typeOf($v, $k) == "map") {
            $id = textAt($v, $k + "/id", $what);
        } else {
            $id = textAt($v, $k, $what);
        }
        if ($id == "") {
            fail($what + ": the reply's knowledge base at " + shown($k) + " has no id");
        }
        $ai.knowledgeBaseIds[] = $id;
    }
    return $ai;
}

/**
 * The client's Tailored AIs (`GET /api/v1/tailored-ai/`). Needs the
 * Tailored AI permission.
 *
 * @param c {Client} the client
 * @return {list of TailoredAi} the Tailored AIs
 * @throws {AcademicaiError} when the service refuses or sends something else
 */
export func tailoredAis(c as Client) as list of TailoredAi {
    def what as string init "tailoredAis";
    def data as json.Value init dataOf(
        send($c, "GET", "/tailored-ai/", noBody(), $what, true),
        $what);
    def out as list of TailoredAi init [];
    for (def i in 0..listAt($data, "", $what)) {
        $out[] = tailoredAiOf($data, "/" + convert.toString($i), $what);
    }
    return $out;
}

/**
 * Create a Tailored AI (`POST /api/v1/tailored-ai/`). Connect a ready
 * knowledge base with `connectKnowledgeBase`; chat with it through
 * `withTailoredAi`.
 *
 * @param c {Client} the client
 * @param name {string} its name, at most `MAX_NAME_CHARS`
 * @param summary {string} what it is for, at most `MAX_SUMMARY_CHARS`
 * @param systemPrompt {string} its instructions, at most `MAX_PROMPT_CHARS`
 * @return {TailoredAi} the new Tailored AI
 * @throws {AcademicaiError} when a field is blank or too long, or the service refuses
 * @example
 *   def ai as academicai.TailoredAi init academicai.createTailoredAi(
 *       $c, "Course helper", "Answers from the course notes.", "Answer from the notes only.");
 */
export func createTailoredAi(
    c as Client,
    name as string,
    summary as string,
    systemPrompt as string) as TailoredAi {
    checkField($name, MAX_NAME_CHARS, "createTailoredAi: the name");
    checkField($summary, MAX_SUMMARY_CHARS, "createTailoredAi: the summary");
    checkField($systemPrompt, MAX_PROMPT_CHARS, "createTailoredAi: the system prompt");
    def body as json.Value init json.map();
    $body = json.set($body, "/name", $name);
    $body = json.set($body, "/summary", $summary);
    $body = json.set($body, "/systemPrompt", $systemPrompt);
    def what as string init "createTailoredAi";
    def r as json.Value init send($c, "POST", "/tailored-ai/", jsonBody($body), $what, false);
    return tailoredAiOf(dataOf($r, $what), "", $what);
}

/**
 * One Tailored AI (`GET /api/v1/tailored-ai/{id}`).
 *
 * @param c {Client} the client
 * @param id {string} its id
 * @return {TailoredAi} the Tailored AI
 * @throws {AcademicaiError} status 404 when the client has no such Tailored AI
 */
export func tailoredAi(c as Client, id as string) as TailoredAi {
    def what as string init "tailoredAi " + shown($id);
    def path as string init "/tailored-ai/" + idOf($id, "a Tailored AI id");
    return tailoredAiOf(dataOf(send($c, "GET", $path, noBody(), $what, true), $what), "", $what);
}

/**
 * Change a Tailored AI (`PUT /api/v1/tailored-ai/{id}`, which updates only
 * the fields sent).
 *
 * @param c {Client} the client
 * @param id {string} its id
 * @param change {TailoredAiChange} the new values, `""` for those to keep
 * @return {TailoredAi} the Tailored AI as it is now
 * @throws {AcademicaiError} when the change is empty or a field too long, or the service refuses
 * @example
 *   $ai = academicai.updateTailoredAi($c, $ai.id, academicai.TailoredAiChange{
 *       name: "", summary: "", systemPrompt: "Answer in German."});
 */
export func updateTailoredAi(c as Client, id as string, change as TailoredAiChange) as TailoredAi {
    def path as string init "/tailored-ai/" + idOf($id, "a Tailored AI id");
    def body as json.Value init json.map();
    if ($change.name != "") {
        checkField($change.name, MAX_NAME_CHARS, "updateTailoredAi: the name");
        $body = json.set($body, "/name", $change.name);
    }
    if ($change.summary != "") {
        checkField($change.summary, MAX_SUMMARY_CHARS, "updateTailoredAi: the summary");
        $body = json.set($body, "/summary", $change.summary);
    }
    if ($change.systemPrompt != "") {
        checkField($change.systemPrompt, MAX_PROMPT_CHARS, "updateTailoredAi: the system prompt");
        $body = json.set($body, "/systemPrompt", $change.systemPrompt);
    }
    if (json.length($body) == 0) {
        fail("updateTailoredAi: the change sets no field");
    }
    def what as string init "updateTailoredAi " + shown($id);
    return tailoredAiOf(
        dataOf(send($c, "PUT", $path, jsonBody($body), $what, true), $what),
        "",
        $what);
}

/**
 * Delete a Tailored AI (`DELETE /api/v1/tailored-ai/{id}`), for good. Its
 * knowledge base stays.
 *
 * @param c {Client} the client
 * @param id {string} its id
 * @return {null} nothing
 * @throws {AcademicaiError} status 404 when the client has no such Tailored AI
 */
export func deleteTailoredAi(c as Client, id as string) as null {
    def path as string init "/tailored-ai/" + idOf($id, "a Tailored AI id");
    send($c, "DELETE", $path, noBody(), "deleteTailoredAi " + shown($id), true);
}

/**
 * Set the knowledge base a Tailored AI answers from (`POST
 * .../{id}/knowledge-base`), replacing the one it had. The knowledge base
 * must be `ready`: one still ingesting makes its chats fail.
 *
 * @param c {Client} the client
 * @param tailoredAiId {string} the Tailored AI
 * @param knowledgeBaseId {string} the knowledge base
 * @return {null} nothing
 * @throws {AcademicaiError} status 404 when either does not exist for the client
 */
export func connectKnowledgeBase(
    c as Client,
    tailoredAiId as string,
    knowledgeBaseId as string) as null {
    def path as string init "/tailored-ai/" + idOf($tailoredAiId, "a Tailored AI id") +
        "/knowledge-base";
    def body as json.Value init json.set(
        json.map(),
        "/knowledgeBaseId",
        idOf($knowledgeBaseId, "a knowledge base id"));
    send($c, "POST", $path, jsonBody($body), "connectKnowledgeBase " + shown($tailoredAiId), false);
}

/**
 * Take a Tailored AI's knowledge base away (`POST .../{id}/knowledge-base`
 * with `knowledgeBaseId` null). Its system prompt still applies.
 *
 * @param c {Client} the client
 * @param tailoredAiId {string} the Tailored AI
 * @return {null} nothing
 * @throws {AcademicaiError} status 404 when the client has no such Tailored AI
 */
export func disconnectKnowledgeBase(c as Client, tailoredAiId as string) as null {
    def path as string init "/tailored-ai/" + idOf($tailoredAiId, "a Tailored AI id") +
        "/knowledge-base";
    def body as json.Value init json.decode('{"knowledgeBaseId": null}');
    send(
        $c,
        "POST",
        $path,
        jsonBody($body),
        "disconnectKnowledgeBase " + shown($tailoredAiId),
        false);
}
