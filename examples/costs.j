#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * Print the cost report for a range of days:
 *   jennifer run examples/costs.j 2026-12-01 2026-12-31
 *
 * Needs the ACCESS_API_MONITOR_CREDIT permission (administrators' API
 * clients). ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET
 * as for chat.j. Without dates, the whole history up to today.
 */
use io;
use os;

import "../src/academicai.j" as academicai;

def args as list of string init os.ARGS[1..len(os.ARGS)];
def url as string init os.getEnv("ACADEMICAI_URL");
def id as string init os.getEnv("ACADEMICAI_CLIENT_ID");
def secret as string init os.getEnv("ACADEMICAI_CLIENT_SECRET");
if (len($args) > 2 or $url == "" or $id == "" or $secret == "") {
    io.printf("usage: %s\n", "costs.j [FROM [TO]]");
    io.printf("with ACADEMICAI_URL, ACADEMICAI_CLIENT_ID and ACADEMICAI_CLIENT_SECRET set\n");
    exit 0;
}
def fromDate as string init "";
def toDate as string init "";
if (len($args) > 0) {
    $fromDate = $args[0];
}
if (len($args) > 1) {
    $toDate = $args[1];
}

def c as academicai.Client init academicai.client($url, $id, $secret);
def r as academicai.CostReport init academicai.costs($c, $fromDate, $toDate);
for (def e in $r.entries) {
    io.printf("%s (%s): %f of %f\n", $e.name, $e.clientType, $e.totalCost, $e.freeCredit);
}
io.printf("%d in all, %f together\n", $r.totalClients, $r.totalCost);
