#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const INT_MAX = 2147483647;
const INT_MIN = -2147483648;

function objectWithKeys(value, fields, name) {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    throw new Error(`${name} must be an object`);
  }
  for (const field of fields) {
    if (!Object.hasOwn(value, field)) throw new Error(`${name} is missing ${field}`);
  }
  for (const field of Object.keys(value)) {
    if (!fields.includes(field)) throw new Error(`unknown field ${name}.${field}`);
  }
}

function integer(value, min, name) {
  if (!Number.isInteger(value) || value < min || value > INT_MAX) {
    throw new Error(`${name} must be an integer from ${min} to ${INT_MAX}`);
  }
  return value;
}

function unixMinute(value, name) {
  const match = typeof value === 'string' &&
    /^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2})(Z|[+-](\d{2}):(\d{2}))$/.exec(value);
  if (!match || Number(match[3] || 0) > 23 || Number(match[4] || 0) > 59) {
    throw new Error(`${name} needs an ISO timestamp at minute precision with an explicit offset`);
  }
  // Date.parse normalizes some invalid dates (such as February 30) and 24:00.
  // Check the supplied calendar fields before applying the time-zone offset.
  const wallClock = Date.parse(match[1] + 'Z');
  if (!Number.isFinite(wallClock) || new Date(wallClock).toISOString().slice(0, 16) !== match[1]) {
    throw new Error(`${name} contains an invalid date or clock time`);
  }
  return integer(Date.parse(value) / 60000, INT_MIN, name);
}

function normalize(input) {
  objectWithKeys(input, ['readings', 'jobs', 'tariffFenPerKwh', 'maxGapMinutes'], 'input');
  if (!Array.isArray(input.readings) || !Array.isArray(input.jobs)) {
    throw new Error('readings and jobs must be arrays');
  }

  let earliest = Infinity;
  let latest = -Infinity;
  function minute(value, name) {
    const n = unixMinute(value, name);
    earliest = Math.min(earliest, n);
    latest = Math.max(latest, n);
    if (latest - earliest > INT_MAX) throw new Error('time range exceeds the supported minute span');
    return n;
  }

  let previousMinute = -Infinity;
  const readings = input.readings.map((reading, index) => {
    const name = `readings[${index}]`;
    objectWithKeys(reading, ['at', 'wh'], name);
    const at = minute(reading.at, name + '.at');
    if (at <= previousMinute) throw new Error(`${name}.at must be later than the preceding reading`);
    previousMinute = at;
    return { minute: at, wh: integer(reading.wh, 0, name + '.wh') };
  });

  const ids = new Set();
  const jobs = input.jobs.map((job, index) => {
    const name = `jobs[${index}]`;
    objectWithKeys(job, ['id', 'start', 'end'], name);
    if (typeof job.id !== 'string' || !job.id.trim()) throw new Error(`${name}.id needs a nonempty string`);
    if (ids.has(job.id)) throw new Error(`${name}.id duplicates a previous job ID`);
    ids.add(job.id);
    const start = minute(job.start, name + '.start');
    const end = minute(job.end, name + '.end');
    if (end <= start) throw new Error(`${name}.end must be later than its start`);
    return { id: job.id, start, end };
  });
  return {
    readings,
    jobs,
    tariffFenPerKwh: integer(input.tariffFenPerKwh, 0, 'tariffFenPerKwh'),
    maxGapMinutes: integer(input.maxGapMinutes, 1, 'maxGapMinutes')
  };
}

function findReport() {
  const candidates = [];
  for (const output of ['_build', 'target']) {
    for (const mode of ['release', 'debug']) {
      const file = path.join(__dirname, output, 'js', mode, 'build', 'cmd', 'report', 'report.js');
      const stat = fs.statSync(file, { throwIfNoEntry: false });
      if (stat && stat.isFile()) candidates.push({ file, time: stat.mtimeMs });
    }
  }
  if (!candidates.length) throw new Error('build the report first: moon build cmd/report --target js');
  return candidates.sort((a, b) => b.time - a.time)[0].file;
}

async function main() {
  if (process.argv.length !== 3) throw new Error('usage: node run.cjs <input.json>');
  const source = fs.readFileSync(process.argv[2], 'utf8').replace(/^\uFEFF/, '');
  globalThis.energyInput = normalize(JSON.parse(source));
  await import(pathToFileURL(findReport()).href);
}

main().catch(error => {
  console.error(`job-energy: ${error.message}`);
  process.exitCode = 1;
});
