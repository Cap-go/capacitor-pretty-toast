import { expect, test } from 'bun:test';

import type { InternalToastPayload } from './internal-types';
import { WebToastRenderer } from './web-renderer';

test('only the text wrapper and action button opt into the custom font', () => {
  class ElementStub extends EventTarget {
    style = { setProperty() {}, fontFamily: '' };
    children: ElementStub[] = [];
    appendChild(child: ElementStub) {
      this.children.push(child);
    }
    replaceChildren() {}
    setAttribute() {}
    getBoundingClientRect() {}
  }

  const body = new ElementStub();
  const original = Object.getOwnPropertyDescriptor(globalThis, 'document');
  Object.defineProperty(globalThis, 'document', {
    configurable: true,
    value: Object.assign(new EventTarget(), { body, createElement: () => new ElementStub() }),
  });
  try {
    const renderer = new WebToastRenderer({ onDismiss() {}, onPress() {}, onActionPress() {} });
    renderer.show({ icon: 'heart', title: 'Saved', message: 'Done', actionLabel: 'Undo' } as InternalToastPayload);
    const [root] = body.children;
    const [icon, text, action] = root.children;
    const system = '-apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif';
    expect(root.style.fontFamily).toBe(system);
    expect(icon.style.fontFamily).toBe('');
    expect(text.style.fontFamily).toBe(`var(--pretty-toast-font-family, ${system})`);
    expect(action.style.fontFamily).toBe(text.style.fontFamily);
  } finally {
    if (original) Object.defineProperty(globalThis, 'document', original);
    else Reflect.deleteProperty(globalThis, 'document');
  }
});
