# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - core: the client and its settings, the HTTP exchange with its
# deadline, cap and retries, the reply envelope, errors, JSON readers,
# `models` and `call`. Spliced into academicai.j via include.

/** The path every endpoint of this API version hangs below. */
export def const API_PREFIX as string init "/api/v1";

/**
 * How long one attempt may take, in milliseconds: 10 minutes, for a reasoning model's long answer.
 */
export def const DEFAULT_TIMEOUT_MS as int init 600000;

/** How many times a failed attempt is retried (see `withRetries` for which). */
export def const DEFAULT_RETRIES as int init 2;

/** The largest reply read, in bytes: 32 MiB. */
export def const DEFAULT_MAX_BYTES as int init 33554432;

# the first retry's wait without a retry-after, doubled each time up to MAX_BACKOFF_MS
def const BACKOFF_MS as int init 500;
def const MAX_BACKOFF_MS as int init 8000;

# a server asking to wait longer than this is not retried: the error is thrown
def const MAX_RETRY_WAIT_MS as int init 60000;

# the longest wait a retry header is read as, about 31 years: more is cut to it
def const MAX_NAMED_WAIT_MS as int init 1000000000000;

# the generic error kinds, passed on unchanged
def const GENERIC_KINDS as list of string init ["limit", "timeout", "closed", "cancelled", "net"];

# what an error message never shows: control characters and the bidi controls
# that reorder a terminal line
def const UNSHOWN as string init '[\x00-\x1f\x7f-\x9f\x{061c}\x{200b}-\x{200f}' +
    '\x{2028}-\x{202e}\x{2060}-\x{2069}\x{feff}]';

# a base URL: http(s), a host, an optional port and plain path segments
def const URL_FORM as string init '^(https?)://' +
    '(\[[0-9A-Fa-f:.]+\]|' +
    '[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*)' +
    '(:([0-9]{1,5}))?(/[A-Za-z0-9._~-]+)*$';

# an HTTP header name
def const HEADER_NAME as string init '^[A-Za-z0-9!#$%&*+.^_`|~-]{1,64}$';

# the headers the client sets itself, which withHeader refuses
def const OWN_HEADERS as list of string init [
    "x-client-id",
    "x-client-secret",
    "content-type",
    "content-length",
    "host"
];

# the hosts plain http is allowed to without `withPlainHttp`
def const LOOPBACK as list of string init ["127.0.0.1", "localhost", "[::1]"];

/**
 * How to reach the API and who is asking. Build it with `client`, change it
 * with the `with*` functions. It holds the client secret: do not print it.
 *
 * @field baseUrl {string} the service's URL without a trailing slash and without `/api/v1`
 * @field clientId {string} the API client's id, sent as `X-Client-ID`
 * @field clientSecret {string} one of the API client's secrets, sent as `X-Client-Secret`
 * @field headers {map of string to string} more headers sent with every request
 * @field tls {net.TLSOptions} certificate checks for an `https` URL
 * @field allowPlainHttp {bool} whether plain `http` to another machine is allowed (the secret then
 *   crosses the network in clear)
 * @field timeoutMs {int} how long one attempt may take
 * @field retries {int} how many times a failed attempt is retried
 * @field maxBytes {int} the largest reply read
 */
export def struct Client {
    baseUrl as string,
    clientId as string,
    clientSecret as string,
    headers as map of string to string,
    tls as net.TLSOptions,
    allowPlainHttp as bool,
    timeoutMs as int,
    retries as int,
    maxBytes as int
};

/**
 * An error of this deck: a request the service refused, a reply that is not
 * what the API sends, a service that cannot be reached, or an argument
 * refused before sending. Every throw of kind `"academicai"` is this struct.
 *
 * @field kind {string} always "academicai"
 * @field message {string} `academicai: <request>: <why>`, with `(HTTP nnn)` when the service
 *   answered
 * @field status {int} the HTTP status, 0 when no service answered or the deck refused locally
 * @field code {string} the error code the service sent, such as `603`; `""` when it sent none
 * @field path {string} the request's path, such as `/api/v1/llm/chat`; `""` when the deck refused
 *   locally
 * @field retryAfterMs {int} how long the service asked to wait (`retry-after-ms`, else
 *   `retry-after` in seconds or as an HTTP date), in milliseconds; 0 when it named no wait
 */
export def struct AcademicaiError {
    kind as string,
    message as string,
    status as int,
    code as string,
    path as string,
    retryAfterMs as int
};

/**
 * Throw an AcademicaiError that no service answered.
 *
 * @param message {string} what went wrong, without the `academicai: ` prefix
 * @throws {AcademicaiError} kind "academicai", always
 */
func fail(message as string) {
    throw AcademicaiError{
        kind: "academicai",
        message: "academicai: " + $message,
        status: 0,
        code: "",
        path: "",
        retryAfterMs: 0
    };
}

/**
 * Throw a reached cap: kind "limit".
 *
 * @param message {string} what was over the cap, without the `academicai: ` prefix
 * @throws {Error} kind "limit", always
 */
func failLimit(message as string) {
    throw Error{kind: "limit", message: "academicai: " + $message};
}

/**
 * Server-controlled text made safe for a message: control and bidi
 * characters as `?`, at most a number of characters.
 *
 * @param s {string} the text
 * @param most {int} the most characters kept
 * @return {string} the text
 */
func cleaned(s as string, most as int) {
    def text as string init $s;
    if (len($text) > $most) {
        $text = $text[..$most] + "...";
    }
    return regex.replace(UNSHOWN, $text, "?");
}

/**
 * Server text with the client's secret masked, should the service echo it.
 *
 * @param s {string} the text
 * @param secret {string} the client's secret
 * @return {string} the text
 */
func unsecret(s as string, secret as string) {
    if ($secret == "") {
        return $s;
    }
    return strings.replace($s, $secret, "***");
}

/**
 * Text quoted for an error message.
 *
 * @param s {string} the text
 * @return {string} the text in double quotes, cleaned and cut at 200 characters
 */
func shown(s as string) {
    return "\"" + cleaned($s, 200) + "\"";
}

/**
 * Refuse an int outside a range.
 *
 * @param value {int} the value
 * @param low {int} the smallest allowed
 * @param high {int} the largest allowed
 * @param what {string} what the value is
 */
func checkRange(value as int, low as int, high as int, what as string) {
    if ($value < $low or $value > $high) {
        fail(io.sprintf("%s must be %d to %d, got %d", $what, $low, $high, $value));
    }
}

/**
 * Refuse a header value that would break the request: a control
 * character, or more than 4096 characters. The value is not shown, it may
 * be the secret.
 *
 * @param value {string} the value
 * @param what {string} what it is
 */
func checkHeaderValue(value as string, what as string) {
    if (len($value) > 4096 or regex.matches('[\x00-\x1f\x7f]', $value)) {
        fail($what + " holds a control character or is over 4096 characters");
    }
}

/**
 * A credential checked: not blank, no control character, at most 4096
 * characters. The value is not shown.
 *
 * @param value {string} the credential
 * @param what {string} what it is
 * @return {string} the credential, unchanged
 */
func credentialOf(value as string, what as string) {
    if (strings.trim($value) == "") {
        fail($what + " is blank");
    }
    if ($value != strings.trim($value)) {
        fail($what + " starts or ends with white space");
    }
    checkHeaderValue($value, $what);
    return $value;
}

/**
 * A base URL without trailing slashes, refused when it is not an absolute
 * http(s) URL without query or fragment, or when it already ends in the
 * API's version prefix.
 *
 * @param url {string} the URL
 * @return {string} the URL
 */
func baseOf(url as string) {
    def base as string init $url;
    while (strings.endsWith($base, "/")) {
        $base = $base[..len($base) - 1];
    }
    def m as regex.Match init regex.find(URL_FORM, $base);
    if ($m.start < 0 or regex.matches('/\.+(/|$)', $base) or
        ($m.groups[6] != "" and
        (convert.toInt($m.groups[6]) < 1 or convert.toInt($m.groups[6]) > 65535))) {
        fail("a base URL is http(s)://host[:port][/path], port 1 to 65535, " +
            "the path plain segments, got " + shown($url));
    }
    # the path after the host and port, so a host named `api` is no prefix
    def path as string init $base[len($m.groups[0]) + 3 + len($m.groups[1]) + len($m.groups[5])..];
    if (regex.matches('/api/v[0-9]+$', $path)) {
        fail("a base URL is the service's root, without /api/v1: got " + shown($url));
    }
    return $base;
}

/**
 * A client for an Academic AI service. There is no default URL: give the
 * service's root, which the API's paths (`/api/v1/...`) hang below. Plain
 * `http` to another machine is refused when a request is sent: add
 * `withPlainHttp`.
 *
 * @param baseUrl {string} the service's root URL, such as `https://ai.example.org`
 * @param clientId {string} the API client's id
 * @param clientSecret {string} one of the API client's secrets
 * @return {Client} the client
 * @throws {AcademicaiError} when the URL is malformed or a credential is blank or holds a control
 *   character
 * @example
 *   def c as academicai.Client init academicai.client(
 *       os.getEnv("ACADEMICAI_URL"),
 *       os.getEnv("ACADEMICAI_CLIENT_ID"),
 *       os.getEnv("ACADEMICAI_CLIENT_SECRET"));
 */
export func client(baseUrl as string, clientId as string, clientSecret as string) as Client {
    return Client{
        baseUrl: baseOf($baseUrl),
        clientId: credentialOf($clientId, "the client id"),
        clientSecret: credentialOf($clientSecret, "the client secret"),
        headers: {},
        tls: net.TLSOptions{},
        allowPlainHttp: false,
        timeoutMs: DEFAULT_TIMEOUT_MS,
        retries: DEFAULT_RETRIES,
        maxBytes: DEFAULT_MAX_BYTES
    };
}

/**
 * The client sending one more header with every request. The headers the
 * client sets itself (`X-Client-ID`, `X-Client-Secret`, `Content-Type`,
 * `Content-Length`, `Host`) are refused. A name given again, in any case,
 * replaces the earlier value; `Accept` replaces the client's own.
 *
 * @param c {Client} the client
 * @param name {string} the header name
 * @param value {string} its value
 * @return {Client} the client
 */
export func withHeader(c as Client, name as string, value as string) as Client {
    if (not regex.matches(HEADER_NAME, $name)) {
        fail("a header name is 1 to 64 token characters, got " + shown($name));
    }
    if (lists.contains(OWN_HEADERS, strings.lower($name))) {
        fail("the client sets " + shown($name) + " itself");
    }
    checkHeaderValue($value, "the header " + shown($name));
    # one header per name: the same name in another case replaces it
    def kept as map of string to string init {};
    for (def k in $c.headers) {
        if (strings.lower($k) != strings.lower($name)) {
            $kept[$k] = $c.headers[$k];
        }
    }
    $kept[$name] = $value;
    $c.headers = $kept;
    return $c;
}

/**
 * The client allowed to use plain `http` to another machine. The secret
 * and every prompt cross the network in clear.
 *
 * @param c {Client} the client
 * @return {Client} the client
 */
export func withPlainHttp(c as Client) as Client {
    $c.allowPlainHttp = true;
    return $c;
}

/**
 * The client with certificate options for `https`: `caCert` for a service
 * with a certificate from a private CA.
 *
 * @param c {Client} the client
 * @param tls {net.TLSOptions} the options (`caCert`, `skipVerify`)
 * @return {Client} the client
 */
export func withTls(c as Client, tls as net.TLSOptions) as Client {
    $c.tls = $tls;
    return $c;
}

/**
 * The client with another deadline for each attempt of a request.
 *
 * @param c {Client} the client
 * @param ms {int} 1000 to 86400000 milliseconds
 * @return {Client} the client
 */
export func withTimeout(c as Client, ms as int) as Client {
    checkRange($ms, 1000, 86400000, "the timeout");
    $c.timeoutMs = $ms;
    return $c;
}

/**
 * The client retrying a failed attempt another number of times. A request
 * that changes nothing or is safe to repeat (`GET`, `PUT`, `DELETE`) is
 * retried on 408, 429 and 5xx; a `POST` or `PATCH` (a chat, which is
 * billed, or one that creates something: a knowledge base, a Tailored AI,
 * an upload, an ingestion) only on 429, since a 5xx may come after the
 * service carried it out. Either is retried on a network failure before the
 * request was sent.
 *
 * @param c {Client} the client
 * @param n {int} 0 (no retries) to 10
 * @return {Client} the client
 */
export func withRetries(c as Client, n as int) as Client {
    checkRange($n, 0, 10, "the retries");
    $c.retries = $n;
    return $c;
}

/**
 * The client with another cap on replies.
 *
 * @param c {Client} the client
 * @param most {int} 65536 to 1073741824 bytes
 * @return {Client} the client
 */
export func withMaxBytes(c as Client, most as int) as Client {
    checkRange($most, 65536, 1073741824, "the largest reply");
    $c.maxBytes = $most;
    return $c;
}

/**
 * Refuse plain http to another machine without `allowPlainHttp`, and a
 * client whose fields were changed by hand to something malformed.
 *
 * @param c {Client} the client
 */
func checkClient(c as Client) {
    def m as regex.Match init regex.find(URL_FORM, $c.baseUrl);
    if ($m.start < 0) {
        fail("the client's base URL was changed to " + shown($c.baseUrl) + ": use client");
    }
    if ($m.groups[0] == "http" and not $c.allowPlainHttp and
        not lists.contains(LOOPBACK, strings.lower($m.groups[1]))) {
        fail("plain http to " + shown($m.groups[1]) +
            " would send the secret and the prompts in clear: use https, or withPlainHttp");
    }
    credentialOf($c.clientId, "the client id");
    credentialOf($c.clientSecret, "the client secret");
}

/**
 * The headers of every request.
 *
 * @param c {Client} the client
 * @param contentType {string} the body's type, `""` for no body
 * @return {map of string to string} the headers
 */
func headersOf(c as Client, contentType as string) {
    def h as map of string to string init {};
    def accept as bool init false;
    for (def k in $c.headers) {
        $h[$k] = $c.headers[$k];
        $accept = $accept or strings.lower($k) == "accept";
    }
    if (not $accept) {
        $h["Accept"] = "application/json";
    }
    $h["X-Client-ID"] = $c.clientId;
    $h["X-Client-Secret"] = $c.clientSecret;
    if ($contentType != "") {
        $h["Content-Type"] = $contentType;
    }
    return $h;
}

/**
 * A request body and its type, `""` and empty bytes for none.
 *
 * @field data {bytes} the body
 * @field contentType {string} its `Content-Type`, `""` for no body
 */
def struct Body {
    data as bytes,
    contentType as string
};

/**
 * No body.
 *
 * @return {Body} an empty body
 */
func noBody() {
    return Body{data: encoding.encode("utf-8", ""), contentType: ""};
}

/**
 * A JSON body.
 *
 * @param v {json.Value} the document
 * @return {Body} the body
 */
func jsonBody(v as json.Value) {
    return Body{data: encoding.encode("utf-8", json.encode($v)), contentType: "application/json"};
}

/**
 * One attempt of a request: the response, or the network failure that
 * kept the request from the service.
 *
 * @field response {http.BytesResponse} the response, any status; empty when `failed`
 * @field failed {bool} whether the request never reached the service (a `net.NetError` with `sent`
 *   false), so another attempt is safe
 * @field error {net.NetError} that failure, passed on as it is when no retry is left
 */
def struct Attempt {
    response as http.BytesResponse,
    failed as bool,
    error as net.NetError
};

/**
 * Send one attempt of a request within the deadline. A network failure
 * before the whole request was written (`net.NetError` with `sent` false)
 * is returned as `failed`, to be retried. Thrown: a network failure after
 * the request was sent (kind "net", unchanged: the service may have carried
 * it out), a deadline, a cap, a reply cut off mid-way (kind "closed") and a
 * malformed reply (as an AcademicaiError).
 *
 * @param c {Client} the client
 * @param method {string} the HTTP method
 * @param url {string} the URL
 * @param body {Body} the body
 * @param what {string} the request, for messages
 * @return {Attempt} the response or the failure
 */
func exchange(c as Client, method as string, url as string, body as Body, what as string) {
    def headers as map of string to string init headersOf($c, $body.contentType);
    def timeoutMs as int init $c.timeoutMs;
    def maxBytes as int init $c.maxBytes;
    def tls as net.TLSOptions init $c.tls;
    def data as bytes init $body.data;
    def t as task of http.BytesResponse init spawn {
        return http.sendBytes(
            $method,
            $url,
            $headers,
            $data,
            httpOptions($timeoutMs, $maxBytes, $tls));
    };
    def none as http.BytesResponse;
    def noError as net.NetError;
    try {
        return Attempt{response: task.waitTimeout($t, $timeoutMs), failed: false, error: $noError};
    } catch (e) {
        if ($e.kind == "net") {
            def ne as net.NetError init $e;
            if ($ne.sent) {
                throw $ne;
            }
            return Attempt{response: $none, failed: true, error: $ne};
        }
        if ($e.kind == "cancelled") {
            task.cancel($t);
            task.discard($t);
            throw $e;
        }
        if ($e.kind == "timeout") {
            task.cancel($t);
            task.discard($t);
            throw Error{
                kind: "timeout",
                message: io.sprintf("academicai: %s: no reply within %d ms", $what, $timeoutMs)
            };
        }
        if ($e.kind == "limit") {
            failLimit(io.sprintf("%s: the reply is over %d bytes", $what, $maxBytes));
        }
        if ($e.kind == "closed") {
            throw Error{
                kind: "closed",
                message: "academicai: " + $what + ": the service closed the connection: " +
                    cleaned($e.message, 300)
            };
        }
        if ($e.kind == "http") {
            fail($what + ": " + shown($c.baseUrl) + " sent no valid reply: " +
                cleaned($e.message, 300));
        }
        fail($what + ": cannot reach " + shown($c.baseUrl) + ": " + cleaned($e.message, 300));
    }
}

/**
 * Send a request below `/api/v1`, retry a failed attempt, and read the
 * JSON reply. A failure after the request was sent is never retried: the
 * request may have been carried out.
 *
 * @param c {Client} the client
 * @param method {string} the HTTP method
 * @param path {string} the path below `/api/v1`, starting with `/`, with an optional query
 * @param body {Body} the body
 * @param what {string} the request, for messages
 * @param repeatable {bool} whether a 408 or 5xx may be retried (false for a request that creates
 *   something)
 * @return {json.Value} the reply, JSON `null` when it has no body
 */
func send(
    c as Client,
    method as string,
    path as string,
    body as Body,
    what as string,
    repeatable as bool) {
    checkClient($c);
    def full as string init API_PREFIX + $path;
    def url as string init $c.baseUrl + $full;
    def attempt as int init 0;
    while (true) {
        def a as Attempt init exchange($c, $method, $url, $body, $what);
        if ($a.failed) {
            if ($attempt < $c.retries) {
                time.sleep(time.fromMilliseconds(backoff($attempt)));
                $attempt = $attempt + 1;
                continue;
            }
            def ne as net.NetError init $a.error;
            throw $ne;
        }
        def r as http.BytesResponse init $a.response;
        if ($r.status >= 200 and $r.status <= 299) {
            return replyOf($r, $what, $full, $c.clientSecret);
        }
        if ($attempt < $c.retries and retryable($r.status, $repeatable)) {
            def wait as int init retryWait($r, $attempt);
            if ($wait >= 0) {
                time.sleep(time.fromMilliseconds($wait));
                $attempt = $attempt + 1;
                continue;
            }
        }
        throw errorOf($r, $what, $full, $c.clientSecret);
    }
    return json.decode("null");
}

/**
 * Whether a refused request is worth another attempt: a 429, or for a
 * repeatable request a 408 or 5xx.
 *
 * @param status {int} the HTTP status
 * @param repeatable {bool} whether the request is safe to repeat
 * @return {bool} true to retry
 */
func retryable(status as int, repeatable as bool) {
    if ($status == 429) {
        return true;
    }
    return $repeatable and ($status == 408 or ($status >= 500 and $status <= 599));
}

/**
 * How long to wait before the next attempt: the wait the service named
 * (`namedWait`), else `backoff`.
 *
 * @param r {http.BytesResponse} the refused response
 * @param attempt {int} the attempts retried so far
 * @return {int} milliseconds, or -1 when the service asks for more than a minute
 */
func retryWait(r as http.BytesResponse, attempt as int) {
    def asked as int init namedWait($r.headers);
    if ($asked > MAX_RETRY_WAIT_MS) {
        return -1;
    }
    if ($asked >= 0) {
        return $asked;
    }
    return backoff($attempt);
}

/**
 * The wait before a retry the service named none for: 500 ms doubled per
 * attempt, up to 8 s.
 *
 * @param attempt {int} the attempts retried so far
 * @return {int} milliseconds
 */
func backoff(attempt as int) {
    def wait as int init BACKOFF_MS;
    for (def i in 0..$attempt) {
        if ($wait < MAX_BACKOFF_MS) {
            $wait = $wait * 2;
        }
    }
    if ($wait > MAX_BACKOFF_MS) {
        $wait = MAX_BACKOFF_MS;
    }
    return $wait;
}

/**
 * The wait a response names: `retry-after-ms`, else `retry-after` in
 * seconds or as an HTTP date (`Wed, 21 Oct 2026 07:28:00 GMT`; a date
 * passed is 0).
 *
 * @param headers {map of string to string} the response's headers
 * @return {int} milliseconds, at most MAX_NAMED_WAIT_MS; -1 when it names none or a malformed one
 */
func namedWait(headers as map of string to string) {
    def asked as int init -1;
    if (maps.has($headers, "retry-after-ms")) {
        $asked = waitOf(strings.trim($headers["retry-after-ms"]), 1);
    }
    if ($asked < 0 and maps.has($headers, "retry-after")) {
        def value as string init strings.trim($headers["retry-after"]);
        $asked = waitOf($value, 1000);
        if ($asked < 0) {
            $asked = dateWait($value);
        }
    }
    return $asked;
}

/**
 * A retry header's wait in milliseconds.
 *
 * @param value {string} the header: digits, with an optional fraction
 * @param unit {int} milliseconds per unit: 1 or 1000
 * @return {int} the wait, at most MAX_NAMED_WAIT_MS; -1 when the value is not a number
 */
func waitOf(value as string, unit as int) {
    def m as regex.Match init regex.find('^([0-9]+)(\.[0-9]+)?$', $value);
    if ($m.start < 0) {
        return -1;
    }
    def digits as string init strings.trimLeftSet($m.groups[0], "0");
    if (len($digits) > 13) {
        return MAX_NAMED_WAIT_MS;
    }
    def ms as float init convert.toFloat($value) * convert.toFloat($unit);
    if ($ms > convert.toFloat(MAX_NAMED_WAIT_MS)) {
        return MAX_NAMED_WAIT_MS;
    }
    return math.trunc($ms);
}

/**
 * The wait until an HTTP date (RFC 9110 IMF-fixdate).
 *
 * @param value {string} the date, such as `Wed, 21 Oct 2026 07:28:00 GMT`
 * @return {int} milliseconds from now, 0 for a date passed, at most MAX_NAMED_WAIT_MS; -1 when it
 *   is not such a date
 */
func dateWait(value as string) {
    if (not regex.matches(
        '^[A-Za-z]{3}, [0-9]{2} [A-Za-z]{3} [0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT$',
        $value)) {
        return -1;
    }
    def at as int init 0;
    try {
        $at = time.unixMilliseconds(time.parse($value[..len($value) - 4], "%a, %d %b %Y %H:%M:%S"));
    } catch (e) {
        if (lists.contains(GENERIC_KINDS, $e.kind)) {
            throw $e;
        }
        return -1;
    }
    def wait as int init $at - time.unixMilliseconds(time.now());
    if ($wait < 0) {
        return 0;
    }
    if ($wait > MAX_NAMED_WAIT_MS) {
        return MAX_NAMED_WAIT_MS;
    }
    return $wait;
}

/**
 * A 2xx reply as JSON. A reply whose envelope says `"success": false` is
 * refused even on a 2xx.
 *
 * @param r {http.BytesResponse} the response
 * @param what {string} the request, for messages
 * @param path {string} the request's path, for the error
 * @param secret {string} the client's secret, masked in a message
 * @return {json.Value} the reply, JSON `null` when empty
 */
func replyOf(r as http.BytesResponse, what as string, path as string, secret as string) {
    def text as string init "";
    try {
        $text = encoding.decode("utf-8", $r.body);
    } catch (e) {
        fail($what + ": the reply is not UTF-8");
    }
    if (strings.trim($text) == "") {
        return json.decode("null");
    }
    def v as json.Value;
    try {
        $v = json.decode($text);
    } catch (e) {
        if (lists.contains(GENERIC_KINDS, $e.kind)) {
            throw $e;
        }
        fail($what + ": the reply is not JSON: " + shown(unsecret($text, $secret)));
    }
    if (json.typeOf($v, "/success") == "bool" and not json.asBool($v, "/success")) {
        throw errorOf($r, $what, $path, $secret);
    }
    return $v;
}

/**
 * The error a refused request carries. The API documents no error body, so
 * the service's text is looked for where such bodies usually put it: the
 * envelope's `message`, an `error` string or object, or a `detail` string
 * or list of `{msg}`; the code in `code`, `errorCode` or `error.code`. Plain
 * text is used as it is; an HTML page gives only the status text.
 *
 * @param r {http.BytesResponse} the response
 * @param what {string} the request, for the message
 * @param path {string} the request's path
 * @param secret {string} the client's secret, masked in the service's text
 * @return {AcademicaiError} the error
 */
func errorOf(r as http.BytesResponse, what as string, path as string, secret as string) {
    def e as AcademicaiError init AcademicaiError{
        kind: "academicai",
        message: "",
        status: $r.status,
        code: "",
        path: $path,
        retryAfterMs: 0
    };
    def wait as int init namedWait($r.headers);
    if ($wait > 0) {
        $e.retryAfterMs = $wait;
    }
    def why as string init $r.statusText;
    def text as string init "";
    try {
        $text = unsecret(strings.trim(encoding.decode("utf-8", $r.body)), $secret);
    } catch (err) {
        $text = "";
    }
    if (strings.startsWith($text, '{')) {
        def v as json.Value;
        def decoded as bool init true;
        try {
            $v = json.decode($text);
        } catch (err) {
            if (lists.contains(GENERIC_KINDS, $err.kind)) {
                throw $err;
            }
            $decoded = false;
        }
        if ($decoded) {
            def said as string init errorText($v);
            if ($said != "") {
                $why = $said;
            }
            $e.code = errorCode($v);
        } else {
            $why = $why + ": " + $text;
        }
    } elseif ($text != "" and not strings.startsWith($text, "<")) {
        $why = $text;
    }
    # masked again after decoding: an echo of the secret with JSON escapes
    # (a quote, a backslash, \u00e9) does not match the raw text
    $why = unsecret($why, $secret);
    $e.code = unsecret($e.code, $secret);
    def detail as list of string init [io.sprintf("HTTP %d", $r.status)];
    if ($e.code != "") {
        $detail[] = "code " + $e.code;
    }
    $e.message = "academicai: " + $what + ": " + cleaned($why, 500) + " (" +
        strings.join($detail, ", ") + ")";
    return $e;
}

/**
 * The explanation in a JSON error body, `""` when it has none.
 *
 * @param v {json.Value} the body
 * @return {string} the text
 */
func errorText(v as json.Value) {
    if (json.typeOf($v, "/error") == "string") {
        return json.asString($v, "/error");
    }
    if (json.typeOf($v, "/error/message") == "string") {
        return json.asString($v, "/error/message");
    }
    if (json.typeOf($v, "/detail") == "string") {
        return json.asString($v, "/detail");
    }
    if (json.typeOf($v, "/detail") == "list") {
        def parts as list of string init [];
        for (def i in 0..json.length($v, "/detail")) {
            def at as string init "/detail/" + convert.toString($i) + "/msg";
            if (json.typeOf($v, $at) == "string" and len($parts) < 10) {
                $parts[] = json.asString($v, $at);
            }
        }
        return strings.join($parts, "; ");
    }
    if (json.typeOf($v, "/message") == "string") {
        return json.asString($v, "/message");
    }
    return "";
}

/**
 * The code in a JSON error body: the envelope's
 * `meta.error.internalErrorCode`, else `code`, `errorCode` or `error.code`;
 * `""` when it has none.
 *
 * @param v {json.Value} the body
 * @return {string} the code
 */
func errorCode(v as json.Value) {
    for (def ptr in ["/meta/error/internalErrorCode", "/code", "/errorCode", "/error/code"]) {
        def code as string init scalarAt($v, $ptr);
        if ($code != "") {
            return cleaned($code, 100);
        }
    }
    return "";
}

/**
 * A string or number at a JSON pointer as text, `""` when absent, null or
 * another type.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @return {string} the text
 */
func scalarAt(v as json.Value, ptr as string) {
    match (json.typeOf($v, $ptr)) {
        when "string" { return json.asString($v, $ptr); }
        when "int" { return convert.toString(json.asInt($v, $ptr)); }
        else { return ""; }
    }
}

/**
 * The `data` of a reply's envelope, refused when it is missing.
 *
 * @param v {json.Value} the reply
 * @param what {string} the request, for messages
 * @return {json.Value} the data
 */
func dataOf(v as json.Value, what as string) {
    def t as string init json.typeOf($v, "/data");
    if ($t == "missing" or $t == "null") {
        fail($what + ": the reply has no data");
    }
    return json.get($v, "/data");
}

/**
 * A string at a JSON pointer, `""` when absent or null.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @param what {string} the request, for messages
 * @return {string} the string
 */
func textAt(v as json.Value, ptr as string, what as string) {
    def t as string init json.typeOf($v, $ptr);
    if ($t == "missing" or $t == "null") {
        return "";
    }
    if ($t != "string") {
        fail($what + ": " + shown($ptr) + " is a " + $t + ", not a string");
    }
    return json.asString($v, $ptr);
}

/**
 * An integer at a JSON pointer, 0 when absent or null.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @param what {string} the request, for messages
 * @return {int} the number
 */
func intAt(v as json.Value, ptr as string, what as string) {
    def t as string init json.typeOf($v, $ptr);
    if ($t == "missing" or $t == "null") {
        return 0;
    }
    if ($t != "int") {
        fail($what + ": " + shown($ptr) + " is a " + $t + ", not an integer");
    }
    return json.asInt($v, $ptr);
}

/**
 * A number at a JSON pointer as a float, 0.0 when absent or null.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @param what {string} the request, for messages
 * @return {float} the number
 */
func floatAt(v as json.Value, ptr as string, what as string) {
    def t as string init json.typeOf($v, $ptr);
    if ($t == "missing" or $t == "null") {
        return 0.0;
    }
    if ($t == "int") {
        return convert.toFloat(json.asInt($v, $ptr));
    }
    if ($t != "float") {
        fail($what + ": " + shown($ptr) + " is a " + $t + ", not a number");
    }
    return json.asFloat($v, $ptr);
}

/**
 * A boolean at a JSON pointer, false when absent or null.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @param what {string} the request, for messages
 * @return {bool} the value
 */
func boolAt(v as json.Value, ptr as string, what as string) {
    def t as string init json.typeOf($v, $ptr);
    if ($t == "missing" or $t == "null") {
        return false;
    }
    if ($t != "bool") {
        fail($what + ": " + shown($ptr) + " is a " + $t + ", not a boolean");
    }
    return json.asBool($v, $ptr);
}

/**
 * An id checked before it goes into a path: 1 to 100 letters, digits, `-`
 * and `_` (the service's ids are UUIDs).
 *
 * @param id {string} the id
 * @param what {string} what it is, for the message
 * @return {string} the id, unchanged
 */
func idOf(id as string, what as string) {
    if (not regex.matches('^[A-Za-z0-9_-]{1,100}$', $id)) {
        fail($what + " is 1 to 100 letters, digits, - and _, got " + shown($id));
    }
    return $id;
}

/**
 * Refuse a reply whose value at a pointer is not a JSON list.
 *
 * @param v {json.Value} the reply
 * @param ptr {string} the pointer
 * @param what {string} the request, for messages
 * @return {int} the list's length
 */
func listAt(v as json.Value, ptr as string, what as string) {
    def t as string init json.typeOf($v, $ptr);
    if ($t != "list") {
        fail($what + ": the reply's " + shown($ptr) + " is " + $t + ", not a list");
    }
    return json.length($v, $ptr);
}

/**
 * One price entry of a model, as the service lists it.
 *
 * @field costType {string} what is priced: `input_tokens`, `output_tokens`, `per_tool_call`, ...
 * @field cost {float} the price, in the unit the service uses
 */
export def struct ModelCost {
    costType as string,
    cost as float
};

/**
 * A model the service offers. Prices are as the service reports them: the
 * API reference says US dollars per token, the service sends them per
 * 1,000 tokens.
 *
 * @field id {string} the name a request's `model` takes, such as `gpt-4o` (the API's `modelName`)
 * @field contextWindow {int} the most tokens one request may hold; 0 when the service does not say
 * @field outputTokenLimit {int} the most tokens one answer may have; 0 when the service does not
 *   say
 * @field inputCost {float} the lowest `input_tokens` price (with tiers by context size, the
 *   small-context one); 0.0 when there is none
 * @field outputCost {float} the lowest `output_tokens` price; 0.0 when there is none
 * @field costs {list of ModelCost} every price entry, in the service's order
 */
export def struct Model {
    id as string,
    contextWindow as int,
    outputTokenLimit as int,
    inputCost as float,
    outputCost as float,
    costs as list of ModelCost
};

/**
 * One entry of the models list.
 *
 * @param data {json.Value} the reply's data
 * @param at {string} the pointer to the entry
 * @param what {string} the request, for messages
 * @return {Model} the model
 */
func modelOf(data as json.Value, at as string, what as string) {
    def costs as list of ModelCost init costsOf($data, $at + "/costs", $what);
    def m as Model init Model{
        id: textAt($data, $at + "/modelName", $what),
        contextWindow: intAt($data, $at + "/contextWindow", $what),
        outputTokenLimit: intAt($data, $at + "/outputTokenLimit", $what),
        inputCost: lowestCost($costs, "input_tokens"),
        outputCost: lowestCost($costs, "output_tokens"),
        costs: $costs
    };
    if ($m.id == "") {
        fail($what + ": the reply's model at " + shown($at) + " has no modelName");
    }
    return $m;
}

/**
 * A model's `costs` list.
 *
 * @param data {json.Value} the reply's data
 * @param costs {string} the pointer to the list
 * @param what {string} the request, for messages
 * @return {list of ModelCost} the entries, empty when the list is absent
 */
func costsOf(data as json.Value, costs as string, what as string) {
    def out as list of ModelCost init [];
    def t as string init json.typeOf($data, $costs);
    if ($t == "missing" or $t == "null") {
        return $out;
    }
    for (def k in 0..listAt($data, $costs, $what)) {
        def ck as string init $costs + "/" + convert.toString($k);
        def kind as string init textAt($data, $ck + "/costType", $what);
        if ($kind == "") {
            fail($what + ": the reply's cost at " + shown($ck) + " has no costType");
        }
        $out[] = ModelCost{costType: $kind, cost: floatAt($data, $ck + "/cost", $what)};
    }
    return $out;
}

/**
 * The lowest price of a kind.
 *
 * @param costs {list of ModelCost} the entries
 * @param costType {string} the kind, such as `input_tokens`
 * @return {float} the lowest price, 0.0 when there is none of that kind
 */
func lowestCost(costs as list of ModelCost, costType as string) {
    def found as bool init false;
    def low as float init 0.0;
    for (def c in $costs) {
        if ($c.costType == $costType and (not $found or $c.cost < $low)) {
            $low = $c.cost;
            $found = true;
        }
    }
    return $low;
}

/**
 * The models the service offers this client (`GET /api/v1/llm/models`).
 *
 * @param c {Client} the client
 * @return {list of Model} the models, in the service's order
 * @throws {AcademicaiError} when the service refuses or sends something else
 * @example
 *   for (def m in academicai.models($c)) {
 *       io.printf("%s: %d tokens\n", $m.id, $m.contextWindow);
 *   }
 */
export func models(c as Client) as list of Model {
    def what as string init "models";
    def data as json.Value init dataOf(
        send($c, "GET", "/llm/models", noBody(), $what, true),
        $what);
    def out as list of Model init [];
    for (def i in 0..listAt($data, "", $what)) {
        $out[] = modelOf($data, "/" + convert.toString($i), $what);
    }
    return $out;
}

/**
 * Any other request below `/api/v1`, such as an endpoint this deck does not
 * cover yet. `GET`, `PUT` and `DELETE` are retried as repeatable requests,
 * `POST` and `PATCH` only on 429 and before sending; the deadline, the cap
 * and errors work as for every other request. The reply is returned whole,
 * envelope included.
 *
 * @param c {Client} the client
 * @param method {string} `GET`, `POST`, `PUT`, `PATCH` or `DELETE`
 * @param path {string} the path below `/api/v1`, starting with `/`, with an optional query
 * @param body {json.Value} the JSON body; JSON `null` for none
 * @return {json.Value} the reply, JSON `null` when it has no body
 * @throws {AcademicaiError} when the path is malformed or the service refuses
 * @example
 *   def r as json.Value init academicai.call($c, "GET", "/llm/models", json.decode("null"));
 */
export func call(c as Client, method as string, path as string, body as json.Value) as json.Value {
    if (not lists.contains(["GET", "POST", "PUT", "PATCH", "DELETE"], $method)) {
        fail("call: the method is GET, POST, PUT, PATCH or DELETE, got " + shown($method));
    }
    if (not strings.startsWith($path, "/") or strings.startsWith($path, "//") or
        regex.matches('(^|/)(\.|%2[eE]){1,2}(/|$|\?)|[\x00-\x20\x7f#\\]', $path)) {
        fail("call: the path starts with one /, without . or .. segments (also as %2e), " +
            "spaces, control characters, # or \\, got " + shown($path));
    }
    def b as Body init noBody();
    if (not json.isNull($body)) {
        $b = jsonBody($body);
    }
    def repeatable as bool init lists.contains(["GET", "PUT", "DELETE"], $method);
    return send($c, $method, $path, $b, "call " + $method + " " + shown($path), $repeatable);
}

# httpOptions is the http.Options for a deadline, a reply cap and TLS.
func httpOptions(timeoutMs as int, maxBytes as int, tls as net.TLSOptions) {
    def o as http.Options;
    $o.timeoutMs = $timeoutMs;
    $o.maxBytes = $maxBytes;
    $o.tlsOptions = $tls;
    return $o;
}
