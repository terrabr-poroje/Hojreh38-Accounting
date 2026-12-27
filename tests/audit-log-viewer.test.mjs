import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('audit log viewer is limited to the manager staff tab and reads tenant-scoped audit rows',()=>{
 assert.match(app,/from\('audit_log'\)/);
 assert.match(app,/eq\('tenant_id',tenantId\)/);
 assert.match(app,/tab==='staff'&&<section className="panel">/);
 assert.match(app,/سوابق ممیزی/);
 assert.match(app,/new_data/);
});
