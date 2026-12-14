# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * A client for the Academic AI API: chat with the service's models,
 * optionally grounded in a Tailored AI's knowledge base, the knowledge bases
 * and Tailored AIs themselves, and the cost report. `call` reaches any other
 * endpoint.
 *
 * Shaped like the `@deckyard/openai`, `anthropic` and `gemini` decks: a
 * `Client` built once and changed with `with*` functions, requests and
 * replies as `json.Value` in the API's own field names, readers for the
 * common parts, one error struct. The service has no default URL: give
 * its root with the client's credentials.
 *
 * Every request has a deadline and a reply cap, and is retried on 429, on
 * 408 and 5xx when it is safe to repeat, and on a network failure before
 * the request was sent, honouring `retry-after-ms` and `retry-after`.
 *
 * @module academicai
 */
use convert;
use encoding;
use io;
use json;
use lists;
use maps;
use math;
use net;
use path;
use regex;
use strings;
use task;
use time;

import "http.j" as http;
import "multipart.j" as multipart;

include "topics/core.j";
include "topics/chat.j";
include "topics/knowledge.j";
include "topics/tailored.j";
include "topics/cost.j";
