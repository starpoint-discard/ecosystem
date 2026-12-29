'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import {
  Boxes,
  CreditCard,
  FileText,
  LayoutDashboard,
  LifeBuoy,
  Map,
  Megaphone,
  Repeat,
  ScrollText,
  Settings,
  Truck,
  Users,
} from 'lucide-react';

import { cn } from './cn';

const NAV = [
  { href: '/', label: 'Dashboard', Icon: LayoutDashboard },
  { href: '/dispatch', label: 'Dispatch', Icon: Map },
  { href: '/pickups', label: 'Pickups', Icon: Truck },
  { href: '/riders', label: 'Riders', Icon: Boxes },
  { href: '/users', label: 'Users', Icon: Users },
  { href: '/payments', label: 'Payments', Icon: CreditCard },
  { href: '/subscriptions', label: 'Subscriptions', Icon: Repeat },
  { href: '/broadcast', label: 'Announcements', Icon: Megaphone },
  { href: '/support', label: 'Support', Icon: LifeBuoy },
  { href: '/content', label: 'Content', Icon: FileText },
  { href: '/audit', label: 'Audit log', Icon: ScrollText },
  { href: '/settings', label: 'Settings', Icon: Settings },
];

/**
 * The navigation list, with the current section marked.
 *
 * A client component only because it needs the current path. There was no
 * active state at all before, so an operator deep in a section had nothing on
 * screen telling them which one they were in.
 */
export function NavLinks() {
  const pathname = usePathname();

  return (
    <ul className="flex gap-1 overflow-x-auto px-3 pb-3 lg:flex-col lg:overflow-visible">
      {NAV.map(({ href, label, Icon }) => {
        // Exact for the dashboard, prefix for everything else, so a detail page
        // keeps its section highlighted.
        const active = href === '/' ? pathname === '/' : pathname.startsWith(href);
        return (
          <li key={href}>
            <Link
              href={href}
              aria-current={active ? 'page' : undefined}
              className={cn(
                'flex items-center gap-2 whitespace-nowrap rounded-control px-3 py-2 text-sm transition',
                active
                  ? 'bg-primary-muted font-semibold text-primary'
                  : 'text-text-secondary hover:bg-surface-raised hover:text-text-primary',
              )}
            >
              <Icon className="size-4 shrink-0" aria-hidden />
              {label}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}
