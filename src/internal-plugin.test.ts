import { registerPlugin } from '@capacitor/core';
import { expect, spyOn, test } from 'bun:test';

import { ToastController } from './controller';
import { CapacitorToastDriver } from './driver';
import { createWebLoader, PrettyToastBridge } from './internal-plugin';
import type { InternalPrettyToastPlugin, InternalToastPayload } from './internal-types';
import { PrettyToastWeb } from './web';

test('concurrent listener registrations share the web instance that displays toasts', async () => {
  const subscribe = spyOn(PrettyToastWeb.prototype, 'addListener');
  const dismiss = spyOn(PrettyToastWeb.prototype, 'dismissCurrentToast');
  try {
    const driver = new CapacitorToastDriver();
    driver.subscribe({ onDismiss() {}, onPress() {}, onActionPress() {} });
    await driver.getPluginVersion();
    await driver.dismiss('test');

    expect(subscribe).toHaveBeenCalledTimes(3);
    for (const instance of subscribe.mock.contexts) {
      expect(instance).toBe(dismiss.mock.contexts[0]);
    }
  } finally {
    subscribe.mockRestore();
    dismiss.mockRestore();
    await PrettyToastBridge.removeAllListeners();
  }
});

test('a failed web import releases the queue and restores listeners on the next load', async () => {
  class TestWeb extends PrettyToastWeb {
    shown: string[] = [];

    async showCurrentToast({ id }: InternalToastPayload): Promise<void> {
      this.shown.push(id);
    }

    dismiss(id: string): void {
      this.notifyListeners('toastDismiss', { id });
    }
  }

  const web = new TestWeb();
  let attempts = 0;
  // Keep the test plugin name in a variable so check:wiring resolves PrettyToast instead.
  const retryPluginName = 'PrettyToastRetryTest';
  const bridge = registerPlugin<InternalPrettyToastPlugin>(retryPluginName, {
    web: createWebLoader(async () => {
      if (++attempts === 1) throw new Error('module unavailable');
      return web;
    }),
  });
  const log = spyOn(console, 'error').mockImplementation(() => {});
  try {
    const { ref } = new ToastController(new CapacitorToastDriver(bridge));
    for (const id of ['first', 'second', 'third']) ref.show({ id, title: id, autoDismiss: false });
    await Bun.sleep(0);
    expect(attempts).toBe(2);
    expect(web.shown).toEqual(['second']);
    web.dismiss('second');
    await Bun.sleep(0);
    expect(web.shown).toEqual(['second', 'third']);
  } finally {
    log.mockRestore();
    await web.removeAllListeners();
  }
});
