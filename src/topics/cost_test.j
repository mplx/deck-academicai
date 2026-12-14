# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - white-box tests for the cost topic. Spliced into
# academicai_test.j via include.

/**
 * Run `costs` locally, expecting a refusal.
 *
 * @param fromDate {string} the first day
 * @param toDate {string} the last day
 * @return {string} the error's message
 */
func refusedCosts(fromDate as string, toDate as string) {
    try {
        costs(client("https://a.org", ID, SECRET), $fromDate, $toDate);
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 0);
        return $err.message;
    }
    missed("costs");
    return "";
}

func testCostsReadsTheReport() {
    def f as Fake init startFake({
        "GET /api/v1/cost?fromDate=2026-01-01&toDate=2026-01-31": answer(200, COST_REPORT)
    });
    def r as CostReport init costs(fakeClient($f), "2026-01-01", "2026-01-31");
    stopFake($f);
    testing.assertEqual($r.totalClients, 2);
    testing.assertEqual($r.totalCost, 57.25);
    testing.assertEqual(len($r.entries), 2);
    testing.assertEqual($r.entries[0].email, "john.doe@example.com");
    testing.assertEqual($r.entries[0].totalCost, 57.25);
    testing.assertEqual($r.entries[1].email, "");
    testing.assertEqual($r.entries[1].freeCredit, 5000.0);
    testing.assertEqual($r.entries[1].clientType, "API_CLIENT");
}

func testCostsReadsTheReportInsideData() {
    def f as Fake init startFake({
        "GET /api/v1/cost": answer(200, '{"success": true, "data": ' + COST_REPORT + '}')
    });
    def r as CostReport init costs(fakeClient($f), "", "");
    def seen as list of string init stopFake($f);
    testing.assertEqual($r.totalClients, 2);
    testing.assertContains(headOf($seen[0]), "GET /api/v1/cost|");
}

func testCostsSendsOnlyTheDatesGiven() {
    def f as Fake init startFake({
        "GET /api/v1/cost?fromDate=2026-03-01": answer(200, COST_REPORT),
        "GET /api/v1/cost?toDate=2026-03-01": answer(200, COST_REPORT)
    });
    def c as Client init fakeClient($f);
    costs($c, "2026-03-01", "");
    costs($c, "", "2026-03-01");
    testing.assertEqual(len(stopFake($f)), 2);
}

func testCostsRefusesBadDates() {
    for (def d in ["2026-02-30", "2026-1-01", "01.02.2026", "2026-01-01T00:00", " 2026-01-01"]) {
        testing.assertContains(refusedCosts($d, ""), "fromDate is a yyyy-mm-dd date");
        testing.assertContains(refusedCosts("", $d), "toDate is a yyyy-mm-dd date");
    }
    testing.assertContains(refusedCosts("2026-02-01", "2026-01-31"), "is before fromDate");
}

func testCostsWithoutThePermissionIsA403() {
    def f as Fake init startFake({
        "GET /api/v1/cost": answer(
            403,
            '{"success": false, "message": "Forbidden", ' +
                '"meta": {"error": {"internalErrorCode": 103}}}')
    });
    try {
        costs(fakeClient($f), "", "");
        missed("403");
    } catch (e) {
        def err as AcademicaiError init $e;
        testing.assertEqual($err.status, 403);
    }
    stopFake($f);
}

func testAMalformedCostReportIsRefused() {
    for (def body in [
        '{"totalClients": 1}',
        '{"costs": {}}',
        '{"costs": [1]}',
        '{"costs": [{"totalCost": "a lot"}]}'
    ]) {
        def f as Fake init startFake({"GET /api/v1/cost": answer(200, $body)});
        try {
            costs(fakeClient($f), "", "");
            missed($body);
        } catch (e) {
            testing.assertEqual($e.kind, "academicai");
        }
        stopFake($f);
    }
}
