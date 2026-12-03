// The app's own File and View menus (phase-03 D2, USER-STORIES.md "Web mapping"): a thin bar
// across the top that fades out over the photo while unused and comes back when the pointer
// nears the top, on Alt, or when a menu takes focus. Commands go to one callback; the
// shortcuts work where the browser lets the page take them.

export type MenuCommand = "open" | "reset";

/** Shown before the pointer or keyboard has to bring the bar back. */
const revealSeconds = 2;
/** Pointer this close to the top, in CSS pixels, brings the bar back. */
const revealZone = 40;

const isMac = /Mac|iPhone|iPad/.test(navigator.platform) || /Mac OS X/.test(navigator.userAgent);

export class MenuBar {
  readonly #bar: HTMLElement;
  readonly #onCommand: (command: MenuCommand) => void;
  /** False while something modal (the alert) owns the keyboard. */
  readonly #acceptsShortcuts: () => boolean;
  #fadeAllowed = false;
  #fadeTimer: ReturnType<typeof setTimeout> | null = null;

  constructor(bar: HTMLElement, onCommand: (command: MenuCommand) => void, acceptsShortcuts: () => boolean) {
    this.#bar = bar;
    this.#onCommand = onCommand;
    this.#acceptsShortcuts = acceptsShortcuts;

    for (const kbd of bar.querySelectorAll<HTMLElement>("kbd[data-shortcut]")) {
      kbd.textContent = (isMac ? "⌘" : "Ctrl+") + kbd.dataset["shortcut"];
    }

    for (const title of this.#titles()) {
      title.addEventListener("click", () => (this.#isOpen(title) ? this.#closeAll() : this.#open(title)));
      // Once one menu is open, pointing at another title switches to it, as in a desktop menu bar.
      title.addEventListener("pointerenter", () => {
        if (this.#openTitle() && !this.#isOpen(title)) this.#open(title);
      });
      title.addEventListener("keydown", (event) => {
        if (event.key === "ArrowDown") {
          event.preventDefault();
          this.#open(title);
          this.#items(title)[0]?.focus();
        } else if (event.key === "ArrowLeft" || event.key === "ArrowRight") {
          event.preventDefault();
          this.#step(title, event.key === "ArrowRight" ? 1 : -1);
        }
      });
    }

    for (const item of bar.querySelectorAll<HTMLButtonElement>("[role=menu] button[data-command]")) {
      item.addEventListener("click", () => {
        this.#closeAll();
        this.#onCommand(item.dataset["command"] as MenuCommand);
      });
      item.addEventListener("keydown", (event) => this.#menuKey(event, item));
    }

    // A click anywhere else closes the open menu.
    document.addEventListener("pointerdown", (event) => {
      if (!bar.contains(event.target as Node)) this.#closeAll();
    });
    // Focus leaving the bar closes the menu. `relatedTarget` is where focus goes: checking
    // document.activeElement instead would see the body mid-move and close the menu under a
    // click on one of its items (Chromium focuses buttons on click; Safari doesn't).
    bar.addEventListener("focusout", (event) => {
      if (bar.contains(event.relatedTarget as Node | null)) return;
      this.#closeAll();
    });
    bar.addEventListener("focusin", () => this.#reveal());

    window.addEventListener("keydown", (event) => this.#shortcut(event));
    window.addEventListener("pointermove", (event) => {
      if (event.clientY <= revealZone) this.#reveal();
    });
  }

  /** Enables or disables every control for `command`, in the menus and elsewhere on the page. */
  setEnabled(command: MenuCommand, enabled: boolean): void {
    for (const control of document.querySelectorAll<HTMLButtonElement>(`button[data-command="${command}"]`)) {
      control.disabled = !enabled;
    }
  }

  /** The bar fades only while a photo is shown; with nothing open it stays, so File is visible. */
  setFadeAllowed(allowed: boolean): void {
    this.#fadeAllowed = allowed;
    this.#reveal();
  }

  get isFaded(): boolean {
    return this.#bar.classList.contains("faded");
  }

  #shortcut(event: KeyboardEvent): void {
    if (event.key === "Alt") {
      this.#reveal();
      return;
    }
    if (event.defaultPrevented || !this.#acceptsShortcuts()) return;
    if (event.key === "Escape" && this.#openTitle()) {
      this.#closeAll();
      return;
    }
    const command = shortcutCommand(event);
    if (!command || this.#isDisabled(command)) return;
    event.preventDefault();
    this.#closeAll();
    this.#onCommand(command);
  }

  #isDisabled(command: MenuCommand): boolean {
    const control = this.#bar.querySelector<HTMLButtonElement>(`button[data-command="${command}"]`);
    return control?.disabled ?? true;
  }

  #menuKey(event: KeyboardEvent, item: HTMLButtonElement): void {
    const menu = item.closest<HTMLElement>("[role=menu]")!;
    const title = menu.previousElementSibling as HTMLButtonElement;
    const items = this.#items(title).filter((i) => !i.disabled);
    const index = items.indexOf(item);
    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp": {
        event.preventDefault();
        const next = (index + (event.key === "ArrowDown" ? 1 : -1) + items.length) % items.length;
        items[next]?.focus();
        break;
      }
      case "ArrowLeft":
      case "ArrowRight":
        event.preventDefault();
        this.#step(title, event.key === "ArrowRight" ? 1 : -1);
        break;
      case "Escape":
        event.preventDefault();
        this.#closeAll();
        title.focus();
        break;
    }
  }

  /** Moves to the neighbouring menu, keeping it open if one was. */
  #step(from: HTMLButtonElement, delta: number): void {
    const titles = this.#titles();
    const next = titles[(titles.indexOf(from) + delta + titles.length) % titles.length]!;
    if (this.#openTitle()) {
      this.#open(next);
      this.#items(next)[0]?.focus();
    } else {
      next.focus();
    }
  }

  #titles(): HTMLButtonElement[] {
    return [...this.#bar.querySelectorAll<HTMLButtonElement>(":scope > .menu > button")];
  }

  #items(title: HTMLButtonElement): HTMLButtonElement[] {
    return [...(title.nextElementSibling as HTMLElement).querySelectorAll<HTMLButtonElement>("button")];
  }

  #isOpen(title: HTMLButtonElement): boolean {
    return title.getAttribute("aria-expanded") === "true";
  }

  #openTitle(): HTMLButtonElement | null {
    return this.#titles().find((t) => this.#isOpen(t)) ?? null;
  }

  #open(title: HTMLButtonElement): void {
    this.#closeAll();
    title.setAttribute("aria-expanded", "true");
    (title.nextElementSibling as HTMLElement).hidden = false;
    this.#reveal();
  }

  #closeAll(): void {
    for (const title of this.#titles()) {
      title.setAttribute("aria-expanded", "false");
      (title.nextElementSibling as HTMLElement).hidden = true;
    }
    this.#updateFade();
  }

  /** Shows the bar now and lets it fade after a while if nothing keeps it. */
  #reveal(): void {
    this.#bar.classList.remove("faded");
    if (this.#fadeTimer !== null) clearTimeout(this.#fadeTimer);
    this.#fadeTimer = setTimeout(() => {
      this.#fadeTimer = null;
      this.#updateFade();
    }, revealSeconds * 1000);
  }

  #updateFade(): void {
    if (this.#fadeTimer !== null) return; // still within the reveal time
    const keep = !this.#fadeAllowed || this.#openTitle() !== null || this.#bar.contains(document.activeElement) || this.#bar.matches(":hover");
    this.#bar.classList.toggle("faded", !keep);
  }
}

/** ⌘O on a Mac, Ctrl+O elsewhere, opens; a plain "0" resets (US-05). */
function shortcutCommand(event: KeyboardEvent): MenuCommand | null {
  const primary = isMac ? event.metaKey && !event.ctrlKey : event.ctrlKey && !event.metaKey;
  if (primary && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "o") return "open";
  const plain = !event.metaKey && !event.ctrlKey && !event.altKey;
  if (plain && event.key === "0" && !event.repeat) return "reset";
  return null;
}
