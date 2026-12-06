import { useEffect, useState } from "react";

import { useSendMessageMutation } from "@/features/messages/hooks";
import { useIdentityQuery } from "@/shared/api/hooks";
import {
  type OpenUiAction,
  type OpenUiNode,
  openUiDigest,
  parseOpenUiProgram,
} from "./omniGenuiProgram";

/**
 * Native-ish render of an omni@1.0.0 program. A digest mismatch or a program
 * that does not parse shows [fallback] instead. Rive stays a labelled slot
 * until a runtime is attached via [onRive].
 */
export function OmniGenUiView({
  program,
  digest,
  fallback,
  channelId,
}: {
  program: string;
  digest?: string;
  fallback: string;
  channelId: string | null;
}) {
  const [node, setNode] = useState<OpenUiNode | null | undefined>(undefined);
  const identity = useIdentityQuery();
  const send = useSendMessageMutation(null, identity.data);

  useEffect(() => {
    let live = true;
    void (async () => {
      if (digest) {
        const computed = await openUiDigest(program);
        if (computed !== digest) {
          if (live) setNode(null);
          return;
        }
      }
      if (live) setNode(parseOpenUiProgram(program));
    })();
    return () => {
      live = false;
    };
  }, [program, digest]);

  if (!node) {
    return <p className="whitespace-pre-wrap text-message">{fallback}</p>;
  }

  return (
    <Tree
      node={node}
      busy={send.isPending}
      onReply={async (text) => {
        if (!channelId) return;
        await send.mutateAsync({ channelId, content: text });
      }}
    />
  );
}

function nextKey(seen: Map<string, number>, base: string) {
  const count = seen.get(base) ?? 0;
  seen.set(base, count + 1);
  return count === 0 ? base : `${base}#${count}`;
}

function Tree({
  node,
  onReply,
  busy,
}: {
  node: OpenUiNode;
  onReply: (text: string) => Promise<void>;
  busy: boolean;
}) {
  const props = node.props;
  switch (node.name) {
    case "Stack": {
      const children = (props.children as OpenUiNode[]) ?? [];
      const row = props.direction === "row";
      const seen = new Map<string, number>();
      return (
        <div className={row ? "flex gap-2" : "flex flex-col gap-2"}>
          {children.map((child) => (
            <Tree
              key={nextKey(
                seen,
                `${child.name}:${JSON.stringify(child.props)}`,
              )}
              node={child}
              onReply={onReply}
              busy={busy}
            />
          ))}
        </div>
      );
    }
    case "Card":
      return (
        <section className="rounded-md border border-border bg-card p-3">
          <h3 className="text-sm font-semibold">{String(props.title ?? "")}</h3>
          <p className="mt-1 text-sm">{String(props.body ?? "")}</p>
          <ActionButton
            action={props.actions as OpenUiAction | undefined}
            onReply={onReply}
            busy={busy}
          />
        </section>
      );
    case "Table": {
      const columns = (props.columns as string[]) ?? [];
      const rows = (props.rows as Array<Array<string | number>>) ?? [];
      const seen = new Map<string, number>();
      return (
        <section className="rounded-md border border-border p-3">
          <h3 className="mb-2 text-sm font-semibold">
            {String(props.title ?? "")}
          </h3>
          <table className="w-full text-left text-xs">
            <thead>
              <tr>
                {columns.map((column) => (
                  <th key={column} className="pb-1 font-semibold">
                    {column}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr key={nextKey(seen, row.map(String).join("|"))}>
                  {columns.map((column, cell) => (
                    <td key={column} className="py-0.5">
                      {row[cell] ?? ""}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      );
    }
    case "Steps":
      return (
        <section className="rounded-md border border-border p-3">
          <h3 className="mb-2 text-sm font-semibold">
            {String(props.title ?? "")}
          </h3>
          <ol className="list-decimal pl-5 text-sm">
            {((props.steps as string[]) ?? []).map((step) => (
              <li key={step}>{step}</li>
            ))}
          </ol>
        </section>
      );
    case "Citation":
      return (
        <ul className="flex flex-wrap gap-1 text-xs" aria-label="Sources">
          {(
            (props.sources as Array<{ label: string; memory: string }>) ?? []
          ).map((source) => (
            <li
              key={source.memory}
              className="rounded-full bg-muted px-2 py-0.5"
            >
              {source.label} · {source.memory}
            </li>
          ))}
        </ul>
      );
    case "MemoryCard":
      return (
        <section className="rounded-md border border-border p-3">
          <h3 className="text-sm font-semibold">{String(props.title ?? "")}</h3>
          <p className="mt-1 text-sm">{String(props.body ?? "")}</p>
          <p className="mt-1 text-xs text-muted-foreground">
            Memory {String(props.memory ?? "")}
          </p>
        </section>
      );
    case "Chart": {
      const labels = (props.labels as string[]) ?? [];
      const values = (props.values as number[]) ?? [];
      const peak = Math.max(0, ...values);
      const seen = new Map<string, number>();
      return (
        <section className="rounded-md border border-border p-3">
          <h3 className="mb-2 text-sm font-semibold">
            {String(props.title ?? "")}
          </h3>
          {labels.map((label, index) => {
            const value = values[index] ?? 0;
            const width =
              peak === 0 ? 0 : Math.max(0, Math.min(1, value / peak)) * 100;
            return (
              <div key={nextKey(seen, `${label}:${value}`)} className="mb-2">
                <div className="text-xs">
                  {label} {value}
                </div>
                <div className="mt-1 h-2 rounded bg-muted">
                  <div
                    className="h-2 rounded bg-primary"
                    style={{ width: `${width}%` }}
                  />
                </div>
              </div>
            );
          })}
        </section>
      );
    }
    case "RiveAnimation":
      return <p className="text-sm">{String(props.label ?? "")}</p>;
    default:
      return null;
  }
}

function ActionButton({
  action,
  onReply,
  busy,
}: {
  action: OpenUiAction | undefined;
  onReply: (text: string) => Promise<void>;
  busy: boolean;
}) {
  if (!action) return null;
  if (action.name === "ToAssistant") {
    const label = action.value || "Reply";
    return (
      <button
        type="button"
        className="mt-2 rounded-full bg-primary px-3 py-1 text-sm text-primary-foreground"
        disabled={busy}
        onClick={() => {
          void onReply(action.value);
        }}
      >
        {label}
      </button>
    );
  }
  if (action.name === "OpenUrl" && action.value.startsWith("https://")) {
    return (
      <a className="mt-2 inline-block text-sm underline" href={action.value}>
        Open link
      </a>
    );
  }
  return null;
}
