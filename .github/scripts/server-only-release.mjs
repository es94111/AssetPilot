import { readFileSync } from 'node:fs';

const version = process.argv[2];
if (!version) throw new Error('A release version is required');

const changelog = JSON.parse(readFileSync(new URL('../../changelog.json', import.meta.url), 'utf8'));
const release = changelog.releases.find((entry) => entry.version === version);
console.log(release?.serverOnly === true);
