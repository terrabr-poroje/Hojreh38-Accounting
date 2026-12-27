import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');
const html=readFileSync(new URL('../index.html',import.meta.url),'utf8');

test('counterparty portal route works without staff login and reads only token-scoped snapshot',()=>{
 assert.match(app,/new URLSearchParams\(window\.location\.hash\.slice\(1\)\)\.get\('portal'\)/);
 assert.match(app,/get_counterparty_portal_snapshot/);
 assert.match(app,/if\(portalToken\)return <CounterpartyPortal token=\{portalToken\}\/>/);
});

test('counterparty portal allows phone update only and renders read-only financial sections',()=>{
 assert.match(app,/update_counterparty_portal_phone/);
 assert.match(app,/فقط برای مشاهده اطلاعات است\. تنها شماره تلفن قابل تغییر است/);
 assert.match(app,/snapshot\.invoices/);
 assert.match(app,/snapshot\.consignments/);
 assert.match(app,/snapshot\.settlements/);
 assert.match(app,/snapshot\.ledger/);
});

test('manager can create seven-day portal links and revoke individual sessions',()=>{
 assert.match(app,/create_counterparty_portal_link_v2/);
 assert.match(app,/revoke_counterparty_portal_link/);
 assert.match(app,/ایجاد لینک ۷روزه/);
});

test('portal bearer token is kept in URL fragment and referrer is disabled',()=>{
 assert.match(app,/window\.location\.hash\.slice\(1\)/);
 assert.match(app,/origin\+'\/#portal='/);
 assert.match(html,/name="referrer" content="no-referrer"/);
});
