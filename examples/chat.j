#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * Ask a model a question and a follow-up:
 *   jennifer run examples/chat.j "What is retrieval-augmented generation?"
 *
 * ACADEMICAI_URL is the service's root URL, ACADEMICAI_CLIENT_ID and
 * ACADEMICAI_CLIENT_SECRET the API client's credentials, ACADEMICAI_MODEL
 * the model (gpt-4o by default). Prints both answers and the tokens used.
 */
use io;
use json;
use os;

import "../src/academicai.j" as academicai;

def args as list of string init os.ARGS[1..len(os.ARGS)];
def url as string init os.getEnv("ACADEMICAI_URL");
def id as string init os.getEnv("ACADEMICAI_CLIENT_ID");
def secret as string init os.getEnv("ACADEMICAI_CLIENT_SECRET");
def model as string init os.getEnv("ACADEMICAI_MODEL");
if (len($args) != 1 or $url == "" or $id == "" or $secret == "") {
    io.printf("usage: %s\n", "chat.j QUESTION");
    io.printf("with ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET set\n");
    exit 0;
}
if ($model == "") {
    $model = "gpt-4o";
}

def c as academicai.Client init academicai.client($url, $id, $secret);
def req as json.Value init academicai.newRequest($model);
$req = academicai.withSystem($req, "Answer in at most three sentences.");
$req = academicai.addUserText($req, $args[0]);
def reply as json.Value init academicai.chat($c, $req);
io.printf("%s\n\n", academicai.text($reply));

# the service keeps no history: the next request carries the whole conversation
$req = academicai.addReply($req, $reply);
$req = academicai.addUserText($req, "Now the same in German.");
def again as json.Value init academicai.chat($c, $req);
io.printf("%s\n\n", academicai.text($again));
io.printf(
    "tokens: %d, then %d\n",
    academicai.usage($reply).totalTokens,
    academicai.usage($again).totalTokens);
