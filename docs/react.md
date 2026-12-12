# Add one Nectar screen to a React app

You can ship one Nectar screen inside a React app you already have. The rest of the app, its router, its component library and its CI stay exactly as they are. This is the way to try Nectar on something real: an admin screen, a dashboard, an audit view.

What follows was tested with React 19 in strict mode, including a production build of a Vite React TypeScript app: two Nectar components mounted inside a React tree, React state updating beside them, and a Nectar screen unmounted and mounted again by a tab switch.

## 1. Write the screen

```sh
nectar new screens
```

Put your component in `screens/src/app.nectar`:

```nectar
component BulkDiscount() {
    let mut quantity: i32 = 10;
    let mut percent: i32 = 5;

    fn more(&mut self) {
        self.quantity = self.quantity + 10;
        self.percent = self.percent + 5;
    }

    render {
        <div>
            <h2>"Bulk discount"</h2>
            <p>"Quantity: " <span>{self.quantity}</span></p>
            <button on:click={self.more}>"More"</button>
        </div>
    }
}
```

Work on it alone with `nectar dev` inside `screens/`, the same way you would build a component in isolation.

## 2. Build it into the React app

```sh
nectar build screens/src/app.nectar --emit-wasm --seo -o public/nectar/app.wasm
```

This writes `app.wasm`, `core.js` and `core.d.ts` into `public/nectar/` (and an `index.html` you can ignore or delete). Move `core.js` and `core.d.ts` to `src/nectar/` so your bundler and TypeScript can see them. `app.wasm` stays in `public/` and is fetched by URL.

Add that command to the build script you already have. It is the only new build step.

## 3. Mount it from React

```tsx
import { useEffect, useRef } from 'react';
import { instantiate, mount } from './nectar/core.js';

let app: Promise<WebAssembly.Instance> | undefined;

export function NectarScreen({ component }: { component: string }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const loaded = (app ??= instantiate('/nectar/app.wasm'));
    loaded.then(instance => ref.current && mount(instance, component, ref.current));
  }, [component]);
  return <div ref={ref} />;
}
```

Use it like any other component:

```tsx
<Route path="/pricing/bulk" element={<NectarScreen component="BulkDiscount" />} />
```

`mount(instance, component, element)` renders the named component into the element you give it. It never touches anything outside that element.

## What works today

- Several different Nectar components from the same build, mounted in different places on one page.
- React state and Nectar state updating side by side.
- React unmounting the host element and mounting it again later. The Nectar component starts from its initial state, as a React component would.
- Scoped styles: a component's `style` block is prefixed with the component name, so it won't collide with your CSS.

## Current limits

- **No props from React yet.** The screen can't take values from its React parent. It can read the URL, cookies and local storage itself, and call your API with `fetch`.
- **No events back to React yet.** The screen can navigate or write to storage, but it can't call a React callback.
- **One Nectar build per page.** All the components you mount on a page must come from the same `app.wasm`.
- **Mount each component once per page.** A component's state lives once per build, so two copies of the same component on one page are not supported.
- **Vite prints one warning** about a `module.exports` line in `core.js`. The build is correct; the line is for CommonJS loaders.
