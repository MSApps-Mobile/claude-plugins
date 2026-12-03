#!/usr/bin/env node
// mac-agent-hygiene MCP server — stdio, newline-delimited JSON-RPC 2.0, zero dependencies.
// Four tools: hygiene_status (read-only), hygiene_plan (dry run), hygiene_apply (plan_id + confirm),
// hygiene_schedule (LaunchAgent install/status/uninstall). All work is done by scripts/hygiene.sh and
// scripts/install-launchd.sh; this file only frames the protocol and enforces the plan→confirm gate.
'use strict';
const { spawnSync, spawn } = require('node:child_process');
const { createHash } = require('node:crypto');
const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');

const SCRIPTS = path.resolve(__dirname, '..', 'scripts');
const HYGIENE = path.join(SCRIPTS, 'hygiene.sh');
const LAUNCHD = path.join(SCRIPTS, 'install-launchd.sh');
const PLAN_TTL_MS = 30 * 60 * 1000;
const PAGE_DEFAULT = 200, PAGE_MAX = 1000;
// Hard stop for one plan run: the script's own budget (HYG_PLAN_BUDGET_S, default 900) plus slack for the
// probe in flight. A plan that outlives it is killed and reported, never left silent (card bWg1k9ka).
const planDeadlineMs = (env) => ((Number(env.HYG_PLAN_BUDGET_S ?? process.env.HYG_PLAN_BUDGET_S) || 900) + 300) * 1000;
const plans = new Map(); // plan_id → { at, items }

const TOOLS = [
  {
    name: 'hygiene_status', annotations: { readOnlyHint: true, destructiveHint: false, openWorldHint: false },
    description: 'Read-only snapshot: disk free, Xcode DerivedData size, leftover plugin clone count, Playwright profile count (locked / in use), stale worktree census, Xcode build state, LaunchAgent state, last log lines. Never changes anything.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
  },
  {
    name: 'hygiene_plan', annotations: { readOnlyHint: true, destructiveHint: false, openWorldHint: true },
    description: 'Dry run. Lists candidate paths with action remove|keep, size in KB and the reason (e.g. dirty-uncommitted-work, profile-in-use, pushed, probe-timeout, plan-budget-exceeded). Every probe is time-bounded and the run stops probing after HYG_PLAN_BUDGET_S (default 900 s); progress is sent as notifications/progress when the caller passes a progressToken. The item list is paged: pass limit/offset, the summary counts always cover the whole plan. Returns a plan_id valid for 30 minutes that hygiene_apply requires. Deletes nothing.',
    inputSchema: {
      type: 'object',
      properties: {
        categories: { type: 'array', items: { type: 'string', enum: ['derived-data', 'plugin-clones', 'browser-caches', 'model-caches', 'worktrees'] }, description: 'Restrict the plan to these categories (default: all).' },
        worktree_age_days: { type: 'integer', minimum: 1, description: 'Override HYG_WT_AGE_DAYS for this plan (default 7).' },
        limit: { type: 'integer', minimum: 1, maximum: PAGE_MAX, description: `Items returned per page (default ${PAGE_DEFAULT}, max ${PAGE_MAX}). Remove items are listed first.` },
        offset: { type: 'integer', minimum: 0, description: 'Index of the first item to return (default 0); use next_offset from the previous page.' },
      },
      additionalProperties: false,
    },
  },
  {
    name: 'hygiene_apply', annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false },
    description: 'Removes ONLY the items a fresh hygiene_plan marked remove, after re-checking each one at apply time (anything that became dirty, in-use or touched is refused). Requires the plan_id and confirm=true. Returns per-item outcome and MB freed.',
    inputSchema: {
      type: 'object',
      properties: { plan_id: { type: 'string' }, confirm: { type: 'boolean', const: true } },
      required: ['plan_id', 'confirm'],
      additionalProperties: false,
    },
  },
  {
    name: 'hygiene_schedule', annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false },
    description: 'Manage the daily LaunchAgent (com.msapps.mac-agent-hygiene). action=status reads it; install renders the plist from this plugin path and the current $HOME, unloads a legacy com.opsagents.dev-cache-cleanup agent if present, bootstraps and verifies; uninstall removes only this agent.',
    inputSchema: {
      type: 'object',
      properties: {
        action: { type: 'string', enum: ['status', 'install', 'uninstall'] },
        hour: { type: 'integer', minimum: 0, maximum: 23 }, minute: { type: 'integer', minimum: 0, maximum: 59 },
      },
      required: ['action'],
      additionalProperties: false,
    },
  },
];

function sh(file, args, env) {
  const r = spawnSync('/bin/bash', [file, ...args], { encoding: 'utf8', env: { ...process.env, ...env }, maxBuffer: 64 * 1024 * 1024 });
  if (r.error) throw r.error;
  if (r.status !== 0) throw new Error(`${path.basename(file)} ${args[0]} exited ${r.status}: ${(r.stderr || '').trim().slice(0, 500)}`);
  return r;
}
// Async twin of sh(): the stdio loop stays alive while a plan runs (ping answers, progress streams out).
// `onLine` gets every stderr line as it is written; the child is killed at `deadlineMs`.
function shAsync(file, args, env, onLine, deadlineMs) {
  return new Promise((resolve, reject) => {
    const c = spawn('/bin/bash', [file, ...args], { env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '', err = '', tail = '', killed = false;
    const timer = deadlineMs ? setTimeout(() => { killed = true; c.kill('SIGKILL'); }, deadlineMs) : null;
    c.stdout.setEncoding('utf8'); c.stderr.setEncoding('utf8');
    c.stdout.on('data', (d) => { out += d; });
    c.stderr.on('data', (d) => {
      err += d; tail += d; let i;
      while ((i = tail.indexOf('\n')) >= 0) { const l = tail.slice(0, i); tail = tail.slice(i + 1); if (onLine) onLine(l); }
    });
    c.on('error', (e) => { if (timer) clearTimeout(timer); reject(e); });
    c.on('close', (status) => {
      if (timer) clearTimeout(timer);
      if (killed) return reject(new Error(`${path.basename(file)} ${args[0]} killed after ${Math.round(deadlineMs / 1000)}s; last progress: ${err.trim().split('\n').filter((l) => l.startsWith('progress')).pop() || 'none'}. See the log (hygiene_status log_tail).`));
      if (status !== 0) return reject(new Error(`${path.basename(file)} ${args[0]} exited ${status}: ${err.trim().slice(0, 500)}`));
      resolve({ stdout: out, stderr: err });
    });
  });
}
const SUPPORTED_PROTOCOLS = ['2024-11-05', '2025-03-26', '2025-06-18'];
const tsv = (out) => out.split('\n').filter(Boolean).map((l) => l.split('\t'));
const planItems = (out) => tsv(out).map(([category, action, kb, reason, p]) => ({ category, action, kb: Number(kb) || 0, reason, path: p }));
const planId = (items) => createHash('sha1').update(items.filter((i) => i.action === 'remove').map((i) => i.category + '\t' + i.path).sort().join('\n')).digest('hex').slice(0, 16);
const mb = (kb) => Math.round(kb / 1024);

function toolStatus() {
  const r = sh(HYGIENE, ['status']);
  const o = {}; const tail = [];
  for (const [k, v] of tsv(r.stdout)) { if (k === 'log_tail') tail.push(v); else o[k] = v; }
  o.log_tail = tail;
  return o;
}
const CATS = ['derived-data', 'plugin-clones', 'browser-caches', 'model-caches', 'worktrees'];
async function toolPlan(args = {}, notify) {
  if (args.categories !== undefined && !(Array.isArray(args.categories) && args.categories.every((c) => CATS.includes(c)))) return { isError: true, text: `categories must be a subset of ${CATS.join(', ')}` };
  if (args.worktree_age_days !== undefined && !(Number.isInteger(args.worktree_age_days) && args.worktree_age_days >= 1)) return { isError: true, text: 'worktree_age_days must be an integer >= 1' };
  if (args.limit !== undefined && !(Number.isInteger(args.limit) && args.limit >= 1 && args.limit <= PAGE_MAX)) return { isError: true, text: `limit must be an integer 1-${PAGE_MAX}` };
  if (args.offset !== undefined && !(Number.isInteger(args.offset) && args.offset >= 0)) return { isError: true, text: 'offset must be an integer >= 0' };
  const env = {};
  if (args.worktree_age_days) env.HYG_WT_AGE_DAYS = String(args.worktree_age_days);
  // Only the asked categories are probed (the filter used to run after the whole plan had been computed).
  const planEnv = { ...env };
  if (args.categories && args.categories.length) planEnv.HYG_CATEGORIES = args.categories.join(' ');
  const r = await shAsync(HYGIENE, ['plan'], planEnv, (line) => {
    const [tag, category, done, total] = line.split('\t');
    if (tag === 'progress' && notify) notify({ progress: Number(done) || 0, total: Number(total) || 0, message: `${category} ${done}/${total}` });
  }, planDeadlineMs(planEnv));
  let items = planItems(r.stdout);
  if (args.categories && args.categories.length) items = items.filter((i) => args.categories.includes(i.category));
  const id = planId(items);
  plans.set(id, { at: Date.now(), items, env });
  for (const [k, v] of plans) if (Date.now() - v.at > PLAN_TTL_MS) plans.delete(k);
  const remove = items.filter((i) => i.action === 'remove');
  const byCat = {}; const byReason = {};
  for (const i of items) { byCat[i.category] ||= { remove: 0, keep: 0, remove_mb: 0 }; byCat[i.category][i.action] += 1; if (i.action === 'remove') byCat[i.category].remove_mb += mb(i.kb); byReason[i.reason] = (byReason[i.reason] || 0) + 1; }
  const ordered = [...remove, ...items.filter((i) => i.action !== 'remove')];   // what hygiene_apply will act on comes first
  const limit = args.limit || PAGE_DEFAULT, offset = args.offset || 0;
  const page = ordered.slice(offset, offset + limit);
  const next = offset + limit < ordered.length ? offset + limit : null;
  const deferred = byReason['plan-budget-exceeded'] || 0, timedOut = byReason['probe-timeout'] || 0;
  const notes = ['Nothing was deleted. Call hygiene_apply with this plan_id and confirm=true to remove the "remove" items; each is re-checked first.'];
  if (deferred) notes.push(`${deferred} item(s) were not probed (plan-budget-exceeded) and are kept; a later run starts elsewhere in the list, or narrow categories.`);
  if (timedOut) notes.push(`${timedOut} item(s) hit the per-probe time bound (probe-timeout) and are kept.`);
  return { plan_id: id, expires_in_minutes: 30, would_remove: remove.length, would_free_mb: mb(remove.reduce((s, i) => s + i.kb, 0)), kept: items.length - remove.length, by_category: byCat, keep_reasons: byReason, total_items: ordered.length, offset, returned: page.length, next_offset: next, items: page, note: notes.join(' ') };
}
function toolApply(args = {}) {
  if (typeof args.plan_id !== 'string' || args.confirm !== true) return { isError: true, text: 'Refused: plan_id (string) and confirm=true are required.' };
  const plan = plans.get(args.plan_id);
  if (!plan) return { isError: true, text: 'Refused: unknown or expired plan_id — call hygiene_plan again and pass its plan_id.' };
  if (Date.now() - plan.at > PLAN_TTL_MS) { plans.delete(args.plan_id); return { isError: true, text: 'Refused: plan expired (30 min). Call hygiene_plan again.' }; }
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'mac-agent-hygiene-')), 'plan.tsv');
  fs.writeFileSync(file, plan.items.filter((i) => i.action === 'remove').map((i) => i.category + '\t' + i.path).join('\n') + '\n', { mode: 0o600 });
  try {
    const r = sh(HYGIENE, ['apply', file], plan.env);
    const rows = planItems(r.stdout);
    const summary = rows.find((x) => x.category === 'summary');
    const results = rows.filter((x) => x.category !== 'summary');
    plans.delete(args.plan_id);
    return { removed: results.filter((x) => x.action === 'removed').length, refused: results.filter((x) => x.action === 'refused').length, freed_mb: summary ? mb(summary.kb) : 0, disk_after: summary ? summary.path : undefined, results, stderr: r.stderr.trim() || undefined };
  } finally { fs.rmSync(path.dirname(file), { recursive: true, force: true }); }
}
function toolSchedule(args = {}) {
  if (!['status', 'install', 'uninstall'].includes(args.action)) return { isError: true, text: 'action must be status | install | uninstall' };
  for (const [k, max] of [['hour', 23], ['minute', 59]]) if (args[k] !== undefined && !(Number.isInteger(args[k]) && args[k] >= 0 && args[k] <= max)) return { isError: true, text: `${k} must be an integer 0-${max}` };
  const a = ['hour', 'minute'].flatMap((k) => (args[k] !== undefined ? [`--${k}`, String(args[k])] : []));
  const r = spawnSync('/bin/bash', [LAUNCHD, args.action, ...a], { encoding: 'utf8' });
  if (r.error) throw r.error;
  const o = {}; for (const [k, v] of tsv(r.stdout)) o[k] = v;
  if (r.status !== 0) return { isError: true, text: (r.stderr || r.stdout || 'failed').trim(), partial: o };
  return o;
}

async function handle(msg, write) {
  const { id, method, params } = msg;
  const reply = (result) => ({ jsonrpc: '2.0', id, result });
  const error = (code, message) => ({ jsonrpc: '2.0', id, error: { code, message } });
  switch (method) {
    case 'initialize':
      return reply({ protocolVersion: SUPPORTED_PROTOCOLS.includes(params && params.protocolVersion) ? params.protocolVersion : SUPPORTED_PROTOCOLS[SUPPORTED_PROTOCOLS.length - 1], capabilities: { tools: {} }, serverInfo: { name: 'mac-agent-hygiene', version: '0.1.0' } });
    case 'ping': return reply({});
    case 'tools/list': return reply({ tools: TOOLS });
    case 'tools/call': {
      const name = params && params.name; const args = (params && params.arguments) || {};
      let out;
      const token = params && params._meta && params._meta.progressToken;
      const notify = token === undefined ? null : (p) => write({ jsonrpc: '2.0', method: 'notifications/progress', params: { progressToken: token, ...p } });
      try {
        if (name === 'hygiene_status') out = toolStatus();
        else if (name === 'hygiene_plan') out = await toolPlan(args, notify);
        else if (name === 'hygiene_apply') out = toolApply(args);
        else if (name === 'hygiene_schedule') out = toolSchedule(args);
        else return error(-32602, `Unknown tool: ${name}`);
      } catch (e) { return reply({ content: [{ type: 'text', text: `error: ${e.message}` }], isError: true }); }
      if (out && out.isError) return reply({ content: [{ type: 'text', text: out.text + (out.partial ? '\n' + JSON.stringify(out.partial) : '') }], isError: true });
      return reply({ content: [{ type: 'text', text: JSON.stringify(out, null, 2) }] });
    }
    default:
      if (id === undefined || id === null) return null; // notification (e.g. notifications/initialized)
      return error(-32601, `Method not found: ${method}`);
  }
}

let buf = '';
let inflight = 0, ended = false;   // a plan runs async: exit on stdin end only after every reply is written
const maybeExit = () => { if (ended && inflight === 0) process.exit(0); };
process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => {
  buf += chunk;
  let i;
  while ((i = buf.indexOf('\n')) >= 0) {
    const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1);
    if (!line) continue;
    let msg; try { msg = JSON.parse(line); } catch { process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error' } }) + '\n'); continue; }
    const write = (m) => process.stdout.write(JSON.stringify(m) + '\n');
    inflight += 1;
    Promise.resolve(handle(msg, write)).then((res) => { if (res) write(res); }).finally(() => { inflight -= 1; maybeExit(); });
  }
});
process.stdin.on('end', () => { ended = true; maybeExit(); });
