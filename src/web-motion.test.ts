import { describe, expect, test } from 'bun:test';

import {
  BodyPresses,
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

describe('BodyPresses', () => {
  test('a second finger keeps the countdown paused after the first lifts', () => {
    const presses = new BodyPresses();
    expect(presses.down(1)).toEqual({ pause: true, drives: true });
    expect(presses.down(2)).toEqual({ pause: false, drives: false });
    expect(presses.up(1)).toEqual({ resume: false, endsDrag: true });
    expect(presses.active).toBe(true);
    expect(presses.up(2)).toEqual({ resume: true, endsDrag: false });
    expect(presses.active).toBe(false);
  });

  test('only the first finger drives the drag; the others cannot end it', () => {
    const presses = new BodyPresses();
    presses.down(1);
    presses.down(2);
    expect(presses.drives(1)).toBe(true);
    expect(presses.drives(2)).toBe(false);
    expect(presses.up(2)).toEqual({ resume: false, endsDrag: false });
    expect(presses.drives(1)).toBe(true);
    expect(presses.up(1)).toEqual({ resume: true, endsDrag: true });
  });

  test('a finger pressed while another still holds does not start a new drag', () => {
    const presses = new BodyPresses();
    presses.down(1);
    presses.down(2);
    presses.up(1);
    expect(presses.down(3)).toEqual({ pause: false, drives: true });
    expect(presses.up(2)).toEqual({ resume: false, endsDrag: false });
    expect(presses.up(3)).toEqual({ resume: true, endsDrag: true });
  });

  test('releases from unknown pointers or after clear are ignored', () => {
    const presses = new BodyPresses();
    expect(presses.up(9)).toBeNull();
    presses.down(1);
    presses.clear();
    expect(presses.active).toBe(false);
    expect(presses.up(1)).toBeNull();
    expect(presses.down(4)).toEqual({ pause: true, drives: true });
  });
});
