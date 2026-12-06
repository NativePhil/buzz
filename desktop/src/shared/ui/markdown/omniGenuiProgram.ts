/**
 * OpenUI Lang for the private Omni library `omni@1.0.0`.
 * Mirrors mobile/lib/features/omni/openui_program.dart. A bad program returns
 * null so the caller keeps the text fallback. Chart is a client extension.
 */

export const OMNI_OPENUI_LIBRARY = "omni@1.0.0";

export type OpenUiAction = { name: "ToAssistant" | "OpenUrl"; value: string };
export type OpenUiNode = { name: string; props: Record<string, unknown> };

const components: Record<string, string[]> = {
  Stack: ["children", "direction"],
  Card: ["title", "body", "actions"],
  Table: ["title", "columns", "rows"],
  Steps: ["title", "steps"],
  Citation: ["sources"],
  MemoryCard: ["memory", "title", "body"],
  RiveAnimation: ["asset", "stateMachine", "values", "label"],
  Chart: ["title", "labels", "values"],
  BarChart: ["title", "labels", "values"],
};

const required: Record<string, string[]> = {
  Stack: ["children"],
  Card: ["title", "body"],
  Table: ["title", "columns", "rows"],
  Steps: ["title", "steps"],
  Citation: ["sources"],
  MemoryCard: ["memory", "title", "body"],
  RiveAnimation: ["asset", "stateMachine", "label"],
  Chart: ["title", "labels", "values"],
  BarChart: ["title", "labels", "values"],
};

export function canonicalOpenUi(program: string): string {
  const text = program.startsWith("\uFEFF") ? program.slice(1) : program;
  return text.replace(/\r\n/g, "\n").replace(/\r/g, "\n").trim();
}

export async function openUiDigest(program: string): Promise<string> {
  const bytes = new TextEncoder().encode(canonicalOpenUi(program));
  const buf = await crypto.subtle.digest("SHA-256", bytes);
  const hex = [...new Uint8Array(buf)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  return `sha256:${hex}`;
}

export function parseOpenUiProgram(program: string): OpenUiNode | null {
  try {
    const statements = parse(extractFence(canonicalOpenUi(program)));
    const root = evalExpr(statements.get("root"), statements, 0, new Set());
    if (!isNode(root) || root.name !== "Stack") return null;
    const children = root.props.children;
    if (!Array.isArray(children) || children.length === 0) return null;
    return root;
  } catch {
    return null;
  }
}

export function openUiProgramFromTags(
  tags: string[][] | undefined,
): { program: string; digest?: string } | null {
  let format: string | undefined;
  let library: string | undefined;
  let program: string | undefined;
  let digest: string | undefined;
  for (const tag of tags ?? []) {
    if (tag[0] === "ui" && tag.length >= 3) {
      format = tag[1];
      library = tag[2];
    } else if (tag[0] === "ui-program" && tag[1]) {
      program = tag[1];
    } else if (tag[0] === "ui-digest" && tag[1]) {
      digest = tag[1];
    }
  }
  if (format !== "openui-lang" || library !== OMNI_OPENUI_LIBRARY || !program) {
    return null;
  }
  return { program, digest };
}

const trailer = /\n+— recalled from Mneme:\s*([^\n]*)$/;

/** Drop the Mneme trailer unless this is the viewer's own message. */
export function visibleMessageBody(
  content: string,
  ownMessage: boolean,
): {
  body: string;
  showMneme: boolean;
} {
  if (ownMessage) return { body: content, showMneme: false };
  const match = trailer.exec(content);
  if (!match) return { body: content, showMneme: false };
  const ids = match[1]
    .split(",")
    .map((part) => part.trim())
    .filter((id) => id && id !== "-" && id !== "none");
  return {
    body: content.slice(0, match.index).trimEnd(),
    showMneme: ids.length > 0,
  };
}

type Expr =
  | { t: "null" }
  | { t: "bool"; v: boolean }
  | { t: "num"; v: number }
  | { t: "str"; v: string }
  | { t: "arr"; v: Expr[] }
  | { t: "obj"; v: Array<[string, Expr]> }
  | { t: "ref"; v: string }
  | { t: "call"; action: boolean; name: string; args: Expr[] };

class Reject extends Error {}
const drop = Symbol("drop");

function isNode(value: unknown): value is OpenUiNode {
  return (
    typeof value === "object" &&
    value !== null &&
    "name" in value &&
    "props" in value
  );
}

function extractFence(text: string): string {
  if (!text.includes("```")) return text;
  const out: string[] = [];
  let inside = false;
  let buf: string[] = [];
  for (const line of text.split("\n")) {
    const trimmed = line.trimStart();
    if (!inside && trimmed.startsWith("```")) {
      inside = true;
      buf = [];
      continue;
    }
    if (inside && trimmed.startsWith("```")) {
      inside = false;
      if (buf.length) out.push(buf.join("\n"));
      continue;
    }
    if (inside) buf.push(line);
  }
  if (inside && buf.length) out.push(buf.join("\n"));
  return out.length ? out.join("\n") : text;
}

function parse(text: string): Map<string, Expr> {
  const tokens = lex(text);
  const parser = new Parser(tokens);
  const statements = new Map<string, Expr>();
  parser.skipNewlines();
  while (!parser.eof) {
    const name = parser.ident();
    if (name == null) {
      parser.bump();
      continue;
    }
    if (!parser.eat("eq")) continue;
    statements.set(name, parser.expr(0));
    parser.skipNewlines();
  }
  if (statements.size === 0) throw new Reject();
  return statements;
}

function evalExpr(
  expr: Expr | undefined,
  env: Map<string, Expr>,
  depth: number,
  stack: Set<string>,
): unknown {
  if (!expr || depth > 64) throw new Reject();
  switch (expr.t) {
    case "null":
      return null;
    case "bool":
    case "num":
    case "str":
      return expr.v;
    case "arr": {
      const items: unknown[] = [];
      for (const item of expr.v) {
        const value = evalExpr(item, env, depth + 1, stack);
        if (value !== drop) items.push(value);
      }
      return items;
    }
    case "obj": {
      const obj: Record<string, unknown> = {};
      for (const [key, value] of expr.v) {
        obj[key] = evalExpr(value, env, depth + 1, stack);
      }
      return obj;
    }
    case "ref": {
      if (stack.has(expr.v) || !env.has(expr.v)) throw new Reject();
      const next = new Set(stack);
      next.add(expr.v);
      return evalExpr(env.get(expr.v), env, depth + 1, next);
    }
    case "call":
      return expr.action
        ? action(expr.name, expr.args, env, depth, stack)
        : component(expr.name, expr.args, env, depth, stack);
    default:
      throw new Reject();
  }
}

function action(
  name: string,
  args: Expr[],
  env: Map<string, Expr>,
  depth: number,
  stack: Set<string>,
): OpenUiAction {
  if (name !== "ToAssistant" && name !== "OpenUrl") throw new Reject();
  const value = args.length ? evalExpr(args[0], env, depth + 1, stack) : "";
  if (typeof value !== "string") throw new Reject();
  return { name, value };
}

function component(
  name: string,
  args: Expr[],
  env: Map<string, Expr>,
  depth: number,
  stack: Set<string>,
): OpenUiNode | typeof drop {
  const slots = components[name];
  if (!slots) {
    if (depth === 0) throw new Reject();
    return drop;
  }
  const props: Record<string, unknown> = {};
  for (let i = 0; i < args.length && i < slots.length; i++) {
    if (args[i].t === "null") continue;
    const value = evalExpr(args[i], env, depth + 1, stack);
    if (value === drop) continue;
    props[slots[i]] = value;
  }
  for (const key of required[name]) {
    if (props[key] == null) throw new Reject();
  }
  checkShape(name, props);
  return { name: name === "BarChart" ? "Chart" : name, props };
}

function checkShape(name: string, props: Record<string, unknown>) {
  const stringList = (value: unknown) =>
    Array.isArray(value) && value.every((item) => typeof item === "string");
  switch (name) {
    case "Stack":
      if (
        !Array.isArray(props.children) ||
        props.children.some((child) => !isNode(child))
      ) {
        throw new Reject();
      }
      if (
        props.direction != null &&
        props.direction !== "column" &&
        props.direction !== "row"
      ) {
        throw new Reject();
      }
      break;
    case "Card":
      if (typeof props.title !== "string" || typeof props.body !== "string") {
        throw new Reject();
      }
      break;
    case "Table":
      if (typeof props.title !== "string" || !stringList(props.columns)) {
        throw new Reject();
      }
      if (
        !Array.isArray(props.rows) ||
        props.rows.some(
          (row) =>
            !Array.isArray(row) ||
            row.some(
              (cell) => typeof cell !== "string" && typeof cell !== "number",
            ),
        )
      ) {
        throw new Reject();
      }
      break;
    case "Steps":
      if (typeof props.title !== "string" || !stringList(props.steps)) {
        throw new Reject();
      }
      break;
    case "Citation":
      if (
        !Array.isArray(props.sources) ||
        props.sources.some((source) => {
          if (source == null || typeof source !== "object") return true;
          const row = source as Record<string, unknown>;
          return (
            typeof row.label !== "string" || typeof row.memory !== "string"
          );
        })
      ) {
        throw new Reject();
      }
      break;
    case "MemoryCard":
      if (
        typeof props.memory !== "string" ||
        typeof props.title !== "string" ||
        typeof props.body !== "string"
      ) {
        throw new Reject();
      }
      break;
    case "RiveAnimation":
      if (
        typeof props.asset !== "string" ||
        typeof props.stateMachine !== "string" ||
        typeof props.label !== "string"
      ) {
        throw new Reject();
      }
      break;
    case "Chart":
    case "BarChart":
      if (typeof props.title !== "string" || !stringList(props.labels)) {
        throw new Reject();
      }
      if (
        !Array.isArray(props.values) ||
        props.values.some((value) => typeof value !== "number")
      ) {
        throw new Reject();
      }
      break;
    default:
      break;
  }
}

type Tok =
  | string
  | { k: "id"; v: string }
  | { k: "str"; v: string }
  | { k: "num"; v: number };

class Parser {
  i = 0;
  tokens: Tok[];
  constructor(tokens: Tok[]) {
    this.tokens = tokens;
  }
  get eof() {
    return this.i >= this.tokens.length;
  }
  get peek() {
    return this.eof ? undefined : this.tokens[this.i];
  }
  bump() {
    return this.eof ? undefined : this.tokens[this.i++];
  }
  eat(tok: string) {
    if (this.peek === tok) {
      this.i++;
      return true;
    }
    return false;
  }
  skipNewlines() {
    while (this.peek === "nl") this.i++;
  }
  ident() {
    const tok = this.peek;
    if (!tok || typeof tok === "string" || tok.k !== "id") return null;
    this.i++;
    return tok.v;
  }
  expr(depth: number): Expr {
    if (depth > 64) throw new Reject();
    if (depth > 0) this.skipNewlines();
    return this.primary(depth);
  }
  primary(depth: number): Expr {
    if (depth > 0) this.skipNewlines();
    const tok = this.peek;
    if (tok && typeof tok !== "string" && tok.k === "str") {
      this.i++;
      return { t: "str", v: tok.v };
    }
    if (tok && typeof tok !== "string" && tok.k === "num") {
      this.i++;
      return { t: "num", v: tok.v };
    }
    if (tok === "true") {
      this.i++;
      return { t: "bool", v: true };
    }
    if (tok === "false") {
      this.i++;
      return { t: "bool", v: false };
    }
    if (tok === "null") {
      this.i++;
      return { t: "null" };
    }
    if (tok === "[") {
      this.i++;
      return { t: "arr", v: this.list(depth + 1, "]") };
    }
    if (tok === "{") {
      this.i++;
      return { t: "obj", v: this.object(depth + 1) };
    }
    if (tok === "@") {
      this.i++;
      const name = this.ident();
      if (!name || !this.eat("(")) throw new Reject();
      return { t: "call", action: true, name, args: this.list(depth + 1, ")") };
    }
    if (tok && typeof tok !== "string" && tok.k === "id") {
      this.i++;
      if (this.eat("(")) {
        if (!/^[A-Z]/.test(tok.v)) throw new Reject();
        return {
          t: "call",
          action: false,
          name: tok.v,
          args: this.list(depth + 1, ")"),
        };
      }
      return { t: "ref", v: tok.v };
    }
    throw new Reject();
  }
  list(depth: number, end: string): Expr[] {
    const items: Expr[] = [];
    while (true) {
      if (depth > 0) this.skipNewlines();
      if (this.eat(end)) return items;
      if (this.eof) throw new Reject();
      if (this.eat(",")) continue;
      items.push(this.expr(depth));
      if (depth > 0) this.skipNewlines();
      this.eat(",");
    }
  }
  object(depth: number): Array<[string, Expr]> {
    const fields: Array<[string, Expr]> = [];
    while (true) {
      if (depth > 0) this.skipNewlines();
      if (this.eat("}")) return fields;
      if (this.eof) throw new Reject();
      if (this.eat(",")) continue;
      const keyTok = this.bump();
      const key =
        keyTok && typeof keyTok !== "string"
          ? keyTok.k === "id" || keyTok.k === "str"
            ? keyTok.v
            : null
          : null;
      if (!key) throw new Reject();
      if (depth > 0) this.skipNewlines();
      if (!this.eat(":")) throw new Reject();
      fields.push([key, this.expr(depth)]);
      if (depth > 0) this.skipNewlines();
      this.eat(",");
    }
  }
}

function lex(text: string): Tok[] {
  const out: Tok[] = [];
  let i = 0;
  while (i < text.length) {
    const ch = text[i];
    if (ch === " " || ch === "\t") {
      i++;
      continue;
    }
    if (ch === "\n") {
      out.push("nl");
      i++;
      continue;
    }
    if ((ch === "/" && text[i + 1] === "/") || ch === "#") {
      while (i < text.length && text[i] !== "\n") i++;
      continue;
    }
    if (ch === '"' || ch === "'") {
      const lit = stringLit(text, i);
      out.push({ k: "str", v: lit[0] });
      i = lit[1];
      continue;
    }
    if (/[0-9]/.test(ch) || (ch === "-" && /[0-9]/.test(text[i + 1] ?? ""))) {
      const lit = numberLit(text, i);
      out.push({ k: "num", v: lit[0] });
      i = lit[1];
      continue;
    }
    if (ch === "@") {
      out.push("@");
      i++;
      continue;
    }
    if (/[A-Za-z_]/.test(ch)) {
      const start = i;
      i++;
      while (i < text.length && /[A-Za-z0-9_]/.test(text[i])) i++;
      const word = text.slice(start, i);
      out.push(
        word === "null" || word === "true" || word === "false"
          ? word
          : { k: "id", v: word },
      );
      continue;
    }
    const punct: Record<string, string> = {
      "=": "eq",
      "(": "(",
      ")": ")",
      "[": "[",
      "]": "]",
      "{": "{",
      "}": "}",
      ":": ":",
      ",": ",",
    };
    if (punct[ch]) out.push(punct[ch]);
    i++;
  }
  return out;
}

function stringLit(text: string, start: number): [string, number] {
  const quote = text[start];
  let i = start + 1;
  let out = "";
  while (i < text.length) {
    const ch = text[i];
    if (ch === quote) return [out, i + 1];
    if (ch === "\\") {
      i++;
      const esc = text[i];
      if (esc === "u" && quote === '"') {
        const hex = text.slice(i + 1, i + 5);
        if (!/^[0-9a-fA-F]{4}$/.test(hex)) throw new Reject();
        out += String.fromCharCode(Number.parseInt(hex, 16));
        i += 5;
        continue;
      }
      out += esc === "n" ? "\n" : esc === "t" ? "\t" : esc === "r" ? "\r" : esc;
      i++;
      continue;
    }
    out += ch;
    i++;
  }
  throw new Reject();
}

function numberLit(text: string, start: number): [number, number] {
  let i = start;
  if (text[i] === "-") i++;
  const digits = i;
  while (i < text.length && /[0-9]/.test(text[i])) i++;
  if (i === digits) throw new Reject();
  if (text[i] === "." && /[0-9]/.test(text[i + 1] ?? "")) {
    i++;
    while (i < text.length && /[0-9]/.test(text[i])) i++;
  }
  const value = Number(text.slice(start, i));
  if (Number.isNaN(value)) throw new Reject();
  return [value, i];
}
