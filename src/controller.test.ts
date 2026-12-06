import { describe, expect, test } from 'bun:test';

import { ToastController } from './controller';
import type { ToastDriver, ToastDriverEvents } from './driver';
import type { InternalToastPayload } from './internal-types';

class FakeDriver implements ToastDriver {
  events: ToastDriverEvents | null = null;
  showCalls: InternalToastPayload[] = [];
  updateCalls: InternalToastPayload[] = [];
  dismissCalls: (string | undefined)[] = [];

  subscribe(events: ToastDriverEvents): void {
    this.events = events;
  }

  show(payload: InternalToastPayload): void {
    this.showCalls.push(payload);
  }

  update(payload: InternalToastPayload): void {
    this.updateCalls.push(payload);
  }

  dismiss(id?: string): void {
    this.dismissCalls.push(id);
  }

  async getPluginVersion(): Promise<{ version: string }> {
    return { version: 'test' };
  }
}

describe('ToastController', () => {
  test('exposes the native plugin version through the driver', async () => {
    const controller = new ToastController(new FakeDriver());

    await expect(controller.ref.getPluginVersion()).resolves.toEqual({ version: 'test' });
  });

  test('shows and dismisses a toast with callbacks', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const events: string[] = [];

    const id = controller.ref.show({
      title: 'Saved',
      onShow: () => events.push('show'),
      onHide: () => events.push('hide'),
    });

    expect(id).toMatch(/^toast-/);
    expect(driver.showCalls).toHaveLength(1);
    expect(driver.showCalls[0]?.title).toBe('Saved');
    expect(events).toEqual(['show']);

    driver.events?.onDismiss({ id });
    expect(events).toEqual(['show', 'hide']);
  });

  test('force dismisses the current toast and promotes the queued one', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);

    const firstId = controller.ref.show({ title: 'First' });
    const secondId = controller.ref.show({ title: 'Second' }, { force: true });

    expect(driver.dismissCalls).toEqual([firstId]);
    expect(driver.showCalls).toHaveLength(1);

    driver.events?.onDismiss({ id: firstId });

    expect(driver.showCalls).toHaveLength(2);
    expect(driver.showCalls[1]?.id).toBe(secondId);
    expect(driver.showCalls[1]?.title).toBe('Second');
  });

  test('promise updates loading toast into success state', async () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const promise = Promise.resolve('ok');

    await controller.ref.promise(promise, {
      loading: 'Loading',
      success: (value) => ({ title: `Done ${value}` }),
      error: 'Nope',
    });

    expect(driver.showCalls).toHaveLength(1);
    expect(driver.showCalls[0]?.title).toBe('Loading');
    expect(driver.updateCalls).toHaveLength(1);
    expect(driver.updateCalls[0]?.title).toBe('Done ok');
    expect(driver.updateCalls[0]?.icon).toContain('checkmark');
  });

  test('iconSource takes precedence over icon svg markup', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);

    controller.ref.show({
      title: 'Image first',
      icon: '<svg viewBox="0 0 10 10"></svg>',
      iconSource: 'https://example.com/icon.png',
    });

    expect(driver.showCalls).toHaveLength(1);
    expect(driver.showCalls[0]?.iconUri).toBe('https://example.com/icon.png');
    expect(driver.showCalls[0]?.iconSvg).toBe('');
  });

  test('svg icon payload avoids variant fallback on native', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);

    controller.ref.success('Done', {
      icon: '<svg viewBox="0 0 1 1"/>',
      autoDismiss: false,
    });

    expect(driver.showCalls).toHaveLength(1);
    expect(driver.showCalls[0]?.icon).toContain('checkmark');
    expect(driver.showCalls[0]?.iconSvg).toContain('<svg');
    expect(driver.showCalls[0]?.iconUri).toContain('data:image/png;base64,');
  });

  test('auto dismiss callback fires when timer elapsed before dismiss event', async () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const events: string[] = [];

    const id = controller.ref.show({
      title: 'Timed',
      duration: 5,
      onAutoDismiss: () => events.push('auto'),
      onHide: () => events.push('hide'),
    });

    await new Promise((resolve) => setTimeout(resolve, 15));
    driver.events?.onDismiss({ id });

    expect(events).toEqual(['auto', 'hide']);
  });
  test('a tap dismisses a toast even without onPress', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const id = controller.ref.info('Blank notebook');
    driver.events?.onPress({ id });
    expect(driver.dismissCalls).toEqual([id]);
  });

  test('a tap calls onPress then dismisses', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    let pressed = 0;
    const id = controller.ref.show({ title: 'Open', onPress: () => pressed++ });
    driver.events?.onPress({ id });
    expect(pressed).toBe(1);
    expect(driver.dismissCalls).toEqual([id]);
  });

  test('a swipe after the controller timer elapsed is not reported as an auto dismiss', async () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const events: string[] = [];

    const id = controller.ref.show({
      title: 'Held',
      duration: 5,
      onAutoDismiss: () => events.push('auto'),
      onHide: () => events.push('hide'),
    });

    // The user held the toast past its duration (renderer paused its timer), then swiped it away.
    await new Promise((resolve) => setTimeout(resolve, 15));
    driver.events?.onDismiss({ id, autoDismissed: false });

    expect(events).toEqual(['hide']);
  });

  test('renderer-reported timeouts fire onAutoDismiss even after a paused countdown', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);
    const events: string[] = [];

    const id = controller.ref.show({ title: 'Paused', duration: 60_000, onAutoDismiss: () => events.push('auto') });
    driver.events?.onDismiss({ id, autoDismissed: true });

    expect(events).toEqual(['auto']);
  });

  test('haptics are on by default and can be disabled per toast', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);

    controller.ref.success('Saved');
    expect(driver.showCalls[0]?.haptics).toBe(true);

    const id = driver.showCalls[0]?.id ?? '';
    controller.ref.update(id, { haptics: false });
    expect(driver.updateCalls[0]?.haptics).toBe(false);
  });

  test('updates carry the new accessibility announcement', () => {
    const driver = new FakeDriver();
    const controller = new ToastController(driver);

    const id = controller.ref.loading('Saving');
    controller.ref.update(id, { title: 'Saved', message: 'All changes stored' });

    expect(driver.showCalls[0]?.accessibilityAnnouncement).toBe('Saving');
    expect(driver.updateCalls[0]?.accessibilityAnnouncement).toBe('Saved. All changes stored');
  });
});
