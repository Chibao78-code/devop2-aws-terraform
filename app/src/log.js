'use strict';

// One JSON object per line on standard output. On the instances systemd
// sends standard output to the journal (Task 9).

function formatLogLine(fields, now = new Date()) {
  // JSON.stringify escapes line breaks inside strings, so the result is
  // always a single line.
  return `${JSON.stringify({ time: now.toISOString(), ...fields })}\n`;
}

function writeLog(fields) {
  process.stdout.write(formatLogLine(fields));
}

module.exports = { formatLogLine, writeLog };
