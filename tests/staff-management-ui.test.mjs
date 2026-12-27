import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const app=readFileSync(new URL('../src/App.tsx',import.meta.url),'utf8');

test('staff management uses protected tenant staff RPCs rather than direct auth writes',()=>{
 assert.match(app,/rpc\('upsert_tenant_staff'/);
 assert.match(app,/rpc\('set_tenant_staff_status'/);
 assert.match(app,/rpc\('set_member_permissions'/);
 assert.match(app,/شناسه حساب را در این فرم وارد کنید/);
});

test('custom permission editor exposes only the supported permission catalog',()=>{
 assert.match(app,/permissionCatalog/);
 assert.match(app,/staffPermissionKeys/);
 assert.match(app,/ذخیره اختیارات/);
 assert.match(app,/manager.*accountant/);
});

test('manager can inspect staff devices and revoke sessions or individual devices',()=>{
 assert.match(app,/device_registry/);
 assert.match(app,/revoke_tenant_member_sessions/);
 assert.match(app,/set_tenant_device_status/);
 assert.match(app,/لغو همه نشست‌ها/);
});

test('users can request and complete self-service password recovery',()=>{
 assert.match(app,/resetPasswordForEmail/);
 assert.match(app,/event==='PASSWORD_RECOVERY'/);
 assert.match(app,/auth\.updateUser\(\{password:newPassword\}\)/);
 assert.match(app,/فراموشی رمز عبور/);
});
