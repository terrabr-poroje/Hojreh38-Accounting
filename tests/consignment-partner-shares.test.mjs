import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227002900_consignment_partner_commission_shares.sql',import.meta.url),'utf8');

test('partner shares are tenant scoped, unique per waybill, and capped at 100 percent',()=>{
 assert.match(sql,/v_total>100/i);
 assert.match(sql,/group by x->>'partner_party_id' having count\(\*\)>1/i);
 assert.match(sql,/private\.is_tenant_member\(p_tenant_id\)/i);
 assert.match(sql,/پس از ثبت فروش، سهم شرکا قابل تغییر نیست/);
});

test('partner commission is allocated to partner payables and reduces shop commission income',()=>{
 assert.match(sql,/account_code=''2300''/i);
 assert.match(sql,/v_partner_total:=round\(v_commission\*v_partner_percent\/100,2\)/i);
 assert.match(sql,/سهم شریک از حق‌العمل فروش/);
 assert.match(sql,/درآمد خالص حق‌العمل پس از سهم شرکا/);
 assert.match(sql,/issue_consignment_sales_invoice/);
 assert.match(sql,/v_lines:=v_lines\|\|jsonb_build_array/);
});

test('partner shares cannot be changed after posted sales and function is authenticated-only',()=>{
 assert.match(sql,/cs\.status='posted'/i);
 assert.match(sql,/revoke all on function public\.set_consignment_partner_shares[\s\S]*?from public/i);
 assert.match(sql,/grant execute on function public\.set_consignment_partner_shares[\s\S]*?to authenticated/i);
});

test('waybill UI can configure partner shares before sale and explains the commission basis',()=>{
 const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');
 assert.match(app,/set_consignment_partner_shares/);
 assert.match(app,/partnerForm\.parts\.map/);
 assert.match(app,/سهم از حق‌العمل/);
 assert.match(app,/حداکثر ۱۰۰٪/);
});
