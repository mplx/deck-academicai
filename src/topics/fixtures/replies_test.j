# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# academicai - replies for the fake server. Spliced into academicai_test.j
# via include.
#
# The successful replies follow the examples of the API reference (Platform
# API Docs v1.0.7), with the fields its examples elide filled in from the
# envelope it documents. The reference documents no error body; the error
# replies follow the shape the service sends.

# GET /api/v1/llm/models, the reference's example with a second model
def const MODELS as string init '{
    "data": [
        {
            "contextWindow": 200000,
            "costs": [
                {"cost": 0.0025, "costType": "input_tokens"},
                {"cost": 0.00125, "costType": "input_tokens"},
                {"cost": 0.01, "costType": "output_tokens"},
                {"cost": 0.005, "costType": "per_tool_call"}
            ],
            "modelName": "gpt-5-large",
            "outputTokenLimit": 100000
        },
        {
            "contextWindow": 128000,
            "costs": [],
            "modelName": "mistral-large-2411",
            "outputTokenLimit": 4096
        }
    ],
    "message": "Models list retrieved successfully",
    "method": "GET",
    "path": "/api/v1/llm/models",
    "success": true,
    "timestamp": "2025-12-10T09:09:58.672269+00:00Z"
}';

# a refusal on a 2xx, in the envelope's fields
def const KB_UNAVAILABLE as string init '{
    "success": false,
    "message": "Knowledge base is not ready",
    "method": "POST",
    "path": "/api/v1/llm/chat",
    "timestamp": "2025-12-10T09:09:58.672269+00:00Z",
    "meta": {"error": {"internalErrorCode": 603}}
}';

# a validation refusal: HTTP 400, internalErrorCode 404
def const VALIDATION as string init '{
    "success": false,
    "message": "messages: Field required",
    "method": "POST",
    "path": "/api/v1/llm/chat",
    "timestamp": "2025-12-10T09:09:58.672269+00:00Z",
    "meta": {"error": {"internalErrorCode": 404}}
}';

# a validation error as FastAPI writes it, should a route send one (assumed)
def const FASTAPI_DETAIL as string init '{
    "detail": [
        {"loc": ["body", "model"], "msg": "Field required", "type": "missing"},
        {"loc": ["body", "messages"], "msg": "Field required", "type": "missing"}
    ]
}';

# POST /api/v1/llm/chat
def const CHAT_REPLY as string init '{
    "success": true,
    "message": "Chat completion created successfully",
    "method": "POST",
    "path": "/api/v1/llm/chat",
    "timestamp": "2025-12-10T09:09:58.672269+00:00Z",
    "data": {
        "role": "assistant",
        "model": "gpt-6.1-terra",
        "content": "OK",
        "finishReason": "stop",
        "usage": {"promptTokens": 195, "completionTokens": 5, "totalTokens": 200}
    }
}';

# POST /api/v1/llm/chat in RAG mode, the reference's example
def const RAG_REPLY as string init '{
    "success": true,
    "message": "Chat completion created successfully",
    "data": {
        "model": "gpt-4o",
        "role": "assistant",
        "content": "Here is a summary of your Q2 report [1].",
        "finishReason": "stop",
        "usage": {"promptTokens": 152, "completionTokens": 74, "totalTokens": 226},
        "citations": [
            {
                "index": 1,
                "source": {
                    "documentId": "00000000-0000-4000-8000-000000000002",
                    "documentName": "Document Name.pdf",
                    "knowledgeBaseId": "00000000-0000-4000-8000-000000000003",
                    "pageContent": "Document Content ...",
                    "pageNumber": 2
                },
                "sourceType": "document"
            }
        ]
    }
}';

# GET /api/v1/knowledge-base/, the reference's example
def const KB_LIST as string init '{
    "data": [
        {"id": "kb-uuid-1", "name": "Product Documentation", "state": "ready", "documents": []},
        {"id": "kb-uuid-2", "name": "Internal Policies", "state": "processing"}
    ],
    "message": "Knowledge Bases retrieved successfully",
    "success": true
}';

# POST /api/v1/knowledge-base/, 201
def const KB_CREATED as string init '{
    "data": {
        "id": "new-kb-uuid",
        "name": "New Product Documentation",
        "state": "created",
        "documents": []
    },
    "message": "Knowledge Base created successfully",
    "success": true
}';

# GET /api/v1/knowledge-base/{id}, the reference's example
def const KB_ONE as string init '{
    "data": {
        "id": "kb-uuid-1",
        "name": "Product Documentation",
        "state": "ready",
        "documents": [
            {
                "id": "doc-uuid-1",
                "name": "manual.pdf",
                "sizeBytes": 1024000,
                "pageCount": 50,
                "lastUpdated": 1700000000.0,
                "indexed": true
            }
        ]
    },
    "message": "Knowledge Base retrieved successfully"
}';

# POST /api/v1/knowledge-base/{id}/files, 201
def const KB_UPLOADED as string init '{
    "data": {"id": "new-document-uuid", "name": "notes.txt"},
    "message": "File uploaded successfully.",
    "success": true
}';

# POST /api/v1/knowledge-base/{id}/ingest, 202
def const KB_INGESTING as string init '{
    "message": "Ingestion process for knowledge base kb-uuid-1 has been started.",
    "success": true
}';

# DELETE, 200
def const KB_DELETED as string init '{"message": "Deleted successfully", "success": true}';

/**
 * A status reply.
 *
 * @param state {string} the state
 * @param progress {string} the progress as JSON, `null` for none
 * @param errors {string} the errors list as JSON
 * @return {string} the reply
 */
func statusReply(state as string, progress as string, errors as string) {
    return '{"data": {"errors": ' + $errors + ', "id": "kb-uuid-1", "name": "Docs", "progress": ' +
        $progress + ', "state": "' + $state + '"}, "success": true}';
}

# POST /api/v1/tailored-ai/, 201, the reference's example
def const TAI_CREATED as string init '{
    "data": {
        "createdAt": 1765184807.56,
        "id": "a1b2c3d4-0000-4000-8000-000000000001",
        "knowledgeBases": [],
        "name": "Customer Support Assistant",
        "systemPrompt": "You are a friendly and helpful customer support assistant.",
        "summary": "AI to help with common customer questions.",
        "updatedAt": 1765184807.56
    },
    "message": "Tailored AI created successfully",
    "success": true
}';

# GET /api/v1/tailored-ai/, the reference's example (entries without prompts)
def const TAI_LIST as string init '{
    "data": [
        {
            "id": "a1b2c3d4-0000-4000-8000-000000000001",
            "name": "Customer Support Assistant",
            "summary": "AI to help with common customer questions."
        },
        {
            "id": "b2c3d4e5-f6a7-8901-2345-67890abcdef1",
            "name": "Marketing Copy Generator",
            "summary": "Generates creative marketing copy.",
            "knowledgeBases": [{"id": "kb-uuid-1", "name": "Docs"}]
        }
    ],
    "message": "Tailored AIs retrieved successfully",
    "success": true
}';

# a Tailored AI with its knowledge base as a bare id
def const TAI_ONE as string init '{
    "data": {
        "id": "a1b2c3d4",
        "name": "Helper",
        "summary": "Helps.",
        "systemPrompt": "Answer in German.",
        "knowledgeBases": ["kb-uuid-1"],
        "createdAt": 1765184807,
        "updatedAt": 1765184900.5
    },
    "message": "Tailored AI retrieved successfully",
    "success": true
}';

# GET /api/v1/cost, the reference's example (the report at the top level)
def const COST_REPORT as string init '{
    "costs": [
        {
            "id": "00000000-0000-4000-8000-000000000004",
            "name": "John Doe",
            "email": "john.doe@example.com",
            "freeCredit": 100.0,
            "totalCost": 57.25,
            "clientType": "USER"
        },
        {
            "id": "00000000-0000-4000-8000-000000000005",
            "name": "Integration Client",
            "email": null,
            "freeCredit": 5000,
            "totalCost": 0.0,
            "clientType": "API_CLIENT"
        }
    ],
    "totalClients": 2,
    "totalCost": 57.25
}';
