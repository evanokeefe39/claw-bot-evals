This is a rich picture. Here's what the research actually found:

---

The most important context first: OpenClaw itself is built on Pi's SDK. Rather than spawning Pi as a subprocess, OpenClaw directly imports and instantiates Pi's `AgentSession` via `createAgentSession()`, then builds the entire multi-channel gateway on top of it — adding messaging tools, browser automation, canvas, sessions, cron, and channel-specific actions (Discord/Telegram/Slack/WhatsApp). So the relationship isn't "Pi with messaging adapters bolted on" — it's "OpenClaw is the reference implementation of Pi with messaging adapters." Armin Ronacher (Flask creator) wrote about this explicitly: Pi is a collection of components you can build your own agent on top of. That's how OpenClaw is built, and that's how Mario Zechner (Pi's author) built his own Slack bot.

The community has produced several things that make Pi operate like OpenClaw, ranging from first-party to fully community-built:

**First-party (from Mario Zechner himself):** `@mariozechner/pi-mom` — a Slack bot that delegates messages to pi-coding-agent, with per-channel agent isolation, Docker sandboxing, scheduled events, and self-managing tool installation. This is maintained and published by Pi's author, updated 14 hours ago at the time of research. It's the closest thing to an official "Pi as a messaging agent" reference implementation beyond OpenClaw itself.

**Community Telegram bridge:** `@llblab/pi-telegram` is a fully-featured Telegram bridge extension for Pi with a smart message queue (messages queued while agent is busy, reprioritizable via Telegram reactions), in-flight model switching, streaming responses with Telegram HTML rendering, voice/audio transcription via attachment handlers, mobile-optimised formatting that accounts for emoji width and narrow screens, and file handling with inbound size limits. It's session-local with singleton lock management so only one Pi instance polls Telegram at a time. Actively maintained — published a day before the research was done.

**Community multi-channel adapter:** `@e9n/pi-channels` — a two-way channel extension for Pi that routes messages between agents and Telegram, Slack, webhooks, or custom adapters. The Telegram adapter is bidirectional via the Bot API with polling and voice transcription; the Slack adapter is bidirectional via Socket Mode and Web API. It also exposes a `channel:register` event API for custom adapters at runtime.

**Community Discord extension:** The npm search on the `discord-bot` keyword surfaced `venthezone` publishing a Discord integration extension for Pi described as mapping project channels to workspaces and threads to native Pi sessions, version 0.2.3 published 7 days prior. Small package, early stage.

**The `0xKobold` meta-bundle:** The official Pi packages page lists a meta-extension called `0xKobold` that bundles `pi-orchestration`, `pi-gateway`, `pi-ollama`, `pi-learn`, and `pi-persona` together. The `pi-gateway` component in that bundle is referenced but not directly described in the sources I found — it appears to be a community HTTP gateway wrapper for Pi, potentially exposing the RPC mode over HTTP for external connections.

**`@gguf/pigbot`:** A full OpenClaw-style fork of OpenClaw's architecture built directly on Pi's SDK, supporting WhatsApp, Telegram, Slack, Discord, Signal, iMessage, Google Chat, Microsoft Teams, and more, with the same WebSocket gateway at port 18789, Pi agent in RPC mode, WebChat UI, and macOS/iOS/Android node architecture. It's essentially an independent reimplementation of OpenClaw's gateway layer using Pi's SDK, with a simpler config surface. Active and published to npm.

**The SDK route itself:** The documented pattern is to build directly on Pi's four npm packages — `@mariozechner/pi-ai` (streaming, models, multi-provider LLM), `@mariozechner/pi-agent-core` (agent loop, tool execution, events), `@mariozechner/pi-coding-agent` (sessions, tools, extensions), and `@mariozechner/pi-tui` (terminal UI) — and add your own channel adapters as event routing on top. This is exactly what OpenClaw did, and what pigbot did independently.

---

**Summary of what exists:**

| Extension / project | Platform coverage | Maturity | Source |
|---|---|---|---|
| `@mariozechner/pi-mom` | Slack | Active (first-party, updated daily) | Pi author |
| `@llblab/pi-telegram` | Telegram | Active (v0.4.0, updated daily) | Community |
| `@e9n/pi-channels` | Telegram + Slack + webhook + custom | Early (v0.2.0, 1 month ago) | Community |
| `venthezone` Discord ext | Discord | Very early (v0.2.3, 7 days) | Community |
| `@gguf/pigbot` | WhatsApp + Telegram + Slack + Discord + Signal + iMessage + Teams + more | Active fork of OpenClaw's gateway on Pi | Community |
| `0xKobold` meta-bundle | via `pi-gateway` component | Unclear maturity | Community |
| OpenClaw itself | 23+ channels | Production, ~345K stars | Pi SDK + OpenClaw team |

The honest conclusion: if you want Pi with OpenClaw-style messaging and don't want to use OpenClaw itself, `pigbot` gives you the full channel breadth and is a working drop-in; `pi-mom` + `@llblab/pi-telegram` + `@e9n/pi-channels` cover Slack and Telegram at reasonable quality; Discord coverage is thin and early. WhatsApp outside of `pigbot` has no standalone Pi extension — that would require writing your own adapter using Baileys (which is what OpenClaw and pigbot both use under the hood).