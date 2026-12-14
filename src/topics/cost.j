# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - the cost report. Spliced into academicai.j via include.

/**
 * One user's or API client's costs.
 *
 * @field id {string} its id
 * @field name {string} its name
 * @field email {string} its email; `""` for an API client
 * @field freeCredit {float} the credit it was given
 * @field totalCost {float} what it used in the range; 0.0 also when the service hides users' costs
 * @field clientType {string} `USER` or `API_CLIENT`
 */
export def struct CostEntry {
    id as string,
    name as string,
    email as string,
    freeCredit as float,
    totalCost as float,
    clientType as string
};

/**
 * The cost report.
 *
 * @field entries {list of CostEntry} the users and API clients
 * @field totalClients {int} how many there are
 * @field totalCost {float} what they used together, as far as visible
 */
export def struct CostReport {
    entries as list of CostEntry,
    totalClients as int,
    totalCost as float
};

/**
 * A date for the cost range checked: `""`, or a real `yyyy-mm-dd` date.
 *
 * @param s {string} the date
 * @param what {string} which date, for the message
 * @return {string} the date, unchanged
 */
func dateOf(s as string, what as string) {
    if ($s == "") {
        return $s;
    }
    def ok as bool init regex.matches('^[0-9]{4}-[0-9]{2}-[0-9]{2}$', $s);
    if ($ok) {
        try {
            time.parse($s, "%Y-%m-%d");
        } catch (e) {
            if (lists.contains(GENERIC_KINDS, $e.kind)) {
                throw $e;
            }
            $ok = false;
        }
    }
    if (not $ok) {
        fail("costs: " + $what + " is a yyyy-mm-dd date, got " + shown($s));
    }
    return $s;
}

/**
 * The costs of the users and API clients the client may see (`GET
 * /api/v1/cost`), per entity and in total. Needs the
 * `ACCESS_API_MONITOR_CREDIT` permission, which only administrators' API
 * clients have.
 *
 * @param c {Client} the client
 * @param fromDate {string} the first day, `yyyy-mm-dd`; `""` for all history
 * @param toDate {string} the last day, included whole; `""` for today
 * @return {CostReport} the report
 * @throws {AcademicaiError} when a date is malformed or `toDate` is before `fromDate`, or the
 *   service refuses (403 without the permission)
 * @example
 *   def r as academicai.CostReport init academicai.costs($c, "2026-01-01", "");
 *   io.printf("%d clients, %f|prec=2 in all\n", $r.totalClients, $r.totalCost);
 */
export func costs(c as Client, fromDate as string, toDate as string) as CostReport {
    dateOf($fromDate, "fromDate");
    dateOf($toDate, "toDate");
    if ($fromDate != "" and $toDate != "" and $toDate < $fromDate) {
        fail("costs: toDate " + $toDate + " is before fromDate " + $fromDate);
    }
    def query as list of string init [];
    if ($fromDate != "") {
        $query[] = "fromDate=" + $fromDate;
    }
    if ($toDate != "") {
        $query[] = "toDate=" + $toDate;
    }
    def path as string init "/cost";
    if (len($query) > 0) {
        $path = $path + "?" + strings.join($query, "&");
    }
    def what as string init "costs";
    def r as json.Value init send($c, "GET", $path, noBody(), $what, true);
    # the reference shows the report at the top level; every other reply
    # wraps its data in `data`, so either is read
    def v as json.Value init $r;
    if (json.typeOf($r, "/data") == "map") {
        $v = json.get($r, "/data");
    }
    def report as CostReport init CostReport{
        entries: [],
        totalClients: intAt($v, "/totalClients", $what),
        totalCost: floatAt($v, "/totalCost", $what)
    };
    for (def i in 0..listAt($v, "/costs", $what)) {
        def at as string init "/costs/" + convert.toString($i);
        if (json.typeOf($v, $at) != "map") {
            fail($what + ": the reply's cost entry " + convert.toString($i) + " is not an object");
        }
        $report.entries[] = CostEntry{
            id: textAt($v, $at + "/id", $what),
            name: textAt($v, $at + "/name", $what),
            email: textAt($v, $at + "/email", $what),
            freeCredit: floatAt($v, $at + "/freeCredit", $what),
            totalCost: floatAt($v, $at + "/totalCost", $what),
            clientType: textAt($v, $at + "/clientType", $what)
        };
    }
    return $report;
}
