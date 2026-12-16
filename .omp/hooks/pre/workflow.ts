/**
 * workflow.ts — the omp side of this playbook's machine gates.
 *
 * omp discovers TypeScript/JavaScript hook factories under `.omp/hooks/pre/`
 * and binds them to every session, including task subagents. This factory maps
 * the three events the workflow depends on onto the tested shell scripts:
 *
 *   session_start     -> session-start.sh        (progress read-out; clear a
 *                                                  new validator's stale token)
 *   tool_call         -> commit-gate.sh          (block `git commit` without a verdict)
 *                        destructive-gate.sh     (block direct destructive commands)
 *   assistant_message -> validator-sentinel.sh   (record the validator's PASS hash)
 *
 * `assistant_message` rather than `agent_end`: agent-core invokes the event
 * subscriber fire-and-forget, so an `agent_end` handler can still be awaiting
 * after the task returns and the orchestrator reaches `git commit`. The
 * assistant_message handler is awaited before persistence, so the token is on
 * disk before the task result is.
 *
 * The shell scripts keep the logic and the tests (`test_gate.sh`,
 * `test_destructive_gate.sh`, `session-start.selftest.sh`) keep covering it.
 * Keeping the bridge thin is deliberate: omp's `tool_call` handlers fail
 * closed, while a shell hook that times out does not.
 *
 * No imports: omp runs this under Bun, and the scripts are resolved from this
 * file's own directory so the current working directory cannot change which
 * gate runs.
 */

const HOOKS = `${import.meta.dir}/..`;

/** The text blocks of one finalized assistant message. */
function messageText(message) {
	const content = message?.content;
	if (typeof content === "string") return content;
	if (!Array.isArray(content)) return "";
	return content
		.filter(block => block?.type === "text")
		.map(block => block.text)
		.join("\n");
}

export default function workflow(pi) {
	pi.on("session_start", async (_event, ctx) => {
		// A new validator run supersedes any token from an earlier one. Clear it
		// now, so a crash before a verdict leaves the gate shut.
		if (ctx.agent?.kind === "sub" && ctx.agent?.name === "validator") {
			await pi.exec("bash", [`${HOOKS}/validator-sentinel.sh`, ""], {
				cwd: ctx.cwd,
				timeout: 5000,
			});
			return;
		}

		// Subagents get their own fresh context; the plan read-out would be noise
		// there, and the orchestrator is the only session that schedules work.
		if (ctx.agent?.kind !== "main") return;

		const result = await pi.exec("bash", [`${HOOKS}/session-start.sh`], {
			cwd: ctx.cwd,
			timeout: 5000,
		});
		const text = result.stdout.trim();
		if (!text) return;

		pi.sendMessage({
			customType: "workflow-plan",
			content: text,
			display: true,
			attribution: "agent",
		});
	});

	pi.on("tool_call", async (event, ctx) => {
		if (event.toolName !== "bash") return;
		const command = String(event.input?.command ?? "");
		if (!command.trim()) return;

		for (const gate of ["commit-gate.sh", "destructive-gate.sh"]) {
			const result = await pi.exec("bash", [`${HOOKS}/${gate}`, command], {
				cwd: ctx.cwd,
				timeout: 15000,
			});
			if (result.code === 0) continue;

			// Any non-zero is a refusal, not just the script's 2: a missing script,
			// a crash, or a timeout must not turn into an open gate.
			const reason =
				result.stderr.trim() ||
				result.stdout.trim() ||
				"Blocked: the workflow gate could not verify this command.";
			return { block: true, reason };
		}
	});

	pi.on("assistant_message", async (event, ctx) => {
		if (ctx.agent?.kind !== "sub" || ctx.agent?.name !== "validator") return;

		// The verdict rule lives in validator-sentinel.sh, where test_gate.sh
		// covers it: one rule in one tested place, because a second copy of the
		// rule drifted once already.
		await pi.exec("bash", [`${HOOKS}/validator-sentinel.sh`, messageText(event.message)], {
			cwd: ctx.cwd,
			timeout: 15000,
		});
	});
}
