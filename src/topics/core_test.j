# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - white-box tests for the core topic, and the fake server the
# other overlays use. Spliced into academicai_test.j via include.

# credentials for the fake: never real ones
def const ID as string init "00000000-0000-0000-0000-000000000001";
def const SECRET as string init "test-secret-0123456789abcdefghijklmnopqrstuv";

# the headers the fake records
def const RECORDED as list of string init [
    "Accept",
    "Content-Type",
    "X-Client-ID",
    "X-Client-Secret",
    "X-Trace"
];

/**
 * A running fake Academic AI service.
 *
 * @field srv {httpd.Server} the server
 * @field base {string} its root URL
 * @field t {task of list of string} the task serving it; its result is every request seen
 */
def struct Fake {
    srv as httpd.Server,
    base as string,
    t as task of list of string
};

/**
 * Mark a call that should have thrown.
 *
 * @param what {string} what got through
 * @throws {Error} always, kind "missed"
 */
func missed(what as string) {
    throw Error{kind: "missed", message: $what};
}

/**
 * Start a fake service. An answer is looked up by `METHOD path?query#n` (the
 * n-th time that request comes, from 1), then `METHOD path?query`, then
 * `METHOD path`; it is the status, a newline, header lines `Name: value`, an
 * empty line and the body. A request with no answer gets 404; an answer
 * whose status is `SLEEP <ms>` waits that many milliseconds, then answers
 * 200 `{}`.
 *
 * @param answers {map of string to string} the answers
 * @return {Fake} the server
 */
func startFake(answers as map of string to string) {
    def srv as httpd.Server init httpd.listen("127.0.0.1:0");
    def base as string init "http://" + httpd.address($srv);
    def t as task of list of string init spawn {
        return serveFake($srv, $answers);
    };
    return Fake{srv: $srv, base: $base, t: $t};
}

/**
 * Serve requests until the server shuts down.
 *
 * @param srv {httpd.Server} the server
 * @param answers {map of string to string} the answers
 * @return {list of string} each request as `METHOD path?query|Header=value|...`, a newline and the
 *   body
 */
func serveFake(srv as httpd.Server, answers as map of string to string) {
    def seen as list of string init [];
    def count as map of string to int init {};
    while (true) {
        def req as httpd.Request;
        try {
            $req = httpd.accept($srv);
        } catch (e) {
            return $seen;
        }
        def target as string init httpd.path($req);
        if (httpd.rawQuery($req) != "") {
            $target = $target + "?" + httpd.rawQuery($req);
        }
        def key as string init httpd.method($req) + " " + $target;
        if (not maps.has($count, $key)) {
            $count[$key] = 0;
        }
        $count[$key] = $count[$key] + 1;
        def line as list of string init [$key];
        for (def h in RECORDED) {
            if (httpd.header($req, $h) != "") {
                $line[] = $h + "=" + httpd.header($req, $h);
            }
        }
        $seen[] = strings.join($line, "|") + "\n" + encoding.decode("utf-8", httpd.body($req));
        def spec as string init "404\nContent-Type: application/json\n\n" +
            '{"success": false, "message": "no answer for ' + $key + '"}';
        def nth as string init $key + "#" + convert.toString($count[$key]);
        if (maps.has($answers, $nth)) {
            $spec = $answers[$nth];
        } elseif (maps.has($answers, $key)) {
            $spec = $answers[$key];
        } elseif (maps.has($answers, httpd.method($req) + " " + httpd.path($req))) {
            $spec = $answers[httpd.method($req) + " " + httpd.path($req)];
        }
        def split as int init strings.indexOf($spec, "\n\n");
        def head as list of string init strings.split($spec[..$split], "\n");
        for (def h in $head[1..]) {
            def at as int init strings.indexOf($h, ": ");
            httpd.setHeader($req, $h[..$at], $h[$at + 2..]);
        }
        if (strings.startsWith($head[0], "SLEEP ")) {
            time.sleep(time.fromMilliseconds(convert.toInt($head[0][len("SLEEP ")..])));
            httpd.respond($req, 200, '{}');
        } else {
            httpd.respond($req, convert.toInt($head[0]), $spec[$split + 2..]);
        }
    }
}

/**
 * Stop a fake and return what it saw.
 *
 * @param f {Fake} the fake
 * @return {list of string} the requests
 */
func stopFake(f as Fake) {
    httpd.shutdown($f.srv);
    return task.wait($f.t);
}

/**
 * A client of a fake, with the test credentials.
 *
 * @param f {Fake} the fake
 * @return {Client} the client
 */
func fakeClient(f as Fake) {
    return client($f.base, ID, SECRET);
}

/**
 * A JSON answer.
 *
 * @param status {int} the status
 * @param body {string} the JSON
 * @return {string} the answer for `startFake`
 */
func answer(status as int, body as string) {
    return convert.toString($status) + "\nContent-Type: application/json\n\n" + $body;
}

/**
 * The first line of a seen request: method, target and headers.
 *
 * @param seen {string} the request
 * @return {string} `METHOD path?query|Header=value|...`
 */
func headOf(seen as string) {
    return $seen[..strings.indexOf($seen, "\n")];
}

/**
 * The body of a seen request, as text.
 *
 * @param seen {string} the request
 * @return {string} the body
 */
func rawBodyOf(seen as string) {
    return $seen[strings.indexOf($seen, "\n") + 1..];
}

/**
 * The body of a seen request, as JSON.
 *
 * @param seen {string} the request
 * @return {json.Value} the body
 */
func bodyOf(seen as string) {
    return json.decode(rawBodyOf($seen));
}

/**
 * An AcademicaiError with nothing set, for a test that missed its throw.
 *
 * @return {AcademicaiError} the error
 */
func noError() {
    return AcademicaiError{kind: "", message: "", status: 0, code: "", path: "", retryAfterMs: 0};
}

/**
 * Run `call` and return the AcademicaiError it must throw.
 *
 * @param c {Client} the client
 * @param method {string} the method
 * @param path {string} the path
 * @return {AcademicaiError} the error
 */
func callError(c as Client, method as string, path as string) {
    try {
        call($c, $method, $path, json.decode("null"));
    } catch (e) {
        def err as AcademicaiError init $e;
        return $err;
    }
    missed($method + " " + $path);
    return noError();
}

/**
 * Run `client` and return the AcademicaiError it must throw.
 *
 * @param url {string} the base URL
 * @param id {string} the client id
 * @param secret {string} the secret
 * @return {AcademicaiError} the error
 */
func clientError(url as string, id as string, secret as string) {
    try {
        client($url, $id, $secret);
    } catch (e) {
        def err as AcademicaiError init $e;
        return $err;
    }
    missed("client " + $url);
    return noError();
}

func testClientKeepsTheRootWithoutItsTrailingSlash() {
    def c as Client init client("https://ai.example.org/", ID, SECRET);
    testing.assertEqual($c.baseUrl, "https://ai.example.org");
    testing.assertEqual(
        client("https://example.org/ai//", ID, SECRET).baseUrl,
        "https://example.org/ai");
    testing.assertEqual($c.timeoutMs, DEFAULT_TIMEOUT_MS);
    testing.assertEqual($c.retries, DEFAULT_RETRIES);
    testing.assertEqual($c.maxBytes, DEFAULT_MAX_BYTES);
}

func testClientRefusesAMalformedUrl() {
    for (def url in [
        "",
        "ai.example.org",
        "ftp://ai.example.org",
        "https://ai.example.org?x=1",
        "https://ai.example.org:0",
        "https://ai.example.org/../x",
        "https://exa mple.org"
    ]) {
        def e as AcademicaiError init clientError($url, ID, SECRET);
        testing.assertEqual($e.kind, "academicai");
        testing.assertEqual($e.status, 0);
        testing.assertContains($e.message, "a base URL is");
    }
}

func testClientRefusesTheVersionPrefixInTheUrl() {
    for (def url in [
        "https://ai.example.org/api/v1",
        "https://ai.example.org/api/v1/",
        "https://ai.example.org/x/api/v2"
    ]) {
        def e as AcademicaiError init clientError($url, ID, SECRET);
        testing.assertContains($e.message, "without /api/v1");
    }
}

func testClientRefusesBadCredentialsWithoutShowingThem() {
    testing.assertContains(
        clientError("https://a.org", "", SECRET).message,
        "the client id is blank");
    testing.assertContains(
        clientError("https://a.org", ID, "   ").message,
        "the client secret is blank");
    testing.assertContains(clientError("https://a.org", ID, " s3cret ").message, "white space");
    def e as AcademicaiError init clientError("https://a.org", ID, "s3cret\nX-Evil: 1");
    testing.assertContains($e.message, "control character");
    testing.assertFalse(strings.contains($e.message, "s3cret"));
}

func testWithHeaderRefusesTheClientsOwnHeaders() {
    def c as Client init client("https://a.org", ID, SECRET);
    for (def name in ["X-Client-Secret", "x-client-id", "Content-Type", "HOST"]) {
        try {
            withHeader($c, $name, "x");
            missed($name);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
    }
    $c = withHeader(withHeader($c, "X-Trace", "a"), "x-trace", "b");
    testing.assertEqual(len($c.headers), 1);
    testing.assertEqual($c.headers["x-trace"], "b");
}

func testBuildersCheckTheirRanges() {
    def c as Client init client("https://a.org", ID, SECRET);
    testing.assertEqual(withTimeout($c, 1000).timeoutMs, 1000);
    testing.assertEqual(withRetries($c, 0).retries, 0);
    testing.assertEqual(withMaxBytes($c, 65536).maxBytes, 65536);
    testing.assertTrue(withPlainHttp($c).allowPlainHttp);
    def refused as int init 0;
    for (def n in [999, 86400001]) {
        try {
            withTimeout($c, $n);
        } catch (e) {
            $refused = $refused + 1;
        }
    }
    for (def n in [-1, 11]) {
        try {
            withRetries($c, $n);
        } catch (e) {
            $refused = $refused + 1;
        }
    }
    try {
        withMaxBytes($c, 65535);
    } catch (e) {
        $refused = $refused + 1;
    }
    testing.assertEqual($refused, 5);
}

func testPlainHttpToAnotherMachineIsRefusedBeforeSending() {
    def c as Client init client("http://ai.example.org", ID, SECRET);
    def e as AcademicaiError init callError($c, "GET", "/llm/models");
    testing.assertContains($e.message, "in clear");
    testing.assertEqual($e.status, 0);
}

func testModelsReadsTheReplyAndSendsTheCredentials() {
    def f as Fake init startFake({"GET /api/v1/llm/models": answer(200, MODELS)});
    def ms as list of Model init models(fakeClient($f));
    def seen as list of string init stopFake($f);
    testing.assertEqual(len($ms), 2);
    testing.assertEqual($ms[0].id, "gpt-5-large");
    testing.assertEqual($ms[0].contextWindow, 200000);
    testing.assertEqual($ms[0].outputTokenLimit, 100000);
    testing.assertEqual($ms[0].inputCost, 0.00125);
    testing.assertEqual($ms[0].outputCost, 0.01);
    testing.assertEqual(len($ms[0].costs), 4);
    testing.assertEqual($ms[0].costs[3].costType, "per_tool_call");
    testing.assertEqual($ms[0].costs[3].cost, 0.005);
    testing.assertEqual($ms[1].id, "mistral-large-2411");
    testing.assertEqual($ms[1].inputCost, 0.0);
    testing.assertEqual(len($ms[1].costs), 0);
    testing.assertEqual(len($seen), 1);
    testing.assertEqual(
        headOf($seen[0]),
        "GET /api/v1/llm/models|Accept=application/json|X-Client-ID=" + ID + "|X-Client-Secret=" +
            SECRET);
}

func testModelsRefusesAMalformedReply() {
    for (def body in [
        '{"success": true}',
        '{"data": {"modelName": "x"}}',
        '{"data": [{"contextWindow": 1}]}',
        '{"data": [{"modelName": "x", "contextWindow": "big"}]}',
        '{"data": [{"modelName": "x", "costs": [{"costType": "input_tokens", "cost": "1"}]}]}',
        'not json'
    ]) {
        def f as Fake init startFake({"GET /api/v1/llm/models": answer(200, $body)});
        try {
            models(fakeClient($f));
            missed($body);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
        stopFake($f);
    }
}

func testSuccessFalseOnA2xxIsAnError() {
    def f as Fake init startFake({"GET /api/v1/llm/models": answer(200, KB_UNAVAILABLE)});
    def e as AcademicaiError init callError(fakeClient($f), "GET", "/llm/models");
    stopFake($f);
    testing.assertEqual($e.status, 200);
    testing.assertEqual($e.code, "603");
    testing.assertEqual($e.path, "/api/v1/llm/models");
    testing.assertEqual(
        $e.message,
        "academicai: call GET \"/llm/models\": Knowledge base is not ready (HTTP 200, code 603)");
}

func testErrorBodiesOfEveryShape() {
    def f as Fake init startFake({
        "GET /api/v1/a": answer(422, FASTAPI_DETAIL),
        "GET /api/v1/v": answer(400, VALIDATION),
        "GET /api/v1/b": "401\nContent-Type: text/plain\n\nInvalid client credentials",
        "GET /api/v1/c": "403\nContent-Type: text/html\n\n<html><body>Forbidden</body></html>",
        "GET /api/v1/d": answer(
            404,
            '{"error": {"message": "Tailored AI not found", "code": "NOT_FOUND"}}'),
        "GET /api/v1/e": answer(400, '{"error": "toDate is before fromDate"}')
    });
    def c as Client init fakeClient($f);
    def a as AcademicaiError init callError($c, "GET", "/a");
    def b as AcademicaiError init callError($c, "GET", "/b");
    def h as AcademicaiError init callError($c, "GET", "/c");
    def d as AcademicaiError init callError($c, "GET", "/d");
    def x as AcademicaiError init callError($c, "GET", "/e");
    def v as AcademicaiError init callError($c, "GET", "/v");
    stopFake($f);
    testing.assertEqual(
        $v.message,
        "academicai: call GET \"/v\": messages: Field required (HTTP 400, code 404)");
    testing.assertEqual($v.code, "404");
    testing.assertContains($a.message, "Field required; Field required (HTTP 422)");
    testing.assertContains($b.message, "Invalid client credentials (HTTP 401)");
    testing.assertEqual($b.status, 401);
    testing.assertContains($h.message, ": Forbidden (HTTP 403)");
    testing.assertFalse(strings.contains($h.message, "<html>"));
    testing.assertContains($d.message, "Tailored AI not found (HTTP 404, code NOT_FOUND)");
    testing.assertEqual($d.code, "NOT_FOUND");
    testing.assertContains($x.message, "toDate is before fromDate (HTTP 400)");
}

func testTheSecretIsMaskedInTheServicesText() {
    def f as Fake init startFake({
        "GET /api/v1/a": answer(401, '{"message": "secret ' + SECRET + ' is revoked"}'),
        "GET /api/v1/b": answer(200, 'echo ' + SECRET)
    });
    def c as Client init fakeClient($f);
    def a as AcademicaiError init callError($c, "GET", "/a");
    def b as AcademicaiError init callError($c, "GET", "/b");
    stopFake($f);
    testing.assertContains($a.message, "secret *** is revoked");
    testing.assertFalse(strings.contains($b.message, SECRET));
}

func testARepeatableRequestIsRetriedOn5xx() {
    def f as Fake init startFake({
        "GET /api/v1/llm/models#1": "503\nRetry-After-Ms: 1\n\n",
        "GET /api/v1/llm/models#2": "408\nRetry-After-Ms: 1\n\n",
        "GET /api/v1/llm/models#3": answer(200, MODELS)
    });
    testing.assertEqual(len(models(fakeClient($f))), 2);
    testing.assertEqual(len(stopFake($f)), 3);
}

func testAPostIsRetriedOnlyOn429() {
    def f as Fake init startFake({
        "POST /api/v1/x#1": "429\nRetry-After-Ms: 1\n\n",
        "POST /api/v1/x#2": answer(200, '{"success": true}'),
        "POST /api/v1/y": "503\nRetry-After-Ms: 1\n\n"
    });
    def c as Client init fakeClient($f);
    call($c, "POST", "/x", json.decode('{"a": 1}'));
    def e as AcademicaiError init AcademicaiError{
        kind: "",
        message: "",
        status: 0,
        code: "",
        path: "",
        retryAfterMs: 0
    };
    try {
        call($c, "POST", "/y", json.decode("null"));
        missed("POST /y");
    } catch (err) {
        $e = $err;
    }
    def seen as list of string init stopFake($f);
    testing.assertEqual($e.status, 503);
    testing.assertEqual(len($seen), 3);
    testing.assertEqual(
        headOf($seen[0]),
        "POST /api/v1/x|Accept=application/json|Content-Type=application/json|X-Client-ID=" + ID +
            "|X-Client-Secret=" + SECRET);
    testing.assertEqual(rawBodyOf($seen[0]), '{"a":1}');
    testing.assertEqual(
        headOf($seen[2]),
        "POST /api/v1/y|Accept=application/json|X-Client-ID=" + ID + "|X-Client-Secret=" + SECRET);
}

func testALongRetryAfterIsNotWaitedFor() {
    def f as Fake init startFake({"GET /api/v1/llm/models": "429\nRetry-After: 120\n\n"});
    def e as AcademicaiError init callError(fakeClient($f), "GET", "/llm/models");
    testing.assertEqual(len(stopFake($f)), 1);
    testing.assertEqual($e.status, 429);
    testing.assertEqual($e.retryAfterMs, 120000);
}

func testNoRetriesLeftGivesTheLastError() {
    def f as Fake init startFake({"GET /api/v1/llm/models": "500\nRetry-After-Ms: 1\n\n"});
    def e as AcademicaiError init callError(withRetries(fakeClient($f), 1), "GET", "/llm/models");
    testing.assertEqual(len(stopFake($f)), 2);
    testing.assertEqual($e.status, 500);
}

func testADeadlineIsATimeout() {
    def f as Fake init startFake({"GET /api/v1/slow": "SLEEP 1500\n\n"});
    try {
        call(
            withRetries(withTimeout(fakeClient($f), 1000), 0),
            "GET",
            "/slow",
            json.decode("null"));
        missed("slow");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        testing.assertContains($e.message, "no reply within 1000 ms");
    }
    stopFake($f);
}

func testAReplyOverTheCapIsALimit() {
    def f as Fake init startFake({
        "GET /api/v1/big": answer(200, '{"data": "' + strings.replicate("x", 70000) + '"}')
    });
    try {
        call(withMaxBytes(fakeClient($f), 65536), "GET", "/big", json.decode("null"));
        missed("big");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
    }
    stopFake($f);
}

func testANetworkFailurePassesOnUnchanged() {
    def f as Fake init startFake({});
    def c as Client init withRetries(fakeClient($f), 0);
    stopFake($f);
    try {
        call($c, "GET", "/llm/models", json.decode("null"));
        missed("closed port");
    } catch (e) {
        testing.assertEqual($e.kind, "net");
    }
}

func testCallChecksTheMethodAndPath() {
    def c as Client init client("https://a.org", ID, SECRET);
    testing.assertContains(callError($c, "HEAD", "/x").message, "the method is");
    for (def path in ["x", "//x", "/a/../b", "/a/%2e%2e/b", "/a b", "/a#b"]) {
        testing.assertContains(callError($c, "GET", $path).message, "the path starts with");
    }
}

func testCallReturnsTheWholeReply() {
    def f as Fake init startFake({"GET /api/v1/llm/models": answer(200, MODELS)});
    def r as json.Value init call(fakeClient($f), "GET", "/llm/models", json.decode("null"));
    stopFake($f);
    testing.assertEqual(json.asString($r, "/message"), "Models list retrieved successfully");
}

func testWithTlsKeepsTheOptions() {
    def c as Client init client("https://a.org", ID, SECRET);
    testing.assertFalse($c.tls.skipVerify);
    def tls as net.TLSOptions init net.TLSOptions{skipVerify: true};
    testing.assertTrue(withTls($c, $tls).tls.skipVerify);
}

func testAHostOrPathNamedApiIsNoVersionPrefix() {
    def urls as list of string init [
        "http://api",
        "http://api:8080",
        "https://x.org/api",
        "https://x.org/v1/api"
    ];
    for (def url in $urls) {
        testing.assertEqual(client($url, ID, SECRET).baseUrl, $url);
    }
}

func testASecretEchoedWithJsonEscapesIsMaskedToo() {
    for (def secret in ['ab"cd\ef-0123456789', "s\u00e9cret-0123456789"]) {
        def f as Fake init startFake({
            "GET /api/v1/a": answer(
                401,
                json.encode(json.set(json.map(), "/message", "secret " + $secret + " revoked"))),
            "GET /api/v1/b": answer(
                401,
                '{"message": "no", "code": ' + json.encode(json.scalar($secret)) + '}')
        });
        def c as Client init client($f.base, ID, $secret);
        def a as AcademicaiError init callError($c, "GET", "/a");
        def b as AcademicaiError init callError($c, "GET", "/b");
        stopFake($f);
        testing.assertContains($a.message, "secret *** revoked");
        testing.assertFalse(strings.contains($a.message, $secret));
        testing.assertEqual($b.code, "***");
        testing.assertFalse(strings.contains($b.message, $secret));
    }
}

func testAPatchIsNotRetriedOn5xx() {
    def f as Fake init startFake({"PATCH /api/v1/x": "503\nRetry-After-Ms: 1\n\n"});
    def e as AcademicaiError init callError(fakeClient($f), "PATCH", "/x");
    testing.assertEqual($e.status, 503);
    testing.assertEqual(len(stopFake($f)), 1);
}

func testARetryHeaderWithLeadingZerosIsReadByValue() {
    testing.assertEqual(waitOf("00000000000001", 1), 1);
    def f as Fake init startFake({
        "GET /api/v1/llm/models#1": "429\nRetry-After-Ms: 00000000000001\n\n",
        "GET /api/v1/llm/models#2": answer(200, MODELS)
    });
    testing.assertEqual(len(models(fakeClient($f))), 2);
    testing.assertEqual(len(stopFake($f)), 2);
}

func testANetworkFailureBeforeSendingIsRetried() {
    def f as Fake init startFake({});
    def c as Client init fakeClient($f);
    stopFake($f);
    for (def retries in [0, 1]) {
        def t0 as int init time.unixMilliseconds(time.now());
        try {
            call(withRetries($c, $retries), "GET", "/llm/models", json.decode("null"));
            missed("closed port");
        } catch (e) {
            testing.assertEqual($e.kind, "net");
        }
        def took as int init time.unixMilliseconds(time.now()) - $t0;
        # a retry waits backoff(0) first
        if ($retries == 0) {
            testing.assertTrue($took < backoff(0));
        } else {
            testing.assertTrue($took >= backoff(0));
        }
    }
}
