import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001000_guard_closed_period_updates.sql',import.meta.url),'utf8');

test('an entry already in a closed period cannot be edited or moved into an open period',()=>{
 assert.match(sql,/old\.financial_period_id[\s\S]*?fp\.status='closed'/i);
 assert.match(sql,/old\.entry_date between fp\.starts_on and fp\.ends_on and fp\.status='closed'/i);
 assert.match(sql,/قابل ویرایش یا انتقال به دوره دیگر نیست/i);
 assert.match(sql,/before insert or update or delete on public\.journal_entries/i);
});
