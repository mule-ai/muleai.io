---
weight: 8
title: "Tools"
description: "Mule's tool layer: the in-process Go tool registry, how tools do (and do not) reach a running agent, tool records via /api/v1/tools, and agent tool associations."
tags: ["settings", "tools", "bash", "filesystem", "http"]
icon: "article"
date: "2026-03-29T00:00:00-05:00"
lastmod: "2026-12-30T00:00:00-05:00"
toc: true
---


Tools extend Mule with capabilities to interact with external systems, execute commands, and manipulate data. This page covers two things that are easy to confuse: the **in-process Go tool registry** (`internal/tools`) and the **tool records** managed through `/api/v1/tools` (and the web UI). Read [How Tools Actually Reach the Agent](#how-tools-actually-reach-the-agent) first — it explains what does and does not change what a running agent can do.

## How Tools Actually Reach the Agent

Agents are executed by spawning the **`pi` CLI over RPC**
(`internal/agent/runtime.go` → `internal/agent/pirc`), and `pi` brings its
**own** tool set (read, write, edit, bash, grep, find, …). Concretely, today:

- **The Go built-in tools are not on the agent's execution path.** The
  in-process registry (`internal/tools.NewRegistryWithConfig`) registers
  `bash`, `filesystem`, `http`, `database`, and `memory`, but nothing in the
  agent or workflow execution path calls
  `Registry.Get(name).Execute(...)`. Its only live consumer is the
  **memory tool** re-initialization triggered by
  `PUT /api/v1/memory-config` (see
  [Memory Configuration](/docs/settings/memory)). The other four Go tools are
  reachable only from Go code (see `examples/bash_tool_demo.go`).
- **`GET /api/v1/tools` lists database rows, not the Go registry.** Tool
  records are configuration/metadata — useful for inventory, the web UI, and
  cross-system tool policy — and are validated on write (`metadata.tool_type`
  must be one of `http`, `database`, `memory`, `filesystem`; see
  [Validation](/docs/advanced/validation)). Assigning them to an agent via
  `POST /api/v1/agents/{id}/tools` writes an `agent_tools` row that
  `GET /api/v1/agents/{id}/tools` returns; it does **not** grant or remove a
  capability in the running `pi` process.
- **`pi`'s real tool switches are the bridge flags.** `pirc.Config` supports
  `Tools` (→ `--tools` allow-list), `NoTools` (→ `--no-tools`), and
  `Extensions` (→ `--extension`), but `AgentRuntime` does not currently
  populate them, so `pi` starts with its default tool set. See
  [pi RPC Bridge](/docs/advanced/pi-rpc-bridge/#configuration).

Practical consequence: to constrain what an agent may do, use
**skills** (assigned through the database → `--skill`, the one per-agent
setting that does reach `pi`), **policy rules** for tool-call verdicts
([Policy Engine](/docs/advanced/policy-engine)), and the **step types** you
put in a workflow — not the tool rows on this page.

## Built-in Go Tools

The registry registers five built-in tools at startup (`memory` only when a
memory configuration exists):

| Tool | Description | Use Case |
|------|-------------|----------|
| `bash` | Execute shell commands | Running scripts, git operations, build tools |
| `filesystem` | Read, write, and manage files | Code file operations, configuration management |
| `http` | Make HTTP requests | API calls, webhook triggers, data fetching |
| `database` | Query PostgreSQL databases | Data retrieval, database inspection |
| `memory` | Semantic storage and retrieval | Context retention, knowledge bases |

## Tool Registry

The Go tool registry (`internal/tools/registry.go`) is an in-process map of
`Name() → Tool`, where a `Tool` implements `Execute(ctx, params)` and
`GetSchema()`. It supports:

- `List()` / `GetToolNames()` — enumerate registered tools
- `Register(tool)` — add a tool (Go code, not an API call)
- `ReinitializeMemoryTool()` — rebuild the vector `memory` tool after
  `PUT /api/v1/memory-config`

> There is **no** HTTP endpoint that executes a registered tool, and no API
> that registers one at runtime. Custom tools are registered by Go code
> against the registry (see [Custom Tools](#custom-tools)); the `/api/v1/tools`
> endpoints only manage database records.

### Registered Tools

The following tools are registered by `NewRegistry` /
`NewRegistryWithConfig`:

- **memory**: Store and retrieve memories using vector embeddings (only when a
  `memory_config` row exists; see the two-mode note under
  [Memory Tool](#memory-tool))
- **filesystem**: File system operations (read, write, delete, list), rooted at `.`
- **http**: HTTP requests with support for headers and body
- **database**: Read-only (`SELECT`-only) PostgreSQL queries
- **bash**: Shell command execution via `bash -c` with a baked-in 30 s timeout

## Tool Management API

### List All Tools

```bash
curl http://localhost:8140/api/v1/tools
```

**Response:**
```json
{
  "data": [
    {
      "id": "tool-uuid",
      "name": "bash",
      "description": "Execute shell commands with configurable timeout",
      "created_at": "2026-03-29T10:00:00Z",
      "updated_at": "2026-03-29T10:00:00Z"
    }
  ]
}
```

### Register a Custom Tool

```bash
curl -X POST http://localhost:8140/api/v1/tools \
  -H "Content-Type: application/json" \
  -d '{
    "name": "my-custom-tool",
    "description": "A custom tool for specific functionality",
    "metadata": {
      "category": "custom",
      "version": "1.0"
    }
  }'
```

### Get a Tool by ID

```bash
curl http://localhost:8140/api/v1/tools/{id}
```

### Update a Tool

```bash
curl -X PUT http://localhost:8140/api/v1/tools/{id} \
  -H "Content-Type: application/json" \
  -d '{
    "description": "Updated description",
    "metadata": {
      "version": "1.1"
    }
  }'
```

### Delete a Tool

```bash
curl -X DELETE http://localhost:8140/api/v1/tools/{id}
```

## Agent Tool Assignment

These routes manage `agent_tools` rows (metadata; see
[How Tools Actually Reach the Agent](#how-tools-actually-reach-the-agent)).
Tool records are **global** — `primitive.Tool` carries no `owner_id` — while
agents are owner-scoped, so any key may reference any tool id.

### List Tools Assigned to an Agent

```bash
curl http://localhost:8140/api/v1/agents/{agent_id}/tools
```

**Response:**
```json
{
  "data": [
    {
      "id": "tool-uuid",
      "name": "filesystem",
      "description": "File system operations"
    },
    {
      "id": "tool-uuid-2",
      "name": "bash",
      "description": "Execute shell commands"
    }
  ]
}
```

### Assign Tools to an Agent

```bash
# Each request associates ONE tool (body: {tool_id})
curl -X POST http://localhost:8140/api/v1/agents/{agent_id}/tools \
  -H "Content-Type: application/json" \
  -d '{
    "tool_id": "tool-uuid-1"
  }'

curl -X POST http://localhost:8140/api/v1/agents/{agent_id}/tools \
  -H "Content-Type: application/json" \
  -d '{
    "tool_id": "tool-uuid-2"
  }'
```

### Remove a Tool from an Agent

```bash
curl -X DELETE http://localhost:8140/api/v1/agents/{agent_id}/tools/{tool_id}
```

## Tool Configuration

### Bash Tool

The bash tool executes shell commands via `bash -c` with a fixed 30-second
timeout (set when the tool instance is constructed):

```yaml
tool_type: bash
command: "go build -o app ./cmd/api"
```

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| `command` | string | The shell command to execute (required) |

**Behavior notes:**

- Commands run through `bash -c`, so pipelines, redirects, and `&&`
  chaining all work.
- The timeout is baked into the tool instance (currently 30 s); a command
  that exceeds it fails with `command timed out after 30s`. There is no
  per-invocation `timeout` parameter.
- The tool's working directory is an instance property (default: the
  server's current directory, overridable per job via the job's
  `working_directory`; see [Working Directory](/docs/tutorials/working-directory)).
  It is not an execution parameter.
- Results are returned as `{ "command", "exitCode", "stdout", "stderr" }`.
  Output is captured combined (stderr merged into `stdout`), so `stderr`
  is always empty.

### Filesystem Tool

File operations for reading, writing, and managing files. The tool is
registered with its root pinned to the server's working directory; paths
are resolved relative to it:

```yaml
tool_type: filesystem
action: "read"  # read, write, delete, list, exists
path: "src/main.go"
```

**Actions:**
| Action | Description | Parameters |
|--------|-------------|------------|
| `read` | Read file contents | `path` |
| `write` | Write content to file | `path`, `content` |
| `delete` | Delete a file | `path` |
| `list` | List directory contents | `path` (optional, defaults to the root) |
| `exists` | Check if file exists | `path` |

### HTTP Tool

Make HTTP requests to external APIs:

```yaml
tool_type: http
url: "https://api.example.com/data"
method: "GET"
headers:
  Authorization: "Bearer token"
  Content-Type: "application/json"
```

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| `url` | string | The URL to request (required; `http`/`https` only) |
| `method` | string | HTTP method (default: `GET`; GET, POST, PUT, PATCH, DELETE) |
| `headers` | object | Request headers |
| `body` | object | Request body, JSON-encoded; for POST/PUT/PATCH the `Content-Type` defaults to `application/json` if not set |

### Database Tool

Run read-only PostgreSQL queries. The tool is deliberately **SELECT-only**:
any statement not starting with `SELECT` is rejected with
`only SELECT queries are allowed for security reasons`, and there is no
write (`execute`) mode:

```yaml
tool_type: database
query: "SELECT * FROM users WHERE active = true"
connection_string: "postgres://user:pass@localhost:5432/mydb?sslmode=disable"
```

**Parameters:**
| Parameter | Type | Description |
|-----------|------|-------------|
| `query` | string | The SQL query to execute (required; must start with `SELECT`) |
| `connection_string` | string | PostgreSQL connection string (required; the tool opens a fresh connection per call) |

### Memory Tool

The `memory` tool has **two modes** depending on whether a valid memory
configuration exists at startup (see [Memory Configuration](/docs/settings/memory)):

- **Vector mode** (default when configured): embeddings are generated by the
  configured provider and stored in PostgreSQL; the tool supports the
  `store`, `retrieve`, `update`, and `delete` operations described below.
- **Legacy key-value fallback**: if the configured registry cannot be created
  (e.g. the embedding provider fails to initialize), the runtime falls back to
  a simple in-process key-value `memory` tool with the `get`, `set`, `delete`,
  and `list` operations (`key`/`value` parameters). Contents are not
  persisted across restarts, and this fallback mode cannot hot-switch to
  vector mode — restart the server after fixing the configuration.

If no `memory_config` row exists at startup, the `memory` tool is simply not
registered (the other four tools are). Saving a configuration via
`PUT /api/v1/memory-config` then reinitializes the registry in-process, so the
vector memory tool becomes available without a restart.

#### Vector mode operations

Store and retrieve semantic memories using vector embeddings:

```yaml
tool_type: memory
operation: "store"  # store, retrieve, update, delete
content: "Important information to remember"
metadata:
  category: "project"
  tags: ["important"]
```

**Operations:**

#### Store Content
```yaml
operation: "store"
content: "The project uses Go 1.26 and PostgreSQL 16"
metadata:
  project: "mule"
  category: "configuration"
```

#### Semantic Search
```yaml
operation: "retrieve"
query: "What programming language does the project use?"
top_k: 5
```

#### Update Content
```yaml
operation: "update"
id: "memory-uuid"
content: "Updated information"
metadata:
  updated: true
```

#### Delete Content
```yaml
operation: "delete"
id: "memory-uuid"
```

## Custom Tools

### Creating Custom Tools

To create a custom tool, implement the `Tool` interface:

```go
package tools

import (
    "context"
    "fmt"
)

type MyTool struct{}

func (t *MyTool) Name() string {
    return "my-custom-tool"
}

func (t *MyTool) Description() string {
    return "Custom functionality for agents"
}

func (t *MyTool) IsLongRunning() bool {
    return false
}

func (t *MyTool) Execute(ctx context.Context, params map[string]interface{}) (interface{}, error) {
    // Extract parameters
    input, ok := params["input"].(string)
    if !ok {
        return nil, fmt.Errorf("input parameter is required")
    }

    // Process and return result
    return map[string]interface{}{
        "result":  fmt.Sprintf("processed: %s", input),
        "success": true,
    }, nil
}

func (t *MyTool) GetSchema() map[string]interface{} {
    return map[string]interface{}{
        "type": "object",
        "properties": map[string]interface{}{
            "input": map[string]interface{}{
                "type":        "string",
                "description": "The input to process",
            },
        },
        "required": []string{"input"},
    }
}
```

### Registering Custom Tools

Register your tool in the registry:

```go
registry := tools.NewRegistry()
registry.Register(&MyTool{})
```

## Tool Selection in Agents

When creating or updating an agent, you can specify which tools it has access to:

## Tool Selection in Agents

Because tool rows are metadata (see
[How Tools Actually Reach the Agent](#how-tools-actually-reach-the-agent)),
assign them **after** creating the agent with the assignment route — the
agent create/update handlers accept `skill_ids`, **not** a `tool_ids` field,
so a `tool_ids` key in the create body is silently ignored:

```bash
# 1. create the agent (skills only are honoured here)
curl -X POST http://localhost:8140/api/v1/agents \
  -H "Content-Type: application/json" \
  -d '{
    "name": "coding-assistant",
    "description": "Agent with file and command tools",
    "provider_id": "provider-uuid",
    "model_id": "claude-sonnet-4-20250514",
    "system_prompt": "You are a helpful coding assistant."
  }'

# 2. record tool associations
curl -X POST http://localhost:8140/api/v1/agents/<agent_id>/tools \
  -H "Content-Type: application/json" \
  -d '{ "tool_id": "bash-tool-uuid" }'
```

## Best Practices

1. **Assign tools based on task requirements**: Only give agents the tools they need
2. **Set appropriate timeouts**: Longer operations may need increased timeout values
3. **Use memory for context**: Store important information using the memory tool
4. **Secure sensitive operations**: Restrict database and bash tool access to trusted agents
5. **Test tool configurations**: Verify tool behavior before deploying agents
6. **Monitor tool usage**: Track which tools are being used and how often

## Troubleshooting

### Tool Not Found

If a tool record is missing from `GET /api/v1/tools`:
1. Verify the tool is registered: `GET /api/v1/tools`
2. Check the tool is assigned to the agent: `GET /api/v1/agents/{id}/tools`
3. Remember these are database records: an agent reporting "tool not found"
   during a run is a **`pi` runtime** tool issue (the tool `pi` itself
   provides), not a missing record here

### Database Connection Issues

For database tool errors:
1. Verify PostgreSQL is running: `docker-compose ps postgres`
2. Check the connection string in environment
3. Ensure the database user has appropriate permissions

### Memory Tool Errors

If the memory tool fails:
1. Verify memory configuration is set: `GET /api/v1/memory-config`
2. Check the embedding provider is configured correctly
3. Ensure PostgreSQL has the required schema

### HTTP Request Failures

For HTTP tool errors:
1. Verify the URL is accessible: `curl -I <url>`
2. Check authentication headers are correct
3. Ensure the endpoint supports the HTTP method used

## Related Documentation

- [Agents](/docs/settings/agents) - Configure agents with tools
- [Memory Configuration](/docs/settings/memory) - Configure vector embeddings
- [Workflows](/docs/settings/workflows) - Chain tools in workflows
- [Integrations](/docs/advanced/integrations) - External integrations
