import { describe, expect, test } from 'vitest';

import { money, shortDate, dateTime } from './primitives';

/**
 * Formatting is what an operator reads all day, so a wrong currency or a
 * silently dropped date is a real defect rather than a cosmetic one.
 */
describe('money', () => {
  test('always shows GHS with two decimals', () => {
    expect(money(0)).toBe('GHS 0.00');
    expect(money(25)).toBe('GHS 25.00');
    expect(money(25.5)).toBe('GHS 25.50');
    expect(money(1234.567)).toBe('GHS 1234.57');
  });

  test('accepts the string Postgres returns for numeric columns', () => {
    // numeric arrives over PostgREST as a string, not a number.
    expect(money('40.00')).toBe('GHS 40.00');
    expect(money('40.005')).toBe('GHS 40.01');
  });

  test('treats missing amounts as zero rather than rendering NaN', () => {
    expect(money(null)).toBe('GHS 0.00');
    expect(money(undefined)).toBe('GHS 0.00');
  });
});

describe('dates', () => {
  test('formats an ISO timestamp for reading', () => {
    expect(shortDate('2026-08-16T10:30:00Z')).toMatch(/16 Aug 2026/);
  });

  test('includes the time where the time matters', () => {
    expect(dateTime('2026-08-16T10:30:00Z')).toMatch(/16 Aug/);
    expect(dateTime('2026-08-16T10:30:00Z')).toMatch(/\d{2}:\d{2}/);
  });

  test('renders nothing for a missing date instead of Invalid Date', () => {
    expect(shortDate(null)).toBe('');
    expect(shortDate(undefined)).toBe('');
    expect(dateTime(null)).toBe('');
  });
});
