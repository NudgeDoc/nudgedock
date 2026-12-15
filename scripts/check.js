const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync('index.html', 'utf8');
const inlineScripts = [...html.matchAll(/<script(?:\\s[^>]*)?>([\\s\\S]*?)<\\/script>/gi)]
  .map(match => match[1])
  .filter(source => source.trim());

if (inlineScripts.length !== 1) {
  throw new Error(`Expected one inline application script; found ${inlineScripts.length}`);
}

new vm.Script(inlineScripts[0], { filename: 'index.html:inline-script' });

const migration = fs.readFileSync('supabase/migrations/202612150001_initial_schema.sql', 'utf8');
for (const table of ['businesses', 'business_members', 'quotes']) {
  if (!new RegExp(`create table if not exists public\\.${table}\\b`, 'i').test(migration)) {
    throw new Error(`Missing database table: ${table}`);
  }
  if (!new RegExp(`alter table public\\.${table} enable row level security`, 'i').test(migration)) {
    throw new Error(`Row Level Security is not enabled for: ${table}`);
  }
}

const validStatuses = ['open', 'followed_up', 'won', 'lost'];
for (const status of validStatuses) {
  if (!migration.includes(`'${status}'`)) throw new Error(`Migration missing quote status: ${status}`);
}
if (/status\s*===\s*'followed'/.test(inlineScripts[0])) {
  throw new Error('Found obsolete followed status check in dashboard');
}
if (!inlineScripts[0].includes("status==='followed_up'?new Date().toISOString():null")) {
  throw new Error('Follow-up timestamp is not recorded for followed_up status');
}

console.log('NudgeDock static checks passed: inline JavaScript parses, required tables/RLS exist, and quote statuses match.');
