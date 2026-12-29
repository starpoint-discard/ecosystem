import type { Metadata } from 'next';
import './globals.css';
import { AppShell } from '@/shared/ui/app-shell';
import { ThemeScript } from '@/shared/ui/theme';

export const metadata: Metadata = {
  title: 'Starpoint Discard Admin',
  description: 'Operations console for Starpoint Discard, a smart waste disposal service.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    // No data-theme here on purpose. With the attribute absent, tokens.css
    // follows prefers-color-scheme, so the console matches the operating system
    // with no script and no request data, and keeps matching it if the operator
    // changes it mid shift. ThemeScript stamps an attribute only when somebody
    // has chosen otherwise, and suppressHydrationWarning is what lets it:
    // without it React treats the script's attribute as a mismatch, discards
    // the DOM and re-renders, which is the flash this avoids.
    <html lang="en" suppressHydrationWarning>
      <head>
        <ThemeScript />
      </head>
      <body className="min-h-screen">
        <AppShell>{children}</AppShell>
      </body>
    </html>
  );
}
