import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const html = readFileSync(new URL('../noori-1.html', import.meta.url), 'utf8');
const scripts = [...html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].map(m => m[1]);
const app = scripts.find(s => s.includes('function evaluateExpression'));
assert.ok(app, 'Main script missing');
function fn(name) {
  let start = app.indexOf('function ' + name + '(');
  if (start >= 6 && app.slice(start - 6, start) === 'async ') start -= 6;
  assert.ok(start >= 0, 'Missing function ' + name);
  const end = app.indexOf('\n}', start);
  // Some helpers are one-line declarations.
  const line = app.slice(start, app.indexOf('\n', start));
  return line.trimEnd().endsWith('}') ? line : app.slice(start, end + 2);
}
test('all inline scripts parse', () => {
  for (const script of scripts) new vm.Script(script);
});
test('calculator handles precedence, percentages and invalid input', () => {
  const ctx = vm.createContext({});
  vm.runInContext(app.match(/^const CALC_FUNCTIONS = .*;$/m)[0] + '\n' + ['normalizeCalcSymbols','tokenizeExpression','applyCalcFunction','evaluateExpression'].map(fn).join('\n'), ctx);
  for (const [input, expected] of [['2+3*4',14],['(2+3)*4',20],['200+10%',220],['2^3^2',512],['0/2',0],['sqrt(81)',9],['۲+۳',5]]) {
    assert.equal(ctx.evaluateExpression(input), expected);
  }
  for (const input of ['0/0','1/0','2+','1+alert(1)']) assert.throws(() => ctx.evaluateExpression(input));
});
test('subject deletion preserves active and trashed notes', () => {
  let saves = 0, warnings = 0;
  const ctx = vm.createContext({subjects:[{id:1,title:'Math'},{id:2,title:'Empty'}],notes:[{id:3,subjectId:1,isTrash:false},{id:4,subjectId:1,isTrash:true}],currentLang:'en',t:()=>({confirmDeleteSubject:'Delete?'}),uiText:(a,b,c)=>c,alert:()=>warnings++,confirm:()=>true,saveData:()=>saves++});
  vm.runInContext(fn('deleteSubject'),ctx);
  ctx.deleteSubject(1);
  assert.equal(ctx.notes.length,2);
  assert.equal(ctx.subjects.length,2);
  assert.equal(saves,0);
  assert.equal(warnings,1);
  ctx.deleteSubject(2);
  assert.equal(ctx.subjects.length,1);
  assert.equal(saves,1);
});
test('timetable validation rejects invalid times', () => {
  const ctx = vm.createContext({});
  vm.runInContext(['validLessonTime','validScheduleRange'].map(fn).join('\n'),ctx);
  assert.equal(ctx.validScheduleRange('08:00','09:00'),true);
  for (const [a,b] of [['08:00','08:00'],['09:00','08:00'],['25:00','26:00'],['','09:00']]) assert.equal(ctx.validScheduleRange(a,b),false);
});
test('storage failure restores the last saved record', () => {
  const original = {version:6,subjects:[],notes:[],calc:[],schedule:{},exams:[]};
  const ctx = vm.createContext({subjects:[{id:1}],notes:[],calcHistory:[],scheduleData:{},exams:[],lastSavedSnapshot:JSON.stringify(original),ATOMIC_STORAGE_KEY:'state',localStorage:{setItem(){throw Error('quota')}},renderAll(){},alert(){},uiText:(a,b,c)=>c});
  vm.runInContext(['stateSnapshot','saveData'].map(fn).join('\n'),ctx);
  assert.equal(ctx.saveData(),false);
  assert.equal(ctx.subjects.length,0);
});

test('encrypted backups authenticate the password and reject tampering', async () => {
  const { webcrypto } = await import('node:crypto');
  const ctx = vm.createContext({crypto:webcrypto,TextEncoder,TextDecoder,Blob,Uint8Array,btoa,atob,BACKUP_LIMIT:8*1024*1024,validateBackup:JSON.parse});
  vm.runInContext(app.match(/^const BACKUP_KDF_ITERATIONS = .*;$/m)[0] + '\n' + ['backupBase64','backupBytes','backupKey','validNewBackupPassword','encryptBackup','decodeBackup'].map(fn).join('\n'),ctx);
  const plain = JSON.stringify({format:'university-notes-backup',version:1,state:{notes:['پښتو note']}});
  const password = 'test-1234567';
  for (const p of ['1234','123456789012','پښتو']) assert.equal(ctx.validNewBackupPassword(p),true);
  for (const p of ['','123','1234567890123']) { assert.equal(ctx.validNewBackupPassword(p),false); await assert.rejects(ctx.encryptBackup(plain,p)); }
  const short = await ctx.encryptBackup(plain,'aB7!');
  assert.deepEqual(await ctx.decodeBackup(short,'aB7!'),JSON.parse(plain));
  const encrypted = await ctx.encryptBackup(plain,password);
  assert.equal(encrypted.includes('پښتو note'),false);
  assert.deepEqual(await ctx.decodeBackup(encrypted,password),JSON.parse(plain));
  assert.deepEqual(await ctx.decodeBackup(plain,''),JSON.parse(plain));
  await assert.rejects(ctx.decodeBackup(encrypted,'incorrect-password'));
  const changed = JSON.parse(encrypted);
  changed.data = (changed.data[0] === 'A' ? 'B' : 'A') + changed.data.slice(1);
  await assert.rejects(ctx.decodeBackup(JSON.stringify(changed),password));
});
