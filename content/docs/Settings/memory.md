---
weight: 7
title: "Memory Configuration"
description: "Configure vector embedding storage for semantic search and context retention"
tags: ["settings", "memory", "rag", "embeddings"]
icon: "article"
date: "2026-03-28T00:00:00-05:00"
lastmod: "2026-12-30T00:00:00-05:00"
toc: true
---


Mule's memory system enables agents to store and retrieve information using semantic search powered by vector embeddings. This allows agents to maintain context across conversations, recall relevant information, and build on previous knowledge.

## Overview

The memory configuration controls how Mule stores and retrieves embeddings for semantic search. It's used by the memory tool that agents can access to:

- Store content with metadata for later retrieval
- Query stored content using semantic similarity
- Maintain persistent context across sessions
- Build knowledge bases for specialized agents

The memory tool runs in **vector mode** only when a valid memory configuration exists and an embedding provider can be initialized. If no `memory_config` row exists at startup, the `memory` tool is not registered at all; saving a configuration via the API registers it without a restart. If the embedding provider itself fails to initialize, the agent runtime falls back to a legacy in-process key-value `memory` tool (`get`/`set`/`delete`/`list`, no embeddings, contents lost on restart) until the next restart. See [Tools → Memory Tool](/docs/settings/tools/#memory-tool) for both modes.

> **Where the tool lives.** The `memory` tool is a Go tool in Mule's
> in-process registry (`internal/tools/registry.go`), and that registry is not
> on the `pi` agent execution path — agents are run by the `pi` CLI, which
> brings its own tool set. Saving a memory configuration therefore wires up the
> registry's vector memory tool (and its hot re-initialization on
> `PUT /api/v1/memory-config`); it does not by itself make a `pi`-executed
> agent call it. See
> [Tools → How Tools Actually Reach the Agent](/docs/settings/tools/#how-tools-actually-reach-the-agent).

## Memory Configuration Structure

```json
{
  "id": "default",
  "database_url": "postgres://user:pass@localhost:5432/dbname?sslmode=disable",
  "embedding_provider": "openai",
  "embedding_model": "text-embedding-3-small",
  "embedding_dims": 1536,
  "default_ttl_seconds": 604800,
  "default_top_k": 5,
  "created_at": "2026-03-28T10:00:00Z",
  "updated_at": "2026-03-28T10:00:00Z"
}
```

> **Note**: `database_url` points at the PostgreSQL database where the embedding vectors are stored (it defaults to the server's own database via the initial migration). `PUT /api/v1/memory-config` writes this field along with the others, so keep it pointed at a pgvector-capable database when updating the configuration.

## Configuration Fields

| Field | Type | Description |
|-------|------|-------------|
| `id` | string | Unique identifier (currently always "default") |
| `database_url` | string | PostgreSQL connection string for storing embeddings |
| `embedding_provider` | string | Embedding provider: a configured provider's ID, or a provider name to match (`openai`, `gemini`, `ollama`). Embedding calls currently go through an OpenAI-compatible endpoint |
| `embedding_model` | string | Specific embedding model to use |
| `embedding_dims` | int | Dimensionality of the embedding vectors |
| `default_ttl_seconds` | int | Default time-to-live for stored embeddings (in seconds) |
| `default_top_k` | int | Default number of results to return from searches |

## API Endpoints

### Get Current Configuration

```bash
curl http://localhost:8140/api/v1/memory-config
```

**Response:**
```json
{
  "id": "default",
  "database_url": "postgres://mule:mule@localhost:5432/mule?sslmode=disable",
  "embedding_provider": "openai",
  "embedding_model": "text-embedding-3-small",
  "embedding_dims": 1536,
  "default_ttl_seconds": 604800,
  "default_top_k": 5,
  "created_at": "2026-03-28T10:00:00Z",
  "updated_at": "2026-03-28T10:00:00Z"
}
```

### Update Configuration

```bash
curl -X PUT http://localhost:8140/api/v1/memory-config \
  -H "Content-Type: application/json" \
  -d '{
    "embedding_provider": "<provider-uuid>",
    "embedding_model": "text-embedding-3-small",
    "embedding_dims": 1536,
    "default_ttl_seconds": 86400,
    "default_top_k": 10
  }'
```

## Configuration Options

### Embedding Providers

Mule supports multiple embedding providers:

#### OpenAI

```json
{
  "embedding_provider": "openai",
  "embedding_model": "text-embedding-3-small",
  "embedding_dims": 1536
}
```

Available models:
- `text-embedding-3-small` (1536 dimensions)
- `text-embedding-3-large` (3072 dimensions)
- `text-embedding-ada-002` (1536 dimensions)

#### Any OpenAI-compatible endpoint

Mule always issues embedding calls through an **OpenAI-compatible client**
(`jbutlerdevgenai.NewProvider("openai", …)` in `internal/tools/registry.go`),
using the resolved provider's `api_base_url` as the base URL. Any service
that exposes the OpenAI `POST /embeddings` shape therefore works — point a
configured provider's `api_base_url` at it and reference that provider's ID:

```json
{
  "embedding_provider": "<provider-uuid-of-an-openai-compatible-provider>",
  "embedding_model": "bge-m3",
  "embedding_dims": 1024
}
```

> **Note:** Anthropic is **not** an embedding provider — it publishes no
> embedding models, and the OpenAI-compatible path cannot speak its API.
> The `gemini` and `ollama` names are matched only to locate a configured
> provider's credentials; the call itself still goes out over the
> OpenAI-compatible client using that provider's `api_base_url`.

#### Ollama (Local)

For local embeddings with Ollama:

```json
{
  "embedding_provider": "ollama",
  "embedding_model": "nomic-embed-text",
  "embedding_dims": 768
}
```

### TTL Configuration

The `default_ttl_seconds` field controls how long embeddings are stored before expiration:

| Value | Duration | Use Case |
|-------|----------|----------|
| 3600 | 1 hour | Temporary context |
| 86400 | 1 day | Daily sessions |
| 604800 | 1 week | Standard retention |
| 2592000 | 30 days | Long-term knowledge |
| 0 | No expiration | Permanent storage |

### Top-K Configuration

The `default_top_k` field controls how many results are returned from semantic searches:

| Value | Use Case |
|-------|----------|
| 1-3 | Precise, single-result lookups |
| 5 | Balanced results |
| 10-20 | Broad exploration |

## Memory Tool Operations

The operations the registered `memory` tool accepts:

### Store Content

Store information for later retrieval:

```json
{
  "operation": "store",
  "content": "The project uses Go 1.26 and PostgreSQL 16",
  "metadata": {
    "project": "mule",
    "category": "configuration"
  }
}
```

### Semantic Search (Retrieve)

Query stored content using natural language with semantic similarity. `query`
is **required**; `top_k` and `filters` (exact metadata match) are optional:

```json
{
  "operation": "retrieve",
  "query": "What programming language does the project use?",
  "top_k": 5,
  "filters": { "project": "mule" }
}
```

Each result carries `id`, `content`, `metadata`, `similarity`, `created_at`
(and `expires_at` when a TTL was set). There is no retrieve-by-`id`
operation — the adapter fails a retrieve without a `query`. To read or
change a known entry, address it by `id` with update or delete.

### Update Content

Replace the content (and optionally the metadata) of a stored memory:

```json
{
  "operation": "update",
  "id": "content-uuid",
  "content": "The project uses Go 1.26 and PostgreSQL 17",
  "metadata": { "project": "mule", "category": "configuration" }
}
```

### Delete Content

Remove specific content:

```json
{
  "operation": "delete",
  "id": "content-uuid"
}
```

## Example Configuration

Here's a complete example for configuring memory with OpenAI embeddings:

```bash
curl -X PUT http://localhost:8140/api/v1/memory-config \
  -H "Content-Type: application/json" \
  -d '{
    "embedding_provider": "openai",
    "embedding_model": "text-embedding-3-small",
    "embedding_dims": 1536,
    "default_ttl_seconds": 604800,
    "default_top_k": 5
  }'
```

## Best Practices

1. **Choose the right embedding model**: Match the model to your use case - smaller models are faster but less accurate
2. **Set appropriate TTL**: Balance storage costs with retention needs
3. **Configure top_k appropriately**: More results provide richer context but may slow responses
4. **Use metadata effectively**: Add relevant metadata to stored content for better filtering
5. **Monitor database size**: Embeddings can grow large - monitor and clean up old data periodically
6. **Test search quality**: Verify that semantic search returns relevant results for your domain
