# Omni tool approval

Private to this fork. Do not port this document, or the OpenUI renderer that
ships beside it, to the public Buzz repository.

The relay stores the events and fans them out. It does not run the tool.
`omni-relay`'s ToolExecutor should publish the request and wait for the
response. Kinds **46030** and **46031** are workflow-token approvals and are
not this protocol: the relay command executor consumes those.

## Request — kind 46040

A stored channel event. Tags:

| Tag | Value |
|---|---|
| `h` | Channel UUID |
| `approval` | `request` |
| `request` | Opaque request id, unique per call |
| `tool` | Tool name |
| `digest` | `sha256:` plus 64 hex characters, the digest of the canonical arguments |
| `risk` | `low`, `medium`, or `high` |
| `e` | Optional. The user event this call came from |
| `p` | Optional. The owner who may approve |

Content is JSON. `v` is `1` when present. The same fields are repeated in the
body so a client can render the card without inventing text:

```json
{
  "v": 1,
  "request_id": "req-1",
  "tool": "send_email",
  "title": "Send the launch note",
  "summary": "Email Ada the draft about Thursday's launch.",
  "risk": "high",
  "argument_digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}
```

A kind-9 message with the same JSON and `["approval", "request"]` is rendered
the same way, for a relay that has not accepted 46040 yet. Prefer 46040 so the
bot does not treat the card as a chat turn.

## Response — kind 46041

Signed by the owner. The first response for a `request_id` wins; the apps
ignore a later one.

| Tag | Value |
|---|---|
| `h` | Same channel UUID |
| `approval` | `response` |
| `request` | The request id |
| `decision` | `approve` or `deny` |
| `digest` | The same `argument_digest` the owner was shown |
| `e` | The request event id |

```json
{
  "v": 1,
  "request_id": "req-1",
  "decision": "approve",
  "argument_digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
}
```

`decision` is `approve` or `deny`. The digest is echoed so the executor can
refuse a response that does not match the arguments it asked about.

## Stream frames — kind 29009

Not an approval event. The Buzz bridge publishes one ephemeral frame per
stream chunk, then one stored kind-9 message. Frame content is
`{"ref","seq","chunk"}`. `ref` is the user event id. Tags are `h` (channel)
and `e` (that event). The kind is in the ephemeral range, so the relay does
not store it. Clients subscribe live and join chunks in `seq` order, holding
a gap. The kind-9 message is the authoritative reply.

## OpenUI tags on the kind-9 reply

When a program validated, the kind-9 message's content is the text fallback
and the tags are:

- `["ui", "openui-lang", "omni@1.0.0"]`
- `["ui-digest", "sha256:…"]` — SHA-256 of the program after trim and newline
  normalisation
- `["ui-program", "<program>"]`

Supported components: `Stack`, `Card`, `Table`, `Steps`, `Citation`,
`MemoryCard`, `RiveAnimation`. `Chart` and `BarChart` (title, labels, values)
are a client extension the phase-1 server does not emit yet. Actions are
`@ToAssistant("text")` (sends that text as the user's next message) and
`@OpenUrl("https://…")`. A program that does not parse, or whose digest does
not match, renders as the text fallback. `RiveAnimation` shows its `label`
until a runtime is assigned to `OmniRiveHost.build` in the Flutter app.
