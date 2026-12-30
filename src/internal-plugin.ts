import { registerPlugin } from '@capacitor/core';

import type { InternalPrettyToastPlugin } from './internal-types';

// Concurrent listener registrations must share one renderer, even on a retry.
export function createWebLoader(load: () => Promise<InternalPrettyToastPlugin>) {
  let pending: Promise<InternalPrettyToastPlugin> | undefined;
  return (): Promise<InternalPrettyToastPlugin> =>
    (pending ??= load().catch((error) => {
      pending = undefined;
      throw error;
    }));
}

export const PrettyToastBridge = registerPlugin<InternalPrettyToastPlugin>('PrettyToast', {
  web: createWebLoader(() => import('./web').then((module) => new module.PrettyToastWeb())),
});
