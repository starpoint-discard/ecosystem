'use client';

import { useLayoutEffect, useRef, useSyncExternalStore } from 'react';
import { Monitor, Moon, Sun } from 'lucide-react';

import { cn } from './cn';

export const THEME_KEY = 'spd.theme';

export type ThemeChoice = 'system' | 'light' | 'dark';

const CHOICES: {
  value: ThemeChoice;
  label: string;
  title: string;
  Icon: typeof Sun;
}[] = [
  { value: 'system', label: 'System', title: 'Follow the operating system', Icon: Monitor },
  { value: 'light', label: 'Light', title: 'Always light', Icon: Sun },
  { value: 'dark', label: 'Dark', title: 'Always dark', Icon: Moon },
];

/**
 * Applies a choice to the document.
 *
 * System is the absence of an attribute, not a third value, which is what lets
 * the stylesheet do the work: tokens.css carries the dark roles on `:root` and
 * the light ones under `prefers-color-scheme: light`, so with no attribute the
 * browser follows the operating system and keeps following it when it changes
 * mid session. No media query listener, and nothing to fall out of step.
 */
function apply(choice: ThemeChoice) {
  const root = document.documentElement;
  if (choice === 'system') root.removeAttribute('data-theme');
  else root.setAttribute('data-theme', choice);
}

/**
 * What a stored string means.
 *
 * Anything other than the two explicit answers means follow the system,
 * including a value a later version of the console wrote and this one does not
 * know. Treating an unrecognised value as an error would be a console that will
 * not load because of something in its own storage.
 *
 * Pure and exported so it can be tested without a DOM, which this project's
 * suite does not have.
 */
export function themeChoiceFrom(stored: string | null | undefined): ThemeChoice {
  return stored === 'light' || stored === 'dark' ? stored : 'system';
}

function read(): ThemeChoice {
  try {
    return themeChoiceFrom(localStorage.getItem(THEME_KEY));
  } catch {
    // Storage can be unavailable or blocked outright. Following the system is
    // always a defensible answer, and this must never be the thing that breaks
    // a console somebody is trying to work in.
    return 'system';
  }
}

/** What the server can know, which is nothing: it has no storage to read. */
function serverSnapshot(): ThemeChoice {
  return 'system';
}

/**
 * Notifies when the stored choice changes, from anywhere.
 *
 * Two sources, because there are two ways it moves: `storage` fires when
 * another tab changes it, and the attribute on the root element is what this
 * tab's own toggle writes. Watching the attribute rather than only our own
 * click also keeps the control honest if anything else ever sets the theme.
 */
function subscribe(onChange: () => void) {
  window.addEventListener('storage', onChange);
  const observer = new MutationObserver(onChange);
  observer.observe(document.documentElement, {
    attributeFilter: ['data-theme'],
  });
  return () => {
    window.removeEventListener('storage', onChange);
    observer.disconnect();
  };
}

/**
 * An inline script, typed so React does not warn about it.
 *
 * `text/javascript` on the server, so the browser runs it while parsing;
 * `text/plain` on the client, so React's own render produces an inert tag
 * rather than a second executable copy. The type therefore differs between the
 * two renders, which is what `suppressHydrationWarning` is here for.
 *
 * Taken from the framework's own guide on preventing a flash before hydration,
 * rather than invented: a bare rendered `<script>` warns in development.
 */
function InlineScript({ html }: { html: string }) {
  return (
    <script
      type={typeof window === 'undefined' ? 'text/javascript' : 'text/plain'}
      suppressHydrationWarning
      dangerouslySetInnerHTML={{ __html: html }}
    />
  );
}

/**
 * Stamps the stored theme before the first paint.
 *
 * Belongs in the document head. Any later and the browser paints the default
 * once and the attribute then flips it, which is the white flash on every load
 * that gives away a theme bolted on afterwards.
 *
 * Only an explicit choice is stamped. Following the system needs no script at
 * all, because the stylesheet already does it, so this stays a few bytes and
 * degrades to the right answer with scripting off entirely.
 */
export function ThemeScript() {
  return (
    <InlineScript
      html={`try{var m=localStorage.getItem(${JSON.stringify(THEME_KEY)});if(m==="light"||m==="dark"){document.documentElement.setAttribute("data-theme",m)}}catch(e){}`}
    />
  );
}

/**
 * System, light or dark, as three segments.
 *
 * Three rather than a switch because a switch has two positions and there are
 * three answers: following the operating system is not a midpoint between light
 * and dark, it is a different kind of answer.
 *
 * A real radio group, arrow keys included. This console is operated all day and
 * much of it is faster by keyboard, so a control that announces itself as a
 * group of radios has to behave like one.
 */
export function ThemeToggle({ className }: { className?: string }) {
  // useSyncExternalStore, not useState plus an effect.
  //
  // The stored choice is external state: it lives in localStorage, another tab
  // can change it, and the server cannot see it at all. Seeding useState from a
  // lazy initialiser would disagree with the server's markup and raise a
  // hydration mismatch, and correcting it from an effect is both a cascading
  // render and against this project's lint rules. This hook exists for exactly
  // this shape: the server renders the server snapshot, the client swaps to the
  // real one as it hydrates, and a change anywhere re-renders.
  const choice = useSyncExternalStore(subscribe, read, serverSnapshot);
  const buttons = useRef<(HTMLButtonElement | null)[]>([]);

  useLayoutEffect(() => {
    // Re-applied, not merely read. In development React's Strict Mode remounts
    // once and resets the attributes on <html> to only those it manages from
    // JSX, which clears the one the inline script set and silently reverts the
    // console to following the system. A no-op in production, and an update to
    // an external system rather than to React state.
    apply(read());
  }, []);

  function select(next: ThemeChoice) {
    // Storage first, then the attribute, and the order is load bearing.
    //
    // Changing the attribute is what notifies the store, and the store reads
    // its value back out of storage. Applied first, the notification would
    // arrive while storage still held the previous choice, and the control
    // would re-render marking the segment the operator had just moved away
    // from. No setState here: writing these two is the whole update, and the
    // subscription turns it into a render.
    try {
      // Removed rather than written, so a later change of default reaches
      // everybody who never expressed a preference.
      if (next === 'system') localStorage.removeItem(THEME_KEY);
      else localStorage.setItem(THEME_KEY, next);
    } catch {
      // The theme still applies for this page load, it just will not be
      // remembered. Losing the preference beats losing the click.
    }
    apply(next);
  }

  function onKeyDown(event: React.KeyboardEvent, index: number) {
    const step =
      event.key === 'ArrowRight' || event.key === 'ArrowDown'
        ? 1
        : event.key === 'ArrowLeft' || event.key === 'ArrowUp'
          ? -1
          : 0;
    if (step === 0) return;
    event.preventDefault();
    const next = (index + step + CHOICES.length) % CHOICES.length;
    select(CHOICES[next].value);
    buttons.current[next]?.focus();
  }

  return (
    <div
      role="radiogroup"
      aria-label="Colour theme"
      className={cn(
        'inline-flex gap-0.5 rounded-control border border-border bg-surface-sunken p-0.5',
        className,
      )}
    >
      {CHOICES.map(({ value, label, title, Icon }, index) => {
        const active = choice === value;
        return (
          <button
            key={value}
            ref={(node) => {
              buttons.current[index] = node;
            }}
            type="button"
            role="radio"
            aria-checked={active}
            // Only the selected segment is in the tab order, which is how a
            // radio group is meant to behave: one stop, then arrow keys.
            tabIndex={active ? 0 : -1}
            title={title}
            onClick={() => select(value)}
            onKeyDown={(event) => onKeyDown(event, index)}
            className={cn(
              'inline-flex size-7 items-center justify-center rounded-control transition',
              active
                ? 'bg-primary text-primary-text'
                : 'text-text-tertiary hover:bg-surface-raised hover:text-text-primary',
            )}
          >
            <Icon className="size-4" aria-hidden />
            <span className="sr-only">{label}</span>
          </button>
        );
      })}
    </div>
  );
}
