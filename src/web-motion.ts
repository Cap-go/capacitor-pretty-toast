/**
 * Motion constants and pure gesture helpers for the web renderer. Kept free of
 * DOM access so they can be unit-tested without a browser.
 */

/** Strong ease-out: fast start, long soft landing. Used for enter, exit and snap-back. */
export const EASE_OUT = 'cubic-bezier(0.23, 1, 0.32, 1)';
export const ENTER_MS = 350;
/** Exits are faster than entrances so a dismissal never feels like it lingers. */
export const EXIT_MS = 200;
export const SNAP_BACK_MS = 300;
/** Reduced-motion users get a short opacity cross-fade instead of movement. */
export const REDUCED_MOTION_MS = 150;

/** Upward drag (px) past which a release dismisses the toast. */
export const SWIPE_DISTANCE_THRESHOLD = 40;
/** Upward release velocity (px/ms) that dismisses even a short flick. */
export const SWIPE_VELOCITY_THRESHOLD = 0.11;
/** Minimum upward travel (px) before a flick can count, so a tap never dismisses by velocity. */
export const SWIPE_MIN_FLICK_DISTANCE = 6;
/** Finger travel (px) under which a release is treated as a tap. */
export const TAP_SLOP = 6;

/**
 * Resistance applied when dragging away from the dismiss direction: the toast
 * follows the finger with diminishing returns instead of stopping dead.
 */
export function rubberBand(distance: number, limit = 24): number {
  if (distance <= 0) return 0;
  return limit * (1 - Math.exp(-distance / (limit * 2.5)));
}

/** Maps a raw vertical finger delta (negative = up) to the toast's visual offset. */
export function dragOffset(deltaY: number): number {
  return deltaY < 0 ? deltaY : rubberBand(deltaY);
}

/**
 * Decides whether a release dismisses the toast: either it travelled far enough
 * upward, or it was flicked upward fast enough.
 */
export function shouldSwipeDismiss(deltaY: number, velocityY: number): boolean {
  if (deltaY <= -SWIPE_DISTANCE_THRESHOLD) return true;
  return deltaY <= -SWIPE_MIN_FLICK_DISTANCE && velocityY <= -SWIPE_VELOCITY_THRESHOLD;
}

/**
 * Tracks how much of an auto-dismiss countdown is left so it can be paused
 * (hover, touch, hidden tab) and resumed without restarting from zero.
 */
export class PausableCountdown {
  private remaining: number;
  private startedAt: number | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;
  private readonly pauseReasons = new Set<string>();

  constructor(
    duration: number,
    private readonly onElapsed: () => void,
    private readonly now: () => number = () => Date.now(),
  ) {
    this.remaining = duration;
    this.start();
  }

  get remainingMs(): number {
    if (this.startedAt === null) return this.remaining;
    return Math.max(0, this.remaining - (this.now() - this.startedAt));
  }

  pause(reason: string): void {
    this.pauseReasons.add(reason);
    if (this.timer === null || this.startedAt === null) return;
    this.remaining = this.remainingMs;
    clearTimeout(this.timer);
    this.timer = null;
    this.startedAt = null;
  }

  resume(reason: string): void {
    this.pauseReasons.delete(reason);
    if (this.pauseReasons.size > 0 || this.timer !== null) return;
    this.start();
  }

  cancel(): void {
    if (this.timer !== null) clearTimeout(this.timer);
    this.timer = null;
    this.startedAt = null;
  }

  private start(): void {
    if (this.pauseReasons.size > 0) return;
    this.startedAt = this.now();
    this.timer = setTimeout(() => {
      this.timer = null;
      this.startedAt = null;
      this.remaining = 0;
      this.onElapsed();
    }, this.remaining);
  }
}

/**
 * The pointers currently holding a control down. Several fingers can press the
 * same button at once; the hold only ends when the last of them lifts.
 */
export class PointerHolds {
  private readonly ids = new Set<number>();

  /** Records a press. */
  press(pointerId: number): void {
    this.ids.add(pointerId);
  }

  /** Records a release; true when that was the last pointer still down. */
  release(pointerId: number): boolean {
    if (!this.ids.delete(pointerId)) return false;
    return this.ids.size === 0;
  }

  /** Whether this pointer is currently held. */
  has(pointerId: number): boolean {
    return this.ids.has(pointerId);
  }

  get active(): boolean {
    return this.ids.size > 0;
  }

  clear(): void {
    this.ids.clear();
  }
}

/**
 * The fingers pressing the toast body. The countdown pauses on the first press
 * and resumes when the last finger lifts. Only one pointer, the first one down
 * while no drag is running, drives the drag/swipe; the others only hold the
 * countdown, so their moves and releases can't hijack or end that drag.
 */
export class BodyPresses {
  private readonly holds = new PointerHolds();
  private dragPointer: number | null = null;

  /** Records a press: whether to pause the countdown and whether this pointer drives the drag. */
  down(pointerId: number): { pause: boolean; drives: boolean } {
    const pause = !this.holds.active;
    this.holds.press(pointerId);
    const drives = this.dragPointer === null;
    if (drives) this.dragPointer = pointerId;
    return { pause, drives };
  }

  /** Whether this pointer drives the current drag. */
  drives(pointerId: number): boolean {
    return this.dragPointer === pointerId;
  }

  /**
   * Records a release. `resume` is true once no finger is left on the toast,
   * `endsDrag` when this pointer was driving the drag. Null for a pointer that
   * was not pressing the toast.
   */
  up(pointerId: number): { resume: boolean; endsDrag: boolean } | null {
    if (!this.holds.has(pointerId)) return null;
    const endsDrag = this.dragPointer === pointerId;
    if (endsDrag) this.dragPointer = null;
    return { resume: this.holds.release(pointerId), endsDrag };
  }

  get active(): boolean {
    return this.holds.active;
  }

  clear(): void {
    this.holds.clear();
    this.dragPointer = null;
  }
}
