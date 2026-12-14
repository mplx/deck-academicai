<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Models and costs

## The model list

`models` lists the models this client may use, in the service's order:

```jennifer
for (def m in academicai.models($c)) {
    io.printf("%s: %d tokens in, %d out, prices %f in, %f out\n",
        $m.id, $m.contextWindow, $m.outputTokenLimit, $m.inputCost, $m.outputCost);
}
```

| `Model` field | Holds |
|---|---|
| `id` | the name a request's `model` takes |
| `contextWindow` | the most tokens one request may hold |
| `outputTokenLimit` | the most tokens one answer may have |
| `inputCost`, `outputCost` | the lowest `input_tokens` / `output_tokens` price |
| `costs` | every price entry, as `ModelCost{costType, cost}` |

**The prices' unit.** The API reference says US dollars per token; the
service sends prices per 1,000 tokens, apparently in euros. The deck
passes the numbers on as they come and names no unit. A model may list several prices of one kind,
tiered by context size (the lowest is the small-context rate, which
`inputCost` and `outputCost` take), and other kinds such as
`per_tool_call`; `costs` has them all.

The roster changes. It has included `gpt-4o` and the `gpt-5` and `gpt-6`
families, Gemini™, Claude™, Mistral™ and `perplexity/sonar`.

## The cost report

`costs` returns what every user and API client the client may see has
used, and the total. It needs the `ACCESS_API_MONITOR_CREDIT` permission,
which only administrators' API clients have; others ask the service's
operators for their balance.

```jennifer
def r as academicai.CostReport init academicai.costs($c, "2026-12-01", "2026-12-31");
for (def e in $r.entries) {
    io.printf("%s (%s): %f of %f\n", $e.name, $e.clientType, $e.totalCost, $e.freeCredit);
}
```

| Argument | Means |
|---|---|
| `fromDate` | the first day, `yyyy-mm-dd`; `""` for all history |
| `toDate` | the last day, included whole; `""` for today |

A malformed date, or a `toDate` before `fromDate`, is refused before
sending. An entity with no usage in the range shows `totalCost` 0.0, and so
does every user when the service is set to hide users' costs. This page
follows the API reference only.
