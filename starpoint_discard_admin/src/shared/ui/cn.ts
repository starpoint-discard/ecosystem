import { clsx, type ClassValue } from 'clsx';
import { twMerge } from 'tailwind-merge';

/**
 * Joins class names and lets a later one win over an earlier one.
 *
 * Without the merge, a component that sets `px-3` internally and is then given
 * `px-6` by a caller renders with both, and which applies depends on the order
 * Tailwind happened to emit them in.
 */
export const cn = (...classes: ClassValue[]) => twMerge(clsx(classes));
