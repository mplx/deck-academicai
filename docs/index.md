# @mplx/academicai

A client for the Academic AI API, the shared LLM service of the Austrian
academic sector (each university reaches its own backend), written in
Jennifer over plain HTTPS: chat with the service's models, Tailored AIs that answer from a
knowledge base of your files (RAG), the knowledge bases themselves, the
model list with its prices, and the cost report.

- [Setting up a client](client.md): the service's URL, the credentials,
  deadlines, retries.
- [Chat](chat.md): requests, instructions, conversations, reasoning effort,
  JSON answers, and which model takes which parameter.
- [Tailored AIs and knowledge bases](rag.md): uploading files, ingestion,
  a Tailored AI over them, citations.
- [Models and costs](costs.md): the model list, its prices, the cost
  report.
- [Errors](errors.md): what fails how, and which failures are retried.
- [Not in this version](scope.md): what the service does not offer.
- [Cheatsheet](cheatsheet.md): every export.

The deck has the shape of `@deckyard/openai`, `@deckyard/anthropic` and
`@deckyard/gemini`: a `Client` built once, requests and replies as
`json.Value` documents in the API's own field names, helpers for the common
parts (`newRequest`, `withSystem`, `addUserText`, `text`, `usage`), one
error struct. Code written against those decks reads much the same here.

## Conventions

Snippets assume this import and a client `$c` (see
[Setting up a client](client.md)):

```jennifer
import "@mplx/academicai/" as academicai;

def c as academicai.Client init academicai.client(
    os.getEnv("ACADEMICAI_URL"),
    os.getEnv("ACADEMICAI_CLIENT_ID"),
    os.getEnv("ACADEMICAI_CLIENT_SECRET"));
```

## A first request

```jennifer
def req as json.Value init academicai.newRequest("gpt-4o");
$req = academicai.addUserText($req, "Name three Austrian universities.");
def reply as json.Value init academicai.chat($c, $req);
io.printf("%s\n", academicai.text($reply));
io.printf("%d tokens\n", academicai.usage($reply).totalTokens);
```

`academicai.models($c)` lists the models the client may use.

## The same interface elsewhere

| Language | GitHub | Package | Install |
|---|---|---|---|
| Jennifer (this one) | [mplx/deck-academicai](https://github.com/mplx/deck-academicai) | [@mplx/academicai](https://registry.jennifer-lang.dev/deck/mplx/academicai) | `jvc add @mplx/academicai` |
| PHP | [mplx/php-academicai](https://github.com/mplx/php-academicai) | [mplx/academicai](https://packagist.org/packages/mplx/academicai) | `composer require mplx/academicai` |
| Python | [mplx/python-academicai](https://github.com/mplx/python-academicai) | [academicai](https://pypi.org/project/academicai/) | `pip install academicai` |

All three have the same operations, limits, retries and error messages.

## How much of this is confirmed

The deck follows the API reference (Platform API Docs v1.0.7) and the
service's demo scripts, and the service's own behaviour where those are
silent: the error envelope, the roles, which model takes which parameter,
the unit of the prices. The knowledge bases, Tailored AIs and the cost
report follow the reference only; the guides say so where it matters.

## Trademarks

OpenAI™ is a trademark of OpenAI OpCo, LLC; Mistral™ of Mistral AI;
Gemini™ of Google LLC; Claude™ of Anthropic, PBC. Other product and company
names may be trademarks of their respective owners. They are used only to
identify the models the service offers. This deck is an independent
project, not affiliated with, sponsored or endorsed by the service's
operators or any of them.
