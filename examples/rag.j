#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * Answer a question from your files:
 *   jennifer run examples/rag.j "What do the notes say about indexing?" notes1.pdf notes2.pdf
 *
 * Creates a knowledge base from the files, ingests it, creates a Tailored AI
 * over it, asks the question and prints the answer with its citations;
 * then deletes both again. Needs the API client's Tailored AI permission.
 * ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET as for
 * chat.j; ACADEMICAI_MODEL the model (gpt-4o by default).
 */
use fs;
use io;
use json;
use os;
use path;

import "../src/academicai.j" as academicai;

def args as list of string init os.ARGS[1..len(os.ARGS)];
def url as string init os.getEnv("ACADEMICAI_URL");
def id as string init os.getEnv("ACADEMICAI_CLIENT_ID");
def secret as string init os.getEnv("ACADEMICAI_CLIENT_SECRET");
def model as string init os.getEnv("ACADEMICAI_MODEL");
if (len($args) < 2 or $url == "" or $id == "" or $secret == "") {
    io.printf("usage: %s\n", "rag.j QUESTION FILE...");
    io.printf("with ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET set\n");
    exit 0;
}
if ($model == "") {
    $model = "gpt-4o";
}

def c as academicai.Client init academicai.client($url, $id, $secret);
def kb as academicai.KnowledgeBase init academicai.createKnowledgeBase($c, "rag.j example");
for (def file in $args[1..]) {
    def d as academicai.Document init academicai.uploadFile(
        $c,
        $kb.id,
        path.base($file),
        fs.readBytes($file));
    io.printf("uploaded %s as %s\n", $file, $d.id);
}
academicai.ingest($c, $kb.id);
def st as academicai.IngestStatus init academicai.waitIngest($c, $kb.id, 5000, 900000);
if ($st.state == "failed") {
    for (def e in $st.errors) {
        io.eprintf("%s: %s\n", $e.documentId, $e.errorMessage);
    }
    academicai.deleteKnowledgeBase($c, $kb.id);
    exit 1;
}

def ai as academicai.TailoredAi init academicai.createTailoredAi(
    $c,
    "rag.j example",
    "Answers from the files given to rag.j.",
    "Answer from the knowledge base only, and say when it does not cover the question.");
academicai.connectKnowledgeBase($c, $ai.id, $kb.id);

def req as json.Value init academicai.withTailoredAi(academicai.newRequest($model), $ai.id);
$req = academicai.addUserText($req, $args[0]);
def reply as json.Value init academicai.chat($c, $req);
io.printf("\n%s\n\n", academicai.text($reply));
for (def cite in academicai.citations($reply)) {
    io.printf("[%d] %s, page %d\n", $cite.index, $cite.documentName, $cite.pageNumber);
}

academicai.deleteTailoredAi($c, $ai.id);
academicai.deleteKnowledgeBase($c, $kb.id);
