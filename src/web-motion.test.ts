import { describe, expect, test } from 'bun:test';

import {
  PausableCountdown,
  PointerHolds,
  SWIPE_DISTANCE_THRESHOLD,
  dragOffset,
  rubberBand,
  shouldSwipeDismiss,
} from './web-motion';

describe('web motion helpers', () => {
  test('dragging up follows the finger 1:1', () => {
    expect(dragOffset(-30)).toBe(-30);
  });

  test('dragging down is rubber-banded and bounded', () => {
    expect(dragOffset(10)).toBeGreaterThan(0);
    expect(dragOffset(10)).toBeLessThan(10);
    expect(dragOffset(1000)).toBeLessThan(24);
    expect(rubberBand(0)).toBe(0);
    expect(rubberBand(-5)).toBe(0);
  });

  test('a long upward drag dismisses regardless of speed', () => {
    expect(shouldSwipeDismiss(-SWIPE_DISTANCE_THRESHOLD, 0)).toBe(true);
  });

  test('a short fast upward flick dismisses', () => {
    expect(shouldSwipeDismiss(-12, -0.5)).toBe(true);
  });

  test('a short slow drag, a tap-sized jitter, or a downward fling does not dismiss', () => {
    expect(shouldSwipeDismiss(-12, -0.02)).toBe(false);
    expect(shouldSwipeDismiss(-3, -2)).toBe(false);
    expect(shouldSwipeDismiss(30, 1)).toBe(false);
  });
});

describe('PausableCountdown', () => {
  test('pausing keeps the remaining time and resuming finishes it', async () => {
    let clock = 0;
    let elapsed = 0;
    const countdown = new PausableCountdown(
      40,
      () => elapsed++,
      () => clock,
    );

    clock = 10;
    countdown.pause('press');
    expect(countdown.remainingMs).toBe(30);

    await new Promise((resolve) => setTimeout(resolve, 60));
    expect(elapsed).toBe(0);

    countdown.resume('press');
    await new Promise((resolve) => setTimeout(resolve, 60));
    expect(elapsed).toBe(1);
  });

  test('stays paused until every pause reason is released', async () => {
    let elapsed = 0;
    const countdown = new PausableCountdown(10, () => elapsed++);
    countdown.pause('hover');
    countdown.pause('hidden');
    countdown.resume('hover');
    await new Promise((resolve) => setTimeout(resolve, 30));
    expect(elapsed).toBe(0);
    countdown.resume('hidden');
    await new Promise((resolve) => setTimeout(resolve, 30));
    expect(elapsed).toBe(1);
  });

  test('cancel stops the countdown', async () => {
    let elapsed = 0;
    const countdown = new PausableCountdown(5, () => elapsed++);
    countdown.cancel();
    await new Promise((resolve) => setTimeout(resolve, 20));
    expect(elapsed).toBe(0);
  });
});

describe('PointerHolds', () => {
  test('overlapping presses only end the hold when the last pointer lifts', () => {
    const holds = new PointerHolds();
    holds.press(1);
    holds.press(2);
    expect(holds.release(1)).toBe(false);
    expect(holds.active).toBe(true);
    expect(holds.release(2)).toBe(true);
    expect(holds.active).toBe(false);
  });

  test('a release from a pointer that is not held does not end the hold', () => {
    const holds = new PointerHolds();
    expect(holds.release(7)).toBe(false);
    holds.press(1);
    expect(holds.release(7)).toBe(false);
    expect(holds.active).toBe(true);
  });

  test('clear drops every hold, so a stale release does not resume anything', () => {
    const holds = new PointerHolds();
    holds.press(1);
    holds.clear();
    expect(holds.active).toBe(false);
    expect(holds.release(1)).toBe(false);
  });
});
