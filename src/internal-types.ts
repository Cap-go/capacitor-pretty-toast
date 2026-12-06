import type { PluginListenerHandle } from '@capacitor/core';

export interface InternalToastPayload {
  id: string;
  icon: string;
  iconUri: string;
  webIconUri: string;
  iconSvg: string;
  title: string;
  message: string;
  duration: number;
  autoDismiss: boolean;
  enableSwipeDismiss: boolean;
  useDynamicIsland: boolean;
  accentColor?: string;
  strokeColor?: string;
  disableBackdropSampling: boolean;
  actionLabel: string;
  accessibilityAnnouncement: string;
  /** Play the platform success/warning/error haptic when the toast appears or changes kind. */
  haptics: boolean;
}

export interface ToastBridgeEvent {
  id: string;
  /**
   * Set on `toastDismiss` by renderers that own the countdown: `true` when the
   * toast left because its timer ran out. The renderer pauses that timer while
   * the toast is touched, hovered or backgrounded, so the controller can't
   * infer it from its own clock.
   */
  autoDismissed?: boolean;
}

export interface InternalPrettyToastPlugin {
  showCurrentToast(options: InternalToastPayload): Promise<void>;
  updateCurrentToast(options: InternalToastPayload): Promise<void>;
  dismissCurrentToast(options?: { id?: string }): Promise<void>;
  getPluginVersion(): Promise<{ version: string }>;
  addListener(
    eventName: 'toastDismiss' | 'toastPress' | 'toastActionPress',
    listenerFunc: (event: ToastBridgeEvent) => void,
  ): Promise<PluginListenerHandle>;
  removeAllListeners(): Promise<void>;
}
