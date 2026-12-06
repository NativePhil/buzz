import { useState } from "react";

import { relayClient } from "@/shared/api/relayClient";
import { signRelayEvent } from "@/shared/api/tauri";
import {
  KIND_TOOL_APPROVAL_REQUEST,
  KIND_TOOL_APPROVAL_RESPONSE,
} from "@/shared/constants/kinds";

export type ToolApprovalRequest = {
  eventId: string;
  channelId: string;
  requestId: string;
  tool: string;
  title: string;
  summary: string;
  risk: string;
  argumentDigest: string;
};

const risks = new Set(["low", "medium", "high"]);

export function parseToolApprovalRequest(message: {
  id: string;
  kind?: number;
  body: string;
  tags?: string[][];
}): ToolApprovalRequest | null {
  const tag = (name: string) =>
    message.tags?.find((item) => item[0] === name)?.[1]?.trim();
  const tagged = tag("approval") === "request";
  if (
    message.kind !== KIND_TOOL_APPROVAL_REQUEST &&
    !(message.kind === 9 && tagged)
  ) {
    return null;
  }
  let decoded: Record<string, unknown>;
  try {
    const value = JSON.parse(message.body) as unknown;
    if (!value || typeof value !== "object") return null;
    decoded = value as Record<string, unknown>;
  } catch {
    return null;
  }
  const text = (value: unknown) =>
    typeof value === "string" && value.trim() ? value.trim() : undefined;
  const requestId = text(decoded.request_id) ?? tag("request");
  const tool = text(decoded.tool) ?? tag("tool");
  const title = text(decoded.title);
  const summary = text(decoded.summary);
  const risk = (text(decoded.risk) ?? tag("risk"))?.toLowerCase();
  const digest = text(decoded.argument_digest) ?? tag("digest");
  const channelId = tag("h");
  if (
    !requestId ||
    !tool ||
    !title ||
    !summary ||
    !risk ||
    !risks.has(risk) ||
    !digest ||
    !/^sha256:[0-9a-fA-F]{64}$/.test(digest) ||
    !channelId ||
    (decoded.v != null && decoded.v !== 1)
  ) {
    return null;
  }
  return {
    eventId: message.id,
    channelId,
    requestId,
    tool,
    title,
    summary,
    risk,
    argumentDigest: digest,
  };
}

export function ToolApprovalCard({
  request,
}: {
  request: ToolApprovalRequest;
}) {
  const [decision, setDecision] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function choose(next: "approve" | "deny") {
    if (busy || decision) return;
    setBusy(true);
    setError(null);
    try {
      const event = await signRelayEvent({
        kind: KIND_TOOL_APPROVAL_RESPONSE,
        content: JSON.stringify({
          v: 1,
          request_id: request.requestId,
          decision: next,
          argument_digest: request.argumentDigest,
        }),
        tags: [
          ["h", request.channelId],
          ["approval", "response"],
          ["request", request.requestId],
          ["decision", next],
          ["digest", request.argumentDigest],
          ["e", request.eventId],
        ],
      });
      await relayClient.publishEvent(
        event,
        "Timed out while sending the decision.",
        "Couldn't send that decision.",
      );
      setDecision(next);
    } catch {
      setError("Couldn't send that decision. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section
      className="rounded-md border border-border bg-card p-3"
      aria-label={`Approval needed: ${request.title}`}
    >
      <h3 className="text-sm font-semibold">{request.title}</h3>
      <p className="mt-1 text-sm">{request.summary}</p>
      <p className="mt-2 text-xs text-muted-foreground">
        {request.tool} · Risk: {request.risk}
      </p>
      {decision ? (
        <p className="mt-3 text-sm font-semibold">
          {decision === "approve" ? "Approved" : "Denied"}
        </p>
      ) : (
        <div className="mt-3 flex gap-2">
          <button
            type="button"
            className="rounded-full bg-primary px-3 py-1 text-sm text-primary-foreground"
            disabled={busy}
            onClick={() => {
              void choose("approve");
            }}
          >
            Approve
          </button>
          <button
            type="button"
            className="rounded-full border border-border px-3 py-1 text-sm"
            disabled={busy}
            onClick={() => {
              void choose("deny");
            }}
          >
            Deny
          </button>
        </div>
      )}
      {error ? <p className="mt-2 text-xs text-destructive">{error}</p> : null}
    </section>
  );
}
