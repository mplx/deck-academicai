# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

/**
 * White-box tests: jennifer test src/academicai_test.j
 *
 * No test needs credentials or the real service. A fake on 127.0.0.1
 * (`startFake` in the core overlay) answers each request from a script and
 * records what it got; the answers follow the API reference's examples
 * (`topics/fixtures/replies_test.j`). The topic overlays are fragments
 * spliced in here, not standalone suites.
 */
use binary;
use httpd;
use net;
use testing;

include "topics/fixtures/replies_test.j";
include "topics/core_test.j";
include "topics/chat_test.j";
include "topics/knowledge_test.j";
include "topics/tailored_test.j";
include "topics/cost_test.j";
