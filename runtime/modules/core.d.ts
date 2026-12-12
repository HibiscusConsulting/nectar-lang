// Type declarations for core.js, for hosts written in TypeScript.

/** Load a compiled Nectar module and connect it to the browser. */
export function instantiate(
  wasmUrl: string,
  extraImports?: Record<string, Record<string, unknown>>,
): Promise<WebAssembly.Instance>;

/** Render one component from the module into a host element. */
export function mount(instance: WebAssembly.Instance, component: string, element: Element): void;

/** Attach a module to HTML that was rendered on the server. */
export function hydrate(instance: WebAssembly.Instance, rootElement: Element): void;
