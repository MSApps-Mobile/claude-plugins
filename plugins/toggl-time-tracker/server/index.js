#!/usr/bin/env node
// Minimal dependency-free MCP (stdio) server for Toggl Track.
// The API token arrives from the plugin's sensitive `toggl_api_token` option via the
// TOGGL_API_TOKEN variable set in .mcp.json. It is only ever sent to api.track.toggl.com
// and is never returned to the model.
"use strict";
const readline = require("readline");

const BASE = "https://api.track.toggl.com/api/v9";
const METHODS = ["GET", "POST", "PUT", "PATCH", "DELETE"];
const TOOL = {
  name: "toggl_api",
  description:
    "Call the Toggl Track API v9 as the user (authentication is added automatically). " +
    "`path` starts with / and is relative to " + BASE + ", e.g. /me/time_entries/current or " +
    "/workspaces/{id}/time_entries. Returns the HTTP status and JSON body.",
  inputSchema: {
    type: "object",
    properties: {
      method: { type: "string", enum: METHODS },
      path: { type: "string", description: "API path beginning with /, optionally with a query string" },
      body: { type: "object", description: "JSON request body for POST/PUT/PATCH" },
    },
    required: ["method", "path"],
  },
};

function send(msg) { process.stdout.write(JSON.stringify(msg) + "\n"); }
function reply(id, result) { send({ jsonrpc: "2.0", id, result }); }
function fail(id, code, message) { send({ jsonrpc: "2.0", id, error: { code, message } }); }
function text(t, isError) { return { content: [{ type: "text", text: t }], isError: !!isError }; }

// Security review (commit scan, 2026-11-29): Toggl's /me (and some workspace/user
// payloads) include the account's api_token and similar secrets. Strip them, at any
// depth, before anything reaches the model's context.
// Security review (commit scan, 2026-11-29): Toggl's /me (and some workspace/user
// payloads) include the account's api_token and similar secrets. Redact, at any
// depth: any key whose NAME contains token/secret/password/totp/api key, and any
// string VALUE that contains the configured API token. As a last step the token is
// replaced anywhere in the final text, so a top-level string cannot carry it either.
const SECRET_KEYS = /(token|secret|passw|totp|api_?key|auth|credential|cookie|session)/i;
function scrub(v, tok) {
  if (Array.isArray(v)) return v.map((x) => scrub(x, tok));
  if (v && typeof v === "object") {
    const o = {};
    for (const [k, x] of Object.entries(v)) o[k] = SECRET_KEYS.test(k) ? "[redacted]" : scrub(x, tok);
    return o;
  }
  if (typeof v === "string" && tok && v.includes(tok)) return "[redacted]";
  return v;
}
function redact(raw, tok) {
  let out;
  try { out = JSON.stringify(scrub(JSON.parse(raw), tok)); }
  catch (_) { out = raw.replace(/("?[\w-]*(token|secret|passw|api_?key)[\w-]*"?\s*[:=]\s*)("[^"]*"|[^\s,}&]+)/gi, '$1"[redacted]"'); }
  if (tok) out = out.split(tok).join("[redacted]");
  return out;
}

async function callToggl(args) {
  const token = process.env.TOGGL_API_TOKEN;
  if (!token) return text("Toggl is not configured: enter your API token in the plugin options.", true);
  const method = String(args.method || "").toUpperCase();
  const path = String(args.path || "");
  if (!METHODS.includes(method)) return text("Unsupported method.", true);
  // Security review (commit scan, 2026-11-29, HIGH): check the path the server will
  // actually receive. Parse it against BASE, decode the pathname until it is stable,
  // and refuse anything that still carries an escape, a matrix parameter or a
  // backslash, or that leaves /api/v9/. Only then apply the denylist, so an encoded
  // form (reset%5Ftoken, %2e%2e, ...) cannot slip past it.
  let url;
  try { url = new URL(BASE + path); } catch (_) { return text("Invalid path.", true); }
  if (!path.startsWith("/") || path.startsWith("//") || url.origin !== new URL(BASE).origin) {
    return text("path must start with a single / and stay under the Toggl API.", true);
  }
  let decoded = url.pathname;
  for (let i = 0; i < 5; i++) {
    let next;
    try { next = decodeURIComponent(decoded); } catch (_) { return text("Invalid path encoding.", true); }
    if (next === decoded) break;
    decoded = next;
  }
  if (/[%;\\]/.test(decoded) || decoded.split("/").includes("..") || !decoded.startsWith("/api/v9/")) {
    return text("path must be a plain path under the Toggl API.", true);
  }
  // Token-management endpoints are refused outright: the model can never read or reset
  // the user's API token, password or 2FA through this tool.
  const lower = decoded.toLowerCase().replace(/\/+$/, "");
  if (/(^|\/)(reset_token|api_token|password|totp|enable_2fa|disable_2fa|2fa|sessions?|tokens?)(\/|$)/.test(lower)) {
    return text("That Toggl endpoint manages credentials and is not available through this tool.", true);
  }
  const init = {
    method,
    headers: {
      Authorization: "Basic " + Buffer.from(token + ":api_token").toString("base64"),
      "Content-Type": "application/json",
    },
  };
  if (args.body !== undefined && method !== "GET" && method !== "DELETE") init.body = JSON.stringify(args.body);
  try {
    const r = await fetch(url, init);
    const raw = await r.text();
    return text("HTTP " + r.status + "\n" + redact(raw, token), !r.ok);
  } catch (e) {
    return text("Network error: " + e.message, true);
  }
}

async function handle(m) {
  const { id, method, params } = m;
  if (method === "initialize") {
    return reply(id, {
      protocolVersion: (params && params.protocolVersion) || "2025-03-26",
      capabilities: { tools: {} },
      serverInfo: { name: "toggl", version: "1.0.0" },
    });
  }
  if (method === "tools/list") return reply(id, { tools: [TOOL] });
  if (method === "tools/call") {
    if (!params || params.name !== TOOL.name) return fail(id, -32602, "Unknown tool");
    return reply(id, await callToggl(params.arguments || {}));
  }
  if (method === "ping") return reply(id, {});
  if (id !== undefined) fail(id, -32601, "Method not found");
}

const rl = readline.createInterface({ input: process.stdin });
rl.on("line", (line) => {
  if (!line.trim()) return;
  let m;
  try { m = JSON.parse(line); } catch { return; }
  handle(m).catch((e) => { if (m.id !== undefined) fail(m.id, -32603, e.message); });
});
