import { registerPlugin } from '@capacitor/core';

import type { InternalPrettyToastPlugin } from './internal-types';

// The driver registers all three listeners before the first lazy import resolves.
let webPlugin: Promise<InternalPrettyToastPlugin> | undefined;

export const PrettyToastBridge = registerPlugin<InternalPrettyToastPlugin>('PrettyToast', {
  web: () => (webPlugin ??= import('./web').then((module) => new module.PrettyToastWeb())),
});
