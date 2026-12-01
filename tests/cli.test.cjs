'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const root = path.resolve(__dirname, '..');
const example = path.join(root, 'examples', 'night-shift.json');
const run = file => spawnSync(process.execPath, [path.join(root, 'run.cjs'), file], { encoding: 'utf8' });

function runEdited(edit) {
  const input = JSON.parse(fs.readFileSync(example, 'utf8'));
  edit(input);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'job-energy-test-'));
  const file = path.join(dir, 'input.json');
  try {
    fs.writeFileSync(file, JSON.stringify(input));
    return run(file);
  } finally {
    if (fs.existsSync(file)) fs.unlinkSync(file);
    fs.rmdirSync(dir);
  }
}

test('night shift allocates only the identifiable 250 of 700 Wh', () => {
  const result = run(example);
  assert.equal(result.status, 0, result.stderr);
  const r = JSON.parse(result.stdout);
  assert.deepEqual([r.allocated_wh, r.idle_wh, r.overlap_wh, r.long_gap_wh, r.observed_positive_delta_wh],
    [250, 100, 50, 300, 700]);
  assert.deepEqual(r.jobs.map(j => [j.id, j.allocated_wh, j.estimated_cny, j.complete]),
    [['A', 100, 0.08, false], ['B', 50, 0.04, false], ['C', 100, 0.08, true]]);
});

test('equivalent offsets produce the same report', () => {
  const shifted = runEdited(i => { i.readings[0].at = '2026-11-16T15:50Z'; i.jobs[0].start = '2026-11-16T10:55-05:00'; });
  const original = run(example);
  assert.equal(shifted.status, 0, shifted.stderr);
  assert.equal(original.status, 0, original.stderr);
  assert.deepEqual(JSON.parse(shifted.stdout), JSON.parse(original.stdout));
});

for (const [name, edit, message] of [
  ['descending timestamp', i => { i.readings.reverse(); }, /readings\[1\]\.at.*later/],
  ['duplicate timestamp', i => { i.readings[1].at = i.readings[0].at; }, /readings\[1\]\.at.*later/],
  ['February 30', i => { i.jobs[0].start = '2026-02-30T12:00+08:00'; }, /jobs\[0\]\.start.*invalid date/],
  ['duplicate job ID', i => { i.jobs[1].id = i.jobs[0].id; }, /jobs\[1\]\.id.*duplicates/],
]) {
  test('rejects ' + name, () => {
    const result = runEdited(edit);
    assert.equal(result.status, 1);
    assert.match(result.stderr, message);
    assert.equal(result.stdout, '');
  });
}
