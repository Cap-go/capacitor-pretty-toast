import { expect, spyOn, test } from 'bun:test';

import { CapacitorToastDriver } from './driver';
import { PrettyToastBridge } from './internal-plugin';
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
