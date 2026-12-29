'use client';

import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { X } from 'lucide-react';

import { Button, Field, Input, Textarea } from './controls';
import { cn } from './cn';

/**
 * A modal dialog.
 *
 * Replaces `window.prompt`, which this console used for three real operations:
 * the reason a rider was rejected, the resolution text a reporter will read,
 * and every price edit. A browser prompt cannot be labelled, cannot validate,
 * cannot say what the value is for, is unstyled, and is blocked outright in
 * some browsers.
 *
 * Built on `<dialog>` so the browser supplies the focus trap, the backdrop and
 * Escape handling rather than this reimplementing them badly.
 */
export function Dialog({
  open,
  onClose,
  title,
  description,
  children,
  footer,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  description?: string;
  children?: ReactNode;
  footer?: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const node = ref.current;
    if (!node) return;
    if (open && !node.open) node.showModal();
    if (!open && node.open) node.close();
  }, [open]);

  return (
    <dialog
      ref={ref}
      // Escape and backdrop dismissal both route through the same close, so
      // the caller's state cannot drift out of step with the element's.
      onCancel={(event) => {
        event.preventDefault();
        onClose();
      }}
      onClick={(event) => {
        if (event.target === ref.current) onClose();
      }}
      className={cn(
        'w-[min(32rem,calc(100vw-2rem))] rounded-card border border-border bg-surface p-0',
        'text-text-primary backdrop:bg-scrim open:animate-none',
      )}
    >
      <header className="flex items-start justify-between gap-4 border-b border-divider p-5">
        <div>
          <h2 className="text-base font-semibold">{title}</h2>
          {description && (
            <p className="mt-1 text-sm text-text-secondary">{description}</p>
          )}
        </div>
        <button
          type="button"
          onClick={onClose}
          aria-label="Close"
          className="rounded-control p-1 text-text-tertiary hover:bg-surface-raised hover:text-text-primary"
        >
          <X className="size-4" />
        </button>
      </header>
      {children && <div className="p-5">{children}</div>}
      {footer && (
        <footer className="flex justify-end gap-2 border-t border-divider p-5">
          {footer}
        </footer>
      )}
    </dialog>
  );
}

/**
 * Asks for one value before running an action.
 *
 * `required` is the point of it: a rider rejection with no reason and an issue
 * resolution with no text are both things the console used to allow, and both
 * are read by the person on the other end.
 */
export function PromptDialog({
  open,
  onClose,
  onSubmit,
  title,
  description,
  label,
  initialValue = '',
  placeholder,
  multiline = false,
  numeric = false,
  required = true,
  submitLabel = 'Save',
  destructive = false,
}: {
  open: boolean;
  onClose: () => void;
  onSubmit: (value: string) => Promise<void> | void;
  title: string;
  description?: string;
  label: string;
  initialValue?: string;
  placeholder?: string;
  multiline?: boolean;
  numeric?: boolean;
  required?: boolean;
  submitLabel?: string;
  destructive?: boolean;
}) {
  const [value, setValue] = useState(initialValue);
  const [error, setError] = useState<string>();
  const [busy, setBusy] = useState(false);
  const formId = useId();

  // Reset when the dialog opens, by adjusting state during render rather than
  // in an effect. An effect would render the stale value first and then render
  // again, and React flags that as a cascading render for good reason.
  const [wasOpen, setWasOpen] = useState(open);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) {
      setValue(initialValue);
      setError(undefined);
    }
  }

  async function submit() {
    const trimmed = value.trim();
    if (required && !trimmed) {
      setError(`${label} is required`);
      return;
    }
    if (numeric && trimmed && !Number.isFinite(Number(trimmed))) {
      setError('Enter a number');
      return;
    }
    if (numeric && Number(trimmed) < 0) {
      setError('Cannot be negative');
      return;
    }
    setBusy(true);
    try {
      await onSubmit(trimmed);
      onClose();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Could not save');
    } finally {
      setBusy(false);
    }
  }

  return (
    <Dialog
      open={open}
      onClose={busy ? () => {} : onClose}
      title={title}
      description={description}
      footer={
        <>
          <Button variant="ghost" onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button
            type="submit"
            form={formId}
            variant={destructive ? 'danger' : 'primary'}
            loading={busy}
          >
            {submitLabel}
          </Button>
        </>
      }
    >
      <form
        id={formId}
        onSubmit={(event) => {
          event.preventDefault();
          void submit();
        }}
      >
        <Field label={label} error={error}>
          {multiline ? (
            <Textarea
              autoFocus
              value={value}
              placeholder={placeholder}
              onChange={(event) => setValue(event.target.value)}
            />
          ) : (
            <Input
              autoFocus
              value={value}
              placeholder={placeholder}
              inputMode={numeric ? 'decimal' : undefined}
              onChange={(event) => setValue(event.target.value)}
            />
          )}
        </Field>
      </form>
    </Dialog>
  );
}

/** Confirms something that cannot be undone. */
export function ConfirmDialog({
  open,
  onClose,
  onConfirm,
  title,
  description,
  confirmLabel = 'Confirm',
  destructive = true,
}: {
  open: boolean;
  onClose: () => void;
  onConfirm: () => Promise<void> | void;
  title: string;
  description?: string;
  confirmLabel?: string;
  destructive?: boolean;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();

  return (
    <Dialog
      open={open}
      onClose={busy ? () => {} : onClose}
      title={title}
      description={description}
      footer={
        <>
          <Button variant="ghost" onClick={onClose} disabled={busy}>
            Cancel
          </Button>
          <Button
            variant={destructive ? 'danger' : 'primary'}
            loading={busy}
            onClick={async () => {
              setBusy(true);
              setError(undefined);
              try {
                await onConfirm();
                onClose();
              } catch (cause) {
                setError(cause instanceof Error ? cause.message : 'Could not complete');
              } finally {
                setBusy(false);
              }
            }}
          >
            {confirmLabel}
          </Button>
        </>
      }
    >
      {error && (
        <p role="alert" className="text-sm text-danger">
          {error}
        </p>
      )}
    </Dialog>
  );
}
