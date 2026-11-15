# Prior art and evidence (draft)

App Harness borrows from computer-use benchmarks, accessibility-first Windows
bridges, and record/replay verification systems. This document summarizes the
most relevant work and the tradeoffs that shaped the draft.

Read the numbers with their context:

- Benchmark tasks differ in length, scoring, and environment. A short-task score
  is not a general capability score.
- Several results below are project-reported or vendor-reported, not independently
  replicated. Those are marked.
- Results with different models, observation formats, and step budgets are not
  directly comparable. Compare direction, not decimal places.

## Benchmarks

### OSWorld and OSWorld 2.0

OSWorld is a real-computer benchmark for multimodal agents, originally covering
369 tasks across Ubuntu, Windows, and macOS. The original 2024 result was a
72.36% human success rate against 12.24% for the best tested model, with GUI
grounding and operational knowledge named as the main bottlenecks. The benchmark
was later revised as OSWorld-Verified and then extended as OSWorld 2.0.

OSWorld 2.0 raises the horizon. It contains 108 long-horizon workflows with a
median human completion time of about 1.6 hours and an average of 318 tool calls
for one strong model, compared with about 30 calls in OSWorld 1.0. The best
reported result at publication was 20.6% binary task completion at 500 steps,
with a 54.8% partial score. That gap is the important lesson: agents can look
decent on short GUI tasks and still fail long workflows because they lose
constraints, miss mid-task information, or skip verification.

Links:

- OSWorld paper: https://arxiv.org/abs/2404.07972
- OSWorld site: https://osworld-v1.xlang.ai/
- OSWorld 2.0 paper: https://arxiv.org/abs/2606.29537

### Windows Agent Arena

Windows Agent Arena (WAA) adapts OSWorld to a real Windows environment with 150+
agent tasks across browsers, documents, video, coding, and built-in apps such as
Notepad, Paint, File Explorer, Clock, and Settings. The 2024/ICML 2025 result was a
19.5% best-agent success rate against 74.5% for an unassisted human. The benchmark
is parallelized for Azure and can run a full evaluation quickly relative to
sequential desktop runs.

WAA is the closest public benchmark to App Harness's target environment. Its gap
supports the same conclusion as OSWorld: perception and grounding remain the
bottleneck, and short action sequences are not enough.

Links:

- Paper: https://arxiv.org/abs/2409.08264
- ICML proceedings: https://proceedings.mlr.press/v267/bonatti25a.html
- Project page: https://www.microsoft.com/applied-sciences/projects/windows-agent-arena

## Perception and grounding

### OmniParser

OmniParser parses screenshots into structured elements. A detection model finds
interactable regions and a caption model describes their function, producing text
and boxes that an LLM can use for grounding. OmniParser V2 reports state-of-the-art
results on ScreenSpot Pro (39.6 average accuracy with GPT-4o in the Microsoft
Research write-up) and about 60% lower latency than V1.

The tradeoff is fundamental: OmniParser recovers boxes and captions from pixels,
not the application's declared control tree. It is the right fallback for
canvas-rendered UI, games, and surfaces with no accessibility provider. It is the
wrong first choice for a standard Windows dialog where UIA has exact control
types, names, values, and patterns. Boxes also have to be mapped back to clicks,
which adds coordinate and DPI failure modes.

Links:

- Paper: https://arxiv.org/abs/2408.00203
- Code: https://github.com/microsoft/OmniParser
- V2 write-up: https://www.microsoft.com/en-us/research/articles/omniparser-v2-turning-any-llm-into-a-computer-use-agent/

### UI-TARS

UI-TARS is a native GUI agent model that takes screenshots as input and emits
keyboard and mouse actions end to end. It reported 24.6 at 50 steps and 22.7 at 15
steps on OSWorld, above the Claude baseline reported in the same paper (22.0 and
14.9). UI-TARS-1.5 and UI-TARS-2 continued the line with reinforcement learning
and stronger reasoning.

The tradeoff is the mirror image of accessibility-first design: a single model
handles perception, grounding, and action without an app-specific tree, which is
general and portable, but it pays for every observation in pixels and has no
deterministic control identity. A bridge can use such a model as the vision
tier without adopting it as the whole architecture.

Links:

- Paper: https://arxiv.org/abs/2501.12326
- Code: https://github.com/bytedance/UI-TARS
- Desktop app: https://github.com/bytedance/UI-TARS-desktop

### A11y-Compressor: why the tree wins, and how to shrink it

The most directly relevant ablation for App Harness is A11y-Compressor. On 358
OSWorld tasks with Qwen3-VL-32B, task success was:

| Observation | Success rate |
| --- | --- |
| Screenshot only | 7.0% |
| Linearized accessibility tree | 15.6% |
| Compressed accessibility tree | 20.7% |

Compressed-a11y also reduced input tokens to about 22% of the linearized tree and
improved success by 5.1 percentage points on average over the linearized tree. The
result is one model and one benchmark, so treat the exact values as indicative,
but the ordering is strong evidence for an accessibility-first bridge that
compresses observations rather than shipping raw trees or raw pixels.

Links:

- Paper: https://arxiv.org/abs/2605.00551
- ACL Anthology: https://aclanthology.org/2026.acl-srw.50/
- Project page: https://iyatomilab.github.io/a11y-compressor/

## Agent systems

### Microsoft UFO2

UFO2 is a Windows "Desktop AgentOS". A HostAgent decomposes a task and coordinates
application-specific AppAgents. The system combines Windows UIA, Win32/WinCOM
APIs, application-specific knowledge, and a unified GUI/API action layer. It also
supports a Picture-in-Picture desktop so the agent can work without taking over
the user's screen. The paper evaluates on more than 20 Windows applications and
claims better robustness and success than prior computer-using agents; the project
README claims 10%+ better success than state-of-the-art CUAs.

App Harness borrows the hybrid control idea and the app-profile idea, not the
multi-agent runtime. UFO2 is heavy because it embeds planning, knowledge, and
app-specific agents. App Harness keeps the bridge thin and lets the caller supply
the plan. The PiP isolation idea belongs in the safety roadmap.

Links:

- Paper: https://arxiv.org/abs/2504.14603
- Code and docs: https://github.com/microsoft/UFO

### Agent S

Agent S is an open-source computer-use agent framework. The original
ICLR 2025 paper introduced experience-augmented hierarchical planning and an
Agent-Computer Interface, reporting a 9.37 percentage point / 83.6% relative
improvement over its OSWorld baseline. Later versions moved quickly: Agent S3 is
claimed as the first to surpass human performance on OSWorld at 72.60%, and Agent
S4 reports 21.3% on the harder OSWorld 2.0 with an open model.

These are project-reported results and the versions change quickly. The useful
takeaway for App Harness is the interface: a compact, structured action and
observation space matters as much as the model. Agent S also shows that grounding
and planning improvements compound; the bridge should not assume that a better
model removes the need for reliable controls.

Links:

- Code: https://github.com/simular-ai/Agent-S
- Paper: https://arxiv.org/abs/2410.08164
- ICLR poster: https://iclr.cc/virtual/2025/poster/28525

### Cua

Cua provides open-source desktop automation, isolated sandboxes, local macOS VMs,
driver tools, and benchmarks for computer-use agents. Its Cua Driver targets native
apps and browsers on macOS, Windows, and Linux and offers background delivery when
the platform supports it. The repository is a broad infrastructure project rather
than a single bridge.

The tradeoff is scope. Sandboxes and VM fleets are excellent for training and
evaluation, but App Harness is aimed at attaching to an existing Windows desktop
with the user's installed apps and files. The useful ideas are the clean driver
boundary, cross-OS action abstraction, and explicit platform support boundaries
for background input.

Links:

- Code: https://github.com/trycua/cua
- Project site: https://cua.ai

## Windows automation bridges

### Windows-MCP (CursorTouch)

Windows-MCP is a lightweight, open-source MCP server for computer use on Windows
10 and 11. It exposes native UI interaction, app and window control, input
simulation, and state capture. It does not require a vision model; a DOM mode
filters browser UI for web work. Current releases require Python 3.14+.

The tradeoff is protocol and lifecycle. An MCP server is a long-lived process with
a tool schema, while App Harness is a stateless CLI-shaped bridge with one JSON
envelope. Windows-MCP is useful evidence that UIA plus optional screenshots is
practical, and its tool naming is a useful comparison point. It is not the same
security or deployment model.

Link: https://github.com/CursorTouch/Windows-MCP

### Windows MCP Server

Windows MCP Server is a separate product that offers direct control of Windows apps
through MCP or a CLI, with both structured control reads and screenshots. Its
published benchmark compared controls-first and screenshots-only routes on 16
trials across Notepad, Word, PowerPoint, and Chrome with two models. Controls-first
completed 8 of 8 tasks; screenshots-only completed 7 of 8. Across the seven
app/model pairs where both routes completed, controls-first used a median 34.9%
fewer input tokens and 34.3% less framework session time.

This is vendor-reported, with a small task set and two models. It is still useful
evidence for the same design choice as the A11y-Compressor ablation: read the
control, do not pay for a picture of the control, and keep screenshots as a
fallback. Do not treat the 34.9% figure as a universal token-savings claim.

Links:

- Product: https://windowsmcpserver.dev/
- Benchmark: https://windowsmcpserver.dev/benchmark/

### Terminator

Terminator is an MIT-licensed, Rust-based Windows computer-use tool with a
Playwright-style locator API and an MCP agent. Its `click_element` router exposes
five grounding modes: the UI tree (default), OCR, OmniParser, Gemini vision, and
the browser DOM. It also emphasizes background operation without taking over the
user's cursor and keyboard.

The router is the direct inspiration for the accessibility-first order in
[architecture.md](architecture.md). Terminator is Windows-only and optimized for
deterministic automation with AI recovery; App Harness keeps the router as a design
target. The current protocol exposes UIA actions, screenshot capture, and the Excel
COM path; DOM, OCR, and vision grounding remain roadmap items.

Links:

- Code: https://github.com/mediar-ai/terminator
- Site: https://www.useterminator.com/

## Record, compile, verify

### OpenAdapt

OpenAdapt records a person's or agent's GUI actions, compiles the demonstration
into a replayable program, and verifies the result against the system of record.
Its capture tool records mouse, keyboard, screen video, and accessibility data on
Windows and macOS. The compiled program runs without model calls, which makes it
cheap and deterministic compared with re-deciding every click.

The verification evidence is the part App Harness should copy. In OpenAdapt's
reported OpenEMR fault-injection study, an agent claimed success on all 30 bad
saves; reading the saved record back caught 25 of 30 and confirmed all 5 clean
saves, with no false alarms. That is a concrete argument for L2/L3 verification
rather than trusting a success banner.

The tradeoff is generalization. Record/replay is excellent for stable, repeated
workflows and brittle when the app or data changes. A hybrid design uses the
recorded path as a fast route and falls back to agentic control when a check
fails. App Harness does not implement record/replay; the lesson is the read-back
contract.

Links:

- Code: https://github.com/OpenAdaptAI/OpenAdapt
- Capture package: https://github.com/OpenAdaptAI/OpenAdapt/tree/main/packages/capture

## Evidence summary

| Claim | Evidence | Caveat |
| --- | --- | --- |
| Desktop agents are far from human reliability | OSWorld 72.36% human vs 12.24% best model (2024) | Historical baseline; newer agents score higher on OSWorld 1.0 |
| Long-horizon work is much harder | OSWorld 2.0 best 20.6% binary completion, 54.8% partial | Single benchmark design and step budget |
| Windows remains hard | WAA 74.5% human vs 19.5% best agent | 2024 result; task mix and agent implementations vary |
| Screenshots alone are weak | A11y-Compressor 7.0% screenshot vs 15.6% linearized tree | One model, 358 OSWorld tasks |
| Compression helps | A11y-Compressor 20.7% compressed, 22% of tree tokens, +5.1 points | Rule-based compression; not a universal token result |
| Controls-first can save tokens | Windows MCP Server 8/8 vs 7/8; median 34.9% fewer input tokens | Vendor-reported, 16 trials, two models |
| Hybrid UIA plus API is practical | UFO2 across 20+ Windows apps, PiP, native actions | Project-reported; heavyweight system |
| Independent verification catches false success | OpenAdapt caught 25 of 30 injected bad saves that an agent reported as success | Vendor-reported fault injection |

## Implications for App Harness

1. Make the accessibility tree the primary observation and compress it before it
   reaches a model. Keep screenshots for inspection and fallback.
2. Keep the semantic action ladder: UIA pattern, value set, keys, click. Use COM
   for Excel ranges instead of pretending cells are ordinary controls.
3. Return structured state, not just booleans, so the caller can read back and
   compare. Build verification recipes into app profiles when the format exists.
4. Treat app profiles as the place for selectors, quirks, preferred tiers, and
   destructive-action classes. A generic router cannot know every app.
5. Do not confuse short-task benchmark wins with long-horizon reliability. Measure
   recovery, verification, and constraint retention as well as success.
6. Keep the bridge small. Planning, memory, and model choice belong to the caller;
   the bridge owns perception, action, and evidence.
7. Design for foreground-first today. Add background input only where the app and
   platform actually support it, and make the capability explicit.

## Open questions

- How much tree compression is safe before selectors or spatial relationships are
  lost for a given app?
- Which verification level is worth the cost for common desktop tasks?
- Can a stateless bridge expose enough event information for reliable waits without
  becoming a daemon?
- How should approvals bind to an action when the target control is resolved only
  at execution time?
- What is the right isolation boundary for Excel: a separate instance, a separate
  user, or a separate VM?
