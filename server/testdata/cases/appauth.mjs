// Play Integrity 的評估規則：套件名稱、一次性代碼、App 與裝置判定的各種組合。
import { cross, lib, save } from '../cases-kit.mjs';

const { evaluateVerdict } = await lib('playIntegrityVerdict');
const packages = [undefined, '', ' com.package.name ', '   '];
const requested = [undefined, '', 'com.package.name', 'com.assetpilot.assetpilot', 'com.evil.clone'];
const nonces = [undefined, '', 'aGVsbG8gd29scmQgdGhlcmU'];
const apps = [undefined, '', 'PLAY_RECOGNIZED', 'UNRECOGNIZED_VERSION', 'play_recognized'];
const devices = [undefined, [], ['MEETS_BASIC_INTEGRITY'], ['MEETS_BASIC_INTEGRITY', 'MEETS_DEVICE_INTEGRITY'], ['MEETS_DEVICE_INTEGRITY_X']];

const evaluate = (env, expected, verdict) => {
  if (env === undefined) delete process.env.PLAY_INTEGRITY_PACKAGE_NAME;
  else process.env.PLAY_INTEGRITY_PACKAGE_NAME = env;
  return { env: env ?? '', expected: expected ?? '', verdict, reasons: evaluateVerdict(verdict, { expectedNonce: expected }).reasons };
};
save('integrity-verdict', [
  ...packages.map((env) => evaluate(env, 'x', null)),
  ...packages.map((env) => evaluate(env, 'x', {})),
  ...packages.map((env) => evaluate(env, undefined, { requestDetails: null, appIntegrity: null, deviceIntegrity: null })),
  ...cross(packages, requested, nonces, nonces, apps, devices).map(([env, name, nonce, expected, app, device]) => evaluate(env, expected, {
    requestDetails: { requestPackageName: name, nonce },
    appIntegrity: { appRecognitionVerdict: app },
    deviceIntegrity: { deviceRecognitionVerdict: device },
  })),
]);
