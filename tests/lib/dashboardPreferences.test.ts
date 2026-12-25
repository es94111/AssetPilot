import assert from 'node:assert/strict';
import test from 'node:test';
import {
  DEFAULT_HOME_LAYOUT, HOME_MODULES, HOME_PRESETS, homeColumns, moveModule, normalizeHomeLayout, presetOf, sameLayout, toggleModule, visibleModules,
} from '../../lib/dashboardPreferences.ts';

test('the default home matches the server default', () => {
  assert.deepEqual(DEFAULT_HOME_LAYOUT, { order: [...HOME_MODULES], hidden: ['invest', 'goals'] });
});

test('every preset lists each module exactly once', () => {
  for (const { order, hidden } of Object.values(HOME_PRESETS)) {
    assert.deepEqual([...order].sort(), [...HOME_MODULES].sort());
    assert.equal(order.length - hidden.length, visibleModules({ order, hidden }).length);
  }
});

test('unknown modules are dropped and new ones start hidden', () => {
  assert.deepEqual(normalizeHomeLayout({ order: ['goals', 'summary', 'recent', 'goals'], hidden: ['recent', 'x'] }), {
    order: ['goals', 'recent', 'spending', 'netWorth', 'upcoming', 'heatmap', 'invest'],
    hidden: ['recent', 'spending', 'netWorth', 'upcoming', 'heatmap', 'invest'],
  });
  for (const broken of [null, undefined, 'x', {}, { order: 'recent' }]) assert.deepEqual(normalizeHomeLayout(broken), DEFAULT_HOME_LAYOUT);
});

test('modules split into two fixed columns, or one when a side is empty', () => {
  assert.deepEqual(homeColumns(visibleModules(DEFAULT_HOME_LAYOUT)), [['recent', 'spending'], ['netWorth', 'upcoming', 'heatmap']]);
  assert.deepEqual(homeColumns(visibleModules(HOME_PRESETS.assets)), [['invest', 'recent'], ['netWorth', 'upcoming']]);
  assert.deepEqual(homeColumns(['heatmap', 'goals']), [['heatmap', 'goals'], []]);
});

test('moving inside a column leaves the other column alone', () => {
  const moved = moveModule(DEFAULT_HOME_LAYOUT, ['netWorth', 'upcoming', 'heatmap', 'goals'], 'heatmap', 0);
  assert.deepEqual(moved.order, ['recent', 'spending', 'heatmap', 'netWorth', 'upcoming', 'invest', 'goals']);
  assert.equal(moveModule(DEFAULT_HOME_LAYOUT, ['recent', 'spending'], 'recent', -1), DEFAULT_HOME_LAYOUT);
  assert.deepEqual(moveModule(DEFAULT_HOME_LAYOUT, DEFAULT_HOME_LAYOUT.order, 'upcoming', 0).order[0], 'upcoming');
});

test('a preset is recognised until the user changes it', () => {
  assert.equal(presetOf(DEFAULT_HOME_LAYOUT), 'daily');
  assert.equal(presetOf(HOME_PRESETS.simple), 'simple');
  const changed = toggleModule(DEFAULT_HOME_LAYOUT, 'goals', true);
  assert.equal(presetOf(changed), null);
  assert.ok(sameLayout(toggleModule(changed, 'goals', false), DEFAULT_HOME_LAYOUT));
});
