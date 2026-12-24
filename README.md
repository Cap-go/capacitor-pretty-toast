# @capgo/capacitor-pretty-toast

Show beautiful toast notifications in your Capacitor app with native overlays on iOS and Android and a DOM renderer on web. Same `toast.*` API as react-native-pretty-toast.

<a href="https://capgo.app/?ref=plugin_pretty_toast"><img src="https://capgo.app/readme-banner.svg?repo=Cap-go/capacitor-pretty-toast" alt="Capgo - Build Capacitor apps with AI, ship updates instantly" /></a>

<div align="center">
  <p><b>Capgo</b>: push fixes to your Capacitor users in minutes, build signed iOS and Android apps without a Mac, and roll back in one click.</p>
  <h2><a href="https://capgo.app/register/?ref=plugin_pretty_toast">➡️ Get started for free</a></h2>
  <p>14-day free trial</p>
</div>

> 🤖 **Building with an AI coding agent?** Install [Capgo skills](https://capgo.app/skills/?ref=plugin_pretty_toast) so Claude Code, Codex, Cursor, Copilot, or Gemini CLI know how to install and use `@capgo/capacitor-pretty-toast` in your Capacitor app: `npx skills add Cap-go/capgo-skills`. Then ask your agent: *"Add @capgo/capacitor-pretty-toast to my Capacitor app and wire it up."* [Agent setup guides](https://capgo.app/agents/?ref=plugin_pretty_toast) · [Hosted MCP](https://capgo.app/docs/ai/mcp/?ref=plugin_pretty_toast)

<p align="center">
  <img src="https://raw.githubusercontent.com/Cap-go/capacitor-pretty-toast/main/.github/assets/readme-demo.webp" alt="Animated Pretty Toast demo on an external device" width="300" />
</p>

## Built and maintained with AI

We build, improve and fix our plugins with heavy use of AI, so issues usually get fixed in under a day and pull requests get feedback the same day. A human still reviews, tests and merges 50+ pull requests daily.

- Most plugin issues get a fix pull request the same day, often within a couple of hours, and are usually resolved in one to two days.
- Every pull request goes through our AI review system, usually within minutes.
- Our AI pre-checks tests, code review, conventions and security, then a human reviews, tests and merges.
- A human, Martin, reviews, tests and merges 50+ pull requests every day.
- In the last 90 days, 95% of plugin issues were resolved.

[Learn more about how we build with AI](https://capgo.app/docs/plugins/ai-engineering/)

## Key features

- **Foldable ready**: tested on iPhone Duo and Pixel 9 Pro Fold. See [Foldables, tablets and split screen](#foldables-tablets-and-split-screen).
- **Variants**: `success()`, `error()`, `info()`, `warning()`, `loading()` and fully custom `show()`.
- **Promise toasts**: `promise()` shows loading, then success or error when your promise settles.
- **Live updates**: `update()` changes a toast in place, `dismiss()` and `dismissAll()` close them.
- **Queueing**: toasts queue by default, and `force` puts the new toast first and shows it once the current toast is dismissed.
- **Icons**: symbol icons and raw SVG through `icon`, and image URIs through `iconSource`.
- **Feel**: swipe up or flick to dismiss (rubber-banded the other way), the timer pauses while the toast is held, hovered or the app is in the background, success/warning/error haptics, a plain fade under Reduce Motion on iOS and web (Android follows the system animation scale).
- **Accessibility**: VoiceOver / TalkBack / ARIA live-region announcements, re-announced when an update changes the text.
- **Platforms**: iOS, Android and Web.

This package keeps the familiar `toast.*` surface from `react-native-pretty-toast`, but ships as a Capacitor plugin with:

- native overlays on iOS and Android.
- a DOM renderer on web.
- queueing, `force`, `update`, `dismiss`, `dismissAll`, and `promise`
- symbol icons, raw SVG through `icon`, and URI-based images through `iconSource`

## Compatibility

| Plugin version | Capacitor compatibility | Maintained |
| -------------- | ----------------------- | ---------- |
| v9.\*.\*       | v9.\*.\*                | ✅          |
| v8.\*.\*       | v8.\*.\*                | On demand   |

> **Note:** The major version of this plugin follows the major version of Capacitor. Use the version that matches your Capacitor installation (for example, plugin v9 for Capacitor 9).

## Migrating from v8 to v9

v9 of `@capgo/capacitor-pretty-toast` targets Capacitor 9. Update Capacitor and this plugin together, then sync the native projects:

```bash
npm install @capacitor/core@^9.0.0 @capacitor/cli@^9.0.0 @capacitor/ios@^9.0.0 @capacitor/android@^9.0.0 @capgo/capacitor-pretty-toast@^9.0.0
npx cap sync
```

Capacitor 9 needs Node.js 24+, iOS 16+ (Xcode 27) and Android minSdk 26 / compileSdk 37. Follow the official [Capacitor 9 update guide](https://capacitorjs.com/docs/updating/9-0) for the app side changes.

No plugin API was removed: the JavaScript API of v9 is the same as v8.

## Foldables, tablets and split screen

Toasts size themselves for the Dynamic Island, the folded cover screen, the unfolded inner screen and wide layouts, and re-measure after every fold, unfold or rotation.

- **iPhone Duo**: tested on the iPhone Duo simulator (iOS 27.2) on the folded cover screen, the unfolded inner screen, and through a live fold and unfold.
- **Android foldables**: tested on a Pixel 9 Pro Fold emulator (Android 16) folded, unfolded and through a live fold. Toasts re-lay out both ways.

## Install

You can use our AI-Assisted Setup to install the plugin. Add the Capgo skills to your AI tool using the following command:

```bash
npx skills add https://github.com/cap-go/capacitor-skills --skill capacitor-plugins
```

Then use the following prompt:

```text
Use the `capacitor-plugins` skill from `cap-go/capacitor-skills` to install the `@capgo/capacitor-pretty-toast` plugin in my project.
```

If you prefer Manual Setup, install the plugin by running the following commands and follow the platform-specific instructions below:

```bash
bun add @capgo/capacitor-pretty-toast
```

Then sync native platforms:

```bash
bunx cap sync
```

## Usage

```ts
import { toast } from '@capgo/capacitor-pretty-toast';

toast.success('Saved', {
  message: 'Your changes are already on disk.',
});

const id = toast.loading('Uploading', {
  message: 'This toast stays visible until you update it.',
});

setTimeout(() => {
  toast.update(id, {
    title: 'Upload complete',
    message: 'Updated in place without replaying the enter animation.',
    icon: 'checkmark.circle.fill',
    autoDismiss: true,
  });
}, 1500);
```

### Web font

Web toasts use the system font by default. Set `--pretty-toast-font-family` on `:root` to use your app's font for the title, message and action button. For example, in an Ionic app:

```css
:root {
  --pretty-toast-font-family: var(--ion-font-family);
}
```

This setting has no effect on native iOS or Android toasts.

<!-- capgo-related-plugins:start -->
## Related Capgo Plugins

### Related & complementary Capgo plugins

- [`@capgo/capacitor-rich-notifications`](https://github.com/Cap-go/capacitor-rich-notifications) ([docs](https://capgo.app/docs/plugins/rich-notifications/)) — In-app native-first toast banners for transient UI feedback. Use for in-app toasts vs OS notification center entries.

<!-- capgo-related-plugins:end -->

## API

<docgen-index>

* [`show(...)`](#show)
* [`success(...)`](#success)
* [`error(...)`](#error)
* [`info(...)`](#info)
* [`warning(...)`](#warning)
* [`loading(...)`](#loading)
* [`update(...)`](#update)
* [`promise(...)`](#promise)
* [`dismiss(...)`](#dismiss)
* [`dismissAll()`](#dismissall)
* [`getPluginVersion()`](#getpluginversion)
* [Interfaces](#interfaces)
* [Type Aliases](#type-aliases)

</docgen-index>

<docgen-api>
<!--Update the source file JSDoc comments and rerun docgen to update the docs below-->

Public toast controller exposed as `toast`.

### show(...)

```typescript
show(config: ToastConfig, options?: ShowOptions | undefined) => string
```

Show a custom toast and return its id.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### success(...)

```typescript
success(title: string, config?: ToastConfig | undefined, options?: ShowOptions | undefined) => string
```

Show a success toast.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`title`**   | <code>string</code>                                 |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### error(...)

```typescript
error(title: string, config?: ToastConfig | undefined, options?: ShowOptions | undefined) => string
```

Show an error toast.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`title`**   | <code>string</code>                                 |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### info(...)

```typescript
info(title: string, config?: ToastConfig | undefined, options?: ShowOptions | undefined) => string
```

Show an informational toast.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`title`**   | <code>string</code>                                 |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### warning(...)

```typescript
warning(title: string, config?: ToastConfig | undefined, options?: ShowOptions | undefined) => string
```

Show a warning toast.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`title`**   | <code>string</code>                                 |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### loading(...)

```typescript
loading(title: string, config?: ToastConfig | undefined, options?: ShowOptions | undefined) => string
```

Show a loading toast. Loading toasts do not auto-dismiss by default.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`title`**   | <code>string</code>                                 |
| **`config`**  | <code><a href="#toastconfig">ToastConfig</a></code> |
| **`options`** | <code><a href="#showoptions">ShowOptions</a></code> |

**Returns:** <code>string</code>

--------------------


### update(...)

```typescript
update(id: string, partial: ToastConfig) => void
```

Update an existing toast by id.

| Param         | Type                                                |
| ------------- | --------------------------------------------------- |
| **`id`**      | <code>string</code>                                 |
| **`partial`** | <code><a href="#toastconfig">ToastConfig</a></code> |

--------------------


### promise(...)

```typescript
promise<T>(promise: Promise<T>, messages: PromiseMessages<T>) => Promise<T>
```

Show a loading toast while a promise is pending, then update it for success or error.

| Param          | Type                                                                 |
| -------------- | -------------------------------------------------------------------- |
| **`promise`**  | <code>Promise&lt;T&gt;</code>                                        |
| **`messages`** | <code><a href="#promisemessages">PromiseMessages</a>&lt;T&gt;</code> |

**Returns:** <code>Promise&lt;T&gt;</code>

--------------------


### dismiss(...)

```typescript
dismiss(id?: string | undefined) => void
```

Dismiss one toast by id, or the current toast when no id is provided.

| Param    | Type                |
| -------- | ------------------- |
| **`id`** | <code>string</code> |

--------------------


### dismissAll()

```typescript
dismissAll() => void
```

Dismiss the current toast and clear the queue.

--------------------


### getPluginVersion()

```typescript
getPluginVersion() => Promise<{ version: string; }>
```

Get the native Capacitor plugin version.

On web, resolves with `{ version: 'web' }`.

On a native binary built before this method existed (9.2.0), the call rejects with
code `UNIMPLEMENTED`: treat that as a plugin version older than 9.2.0.

**Returns:** <code>Promise&lt;{ version: string; }&gt;</code>

**Since:** 9.2.0

--------------------


### Interfaces


#### ToastConfig

| Prop                            | Type                                                | Description                                                                                                                                                                                                                                                                                          | Default           |
| ------------------------------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------- |
| **`id`**                        | <code>string</code>                                 | Optional stable toast id. A generated id is returned when omitted.                                                                                                                                                                                                                                   |                   |
| **`icon`**                      | <code>string</code>                                 | Accepts either an SF-symbol-like identifier or raw SVG markup. SVG mode is enabled only when the string starts with `&lt;svg` after trim.                                                                                                                                                            |                   |
| **`iconSource`**                | <code><a href="#iconsource">IconSource</a></code>   | URI-like image source. Supports `https://`, `http://`, `file://`, absolute file paths, `data:` URLs, `blob:` URLs, or `{ uri }`. `iconSource` always wins over `icon`.                                                                                                                               |                   |
| **`title`**                     | <code>string</code>                                 | Main toast title.                                                                                                                                                                                                                                                                                    |                   |
| **`message`**                   | <code>string</code>                                 | Secondary toast message.                                                                                                                                                                                                                                                                             |                   |
| **`duration`**                  | <code>number</code>                                 | Auto-dismiss delay in milliseconds.                                                                                                                                                                                                                                                                  |                   |
| **`autoDismiss`**               | <code>boolean</code>                                | Whether the toast dismisses itself after `duration`.                                                                                                                                                                                                                                                 |                   |
| **`enableSwipeDismiss`**        | <code>boolean</code>                                | Whether swiping the toast up dismisses it (iOS, Android and web).                                                                                                                                                                                                                                    |                   |
| **`accentColor`**               | <code>string</code>                                 | CSS-style accent color used by native/web renderers.                                                                                                                                                                                                                                                 |                   |
| **`strokeColor`**               | <code>string</code>                                 | CSS-style border/stroke color.                                                                                                                                                                                                                                                                       |                   |
| **`disableBackdropSampling`**   | <code>boolean</code>                                | Disable Android/iOS backdrop sampling behind the toast.                                                                                                                                                                                                                                              |                   |
| **`action`**                    | <code><a href="#toastaction">ToastAction</a></code> | Optional action button configuration.                                                                                                                                                                                                                                                                |                   |
| **`accessibilityAnnouncement`** | <code>string</code>                                 | Text announced to assistive technologies when the toast is shown or its text changes (for example a loading toast updated to success).                                                                                                                                                               |                   |
| **`haptics`**                   | <code>boolean</code>                                | Play the platform notification haptic when a success, warning or error toast appears (or a toast is updated into one of those states): the matching `UINotificationFeedbackGenerator` type on iOS, `CONFIRM` / `REJECT` on Android 11+. Info and loading toasts never vibrate. No effect on the web. | <code>true</code> |
| **`onPress`**                   | <code>(() =&gt; void)</code>                        | Called when the toast body is pressed. Tapping the toast always dismisses it.                                                                                                                                                                                                                        |                   |
| **`onShow`**                    | <code>(() =&gt; void)</code>                        | Called when the toast becomes visible.                                                                                                                                                                                                                                                               |                   |
| **`onHide`**                    | <code>(() =&gt; void)</code>                        | Called when the toast is dismissed.                                                                                                                                                                                                                                                                  |                   |
| **`onAutoDismiss`**             | <code>(() =&gt; void)</code>                        | Called when the toast is dismissed by its timer. The timer pauses while the toast is touched or hovered and while the app is in the background.                                                                                                                                                      |                   |


#### ToastAction

| Prop          | Type                       | Description                                  |
| ------------- | -------------------------- | -------------------------------------------- |
| **`label`**   | <code>string</code>        | Text shown for the native/web action button. |
| **`onPress`** | <code>() =&gt; void</code> | Called when the action button is pressed.    |


#### ShowOptions

| Prop        | Type                 | Description                                              |
| ----------- | -------------------- | -------------------------------------------------------- |
| **`force`** | <code>boolean</code> | Dismiss the current toast and show this one immediately. |


### Type Aliases


#### IconSource

<code>string | { uri: string }</code>


#### PromiseMessages

<code>{ loading: string | <a href="#toastconfig">ToastConfig</a>; success: string | ((value: T) =&gt; string | <a href="#toastconfig">ToastConfig</a>); error: string | ((error: unknown) =&gt; string | <a href="#toastconfig">ToastConfig</a>); }</code>

</docgen-api>

Notes:

- Raw SVG is accepted only through `icon`.
- `iconSource` always takes precedence over `icon`.
- `toast.loading()` defaults `autoDismiss` to `false`.

## Example App

The repo includes [`example-app/`](./example-app), a Vite-based Capacitor app with demos for:

- every `toast.*` method
- queueing and `force`
- live `update`
- `dismiss` and `dismissAll`
- `promise`
- symbol icons
- raw SVG icons
- remote and data-URL `iconSource` values
- repeatable capture modes with `?demo=hero`, `?demo=flow`, and `?demo=update`

`?demo=flow` is the promo enter/exit morph used in the README video.
The shipped video shows both the Android cutout path and the centered island-style path side by side.

Run it locally:

```bash
cd example-app
bun install
bun run start
```

## Development

```bash
bun install
bun run build
bun test
bun run verify
```
