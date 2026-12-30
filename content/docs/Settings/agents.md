---
weight: 5
title: "Agents"
description: "Configure AI agents with providers, models, skills, and tools"
tags: ["settings", "agents", "pi", "tools"]
icon: "article"
date: "2025-02-20T20:54:52-05:00"
lastmod: "2026-12-30T00:00:00-05:00"
toc: true
---

![The Agents settings page in the Mule web UI, listing agents with their provider, model, and system prompt configuration](https://storage.googleapis.com/mule-storage/agents.png)

Agents are the core workers in Mule. Each agent is configured with an AI Provider, Model, and a system prompt that defines its behavior.

## Agent Configuration

When creating an agent, you configure:

- **Name**: A descriptive identifier for the agent
- **Description**: What this agent does (optional)
- **AI Provider**: The configured AI provider to use
- **Model**: The specific model from that provider (format: `provider/model-id`, e.g., `anthropic/claude-sonnet-4.5`)
- **System Prompt**: Instructions that define the agent's behavior and capabilities
- **Tools**: External capabilities recorded against the agent (filesystem, bash, HTTP, database, memory). These are database records managed through `/api/v1/tools`; see [Tools](/docs/settings/tools/#how-tools-actually-reach-the-agent) for what actually reaches a running agent
- **Skills**: pi agent skills that extend the agent's capabilities (assigned through the database; each enabled skill's path becomes `--skill` on the `pi` command line)
- **PI Config**: Advanced settings for the PI runtime (thinking level, etc.)
- **External Reference**: An optional identifier that links the agent to its counterpart in an external system (see [External Reference](#external-reference))

## External Reference

Every agent carries an optional `external_ref` field used for cross-system agent addressing. It stores the identifier of the agent's counterpart in an external system — for example, a forge agent UUID — so Mule jobs and wakes can refer back to the original agent.

The field is a plain string on the agent JSON, accepted by `POST /api/v1/agents` and returned unchanged by the agent endpoints:

```json
{
  "name": "forge-worker",
  "model_id": "anthropic/claude-sonnet-4.5",
  "external_ref": "3f2a1b9c-0d4e-4f60-9a11-52c7e8f0a1b2"
}
```

It is backed by the `external_ref` column added in migration `0011_add_external_ref_to_agents.sql` (see [Database](/docs/settings/database/#migrations)). Leave it empty for agents that exist only inside Mule.

## PI Configuration

`pi_config` is a free-form JSONB column on the agent record: whatever you send
is stored and echoed back by the agent endpoints. **Only one key is read by
the runtime today** — `thinking_level` (see
[Thinking Levels](#thinking-levels)). Everything else in the example below is
accepted, persisted, and currently inert; it is documented because the web UI
sends it and because the pi bridge supports the corresponding flags:

```json
{
  "thinking_level": "medium",
  "skills": ["skill-id-1", "skill-id-2"],
  "tools": ["read", "write", "edit", "bash", "grep", "find"],
  "extensions": ["extension-name"],
  "working_dir": "/path/to/default/directory"
}
```

> **How skills really work.** Skills reach `pi` through the **database
> assignment**, not this column: `PUT /api/v1/agents/{id}/skills` stores
> `agent_skills` rows, and the runtime passes each enabled skill's `path` to
> `pi` as `--skill <path>`. The `pi_config.skills` array is not read. See
> [Skills](/docs/settings/skills/).

### Thinking Levels

The `thinking_level` setting controls how much reasoning the agent applies before responding:

| Level | Description |
|-------|-------------|
| `off` | No extended thinking - fastest response |
| `minimal` | Minimal reasoning for simple tasks |
| `low` | Light reasoning for straightforward queries |
| `medium` | Balanced reasoning (default) |
| `high` | Deep reasoning for complex problems |
| `xhigh` | Maximum reasoning depth |

Higher thinking levels result in more thoughtful responses but take longer to generate. Adjust based on task complexity.

### Additional Configuration Options

These keys are **stored but not consumed** by the runtime (`pi_config` is
JSONB, so they survive create/update):

| Option | Type | Status |
|--------|------|--------|
| `skills` | array | Not read — use `PUT /api/v1/agents/{id}/skills` instead |
| `tools` | array | Not read — `pi` starts with its default tool set (the bridge supports `--tools`, but `AgentRuntime` never sets it) |
| `extensions` | array | Not read — the bridge supports `--extension`, but `AgentRuntime` never sets it |
| `working_dir` | string | Not read — the working directory comes from the **job** (`working_directory` on the job; see [Working Directory](/docs/tutorials/working-directory)) |

> **Note**: There are two places skills appear:
> 1. **PI Config `skills` array**: stored on the agent, **not** read by the runtime
> 2. **Database skill assignment**: `/api/v1/agents/{id}/skills` → `agent_skills`
>    rows → each enabled skill's `path` becomes `--skill <path>` on the `pi`
>    command line
>
> Only the database assignment reaches the running agent.

### Available Tools

Agents run inside the `pi` runtime, so the tools an agent can call are **pi's
own built-in tools**, not Mule's database tool records. The set `pi` exposes
by default (and what a `--tools` allow-list would select from) is:

| Tool | Description |
|------|-------------|
| `read` | Read file contents |
| `write` | Write content to files |
| `edit` | Make surgical edits to files |
| `bash` | Execute shell commands |
| `grep` | Search for patterns in files |
| `find` | Find files by name or pattern |

Mule does not currently pass `--tools` or `--no-tools` for agent executions, so
you cannot narrow this set per agent from Mule today; see
[Tools](/docs/settings/tools/#how-tools-actually-reach-the-agent) for what the
`/api/v1/tools` records do and do not do.

## System Prompt

The system prompt defines how the agent behaves. The system prompt is sent as-is to the AI model, so you can include any instructions you want the agent to follow.

For best results with code-related tasks, include:
- Clear instructions on what the agent should do
- Examples of expected input and output
- Any constraints or requirements
- References to relevant files or patterns

Example system prompt:
```
You are a code review assistant. Your task is to:
1. Read the provided code changes
2. Identify potential bugs, security issues, or style problems
3. Suggest improvements in a clear, actionable format

When reviewing, consider:
- Code clarity and maintainability
- Error handling
- Performance implications
- Security best practices
```

## Tools

Agents can carry tool associations for inventory and cross-system tool policy.
For complete documentation on the tool layer and what reaches a running agent,
see the [Tools documentation](/docs/settings/tools).

The tool records Mule validates and stores are:

- **filesystem**: Read and write files on the system
- **bash**: Execute shell commands
- **http**: Make HTTP requests to external APIs
- **database**: Query databases directly
- **memory**: Store and retrieve semantic memories using vector embeddings

### Memory Tool Configuration

When using the memory tool, the agent can store and retrieve information using semantic search. The memory configuration includes:

- **Database URL**: PostgreSQL database for vector storage
- **Embedding Provider**: AI provider for generating embeddings
- **Embedding Model**: Specific embedding model to use
- **Embedding Dimensions**: Vector size for the embedding model
- **Default TTL**: Time-to-live for stored memories (in seconds)
- **Default Top-K**: Number of similar memories to retrieve

## Skills

Skills extend agents with specialized capabilities using pi agent skills. Skills are stored at a specific path and can be enabled or disabled per skill.

To assign skills to an agent:
1. Create the skill with a name, description, and path
2. Assign the skill to the agent via the agent's skills configuration

Skills are executed by the pi runtime and can provide additional tools, knowledge, or capabilities to the agent.

## Execution Settings

### Working Directory

Agents can be configured to operate within a specific working directory. This is useful for:

- Repository-specific operations
- Keeping file operations within a project structure
- Maintaining consistent paths across tool executions

### Timeout

Agents have a default timeout of 5 minutes for execution. If an agent takes longer, the operation will be aborted. Adjust the timeout based on the complexity of expected tasks.

### Image Support

Agents can process images in prompts when the AI provider supports vision capabilities. This enables:

- Analyzing screenshots or diagrams
- Reading visual code representations
- Processing images as part of the task context

## Validation Functions

After an agent generates code, validation can be performed through WASM modules. This allows you to:

- Run linters (gofmt, golangci-lint, ESLint, etc.)
- Execute tests (go test, pytest, etc.)
- Check code formatting
- Validate dependencies
- Run custom build checks

Validation modules receive the generated code as input and return pass/fail results. If validation fails, Mule can make additional attempts to fix issues.

## Multi-Agent Workflows

Multiple agents can be used together in workflows, with each agent handling different responsibilities:

- **Analysis Agent**: Reviews issues and plans code changes
- **Generation Agent**: Writes the actual code
- **Review Agent**: Validates and improves generated code
- **Commit Agent**: Creates appropriate commit messages

See the [Workflows documentation](/docs/settings/workflows) for details on chaining agents together in pipelines.

## Workflow Integration

Agents are typically used within workflows, where each workflow step can reference a specific agent. This allows you to:

- Chain multiple agents sequentially
- Pass output from one agent as input to another
- Include validation steps between agent executions
- Create sophisticated multi-agent pipelines for complex tasks
