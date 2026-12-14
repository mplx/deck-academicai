#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * List the models this API client may use, with their limits and prices:
 *   jennifer run examples/models.j
 *
 * ACADEMICAI_URL is the service's root URL, ACADEMICAI_CLIENT_ID and
 * ACADEMICAI_CLIENT_SECRET the API client's credentials. Prices are printed
 * as the service sends them, without a unit.
 */
use io;
use os;

import "../src/academicai.j" as academicai;

def url as string init os.getEnv("ACADEMICAI_URL");
def id as string init os.getEnv("ACADEMICAI_CLIENT_ID");
def secret as string init os.getEnv("ACADEMICAI_CLIENT_SECRET");
if ($url == "" or $id == "" or $secret == "") {
    io.printf("usage: %s\n", "models.j");
    io.printf("with ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET set\n");
    exit 0;
}

def c as academicai.Client init academicai.client($url, $id, $secret);
for (def m in academicai.models($c)) {
    io.printf(
        "%s: %d tokens in, %d out; %f per input, %f per output\n",
        $m.id,
        $m.contextWindow,
        $m.outputTokenLimit,
        $m.inputCost,
        $m.outputCost);
}
