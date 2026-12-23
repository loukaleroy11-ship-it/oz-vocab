"use client";

import { Menu } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef } from "react";
import { cn } from "@/lib/cn";
import { MOBILE_PRIMARY_COUNT, NAV_ITEMS } from "./items";

function useIsCurrent() {
  const pathname = usePathname();
  return (href: string) => pathname === href || pathname.startsWith(`${href}/`);
}

export function SideNav() {
  const isCurrent = useIsCurrent();
  return (
    <nav aria-label="Navigation principale">
      <ul className="space-y-1">
        {NAV_ITEMS.map(({ href, label, icon: Icon }) => (
          <li key={href}>
            <Link
              href={href}
              aria-current={isCurrent(href) ? "page" : undefined}
              className="flex min-h-11 items-center gap-3 rounded-xl px-3 text-muted transition-colors hover:bg-sunken hover:text-ink aria-[current=page]:bg-primary-soft aria-[current=page]:font-semibold aria-[current=page]:text-ink"
            >
              <Icon aria-hidden className="size-5" />
              {label}
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  );
}

const tabClass =
  "flex min-h-14 w-full flex-col items-center justify-center gap-0.5 rounded-xl text-[0.8125rem] leading-tight text-muted aria-[current=page]:font-semibold aria-[current=page]:text-primary";

export function MobileNav() {
  const isCurrent = useIsCurrent();
  const pathname = usePathname();
  const menu = useRef<HTMLDialogElement>(null);
  const primary = NAV_ITEMS.slice(0, MOBILE_PRIMARY_COUNT);
  const others = NAV_ITEMS.slice(MOBILE_PRIMARY_COUNT);

  useEffect(() => menu.current?.close(), [pathname]);

  return (
    <nav
      aria-label="Navigation principale"
      className="fixed inset-x-0 bottom-0 z-10 border-t border-line bg-surface pb-[env(safe-area-inset-bottom)] lg:hidden"
    >
      <ul className="mx-auto grid max-w-lg grid-cols-5 px-1">
        {primary.map(({ href, label, icon: Icon }) => (
          <li key={href}>
            <Link href={href} aria-current={isCurrent(href) ? "page" : undefined} className={tabClass}>
              <Icon aria-hidden className="size-6" />
              {label}
            </Link>
          </li>
        ))}
        <li>
          <button
            type="button"
            onClick={() => menu.current?.showModal()}
            aria-haspopup="dialog"
            className={cn(tabClass, others.some(({ href }) => isCurrent(href)) && "font-semibold text-primary")}
          >
            <Menu aria-hidden className="size-6" />
            Plus
          </button>
        </li>
      </ul>
      <dialog
        ref={menu}
        aria-label="Autres sections"
        onClick={(event) => event.target === menu.current && menu.current?.close()}
        className="mx-auto mt-auto mb-0 w-full max-w-lg rounded-t-2xl bg-surface p-0 text-ink backdrop:bg-black/50"
      >
        <div className="p-4 pb-[calc(1rem+env(safe-area-inset-bottom))]">
          <ul className="space-y-1">
            {others.map(({ href, label, icon: Icon }) => (
              <li key={href}>
                <Link
                  href={href}
                  onClick={() => menu.current?.close()}
                  aria-current={isCurrent(href) ? "page" : undefined}
                  className="flex min-h-13 items-center gap-3 rounded-xl px-3 hover:bg-sunken aria-[current=page]:bg-primary-soft aria-[current=page]:font-semibold"
                >
                  <Icon aria-hidden className="size-6 text-primary" />
                  {label}
                </Link>
              </li>
            ))}
          </ul>
          <button
            type="button"
            onClick={() => menu.current?.close()}
            className="mt-2 min-h-12 w-full rounded-xl font-semibold text-muted hover:bg-sunken"
          >
            Fermer
          </button>
        </div>
      </dialog>
    </nav>
  );
}
