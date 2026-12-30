import { PrettyToastBridge } from './internal-plugin';
import type { InternalPrettyToastPlugin, ToastBridgeEvent, InternalToastPayload } from './internal-types';

export interface ToastDriverEvents {
  onDismiss: (event: ToastBridgeEvent) => void;
  onPress: (event: ToastBridgeEvent) => void;
  onActionPress: (event: ToastBridgeEvent) => void;
}

export interface ToastDriver {
  subscribe: (events: ToastDriverEvents) => void;
  show: (payload: InternalToastPayload) => Promise<void> | void;
  update: (payload: InternalToastPayload) => Promise<void> | void;
  dismiss: (id?: string) => Promise<void> | void;
  getPluginVersion: () => Promise<{ version: string }>;
}

type Listener = Parameters<InternalPrettyToastPlugin['addListener']>;

export class CapacitorToastDriver implements ToastDriver {
  private events?: ToastDriverEvents;
  private readonly failedListeners: Listener[] = [];

  constructor(private readonly bridge: InternalPrettyToastPlugin = PrettyToastBridge) {}

  subscribe(events: ToastDriverEvents): void {
    if (this.events) return;
    this.events = events;
    this.listen('toastDismiss', events.onDismiss);
    this.listen('toastPress', events.onPress);
    this.listen('toastActionPress', events.onActionPress);
  }

  private listen(...listener: Listener): void {
    void this.bridge.addListener(...listener).catch(() => {
      this.failedListeners.push(listener);
    });
  }

  show(payload: InternalToastPayload): Promise<void> {
    for (const listener of this.failedListeners.splice(0)) this.listen(...listener);
    return this.bridge.showCurrentToast(payload).catch((error) => {
      // A failed load has no renderer to send the dismissal that advances the queue.
      console.error('PrettyToast failed to show', error);
      this.events?.onDismiss({ id: payload.id, autoDismissed: false });
    });
  }

  update(payload: InternalToastPayload): Promise<void> {
    return this.bridge.updateCurrentToast(payload);
  }

  dismiss(id?: string): Promise<void> {
    return this.bridge.dismissCurrentToast(id ? { id } : {});
  }

  getPluginVersion(): Promise<{ version: string }> {
    return this.bridge.getPluginVersion();
  }
}
