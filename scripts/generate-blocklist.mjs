// Publish the reviewed list verbatim. Never generate or infer spam numbers.
import { readFileSync, writeFileSync } from 'node:fs';

const source = new URL('../Resources/blocklist.json', import.meta.url);
const destination = new URL('../web/blocklist.json', import.meta.url);
const content = readFileSync(source, 'utf8');
const list = JSON.parse(content);
if (content !== JSON.stringify(list, null, 2) + '\n') throw new Error('Use canonical JSON without duplicate keys');
const { version, updated, entries } = list;
if (typeof updated !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(updated)
    || !Number.isFinite(Date.parse(updated)) || new Date(updated).toISOString().slice(0, 10) !== updated) {
  throw new Error('Expected the review date in YYYY-MM-DD format');
}
if (version !== 2 || !Array.isArray(entries) || entries.length > 300_000
    || Object.keys(list).some(key => !['version', 'updated', 'entries'].includes(key))) {
  throw new Error('Unsupported list format or size');
}
const numbers = new Set();
for (const entry of entries) {
  if (entry?.confirmed !== true || typeof entry.e164 !== 'string' || Object.keys(entry).length !== 2
      || !/^\+[1-9][0-9]{3,14}$/.test(entry.e164) || numbers.has(entry.e164)) {
    throw new Error('List entries need unique, confirmed international numbers');
  }
  numbers.add(entry.e164);
}
writeFileSync(destination, content);
console.log(`Published ${entries.length} reviewed entries to the website source.`);
