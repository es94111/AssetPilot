const assert = require('node:assert/strict');
const jwt = require('jsonwebtoken');
const token = require('node:fs').readFileSync(0, 'utf8');
// nosemgrep: javascript.jsonwebtoken.security.jwt-hardcode.hardcoded-jwt-secret -- 測試用假金鑰
const p = jwt.verify(token, 'golden-only-secret-not-real', { algorithms: ['HS256'] });
assert.deepEqual([p.userId, p.tokenVersion, p.sessionId, p.exp - p.iat], ['u1', 3, 's1', 7 * 86400]);
