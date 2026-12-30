import { DEFAULT_ICON_SYMBOL, getSymbolIcon, parseSvgElement } from './icons';
import type { InternalToastPayload } from './internal-types';
import {
  BodyPresses,
  EASE_OUT,
  ENTER_MS,
  EXIT_MS,
  PausableCountdown,
  PointerHolds,
  REDUCED_MOTION_MS,
  SNAP_BACK_MS,
  TAP_SLOP,
  dragOffset,
  shouldSwipeDismiss,
} from './web-motion';

/** Removes the grey tap flash and long-press callout; the toast provides its own feedback. */
function disableNativeTouchChrome(element: HTMLElement): void {
  element.style.setProperty('-webkit-tap-highlight-color', 'transparent');
  element.style.setProperty('-webkit-touch-callout', 'none');
  element.style.setProperty('-webkit-user-select', 'none');
}

/** Resting scale the toast grows from; never scale from 0. */
const ENTER_SCALE = 0.95;
const SYSTEM_FONT = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif';
const TEXT_FONT = `var(--pretty-toast-font-family, ${SYSTEM_FONT})`;

interface WebToastRendererEvents {
  onDismiss: (id: string, autoDismissed: boolean) => void;
  onPress: (id: string) => void;
  onActionPress: (id: string) => void;
}

interface DragState {
  pointerId: number;
  startY: number;
  /** On-screen Y when the drag actually started (past tap slop), and the finger Y at that moment. */
  originY: number;
  baseY: number;
  lastY: number;
  lastTime: number;
  velocityY: number;
  moved: boolean;
}

export class WebToastRenderer {
  private current: InternalToastPayload | null = null;
  private root: HTMLDivElement | null = null;
  private iconSlot: HTMLDivElement | null = null;
  private titleNode: HTMLDivElement | null = null;
  private messageNode: HTMLDivElement | null = null;
  private actionButton: HTMLButtonElement | null = null;
  private actionChip: HTMLSpanElement | null = null;
  private liveRegion: HTMLDivElement | null = null;
  private lastAnnouncement: { id: string; text: string } | null = null;
  private countdown: PausableCountdown | null = null;
  private exitTimer: ReturnType<typeof setTimeout> | null = null;
  private drag: DragState | null = null;
  private readonly bodyPresses = new BodyPresses();
  private suppressNextClick = false;
  /** Tracked from mouse pointer events; `:hover` can also match during a touch and would never clear. */
  private mouseOver = false;
  /** Pointer currently holding the action button, so a re-armed countdown stays paused. */
  private readonly actionPointers = new PointerHolds();

  constructor(private readonly events: WebToastRendererEvents) {
    if (typeof document !== 'undefined') {
      // Don't let a toast time out while the tab is in the background: the user never saw it.
      document.addEventListener('visibilitychange', () => {
        if (document.hidden) {
          this.countdown?.pause('hidden');
        } else {
          this.countdown?.resume('hidden');
        }
      });
    }
  }

  show(payload: InternalToastPayload): void {
    this.current = payload;
    this.clearExitTimer();
    this.clearCountdown();
    this.drag = null;
    this.bodyPresses.clear();
    this.suppressNextClick = false;
    this.ensureElements();
    this.render(payload);
    this.announce(payload);
    this.enter();
    this.armAutoDismiss(payload);
  }

  update(payload: InternalToastPayload): void {
    if (!this.root || !this.current || this.current.id !== payload.id) return;
    this.current = payload;
    this.render(payload);
    this.announce(payload);
    this.armAutoDismiss(payload);
  }

  dismiss(id?: string): void {
    if (!this.current || (id && this.current.id !== id) || !this.root) return;
    this.clearCountdown();
    this.startExit(false);
  }

  private prefersReducedMotion(): boolean {
    return (
      typeof window !== 'undefined' &&
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-reduced-motion: reduce)').matches
    );
  }

  private prefersDark(): boolean {
    return (
      typeof window !== 'undefined' &&
      typeof window.matchMedia === 'function' &&
      window.matchMedia('(prefers-color-scheme: dark)').matches
    );
  }

  private ensureLiveRegion(): HTMLDivElement | null {
    if (typeof document === 'undefined') return null;
    if (this.liveRegion?.isConnected) return this.liveRegion;

    // A live region only announces changes that happen after it is in the
    // accessibility tree, so it lives for the page's lifetime instead of being
    // created together with each toast (which most screen readers ignore).
    const region = document.createElement('div');
    region.setAttribute('role', 'status');
    region.setAttribute('aria-live', 'polite');
    region.setAttribute('aria-atomic', 'true');
    Object.assign(region.style, {
      position: 'absolute',
      width: '1px',
      height: '1px',
      margin: '-1px',
      padding: '0',
      overflow: 'hidden',
      clip: 'rect(0 0 0 0)',
      whiteSpace: 'nowrap',
      border: '0',
    });
    document.body.appendChild(region);
    this.liveRegion = region;
    return region;
  }

  private announce(payload: InternalToastPayload): void {
    const text = payload.accessibilityAnnouncement;
    if (!text) return;
    // Re-renders (e.g. an icon finishing loading) must not repeat the announcement.
    if (this.lastAnnouncement?.id === payload.id && this.lastAnnouncement.text === text) return;
    this.lastAnnouncement = { id: payload.id, text };
    const region = this.ensureLiveRegion();
    if (!region) return;
    region.textContent = '';
    // Clearing first and writing on the next tick makes identical consecutive
    // messages ("Saved", "Saved") announce again.
    setTimeout(() => {
      if (this.lastAnnouncement?.text === text) region.textContent = text;
    }, 50);
  }

  private ensureElements(): void {
    if (typeof document === 'undefined') return;
    if (this.root) {
      if (!this.root.isConnected) {
        document.body.appendChild(this.root);
      }
      return;
    }

    const root = document.createElement('div');
    Object.assign(root.style, {
      position: 'fixed',
      top: 'calc(var(--safe-area-inset-top, env(safe-area-inset-top, 0px)) + 10px)',
      left: '50%',
      zIndex: '2147483647',
      width: 'min(360px, calc(100% - 20px))',
      boxSizing: 'border-box',
      background: '#000',
      borderRadius: '30px',
      padding: '14px 20px',
      display: 'flex',
      alignItems: 'center',
      gap: '10px',
      fontFamily: SYSTEM_FONT,
      userSelect: 'none',
      touchAction: 'none',
      boxShadow: '0 10px 30px rgba(0, 0, 0, 0.35)',
      willChange: 'transform, opacity',
    });
    disableNativeTouchChrome(root);

    root.addEventListener('pointerenter', (event) => {
      if (event.pointerType !== 'mouse') return;
      this.mouseOver = true;
      this.countdown?.pause('hover');
    });
    root.addEventListener('pointerleave', () => {
      // Release for every pointer type so no hover pause can outlive the pointer.
      this.mouseOver = false;
      this.countdown?.resume('hover');
    });
    root.addEventListener('pointerdown', (event) => this.handlePointerDown(event));
    root.addEventListener('pointermove', (event) => this.handlePointerMove(event));
    root.addEventListener('pointerup', (event) => this.handlePointerUp(event, false));
    root.addEventListener('pointercancel', (event) => this.handlePointerUp(event, true));
    root.addEventListener('click', () => {
      if (this.suppressNextClick) {
        this.suppressNextClick = false;
        return;
      }
      if (!this.current || this.exitTimer) return;
      this.events.onPress(this.current.id);
    });

    const iconSlot = document.createElement('div');
    Object.assign(iconSlot.style, {
      width: '50px',
      flexShrink: '0',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      fontSize: '35px',
      lineHeight: '1',
    });

    const textWrap = document.createElement('div');
    textWrap.style.fontFamily = TEXT_FONT;
    textWrap.style.flex = '1';
    textWrap.style.minWidth = '0';

    const titleNode = document.createElement('div');
    Object.assign(titleNode.style, {
      color: '#fff',
      fontWeight: '600',
      fontSize: '15px',
      lineHeight: '20px',
      wordBreak: 'break-word',
    });

    const messageNode = document.createElement('div');
    Object.assign(messageNode.style, {
      color: 'rgba(255, 255, 255, 0.6)',
      fontSize: '12px',
      lineHeight: '16px',
      wordBreak: 'break-word',
    });

    textWrap.appendChild(titleNode);
    textWrap.appendChild(messageNode);

    // The button is the 44px hit target; the visible chip inside keeps its
    // compact look. Negative margins stop the larger target from growing the pill.
    const actionButton = document.createElement('button');
    actionButton.type = 'button';
    Object.assign(actionButton.style, {
      flexShrink: '0',
      minHeight: '44px',
      minWidth: '44px',
      margin: '-12px -8px -12px -4px',
      padding: '0 8px',
      background: 'transparent',
      border: 'none',
      borderRadius: '999px',
      boxShadow: 'none',
      transform: 'none',
      color: 'inherit',
      cursor: 'pointer',
      display: 'none',
      alignItems: 'center',
      justifyContent: 'center',
      font: 'inherit',
      fontFamily: TEXT_FONT,
      touchAction: 'manipulation',
      userSelect: 'none',
    });
    disableNativeTouchChrome(actionButton);

    const actionChip = document.createElement('span');
    Object.assign(actionChip.style, {
      display: 'inline-block',
      padding: '6px 12px',
      background: 'rgba(255,255,255,0.12)',
      borderRadius: '999px',
      fontSize: '13px',
      lineHeight: '16px',
      fontWeight: '600',
      transition: `transform 120ms ${EASE_OUT}`,
    });
    actionButton.appendChild(actionChip);

    const release = () => {
      actionChip.style.transform = '';
    };
    actionButton.addEventListener('pointerdown', (event) => {
      // Not a drag source: keep the event away from the root's swipe handling,
      // but still hold the countdown while the button is pressed.
      event.stopPropagation();
      actionChip.style.transform = 'scale(0.97)';
      this.countdown?.pause('action');
      const pointerId = event.pointerId;
      this.actionPointers.press(pointerId);
      const releaseAction = (releaseEvent: PointerEvent) => {
        // Only the finger that pressed the button ends its own hold, and the
        // countdown resumes once no finger is left on the button.
        if (releaseEvent.pointerId !== pointerId) return;
        window.removeEventListener('pointerup', releaseAction, true);
        window.removeEventListener('pointercancel', releaseAction, true);
        if (this.actionPointers.release(pointerId)) {
          this.countdown?.resume('action');
        }
      };
      // Listen on window so a release outside the button also resumes the timer.
      window.addEventListener('pointerup', releaseAction, true);
      window.addEventListener('pointercancel', releaseAction, true);
    });
    actionButton.addEventListener('pointerup', release);
    actionButton.addEventListener('pointerleave', release);
    actionButton.addEventListener('pointercancel', release);
    actionButton.addEventListener('click', (event) => {
      event.stopPropagation();
      if (!this.current) return;
      this.events.onActionPress(this.current.id);
    });

    root.appendChild(iconSlot);
    root.appendChild(textWrap);
    root.appendChild(actionButton);
    document.body.appendChild(root);

    this.root = root;
    this.iconSlot = iconSlot;
    this.titleNode = titleNode;
    this.messageNode = messageNode;
    this.actionButton = actionButton;
    this.actionChip = actionChip;
  }

  private render(payload: InternalToastPayload): void {
    if (
      !this.root ||
      !this.iconSlot ||
      !this.titleNode ||
      !this.messageNode ||
      !this.actionButton ||
      !this.actionChip
    ) {
      return;
    }

    const symbolInfo = getSymbolIcon(payload.icon);
    const accentColor = payload.accentColor ?? symbolInfo.color;
    const outline = payload.strokeColor
      ? payload.strokeColor
      : payload.disableBackdropSampling
        ? 'rgba(255,255,255,0.06)'
        : this.prefersDark()
          ? `color-mix(in srgb, ${accentColor} 20%, transparent)`
          : '';

    this.root.style.border = outline ? `2px solid ${outline}` : 'none';
    this.root.style.cursor = 'pointer';

    this.iconSlot.style.color = accentColor;
    this.iconSlot.replaceChildren();

    const renderableUri = payload.webIconUri || payload.iconUri;

    if (renderableUri) {
      const image = document.createElement('img');
      image.src = renderableUri;
      image.alt = '';
      image.style.width = '40px';
      image.style.height = '40px';
      image.style.objectFit = 'contain';
      image.draggable = false;
      this.iconSlot.appendChild(image);
    } else if (payload.iconSvg) {
      const svg = parseSvgElement(payload.iconSvg);
      if (svg) {
        this.iconSlot.appendChild(svg);
      } else {
        this.iconSlot.textContent = getSymbolIcon(payload.icon || DEFAULT_ICON_SYMBOL).glyph ?? '';
      }
    } else {
      const glyph = symbolInfo.glyph ?? getSymbolIcon(DEFAULT_ICON_SYMBOL).glyph;
      if (glyph) {
        this.iconSlot.textContent = glyph;
      } else {
        this.iconSlot.innerHTML =
          '<svg width="28" height="28" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2.25a1 1 0 0 1 1 1v.6a7 7 0 0 1 6 6.93v3.36l1.38 2.07A1.25 1.25 0 0 1 19.34 18H4.66a1.25 1.25 0 0 1-1.04-1.94L5 14v-3.22a7 7 0 0 1 6-6.93v-.6a1 1 0 0 1 1-1Zm-2.5 17.25a2.5 2.5 0 0 0 5 0h-5Z" /></svg>';
      }
    }
    this.iconSlot.setAttribute('aria-hidden', 'true');

    this.titleNode.textContent = payload.title;
    this.titleNode.style.display = payload.title ? 'block' : 'none';

    this.messageNode.textContent = payload.message;
    this.messageNode.style.display = payload.message ? 'block' : 'none';
    this.messageNode.style.marginTop = payload.title && payload.message ? '4px' : '0';

    this.actionChip.textContent = payload.actionLabel;
    this.actionChip.style.color = accentColor;
    this.actionButton.style.display = payload.actionLabel ? 'inline-flex' : 'none';
  }

  private transformAt(offsetY: string, scale: number): string {
    return `translate(-50%, ${offsetY}) scale(${scale})`;
  }

  private setTransition(durationMs: number, opacityOnly = false): void {
    if (!this.root) return;
    this.root.style.transition = opacityOnly
      ? `opacity ${durationMs}ms ${EASE_OUT}`
      : `transform ${durationMs}ms ${EASE_OUT}, opacity ${durationMs}ms ${EASE_OUT}`;
  }

  private enter(): void {
    const root = this.root;
    if (!root) return;
    const reduced = this.prefersReducedMotion();

    // Start just above the resting spot (off the top edge), slightly scaled down.
    root.style.transition = 'none';
    root.style.transform = reduced ? this.transformAt('0px', 1) : this.transformAt('-100%', ENTER_SCALE);
    root.style.opacity = '0';
    // Commit the start state before animating. Without this flush a freshly
    // inserted toast has no "before" style and the browser skips the transition.
    void root.getBoundingClientRect();

    if (reduced) {
      this.setTransition(REDUCED_MOTION_MS, true);
    } else {
      this.setTransition(ENTER_MS);
    }
    root.style.transform = this.transformAt('0px', 1);
    root.style.opacity = '1';
  }

  private armAutoDismiss(payload: InternalToastPayload): void {
    this.clearCountdown();
    if (!payload.autoDismiss || payload.duration <= 0) return;
    const countdown = new PausableCountdown(payload.duration, () => {
      if (this.countdown === countdown) this.countdown = null;
      this.startExit(true);
    });
    this.countdown = countdown;
    if (typeof document !== 'undefined' && document.hidden) countdown.pause('hidden');
    if (this.bodyPresses.active) countdown.pause('press');
    if (this.mouseOver) countdown.pause('hover');
    if (this.actionPointers.active) countdown.pause('action');
  }

  private startExit(autoDismissed: boolean, fromOffsetY = 0): void {
    if (!this.root || !this.current || this.exitTimer) return;
    const currentId = this.current.id;
    const reduced = this.prefersReducedMotion();

    if (reduced) {
      this.setTransition(REDUCED_MOTION_MS, true);
      this.root.style.opacity = '0';
    } else {
      this.setTransition(EXIT_MS);
      this.root.style.transform = this.transformAt(`calc(-100% + ${Math.min(0, fromOffsetY)}px)`, 1);
      this.root.style.opacity = '0';
    }

    this.exitTimer = setTimeout(
      () => {
        this.exitTimer = null;
        this.clearCountdown();
        this.drag = null;
        this.bodyPresses.clear();
        // Removing the element fires no pointerleave; the next toast starts un-hovered.
        this.mouseOver = false;
        this.actionPointers.clear();
        if (this.root?.isConnected) {
          this.root.remove();
        }
        this.root = null;
        this.iconSlot = null;
        this.titleNode = null;
        this.messageNode = null;
        this.actionButton = null;
        this.actionChip = null;
        this.current = null;
        this.events.onDismiss(currentId, autoDismissed);
      },
      reduced ? REDUCED_MOTION_MS : EXIT_MS,
    );
  }

  /** Current on-screen vertical translation, so a grab mid-animation doesn't jump. */
  private currentTranslateY(): number {
    if (!this.root || typeof getComputedStyle !== 'function' || typeof DOMMatrixReadOnly === 'undefined') {
      return 0;
    }
    const transform = getComputedStyle(this.root).transform;
    if (!transform || transform === 'none') return 0;
    try {
      return new DOMMatrixReadOnly(transform).m42;
    } catch {
      return 0;
    }
  }

  private handlePointerDown(event: PointerEvent): void {
    if (event.button !== 0 || !this.root || this.exitTimer) return;
    // Capture every finger so each one's release reaches the root, even off the toast.
    this.root.setPointerCapture?.(event.pointerId);
    const { pause, drives } = this.bodyPresses.down(event.pointerId);
    if (pause) this.countdown?.pause('press');
    // A second finger only holds the countdown; the first one keeps the drag.
    if (!drives) return;
    this.suppressNextClick = false;
    this.drag = {
      pointerId: event.pointerId,
      startY: event.clientY,
      originY: 0,
      baseY: event.clientY,
      lastY: event.clientY,
      lastTime: event.timeStamp,
      velocityY: 0,
      moved: false,
    };
  }

  private handlePointerMove(event: PointerEvent): void {
    const drag = this.drag;
    if (!this.root || !drag || drag.pointerId !== event.pointerId) return;

    const elapsed = event.timeStamp - drag.lastTime;
    if (elapsed > 0) {
      const instant = (event.clientY - drag.lastY) / elapsed;
      // Light smoothing so one noisy sample doesn't decide the release.
      drag.velocityY = drag.velocityY * 0.2 + instant * 0.8;
    }
    drag.lastY = event.clientY;
    drag.lastTime = event.timeStamp;

    const deltaY = event.clientY - drag.startY;
    if (!drag.moved && Math.abs(deltaY) > TAP_SLOP) {
      drag.moved = true;
      // Sample the live position only now: the entrance may still have been
      // running between pointerdown and here, so an earlier sample would jump back.
      drag.originY = this.currentTranslateY();
      drag.baseY = event.clientY;
    }
    if (!drag.moved || !this.current?.enableSwipeDismiss) return;

    // Follow the finger 1:1 toward the dismiss edge, rubber-band the other way,
    // starting from the live position so a grab interrupts the entrance.
    this.root.style.transition = 'none';
    this.root.style.opacity = '1';
    this.root.style.transform = this.transformAt(`${drag.originY + dragOffset(event.clientY - drag.baseY)}px`, 1);
  }

  private handlePointerUp(event: PointerEvent, cancelled: boolean): void {
    if (!this.root) return;
    const press = this.bodyPresses.up(event.pointerId);
    if (!press) return;
    this.root.releasePointerCapture?.(event.pointerId);
    // Resume only once no finger is left on the toast.
    if (press.resume) this.countdown?.resume('press');
    const drag = this.drag;
    if (!press.endsDrag || !drag || drag.pointerId !== event.pointerId) return;
    this.drag = null;

    const deltaY = event.clientY - drag.startY;
    // A release that ended a drag must not also count as a tap on the toast.
    if (drag.moved) this.suppressNextClick = true;

    // A pause after the last move means the finger stopped: no flick.
    const velocityY = event.timeStamp - drag.lastTime > 100 ? 0 : drag.velocityY;

    if (!cancelled && drag.moved && this.current?.enableSwipeDismiss && shouldSwipeDismiss(deltaY, velocityY)) {
      this.clearCountdown();
      this.startExit(false, drag.originY + dragOffset(event.clientY - drag.baseY));
      return;
    }

    if (drag.moved) {
      this.setTransition(SNAP_BACK_MS);
      this.root.style.transform = this.transformAt('0px', 1);
      this.root.style.opacity = '1';
    }
  }

  private clearCountdown(): void {
    this.countdown?.cancel();
    this.countdown = null;
  }

  private clearExitTimer(): void {
    if (!this.exitTimer) return;
    clearTimeout(this.exitTimer);
    this.exitTimer = null;
  }
}
