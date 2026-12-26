import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const sql=readFileSync(new URL('../supabase/migrations/20261227001300_counterparty_portal_secure_links.sql',import.meta.url),'utf8');

test('portal links use 256-bit random tokens, hashed storage and bounded expiry',()=>{
 assert.match(sql,/gen_random_bytes\(32\)/i);
 assert.match(sql,/digest\(v_token,'sha256'\)/i);
 assert.match(sql,/p_expires_at>now\(\)\+interval '90 days'/i);
});

test('portal snapshot is scoped to the token party and exposes read-only business records',()=>{
 assert.match(sql,/token_hash=encode\(extensions\.digest\(p_token,'sha256'\)/i);
 assert.match(sql,/buyer_party_id=v_session\.party_id/i);
 assert.match(sql,/owner_party_id=v_session\.party_id/i);
 assert.match(sql,/party_id=v_session\.party_id/i);
 assert.match(sql,/security definer/i);
});

test('portal mutation is limited to the party phone and links can be revoked',()=>{
 assert.match(sql,/update public\.parties set phone=trim\(p_phone\)/i);
 assert.doesNotMatch(sql,/update public\.parties set[^;]*display_name/i);
 assert.match(sql,/revoked_at=now\(\)/i);
});
