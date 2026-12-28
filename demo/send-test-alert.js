// ---------------------------------------------------------------------------
// send-test-alert.js: plays the part of Power Automate, so I can test the second flow without it.
//
//   node demo/send-test-alert.js 2026-12-12            send an alert for this date
//   node demo/send-test-alert.js 2026-12-12 --setup    the same, and shows the secret for n8n again
//
// It sends the same HTTP POST that Power Automate would send: the date to check, and a secret in a header.
// It only sends to n8n on this computer.
// ---------------------------------------------------------------------------
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');

const date = process.argv[2] || '';
if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
  console.error('Add a date, for example: node demo/send-test-alert.js 2026-12-12');
  process.exit(1);
}

// The secret is made once and kept in the home folder, outside the project.
const file = path.join(os.homedir(), '.anomaly-alert-secret');
const firstTime = !fs.existsSync(file);
if (firstTime) fs.writeFileSync(file, crypto.randomBytes(24).toString('hex'), { mode: 0o600 });
const secret = fs.readFileSync(file, 'utf8').trim();

if (firstTime || process.argv.includes('--setup')) {
  console.log(`In n8n, open "Alert from Power Automate" and create a Header Auth credential. Keep the value private.
  Name     X-Alert-Secret
  Value    ${secret}

Then press Execute in n8n and run this again: node demo/send-test-alert.js ${date}`);
  process.exit(0);
}

async function send(address) {
  return fetch(address, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Alert-Secret': secret },
    body: JSON.stringify({ check_date: date }),
  });
}

(async () => {
  // The first address works after pressing Execute in n8n, the second one when the flow is published.
  let answer = await send('http://localhost:5678/webhook-test/kpi-alert');
  if (answer.status === 404) answer = await send('http://localhost:5678/webhook/kpi-alert');

  if (answer.status === 202) console.log(`Alert for ${date} accepted. Follow it in n8n.`);
  else if (answer.status === 404) console.log('n8n is not listening. Open the Power Automate flow, press Execute and try again.');
  else if (answer.status === 403) console.log('n8n refused the secret. Run this with --setup and check the Header Auth credential.');
  else console.log(`n8n answered ${answer.status}: ${await answer.text()}`);
})().catch((error) => console.log(`n8n can't be reached: ${error.message}`));
