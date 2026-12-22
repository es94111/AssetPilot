import { createHash } from 'node:crypto';
import { median } from './metrics.mjs';

// Exclude the initial observation. Minute 120 has no idle partner.
export function pairWindows(pairs, describe) {
  return Array.from({ length: 6 }, (_, i) => describe(pairs.slice(1 + i * 20, 21 + i * 20)));
}

export function describePairs(pairs) {
  const drops = pairs.filter((p) => p.idle.residentKiB < p.after.residentKiB);
  return {
    count: pairs.length,
    afterResidentKiB: median(pairs.map((p) => p.after.residentKiB)),
    idleResidentKiB: median(pairs.map((p) => p.idle.residentKiB)),
    afterFootprintKiB: median(pairs.map((p) => p.after.footprintKiB)),
    idleFootprintKiB: median(pairs.map((p) => p.idle.footprintKiB)),
    residentDrops: drops.length,
    dropsWithoutFootprintDrop: drops.filter((p) => p.idle.footprintKiB >= p.after.footprintKiB).length,
  };
}

// Counters start after query zero. Attribute each interval between two pairs
// to its ending minute, even if the preceding idle reading is in another window.
export function summarizePairs(pairs) {
  function describe(rows) {
    let idlePageins = 0;
    let betweenPairsPageins = 0;
    for (const { minute, after, idle } of rows) {
      idlePageins += idle.pageins - after.pageins;
      if (minute > 0) betweenPairsPageins += after.pageins - pairs[minute - 1].idle.pageins;
    }
    return { ...describePairs(rows), idlePageins, betweenPairsPageins };
  }
  return {
    allPairs: describe(pairs),
    windows: pairWindows(pairs, describe),
    pageins: pairs.at(-1).idle.pageins - pairs[0].after.pageins,
  };
}

// The OS sampler lives outside the measured process. Keep only process
// counters. Machine-wide vm statistics are neither reported nor fingerprinted.
export function processReadings(rows, count) {
  if (!Array.isArray(rows) || rows.length !== count) throw new Error('Unmatched process samples');
  let prior = 0;
  return rows.map((row, index) => {
    const minute = Math.floor(index / 2);
    const idle = index % 2 === 1;
    const { residentKiB, footprintKiB, pageins } = row.os;
    const expectedFields = Object.hasOwn(row.os, 'vm') ? 4 : 3;
    if (row.event !== (idle ? 'idle' : 'observe') || row.minute !== minute ||
        Object.keys(row).length !== (idle ? 4 : 3) || Object.keys(row.os).length !== expectedFields ||
        ![residentKiB, footprintKiB].every((n) => Number.isSafeInteger(n) && n > 0) ||
        !Number.isSafeInteger(pageins) || pageins < prior ||
        (idle && (!Number.isFinite(row.gapSeconds) || row.gapSeconds < 25 || row.gapSeconds > 35))) {
      throw new Error('Invalid process sample');
    }
    prior = pageins;
    return { event: row.event, minute, ...(idle ? { gapSeconds: row.gapSeconds } : {}),
      os: { residentKiB, footprintKiB, pageins } };
  });
}

// Durations and sizes are nonnegative, but their differences can be negative.
function signedMedian(changes) {
  const values = changes.toSorted((a, b) => a - b);
  return (values[Math.floor((values.length - 1) / 2)] + values[Math.floor(values.length / 2)]) / 2;
}

function medianDelta(pairs, read) {
  return signedMedian(pairs.map((p) => read(p.idle) - read(p.after)));
}

// run.mjs rotates through 20 users. Compare the same position in each of
// the three windows used by the alert, without changing the alert itself.
export function matchedMemory(events, pairs) {
  const samples = events.filter((e) => e.event === 'soak');
  if (events[0].users !== 20 || samples.length !== 121 || (pairs && pairs.length !== 120)) {
    throw new Error('Expected three complete user rotations');
  }
  function byUser(rows, read) {
    // The final query has no idle sample, so only 19 users have three idle readings.
    return rows.slice(101).map((last, i) => {
      const a = read(rows[61 + i]), b = read(rows[81 + i]), c = read(last);
      return { rising: a < b && b < c, change: c - a };
    });
  }
  function summarize(users) {
    return {
      count: users.length,
      rising: users.filter((u) => u.rising).length,
      higher: users.filter((u) => u.change > 0).length,
      medianChange: signedMedian(users.map((u) => u.change)),
    };
  }
  const rss = byUser(samples, (r) => r.rssKiB);
  if (!pairs) return { rssKiB: summarize(rss) };
  const footprint = byUser(pairs, (p) => p.idle.footprintKiB);
  return {
    rssKiB: summarize(rss),
    idleResidentKiB: summarize(byUser(pairs, (p) => p.idle.residentKiB)),
    idleFootprintKiB: summarize(footprint),
    rssAndIdleFootprintRising: footprint.filter((u, i) => u.rising && rss[i].rising).length,
  };
}

export function describeProcessPairs(pairs) {
  const heap = (p) => p.main.heapUsed + p.worker.heapUsed;
  const drops = pairs.filter((p) => p.idle.residentKiB < p.after.residentKiB && heap(p.idle) >= heap(p.after));
  return {
    ...describePairs(pairs),
    dropsWithoutHeapDrop: drops.length,
    dropsWithoutEitherDrop: drops.filter((p) => p.idle.footprintKiB >= p.after.footprintKiB).length,
    idlePageins: pairs.reduce((sum, p) => sum + p.idle.pageins - p.after.pageins, 0),
    medianDelta: {
      residentKiB: medianDelta(pairs, (p) => p.residentKiB),
      footprintKiB: medianDelta(pairs, (p) => p.footprintKiB),
      mainHeapBytes: medianDelta(pairs, (p) => p.main.heapUsed),
      workerHeapBytes: medianDelta(pairs, (p) => p.worker.heapUsed),
    },
  };
}

export function summarizeProcess(observationSha256, pairs, readings) {
  if (pairs.length !== 120 || readings.length !== 241) throw new Error('Incomplete process observation');
  const paired = pairs.map(({ after, idle }, i) => ({
    after: { ...after, ...readings[2 * i].os },
    idle: { ...idle, ...readings[2 * i + 1].os },
  }));
  return {
    sha256: createHash('sha256').update(JSON.stringify({ observationSha256, readings })).digest('hex'),
    pageins: readings.at(-1).os.pageins - readings[0].os.pageins,
    allPairs: describeProcessPairs(paired),
    windows: pairWindows(paired, describeProcessPairs),
  };
}
