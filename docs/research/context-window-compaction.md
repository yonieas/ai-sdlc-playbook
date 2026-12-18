# Context-window compaction threshold: 90% versus 30%

Research note for `.omp/context-budget.yml`. No product code or configuration was
changed.

## Question

The orchestrator compacts at 20% of its model window. Task subagents
(`implementer`, `validator`, reviewers, and generic `task`) override that to 90%.
Should they be changed to 30% to avoid the "dumb zone"?

## Short answer

30% is not an evidence-backed universal boundary. The smart zone / dumb zone
model is a practitioner heuristic, not a measured cliff. Benchmark evidence shows
gradual, model- and task-dependent degradation as context grows, and no study
identifies 30% of a 128k window (~38k tokens) as the point where quality falls.

Setting subagents to 30% will reduce exposure to long context, but it also makes
compaction much more frequent. Compaction is lossy: it replaces history with a
model-written summary. For detail-heavy coding work, early compaction can cost
more than the context rot it prevents.

A safer first change is a middle threshold, such as 50% (~64k tokens on a 128k
window), or a token threshold tuned to real tasks. Do not move every subagent to
30% without measuring task success, compaction count, and lost-detail failures.

## Evidence

- **Chroma, "Context Rot: How Increasing Input Tokens Impacts LLM Performance"
  (2025)** evaluated 18 models and found performance consistently degrades as
  input length increases. Degradation is not uniform and varies by model, task,
  and distractor similarity. It does not define a universal percentage boundary:
  <https://research.trychroma.com/context-rot>
- **Anthropic, "Effective context engineering for AI agents" (2025)** describes
  degradation as "a performance gradient rather than a hard cliff", driven by a
  finite attention budget. It recommends compaction near the context-window
  limit and warns that "overly aggressive compaction can result in the loss of
  subtle but critical context whose importance only becomes apparent later":
  <https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents>
- **NoLiMa (Modarressi et al., ICML 2025)** tests non-literal, latent-association
  retrieval. It reports that most tested models fall far below their short-context
  baseline by 32k tokens on that harder task. This is task-specific benchmark
  evidence, not a rule for all coding sessions:
  <https://arxiv.org/abs/2502.05167>
- **Matt Pocock, "Smart zone"** defines the term as a gradual session effect:
  same model and harness, more accumulated context, worse recall and instruction
  following. It puts common onset around 125k-150k tokens on frontier models but
  explicitly says this is debated. It is a heuristic definition, not a measured
  threshold: <https://raw.githubusercontent.com/mattpocock/dictionary-of-ai-coding/main/dictionary/Smart%20zone.md>
- **Actual Intelligence Labs, "We Went Looking for Context Rot at 700,000 Tokens"
  (2026)** ran static two-hop recall on Claude Sonnet 5: 100% at ~34k, 99.3% at
  ~80k, 94.4% at ~730k. It states this does not refute the dumb-zone claim because
  a working session accumulates its own noise, tool results, and failed attempts;
  that experiment was not run. It also advises against compacting by reflex:
  <https://actualintelligencelabs.ai/research/context-rot>
- **Anthropic API compaction docs** default threshold compaction to 150,000
  input tokens, not a fixed 30% of the window. This is a product default, not a
  quality guarantee, but it shows a threshold near the window end rather than at
  38k tokens: <https://platform.claude.com/docs/en/build-with-claude/compaction-threshold>

## What changes at 30% for omp subagents

In `.omp/context-budget.yml`, `thresholdPercent` is the context-maintenance
trigger as a percentage of the model window. `keepRecentTokens` stays at omp's
default 20,000.

| Window 128k | 90% threshold | 30% threshold |
| --- | ---: | ---: |
| Trigger tokens | ~115,200 | ~38,400 |
| Remaining tokens at trigger | ~12,800 | ~89,600 |
| Relative compaction frequency | baseline | ~3x earlier |

**Harness overhead matters.** Actual Intelligence Labs measured a steady ~29k
tokens of system prompt and tool definitions before any user content in Claude
Code CLI; its "34k" cell therefore contained only ~5k tokens of task content.
omp's threshold counts total context, and its own baseline depends on its system
prompt, tools, skills, and subagent definitions. Measure omp's baseline usage
first: if it is near 29k, a 30% trigger on a 128k window (~38.4k total) leaves
only ~9k tokens of working room before the first compaction. The effective
working budget is `threshold - baseline`, not the whole threshold.

Consequences:

- **30% control** reduces time spent in large contexts and leaves more room for
  tool output and response generation. This helps if the model degrades early on
  your tasks.
- **30% cost** is earlier and more frequent summarization. Each compaction can
  drop details that only become useful later: failed attempts, exact test output,
  requirements, and subtle diff history. Repeated summary-of-summary compaction
  compounds that loss.
- **90% risk** is that the subagent runs deep into the context where attention is
  spread thin and leaves little room for unexpected tool output. This is
  especially risky on tasks with many distractors or weak semantic matches.
- **Model and task dependence** means the same percentage is not equally safe
  across models. Younger Claude models show less recall loss on some static
  tests; older models and harder latent tasks degrade earlier. Measure with the
  model and agent roles this repo actually uses.

### 1M window

On a 1M window, 30% is ~300k tokens, so it is still above the ~125k-150k token
smart-zone heuristic. A percentage alone does not target that heuristic across
window sizes. omp accepts absolute thresholds (`compaction.thresholdTokens`, or
an integer such as `90000` in `task.agentCompactionThresholdOverrides`) and
model-specific thresholds (`compaction.modelThresholds`). Use a token cap around
100k-150k if that is the target, or roughly 10-15% for subagent overrides on a 1M
window. Working budget is `threshold - measured baseline` (~17.5k-26k in this
repo with `deepseek-v3`/`claude-v5` tokenizers).

Do not use one global token cap across different window sizes: 100k-150k leaves
almost no working room on a 128k window. Set per-model caps with
`compaction.modelThresholds` (for example `f100000` for a 1M model, `f50000`-
`f60000` for a 128k model) or use percentage/min thresholds.

`omp render-system` measures the main session only; `--agent-name` does not
change its output. Subagents have their own prompt, tool subset, shared context,
and skills. Measure a subagent's baseline from its first request
`usage.inputTokens` or its session `contextTokens`, not from the main
`render-system` output.

## Recommendation

1. Measure omp's baseline context usage (system prompt, tools, skills, agent
   definitions) and subtract it from each threshold. On a 128k window, a 30%
   threshold with a 29k baseline leaves only about 9k working tokens. On a 1M
   window, prefer an absolute token cap rather than a percentage if the target
   is the ~125k-150k smart-zone heuristic, but configure it per model so a
   smaller window does not inherit a cap larger than the window.
2. Do not change every override from 90% to 30% as an evidence-based fix. The
   evidence supports "less context is generally better than near-limit context",
   not a 30% cliff.
3. If a change is needed now, try a middle threshold such as 50% (~64k on 128k)
   for subagents, or 50-60% for detail-heavy implementer/validator agents. Keep
   it consistent across the same model unless measurements justify a split.
4. Run a small evaluation on real traces: compare task pass rate, human/validator
   corrections, compaction count, and "forgot an earlier detail" failures at
   90%, 50%, and 30%. Pick the lowest-cost threshold that does not increase
   failure rates.
5. Prefer keeping durable state in files (plan, tests, notes) so compaction
   loses less. That matters more than tuning a percentage without measurements.
