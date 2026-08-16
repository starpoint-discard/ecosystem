import type { Metadata } from 'next';
import './globals.css';
import { AppShell } from '@/shared/ui/app-shell';

export const metadata: Metadata = {
  title: 'Starpoint Discard Admin',
  description: 'Operations console for Starpoint Discard, a smart waste disposal service.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body className="min-h-screen">
        <AppShell>{children}</AppShell>
      </body>
    </html>
  );
}
